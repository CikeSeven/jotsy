part of 'location_resolver_service.dart';

/// 只负责设备前台授权与 WGS84 坐标，不依赖地址服务或 UI。
/// iOS 只取一次前台更新；Android 融合定位失败后再走系统定位，
/// 避免已安装但不可用的 Google 服务让整个定位流程直接失败。
class _DevicePositionResolver {
  _DevicePositionResolver() {
    if (AppPlatform.isIOS) {
      _lifecycle = AppLifecycleListener(onStateChange: _onStateChange);
      _onStateChange(WidgetsBinding.instance.lifecycleState);
    }
  }

  static const _lastKnownTimeout = Duration(seconds: 2);
  static const _lastKnownMaxAge = Duration(minutes: 5);
  static const _interrupted = LocationResolveException(
    type: LocationResolveErrorType.unavailable,
    message: 'Foreground location request interrupted.',
  );
  AppLifecycleListener? _lifecycle;
  final _cancelled = Completer<void>();

  void dispose() => _lifecycle?.dispose();

  void _onStateChange(AppLifecycleState? state) {
    // 授权框也会短暂进入 inactive；只有真正离开前台才作废本次请求。
    if (!_cancelled.isCompleted &&
        (state == AppLifecycleState.hidden ||
            state == AppLifecycleState.paused ||
            state == AppLifecycleState.detached)) {
      _cancelled.complete();
    }
  }

  // 单独限制每个通道调用，而不是给整个流程套 timeout：迟到的权限检查
  // 不能在用户离开或等待结束后，继续弹框、监听位置或命中地址缓存。
  Future<T> _wait<T>(
    Future<T> Function() start, {
    Duration timeout = const Duration(seconds: 5),
  }) {
    if (_cancelled.isCompleted) throw _interrupted;
    final pending = start();
    if (_lifecycle == null) return pending;
    return Future.any<T>([
      pending,
      _cancelled.future.then<T>((_) => throw _interrupted),
    ]).timeout(timeout);
  }

  Future<void> ensureAccess({required bool requestPermission}) async {
    if (!await _wait(Geolocator.isLocationServiceEnabled)) {
      throw const LocationResolveException(
        type: LocationResolveErrorType.serviceDisabled,
        message: 'System location services are disabled.',
      );
    }

    var permission = await _wait(Geolocator.checkPermission);
    if (requestPermission && permission == LocationPermission.denied) {
      permission = await _wait(
        Geolocator.requestPermission,
        timeout: const Duration(minutes: 2),
      );
    }
    if (permission == LocationPermission.deniedForever) {
      throw const LocationResolveException(
        type: LocationResolveErrorType.permissionDeniedForever,
        message: 'Location permission must be enabled in system settings.',
      );
    }
    // “仅使用期间”和“仅大致位置”都可用，不索要后台权限，
    // 也不把用户拒绝精确位置误判为拒绝全部位置权限。
    if (permission != LocationPermission.whileInUse &&
        permission != LocationPermission.always) {
      throw const LocationResolveException(
        type: LocationResolveErrorType.permissionDenied,
        message: 'Foreground location permission is not granted.',
      );
    }
  }

  Future<bool> isReduced() async =>
      await _wait(Geolocator.getLocationAccuracy) !=
      LocationAccuracyStatus.precise;

  Future<void> recheckIOSAccess({required bool reduced}) async {
    await ensureAccess(requestPermission: false);
    if (reduced != await isReduced()) {
      throw const LocationResolveException(
        type: LocationResolveErrorType.unavailable,
        message: 'Location accuracy authorization changed during the request.',
      );
    }
  }

  Future<Position> resolveIOS({required bool reduced}) async {
    // 锁定版本的 geolocator_apple 单次请求只在 Dart 端超时。用首个有效
    // 事件结束订阅，超时也取消原生监听；不复用切换精度前的 lastKnown。
    try {
      final updates = StreamIterator(
        Geolocator.getPositionStream(
          locationSettings: AppleSettings(
            accuracy: reduced
                ? LocationAccuracy.reduced
                : LocationAccuracy.high,
            allowBackgroundLocationUpdates: false,
          ),
        ).where(_isUsable),
      );
      try {
        if (await _wait(
          updates.moveNext,
          timeout: const Duration(seconds: 15),
        )) {
          return updates.current;
        }
        throw const LocationResolveException(
          type: LocationResolveErrorType.unavailable,
          message: 'Position stream ended without a usable position.',
        );
      } finally {
        // 首个有效值、超时和切后台都停止原生订阅，不能只丢弃迟到的值。
        await updates.cancel();
      }
    } catch (error) {
      // 取坐标期间失去授权时，应报告实际原因而不是笼统的超时。
      await ensureAccess(requestPermission: false);
      if (error is PermissionDeniedException ||
          error is LocationServiceDisabledException) {
        rethrow;
      }
      throw const LocationResolveException(
        type: LocationResolveErrorType.unavailable,
        message: 'No usable position from Core Location.',
      );
    }
  }

  Future<Position> resolveAndroid() async {
    final lastKnown = await _lastKnown(forceLocationManager: false);
    if (lastKnown != null) return lastKnown;

    try {
      return await _current(forceLocationManager: false);
    } catch (_) {
      // 请求途中可能撤权或关闭系统开关；先复查再决定是否重试，避免
      // 无意义地再等一次超时。复查不弹第二次授权框。
      await ensureAccess(requestPermission: false);
    }

    // 系统和 Google 融合定位的缓存相互独立；只用新鲜且合法的坐标兜底。
    final systemLastKnown = await _lastKnown(forceLocationManager: true);
    if (systemLastKnown != null) return systemLastKnown;
    try {
      return await _current(forceLocationManager: true);
    } catch (error) {
      await ensureAccess(requestPermission: false);
      throw LocationResolveException(
        type: error is PermissionDeniedException
            ? LocationResolveErrorType.permissionDenied
            : LocationResolveErrorType.unavailable,
        message: 'No usable position from either location provider.',
        cause: error,
      );
    }
  }

  static Future<Position> _current({required bool forceLocationManager}) async {
    // 使用插件自己的 timeLimit，超时会取消原生位置监听，而不是仅停止
    // Dart 等待。给系统 GPS 更长的首次搜星窗口，最多重试一次。
    final position = await Geolocator.getCurrentPosition(
      locationSettings: AndroidSettings(
        accuracy: LocationAccuracy.high,
        forceLocationManager: forceLocationManager,
        timeLimit: Duration(seconds: forceLocationManager ? 20 : 12),
      ),
    );
    if (!_isUsable(position)) {
      throw const LocationResolveException(
        type: LocationResolveErrorType.unavailable,
        message: 'Location provider returned invalid or stale coordinates.',
      );
    }
    return position;
  }

  static Future<Position?> _lastKnown({
    required bool forceLocationManager,
  }) async {
    try {
      final position = await Geolocator.getLastKnownPosition(
        forceAndroidLocationManager: forceLocationManager,
      ).timeout(_lastKnownTimeout);
      return position != null && _isUsable(position) ? position : null;
    } catch (_) {
      // 缓存读取失败不等于实时定位失败，也不能无限等一个失效的 provider。
      return null;
    }
  }

  static bool _isUsable(Position position) {
    final age = DateTime.now().difference(position.timestamp);
    return position.accuracy.isFinite &&
        position.accuracy >= 0 &&
        position.latitude.isFinite &&
        position.longitude.isFinite &&
        position.latitude.abs() <= 90 &&
        position.longitude.abs() <= 180 &&
        age >= const Duration(seconds: -30) &&
        age <= _lastKnownMaxAge;
  }
}
