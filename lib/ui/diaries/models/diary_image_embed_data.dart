import 'dart:convert' show base64Decode, utf8;
import 'dart:io' show File;
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/painting.dart';
import 'package:flutter/rendering.dart'
    show AlignmentDirectional, BoxConstraints;
import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:node_diary/core/database/diary_blocks/diary_blocks_media.dart'
    show DiaryBlockMediaKind, diaryBlockMediaOf;
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart'
    show
        diaryLongImageShouldFold,
        kDiaryBlockImage,
        kDiaryBlockUnknownEmbed,
        kDiaryBlockValueKey,
        kDiaryImageLongFullKey,
        kDiaryImageThumbnailKey;

/// 把图片 embed 上记录的宽高解析为显示上限，而不是强制尺寸。
///
/// 尺寸有两个来源：HTML 导入写入的独立 `width/height` 属性，以及上游缩放菜单
/// 写入的 `style: "width: 300.0; height: 600.0; "`，后者覆盖前者，与上游
/// 解析顺序一致。缩放菜单总是同时写入宽和高（未拖动的一边默认取屏幕尺寸），
/// 若当作强制尺寸，图片会在超高的盒子里缩小居中并留下大片空白；作为上限后
/// 图片按原始比例放进去，圆角裁切才能贴合真实画面。上游绘制用 scaleDown，
/// 本就不会放大小图，作为上限后可见画面尺寸与原先一致。
/// 只识别纯数字与 px，百分比/vw 等单位按未设置处理，交给布局宽度兜底。
BoxConstraints diaryImageEmbedBounds(af.Node node) {
  final (:width, :height) = diaryImageSizeLimits(node.attributes);
  return BoxConstraints(
    maxWidth: width ?? double.infinity,
    maxHeight: height ?? double.infinity,
  );
}

/// 图片块数据（`node.attributes` / 块文档的 `data`）里记录的显示上限
/// （逻辑像素），没设的一边为 null；口径见 [diaryImageEmbedBounds]。导出
/// 按同一份上限排图片（`ExportBlock.imageBox`）。
({double? width, double? height}) diaryImageSizeLimits(
  Map<String, Object?> attributes,
) {
  var width = _parseLength(attributes['width']);
  var height = _parseLength(attributes['height']);
  final style = attributes['style'];
  if (style is String) {
    for (final declaration in style.split(';')) {
      final separator = declaration.indexOf(':');
      if (separator < 0) continue;
      final value = _parseLength(declaration.substring(separator + 1));
      switch (declaration.substring(0, separator).trim()) {
        case 'width':
          width = value ?? width;
        case 'height':
          height = value ?? height;
      }
    }
  }
  return (width: width, height: height);
}

/// 比列宽窄的正文图片在行内的水平位置：默认靠行首（缩放菜单缩小后应贴着
/// 正文左缘，而不是悬在中间）；所在行带对齐属性（导入的 HTML 居中/居右段落）
/// 时从之。上游缩放菜单只写宽高，不写对齐。
AlignmentGeometry diaryImageEmbedAlignment(af.Node node) {
  final align = node.attributes['align'];
  return switch (align) {
    'center' => Alignment.center,
    'right' => Alignment.centerRight,
    _ => AlignmentDirectional.centerStart,
  };
}

/// 把缩放菜单的宽高写进图片 embed 的 `style` 属性，保留其中其他声明。
///
/// 与上游缩放菜单同一写法（`width: 300.0; height: 600.0; `），已有数据与上游
/// 解析都按它读；读取时只作上限，见 [diaryImageEmbedBounds]。
/// 仅调整宽度时（如完整展示的长图）传 `height: null`，原样保留原有高度声明
/// （包括原本未设置高度的情况），避免误写高度上限影响切回折叠或导出。
String diaryImageStyleWithSize(
  String? style, {
  required double width,
  double? height,
}) {
  final declarations = <String, String>{};
  for (final declaration in (style ?? '').split(';')) {
    final separator = declaration.indexOf(':');
    if (separator < 0) continue;
    declarations[declaration.substring(0, separator).trim()] = declaration
        .substring(separator + 1)
        .trim();
  }
  declarations['width'] = width.toString();
  if (height != null) {
    declarations['height'] = height.toString();
  }
  return declarations.entries
      .map((entry) => '${entry.key}: ${entry.value}; ')
      .join();
}

/// 图片 embed 当前的 `style` 属性（缩放菜单写入的宽高等）；没有时为 null。
String? diaryImageStyleOf(af.Node node) {
  final style = node.attributes['style'];
  return style is String ? style : null;
}

/// 小图的最大边长（逻辑像素）与圆角：与“这天的照片”网格同一量级，正文里
/// 一张小图约占三四行字高，不再把整列撑满。实际边长按正文列宽取，一排三张
/// 放得下（`diaryThumbnailExtentFor`）；导出按这个最大边长。
const double kDiaryImageThumbnailExtent = 120;
const double kDiaryImageThumbnailRadius = 12;

/// 图片是否以小图显示（[kDiaryImageThumbnailKey] 只认 `true`，其他值按未设置）。
bool diaryImageIsThumbnail(af.Node node) =>
    node.attributes[kDiaryImageThumbnailKey] == true;

/// 单张长图显式记录的完整展示标记（`true` 完整展示、`false` 折叠、`null` 跟随
/// 页面默认；非 bool 值按未设置）。
bool? diaryImageLongFullOf(af.Node node) {
  final raw = node.attributes[kDiaryImageLongFullKey];
  return raw is bool ? raw : null;
}

/// 综合单张长图标记与页面默认 [foldLongImages]，决定该图片块为长图时是否折叠。
bool diaryImageFoldsLongImage(af.Node node, {required bool foldLongImages}) =>
    diaryLongImageShouldFold(
      node.attributes[kDiaryImageLongFullKey],
      foldLongImages: foldLongImages,
    );

