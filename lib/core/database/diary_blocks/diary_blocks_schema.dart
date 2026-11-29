/// 日记正文的块文档格式（与 AppFlowy Editor 的 `Document.toJson()` 同构）。
///
/// 存储形状：`{"document": {"type": "page", "children": [节点, …]}}`，节点为
/// `{"type": 类型, "data": {…}, "children": [子节点, …]}`（`data` 与
/// `children` 为空时省略，节点 id 不落盘）。文字块的 `data.delta` 是行内
/// Delta：`[{"insert": "文字", "attributes": {…}}, …]`，不含换行结尾。
///
/// 为什么直接采用编辑器的 JSON 而不另定格式：编辑器读写零转换，嵌套块
/// （子节点）天然表达；其余模块（导出、分享、搜索镜像、备份路径改写）只
/// 依赖这里列出的类型与键，是纯 Dart 的 Map 处理，不依赖编辑器包。
///
/// 键名与编辑器内置组件一致（paragraph / heading / bulleted_list / …、
/// `delta` / `level` / `checked` / `align`，行内 `bold` / `strikethrough` /
/// `href` / `font_color` / `bg_color`），编辑器自带的格式命令与 Markdown
/// 快捷输入写出的就是这些键；表格沿用上游的 `table` / `table/cell` 结构。
/// 日记特有的块（代码块语言、录音、附件、视频、标注、折叠列表、表头行、
/// 日记链接卡片、思维导图）与行内字号档位 `size` 为本应用自定义；`href` 除网址外还可以
/// 是日记链接的内部地址（diary_link_target.dart）。颜色值一律为大写 `#AARRGGBB`。
library;

/// 文档根节点类型。
const String kDiaryBlockPage = 'page';

/// 顶层键：`{"document": 根节点}`。
const String kDiaryBlocksDocumentKey = 'document';

// ---- 块类型 ----

const String kDiaryBlockParagraph = 'paragraph';
const String kDiaryBlockHeading = 'heading';
const String kDiaryBlockBulletedList = 'bulleted_list';
const String kDiaryBlockNumberedList = 'numbered_list';
const String kDiaryBlockTodoList = 'todo_list';
const String kDiaryBlockQuote = 'quote';

/// 代码块：`data.delta` 为整块代码（行间以 `\n` 分隔），`data.language`
/// 为 [kCodeBlockPlain] 或已知语言 id，缺省表示未指定（自动识别）。
const String kDiaryBlockCode = 'code';
const String kDiaryBlockDivider = 'divider';

/// 图片：`data.url` 为来源（私有目录路径、http(s) 或 data URI），可带
/// 显示上限 `width` / `height` / `style`（见 diaryImageEmbedBounds）、`align`、
/// 小图标记 [kDiaryImageThumbnailKey] 与长图完整展示标记
/// [kDiaryImageLongFullKey]。
const String kDiaryBlockImage = 'image';

/// 视频：`data.url` 为来源，可带显示宽度上限 [kDiaryVideoWidthKey]、`align`
/// 与小图标记 [kDiaryImageThumbnailKey]。
const String kDiaryBlockVideo = 'video';

/// 录音：`data` 为 DiaryAudioAttachment 的字段（`path` / `durationMs` /
/// `name` / `waveform`）。
const String kDiaryBlockAudio = 'audio';

/// 附件：`data` 为 DiaryFileAttachment 的字段（`path` / `name` / `sizeBytes`）。
const String kDiaryBlockAttachment = 'attachment';

/// 标注（提示框）：`data.delta` 为文字，[kDiaryCalloutIconKey] 为图标 emoji
/// （缺省 [kDiaryCalloutDefaultIcon]），[kDiaryCalloutToneKey] 为底色档位
/// （[kDiaryCalloutTones]，认不出按 [kDiaryCalloutToneDefault]）。文字块，
/// 从不挂子块。
const String kDiaryBlockCallout = 'callout';

/// 折叠列表：`data.delta` 为标题行文字，[kDiaryToggleCollapsedKey] 为是否
/// 收起（缺省展开）。容器块，子块即折叠的内容。
const String kDiaryBlockToggleList = 'toggle_list';

/// 表格（上游 AppFlowy 的结构，键名与 `TableBlockKeys` / `TableCellBlockKeys`
/// 相同）：`data` 带 [kDiaryTableColsLenKey] / [kDiaryTableRowsLenKey]（正整数）
/// 与本应用的 [kDiaryTableHeaderRowKey]（首行为表头，缺省 false）；子块全是
/// [kDiaryBlockTableCell]，每格 `data` 带 [kDiaryTableRowPositionKey] /
/// [kDiaryTableColPositionKey]（0 起），每格的子块是段落。结构校验与修正见
/// diary_blocks_table.dart。
const String kDiaryBlockTable = 'table';
const String kDiaryBlockTableCell = 'table/cell';

