import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// 离屏长图捕获子树的媒体就绪等待器：扫描当前挂载的 [Image] 与 [SvgPicture]，
/// 精确等待它们解码 / 加载落定，避免盲猜毫秒延时，也不会因坏图或缺失文件陷入
/// 反复等待。
///
/// - 输入：捕获根 [BuildContext] 与单次超时；
/// - 输出：本轮是否经历了异步等待或仍有矢量图尚未落定（true 时调用方应再推进
///   一帧让组件重绘）；
/// - 副作用：命中 Flutter `ImageCache` 与 `flutter_svg` 字节缓存，与界面自身
///   渲染共享同一份缓存，不重复解码。
class LongImageMediaSettler {
  final Set<Object> _failedImageKeys = <Object>{};
  final Set<Element> _svgBytesAwaited = <Element>{};
  final Map<Element, DateTime> _svgDeadlines = <Element, DateTime>{};
  final Set<Element> _abandonedSvgs = <Element>{};

  /// 等待子树中当前已挂载的所有 [SvgPicture] 与 [Image] 完成解码或明确失败。
  Future<bool> settle(
    BuildContext rootContext, {
    required Duration timeout,
  }) async {
    _pruneUnmountedSvgs();
    final waitedSvgs = await _waitForSvgs(rootContext, timeout: timeout);
    if (!rootContext.mounted) {
      return waitedSvgs;
    }
    final waitedImages = await _waitForImages(rootContext, timeout: timeout);
    return waitedSvgs || waitedImages;
  }

  void _pruneUnmountedSvgs() {
    _svgBytesAwaited.removeWhere((Element e) => !e.mounted);
    _svgDeadlines.removeWhere((Element e, _) => !e.mounted);
    _abandonedSvgs.removeWhere((Element e) => !e.mounted);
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

  /// 按各个已挂载的 [SvgPicture] `Element` 实例逐一确认矢量渲染就绪。
  ///
  /// 为什么不能全局记 `cacheKey` 并单独调 `vg.loadPicture`：
  /// 1. `vg.loadPicture` 与 `VectorGraphic` 内部的 `_livePictureCache` /
  ///    `_pendingPictures` 彼此独立，前者先完成不代表组件自己已 `setState`；
  /// 2. `_livePictureCache` 采用引用计数，同款 SVG 在前一条带卸载后立即被回收，
  ///    后续条带新挂载的 `Element` 仍会重新解码，不能因旧 `cacheKey` 跳过。
  ///
  /// 因此直接以该 `Element` 下是否已产出真正的矢量图 `RenderBox` 为就绪判据，
  /// 首次遇到时先等待其共享的 `BytesLoader.loadBytes` 消除 I/O 耗时，再结合单
  /// 实例超时上限与外层帧推进，直至目标 `Element` 真正完成矢量绘制或明确失败。
  Future<bool> _waitForSvgs(
    BuildContext rootContext, {
    required Duration timeout,
  }) async {
    final unready = <Element>[];
    void visit(Element element) {
      if (element.widget is SvgPicture &&
          !_abandonedSvgs.contains(element) &&
          !_hasRenderedVectorGraphic(element)) {
        unready.add(element);
      }
      element.visitChildren(visit);
    }

    (rootContext as Element).visitChildren(visit);
    if (unready.isEmpty) {
      return false;
    }

    final now = DateTime.now();
    final loadTasks = <Future<void>>[];
    final stillPending = <Element>[];

    for (final element in unready) {
      final deadline = _svgDeadlines.putIfAbsent(
        element,
        () => now.add(timeout),
      );
      final remaining = deadline.difference(now);
      if (remaining <= Duration.zero) {
        _abandonedSvgs.add(element);
        continue;
      }
      stillPending.add(element);
      if (_svgBytesAwaited.add(element)) {
        final svgWidget = element.widget as SvgPicture;
        loadTasks.add(
          _awaitSvgBytes(svgWidget.bytesLoader, element, timeout: remaining),
        );
      }
    }

    if (stillPending.isEmpty) {
      return false;
    }
    if (loadTasks.isNotEmpty) {
      await Future.wait<void>(loadTasks);
    }
    // 给 VectorGraphic._loadAssetBytes 的 decodeVectorGraphics + setState
    // 留出微任务轮次落定。
    for (var i = 0; i < 4; i++) {
      await Future<void>.microtask(() {});
      if (stillPending.every(
        (Element e) =>
            !e.mounted ||
            _abandonedSvgs.contains(e) ||
            _hasRenderedVectorGraphic(e) ||
            _hasDirtyDescendant(e),
      )) {
        break;
      }
    }

    var needsNextFrame = false;
    final after = DateTime.now();
    for (final element in stillPending) {
      if (!element.mounted) {
        continue;
      }
      if (_abandonedSvgs.contains(element)) {
        // 加载失败的 SVG 若带 errorBuilder 需一帧绘出错误态，仅触发一次。
        if (_hasDirtyDescendant(element)) {
          needsNextFrame = true;
        }
        continue;
      }
      if (_hasRenderedVectorGraphic(element)) {
        _svgDeadlines.remove(element);
        continue;
      }
      final deadline = _svgDeadlines[element];
      if (deadline != null && after.isAfter(deadline)) {
        _abandonedSvgs.add(element);
        continue;
      }
      needsNextFrame = true;
    }
    return needsNextFrame;
  }

  Future<void> _awaitSvgBytes(
    BytesLoader loader,
    Element element, {
    required Duration timeout,
  }) async {
    try {
      await loader.loadBytes(element).timeout(timeout);
    } on TimeoutException {
      _abandonedSvgs.add(element);
    } catch (_) {
      // 资源不存在或损坏：立即放弃该实例，避免空等完整超时。
      _abandonedSvgs.add(element);
    }
  }

  /// 判断 [svgElement] 内部的 `VectorGraphic` 是否已构建出真实的矢量绘制节点
  /// （`RenderPictureVectorGraphic` / `RenderVectorGraphic` / `RenderWebVectorGraphic`）。
  ///
  /// `VectorGraphic` 在解码完成前仅渲染 `SizedBox`（`RenderConstrainedBox`，
  /// 属于 `RenderProxyBox`）或占位；解码完成后才渲染叶子 `SingleChildRenderObjectWidget`
  /// 且其 `RenderBox` 直接继承自 `RenderBox` 而非 `RenderProxyBox`。结构判断不依赖
  /// 类名字符串，在混淆 release 包中同样可靠。
  static bool _hasRenderedVectorGraphic(Element svgElement) {
    var rendered = false;
    void visit(Element element) {
      if (rendered) {
        return;
      }
      final widget = element.widget;
      if (widget is SingleChildRenderObjectWidget && widget.child == null) {
        final ro = element.renderObject;
        if (ro is RenderBox && ro is! RenderProxyBox) {
          rendered = true;
          return;
        }
      }
      element.visitChildren(visit);
    }

    svgElement.visitChildren(visit);
    return rendered;
  }

  static bool _hasDirtyDescendant(Element root) {
    if (root.dirty) {
      return true;
    }
    var found = false;
    void visit(Element element) {
      if (found) {
        return;
      }
      if (element.dirty) {
        found = true;
        return;
      }
      element.visitChildren(visit);
    }

    root.visitChildren(visit);
    return found;
  }
}
