import 'package:meta/meta.dart';

/// AI 助手调用工具（智能体）的设置，存在 `AiPreferences.agent`（同一个
/// JSON 设置键里的 `agent` 字段，稀疏写入、逐字段容错）。
@immutable
class AiAgentOptions {
  const AiAgentOptions({
    this.enabled = true,
    this.maxSteps = defaultMaxSteps,
    this.allowChanges = true,
    this.confirmChanges = false,
  });

  static const AiAgentOptions defaults = AiAgentOptions();

  static const int defaultMaxSteps = 50;

  /// 不设上限的哨兵值：一直执行到模型给出不带调用的回答、出错或被停止。
  static const int unlimitedMaxSteps = 0;

  /// 可选的最多步数档位；末尾的 [unlimitedMaxSteps] 表示不设上限。
  static const List<int> maxStepsChoices = <int>[
    10,
    20,
    50,
    100,
    200,
    unlimitedMaxSteps,
  ];

  /// 旧版的档位（当时最高 40 步）。读到不在新档位里的旧值（40）时换成最接近
  /// 的有限新档位（50）；其余不认识的值仍回到默认。
  static const List<int> _legacyMaxSteps = <int>[10, 20, 40];

  static int _readMaxSteps(Object? value) {
    if (value is! int) return defaultMaxSteps;
    if (maxStepsChoices.contains(value)) return value;
    if (!_legacyMaxSteps.contains(value)) return defaultMaxSteps;
    var best = maxStepsChoices.first;
    for (final choice in maxStepsChoices) {
      if (choice == unlimitedMaxSteps) continue;
      if ((choice - value).abs() < (best - value).abs()) best = choice;
    }
    return best;
  }

  /// 对话时让模型调用工具（查日记、统计、打开页面等）；关掉或模型不支持
  /// 工具时退回检索问答。
  final bool enabled;

  /// 一次回答里最多调用几轮工具；有上限时最后一轮不许再调用，让模型据已有
  /// 结果作答；为 [unlimitedMaxSteps]（0）时不设上限。
  final int maxSteps;

  bool get isUnlimitedSteps => maxSteps == unlimitedMaxSteps;

  /// 交给 `AiAgentLoop` 的步数上限；不设上限时为 null。
  int? get stepLimit => isUnlimitedSteps ? null : maxSteps;

  /// 允许 AI 改动数据（新建、修改、移入回收站等，都可撤销）。关掉后只有
  /// 查询与“前往”。
  final bool allowChanges;

  /// 每次改动前都在对话里确认（默认不确认、事后可撤销；删除类无论如何都
  /// 先确认）。
  final bool confirmChanges;

  AiAgentOptions copyWith({
    bool? enabled,
    int? maxSteps,
    bool? allowChanges,
    bool? confirmChanges,
  }) => AiAgentOptions(
    enabled: enabled ?? this.enabled,
    maxSteps: maxSteps ?? this.maxSteps,
    allowChanges: allowChanges ?? this.allowChanges,
    confirmChanges: confirmChanges ?? this.confirmChanges,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    if (enabled != defaults.enabled) 'enabled': enabled,
    if (maxSteps != defaults.maxSteps) 'maxSteps': maxSteps,
    if (allowChanges != defaults.allowChanges) 'allowChanges': allowChanges,
    if (confirmChanges != defaults.confirmChanges)
      'confirmChanges': confirmChanges,
  };

  static AiAgentOptions fromJson(Object? raw) {
    if (raw is! Map) return defaults;
    bool read(String key, bool fallback) {
      final value = raw[key];
      return value is bool ? value : fallback;
    }

    return AiAgentOptions(
      enabled: read('enabled', defaults.enabled),
      maxSteps: _readMaxSteps(raw['maxSteps']),
      allowChanges: read('allowChanges', defaults.allowChanges),
      confirmChanges: read('confirmChanges', defaults.confirmChanges),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AiAgentOptions &&
      other.enabled == enabled &&
      other.maxSteps == maxSteps &&
      other.allowChanges == allowChanges &&
      other.confirmChanges == confirmChanges;

  @override
  int get hashCode =>
      Object.hash(enabled, maxSteps, allowChanges, confirmChanges);
}
