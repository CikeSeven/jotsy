import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../app/theme/expressive_motion.dart';
import '../../../../core/database/app_database.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../app_surface/models/app_surface_enums.dart';
import '../../../app_surface/widgets/app_page_background.dart';
import '../../../widgets/container_transform/container_transform_route.dart';
import '../../../widgets/container_transform/container_transform_source.dart';
import '../../../widgets/day_boundary_scope.dart';
import '../../../widgets/image_viewer_hero.dart';
import '../../models/diary_card_style/diary_card_style.dart';
import '../../models/time_capsule.dart';
import '../../pages/locked_diary_page.dart';
import '../../viewmodels/diary_card_resolved_style.dart';
import '../../viewmodels/diary_card_view_data.dart';
import '../diary_selection_surface.dart';
import 'diary_card_blocks.dart';
import 'diary_card_content.dart';
import 'diary_card_locked_content.dart';
import 'diary_card_selection_mark.dart';

/// 打开日记：整条数据 + 从封面抓取的共享元素画面 + 卡片展开成整页的起点
/// （后两者都可能为 null；拿到的一方负责释放，用不上时调用 `dispose`）。
typedef DiaryOpenCallback =
    void Function(
      DiaryWithTags diary,
      ImageViewerHero? coverHero,
      ContainerTransformOrigin? origin,
    );

/// 日记卡片作为容器展开来源的标签：返回时按日记 id 找回卡片（预览页翻到
/// 另一篇时找那一篇的卡片）。
Object diaryCardTransitionTag(String diaryId) => ('diary_card', diaryId);

/// 日记列表 / 瀑布流 / 搜索 / 归档 / 日历卡片视图共用的日记卡片。
///
/// 输入：日记数据、已解析的卡片样式 [resolved]、选择状态与交互回调；输出：
/// 卡片本身（表面、内容与点按反馈），不含列表项的进出动画与滑动归档
/// （由 `DiariesListSection` 包裹）。
///
/// 结构：`DiarySelectionSurface → ClipRRect → Stack[内容, 强调条, (选择标记
/// 浮层), 墨水层]`。水波纹与按压高亮叠在内容之上：画在内容下方透明
/// Material 上的墨水会被封面图、未解封胶囊的不透明主体盖住，按下去几乎看
/// 不到反馈。卡片内容不含可点击子控件，前景层不会吞掉其他交互；点击/长按
/// 语义仍并入 DiarySelectionSurface 的容器节点。
///
/// 交互：选择模式下点击切换选中；普通模式点击进入预览页（未解封胶囊进入
/// 封存页），页面从这张卡片展开（卡片包在 [ContainerTransformSource] 里，
/// 点按时量出位置交给路由）；长按强制选中。
///
/// 重建：输入（数据按值、样式按身份、选择状态、标签上限、留言数、高亮词）
/// 与上次相同、依赖的继承数据也没变时，直接交回上次建好的子树，Flutter
/// 跳过整张卡片的重建。列表在滚动中分页加载时整窗数据重发、页面重建，
/// 原先可见的十几张卡片每张都整棵重建，一帧能到十几毫秒；数据没变的卡片
/// 现在只走到这里。回调不参与比较：页面每次 build 可能传入新的闭包，卡片
/// 里的点按在触发时才从最新的组件上取回调（见 [_DiaryCardState]）。日期
/// 变了（跨天）或胶囊到了解封时间时同样重建，相对日期与封存状态不会停在
/// 旧值。
class DiaryCard extends StatefulWidget {
  const DiaryCard({
    super.key,
    required this.diary,
    required this.resolved,
    required this.selected,
    required this.isSelectionMode,
    required this.maxVisibleTags,
    required this.onOpenEditor,
    required this.onToggleSelection,
    this.enableCoverHero = true,
    this.opensLockedCapsulePage = true,
    this.onTapIntercept,
    this.commentCount = 0,
    this.highlightTerms = const <String>[],
  });

  /// 选择标记展开、列表项进出的过渡时长。
  static const Duration transitionDuration = ExpressiveMotion.medium;

  final DiaryWithTags diary;
  final DiaryCardResolvedStyle resolved;
  final bool selected;
  final bool isSelectionMode;
  final int maxVisibleTags;
  final DiaryOpenCallback onOpenEditor;
  final void Function(String noteId, bool forceSelect) onToggleSelection;

  /// 是否作为打开日记的转场来源：封面是预览页头图的共享元素，卡片本身是
  /// 展开成整页的起点（[ContainerTransformSource]）。设置页预览与宽窗口双栏
  /// （选中只在右栏阅读、不推入路由）里关闭，避免与真实列表的同名 Hero 冲突。
  final bool enableCoverHero;

