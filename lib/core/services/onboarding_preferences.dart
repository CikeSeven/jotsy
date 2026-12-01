// 首次启动欢迎页与引导进度（本机专属，不随备份导出、不参与局域网同步）。
//
// 存储：单个 JSON 设置键 `app.settings.onboarding`（经
// `SettingsService.setOnboardingRaw`），逐字段容错解析。

import 'dart:convert';

import 'package:flutter/foundation.dart';

/// 首次启动欢迎页的完成与协议同意状态。不可变。
@immutable
class OnboardingPreferences {
  const OnboardingPreferences({
    this.completed = false,
    this.acceptedTermsVersion = 0,
    this.completedAtEpochMs,
  });

  /// 当前用户协议版本号。
  static const int currentTermsVersion = 1;

  static const OnboardingPreferences defaults = OnboardingPreferences();

  /// 已完成当前版本协议与引导的状态模板（便于测试与老用户静默迁移）。
  static const OnboardingPreferences completedCurrent = OnboardingPreferences(
    completed: true,
    acceptedTermsVersion: currentTermsVersion,
  );

  static const String _keyCompleted = 'completed';
  static const String _keyTermsVersion = 'terms_version';
  static const String _keyCompletedAt = 'completed_at';

  /// 是否已完成首次欢迎引导（或作为已有数据的老用户自动跳过）。
  final bool completed;

  /// 已同意的用户协议与隐私政策版本号（0 表示尚未同意）。
  final int acceptedTermsVersion;

  /// 完成引导时的毫秒级时间戳（可选）。
  final int? completedAtEpochMs;

  /// 构造完成态（带当前协议版本与完成时间）。
  factory OnboardingPreferences.markCompleted({DateTime? now}) {
    return OnboardingPreferences(
      completed: true,
      acceptedTermsVersion: currentTermsVersion,
      completedAtEpochMs: (now ?? DateTime.now()).millisecondsSinceEpoch,
    );
  }

  OnboardingPreferences copyWith({
    bool? completed,
    int? acceptedTermsVersion,
    int? completedAtEpochMs,
    bool clearCompletedAt = false,
  }) {
    return OnboardingPreferences(
      completed: completed ?? this.completed,
      acceptedTermsVersion: acceptedTermsVersion ?? this.acceptedTermsVersion,
      completedAtEpochMs: clearCompletedAt
          ? null
          : (completedAtEpochMs ?? this.completedAtEpochMs),
    );
  }

  /// 逐字段容错解析设置原文；空值、坏 JSON 或非对象回退到 [defaults]。
  static OnboardingPreferences decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return defaults;
    final Object? node;
    try {
      node = jsonDecode(raw);
    } on FormatException {
      return defaults;
    }
    if (node is! Map) return defaults;
    final completed = node[_keyCompleted];
    final termsVersion = node[_keyTermsVersion];
    final completedAt = node[_keyCompletedAt];
    return OnboardingPreferences(
      completed: completed is bool ? completed : defaults.completed,
      acceptedTermsVersion: termsVersion is int && termsVersion >= 0
          ? termsVersion
          : defaults.acceptedTermsVersion,
      completedAtEpochMs: completedAt is int && completedAt > 0
          ? completedAt
          : null,
    );
  }

  String encode() {
    final map = <String, Object>{
      _keyCompleted: completed,
      _keyTermsVersion: acceptedTermsVersion,
      if (completedAtEpochMs != null) _keyCompletedAt: completedAtEpochMs!,
    };
    return jsonEncode(map);
  }

  @override
  bool operator ==(Object other) =>
      other is OnboardingPreferences &&
      other.completed == completed &&
      other.acceptedTermsVersion == acceptedTermsVersion &&
      other.completedAtEpochMs == completedAtEpochMs;

  @override
  int get hashCode =>
      Object.hash(completed, acceptedTermsVersion, completedAtEpochMs);
}
