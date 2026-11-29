import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'long_image_isolate_slicer.dart';

/// 长图的一段分片：原图中 [top] 起、高 [height] 像素的整宽区域。
@immutable
class LongImageTile {
  const LongImageTile({
    required this.path,
    required this.top,
    required this.height,
  });

  final String path;
  final int top;
  final int height;
}

/// 一张长图按竖向切成的分片（自上而下）；只有一段时就是原图本身。
@immutable
class LongImageTiles {
  const LongImageTiles({
    required this.width,
    required this.height,
    required this.tiles,
  });

  /// 不分片：整张原图作为唯一一段（不支持、单片即整图或切片失败时的退路）。
  LongImageTiles.single(
    String path, {
    required this.width,
    required this.height,
  }) : tiles = <LongImageTile>[
         LongImageTile(path: path, top: 0, height: height),
       ];

  /// 原图像素宽高。
  final int width;
  final int height;
  final List<LongImageTile> tiles;

  bool get isSliced => tiles.length > 1;

  static LongImageTiles? fromManifest(Map<Object?, Object?> json, String dir) {
    final width = json['width'];
    final height = json['height'];
    final rawTiles = json['tiles'];
    if (width is! int || height is! int || rawTiles is! List) {
      return null;
    }
    final tiles = <LongImageTile>[];
    for (final raw in rawTiles) {
      if (raw is! Map) return null;
      final file = raw['file'];
      final top = raw['top'];
      final tileHeight = raw['height'];
      if (file is! String || top is! int || tileHeight is! int) return null;
      tiles.add(
        LongImageTile(path: p.join(dir, file), top: top, height: tileHeight),
      );
    }
    if (width <= 0 || height <= 0 || tiles.isEmpty) {
      return null;
    }
    return LongImageTiles(width: width, height: height, tiles: tiles);
  }
}

/// 分片切片执行器：把 [source] 切到 [outDir] 并返回清单 Map；不适用返回 null。
typedef LongImageSlicer =
    Future<Map<Object?, Object?>?> Function({
      required String source,
      required String outDir,
      required int tileHeight,
    });

/// 把长图切成若干竖向分片并缓存在应用缓存目录 `diary_image_tiles/` 下。
///
/// 为什么要切：Impeller 解码时把宽、高分别限制在 GPU 最大纹理尺寸以内（不保持
/// 比例），超长截图会被压扁；整张按显示宽度解码又要几十 MB 内存，而正文折叠
/// 只露出顶部、完整展示随滚动只需渲染视口附近的几段。切成 [tileHeight] 高
/// （宽图自适应到不超过 2048）的分片后，每段都远小于纹理上限且单段解码耗时
/// 落在单帧内。
///
/// - 输入：本地原图路径；
/// - 输出：分片清单；不支持（Web、原图带 EXIF 旋转且原生不切、动图、单段即
///   可）或失败时为 null，调用方退回整张按比例缩小解码；
/// - 实现：Android 走原生 `DiaryLongImageSlicer`（`BitmapRegionDecoder` + 多核
///   有界管线 WebP/JPEG 编码，零全图内存）；桌面与 iOS 走后台 Isolate 串行切片
///   （[LongImageIsolateSlicer]），保证所有平台完整展示长图都清晰省内存；
/// - 副作用：在应用缓存目录写入分片与 `manifest.json`，原图只读。目录按
///   “路径 + 大小 + 修改时间 + 切片版本”取哈希；内存结果受 LRU 上限约束，
///   系统清理临时目录导致单段缺失时可经 [invalidate] 触发重切。
class LongImageTileService {
  LongImageTileService({
    MethodChannel? channel,
    Future<Directory> Function()? cacheDirectory,
    bool? supported,
    this.slicer,
  }) : _channel = channel ?? const MethodChannel(channelName),
       _cacheDirectory = cacheDirectory ?? getTemporaryDirectory,
       _supported = supported ?? !kIsWeb,
       _forceChannel = channel != null;

  static const String channelName = 'com.jotsy.diary/long_image';

  /// 缓存根目录名（位于 `getTemporaryDirectory()` 下）。
  static const String directoryName = 'diary_image_tiles';

  /// 清单文件名；切片侧最后写出，存在即表示该目录完整。
  static const String manifestName = 'manifest.json';

