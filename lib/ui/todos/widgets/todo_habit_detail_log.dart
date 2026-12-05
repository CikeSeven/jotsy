import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../app/theme/expressive_surfaces.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/todo_reminders/todo_habit_format.dart';
import '../../app_surface/widgets/app_glass_field.dart';
import '../../settings/providers/app_features_provider.dart';
import '../../widgets/animated_rolling_text.dart';
import '../../widgets/text_selection_menu/app_text_context_menu.dart';
import '../controllers/todo_focus_controller.dart';
import '../controllers/todo_focus_flow.dart';
import '../controllers/todo_habit_actions.dart';
import '../controllers/todo_navigation.dart';
import '../models/todo_focus_run.dart';
import '../providers/todo_habit_providers.dart';
import '../viewmodels/todo_habit_board.dart';
import '../viewmodels/todo_habit_draft.dart';
import '../viewmodels/todo_habit_style.dart';
import 'todo_habit_motion.dart';
import 'todo_habit_ring.dart';
import 'todo_habit_tile.dart';

/// 打卡详情上半区（对齐设计稿《打卡详情》）：
///
/// 1. 216dp 波浪大进度环（达成时外圈淡出，仅留放大的十二瓣容器色实体饼干与
///    一次性冲击环，环内是 52px Roboto Flex 滚动数字、`/ 目标` 与状态胶囊）；
/// 2. 56dp 连接动作按钮组（[HabitConnectedBar]：`撤销上一笔 | 主加量/专注/打卡 |
///    次加量 | 自定义`）+ 下方平滑折叠的内联自定义输入条（[HabitFold]）；
/// 3. `今天的记录` 圆角卡（最新记录置顶，条数胶囊、共 X、时刻 + 强调点 + 量 + 专注标签 + 删除）。
class TodoHabitDetailLog extends ConsumerStatefulWidget {
  const TodoHabitDetailLog({
    super.key,
    required this.entry,
    required this.day,
    required this.onResetToday,
  });

  final TodoHabitEntry entry;
  final DateTime day;
  final VoidCallback onResetToday;

  @override
  ConsumerState<TodoHabitDetailLog> createState() => _TodoHabitDetailLogState();
}

class _TodoHabitDetailLogState extends ConsumerState<TodoHabitDetailLog> {
  bool _customOpen = false;
  late final TextEditingController _customController = TextEditingController();
  late final FocusNode _customFocusNode = FocusNode();

  /// 本次打开详情（且停留在同一天）期间被撤销 / 叉掉的记录：原地保留为“恢复”
  /// 占位行，切日期或关闭详情面板后自动清理。
  final Map<String, TodoCheckinRow> _deletedLogs = <String, TodoCheckinRow>{};

  /// 正在删库中的记录 id（乐观态，避免 Drift 流先发导致卡片缩一帧再弹回的闪烁）。
  final Set<String> _deletingIds = <String>{};

  /// 正在恢复写库中的记录（乐观态，避免恢复瞬间行闪隐一帧）。
  final Map<String, TodoCheckinRow> _restoringLogs = <String, TodoCheckinRow>{};

  /// 每条记录最近一次删/恢复操作的序号，防止快速连点时旧异步结果覆盖新状态。
  final Map<String, int> _opSeq = <String, int>{};

  @override
  void initState() {
    super.initState();
    _customController.addListener(_onCustomChanged);
  }

