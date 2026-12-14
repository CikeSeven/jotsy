// 录制期间旁听框架事件，保留原有错误处理和控制台行为。日志只取类型和
// 代码位置，不写原始调试输出、异常消息、绝对路径或路由参数。
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

class LogRecordingHooks with WidgetsBindingObserver {
  LogRecordingHooks(this._write);

  final ValueChanged<String> _write;
  final _previousPrint = debugPrint;
  final _previousFlutter = FlutterError.onError;
  final _previousPlatform = PlatformDispatcher.instance.onError;
  bool? _keyboardVisible;

  void attach() {
    WidgetsBinding.instance.addObserver(this);
    debugPrint = _print;
    FlutterError.onError = _flutterError;
    PlatformDispatcher.instance.onError = _platformError;
  }

  void detach() {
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
    _write('debug ${_locations(StackTrace.current, 1)}');
    _previousPrint(message, wrapWidth: wrapWidth);
  }

  void _flutterError(FlutterErrorDetails details) {
    _write(
      'flutter ${details.exception.runtimeType} ${_locations(details.stack, 6)}',
    );
    _previousFlutter?.call(details);
  }

  bool _platformError(Object error, StackTrace trace) {
    _write('uncaught ${error.runtimeType} ${_locations(trace, 6)}');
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
