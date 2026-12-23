import 'dart:ui' show FlutterView;

import 'package:flutter/widgets.dart';
import 'package:share_plus/share_plus.dart';

import 'app_platform.dart';

export 'package:share_plus/share_plus.dart' show XFile;

/// 在按钮回调里、收起菜单前取快照。只保留所属窗口和逻辑坐标，避免文件生成
/// 结束后再访问已销毁的面板或把正在退场的按钮位置当成弹出位置。
@immutable
class ShareAnchor {
  const ShareAnchor._(this._view, this._size, this._rect);

  final FlutterView _view;
  final Size _size;
  final Rect? _rect;

  static ShareAnchor? capture(BuildContext context) {
    if (!AppPlatform.isIOS || !context.mounted) return null;
    final view = View.maybeOf(context);
    if (view == null) return null;
    final box = context.findRenderObject();
    final rect = box is RenderBox && box.attached && box.hasSize
        ? MatrixUtils.transformRect(
            box.getTransformTo(null),
            Offset.zero & box.size,
          )
        : null;
    return ShareAnchor._(view, view.physicalSize / view.devicePixelRatio, rect);
  }

  Rect? _resolve() {
    // 多窗口不能取 views.first；原窗口已关闭或暂时没有面积时取消本次分享。
    if (!_view.platformDispatcher.views.any(
      (view) => view.viewId == _view.viewId,
    )) {
      return null;
    }
    final size = _view.physicalSize / _view.devicePixelRatio;
    if (!size.isFinite || size.isEmpty) return null;
    final window = Offset.zero & size;
    final rect = _rect;
    if (size == _size && rect != null && rect.isFinite) {
      final visible = rect.intersect(window);
      if (!visible.isEmpty && visible != window) return visible;
    }
    // 旋转、分屏、不可见或整页大小的来源没有可靠的按钮位置。iPad 的
    // popover 必须有非空 sourceRect，且需给面板留出可用空间。
    return Rect.fromCenter(
      center: window.center,
      width: 1,
      height: 1,
    ).intersect(window);
  }
}

/// 唯一的 share_plus 调用处。调用方照常决定平台门控、文件名、MIME 和文案。
abstract final class SystemShare {
  /// iOS 取消或窗口已失效时返回 false；其他平台沿用原来的交付语义。
  static Future<bool> send({
    required ShareAnchor? anchor,
    String? text,
    List<XFile> files = const <XFile>[],
  }) async {
    if (files.isEmpty && (text == null || text.isEmpty)) return false;
    final ios = AppPlatform.isIOS;
    final origin = ios ? anchor?._resolve() : null;
    if (ios && origin == null) return false;
    final result = files.isEmpty
        ? await Share.share(text!, sharePositionOrigin: origin)
        : await Share.shareXFiles(
            files,
            text: text,
            sharePositionOrigin: origin,
          );
    return !ios || result.status != ShareResultStatus.dismissed;
  }
}
