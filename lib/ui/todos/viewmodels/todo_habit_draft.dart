import 'package:flutter/foundation.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/todo_reminders/todo_habit_format.dart';
import '../../widgets/color_palette_families.dart';
import 'todo_habit_style.dart';
import 'todo_list_style.dart';

/// 新建打卡时的几个起手模板：点一下把名字、方式、目标、快捷加量、颜色与
/// 图标一次填好，之后照常改。
enum TodoHabitTemplate { water, run, words, meditate, sleep, vitamin, read }

/// 打卡编辑面板的草稿（不可变，面板每次改动换一份）。
///
/// 目标、单位与快捷加量是输入框里的原文，保存时才换算：输入到一半（“1.”、
/// 空串）不打断用户；换不出合法配置时 [build] 为 null，“保存”置灰。
@immutable
class TodoHabitDraft {
  const TodoHabitDraft({
    required this.kind,
    required this.checkGoal,
    required this.goalText,
    required this.unitText,
    required this.mode,
    required this.period,
    required this.scheduleKind,
    required this.weekdays,
    required this.times,
    required this.presetsText,
    required this.colorKey,
    required this.icon,
    this.reminders = const TodoHabitReminders.none(),
  });

  /// 空白草稿（新建）：打勾、每天 1 次。
  static const TodoHabitDraft blank = TodoHabitDraft(
    kind: TodoHabitKind.check,
    checkGoal: 1,
    goalText: '',
    unitText: '',
    mode: TodoHabitGoalMode.atLeast,
    period: TodoHabitPeriod.day,
    scheduleKind: TodoHabitScheduleKind.daily,
    weekdays: <int>{
      DateTime.monday,
      DateTime.tuesday,
      DateTime.wednesday,
      DateTime.thursday,
      DateTime.friday,
    },
    times: 3,
    presetsText: '',
    colorKey: '',
    icon: null,
  );

  factory TodoHabitDraft.of(TodoHabit habit) {
    final schedule = habit.schedule;
    return blank.copyWith(
      kind: habit.kind,
      checkGoal: habit.kind == TodoHabitKind.check ? habit.goal.round() : 1,
      goalText: habit.kind == TodoHabitKind.check ? '' : _text(habit.goal),
      unitText: habit.unit,
      mode: habit.mode,
      period: habit.period,
      scheduleKind: schedule.kind,
      weekdays: schedule.kind == TodoHabitScheduleKind.weekdays
          ? schedule.weekdays.toSet()
          : null,
      times: schedule.kind == TodoHabitScheduleKind.timesPerWeek
          ? schedule.times
          : null,
      presetsText: habit.presets.map(_text).join(' '),
      colorKey: habit.colorKey,
      icon: TodoHabitIcon.values.asNameMap()[habit.iconKey],
      keepIcon: false,
      reminders: habit.reminders,
    );
  }

  final TodoHabitKind kind;

  /// 打勾的次数（步进器）。
  final int checkGoal;

  /// 数值 / 计时的目标原文。
  final String goalText;
  final String unitText;
  final TodoHabitGoalMode mode;
  final TodoHabitPeriod period;
  final TodoHabitScheduleKind scheduleKind;
  final Set<int> weekdays;
  final int times;
  final String presetsText;
  final String colorKey;
  final TodoHabitReminders reminders;

  bool get allowsInterval => TodoHabit.allowsInterval(kind, period, mode);

  /// null 为按方式的默认图标。
  final TodoHabitIcon? icon;

  /// 用到的图标（没选时为方式的默认图标）。
  TodoHabitIcon get effectiveIcon =>
      icon ?? TodoHabitStyle.defaultIconFor(kind);

  List<double> get parsedPresets => parsePresets(presetsText);

  /// 按当前单位推断加减目标的步进值（对齐设计稿《新建打卡》）。
  static double stepForUnit(String unit) => switch (unit.trim()) {
    'L' || 'km' => 0.5,
    'ml' => 250,
    '个' => 10,
    '页' => 5,
    _ => 1,
  };

