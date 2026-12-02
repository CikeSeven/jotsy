import 'dart:async';
import 'dart:isolate';

/// 在后台 isolate 中执行同步耗时任务，并流式把进度事件传回调用方 isolate。
///
/// 输入：[args] 为可跨 isolate 发送的参数，[compute] 为顶层或静态函数，执行
/// 期间可多次调用 `report(progress)` 上报进度；[onProgress] 为空时直接退回
/// [Isolate.run]，不额外创建端口。
/// 输出：任务返回值；中间进度经 [SendPort.send] 发送，最终结果经 [Isolate.exit]
/// 零拷贝转移（与 [Isolate.run] 相同），避免复制整份日记列表与正文结构。
/// 副作用：创建并在任务结束时关闭单个临时 [RawReceivePort]。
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

  final completer = Completer<R>();
  // 进度、最终结果、onError 与 onExit 共用同一端口（与 Dart SDK Isolate.run
  // 相同），借助单端口 FIFO 顺序保证所有中间进度都在 Isolate.exit 之前送达，
  // 且 exit 结果一定先于 onExit(null) 到达。
  final resultPort = RawReceivePort();
  resultPort.handler = (Object? response) {
    if (completer.isCompleted) return;
    if (response is _IsolateProgressEvent) {
      onProgress(response.progress as P);
      return;
    }
    resultPort.close();
    if (response == null) {
      // onExit 触发：worker 未经 Isolate.exit 发回结果就意外终止。
      completer.completeError(
        RemoteError('Computation ended without result', ''),
        StackTrace.empty,
      );
      return;
    }
    final list = response as List<Object?>;
    if (list.length == 2) {
      final remoteError = list[0];
      final remoteStack = list[1];
      if (remoteStack is StackTrace) {
        completer.completeError(remoteError!, remoteStack);
      } else {
        // onError 通道发来的未捕获异常（两端均为字符串）。
        final error = RemoteError('$remoteError', '$remoteStack');
        completer.completeError(error, error.stackTrace);
      }
      return;
    }
    assert(list.length == 1);
    completer.complete(list[0] as R);
  };

  try {
    unawaited(
      Isolate.spawn<_IsolateTask<A, P, R>>(
        _runTaskInIsolate<A, P, R>,
        _IsolateTask<A, P, R>(
          args: args,
          compute: compute,
          sendPort: resultPort.sendPort,
        ),
        onError: resultPort.sendPort,
        onExit: resultPort.sendPort,
        errorsAreFatal: true,
        debugName: debugName,
      ).then<void>(
        (_) {},
        onError: (Object error, StackTrace stack) {
          if (!completer.isCompleted) {
            resultPort.close();
            completer.completeError(error, stack);
          }
        },
      ),
    );
  } on Object {
    resultPort.close();
    rethrow;
  }

  return completer.future;
}

void _ignoreProgress(Object? _) {}

void _runTaskInIsolate<A, P, R>(_IsolateTask<A, P, R> task) {
  final R result;
  try {
    result = task.compute(
      task.args,
      (P progress) => task.sendPort.send(_IsolateProgressEvent(progress)),
    );
  } catch (error, stack) {
    // 优先通过 Isolate.exit 转移原业务异常；若异常含不可跨 isolate 传递的
    // 对象导致 exit 抛错，退回字符串形态的 StateError 保底。
    try {
      Isolate.exit(task.sendPort, _list2(error, stack));
    } catch (_) {
      Isolate.exit(task.sendPort, _list2(StateError('$error'), stack));
    }
  }
  // 放在 try 外，避免把结果对象不可发送的错误误当作业务异常吞掉；通过
  // Isolate.exit 零拷贝转移大对象（如整份日记解析结果），与 Isolate.run 一致。
  Isolate.exit(task.sendPort, _list1(result));
}

/// 单元素定长列表：区分正常结果（含 `null`）与 `onExit` 发送的裸 `null`。
List<Object?> _list1(Object? value) => List<Object?>.filled(1, value);

/// 双元素定长列表：与 `onError` 的 `[error, stack]` 协议对齐。
List<Object?> _list2(Object? value1, Object? value2) =>
    List<Object?>.filled(2, value1)..[1] = value2;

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
