import '../style_library/style_code.dart';
import 'diary_card_style.dart';

export '../style_library/style_code.dart' show StyleCodeResult, StyleCodeStatus;

/// 卡片样式码：`jotsy-card:v1:<base64url(JSON)>`，格式与解析规则见
/// [StyleCodeFormat]。仅包含列表 / 瀑布流样式。
abstract final class DiaryCardStyleCode {
  static const String scheme = 'jotsy-card';
  static const int version = 1;
  static const int maxLength = StyleCodeFormat.maxLength;

  static final StyleCodeFormat<DiaryCardStyle> format =
      StyleCodeFormat<DiaryCardStyle>(
        scheme: scheme,
        version: version,
        fromJson: DiaryCardStyle.fromJson,
        toJson: (DiaryCardStyle style) => style.toJson(),
      );

  static String encode(DiaryCardStyle style, {String? name}) =>
      format.encode(style, name: name);

  static StyleCodeResult<DiaryCardStyle> decode(String? text) =>
      format.decode(text);
}

/// 时间线样式码：`jotsy-timeline:v1:<base64url(JSON)>`，仅包含时间线外观样式
/// （不含时间线行为设置，也与列表 / 瀑布流样式码完全独立）。
abstract final class DiaryTimelineStyleCode {
  static const String scheme = 'jotsy-timeline';
  static const int version = 1;
  static const int maxLength = StyleCodeFormat.maxLength;

  static final StyleCodeFormat<DiaryTimelineStyle> format =
      StyleCodeFormat<DiaryTimelineStyle>(
        scheme: scheme,
        version: version,
        fromJson: DiaryTimelineStyle.fromJson,
        toJson: (DiaryTimelineStyle style) => style.toJson(),
      );

  static String encode(DiaryTimelineStyle style, {String? name}) =>
      format.encode(style, name: name);

  static StyleCodeResult<DiaryTimelineStyle> decode(String? text) =>
      format.decode(text);
}
