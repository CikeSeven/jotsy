part of 'home_widget_content.dart';

// 写作统计与照片回忆的内容选项（见 home_widget_content.dart 文件头）。

/// 写作统计热力图的着色依据（与探索页热力图的“篇数 / 字数”一致）。
enum WritingHeatBasis { entries, words }

/// 写作统计在 1×1 / 2×1 / 2×2 / 4×1 聚焦展示的主数字（4×2 / 4×4 也会在底部三项里带出）。
enum WritingStatsMetric {
  streak,
  writtenDays,
  totalEntries,
  totalWords,
  monthEntries,
  monthWords,
  yearEntries,
}

class WritingStatsContent extends HomeWidgetContent {
  const WritingStatsContent({
    this.basis = WritingHeatBasis.entries,
    this.showHeatmap = true,
    this.monthlyGoal = defaultMonthlyGoal,
    this.primaryMetric = WritingStatsMetric.streak,
  });

  static const int defaultMonthlyGoal = 20;
  static const int maxMonthlyGoal = 100;

  static const WritingStatsContent defaults = WritingStatsContent();

  final WritingHeatBasis basis;

  /// 4×2 与 4×4 显示最近几周的热力图（2×2 放不下，不显示）。
  final bool showHeatmap;

  /// 4×4 尺寸显示的本月篇数目标（波浪进度条）；0 表示关闭。
  final int monthlyGoal;

  /// 1×1 到 2×2 展示的主数字；默认连续天数。
  final WritingStatsMetric primaryMetric;

  WritingStatsContent copyWith({
    WritingHeatBasis? basis,
    bool? showHeatmap,
    int? monthlyGoal,
    WritingStatsMetric? primaryMetric,
  }) => WritingStatsContent(
    basis: basis ?? this.basis,
    showHeatmap: showHeatmap ?? this.showHeatmap,
    monthlyGoal: (monthlyGoal ?? this.monthlyGoal).clamp(0, maxMonthlyGoal),
    primaryMetric: primaryMetric ?? this.primaryMetric,
  );

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'basis': basis.name,
    'heatmap': showHeatmap,
    'goal': monthlyGoal,
    'metric': primaryMetric.name,
  };

  static WritingStatsContent _fromJson(Map<Object?, Object?> json) =>
      WritingStatsContent(
        basis: _pick(WritingHeatBasis.values, json['basis'], defaults.basis),
        showHeatmap: _bool(json['heatmap'], defaults.showHeatmap),
        monthlyGoal: _int(
          json['goal'],
          defaults.monthlyGoal,
          0,
          maxMonthlyGoal,
        ),
        primaryMetric: _pick(
          WritingStatsMetric.values,
          json['metric'],
          defaults.primaryMetric,
        ),
      );

  @override
  bool operator ==(Object other) =>
      other is WritingStatsContent &&
      other.basis == basis &&
      other.showHeatmap == showHeatmap &&
      other.monthlyGoal == monthlyGoal &&
      other.primaryMetric == primaryMetric;

  @override
  int get hashCode =>
      Object.hash(basis, showHeatmap, monthlyGoal, primaryMetric);
}

/// 照片回忆从哪些日记里取照片。
enum PhotoMemorySource {
  /// 最近带照片的日记（不含私密日记与未到期的胶囊）。
  all,

  /// 往年今天前后几天的日记；这几天没有带照片的日记时退回 [all]。
  onThisDay,

  /// 某个日记本（[PhotoMemoriesContent.notebookId]，只能选非私密的）。
  notebook,
}

/// 照片回忆的外轮廓形状：[full] 为满幅圆角矩形，其余把照片本身裁成标志形状、无底框。
enum PhotoMemoryShape { full, clover4, cookie12, cookie9 }

class PhotoMemoriesContent extends HomeWidgetContent {
  const PhotoMemoriesContent({
    this.source = PhotoMemorySource.all,
    this.notebookId,
    this.showDate = true,
    this.shape = PhotoMemoryShape.full,
  });

  static const PhotoMemoriesContent defaults = PhotoMemoriesContent();

  final PhotoMemorySource source;

  /// [PhotoMemorySource.notebook] 时的日记本（业务 id）；本子被删除、变成私密或
  /// 日记本功能关闭时按 [PhotoMemorySource.all] 取。
  final String? notebookId;

  /// 照片左下角显示日期（那年今日为“N 年前的今天”）。
  final bool showDate;

  /// 照片轮廓形状（满幅、四叶草、十二瓣饼干、九瓣饼干）。
  final PhotoMemoryShape shape;

  PhotoMemoriesContent copyWith({
    PhotoMemorySource? source,
    String? Function()? notebookId,
    bool? showDate,
    PhotoMemoryShape? shape,
  }) => PhotoMemoriesContent(
    source: source ?? this.source,
    notebookId: notebookId == null ? this.notebookId : notebookId(),
    showDate: showDate ?? this.showDate,
    shape: shape ?? this.shape,
  );

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'source': source.name,
    'notebook': ?notebookId,
    'date': showDate,
    'shape': shape.name,
  };

  static PhotoMemoriesContent _fromJson(Map<Object?, Object?> json) {
    final notebook = json['notebook'];
    return PhotoMemoriesContent(
      source: _pick(PhotoMemorySource.values, json['source'], defaults.source),
      notebookId: notebook is String && notebook.isNotEmpty ? notebook : null,
      showDate: _bool(json['date'], defaults.showDate),
      shape: _pick(PhotoMemoryShape.values, json['shape'], defaults.shape),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PhotoMemoriesContent &&
      other.source == source &&
      other.notebookId == notebookId &&
      other.showDate == showDate &&
      other.shape == shape;

  @override
  int get hashCode => Object.hash(source, notebookId, showDate, shape);
}
