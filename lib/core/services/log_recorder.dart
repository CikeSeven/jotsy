// 进程内只有一次主动开启的诊断录制。文件边录边写，离开设置页不停止，
// 应用被系统终止时也能在下次启动找到已经写出的部分。
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;

import 'app_data_directory.dart';
import 'app_data_location.dart';
import 'app_diagnostics.dart';
import 'input_diagnostics_format.dart';
import 'log_recording_hooks.dart';

typedef RecordedLog = ({File file, DateTime started, int bytes});

typedef EditorResultCallback =
    void Function({
      required bool accepted,
      required int? caret,
      int? caretEnd,
      int? docLen,
      String? via,
    });

enum LogPhase { idle, starting, recording, saving, saved, failed }

class LogRecorder extends ChangeNotifier {
  LogRecorder({
    this._root,
    DateTime Function()? now,
    Timer Function(Duration, VoidCallback)? timer,
  }) : _now = now ?? DateTime.now,
       _timerFactory = timer ?? Timer.new;

  static final instance = LogRecorder();
  static const limit = Duration(minutes: 30);
  static final _name = RegExp(r'^jotsy-log-(\d{16,17})\.txt$');

  final Future<Directory> Function()? _root;
  final DateTime Function() _now;
  final Timer Function(Duration, VoidCallback) _timerFactory;
  final _watch = Stopwatch();
  late DateTime _started;
  late LogRecordingHooks _hooks;
  AppDiagnostics? _diagnostics;
  IOSink? _sink;
  Timer? _timer;
  String? _activePath;
  int _second = -1;
  int _lines = 0;
  int _databaseLines = 0;
  int _inputLines = 0;
  int _errors = 0;

  LogPhase _phase = LogPhase.idle;
  LogPhase get phase => _phase;
  bool get recording => _phase == LogPhase.recording;

  void _setPhase(LogPhase value) {
    _phase = value;
    notifyListeners();
  }

  Future<Directory> _directory() async {
    final root = _root;
    if (root == null) return diagnosticLogDirectory();
    return Directory(p.join((await root()).path, diagnosticLogsDirectoryName));
  }

  Future<List<RecordedLog>> history() async {
    final folder = await _directory();
    final records = <RecordedLog>[];
    if (!await folder.exists()) return records;
    await for (final file in folder.list(followLinks: false)) {
      if (file is! File || file.path == _activePath) continue;
      final match = _name.firstMatch(p.basename(file.path));
      if (match == null) continue;
      final stat = await file.stat();
      if (stat.type != FileSystemEntityType.file || stat.size == 0) continue;
      records.add((
        file: file,
        started: DateTime.fromMicrosecondsSinceEpoch(int.parse(match[1]!)),
        bytes: stat.size,
      ));
    }
    return records..sort((a, b) => b.started.compareTo(a.started));
  }

  // 单调时钟防止系统校时延长录制。手机深度休眠时单调时钟可能暂停，
  // 每次写入也核对实际时间，避免恢复后定时器尚未执行就写进超时事件。
  Duration get elapsed {
    final wall = _now().difference(_started);
    final monotonic = _watch.elapsed;
    final age = wall > monotonic ? wall : monotonic;
    return age > limit ? limit : age;
  }

  Future<void> start() async {
    if (recording || _phase == LogPhase.starting || _phase == LogPhase.saving) {
      return;
    }
    _setPhase(LogPhase.starting);
    try {
      final directory = await _directory();
      await directory.create(recursive: true);
      String version = 'unknown';
      try {
        final info = await PackageInfo.fromPlatform();
        version = '${info.version}+${info.buildNumber}';
      } on Exception {
        // 平台信息缺失不妨碍录制。
      }
      _started = _now();
      final file = File(
        p.join(
          directory.path,
          'jotsy-log-${_started.microsecondsSinceEpoch}.txt',
        ),
      );
      await file.create(exclusive: true);
      _activePath = file.path;
      await file.writeAsString(
        'Jotsy $version ${defaultTargetPlatform.name} '
        '${_started.toUtc().toIso8601String()}\n0ms start\n',
        flush: true,
      );
      final sink = _sink = file.openWrite(mode: FileMode.append);
      // 磁盘写满等错误可在 close 之前异步到达，避免漏报或关掉下一次录制。
      unawaited(
        sink.done.then<void>(
          (_) {},
          onError: (Object error) {
            if (identical(_sink, sink)) unawaited(_finish(failed: true));
          },
        ),
      );
      _watch
        ..reset()
        ..start();
      _second = -1;
      _hooks = LogRecordingHooks(_event);
      _hooks.attach();
      _diagnostics = AppDiagnostics(_event)..attach();
      _timer = _timerFactory(limit, () => _finish(timeout: true));
      _setPhase(LogPhase.recording);
    } catch (_) {
      final sink = _sink;
      _sink = null;
      if (sink != null) {
        _diagnostics?.detach();
        _hooks.detach();
        try {
          await sink.close();
        } on IOException {
          // 启动失败已由 failed 状态统一上报。
        }
      }
      _activePath = null;
      _setPhase(LogPhase.failed);
    }
  }

