import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';

import '../../../core/services/app_platform.dart';
import '../../../core/services/file_open_service.dart';
import '../../diaries/controllers/diary_video_player_controller.dart';

/// 实况照片播放状态。
enum LivePhotoPlaybackPhase { idle, preparing, playing }

/// 创建实况视频播放器的工厂（测试可替换，不依赖原生平台通道）。
typedef LivePhotoVideoPlayerFactory =
    VideoPlayerController Function(String path);

/// 管理单张实况照片的“按住播放 / 点按播一次 / 松手淡回 / 切后台释放”状态机。
///
/// 职责边界：
/// - 输入：按需返回本地实况视频路径的 [resolveVideoPath] 回调（来自
///   `LivePhotoService.extractVideo` 或相册 `DayPhotoLibrary`）；
/// - 输出：[phase] / [isPlaying] / [muted] / [videoController]，状态变化经
///   [ChangeNotifier] 通知视图；
/// - 副作用：在支持内嵌播放的平台（[AppPlatform.supportsInlineVideo]）按需
///   持有单个 [VideoPlayerController]，播放前暂停应用内其他活跃视频并释放正文
///   视频租约；在不支持内嵌播放的桌面端（Linux / Windows）改为交给系统播放器
///   （[FileOpenService]）打开提取出的 MP4 文件。
///
/// 生命周期：
/// - 切到后台、翻页、滚出视口或宿主销毁时立即停止并释放原生播放器；
/// - 全局同一时刻只允许一张实况照片处于活跃播放态（[_active]）。
class LivePhotoPlaybackController extends ChangeNotifier
    with WidgetsBindingObserver {
  LivePhotoPlaybackController({
    required Future<String?> Function() resolveVideoPath,
    LivePhotoVideoPlayerFactory? playerFactory,
    FileOpenService fileOpenService = const FileOpenService(),
    bool initialMuted = false,
  }) : this._(
         resolveVideoPath: resolveVideoPath,
         playerFactory: playerFactory,
         fileOpenService: fileOpenService,
         initialMuted: initialMuted,
       );

  LivePhotoPlaybackController._({
    required this.resolveVideoPath,
    this.playerFactory,
    required this.fileOpenService,
    required bool initialMuted,
  }) : _muted = initialMuted {
    WidgetsBinding.instance.addObserver(this);
  }

  /// 测试用全局播放器工厂，非 null 时全应用实况播放器优先经它构造。
  @visibleForTesting
  static LivePhotoVideoPlayerFactory? debugPlayerFactory;

  /// 当前正在准备或播放中的实况控制器。
  static LivePhotoPlaybackController? _active;

  /// 当前持有底层原生播放器实例（含松手后暂停保留待复播的实例）的实况控制器；
  /// 与 [_active] 分开维护，确保切换另一张实况照片前先释放旧解码器。
  static LivePhotoPlaybackController? _playerOwner;

  /// 正在进行中的异步原生播放器销毁 Future，避免连续快速切图时抢跑创建新解码器。
  static Future<void>? _pendingDisposal;

  final Future<String?> Function() resolveVideoPath;
  final LivePhotoVideoPlayerFactory? playerFactory;
  final FileOpenService fileOpenService;

  late final Future<void> Function() _leaseReleaser = _releaseForLease;

  VideoPlayerController? _controller;
  String? _loadedVideoPath;
  LivePhotoPlaybackPhase _phase = LivePhotoPlaybackPhase.idle;
  bool _muted;
  bool _holding = false;
  bool _holdMode = true;
  bool _sawPlaybackStart = false;
  int _sessionId = 0;
  bool _disposed = false;

  LivePhotoPlaybackPhase get phase => _phase;
  bool get isPreparing => _phase == LivePhotoPlaybackPhase.preparing;
  bool get isPlaying => _phase == LivePhotoPlaybackPhase.playing;
  bool get isActive => _phase != LivePhotoPlaybackPhase.idle;
  bool get muted => _muted;

  /// 已初始化的底层播放器；未就绪或已释放时为 null。
  VideoPlayerController? get videoController {
    final vc = _controller;
    if (vc == null || !vc.value.isInitialized) return null;
    return vc;
  }

  /// 当前平台（或注入的播放器）是否支持应用内静音/有声控制。
  bool get supportsInlinePlayback => _canPlayInline;

  bool get _canPlayInline =>
      AppPlatform.supportsInlineVideo ||
      playerFactory != null ||
      debugPlayerFactory != null;

  /// 暂停当前应用内任何正在播放的实况照片；[releasePlayer] 为 true 时同时释放
  /// 已暂停但仍保留底层原生播放器的实况实例。
  static Future<void> stopActive({bool releasePlayer = false}) async {
    final active = _active;
    if (active != null) {
      await active.stop(releasePlayer: releasePlayer);
    }
    if (releasePlayer) {
      final owner = _playerOwner;
      if (owner != null && !identical(owner, active)) {
        await owner.stop(releasePlayer: true);
      }
    }
  }

  /// 开始播放实况内容。
  ///
  /// - [holdMode] 为 true（长按）：内嵌播放下松手（[endHold]）立刻停止并回到
  ///   静态图；不支持内嵌播放的桌面端长按识别即触发一次外部播放器打开，松手
  ///   不中止该次打开；
  /// - [holdMode] 为 false（点按角标）：播完一次后自动回到静态图。
  ///
  /// 返回 false 表示提取、初始化或外部打开失败（供调用方按需给出温和提示）；
  /// 用户在准备中途松手或取消时返回 true（正常取消不算失败）。
  Future<bool> play({bool holdMode = true}) async {
    if (_disposed) return true;
    final session = ++_sessionId;
    final inline = _canPlayInline;
    // 桌面端不支持内嵌播放，长按识别触发的是一次性外部打开，不应被松手取消。
    _holdMode = inline && holdMode;
    _holding = _holdMode;
    _sawPlaybackStart = false;

    final previous = _active;
    _active = this;

    // 不支持内嵌视频播放的桌面端（Linux / Windows）：提取后交给系统播放器。
    if (!inline) {
      if (previous != null && !identical(previous, this)) {
        unawaited(previous.stop(releasePlayer: false));
      }
      unawaited(DiaryVideoPlayerController.pauseActive());
      _setPhase(LivePhotoPlaybackPhase.preparing);
      try {
        final path = await resolveVideoPath();
        if (_disposed || session != _sessionId) return true;
        _setPhase(LivePhotoPlaybackPhase.idle);
        if (path == null || path.isEmpty) return false;
        final failure = await fileOpenService.open(path);
        return failure == null;
      } catch (error) {
        debugPrint('Live photo external playback failed: $error');
        if (!_disposed && session == _sessionId) {
          _setPhase(LivePhotoPlaybackPhase.idle);
        }
        return false;
      } finally {
        if (identical(_active, this) && session == _sessionId) _active = null;
      }
    }

    _setPhase(LivePhotoPlaybackPhase.preparing);
    // 等待前一个活跃或暂停保活的实况播放器，以及正文视频租约彻底释放原生
    // 解码器后再新建或启动实况播放器，避免 Android MediaCodec 硬件槽位冲突。
    final previousOwner = _playerOwner;
    if (previous != null && !identical(previous, this)) {
      await previous.stop(releasePlayer: true);
    }
    if (previousOwner != null &&
        !identical(previousOwner, this) &&
        !identical(previousOwner, previous)) {
      await previousOwner.stop(releasePlayer: true);
    }
    await DiaryVideoPlayerController.pauseActive();
    await DiaryVideoPlayerController.acquireInlineLease(_leaseReleaser);
    await _pendingDisposal;
    if (_isCancelled(session)) {
      _releaseLeaseIfNoPlayer();
      _resetIfCurrent(session);
      return true;
    }

    // 已持有就绪的播放器时立刻复播，零初始化延迟。
    final existing = _controller;
    if (existing != null &&
        existing.value.isInitialized &&
        !existing.value.hasError) {
      return _startExisting(existing, session);
    }

    VideoPlayerController? created;
    VideoPlayerController? attached;
    try {
      final path = await resolveVideoPath();
      if (_isCancelled(session)) {
        _releaseLeaseIfNoPlayer();
        _resetIfCurrent(session);
        return true;
      }
      if (path == null || path.isEmpty) {
        _releaseLeaseIfNoPlayer();
        _resetIfCurrent(session);
        return false;
      }
      // 提取期间若已有失效旧实例或其他媒体抢占租约，新建播放器前先等它们释放。
      if (_controller != null) {
        await _detachController(disposeController: true);
      }
      final currentOwner = _playerOwner;
      if (currentOwner != null && !identical(currentOwner, this)) {
        await currentOwner.stop(releasePlayer: true);
      }
      await DiaryVideoPlayerController.acquireInlineLease(_leaseReleaser);
      await _pendingDisposal;
      if (_isCancelled(session)) {
        _releaseLeaseIfNoPlayer();
        _resetIfCurrent(session);
        return true;
      }
      created = _createController(path);
      await created.initialize();
      if (_isCancelled(session)) {
        await _disposeSafely(created);
        created = null;
        _releaseLeaseIfNoPlayer();
        _resetIfCurrent(session);
        return true;
      }
      await created.setLooping(false);
      await created.setVolume(_muted ? 0.0 : 1.0);
      if (_isCancelled(session)) {
        await _disposeSafely(created);
        created = null;
        _releaseLeaseIfNoPlayer();
        _resetIfCurrent(session);
        return true;
      }
      final ready = created;
      created = null;
      attached = ready;
      _controller = ready;
      _playerOwner = this;
      _loadedVideoPath = path;
      ready.addListener(_onPlayerValueChanged);
      _setPhase(LivePhotoPlaybackPhase.playing);
      await ready.play();
      if (_isCancelled(session)) {
        if (identical(_controller, ready) && ready.value.isPlaying) {
          try {
            await ready.pause();
          } catch (_) {}
        }
        _resetIfCurrent(session);
        return true;
      }
      return true;
    } catch (error) {
      debugPrint('Live photo playback failed: $error');
      if (created != null) {
        await _disposeSafely(created);
      } else if (attached != null && identical(_controller, attached)) {
        await _detachController(disposeController: true);
      }
      _releaseLeaseIfNoPlayer();
      _resetIfCurrent(session);
      return false;
    }
  }

  Future<void> _releaseForLease() => stop(releasePlayer: true);

  void _releaseLeaseIfNoPlayer() {
    if (_controller == null) {
      if (identical(_playerOwner, this)) _playerOwner = null;
      DiaryVideoPlayerController.detachInlineLease(_leaseReleaser);
    }
  }

  bool _isCancelled(int session) =>
      _disposed || session != _sessionId || (_holdMode && !_holding);

  static Future<void> _disposeSafely(
    VideoPlayerController vc, {
    bool trackPending = true,
  }) {
    final future = vc.dispose().catchError((Object error) {
      debugPrint('Live photo player disposal failed: $error');
    });
    if (trackPending) {
      final previous = _pendingDisposal;
      final combined = previous == null
          ? future
          : Future.wait<void>(<Future<void>>[previous, future]).then((_) {});
      _pendingDisposal = combined;
      unawaited(
        combined.whenComplete(() {
          if (identical(_pendingDisposal, combined)) {
            _pendingDisposal = null;
          }
        }),
      );
    }
    return future;
  }

  Future<bool> _startExisting(VideoPlayerController vc, int session) async {
    try {
      await vc.setVolume(_muted ? 0.0 : 1.0);
      await vc.seekTo(Duration.zero);
      if (_isCancelled(session)) {
        _resetIfCurrent(session);
        return true;
      }
      _setPhase(LivePhotoPlaybackPhase.playing);
      await vc.play();
      if (_isCancelled(session)) {
        if (identical(_controller, vc) && vc.value.isPlaying) {
          try {
            await vc.pause();
          } catch (_) {}
        }
        _resetIfCurrent(session);
        return true;
      }
      return true;
    } catch (error) {
      debugPrint('Live photo replay failed: $error');
      if (identical(_controller, vc)) {
        await _detachController(disposeController: true);
      }
      _resetIfCurrent(session);
      return false;
    }
  }

  /// 长按松手或手势取消时调用：内嵌长按模式下立即停止并淡回静态图；
  /// 桌面端外部播放器打开一旦触发不受松手影响。
  void endHold() {
    _holding = false;
    if (_canPlayInline && _holdMode && _phase != LivePhotoPlaybackPhase.idle) {
      unawaited(stop(releasePlayer: false));
    }
  }

  /// 停止当前实况播放；[releasePlayer] 为 true 时同时销毁底层原生播放器。
  Future<void> stop({bool releasePlayer = false}) async {
    _sessionId++;
    _holding = false;
    _sawPlaybackStart = false;
    if (identical(_active, this)) _active = null;
    if (releasePlayer) {
      await _detachController(disposeController: true);
    } else {
      final vc = _controller;
      if (vc != null && vc.value.isInitialized && vc.value.isPlaying) {
        try {
          await vc.pause();
        } catch (_) {
          // 忽略暂停异常。
        }
      }
    }
    if (!_disposed) {
      _setPhase(LivePhotoPlaybackPhase.idle);
    }
  }

  /// 切换静音状态（立即同步到正在播放的播放器）。
  Future<void> toggleMute() => setMuted(!_muted);

  Future<void> setMuted(bool value) async {
    if (_muted == value || _disposed) return;
    _muted = value;
    final vc = _controller;
    if (vc != null && vc.value.isInitialized) {
      try {
        await vc.setVolume(_muted ? 0.0 : 1.0);
      } catch (_) {}
    }
    notifyListeners();
  }

  /// 已提取好的视频路径缓存（仅供诊断与复用判断）。
  String? get loadedVideoPath => _loadedVideoPath;

  VideoPlayerController _createController(String path) {
    final factory = playerFactory ?? debugPlayerFactory;
    if (factory != null) return factory(path);
    final uri = Uri.tryParse(path);
    if (uri != null && uri.scheme == 'content') {
      return VideoPlayerController.contentUri(uri);
    }
    return VideoPlayerController.file(
      uri?.scheme == 'file' ? File.fromUri(uri!) : File(path),
    );
  }

  void _onPlayerValueChanged() {
    final vc = _controller;
    if (_disposed || vc == null || _phase != LivePhotoPlaybackPhase.playing) {
      return;
    }
    final value = vc.value;
    if (value.hasError) {
      unawaited(stop(releasePlayer: true));
      return;
    }
    if (value.isPlaying) {
      _sawPlaybackStart = true;
    }
    final durationMs = value.duration.inMilliseconds;
    final positionMs = value.position.inMilliseconds;
    final reachedEnd =
        durationMs > 0 && positionMs >= durationMs - 50 && !value.isPlaying;
    final completed = value.isCompleted || (_sawPlaybackStart && reachedEnd);
    if (completed) {
      // 自然播完一次后平滑回到静态照片，不循环。
      unawaited(stop(releasePlayer: false));
    }
  }

  void _resetIfCurrent(int session) {
    if (_disposed || session != _sessionId) return;
    if (identical(_active, this)) _active = null;
    _setPhase(LivePhotoPlaybackPhase.idle);
  }

  void _setPhase(LivePhotoPlaybackPhase next) {
    if (_phase == next || _disposed) return;
    _phase = next;
    notifyListeners();
  }

  Future<void> _detachController({
    required bool disposeController,
    bool trackPending = true,
  }) {
    final vc = _controller;
    if (vc == null) {
      if (disposeController) {
        if (identical(_playerOwner, this)) _playerOwner = null;
        DiaryVideoPlayerController.detachInlineLease(_leaseReleaser);
      }
      return Future<void>.value();
    }
    vc.removeListener(_onPlayerValueChanged);
    _controller = null;
    _loadedVideoPath = null;
    if (identical(_playerOwner, this)) _playerOwner = null;
    if (!disposeController) return Future<void>.value();
    DiaryVideoPlayerController.detachInlineLease(_leaseReleaser);
    return _disposeSafely(vc, trackPending: trackPending);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      unawaited(stop(releasePlayer: true));
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _sessionId++;
    if (identical(_active, this)) _active = null;
    if (identical(_playerOwner, this)) _playerOwner = null;
    DiaryVideoPlayerController.detachInlineLease(_leaseReleaser);
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_detachController(disposeController: true, trackPending: false));
    super.dispose();
  }
}
