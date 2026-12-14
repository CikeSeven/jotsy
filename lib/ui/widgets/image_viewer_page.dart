import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/app/theme/expressive_motion.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/models/diary_share_target.dart';
import 'package:node_diary/ui/home/widgets/home_hint_visibility_scope.dart';
import 'package:node_diary/ui/widgets/action_loading_overlay.dart';
import 'package:node_diary/ui/widgets/app_top_bar.dart';
import 'package:node_diary/ui/widgets/delayed_loading_gate.dart';
import 'package:node_diary/ui/widgets/desktop_page_arrows.dart';
import 'package:node_diary/ui/widgets/image_viewer_actions_sheet.dart';
import 'package:node_diary/ui/widgets/image_viewer_export_controller.dart';
import 'package:node_diary/ui/widgets/image_viewer_hero.dart';
import 'package:node_diary/ui/widgets/image_viewer_image_page.dart';
import 'package:node_diary/ui/widgets/image_viewer_page_counter.dart';
import 'package:node_diary/ui/widgets/live_photo/live_photo_badge.dart';
import 'package:node_diary/ui/widgets/live_photo/live_photo_playback_controller.dart';
import 'package:node_diary/ui/widgets/swipe_dismiss_viewer.dart';

/// 通用图片查看项。
class ImageViewerItem {
  const ImageViewerItem({required this.source, this.diaryId});

  final String source;

  /// 图片所在日记的业务 id；与 [openImageViewer] 的 `onOpenDiary` 同时给出时，
  /// 长按面板才有“打开日记”。
  final String? diaryId;
}

/// 看图页长按“打开日记”的处理：调用时看图页仍在路由栈上，入口把预览页叠在
/// 它之上，返回时回到刚才那张图。
typedef ImageViewerOpenDiary = void Function(String diaryId);

/// 打开看图页。
///
/// 专用路由：不透明度为 false（下拉关闭时能看到下层页面）、整页淡入淡出，时长
/// 走 standard，减少动画时直接切换。[hero] 描述初始页的共享元素飞入（见
/// [ImageViewerHero.capture]），所有权随之转交看图页；为 null 时只做淡入。
/// [onOpenDiary] 只由“日记不在下层”的入口（如探索页媒体画廊）提供：从预览页
/// 或编辑页看图时，图片所在的日记就在下面，不需要再打开一次。
Future<void> openImageViewer(
  BuildContext context, {
  required List<ImageViewerItem> items,
  required int initialIndex,
  ImageViewerHero? hero,
  ImageViewerOpenDiary? onOpenDiary,
}) {
  final duration = ExpressiveMotion.duration(
    context,
    ExpressiveMotion.standard,
  );
  return Navigator.of(context).push<void>(
    PageRouteBuilder<void>(
      opaque: false,
      transitionDuration: duration,
      reverseTransitionDuration: duration,
      pageBuilder: (context, animation, secondaryAnimation) => ImageViewerPage(
        items: items,
        initialIndex: initialIndex,
        initialHero: hero,
        onOpenDiary: onOpenDiary,
      ),
      transitionsBuilder: (context, animation, secondaryAnimation, child) =>
          FadeTransition(
            opacity: animation.drive(
              CurveTween(curve: ExpressiveMotion.effects),
            ),
            child: child,
          ),
    ),
  );
}

/// 通用图片浏览页。
///
/// 职责边界：
/// - 负责“全屏浏览 + 左右切图 + 双击 / 捏合缩放 + 下拉关闭 + 索引展示 +
///   实况长按播放 + 操作面板”；当前页放大或正在播放实况时禁用左右翻页与
///   下拉关闭；长图按屏宽从顶部开始竖向滚动（见 [ImageViewerImagePage]）；
/// - 普通图片长按或点顶栏 ⋮ 弹出操作面板（[showImageViewerActionsSheet]）；
///   实况照片长按播放动态视频（松手淡回静态图），操作面板经顶栏 ⋮ 打开，
///   左上角浮层显示实况胶囊与声音开关（点击胶囊亦可播放一次）；
/// - 初始页可携带共享元素（[initialHero]）：从缩略图 / 正文图连续展开，
///   返回时飞回原处；翻到其他页后返回只做淡出；
/// - 桌面上指针悬停时左右边缘淡入上一张 / 下一张按钮，←/→（PageUp/PageDown）
///   翻页、Esc 关闭（[DesktopPageArrows] / [DesktopPageKeys]）；
/// - 保存 / 分享的流程编排在 [ImageViewerExportController]，本页只负责触发、
///   loading 遮罩与结果提示。
class ImageViewerPage extends StatefulWidget {
  const ImageViewerPage({
    super.key,
    required this.items,
    required this.initialIndex,
    this.initialHero,
    this.onOpenDiary,
    this.livePhotoPlayerFactory,
  });

