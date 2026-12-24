// 录制期间旁听 flutter/textinput 双向原始通道消息，补齐上游防抖与回写盲区。
//
// 职责边界：
// - 输入：flutter/textinput 的平台入站与框架出站原始字节消息。
// - 输出：仅含连接 ID、文本长度、选区 / 组字偏移、增删长度与白名单动作名的日志行。
// - 副作用：未录制时直通零分配；录制期间仅在内存暂存同连接上一次文本用于算偏移差，
//   停止录制或断开连接时立即释放，绝不把正文、候选字或私有命令负载写入日志。
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// 安装可旁听 `flutter/textinput` 的 [WidgetsFlutterBinding]，未开启录制时零开销。
class DiagnosticWidgetsFlutterBinding extends WidgetsFlutterBinding {
  static DiagnosticWidgetsFlutterBinding? _instance;

  static WidgetsBinding ensureInitialized() {
    if (_instance != null) return _instance!;
    try {
      return WidgetsBinding.instance;
    } on FlutterError {
      DiagnosticWidgetsFlutterBinding();
      return _instance!;
    }
  }

  @override
  void initInstances() {
    super.initInstances();
    _instance = this;
  }

  @override
  BinaryMessenger createBinaryMessenger() =>
      DiagnosticBinaryMessenger(super.createBinaryMessenger());
}

/// 包装默认 [BinaryMessenger]，仅在激活诊断录制时旁听 `flutter/textinput` 通道。
class DiagnosticBinaryMessenger extends BinaryMessenger {
  DiagnosticBinaryMessenger(this._delegate);

  final BinaryMessenger _delegate;

  static String get _channel => SystemChannels.textInput.name;

  @override
  Future<void> handlePlatformMessage(
    String channel,
    ByteData? data,
    PlatformMessageResponseCallback? callback,
  ) async {
    ui.channelBuffers.push(
      channel,
      data,
      (ByteData? response) => callback?.call(response),
    );
  }

  @override
  Future<ByteData?>? send(String channel, ByteData? message) {
    if (channel == _channel) {
      TextInputChannelDiagnostics.active?.observeOutgoing(message);
    }
    return _delegate.send(channel, message);
  }

  @override
  void setMessageHandler(String channel, MessageHandler? handler) {
    if (channel != _channel || handler == null) {
      _delegate.setMessageHandler(channel, handler);
      return;
    }
    _delegate.setMessageHandler(channel, (ByteData? message) {
      TextInputChannelDiagnostics.active?.observeIncoming(message);
      return handler(message);
    });
  }
}

/// 解析 `flutter/textinput` 双向协议元数据，过滤正文内容与高频几何布局消息。
class TextInputChannelDiagnostics {
  TextInputChannelDiagnostics(this._write);

  static const _knownInputTypes = <String>{
    'text',
    'multiline',
    'number',
    'phone',
    'datetime',
    'emailAddress',
    'url',
    'visiblePassword',
    'name',
    'streetAddress',
    'none',
    'webSearch',
    'twitter',
  };

  static const _knownActions = <String>{
    'none',
    'unspecified',
    'done',
    'go',
    'search',
    'send',
    'next',
    'previous',
    'continueAction',
    'join',
    'route',
    'emergencyCall',
    'newline',
    'commitContent',
  };

  static const _knownSelectors = <String>{
    'deleteBackward:',
    'deleteForward:',
    'deleteWordBackward:',
    'deleteWordForward:',
    'insertNewline:',
    'insertTab:',
    'moveLeft:',
    'moveRight:',
    'moveUp:',
    'moveDown:',
  };

  static const _floatingStates = <String, String>{
    'TextInputClient.FloatingCursorDragState.start': 'start',
    'TextInputClient.FloatingCursorDragState.update': 'update',
    'TextInputClient.FloatingCursorDragState.end': 'end',
  };

  static TextInputChannelDiagnostics? _active;
  static TextInputChannelDiagnostics? get active => _active;

  final ValueChanged<String> _write;
  int? _clientId;
  String? _lastText;
  String? _lastFloatingState;
  bool _clientShown = false;

  void attach() => _active = this;

  void detach() {
    if (identical(_active, this)) _active = null;
    _reset();
  }

