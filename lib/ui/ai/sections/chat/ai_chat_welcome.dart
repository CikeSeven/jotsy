// 空白新对话的欢迎页（重设计版，见设计稿 01）：
//
// 自上而下左对齐编排：
// - 日期与时段眉标（主色 13px w600）+ 28px w800 大标题 + 一行柔和副标题；
// - “从这里开始”分区头 + 右侧“换一批”按钮，下方是一张 24 圆角组合卡片，
//   内含 4 条建议行（36dp 领域色圆角徽标 + 15px 文本 + 右上斜箭头），点按即发；
// - “回顾”横向胶囊条（`DesktopHorizontalScroll`：本周 / 上周 / 本月 / 今年 +
//   更多范围…，回顾模块开启时显示）；
// - “最近的对话”与“全部对话”（宽窗口历史栏常驻时不显示“全部对话”）。

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';

import '../../../../app/theme/expressive_motion.dart';
import '../../../../app/theme/expressive_surfaces.dart';
import '../../../../core/database/app_database.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../app_surface/widgets/app_glass_field.dart';
import '../../../widgets/desktop_horizontal_scroll.dart';
import '../../../widgets/expressive_entrance.dart';
import '../../models/ai_built_ins.dart';
import '../../models/ai_recap_range.dart';
import '../../providers/ai_records_providers.dart';
import '../../tools/ai_destinations.dart';
import '../../viewmodels/ai_labels.dart';
import '../../widgets/ai_tint_badge.dart';
import 'ai_chat_history_panel.dart';

class AiChatWelcome extends ConsumerStatefulWidget {
  const AiChatWelcome({
    super.key,
    required this.persona,
    required this.agent,
    required this.recapOn,
    required this.onAsk,
    required this.onOpenConversation,
    required this.onShowAll,
    required this.onRecap,
  });

  final AiPersonaInfo persona;

  /// 智能体开着（说明里提到能动手）。
  final bool agent;
  final bool recapOn;
  final ValueChanged<String> onAsk;
  final ValueChanged<String> onOpenConversation;

  /// 打开历史抽屉；宽窗口历史栏常驻时为 null（不放“全部对话”）。
  final VoidCallback? onShowAll;

  /// 打开回顾页：给了预设就直接生成。
  final ValueChanged<AiRecapPreset?> onRecap;

  @override
  ConsumerState<AiChatWelcome> createState() => _AiChatWelcomeState();
}

class _AiChatWelcomeState extends ConsumerState<AiChatWelcome> {
  static const int _pageSize = 4;
  int _promptPage = 0;

  String _timeGreeting(AppLocalizations l10n, int hour) {
    if (hour >= 5 && hour < 12) return l10n.homeWidgetGreetingMorning;
    if (hour >= 12 && hour < 18) return l10n.homeWidgetGreetingAfternoon;
    if (hour >= 18 && hour < 23) return l10n.homeWidgetGreetingEvening;
    return l10n.homeWidgetGreetingNight;
  }

