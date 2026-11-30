// AI 记忆子模块的设置（存于 `AiPreferences.memory`，不另开设置键）。
//
// 稀疏写入：全部为默认值时 `toJson()` 返回空 Map；逐字段容错解码。
// 注意：模块总开关由 `AiModule.memory` 控制（默认关闭，D1）；删除对话时记忆
// 始终保留（D7，不设联动删除开关）；自动整理默认关闭（D3）。

import 'package:meta/meta.dart';

@immutable
class AiMemoryOptions {
  const AiMemoryOptions({
    this.useInChat = true,
    this.useInFeatures = true,
    this.allowAiWrites = true,
    this.autoConfirmInferred = false,
    this.learnFromDiaries = true,
    this.autoConsolidate = false,
    this.patterns = false,
    this.sensitiveTopics = false,
    this.snapshotBudget = defaultSnapshotBudget,
  });

  static const AiMemoryOptions defaults = AiMemoryOptions();

  static const int defaultSnapshotBudget = 1200;
  static const List<int> snapshotBudgetChoices = <int>[
    500,
    800,
    1200,
    2000,
    3000,
    4000,
  ];

  /// 对话使用记忆（常驻快照 + 按需检索工具）。
  final bool useInChat;

  /// 回应、灵感、回顾、写作与智能填写按矩阵取用相关记忆。
  final bool useInFeatures;

  /// AI 可在对话中通过工具记住 / 更新 / 忘掉；关掉后只能用户手写。
  final bool allowAiWrites;

  /// 日记推断直接生效；关时进入“待确认”（规律与导入始终进待确认）。
  final bool autoConfirmInferred;

  /// “整理记忆”时读取增量日记；关时只整理对话。
  final bool learnFromDiaries;

  /// 自动整理记忆（D3，默认关闭；仅发往已确认的主机，静默执行不弹窗）。
  final bool autoConsolidate;

  /// 允许基于本地统计推测规律（默认关闭，一律待确认）。
  final bool patterns;

  /// 允许记住健康、心理、财务等敏感话题（默认关闭）。
  final bool sensitiveTopics;

  /// 常驻快照的字数上限（500–4000，默认 1200）。
  final int snapshotBudget;

  AiMemoryOptions copyWith({
    bool? useInChat,
    bool? useInFeatures,
    bool? allowAiWrites,
    bool? autoConfirmInferred,
    bool? learnFromDiaries,
    bool? autoConsolidate,
    bool? patterns,
    bool? sensitiveTopics,
    int? snapshotBudget,
  }) {
    return AiMemoryOptions(
      useInChat: useInChat ?? this.useInChat,
      useInFeatures: useInFeatures ?? this.useInFeatures,
      allowAiWrites: allowAiWrites ?? this.allowAiWrites,
      autoConfirmInferred: autoConfirmInferred ?? this.autoConfirmInferred,
      learnFromDiaries: learnFromDiaries ?? this.learnFromDiaries,
      autoConsolidate: autoConsolidate ?? this.autoConsolidate,
      patterns: patterns ?? this.patterns,
      sensitiveTopics: sensitiveTopics ?? this.sensitiveTopics,
      snapshotBudget: snapshotBudget ?? this.snapshotBudget,
    );
  }

  Map<String, Object?> toJson() {
    const d = defaults;
    return <String, Object?>{
      if (useInChat != d.useInChat) 'useInChat': useInChat,
      if (useInFeatures != d.useInFeatures) 'useInFeatures': useInFeatures,
      if (allowAiWrites != d.allowAiWrites) 'allowAiWrites': allowAiWrites,
      if (autoConfirmInferred != d.autoConfirmInferred)
        'autoConfirmInferred': autoConfirmInferred,
      if (learnFromDiaries != d.learnFromDiaries)
        'learnFromDiaries': learnFromDiaries,
      if (autoConsolidate != d.autoConsolidate)
        'autoConsolidate': autoConsolidate,
      if (patterns != d.patterns) 'patterns': patterns,
      if (sensitiveTopics != d.sensitiveTopics)
        'sensitiveTopics': sensitiveTopics,
      if (snapshotBudget != d.snapshotBudget) 'snapshotBudget': snapshotBudget,
    };
  }

  static AiMemoryOptions fromJson(Object? raw) {
    if (raw is! Map) return defaults;
    const d = defaults;
    bool readBool(String key, bool fallback) =>
        raw[key] is bool ? raw[key] as bool : fallback;
    final budgetRaw = raw['snapshotBudget'];
    final budget = budgetRaw is int && snapshotBudgetChoices.contains(budgetRaw)
        ? budgetRaw
        : d.snapshotBudget;
    return AiMemoryOptions(
      useInChat: readBool('useInChat', d.useInChat),
      useInFeatures: readBool('useInFeatures', d.useInFeatures),
      allowAiWrites: readBool('allowAiWrites', d.allowAiWrites),
      autoConfirmInferred: readBool(
        'autoConfirmInferred',
        d.autoConfirmInferred,
      ),
      learnFromDiaries: readBool('learnFromDiaries', d.learnFromDiaries),
      autoConsolidate: readBool('autoConsolidate', d.autoConsolidate),
      patterns: readBool('patterns', d.patterns),
      sensitiveTopics: readBool('sensitiveTopics', d.sensitiveTopics),
      snapshotBudget: budget,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AiMemoryOptions &&
      other.useInChat == useInChat &&
      other.useInFeatures == useInFeatures &&
      other.allowAiWrites == allowAiWrites &&
      other.autoConfirmInferred == autoConfirmInferred &&
      other.learnFromDiaries == learnFromDiaries &&
      other.autoConsolidate == autoConsolidate &&
      other.patterns == patterns &&
      other.sensitiveTopics == sensitiveTopics &&
      other.snapshotBudget == snapshotBudget;

  @override
  int get hashCode => Object.hash(
    useInChat,
    useInFeatures,
    allowAiWrites,
    autoConfirmInferred,
    learnFromDiaries,
    autoConsolidate,
    patterns,
    sensitiveTopics,
    snapshotBudget,
  );
}