  /// 点按未解封胶囊是否进入封存页；设置页预览的示例胶囊不是真实日记，
  /// 关闭后改为走 [onOpenEditor]。
  final bool opensLockedCapsulePage;

  /// 点按时最先调用；返回 true 表示已处理（如桌面上 Ctrl / Shift + 点按的
  /// 多选），卡片不再执行默认的点按动作。null 时与改版前一致。
  final bool Function(DiaryWithTags diary)? onTapIntercept;

  /// 这篇的留言条数（底栏的留言数，见 `DiaryCardMetaStyle.showComments`）；
  /// 留言功能关闭或没有留言时为 0。未解封的胶囊不画底栏，不显示它。
  final int commentCount;

  /// 搜索页的关键词：标题与摘要里的命中处高亮（见 `DiaryCardBlocks`）。
  /// 未解封的胶囊不显示正文，也不标出。
  final List<String> highlightTerms;

  @override
  State<DiaryCard> createState() => _DiaryCardState();

  /// 除回调外的输入是否与 [other] 相同（见类注释的“重建”）。
  bool _sameInputs(DiaryCard other) =>
      (identical(diary, other.diary) ||
          (diary.diary == other.diary.diary &&
              listEquals(diary.tags, other.diary.tags) &&
              listEquals(diary.notebooks, other.diary.notebooks))) &&
      identical(resolved, other.resolved) &&
      selected == other.selected &&
      isSelectionMode == other.isSelectionMode &&
      maxVisibleTags == other.maxVisibleTags &&
      enableCoverHero == other.enableCoverHero &&
      opensLockedCapsulePage == other.opensLockedCapsulePage &&
      (onTapIntercept == null) == (other.onTapIntercept == null) &&
      commentCount == other.commentCount &&
      listEquals(highlightTerms, other.highlightTerms);

