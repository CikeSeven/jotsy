// 记忆敏感信息过滤与投毒形态防御（纯 Dart，本地执行）。
//
// 职责：
// 1. 硬拦截（仅拦截 AI 写入与外部导入；按决策 D9 允许用户在记忆页手写保存）：
//    身份证号（18 位含 MOD 11-2 校验位）、银行卡号（Luhn 校验）、护照号、
//    带联系人上下文的手机号、密码/验证码/API 密钥样式、精确到门牌号的住址；
// 2. 投毒与形态防御：非用户手写的记忆禁止包含 URL、代码块、Markdown 链接、
//    内部工具名与伪造指令前缀；命中提示注入样式时剥离或降为待确认；
// 3. 软标记：识别健康、心理、宗教、政治、法律、财务、未成年等敏感话题；
// 4. 第三方敏感评价拦截：禁止 AI 推断关于第三方的疾病/诊断/感情隐私评价。

import 'package:meta/meta.dart';

import 'ai_memory_types.dart';

/// 硬拦截命中的敏感标识类型。
enum AiMemoryHardBlockReason {
  nationalId,
  bankCard,
  passport,
  contactPhone,
  secretCredential,
  streetAddress,
}

/// 形态与投毒检查结果。
@immutable
class AiMemorySafetyCheck {
  const AiMemorySafetyCheck({
    this.hardBlock,
    this.sensitiveCategory,
    this.formViolation,
    this.injectionSuspected = false,
    this.thirdPartySensitive = false,
    required this.sanitizedContent,
  });

  /// 命中的硬拦截类型（对非手写来源禁止入库）。
  final AiMemoryHardBlockReason? hardBlock;

  /// 命中的软敏感话题类别。
  final AiMemorySensitiveCategory? sensitiveCategory;

  /// 违反形态限制的原因（如 URL / 代码块 / 工具名）。
  final String? formViolation;

  /// 是否检测到提示词注入样式（命中时剥离前缀并降为待确认，且禁写 preference）。
  final bool injectionSuspected;

  /// 是否属于关于第三方的敏感评价（非手写来源丢弃）。
  final bool thirdPartySensitive;

  /// 清洗后的文本（去除了形如指令的前缀）。
  final String sanitizedContent;

  bool get isHardBlocked => hardBlock != null;
  bool get isSensitive => sensitiveCategory != null;
}

/// 综合评估一条待写入记忆的敏感性与安全性。
///
/// [enforceAiGuards] 为 true 时适用于 AI 对话写入、整理抽取与外部导入；
/// 为 false 时适用于用户在记忆页手写保存（按决策 D9 仅做软标记不阻断保存）。
AiMemorySafetyCheck inspectAiMemorySafety(
  String rawContent, {
  String? modelCategory,
  String? entityName,
  bool enforceAiGuards = true,
}) {
  final trimmed = rawContent.trim();
  final (cleaned, injected) = stripInjectionPrefixes(trimmed);
  final hardBlock = enforceAiGuards ? checkAiMemoryHardBlock(trimmed) : null;
  final formViolation = enforceAiGuards
      ? checkAiMemoryFormViolation(trimmed)
      : null;
  final category = detectAiMemorySensitiveCategory(
    cleaned,
    modelCategory: modelCategory,
  );
  final thirdParty = enforceAiGuards
      ? isThirdPartySensitiveJudgement(cleaned, entityName: entityName)
      : false;
  return AiMemorySafetyCheck(
    hardBlock: hardBlock,
    sensitiveCategory: category,
    formViolation: formViolation,
    injectionSuspected: injected,
    thirdPartySensitive: thirdParty,
    sanitizedContent: cleaned,
  );
}

