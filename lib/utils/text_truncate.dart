// 纯 Dart 文本安全截断工具（零 Flutter 依赖，可供 core/database、core/services/ai
// 与 ui/ 共用）。
//
// 输入：原文、UTF-16 码元上限（与可选起始下界）。
// 输出：不拆开 UTF-16 代理对（避免 Flutter TextSpan.build 抛 ArgumentError 导致整段
//       回落为单个 U+FFFD）且不拆开常见复合 Emoji（ZWJ 序列、肤色修饰符、变体选择符、
//       国旗区域指示符对、键帽序列、Emoji Tag 序列）与组合附加符号的安全截断终点或子串。
// 副作用：无。

/// 返回不超过 [maxEnd]（且不小于 [minEnd]）的安全 UTF-16 截断终点。
///
/// 仅在 [maxEnd] 附近向前回退一个字素簇（通常 0–2 步），不对长文整篇扫描；
/// 对任意 `maxEnd1 <= maxEnd2` 满足单调不减，可用于二分查找。
int safeCodeUnitEnd(String text, int maxEnd, {int minEnd = 0}) {
  final lower = minEnd < 0 ? 0 : (minEnd > text.length ? text.length : minEnd);
  if (maxEnd <= lower) return lower;
  if (maxEnd >= text.length) return text.length;

  var end = maxEnd;
  // 1. 绝不切在合法 UTF-16 代理对中间（高位代理 0xD800–0xDBFF 后紧跟低位代理
  //    0xDC00–0xDFFF）；同时避免在截断末尾留下孤立高位代理。
  if (end > lower && _isHighSurrogate(text.codeUnitAt(end - 1))) {
    end -= 1;
  }

  // 2. 不拆开常见组合字素与复合 Emoji：只要切点位于粘连序列内部，就退到
  //    前一个码点起点，直到落到完整字素边界或到达 [lower]。
  while (end > lower) {
    final prevStart = _prevCodePointStart(text, end, lower);
    final prevCp = _codePointAt(text, prevStart);
    final nextCp = _codePointAt(text, end);

    // 不拆开 CRLF。
    if (prevCp == 0x0D && nextCp == 0x0A) {
      end = prevStart;
      continue;
    }
    // 紧跟在切点后的是粘连扩展码点（ZWJ、变体选择符、键帽、肤色修饰符、
    // 组合附加符号、Emoji Tag），把前一个基字符一并退回。
    if (_isExtendingOrJoiner(nextCp)) {
      end = prevStart;
      continue;
    }
    // 切点前正好是 ZWJ（如 `👨\u200D|💻`）：不能把 ZWJ 留在末尾，继续回退。
    if (prevCp == _zwj) {
      end = prevStart;
      continue;
    }
    // 国旗等区域指示符两两成对：若切点两侧都是区域指示符，且切点前方连续
    // 区域指示符为奇数个，说明正切在一对国旗中间，退回一个区域指示符。
    if (_isRegionalIndicator(prevCp) &&
        _isRegionalIndicator(nextCp) &&
        _countPrecedingRegionalIndicators(text, end, lower).isOdd) {
      end = prevStart;
      continue;
    }
    break;
  }

  return end;
}

/// 按 UTF-16 码元上限安全截取前缀（不加省略号）。
///
/// 返回值长度始终不超过 [maxCodeUnits]，且不会引入孤立 UTF-16 代理项。
String truncateCodeUnits(String text, int maxCodeUnits) {
  if (maxCodeUnits <= 0) return '';
  if (text.length <= maxCodeUnits) return text;
  return text.substring(0, safeCodeUnitEnd(text, maxCodeUnits));
}

/// 按 UTF-16 码元上限安全截取前缀；超出时追加 [ellipsis]（默认 `…`）。
///
/// [maxCodeUnits] 限制的是省略号之前的前缀码元上限。[trimRight] 为 true 时，
/// 截断后的前缀去掉尾部空白再拼省略号，避免在标点或 Emoji 退回后出现多余空格。
String truncateCodeUnitsWithEllipsis(
  String text,
  int maxCodeUnits, {
  String ellipsis = '…',
  bool trimRight = false,
}) {
  if (maxCodeUnits <= 0) return text.isEmpty ? '' : ellipsis;
  if (text.length <= maxCodeUnits) return text;
  final raw = text.substring(0, safeCodeUnitEnd(text, maxCodeUnits));
  final head = trimRight ? raw.trimRight() : raw;
  return '$head$ellipsis';
}

const int _zwj = 0x200D;

bool _isHighSurrogate(int unit) => unit >= 0xD800 && unit <= 0xDBFF;

bool _isLowSurrogate(int unit) => unit >= 0xDC00 && unit <= 0xDFFF;

bool _isRegionalIndicator(int cp) => cp >= 0x1F1E6 && cp <= 0x1F1FF;

bool _isExtendingOrJoiner(int cp) {
  if (cp == _zwj) return true;
  // 变体选择符（文本/彩色 Emoji 切换，如 `❤️` = U+2764 + U+FE0F）与键帽 `1️⃣`。
  if (cp == 0xFE0E || cp == 0xFE0F || cp == 0x20E3) return true;
  // Emoji 肤色修饰符（Fitzpatrick Type 1-2 ~ 6）。
  if (cp >= 0x1F3FB && cp <= 0x1F3FF) return true;
  // 常见 Unicode 组合附加符号（重音、变音符等）。
  if ((cp >= 0x0300 && cp <= 0x036F) ||
      (cp >= 0x1AB0 && cp <= 0x1AFF) ||
      (cp >= 0x1DC0 && cp <= 0x1DFF) ||
      (cp >= 0x20D0 && cp <= 0x20FF) ||
      (cp >= 0xFE20 && cp <= 0xFE2F)) {
    return true;
  }
  // Emoji Tag 序列（如地区旗帜 🏴󠁧󠁢󠁥󠁮󠁧󠁿）。
  if (cp >= 0xE0020 && cp <= 0xE007F) return true;
  return false;
}

int _prevCodePointStart(String text, int end, int lower) {
  if (end - 2 >= lower &&
      _isLowSurrogate(text.codeUnitAt(end - 1)) &&
      _isHighSurrogate(text.codeUnitAt(end - 2))) {
    return end - 2;
  }
  return end - 1;
}

int _codePointAt(String text, int index) {
  final first = text.codeUnitAt(index);
  if (_isHighSurrogate(first) && index + 1 < text.length) {
    final second = text.codeUnitAt(index + 1);
    if (_isLowSurrogate(second)) {
      return 0x10000 + ((first - 0xD800) << 10) + (second - 0xDC00);
    }
  }
  return first;
}

int _countPrecedingRegionalIndicators(String text, int end, int lower) {
  var count = 0;
  var cursor = end;
  while (cursor > lower) {
    final prevStart = _prevCodePointStart(text, cursor, lower);
    if (!_isRegionalIndicator(_codePointAt(text, prevStart))) break;
    count += 1;
    cursor = prevStart;
  }
  return count;
}