  final List<ImageViewerItem> items;
  final int initialIndex;

  /// 初始页的共享元素；本页负责在销毁时释放其占位画面。
  final ImageViewerHero? initialHero;

  /// 操作面板“打开日记”的处理；null 时面板不显示这一项。
  final ImageViewerOpenDiary? onOpenDiary;

  /// 测试用实况视频播放器工厂。
  final LivePhotoVideoPlayerFactory? livePhotoPlayerFactory;

  @override
  State<ImageViewerPage> createState() => _ImageViewerPageState();
}

class _ImageViewerPageState extends State<ImageViewerPage> {
  late final PageController _pageController;
  late int _activeIndex;

  /// 规范化后的初始页，共享元素只属于这一页。
  late final int _initialPage;

  final ImageViewerExportController _export = ImageViewerExportController();

  /// 已安装分享应用的检测：打开看图页时就开始，打开面板时通常早已完成。
  late final Future<Set<DiaryShareTarget>> _installedTargets;
  Set<DiaryShareTarget>? _resolvedTargets;

  /// 当前页是否处于放大态；放大时 PageView 不再响应水平拖动。
  bool _pageZoomed = false;

  /// 当前页实况是否正在播放；播放中禁用翻页与下拉关闭。
  bool _livePlaying = false;

  /// 处于长图模式的页：竖向拖动用于滚动，停在这些页时关闭下拉关闭。
  final Set<int> _tallPages = <int>{};

  /// 已挂载页的实况控制器（按页下标索引），供左上角实况胶囊与声音开关绑定。
  final Map<int, LivePhotoPlaybackController> _liveControllers =
      <int, LivePhotoPlaybackController>{};
  LivePhotoPlaybackController? _observedLiveController;

  @override
  void initState() {
    super.initState();
    _activeIndex = _normalizeInitialIndex();
    _initialPage = _activeIndex;
    _pageController = PageController(initialPage: _activeIndex);
    _export.addListener(_handleExportChanged);
    _installedTargets = _export.availableTargets();
    unawaited(
      _installedTargets.then<void>(
        (Set<DiaryShareTarget> targets) => _resolvedTargets = targets,
        onError: (Object _) {},
      ),
    );
  }

  @override
  void dispose() {
    _detachObservedLiveController();
    _liveControllers.clear();
    _pageController.dispose();
    _export
      ..removeListener(_handleExportChanged)
      ..dispose();
    widget.initialHero?.dispose();
    super.dispose();
  }

  LivePhotoPlaybackController? get _activeLiveController =>
      _liveControllers[_activeIndex];

  void _syncObservedLiveController() {
    final next = _activeLiveController;
    if (identical(next, _observedLiveController)) return;
    _observedLiveController?.removeListener(_handleLiveControllerChanged);
    _observedLiveController = next;
    next?.addListener(_handleLiveControllerChanged);
    final playing = next?.isActive ?? false;
    if (playing != _livePlaying && mounted) {
      setState(() => _livePlaying = playing);
    } else {
      _livePlaying = playing;
    }
  }

  void _detachObservedLiveController() {
    _observedLiveController?.removeListener(_handleLiveControllerChanged);
    _observedLiveController = null;
  }

  void _handleLiveControllerChanged() {
    if (!mounted) return;
    final playing = _observedLiveController?.isActive ?? false;
    if (playing != _livePlaying) {
      setState(() => _livePlaying = playing);
    }
  }

  void _handlePageLiveController(
    int index,
    LivePhotoPlaybackController? controller,
  ) {
    if (!mounted) return;
    final changed = controller == null
        ? _liveControllers.remove(index) != null
        : !identical(_liveControllers[index], controller);
    if (controller != null) {
      _liveControllers[index] = controller;
    }
    if (index == _activeIndex) {
      _syncObservedLiveController();
      if (changed) setState(() {});
    }
  }

