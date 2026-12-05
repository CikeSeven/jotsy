import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_breakpoints.dart';
import '../../../app/theme/expressive_motion.dart';
import '../../app_surface/models/app_surface_enums.dart';
import '../../app_surface/widgets/app_page_background.dart';
import '../../diaries/controllers/diary_list_switch_motion.dart';
import '../../settings/providers/app_features_provider.dart';
import '../../widgets/app_top_bar.dart';
import '../../widgets/delayed_loading_indicator.dart';
import '../../widgets/expressive_button_group.dart';
import '../../widgets/expressive_entrance.dart';
import '../providers/todo_achievement_providers.dart';
import '../sections/todo_achievement_cards.dart';
import '../viewmodels/todo_achievements.dart';
import '../widgets/todo_achievement_focus_card.dart';
import '../widgets/todo_achievement_heatmap.dart';
import '../widgets/todo_achievement_hero.dart';
import '../widgets/todo_achievement_labels.dart';

/// 成就页（待办的二级页；入口为待办“更多”、待办设置、探索页成就卡与里程碑
/// 弹窗）：只做装配，数字来自 [todoAchievementsProvider] 与
/// [todoMilestoneBoardProvider]（按全部记录现算，不另存）。
///
/// 自上而下：统计范围（本周 / 本月 / 今年 / 全部，只在页面里记着）、有动静
/// 的天数大卡、四格数字、一路走来、专注（开着时）、近半年热力图、里程碑、
/// 个人最佳。各块错峰入场；打开时数字先写 0、下一帧换成真数字逐位滚上去，
/// 柱子与徽章随之长出（减少动画时直接到位）。
class TodoAchievementsPage extends ConsumerStatefulWidget {
  const TodoAchievementsPage({super.key});

  @override
  ConsumerState<TodoAchievementsPage> createState() =>
      _TodoAchievementsPageState();
}

class _TodoAchievementsPageState extends ConsumerState<TodoAchievementsPage> {
  TodoAchievementRange _range = TodoAchievementRange.year;
  bool _revealed = false;

  /// 记录已经完成过首见入场动画的区块 id；向下滑到新内容时仅首次播放一次，
  /// 配合保活壳上下反复滚动不再隐藏重播。
  final Set<String> _enteredBlocks = <String>{};

