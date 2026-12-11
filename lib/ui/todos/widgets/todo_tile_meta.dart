import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/expressive_motion.dart';
import '../../../core/database/app_database.dart';
import '../providers/todo_providers.dart';
import '../viewmodels/todo_list_style.dart';
import 'todo_labels.dart';
import 'todo_tag_chips.dart';

/// 待办行标题下的一排元信息胶囊（`labelSmall` w600、高 20、10 圆角）。
///
/// 依次为：截止（图标 + “今天 09:00”；未完成时逾期为 `errorContainer`、今天
/// 为 `primaryContainer`，其余与已完成的一律 `surfaceContainerHigh`；今天
/// 还没到的时刻在一小时内改说“还有 25 分钟”，按整分刷新）、步骤进度“1/3”
/// （给了 [onStepsTap] 时可点，带一个随 [stepsExpanded] 翻转的箭头）、所在
/// 清单（6dp 强调色圆点 + 名称，在分区里时写成“清单 · 分区”，只在跨清单的
/// 视图里给出 [list]）、待办标签
/// （`@名称` 微胶囊，至多两颗再加“+N”，见 [TodoTagChips]），以及只画图标的
/// 提醒、重复、关联日记；[seriesDoneCount] 大于 0（已完成的各次收进了这一行）
/// 时重复胶囊写出“已完成 N 次”。都没有时返回空列表，调用方不占行。
///
/// [dueHint] 只在“接下来”里给出：“7 天内”的截止胶囊改说“周一 · 还剩 3 天”
/// （`tertiaryContainer`），“稍后出现”的行在截止后多一颗“周日起显示”。
List<Widget> buildTodoMetaPills(
  BuildContext context, {
  required TodoRow row,
  required DateTime today,
  TodoListRow? list,
  bool stepsExpanded = false,
  VoidCallback? onStepsTap,
  int seriesDoneCount = 0,
  TodoDueHint? dueHint,
}) {
  final l10n = context.l10n;
  final scheme = Theme.of(context).colorScheme;
  final done = row.completedAt != null;
  final pills = <Widget>[];
  final dueText = row.dueDate;
  final due = TodoLabels.dueOfRow(context, row, today);
  if (due != null && dueText != null) {
    final todayText = formatAnniversaryDate(today);
    final daysLeft = !done && dueHint?.daysLeft == true
        ? todoDaysBetween(today, parseAnniversaryDate(dueText))
        : null;
    final (Color bg, Color fg) = done
        ? (scheme.surfaceContainerHigh, scheme.onSurfaceVariant)
        : dueText.compareTo(todayText) < 0
        ? (scheme.errorContainer, scheme.onErrorContainer)
        : dueText == todayText
        ? (scheme.primaryContainer, scheme.onPrimaryContainer)
        : daysLeft != null && daysLeft > 0
        ? (scheme.tertiaryContainer, scheme.onTertiaryContainer)
        : (scheme.surfaceContainerHigh, scheme.onSurfaceVariant);
    final minute = row.dueMinute;
    pills.add(
      !done && minute != null && dueText == todayText
          ? TodoDueCountdownPill(
              today: today,
              minute: minute,
              fallback: due,
              background: bg,
              foreground: fg,
            )
          : TodoMetaPill(
              icon: minute == null
                  ? FontAwesomeIcons.calendar
                  : FontAwesomeIcons.clock,
              text: daysLeft != null && daysLeft > 0
                  ? l10n.todoDueDaysLeft(due, daysLeft)
                  : due,
              background: bg,
              foreground: fg,
            ),
    );
    if (dueHint?.showsFrom case final from?) {
      pills.add(
        TodoMetaPill(
          icon: FontAwesomeIcons.eye,
          text: l10n.todoLeadShowsFrom(
            TodoLabels.relativeDay(l10n, from, today),
          ),
          background: scheme.surfaceContainerHigh,
          foreground: scheme.onSurfaceVariant,
        ),
      );
    }
  }
  final neutralBg = scheme.surfaceContainerHigh;
  final neutralFg = scheme.onSurfaceVariant;
  final steps = decodeTodoSteps(row.steps);
  if (steps.isNotEmpty) {
    final pill = TodoMetaPill(
      icon: FontAwesomeIcons.listCheck,
      text: l10n.todoStepsProgress(
        steps.where((s) => s.done).length,
        steps.length,
      ),
      background: neutralBg,
      foreground: neutralFg,
      trailing: onStepsTap == null
          ? null
          : AnimatedRotation(
              turns: stepsExpanded ? 0.5 : 0,
              duration: ExpressiveMotion.duration(
                context,
                ExpressiveMotion.medium,
              ),
              curve: ExpressiveMotion.spatial,
              child: FaIcon(
                FontAwesomeIcons.chevronDown,
                size: 8,
                color: neutralFg,
              ),
            ),
    );
    pills.add(
      onStepsTap == null
          ? pill
          : Semantics(
              button: true,
              expanded: stepsExpanded,
              label: stepsExpanded
                  ? l10n.todoStepsCollapse
                  : l10n.todoStepsExpand,
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: onStepsTap,
                child: pill,
              ),
            ),
    );
  }
  if (list != null) {
    final section = TodoSections.of(
      row.metadata,
      TodoSections.ofList(list.metadata),
    );
    pills.add(
      TodoMetaPill(
        dotColor: TodoListStyle.accentOf(list.colorKey, scheme).onContainer,
        text: section == null ? list.name : '${list.name} · ${section.name}',
        background: neutralBg,
        foreground: neutralFg,
      ),
    );
  }
  pills.addAll(
    TodoTagChips.forRow(context, TodoTags.ofMetadataText(row.metadata)),
  );
  final repeating = row.repeat != null && decodeTodoRepeat(row.repeat) != null;
  final icons = <(FaIconData, String?)>[
    if (!done && decodeTodoReminders(row.reminders).isNotEmpty)
      (FontAwesomeIcons.bell, null),
    if (seriesDoneCount > 0)
      (FontAwesomeIcons.repeat, l10n.todoSeriesDoneCount(seriesDoneCount))
    else if (repeating)
      (FontAwesomeIcons.repeat, null),
    if (row.linkedDiaryId != null) (FontAwesomeIcons.bookOpen, null),
  ];
  for (final (icon, text) in icons) {
    pills.add(
      TodoMetaPill(
        icon: icon,
        text: text,
        background: neutralBg,
        foreground: neutralFg,
      ),
    );
  }
  return pills;
}

