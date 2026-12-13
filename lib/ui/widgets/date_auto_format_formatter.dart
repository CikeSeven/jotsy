import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 紧凑日期输入中“年 / 月 / 日”三段的排列顺序。
enum DateFieldOrder { ymd, mdy, dmy }

/// 按界面语言确定的紧凑日期输入规格：字段顺序、段长、分隔符与提示文本。
///
/// 典型结果：
/// - `zh` / `ja`：`ymd`、`[4, 2, 2]`、分隔符 `'/'`（`yyyy/mm/dd`）
/// - `en`：`mdy`、`[2, 2, 4]`、分隔符 `'/'`（`mm/dd/yyyy`）
/// - `ru`：`dmy`、`[2, 2, 4]`、分隔符 `'.'`（`дд.мм.гггг`）
@immutable
class DateInputFormatSpec {
  const DateInputFormatSpec({
    required this.order,
    required this.separator,
    required this.hintText,
  });

  /// 简体中文 / 日语与 ISO 习惯一致的 `yyyy/mm/dd` 规格。
  static const DateInputFormatSpec ymdSlash = DateInputFormatSpec(
    order: DateFieldOrder.ymd,
    separator: '/',
    hintText: 'yyyy/mm/dd',
  );

  /// 由 [MaterialLocalizations] 推导当前语言对应的输入规格。
  ///
  /// 通过格式化三个互不相同的分量（2026-10-28）判断顺序与分隔符，不依赖
  /// 不同语言的占位字母拼写（如俄语 `гггг`）。
  factory DateInputFormatSpec.of(MaterialLocalizations localizations) {
    final sample = localizations.formatCompactDate(DateTime(2026, 10, 28));
    final separator = sample.contains('.')
        ? '.'
        : sample.contains('-')
        ? '-'
        : '/';
    final parts = sample.split(RegExp(r'[^0-9]+'));
    final DateFieldOrder order;
    if (parts.length >= 3 && parts[0].length == 4) {
      order = DateFieldOrder.ymd;
    } else if (parts.length >= 3 && parts[0] == '28') {
      order = DateFieldOrder.dmy;
    } else if (parts.length >= 3 && parts[0] == '10') {
      order = DateFieldOrder.mdy;
    } else {
      order = DateFieldOrder.ymd;
    }
    return DateInputFormatSpec(
      order: order,
      separator: separator,
      hintText: localizations.dateHelpText,
    );
  }

  final DateFieldOrder order;
  final String separator;
  final String hintText;

  /// 三段各自的数字位数（总计 8 位）。
  List<int> get segmentLengths => switch (order) {
    DateFieldOrder.ymd => const <int>[4, 2, 2],
    DateFieldOrder.mdy || DateFieldOrder.dmy => const <int>[2, 2, 4],
  };

  /// 按当前规格零填充格式化本地日期（例如 `2026/03/05`）。
  String format(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return switch (order) {
      DateFieldOrder.ymd => '$y$separator$m$separator$d',
      DateFieldOrder.mdy => '$m$separator$d$separator$y',
      DateFieldOrder.dmy => '$d$separator$m$separator$y',
    };
  }

  /// 严格解析用户输入的日期字符串；格式不合法或日历中不存在（如 2 月 30 日）
  /// 时返回 null。允许月/日为 1 位或 2 位，年份须为 4 位；粘贴 ISO `YYYY-MM-DD`
  /// 时在任意语言下也能识别。
  DateTime? parse(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final parts = trimmed.split(RegExp(r'[/\-.\s／、。]+'));
    if (parts.length != 3) return null;
    if (parts.any((part) => !RegExp(r'^\d+$').hasMatch(part))) return null;

    final int year;
    final int month;
    final int day;
    // 第一段就是 4 位年份时（如跨语言粘贴 `2026-03-15`）优先按 YMD 解读。
    if (parts[0].length == 4 && parts[1].length <= 2 && parts[2].length <= 2) {
      year = int.parse(parts[0]);
      month = int.parse(parts[1]);
      day = int.parse(parts[2]);
    } else {
      final (String yStr, String mStr, String dStr) = switch (order) {
        DateFieldOrder.ymd => (parts[0], parts[1], parts[2]),
        DateFieldOrder.mdy => (parts[2], parts[0], parts[1]),
        DateFieldOrder.dmy => (parts[2], parts[1], parts[0]),
      };
      if (yStr.length != 4 || mStr.length > 2 || dStr.length > 2) return null;
      year = int.parse(yStr);
      month = int.parse(mStr);
      day = int.parse(dStr);
    }
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    final date = DateTime(year, month, day);
    // DateTime 会把 2 月 30 日之类自动进位，须核对原年月日。
    if (date.year != year || date.month != month || date.day != day) {
      return null;
    }
    return date;
  }

