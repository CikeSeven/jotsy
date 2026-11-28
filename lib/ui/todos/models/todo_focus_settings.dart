import 'package:flutter/foundation.dart';

/// 专注表盘画法。枚举名即持久化值。
enum TodoFocusDialStyle {
  wave,
  liquid,
  ticks,
  sector,
  beads,
  minimal;

  static TodoFocusDialStyle? parse(Object? raw) =>
      raw is String ? values.asNameMap()[raw] : null;
}

/// 专注页独立配色种子。枚举名即持久化值；[app] 表示跟随应用主题。
enum TodoFocusSeed {
  app,
  ocean,
  teal,
  forest,
  olive,
  amber,
  tomato,
  rose,
  violet,
  gray;

  static TodoFocusSeed? parse(Object? raw) =>
      raw is String ? values.asNameMap()[raw] : null;
}

/// 纯净模式背景策略。枚举名即持久化值。
enum TodoFocusZenBackdrop {
  theme,
  dark;

  static TodoFocusZenBackdrop? parse(Object? raw) =>
      raw is String ? values.asNameMap()[raw] : null;
}

/// 18 种 Material 3 Expressive 有机容器形状。枚举名即持久化值。
enum TodoFocusShape {
  circle,
  squircle,
  cookie4,
  cookie6,
  cookie9,
  cookie12,
  clover4,
  clover8,
  flower,
  puffy,
  sunny,
  verySunny,
  softBurst,
  burst,
  pentagon,
  hexagon,
  diamond,
  triangle;

  static TodoFocusShape? parse(Object? raw) =>
      raw is String ? values.asNameMap()[raw] : null;
}

/// 形状对应的计时状态目标。
enum TodoFocusShapeTarget { focus, breakPhase, pause, done }

/// 数字计时方式。枚举名即持久化值。
enum TodoFocusDigitMode {
  countdown,
  countup;

  static TodoFocusDigitMode? parse(Object? raw) =>
      raw is String ? values.asNameMap()[raw] : null;
}

/// 数字切换动画样式。枚举名即持久化值。
enum TodoFocusDigitAnim {
  roll,
  fade,
  none;

  static TodoFocusDigitAnim? parse(Object? raw) =>
      raw is String ? values.asNameMap()[raw] : null;
}

/// 动效方案（对应 Expressive / Standard 弹簧参数）。枚举名即持久化值。
enum TodoFocusMotionScheme {
  expressive,
  standard;

  static TodoFocusMotionScheme? parse(Object? raw) =>
      raw is String ? values.asNameMap()[raw] : null;
}

/// 专注环境声种类。枚举名即持久化值。
enum TodoFocusAmbience {
  none,
  rain,
  ocean,
  brown,
  fire;

  static TodoFocusAmbience? parse(Object? raw) =>
      raw is String ? values.asNameMap()[raw] : null;
}

/// 四个计时状态各自的容器形状配置。
@immutable
class TodoFocusShapeSet {
  const TodoFocusShapeSet({
    this.focus = TodoFocusShape.cookie12,
    this.breakShape = TodoFocusShape.flower,
    this.pause = TodoFocusShape.squircle,
    this.done = TodoFocusShape.softBurst,
  });

  static const TodoFocusShapeSet defaults = TodoFocusShapeSet();

  final TodoFocusShape focus;
  final TodoFocusShape breakShape;
  final TodoFocusShape pause;
  final TodoFocusShape done;

  TodoFocusShape of(TodoFocusShapeTarget target) => switch (target) {
    TodoFocusShapeTarget.focus => focus,
    TodoFocusShapeTarget.breakPhase => breakShape,
    TodoFocusShapeTarget.pause => pause,
    TodoFocusShapeTarget.done => done,
  };

  TodoFocusShapeSet withTarget(
    TodoFocusShapeTarget target,
    TodoFocusShape shape,
  ) => switch (target) {
    TodoFocusShapeTarget.focus => copyWith(focus: shape),
    TodoFocusShapeTarget.breakPhase => copyWith(breakShape: shape),
    TodoFocusShapeTarget.pause => copyWith(pause: shape),
    TodoFocusShapeTarget.done => copyWith(done: shape),
  };