  void _reset() {
    _clientId = null;
    _lastText = null;
    _lastFloatingState = null;
    _clientShown = false;
  }

  void observeIncoming(ByteData? message) {
    if (message == null) return;
    try {
      final call = SystemChannels.textInput.codec.decodeMethodCall(message);
      _handleIncoming(call);
    } catch (_) {
      // 诊断旁听绝不干扰正常输入。
    }
  }

  void observeOutgoing(ByteData? message) {
    if (message == null) return;
    try {
      final call = SystemChannels.textInput.codec.decodeMethodCall(message);
      _handleOutgoing(call);
    } catch (_) {
      // 诊断旁听绝不干扰正常输入。
    }
  }

  void _handleIncoming(MethodCall call) {
    final args = call.arguments;
    switch (call.method) {
      case 'TextInputClient.updateEditingState':
        if (args is! List || args.length < 2 || args[1] is! Map) return;
        final id = _intOrNull(args[0]);
        final stale = _isStaleClient(id);
        final state = (args[1] as Map).cast<Object?, Object?>();
        final summary = _summarizeEditingState(state, updateBaseline: !stale);
        _write(
          'ti recv update${id != null ? " id=$id" : ""}'
          '${stale ? " stale=true" : ""} $summary',
        );
      case 'TextInputClient.updateEditingStateWithDeltas':
        if (args is! List || args.length < 2 || args[1] is! Map) return;
        final id = _intOrNull(args[0]);
        final encoded = args[1] as Map;
        final deltas = encoded['deltas'];
        final count = deltas is List ? deltas.length : 0;
        final parts = <String>[];
        if (deltas is List) {
          for (final item in deltas.take(4)) {
            if (item is Map) parts.add(_summarizeRawDelta(item));
          }
        }
        final detail = parts.isEmpty ? '' : ' ${parts.join(",")}';
        _write(
          'ti recv deltas${id != null ? " id=$id" : ""} count=$count$detail',
        );
      case 'TextInputClient.performAction':
        if (args is! List || args.length < 2) return;
        final id = _intOrNull(args[0]);
        final raw = args[1] is String ? args[1] as String : '';
        final short = raw.startsWith('TextInputAction.')
            ? raw.substring('TextInputAction.'.length)
            : raw;
        final action = _knownActions.contains(short) ? short : 'other';
        _write('ti recv action${id != null ? " id=$id" : ""} action=$action');
      case 'TextInputClient.performSelectors':
        if (args is! List || args.length < 2 || args[1] is! List) return;
        final id = _intOrNull(args[0]);
        final names = (args[1] as List)
            .map(
              (item) => item is String && _knownSelectors.contains(item)
                  ? item
                  : 'other',
            )
            .take(4)
            .join(',');
        _write('ti recv selectors${id != null ? " id=$id" : ""} list=$names');
      case 'TextInputClient.updateFloatingCursor':
        if (args is! List || args.length < 2) return;
        final id = _intOrNull(args[0]);
        final raw = args[1] is String ? args[1] as String : '';
        final state = _floatingStates[raw] ?? 'other';
        // 连续拖动会高频推送 update，合并同一阶段的重复帧，保留起止与首次移动。
        if (state == 'update' && _lastFloatingState == 'update') return;
        _lastFloatingState = state;
        _write(
          'ti recv floatingCursor${id != null ? " id=$id" : ""} state=$state',
        );
      case 'TextInputClient.onConnectionClosed':
        final id = args is List && args.isNotEmpty ? _intOrNull(args[0]) : null;
        _reset();
        _write('ti recv closed${id != null ? " id=$id" : ""}');
      case 'TextInputClient.requestExistingInputState':
        _write('ti recv requestState');
      case 'TextInputClient.performPrivateCommand':
        final id = args is List && args.isNotEmpty ? _intOrNull(args[0]) : null;
        _write('ti recv privateCmd${id != null ? " id=$id" : ""}');
    }
  }

