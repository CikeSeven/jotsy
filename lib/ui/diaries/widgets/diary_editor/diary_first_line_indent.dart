import 'package:flutter/material.dart';

import 'diary_editor_styles.dart';
import 'diary_script_spans.dart';

/// 段落首行缩进的行内片段改写，只由 [DiaryParagraphBlock] 调用。
///
/// Flutter 的文字排版没有首行缩进（CSS `text-indent`），段首又不能多塞一个
/// 占位：AppFlowy 按文档偏移直接查询 RenderParagraph，多一个码元会让光标、
/// 选区与点按整体错开一格。这里改为把段首第一个字（一个字素）换成同样长度
/// 的占位：第一个 [WidgetSpan] 先留出缩进、再画这个字，字素多出的码元
/// （emoji、组合字符）各补一个零宽占位，段落文字的偏移与文档一一对应。
/// 占位框因此比字宽出一段缩进，几何上的补偿（段首光标、选区、点按、取词）
/// 在块里完成。
///
/// [indent] 为未缩放的逻辑像素：占位里的内容与正文一起随字体缩放放大
/// （[WidgetSpan] 会按所在字号的缩放倍数整体缩放）。
///
/// 下划线、删除线只画在字下面：外层段落会给占位按它的样式画线条，连缩进那
/// 一段一起，所以外层占位的样式去掉装饰线与背景色（[_slotStyle]）；线条由
/// 占位里的字自己画。文字背景色（高亮、行内代码底色、查找高亮）统一由正文
/// 的 `DiaryTextBackgroundLayer` 读取 [DiaryIndentedFirstGlyph] 的缩进宽度
/// 裁掉缩进后绘制，占位与首字本身一律不自画背景。

/// 段首文字是否以换行符开头（软换行空首行）。空首行本身没有可缩进的文字，
/// 且不能把换行符装进单行首字占位（会吞掉首行换行）；缩进改写与段落块的
/// 几何补偿共用此判断保持一致。
bool diaryTextStartsWithLineBreak(String text) {
  if (text.isEmpty) return false;
  final first = text.codeUnitAt(0);
  return first == 0x0A || first == 0x0D;
}

/// 把根片段 [root] 的第一个字换成带缩进的占位；没有文字（空段落）、段首为
/// 换行符（空首行）或第一段不是普通文字片段时原样返回。
///
/// 上游也会拿单个行内片段调用块的片段装饰器（结果随后被编辑器的装饰器
/// 丢弃），只有根片段带 [TextSpan.children]，单个片段原样返回。
TextSpan diaryIndentFirstGlyph(
  TextSpan root, {
  required double indent,
  required TextDirection direction,
}) {
  final children = root.children;
  if (indent <= 0 || children == null || children.isEmpty) return root;
  final first = children.first;
  // 段首是上标 / 下标（`diaryScriptSpan`）：外层片段不带文字，段首的字在它
  // 里面——已是占位的字在占位里留出缩进，留作文字的字（emoji 等）照常改写。
  if (first is WidgetSpan && first.child is DiaryScriptGlyph) {
    return TextSpan(
      style: root.style,
      children: <InlineSpan>[
        WidgetSpan(
          alignment: first.alignment,
          baseline: first.baseline,
          style: _slotStyle(first.style),
          child: DiaryIndentedFirstGlyph(
            indent: indent,
            direction: direction,
            replacedLength: 1,
            // 原来的占位原样套一层段落：线条照常画在这个字下面，背景由正文
            // 统一背景层按首行缩进裁切后绘制。
            child: RichText(
              text: TextSpan(children: <InlineSpan>[first]),
              textDirection: direction,
              textScaler: TextScaler.noScaling,
              textHeightBehavior: kDiaryTextHeightBehavior,
              softWrap: false,
              maxLines: 1,
            ),
          ),
        ),
        ...children.skip(1),
      ],
    );
  }
  if (first is TextSpan && first.text == null && first.children != null) {
    final run = diaryIndentFirstGlyph(
      first,
      indent: indent,
      direction: direction,
    );
    if (identical(run, first)) return root;
    return TextSpan(
      style: root.style,
      children: <InlineSpan>[run, ...children.skip(1)],
    );
  }
  final text = first is TextSpan ? first.text : null;
  if (first is! TextSpan ||
      text == null ||
      text.isEmpty ||
      first.children != null) {
    return root;
  }
  if (diaryTextStartsWithLineBreak(text)) return root;
  final glyph = text.characters.first;
  TextSpan piece(String text, {TextStyle? style}) => TextSpan(
    text: text,
    style: style ?? first.style,
    recognizer: first.recognizer,
    mouseCursor: first.mouseCursor,
    locale: first.locale,
    spellOut: first.spellOut,
  );
  return TextSpan(
    style: root.style,
    children: <InlineSpan>[
      WidgetSpan(
        alignment: PlaceholderAlignment.baseline,
        baseline: TextBaseline.alphabetic,
        style: _slotStyle(first.style),
        child: DiaryIndentedFirstGlyph(
          indent: indent,
          direction: direction,
          replacedLength: glyph.length,
          // 字的样式取自原片段（字体、字号、颜色、行内格式都在里面），行高
          // 规则与正文一致，首行高度不因换成占位而变化；缩放交给外层占位，
          // 这里不再缩放。兜底去掉背景色，避免独立调用时出现单字背景高出半行。
          child: RichText(
            text: piece(glyph, style: _withoutBackground(first.style)),
            textDirection: direction,
            textScaler: TextScaler.noScaling,
            textHeightBehavior: kDiaryTextHeightBehavior,
            softWrap: false,
            maxLines: 1,
          ),
        ),
      ),
      for (var i = 1; i < glyph.length; i++)
        const WidgetSpan(child: SizedBox.shrink()),
      if (glyph.length < text.length) piece(text.substring(glyph.length)),
      ...children.skip(1),
    ],
  );
}

