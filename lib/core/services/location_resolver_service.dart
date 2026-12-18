import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';

import 'app_diagnostics.dart';
import 'app_platform.dart';

part 'location_device_position.dart';
part 'location_ios_geocoder.dart';
part 'location_resolver_models.dart';
part 'location_reverse_geocoder.dart';

/// 发布与编辑共用的前台定位入口。iOS 解析系统地址，Android 使用高德；
/// 两者都只回填设备 WGS84 坐标。失败不缓存，不切换到另一家服务。
class LocationResolverService {
  const LocationResolverService({this.webApiKey = ''});

  final String webApiKey;

  static const Duration _resolvedLocationCacheTtl = Duration(minutes: 2);
  static final _resolvedLocationCache =
      <(String?, bool), _ResolvedLocationCacheEntry>{};

  @visibleForTesting
  static void debugClearCache() => _resolvedLocationCache.clear();

  Future<ResolvedLocation> resolveCurrentLocation() async {
    if (!AppPlatform.supportsAutoLocation) {
      throw const LocationResolveException(
        type: LocationResolveErrorType.unsupported,
        message: 'Automatic location is unavailable on this platform.',
      );
    }
    final amapKey = AppPlatform.isIOS ? null : webApiKey.trim();
    if (amapKey != null && amapKey.isEmpty) {
      throw const LocationResolveException(
        type: LocationResolveErrorType.missingApiKey,
        message: 'Missing AMap web service API key.',
      );
    }

    final device = _DevicePositionResolver();
    try {
      return await _resolve(amapKey, device);
    } on LocationResolveException {
      rethrow;
    } on PermissionDeniedException {
      throw const LocationResolveException(
        type: LocationResolveErrorType.permissionDenied,
        message: 'Foreground location permission was denied.',
      );
    } on LocationServiceDisabledException {
      throw const LocationResolveException(
        type: LocationResolveErrorType.serviceDisabled,
        message: 'System location services are disabled.',
      );
    } on Exception {
      // 原生异常可能含请求或设备信息，界面只需要本地化的失败原因。
      throw const LocationResolveException(
        type: LocationResolveErrorType.unavailable,
        message: 'Location provider unavailable.',
      );
    } finally {
      device.dispose();
    }
  }

  Future<ResolvedLocation> _resolve(
    String? amapKey,
    _DevicePositionResolver device,
  ) async {
    await device.ensureAccess(requestPermission: true);
    // 精确位置关闭后，不能从上一次定位缓存取回精确坐标或门牌。
    final reduced = amapKey == null && await device.isReduced();
    final cacheKey = (amapKey, reduced);
    final cached = _resolvedLocationCache[cacheKey];
    if (cached != null && DateTime.now().isBefore(cached.expiresAt)) {
      return cached.location;
    }
    _resolvedLocationCache.remove(cacheKey);

    final Position position;
    final _ReverseGeocodeResult regeo;
    if (amapKey == null) {
      position = await device.resolveIOS(reduced: reduced);
      await device.recheckIOSAccess(reduced: reduced);
      regeo = await _IosReverseGeocoder.resolve(position, reduced: reduced);
      // 等待系统地址时用户可能已撤权，不能继续回填或触发发布页补天气。
      await device.recheckIOSAccess(reduced: reduced);
    } else {
      position = await device.resolveAndroid();
      regeo = await _AmapReverseGeocoder(amapKey).resolve(position);
    }
    final resolved = ResolvedLocation(
      latitude: position.latitude,
      longitude: position.longitude,
      township: regeo.township,
      formattedAddress: regeo.formattedAddress,
      addressComponent: regeo.addressComponent,
    );
    _resolvedLocationCache[cacheKey] = _ResolvedLocationCacheEntry(
      location: resolved,
      expiresAt: DateTime.now().add(_resolvedLocationCacheTtl),
    );
    return resolved;
  }
}