/// 截止胶囊在“接下来”里的附加说法（见 [buildTodoMetaPills]）。
@immutable
class TodoDueHint {
  /// “7 天内”：截止胶囊写出还剩几天。
  const TodoDueHint.daysLeft() : daysLeft = true, showsFrom = null;

  /// “稍后出现”：多一颗从 [showsFrom] 起显示的胶囊。
  const TodoDueHint.showsFrom(DateTime this.showsFrom) : daysLeft = false;

  final bool daysLeft;
  final DateTime? showsFrom;
}

/// 从 [from] 到 [to]（都取年月日）隔了几个日历日；[to] 为 null 时为 null。
/// 按 UTC 日期相减，避开夏令时切换日的 23 / 25 小时。
int? todoDaysBetween(DateTime from, DateTime? to) {
  if (to == null) return null;
  return DateTime.utc(
    to.year,
    to.month,
    to.day,
  ).difference(DateTime.utc(from.year, from.month, from.day)).inDays;
}

/// 一个元信息胶囊：图标或圆点 + 可选文字。
class TodoMetaPill extends StatelessWidget {
  const TodoMetaPill({
    super.key,
    required this.background,
    required this.foreground,
    this.icon,
    this.dotColor,
    this.text,
    this.trailing,
  });

  final Color background;
  final Color foreground;
  final FaIconData? icon;

  /// 清单的强调色圆点（代替图标）。
  final Color? dotColor;
  final String? text;

  /// 文字后面的小图标（步骤胶囊的展开箭头）。
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final text = this.text;
    final icon = this.icon;
    final dot = dotColor;
    final trailing = this.trailing;
    return Container(
      height: 20,
      constraints: const BoxConstraints(maxWidth: 180),
      padding: EdgeInsets.symmetric(
        horizontal: text == null ? 6 : AppSpacing.s,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) FaIcon(icon, size: 10, color: foreground),
          if (dot != null)
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
            ),
          if (text != null) ...<Widget>[
            if (icon != null || dot != null) const SizedBox(width: 4),
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: foreground,
                  fontWeight: FontWeight.w600,
                  height: 1.1,
                ),
              ),
            ),
          ],
          if (trailing != null) ...<Widget>[const SizedBox(width: 4), trailing],
        ],
      ),
    );
  }
}

/// 今天有时刻、还没完成的截止胶囊：离截止一小时以内说“还有 N 分钟”（向上
/// 取整，到点后回到 [fallback]），其余时候就是 [fallback]。只有它监听整分
/// 时钟（[todoMinuteProvider]），每分钟只重建这一颗胶囊。
class TodoDueCountdownPill extends ConsumerWidget {
  const TodoDueCountdownPill({
    super.key,
    required this.today,
    required this.minute,
    required this.fallback,
    required this.background,
    required this.foreground,
  });

  final DateTime today;

  /// 截止时刻（一天中的分钟数）。
  final int minute;
  final String fallback;
  final Color background;
  final Color foreground;

  /// 从多久以前开始倒数。
  static const Duration window = Duration(hours: 1);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(todoMinuteProvider);
    final due = DateTime(
      today.year,
      today.month,
      today.day,
    ).add(Duration(minutes: minute));
    final left = due.difference(now);
    final counting = left > Duration.zero && left <= window;
    return TodoMetaPill(
      icon: FontAwesomeIcons.clock,
      text: counting
          ? context.l10n.todoDueInMinutes((left.inSeconds / 60).ceil())
          : fallback,
      background: background,
      foreground: foreground,
    );
  }
}