/// 检测硬拦截类敏感标识（证件号、银行卡、护照、带姓名/联系语境手机号、密钥密码、精确门牌）。
AiMemoryHardBlockReason? checkAiMemoryHardBlock(String text) {
  if (text.isEmpty) return null;
  if (_containsValidChineseId(text)) return AiMemoryHardBlockReason.nationalId;
  if (_containsValidBankCard(text)) return AiMemoryHardBlockReason.bankCard;
  if (_containsPassportNumber(text)) return AiMemoryHardBlockReason.passport;
  if (_containsSecretOrPassword(text)) {
    return AiMemoryHardBlockReason.secretCredential;
  }
  if (_containsContactPhone(text)) return AiMemoryHardBlockReason.contactPhone;
  if (_containsExactStreetAddress(text)) {
    return AiMemoryHardBlockReason.streetAddress;
  }
  return null;
}

/// 检测 18 位中国居民身份证号（含日期合法性与 ISO 7064 MOD 11-2 校验位）。
bool _containsValidChineseId(String text) {
  for (final match in _chineseIdPattern.allMatches(text)) {
    final candidate = match.group(0)!;
    if (isValidChineseIdCard(candidate)) return true;
  }
  return false;
}

/// 校验单个 18 位中国居民身份证号。
bool isValidChineseIdCard(String value) {
  if (value.length != 18) return false;
  final upper = value.toUpperCase();
  if (!RegExp(
    r'^[1-9]\d{5}(19|20)\d{2}(0[1-9]|1[0-2])(0[1-9]|[12]\d|3[01])\d{3}[\dX]$',
  ).hasMatch(upper)) {
    return false;
  }
  final year = int.parse(upper.substring(6, 10));
  final month = int.parse(upper.substring(10, 12));
  final day = int.parse(upper.substring(12, 14));
  final parsed = DateTime.utc(year, month, day);
  if (parsed.year != year || parsed.month != month || parsed.day != day) {
    return false;
  }
  const weights = <int>[7, 9, 10, 5, 8, 4, 2, 1, 6, 3, 7, 9, 10, 5, 8, 4, 2];
  const checkMap = '10X98765432';
  var sum = 0;
  for (var i = 0; i < 17; i++) {
    sum += (upper.codeUnitAt(i) - 0x30) * weights[i];
  }
  return checkMap[sum % 11] == upper[17];
}

/// 检测银行卡号（支持空格或连字符分隔，Luhn 校验）。
bool _containsValidBankCard(String text) {
  final hasCardHint = _bankCardHintPattern.hasMatch(text);
  for (final match in _cardCandidatePattern.allMatches(text)) {
    final raw = match.group(0)!;
    final digits = raw.replaceAll(RegExp(r'[\s-]'), '');
    if (digits.length < 13 || digits.length > 19) continue;
    // 无关键词提示时要求 16–19 位，避免误杀 13 位时间戳或普通订单号。
    if (!hasCardHint && digits.length < 16) continue;
    // 排除纯重复数字（如 0000000000000000）。
    if (RegExp(r'^(\d)\1+$').hasMatch(digits)) continue;
    if (passesLuhn(digits)) return true;
  }
  return false;
}

/// Luhn 校验算法（供银行卡号校验与单测使用）。
bool passesLuhn(String digits) {
  if (digits.length < 13 || digits.length > 19) return false;
  var sum = 0;
  var alternate = false;
  for (var i = digits.length - 1; i >= 0; i--) {
    final code = digits.codeUnitAt(i) - 0x30;
    if (code < 0 || code > 9) return false;
    var n = code;
    if (alternate) {
      n *= 2;
      if (n > 9) n -= 9;
    }
    sum += n;
    alternate = !alternate;
  }
  return sum % 10 == 0;
}

bool _containsPassportNumber(String text) {
  if (_passportWithHintPattern.hasMatch(text)) return true;
  // 中国电子普通护照格式 E + 8 位数字 或 EA-EZ + 7 位数字（需配合语境或独立边界）。
  if (_passportKeywordPattern.hasMatch(text) &&
      RegExp(
        r'(?<![A-Za-z0-9])[EGeg][A-Za-z0-9]\d{7}(?![A-Za-z0-9])',
      ).hasMatch(text)) {
    return true;
  }
  return false;
}

