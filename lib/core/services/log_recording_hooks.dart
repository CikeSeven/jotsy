// 录制期间旁听框架事件，保留原有错误处理和控制台行为。日志只取类型和
// 代码位置，不写原始调试输出、异常消息、绝对路径或路由参数。
import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'app_diagnostics.dart';
import 'app_platform.dart';
import 'input_diagnostics_format.dart';
import 'text_input_diagnostics.dart';

export 'input_diagnostics_format.dart' show diagnosticKeyEventLabel;

class LogRecordingHooks with WidgetsBindingObserver {
  LogRecordingHooks(this._write);

  final ValueChanged<String> _write;
  final _previousPrint = debugPrint;
  final _previousFlutter = FlutterError.onError;
  final _previousPlatform = PlatformDispatcher.instance.onError;
  bool? _keyboardVisible;
  StreamSubscription<dynamic>? _native;
  TextInputChannelDiagnostics? _textInput;
  bool _attached = false;
  static const _events = EventChannel('com.jotsy.diary/diagnostic_events');

  void attach() {
    _attached = true;
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addTimingsCallback(_frames);
    HardwareKeyboard.instance.addHandler(_onKeyEvent);
    _textInput = TextInputChannelDiagnostics(_write)..attach();
    // 测试中默认目标平台也是 Android，只有真机引擎才注册了原生通道。
    if (AppPlatform.isAndroid && Platform.isAndroid) {
      _native = _events.receiveBroadcastStream().listen(
        _android,
        onError: (Object error) =>
            _write('android failed ${diagnosticError(error)}'),
      );
    }
    debugPrint = _print;
    FlutterError.onError = _flutterError;
    PlatformDispatcher.instance.onError = _platformError;
  }

  void detach() {
    _attached = false;
    unawaited(_native?.cancel());
    _textInput?.detach();
    _textInput = null;
    HardwareKeyboard.instance.removeHandler(_onKeyEvent);
    WidgetsBinding.instance.removeTimingsCallback(_frames);
    WidgetsBinding.instance.removeObserver(this);
    if (debugPrint == _print) debugPrint = _previousPrint;
    if (FlutterError.onError == _flutterError) {
      FlutterError.onError = _previousFlutter;
    }
    final dispatcher = PlatformDispatcher.instance;
    if (dispatcher.onError == _platformError) {
      dispatcher.onError = _previousPlatform;
    }
  }

  void _android(dynamic data) {
    if (!_attached) return;
    final label = androidDiagnosticLabel(data);
    if (label != null) _write(label);
  }

  // 只旁听按键事件类型（白名单导航/编辑键），绝不消费事件或输出输入字符。
  bool _onKeyEvent(KeyEvent event) {
    if (!_attached) return false;
    final keyboard = HardwareKeyboard.instance;
    final label = diagnosticKeyEventLabel(
      event,
      shift: keyboard.isShiftPressed,
      control: keyboard.isControlPressed,
      alt: keyboard.isAltPressed,
      meta: keyboard.isMetaPressed,
    );
    if (label != null) _write(label);
    return false;
  }

  // 只报明显卡顿，不把屏幕每一帧都写到文件里。
  void _frames(List<FrameTiming> timings) {
    for (final frame in timings) {
      if (frame.totalSpan.inMilliseconds >= 100) {
        _write(
          'slowFrame total=${frame.totalSpan.inMilliseconds}ms build=${frame.buildDuration.inMilliseconds}ms raster=${frame.rasterDuration.inMilliseconds}ms',
        );
      }
    }
  }

  static final _source = RegExp(r'package:([a-zA-Z0-9_/]+\.dart:\d+:\d+)');

  String _locations(StackTrace? trace, int count) {
    if (trace == null) return '';
    return _source
        .allMatches(trace.toString())
        .map((m) => m[1]!)
        .where((s) => !s.contains('/log_recording_hooks.dart:'))
        .take(count)
        .join(' ');
  }

  void _print(String? message, {int? wrapWidth}) {
    if (_attached) {
      final label = diagnosticPrintLabel(message);
      _write('debug $label ${_locations(StackTrace.current, 1)}');
    }
    _previousPrint(message, wrapWidth: wrapWidth);
  }

  void _flutterError(FlutterErrorDetails details) {
    _write(
      'flutter ${diagnosticError(details.exception)} ${_locations(details.stack, 6)}',
    );
    _previousFlutter?.call(details);
  }

  bool _platformError(Object error, StackTrace trace) {
    _write('uncaught ${diagnosticError(error)} ${_locations(trace, 6)}');
    return _previousPlatform?.call(error, trace) ?? false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      _write('lifecycle ${state.name}');

  @override
  void didHaveMemoryPressure() => _write('memory pressure');

  @override
  void didChangeMetrics() {
    final visible = PlatformDispatcher.instance.views.any(
      (view) => view.viewInsets.bottom > 0,
    );
    if (visible == _keyboardVisible) return;
    _keyboardVisible = visible;
    _write('keyboard visible=$visible');
  }
}

String? androidDiagnosticLabel(Object? data) {
  if (data is! Map) return null;
  const allowed = {
    'sdk',
    'heapLimitMiB',
    'trimMemory',
    'lowMemory',
    'activityLaunch',
    'pause',
    'resume',
    'activityResult',
    'permissionDeniedCount',
  };
  final event = data['event'];
  final value = data['value'];
  if (event is String && allowed.contains(event)) {
    return 'android $event${value is int ? "=$value" : ""}';
  }
  return null;
}

// debugPrint 经常在冒号后插入整段异常（可能含正文、请求或凭据）。
// 仅匹配固定分类和已知错误类型，未知内容仅记录调用位置。
String diagnosticPrintLabel(String? message) {
  if (message == null) return 'message';
  final sample = message.length > 512 ? message.substring(0, 512) : message;
  const sources = {
    'LAN sync': 'lanSync',
    'LanSync': 'lanSync',
    'AI ': 'ai',
    'home widgets': 'homeWidgets',
    'AppLockPlatform': 'appLock',
    'HEIF': 'heif',
    'Notebook': 'notebook',
    'Comment image': 'commentImage',
    'TextProcessActionsService': 'textProcessing',
    'WebDAV': 'webDav',
  };
  final labels = <String>[];
  for (final entry in sources.entries) {
    if (sample.startsWith(entry.key)) {
      labels.add(entry.value);
      break;
    }
  }
  final prefix = sample.split(':').first;
  if (prefix.contains('failed')) labels.add('failed');
  for (final type in const [
    'SocketException',
    'TimeoutException',
    'FileSystemException',
    'SqliteException',
    'PlatformException',
    'FormatException',
    'HttpException',
    'StateError',
    'RangeError',
    'ArgumentError',
    'HandshakeException',
  ]) {
    if (sample.contains(type)) {
      labels.add(type);
      break;
    }
  }
  return labels.isEmpty ? 'message' : labels.join(' ');
}

class LogNavigationObserver extends NavigatorObserver {
  LogNavigationObserver(this.onChange);
  final void Function({required bool pushed, required bool page}) onChange;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      onChange(pushed: true, page: route is PageRoute);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      onChange(pushed: false, page: route is PageRoute);
}
