// 对话页底部的悬浮输入栏（见 DESIGN §5.29 / §5.23）：
//
// - 28 圆角悬浮表面，叠加在消息流之上，严格按圆角裁切，圆角外侧透明，滚动经
//   过的消息与背景从圆角外侧自然透出：
//   - 玻璃材质（`AppGlassComponent.controls`）：经 [AppGlassSurface]（总是模糊
//     + 外侧投影 + `OnGlass` + 自定义底色前景兜底），聚焦时外缘前景描边平滑
//     补间到主色；
//   - 经典材质：亮色 `surfaceContainerLowest`、暗色 `surfaceContainerHigh` +
//     柔和外影 + `Material(clipBehavior: Clip.antiAlias)` 圆角裁切，聚焦时描边
//     补间到主色。
// - 自上而下：附图缩略图、说明行、已定制的范围/人设胶囊（`primaryContainer` 底 + ×）、
//   多行输入框（按状态切换占位提示：问点什么 / 接着问 / 可以先写下一个问题 / 确认后继续）、
//   底排操作条（左侧 40dp 旋转“＋”按钮 + 中间模型胶囊或进行中实时计时状态 +
//   右侧 44dp 发送 ⇄ 停止形变按钮）。
// - 极矮窗口或键盘弹起空间受限时，卡片内按 `reverse: true` 纵向滚动兜底，优先
//   保留底部操作排且绝不溢出；外包 [SnackBarClearanceArea] 让浮动提示条自动停在
//   输入卡片顶缘上方标准间隙处。
// - 发送 ⇄ 停止形变：发送为正圆（圆角 22），停止形变为圆角方（圆角 14，
//   `ExpressiveMotion.medium` + `spatial`），按压轻微缩放并轻震反馈。
// - 只随宽度重建（由外层 `WidthLayoutBuilder` 隔离，键盘升降不逐帧重建整页）。

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../../app/theme/app_effects.dart';
import '../../../../app/theme/expressive_motion.dart';
import '../../../../core/services/app_platform.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../app_surface/widgets/app_glass_scope.dart';
import '../../../app_surface/widgets/app_glass_surface.dart';
import '../../../app_surface/widgets/on_glass.dart';
import '../../../diaries/controllers/diary_comment_images_controller.dart';
import '../../../widgets/expressive_state_blend.dart';
import '../../../widgets/keyboard_visibility.dart';
import '../../../widgets/snack_bar_clearance.dart';
import '../../../widgets/text_selection_menu/app_text_context_menu.dart';
import '../settings/ai_preset_sheet.dart';
import 'ai_chat_composer_images.dart';

part 'ai_chat_composer_controls.dart';

class AiChatComposer extends StatefulWidget {
  const AiChatComposer({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.side,
    required this.busy,
    required this.enabled,
    required this.onSend,
    required this.onStop,
    this.hintText,
    this.contextChips = const <Widget>[],
    this.options = const <AiComposerOption>[],
    this.scopeSubmenu,
    this.model,
    this.statusIndicator,
    this.images,
    this.onPickImages,
    this.onTakePhoto,
    this.note,
  });

  final TextEditingController controller;
  final FocusNode focusNode;

  /// 左右留白（与消息列同宽）。
  final double side;
  final bool busy;
  final bool enabled;
  final VoidCallback onSend;
  final VoidCallback onStop;

  /// 上下文提示语；为 null 时使用默认“问点什么…”。
  final String? hintText;

  /// 这段对话改过的设置（范围、人设），显示在输入框上方；没改过时为空。
  final List<Widget> contextChips;

  /// “＋”菜单里附图之外的平铺几行（保留兼容）。
  final List<AiComposerOption> options;

  /// “＋”菜单里的“对话范围”级联二级菜单配置。
  final AiComposerScopeSubmenu? scopeSubmenu;

  /// 空闲时的“模型 · 思考”胶囊按钮；null 时不放。
  final Widget? model;

  /// 生成中 / 等待确认时替代模型胶囊展示的实时状态（独立子树，不牵连消息列表）。
  final Widget? statusIndicator;

  /// 这条消息的附图；null 时没有附图按钮。
  final DiaryCommentImagesController? images;
  final VoidCallback? onPickImages;

  /// 拍照；null 时没有“拍照”这一项。
  final VoidCallback? onTakePhoto;

  /// 缩略图下方的一行说明；null 时不显示。
  final Widget? note;

  @override
  State<AiChatComposer> createState() => _AiChatComposerState();
}

