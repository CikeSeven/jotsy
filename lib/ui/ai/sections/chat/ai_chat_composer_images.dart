// 对话输入栏里与附图与“＋”级联菜单有关的部件（设计稿 10）：
// - [AiComposerImageStrip]：输入框上方一行已添加的缩略图（与写留言面板同一个
//   [DiaryCommentImageStrip]），没有图片时收起，出现 / 收起按动效补间；
// - [AiComposerScopeSubmenu]：“对话范围”级联二级菜单配置（自动 / 最近 7, 30, 90,
//   365 天 / 全部日记 / 选择时间范围… / 固定一篇日记…）；
// - [AiComposerAttachButton]：底排最左边的“＋”按钮，展开时顺时针旋转 45° 并切换为
//   `primaryContainer` 圆底；有 [scopeSubmenu] 时首项为级联二级菜单“对话范围”，
//   分隔线下方是“从相册选择”与“拍照”；同时兼容直接传入平铺 [options]；
// - [AiComposerNote]：缩略图下方的一行说明。

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../../app/theme/expressive_motion.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../diaries/controllers/diary_comment_images_controller.dart';
import '../../../diaries/widgets/diary_comments/diary_comment_image_strip.dart';
import '../../../widgets/expressive_menu/expressive_menu.dart';
import '../../models/ai_chat_scope.dart';

/// “＋”菜单里的一行平铺设置（兼容旧调用与测试）。
@immutable
class AiComposerOption {
  const AiComposerOption({
    required this.icon,
    required this.label,
    required this.value,
    required this.onPressed,
  });

  final FaIconData icon;
  final String label;

  /// 当前值（“自动”、人设名），写在行尾。
  final String value;

  /// null 时这一行停用（生成中不能改）。
  final VoidCallback? onPressed;
}

/// “＋”菜单里的“对话范围”级联二级菜单配置（见设计稿 10）。
@immutable
class AiComposerScopeSubmenu {
  const AiComposerScopeSubmenu({
    required this.scope,
    required this.enabled,
    required this.onSelectScope,
    required this.onPickDateRange,
    required this.onPickDiary,
  });

  final AiChatScope scope;
  final bool enabled;
  final ValueChanged<AiChatScope> onSelectScope;
  final VoidCallback onPickDateRange;
  final VoidCallback onPickDiary;
}

class AiComposerImageStrip extends StatelessWidget {
  const AiComposerImageStrip({super.key, required this.images});

  final DiaryCommentImagesController images;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: images,
      builder: (context, _) {
        final empty = images.images.isEmpty && images.pending == 0;
        return AnimatedSize(
          duration: ExpressiveMotion.duration(context, ExpressiveMotion.fast),
          curve: ExpressiveMotion.spatial,
          alignment: Alignment.topCenter,
          child: empty
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
                  child: DiaryCommentImageStrip(
                    images: images.images,
                    pending: images.pending,
                    onRemove: images.remove,
                  ),
                ),
        );
      },
    );
  }
}

class AiComposerAttachButton extends StatelessWidget {
  const AiComposerAttachButton({
    super.key,
    required this.images,
    required this.enabled,
    required this.onPick,
    this.onTakePhoto,
    this.options = const <AiComposerOption>[],
    this.scopeSubmenu,
  });

  final DiaryCommentImagesController images;
  final bool enabled;
  final VoidCallback onPick;

  /// 拍照；null 时（不能拍照的平台）没有这一项。
  final VoidCallback? onTakePhoto;

  /// 附图之外的平铺几行（保留兼容）。
  final List<AiComposerOption> options;

  /// 级联“对话范围”二级菜单配置。
  final AiComposerScopeSubmenu? scopeSubmenu;