  Widget _buildCard(BuildContext context, _DiaryCardState state) {
    final l10n = context.l10n;
    final entry = diary.diary;
    final diaryId = entry.diaryId;
    // metadata、摘要与封面按 (diaryId, updatedAt) 缓存，滚动重建不再重复解析。
    final viewData = DiaryCardViewData.of(entry);
    final capsuleState = TimeCapsuleState.fromFields(
      lockedAt: entry.capsuleLockedAt,
      unlockAt: entry.capsuleUnlockAt,
      now: DateTime.now(),
    );
    final isLockedCapsule = capsuleState.isLocked;
    final appearance = resolved.appearanceFor(
      pinned: entry.isPinned,
      locked: isLockedCapsule,
      moodEmoji: viewData.moodEmoji,
      tags: diary.tags,
    );
    // 封面所在的 context：点按卡片时从这里抓取已绘制的封面画面。未解封胶囊
    // 的模糊封面不参与共享元素。
    final coverAnchor = enableCoverHero ? ImageViewerHeroAnchor() : null;
    final style = resolved.style;
    final radius = resolved.cornerRadius;
    // 卡片封面：样式关闭“用正文第一张图当封面”时只认手动设置的封面。
    final cover = viewData.cardCover(firstImage: style.content.firstImageCover);

    Widget content;
    var markOverlay = false;
    if (isLockedCapsule) {
      content = DiaryCardLockedContent(
        diary: diary,
        // 未解封胶囊不套用内容类选项：没写标题时始终显示“无标题”，也不取
        // 正文第一行（封存期间不露出正文）。
        title: entry.title.trim().isEmpty ? l10n.autoT0033 : entry.title,
        previewCover: cover,
        capsuleState: capsuleState,
        resolved: resolved,
        appearance: appearance,
      );
    } else {
      final hasCover =
          cover != null &&
          resolved.modeStyle.coverPosition != DiaryCardCoverPosition.hidden;
      final metaPosition = resolved.metaPositionFor(hasCover: hasCover);
      final titleLine = DiaryCardBlocks.titleLine(
        style.content,
        title: entry.title,
        viewData: viewData,
        untitled: l10n.autoT0033,
      );
      final blocks = DiaryCardBlocks(
        diary: diary,
        viewData: viewData,
        title: titleLine,
        resolved: resolved,
        appearance: appearance,
        selected: selected,
        isSelectionMode: isSelectionMode,
        maxVisibleTags: maxVisibleTags,
        metaPosition: metaPosition,
        selectionMarkDuration: transitionDuration,
        commentCount: commentCount,
        highlightTerms: highlightTerms,
      );
      final indicators = blocks.buildIndicators(onCover: true);
      content = DiaryCardContent(
        diary: diary,
        viewData: viewData,
        cover: cover,
        resolved: resolved,
        appearance: appearance,
        blocks: blocks,
        coverAnchor: coverAnchor,
        coverIndicators:
            metaPosition == DiaryCardMetaPosition.cover && !indicators.isEmpty
            ? indicators
            : null,
      );
      markOverlay =
          DiaryCardBlocks.selectionMarkHost(
            hasTitle: titleLine != null,
            hasEyebrow: DiaryCardBlocks.hasEyebrowContent(
              style: style,
              pinned: entry.isPinned,
              hasIndicators: !blocks.buildIndicators().isEmpty,
              metaPosition: metaPosition,
            ),
          ) ==
          null;
    }

    final accentBar = style.surface.accentBar;
    final accentBarColor = appearance.accentBarColor;
    final card = DiarySelectionSurface(
      diaryId: diaryId,
      selected: selected,
      compact: resolved.compact,
      spec: appearance.surface,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Stack(
          children: <Widget>[
            content,
            if (accentBarColor != null && accentBar == DiaryCardAccentBar.start)
              PositionedDirectional(
                start: 0,
                top: 0,
                bottom: 0,
                width: style.surface.accentWidth,
                child: ColoredBox(color: accentBarColor),
              ),
            if (accentBarColor != null && accentBar == DiaryCardAccentBar.top)
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: style.surface.accentWidth,
                child: ColoredBox(color: accentBarColor),
              ),
            // 标题行与眉线都不显示时，选择标记以浮层贴在右上角。
            if (markOverlay)
              PositionedDirectional(
                top: resolved.paddingV + resolved.accentTopInset,
                end: resolved.paddingH,
                child: DiaryCardSelectionMark(
                  selected: selected,
                  isSelectionMode: isSelectionMode,
                  compact: resolved.compact,
                  selectedColor: appearance.accentColor,
                  unselectedColor: appearance.mutedColor,
                  duration: transitionDuration,
                ),
              ),
            Positioned.fill(
              // 点按处的 context 在展开来源之内，才能从这里量出卡片。
              child: Builder(
                builder: (BuildContext tapContext) => Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    borderRadius: radius > 0
                        ? BorderRadius.circular(radius)
                        : null,
                    onTap: () {
                      final latest = state.widget;
                      if (latest.onTapIntercept?.call(latest.diary) ?? false) {
                        return;
                      }
                      if (isSelectionMode) {
                        latest.onToggleSelection(diaryId, false);
                        return;
                      }
                      final origin = enableCoverHero
                          ? ContainerTransformSource.capture(tapContext)
                          : null;
                      if (isLockedCapsule && opensLockedCapsulePage) {
                        Widget page(BuildContext context) => LockedDiaryPage(
                          diaryId: diaryId,
                          initialDetail: diary,
                        );
                        Navigator.of(context).push(
                          origin == null
                              ? MaterialPageRoute<void>(builder: page)
                              : ContainerTransformPageRoute<void>(
                                  builder: page,
                                  origin: origin,
                                  backdrop: const AppPageBackgroundFill(
                                    area: AppBackgroundArea.preview,
                                  ),
                                ),
                        );
                        return;
                      }
                      latest.onOpenEditor(
                        latest.diary,
                        coverAnchor?.capture(tag: diaryCoverHeroTag(diaryId)),
                        origin,
                      );
                    },
                    onLongPress: () {
                      // Android 上 InkWell 已经通过 Feedback.forLongPress
                      // 震动；iOS 不会，补一次以确认进入多选。
                      if (Theme.of(context).platform == TargetPlatform.iOS) {
                        unawaited(HapticFeedback.mediumImpact());
                      }
                      state.widget.onToggleSelection(diaryId, true);
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (!enableCoverHero) {
      return card;
    }
    return ContainerTransformSource(
      tag: diaryCardTransitionTag(diaryId),
      borderRadius: radius,
      shadows: appearance.surface.shadows,
      child: card,
    );
  }
}

class _DiaryCardState extends State<DiaryCard> {
  Widget? _built;

  /// 建出 [_built] 时的日期（年月日）与胶囊封存状态：跨天或到了解封时间
  /// 要重建，相对日期与封存外观随之更新。
  int _builtDay = 0;
  bool _builtLocked = false;

  bool _lockedAt(DateTime now) => TimeCapsuleState.fromFields(
    lockedAt: widget.diary.diary.capsuleLockedAt,
    unlockAt: widget.diary.diary.capsuleUnlockAt,
    now: now,
  ).isLocked;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 依赖的继承数据（语言、主题、页面背景等）变了：上次的子树作废。
    _built = null;
  }

  @override
  void didUpdateWidget(covariant DiaryCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget._sameInputs(oldWidget)) {
      _built = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final boundary = DiaryDayBoundaryScope.of(context);
    final now = DateTime.now();
    final day = boundary.dayKeyOf(now);
    final locked = _lockedAt(now);
    final built = _built;
    if (built != null && day == _builtDay && locked == _builtLocked) {
      return built;
    }
    _builtDay = day;
    _builtLocked = locked;
    return _built = widget._buildCard(context, this);
  }
}
