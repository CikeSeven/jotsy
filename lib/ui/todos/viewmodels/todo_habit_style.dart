import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/app_color_scheme.dart';
import '../../../core/database/app_database.dart';
import 'todo_list_style.dart';

/// 打卡的图标集合。枚举名即持久化值（`TodoHabit.iconKey`）。
enum TodoHabitIcon {
  check(FontAwesomeIcons.check),
  water(FontAwesomeIcons.droplet),
  run(FontAwesomeIcons.personRunning),
  bike(FontAwesomeIcons.personBiking),
  dumbbell(FontAwesomeIcons.dumbbell),
  walk(FontAwesomeIcons.personWalking),
  book(FontAwesomeIcons.book),
  language(FontAwesomeIcons.language),
  pen(FontAwesomeIcons.pen),
  brain(FontAwesomeIcons.brain),
  music(FontAwesomeIcons.music),
  sleep(FontAwesomeIcons.bed),
  sun(FontAwesomeIcons.solidSun),
  meditate(FontAwesomeIcons.spa),
  fruit(FontAwesomeIcons.appleWhole),
  pill(FontAwesomeIcons.pills),
  coffee(FontAwesomeIcons.mugHot),
  phone(FontAwesomeIcons.mobileScreen),
  heart(FontAwesomeIcons.solidHeart),
  leaf(FontAwesomeIcons.leaf),
  money(FontAwesomeIcons.piggyBank),
  broom(FontAwesomeIcons.broom),
  code(FontAwesomeIcons.code),
  star(FontAwesomeIcons.solidStar);

  const TodoHabitIcon(this.data);

  final FaIconData data;
}

/// 一个打卡在当前明暗主题下的配色。
@immutable
class TodoHabitColors {
  const TodoHabitColors({
    required this.accent,
    required this.onAccent,
    required this.container,
    required this.onContainer,
    required this.track,
  });

  /// 进度弧、达成后的实心形状。
  final Color accent;
  final Color onAccent;

  /// 图标块与卡片淡底。
  final Color container;
  final Color onContainer;

  /// 进度环的轨道。
  final Color track;

  @override
  bool operator ==(Object other) =>
      other is TodoHabitColors &&
      other.accent == accent &&
      other.onAccent == onAccent &&
      other.container == container &&
      other.onContainer == onContainer &&
      other.track == track;

  @override
  int get hashCode =>
      Object.hash(accent, onAccent, container, onContainer, track);
}

/// 打卡的颜色与图标。
///
/// - 颜色：`TodoHabit.colorKey` 与清单同一种存法（色板中间色的 ARGB 十六
///   进制，空串跟随主题），换算经 `ColorScheme.fromSeed`：明暗主题下进度弧
///   用种子方案的 `primary`、图标块用 `primaryContainer`，都满足对比度，不
///   直接涂种子色；灰色另走中性色；
/// - 图标：[TodoHabitIcon] 的名字，空串或认不出时按方式给默认图标（打勾为
///   对勾、数值为水杯、计时为书）。
abstract final class TodoHabitStyle {
  static final Map<(int, Brightness), ColorScheme> _schemes =
      <(int, Brightness), ColorScheme>{};

  static TodoHabitColors colorsOf(String colorKey, ColorScheme scheme) {
    final seed = TodoListStyle.seedOf(colorKey);
    if (seed != null && isAchromaticColor(Color(seed))) {
      // 灰色不经 fromSeed（会被染成青蓝色）：弧线用中性的 onSurfaceVariant，
      // 容器色与清单同一套灰（diaryTemplateAccentColors 的中性分支）。
      final neutral = TodoListStyle.accentOf(colorKey, scheme);
      return TodoHabitColors(
        accent: scheme.onSurfaceVariant,
        onAccent: scheme.surface,
        container: neutral.container,
        onContainer: neutral.onContainer,
        track: scheme.onSurfaceVariant.withValues(alpha: 0.16),
      );
    }
    final ColorScheme source;
    if (seed == null) {
      source = scheme;
    } else {
      final cacheKey = (seed, scheme.brightness);
      final cached = _schemes[cacheKey];
      if (cached != null) {
        source = cached;
      } else {
        if (_schemes.length >= 64) _schemes.clear();
        source = _schemes[cacheKey] = ColorScheme.fromSeed(
          seedColor: Color(seed),
          brightness: scheme.brightness,
        );
      }
    }
    return TodoHabitColors(
      accent: source.primary,
      onAccent: source.onPrimary,
      container: source.primaryContainer,
      onContainer: source.onPrimaryContainer,
      track: source.primary.withValues(alpha: 0.16),
    );
  }

  static TodoHabitIcon iconOf(TodoHabit habit) =>
      TodoHabitIcon.values.asNameMap()[habit.iconKey] ??
      defaultIconFor(habit.kind);

  static TodoHabitIcon defaultIconFor(TodoHabitKind kind) => switch (kind) {
    TodoHabitKind.check => TodoHabitIcon.check,
    TodoHabitKind.amount => TodoHabitIcon.water,
    TodoHabitKind.duration => TodoHabitIcon.book,
  };
}
