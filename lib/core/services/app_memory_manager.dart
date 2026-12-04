import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'app_platform.dart';

/// 内存回收强度档位。
///
/// - [background]：应用退到后台或桌面窗口最小化/隐藏后触发。释放可重建的
///   非活跃缓存与未挂载图像，尽量不打断当前在屏元素，减少切回时的闪屏；
/// - [pressure]：系统发出低内存压力信号（`didHaveMemoryPressure`、Android
///   `onTrimMemory`、iOS `didReceiveMemoryWarning`、macOS Memory Pressure
///   DispatchSource、Linux `GMemoryMonitor`）时立即触发。清空全部可重建
///   内存缓存、释放数据库页缓存并请求原生层回吐堆/工作集；
/// - [relocation]：桌面端切换/迁移数据目录重启容器时触发，彻底清空跨容器
///   进程级缓存与数据根路径缓存。
enum AppMemoryTrimLevel { background, pressure, relocation }

/// 可登记到 [AppMemoryManager] 的子系统回收回调。
typedef AppMemoryTrimmer = FutureOr<void> Function(AppMemoryTrimLevel level);

/// 跨平台统一内存管理器（进程级单例）。
///
/// 职责边界：
/// - 启动期按平台收紧 Flutter `ImageCache` 预算（手机 36 MiB / 150 张、
///   桌面 48 MiB / 200 张，代替引擎默认 100 MiB / 1000 张）；
/// - 统一承接 Dart 生命周期（退后台 / 桌面隐藏防抖）、系统内存压力以及原生
///   通道 `com.jotsy.diary/memory` 反向通知的 `onMemoryPressure`；
/// - 分层触发已登记的子系统回收回调（UI 缓存、数据库 `PRAGMA shrink_memory`、
///   闲置 Riverpod 查询预算、媒体与原生缓存等），并在回收后通知原生层执行
///   平台专属的内存归还（Linux `malloc_trim`、Windows `HeapCompact` /
///   工作集裁剪、Android 小组件位图 `LruCache` 清理、iOS / macOS `URLCache`
///   与 `malloc_zone_pressure_relief`）。
///
/// 设计约束：本类位于 `core/services/`，不直接依赖 `ui/` 或 `app/`；各层
/// 缓存通过 [registerTrimmer] 登记并在销毁时反注册。
class AppMemoryManager {
  AppMemoryManager._();

  static final AppMemoryManager instance = AppMemoryManager._();

  /// 与 Android / iOS / macOS / Linux / Windows 原生端约定的内存通道名。
  static const String channelName = 'com.jotsy.diary/memory';

  /// 手机端 ImageCache 字节上限（36 MiB，相比默认 100 MiB 降低 64 MiB 上限）。
  static const int mobileImageCacheMaxBytes = 36 * 1024 * 1024;

  /// 手机端 ImageCache 条目上限。
  static const int mobileImageCacheMaxCount = 150;

  /// 桌面端 ImageCache 字节上限（48 MiB，相比默认 100 MiB 降低 52 MiB 上限）。
  static const int desktopImageCacheMaxBytes = 48 * 1024 * 1024;

  /// 桌面端 ImageCache 条目上限。
  static const int desktopImageCacheMaxCount = 200;

  /// 桌面窗口隐藏 / 最小化后延迟触发回收的防抖时长，避免快速 Alt-Tab 抖动。
  static const Duration desktopBackgroundDebounce = Duration(seconds: 3);

  /// 重型任务（导出 / 备份 / 恢复 / 看图退出）完成后向原生归还堆页的防抖间隔。
  static const Duration _nativeTrimCooldown = Duration(seconds: 2);

  static const MethodChannel _channel = MethodChannel(channelName);

  final List<AppMemoryTrimmer> _trimmers = <AppMemoryTrimmer>[];
  bool _channelAttached = false;
  Timer? _backgroundDebounceTimer;
  DateTime? _lastNativeTrimAt;
  bool _trimming = false;
  AppMemoryTrimLevel? _pendingTrimLevel;
  bool _pendingNotifyNative = false;
  Completer<void>? _activeTrimDone;

  /// 启动期按当前平台配置 `ImageCache` 上限并挂载原生内存压力通道监听。
  void configure({bool attachNativeChannel = true}) {
    configureImageCache();
    if (attachNativeChannel) {
      attachChannel();
    }
  }