  void _handleOutgoing(MethodCall call) {
    final args = call.arguments;
    switch (call.method) {
      case 'TextInput.setClient':
        _reset();
        final id = args is List && args.isNotEmpty ? _intOrNull(args[0]) : null;
        _clientId = id;
        String type = 'other';
        bool delta = false;
        if (args is List && args.length >= 2 && args[1] is Map) {
          final config = args[1] as Map;
          final inputType = config['inputType'];
          if (inputType is Map && inputType['name'] is String) {
            final raw = inputType['name'] as String;
            final short = raw.startsWith('TextInputType.')
                ? raw.substring('TextInputType.'.length)
                : raw;
            if (_knownInputTypes.contains(short)) type = short;
          }
          delta = config['enableDeltaModel'] == true;
        }
        _write(
          'ti send setClient${id != null ? " id=$id" : ""} type=$type delta=$delta',
        );
      case 'TextInput.clearClient':
        _reset();
        _write('ti send clearClient');
      case 'TextInput.setEditingState':
        if (args is! Map) return;
        final summary = _summarizeEditingState(args.cast<Object?, Object?>());
        _write('ti send setState $summary');
      case 'TextInput.show':
        if (_clientShown) return;
        _clientShown = true;
        _write('ti send show');
      case 'TextInput.hide':
        _clientShown = false;
        _write('ti send hide');
    }
  }

  bool _isStaleClient(int? id) =>
      _clientId != null && id != null && id != -1 && id != _clientId;

  String _summarizeEditingState(
    Map<Object?, Object?> state, {
    bool updateBaseline = true,
  }) {
    final text = state['text'] is String ? state['text']! as String : '';
    final base = _intOrNull(state['selectionBase']) ?? -1;
    final extent = _intOrNull(state['selectionExtent']) ?? -1;
    final cBase = _intOrNull(state['composingBase']) ?? -1;
    final cExtent = _intOrNull(state['composingExtent']) ?? -1;
    final previous = updateBaseline ? _lastText : null;
    if (updateBaseline) _lastText = text;

    final String textPart;
    if (previous == null) {
      textPart = 'len=${text.length}';
    } else if (previous == text) {
      textPart = 'len=${text.length} same';
    } else {
      final diff = _diffSpan(previous, text);
      final deltaText =
          '${diff.deleted > 0 ? "-${diff.deleted}" : ""}'
          '${diff.inserted > 0 ? "+${diff.inserted}" : ""}';
      textPart =
          'len=${previous.length}->${text.length} d=$deltaText@${diff.at}';
    }
    final comp = cBase >= 0 && cExtent >= 0 ? '$cBase:$cExtent' : '-';
    return '$textPart sel=$base:$extent comp=$comp';
  }

  String _summarizeRawDelta(Map<Object?, Object?> item) {
    final oldLen = item['oldText'] is String
        ? (item['oldText']! as String).length
        : 0;
    final deltaLen = item['deltaText'] is String
        ? (item['deltaText']! as String).length
        : 0;
    final start = _intOrNull(item['deltaStart']) ?? -1;
    final end = _intOrNull(item['deltaEnd']) ?? -1;
    final base = _intOrNull(item['selectionBase']) ?? -1;
    final extent = _intOrNull(item['selectionExtent']) ?? -1;
    final removed = start >= 0 && end >= start ? end - start : 0;
    final kind = deltaLen > 0 && removed > 0
        ? 'rep(-$removed+$deltaLen@$start:$end)'
        : deltaLen > 0
        ? 'ins(+$deltaLen@$start)'
        : removed > 0
        ? 'del(-$removed@$start:$end)'
        : 'non';
    return '$kind[old=$oldLen,sel=$base:$extent]';
  }

  static int? _intOrNull(Object? value) => value is int ? value : null;

  static ({int at, int deleted, int inserted}) _diffSpan(
    String before,
    String after,
  ) {
    var prefix = 0;
    final minLen = before.length < after.length ? before.length : after.length;
    while (prefix < minLen &&
        before.codeUnitAt(prefix) == after.codeUnitAt(prefix)) {
      prefix++;
    }
    var beforeEnd = before.length;
    var afterEnd = after.length;
    while (beforeEnd > prefix &&
        afterEnd > prefix &&
        before.codeUnitAt(beforeEnd - 1) == after.codeUnitAt(afterEnd - 1)) {
      beforeEnd--;
      afterEnd--;
    }
    return (
      at: prefix,
      deleted: beforeEnd - prefix,
      inserted: afterEnd - prefix,
    );
  }
}