  @override
  bool operator ==(Object other) =>
      other is DateInputFormatSpec &&
      other.order == order &&
      other.separator == separator &&
      other.hintText == hintText;

  @override
  int get hashCode => Object.hash(order, separator, hintText);
}

/// 日期自动分割输入格式化器。
///
/// 行为规则：
/// - 满位自动补分隔符：按 [spec] 的段长（如 `yyyy/mm/dd` 为 4/2/2），输完第 4 位
///   年份立即自动补 `/` 并把光标移到 `/` 后进入月份输入；输完第 2 位月份同理
///   自动补 `/` 进入日期输入；最多接受 8 位数字。
/// - 兼容手动分隔符：用户在 1 位月/日后主动敲 `/`、`-`、`.` 或空格时自动补零并
///   切到下一段（如 `2026/3` + `/` → `2026/03/`）；紧跟已有分隔符重复敲分隔符
///   会被忽略，不产生双斜杠。
/// - 退格不卡死：在 `2026/` 或 `2026/03/` 末尾按退格删掉分隔符时，连同分隔符前
///   那一位数字一起删掉（`2026/` → `202`），避免立刻被补回导致无法修改前一段；
///   删掉段内最后一位数字时停在分隔符后（`2026/0` → `2026/`），便于直接重输。
/// - 粘贴规整：支持粘贴 `2026-3-5`、`2026.03.15`、`20260315` 等常见写法并自动
///   转换为当前语言规格。
class DateAutoFormatFormatter extends TextInputFormatter {
  const DateAutoFormatFormatter(this.spec);

  final DateInputFormatSpec spec;

  static final RegExp _separatorChars = RegExp(r'[/\-.\s／、。]');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final sep = spec.separator;
    final lengths = spec.segmentLengths;
    final len0 = lengths[0];
    final len1 = lengths[1];
    final maxDigits = len0 + len1 + lengths[2];

    // 1. 识别一次性粘贴含分隔符的日期（如 `2026-3-5` / `2026.03.15`）。
    final pasted = _tryFormatPastedDate(oldValue, newValue);
    if (pasted != null) return pasted;

    // 2. 在 1 位段或已有分隔符末尾手动输入单个分隔符（`/` `-` `.` 空格）。
    final manualSep = _tryHandleManualSeparator(oldValue, newValue);
    if (manualSep != null) return manualSep;

    // 3. 退格恰好删掉了一个分隔符：连同分隔符前那一位数字一并删除，避免立刻
    //    被自动补回导致卡死。
    final deletedSep = _tryDeleteBeforeSeparator(oldValue, newValue);
    if (deletedSep != null) return deletedSep;

    // 4. 常规数字流排版与光标映射。
    final oldDigits = _digitsOnly(oldValue.text);
    final newText = newValue.text;
    final rawCursor = newValue.selection.extentOffset.clamp(0, newText.length);
    var digitsBeforeCursor = _countDigits(newText, rawCursor);

    var digits = _digitsOnly(newText);
    if (digits.length > maxDigits) {
      digits = digits.substring(0, maxDigits);
      if (digitsBeforeCursor > maxDigits) digitsBeforeCursor = maxDigits;
    }

    final isDeleting =
        newText.length < oldValue.text.length &&
        digits.length <= oldDigits.length;
    final cursorAtEnd = digitsBeforeCursor == digits.length;

    // 仅在新增数字且光标在末尾时自动补尾随分隔符；删到段首保留原有的尾随分隔符
    // （如 `2026/0` → `2026/`），便于直接输入新数字。
    final keepTrailingAfterDelete =
        isDeleting &&
        cursorAtEnd &&
        newText.endsWith(sep) &&
        (digits.length == len0 || digits.length == len0 + len1);
    final autoAppendTrailing =
        !isDeleting &&
        cursorAtEnd &&
        (digits.length == len0 || digits.length == len0 + len1);
    final trailingSep = autoAppendTrailing || keepTrailingAfterDelete;