class _AiChatComposerState extends State<AiChatComposer> {
  bool _wasKeyboardVisible = false;

  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_onFocus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final keyboardVisible = KeyboardVisibility.of(context);
    // 软键盘从弹起回落至完全收起时释放焦点，避免收起键盘后光标仍在编辑框里
    // 闪烁或聚焦描边常亮；仅响应 true → false 下降沿，不影响桌面端、外接键盘
    // 以及切换输入法面板导致的键盘高度变化。
    if (_wasKeyboardVisible && !keyboardVisible && widget.focusNode.hasFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_wasKeyboardVisible && widget.focusNode.hasFocus) {
          widget.focusNode.unfocus();
        }
      });
    }
    _wasKeyboardVisible = keyboardVisible;
  }

  @override
  void didUpdateWidget(AiChatComposer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_onFocus);
      widget.focusNode.addListener(_onFocus);
    }
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_onFocus);
    super.dispose();
  }

  void _onFocus() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final middleWidget = widget.busy && widget.statusIndicator != null
        ? widget.statusIndicator
        : widget.model;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(widget.side, 6, widget.side, 12),
        child: SnackBarClearanceArea(
          child: _AiComposerSurface(
            focused: widget.focusNode.hasFocus,
            child: Builder(
              // 在表面内部取主题与 OnGlass：自定义玻璃底色触发前景兜底时，
              // 输入框文字、提示语与按钮能随之换用可读前景色。
              builder: (BuildContext context) {
                final theme = Theme.of(context);
                final colors = theme.colorScheme;
                final onGlass = OnGlass.of(context);
                Widget field = TextField(
                  controller: widget.controller,
                  focusNode: widget.focusNode,
                  enabled: widget.enabled,
                  minLines: 1,
                  maxLines: 6,
                  keyboardType: TextInputType.multiline,
                  textInputAction: TextInputAction.newline,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontSize: 15.5,
                    height: 1.45,
                  ),
                  decoration: InputDecoration(
                    hintText: widget.hintText ?? l10n.aiChatInputHint,
                    hintStyle: theme.textTheme.bodyLarge?.copyWith(
                      fontSize: 15.5,
                      color: colors.onSurfaceVariant.withValues(
                        alpha: onGlass ? 0.86 : 0.72,
                      ),
                    ),
                    filled: false,
                    isDense: true,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.fromLTRB(18, 14, 18, 6),
                  ),
                  contextMenuBuilder: appTextContextMenuBuilder,
                );
                if (AppPlatform.isDesktop) {
                  field = CallbackShortcuts(
                    bindings: <ShortcutActivator, VoidCallback>{
                      const SingleActivator(LogicalKeyboardKey.enter):
                          widget.onSend,
                      const SingleActivator(LogicalKeyboardKey.numpadEnter):
                          widget.onSend,
                    },
                    child: field,
                  );
                }

                return SingleChildScrollView(
                  // 极矮屏幕或键盘收紧可用高度时，优先保证底排动作可见、输入内容可滚。
                  reverse: true,
                  primary: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      if (widget.images case final images?)
                        AiComposerImageStrip(images: images),
                      ?widget.note,
                      AnimatedSize(
                        duration: ExpressiveMotion.duration(
                          context,
                          ExpressiveMotion.fast,
                        ),
                        curve: ExpressiveMotion.spatial,
                        alignment: Alignment.topCenter,
                        child: widget.contextChips.isEmpty
                            ? const SizedBox(width: double.infinity)
                            : Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  14,
                                  12,
                                  14,
                                  0,
                                ),
                                child: Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: TextFieldTapRegion(
                                    child: Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: widget.contextChips,
                                    ),
                                  ),
                                ),
                              ),
                      ),
                      field,
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: <Widget>[
                            if ((widget.images, widget.onPickImages) case (
                              final images?,
                              final onPick?,
                            )) ...<Widget>[
                              TextFieldTapRegion(
                                child: AiComposerAttachButton(
                                  images: images,
                                  enabled: widget.enabled,
                                  onPick: onPick,
                                  onTakePhoto: widget.onTakePhoto,
                                  options: widget.options,
                                  scopeSubmenu: widget.scopeSubmenu,
                                ),
                              ),
                              const SizedBox(width: 4),
                            ],
                            Expanded(
                              child: Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: middleWidget == null
                                    ? null
                                    : TextFieldTapRegion(child: middleWidget),
                              ),
                            ),
                            const SizedBox(width: 8),
                            TextFieldTapRegion(
                              child: _SendMorphButton(
                                controller: widget.controller,
                                images: widget.images,
                                busy: widget.busy,
                                enabled: widget.enabled,
                                onSend: widget.onSend,
                                onStop: widget.onStop,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// 输入栏 28 圆角悬浮外壳：玻璃材质走 [AppGlassSurface]（仅圆角内部模糊，
/// 外侧投影不穿透半透明底），经典材质走 `Material(clipBehavior: Clip.antiAlias)`
/// 严格裁切圆角并带语义柔影；两种材质都通过恒定树结构平滑补间聚焦描边，
/// 避免获得/失去焦点时子树重新挂载。
class _AiComposerSurface extends StatelessWidget {
  const _AiComposerSurface({required this.focused, required this.child});

  static const BorderRadius _radius = BorderRadius.all(Radius.circular(28));

  final bool focused;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final glass = AppGlass.of(context).isGlass(AppGlassComponent.controls);
    if (glass) {
      return ExpressiveStateBlend(
        active: focused,
        child: AppGlassSurface(
          component: AppGlassComponent.controls,
          borderRadius: _radius,
          blur: AppGlassBlur.always,
          shadow: true,
          child: child,
        ),
        builder: (BuildContext context, double t, Widget? surface) =>
            DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: t <= 0
                  ? const BoxDecoration()
                  : BoxDecoration(
                      borderRadius: _radius,
                      border: Border.all(
                        color: colors.primary.withValues(alpha: 0.55 * t),
                        width: 1.2,
                      ),
                    ),
              child: surface,
            ),
      );
    }

    final isLight = theme.brightness == Brightness.light;
    final fill = isLight
        ? colors.surfaceContainerLowest
        : colors.surfaceContainerHigh;
    final idle = colors.outlineVariant.withValues(alpha: isLight ? 0.55 : 0.45);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: _radius,
        boxShadow: AppEffects.softShadow(colors),
      ),
      child: ExpressiveStateBlend(
        active: focused,
        child: child,
        builder: (BuildContext context, double t, Widget? content) => Material(
          color: fill,
          shape: RoundedRectangleBorder(
            borderRadius: _radius,
            side: BorderSide(
              color: Color.lerp(
                idle,
                colors.primary.withValues(alpha: 0.55),
                t,
              )!,
              width: 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: content,
        ),
      ),
    );
  }
}

