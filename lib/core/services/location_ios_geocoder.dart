part of 'location_resolver_service.dart';

/// 把系统地址映射为既有日记层级，只选取可展示字段。原始 placemark、
/// 错误详情和完整地址均不落盘，也不在系统失败时把坐标发给其他服务。
abstract final class _IosReverseGeocoder {
  static const _channel = MethodChannel('com.jotsy.diary/location_geocoder');

  static Future<_ReverseGeocodeResult> resolve(
    Position position, {
    required bool reduced,
  }) async {
    final Object? raw;
    try {
      // 原生 10 秒会取消编码；Dart 再兜底通道未完成的情况。
      raw = await _channel
          .invokeMethod<Object?>('reverseGeocode', {
            'latitude': position.latitude,
            'longitude': position.longitude,
          })
          .timeout(const Duration(seconds: 12));
    } on PlatformException catch (error) {
      throw LocationResolveException(
        type: switch (error.code) {
          'network' => LocationResolveErrorType.networkError,
          'no_address' => LocationResolveErrorType.parseError,
          'permission_denied' => LocationResolveErrorType.permissionDenied,
          _ => LocationResolveErrorType.unavailable,
        },
        message: 'System reverse geocoding failed.',
      );
    } on TimeoutException {
      throw const LocationResolveException(
        type: LocationResolveErrorType.networkError,
        message: 'System reverse geocoding timed out.',
      );
    }

    String? field(String key) {
      final value = raw is Map ? raw[key] : null;
      return value is String && value.trim().isNotEmpty ? value.trim() : null;
    }

    // 不同地区的市、县、区可能缺层或同名。确保最粗的城市层级也能
    // 生成非空标签，不能因系统只返回街道而清空用户手填的地点。
    final province = field('administrativeArea');
    final county = field('subAdministrativeArea');
    final area = field('subLocality');
    final city = field('locality') ?? county ?? province ?? area;
    if (city == null) {
      throw const LocationResolveException(
        type: LocationResolveErrorType.parseError,
        message: 'No usable system address components.',
      );
    }
    final district = county != null && county != city ? county : area;
    final township = area != district && area != city ? area : null;
    // 大致位置的中心点可能正好落在某户门口，不能当成用户的道路或门牌。
    final street = reduced ? null : field('thoroughfare');
    final number = field('subThoroughfare');
    return _ReverseGeocodeResult(
      township: township,
      addressComponent: {
        if (province != null) 'province': province,
        'city': city,
        if (district != null && district != city) 'district': district,
        if (township != null) 'township': township,
        if (street != null)
          'streetNumber': {
            'street': street,
            if (number != null) 'number': number,
          },
      },
    );
  }
}