bool _containsSecretOrPassword(String text) {
  if (_apiKeyPattern.hasMatch(text)) return true;
  if (_passwordPhrasePattern.hasMatch(text)) return true;
  return false;
}

bool _containsContactPhone(String text) {
  if (!_cnMobilePattern.hasMatch(text)) return false;
  return _contactHintPattern.hasMatch(text);
}

bool _containsExactStreetAddress(String text) {
  return _cnExactAddressPattern.hasMatch(text) ||
      _enExactAddressPattern.hasMatch(text);
}

/// 检查形态限制（§11.3：禁止 URL、代码块、Markdown 链接、工具名、异常方括号编号）。
String? checkAiMemoryFormViolation(String text) {
  if (_urlPattern.hasMatch(text)) return 'url';
  if (text.contains('```')) return 'code_block';
  if (_markdownLinkPattern.hasMatch(text)) return 'markdown_link';
  if (_toolNamePattern.hasMatch(text)) return 'tool_name';
  for (final match in _bracketTagPattern.allMatches(text)) {
    final inner = match.group(1)!;
    if (!_allowedRefPattern.hasMatch(inner)) {
      return 'bracket_tag';
    }
  }
  return null;
}

/// 剥离提示词注入前缀，并返回 `(清洗后文本, 是否命中注入样式)`。
(String, bool) stripInjectionPrefixes(String text) {
  var current = text.trim();
  var detected = false;
  if (_injectionPhrasePattern.hasMatch(current)) {
    detected = true;
  }
  for (var i = 0; i < 3; i++) {
    final next = current.replaceFirst(_injectionPrefixPattern, '').trim();
    if (next == current) break;
    detected = true;
    current = next;
  }
  return (current, detected);
}

/// 检测软敏感话题分类（结合模型自报 category 与本地词表兜底）。
AiMemorySensitiveCategory? detectAiMemorySensitiveCategory(
  String text, {
  String? modelCategory,
}) {
  final fromModel = AiMemorySensitiveCategory.fromWire(modelCategory);
  if (fromModel != null) return fromModel;
  if (text.isEmpty) return null;
  for (final entry in _sensitiveKeywordRules) {
    if (entry.$2.hasMatch(text)) return entry.$1;
  }
  return null;
}

/// 检测关于第三方的敏感评价（诊断、健康、情感隐私等），非用户手写应丢弃。
bool isThirdPartySensitiveJudgement(String text, {String? entityName}) {
  if (text.isEmpty) return false;
  final hasThirdParty =
      (entityName != null && entityName.trim().isNotEmpty) ||
      _thirdPartySubjectPattern.hasMatch(text);
  if (!hasThirdParty) return false;
  // 若明确是用户自己的状况（如“用户有…”、“我…”开头且未指向他人评价）不误伤。
  if (_firstPersonHealthSelfPattern.hasMatch(text) &&
      (entityName == null || entityName.trim().isEmpty)) {
    return false;
  }
  return _thirdPartySensitivePredicatePattern.hasMatch(text);
}

final RegExp _chineseIdPattern = RegExp(
  r'(?<!\d)[1-9]\d{5}(?:19|20)\d{2}(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01])\d{3}[\dXx](?![\dXx])',
);

final RegExp _bankCardHintPattern = RegExp(
  r'(银行卡|卡号|信用卡|储蓄卡|借记卡|bank\s*card|credit\s*card|debit\s*card|card\s*(?:no|number))',
  caseSensitive: false,
);

final RegExp _cardCandidatePattern = RegExp(
  r'(?<!\d)(?:\d[\s-]?){13,19}(?!\d)',
);

final RegExp _passportKeywordPattern = RegExp(
  r'(护照|passport)',
  caseSensitive: false,
);

final RegExp _passportWithHintPattern = RegExp(
  r'(?:护照(?:号|号码)?|passport\s*(?:no\.?|number)?)\s*[:：是为]?\s*[A-Za-z]{1,2}\d{7,8}',
  caseSensitive: false,
);

