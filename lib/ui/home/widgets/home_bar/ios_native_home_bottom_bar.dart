// 首页底栏的 UIKit 桥接。Flutter 拥有 Tab 和新建入口的状态，UIKit 负责绘制
// 和手势；每个 UiKitView 的状态与事件只经该实例的 MethodChannel 传递。

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' show Theme;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../../app/theme/expressive_motion.dart';
import '../../models/home_bar_style/home_bar_metrics.dart';
import '../../models/home_bar_style/home_bar_style_enums.dart';
import 'home_nav_bar.dart';
import 'ios_native_home_platform_view.dart';

part 'ios_native_home_bottom_bar_layout.dart';

@immutable
class IosNativeInlineActionSpec {
  const IosNativeInlineActionSpec({
    required this.visible,
    required this.visibleTabIds,
    required this.interactive,
    required this.label,
    required this.onPressed,
    this.onLongPress,
    this.longPressHint,
  });

  final bool visible;
  final List<String> visibleTabIds;
  final bool interactive;
  final String label;
  final VoidCallback onPressed;
  final VoidCallback? onLongPress;
  final String? longPressHint;

  // 回调由 Flutter 持有，重建时只比较原生可见的状态。
  Map<String, Object?> toMessage() => {
    'enabled': true,
    'visible': visible,
    'visibleTabIds': visibleTabIds,
    'interactive': interactive,
    'label': label,
    'hasLongPress': onLongPress != null,
    'longPressHint': longPressHint,
  };
}

class IosNativeHomeBottomBar extends StatelessWidget {
  const IosNativeHomeBottomBar({
    super.key,
    required this.slotExtent,
    required this.items,
    required this.selectedIndex,
    required this.onTap,
    required this.labelMode,
    required this.inlineAction,
    required this.hidden,
  });

  static const double nativeBarHeight = 62;
  static const double _topBleed = 16;

  /// 投影与系统选中透镜需要向上扩展的空间，计入 Scaffold 留给底栏的槽位。
  static const double viewHeight = nativeBarHeight + _topBleed;

  /// 整个原生视图包含底部安全区，几何仍从顶部开始计算。
  final double slotExtent;
  final List<BottomNavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onTap;
  final HomeBarLabelMode labelMode;
  final IosNativeInlineActionSpec? inlineAction;
  final bool hidden;

  static const _viewType = 'com.jotsy.diary/ios_native_tab_bar';
  // 外侧已按轮廓过滤。按下即交给 UIKit，避免 Flutter 等到松手或长按超时
  // 才放行触摸，打断系统的透镜拖选和原生长按。
  static final _gestures = <Factory<OneSequenceGestureRecognizer>>{
    Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new),
  };

  void _handleNativeCall(MethodCall call) {
    if (hidden) return;
    final action = inlineAction;
    switch (call.method) {
      case 'onTabTapped':
        final args = call.arguments;
        if (args is! Map) return;
        final index = args['index'];
        if (index is! int || index < 0 || index >= items.length) {
          return;
        }
        final id = args['id'];
        // Tab 集合刚被设置页改动时，丢弃按旧下标发来的事件。
        if (id != null && id != (items[index].id ?? '$index')) return;
        onTap(index);
      case 'onInlineCreateTap':
        if (action != null && action.visible && action.interactive) {
          action.onPressed();
        }
      case 'onInlineCreateLongPress':
        if (action != null && action.visible && action.interactive) {
          action.onLongPress?.call();
        }
      default:
        throw MissingPluginException(call.method);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: slotExtent,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final rtl = Directionality.of(context) == TextDirection.rtl;
          final action = inlineAction;
          final layout = _NativeBarLayout(
            constraints.maxWidth,
            items.length,
            actionVisible: action?.visible ?? false,
            rtl: rtl,
          );
          final theme = Theme.of(context);
          final state = <String, Object?>{
            'items': [
              for (final (index, item) in items.indexed)
                {
                  'id': item.id ?? '$index',
                  'label': item.label,
                  'sfSymbol': item.iosSymbolName,
                },
            ],
            'selectedIndex': selectedIndex,
            'brightness': theme.brightness.name,
            'accentColor': theme.colorScheme.primary.toARGB32(),
            'showLabels': labelMode != HomeBarLabelMode.never,
            'labelMode': labelMode.name,
            'reduceMotion': ExpressiveMotion.reduceMotion(context),
            'highContrast': MediaQuery.highContrastOf(context),
            'inlineAction': action?.toMessage(),
            'rtl': rtl,
            'layout': layout.toMessage(),
            // 预送两种几何。原生点按时可与选中透镜同帧起步，页面切换和
            // 待办多选仍由 Flutter 的 layout 和 inlineAction 决定最终状态。
            'alternateLayout': action == null
                ? null
                : _NativeBarLayout(
                    constraints.maxWidth,
                    items.length,
                    actionVisible: !action.visible,
                    rtl: rtl,
                  ).toMessage(),
            'animationDuration':
                ExpressiveMotion.standard.inMicroseconds /
                Duration.microsecondsPerSecond,
          };
          return IgnorePointer(
            ignoring: hidden,
            child: TweenAnimationBuilder<Rect?>(
              // 命中跟随胶囊的位移，避免切页时把当前还在玻璃外的空白交给平台视图。
              tween: RectTween(begin: layout.tab, end: layout.tab),
              duration: ExpressiveMotion.duration(context),
              curve: ExpressiveMotion.containerSpring,
              builder: (context, tab, child) => IosNativeHomeHitRegion(
                contains: (point, _) => layout.contains(
                  point,
                  tab: tab!,
                  actionInteractive: action?.interactive ?? false,
                ),
                child: child!,
              ),
              child: IosNativeHomePlatformView(
                viewType: _viewType,
                state: state,
                onNativeCall: _handleNativeCall,
                gestureRecognizers: _gestures,
              ),
            ),
          );
        },
      ),
    );
  }
}