/// 认不出的 Quill 嵌入原样保留在 `data.value`，投影回 Delta 时还原，
/// 避免旧数据里未知的嵌入在转换中丢失。
const String kDiaryBlockUnknownEmbed = 'quill_embed';

/// 日记链接卡片：独占一行、指向另一篇日记或另一本日记本。
/// [kDiaryLinkCardTargetKey] 为内部地址（见 diary_link_target.dart），
/// [kDiaryLinkCardTitleKey] 为插入时的标题快照——界面显示目标的实时内容，
/// 快照只在导出、分享文字与目标已不存在时使用。从不挂子块。
const String kDiaryBlockLinkCard = 'link_card';

/// 思维导图：`data.map` 为导图文档（见 mind_map/mind_map_schema.dart），
/// `data.mode` 为 `page` 时整篇日记就是这张导图，缺省为嵌入的导图卡片。
/// 节点树存在 data 里，从不挂子块。
const String kDiaryBlockMindMap = 'mind_map';

/// 带行内文字（`data.delta`）的块类型。
const Set<String> kDiaryTextBlockTypes = <String>{
  kDiaryBlockParagraph,
  kDiaryBlockHeading,
  kDiaryBlockBulletedList,
  kDiaryBlockNumberedList,
  kDiaryBlockTodoList,
  kDiaryBlockQuote,
  kDiaryBlockCode,
  kDiaryBlockCallout,
  kDiaryBlockToggleList,
};

/// 可以挂子块的类型：子块在界面上缩进显示在父块之下，必须与编辑器真正
/// 画出子块的组件一致（上游可缩进的四种类型与折叠列表，测试兜底）。标题、
/// 引用、代码块、标注与媒体不画子块：旧数据里缩进的行遇到它们时挂到更
/// 外层，已存的这类子块读取时提到它后面（见 decodeStoredDiaryBlocks），
/// 否则会留在树里却看不见。表格的格子与格内段落另有规则（见
/// diary_blocks_table.dart）。
const Set<String> kDiaryContainerBlockTypes = <String>{
  kDiaryBlockParagraph,
  kDiaryBlockBulletedList,
  kDiaryBlockNumberedList,
  kDiaryBlockTodoList,
  kDiaryBlockToggleList,
};

/// 独占一行、没有行内文字的块（媒体、分隔线、日记链接卡片与思维导图）。
const Set<String> kDiaryEmbedBlockTypes = <String>{
  kDiaryBlockDivider,
  kDiaryBlockImage,
  kDiaryBlockVideo,
  kDiaryBlockAudio,
  kDiaryBlockAttachment,
  kDiaryBlockUnknownEmbed,
  kDiaryBlockLinkCard,
  kDiaryBlockMindMap,
};

// ---- 节点键 ----

const String kDiaryBlockTypeKey = 'type';
const String kDiaryBlockDataKey = 'data';
const String kDiaryBlockChildrenKey = 'children';

// ---- data 键 ----

const String kDiaryBlockDeltaKey = 'delta';
const String kDiaryBlockLevelKey = 'level';
const String kDiaryBlockCheckedKey = 'checked';
const String kDiaryBlockAlignKey = 'align';

/// 正文段落的首行缩进标记（工具栏「缩进 / 取消缩进」写入）：只缩进这一段的
/// 第一行，折行后的各行顶格。三态，取值只经 [diaryParagraphIndentFor]：
/// `true` 缩进两个字（与排版设置的全局首行缩进取较大的一个）；`false` 这一段
/// 不缩进，盖过全局缩进；没有这个键时跟随全局。只对 `paragraph` 生效，表格
/// 格子里的段落不缩进。
const String kDiaryParagraphIndentKey = 'firstLineIndent';

/// 段落首行缩进按标记 [mark]（[kDiaryParagraphIndentKey] 的值）取哪一档：
/// `true` 取 [marked]，`false` 为 0，没有标记（或认不出的值）取全局的
/// [regular]。应用正文、工具栏「缩进 / 取消缩进」与导出共用这一个口径。
double diaryParagraphIndentFor(
  Object? mark, {
  required double regular,
  required double marked,
}) => switch (mark) {
  true => marked,
  false => 0,
  _ => regular,
};
const String kDiaryBlockLanguageKey = 'language';
const String kDiaryBlockUrlKey = 'url';

/// 图片或视频以方形小图显示（图片菜单 / 视频菜单写入，只认 `true`，取消时
/// 删键）：正文里画成 cover 裁切的缩略图（视频取一帧），点按照常查看大图 /
/// 播放。缩放写入的宽高原样保留，取消后恢复原来的大小；只影响应用内的正文
/// 显示，导出与分享仍是原文件。
const String kDiaryImageThumbnailKey = 'thumbnail';