  static TodoFocusShapeSet fromJson(Object? raw) {
    if (raw is! Map) return defaults;
    return TodoFocusShapeSet(
      focus: TodoFocusShape.parse(raw['focus']) ?? defaults.focus,
      breakShape: TodoFocusShape.parse(raw['break']) ?? defaults.breakShape,
      pause: TodoFocusShape.parse(raw['pause']) ?? defaults.pause,
      done: TodoFocusShape.parse(raw['done']) ?? defaults.done,
    );
  }

  Map<String, Object?> toDiffJson() => <String, Object?>{
    if (focus != defaults.focus) 'focus': focus.name,
    if (breakShape != defaults.breakShape) 'break': breakShape.name,
    if (pause != defaults.pause) 'pause': pause.name,
    if (done != defaults.done) 'done': done.name,
  };

  TodoFocusShapeSet copyWith({
    TodoFocusShape? focus,
    TodoFocusShape? breakShape,
    TodoFocusShape? pause,
    TodoFocusShape? done,
  }) => TodoFocusShapeSet(
    focus: focus ?? this.focus,
    breakShape: breakShape ?? this.breakShape,
    pause: pause ?? this.pause,
    done: done ?? this.done,
  );

  @override
  bool operator ==(Object other) =>
      other is TodoFocusShapeSet &&
      other.focus == focus &&
      other.breakShape == breakShape &&
      other.pause == pause &&
      other.done == done;

  @override
  int get hashCode => Object.hash(focus, breakShape, pause, done);
}

/// 专注页外观配置。
@immutable
class TodoFocusAppearanceSettings {
  const TodoFocusAppearanceSettings({
    this.dial = TodoFocusDialStyle.wave,
    this.seed = TodoFocusSeed.app,
    this.breakTertiary = true,
    this.ambient = true,
    this.zenBackdrop = TodoFocusZenBackdrop.dark,
    this.shapes = TodoFocusShapeSet.defaults,
  });

  static const TodoFocusAppearanceSettings defaults =
      TodoFocusAppearanceSettings();

  final TodoFocusDialStyle dial;
  final TodoFocusSeed seed;
  final bool breakTertiary;
  final bool ambient;
  final TodoFocusZenBackdrop zenBackdrop;
  final TodoFocusShapeSet shapes;

  static TodoFocusAppearanceSettings fromJson(Object? raw) {
    if (raw is! Map) return defaults;
    return TodoFocusAppearanceSettings(
      dial: TodoFocusDialStyle.parse(raw['dial']) ?? defaults.dial,
      seed: TodoFocusSeed.parse(raw['seed']) ?? defaults.seed,
      breakTertiary: raw['breakTertiary'] is bool
          ? raw['breakTertiary'] as bool
          : defaults.breakTertiary,
      ambient: raw['ambient'] is bool
          ? raw['ambient'] as bool
          : defaults.ambient,
      zenBackdrop:
          TodoFocusZenBackdrop.parse(raw['zenBackdrop']) ??
          defaults.zenBackdrop,
      shapes: TodoFocusShapeSet.fromJson(raw['shapes']),
    );
  }

  Map<String, Object?> toDiffJson() {
    final shapeDiff = shapes.toDiffJson();
    return <String, Object?>{
      if (dial != defaults.dial) 'dial': dial.name,
      if (seed != defaults.seed) 'seed': seed.name,
      if (breakTertiary != defaults.breakTertiary)
        'breakTertiary': breakTertiary,
      if (ambient != defaults.ambient) 'ambient': ambient,
      if (zenBackdrop != defaults.zenBackdrop) 'zenBackdrop': zenBackdrop.name,
      if (shapeDiff.isNotEmpty) 'shapes': shapeDiff,
    };
  }