  List<(String, FaIconData, AiTint)> _allPrompts(
    AppLocalizations l10n,
  ) => <(String, FaIconData, AiTint)>[
    (l10n.aiHubQuickMonth, FontAwesomeIcons.calendarDays, AiTint.primary),
    (l10n.aiHubQuickWorry, FontAwesomeIcons.cloudRain, AiTint.secondary),
    (l10n.aiChatQuickSleep, FontAwesomeIcons.moon, AiTint.tertiary),
    (l10n.aiHubQuickHappy, FontAwesomeIcons.solidFaceSmile, AiTint.primary),
    (l10n.aiHubQuickLastYear, FontAwesomeIcons.clockRotateLeft, AiTint.primary),
    (l10n.aiChatQuickTodos, FontAwesomeIcons.listCheck, AiTint.secondary),
    (l10n.aiHubQuickGrowth, FontAwesomeIcons.seedling, AiTint.tertiary),
    (l10n.aiHubQuickHelp, FontAwesomeIcons.circleQuestion, AiTint.primary),
  ];

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final now = DateTime.now();
    final dateLabel = DateFormat.MMMEd(l10n.localeName).format(now);
    final eyebrow = '$dateLabel · ${_timeGreeting(l10n, now.hour)}';
    final recent =
        ref.watch(aiConversationsProvider('')).value?.take(3).toList() ??
        const <AiConversationRow>[];
    final pool = _allPrompts(l10n);
    final totalPages = (pool.length / _pageSize).ceil();
    final pageIndex = _promptPage % totalPages;
    final start = pageIndex * _pageSize;
    final visiblePrompts = pool.sublist(
      start,
      math.min(start + _pageSize, pool.length),
    );
    final sectionStyle = theme.textTheme.labelLarge?.copyWith(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: colors.onSurfaceVariant,
    );

    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          ExpressiveEntrance(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  eyebrow,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.primary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  l10n.aiChatWelcomeTitle,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    height: 1.18,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  widget.agent
                      ? l10n.aiChatWelcomeAgent
                      : l10n.aiChatWelcomeRetrieval,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontSize: 14,
                    height: 1.5,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          ExpressiveEntrance(
            duration: ExpressiveMotion.standard,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(l10n.aiChatWelcomeStart, style: sectionStyle),
                    ),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: colors.primary,
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        textStyle: theme.textTheme.labelLarge?.copyWith(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onPressed: () => setState(() => _promptPage++),
                      icon: const FaIcon(FontAwesomeIcons.shuffle, size: 11),
                      label: Text(l10n.aiPromptsRefresh),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                _PromptGroupCard(
                  pageIndex: pageIndex,
                  prompts: visiblePrompts,
                  onAsk: widget.onAsk,
                ),
              ],
            ),
          ),
          if (widget.recapOn) ...<Widget>[
            const SizedBox(height: 24),
            ExpressiveEntrance(
              duration: ExpressiveMotion.long,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(l10n.aiChatWelcomeRecaps, style: sectionStyle),
                  const SizedBox(height: 10),
                  DesktopHorizontalScroll(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: <Widget>[
                          for (final preset in const <AiRecapPreset>[
                            AiRecapPreset.thisWeek,
                            AiRecapPreset.lastWeek,
                            AiRecapPreset.thisMonth,
                            AiRecapPreset.thisYear,
                          ]) ...<Widget>[
                            _RecapPill(
                              label: aiRecapPresetLabel(l10n, preset),
                              highlight: preset == AiRecapPreset.thisWeek,
                              onTap: () => widget.onRecap(preset),
                            ),
                            const SizedBox(width: 8),
                          ],
                          TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: colors.primary,
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              textStyle: theme.textTheme.labelLarge?.copyWith(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            onPressed: () => widget.onRecap(null),
                            child: Text(l10n.aiHubRecapMore),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (recent.isNotEmpty) ...<Widget>[
            const SizedBox(height: 24),
            ExpressiveEntrance(
              duration: ExpressiveMotion.long,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          l10n.aiChatWelcomeRecent,
                          style: sectionStyle,
                        ),
                      ),
                      if (widget.onShowAll case final showAll?)
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: colors.primary,
                            visualDensity: VisualDensity.compact,
                            textStyle: theme.textTheme.labelLarge?.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          onPressed: showAll,
                          child: Text(l10n.aiChatWelcomeAllChats),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  for (final row in recent)
                    _RecentRow(
                      key: ValueKey<String>(row.conversationId),
                      row: row,
                      onTap: () =>
                          widget.onOpenConversation(row.conversationId),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PromptGroupCard extends StatelessWidget {
  const _PromptGroupCard({
    required this.pageIndex,
    required this.prompts,
    required this.onAsk,
  });

  final int pageIndex;
  final List<(String, FaIconData, AiTint)> prompts;
  final ValueChanged<String> onAsk;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final glass = AppGlassField.of(context);
    final isLight = theme.brightness == Brightness.light;
    final fill =
        glass?.fill ??
        (isLight
            ? ExpressiveSurfaces.cardColor(colors)
            : colors.surfaceContainerLow);
    final border =
        glass?.border ??
        BorderSide(
          color: ExpressiveSurfaces.cardBorderColor(colors),
          width: 0.8,
        );
    return Material(
      color: fill,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: border,
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: AnimatedSwitcher(
          duration: ExpressiveMotion.duration(context, ExpressiveMotion.medium),
          switchInCurve: ExpressiveMotion.effects,
          switchOutCurve: ExpressiveMotion.exit,
          child: Column(
            key: ValueKey<int>(pageIndex),
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              for (final (text, icon, tint) in prompts)
                _PromptRow(
                  text: text,
                  icon: icon,
                  tint: tint,
                  onTap: () => onAsk(text),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PromptRow extends StatelessWidget {
  const _PromptRow({
    required this.text,
    required this.icon,
    required this.tint,
    required this.onTap,
  });

  final String text;
  final FaIconData icon;
  final AiTint tint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            child: Row(
              children: <Widget>[
                AiTintBadge(icon: icon, tint: tint, size: 36),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      height: 1.35,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Transform.rotate(
                  angle: -math.pi / 4,
                  child: FaIcon(
                    FontAwesomeIcons.arrowRight,
                    size: 12,
                    color: colors.onSurfaceVariant.withValues(alpha: 0.7),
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

class _RecapPill extends StatelessWidget {
  const _RecapPill({
    required this.label,
    required this.highlight,
    required this.onTap,
  });

  final String label;
  final bool highlight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final glass = AppGlassField.of(context);
    final fill =
        glass?.fill ??
        (theme.brightness == Brightness.light
            ? ExpressiveSurfaces.cardColor(colors)
            : colors.surfaceContainerLow);
    final border =
        glass?.border ??
        BorderSide(
          color: ExpressiveSurfaces.cardBorderColor(colors),
          width: 0.8,
        );
    return Material(
      color: fill,
      shape: StadiumBorder(side: border),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 36,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (highlight) ...<Widget>[
                  FaIcon(
                    FontAwesomeIcons.wandMagicSparkles,
                    size: 12,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 6),
                ],
                Text(
                  label,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: colors.onSurface,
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

class _RecentRow extends StatelessWidget {
  const _RecentRow({super.key, required this.row, required this.onTap});

  final AiConversationRow row;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: Row(
              children: <Widget>[
                FaIcon(
                  row.pinned
                      ? FontAwesomeIcons.thumbtack
                      : FontAwesomeIcons.comments,
                  size: 14,
                  color: colors.primary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    row.title.trim().isEmpty ? l10n.aiChatUntitled : row.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  aiConversationTime(l10n, row.updatedAt),
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontSize: 12.5,
                    color: colors.onSurfaceVariant,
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
