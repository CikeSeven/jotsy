import 'package:flutter/material.dart';
import 'package:material_color_utilities/material_color_utilities.dart';

import '../../../app/theme/app_color_scheme.dart';
import '../models/todo_focus_settings.dart';

/// 专注页 10 种配色种子定义，以及按阶段 / 暂停 / 表盘样式解析出的全套色槽。
abstract final class TodoFocusSeedSchemes {
  /// 每种独立种子的 HCT 色相与彩度（与原型 OKLCH 色盘严格对齐）。
  static Color? seedColorOf(TodoFocusSeed seed) => switch (seed) {
    TodoFocusSeed.app => null,
    TodoFocusSeed.ocean => Color(Hct.from(262, 52, 46).toInt()),
    TodoFocusSeed.teal => Color(Hct.from(192, 40, 44).toInt()),
    TodoFocusSeed.forest => Color(Hct.from(152, 42, 42).toInt()),
    TodoFocusSeed.olive => Color(Hct.from(118, 36, 44).toInt()),
    TodoFocusSeed.amber => Color(Hct.from(72, 48, 48).toInt()),
    TodoFocusSeed.tomato => Color(Hct.from(32, 62, 48).toInt()),
    TodoFocusSeed.rose => Color(Hct.from(2, 54, 46).toInt()),
    TodoFocusSeed.violet => Color(Hct.from(300, 48, 46).toInt()),
    TodoFocusSeed.gray => const Color(0xFF757575),
  };

  static final Map<(TodoFocusSeed, Brightness), ColorScheme> _cache =
      <(TodoFocusSeed, Brightness), ColorScheme>{};

  /// 为给定种子与明暗生成 M3 [ColorScheme]；`app` 种子跟随当前应用配色。
  static ColorScheme resolveScheme({
    required TodoFocusSeed seed,
    required Brightness brightness,
    required ColorScheme appScheme,
  }) {
    if (seed == TodoFocusSeed.app) {
      if (appScheme.brightness == brightness) return appScheme;
      return appColorSchemeFromSeed(appScheme.primary, brightness);
    }
    return _cache.putIfAbsent((seed, brightness), () {
      final color = seedColorOf(seed)!;
      return appColorSchemeFromSeed(color, brightness);
    });
  }
}

/// 专注页完整语义色槽快照，支持 [lerp] 在切换主题、阶段、暂停时整套平滑补间。
@immutable
class TodoFocusColors {
  const TodoFocusColors({
    required this.scheme,
    required this.ph,
    required this.onPh,
    required this.phC,
    required this.onPhC,
    required this.act,
    required this.onAct,
    required this.actC,
    required this.onActC,
    required this.track,
    required this.tonal,
    required this.dig,
    required this.digCover,
    required this.digSoft,
    required this.surfHigh,
    required this.outlineV,
    required this.onSurface,
    required this.onSurfaceV,
    required this.surface,
    required this.card,
  });

  factory TodoFocusColors.resolve({
    required ColorScheme scheme,
    required bool isBreak,
    required bool breakTertiary,
    required bool paused,
    required TodoFocusDialStyle dialStyle,
  }) {
    final Color ph;
    final Color onPh;
    final Color phC;
    final Color onPhC;
    if (!isBreak) {
      ph = scheme.primary;
      onPh = scheme.onPrimary;
      phC = scheme.primaryContainer;
      onPhC = scheme.onPrimaryContainer;
    } else if (breakTertiary) {
      ph = scheme.tertiary;
      onPh = scheme.onTertiary;
      phC = scheme.tertiaryContainer;
      onPhC = scheme.onTertiaryContainer;
    } else {
      ph = scheme.secondary;
      onPh = scheme.onSecondary;
      phC = scheme.secondaryContainer;
      onPhC = scheme.onSecondaryContainer;
    }

    final act = paused ? scheme.outline : ph;
    final onAct = paused ? scheme.surface : onPh;
    final actC = paused ? scheme.surfaceContainerHighest : phC;
    final onActC = paused ? scheme.onSurfaceVariant : onPhC;
    final tonal = Color.lerp(phC, scheme.surfaceContainerHigh, 0.38)!;
    final dig =
        dialStyle == TodoFocusDialStyle.ticks ||
            dialStyle == TodoFocusDialStyle.beads
        ? scheme.onSurface
        : onActC;
    final digCover = onAct;
    final digSoft = dig.withValues(alpha: 0.70);
    final card = scheme.brightness == Brightness.dark
        ? scheme.surfaceContainerLow
        : scheme.surfaceContainerLowest;

    return TodoFocusColors(
      scheme: scheme,
      ph: ph,
      onPh: onPh,
      phC: phC,
      onPhC: onPhC,
      act: act,
      onAct: onAct,
      actC: actC,
      onActC: onActC,
      track: scheme.surfaceContainerHighest,
      tonal: tonal,
      dig: dig,
      digCover: digCover,
      digSoft: digSoft,
      surfHigh: scheme.surfaceContainerHigh,
      outlineV: scheme.outlineVariant,
      onSurface: scheme.onSurface,
      onSurfaceV: scheme.onSurfaceVariant,
      surface: scheme.surface,
      card: card,
    );
  }

  final ColorScheme scheme;
  final Color ph;
  final Color onPh;
  final Color phC;
  final Color onPhC;
  final Color act;
  final Color onAct;
  final Color actC;
  final Color onActC;
  final Color track;
  final Color tonal;
  final Color dig;
  final Color digCover;
  final Color digSoft;
  final Color surfHigh;
  final Color outlineV;
  final Color onSurface;
  final Color onSurfaceV;
  final Color surface;
  final Color card;

  bool get isDark => scheme.brightness == Brightness.dark;

  static TodoFocusColors lerp(TodoFocusColors a, TodoFocusColors b, double t) {
    Color lc(Color x, Color y) => Color.lerp(x, y, t)!;
    return TodoFocusColors(
      scheme: ColorScheme.lerp(a.scheme, b.scheme, t),
      ph: lc(a.ph, b.ph),
      onPh: lc(a.onPh, b.onPh),
      phC: lc(a.phC, b.phC),
      onPhC: lc(a.onPhC, b.onPhC),
      act: lc(a.act, b.act),
      onAct: lc(a.onAct, b.onAct),
      actC: lc(a.actC, b.actC),
      onActC: lc(a.onActC, b.onActC),
      track: lc(a.track, b.track),
      tonal: lc(a.tonal, b.tonal),
      dig: lc(a.dig, b.dig),
      digCover: lc(a.digCover, b.digCover),
      digSoft: lc(a.digSoft, b.digSoft),
      surfHigh: lc(a.surfHigh, b.surfHigh),
      outlineV: lc(a.outlineV, b.outlineV),
      onSurface: lc(a.onSurface, b.onSurface),
      onSurfaceV: lc(a.onSurfaceV, b.onSurfaceV),
      surface: lc(a.surface, b.surface),
      card: lc(a.card, b.card),
    );
  }
}

class TodoFocusColorsTween extends Tween<TodoFocusColors> {
  TodoFocusColorsTween({super.begin, super.end});

  @override
  TodoFocusColors lerp(double t) => TodoFocusColors.lerp(begin!, end!, t);
}
