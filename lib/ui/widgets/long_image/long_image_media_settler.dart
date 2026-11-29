import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// 离屏长图捕获子树的媒体就绪等待器：扫描当前挂载的 [Image] 与 [SvgPicture]，
/// 精确等待它们解码 / 加载落定，避免盲猜毫秒延时，也不会因坏图或缺失文件陷入
/// 反复等待。
///
/// - 输入：捕获根 [BuildContext] 与单次超时；
/// - 输出：本轮是否经历了异步等待（true 时调用方应再推进一帧让组件重绘）；
/// - 副作用：命中 Flutter `ImageCache` 与 `flutter_svg` 字节缓存，与界面自身
///   渲染共享同一份缓存，不重复解码。
class LongImageMediaSettler {
  final Set<Object> _loadedSvgKeys = <Object>{};
  final Set<Object> _failedImageKeys = <Object>{};

  /// 等待子树中当前已挂载的所有 [SvgPicture] 与 [Image] 完成解码或明确失败。
  Future<bool> settle(
    BuildContext rootContext, {
    required Duration timeout,
  }) async {
    final waitedSvgs = await _waitForSvgs(rootContext, timeout: timeout);
    if (!rootContext.mounted) {
      return waitedSvgs;
    }
    final waitedImages = await _waitForImages(rootContext, timeout: timeout);
    return waitedSvgs || waitedImages;
  }

  Future<bool> _waitForImages(
    BuildContext rootContext, {
    required Duration timeout,
  }) async {
    final targets = <(ImageProvider<Object>, ImageConfiguration)>[];
    void visit(Element element) {
      final widget = element.widget;
      if (widget is Image) {
        final config = createLocalImageConfiguration(
          element,
          size: widget.width != null && widget.height != null
              ? Size(widget.width!, widget.height!)
              : null,
        );
        targets.add((widget.image, config));
      }
      element.visitChildren(visit);
    }

    (rootContext as Element).visitChildren(visit);
    if (targets.isEmpty) {
      return false;
    }

    var hadAsync = false;
    final pending = <Future<void>>[];
    for (final (provider, config) in targets) {
      final failKey = (provider, config.size, config.devicePixelRatio);
      if (_failedImageKeys.contains(failKey)) {
        continue;
      }
      final stream = provider.resolve(config);
      final completer = Completer<void>();
      var failed = false;
      late final ImageStreamListener listener;
      listener = ImageStreamListener(
        (ImageInfo info, bool synchronousCall) {
          info.dispose();
          if (!completer.isCompleted) {
            completer.complete();
          }
        },
        onError: (Object error, StackTrace? stackTrace) {
          failed = true;
          _failedImageKeys.add(failKey);
          if (!completer.isCompleted) {
            completer.complete();
          }
        },
      );
      stream.addListener(listener);
      // 在 addListener 返回时已完成，说明命中缓存同步回调（或同步失败），
      // 所在 Image 本帧已拿到结果，无需额外等帧。
      if (completer.isCompleted) {
        stream.removeListener(listener);
        if (failed) {
          _failedImageKeys.add(failKey);
        }
        continue;
      }
      hadAsync = true;
      pending.add(
        completer.future
            .timeout(
              timeout,
              onTimeout: () {
                _failedImageKeys.add(failKey);
              },
            )
            .whenComplete(() => stream.removeListener(listener)),
      );
    }
    if (pending.isNotEmpty) {
      await Future.wait<void>(pending);
    }
    return hadAsync;
  }

  Future<bool> _waitForSvgs(
    BuildContext rootContext, {
    required Duration timeout,
  }) async {
    final pending = <Future<void>>[];
    void visit(Element element) {
      final widget = element.widget;
      if (widget is SvgPicture) {
        final loader = widget.bytesLoader;
        final clipViewbox = !widget.allowDrawingOutsideViewBox;
        final key = (loader.cacheKey(element), clipViewbox);
        if (_loadedSvgKeys.add(key)) {
          pending.add(
            _decodeSvgPicture(
              loader,
              element,
              clipViewbox: clipViewbox,
              timeout: timeout,
            ),
          );
        }
      }
      element.visitChildren(visit);
    }

    (rootContext as Element).visitChildren(visit);
    if (pending.isEmpty) {
      return false;
    }
    await Future.wait<void>(pending);
    // 给同帧并行的 VectorGraphic._loadPicture 回调留一个微任务轮次调用 setState，
    // 再配合外层脏节点检查推进到真正完成矢量绘制的那一帧。
    await Future<void>.microtask(() {});
    return true;
  }

  /// 完整等待 `flutter_svg` 字节加载与 `vector_graphics` 二阶段 `decodeVectorGraphics`
  /// 解码完成，并及时释放临时探测生成的 `Picture`。
  Future<void> _decodeSvgPicture(
    BytesLoader loader,
    BuildContext context, {
    required bool clipViewbox,
    required Duration timeout,
  }) async {
    PictureInfo? info;
    try {
      info = await vg
          .loadPicture(loader, context, clipViewbox: clipViewbox)
          .timeout(timeout);
    } catch (_) {
      return;
    } finally {
      info?.picture.dispose();
    }
  }
}