  TodoFocusAppearanceSettings copyWith({
    TodoFocusDialStyle? dial,
    TodoFocusSeed? seed,
    bool? breakTertiary,
    bool? ambient,
    TodoFocusZenBackdrop? zenBackdrop,
    TodoFocusShapeSet? shapes,
  }) => TodoFocusAppearanceSettings(
    dial: dial ?? this.dial,
    seed: seed ?? this.seed,
    breakTertiary: breakTertiary ?? this.breakTertiary,
    ambient: ambient ?? this.ambient,
    zenBackdrop: zenBackdrop ?? this.zenBackdrop,
    shapes: shapes ?? this.shapes,
  );

  @override
  bool operator ==(Object other) =>
      other is TodoFocusAppearanceSettings &&
      other.dial == dial &&
      other.seed == seed &&
      other.breakTertiary == breakTertiary &&
      other.ambient == ambient &&
      other.zenBackdrop == zenBackdrop &&
      other.shapes == shapes;

  @override
  int get hashCode =>
      Object.hash(dial, seed, breakTertiary, ambient, zenBackdrop, shapes);
}

/// 专注页数字排版与显示配置。
@immutable
class TodoFocusDigitsSettings {
  const TodoFocusDigitsSettings({
    this.weight = 620,
    this.width = 100,
    this.scale = 1.0,
    this.mode = TodoFocusDigitMode.countdown,
    this.anim = TodoFocusDigitAnim.roll,
    this.seconds = true,
    this.percent = true,
    this.endTime = true,
  });

  static const TodoFocusDigitsSettings defaults = TodoFocusDigitsSettings();

  static const int minWeight = 100;
  static const int maxWeight = 1000;
  static const int weightStep = 10;
  static const int minWidth = 25;
  static const int maxWidth = 151;
  static const double minScale = 0.8;
  static const double maxScale = 1.3;
  static const double scaleStep = 0.05;

  final int weight;
  final int width;
  final double scale;
  final TodoFocusDigitMode mode;
  final TodoFocusDigitAnim anim;
  final bool seconds;
  final bool percent;
  final bool endTime;

  static TodoFocusDigitsSettings fromJson(Object? raw) {
    if (raw is! Map) return defaults;
    final w = raw['weight'];
    final wd = raw['width'];
    final sc = raw['scale'];
    return TodoFocusDigitsSettings(
      weight: w is int && w >= minWeight && w <= maxWeight
          ? (w / weightStep).round() * weightStep
          : defaults.weight,
      width: wd is int && wd >= minWidth && wd <= maxWidth
          ? wd
          : defaults.width,
      scale: sc is num && sc >= minScale && sc <= maxScale
          ? double.parse(
              ((sc / scaleStep).round() * scaleStep).toStringAsFixed(2),
            )
          : defaults.scale,
      mode: TodoFocusDigitMode.parse(raw['mode']) ?? defaults.mode,
      anim: TodoFocusDigitAnim.parse(raw['anim']) ?? defaults.anim,
      seconds: raw['seconds'] is bool
          ? raw['seconds'] as bool
          : defaults.seconds,
      percent: raw['percent'] is bool
          ? raw['percent'] as bool
          : defaults.percent,
      endTime: raw['endTime'] is bool
          ? raw['endTime'] as bool
          : defaults.endTime,
    );
  }

  Map<String, Object?> toDiffJson() => <String, Object?>{
    if (weight != defaults.weight) 'weight': weight,
    if (width != defaults.width) 'width': width,
    if ((scale - defaults.scale).abs() > 1e-4) 'scale': scale,
    if (mode != defaults.mode) 'mode': mode.name,
    if (anim != defaults.anim) 'anim': anim.name,
    if (seconds != defaults.seconds) 'seconds': seconds,
    if (percent != defaults.percent) 'percent': percent,
    if (endTime != defaults.endTime) 'endTime': endTime,
  };

  TodoFocusDigitsSettings copyWith({
    int? weight,
    int? width,
    double? scale,
    TodoFocusDigitMode? mode,
    TodoFocusDigitAnim? anim,
    bool? seconds,
    bool? percent,
    bool? endTime,
  }) => TodoFocusDigitsSettings(
    weight: weight ?? this.weight,
    width: width ?? this.width,
    scale: scale ?? this.scale,
    mode: mode ?? this.mode,
    anim: anim ?? this.anim,
    seconds: seconds ?? this.seconds,
    percent: percent ?? this.percent,
    endTime: endTime ?? this.endTime,
  );

