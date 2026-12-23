import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/app_platform.dart';
import '../../../core/services/settings_service.dart';
import '../../../core/services/system_share.dart';
import '../../../l10n/app_localizations.dart';
import '../../widgets/long_image/offscreen_long_image_capture.dart';
import '../models/diary_share_content.dart';
import '../models/diary_share_options.dart';
import '../models/diary_share_target.dart';
import '../sections/diary_share_sheet.dart';
import '../viewmodels/diary_share_messages.dart';
import 'diary_export_flow.dart';
import 'diary_long_image_delivery.dart';
import 'diary_preview_long_image_renderer.dart';
import 'diary_share_controller.dart';

/// 长图渲染函数签名（默认 [renderDiaryPreviewLongImage]，测试可注入假实现）。
typedef DiaryLongImageRenderer =
    Future<Uint8List> Function(
      BuildContext context, {
      required DiaryLongImageSnapshot snapshot,
    });

/// 预览页的分享与导出：分享面板（指定应用、系统分享、复制文字）、长图，以及
/// 经共用导出流程（`runDiaryExportFlow`）导出这一篇。
///
/// 输入：按需读取当前预览快照的 [readLongImageSnapshot]（预览页提供，阅读式
/// 编辑页传 null 以隐藏长图选项），以及每次调用时传入的 context 与日记。
/// 输出：页面要显示的加载遮罩与忙碌态（经 [ChangeNotifier] 通知，翻页器据此
/// 暂停翻页），结果提示经 [onHint] 给出。副作用：写临时文件，调起系统分享、
/// 目标应用与保存对话框。
///
/// 长图在全平台统一经离屏无滚动预览子树分带光栅化并流式编码为 PNG
/// （[renderDiaryPreviewLongImage]），不滚动也不修改用户正在阅读的页面，彻底
/// 避免逐屏滚动拼接线、图片未解码错位与 GPU 纹理上限限制。生成后的去处见
/// [DiaryLongImageDelivery]。
///
/// 同一时刻只运行一个动作，进行中再次触发直接忽略。分享与长图在本控制器的
/// 加载遮罩下执行：动作开始前先让遮罩真正绘制出来，并保证最短可见时长，避免
/// “闪现式”动画；导出流程自带根 Overlay 上的遮罩，这里只报告忙碌。调用方的
/// context 卸载后不再提示，也不再通知。
class DiaryPreviewExportController extends ChangeNotifier {
  DiaryPreviewExportController({
    this.readLongImageSnapshot,
    required this.onHint,
    this.longImageDelivery = const DiaryLongImageDelivery(),
    this.longImageRenderer = _defaultRenderLongImage,
  });

  /// 加载遮罩的最短可见时长（防闪，不是动画时长）。
  static const Duration _minLoadingVisible = Duration(milliseconds: 320);

  /// 读取当前预览页的长图渲染快照；为 null 时（阅读式编辑页：不提供长图）
  /// 分享面板不显示长图入口。
  final DiaryLongImageSnapshot? Function()? readLongImageSnapshot;

  /// 能不能生成整页长图。
  bool get supportsLongImage => readLongImageSnapshot != null;
  final ValueChanged<String> onHint;
  final DiaryLongImageDelivery longImageDelivery;
  final DiaryLongImageRenderer longImageRenderer;

  bool _showLoading = false;
  String _loadingLabel = '';
  bool _sharingImage = false;
  bool _exporting = false;
  bool _disposed = false;
  final DiaryShareController _share = DiaryShareController();

  /// 是否显示动作加载遮罩。
  bool get showLoading => _showLoading;
  String get loadingLabel => _loadingLabel;

  /// 正在执行任一动作（遮罩、长图生成或导出中）。
  bool get busy => _showLoading || _sharingImage || _exporting;

  static Future<Uint8List> _defaultRenderLongImage(
    BuildContext context, {
    required DiaryLongImageSnapshot snapshot,
  }) => renderDiaryPreviewLongImage(context, snapshot: snapshot);