/// 按文档顺序提取活文档里的全部正文图片来源（含并排小图、折叠块 / 列表等嵌套
/// 块内图片与旧版未知嵌入中的图片），不去重，由看图入口统一去空、去重并定位。
List<String> diaryDocumentImageSources(af.Document document) {
  final sources = <String>[];
  void visit(af.Node node) {
    final type = node.type;
    if (type == kDiaryBlockUnknownEmbed) {
      final value = node.attributes[kDiaryBlockValueKey];
      if (value is Map) {
        for (final entry in value.entries) {
          final media = diaryBlockMediaOf(entry.key, entry.value);
          if (media?.kind == DiaryBlockMediaKind.image && media?.path != null) {
            sources.add(media!.path!);
          }
        }
      }
    } else if (type == kDiaryBlockImage) {
      final media = diaryBlockMediaOf(type, node.attributes);
      if (media?.path != null) {
        sources.add(media!.path!);
      }
    }
    for (final child in node.children) {
      visit(child);
    }
  }

  for (final child in document.root.children) {
    visit(child);
  }
  return sources;
}

double? _parseLength(Object? raw) {
  if (raw == null) return null;
  var text = raw.toString().trim();
  if (text.endsWith('px')) text = text.substring(0, text.length - 2).trim();
  final value = double.tryParse(text);
  return value != null && value.isFinite && value > 0 ? value : null;
}

/// 正文图片来源与上游保持同一套识别：http(s) 走网络，data URI 解码 base64，
/// 其余视为本地文件（导入时已复制到私有目录）。base64 解码失败时退回文件
/// 分支，由图片的 errorBuilder 统一展示失败占位，而不是在构建期抛异常。
ImageProvider resolveDiaryImageProvider(String source) {
  final uri = Uri.tryParse(source);
  if (uri != null && (uri.isScheme('http') || uri.isScheme('https'))) {
    return NetworkImage(source);
  }
  const base64Marker = 'base64,';
  final marker = source.indexOf(base64Marker);
  if (marker >= 0) {
    final encoded = source.substring(marker + base64Marker.length);
    if (_isValidBase64(encoded)) {
      return _DataUriImageProvider(
        encodedBase64: encoded,
        cacheKey: md5.convert(utf8.encode(encoded)).toString(),
      );
    }
  }
  return FileImage(File(source));
}

/// 零分配校验 Base64 字符集与长度，规则与 Dart `base64Decode`（`Base64Decoder`）
/// 对齐：兼容标准（`+`/`/`）、URL-safe（`-`/`_`）及百分比编码填充（`%3D`/`%3d`），
/// 避免在 build 期解出整块字节，同时让非法 `data:` URI 同步退回 `FileImage`。
bool _isValidBase64(String value) {
  var chars = 0;
  var padCount = 0;
  for (var i = 0; i < value.length; i++) {
    final c = value.codeUnitAt(i);
    if (c == 0x3D /* '=' */ ) {
      padCount++;
      if (padCount > 2) return false;
      chars++;
      continue;
    }
    if (c == 0x25 /* '%' */ &&
        i + 2 < value.length &&
        value.codeUnitAt(i + 1) == 0x33 /* '3' */ &&
        (value.codeUnitAt(i + 2) == 0x44 /* 'D' */ ||
            value.codeUnitAt(i + 2) == 0x64 /* 'd' */ )) {
      padCount++;
      if (padCount > 2) return false;
      chars++;
      i += 2;
      continue;
    }
    if (padCount > 0) return false;
    final valid =
        (c >= 0x41 && c <= 0x5A) || // A-Z
        (c >= 0x61 && c <= 0x7A) || // a-z
        (c >= 0x30 && c <= 0x39) || // 0-9
        c == 0x2B || // +
        c == 0x2F || // /
        c == 0x2D || // - (URL-safe)
        c == 0x5F; // _ (URL-safe)
    if (!valid) return false;
    chars++;
  }
  return chars > 0 && chars % 4 == 0 && chars > padCount;
}

/// 按内容摘要作为缓存键的 `data:` base64 图片提供者。
///
/// 相比在 build 期直接 `MemoryImage(base64Decode(...))`：
/// 1. 避免每次重建都重复做 base64 解码与分配新的 `Uint8List`；
/// 2. `MemoryImage.==` 按对象引用比较，重建必未命中 `ImageCache`；按内容 MD5
///    键比对后可稳定命中全局缓存，不再重复堆积解码纹理。
class _DataUriImageProvider extends ImageProvider<_DataUriImageProvider> {
  const _DataUriImageProvider({
    required this.encodedBase64,
    required this.cacheKey,
  });

  final String encodedBase64;
  final String cacheKey;

  @override
  Future<_DataUriImageProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<_DataUriImageProvider>(this);

  @override
  ImageStreamCompleter loadImage(
    _DataUriImageProvider key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: _decodeAsync(decode),
      scale: 1.0,
      debugLabel: 'DataUriImage($cacheKey)',
    );
  }

  Future<ui.Codec> _decodeAsync(ImageDecoderCallback decode) async {
    final bytes = base64Decode(encodedBase64);
    // 与 Flutter MemoryImage 一致：ImmutableBuffer 交由引擎 decode 管理其生命周期，
    // 不能在 Codec 返回前提前 dispose，否则延迟取帧会报 buffer 已释放。
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    return decode(buffer);
  }

  @override
  bool operator ==(Object other) =>
      other is _DataUriImageProvider && other.cacheKey == cacheKey;

  @override
  int get hashCode => cacheKey.hashCode;
}
