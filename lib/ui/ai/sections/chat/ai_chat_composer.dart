// 对话页底部的悬浮输入栏（重设计版，见设计稿 01 / 02 / 04 / 07 / 09#2 / 10）：
//
// - 28 圆角浮卡：亮色为 `surfaceContainerLowest` + 柔影与浅描边，暗色为
//   `surfaceContainer` + 细描边，玻璃模式取 `AppGlassField`；聚焦时描边补间到主色。
// - 自上而下：附图缩略图、说明行、已定制的范围/人设胶囊（`primaryContainer` 底 + ×）、
//   多行输入框（按状态切换占位提示：问点什么 / 接着问 / 可以先写下一个问题 / 确认后继续）、
//   底排操作条（左侧 40dp 旋转“＋”按钮 + 中间模型胶囊或进行中实时计时状态 +
//   右侧 44dp 发送 ⇄ 停止形变按钮）。
// - 发送 ⇄ 停止形变（设计稿 09 #2）：发送为正圆（圆角 22），停止形变为圆角方
//   （圆角 14，`ExpressiveMotion.medium` + `spatial`），按压轻微缩放并轻震反馈。
// - 只随宽度重建（由外层 `WidthLayoutBuilder` 隔离，键盘升降不逐帧重建整页）。

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../../app/theme/expressive_motion.dart';
import '../../../../core/services/app_platform.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../app_surface/widgets/app_glass_field.dart';
import '../../../diaries/controllers/diary_comment_images_controller.dart';
import '../../../widgets/expressive_state_blend.dart';
import '../../../widgets/text_selection_menu/app_text_context_menu.dart';
import '../settings/ai_preset_sheet.dart';
import 'ai_chat_composer_images.dart';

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
  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_onFocus);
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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final glass = AppGlassField.of(context);
    final isLight = theme.brightness == Brightness.light;
    final fill =
        glass?.fill ??
        (isLight ? colors.surfaceContainerLowest : colors.surfaceContainer);
    final idle =
        glass?.border?.color ??
        colors.outlineVariant.withValues(alpha: isLight ? 0.55 : 0.45);
    Widget field = TextField(
      controller: widget.controller,
      focusNode: widget.focusNode,
      enabled: widget.enabled,
      minLines: 1,
      maxLines: 6,
      keyboardType: TextInputType.multiline,
      textInputAction: TextInputAction.newline,
      style: theme.textTheme.bodyLarge?.copyWith(fontSize: 15.5, height: 1.45),
      decoration: InputDecoration(
        hintText: widget.hintText ?? l10n.aiChatInputHint,
        hintStyle: theme.textTheme.bodyLarge?.copyWith(
          fontSize: 15.5,
          color: colors.onSurfaceVariant.withValues(alpha: 0.72),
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
          const SingleActivator(LogicalKeyboardKey.enter): widget.onSend,
          const SingleActivator(LogicalKeyboardKey.numpadEnter): widget.onSend,
        },
        child: field,
      );
    }

    final middleWidget = widget.busy && widget.statusIndicator != null
        ? widget.statusIndicator
        : widget.model;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(widget.side, 6, widget.side, 12),
        child: ExpressiveStateBlend(
          active: widget.focusNode.hasFocus,
          builder: (context, t, _) => DecoratedBox(
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: Color.lerp(
                  idle,
                  colors.primary.withValues(alpha: 0.55),
                  t,
                )!,
                width: 1,
              ),
              boxShadow: glass != null || !isLight
                  ? null
                  : <BoxShadow>[
                      BoxShadow(
                        color: colors.shadow.withValues(alpha: 0.06),
                        blurRadius: 18,
                        offset: const Offset(0, 6),
                      ),
                    ],
            ),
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
                          padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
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
          ),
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

        final bg = widget.busy
            ? colors.surfaceContainerHighest
            : ready
            ? colors.primary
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