  @override
  bool operator ==(Object other) =>
      other is TodoFocusDigitsSettings &&
      other.weight == weight &&
      other.width == width &&
      (other.scale - scale).abs() < 1e-4 &&
      other.mode == mode &&
      other.anim == anim &&
      other.seconds == seconds &&
      other.percent == percent &&
      other.endTime == endTime;

  @override
  int get hashCode => Object.hash(
    weight,
    width,
    (scale * 100).round(),
    mode,
    anim,
    seconds,
    percent,
    endTime,
  );
}

/// 专注页动效偏好。
@immutable
class TodoFocusMotionSettings {
  const TodoFocusMotionSettings({
    this.scheme = TodoFocusMotionScheme.expressive,
    this.wave = 1.0,
    this.spin = 1.0,
    this.breathing = true,
    this.celebrate = true,
    this.pausePulse = true,
  });

  static const TodoFocusMotionSettings defaults = TodoFocusMotionSettings();

  final TodoFocusMotionScheme scheme;
  final double wave;
  final double spin;
  final bool breathing;
  final bool celebrate;
  final bool pausePulse;

  static TodoFocusMotionSettings fromJson(Object? raw) {
    if (raw is! Map) return defaults;
    double readFactor(Object? v, double fallback) {
      if (v is! num || v < 0 || v > 2) return fallback;
      return double.parse(((v * 10).round() / 10).toStringAsFixed(1));
    }

    return TodoFocusMotionSettings(
      scheme: TodoFocusMotionScheme.parse(raw['scheme']) ?? defaults.scheme,
      wave: readFactor(raw['wave'], defaults.wave),
      spin: readFactor(raw['spin'], defaults.spin),
      breathing: raw['breathing'] is bool
          ? raw['breathing'] as bool
          : defaults.breathing,
      celebrate: raw['celebrate'] is bool
          ? raw['celebrate'] as bool
          : defaults.celebrate,
      pausePulse: raw['pausePulse'] is bool
          ? raw['pausePulse'] as bool
          : defaults.pausePulse,
    );
  }

  Map<String, Object?> toDiffJson() => <String, Object?>{
    if (scheme != defaults.scheme) 'scheme': scheme.name,
    if ((wave - defaults.wave).abs() > 1e-4) 'wave': wave,
    if ((spin - defaults.spin).abs() > 1e-4) 'spin': spin,
    if (breathing != defaults.breathing) 'breathing': breathing,
    if (celebrate != defaults.celebrate) 'celebrate': celebrate,
    if (pausePulse != defaults.pausePulse) 'pausePulse': pausePulse,
  };

  TodoFocusMotionSettings copyWith({
    TodoFocusMotionScheme? scheme,
    double? wave,
    double? spin,
    bool? breathing,
    bool? celebrate,
    bool? pausePulse,
  }) => TodoFocusMotionSettings(
    scheme: scheme ?? this.scheme,
    wave: wave ?? this.wave,
    spin: spin ?? this.spin,
    breathing: breathing ?? this.breathing,
    celebrate: celebrate ?? this.celebrate,
    pausePulse: pausePulse ?? this.pausePulse,
  );

  @override
  bool operator ==(Object other) =>
      other is TodoFocusMotionSettings &&
      other.scheme == scheme &&
      (other.wave - wave).abs() < 1e-4 &&
      (other.spin - spin).abs() < 1e-4 &&
      other.breathing == breathing &&
      other.celebrate == celebrate &&
      other.pausePulse == pausePulse;

  @override
  int get hashCode => Object.hash(
    scheme,
    (wave * 10).round(),
    (spin * 10).round(),
    breathing,
    celebrate,
    pausePulse,
  );
}