  TodoHabitDraft copyWith({
    TodoHabitKind? kind,
    int? checkGoal,
    String? goalText,
    String? unitText,
    TodoHabitGoalMode? mode,
    TodoHabitPeriod? period,
    TodoHabitScheduleKind? scheduleKind,
    Set<int>? weekdays,
    int? times,
    String? presetsText,
    String? colorKey,
    TodoHabitIcon? icon,
    bool keepIcon = true,
    TodoHabitReminders? reminders,
  }) => TodoHabitDraft(
    kind: kind ?? this.kind,
    checkGoal: checkGoal ?? this.checkGoal,
    goalText: goalText ?? this.goalText,
    unitText: unitText ?? this.unitText,
    mode: mode ?? this.mode,
    period: period ?? this.period,
    scheduleKind: scheduleKind ?? this.scheduleKind,
    weekdays: weekdays ?? this.weekdays,
    times: times ?? this.times,
    presetsText: presetsText ?? this.presetsText,
    colorKey: colorKey ?? this.colorKey,
    icon: icon ?? (keepIcon ? this.icon : null),
    reminders: reminders ?? this.reminders,
  );

  /// 换方式：目标换成这种方式的常用起点（计时 30 分钟，数值留空让人填），
  /// 没手选过的图标跟着换默认。
  TodoHabitDraft withKind(TodoHabitKind next) {
    if (next == kind) return this;
    return copyWith(
      kind: next,
      goalText: next == TodoHabitKind.duration ? '30' : '',
      presetsText: next == TodoHabitKind.duration ? '10 30' : '',
    );
  }

  /// 增减一次计量目标（步进由单位决定）。
  TodoHabitDraft stepAmountGoal(int direction) {
    final step = stepForUnit(unitText);
    final current = parseNumber(goalText) ?? 0;
    final next = TodoHabitRules.roundValue(current + step * direction);
    final clamped = next < step
        ? step
        : next.clamp(0.01, TodoHabitRules.maxValue);
    return copyWith(goalText: _text(clamped));
  }

  /// 添加一个快捷加量胶囊。
  TodoHabitDraft withPresetAdded(double value) {
    final rounded = TodoHabitRules.roundValue(value);
    if (rounded <= 0) return this;
    final list = <double>[...parsedPresets];
    if (list.length >= TodoHabit.maxPresets || list.contains(rounded)) {
      return this;
    }
    list.add(rounded);
    return copyWith(presetsText: list.map(_text).join(' '));
  }

  /// 移除指定位置的快捷加量胶囊。
  TodoHabitDraft withPresetRemoved(int index) {
    final list = <double>[...parsedPresets];
    if (index < 0 || index >= list.length) return this;
    list.removeAt(index);
    return copyWith(presetsText: list.map(_text).join(' '));
  }

  /// 套用模板（名字由调用方填进标题框）。
  static TodoHabitDraft template(TodoHabitTemplate template) {
    String color(int family) => TodoListStyle.keyOfSeed(
      kColorPaletteFamilies[family].colors[5].toARGB32(),
    );
    return switch (template) {
      TodoHabitTemplate.water => blank.copyWith(
        kind: TodoHabitKind.amount,
        goalText: '2000',
        unitText: 'ml',
        presetsText: '250 500',
        colorKey: color(_blue),
        icon: TodoHabitIcon.water,
      ),
      TodoHabitTemplate.run => blank.copyWith(
        kind: TodoHabitKind.amount,
        goalText: '5',
        unitText: 'km',
        presetsText: '1 3 5',
        scheduleKind: TodoHabitScheduleKind.timesPerWeek,
        times: 3,
        colorKey: color(_orange),
        icon: TodoHabitIcon.run,
      ),
      TodoHabitTemplate.words => blank.copyWith(
        kind: TodoHabitKind.duration,
        goalText: '20',
        presetsText: '10 20',
        colorKey: color(_purple),
        icon: TodoHabitIcon.language,
      ),
      TodoHabitTemplate.meditate => blank.copyWith(
        kind: TodoHabitKind.duration,
        goalText: '15',
        presetsText: '10 15',
        colorKey: color(_green),
        icon: TodoHabitIcon.leaf,
      ),
      TodoHabitTemplate.sleep => blank.copyWith(
        kind: TodoHabitKind.check,
        scheduleKind: TodoHabitScheduleKind.weekdays,
        colorKey: color(_purple),
        icon: TodoHabitIcon.sleep,
      ),
      TodoHabitTemplate.vitamin => blank.copyWith(
        kind: TodoHabitKind.check,
        colorKey: color(_teal),
        icon: TodoHabitIcon.pill,
      ),
      TodoHabitTemplate.read => blank.copyWith(
        kind: TodoHabitKind.duration,
        goalText: '30',
        presetsText: '15 30',
        colorKey: color(_green),
        icon: TodoHabitIcon.book,
      ),
    };
  }