  /// 基础分片高度（原图像素）。1024 让常见 1080px 手机长截图每片接近 1:1 方形
  /// （解码约 4.4 MB，单帧内即可解码上传）；宽图在切片端自适应提高到至多 2048，
  /// 避免超宽漫画切出过多细条。
  static const int tileHeight = 1024;

  /// 清单格式版本；切片规则（分片高度与编码格式）变化时递增，旧目录随之失效。
  static const int _version = 2;

  /// 内存结果 LRU 上限，防止长期浏览大量长图时元数据无限增长。
  static const int _capacity = 256;

  /// 全局实例；测试可替换为注入了假通道或假切片器的实例。
  static LongImageTileService instance = LongImageTileService();

  final MethodChannel _channel;
  final Future<Directory> Function() _cacheDirectory;
  final bool _supported;
  final LongImageSlicer? slicer;
  final bool _forceChannel;
  final LinkedHashMap<String, LongImageTiles?> _results =
      LinkedHashMap<String, LongImageTiles?>();
  final Map<String, Future<LongImageTiles?>> _pending =
      <String, Future<LongImageTiles?>>{};

  bool get isSupported => _supported;

  /// 本进程内是否已有结果（含不支持/失败的 null）。
  bool isResolved(String path) => _results.containsKey(path);

  LongImageTiles? peek(String path) => _results[path];

  /// 清除某张原图的内存缓存记录（系统在后台清掉缓存目录导致分片文件丢失时
  /// 调用，下次 [tilesFor] 会重新校验磁盘并在需要时重切）。
  void invalidate(String path) {
    _results.remove(path);
  }

  /// 取得（必要时生成）[path] 的分片；同一路径的并发请求合并为一次。
  Future<LongImageTiles?> tilesFor(String path) {
    if (_results.containsKey(path)) {
      final cached = _results.remove(path);
      _results[path] = cached;
      return Future<LongImageTiles?>.value(cached);
    }
    return _pending[path] ??= _load(path).then((tiles) {
      _pending.remove(path);
      _remember(path, tiles);
      return tiles;
    });
  }

  void _remember(String path, LongImageTiles? tiles) {
    _results.remove(path);
    _results[path] = tiles;
    while (_results.length > _capacity) {
      _results.remove(_results.keys.first);
    }
  }

  Future<LongImageTiles?> _load(String path) async {
    if (!_supported) {
      return null;
    }
    try {
      final source = File(path);
      final stat = await source.stat();
      if (stat.type != FileSystemEntityType.file) {
        return null;
      }
      final root = await _cacheDirectory();
      final key = sha1
          .convert(
            utf8.encode(
              '$path|${stat.size}|${stat.modified.millisecondsSinceEpoch}'
              '|$tileHeight|$_version',
            ),
          )
          .toString()
          .substring(0, 24);
      final dir = p.join(root.path, directoryName, key);
      final cached = await _readManifest(dir);
      if (cached != null) {
        return cached;
      }
      final manifest = await _slice(source: path, outDir: dir);
      if (manifest == null) {
        return null;
      }
      return LongImageTiles.fromManifest(manifest, dir);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    } on FileSystemException {
      return null;
    }
  }

  Future<Map<Object?, Object?>?> _slice({
    required String source,
    required String outDir,
  }) {
    final custom = slicer;
    if (custom != null) {
      return custom(source: source, outDir: outDir, tileHeight: tileHeight);
    }
    if (_forceChannel || defaultTargetPlatform == TargetPlatform.android) {
      return _channel.invokeMapMethod<Object?, Object?>(
        'sliceTall',
        <String, Object?>{
          'source': source,
          'outDir': outDir,
          'tileHeight': tileHeight,
        },
      );
    }
    return LongImageIsolateSlicer.slice(
      sourcePath: source,
      outDir: outDir,
      tileHeight: tileHeight,
    );
  }

  static Future<LongImageTiles?> _readManifest(String dir) async {
    final file = File(p.join(dir, manifestName));
    if (!await file.exists()) {
      return null;
    }
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) {
        return null;
      }
      final tiles = LongImageTiles.fromManifest(decoded, dir);
      if (tiles == null) {
        return null;
      }
      // 系统清理缓存可能只删掉部分文件，缺任何一段都重切。
      for (final tile in tiles.tiles) {
        if (!await File(tile.path).exists()) {
          return null;
        }
      }
      return tiles;
    } on FormatException {
      return null;
    }
  }
}
