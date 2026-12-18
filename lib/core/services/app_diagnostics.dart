// 应用各模块共用的诊断出口。参数仅接受固定操作、枚举和计数；不把业务对象、
// 错误消息、URL 或用户数据序列化。纯 Dart 服务不依赖 Flutter 录制页面。
import 'dart:io';

enum DiagnosticOperation {
  saveDiaryDraft,
  createDiary,
  updateDiary,
  updateDiaryContent,
  archiveExport,
  archiveInspect,
  archiveRestore,
  diaryExport,
  importData,
  localFullBackup,
  localIncrementalBackup,
  localAutoBackup,
  localRestore,
  localVerify,
  localExport,
  cloudBackup,
  cloudDownload,
  cloudIncrementalBackup,
  cloudAutoBackup,
  cloudRestore,
  lanSync,
  aiGenerate,
  mediaImport,
  coverImport,
}

enum DbOperation {
  select,
  insert,
  update,
  delete,
  batch,
  custom,
  commit,
  rollback,
}

enum HttpService {
  ai,
  cloudBackup,
  webDav,
  cloudNotes,
  update,
  weather,
  geocoding,
  image,
  video,
}

class AppDiagnostics {
  AppDiagnostics(this._write);
  final void Function(String) _write;
  static AppDiagnostics? _active;
  static AppDiagnostics? get active => _active;
  int _sequence = 0;

  void attach() => _active = this;
  void detach() {
    if (identical(_active, this)) _active = null;
  }

  // 异步操作可能比录制活得更久，跨次录制不串入上一份日志的结果。
  void _emit(String line) {
    if (identical(this, _active)) _write(line);
  }

  DiagnosticSpan begin(DiagnosticOperation operation, {Enum? kind}) =>
      _begin('${operation.name}${kind == null ? "" : " kind=${kind.name}"}');

  DiagnosticSpan http(HttpService service, String method) {
    const verbs = {
      'GET',
      'HEAD',
      'PUT',
      'POST',
      'PATCH',
      'DELETE',
      'PROPFIND',
      'MKCOL',
      'MOVE',
      'COPY',
      'OPTIONS',
    };
    final verb = verbs.contains(method) ? method : 'OTHER';
    return _begin('http ${service.name} $verb');
  }

  DiagnosticSpan _begin(String action) {
    final id = '#${++_sequence} $action';
    _emit('$id start');
    return DiagnosticSpan._(this, id);
  }

  static Future<T> run<T>(
    DiagnosticOperation operation,
    Future<T> Function() body, {
    Enum? kind,
  }) {
    final log = _active;
    if (log == null) return body();
    return log.begin(operation, kind: kind).run(body);
  }

  // 只等到收到响应头，不读取或另行订阅响应流，保留原来的取消与超时行为。
  static Future<HttpClientResponse> request(
    HttpService service,
    String method,
    Future<HttpClientResponse> Function() send,
  ) {
    final span = _active?.http(service, method);
    if (span == null) return send();
    return span.run(send, status: (response) => response.statusCode);
  }

  Future<T> database<T>(
    DbOperation op,
    Future<T> Function() action, {
    String? table,
    int? batchSize,
  }) async {
    final timer = Stopwatch()..start();
    final name = 'db ${op.name}${table == null ? "" : " table=$table"}';
    try {
      final result = await action();
      final count = switch (op) {
        DbOperation.select => (result as List).length,
        DbOperation.update || DbOperation.delete => result as int,
        _ => null,
      };
      _emit(
        [
          name,
          '${timer.elapsedMicroseconds}us',
          if (count != null) 'rows=$count',
          if (batchSize != null) 'statements=$batchSize',
        ].join(' '),
      );
      return result;
    } catch (error) {
      _emit(
        '$name failed ${timer.elapsedMicroseconds}us error=${diagnosticError(error)}',
      );
      rethrow;
    }
  }

  void screen(Enum area) => _emit('screen ${area.name}');
  void tab(Enum tab) => _emit('tab ${tab.name}');
}

class DiagnosticSpan {
  DiagnosticSpan._(this._owner, this._id);
  final AppDiagnostics _owner;
  final String _id;
  final _clock = Stopwatch()..start();

  void stage(Enum value) {
    if (_clock.isRunning) {
      _owner._emit('$_id stage=${value.name} ${_clock.elapsedMilliseconds}ms');
    }
  }

  void finish({
    Object? error,
    Enum? failure,
    Enum? outcome,
    int? status,
    int? bytes,
  }) {
    if (!_clock.isRunning) return;
    _clock.stop();
    final result =
        error != null || failure != null || (status != null && status >= 400)
        ? 'failed'
        : outcome?.name ?? 'done';
    _owner._emit(
      [
        _id,
        result,
        '${_clock.elapsedMilliseconds}ms',
        if (status != null) 'status=$status',
        if (bytes != null) 'bytes=$bytes',
        if (failure != null) 'reason=${failure.name}',
        if (error != null) 'error=${diagnosticError(error)}',
      ].join(' '),
    );
  }

  Future<T> run<T>(Future<T> Function() body, {int Function(T)? status}) async {
    try {
      final value = await body();
      finish(status: status?.call(value));
      return value;
    } catch (error) {
      finish(error: error);
      rethrow;
    }
  }
}

String diagnosticError(Object error) {
  final code = switch (error) {
    FileSystemException e => e.osError?.errorCode,
    SocketException e => e.osError?.errorCode,
    OSError e => e.errorCode,
    _ => null,
  };
  return '${error.runtimeType}${code == null ? "" : " errno=$code"}';
}