  @override
  void didUpdateWidget(TodoHabitDetailLog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entry.id != widget.entry.id ||
        TodoHabitRules.dayIndex(oldWidget.day) !=
            TodoHabitRules.dayIndex(widget.day)) {
      _deletedLogs.clear();
      _deletingIds.clear();
      _restoringLogs.clear();
      _opSeq.clear();
    }
  }

  void _onCustomChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _customFocusNode.dispose();
    _customController
      ..removeListener(_onCustomChanged)
      ..dispose();
    super.dispose();
  }

  double? get _customValue {
    final v = TodoHabitDraft.parseNumber(_customController.text);
    if (v == null || v <= 0 || v > TodoHabitRules.maxValue) return null;
    return v;
  }

  void _submitCustom() {
    final value = _customValue;
    if (value == null) return;
    _customController.clear();
    FocusScope.of(context).unfocus();
    unawaited(logTodoHabit(ref, widget.entry, value, day: widget.day));
  }

  Future<void> _deleteLog(TodoCheckinRow row) async {
    final id = row.checkinId;
    if (_deletingIds.contains(id)) return;
    final seq = (_opSeq[id] ?? 0) + 1;
    _opSeq[id] = seq;
    // 同步先置入 _deletedLogs + _deletingIds：同一帧原地变“恢复”，防止删库期间
    // Drift 流先刷少一行、随后再加回占位行造成整个卡片闪烁与跳动。
    setState(() {
      _restoringLogs.remove(id);
      _deletingIds.add(id);
      _deletedLogs[id] = row;
    });
    try {
      final deleted = await deleteTodoHabitLog(ref, id);
      if (!mounted || _opSeq[id] != seq) return;
      setState(() {
        _deletingIds.remove(id);
        if (deleted != null) {
          _deletedLogs[id] = deleted;
        } else {
          _deletedLogs.remove(id);
        }
      });
    } catch (_) {
      if (mounted && _opSeq[id] == seq) {
        setState(() {
          _deletingIds.remove(id);
          _deletedLogs.remove(id);
        });
      }
      rethrow;
    }
  }

  Future<void> _restoreLog(TodoCheckinRow row) async {
    final id = row.checkinId;
    if (_restoringLogs.containsKey(id)) return;
    final seq = (_opSeq[id] ?? 0) + 1;
    _opSeq[id] = seq;
    setState(() {
      _deletingIds.remove(id);
      _deletedLogs.remove(id);
      _restoringLogs[id] = row;
    });
    try {
      await restoreTodoHabitLog(ref, row);
    } finally {
      if (mounted && _opSeq[id] == seq) {
        setState(() => _restoringLogs.remove(id));
      }
    }
  }

  /// 与数据库 `_checkinOrder` 一致：按时刻、再按自增 id、再按业务 id 排序，
  /// 保证同一秒内多条记录在删除 / 恢复原地切换时绝不窜位。
  static int _compareCheckins(TodoCheckinRow a, TodoCheckinRow b) {
    final byTime = a.createdAt.compareTo(b.createdAt);
    if (byTime != 0) return byTime;
    final byId = a.id.compareTo(b.id);
    if (byId != 0) return byId;
    return a.checkinId.compareTo(b.checkinId);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final entry = widget.entry;
    final habit = entry.habit;
    final day = widget.day;
    final isToday =
        TodoHabitRules.dayIndex(day) == TodoHabitRules.dayIndex(entry.today);
    final span = entry.spanOn(day);
    final colors = todoHabitColors(habit, scheme, over: span.over);
    final reached = span.reached && !span.rest;
    final logs =
        ref.watch(todoHabitLogsByDayProvider(entry.id))[formatAnniversaryDate(
          day,
        )] ??
        const <TodoCheckinRow>[];
    final activeById = <String, TodoCheckinRow>{
      for (final log in logs)
        if (!_deletingIds.contains(log.checkinId)) log.checkinId: log,
      for (final item in _restoringLogs.entries) item.key: item.value,
    };
    final sortedLogs = activeById.values.toList()..sort(_compareCheckins);
    // 展示列表按时间倒序（最新记录置顶），与“撤销上一笔”取 sortedLogs.last 保持一致；
    // 已删占位行沿用原记录时刻与 id 参与倒序，确保原地切换“恢复”时不窜位。
    final displayLogs = <_DisplayLog>[
      for (final log in sortedLogs) _DisplayLog(row: log, deleted: false),
      for (final log in _deletedLogs.values)
        if (!activeById.containsKey(log.checkinId))
          _DisplayLog(row: log, deleted: true),
    ]..sort((a, b) => _compareCheckins(b.row, a.row));

    final canLog = !entry.ended && TodoHabitRules.canLogOn(day, entry.today);
    final canFocus =
        canLog &&
        habit.kind == TodoHabitKind.duration &&
        isToday &&
        ref.watch(
          appFeaturesProvider.select((features) => features.todoFocusEnabled),
        );
    final focusRun = canFocus
        ? ref.watch(todoFocusProvider.select((TodoFocusState s) => s.run))
        : null;
    final quickCount = canFocus ? 1 : 2;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Center(
          child: TodoHabitRing(
            fraction: span.fraction,
            settled: reached,
            colors: colors,
            icon: TodoHabitStyle.iconOf(habit).data,
            size: 216,
            strokeWidth: 10,
            burstOnSettle: true,
            center: _HeroRingCenter(
              entry: entry,
              span: span,
              reached: reached,
              isToday: isToday,
              colors: colors,
            ),
          ),
        ),
        if (!isToday) ...<Widget>[
          const SizedBox(height: 12),
          Center(
            child: HabitPressable(
              onTap: widget.onResetToday,
              borderRadius: 14,
              pressedRadius: 10,
              backgroundColor: scheme.secondaryContainer,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  FaIcon(
                    FontAwesomeIcons.calendarDay,
                    size: 12,
                    color: scheme.onSecondaryContainer,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${DateFormat.MMMd(l10n.localeName).format(day)} · ${l10n.todoViewToday}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: scheme.onSecondaryContainer,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        if (canLog) ...<Widget>[
          const SizedBox(height: 24),
          _buildConnectedBar(
            context,
            l10n: l10n,
            colors: colors,
            sortedLogs: sortedLogs,
            canFocus: canFocus,
            focusRun: focusRun,
            quickCount: quickCount,
          ),
          if (habit.kind != TodoHabitKind.check)
            HabitFold(
              open: _customOpen,
              child: _InlineCustomInput(
                habit: habit,
                colors: colors,
                controller: _customController,
                focusNode: _customFocusNode,
                valid: _customValue != null,
                onSubmit: _submitCustom,
                extraPresets: habit.presets.length > quickCount
                    ? habit.presets.sublist(quickCount)
                    : const <double>[],
                onLogPreset: (double preset) =>
                    unawaited(logTodoHabit(ref, entry, preset, day: day)),
              ),
            ),
        ],
        const SizedBox(height: 20),
        _DayLogsCard(
          entry: entry,
          day: day,
          isToday: isToday,
          activeCount: sortedLogs.length,
          logs: displayLogs,
          colors: colors,
          onDeleteLog: (TodoCheckinRow row) => unawaited(_deleteLog(row)),
          onRestoreLog: (TodoCheckinRow row) => unawaited(_restoreLog(row)),
        ),
      ],
    );
  }

  Widget _buildConnectedBar(
    BuildContext context, {
    required AppLocalizations l10n,
    required TodoHabitColors colors,
    required List<TodoCheckinRow> sortedLogs,
    required bool canFocus,
    required TodoFocusRun? focusRun,
    required int quickCount,
  }) {
    final theme = Theme.of(context);
    final entry = widget.entry;
    final habit = entry.habit;
    final day = widget.day;
    TextStyle? segStyle(Color color) => theme.textTheme.labelLarge?.copyWith(
      fontSize: 14.5,
      fontWeight: FontWeight.w700,
      color: color,
    );

    final items = <HabitConnectedBarItem>[
      HabitConnectedBarItem(
        flex: 0.78,
        background: colors.container,
        foreground: colors.onContainer,
        tooltip: l10n.todoHabitUndoLastLog,
        onTap: sortedLogs.isEmpty
            ? null
            : () => unawaited(_deleteLog(sortedLogs.last)),
        child: const FaIcon(FontAwesomeIcons.rotateLeft, size: 17),
      ),
    ];

    if (habit.kind == TodoHabitKind.check) {
      items.add(
        HabitConnectedBarItem(
          flex: 2.2,
          background: colors.accent,
          foreground: colors.onAccent,
          onTap: () => unawaited(logTodoHabit(ref, entry, 1, day: day)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              FaIcon(FontAwesomeIcons.check, size: 15, color: colors.onAccent),
              const SizedBox(width: 6),
              Text(l10n.todoHabitCheckIn, style: segStyle(colors.onAccent)),
            ],
          ),
        ),
      );
    } else {
      if (canFocus) {
        final focusing = focusRun != null;
        final focusingThis = focusRun?.todoId == entry.id;
        final focusLabel = focusingThis
            ? l10n.todoHabitFocusing
            : focusing
            ? l10n.todoFocusBackToPage
            : l10n.todoFocusAction;
        items.add(
          HabitConnectedBarItem(
            flex: 1.55,
            background: colors.accent,
            foreground: colors.onAccent,
            onTap: focusing
                ? () => unawaited(openTodoFocusPage(context))
                : () => unawaited(startTodoFocus(context, ref, entry.row)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (focusing)
                  HabitPulseDot(
                    color: colors.onAccent,
                    size: 7,
                    animate: !focusRun.paused,
                  )
                else
                  FaIcon(
                    FontAwesomeIcons.play,
                    size: 12,
                    color: colors.onAccent,
                  ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    focusLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: segStyle(colors.onAccent),
                  ),
                ),
              ],
            ),
          ),
        );
      }
      final quickPresets = habit.presets
          .take(quickCount)
          .toList(growable: false);
      for (var i = 0; i < quickPresets.length; i++) {
        final preset = quickPresets[i];
        final isPrimary = !canFocus && i == 0;
        final bg = isPrimary ? colors.accent : colors.container;
        final fg = isPrimary ? colors.onAccent : colors.onContainer;
        final text = canFocus
            ? '+${TodoHabitFormat.number(preset)}'
            : i == 0 && habit.kind == TodoHabitKind.amount
            ? '+${TodoHabitFormat.value(l10n, habit, preset)}'
            : i == 0
            ? TodoHabitFormat.increment(l10n, habit, preset)
            : '+${TodoHabitFormat.number(preset)}';
        items.add(
          HabitConnectedBarItem(
            flex: canFocus
                ? 0.85
                : isPrimary
                ? 1.35
                : 0.95,
            background: bg,
            foreground: fg,
            tooltip: canFocus || i > 0
                ? TodoHabitFormat.increment(l10n, habit, preset)
                : null,
            onTap: () => unawaited(logTodoHabit(ref, entry, preset, day: day)),
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: segStyle(fg),
            ),
          ),
        );
      }
      final customFg = _customOpen ? colors.onAccent : colors.onContainer;
      items.add(
        HabitConnectedBarItem(
          flex: 1.0,
          selected: _customOpen,
          background: _customOpen ? colors.accent : colors.container,
          foreground: customFg,
          onTap: () => setState(() => _customOpen = !_customOpen),
          child: Text(
            l10n.todoHabitLogCustom,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: segStyle(customFg),
          ),
        ),
      );
    }

    return HabitConnectedBar(items: items);
  }
}