/// 专注页环境声与提示音偏好（环境声、提示音、秒针滴答可分别独立调节音量）。
@immutable
class TodoFocusSoundSettings {
  const TodoFocusSoundSettings({
    this.ambience = TodoFocusAmbience.none,
    this.ambienceVolume = 0.6,
    this.chimeVolume = 0.7,
    this.tickVolume = 0.5,
    this.tick = false,
    this.chime = true,
    this.duringBreak = false,
  });

  static const TodoFocusSoundSettings defaults = TodoFocusSoundSettings();

  final TodoFocusAmbience ambience;
  final double ambienceVolume;
  final double chimeVolume;
  final double tickVolume;
  final bool tick;
  final bool chime;
  final bool duringBreak;

  static double? _readVolume(Object? raw) {
    if (raw is! num || raw < 0 || raw > 1) return null;
    return double.parse(((raw * 20).round() / 20).toStringAsFixed(2));
  }

  static TodoFocusSoundSettings fromJson(Object? raw) {
    if (raw is! Map) return defaults;
    // 兼容旧版单一 volume 字段，缺省独立音量时平滑迁移。
    final legacy = _readVolume(raw['volume']);
    return TodoFocusSoundSettings(
      ambience: TodoFocusAmbience.parse(raw['ambience']) ?? defaults.ambience,
      ambienceVolume:
          _readVolume(raw['ambienceVolume']) ??
          legacy ??
          defaults.ambienceVolume,
      chimeVolume:
          _readVolume(raw['chimeVolume']) ?? legacy ?? defaults.chimeVolume,
      tickVolume:
          _readVolume(raw['tickVolume']) ?? legacy ?? defaults.tickVolume,
      tick: raw['tick'] is bool ? raw['tick'] as bool : defaults.tick,
      chime: raw['chime'] is bool ? raw['chime'] as bool : defaults.chime,
      duringBreak: raw['duringBreak'] is bool
          ? raw['duringBreak'] as bool
          : defaults.duringBreak,
    );
  }

  Map<String, Object?> toDiffJson() => <String, Object?>{
    if (ambience != defaults.ambience) 'ambience': ambience.name,
    if ((ambienceVolume - defaults.ambienceVolume).abs() > 1e-4)
      'ambienceVolume': ambienceVolume,
    if ((chimeVolume - defaults.chimeVolume).abs() > 1e-4)
      'chimeVolume': chimeVolume,
    if ((tickVolume - defaults.tickVolume).abs() > 1e-4)
      'tickVolume': tickVolume,
    if (tick != defaults.tick) 'tick': tick,
    if (chime != defaults.chime) 'chime': chime,
    if (duringBreak != defaults.duringBreak) 'duringBreak': duringBreak,
  };

  TodoFocusSoundSettings copyWith({
    TodoFocusAmbience? ambience,
    double? ambienceVolume,
    double? chimeVolume,
    double? tickVolume,
    bool? tick,
    bool? chime,
    bool? duringBreak,
  }) => TodoFocusSoundSettings(
    ambience: ambience ?? this.ambience,
    ambienceVolume: ambienceVolume ?? this.ambienceVolume,
    chimeVolume: chimeVolume ?? this.chimeVolume,
    tickVolume: tickVolume ?? this.tickVolume,
    tick: tick ?? this.tick,
    chime: chime ?? this.chime,
    duringBreak: duringBreak ?? this.duringBreak,
  );

  @override
  bool operator ==(Object other) =>
      other is TodoFocusSoundSettings &&
      other.ambience == ambience &&
      (other.ambienceVolume - ambienceVolume).abs() < 1e-4 &&
      (other.chimeVolume - chimeVolume).abs() < 1e-4 &&
      (other.tickVolume - tickVolume).abs() < 1e-4 &&
      other.tick == tick &&
      other.chime == chime &&
      other.duringBreak == duringBreak;

  @override
  int get hashCode => Object.hash(
    ambience,
    (ambienceVolume * 100).round(),
    (chimeVolume * 100).round(),
    (tickVolume * 100).round(),
    tick,
    chime,
    duringBreak,
  );
}