  /// 首屏首帧结束后置 true：首屏内区块按顺序错峰入场，之后下滑首次出现的
  /// 新区块立即入场（不再等 `stagger * index` 造成白屏空档）。
  bool _initialWaveComplete = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_revealed) return;
    if (ExpressiveMotion.duration(context, ExpressiveMotion.medium) ==
        Duration.zero) {
      _revealed = true;
      _initialWaveComplete = true;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _initialWaveComplete = true;
      if (!_revealed) setState(() => _revealed = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final data = ref.watch(todoAchievementsProvider);
    final board = ref.watch(todoMilestoneBoardProvider);
    final focusOn = ref.watch(
      appFeaturesProvider.select((features) => features.todoFocusEnabled),
    );
    return AppPageBackground(
      area: AppBackgroundArea.todos,
      child: Builder(
        builder: (BuildContext context) => Scaffold(
          backgroundColor: AppPageBackdrop.pageColorOf(context),
          appBar: AppTopBar(
            contentMaxWidth: AppContentWidth.form,
            title: Text(l10n.todoAchievementsTitle),
            leading: IconButton(
              tooltip: l10n.commonBack,
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const FaIcon(FontAwesomeIcons.angleLeft, size: 18),
            ),
          ),
          body: data == null || board == null
              ? const DelayedLoadingIndicator()
              : LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints constraints) {
                    final side = AppContentWidth.gutter(
                      constraints.maxWidth,
                      AppContentWidth.form,
                    );
                    final period = data.period(_range);
                    final blocks = <(String, Widget)>[
                      (
                        'range',
                        _RangeBar(
                          range: _range,
                          onChanged: (TodoAchievementRange range) =>
                              setState(() => _range = range),
                        ),
                      ),
                      (
                        'hero',
                        TodoAchievementHero(
                          period: period,
                          streak: data.activeStreak,
                          focusEnabled: focusOn,
                          revealed: _revealed,
                        ),
                      ),
                      if (data.isEmpty)
                        ('empty', _EmptyHint(text: l10n.todoAchieveEmpty)),
                      (
                        'tiles',
                        TodoAchievementTiles(
                          period: period,
                          focusEnabled: focusOn,
                          revealed: _revealed,
                        ),
                      ),
                      if (!data.isEmpty)
                        (
                          'journey',
                          TodoAchievementJourneyCard(
                            data: data,
                            focusEnabled: focusOn,
                          ),
                        ),
                      if (focusOn && data.totalFocusSessions > 0)
                        (
                          'focus',
                          TodoAchievementFocusCard(
                            data: data,
                            period: period,
                            revealed: _revealed,
                          ),
                        ),
                      if (!data.isEmpty)
                        ('heatmap', TodoAchievementHeatmap(data: data)),
                      (
                        'milestones',
                        TodoAchievementMilestonesCard(
                          board: board,
                          revealed: _revealed,
                        ),
                      ),
                      if (!data.isEmpty)
                        (
                          'bests',
                          TodoAchievementBestsCard(
                            data: data,
                            focusEnabled: focusOn,
                          ),
                        ),
                    ];
                    return ListView.separated(
                      // 0 预加载区：屏外区块直到首次下滑进入视口才挂载并播一次入场，
                      // 配合 _AchievementOnceBlock 保活，上下反复滚动不再重播或闪隐。
                      scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                      padding: EdgeInsets.fromLTRB(side, 8, side, 32),
                      itemCount: blocks.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                      itemBuilder: (BuildContext context, int index) {
                        final (id, child) = blocks[index];
                        final shouldAnimate = !_enteredBlocks.contains(id);
                        final delay = _initialWaveComplete
                            ? Duration.zero
                            : DiaryListSwitchMotion.stagger * index;
                        return _AchievementOnceBlock(
                          key: ValueKey<String>(id),
                          shouldAnimate: shouldAnimate,
                          delay: delay,
                          onEntered: () => _enteredBlocks.add(id),
                          child: child,
                        );
                      },
                    );
                  },
                ),
        ),
      ),
    );
  }
}

/// 成就页单区块的一次性入场 + 保活壳：首次进入视口时播一次 [ExpressiveEntrance]，
/// 之后保持状态不被列表回收，上下滑动不会再次隐藏或重播内部图表/徽章动画。
class _AchievementOnceBlock extends StatefulWidget {
  const _AchievementOnceBlock({
    super.key,
    required this.shouldAnimate,
    required this.delay,
    required this.onEntered,
    required this.child,
  });

  final bool shouldAnimate;
  final Duration delay;
  final VoidCallback onEntered;
  final Widget child;

  @override
  State<_AchievementOnceBlock> createState() => _AchievementOnceBlockState();
}

class _AchievementOnceBlockState extends State<_AchievementOnceBlock>
    with AutomaticKeepAliveClientMixin {
  late final bool _animate = widget.shouldAnimate;
  late final Duration _delay = widget.delay;

  @override
  void initState() {
    super.initState();
    widget.onEntered();
  }

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (!_animate) return widget.child;
    return ExpressiveEntrance(delay: _delay, child: widget.child);
  }
}

/// 统计范围：四段连接按钮组。
class _RangeBar extends StatelessWidget {
  const _RangeBar({required this.range, required this.onChanged});

  final TodoAchievementRange range;
  final ValueChanged<TodoAchievementRange> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Semantics(
      label: l10n.todoAchieveRangeLabel,
      container: true,
      child: ExpressiveButtonGroup<TodoAchievementRange>(
        minSegmentWidth: 64,
        segments: <ButtonSegment<TodoAchievementRange>>[
          for (final value in TodoAchievementRange.values)
            ButtonSegment<TodoAchievementRange>(
              value: value,
              label: Text(TodoAchievementLabels.range(l10n, value)),
            ),
        ],
        selected: <TodoAchievementRange>{range},
        onSelectionChanged: (Set<TodoAchievementRange> value) =>
            onChanged(value.single),
      ),
    );
  }
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
