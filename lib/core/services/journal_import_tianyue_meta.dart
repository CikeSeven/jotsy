import 'dart:math' as math;

import 'package:sqlite3/sqlite3.dart';

import 'journal_import_support.dart';

/// 天悦日记的心情、天气、位置、时间与其他元数据换算（依据应用 1.9.0 反编译，
/// 数据库结构版本 45，兼容 ≤ 42 的历史表结构）。
///
/// 纯函数，无 IO。

/// 8 种内置心情的名称（`feels.feel_type` 为 0~7，内置行在库里的 `title` 为空，
/// 对应 `assets/rivs/feel_*.riv`）。
const List<String> tianyueFeelNames = <String>[
  '平常', // 0: feel_pingchang
  '微笑', // 1: feel_weixiao
  '开心', // 2: feel_kaixin
  '开怀', // 3: feel_kaihuai
  '悲伤', // 4: feel_beishang
  '委屈', // 5: feel_weiqu
  '大哭', // 6: feel_daku
  '愤怒', // 7: feel_fennv
];

/// 内置心情到本应用 1（最差）~ 5（最好）心情等级的映射。
const List<int> tianyueFeelLevels = <int>[
  3, // 0: 平常
  4, // 1: 微笑
  5, // 2: 开心
  5, // 3: 开怀
  2, // 4: 悲伤
  2, // 5: 委屈
  1, // 6: 大哭
  1, // 7: 愤怒
];

/// 内置心情 `asset_path` 文件主干（小写）到 `feel_type` 的映射，用于兼容
/// 历史版本或缺失 `feel_type` 但保留内置 Rive 资源路径的记录。
const Map<String, int> _tianyueFeelAssetTypes = <String, int>{
  'feel_pingchang': 0,
  'feel_weixiao': 1,
  'feel_kaixin': 2,
  'feel_kaihuai': 3,
  'feel_beishang': 4,
  'feel_weiqu': 5,
  'feel_daku': 6,
  'feel_fennv': 7,
};

/// 8 种内置天气的名称（`weathers.weather_type` 为 0~7，对应
/// `assets/rivs/weather_*.riv`）。
const List<String> tianyueWeatherNames = <String>[
  '晴', // 0: weather_sun
  '阴', // 1: weather_yin
  '风', // 2: weather_feng
  '雾', // 3: weather_wu
  '雨', // 4: weather_yu
  '雪', // 5: weather_snow
  '雷', // 6: weather_lei
  '冰雹', // 7: weather_bing
];

/// `feels` 表的一条记录。
///
/// 天悦 1.9.0 中内置心情以 `feel_type`（0~7）表示；用户自定义图片心情通过
/// `FeelListCubit.created` 仅写入 `asset_path` 与 `asset_type == 1`，`feel_type`
/// 与 `title` 均为空；历史数据或编辑图标后的行也可能同时带有 `asset_path`。
class TianyueFeel {
  const TianyueFeel({
    this.feelType,
    this.title,
    this.assetPath,
    this.assetType,
  });

  final int? feelType;
  final String? title;
  final String? assetPath;
  final int? assetType;

  /// 解析后的内置心情编号（0~7）：优先 `feel_type`，缺失时再尝试匹配内置
  /// `asset_path` 资源名，最后在 `feel_type == null` 时匹配内置中文名。
  int? get resolvedFeelType {
    if (feelType != null &&
        feelType! >= 0 &&
        feelType! < tianyueFeelLevels.length) {
      return feelType;
    }
    final asset = assetPath;
    if (asset != null) {
      final fromAsset = _tianyueFeelAssetTypes[_tianyueAssetStem(asset)];
      if (fromAsset != null) return fromAsset;
    }
    if (feelType == null && title != null) {
      final index = tianyueFeelNames.indexOf(title!);
      if (index >= 0) return index;
    }
    return null;
  }

  int? get moodLevel {
    final type = resolvedFeelType;
    return type == null ? null : tianyueFeelLevels[type];
  }

  String? get displayName {
    if (title != null) return title;
    final type = resolvedFeelType;
    return type == null ? null : tianyueFeelNames[type];
  }
}

/// `weathers` 表的一条记录。
class TianyueWeather {
  const TianyueWeather({
    this.weatherType,
    this.title,
    this.weatherText,
    this.temperature,
    this.windDirection,
    this.windPower,
    this.humidity,
  });

  final int? weatherType;
  final String? title;
  final String? weatherText;
  final String? temperature;
  final String? windDirection;
  final String? windPower;
  final String? humidity;

