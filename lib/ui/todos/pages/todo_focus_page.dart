import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_breakpoints.dart';
import '../../../app/theme/app_fonts.dart';
import '../../../app/theme/expressive_motion.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/app_platform.dart';
import '../../../core/services/app_service.dart';
import '../../../core/services/desktop_window_service.dart';
import '../../../core/services/screen_wake_service.dart';
import '../../app_surface/models/app_surface_enums.dart';
import '../../app_surface/widgets/app_page_background.dart';
import '../../home/widgets/home_hint_visibility_scope.dart';
import '../../settings/providers/day_start_settings_provider.dart';
import '../controllers/todo_actions.dart';
import '../controllers/todo_focus_controller.dart';
import '../controllers/todo_focus_sound.dart';
import '../controllers/todo_navigation.dart';
import '../models/todo_focus_run.dart';
import '../models/todo_settings.dart';
import '../providers/todo_habit_providers.dart';
import '../providers/todo_providers.dart';
import '../sections/todo_habit_detail_sheet.dart';
import '../viewmodels/todo_focus_motion.dart';
import '../viewmodels/todo_focus_palette.dart';
import '../viewmodels/todo_habit_board.dart';
import '../widgets/todo_focus_ambient.dart';
import '../widgets/todo_focus_controls.dart';
import '../widgets/todo_focus_custom_controls.dart';
import '../widgets/todo_focus_custom_sheet.dart';
import '../widgets/todo_focus_dial.dart';
import '../widgets/todo_focus_dial_painter.dart';
import '../widgets/todo_focus_ended_panel.dart';
import '../widgets/todo_focus_fx.dart';
import '../widgets/todo_focus_journey.dart';
import '../widgets/todo_focus_task_card.dart';

/// 专注计时页（Material 3 Expressive 全面重构版）：
///
/// - 单一 [TodoFocusDial] 在准备 / 专注 / 休息 / 暂停 / 完成五态之间原地弹簧形变，
///   支持六种表盘画法（波纹、液面、刻度、扇面、分钟豆、极简）与 18 种有机容器形状；
/// - 准备态可沿表盘圆周拖动调节时长（5–120 分钟，5 分钟一档）并配有快捷连接按钮组、
///   关联待办卡、节奏概览卡与今日专注时间线卡；
/// - 一枚形变主按钮演完“开始专注 ⇄ 暂停 ⇄ 继续”，两侧结束（默认 700ms 长按防误触）与
///   `+5` / `跳过` 按钮从主按钮身后弹性弹出；
/// - 走完一刻原地收成徽章并描出对勾/闪电，同时全屏绽放冲击环与 46 枚几何彩屑，支持
///   5 秒可取消的自动开始倒计时；
/// - 内置实时预览自定义面板（窄屏底部抽屉 + 表盘自动上移缩放预览；宽屏 ≥ 1024 右侧
///   400dp 侧边面板），支持 5 个分页（外观 / 数字 / 动效 / 声音 / 节奏）；
/// - 纯净模式隐藏顶栏与卡片、放大表盘并居中显示当前时刻，3 秒无操作淡隐操控栏，手机端
///   同步 `immersiveSticky`，桌面端经 [DesktopWindowService] 切换无边框 / 原生全屏；
///   桌面端支持 `Space` / `+` / `Z` / `C` / `Esc` 快捷键；
/// - 计时状态全在 [todoFocusProvider]，离开页面计时照走；声音与屏幕常亮随生命周期自动回收。
class TodoFocusPage extends ConsumerStatefulWidget {
  const TodoFocusPage({super.key});

  @override
  ConsumerState<TodoFocusPage> createState() => _TodoFocusPageState();
}