/// 外层占位的样式：只用来按字号换算缩放，去掉线条与背景色（见文件开头）。
TextStyle? _slotStyle(TextStyle? style) =>
    _withoutBackground(style)?.copyWith(decoration: TextDecoration.none);

/// 去掉背景色：copyWith 不能把颜色置空，改成透明。
TextStyle? _withoutBackground(TextStyle? style) =>
    style?.backgroundColor == null
    ? style
    : style!.copyWith(backgroundColor: const Color(0x00000000));

/// 空段落的占位提示（“开始记录…”、`/` 命令提示）同样缩进：与之后输入的
/// 第一个字对齐。也按段首的字改写而不是在前面垫一段空白：段首光标取自
/// 占位提示的第一个占位框，零高度的空白会让光标掉到行底。
TextSpan diaryIndentPlaceholder(
  TextSpan placeholder, {
  required double indent,
  required TextDirection direction,
}) {
  if (placeholder.children != null) return placeholder;
  return diaryIndentFirstGlyph(
    TextSpan(
      style: placeholder.style,
      children: <InlineSpan>[
        TextSpan(text: placeholder.text, style: placeholder.style),
      ],
    ),
    indent: indent,
    direction: direction,
  );
}

/// 段首缩进占位的统一外壳：在书写起始侧垫出 [indent]（未缩放逻辑像素），
/// 包住段首字（普通文字或上下标占位）。同时作为正文统一背景层的单一真源，
/// 供 `DiaryTextBackgroundLayer` 读取实际生效的缩进宽度、方向以及被替换为
/// 占位（含后续零宽补位占位）的 UTF-16 码元长度 [replacedLength]。
class DiaryIndentedFirstGlyph extends StatelessWidget {
  const DiaryIndentedFirstGlyph({
    super.key,
    required this.indent,
    required this.direction,
    required this.replacedLength,
    required this.child,
  });

  final double indent;
  final TextDirection direction;

  /// 本次段首改写实际替换掉的 UTF-16 码元数（1 个首字占位 + `replacedLength - 1`
  /// 个零宽补位占位）。即使完整字素（如 ZWJ emoji）跨越多个格式片段，此处仍
  /// 只记录真正被改写的那部分长度，防止背景层跳过仍在正文中的后续字形。
  final int replacedLength;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: direction,
      child: Padding(
        padding: EdgeInsetsDirectional.only(start: indent),
        child: child,
      ),
    );
  }
}