/// 专注主题预设（一键切换表盘、种子色、四态形状、字重字宽与背景浮游）。
enum TodoFocusPreset {
  petal(
    dial: TodoFocusDialStyle.wave,
    seed: TodoFocusSeed.app,
    shapes: TodoFocusShapeSet(
      focus: TodoFocusShape.cookie12,
      breakShape: TodoFocusShape.flower,
      pause: TodoFocusShape.squircle,
      done: TodoFocusShape.softBurst,
    ),
    weight: 620,
    width: 100,
    ambient: true,
  ),
  tide(
    dial: TodoFocusDialStyle.liquid,
    seed: TodoFocusSeed.teal,
    shapes: TodoFocusShapeSet(
      focus: TodoFocusShape.cookie9,
      breakShape: TodoFocusShape.clover8,
      pause: TodoFocusShape.circle,
      done: TodoFocusShape.sunny,
    ),
    weight: 760,
    width: 112,
    ambient: true,
  ),
  watch(
    dial: TodoFocusDialStyle.ticks,
    seed: TodoFocusSeed.gray,
    shapes: TodoFocusShapeSet(
      focus: TodoFocusShape.circle,
      breakShape: TodoFocusShape.cookie12,
      pause: TodoFocusShape.circle,
      done: TodoFocusShape.verySunny,
    ),
    weight: 300,
    width: 78,
    ambient: false,
  ),
  tomato(
    dial: TodoFocusDialStyle.sector,
    seed: TodoFocusSeed.tomato,
    shapes: TodoFocusShapeSet(
      focus: TodoFocusShape.cookie6,
      breakShape: TodoFocusShape.sunny,
      pause: TodoFocusShape.squircle,
      done: TodoFocusShape.burst,
    ),
    weight: 860,
    width: 118,
    ambient: false,
  ),
  grove(
    dial: TodoFocusDialStyle.beads,
    seed: TodoFocusSeed.forest,
    shapes: TodoFocusShapeSet(
      focus: TodoFocusShape.clover4,
      breakShape: TodoFocusShape.flower,
      pause: TodoFocusShape.circle,
      done: TodoFocusShape.softBurst,
    ),
    weight: 560,
    width: 100,
    ambient: true,
  ),
  blank(
    dial: TodoFocusDialStyle.minimal,
    seed: TodoFocusSeed.violet,
    shapes: TodoFocusShapeSet(
      focus: TodoFocusShape.puffy,
      breakShape: TodoFocusShape.softBurst,
      pause: TodoFocusShape.circle,
      done: TodoFocusShape.verySunny,
    ),
    weight: 220,
    width: 64,
    ambient: false,
  );

  const TodoFocusPreset({
    required this.dial,
    required this.seed,
    required this.shapes,
    required this.weight,
    required this.width,
    required this.ambient,
  });

  final TodoFocusDialStyle dial;
  final TodoFocusSeed seed;
  final TodoFocusShapeSet shapes;
  final int weight;
  final int width;
  final bool ambient;

  bool matches(TodoFocusSettings s) =>
      s.appearance.dial == dial &&
      s.appearance.seed == seed &&
      s.appearance.ambient == ambient &&
      s.appearance.shapes == shapes &&
      s.digits.weight == weight &&
      s.digits.width == width;

  TodoFocusSettings applyTo(TodoFocusSettings s) => s.copyWith(
    appearance: s.appearance.copyWith(
      dial: dial,
      seed: seed,
      ambient: ambient,
      shapes: shapes,
    ),
    digits: s.digits.copyWith(weight: weight, width: width),
  );
}

/// 专注计时的完整偏好：节奏、流程、外观、数字、动效与声音。
///
/// 存在待办偏好 `app.settings.todos` 的 `focus` 对象里（随备份、随“同步
/// 设置”），逐字段容错：类型不对或超出可选范围时回到默认。只写出与默认不
/// 同的字段，全部为默认时不写出 `focus` 对象。
@immutable
class TodoFocusSettings {
  const TodoFocusSettings({
    this.focusMinutes = 25,
    this.shortBreakMinutes = 5,
    this.longBreakMinutes = 15,
    this.longBreakEvery = 4,
    this.autoStartBreak = false,
    this.autoStartFocus = false,
    this.holdToStop = true,
    this.keepScreenOn = true,
    this.appearance = TodoFocusAppearanceSettings.defaults,
    this.digits = TodoFocusDigitsSettings.defaults,
    this.motion = TodoFocusMotionSettings.defaults,
    this.sound = TodoFocusSoundSettings.defaults,
  });