class _TodoFocusPageState extends ConsumerState<TodoFocusPage>
    with TickerProviderStateMixin {
  static const double _topBarHeight = 56;

  late final Ticker _ticker = createTicker(_onTick);
  late final TodoFocusDialEngine _dialEngine;
  late final TodoFocusAmbientController _ambientCtrl;
  final TodoFocusFxController _fxCtrl = TodoFocusFxController();
  final ValueNotifier<double> _miniClock = ValueNotifier<double>(0);
  final GlobalKey _stackKey = GlobalKey();
  final GlobalKey _dialSlotKey = GlobalKey();

  Duration _lastTick = Duration.zero;
  Timer? _reducedClockTimer;
  Timer? _zenCalmTimer;
  Timer? _shapePreviewTimer;
  Timer? _ambiencePreviewTimer;
  Timer? _clockMinuteTimer;

  bool _zenMode = false;
  bool _zenCalm = false;
  bool _immersiveActive = false;
  String? _selectedTodoId;
  TodoFocusSheetKind? _sheetKind;
  TodoFocusCustomTab _customTab = TodoFocusCustomTab.look;
  TodoFocusShape? _previewShape;
  TodoFocusAmbience? _previewAmbience;

  DateTime? _breathOrigin;
  DateTime? _autoAdvanceAt;
  int _extendPulseToken = 0;
  int? _lastDigitValue;
  int _lastDigitDir = -1;
  int _lastTickSecond = -1;
  bool _tickHigh = false;
  int _liveDisplayEpoch = 0;
  double _lastDialSize = 300;
  bool _celebrationPending = false;
  bool _initialized = false;
  int _lastTickPreviewMs = 0;

  late TodoFocusSoundEngine _soundEngine;

  @override
  void initState() {
    super.initState();
    final initialSettings = ref.read(todoSettingsProvider).focus;
    _dialEngine = TodoFocusDialEngine(
      initialStyle: initialSettings.appearance.dial,
      initialShape: initialSettings.appearance.shapes.focus,
      initialFrac: initialSettings.focusMinutes / 60.0,
    );
    _ambientCtrl = TodoFocusAmbientController(
      initiallyVisible: initialSettings.appearance.ambient,
    );
    _soundEngine = ref.read(todoFocusSoundEngineProvider);
    _clockMinuteTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted) setState(() => _liveDisplayEpoch++);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      _syncEngineWithCurrentState(dt: 0);
    }
    _syncTickerAndTimers();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _reducedClockTimer?.cancel();
    _zenCalmTimer?.cancel();
    _shapePreviewTimer?.cancel();
    _ambiencePreviewTimer?.cancel();
    _clockMinuteTimer?.cancel();
    _dialEngine.dispose();
    _ambientCtrl.dispose();
    _fxCtrl.dispose();
    _miniClock.dispose();
    _syncImmersiveMode(active: false);
    unawaited(ScreenWakeService.setKeepScreenOn(false));
    unawaited(_soundEngine.stopAmbience());
    super.dispose();
  }

  void _syncImmersiveMode({required bool active}) {
    if (_immersiveActive == active) return;
    _immersiveActive = active;
    if (AppPlatform.isMobile) {
      unawaited(
        SystemChrome.setEnabledSystemUIMode(
          active ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
        ),
      );
      return;
    }
    if (AppPlatform.supportsDesktopFullScreen) {
      unawaited(DesktopWindowService.setFullScreen(active));
    }
  }

  void _syncWakeLock(TodoFocusState state, TodoFocusSettings settings) {
    final want =
        settings.keepScreenOn && state.run != null && !state.run!.paused;
    unawaited(ScreenWakeService.setKeepScreenOn(want));
  }

  void _syncAmbience(TodoFocusState state, TodoFocusSettings settings) {
    unawaited(_soundEngine.setAmbienceVolume(settings.sound.ambienceVolume));
    unawaited(_soundEngine.setChimeVolume(settings.sound.chimeVolume));
    unawaited(_soundEngine.setTickVolume(settings.sound.tickVolume));
    final run = state.run;
    final playing =
        run != null &&
        !run.paused &&
        (!run.phase.isBreak || settings.sound.duringBreak);
    final effective = playing
        ? settings.sound.ambience
        : (_previewAmbience ?? TodoFocusAmbience.none);
    unawaited(_soundEngine.setAmbience(effective.name));
  }

  void _previewTickVolume(double volume) {
    unawaited(_soundEngine.setTickVolume(volume));
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs - _lastTickPreviewMs < 180) return;
    _lastTickPreviewMs = nowMs;
    final state = ref.read(todoFocusProvider);
    final settings = ref.read(todoSettingsProvider).focus;
    // 运行中且已开启秒针滴答时本身每秒都在响，避免叠加双响。
    if (state.run != null && !state.run!.paused && settings.sound.tick) return;
    _tickHigh = !_tickHigh;
    unawaited(_soundEngine.playTick(high: _tickHigh));
  }

  void _syncTickerAndTimers() {
    if (!mounted) return;
    final reduce = ExpressiveMotion.reduceMotion(context);
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    final state = ref.read(todoFocusProvider);
    final running = state.run != null && !state.run!.paused;

    if (!reduce && tickerEnabled) {
      if (!_ticker.isActive) {
        _lastTick = Duration.zero;
        unawaited(_ticker.start());
      }
      _reducedClockTimer?.cancel();
      _reducedClockTimer = null;
    } else {
      if (_ticker.isActive) _ticker.stop();
      _reducedClockTimer?.cancel();
      if (running || _autoAdvanceAt != null) {
        _reducedClockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
          if (!mounted) return;
          _syncEngineWithCurrentState(dt: 1.0);
          _handleAutoAdvanceAndSecondTick();
          setState(() => _liveDisplayEpoch++);
        });
      } else {
        _reducedClockTimer = null;
      }
    }
  }

  void _onTick(Duration elapsed) {
    if (!mounted) return;
    final dt = _lastTick == Duration.zero
        ? 1 / 60.0
        : ((elapsed - _lastTick).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _lastTick = elapsed;

    final reduce = ExpressiveMotion.reduceMotion(context);
    _syncEngineWithCurrentState(dt: dt);
    _fxCtrl.step(dt);

    final state = ref.read(todoFocusProvider);
    final settings = ref.read(todoSettingsProvider).focus;
    final zenOn = _zenMode && state.run != null;
    _ambientCtrl.step(
      dt,
      enabled: settings.appearance.ambient,
      zen: zenOn,
      reduceMotion: reduce,
    );

    if (_sheetKind == TodoFocusSheetKind.custom &&
        _customTab == TodoFocusCustomTab.look &&
        !reduce) {
      _miniClock.value += dt;
    }

    if (_handleAutoAdvanceAndSecondTick()) {
      setState(() => _liveDisplayEpoch++);
    }
  }

  void _syncEngineWithCurrentState({required double dt}) {
    final state = ref.read(todoFocusProvider);
    final settings = ref.read(todoSettingsProvider).focus;
    final now = ref.read(todoNowProvider)();
    final reduce = mounted && ExpressiveMotion.reduceMotion(context);
    final motion = FocusMotionSpec.of(settings.motion.scheme);

    _dialEngine.setStyle(settings.appearance.dial, motion);
    _dialEngine.setShape(_shapeFor(state, settings), motion);

    final run = state.run;
    final ended = state.ended;
    final FocusDialInput input;
    if (run != null) {
      final el = run.elapsedPrecise(now);
      final planned = math.max(1, run.plannedSeconds).toDouble();
      final frac = settings.digits.mode == TodoFocusDigitMode.countup
          ? el / planned
          : (planned - el) / planned;
      input = FocusDialInput(
        mode: FocusDialMode.run,
        paused: run.paused,
        frac: frac,
        remainSec: planned - el,
        elapsedSec: el,
        planMin: planned / 60.0,
        breath: _breathValue(run, settings, reduce),
        waveMul: settings.motion.wave,
        spinMul: settings.motion.spin,
      );
    } else if (ended != null) {
      input = FocusDialInput(
        mode: FocusDialMode.ended,
        paused: false,
        frac: 0,
        remainSec: 0,
        elapsedSec: 0,
        planMin: math.max(1, ended.focusedSeconds / 60.0),
        breath: 0,
        waveMul: settings.motion.wave,
        spinMul: settings.motion.spin,
      );
    } else {
      input = FocusDialInput(
        mode: FocusDialMode.idle,
        paused: false,
        frac: settings.focusMinutes / 60.0,
        remainSec: settings.focusMinutes * 60.0,
        elapsedSec: 0,
        planMin: settings.focusMinutes.toDouble(),
        breath: 0,
        waveMul: settings.motion.wave,
        spinMul: settings.motion.spin,
      );
    }

    _dialEngine.step(
      dt,
      input: input,
      motion: motion,
      reduceMotion: reduce,
      dialSize: _lastDialSize,
    );
  }

  /// 检查每秒数字变化、秒针滴答、呼吸引导文本切换与 5 秒自动开始倒计时。
  bool _handleAutoAdvanceAndSecondTick() {
    var needsRebuild = false;
    final state = ref.read(todoFocusProvider);
    final settings = ref.read(todoSettingsProvider).focus;
    final now = ref.read(todoNowProvider)();
    final run = state.run;

    if (run != null && !run.paused) {
      final sec = run.elapsed(now);
      if (sec != _lastTickSecond) {
        if (_lastTickSecond >= 0 && settings.sound.tick) {
          _tickHigh = !_tickHigh;
          unawaited(_soundEngine.playTick(high: _tickHigh));
        }
        _lastTickSecond = sec;
        needsRebuild = true;
      }
      if (run.phase.isBreak && settings.motion.breathing) {
        // 呼吸文字在 4s/10s 处切换，每帧检测很轻，直接随秒刷新即可。
      }
    } else {
      _lastTickSecond = -1;
    }

    final autoAt = _autoAdvanceAt;
    if (autoAt != null) {
      final leftMs = autoAt.difference(DateTime.now()).inMilliseconds;
      needsRebuild = true;
      if (leftMs <= 0) {
        _autoAdvanceAt = null;
        final ended = state.ended;
        final controller = ref.read(todoFocusProvider.notifier);
        if (ended != null) {
          if (ended.phase == TodoFocusPhase.focus) {
            unawaited(controller.startBreak());
          } else {
            unawaited(controller.startNext());
          }
        }
      }
    }
    return needsRebuild;
  }

  TodoFocusShape _shapeFor(TodoFocusState state, TodoFocusSettings settings) {
    final preview = _previewShape;
    if (preview != null) return preview;
    final shapes = settings.appearance.shapes;
    if (state.ended != null) return shapes.done;
    final run = state.run;
    if (run != null) {
      if (run.paused) return shapes.pause;
      if (run.phase.isBreak) return shapes.breakShape;
      return shapes.focus;
    }
    return shapes.focus;
  }

  double _breathValue(
    TodoFocusRun? run,
    TodoFocusSettings settings,
    bool reduce,
  ) {
    if (run == null ||
        run.paused ||
        !run.phase.isBreak ||
        !settings.motion.breathing ||
        reduce) {
      return 0;
    }
    final origin = _breathOrigin ??= DateTime.now();
    final u = (DateTime.now().difference(origin).inMilliseconds / 1000.0) % 10;
    double ease(double x) => 0.5 - 0.5 * math.cos(math.pi * x);
    return u < 4 ? ease(u / 4) : 1 - ease((u - 4) / 6);
  }

  String? _breathLabel(
    AppLocalizations l10n,
    TodoFocusRun? run,
    TodoFocusSettings settings,
    bool reduce,
  ) {
    if (run == null ||
        run.paused ||
        !run.phase.isBreak ||
        !settings.motion.breathing ||
        reduce) {
      return null;
    }
    final origin = _breathOrigin ??= DateTime.now();
    final u = (DateTime.now().difference(origin).inMilliseconds / 1000.0) % 10;
    return u < 4 ? l10n.todoFocusBreathInhale : l10n.todoFocusBreathExhale;
  }

  void _setZenMode(bool on) {
    final hasRun = ref.read(todoFocusProvider).run != null;
    final next = on && hasRun;
    if (_zenMode == next) return;
    setState(() {
      _zenMode = next;
      _zenCalm = false;
      if (next) _sheetKind = null;
    });
    _syncImmersiveMode(active: next);
    _resetZenCalmTimer();
  }

  void _resetZenCalmTimer() {
    _zenCalmTimer?.cancel();
    if (_zenMode) {
      if (_zenCalm) setState(() => _zenCalm = false);
      _zenCalmTimer = Timer(ExpressiveMotion.focusZenCalmDelay, () {
        if (mounted && _zenMode) setState(() => _zenCalm = true);
      });
    } else if (_zenCalm) {
      setState(() => _zenCalm = false);
    }
  }

  void _openSheet(TodoFocusSheetKind kind, [TodoFocusCustomTab? tab]) {
    if (_zenMode) _setZenMode(false);
    setState(() {
      _sheetKind = kind;
      if (tab != null) _customTab = tab;
    });
  }

  void _closeSheet() {
    if (_sheetKind == null) return;
    setState(() => _sheetKind = null);
  }

  void _previewShapeTemporarily(TodoFocusShape shape) {
    _shapePreviewTimer?.cancel();
    setState(() => _previewShape = shape);
    final motion = FocusMotionSpec.of(
      ref.read(todoSettingsProvider).focus.motion.scheme,
    );
    _dialEngine.setShape(shape, motion);
    _shapePreviewTimer = Timer(ExpressiveMotion.focusShapePreview, () {
      if (!mounted) return;
      setState(() => _previewShape = null);
      _syncEngineWithCurrentState(dt: 0);
    });
  }

  void _previewAmbienceIfIdle(TodoFocusAmbience ambience) {
    final state = ref.read(todoFocusProvider);
    final settings = ref.read(todoSettingsProvider).focus;
    if (state.run != null && !state.run!.paused) {
      _syncAmbience(
        state,
        settings.copyWith(sound: settings.sound.copyWith(ambience: ambience)),
      );
      return;
    }
    _ambiencePreviewTimer?.cancel();
    _previewAmbience = ambience == TodoFocusAmbience.none ? null : ambience;
    _syncAmbience(state, settings);
    if (_previewAmbience != null) {
      _ambiencePreviewTimer = Timer(ExpressiveMotion.focusAmbiencePreview, () {
        if (!mounted) return;
        _previewAmbience = null;
        _syncAmbience(
          ref.read(todoFocusProvider),
          ref.read(todoSettingsProvider).focus,
        );
      });
    }
  }

  void _triggerCelebration(TodoFocusColors colors) {
    final settings = ref.read(todoSettingsProvider).focus;
    if (!settings.motion.celebrate || ExpressiveMotion.reduceMotion(context)) {
      return;
    }
    _celebrationPending = true;
    Timer(ExpressiveMotion.focusStaggerBase, () {
      if (!mounted || !_celebrationPending) return;
      _celebrationPending = false;
      final stackBox =
          _stackKey.currentContext?.findRenderObject() as RenderBox?;
      final dialBox =
          _dialSlotKey.currentContext?.findRenderObject() as RenderBox?;
      Offset center;
      if (stackBox != null &&
          dialBox != null &&
          stackBox.hasSize &&
          dialBox.hasSize) {
        final topLeft = dialBox.localToGlobal(Offset.zero, ancestor: stackBox);
        center = Offset(
          topLeft.dx + dialBox.size.width / 2,
          topLeft.dy + _lastDialSize * 0.29,
        );
      } else {
        final size = MediaQuery.sizeOf(context);
        center = Offset(size.width / 2, size.height * 0.30);
      }
      _fxCtrl.celebrate(
        center: center,
        ringRadius: _lastDialSize * 0.26,
        ringColor: colors.ph,
        confettiColors: <Color>[
          colors.scheme.primary,
          colors.scheme.tertiary,
          colors.scheme.secondary,
          colors.scheme.primaryContainer,
          colors.scheme.tertiaryContainer,
          colors.ph,
        ],
      );
    });
  }

  void _showNotice(String text, {SnackBarAction? action}) {
    if (!mounted) return;
    unawaited(
      HomeHintVisibilityScope.showTrackedSnackBar(
        context: context,
        snackBar: SnackBar(
          content: Text(text),
          action: action,
          persist: action == null ? null : false,
        ),
      ),
    );
  }

  void _saveFocusSettings(TodoFocusSettings next) {
    final service = ref.read(settingsServiceProvider).asData?.value;
    if (service == null) return;
    final todoSettings = ref.read(todoSettingsProvider);
    if (todoSettings.focus == next) return;
    unawaited(saveTodoSettings(service, todoSettings.copyWith(focus: next)));
  }

  void _setFocusMinutes(int minutes, {required bool fromPreset}) {
    final clamped = minutes.clamp(
      TodoFocusSettings.minFocusMinutes,
      TodoFocusSettings.maxFocusMinutes,
    );
    final current = ref.read(todoSettingsProvider).focus;
    if (clamped == current.focusMinutes) return;
    unawaited(HapticFeedback.selectionClick());
    unawaited(_soundEngine.playClick(major: clamped % 15 == 0));
    _dialEngine.pulse(
      FocusMotionSpec.of(current.motion.scheme),
      strength: fromPreset ? 0.8 : 0.35,
    );
    _saveFocusSettings(current.copyWith(focusMinutes: clamped));
  }

  TodoRow? _resolveSelectedTodo(
    List<TodoRow> openTodos,
    List<TodoHabitEntry> habits,
  ) {
    final id = _selectedTodoId;
    if (id == null) return null;
    for (final entry in habits) {
      if (entry.id == id) return entry.row;
    }
    for (final todo in openTodos) {
      if (todo.todoId == id) return todo;
    }
    return null;
  }

  static String _hhmm(DateTime t) =>
      '${t.hour}:${t.minute.toString().padLeft(2, '0')}';

  static double _computeDialSize({
    required double width,
    required double height,
    required bool isWide,
    required bool zenOn,
  }) {
    if (zenOn) {
      return isWide
          ? (height * 0.62).clamp(280.0, 460.0)
          : math.min(width - 40, height * 0.50).clamp(240.0, 380.0);
    }
    if (isWide) {
      return math
          .min((width - 400 - 140) * 0.82, height * 0.56)
          .clamp(240.0, 380.0);
    }
    return math.min(width - 80, (height - 94) * 0.40).clamp(200.0, 320.0);
  }

  ({String text, String unit, int val}) _digitDisplay(
    AppLocalizations l10n,
    TodoFocusState state,
    TodoFocusSettings settings,
    DateTime now,
  ) {
    final run = state.run;
    final d = settings.digits;
    double sec;
    var countUp = false;
    if (run != null) {
      final el = run.elapsedPrecise(now);
      if (d.mode == TodoFocusDigitMode.countup) {
        sec = el;
        countUp = true;
      } else {
        sec = run.plannedSeconds - el;
      }
    } else {
      sec = settings.focusMinutes * 60.0;
    }
    if (!d.seconds) {
      final mm = countUp ? (sec / 60).floor() : (sec / 60).ceil();
      return (text: '$mm', unit: l10n.todoFocusMinuteUnit, val: mm);
    }
    final s = countUp ? sec.floor() : sec.ceil();
    final clamped = s < 0 ? 0 : s;
    final hh = clamped ~/ 3600;
    final mm = (clamped % 3600) ~/ 60;
    final ss = clamped % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    final text = hh > 0 ? '$hh:${two(mm)}:${two(ss)}' : '${two(mm)}:${two(ss)}';
    return (text: text, unit: '', val: clamped);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final appTheme = Theme.of(context);
    final appScheme = appTheme.colorScheme;
    final state = ref.watch(todoFocusProvider);
    final todoSettings = ref.watch(todoSettingsProvider);
    final settings = todoSettings.focus;
    final nowFn = ref.watch(todoNowProvider);
    final now = nowFn();
    final today = ref.watch(todoTodayProvider);
    final boundary = ref.watch(todoDayBoundaryProvider);
    final todaySessions =
        ref.watch(todoFocusRowsSinceProvider(boundary.dayStart(today))).value ??
        const <TodoFocusRow>[];
    final todaySeconds = todaySessions.fold<int>(
      0,
      (int s, TodoFocusRow r) => s + r.focusedSeconds,
    );
    final lists = ref.watch(todoListsProvider).value ?? const <TodoListRow>[];
    final listNamesById = <String, String>{
      for (final list in lists) list.listId: list.name,
    };
    final openTodos = ref.watch(openTodosProvider).value ?? const <TodoRow>[];
    final focusHabits = ref.watch(todoFocusHabitsProvider);
    final controller = ref.read(todoFocusProvider.notifier);

    final run = state.run;
    final ended = state.ended;
    final zenOn = run != null && _zenMode;
    final isBreakPhase =
        (run != null && run.phase.isBreak) ||
        (run == null && ended != null && ended.phase.isBreak);
    final effectiveBrightness =
        zenOn && settings.appearance.zenBackdrop == TodoFocusZenBackdrop.dark
        ? Brightness.dark
        : appScheme.brightness;
    final targetScheme = TodoFocusSeedSchemes.resolveScheme(
      seed: settings.appearance.seed,
      brightness: effectiveBrightness,
      appScheme: appScheme,
    );
    final targetColors = TodoFocusColors.resolve(
      scheme: targetScheme,
      isBreak: isBreakPhase,
      breakTertiary: settings.appearance.breakTertiary,
      paused: run != null && run.paused,
      dialStyle: settings.appearance.dial,
    );

    // 监听状态切换：完成触觉 + 提示音 + 庆祝特效 + 5s 自动开始 + 纯净退出。
    ref.listen<TodoFocusState>(todoFocusProvider, (
      TodoFocusState? before,
      TodoFocusState next,
    ) {
      if (before?.run != null && next.ended != null) {
        unawaited(HapticFeedback.mediumImpact());
        final s = ref.read(todoSettingsProvider).focus;
        if (s.sound.chime) {
          unawaited(_soundEngine.playChime(isBreak: next.ended!.phase.isBreak));
        }
        final auto = next.ended!.phase == TodoFocusPhase.focus
            ? s.autoStartBreak
            : s.autoStartFocus;
        setState(() {
          _autoAdvanceAt = auto
              ? DateTime.now().add(ExpressiveMotion.focusAutoAdvance)
              : null;
          _zenMode = false;
          _zenCalm = false;
        });
        _syncImmersiveMode(active: false);
        _triggerCelebration(targetColors);
      } else if (next.ended == null && _autoAdvanceAt != null) {
        setState(() => _autoAdvanceAt = null);
      }
      if (next.run != null &&
          next.run!.phase.isBreak &&
          before?.run?.phase != next.run!.phase) {
        _breathOrigin = DateTime.now();
      }
      if (next.run == null && _zenMode) {
        _setZenMode(false);
      }
      _syncWakeLock(next, ref.read(todoSettingsProvider).focus);
      _syncAmbience(next, ref.read(todoSettingsProvider).focus);
      _syncTickerAndTimers();
    });

    ref.listen<TodoFocusSettings>(
      todoSettingsProvider.select((TodoSettings s) => s.focus),
      (TodoFocusSettings? before, TodoFocusSettings next) {
        final st = ref.read(todoFocusProvider);
        _syncWakeLock(st, next);
        _syncAmbience(st, next);
      },
    );

    // 首次进入或重绘时同步沉浸全屏、常亮、环境声、引擎输入；被其他路由遮盖时退出全屏。
    final isCurrentRoute = ModalRoute.isCurrentOf(context) ?? true;
    _syncImmersiveMode(active: zenOn && isCurrentRoute);
    _syncWakeLock(state, settings);
    _syncAmbience(state, settings);
    _syncEngineWithCurrentState(dt: 0);

    final activeTodoId = run?.todoId ?? ended?.todoId;
    final activeTodo = activeTodoId == null
        ? null
        : ref.watch(todoProvider(activeTodoId)).value;
    final activeTodoHistorySec = activeTodoId == null
        ? 0
        : ref.watch(todoFocusSecondsProvider(activeTodoId)).value ?? 0;
    final idleSelectedTodo = _resolveSelectedTodo(openTodos, focusHabits);
    final idleSelectedHistorySec = idleSelectedTodo == null
        ? 0
        : ref.watch(todoFocusSecondsProvider(idleSelectedTodo.todoId)).value ??
              0;

    // 计算数字与滚动方向（使用 _liveDisplayEpoch 触发每秒刷新）。
    final _ = _liveDisplayEpoch;
    final digitDisp = _digitDisplay(l10n, state, settings, now);
    if (_lastDigitValue != null && digitDisp.val != _lastDigitValue) {
      _lastDigitDir = digitDisp.val < _lastDigitValue! ? -1 : 1;
    }
    _lastDigitValue = digitDisp.val;

    // 眉标与副标题
    final reduce = ExpressiveMotion.reduceMotion(context);
    final String eyebrowKind;
    final String eyebrowText;
    final String subtitle;
    final FocusDialMode dialMode;
    if (run != null) {
      dialMode = FocusDialMode.run;
      final elSec = run.elapsed(now);
      final remSec = run.remaining(now);
      final endClock = _hhmm(now.add(Duration(seconds: remSec)));
      if (run.paused) {
        eyebrowKind = 'paused';
        eyebrowText = l10n.todoFocusPaused;
        subtitle = l10n.todoFocusElapsedMinutes(elSec ~/ 60);
      } else if (run.phase.isBreak) {
        final bLabel = _breathLabel(l10n, run, settings, reduce);
        eyebrowKind = bLabel != null ? 'breath' : 'break';
        eyebrowText =
            bLabel ??
            (run.phase == TodoFocusPhase.longBreak
                ? l10n.todoFocusLongBreakRunning
                : l10n.todoFocusShortBreakRunning);
        final tips = <String>[
          l10n.todoFocusBreakTipWalk,
          l10n.todoFocusBreakTipWater,
          l10n.todoFocusBreakTipEyes,
        ];
        subtitle = tips[(elSec ~/ 60) % tips.length];
      } else {
        final pct = run.plannedSeconds <= 0
            ? 0
            : (elSec / run.plannedSeconds * 100).floor().clamp(0, 100);
        eyebrowKind = settings.digits.percent ? 'pct' : 'focus';
        eyebrowText = settings.digits.percent
            ? l10n.todoFocusPercentDone(pct)
            : l10n.todoFocusInProgress;
        final plannedMin = (run.plannedSeconds / 60).round();
        if (settings.digits.mode == TodoFocusDigitMode.countup) {
          subtitle = settings.digits.endTime
              ? l10n.todoFocusCountupTotalEndsAt(plannedMin, endClock)
              : l10n.todoFocusCountupTotal(plannedMin);
        } else {
          subtitle = settings.digits.endTime
              ? l10n.todoFocusEndsAtCompact(endClock)
              : '';
        }
      }
    } else if (ended != null) {
      dialMode = FocusDialMode.ended;
      eyebrowKind = 'ended';
      eyebrowText = '';
      subtitle = '';
    } else {
      dialMode = FocusDialMode.idle;
      eyebrowKind = 'idle';
      eyebrowText = l10n.todoFocusDurationLabel;
      final endClock = _hhmm(now.add(Duration(minutes: settings.focusMinutes)));
      subtitle = settings.digits.endTime
          ? l10n.todoFocusStartNowEndsAt(endClock)
          : '';
    }

    // 动作回调
    Future<void> handleStartIdle() async {
      final todo = idleSelectedTodo;
      await controller.start(todoId: todo?.todoId, title: todo?.title ?? '');
    }

    Future<void> handleExtend() async {
      final ok = await controller.extend();
      if (!mounted) return;
      if (!ok) {
        _showNotice(
          l10n.todoFocusMaxDurationNotice(
            TodoFocusRules.maxPlannedMinutes ~/ 60,
          ),
        );
        return;
      }
      _dialEngine.pulse(
        FocusMotionSpec.of(settings.motion.scheme),
        strength: 0.7,
      );
      setState(() => _extendPulseToken++);
    }

    Future<void> handleStop() async {
      final current = ref.read(todoFocusProvider).run;
      if (current == null) return;
      final isFocus = current.phase == TodoFocusPhase.focus;
      final kept = isFocus ? current.elapsed(nowFn()) : 0;
      _setZenMode(false);
      await controller.stop();
      if (!mounted) return;
      if (isFocus) {
        if (kept >= TodoFocusRules.minRecordedSeconds) {
          _showNotice(l10n.todoFocusStoppedNotice(kept ~/ 60));
        } else {
          _showNotice(l10n.todoFocusTooShortNotice);
        }
      }
    }

    Future<void> handleSkipBreak() async {
      _showNotice(l10n.todoFocusBreakSkipped);
      await controller.skipBreak();
    }

    Future<void> handleFinishEnded() async {
      setState(() => _autoAdvanceAt = null);
      await controller.dismiss();
      if (context.mounted) unawaited(Navigator.of(context).maybePop());
    }

    Future<void> handleCompleteTodo() async {
      final row = activeTodo;
      if (row == null || row.completedAt != null || row.habit != null) return;
      await toggleTodoDone(context, ref.read(appDatabaseProvider), row);
    }

    Future<void> handleToggleStep(String stepId, bool done) async {
      final row = activeTodo;
      if (row == null) return;
      await ref
          .read(appDatabaseProvider)
          .setTodoStepDone(row.todoId, stepId, done);
      if (!mounted) return;
      final steps = decodeTodoSteps(row.steps);
      final allDone = steps.every(
        (TodoStep s) => s.id == stepId ? done : s.done,
      );
      if (done && allDone && steps.isNotEmpty) {
        _showNotice(l10n.todoFocusStepsAllDone);
      }
    }

    void handlePickTodo(TodoRow? picked) {
      unawaited(HapticFeedback.selectionClick());
      if (run != null) {
        unawaited(
          controller.setRunTodo(
            todoId: picked?.todoId,
            title: picked?.title ?? '',
          ),
        );
      } else {
        setState(() => _selectedTodoId = picked?.todoId);
      }
      _closeSheet();
    }

    // 自动开始倒计时进度
    double? autoProgress;
    int? autoSecondsLeft;
    if (_autoAdvanceAt != null && ended != null) {
      final leftMs = _autoAdvanceAt!.difference(DateTime.now()).inMilliseconds;
      final totalMs = ExpressiveMotion.focusAutoAdvance.inMilliseconds;
      autoProgress = (1 - leftMs / totalMs).clamp(0.0, 1.0);
      autoSecondsLeft = math.max(1, (leftMs / 1000).ceil());
    }

    final currentJourneyProgress = run != null && run.plannedSeconds > 0
        ? (run.elapsedPrecise(now) / run.plannedSeconds).clamp(0.0, 1.0)
        : 0.0;
    final currentRound = state.nextRound(settings);
    final runningLiveFocusSeconds = run != null && !run.phase.isBreak
        ? activeTodoHistorySec + run.elapsed(now)
        : activeTodoHistorySec;

    // 打卡不在任何清单里：写“打卡”，专注结束时会记一笔。
    String? listNameFor(TodoRow? r) => r == null
        ? null
        : r.habit != null
        ? l10n.todoViewHabits
        : (r.listId == null
              ? l10n.todoViewInbox
              : (listNamesById[r.listId!] ?? l10n.todoViewInbox));

    final bool overrideSurface =
        settings.appearance.seed != TodoFocusSeed.app ||
        (zenOn && settings.appearance.zenBackdrop == TodoFocusZenBackdrop.dark);

    Widget page = PopScope(
      canPop: !_zenMode && _sheetKind == null,
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (didPop) return;
        if (_sheetKind != null) {
          _closeSheet();
        } else if (_zenMode) {
          _setZenMode(false);
        }
      },
      child: AppPageBackground(
        area: AppBackgroundArea.other,
        child: TweenAnimationBuilder<TodoFocusColors>(
          tween: TodoFocusColorsTween(end: targetColors),
          duration: ExpressiveMotion.duration(
            context,
            ExpressiveMotion.focusColor,
          ),
          curve: const Cubic(0.2, 0, 0, 1),
          builder: (BuildContext context, TodoFocusColors colors, Widget? _) {
            final viewPadding = MediaQuery.viewPaddingOf(context);
            final motion = FocusMotionSpec.of(settings.motion.scheme);
            final spDef = FocusMotionSpec.sampled(motion.def);
            final spSlow = FocusMotionSpec.sampled(motion.slow);
            final spEf = FocusMotionSpec.sampled(motion.ef);
            final defDur = reduce ? Duration.zero : spDef.duration;
            final slowDur = reduce ? Duration.zero : spSlow.duration;
            final efDur = reduce ? Duration.zero : spEf.duration;

            return Scaffold(
              backgroundColor: AppPageBackdrop.pageColorOf(context),
              body: Listener(
                onPointerHover: (_) {
                  if (_zenMode && _zenCalm) _resetZenCalmTimer();
                },
                child: LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints constraints) {
                    final width = constraints.maxWidth;
                    final height = constraints.maxHeight;
                    final isWide =
                        AppBreakpoints.classOf(width) ==
                        AppWindowClass.expanded;
                    final dialSize = _computeDialSize(
                      width: width,
                      height: height,
                      isWide: isWide,
                      zenOn: zenOn,
                    );
                    _lastDialSize = dialSize;

                    // 窄屏打开自定义面板时把表盘平移缩放进面板上方留白居中实时预览。
                    final narrowCustomOpen =
                        !isWide && _sheetKind == TodoFocusSheetKind.custom;
                    double previewScale = 1.0;
                    double previewDy = 0.0;
                    if (narrowCustomOpen) {
                      final topBottom = viewPadding.top + _topBarHeight;
                      final sheetTop = height * 0.37;
                      final region = math.max(60.0, sheetTop - topBottom);
                      final effectiveDialH = dialMode == FocusDialMode.ended
                          ? dialSize * 0.58
                          : dialSize;
                      previewScale =
                          ((region - 18) / math.max(1.0, effectiveDialH)).clamp(
                            0.35,
                            1.0,
                          );
                      // 精确估算表盘中心相对顶栏下方起点的位置并对齐至空隙中央。
                      final stageTop = topBottom + 2;
                      final phaseOffset = dialMode == FocusDialMode.idle
                          ? 0.0
                          : 76.0;
                      final currentCenterY =
                          stageTop + phaseOffset + effectiveDialH / 2;
                      final targetCenterY = topBottom + region / 2;
                      previewDy = targetCenterY - currentCenterY;
                    }

                    final Widget stageColumn = ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: isWide ? double.infinity : 460,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: <Widget>[
                          // 阶段胶囊 + 轮次旅程（准备态 / 纯净模式折叠收起）
                          _FocusCollapse(
                            open: dialMode != FocusDialMode.idle && !zenOn,
                            faded: narrowCustomOpen,
                            duration: defDur,
                            curve: spDef.curve,
                            efDuration: efDur,
                            child: Padding(
                              padding: const EdgeInsets.only(
                                top: 4,
                                bottom: 12,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  TodoFocusPhasePill(
                                    run: run,
                                    ended: ended,
                                    longBreakEvery: settings.longBreakEvery,
                                    colors: colors,
                                    motionScheme: settings.motion.scheme,
                                  ),
                                  const SizedBox(height: 10),
                                  TodoFocusJourney(
                                    every: settings.longBreakEvery,
                                    doneInCycle: state.completedInCycle,
                                    run: run,
                                    ended: ended,
                                    currentProgress: currentJourneyProgress,
                                    colors: colors,
                                    motionScheme: settings.motion.scheme,
                                  ),
                                ],
                              ),
                            ),
                          ),

                          // 核心表盘（窄屏自定义面板打开时上移缩放至面板上方实时预览）
                          AnimatedContainer(
                            key: _dialSlotKey,
                            duration: defDur,
                            curve: spDef.curve,
                            transformAlignment: Alignment.center,
                            transform: Matrix4.translationValues(
                              0,
                              previewDy,
                              0,
                            )..scaleByDouble(previewScale, previewScale, 1, 1),
                            child: TodoFocusDial(
                              engine: _dialEngine,
                              colors: colors,
                              settings: settings,
                              dialSize: dialSize,
                              mode: dialMode,
                              paused: run != null && run.paused,
                              isBreakEnded:
                                  ended != null && ended.phase.isBreak,
                              eyebrowKind: eyebrowKind,
                              eyebrowText: eyebrowText,
                              digitsText: digitDisp.text,
                              digitsUnit: digitDisp.unit,
                              digitsDirection: _lastDigitDir,
                              subtitle: subtitle,
                              onDragMinutes: (int m) =>
                                  _setFocusMinutes(m, fromPreset: false),
                            ),
                          ),

                          // 准备态预设时长按钮组 + 拖动引导
                          _FocusCollapse(
                            open: dialMode == FocusDialMode.idle,
                            faded: narrowCustomOpen,
                            duration: defDur,
                            curve: spDef.curve,
                            efDuration: efDur,
                            child: Padding(
                              padding: const EdgeInsets.only(top: 14),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  FocusConnectedGroup<int>(
                                    selected: settings.focusMinutes,
                                    colors: colors,
                                    motionScheme: settings.motion.scheme,
                                    useDigitsFont: true,
                                    items: <FocusSegmentItem<int>>[
                                      for (final m
                                          in TodoFocusSettings
                                              .quickFocusChoices)
                                        FocusSegmentItem<int>(
                                          value: m,
                                          label: '$m',
                                        ),
                                    ],
                                    onSelect: (int m) =>
                                        _setFocusMinutes(m, fromPreset: true),
                                  ),
                                  const SizedBox(height: 10),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      FaIcon(
                                        FontAwesomeIcons.handPointer,
                                        size: 12,
                                        color: colors.onSurfaceV,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        TodoFocusSettings.quickFocusChoices
                                                .contains(settings.focusMinutes)
                                            ? l10n.todoFocusDragHint
                                            : l10n.todoFocusDragHintCustom(
                                                settings.focusMinutes,
                                              ),
                                        style: appTheme.textTheme.bodySmall
                                            ?.copyWith(
                                              fontSize: 12.5,
                                              color: colors.onSurfaceV,
                                            ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),

                          // 操控栏（完成态收起；纯净模式 3s 无操作自动淡隐）
                          _FocusCollapse(
                            open: dialMode != FocusDialMode.ended,
                            faded: narrowCustomOpen,
                            duration: defDur,
                            curve: spDef.curve,
                            efDuration: efDur,
                            child: Padding(
                              padding: const EdgeInsets.only(
                                top: 18,
                                bottom: 6,
                              ),
                              child: IgnorePointer(
                                ignoring: zenOn && _zenCalm,
                                child: AnimatedOpacity(
                                  opacity: zenOn && _zenCalm ? 0 : 1,
                                  duration: efDur,
                                  curve: spEf.curve,
                                  child: AnimatedSlide(
                                    offset: zenOn && _zenCalm
                                        ? const Offset(0, 0.2)
                                        : Offset.zero,
                                    duration: defDur,
                                    curve: spDef.curve,
                                    child: TodoFocusControls(
                                      run: run,
                                      colors: colors,
                                      settings: settings,
                                      extendPulseToken: _extendPulseToken,
                                      onStart: () =>
                                          unawaited(handleStartIdle()),
                                      onPause: () =>
                                          unawaited(controller.pause()),
                                      onResume: () =>
                                          unawaited(controller.resume()),
                                      onExtend: () => unawaited(handleExtend()),
                                      onStop: () => unawaited(handleStop()),
                                      onShortStopTap: () => _showNotice(
                                        l10n.todoFocusHoldToStopHint,
                                      ),
                                      onSkipBreak: () =>
                                          unawaited(handleSkipBreak()),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );

                    final Widget sideColumn = ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: isWide ? 400 : 460),
                      child: AnimatedOpacity(
                        opacity: narrowCustomOpen
                            ? 0.0
                            : (isWide && _sheetKind != null ? 0.25 : 1.0),
                        duration: efDur,
                        curve: spEf.curve,
                        child: IgnorePointer(
                          ignoring:
                              narrowCustomOpen ||
                              zenOn ||
                              (isWide && _sheetKind != null),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              _FocusCollapse(
                                open: dialMode == FocusDialMode.idle,
                                faded: false,
                                duration: defDur,
                                curve: spDef.curve,
                                efDuration: efDur,
                                child: Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: TodoFocusIdleCards(
                                    settings: settings,
                                    colors: colors,
                                    currentRound: currentRound,
                                    selectedTodo: idleSelectedTodo,
                                    selectedTodoListName: listNameFor(
                                      idleSelectedTodo,
                                    ),
                                    selectedTodoFocusSeconds:
                                        idleSelectedHistorySec,
                                    todaySessions: todaySessions,
                                    now: now,
                                    boundary: boundary,
                                    onPickTodo: () =>
                                        _openSheet(TodoFocusSheetKind.picker),
                                    onOpenRhythm: () => _openSheet(
                                      TodoFocusSheetKind.custom,
                                      TodoFocusCustomTab.rhythm,
                                    ),
                                  ),
                                ),
                              ),
                              _FocusCollapse(
                                open: dialMode == FocusDialMode.run && !zenOn,
                                faded: false,
                                duration: defDur,
                                curve: spDef.curve,
                                efDuration: efDur,
                                child: run == null
                                    ? const SizedBox.shrink()
                                    : Padding(
                                        padding: const EdgeInsets.only(top: 4),
                                        child: TodoFocusTaskCard(
                                          title: run.title,
                                          todo: activeTodo,
                                          listName: listNameFor(activeTodo),
                                          focusSeconds: runningLiveFocusSeconds,
                                          colors: colors,
                                          motionScheme: settings.motion.scheme,
                                          onToggleStep: (String sid, bool d) =>
                                              unawaited(
                                                handleToggleStep(sid, d),
                                              ),
                                          onPickTodo: () => _openSheet(
                                            TodoFocusSheetKind.picker,
                                          ),
                                          onOpenDetail: activeTodo == null
                                              ? null
                                              : activeTodo.habit != null
                                              ? () => unawaited(
                                                  showTodoHabitDetailSheet(
                                                    context,
                                                    activeTodo.todoId,
                                                  ),
                                                )
                                              : () => unawaited(
                                                  openTodoDetail(
                                                    context,
                                                    activeTodo.todoId,
                                                  ),
                                                ),
                                        ),
                                      ),
                              ),
                              _FocusCollapse(
                                open: dialMode == FocusDialMode.ended,
                                faded: false,
                                duration: defDur,
                                curve: spDef.curve,
                                efDuration: efDur,
                                child: ended == null
                                    ? const SizedBox.shrink()
                                    : Padding(
                                        padding: const EdgeInsets.only(top: 2),
                                        child: TodoFocusEndedPanel(
                                          ended: ended,
                                          settings: settings,
                                          colors: colors,
                                          doneInCycle: state.completedInCycle,
                                          todoTitle:
                                              activeTodo?.title ?? ended.title,
                                          hasLinkedTodo:
                                              activeTodo != null &&
                                              activeTodo.habit == null,
                                          todoCompleted:
                                              activeTodo != null &&
                                              activeTodo.habit == null &&
                                              activeTodo.completedAt != null,
                                          todaySeconds: todaySeconds,
                                          todaySessionCount:
                                              todaySessions.length,
                                          autoAdvanceProgress: autoProgress,
                                          autoAdvanceSecondsLeft:
                                              autoSecondsLeft,
                                          onBreak: () {
                                            setState(
                                              () => _autoAdvanceAt = null,
                                            );
                                            unawaited(controller.startBreak());
                                          },
                                          onNext: () {
                                            setState(
                                              () => _autoAdvanceAt = null,
                                            );
                                            unawaited(controller.startNext());
                                          },
                                          onComplete: () =>
                                              unawaited(handleCompleteTodo()),
                                          onFinish: () =>
                                              unawaited(handleFinishEnded()),
                                          onCancelAutoAdvance: () => setState(
                                            () => _autoAdvanceAt = null,
                                          ),
                                        ),
                                      ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );

                    final Widget bodyContent = isWide
                        ? Padding(
                            padding: const EdgeInsets.fromLTRB(48, 12, 48, 32),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: <Widget>[
                                Expanded(child: Center(child: stageColumn)),
                                if (!zenOn) ...<Widget>[
                                  const SizedBox(width: 48),
                                  SizedBox(
                                    width: math.min(400, width * 0.36),
                                    child: SingleChildScrollView(
                                      child: sideColumn,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          )
                        : SingleChildScrollView(
                            physics: _sheetKind != null
                                ? const NeverScrollableScrollPhysics()
                                : null,
                            padding: EdgeInsets.fromLTRB(
                              16,
                              2,
                              16,
                              34 + viewPadding.bottom,
                            ),
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                minHeight: zenOn ? math.max(0, height - 64) : 0,
                              ),
                              child: Column(
                                mainAxisAlignment: zenOn
                                    ? MainAxisAlignment.center
                                    : MainAxisAlignment.start,
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: <Widget>[
                                  stageColumn,
                                  if (!zenOn) ...<Widget>[
                                    const SizedBox(height: 14),
                                    sideColumn,
                                  ],
                                ],
                              ),
                            ),
                          );

                    return Stack(
                      key: _stackKey,
                      fit: StackFit.expand,
                      children: <Widget>[
                        // 1. 独立种子色或深色纯净模式背景覆盖层
                        Positioned.fill(
                          child: IgnorePointer(
                            child: AnimatedOpacity(
                              opacity: overrideSurface ? 1 : 0,
                              duration: ExpressiveMotion.duration(
                                context,
                                ExpressiveMotion.focusColor,
                              ),
                              child: ColoredBox(color: colors.surface),
                            ),
                          ),
                        ),

                        // 2. 背景浮游形状层
                        Positioned.fill(
                          child: IgnorePointer(
                            child: CustomPaint(
                              painter: TodoFocusAmbientPainter(
                                controller: _ambientCtrl,
                                color: colors.actC,
                                isDark: colors.isDark,
                              ),
                            ),
                          ),
                        ),

                        // 3. 页面主内容（纯净模式下点击空白先唤醒操控栏，再点退出纯净）
                        Positioned.fill(
                          child: GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onTap: zenOn
                                ? () {
                                    if (_zenCalm) {
                                      _resetZenCalmTimer();
                                    } else {
                                      _setZenMode(false);
                                    }
                                  }
                                : null,
                            child: AnimatedPadding(
                              duration: slowDur,
                              curve: spSlow.curve,
                              padding: EdgeInsets.only(
                                top: zenOn
                                    ? viewPadding.top
                                    : viewPadding.top + _topBarHeight,
                              ),
                              child: bodyContent,
                            ),
                          ),
                        ),

                        // 4. 顶栏（纯净模式向上滑出隐藏）
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          child: ClipRect(
                            child: AnimatedSlide(
                              offset: zenOn ? const Offset(0, -1) : Offset.zero,
                              duration: slowDur,
                              curve: spSlow.curve,
                              child: AnimatedOpacity(
                                opacity: zenOn ? 0 : 1,
                                duration: efDur,
                                curve: spEf.curve,
                                child: IgnorePointer(
                                  ignoring: zenOn,
                                  child: ExcludeSemantics(
                                    excluding: zenOn,
                                    child: Padding(
                                      padding: EdgeInsets.only(
                                        top: viewPadding.top,
                                      ),
                                      child: SizedBox(
                                        height: _topBarHeight,
                                        child: Padding(
                                          padding: const EdgeInsets.only(
                                            left: 4,
                                            right: 6,
                                          ),
                                          child: Row(
                                            children: <Widget>[
                                              _TopIconButton(
                                                tooltip: l10n.commonBack,
                                                icon:
                                                    FontAwesomeIcons.angleLeft,
                                                iconSize: 18,
                                                color: colors.onSurface,
                                                onTap: () => Navigator.of(
                                                  context,
                                                ).maybePop(),
                                              ),
                                              const SizedBox(width: 4),
                                              Expanded(
                                                child: Text(
                                                  l10n.todoFocusTitle,
                                                  style: appTheme
                                                      .textTheme
                                                      .titleLarge
                                                      ?.copyWith(
                                                        fontSize: 20,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: colors.onSurface,
                                                      ),
                                                ),
                                              ),
                                              Opacity(
                                                opacity: run == null
                                                    ? 0.4
                                                    : 1.0,
                                                child: _TopIconButton(
                                                  tooltip:
                                                      l10n.todoFocusZenEnter,
                                                  icon: FontAwesomeIcons.expand,
                                                  iconSize: 16,
                                                  color: colors.onSurfaceV,
                                                  selected: zenOn,
                                                  colors: colors,
                                                  onTap: () {
                                                    if (run == null) {
                                                      _showNotice(
                                                        l10n.todoFocusZenNeedRunning,
                                                      );
                                                      return;
                                                    }
                                                    _setZenMode(!_zenMode);
                                                  },
                                                ),
                                              ),
                                              _TopIconButton(
                                                tooltip:
                                                    l10n.todoFocusCustomize,
                                                icon: FontAwesomeIcons.sliders,
                                                iconSize: 16,
                                                color: colors.onSurfaceV,
                                                selected:
                                                    _sheetKind ==
                                                    TodoFocusSheetKind.custom,
                                                colors: colors,
                                                onTap: () {
                                                  if (_sheetKind != null) {
                                                    _closeSheet();
                                                  } else {
                                                    _openSheet(
                                                      TodoFocusSheetKind.custom,
                                                    );
                                                  }
                                                },
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),

                        // 5. 纯净模式顶部当前时刻与右上角轻退出钮
                        Positioned(
                          top: math.max(viewPadding.top + 8, 24),
                          left: 0,
                          right: 0,
                          child: IgnorePointer(
                            child: AnimatedOpacity(
                              opacity: zenOn ? 0.70 : 0.0,
                              duration: efDur,
                              child: AnimatedSlide(
                                offset: zenOn
                                    ? Offset.zero
                                    : const Offset(0, -0.3),
                                duration: defDur,
                                curve: spDef.curve,
                                child: Text(
                                  _hhmm(now),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontFamily: kFocusDigitsFontFamily,
                                    fontFamilyFallback: <String>[
                                      kAppBundledFontFamily,
                                    ],
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: colors.onSurfaceV,
                                    fontFeatures: const <FontFeature>[
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        PositionedDirectional(
                          top: math.max(viewPadding.top, 14),
                          end: 14,
                          child: IgnorePointer(
                            ignoring: !zenOn,
                            child: ExcludeSemantics(
                              excluding: !zenOn,
                              child: AnimatedOpacity(
                                opacity: zenOn ? 1 : 0,
                                duration: efDur,
                                child: _TopIconButton(
                                  tooltip: l10n.todoFocusZenExit,
                                  icon: FontAwesomeIcons.compress,
                                  iconSize: 16,
                                  color: colors.onSurfaceV.withValues(
                                    alpha: 0.60,
                                  ),
                                  onTap: () => _setZenMode(false),
                                ),
                              ),
                            ),
                          ),
                        ),

                        // 6. 全屏庆祝彩屑与冲击环画布
                        Positioned.fill(
                          child: IgnorePointer(
                            child: CustomPaint(
                              painter: TodoFocusFxPainter(controller: _fxCtrl),
                            ),
                          ),
                        ),

                        // 7. 内嵌实时自定义面板 / 关联待办面板
                        Positioned.fill(
                          child: TodoFocusOverlaySheet(
                            kind: _sheetKind,
                            activeTab: _customTab,
                            isWide: isWide,
                            topBarBottom: viewPadding.top + _topBarHeight,
                            bottomSafeInset: viewPadding.bottom,
                            settings: settings,
                            colors: colors,
                            appScheme: appScheme,
                            miniClock: _miniClock,
                            openTodos: openTodos,
                            habits: focusHabits,
                            listNamesById: listNamesById,
                            selectedTodoId: run != null
                                ? run.todoId
                                : _selectedTodoId,
                            onSelectTab: (TodoFocusCustomTab t) =>
                                setState(() => _customTab = t),
                            onClose: _closeSheet,
                            onUpdateSettings: _saveFocusSettings,
                            onResetSettings: () {
                              _saveFocusSettings(TodoFocusSettings.defaults);
                              _showNotice(l10n.todoFocusResetDone);
                            },
                            onPreviewShape: _previewShapeTemporarily,
                            onPickAmbience: _previewAmbienceIfIdle,
                            onTestChime: () {
                              final vol = ref
                                  .read(todoSettingsProvider)
                                  .focus
                                  .sound
                                  .chimeVolume;
                              unawaited(_soundEngine.setChimeVolume(vol));
                              unawaited(_soundEngine.playChime(isBreak: false));
                            },
                            onPreviewTick: _previewTickVolume,
                            onPickTodo: handlePickTodo,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            );
          },
        ),
      ),
    );

    if (AppPlatform.isDesktop) {
      page = CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.space): () {
            final current = ref.read(todoFocusProvider).run;
            if (current != null) {
              unawaited(
                current.paused ? controller.resume() : controller.pause(),
              );
            } else if (ref.read(todoFocusProvider).idle) {
              unawaited(handleStartIdle());
            }
          },
          const SingleActivator(LogicalKeyboardKey.equal): () {
            final current = ref.read(todoFocusProvider).run;
            if (current != null && !current.phase.isBreak) {
              unawaited(handleExtend());
            }
          },
          const SingleActivator(LogicalKeyboardKey.add): () {
            final current = ref.read(todoFocusProvider).run;
            if (current != null && !current.phase.isBreak) {
              unawaited(handleExtend());
            }
          },
          const SingleActivator(LogicalKeyboardKey.numpadAdd): () {
            final current = ref.read(todoFocusProvider).run;
            if (current != null && !current.phase.isBreak) {
              unawaited(handleExtend());
            }
          },
          const SingleActivator(LogicalKeyboardKey.keyZ): () {
            if (ref.read(todoFocusProvider).run != null) {
              _setZenMode(!_zenMode);
            }
          },
          const SingleActivator(LogicalKeyboardKey.keyC): () {
            if (_sheetKind != null) {
              _closeSheet();
            } else {
              _openSheet(TodoFocusSheetKind.custom);
            }
          },
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (_sheetKind != null) {
              _closeSheet();
            } else if (_zenMode) {
              _setZenMode(false);
            } else {
              unawaited(Navigator.of(context).maybePop());
            }
          },
        },
        child: Focus(autofocus: true, child: page),
      );
    }

    return page;
  }
}

class _TopIconButton extends StatelessWidget {
  const _TopIconButton({
    required this.tooltip,
    required this.icon,
    required this.iconSize,
    required this.color,
    required this.onTap,
    this.selected = false,
    this.colors,
  });

  final String tooltip;
  final FaIconData icon;
  final double iconSize;
  final Color color;
  final VoidCallback onTap;
  final bool selected;
  final TodoFocusColors? colors;

  @override
  Widget build(BuildContext context) {
    final bg = selected && colors != null ? colors!.phC : Colors.transparent;
    final fg = selected && colors != null ? colors!.onPhC : color;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        excludeSemantics: true,
        child: AnimatedContainer(
          duration: ExpressiveMotion.duration(context, ExpressiveMotion.fast),
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Material(
            type: MaterialType.transparency,
            borderRadius: BorderRadius.circular(24),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Center(
                child: FaIcon(icon, size: iconSize, color: fg),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 类似原型 CSS `grid-template-rows: 0fr ↔ 1fr` 的弹性折叠容器。
class _FocusCollapse extends StatelessWidget {
  const _FocusCollapse({
    required this.open,
    required this.faded,
    required this.duration,
    required this.curve,
    required this.efDuration,
    required this.child,
  });

  final bool open;
  final bool faded;
  final Duration duration;
  final Curve curve;
  final Duration efDuration;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final effectiveOpen = open;
    return IgnorePointer(
      ignoring: !effectiveOpen || faded,
      child: AnimatedOpacity(
        opacity: !effectiveOpen || faded ? 0 : 1,
        duration: efDuration,
        child: AnimatedSize(
          duration: duration == Duration.zero
              ? ExpressiveMotion.nearInstant
              : duration,
          curve: curve,
          alignment: Alignment.topCenter,
          child: effectiveOpen ? child : const SizedBox(width: double.infinity),
        ),
      ),
    );
  }
}