  /// 换算为 `<天气> <温度>℃`；优先使用高德实况 `weather_text`，其次自定义
  /// `title`，最后回落内置 `weather_type` 名称。
  String? format() {
    final fallback =
        weatherType != null &&
            weatherType! >= 0 &&
            weatherType! < tianyueWeatherNames.length
        ? tianyueWeatherNames[weatherType!]
        : null;
    final description = weatherText ?? title ?? fallback;
    final celsius = _parseTemperature(temperature);
    return journalWeatherText(description, celsius);
  }
}

/// `locations` 表的一条记录。
///
/// 天悦日记在早期版本直接把高德定位返回的 GCJ-02 坐标写进表里（`coord == 0`
/// 或为空），后来改为先转 WGS-84 再写并标记 `coord == 1`；地图页绘制时会对
/// `coord == 0` 的行做 `gcj02towgs84`，这里沿用同一口径保证导入后坐标准确。
/// 当逆地理编码未产出地名（`title` 与省市区均为空）但存在合法经纬度时，
/// [displayName] 回退为格式化后的 WGS-84 坐标文本，避免本应用预览页和卡片因
/// 缺少展示名称而把定位整项隐藏。
class TianyueLocation {
  const TianyueLocation({
    this.title,
    this.province,
    this.city,
    this.district,
    this.latitude,
    this.longitude,
    this.coord,
  });

  final String? title;
  final String? province;
  final String? city;
  final String? district;
  final double? latitude;
  final double? longitude;
  final int? coord;

  String? get displayName {
    if (title != null) return title;
    final parts = <String>[
      if (province != null) province!,
      if (city != null && city != province) city!,
      if (district != null) district!,
    ];
    if (parts.isNotEmpty) return parts.join(' ');
    final coordinate = wgs84Coordinate;
    if (coordinate == null) return null;
    return '${coordinate.latitude.toStringAsFixed(4)}, '
        '${coordinate.longitude.toStringAsFixed(4)}';
  }

  ({double latitude, double longitude})? get wgs84Coordinate {
    final lat = latitude;
    final lon = longitude;
    if (!isJournalCoordinate(lat, lon)) return null;
    if (coord == null || coord == 0) {
      return gcj02ToWgs84(lat!, lon!);
    }
    return (latitude: lat!, longitude: lon!);
  }
}

/// 解析天悦数据库里的 Drift 时间列：默认存 Unix 秒（本地时间），同时兼容
/// 历史或手工导出里的毫秒、微秒整数以及 ISO-8601 字符串。
DateTime? tianyueTime(Object? raw) {
  if (raw == null) return null;
  if (raw is String) {
    final parsed = parseJournalDateTime(raw);
    if (parsed != null) return parsed;
  }
  final number = journalNumber(raw);
  if (number == null || number == 0) return null;
  final abs = number.abs();
  // Drift 默认 Unix 秒（约 1e9，支持 1970 年以前的负时间戳）；按绝对值区分
  // 微秒（≥ 1e14）、毫秒（≥ 1e11）与秒，保留原符号换算日期。
  if (abs >= 1e14) return journalEpochTime(number, microseconds: true);
  if (abs >= 1e11) return journalEpochTime(number);
  return journalEpochTime(number * 1000);
}

/// 解析天悦导出文件名里的本地时间戳：`yyyyMMddHHmmss` 或 `yyyyMMdd`
/// （与天悦 `ImportCubit.parseDateTime` 一致，忽略后续冲突序号如 `_1` / `(1)`）。
DateTime? parseTianyueFileNameDate(String stem) {
  final text = stem.trim();
  final full = RegExp(
    r'^(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})(?:$|[_\-\s.(])',
  ).firstMatch(text);
  if (full != null) {
    final year = int.parse(full.group(1)!);
    final month = int.parse(full.group(2)!);
    final day = int.parse(full.group(3)!);
    final hour = int.parse(full.group(4)!);
    final minute = int.parse(full.group(5)!);
    final second = int.parse(full.group(6)!);
    if (isJournalCalendarDate(year, month, day) &&
        hour <= 23 &&
        minute <= 59 &&
        second <= 59) {
      return DateTime(year, month, day, hour, minute, second);
    }
    return null;
  }
  final dayOnly = RegExp(
    r'^(\d{4})(\d{2})(\d{2})(?:$|[_\-\s.(])',
  ).firstMatch(text);
  if (dayOnly != null) {
    final year = int.parse(dayOnly.group(1)!);
    final month = int.parse(dayOnly.group(2)!);
    final day = int.parse(dayOnly.group(3)!);
    if (isJournalCalendarDate(year, month, day)) {
      return DateTime(year, month, day);
    }
  }
  return null;
}

