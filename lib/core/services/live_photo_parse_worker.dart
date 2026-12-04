import 'dart:async';
import 'dart:isolate';

import 'live_photo_parser.dart';

/// 惰性复用的单后台 Isolate 实况探测工作器。
///
/// 职责边界：
/// - 输入：本地图片绝对路径；
/// - 输出：后台 Isolate 执行 [parseLivePhotoFileSync] 的结果；
/// - 副作用：首次请求时按需启动单个后台 Isolate，空闲 10 秒后由 worker 自身计时
///   关闭并退出（主 Isolate 不持有 Timer，避免干扰组件测试与空闲功耗）。
///
/// 为什么不每次探测都 `Isolate.run`：多图日记滚动时短时间内会探测几十上百张
/// 普通照片，反复创建与销毁 Isolate 会在移动端造成明显的 CPU 与内存抖动；
/// 复用单个 worker 将成本摊平到近零，并自动处理空闲退出与新请求竞态重放。
class LivePhotoParseWorker {
  Isolate? _isolate;
  SendPort? _sendPort;
  ReceivePort? _replyPort;
  ReceivePort? _exitPort;
  Future<SendPort?>? _starting;
  int _nextId = 0;
  final Map<int, ({String path, Completer<LivePhotoMetadata?> completer})>
  _inFlight = <int, ({String path, Completer<LivePhotoMetadata?> completer})>{};

  Future<LivePhotoMetadata?> parse(String path) async {
    final id = ++_nextId;
    final completer = Completer<LivePhotoMetadata?>();
    _inFlight[id] = (path: path, completer: completer);
    final port = await _ensurePort();
    if (completer.isCompleted) return completer.future;
    if (port == null) {
      _inFlight.remove(id);
      return parseLivePhotoFileSync(path);
    }
    port.send((id, path));
    return completer.future;
  }

  /// 空闲时立刻回收后台 Isolate（例如收到系统内存压力信号）。
  void shutdownIfIdle() {
    if (_inFlight.isEmpty) {
      shutdown();
    }
  }

  /// 立刻停止工作器并结束未完成的请求（测试重置用）。
  void shutdown() {
    final sendPort = _sendPort;
    final isolate = _isolate;
    final replyPort = _replyPort;
    final exitPort = _exitPort;
    _sendPort = null;
    _isolate = null;
    _starting = null;
    _replyPort = null;
    _exitPort = null;
    final dangling = _inFlight.values.toList(growable: false);
    _inFlight.clear();
    for (final pending in dangling) {
      if (!pending.completer.isCompleted) {
        pending.completer.complete(null);
      }
    }
    if (sendPort != null) {
      sendPort.send(null);
    } else {
      isolate?.kill(priority: Isolate.immediate);
    }
    replyPort?.close();
    exitPort?.close();
  }

  Future<SendPort?> _ensurePort() {
    final ready = _sendPort;
    if (ready != null) return Future<SendPort?>.value(ready);
    final starting = _starting;
    if (starting != null) return starting;
    return _starting = _spawn();
  }

  Future<SendPort?> _spawn() async {
    final replyPort = ReceivePort();
    final exitPort = ReceivePort();
    final handshake = Completer<SendPort?>();
    _replyPort = replyPort;
    _exitPort = exitPort;

    replyPort.listen((Object? message) {
      if (message is SendPort) {
        if (!handshake.isCompleted) {
          _sendPort = message;
          handshake.complete(message);
        }
        return;
      }
      if (message is (int, LivePhotoMetadata?)) {
        final (id, metadata) = message;
        final pending = _inFlight.remove(id);
        if (pending != null && !pending.completer.isCompleted) {
          pending.completer.complete(metadata);
        }
      }
    });

    exitPort.listen((Object? _) {
      if (!identical(_exitPort, exitPort)) return;
      _sendPort = null;
      _isolate = null;
      _starting = null;
      _replyPort = null;
      _exitPort = null;
      replyPort.close();
      exitPort.close();
      if (!handshake.isCompleted) {
        handshake.complete(null);
      }
      // 若恰逢空闲退出瞬间有新请求刚发出，立刻重启 worker 重放未完成的条目。
      if (_inFlight.isNotEmpty) {
        unawaited(_replayInFlight());
      }
    });

    try {
      _isolate = await Isolate.spawn<SendPort>(
        _livePhotoWorkerMain,
        replyPort.sendPort,
        onExit: exitPort.sendPort,
        debugName: 'live_photo_probe_worker',
      );
    } catch (_) {
      _sendPort = null;
      _isolate = null;
      _starting = null;
      _replyPort = null;
      _exitPort = null;
      replyPort.close();
      exitPort.close();
      if (!handshake.isCompleted) handshake.complete(null);
      return null;
    }

    final port = await handshake.future;
    if (identical(_replyPort, replyPort)) {
      _starting = null;
    }
    return port;
  }

  Future<void> _replayInFlight() async {
    final port = await _ensurePort();
    final snapshot = _inFlight.entries.toList(growable: false);
    for (final entry in snapshot) {
      if (entry.value.completer.isCompleted) continue;
      if (port == null) {
        _inFlight.remove(entry.key);
        entry.value.completer.complete(
          parseLivePhotoFileSync(entry.value.path),
        );
      } else {
        port.send((entry.key, entry.value.path));
      }
    }
  }
}

void _livePhotoWorkerMain(SendPort replyPort) {
  final commands = ReceivePort();
  Timer? idleTimer;
  void armIdle() {
    idleTimer?.cancel();
    idleTimer = Timer(const Duration(seconds: 10), commands.close);
  }

  replyPort.send(commands.sendPort);
  armIdle();
  commands.listen((Object? message) {
    if (message == null) {
      idleTimer?.cancel();
      commands.close();
      return;
    }
    if (message is (int, String)) {
      idleTimer?.cancel();
      final (id, path) = message;
      final metadata = parseLivePhotoFileSync(path);
      replyPort.send((id, metadata));
      armIdle();
    }
  });
}