/// 单张长图在正文里是否完整展示（图片菜单写入，三态，取值只经
/// [diaryLongImageShouldFold]）：
/// - `true`：在日记正文里直接按原比例完整展开（覆盖全局默认折叠）；
/// - `false`：折叠为 2:3 盒子（覆盖预览页全局“完整显示”）；
/// - 缺省（或非 bool）：跟随页面 / 全局设置。
/// 与 [kDiaryImageThumbnailKey] 同在时小图优先；非长图忽略该键。只影响应用内
/// 正文显示，导出与分享仍是原文件。
const String kDiaryImageLongFullKey = 'longImageFull';

/// 按单张图片的 [mark]（[kDiaryImageLongFullKey] 的值）与页面默认
/// [foldLongImages] 决定该长图在正文里是否折叠。
bool diaryLongImageShouldFold(Object? mark, {required bool foldLongImages}) =>
    switch (mark) {
      true => false,
      false => true,
      _ => foldLongImages,
    };

/// 正文视频卡片的显示宽度上限（逻辑像素，数字；视频菜单“调整大小”写入，
/// 正文列更窄时以列宽为准）。没有这个键时铺满正文列；高度随视频比例。
const String kDiaryVideoWidthKey = 'width';
const String kDiaryBlockPathKey = 'path';
const String kDiaryBlockValueKey = 'value';

/// 标注的图标（emoji 字符串）与底色档位。
const String kDiaryCalloutIconKey = 'icon';
const String kDiaryCalloutToneKey = 'tone';

/// 折叠列表是否收起（bool，缺省 false）。
const String kDiaryToggleCollapsedKey = 'collapsed';

/// 表格与格子的 data 键（与上游 `TableBlockKeys` / `TableCellBlockKeys` 同名）。
const String kDiaryTableColsLenKey = 'colsLen';
const String kDiaryTableRowsLenKey = 'rowsLen';
const String kDiaryTableRowPositionKey = 'rowPosition';
const String kDiaryTableColPositionKey = 'colPosition';

/// 表格首行是否为表头（本应用自定义，bool，缺省 false）。
const String kDiaryTableHeaderRowKey = 'headerRow';

/// 日记链接卡片的目标地址与标题快照。
const String kDiaryLinkCardTargetKey = 'target';
const String kDiaryLinkCardTitleKey = 'title';

/// 标注缺省图标。
const String kDiaryCalloutDefaultIcon = '💡';

/// 标注底色档位；认不出的值按 [kDiaryCalloutToneDefault] 显示。
const String kDiaryCalloutToneDefault = 'default';
const String kDiaryCalloutToneYellow = 'yellow';
const String kDiaryCalloutToneGreen = 'green';
const String kDiaryCalloutToneBlue = 'blue';
const String kDiaryCalloutToneRed = 'red';
const String kDiaryCalloutTonePurple = 'purple';
const List<String> kDiaryCalloutTones = <String>[
  kDiaryCalloutToneDefault,
  kDiaryCalloutToneYellow,
  kDiaryCalloutToneGreen,
  kDiaryCalloutToneBlue,
  kDiaryCalloutToneRed,
  kDiaryCalloutTonePurple,
];

/// 对齐取值（缺省为起始侧）。
const String kDiaryAlignCenter = 'center';
const String kDiaryAlignRight = 'right';
const String kDiaryAlignJustify = 'justify';

// ---- 行内属性键 ----

const String kDiaryInlineBold = 'bold';
const String kDiaryInlineItalic = 'italic';
const String kDiaryInlineUnderline = 'underline';
const String kDiaryInlineStrikethrough = 'strikethrough';
const String kDiaryInlineCode = 'code';
const String kDiaryInlineHref = 'href';
const String kDiaryInlineTextColor = 'font_color';
const String kDiaryInlineBackgroundColor = 'bg_color';

/// 字号档位：small / large / huge（或导入保留下来的数字），相对正文字号换算。
const String kDiaryInlineSize = 'size';

/// 上标 / 下标：值为 [kDiaryScriptSuper] / [kDiaryScriptSub]，其他值按普通
/// 文字处理。与 Quill 的行内属性同名，历史正文里的写法原样沿用。
const String kDiaryInlineScript = 'script';
const String kDiaryScriptSuper = 'super';
const String kDiaryScriptSub = 'sub';

/// Quill 行内属性名 → 块文档行内属性名；不在表里的键原样保留。
const Map<String, String> kQuillToDiaryInlineKeys = <String, String>{
  'strike': kDiaryInlineStrikethrough,
  'link': kDiaryInlineHref,
  'color': kDiaryInlineTextColor,
  'background': kDiaryInlineBackgroundColor,
};

/// [kQuillToDiaryInlineKeys] 的反向表。
final Map<String, String> kDiaryToQuillInlineKeys = <String, String>{
  for (final entry in kQuillToDiaryInlineKeys.entries) entry.value: entry.key,
};