/// 44dp 发送 ⇄ 停止形变按钮（设计稿 09 #2）：
/// 正圆（圆角 22）平滑形变为圆角方（圆角 14），按压轻缩并轻震。
class _SendMorphButton extends StatefulWidget {
  const _SendMorphButton({
    required this.controller,
    required this.images,
    required this.busy,
    required this.enabled,
    required this.onSend,
    required this.onStop,
  });

  final TextEditingController controller;
  final DiaryCommentImagesController? images;
  final bool busy;
  final bool enabled;
  final VoidCallback onSend;
  final VoidCallback onStop;

  @override
  State<_SendMorphButton> createState() => _SendMorphButtonState();
}

class _SendMorphButtonState extends State<_SendMorphButton> {
  bool _pressed = false;

  void _fire(VoidCallback action) {
    unawaited(HapticFeedback.lightImpact());
    action();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final duration = ExpressiveMotion.duration(
      context,
      ExpressiveMotion.medium,
    );
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable?>[
        widget.controller,
        widget.images,
      ]),
      builder: (context, _) {
        final images = widget.images;
        final hasImages = images != null && images.images.isNotEmpty;
        final copying = images != null && images.isBusy;
        final ready =
            widget.enabled &&
            !copying &&
            (widget.controller.text.trim().isNotEmpty || hasImages);
        final interactive = widget.busy || ready;

        final onGlass = OnGlass.of(context);
        final well = onGlass
            ? OnGlass.wellColor(colors)
            : colors.surfaceContainerHighest;
        final bg = widget.busy
            ? well
            : ready
            ? colors.primary
            : onGlass
            ? well
            : colors.surfaceContainerHighest.withValues(alpha: 0.72);
        final fg = widget.busy
            ? colors.onSurface
            : ready
            ? colors.onPrimary
            : colors.onSurfaceVariant.withValues(alpha: 0.45);
        final radius = BorderRadius.circular(widget.busy ? 14 : 22);

        return AnimatedScale(
          scale: _pressed && interactive ? 0.92 : 1.0,
          duration: ExpressiveMotion.duration(context, ExpressiveMotion.fast),
          curve: ExpressiveMotion.spatial,
          child: Listener(
            onPointerDown: interactive
                ? (_) => setState(() => _pressed = true)
                : null,
            onPointerUp: (_) {
              if (_pressed) setState(() => _pressed = false);
            },
            onPointerCancel: (_) {
              if (_pressed) setState(() => _pressed = false);
            },
            child: AnimatedContainer(
              duration: duration,
              curve: ExpressiveMotion.spatial,
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: radius,
                border: widget.busy
                    ? Border.all(
                        color: colors.outline.withValues(alpha: 0.55),
                        width: 1.2,
                      )
                    : null,
              ),
              clipBehavior: Clip.antiAlias,
              child: IconButton(
                tooltip: widget.busy ? l10n.aiPanelStop : l10n.aiPanelSend,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 44,
                  height: 44,
                ),
                style: IconButton.styleFrom(
                  shape: RoundedRectangleBorder(borderRadius: radius),
                  foregroundColor: fg,
                  disabledForegroundColor: fg,
                ),
                onPressed: widget.busy
                    ? () => _fire(widget.onStop)
                    : ready
                    ? () => _fire(widget.onSend)
                    : null,
                icon: AnimatedSwitcher(
                  duration: ExpressiveMotion.duration(
                    context,
                    ExpressiveMotion.fast,
                  ),
                  transitionBuilder: (child, animation) => ScaleTransition(
                    scale: Tween<double>(
                      begin: 0.72,
                      end: 1.0,
                    ).animate(animation),
                    child: FadeTransition(opacity: animation, child: child),
                  ),
                  child: widget.busy
                      ? FaIcon(
                          FontAwesomeIcons.stop,
                          key: const ValueKey<String>('stop'),
                          size: 14,
                          color: fg,
                        )
                      : FaIcon(
                          FontAwesomeIcons.arrowUp,
                          key: const ValueKey<String>('send'),
                          size: 16,
                          color: fg,
                        ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
