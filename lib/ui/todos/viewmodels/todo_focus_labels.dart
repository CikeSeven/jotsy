import '../../../l10n/app_localizations.dart';
import '../models/todo_focus_settings.dart';

/// 专注页自定义枚举与档位的本地化文案映射（纯函数，无 UI 依赖）。
abstract final class TodoFocusLabels {
  static String dialName(AppLocalizations l10n, TodoFocusDialStyle style) =>
      switch (style) {
        TodoFocusDialStyle.wave => l10n.todoFocusDialWave,
        TodoFocusDialStyle.liquid => l10n.todoFocusDialLiquid,
        TodoFocusDialStyle.ticks => l10n.todoFocusDialTicks,
        TodoFocusDialStyle.sector => l10n.todoFocusDialSector,
        TodoFocusDialStyle.beads => l10n.todoFocusDialBeads,
        TodoFocusDialStyle.minimal => l10n.todoFocusDialMinimal,
      };

  static String presetName(AppLocalizations l10n, TodoFocusPreset preset) =>
      switch (preset) {
        TodoFocusPreset.petal => l10n.todoFocusPresetPetal,
        TodoFocusPreset.tide => l10n.todoFocusPresetTide,
        TodoFocusPreset.watch => l10n.todoFocusPresetWatch,
        TodoFocusPreset.tomato => l10n.todoFocusPresetTomato,
        TodoFocusPreset.grove => l10n.todoFocusPresetGrove,
        TodoFocusPreset.blank => l10n.todoFocusPresetBlank,
      };

  static String presetSubtitle(AppLocalizations l10n, TodoFocusPreset preset) =>
      switch (preset) {
        TodoFocusPreset.petal => l10n.todoFocusPresetPetalSub,
        TodoFocusPreset.tide => l10n.todoFocusDialLiquid,
        TodoFocusPreset.watch => l10n.todoFocusDialTicks,
        TodoFocusPreset.tomato => l10n.todoFocusDialSector,
        TodoFocusPreset.grove => l10n.todoFocusDialBeads,
        TodoFocusPreset.blank => l10n.todoFocusDialMinimal,
      };

  static String shapeTargetName(
    AppLocalizations l10n,
    TodoFocusShapeTarget target,
  ) => switch (target) {
    TodoFocusShapeTarget.focus => l10n.todoFocusStateFocus,
    TodoFocusShapeTarget.breakPhase => l10n.todoFocusStateBreak,
    TodoFocusShapeTarget.pause => l10n.todoFocusStatePause,
    TodoFocusShapeTarget.done => l10n.todoFocusStateDone,
  };

  static String shapeName(AppLocalizations l10n, TodoFocusShape shape) =>
      switch (shape) {
        TodoFocusShape.circle => l10n.todoFocusShapeCircle,
        TodoFocusShape.squircle => l10n.todoFocusShapeSquircle,
        TodoFocusShape.cookie4 => l10n.todoFocusShapeCookie4,
        TodoFocusShape.cookie6 => l10n.todoFocusShapeCookie6,
        TodoFocusShape.cookie9 => l10n.todoFocusShapeCookie9,
        TodoFocusShape.cookie12 => l10n.todoFocusShapeCookie12,
        TodoFocusShape.clover4 => l10n.todoFocusShapeClover4,
        TodoFocusShape.clover8 => l10n.todoFocusShapeClover8,
        TodoFocusShape.flower => l10n.todoFocusShapeFlower,
        TodoFocusShape.puffy => l10n.todoFocusShapePuffy,
        TodoFocusShape.sunny => l10n.todoFocusShapeSunny,
        TodoFocusShape.verySunny => l10n.todoFocusShapeVerySunny,
        TodoFocusShape.softBurst => l10n.todoFocusShapeSoftBurst,
        TodoFocusShape.burst => l10n.todoFocusShapeBurst,
        TodoFocusShape.pentagon => l10n.todoFocusShapePentagon,
        TodoFocusShape.hexagon => l10n.todoFocusShapeHexagon,
        TodoFocusShape.diamond => l10n.todoFocusShapeDiamond,
        TodoFocusShape.triangle => l10n.todoFocusShapeTriangle,
      };

  static String seedName(AppLocalizations l10n, TodoFocusSeed seed) =>
      switch (seed) {
        TodoFocusSeed.app => l10n.todoFocusSeedApp,
        TodoFocusSeed.ocean => l10n.todoFocusSeedOcean,
        TodoFocusSeed.teal => l10n.todoFocusSeedTeal,
        TodoFocusSeed.forest => l10n.todoFocusSeedForest,
        TodoFocusSeed.olive => l10n.todoFocusSeedOlive,
        TodoFocusSeed.amber => l10n.todoFocusSeedAmber,
        TodoFocusSeed.tomato => l10n.todoFocusSeedTomato,
        TodoFocusSeed.rose => l10n.todoFocusSeedRose,
        TodoFocusSeed.violet => l10n.todoFocusSeedViolet,
        TodoFocusSeed.gray => l10n.todoFocusSeedGray,
      };

  static String ambienceName(
    AppLocalizations l10n,
    TodoFocusAmbience ambience,
  ) => switch (ambience) {
    TodoFocusAmbience.none => l10n.todoFocusAmbienceNone,
    TodoFocusAmbience.rain => l10n.todoFocusAmbienceRain,
    TodoFocusAmbience.ocean => l10n.todoFocusAmbienceOcean,
    TodoFocusAmbience.brown => l10n.todoFocusAmbienceBrown,
    TodoFocusAmbience.fire => l10n.todoFocusAmbienceFire,
  };

  static String weightLabel(AppLocalizations l10n, int weight) {
    final name = weight <= 150
        ? l10n.todoFocusWeightThin
        : weight <= 250
        ? l10n.todoFocusWeightExtraLight
        : weight <= 350
        ? l10n.todoFocusWeightLight
        : weight <= 450
        ? l10n.todoFocusWeightRegular
        : weight <= 550
        ? l10n.todoFocusWeightMedium
        : weight <= 650
        ? l10n.todoFocusWeightSemiBold
        : weight <= 750
        ? l10n.todoFocusWeightBold
        : weight <= 850
        ? l10n.todoFocusWeightExtraBold
        : l10n.todoFocusWeightBlack;
    return '$weight · $name';
  }

  static String widthLabel(AppLocalizations l10n, int width) {
    final name = width < 85
        ? l10n.todoFocusWidthNarrow
        : width > 115
        ? l10n.todoFocusWidthWide
        : l10n.todoFocusWidthNormal;
    return '$width · $name';
  }
}