  static const TodoFocusSettings defaults = TodoFocusSettings();

  /// 专注时长允许 5–120 之间任意 5 的倍数。
  static const int minFocusMinutes = 5;
  static const int maxFocusMinutes = 120;
  static const int focusStepMinutes = 5;

  /// 待办设置页里的常用专注时长列表。
  static const List<int> focusChoices = <int>[15, 20, 25, 30, 45, 50, 60, 90];

  /// 专注页准备态表盘下方的快捷按钮组。
  static const List<int> quickFocusChoices = <int>[15, 25, 45, 60, 90];

  static const List<int> shortBreakChoices = <int>[3, 5, 10, 15];
  static const List<int> longBreakChoices = <int>[10, 15, 20, 30];
  static const List<int> longBreakEveryChoices = <int>[2, 3, 4, 5, 6];

  final int focusMinutes;
  final int shortBreakMinutes;
  final int longBreakMinutes;

  /// 每专注几轮后长休一次。
  final int longBreakEvery;

  /// 专注结束后自动开始休息（留 5 秒取消窗口）。
  final bool autoStartBreak;

  /// 休息结束后自动开始下一轮专注（留 5 秒取消窗口）。
  final bool autoStartFocus;

  /// 结束键需长按触发，避免误触提前结束。
  final bool holdToStop;

  /// 计时期间手机端保持屏幕常亮。
  final bool keepScreenOn;

  final TodoFocusAppearanceSettings appearance;
  final TodoFocusDigitsSettings digits;
  final TodoFocusMotionSettings motion;
  final TodoFocusSoundSettings sound;

  static const _keyFocus = 'focusMinutes';
  static const _keyShort = 'shortBreakMinutes';
  static const _keyLong = 'longBreakMinutes';
  static const _keyEvery = 'longBreakEvery';
  static const _keyAutoBreak = 'autoStartBreak';
  static const _keyAutoFocus = 'autoStartFocus';
  static const _keyHoldStop = 'holdToStop';
  static const _keyKeepScreen = 'keepScreenOn';
  static const _keyAppearance = 'appearance';
  static const _keyDigits = 'digits';
  static const _keyMotion = 'motion';
  static const _keySound = 'sound';

  static bool isValidFocusMinutes(int v) =>
      v >= minFocusMinutes && v <= maxFocusMinutes && v % focusStepMinutes == 0;

  static TodoFocusSettings fromJson(Object? raw) {
    if (raw is! Map) return defaults;
    int readChoice(String key, List<int> choices, int fallback) {
      final value = raw[key];
      return value is int && choices.contains(value) ? value : fallback;
    }

    bool readBool(String key, bool fallback) {
      final value = raw[key];
      return value is bool ? value : fallback;
    }

    final rawFocus = raw[_keyFocus];
    final focusMinutes = rawFocus is int && isValidFocusMinutes(rawFocus)
        ? rawFocus
        : defaults.focusMinutes;

    return TodoFocusSettings(
      focusMinutes: focusMinutes,
      shortBreakMinutes: readChoice(
        _keyShort,
        shortBreakChoices,
        defaults.shortBreakMinutes,
      ),
      longBreakMinutes: readChoice(
        _keyLong,
        longBreakChoices,
        defaults.longBreakMinutes,
      ),
      longBreakEvery: readChoice(
        _keyEvery,
        longBreakEveryChoices,
        defaults.longBreakEvery,
      ),
      autoStartBreak: readBool(_keyAutoBreak, defaults.autoStartBreak),
      autoStartFocus: readBool(_keyAutoFocus, defaults.autoStartFocus),
      holdToStop: readBool(_keyHoldStop, defaults.holdToStop),
      keepScreenOn: readBool(_keyKeepScreen, defaults.keepScreenOn),
      appearance: TodoFocusAppearanceSettings.fromJson(raw[_keyAppearance]),
      digits: TodoFocusDigitsSettings.fromJson(raw[_keyDigits]),
      motion: TodoFocusMotionSettings.fromJson(raw[_keyMotion]),
      sound: TodoFocusSoundSettings.fromJson(raw[_keySound]),
    );
  }