class _HeroRingCenter extends StatelessWidget {
  const _HeroRingCenter({
    required this.entry,
    required this.span,
    required this.reached,
    required this.isToday,
    required this.colors,
  });

  final TodoHabitEntry entry;
  final ({double value, double fraction, bool reached, bool over, bool rest})
  span;
  final bool reached;
  final bool isToday;
  final TodoHabitColors colors;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final glassField = AppGlassField.of(context);
    final habit = entry.habit;
    final goal = TodoHabitFormat.value(l10n, habit, habit.goal);

    final Color chipBg;
    final Color chipFg;
    if (span.over) {
      chipBg = scheme.error;
      chipFg = scheme.onError;
    } else if (reached) {
      chipBg = colors.accent;
      chipFg = colors.onAccent;
    } else {
      chipBg = glassField?.fill ?? scheme.surfaceContainerLow;
      chipFg = scheme.onSurfaceVariant;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          FittedBox(
            fit: BoxFit.scaleDown,
            child: AnimatedRollingText(
              TodoHabitFormat.number(span.value),
              style: habitDigitsStyle(
                theme.textTheme.displayMedium,
                fontSize: 52,
                fontWeight: FontWeight.w700,
                height: 1.15,
                width: 110,
                opticalSize: 32,
                color: reached ? colors.onContainer : scheme.onSurface,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '/ $goal',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 15,
              color: reached
                  ? colors.onContainer.withValues(alpha: 0.78)
                  : scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 164),
            child: AnimatedContainer(
              duration: ExpressiveMotion.duration(
                context,
                ExpressiveMotion.standard,
              ),
              curve: ExpressiveMotion.habitEffectsCurve,
              height: 26,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: chipBg,
                borderRadius: BorderRadius.circular(13),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (reached) ...<Widget>[
                    FaIcon(FontAwesomeIcons.check, size: 11, color: chipFg),
                    const SizedBox(width: 4),
                  ],
                  Flexible(
                    child: Text(
                      _statusText(l10n),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: chipFg,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _statusText(AppLocalizations l10n) {
    final habit = entry.habit;
    if (span.rest) return l10n.todoHabitRestLabel;
    final gap = TodoHabitRules.roundValue((habit.goal - span.value).abs());
    if (habit.atLeast) {
      if (span.reached) {
        if (gap > 0) {
          return l10n.todoHabitDetailReachedExtra(
            TodoHabitFormat.value(l10n, habit, gap),
          );
        }
        return isToday
            ? l10n.todoHabitDetailReachedToday
            : l10n.todoHabitReached;
      }
      return l10n.todoHabitRemaining(TodoHabitFormat.value(l10n, habit, gap));
    }
    return span.over
        ? l10n.todoHabitOver(TodoHabitFormat.value(l10n, habit, gap))
        : l10n.todoHabitAllowance(TodoHabitFormat.value(l10n, habit, gap));
  }
}

class _InlineCustomInput extends StatelessWidget {
  const _InlineCustomInput({
    required this.habit,
    required this.colors,
    required this.controller,
    required this.focusNode,
    required this.valid,
    required this.onSubmit,
    required this.extraPresets,
    required this.onLogPreset,
  });

  final TodoHabit habit;
  final TodoHabitColors colors;
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool valid;
  final VoidCallback onSubmit;
  final List<double> extraPresets;
  final ValueChanged<double> onLogPreset;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final glassField = AppGlassField.of(context);
    final unit = habit.kind == TodoHabitKind.duration
        ? l10n.todoHabitMinutesUnit
        : habit.unit;

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: focusNode.requestFocus,
                  child: Container(
                    height: 52,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(
                      color: glassField?.fill ?? scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(16),
                      border: switch (glassField?.border) {
                        final BorderSide side => Border.fromBorderSide(side),
                        null => null,
                      },
                    ),
                    child: Row(
                      children: <Widget>[
                        Text(
                          l10n.todoHabitCustomEntryPrefix,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 13,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ValueListenableBuilder<TextEditingValue>(
                            valueListenable: controller,
                            builder:
                                (
                                  BuildContext context,
                                  TextEditingValue value,
                                  Widget? child,
                                ) {
                                  // InputDecorator 固定按输入样式的基线定位 hint；留空时
                                  // 暂用与 hint 相同的 14px 字阶，避免 20px 数字基线把
                                  // “数值”往下拽出编辑框中线。
                                  final empty = value.text.isEmpty;
                                  return TextField(
                                    controller: controller,
                                    focusNode: focusNode,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    textInputAction: TextInputAction.done,
                                    textAlign: TextAlign.right,
                                    onSubmitted: (_) => onSubmit(),
                                    contextMenuBuilder:
                                        appTextContextMenuBuilder,
                                    style: empty
                                        ? theme.textTheme.bodyMedium?.copyWith(
                                            fontSize: 14,
                                            color: scheme.onSurface,
                                          )
                                        : habitDigitsStyle(
                                            theme.textTheme.titleLarge,
                                            fontSize: 20,
                                            fontWeight: FontWeight.w700,
                                            color: scheme.onSurface,
                                          ),
                                    decoration: habitBareInputDecoration(
                                      hintText: l10n.todoHabitGoalHint,
                                      hintStyle: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            fontSize: 14,
                                            color: scheme.onSurfaceVariant
                                                .withValues(alpha: 0.6),
                                          ),
                                      hintFadeDuration: Duration.zero,
                                    ),
                                  );
                                },
                          ),
                        ),
                        if (unit.isNotEmpty) ...<Widget>[
                          const SizedBox(width: 8),
                          Text(
                            unit,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontSize: 14,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              HabitPressable(
                onTap: valid ? onSubmit : null,
                minHeight: 52,
                borderRadius: 26,
                pressedRadius: 12,
                backgroundColor: valid
                    ? colors.accent
                    : colors.accent.withValues(alpha: 0.45),
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: Center(
                  child: Text(
                    l10n.todoHabitLogOne,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: colors.onAccent,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (extraPresets.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final preset in extraPresets)
                  HabitPressable(
                    onTap: () => onLogPreset(preset),
                    minHeight: 36,
                    borderRadius: 18,
                    pressedRadius: 10,
                    backgroundColor: colors.container,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Center(
                      child: Text(
                        TodoHabitFormat.increment(l10n, habit, preset),
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: colors.onContainer,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

@immutable
class _DisplayLog {
  const _DisplayLog({required this.row, required this.deleted});

  final TodoCheckinRow row;
  final bool deleted;
}

class _DayLogsCard extends StatelessWidget {
  const _DayLogsCard({
    required this.entry,
    required this.day,
    required this.isToday,
    required this.activeCount,
    required this.logs,
    required this.colors,
    required this.onDeleteLog,
    required this.onRestoreLog,
  });

  final TodoHabitEntry entry;
  final DateTime day;
  final bool isToday;
  final int activeCount;
  final List<_DisplayLog> logs;
  final TodoHabitColors colors;
  final ValueChanged<TodoCheckinRow> onDeleteLog;
  final ValueChanged<TodoCheckinRow> onRestoreLog;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final glassField = AppGlassField.of(context);
    final cardBg = ExpressiveSurfaces.cardColor(scheme);
    final habit = entry.habit;
    final dayVal = entry.progress.valueOn(day);
    final totalText = TodoHabitFormat.value(l10n, habit, dayVal);
    final title = isToday
        ? l10n.todoHabitTodayLogsTitle
        : l10n.todoHabitDayLogsTitle(
            DateFormat.MMMd(l10n.localeName).format(day),
          );
    final totalTemplate = l10n.todoHabitTotalPrefix('\u0000');
    final markerIdx = totalTemplate.indexOf('\u0000');

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: glassField?.fill ?? scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(24),
        border: switch (glassField?.border) {
          final BorderSide side => Border.fromBorderSide(side),
          null => null,
        },
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 6),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Row(
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        height: 22,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(11),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          '$activeCount',
                          style: habitDigitsStyle(
                            theme.textTheme.labelSmall,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (markerIdx >= 0) ...<Widget>[
                  const SizedBox(width: 12),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 160),
                    child: Text.rich(
                      TextSpan(
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 13,
                          color: scheme.onSurfaceVariant,
                        ),
                        children: <InlineSpan>[
                          if (markerIdx > 0)
                            TextSpan(
                              text: totalTemplate.substring(0, markerIdx),
                            ),
                          TextSpan(
                            text: totalText,
                            style: habitDigitsStyle(
                              theme.textTheme.bodySmall,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: scheme.onSurface,
                            ),
                          ),
                          if (markerIdx + 1 < totalTemplate.length)
                            TextSpan(
                              text: totalTemplate.substring(markerIdx + 1),
                            ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (logs.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
              child: Text(
                l10n.todoHabitLogsEmpty,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 13,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            )
          else
            for (final item in logs)
              _LogRow(
                key: ValueKey<String>(item.row.checkinId),
                log: item.row,
                deleted: item.deleted,
                habit: habit,
                accentColor: colors.accent,
                badgeBackground: cardBg,
                onDelete: () => onDeleteLog(item.row),
                onRestore: () => onRestoreLog(item.row),
              ),
        ],
      ),
    );
  }
}

class _LogRow extends StatelessWidget {
  const _LogRow({
    super.key,
    required this.log,
    required this.deleted,
    required this.habit,
    required this.accentColor,
    required this.badgeBackground,
    required this.onDelete,
    required this.onRestore,
  });

  final TodoCheckinRow log;
  final bool deleted;
  final TodoHabit habit;
  final Color accentColor;
  final Color badgeBackground;
  final VoidCallback onDelete;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rest = TodoCheckinKind.of(log.kind) == TodoCheckinKind.rest;
    final amount = rest
        ? l10n.todoHabitRestLabel
        : habit.kind == TodoHabitKind.check
        ? l10n.todoHabitCheckIn
        : '+${TodoHabitFormat.value(l10n, habit, log.value)}';
    final muted = scheme.onSurfaceVariant.withValues(alpha: 0.5);

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(18, 0, 10, 0),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 44,
              child: Text(
                DateFormat.Hm(l10n.localeName).format(log.createdAt),
                style: habitDigitsStyle(
                  theme.textTheme.bodySmall,
                  fontSize: 13,
                  color: deleted ? muted : scheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: deleted
                    ? scheme.outline.withValues(alpha: 0.4)
                    : rest
                    ? scheme.outline
                    : accentColor,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Row(
                children: <Widget>[
                  Flexible(
                    child: Text(
                      amount,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          habitDigitsStyle(
                            theme.textTheme.bodyLarge,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: deleted ? muted : scheme.onSurface,
                          )?.copyWith(
                            decoration: deleted
                                ? TextDecoration.lineThrough
                                : null,
                            decorationColor: muted,
                          ),
                    ),
                  ),
                  if (_fromFocus(log)) ...<Widget>[
                    const SizedBox(width: 8),
                    Container(
                      height: 20,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(
                        color: badgeBackground.withValues(
                          alpha: deleted ? 0.5 : 1.0,
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        l10n.todoFocusTitle,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: deleted ? muted : scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 4),
            IconButton(
              tooltip: deleted ? l10n.todoHabitRestoreLog : l10n.commonDelete,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 36, height: 36),
              style: IconButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: deleted ? onRestore : onDelete,
              icon: FaIcon(
                deleted ? FontAwesomeIcons.rotateLeft : FontAwesomeIcons.xmark,
                size: 14,
                color: deleted ? accentColor : scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

bool _fromFocus(TodoCheckinRow log) {
  try {
    final meta = jsonDecode(log.metadata);
    return meta is Map &&
        meta[TodoCheckinMetadataKeys.focusSessionId] is String;
  } on FormatException {
    return false;
  }
}