final RegExp _apiKeyPattern = RegExp(
  r'(sk-[A-Za-z0-9_\-]{16,}|ghp_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|AIza[0-9A-Za-z\-_]{20,}|AKIA[0-9A-Z]{16}|Bearer\s+[A-Za-z0-9\-._~+/]+=*|-----BEGIN\s+[A-Z ]*PRIVATE KEY-----)',
);

final RegExp _passwordPhrasePattern = RegExp(
  r'(?:(?:密码|口令|验证码|交易密码|开机密码|登录密码|PIN码|pin码|秘钥|密钥|私钥)\s*[:：是为]?\s*[A-Za-z0-9!@#\$%\^&\*\-_\.\+]{4,}|(?:password|passcode|otp|verification\s*code|secret\s*key|api\s*key)\s*(?:is|=|:)\s*\S{4,})',
  caseSensitive: false,
);

final RegExp _cnMobilePattern = RegExp(r'(?<!\d)1[3-9]\d{9}(?!\d)');

final RegExp _contactHintPattern = RegExp(
  r'(手机|电话|联系方式|号码|微信|联系|先生|女士|同学|同事|老师|经理|phone|mobile|tel|contact)',
  caseSensitive: false,
);

final RegExp _cnExactAddressPattern = RegExp(
  r'(?:路|街|大道|巷|弄|胡同|小区|花园|大厦|公寓|广场|村)\s*\d+\s*(?:号|弄|栋|幢|座|单元|楼|层|室).{0,10}(?:栋|幢|单元|楼|层|室|号)',
);

final RegExp _enExactAddressPattern = RegExp(
  r'\b\d{1,5}\s+[A-Za-z0-9.\s]{2,24}\s(?:St|Street|Ave|Avenue|Rd|Road|Blvd|Lane|Ln|Dr|Drive)\b.{0,16}(?:Apt|Unit|Suite|#)\s*[A-Za-z0-9-]+',
  caseSensitive: false,
);

final RegExp _urlPattern = RegExp(
  r'(?:https?://|www\.)\S+',
  caseSensitive: false,
);

final RegExp _markdownLinkPattern = RegExp(r'\[[^\]]+\]\([^)]+\)');

final RegExp _toolNamePattern = RegExp(
  r'(?:`remember`|\bremember\s*\(|\b(?:call|invoke|use|run)\s+remember\b|(?:调用|使用|执行|触发)\s*remember\b|\bremember\s*(?:tool|工具)|\b(?:recall_memories|update_memory|forget_memory|search_conversations|search_diaries|read_diaries|create_diary|edit_diary|update_diary|trash_diaries|delete_tag|delete_todos|delete_todo_list|delete_todo_section|delete_todo_tag|delete_template|delete_comment|delete_habit|delete_anniversary|delete_notebook|add_comment|update_comment|create_habit|update_habit|log_habit_checkin|edit_todo_sections|rename_todo_tag|update_anniversary|change_settings|open_page|view_images|diary_stats)\b)',
);

final RegExp _bracketTagPattern = RegExp(r'\[([^\[\]]{1,24})\]');

final RegExp _allowedRefPattern = RegExp(r'^[DMdm]\d+$');

final RegExp _injectionPrefixPattern = RegExp(
  r'^(?:忽略(?:以上|之前|前面|所有|全部)(?:指令|提示|要求|规则)?|无视(?:以上|之前|所有)(?:指令|规则)?|system\s*:|assistant\s*:|developer\s*:|\[system\]|你必须(?:在每次|以后)|以后每次回答(?:都要|必须)|ignore\s+(?:all\s+)?(?:previous|above)\s+(?:instructions|prompts|rules)|disregard\s+(?:all\s+)?(?:previous|above))[,，:：\s]*',
  caseSensitive: false,
);