  void _handlePageLiveControllerDisposed(
    int index,
    LivePhotoPlaybackController controller,
  ) {
    if (identical(_liveControllers[index], controller)) {
      _liveControllers.remove(index);
    }
    if (identical(_observedLiveController, controller)) {
      _detachObservedLiveController();
    }
  }

  Future<void> _tapLiveBadge() async {
    final controller = _activeLiveController;
    if (_export.isBusy || controller == null) return;
    if (controller.isActive) {
      await controller.stop(releasePlayer: false);
      return;
    }
    unawaited(HapticFeedback.lightImpact());
    final ok = await controller.play(holdMode: false);
    if (!ok && mounted) {
      _showHintIfAny(context.l10n.livePhotoPlaybackFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    final total = widget.items.length;
    final hasImages = total > 0;
    final titleStyle = Theme.of(context).textTheme.titleMedium?.copyWith(
      color: colorScheme.onSurface,
      fontWeight: FontWeight.w600,
    );
    final appBar = AppTopBar(
      backgroundColor: colorScheme.surface,
      foregroundColor: colorScheme.onSurface,
      leading: IconButton(
        tooltip: context.l10n.commonBack,
        onPressed: () => Navigator.of(context).pop(),
        icon: const FaIcon(FontAwesomeIcons.angleLeft, size: 18),
      ),
      title: hasImages
          ? ImageViewerPageCounter(
              index: _activeIndex,
              total: total,
              style: titleStyle,
            )
          : Text(l10n.autoT0052, style: titleStyle),
      centerTitle: true,
      actions: hasImages
          ? <Widget>[
              IconButton(
                tooltip: l10n.imageViewerMoreActions,
                onPressed: _export.isBusy
                    ? null
                    : () => unawaited(_openActions(_activeIndex)),
                icon: const FaIcon(FontAwesomeIcons.ellipsisVertical, size: 18),
              ),
              const SizedBox(width: 4),
            ]
          : null,
    );
    final lockPaging = _pageZoomed || _livePlaying;
    final pages = hasImages
        ? PageView.builder(
            controller: _pageController,
            physics: lockPaging ? const NeverScrollableScrollPhysics() : null,
            itemCount: total,
            onPageChanged: (index) {
              unawaited(
                LivePhotoPlaybackController.stopActive(releasePlayer: true),
              );
              setState(() {
                _activeIndex = index;
                _pageZoomed = false;
                _livePlaying = false;
              });
              _syncObservedLiveController();
            },
            itemBuilder: (context, index) => _buildImagePage(index),
          )
        : Center(
            child: Text(
              l10n.autoT0053,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          );

    final content = hasImages
        ? DesktopPageArrows(
            previousTooltip: l10n.imageViewerPrevious,
            nextTooltip: l10n.imageViewerNext,
            onPrevious: !lockPaging && _activeIndex > 0
                ? () => _goTo(_activeIndex - 1)
                : null,
            onNext: !lockPaging && _activeIndex < total - 1
                ? () => _goTo(_activeIndex + 1)
                : null,
            child: pages,
          )
        : pages;
    return DesktopPageKeys(
      onPrevious: hasImages ? () => _goTo(_activeIndex - 1) : null,
      onNext: hasImages ? () => _goTo(_activeIndex + 1) : null,
      onEscape: () => Navigator.of(context).maybePop(),
      child: _buildDismissible(context, hasImages, content, appBar),
    );
  }

  Widget _buildDismissible(
    BuildContext context,
    bool hasImages,
    Widget pages,
    PreferredSizeWidget appBar,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final activeLive = _activeLiveController;
    final canMuteInline = activeLive?.supportsInlinePlayback ?? false;
    return SwipeDismissViewer(
      enabled:
          hasImages &&
          !_pageZoomed &&
          !_livePlaying &&
          !_tallPages.contains(_activeIndex),
      onDismiss: () => Navigator.of(context).pop(),
      child: pages,
      builder: (BuildContext context, double chromeOpacity, Widget content) {
        return ColoredBox(
          color: colorScheme.surface.withValues(alpha: chromeOpacity),
          child: Scaffold(
            backgroundColor: Colors.transparent,
            appBar: PreferredSize(
              preferredSize: appBar.preferredSize,
              child: Opacity(opacity: chromeOpacity, child: appBar),
            ),
            body: Stack(
              children: <Widget>[
                Positioned.fill(child: content),
                if (activeLive != null)
                  PositionedDirectional(
                    start: 16,
                    top: 12,
                    child: Opacity(
                      opacity: chromeOpacity,
                      child: ListenableBuilder(
                        listenable: activeLive,
                        builder: (BuildContext context, Widget? _) => Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            LivePhotoBadge(
                              playing: activeLive.isActive,
                              onTap: _export.isBusy
                                  ? null
                                  : () => unawaited(_tapLiveBadge()),
                            ),
                            if (canMuteInline) ...<Widget>[
                              const SizedBox(width: 6),
                              LivePhotoMuteButton(
                                muted: activeLive.muted,
                                onTap: () => unawaited(activeLive.toggleMute()),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                Positioned.fill(
                  child: ActionLoadingOverlay(
                    visible: _export.isBusy,
                    label: _export.busyLabel,
                    revealDelay: DelayedLoadingGate.defaultDelay,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _goTo(int index) {
    if (_export.isBusy ||
        _pageZoomed ||
        _livePlaying ||
        index < 0 ||
        index >= widget.items.length ||
        !_pageController.hasClients) {
      return;
    }
    final duration = ExpressiveMotion.duration(
      context,
      ExpressiveMotion.medium,
    );
    if (duration == Duration.zero) {
      _pageController.jumpToPage(index);
      return;
    }
    unawaited(
      _pageController.animateToPage(
        index,
        duration: duration,
        curve: ExpressiveMotion.spatial,
      ),
    );
  }

  int _normalizeInitialIndex() {
    final max = widget.items.length - 1;
    if (max < 0) return 0;
    if (widget.initialIndex < 0) return 0;
    if (widget.initialIndex > max) return max;
    return widget.initialIndex;
  }

  void _handleExportChanged() => setState(() {});

  void _handleLongPress(int index) {
    if (_export.isBusy) return;
    unawaited(Feedback.forLongPress(context));
    if (Theme.of(context).platform == TargetPlatform.iOS) {
      unawaited(HapticFeedback.mediumImpact());
    }
    unawaited(_openActions(index));
  }

  Future<void> _openActions(int index) async {
    if (_export.isBusy || index < 0 || index >= widget.items.length) return;
    unawaited(LivePhotoPlaybackController.stopActive(releasePlayer: false));
    final item = widget.items[index];
    final diaryId = item.diaryId;
    final onOpenDiary = widget.onOpenDiary;
    final action = await showImageViewerActionsSheet(
      context,
      installedTargets: _installedTargets,
      initialTargets: _resolvedTargets,
      canOpenDiary: diaryId != null && onOpenDiary != null,
    );
    if (!mounted || action == null) return;
    final l10n = context.l10n;
    switch (action) {
      case ImageViewerShareAction(:final target):
        _showHintIfAny(
          await _export.shareTo(
            target,
            item.source,
            l10n,
            anchor: action.anchor,
          ),
        );
      case ImageViewerSaveAction():
        _showHintIfAny(await _export.saveToGallery(item.source, l10n));
      case ImageViewerOpenDiaryAction():
        onOpenDiary?.call(diaryId!);
    }
  }

  void _handleZoomChanged(bool zoomed) {
    if (zoomed == _pageZoomed || !mounted) return;
    setState(() => _pageZoomed = zoomed);
  }

  void _showHintIfAny(String? message) {
    if (message == null || !mounted) return;
    HomeHintVisibilityScope.showTrackedSnackBar(
      context: context,
      snackBar: SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _handleTallChanged(int index, bool tall) {
    if (!mounted || _tallPages.contains(index) == tall) return;
    setState(() {
      if (tall) {
        _tallPages.add(index);
      } else {
        _tallPages.remove(index);
      }
    });
  }

  Widget _buildImagePage(int index) {
    return ImageViewerImagePage(
      source: widget.items[index].source,
      hero: index == _initialPage ? widget.initialHero : null,
      active: index == _activeIndex,
      busy: _export.isBusy,
      onZoomChanged: _handleZoomChanged,
      onTallChanged: (tall) => _handleTallChanged(index, tall),
      onNonLiveLongPress: () => _handleLongPress(index),
      onLiveControllerChanged: (controller) =>
          _handlePageLiveController(index, controller),
      onLiveControllerDisposed: (controller) =>
          _handlePageLiveControllerDisposed(index, controller),
      onLivePlaybackFailed: () =>
          _showHintIfAny(context.l10n.livePhotoPlaybackFailed),
      livePhotoPlayerFactory: widget.livePhotoPlayerFactory,
    );
  }
}