/// 生成中 / 等待确认时的输入栏实时状态（独立每秒刷新，不牵连消息列表）。
class AiComposerLiveStatus extends StatefulWidget {
  const AiComposerLiveStatus({
    super.key,
    required this.waitingConfirmation,
    required this.startedAt,
  });

  final bool waitingConfirmation;
  final DateTime startedAt;

  @override
  State<AiComposerLiveStatus> createState() => _AiComposerLiveStatusState();
}

class _AiComposerLiveStatusState extends State<AiComposerLiveStatus> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _syncTimer();
  }

  @override
  void didUpdateWidget(AiComposerLiveStatus oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.waitingConfirmation != widget.waitingConfirmation ||
        oldWidget.startedAt != widget.startedAt) {
      _syncTimer();
    }
  }

  void _syncTimer() {
    _timer?.cancel();
    _timer = null;
    if (!widget.waitingConfirmation) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _formatElapsed() {
    final seconds = DateTime.now()
        .difference(widget.startedAt)
        .inSeconds
        .clamp(0, 35999);
    final m = seconds ~/ 60;
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (widget.waitingConfirmation) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: colors.error,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                l10n.aiChatStatusWaitingConfirm,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: colors.primary,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              l10n.aiChatReplyingElapsed(_formatElapsed()),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w500,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 输入框上方的一枚胶囊：已定制的范围或人设（`primaryContainer` 底，高 32dp）。
/// 点按再改；[onClear] 给出时行尾有一枚 ×，点了复原为默认。
class AiComposerChip extends StatelessWidget {
  const AiComposerChip({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.emoji,
    this.tooltip,
    this.clearTooltip,
    this.onClear,
  });

  final String label;
  final VoidCallback? onPressed;
  final FaIconData? icon;
  final String? emoji;
  final String? tooltip;
  final String? clearTooltip;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final foreground = onPressed == null
        ? colors.onPrimaryContainer.withValues(alpha: 0.5)
        : colors.onPrimaryContainer;
    final body = InkWell(
      onTap: onPressed,
      child: Padding(
        padding: EdgeInsetsDirectional.only(
          start: 11,
          end: onClear == null ? 11 : 4,
          top: 6,
          bottom: 6,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (emoji != null)
              Text(
                emoji!,
                style: theme.textTheme.labelMedium?.copyWith(fontSize: 13),
              )
            else if (icon != null)
              FaIcon(icon, size: 12, color: foreground),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 190),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: foreground,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return Material(
      color: colors.primaryContainer,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 32),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            tooltip == null ? body : Tooltip(message: tooltip!, child: body),
            if (onClear != null)
              Tooltip(
                message: clearTooltip ?? l10n.commonReset,
                child: InkWell(
                  onTap: onClear,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(
                      start: 6,
                      end: 10,
                      top: 7,
                      bottom: 7,
                    ),
                    child: FaIcon(
                      FontAwesomeIcons.xmark,
                      size: 11,
                      color: foreground,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 底排的“模型 · 思考”胶囊按钮：带服务商首字母微章、文字省略与向下箭头。
class AiComposerModelButton extends StatelessWidget {
  const AiComposerModelButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.providerName,
    this.custom = false,
    this.tooltip,
  });

  final String label;
  final VoidCallback? onPressed;
  final String? providerName;
  final bool custom;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final base = custom ? colors.onSecondaryContainer : colors.onSurfaceVariant;
    final foreground = onPressed == null ? base.withValues(alpha: 0.5) : base;
    final button = Material(
      color: custom ? colors.secondaryContainer : Colors.transparent,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (providerName != null && providerName!.trim().isNotEmpty)
                AiProviderMonogram(name: providerName!, size: 20)
              else
                FaIcon(FontAwesomeIcons.microchip, size: 12, color: foreground),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: foreground,
                  ),
                ),
              ),
              const SizedBox(width: 5),
              FaIcon(FontAwesomeIcons.angleDown, size: 10, color: foreground),
            ],
          ),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}
