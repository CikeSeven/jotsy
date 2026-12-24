import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/text_input_diagnostics.dart';

class _FakeBinaryMessenger extends BinaryMessenger {
  final Map<String, MessageHandler> handlers = <String, MessageHandler>{};
  final List<(String channel, ByteData? message)> sent =
      <(String, ByteData?)>[];

  @override
  Future<void> handlePlatformMessage(
    String channel,
    ByteData? data,
    PlatformMessageResponseCallback? callback,
  ) async {
    final handler = handlers[channel];
    final reply = handler == null ? null : await handler(data);
    callback?.call(reply);
  }

  @override
  Future<ByteData?>? send(String channel, ByteData? message) async {
    sent.add((channel, message));
    return null;
  }

  @override
  void setMessageHandler(String channel, MessageHandler? handler) {
    if (handler == null) {
      handlers.remove(channel);
    } else {
      handlers[channel] = handler;
    }
  }
}

ByteData _encode(String method, [Object? arguments]) => SystemChannels
    .textInput
    .codec
    .encodeMethodCall(MethodCall(method, arguments));

void main() {
  test(
    'observes bidirectional flutter/textinput metadata without leaking text',
    () async {
      final delegate = _FakeBinaryMessenger();
      final messenger = DiagnosticBinaryMessenger(delegate);
      final forwardedIncoming = <ByteData?>[];
      messenger.setMessageHandler(SystemChannels.textInput.name, (data) async {
        forwardedIncoming.add(data);
        return null;
      });

      final events = <String>[];
      final diagnostics = TextInputChannelDiagnostics(events.add);

      // 未挂载录制时直接穿透，不产生日志。
      await messenger.send(
        SystemChannels.textInput.name,
        _encode('TextInput.show'),
      );
      expect(events, isEmpty);

      diagnostics.attach();
      addTearDown(diagnostics.detach);

      await messenger.send(
        SystemChannels.textInput.name,
        _encode('TextInput.setClient', <Object>[
          3,
          <String, Object?>{
            'inputType': <String, Object?>{'name': 'TextInputType.multiline'},
            'enableDeltaModel': false,
          },
        ]),
      );
      await messenger.send(
        SystemChannels.textInput.name,
        _encode('TextInput.show'),
      );
      // 重复 show 去重，高频几何调用跳过。
      await messenger.send(
        SystemChannels.textInput.name,
        _encode('TextInput.show'),
      );
      await messenger.send(
        SystemChannels.textInput.name,
        _encode('TextInput.setCaretRect', <String, Object?>{
          'x': 1,
          'y': 2,
          'width': 2,
          'height': 20,
        }),
      );
      await messenger.send(
        SystemChannels.textInput.name,
        _encode('TextInput.setEditingState', <String, Object?>{
          'text': ' diaryTxt',
          'selectionBase': 9,
          'selectionExtent': 9,
          'composingBase': -1,
          'composingExtent': -1,
        }),
      );

      final handler = delegate.handlers[SystemChannels.textInput.name]!;
      // 插入两个字符（如双引号）
      await handler(
        _encode('TextInputClient.updateEditingState', <Object>[
          3,
          <String, Object?>{
            'text': ' diaryTxt“”',
            'selectionBase': 11,
            'selectionExtent': 11,
            'composingBase': -1,
            'composingExtent': -1,
          },
        ]),
      );
      // 纯选区前移（同文不同光标），并含折叠组字区间
      await handler(
        _encode('TextInputClient.updateEditingState', <Object>[
          3,
          <String, Object?>{
            'text': ' diaryTxt“”',
            'selectionBase': 10,
            'selectionExtent': 10,
            'composingBase': 10,
            'composingExtent': 10,
          },
        ]),
      );
      // 模拟上游回写旧文本覆盖了未落盘的 +2
      await messenger.send(
        SystemChannels.textInput.name,
        _encode('TextInput.setEditingState', <String, Object?>{
          'text': ' diaryTxt',
          'selectionBase': 8,
          'selectionExtent': 8,
          'composingBase': -1,
          'composingExtent': -1,
        }),
      );
      // 替换文本
      await handler(
        _encode('TextInputClient.updateEditingState', <Object>[
          3,
          <String, Object?>{
            'text': ' secret123',
            'selectionBase': 10,
            'selectionExtent': 10,
            'composingBase': 1,
            'composingExtent': 10,
          },
        ]),
      );
      // 动作、选择器、浮动光标与私有命令（均不得泄露私有载荷）
      await handler(
        _encode('TextInputClient.performAction', <Object>[
          3,
          'TextInputAction.newline',
        ]),
      );
      await handler(
        _encode('TextInputClient.performAction', <Object>[
          3,
          'TextInputAction.secretVendorAction',
        ]),
      );
      await handler(
        _encode('TextInputClient.performSelectors', <Object>[
          3,
          <String>['deleteBackward:', 'secretSelector:'],
        ]),
      );
      await handler(
        _encode('TextInputClient.updateFloatingCursor', <Object>[
          3,
          'TextInputClient.FloatingCursorDragState.start',
          <String, Object?>{'X': 1.0, 'Y': 2.0},
        ]),
      );
      await handler(
        _encode('TextInputClient.updateFloatingCursor', <Object>[
          3,
          'TextInputClient.FloatingCursorDragState.update',
          <String, Object?>{'X': 2.0, 'Y': 2.0},
        ]),
      );
      await handler(
        _encode('TextInputClient.updateFloatingCursor', <Object>[
          3,
          'TextInputClient.FloatingCursorDragState.update',
          <String, Object?>{'X': 3.0, 'Y': 2.0},
        ]),
      );
      await handler(
        _encode('TextInputClient.updateFloatingCursor', <Object>[
          3,
          'TextInputClient.FloatingCursorDragState.end',
          <String, Object?>{'X': 3.0, 'Y': 2.0},
        ]),
      );
      await handler(
        _encode('TextInputClient.performPrivateCommand', <Object>[
          3,
          <String, Object?>{
            'action': 'com.vendor.secret_ime_cmd',
            'data': <String, Object?>{'text': 'secret-payload'},
          },
        ]),
      );
      await messenger.send(
        SystemChannels.textInput.name,
        _encode('TextInput.hide'),
      );
      await messenger.send(
        SystemChannels.textInput.name,
        _encode('TextInput.clearClient'),
      );

      expect(forwardedIncoming, hasLength(11));
      expect(
        events,
        containsAllInOrder(<String>[
          'ti send setClient id=3 type=multiline delta=false',
          'ti send show',
          'ti send setState len=9 sel=9:9 comp=-',
          'ti recv update id=3 len=9->11 d=+2@9 sel=11:11 comp=-',
          'ti recv update id=3 len=11 same sel=10:10 comp=10:10',
          'ti send setState len=11->9 d=-2@9 sel=8:8 comp=-',
          'ti recv update id=3 len=9->10 d=-8+9@1 sel=10:10 comp=1:10',
          'ti recv action id=3 action=newline',
          'ti recv action id=3 action=other',
          'ti recv selectors id=3 list=deleteBackward:,other',
          'ti recv floatingCursor id=3 state=start',
          'ti recv floatingCursor id=3 state=update',
          'ti recv floatingCursor id=3 state=end',
          'ti recv privateCmd id=3',
          'ti send hide',
          'ti send clearClient',
        ]),
      );
      // 重复 show 与重复 floatingCursor update 均已合并，几何消息已跳过。
      expect(events.where((e) => e == 'ti send show'), hasLength(1));
      expect(
        events.where((e) => e == 'ti recv floatingCursor id=3 state=update'),
        hasLength(1),
      );
      final joined = events.join('\n');
      expect(joined, isNot(contains('diaryTxt')));
      expect(joined, isNot(contains('secret')));
      expect(joined, isNot(contains('“')));
      expect(joined, isNot(contains('vendor')));
    },
  );

  test(
    'flags stale client updates without corrupting active diff baseline',
    () async {
      final delegate = _FakeBinaryMessenger();
      final messenger = DiagnosticBinaryMessenger(delegate);
      messenger.setMessageHandler(SystemChannels.textInput.name, (_) async {
        return null;
      });
      final events = <String>[];
      final diagnostics = TextInputChannelDiagnostics(events.add)..attach();
      addTearDown(diagnostics.detach);

      await messenger.send(
        SystemChannels.textInput.name,
        _encode('TextInput.setClient', <Object>[
          5,
          <String, Object?>{
            'inputType': <String, Object?>{'name': 'TextInputType.multiline'},
            'enableDeltaModel': false,
          },
        ]),
      );
      await messenger.send(
        SystemChannels.textInput.name,
        _encode('TextInput.setEditingState', <String, Object?>{
          'text': ' abc',
          'selectionBase': 4,
          'selectionExtent': 4,
          'composingBase': -1,
          'composingExtent': -1,
        }),
      );

      final handler = delegate.handlers[SystemChannels.textInput.name]!;
      // 旧连接 4 发来的陈旧编辑值不能污染连接 5 的基线。
      await handler(
        _encode('TextInputClient.updateEditingState', <Object>[
          4,
          <String, Object?>{
            'text': ' completely-different-old-paragraph',
            'selectionBase': 10,
            'selectionExtent': 10,
            'composingBase': -1,
            'composingExtent': -1,
          },
        ]),
      );
      await handler(
        _encode('TextInputClient.updateEditingState', <Object>[
          5,
          <String, Object?>{
            'text': ' abcde',
            'selectionBase': 6,
            'selectionExtent': 6,
            'composingBase': -1,
            'composingExtent': -1,
          },
        ]),
      );

      expect(
        events,
        containsAllInOrder(<String>[
          'ti recv update id=4 stale=true len=35 sel=10:10 comp=-',
          'ti recv update id=5 len=4->6 d=+2@4 sel=6:6 comp=-',
        ]),
      );
    },
  );

  test(
    'swallows malformed payloads and keeps non-textinput channels untouched',
    () async {
      final delegate = _FakeBinaryMessenger();
      final messenger = DiagnosticBinaryMessenger(delegate);
      var receivedTextInput = 0;
      var receivedOther = 0;
      messenger.setMessageHandler(SystemChannels.textInput.name, (_) async {
        receivedTextInput++;
        return null;
      });
      messenger.setMessageHandler('flutter/platform', (_) async {
        receivedOther++;
        return null;
      });

      final events = <String>[];
      final diagnostics = TextInputChannelDiagnostics(events.add)..attach();
      addTearDown(diagnostics.detach);

      final malformed = ByteData(3)..setUint8(0, 0xFF);
      await messenger.send(SystemChannels.textInput.name, malformed);
      await delegate.handlers[SystemChannels.textInput.name]!(malformed);
      await messenger.send('flutter/platform', malformed);
      await delegate.handlers['flutter/platform']!(malformed);

      expect(receivedTextInput, 1);
      expect(receivedOther, 1);
      expect(delegate.sent, hasLength(2));
      expect(events, isEmpty);
    },
  );
}
