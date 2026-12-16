// 一个 Flutter 路由只持有一次 UIKit 呈现。原生层负责交互和退场，只有仍在
// 栈顶的原路由能接收结果；栈被清空、锁屏或路由被覆盖时取消而不是提交。
import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../core/services/ios_liquid_glass_platform.dart';

/// 只在明确能描述完整内容的场景提供原生版，不从业务 Widget 树猜测操作。
class IosSheet<T> {
  const IosSheet(this.configuration, this.decode);

  final Map<String, Object> configuration;
  final T? Function(Object?) decode;

  IosSheet<R> map<R>(R Function(T value) convert) =>
      IosSheet(configuration, (value) {
        final result = decode(value);
        return result == null ? null : convert(result);
      });
}

/// 透明路由仅维护 Navigator 的互斥、焦点和返回值。不能再叠加遮罩或转场。
Future<T?> presentIosSheet<T>({
  required NavigatorState navigator,
  required IosSheet<T> sheet,
  required Future<T?> Function() fallback,
  required RouteSettings? settings,
  required bool? requestFocus,
}) async {
  final response = await navigator.push(
    RawDialogRoute<({bool unavailable, T? value})>(
      settings: settings,
      requestFocus: requestFocus,
      barrierColor: Colors.transparent,
      barrierDismissible: false,
      transitionDuration: Duration.zero,
      pageBuilder: (context, _, _) => IosSystemModal(
        configuration: sheet.configuration,
        onComplete: (raw) {
          Navigator.pop(context, (
            unavailable: false,
            value: raw == null ? null : sheet.decode(raw),
          ));
        },
        onUnavailable: () =>
            Navigator.pop(context, (unavailable: true, value: null)),
      ),
    ),
  );
  if (response?.unavailable == true && navigator.mounted) return fallback();
  return response?.value;
}

class IosSystemModal extends StatefulWidget {
  const IosSystemModal({
    super.key,
    required this.configuration,
    required this.onComplete,
    this.onUnavailable,
    this.fallback,
  }) : assert((fallback == null) != (onUnavailable == null));

  final Map<String, Object> configuration;
  final ValueChanged<Object?> onComplete;
  final VoidCallback? onUnavailable;
  final Widget? fallback;

  @override
  State<IosSystemModal> createState() => _IosSystemModalState();
}

class _IosSystemModalState extends State<IosSystemModal> {
  static int _nextId = 0;
  final _id = ++_nextId;
  bool _waiting = false;
  bool _fallback = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _present());
  }

  Future<void> _present() async {
    if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
    _waiting = true;
    final reply = await IosLiquidGlassPlatform.presentModal({
      ...widget.configuration,
      'id': _id,
      'dark': Theme.of(context).brightness == Brightness.dark,
      'reduceMotion': ExpressiveMotion.reduceMotion(context),
    });
    if (!mounted || !_waiting || ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    _waiting = false;
    if (reply == null) {
      final unavailable = widget.onUnavailable;
      if (unavailable != null) {
        unavailable();
      } else {
        setState(() => _fallback = true);
      }
      return;
    }
    // 非可取消对话框（例如必须先确认的提示）退到后台时不能被静默跳过。
    final route = ModalRoute.of(context)!;
    if (widget.fallback != null &&
        !route.barrierDismissible &&
        reply['value'] == null) {
      setState(() => _fallback = true);
      return;
    }
    widget.onComplete(reply['value']);
    // 少数动作只更新状态而不 pop。不能把透明拦截层留在最上面。
    if (mounted && widget.fallback != null && route.isCurrent) {
      setState(() => _fallback = true);
    }
  }

  void _dismiss() {
    if (!_waiting) return;
    _waiting = false;
    unawaited(IosLiquidGlassPlatform.dismissModal(_id));
  }

  @override
  void dispose() {
    _dismiss();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_fallback) return widget.fallback!;
    final route = ModalRoute.of(context)!;
    if (!route.isCurrent) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || route.isCurrent) return;
        _dismiss();
        // 覆盖本路由的页面不能被延迟返回的按钮误关。
        if (route.isActive) route.navigator?.removeRoute(route);
      });
    }
    return const AbsorbPointer(child: SizedBox.expand());
  }
}