  void _update(VoidCallback change) {
    change();
    if (!_disposed) {
      notifyListeners();
    }
  }

  /// 生成整页长图并交到 [destination]（分享面板里选了长图时调用）。
  Future<void> _shareLongImage(
    BuildContext context, {
    required DiaryLongImageDestination destination,
    required ShareAnchor? anchor,
  }) async {
    final readSnapshot = readLongImageSnapshot;
    if (_sharingImage || _showLoading || readSnapshot == null) {
      return;
    }
    final sharing = destination == DiaryLongImageDestination.share;
    await _runWithLoading(
      context,
      label: sharing ? context.l10n.autoT0114 : context.l10n.imageViewerSaving,
      action: () async {
        if (!context.mounted) return;
        final l10n = context.l10n;
        _update(() => _sharingImage = true);
        try {
          final snapshot = readSnapshot();
          if (snapshot == null) {
            throw Exception(l10n.autoT0111);
          }
          final imageBytes = await longImageRenderer(
            context,
            snapshot: snapshot,
          );
          // 导出耗时期间用户若退出或切换了预览页，直接中止，绝不在别的页面
          // 意外弹出系统分享面板、桌面另存为对话框或悄悄写入相册。
          if (!context.mounted) {
            return;
          }
          if (imageBytes.isEmpty) {
            throw Exception(l10n.autoT0111);
          }
          final message = await longImageDelivery.deliver(
            imageBytes,
            destination: destination,
            anchor: anchor,
            l10n: l10n,
          );
          if (message != null && context.mounted) {
            onHint(message);
          }
        } on LongImageCaptureCancelledException {
          return;
        } catch (error) {
          if (!context.mounted) {
            return;
          }
          onHint(
            sharing
                ? context.l10n.autoT0112(error.toString())
                : context.l10n.imageViewerSaveFailed(error.toString()),
          );
        } finally {
          if (context.mounted) {
            _update(() => _sharingImage = false);
          } else {
            _sharingImage = false;
          }
        }
      },
    );
  }

  /// 长图的去处：桌面一律另存为文件（长图不走系统分享，也没有相册）；手机上
  /// “存到相册”进相册，“分享为长图”交给系统分享。
  static DiaryLongImageDestination _longImageDestination(
    DiaryShareAction action,
  ) {
    if (AppPlatform.isDesktop) {
      return DiaryLongImageDestination.file;
    }
    return action == DiaryShareAction.saveLongImage
        ? DiaryLongImageDestination.gallery
        : DiaryLongImageDestination.share;
  }

  /// 打开分享面板，按用户的选择分享长图（手机上也可存到相册）、分享到指定
  /// 应用 / 系统分享、复制文字，或（没有系统分享的平台）把图片保存到文件。
  ///
  /// 已安装应用的检测与面板打开并行：检测完成前面板先显示系统分享与复制，
  /// 不让原生查询拖慢面板出现。内容开关在面板内每次改动即保存。
  Future<void> openShareSheet(
    BuildContext context, {
    required DiaryWithTags detail,
    required SettingsService settings,
  }) async {
    if (busy) {
      return;
    }
    final request = await showDiaryShareSheet(
      context,
      content: DiaryShareContent.fromDetail(detail),
      initialOptions: DiaryShareOptions.fromRaw(settings.diaryShareOptionsRaw),
      // 开关只是下次打开时的默认值，写入失败不打断本次分享。
      onOptionsChanged: (DiaryShareOptions options) => unawaited(
        settings
            .setDiaryShareOptionsRaw(options.toRaw())
            .catchError((Object _) {}),
      ),
      availableTargets: _share.availableTargets(),
      longImage: supportsLongImage,
    );
    if (!context.mounted || request == null) {
      return;
    }
    if (request.action == DiaryShareAction.longImage ||
        request.action == DiaryShareAction.saveLongImage) {
      await _shareLongImage(
        context,
        destination: _longImageDestination(request.action),
        anchor: request.anchor,
      );
      return;
    }
    if (request.action == DiaryShareAction.saveImages) {
      await _saveImages(context, request.images);
      return;
    }
    final l10n = context.l10n;
    await _runWithLoading(
      context,
      label: l10n.diaryShareInProgress,
      action: () async {
        try {
          if (!context.mounted) return;
          final target = request.target;
          final result = target == null
              ? await _share.copyText(request.text)
              : await _share.share(
                  target,
                  anchor: request.anchor,
                  text: request.text,
                  images: request.images,
                  chooserTitle: l10n.diaryShareTargetsSection,
                );
          final message = diaryShareResultMessage(l10n, result, target: target);
          if (context.mounted && message != null) {
            onHint(message);
          }
        } catch (error) {
          if (context.mounted) {
            onHint(l10n.diaryShareFailed(error.toString()));
          }
        }
      },
    );
  }