  List<Widget> _buildScopeChildren(
    BuildContext context,
    AiComposerScopeSubmenu config,
  ) {
    final l10n = context.l10n;
    final scope = config.scope;
    return <Widget>[
      ExpressiveMenuItem(
        selected: scope.kind == AiChatScopeKind.auto,
        onPressed: config.enabled
            ? () => config.onSelectScope(const AiChatScope.auto())
            : null,
        child: Text(l10n.aiChatScopeAuto),
      ),
      for (final days in AiChatScope.recentChoices)
        ExpressiveMenuItem(
          selected: scope.kind == AiChatScopeKind.recent && scope.days == days,
          onPressed: config.enabled
              ? () => config.onSelectScope(AiChatScope.recent(days))
              : null,
          child: Text(l10n.aiChatScopeRecent(days)),
        ),
      ExpressiveMenuItem(
        selected: scope.kind == AiChatScopeKind.all,
        onPressed: config.enabled
            ? () => config.onSelectScope(const AiChatScope.all())
            : null,
        child: Text(l10n.aiChatScopeAll),
      ),
      const ExpressiveMenuDivider(),
      ExpressiveMenuItem(
        leadingIcon: const FaIcon(FontAwesomeIcons.calendarDays),
        selected: scope.kind == AiChatScopeKind.range,
        onPressed: config.enabled ? config.onPickDateRange : null,
        child: Text(l10n.aiChatScopeRange),
      ),
      ExpressiveMenuItem(
        leadingIcon: const FaIcon(FontAwesomeIcons.bookOpen),
        selected: scope.kind == AiChatScopeKind.diary,
        onPressed: config.enabled ? config.onPickDiary : null,
        child: Text(l10n.aiChatScopePinDiary),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return ListenableBuilder(
      listenable: images,
      builder: (context, _) {
        final canAdd = images.canAdd;
        final takePhoto = onTakePhoto;
        final hasPlusMenu = scopeSubmenu != null || options.isNotEmpty;
        // 只有“从相册选择”一件事可做：不绕菜单，点了直接打开选择器。
        if (takePhoto == null && !hasPlusMenu) {
          return IconButton(
            tooltip: l10n.aiChatAttachImages,
            visualDensity: VisualDensity.compact,
            onPressed: enabled && canAdd ? onPick : null,
            icon: const FaIcon(FontAwesomeIcons.image, size: 16),
          );
        }
        final menuChildren = <Widget>[
          if (scopeSubmenu case final submenu?) ...<Widget>[
            ExpressiveSubmenuItem(
              leadingIcon: const FaIcon(FontAwesomeIcons.filter),
              menuChildren: _buildScopeChildren(context, submenu),
              child: Text(l10n.aiChatMenuScope),
            ),
            const ExpressiveMenuDivider(),
          ],
          ExpressiveMenuItem(
            leadingIcon: const FaIcon(FontAwesomeIcons.images),
            onPressed: canAdd ? onPick : null,
            child: Text(l10n.diaryMediaFromLibrary),
          ),
          if (takePhoto != null)
            ExpressiveMenuItem(
              leadingIcon: const FaIcon(FontAwesomeIcons.camera),
              onPressed: canAdd ? takePhoto : null,
              child: Text(l10n.diaryMediaTakePhoto),
            ),
          for (final option in options)
            ExpressiveMenuItem(
              leadingIcon: FaIcon(option.icon),
              onPressed: option.onPressed,
              trailingIcon: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 120),
                child: Text(
                  option.value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              child: Text(option.label),
            ),
        ];
        return ExpressiveMenuAnchor(
          placement: ExpressiveMenuPlacement.start,
          iconTrigger: true,
          menuChildren: menuChildren,
          builder: (context, menu, _) {
            final expanded = menu.isExpanded;
            final active = enabled && (hasPlusMenu || canAdd);
            final bg = expanded ? colors.primaryContainer : Colors.transparent;
            final fg = !active
                ? colors.onSurface.withValues(alpha: 0.38)
                : expanded
                ? colors.onPrimaryContainer
                : colors.onSurfaceVariant;
            return Tooltip(
              message: hasPlusMenu
                  ? l10n.aiChatComposerAdd
                  : l10n.aiChatAttachImages,
              child: AnimatedContainer(
                duration: ExpressiveMotion.duration(
                  context,
                  ExpressiveMotion.medium,
                ),
                curve: ExpressiveMotion.effects,
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
                clipBehavior: Clip.antiAlias,
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: active ? menu.toggle : null,
                    customBorder: const CircleBorder(),
                    child: Center(
                      child: AnimatedRotation(
                        turns: expanded && hasPlusMenu ? 0.125 : 0,
                        duration: ExpressiveMotion.duration(
                          context,
                          ExpressiveMotion.medium,
                        ),
                        curve: ExpressiveMotion.spatial,
                        child: FaIcon(
                          hasPlusMenu
                              ? FontAwesomeIcons.plus
                              : FontAwesomeIcons.image,
                          size: 16,
                          color: fg,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// 一行说明；[error] 时为 error 色（添加失败、没有权限）。
class AiComposerNote extends StatelessWidget {
  const AiComposerNote({super.key, required this.text, this.error = false});

  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
        child: Text(
          text,
          style: theme.textTheme.bodySmall?.copyWith(
            color: error ? colors.error : colors.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