/// 保留本应用没有直接对应字段的原始信息（心情原名/自定义图标路径、风向湿度、
/// 评分、收藏、上锁标记、浏览量），随日记的 import metadata 与备份保存。
Map<String, Object?> tianyueDetails(
  Row row, {
  TianyueFeel? feel,
  TianyueWeather? weather,
}) {
  final score = journalNumber(row['score']);
  final viewCount = journalNumber(row['view_count'])?.toInt();
  final feelType = feel?.feelType ?? feel?.resolvedFeelType;
  final feelAsset =
      feel != null &&
          feel.assetPath != null &&
          (feel.assetType == 1 || feel.resolvedFeelType == null)
      ? feel.assetPath
      : null;
  return <String, Object?>{
    if (feel != null) ...<String, Object?>{
      'mood': ?feel.displayName,
      'feelType': ?feelType,
      'feelAsset': ?feelAsset,
    },
    if (weather != null) ...<String, Object?>{
      'windDirection': ?weather.windDirection,
      'windPower': ?weather.windPower,
      'humidity': ?weather.humidity,
    },
    if (score != null && score > 0) 'score': score,
    if (journalNumber(row['favorite']) == 1) 'favorite': true,
    if (journalNumber(row['secret']) == 1) 'locked': true,
    if (viewCount != null && viewCount > 0) 'viewCount': viewCount,
  };
}

/// GCJ-02（火星坐标）→ WGS-84，中国境内经纬度做标准克拉索夫斯基椭球反算，
/// 境外坐标原样返回（与天悦使用的 `coord_convert` 包一致）。
({double latitude, double longitude}) gcj02ToWgs84(
  double latitude,
  double longitude,
) {
  if (_outOfChina(latitude, longitude)) {
    return (latitude: latitude, longitude: longitude);
  }
  final delta = _gcjDelta(latitude, longitude);
  return (latitude: latitude - delta.dLat, longitude: longitude - delta.dLon);
}

bool _outOfChina(double lat, double lon) =>
    lon < 72.004 || lon > 137.8347 || lat < 0.8293 || lat > 55.8271;

({double dLat, double dLon}) _gcjDelta(double lat, double lon) {
  const a = 6378245.0;
  const ee = 0.00669342162296594323;
  final x = lon - 105.0;
  final y = lat - 35.0;

  var dLat =
      -100.0 +
      2.0 * x +
      3.0 * y +
      0.2 * y * y +
      0.1 * x * y +
      0.2 * math.sqrt(x.abs()) +
      (20.0 * math.sin(6.0 * x * math.pi) +
              20.0 * math.sin(2.0 * x * math.pi)) *
          2.0 /
          3.0 +
      (20.0 * math.sin(y * math.pi) + 40.0 * math.sin(y / 3.0 * math.pi)) *
          2.0 /
          3.0 +
      (160.0 * math.sin(y / 12.0 * math.pi) +
              320.0 * math.sin(y * math.pi / 30.0)) *
          2.0 /
          3.0;

  var dLon =
      300.0 +
      x +
      2.0 * y +
      0.1 * x * x +
      0.1 * x * y +
      0.1 * math.sqrt(x.abs()) +
      (20.0 * math.sin(6.0 * x * math.pi) +
              20.0 * math.sin(2.0 * x * math.pi)) *
          2.0 /
          3.0 +
      (20.0 * math.sin(x * math.pi) + 40.0 * math.sin(x / 3.0 * math.pi)) *
          2.0 /
          3.0 +
      (150.0 * math.sin(x / 12.0 * math.pi) +
              300.0 * math.sin(x / 30.0 * math.pi)) *
          2.0 /
          3.0;

  final radLat = lat / 180.0 * math.pi;
  var magic = math.sin(radLat);
  magic = 1 - ee * magic * magic;
  final sqrtMagic = math.sqrt(magic);
  dLat = (dLat * 180.0) / ((a * (1 - ee)) / (magic * sqrtMagic) * math.pi);
  dLon = (dLon * 180.0) / (a / sqrtMagic * math.cos(radLat) * math.pi);
  return (dLat: dLat, dLon: dLon);
}

num? _parseTemperature(String? raw) {
  if (raw == null) return null;
  final match = RegExp(r'-?\d+(?:\.\d+)?').firstMatch(raw);
  return match == null ? null : num.tryParse(match.group(0)!);
}

String _tianyueAssetStem(String raw) {
  final normalized = raw.trim().replaceAll('\\', '/');
  final slash = normalized.lastIndexOf('/');
  final base = slash < 0 ? normalized : normalized.substring(slash + 1);
  final dot = base.lastIndexOf('.');
  return (dot > 0 ? base.substring(0, dot) : base).toLowerCase();
}