    final formatted = _formatDigits(
      digits,
      lengths: lengths,
      separator: sep,
      trailingSeparator: trailingSep,
    );
    final cursorOffset = _mapCursorOffset(
      formatted,
      digitsBeforeCursor: digitsBeforeCursor,
      separator: sep,
      advancePastSeparator: !isDeleting || keepTrailingAfterDelete,
    );

    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: cursorOffset),
      composing: TextRange.empty,
    );
  }

  TextEditingValue? _tryFormatPastedDate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final replaced = oldValue.selection.isValid
        ? (oldValue.selection.end - oldValue.selection.start).abs()
        : 0;
    final inserted = newValue.text.length - (oldValue.text.length - replaced);
    if (inserted <= 1 || !_separatorChars.hasMatch(newValue.text)) return null;
    final parsed = spec.parse(newValue.text);
    if (parsed != null) {
      final formatted = spec.format(parsed);
      return TextEditingValue(
        text: formatted,
        selection: TextSelection.collapsed(offset: formatted.length),
      );
    }
    return null;
  }

  TextEditingValue? _tryHandleManualSeparator(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.length != oldValue.text.length + 1) return null;
    if (!newValue.selection.isCollapsed) return null;
    final cursor = newValue.selection.baseOffset;
    if (cursor != newValue.text.length) return null;
    final typed = newValue.text[cursor - 1];
    if (!_separatorChars.hasMatch(typed)) return null;

    final sep = spec.separator;
    // 已有尾随分隔符时忽略重复输入（如 `2026/` 后再敲 `/`）。
    if (oldValue.text.endsWith(sep)) {
      return oldValue;
    }
    final lengths = spec.segmentLengths;
    final len0 = lengths[0];
    final len1 = lengths[1];
    final oldDigits = _digitsOnly(oldValue.text);

    // 第 1 段为 2 位（MDY / DMY）且已输入 1 位 → 自动左补 0 并进入第 2 段。
    if (len0 == 2 && oldDigits.length == 1) {
      final text = '0$oldDigits$sep';
      return TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
    // 第 2 段为 2 位且已输入 1 位（如 `2026/3` + `/` → `2026/03/`）。
    if (len1 == 2 && oldDigits.length == len0 + 1) {
      final seg0 = oldDigits.substring(0, len0);
      final seg1 = oldDigits.substring(len0);
      final text = '$seg0${sep}0$seg1$sep';
      return TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
    // 其余情况（例如年份只输了 2 位就敲 `/`）忽略本次分隔符，保持原文本。
    return oldValue;
  }

  TextEditingValue? _tryDeleteBeforeSeparator(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.length != oldValue.text.length - 1) return null;
    if (!oldValue.selection.isCollapsed || !newValue.selection.isCollapsed) {
      return null;
    }
    final pos = newValue.selection.baseOffset;
    if (pos <= 0 || pos >= oldValue.text.length) return null;
    if (oldValue.text[pos] != spec.separator) return null;
    final withoutPos =
        oldValue.text.substring(0, pos) + oldValue.text.substring(pos + 1);
    if (withoutPos != newValue.text) return null;

    // 删除分隔符的同时删掉紧邻其前的那一位数字。
    final reducedText =
        newValue.text.substring(0, pos - 1) + newValue.text.substring(pos);
    final digitsBeforeCursor = _countDigits(reducedText, pos - 1);
    final digits = _digitsOnly(reducedText);
    final formatted = _formatDigits(
      digits,
      lengths: spec.segmentLengths,
      separator: spec.separator,
      trailingSeparator: false,
    );
    final cursorOffset = _mapCursorOffset(
      formatted,
      digitsBeforeCursor: digitsBeforeCursor,
      separator: spec.separator,
      advancePastSeparator: false,
    );
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: cursorOffset),
      composing: TextRange.empty,
    );
  }

  static String _formatDigits(
    String digits, {
    required List<int> lengths,
    required String separator,
    required bool trailingSeparator,
  }) {
    if (digits.isEmpty) return '';
    final len0 = lengths[0];
    final len1 = lengths[1];
    final buf = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i == len0 || i == len0 + len1) {
        buf.write(separator);
      }
      buf.write(digits[i]);
    }
    if (trailingSeparator &&
        (digits.length == len0 || digits.length == len0 + len1)) {
      buf.write(separator);
    }
    return buf.toString();
  }

  static int _mapCursorOffset(
    String formatted, {
    required int digitsBeforeCursor,
    required String separator,
    required bool advancePastSeparator,
  }) {
    if (digitsBeforeCursor <= 0) return 0;
    var seenDigits = 0;
    for (var i = 0; i < formatted.length; i++) {
      if (_isDigit(formatted.codeUnitAt(i))) {
        seenDigits += 1;
        if (seenDigits == digitsBeforeCursor) {
          var next = i + 1;
          if (advancePastSeparator &&
              next < formatted.length &&
              formatted[next] == separator) {
            next += 1;
          }
          return next;
        }
      }
    }
    return formatted.length;
  }

  static String _digitsOnly(String text) {
    final buf = StringBuffer();
    for (var i = 0; i < text.length; i++) {
      final code = text.codeUnitAt(i);
      if (_isDigit(code)) buf.writeCharCode(code);
    }
    return buf.toString();
  }

  static int _countDigits(String text, int endOffset) {
    var count = 0;
    final limit = endOffset.clamp(0, text.length);
    for (var i = 0; i < limit; i++) {
      if (_isDigit(text.codeUnitAt(i))) count += 1;
    }
    return count;
  }

  static bool _isDigit(int codeUnit) => codeUnit >= 0x30 && codeUnit <= 0x39;
}