  /// 只写出与默认不同的字段。
  Map<String, Object?> toJson() {
    final appDiff = appearance.toDiffJson();
    final digitsDiff = digits.toDiffJson();
    final motionDiff = motion.toDiffJson();
    final soundDiff = sound.toDiffJson();
    return <String, Object?>{
      if (focusMinutes != defaults.focusMinutes) _keyFocus: focusMinutes,
      if (shortBreakMinutes != defaults.shortBreakMinutes)
        _keyShort: shortBreakMinutes,
      if (longBreakMinutes != defaults.longBreakMinutes)
        _keyLong: longBreakMinutes,
      if (longBreakEvery != defaults.longBreakEvery) _keyEvery: longBreakEvery,
      if (autoStartBreak != defaults.autoStartBreak)
        _keyAutoBreak: autoStartBreak,
      if (autoStartFocus != defaults.autoStartFocus)
        _keyAutoFocus: autoStartFocus,
      if (holdToStop != defaults.holdToStop) _keyHoldStop: holdToStop,
      if (keepScreenOn != defaults.keepScreenOn) _keyKeepScreen: keepScreenOn,
      if (appDiff.isNotEmpty) _keyAppearance: appDiff,
      if (digitsDiff.isNotEmpty) _keyDigits: digitsDiff,
      if (motionDiff.isNotEmpty) _keyMotion: motionDiff,
      if (soundDiff.isNotEmpty) _keySound: soundDiff,
    };
  }

  TodoFocusSettings copyWith({
    int? focusMinutes,
    int? shortBreakMinutes,
    int? longBreakMinutes,
    int? longBreakEvery,
    bool? autoStartBreak,
    bool? autoStartFocus,
    bool? holdToStop,
    bool? keepScreenOn,
    TodoFocusAppearanceSettings? appearance,
    TodoFocusDigitsSettings? digits,
    TodoFocusMotionSettings? motion,
    TodoFocusSoundSettings? sound,
  }) => TodoFocusSettings(
    focusMinutes: focusMinutes ?? this.focusMinutes,
    shortBreakMinutes: shortBreakMinutes ?? this.shortBreakMinutes,
    longBreakMinutes: longBreakMinutes ?? this.longBreakMinutes,
    longBreakEvery: longBreakEvery ?? this.longBreakEvery,
    autoStartBreak: autoStartBreak ?? this.autoStartBreak,
    autoStartFocus: autoStartFocus ?? this.autoStartFocus,
    holdToStop: holdToStop ?? this.holdToStop,
    keepScreenOn: keepScreenOn ?? this.keepScreenOn,
    appearance: appearance ?? this.appearance,
    digits: digits ?? this.digits,
    motion: motion ?? this.motion,
    sound: sound ?? this.sound,
  );

  @override
  bool operator ==(Object other) =>
      other is TodoFocusSettings &&
      other.focusMinutes == focusMinutes &&
      other.shortBreakMinutes == shortBreakMinutes &&
      other.longBreakMinutes == longBreakMinutes &&
      other.longBreakEvery == longBreakEvery &&
      other.autoStartBreak == autoStartBreak &&
      other.autoStartFocus == autoStartFocus &&
      other.holdToStop == holdToStop &&
      other.keepScreenOn == keepScreenOn &&
      other.appearance == appearance &&
      other.digits == digits &&
      other.motion == motion &&
      other.sound == sound;

  @override
  int get hashCode => Object.hash(
    focusMinutes,
    shortBreakMinutes,
    longBreakMinutes,
    longBreakEvery,
    autoStartBreak,
    autoStartFocus,
    holdToStop,
    keepScreenOn,
    appearance,
    digits,
    motion,
    sound,
  );
}
