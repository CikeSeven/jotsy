import 'dart:async';
import 'dart:isolate';

/// 在后台 isolate 中执行同步耗时任务，并流式把进度事件传回调用方 isolate。
///
/// 输入：[args] 为可跨 isolate 发送的参数，[compute] 为顶层或静态函数，执行
/// 期间可多次调用 `report(progress)` 上报进度；[onProgress] 为空时直接退回
/// [Isolate.run]，不额外创建端口。
/// 输出：任务返回值；若任务抛出异常或后台 isolate 意外退出，原样抛给调用方。
/// 副作用：创建并在任务结束时关闭临时 [ReceivePort]。
Future<R> runIsolateWithProgress<A, P, R>({
  required A args,
  required R Function(A args, void Function(P progress) report) compute,
  void Function(P progress)? onProgress,
  String? debugName,
}) {
  if (onProgress == null) {
    return Isolate.run(
      () => compute(args, _ignoreProgress),
      debugName: debugName,
    );
  }

  final messages = ReceivePort();
  final errors = ReceivePort();
  final exits = ReceivePort();
  final completer = Completer<R>();

  void closePorts() {
    messages.close();
    errors.close();
    exits.close();
  }

  messages.listen((Object? raw) {
    if (completer.isCompleted) return;
    if (raw is _IsolateProgressEvent) {
      onProgress(raw.progress as P);
      return;
    }
    if (raw is _IsolateSuccessEvent) {
      closePorts();
      completer.complete(raw.result as R);
      return;
    }
    if (raw is _IsolateErrorEvent) {
      closePorts();
      completer.completeError(raw.error, raw.stackTrace);
    }
  });

  // 兜底：若任务抛出的异常无法经 SendPort 序列化，或 worker 意外终止，
  // 通过 Isolate 的 onError / onExit 确保 Future 不会永久悬挂。
  errors.listen((Object? raw) {
    if (completer.isCompleted) return;
    closePorts();
    if (raw is List && raw.length == 2) {
      final error = StateError('${raw[0]}');
      final stack = raw[1] is String
          ? StackTrace.fromString(raw[1] as String)
          : StackTrace.current;
      completer.completeError(error, stack);
    } else {
      completer.completeError(StateError('$raw'));
    }
  });

  exits.listen((Object? _) {
    if (completer.isCompleted) return;
    closePorts();
    completer.completeError(
      StateError('Background isolate exited unexpectedly'),
    );
  });

  unawaited(
    Isolate.spawn<_IsolateTask<A, P, R>>(
      _runTaskInIsolate<A, P, R>,
      _IsolateTask<A, P, R>(
        args: args,
        compute: compute,
        sendPort: messages.sendPort,
      ),
      onError: errors.sendPort,
      onExit: exits.sendPort,
      debugName: debugName,
    ).then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {
        if (!completer.isCompleted) {
          closePorts();
          completer.completeError(error, stack);
        }
      },
    ),
  );

  return completer.future;
}

void _ignoreProgress(Object? _) {}

void _runTaskInIsolate<A, P, R>(_IsolateTask<A, P, R> task) {
  try {
    final result = task.compute(
      task.args,
      (P progress) => task.sendPort.send(_IsolateProgressEvent(progress)),
    );
    task.sendPort.send(_IsolateSuccessEvent(result));
  } catch (error, stack) {
    // 大多数业务异常（FormatException、JournalImportFormatException 等）可直接
    // 发送；若因携带不可发送字段导致 send 失败，退回 StateError 字符串保底。
    try {
      task.sendPort.send(_IsolateErrorEvent(error, stack));
    } catch (_) {
      task.sendPort.send(_IsolateErrorEvent(StateError('$error'), stack));
    }
  }
}

final class _IsolateTask<A, P, R> {
  const _IsolateTask({
    required this.args,
    required this.compute,
    required this.sendPort,
  });

  final A args;
  final R Function(A args, void Function(P progress) report) compute;
  final SendPort sendPort;
}

final class _IsolateProgressEvent {
  const _IsolateProgressEvent(this.progress);
  final Object? progress;
}

final class _IsolateSuccessEvent {
  const _IsolateSuccessEvent(this.result);
  final Object? result;
}

final class _IsolateErrorEvent {
  const _IsolateErrorEvent(this.error, this.stackTrace);
  final Object error;
  final StackTrace stackTrace;
}
