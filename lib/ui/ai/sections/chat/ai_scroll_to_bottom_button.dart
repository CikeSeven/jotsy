// 对话页的“回到底部”按钮（DESIGN §5.29“消息”）：用户往上翻、列表不再贴底
// 跟随时，在悬浮输入栏正上方居中浮出一枚 36dp 的圆形按钮；点了平滑滚回最新
// 消息并重新跟随。生成中往上翻看旧内容时，靠它一步回到正在写的回答。
//
// - 显隐只听 [AiChatScrollController.followingListenable]，不随流式更新重建；
//   出现 / 消失为缩放 + 淡入（`ExpressiveMotion.fast`）。
// - 材质跟随小控件（[AppGlassComponent.controls]）：玻璃时经
//   [AppGlassSurface]（总是模糊 + 外侧投影）并由 [GlassReveal] 淡入淡出（禁止
//   把玻璃放进 FadeTransition/Opacity）；经典时为浮起表面色 + 微边框 + 柔影。

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../../app/theme/app_effects.dart';
import '../../../../app/theme/expressive_motion.dart';
import '../../../../app/theme/expressive_surfaces.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../app_surface/widgets/app_glass_scope.dart';
import '../../../app_surface/widgets/app_glass_surface.dart';
import '../../../widgets/floating_top_bar/floating_island.dart';
import '../../../widgets/glass/glass_reveal.dart';
import '../../widgets/ai_chat_scroll_controller.dart';

class AiScrollToBottomButton extends StatelessWidget {
  const AiScrollToBottomButton({super.key, required this.controller});

  static const double _size = 36;
  static const BorderRadius _radius = BorderRadius.all(
    Radius.circular(_size / 2),
  );

  final AiChatScrollController controller;

  Widget _buildContent(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    return Tooltip(
      message: l10n.aiChatScrollToBottom,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () => controller.scrollToBottom(
          duration: ExpressiveMotion.duration(
            context,
            ExpressiveMotion.standard,
          ),
          curve: ExpressiveMotion.effects,
        ),
        child: SizedBox.square(
          dimension: _size,
          child: Center(
            child: FaIcon(
              FontAwesomeIcons.arrowDown,
              size: 14,
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildButton(BuildContext context, {required bool glass}) {
    final content = Builder(builder: _buildContent);
    if (glass) {
      return AppGlassSurface(
        component: AppGlassComponent.controls,
        borderRadius: _radius,
        blur: AppGlassBlur.always,
        shadow: true,
        child: content,
      );
    }
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: const CircleBorder(),
        shadows: AppEffects.softShadow(colors),
      ),
      child: Material(
        color: FloatingIsland.classicFill(colors),
        shape: CircleBorder(side: ExpressiveSurfaces.cardBorderSide(colors)),
        clipBehavior: Clip.antiAlias,
        child: content,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final glass = AppGlass.of(context).isGlass(AppGlassComponent.controls);
    final duration = ExpressiveMotion.duration(context, ExpressiveMotion.fast);
    return ValueListenableBuilder<bool>(
      valueListenable: controller.followingListenable,
      builder: (BuildContext context, bool following, Widget? _) {
        final visible = !following;
        return TweenAnimationBuilder<double>(
          tween: Tween<double>(end: visible ? 1 : 0),
          duration: duration,
          curve: visible ? ExpressiveMotion.effects : ExpressiveMotion.exit,
          child: _buildButton(context, glass: glass),
          builder: (BuildContext context, double value, Widget? child) {
            // 完全隐藏时不挂载：省掉一块玻璃，也不在树上留无用按钮。
            if (value == 0) {
              return const SizedBox.shrink();
            }
            final faded = glass
                ? GlassReveal(progress: value, child: child!)
                : Opacity(opacity: value, child: child);
            return IgnorePointer(
              ignoring: !visible,
              child: Transform.scale(scale: 0.8 + 0.2 * value, child: faded),
            );
          },
        );
      },
    );
  }
}