  void _event(String event) {
    if (!recording) return;
    final age = elapsed;
    if (age >= limit) {
      scheduleMicrotask(stop);
      return;
    }
    // 同一秒内若出现错误循环，标明限流，下一秒恢复记录。
    if (_second != age.inSeconds) {
      _second = age.inSeconds;
      _lines = _databaseLines = _inputLines = _errors = 0;
    }
    // 备份时密集的数据库操作与打字时的输入法明细各自独立限流，不挤掉业务进度与错误。
    final isError =
        event.startsWith('flutter ') ||
        event.startsWith('uncaught ') ||
        event.contains(' failed ');
    final isDatabase = !isError && event.startsWith('db ');
    final isInput = !isError && !isDatabase && _isInputEvent(event);
    final count = isError
        ? ++_errors
        : isDatabase
        ? ++_databaseLines
        : isInput
        ? ++_inputLines
        : ++_lines;
    final lineLimit = isError
        ? 16
        : isInput
        ? 160
        : 60;
    if (count <= lineLimit) {
      _sink!.writeln('${age.inMilliseconds}ms $event');
    } else if (count == lineLimit + 1) {
      final group = isError
          ? 'error'
          : isDatabase
          ? 'database'
          : isInput
          ? 'input'
          : 'event';
      _sink!.writeln('${age.inMilliseconds}ms $group limit reached');
    }
  }

  static bool _isInputEvent(String event) =>
      event.startsWith('ti ') ||
      event.startsWith('ime ') ||
      event.startsWith('key ') ||
      event.startsWith('editor ');

  void navigation({required bool pushed, required bool page}) {
    if (recording) {
      _event(
        'navigation ${pushed ? "push" : "pop"} ${page ? "page" : "overlay"}',
      );
    }
  }

  // 只读取变化类型、长度和偏移。绝不写入段落、候选字、节点 ID 或剪贴板。
  EditorResultCallback? editorDelta(
    TextEditingDelta delta,
    int? caret, {
    int? caretEnd,
    int? docLen,
  }) {
    if (!recording) return null;
    final session = _diagnostics;
    _event(
      formatEditorDeltaEvent(delta, caret, caretEnd: caretEnd, docLen: docLen),
    );
    // 异步拦截或粘贴可能跨越停止和下一次开始，只能回写接收输入的会话。
    return ({
      required bool accepted,
      required int? caret,
      int? caretEnd,
      int? docLen,
      String? via,
    }) {
      if (identical(session, _diagnostics)) {
        _event(
          formatEditorResultEvent(
            accepted: accepted,
            caret: caret,
            caretEnd: caretEnd,
            docLen: docLen,
            via: via,
          ),
        );
      }
    };
  }

  void editorResync({String? reason, int? oldLen, int? docLen, int? caret}) {
    if (recording) {
      _event(
        formatEditorResyncEvent(
          reason: reason,
          oldLen: oldLen,
          docLen: docLen,
          caret: caret,
        ),
      );
    }
  }

  void editorAction(TextInputAction action) {
    if (recording) _event('ime action ${action.name}');
  }

  void editorSelection({
    required String from,
    required String to,
    required String reason,
    int? docLen,
    bool noAttach = false,
    bool? imeShortcuts,
  }) {
    if (recording) {
      _event(
        formatEditorSelectionEvent(
          from: from,
          to: to,
          reason: reason,
          docLen: docLen,
          noAttach: noAttach,
          imeShortcuts: imeShortcuts,
        ),
      );
    }
  }

  void editorTransaction({
    required String summary,
    required String source,
    int? docLen,
  }) {
    if (recording) {
      _event(
        formatEditorTransactionEvent(
          summary: summary,
          source: source,
          docLen: docLen,
        ),
      );
    }
  }

  Future<void> stop() => _finish();

  Future<void> _finish({bool failed = false, bool timeout = false}) async {
    if (!recording) return;
    final age = timeout ? limit : elapsed;
    _timer?.cancel();
    _watch.stop();
    _diagnostics?.detach();
    _hooks.detach();
    final sink = _sink!;
    _sink = null;
    _setPhase(LogPhase.saving);
    try {
      if (!failed) {
        sink.writeln(
          '${age.inMilliseconds}ms stop ${age >= limit ? "timeout" : "manual"}',
        );
      }
      await sink.close();
    } catch (_) {
      failed = true;
    }
    _activePath = null;
    _setPhase(failed ? LogPhase.failed : LogPhase.saved);
  }
}