  static String templateTitle(
    AppLocalizations l10n,
    TodoHabitTemplate template,
  ) => switch (template) {
    TodoHabitTemplate.water => l10n.todoHabitTemplateWater,
    TodoHabitTemplate.run => l10n.todoHabitTemplateRun,
    TodoHabitTemplate.words => l10n.todoHabitTemplateWords,
    TodoHabitTemplate.meditate => l10n.todoHabitTemplateMeditate,
    TodoHabitTemplate.sleep => l10n.todoHabitTemplateSleep,
    TodoHabitTemplate.vitamin => l10n.todoHabitTemplateVitamin,
    TodoHabitTemplate.read => l10n.todoHabitTemplateRead,
  };

  /// 模板胶囊上显示的“名称 目标”短文（如“喝水 2000 ml”、“冥想 15 分钟”、“早睡”）。
  static String templateChipLabel(
    AppLocalizations l10n,
    TodoHabitTemplate tpl,
  ) {
    final name = templateTitle(l10n, tpl);
    final habit = template(tpl).build();
    if (habit == null || habit.kind == TodoHabitKind.check) return name;
    return '$name ${TodoHabitFormat.value(l10n, habit, habit.goal)}';
  }

  /// 换成配置；目标不是正数、固定日子一天都没选时为 null。编辑时传入原配
  /// 置 [base]，新版本写进去的未知字段原样保留。
  TodoHabit? build({TodoHabit? base}) {
    final goal = kind == TodoHabitKind.check
        ? checkGoal.toDouble()
        : parseNumber(goalText);
    if (goal == null || goal <= 0) return null;
    final schedule = switch (scheduleKind) {
      TodoHabitScheduleKind.daily => const TodoHabitSchedule.daily(),
      TodoHabitScheduleKind.weekdays => TodoHabitSchedule.weekdays(weekdays),
      TodoHabitScheduleKind.timesPerWeek => TodoHabitSchedule.timesPerWeek(
        times,
      ),
    };
    if (period == TodoHabitPeriod.day &&
        scheduleKind == TodoHabitScheduleKind.weekdays &&
        weekdays.isEmpty) {
      return null;
    }
    final presets = parsePresets(presetsText);
    final iconKey = icon?.name ?? '';
    if (base != null) {
      return base.copyWith(
        kind: kind,
        goal: goal,
        unit: unitText,
        mode: mode,
        period: period,
        schedule: schedule,
        presets: presets,
        colorKey: colorKey,
        iconKey: iconKey,
        reminders: reminders,
      );
    }
    return TodoHabit(
      kind: kind,
      goal: goal,
      unit: unitText,
      mode: mode,
      period: period,
      schedule: schedule,
      presets: presets,
      colorKey: colorKey,
      iconKey: iconKey,
      reminders: reminders,
    );
  }

  /// 一个数：`2000`、`1.5`，欧洲写法的 `1,5` 也认。
  static double? parseNumber(String text) {
    final value = double.tryParse(text.trim().replaceAll(',', '.'));
    if (value == null || !value.isFinite) return null;
    return value;
  }

  /// 快捷加量：空格、逗号、顿号分隔的几个正数（多余的由 [TodoHabit] 截掉）。
  static List<double> parsePresets(String text) => <double>[
    for (final part in text.split(RegExp(r'[\s,，、;；/]+')))
      if (double.tryParse(part) case final value?
          when value.isFinite && value > 0)
        value,
  ];

  static String _text(double value) {
    final rounded = TodoHabitRules.roundValue(value);
    return rounded == rounded.roundToDouble()
        ? rounded.round().toString()
        : rounded.toString();
  }

  // kColorPaletteFamilies 的下标。
  static const int _orange = 2;
  static const int _green = 4;
  static const int _teal = 5;
  static const int _blue = 6;
  static const int _purple = 7;
}