  /// 把勾选的图片保存到文件（代替系统分享）。对话框在遮罩下弹出，取消时
  /// 不提示；读不到的图片张数附在结果提示后。
  Future<void> _saveImages(BuildContext context, List<String> images) async {
    final l10n = context.l10n;
    await _runWithLoading(
      context,
      label: l10n.imageViewerSaving,
      action: () async {
        try {
          final result = await _share.saveImages(
            images,
            fileDialogTitle: l10n.desktopSaveImageDialogTitle,
            folderDialogTitle: l10n.diaryShareSaveImagesDialogTitle,
          );
          final path = result.path;
          final String? message;
          if (result.missing == images.length) {
            // 一张都读不到：没有弹出对话框。
            message = l10n.diaryShareNothingToShare;
          } else if (path == null) {
            // 用户取消了对话框。
            message = null;
          } else {
            message = <String>[
              result.saved == 1
                  ? l10n.desktopSavedTo(path)
                  : l10n.diaryShareImagesSaved(result.saved, path),
              if (result.missing > 0)
                l10n.diaryShareImagesMissing(result.missing),
            ].join('\n');
          }
          if (context.mounted && message != null) {
            onHint(message);
          }
        } catch (error) {
          if (context.mounted) {
            onHint(l10n.imageViewerSaveFailed(error.toString()));
          }
        }
      },
    );
  }

  /// 导出这一篇：格式选择、密码、生成与保存都在共用导出流程里。
  Future<void> exportDiary(
    BuildContext context,
    WidgetRef ref, {
    required DiaryWithTags detail,
  }) async {
    if (busy) {
      return;
    }
    _update(() => _exporting = true);
    try {
      await runDiaryExportFlow(
        context,
        ref,
        diaries: <DiaryWithTags>[detail],
        showHint: onHint,
      );
    } finally {
      if (context.mounted) {
        _update(() => _exporting = false);
      } else {
        _exporting = false;
      }
    }
  }

  /// 统一动作加载态：共享的遮罩 loading，限制最短可见时长，并在真正的重
  /// 任务前预留一帧，让动画先渲染出来。
  Future<void> _runWithLoading(
    BuildContext context, {
    required String label,
    required Future<void> Function() action,
  }) async {
    if (_showLoading) {
      return;
    }
    final startedAt = DateTime.now();
    if (context.mounted) {
      _update(() {
        _showLoading = true;
        _loadingLabel = label;
      });
    }

    // 先渲染 loading，再执行 IO/截图等重任务，避免动画“卡住不动”。
    // 等到包含遮罩的那一帧真正提交，而不是猜一个固定毫秒数。
    await WidgetsBinding.instance.endOfFrame;

    try {
      await action();
    } finally {
      if (context.mounted) {
        final elapsed = DateTime.now().difference(startedAt);
        if (elapsed < _minLoadingVisible) {
          await Future<void>.delayed(_minLoadingVisible - elapsed);
        }
      }
      if (context.mounted) {
        _update(() {
          _showLoading = false;
          _loadingLabel = '';
        });
      } else {
        _showLoading = false;
        _loadingLabel = '';
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
