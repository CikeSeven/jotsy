import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../core/database/app_database.dart';
import '../../app_surface/widgets/app_glass_scope.dart';
import '../../app_surface/widgets/app_glass_surface.dart';
import '../../widgets/desktop_horizontal_scroll.dart';
import '../models/todo_focus_settings.dart';
import '../viewmodels/todo_focus_motion.dart';
import '../viewmodels/todo_focus_palette.dart';
import '../viewmodels/todo_habit_board.dart';
import 'todo_focus_custom_controls.dart';
import 'todo_focus_custom_tabs.dart';

/// 专注页内嵌抽屉面板的类型。
enum TodoFocusSheetKind { custom, picker }

/// 自定义面板的 5 个标签页。
enum TodoFocusCustomTab { look, digits, motion, sound, rhythm }

/// 专注页实时预览抽屉面板（对应原型 `.sheet` + `.scrim`）：
///
/// - 窄屏（`< 1024`）从底部滑起（自定义 63% 高度 / 关联待办 56% 高度），支持拖动手柄下拉关闭，
///   同时上方保留完整可见的真表盘实时预览；
/// - 宽窗口（`≥ 1024`）从右侧滑入 400dp 悬浮圆角侧边面板，左栏表盘全尺寸实时可见；
/// - 自动适配玻璃材质（`AppGlassComponent.sheets`）与减少动画设置。
class TodoFocusOverlaySheet extends StatefulWidget {
  const TodoFocusOverlaySheet({
    super.key,
    required this.kind,
    required this.activeTab,
    required this.isWide,
    required this.topBarBottom,
    required this.bottomSafeInset,
    required this.settings,
    required this.colors,
    required this.appScheme,
    required this.miniClock,
    required this.openTodos,
    this.habits = const <TodoHabitEntry>[],
    required this.listNamesById,
    required this.selectedTodoId,
    required this.onSelectTab,
    required this.onClose,
    required this.onUpdateSettings,
    required this.onResetSettings,
    required this.onPreviewShape,
    required this.onPickAmbience,
    required this.onTestChime,
    required this.onPreviewTick,
    required this.onPickTodo,
  });

  final TodoFocusSheetKind? kind;
  final TodoFocusCustomTab activeTab;
  final bool isWide;
  final double topBarBottom;
  final double bottomSafeInset;
  final TodoFocusSettings settings;
  final TodoFocusColors colors;
  final ColorScheme appScheme;
  final ValueNotifier<double> miniClock;
  final List<TodoRow> openTodos;

  /// 关联待办面板里列在待办前面的计时打卡。
  final List<TodoHabitEntry> habits;
  final Map<String, String> listNamesById;
  final String? selectedTodoId;
  final ValueChanged<TodoFocusCustomTab> onSelectTab;
  final VoidCallback onClose;
  final ValueChanged<TodoFocusSettings> onUpdateSettings;
  final VoidCallback onResetSettings;
  final ValueChanged<TodoFocusShape> onPreviewShape;
  final ValueChanged<TodoFocusAmbience> onPickAmbience;
  final VoidCallback onTestChime;
  final ValueChanged<double> onPreviewTick;
  final ValueChanged<TodoRow?> onPickTodo;

  @override
  State<TodoFocusOverlaySheet> createState() => _TodoFocusOverlaySheetState();
}

class _TodoFocusOverlaySheetState extends State<TodoFocusOverlaySheet> {
  final ScrollController _bodyScroll = ScrollController();
  double _dragDy = 0;
  bool _dragging = false;
  bool _resetArmed = false;
  Timer? _resetTimer;
  TodoFocusSheetKind _lastKind = TodoFocusSheetKind.custom;
  int _tabSlideDir = 1;

