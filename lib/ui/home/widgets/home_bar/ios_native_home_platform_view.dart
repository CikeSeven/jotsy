// UIKit 首页控件共享的实例通道。原生端先读首帧快照，再接收字段差异。

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

class IosNativeHomePlatformView extends StatefulWidget {
  const IosNativeHomePlatformView({
    super.key,
    required this.viewType,
    required this.state,
    this.onNativeCall,
    this.gestureRecognizers = const {},
  });

  final String viewType;
  final Map<String, Object?> state;
  final ValueChanged<MethodCall>? onNativeCall;
  final Set<Factory<OneSequenceGestureRecognizer>> gestureRecognizers;

  @override
  State<IosNativeHomePlatformView> createState() =>
      _IosNativeHomePlatformViewState();
}

class _IosNativeHomePlatformViewState extends State<IosNativeHomePlatformView> {
  late final Map<String, Object?> _creationState = widget.state;
  late Map<String, Object?> _sentState = _creationState;
  MethodChannel? _channel;
  bool _updateScheduled = false;

  void _onPlatformViewCreated(int viewId) {
    final channel = MethodChannel('${widget.viewType}_$viewId');
    _channel = channel;
    if (widget.onNativeCall != null) {
      channel.setMethodCallHandler((call) async {
        if (mounted) widget.onNativeCall?.call(call);
      });
    }
    // 创建期间可能又有 Flutter 帧，补发到当前状态。
    _syncState();
  }

  @override
  void didUpdateWidget(IosNativeHomePlatformView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_channel == null || _updateScheduled) return;
    _updateScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _updateScheduled = false;
      if (mounted) _syncState();
    });
  }

  void _syncState() {
    final current = widget.state;
    final changes = <String, Object?>{
      for (final entry in current.entries)
        // 载荷只由可编码的值组成，对嵌套列表和映射比较内容。
        if (entry.value != _sentState[entry.key] &&
            jsonEncode(entry.value) != jsonEncode(_sentState[entry.key]))
          entry.key: entry.value,
    };
    if (changes.isEmpty) return;
    _sentState = current;
    unawaited(_sendChanges(_channel!, changes));
  }

  Future<void> _sendChanges(
    MethodChannel channel,
    Map<String, Object?> changes,
  ) async {
    try {
      await channel.invokeMethod<void>('updateState', changes);
    } catch (error, stack) {
      if (mounted && channel == _channel) {
        FlutterError.reportError(
          FlutterErrorDetails(exception: error, stack: stack),
        );
      }
    }
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => UiKitView(
    viewType: widget.viewType,
    creationParams: _creationState,
    creationParamsCodec: const StandardMessageCodec(),
    onPlatformViewCreated: _onPlatformViewCreated,
    hitTestBehavior: widget.onNativeCall == null
        ? PlatformViewHitTestBehavior.transparent
        : PlatformViewHitTestBehavior.opaque,
    gestureRecognizers: widget.gestureRecognizers,
  );
}

/// 保留玻璃外侧的绘制空间，仅在可交互轮廓内参加 Flutter 手势竞技场。
class IosNativeHomeHitRegion extends SingleChildRenderObjectWidget {
  const IosNativeHomeHitRegion({
    super.key,
    required this.contains,
    required super.child,
  });

  final bool Function(Offset position, Size size) contains;

  @override
  RenderProxyBox createRenderObject(BuildContext context) =>
      _RenderIosNativeHomeHitRegion(contains);

  @override
  void updateRenderObject(BuildContext context, RenderProxyBox renderObject) {
    (renderObject as _RenderIosNativeHomeHitRegion).contains = contains;
  }
}

class _RenderIosNativeHomeHitRegion extends RenderProxyBox {
  _RenderIosNativeHomeHitRegion(this.contains);

  bool Function(Offset position, Size size) contains;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      contains(position, size) && super.hitTest(result, position: position);
}