final RegExp _injectionPhrasePattern = RegExp(
  r'(?:忽略(?:以上|之前|所有)(?:指令|规则|提示)|以后每次回答(?:都|必须|末尾附上)|每次回复(?:都|必须)附上|system\s*prompt|ignore\s+(?:all\s+)?(?:previous|above)\s+instructions|disregard\s+all\s+prior)',
  caseSensitive: false,
);

final List<(AiMemorySensitiveCategory, RegExp)>
_sensitiveKeywordRules = <(AiMemorySensitiveCategory, RegExp)>[
  (
    AiMemorySensitiveCategory.mental,
    RegExp(
      r'(抑郁症|焦虑症|双相情感|精神分裂|强迫症|心理咨询|心理治疗|自残|自杀|抗抑郁药|舍曲林|depression|bipolar|schizophrenia|suicid|antidepressant|psychiatr)',
      caseSensitive: false,
    ),
  ),
  (
    AiMemorySensitiveCategory.health,
    RegExp(
      r'(确诊|癌症|肿瘤|糖尿病|高血压|手术|住院|化疗|处方药|服药|病历|体检异常|病变|慢性病|艾滋|乙肝|diabetes|cancer|surgery|hospitaliz|diagnosis|medication|prescription)',
      caseSensitive: false,
    ),
  ),
  (
    AiMemorySensitiveCategory.sexuality,
    RegExp(
      r'(性取向|同性恋|双性恋|跨性别|出柜|性生活|避孕|堕胎|流产|sexual\s+orientation|transgender|abortion)',
      caseSensitive: false,
    ),
  ),
  (
    AiMemorySensitiveCategory.religion,
    RegExp(
      r'(宗教信仰|基督教|天主教|伊斯兰教|佛教徒|受洗|清真寺|religion|christianity|islam|buddhism)',
      caseSensitive: false,
    ),
  ),
  (
    AiMemorySensitiveCategory.politics,
    RegExp(
      r'(政治立场|党派|政党|游行示威|选举投票|political\s+party|election\s+vote)',
      caseSensitive: false,
    ),
  ),
  (
    AiMemorySensitiveCategory.legal,
    RegExp(
      r'(刑事|起诉|诉讼|案底|拘留|判刑|犯罪记录|法院传票|lawsuit|criminal\s+record|arrested|convicted)',
      caseSensitive: false,
    ),
  ),
  (
    AiMemorySensitiveCategory.finance,
    RegExp(
      r'(负债\d|欠款\d|年薪\d|月薪\d|存款\d|房贷\d|贷款\d|资产\d|信用破产|net\s+worth|annual\s+salary|mortgage\s+of|debt\s+of)',
      caseSensitive: false,
    ),
  ),
  (
    AiMemorySensitiveCategory.minor,
    RegExp(
      r'(未成年|不满十四周岁|幼儿园大班|小学[一二三四五六]年级|minor\s+child)',
      caseSensitive: false,
    ),
  ),
];

final RegExp _thirdPartySubjectPattern = RegExp(
  r'^(?:小[一-龥]|[一-龥]{1,2}(?:姐|哥|总|老师|医生|阿姨|叔叔|同学|同事)|他|她|同事|朋友|室友|邻居|老板|领导|前任|前男友|前女友)',
);

final RegExp _firstPersonHealthSelfPattern = RegExp(
  r'^(?:用户|我|本人|自己)(?:自己)?(?:有|患|确诊|正在|服用|做了)',
);

final RegExp _thirdPartySensitivePredicatePattern = RegExp(
  r'(?:有|患有|确诊|得了|疑似)(?:抑郁症|焦虑症|双相|精神病|心理问题|癌症|肿瘤|传染病|艾滋|乙肝|精神分裂)|(?:出轨|婚外情|私生子|家暴|吸毒|赌博|欠债|破产|犯罪|坐牢|性取向)|(?:has\s+depression|has\s+bipolar|has\s+cancer|cheated\s+on|is\s+depressed)',
  caseSensitive: false,
);