  /// 按当前平台设置 Flutter 全局 `ImageCache` 预算。
  void configureImageCache() {
    final cache = PaintingBinding.instance.imageCache;
    if (AppPlatform.isDesktop) {
      cache.maximumSize = desktopImageCacheMaxCount;
      cache.maximumSizeBytes = desktopImageCacheMaxBytes;
    } else {
      cache.maximumSize = mobileImageCacheMaxCount;
      cache.maximumSizeBytes = mobileImageCacheMaxBytes;
    }
  }

  /// 挂载原生 → Dart 的内存压力反向通道（幂等）。
  void attachChannel() {
    if (_channelAttached) return;
    _channelAttached = true;
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  Future<Object?> _handleNativeCall(MethodCall call) async {
    if (call.method == 'onMemoryPressure') {
      final raw = call.arguments is Map
          ? (call.arguments as Map)['level'] as String?
          : call.arguments as String?;
      final level = raw == 'background'
          ? AppMemoryTrimLevel.background
          : AppMemoryTrimLevel.pressure;
      await trim(level, notifyNative: true);
    }
    return null;
  }

  /// 登记回收回调；返回反注册函数（幂等）。
  VoidCallback registerTrimmer(AppMemoryTrimmer trimmer) {
    _trimmers.add(trimmer);
    var removed = false;
    return () {
      if (removed) return;
      removed = true;
      _trimmers.remove(trimmer);
    };
  }

  /// 响应 `WidgetsBindingObserver.didChangeAppLifecycleState`。
  ///
  /// - 移动端 `paused`：iOS 进入后台后很快冻结进程并进入 Jetsam 考核，Android
  ///   退到后台后同样可能随时触发 LMK，因此立即执行后台级回收；
  /// - 桌面端 `hidden` / `paused`：防抖 3 秒再回收，避免短促切换窗口清空热缓存；
  /// - `resumed`：取消尚未触发的防抖计时。
  void handleAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _backgroundDebounceTimer?.cancel();
        _backgroundDebounceTimer = null;
      case AppLifecycleState.paused:
        _backgroundDebounceTimer?.cancel();
        _backgroundDebounceTimer = null;
        if (AppPlatform.isMobile) {
          unawaited(trim(AppMemoryTrimLevel.background));
        } else {
          _scheduleDesktopBackgroundTrim();
        }
      case AppLifecycleState.hidden:
        if (AppPlatform.isDesktop) {
          _scheduleDesktopBackgroundTrim();
        }
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  void _scheduleDesktopBackgroundTrim() {
    _backgroundDebounceTimer?.cancel();
    _backgroundDebounceTimer = Timer(desktopBackgroundDebounce, () {
      _backgroundDebounceTimer = null;
      unawaited(trim(AppMemoryTrimLevel.background));
    });
  }

  /// 响应 `WidgetsBindingObserver.didHaveMemoryPressure`。
  void handleMemoryPressure() {
    _backgroundDebounceTimer?.cancel();
    _backgroundDebounceTimer = null;
    unawaited(trim(AppMemoryTrimLevel.pressure));
  }

  /// 执行一次分级内存回收，并按需通知原生层归还堆/缓存内存。
  ///
  /// 若当前正在等待异步回调完成期间又收到更高优先级的回收请求（例如后台回收尚未
  /// 结束时系统发来 `pressure` 低内存通知，或容器迁移触发 `relocation`），不会
  /// 丢弃新请求，而是记录最高档位并在本轮结束后立刻升级执行。
  Future<void> trim(
    AppMemoryTrimLevel level, {
    bool notifyNative = true,
  }) async {
    if (_trimming) {
      if (_pendingTrimLevel == null || level.index > _pendingTrimLevel!.index) {
        _pendingTrimLevel = level;
      }
      if (notifyNative) {
        _pendingNotifyNative = true;
      }
      await _activeTrimDone?.future;
      return;
    }
    _trimming = true;
    final done = Completer<void>();
    _activeTrimDone = done;
    var currentLevel = level;
    var currentNotifyNative = notifyNative;
    try {
      while (true) {
        await _runTrimOnce(currentLevel, notifyNative: currentNotifyNative);
        final next = _pendingTrimLevel;
        if (next == null) break;
        currentLevel = next;
        currentNotifyNative = _pendingNotifyNative;
        _pendingTrimLevel = null;
        _pendingNotifyNative = false;
      }
    } finally {
      _trimming = false;
      _pendingTrimLevel = null;
      _pendingNotifyNative = false;
      _activeTrimDone = null;
      done.complete();
    }
  }

  Future<void> _runTrimOnce(
    AppMemoryTrimLevel level, {
    required bool notifyNative,
  }) async {
    final imageCache = PaintingBinding.instance.imageCache;
    imageCache.clear();
    // 只有数据目录迁移重建容器（relocation）才清空 live 引用：
    // Flutter 的 `clearLiveImages()` 不会释放已挂载组件持有的纹理，反而会让
    // `ImageCache` 忘记仍在屏或仍在路由栈里的 `ImageStreamCompleter`。Android
    // 退后台时 `onTrimMemory(TRIM_MEMORY_UI_HIDDEN)` 会经引擎触发 `pressure`，
    // 若此处清掉 live 引用，切回后打开或关闭日记翻转 `TickerMode` 时，列表中的
    // `Image` 重新解析会缓存未命中、立刻置空画面闪白并从磁盘重复解码一份同图
    // （Flutter 自身的 `PaintingBinding.handleMemoryPressure` 也只调用 `clear()`）。
    if (level == AppMemoryTrimLevel.relocation) {
      imageCache.clearLiveImages();
    }
    final snapshot = List<AppMemoryTrimmer>.of(_trimmers, growable: false);
    final pending = <Future<void>>[];
    for (final trimmer in snapshot) {
      try {
        final result = trimmer(level);
        if (result is Future<void>) {
          pending.add(
            result.catchError((Object error) {
              debugPrint('AppMemoryManager trimmer failed ($level): $error');
            }),
          );
        }
      } catch (error) {
        debugPrint('AppMemoryManager trimmer failed ($level): $error');
      }
    }
    if (pending.isNotEmpty) {
      await Future.wait<void>(pending);
    }
    if (notifyNative) {
      await trimNativeMemory(level);
    }
  }

  /// 重型短暂任务（备份、恢复、导出、批量导入、大图预览关闭）完成后调用，
  /// 节流请求原生分配器把已释放的大块堆内存及时归还操作系统。
  ///
  /// 固定发送独立档位 `postWork`（而非 `background`）：Windows 端只执行
  /// `HeapCompact` 不裁剪前台工作集，iOS/macOS 不误清前台活跃 WebKit/URL 缓存，
  /// Android 不清空正在使用的小组件位图缓存，避免前台交互重新调页卡顿。
  Future<void> requestNativeTrimAfterHeavyWork() async {
    final now = DateTime.now();
    final last = _lastNativeTrimAt;
    if (last != null && now.difference(last) < _nativeTrimCooldown) {
      return;
    }
    _lastNativeTrimAt = now;
    await _invokeNativeTrim('postWork');
  }

  /// 调用平台原生通道归还空闲堆页 / 清理原生缓存；测试或未实现平台静默跳过。
  Future<void> trimNativeMemory(AppMemoryTrimLevel level) =>
      _invokeNativeTrim(level.name);

  Future<void> _invokeNativeTrim(String levelName) async {
    try {
      await _channel.invokeMethod<void>('trimMemory', <String, Object>{
        'level': levelName,
      });
    } on MissingPluginException {
      // 测试环境或未挂载通道时忽略。
    } on PlatformException catch (error) {
      debugPrint('Native trimMemory($levelName) failed: $error');
    } catch (_) {
      // 不因内存回收影响主流程。
    }
  }

  /// 测试用：清理防抖计时器与测试期状态（不注销应用级常驻回调，除非显式传入）。
  @visibleForTesting
  void debugReset({bool clearTrimmers = false}) {
    _backgroundDebounceTimer?.cancel();
    _backgroundDebounceTimer = null;
    _lastNativeTrimAt = null;
    _trimming = false;
    _pendingTrimLevel = null;
    _pendingNotifyNative = false;
    _activeTrimDone = null;
    if (clearTrimmers) {
      _trimmers.clear();
    }
  }
}