  @override
  void didUpdateWidget(covariant TodoFocusOverlaySheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.kind != null) {
      _lastKind = widget.kind!;
    }
    if (widget.kind != oldWidget.kind) {
      _dragDy = 0;
      _dragging = false;
      _clearResetArm();
    }
    if (widget.activeTab != oldWidget.activeTab) {
      _tabSlideDir = widget.activeTab.index >= oldWidget.activeTab.index
          ? 1
          : -1;
      if (_bodyScroll.hasClients) {
        _bodyScroll.jumpTo(0);
      }
    }
  }

  void _clearResetArm() {
    _resetTimer?.cancel();
    _resetTimer = null;
    if (_resetArmed) {
      setState(() => _resetArmed = false);
    }
  }

  void _handleResetTap() {
    if (!_resetArmed) {
      unawaited(HapticFeedback.selectionClick());
      setState(() => _resetArmed = true);
      _resetTimer?.cancel();
      _resetTimer = Timer(ExpressiveMotion.focusResetArm, () {
        if (mounted) setState(() => _resetArmed = false);
      });
      return;
    }
    _clearResetArm();
    unawaited(HapticFeedback.mediumImpact());
    widget.onResetSettings();
  }

  @override
  void dispose() {
    _resetTimer?.cancel();
    _bodyScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final open = widget.kind != null;
    final displayKind = widget.kind ?? _lastKind;
    final isPicker = displayKind == TodoFocusSheetKind.picker;
    final colors = widget.colors;
    final motion = FocusMotionSpec.of(widget.settings.motion.scheme);
    final spDef = FocusMotionSpec.sampled(motion.def);
    final spEf = FocusMotionSpec.sampled(motion.ef);
    final reduce = ExpressiveMotion.reduceMotion(context);
    final defDur = reduce ? Duration.zero : spDef.duration;
    final efDur = reduce ? Duration.zero : spEf.duration;
    final isGlass = AppGlass.of(context).isGlass(AppGlassComponent.sheets);

    final showScrim = open && (!widget.isWide || isPicker);
    final scrimOpacity = !showScrim ? 0.0 : (isPicker ? 0.32 : 0.16);

    final sheetBg = colors.isDark
        ? colors.scheme.surfaceContainerLow
        : colors.scheme.surfaceContainerLowest;

    Widget buildSheetInner() {
      final Widget pane = isPicker
          ? FocusTodoPickerList(
              openTodos: widget.openTodos,
              habits: widget.habits,
              listNamesById: widget.listNamesById,
              selectedTodoId: widget.selectedTodoId,
              colors: colors,
              onSelect: widget.onPickTodo,
            )
          : switch (widget.activeTab) {
              TodoFocusCustomTab.look => FocusLookTab(
                settings: widget.settings,
                colors: colors,
                appScheme: widget.appScheme,
                miniClock: widget.miniClock,
                onUpdate: widget.onUpdateSettings,
                onPreviewShape: widget.onPreviewShape,
              ),
              TodoFocusCustomTab.digits => FocusDigitsTab(
                settings: widget.settings,
                colors: colors,
                onUpdate: widget.onUpdateSettings,
              ),
              TodoFocusCustomTab.motion => FocusMotionTab(
                settings: widget.settings,
                colors: colors,
                onUpdate: widget.onUpdateSettings,
              ),
              TodoFocusCustomTab.sound => FocusSoundTab(
                settings: widget.settings,
                colors: colors,
                onUpdate: widget.onUpdateSettings,
                onPickAmbience: widget.onPickAmbience,
                onTestChime: widget.onTestChime,
                onPreviewTick: widget.onPreviewTick,
              ),
              TodoFocusCustomTab.rhythm => FocusRhythmTab(
                settings: widget.settings,
                colors: colors,
                onUpdate: widget.onUpdateSettings,
              ),
            };

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // 拖动把手（窄屏支持下拉关闭）
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragStart: widget.isWide
                ? null
                : (_) => setState(() => _dragging = true),
            onVerticalDragUpdate: widget.isWide
                ? null
                : (DragUpdateDetails d) {
                    setState(() {
                      _dragDy = (_dragDy + d.delta.dy).clamp(0.0, 600.0);
                    });
                  },
            onVerticalDragEnd: widget.isWide
                ? null
                : (DragEndDetails d) {
                    final velocity = d.primaryVelocity ?? 0;
                    final shouldClose =
                        _dragDy > 110 || (velocity > 500 && _dragDy > 24);
                    setState(() {
                      _dragging = false;
                      _dragDy = 0;
                    });
                    if (shouldClose) widget.onClose();
                  },
            child: SizedBox(
              height: widget.isWide ? 18 : 28,
              child: widget.isWide
                  ? null
                  : Center(
                      child: Container(
                        width: 32,
                        height: 4,
                        decoration: BoxDecoration(
                          color: colors.onSurfaceV.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
            ),
          ),
          // 标题行
          Padding(
            padding: const EdgeInsets.only(left: 24, right: 12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        isPicker
                            ? l10n.todoFocusLinkTodoTitle
                            : l10n.todoFocusCustomize,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                  ),
                  if (!isPicker)
                    AnimatedContainer(
                      duration: efDur,
                      curve: spEf.curve,
                      decoration: BoxDecoration(
                        color: _resetArmed
                            ? colors.scheme.errorContainer
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Material(
                        type: MaterialType.transparency,
                        borderRadius: BorderRadius.circular(20),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: _handleResetTap,
                          child: SizedBox(
                            height: 40,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  FaIcon(
                                    FontAwesomeIcons.rotateLeft,
                                    size: 13,
                                    color: _resetArmed
                                        ? colors.scheme.onErrorContainer
                                        : colors.ph,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    _resetArmed
                                        ? l10n.todoFocusResetConfirm
                                        : l10n.todoFocusReset,
                                    style: theme.textTheme.labelLarge?.copyWith(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: _resetArmed
                                          ? colors.scheme.onErrorContainer
                                          : colors.ph,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (widget.isWide)
                    IconButton(
                      tooltip: l10n.commonClose,
                      onPressed: widget.onClose,
                      icon: FaIcon(
                        FontAwesomeIcons.xmark,
                        size: 16,
                        color: colors.onSurfaceV,
                      ),
                    ),
                ],
              ),
            ),
          ),
          // 5 个标签页导航
          if (!isPicker)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
              child: DesktopHorizontalScroll(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: FocusConnectedGroup<TodoFocusCustomTab>(
                    selected: widget.activeTab,
                    colors: colors,
                    motionScheme: widget.settings.motion.scheme,
                    items: <FocusSegmentItem<TodoFocusCustomTab>>[
                      FocusSegmentItem<TodoFocusCustomTab>(
                        value: TodoFocusCustomTab.look,
                        label: l10n.todoFocusTabLook,
                      ),
                      FocusSegmentItem<TodoFocusCustomTab>(
                        value: TodoFocusCustomTab.digits,
                        label: l10n.todoFocusTabDigits,
                      ),
                      FocusSegmentItem<TodoFocusCustomTab>(
                        value: TodoFocusCustomTab.motion,
                        label: l10n.todoFocusTabMotion,
                      ),
                      FocusSegmentItem<TodoFocusCustomTab>(
                        value: TodoFocusCustomTab.sound,
                        label: l10n.todoFocusTabSound,
                      ),
                      FocusSegmentItem<TodoFocusCustomTab>(
                        value: TodoFocusCustomTab.rhythm,
                        label: l10n.todoFocusTabRhythm,
                      ),
                    ],
                    onSelect: (TodoFocusCustomTab t) {
                      unawaited(HapticFeedback.selectionClick());
                      widget.onSelectTab(t);
                    },
                  ),
                ),
              ),
            ),
          // 主体滚动内容（标签页切换带左右方向弹簧入场）
          Expanded(
            child: SingleChildScrollView(
              controller: _bodyScroll,
              padding: EdgeInsets.fromLTRB(
                20,
                4,
                20,
                28 + (widget.isWide ? 0 : widget.bottomSafeInset),
              ),
              child: AnimatedSwitcher(
                duration: defDur,
                switchInCurve: spDef.curve,
                switchOutCurve: spEf.curve,
                layoutBuilder:
                    (Widget? currentChild, List<Widget> previousChildren) {
                      return Stack(
                        alignment: Alignment.topCenter,
                        children: <Widget>[?currentChild],
                      );
                    },
                transitionBuilder: (Widget child, Animation<double> anim) {
                  if (isPicker || reduce) return child;
                  return FadeTransition(
                    opacity: anim,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: Offset(_tabSlideDir * 0.08, 0),
                        end: Offset.zero,
                      ).animate(anim),
                      child: child,
                    ),
                  );
                },
                child: KeyedSubtree(
                  key: ValueKey<String>(
                    isPicker ? 'picker' : widget.activeTab.name,
                  ),
                  child: pane,
                ),
              ),
            ),
          ),
        ],
      );
    }

    final borderRadius = widget.isWide
        ? BorderRadius.circular(28)
        : const BorderRadius.vertical(top: Radius.circular(28));

    final Widget sheetSurface = isGlass
        ? AppGlassSurface(
            component: AppGlassComponent.sheets,
            blur: AppGlassBlur.always,
            borderRadius: borderRadius,
            shadow: true,
            child: buildSheetInner(),
          )
        : DecoratedBox(
            decoration: BoxDecoration(
              color: sheetBg,
              borderRadius: borderRadius,
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: colors.scheme.shadow.withValues(alpha: 0.24),
                  blurRadius: 32,
                  offset: widget.isWide
                      ? const Offset(-4, 10)
                      : const Offset(0, -10),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: borderRadius,
              child: Material(
                type: MaterialType.transparency,
                child: buildSheetInner(),
              ),
            ),
          );

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final fullH = constraints.maxHeight;
        final sheetH = fullH * (isPicker ? 0.56 : 0.63);
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            // 遮罩层（窄屏从顶栏下方开始，保证顶栏自定义切换钮始终可点）
            Positioned(
              left: 0,
              right: 0,
              top: widget.isWide ? 0 : widget.topBarBottom,
              bottom: 0,
              child: IgnorePointer(
                ignoring: !showScrim,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onClose,
                  child: AnimatedContainer(
                    duration: efDur,
                    curve: spEf.curve,
                    color: colors.scheme.scrim.withValues(alpha: scrimOpacity),
                  ),
                ),
              ),
            ),
            // 抽屉本体
            if (widget.isWide)
              Positioned(
                top: 12,
                right: 12,
                bottom: 12,
                width: 400,
                child: IgnorePointer(
                  ignoring: !open,
                  child: ExcludeSemantics(
                    excluding: !open,
                    child: AnimatedSlide(
                      offset: open ? Offset.zero : const Offset(1.08, 0),
                      duration: defDur,
                      curve: spDef.curve,
                      child: sheetSurface,
                    ),
                  ),
                ),
              )
            else
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: IgnorePointer(
                  ignoring: !open,
                  child: ExcludeSemantics(
                    excluding: !open,
                    child: AnimatedContainer(
                      duration: _dragging ? Duration.zero : defDur,
                      curve: spDef.curve,
                      height: sheetH,
                      transform: Matrix4.translationValues(
                        0,
                        open ? _dragDy : sheetH + 24,
                        0,
                      ),
                      child: sheetSurface,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
