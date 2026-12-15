import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/app_platform.dart';
import '../controllers/diary_list_switch_motion.dart';
import '../controllers/diary_pointer_selection.dart';
import '../models/diary_card_style/diary_card_style.dart';
import '../models/diary_mood_palette.dart';
import '../viewmodels/diary_card_resolved_style.dart';
import '../widgets/diaries_empty_state.dart';
import '../widgets/diary_card/diary_card.dart';
import '../widgets/diary_card/diary_card_context_menu.dart';
import '../widgets/diary_card/diary_card_reading_ring.dart';
import '../widgets/diary_list_change_host.dart';
import '../widgets/diary_list_switch_reveal.dart';
import '../widgets/diary_swipe_action_item.dart';
import '../widgets/diary_waterfall_sliver.dart';
import 'diary_head_section.dart';
import '../../widgets/expressive_entrance.dart';
import '../../widgets/launch_reveal.dart';
import '../../../app/theme/expressive_motion.dart';
import '../../widgets/container_transform/morph_live_target.dart';
import '../../widgets/list_item_presence.dart';
import '../../widgets/list_make_room.dart';
import '../controllers/diary_create_morph.dart';
import '../../widgets/glass/glass_reveal.dart';
import '../../app_surface/widgets/app_page_backdrop.dart';

export '../widgets/diary_card/diary_card.dart'
    show DiaryOpenCallback, diaryCardTransitionTag;
export '../widgets/diary_card/diary_card_context_menu.dart'
    show DiaryCardMenuActions;
export '../controllers/diary_pointer_selection.dart' show DiarySelectionAnchor;

/// 日记页主列表区块。
///
/// 仅负责输出“日记内容本身”的 sliver（列表或瀑布流的排布、卡片间距、进出
/// 动画与滑动归档），不再承载顶部标签条或独立滚动容器。单张卡片的外观由
/// [DiaryCard] 按 [cardStyle] 绘制；样式每次 build 只解析一次
/// （[DiaryCardResolvedStyle]），卡片只做查表。
///
/// 玻璃卡片（`DiaryCardSurfaceStyle.isGlass`）不能放进 Opacity /
/// FadeTransition（背景模糊采不到页面，见 [GlassReveal]）：本区块里的启动
/// 编排与进出场在玻璃时改用 [GlassReveal]，宿主的整列表切换动效经
/// [switchMotion] 交进来逐项处理。实色卡片的结构与改版前相同。
class DiariesListSection extends StatelessWidget {
  /// 单条日记项进入/退出列表时的过渡时长。日记页的隐藏/出现计时器复用
  /// 同一常量，保证动画结束与状态收尾同步。
  static const Duration itemTransitionDuration = ExpressiveMotion.medium;

  const DiariesListSection({
    super.key,
    required this.diaries,
    required this.layoutMode,
    required this.selectedDiaryIds,
    required this.isSelectionMode,
    required this.maxVisibleTags,
    this.pendingHideDiaryIds = const <String>{},
    this.appearingDiaryIds = const <String>{},
    this.hiddenDiaryIds = const <String>{},
    this.animateChanges = false,
    this.makeRoom,
    required this.onOpenEditor,
    required this.onToggleSelection,
    this.onArchiveDiary,
    this.swipeActionIcon = FontAwesomeIcons.boxArchive,
    this.swipeActionBackgroundColor,
    this.swipeActionIconColor,
    this.isSearchResultEmpty = false,
    this.emptyState,
    this.cardStyle = DiaryCardStyle.defaults,
    this.moodPalette,
    this.enableCoverHero = true,
    this.opensLockedCapsulePage = true,
    this.sectionHeaderBuilder,
    this.availableWidth,
    this.minWaterfallColumns = 0,
    this.readingRing = false,
    this.readingDiaryId,
    this.readingCardLocator,
    this.menuActions,
    this.selectionAnchor,
    this.switchMotion,
    this.commentCounts = const <String, int>{},
    this.belowCardBuilder,
    this.highlightTerms = const <String>[],
  });

  /// 视图层已过滤/排序后的日记数据。
  final List<DiaryWithTags> diaries;

  /// 每篇的留言条数（键为日记业务 id）：卡片底栏的留言数。调用方读
  /// `diaryCommentCountsProvider`（留言功能关闭时为空表）；本区块不读
  /// provider，测试与设置页预览可以直接传入。
  final Map<String, int> commentCounts;

  /// 卡片下方的附加内容（搜索页“只命中留言”时那条命中的留言）；返回 null
  /// 表示这篇没有。附加内容与卡片一起进出场、一起左滑。
  final Widget? Function(BuildContext context, DiaryWithTags diary)?
  belowCardBuilder;

  /// 搜索页的关键词（已经 `splitSearchTerms` 拆好）：卡片标题与摘要里的命中
  /// 处高亮，命中在摘要开头之后时摘要从命中处前开窗。其余列表为空，卡片
  /// 与改版前一致。
  final List<String> highlightTerms;

  /// 列表布局模式：列表 or 瀑布流。
  final DiaryLayoutMode layoutMode;

  /// 当前被选中的日记 ID 集合。
  final Set<String> selectedDiaryIds;
  final bool isSelectionMode;

  /// 页面装配层传入的已规范化标签显示上限。
  final int maxVisibleTags;

  /// 标记“正在收起隐藏”的日记项集合。
  final Set<String> pendingHideDiaryIds;

  /// 标记“正在出现动画”的日记项集合。
  final Set<String> appearingDiaryIds;

  /// 宿主刻意直接拿掉的日记（如左滑后已自己收起、回滚时要立刻消失、新建
  /// 日记等上层页面退场时先压住）：从列表里消失时不留退场项。只在
  /// [animateChanges] 时有用。
  final Set<String> hiddenDiaryIds;

  /// 列表就在眼前换数据时（增删、换位、改高）是否演变化动效（见
  /// [DiaryListChangeHost]）：日记页与归档页开启；搜索结果、日历、设置预览
  /// 这类整块替换或静态的列表关闭。同一列表里不应切换。
  final bool animateChanges;

  /// 列表的让位控制器（见 [MakeRoomController]）：日记页传入，新建日记落进
  /// 列表时也用它。null 且 [animateChanges] 时由区块自己建一个；都没有时
  /// 不包。结构随它是否为 null 固定，同一页面里不会切换。
  final MakeRoomController? makeRoom;

  /// 普通模式点击卡片：传入整条数据（预览页可直接用它渲染首帧）与从封面抓取
  /// 的画面（预览页头图以它为共享元素落点，无封面或减少动画时为 null）。
  final DiaryOpenCallback onOpenEditor;
  final void Function(String noteId, bool forceSelect) onToggleSelection;
  final ValueChanged<String>? onArchiveDiary;
  final FaIconData swipeActionIcon;
  final Color? swipeActionBackgroundColor;
  final Color? swipeActionIconColor;

  /// 空列表时是否处于“搜索结果为空”语义。
  final bool isSearchResultEmpty;

  /// 自定义空状态（如日记本里的“这本还空着”）；null 时用默认空状态。
  final Widget? emptyState;

  /// 用户的卡片样式；默认即改版前的经典外观。
  final DiaryCardStyle cardStyle;

  /// 心情色板：卡片按“心情色”着色或画心情块时由心情取色；null 为默认心情
  /// 符号与内置色。
  final DiaryMoodPalette? moodPalette;

  /// 封面是否作为预览页头图的共享元素来源（设置页预览关闭）。
  final bool enableCoverHero;

  /// 点按未解封胶囊是否进入封存页（设置页预览关闭）。
  final bool opensLockedCapsulePage;

  /// 列表布局里第 index 篇卡片上方的分组标题（如日记本书序的章节分隔行），
  /// 返回 null 表示这篇上方没有。只在列表布局生效，瀑布流忽略；默认 null，
  /// 其他列表（归档、搜索、全部日记）不受影响。
  final Widget? Function(BuildContext context, int index)? sectionHeaderBuilder;

  /// 本区块实际可用的宽度（含卡片左右边距），卡片样式按它解析。由调用方在
  /// 滚动视图之外量好传入（`LayoutBuilder`），不在这里用 `SliverLayoutBuilder`：
  /// 后者的约束含滚动偏移，每个滚动帧都会重跑。null 时取屏宽，适用于铺满
  /// 整个窗口宽度的列表。
  final double? availableWidth;

  /// 瀑布流至少的列数（宽窗口按宽度加列）；0 表示只用卡片样式里的列数。
  final int minWaterfallColumns;

  /// 卡片是否带“正在阅读”环（宽窗口日记页双栏时）；为 false 时卡片结构
  /// 与改版前一致。
  final bool readingRing;

  /// 正在右栏阅读的日记 id：这张卡片显示阅读环（与多选的勾选互不影响）。
  final String? readingDiaryId;

  /// 正在阅读的卡片把位置记在这里，页面据此把它滚进视口。
  final DiaryReadingCardLocator? readingCardLocator;

  /// 桌面上卡片右键菜单的动作（见 [DiaryCardContextMenu]）；null 时不提供
  /// 右键菜单（日历、设置页预览）。手机上忽略。
  final DiaryCardMenuActions? menuActions;

  /// 桌面上 Ctrl / ⌘ + 点按切换勾选、Shift + 点按选范围（见
  /// [handleDiaryModifierTap]）的范围起点；null 时不支持修饰键多选（搜索、
  /// 日历这类没有多选的列表）。手机上忽略。
  final DiarySelectionAnchor? selectionAnchor;

  /// 列表整体切换（日记页的标签筛选、排序、布局与日记本范围）的退场 /
  /// 级联入场，由宿主交进来。非 null 时每一项经 [DiaryListSwitchReveal]
  /// 按下标错峰进出：卡片按是否为玻璃决定怎么淡入，分组标题与空态按实色
  /// 处理，同一篇里的两块位移一致。null（默认，其他列表）时不加任何包装。
  final DiaryListSwitchMotion? switchMotion;

  bool get _glass => cardStyle.surface.isGlass;

  /// 让第 [index] 项里一块不含玻璃的内容（分组标题、空态）随列表切换进出。
  Widget _revealPlain(int index, Widget child) {
    final motion = switchMotion;
    return motion == null
        ? child
        : DiaryListSwitchReveal(motion: motion, index: index, child: child);
  }

  /// 让第 [index] 项的卡片随列表切换进出：玻璃不进透明度层。
  Widget _revealItem(int index, Widget child) {
    final motion = switchMotion;
    if (motion == null) {
      return child;
    }
    return DiaryListSwitchReveal(
      motion: motion,
      index: index,
      glass: _glass,
      child: child,
    );
  }

  /// 启动编排：实色照旧整块 Opacity；玻璃改用不套 Opacity 的
  /// [LaunchReveal.builder]，透明度经 [GlassReveal] 交给卡片表面。玻璃时
  /// 列表项里的分组标题不在玻璃之内、会随编排硬切——启动时首页总是停在
  /// 全部日记（没有分组标题），实际不会出现。
  Widget _launchReveal(int index, Widget child) {
    final slot = LaunchRevealSlot.content(index);
    if (!_glass) {
      return LaunchReveal(slot: slot, child: child);
    }
    return LaunchReveal.builder(
      slot: slot,
      builder: (BuildContext context, double opacity, Widget? child) =>
          GlassReveal(progress: opacity, child: child!),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!animateChanges) {
      return _buildList(
        context,
        DiaryListChangeFrame(items: diaries, makeRoom: makeRoom),
      );
    }
    return DiaryListChangeHost(
      diaries: diaries,
      duration: itemTransitionDuration,
      pendingHideDiaryIds: pendingHideDiaryIds,
      appearingDiaryIds: appearingDiaryIds,
      hiddenDiaryIds: hiddenDiaryIds,
      makeRoom: makeRoom,
      switchMotion: switchMotion,
      builder: _buildList,
    );
  }

  /// 按 [frame]（实际要排版的列表与本区块加的进出场标记，见
  /// [DiaryListChangeHost]）构建列表。
  Widget _buildList(BuildContext context, DiaryListChangeFrame frame) {
    final items = frame.items;
    // 空态：根据是否搜索场景展示不同文案。不垫底色：直接画在页面背景上，
    // 玻璃 / 背景图时不出现一块实色（经典无背景时页面底色本就是 surface）。
    if (items.isEmpty) {
      return SliverToBoxAdapter(
        child: _revealPlain(
          0,
          LaunchReveal(
            slot: LaunchRevealSlot.content(0),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.m,
                vertical: AppSpacing.m,
              ),
              // 最后一篇被归档/删除、或首屏没有日记时淡入上移，而不是硬切出现。
              child: ExpressiveEntrance(
                child:
                    emptyState ??
                    DiariesEmptyState(isSearchResultEmpty: isSearchResultEmpty),
              ),
            ),
          ),
        ),
      );
    }

    final isWaterfall = layoutMode == DiaryLayoutMode.waterfall;
    // 可用宽度由调用方量好传入（见 [availableWidth]）；没给时按铺满窗口
    // 处理，取屏宽。
    final resolved = DiaryCardResolvedStyle.resolve(
      style: cardStyle,
      mode: isWaterfall ? DiaryCardMode.waterfall : DiaryCardMode.list,
      theme: Theme.of(context),
      screenWidth: availableWidth ?? MediaQuery.sizeOf(context).width,
      textScale: MediaQuery.textScalerOf(context).scale(1),
      moodPalette: moodPalette,
      minColumns: isWaterfall ? minWaterfallColumns : 0,
      // 半透明 / 玻璃卡片的文字对比度按卡片实际叠在的颜色（页面背景色或
      // 背景图的估计色）计算；没有页面背景时就是主题页面底色。
      pageBackground: AppPageBackdrop.estimatedColorOf(context),
    );
    final modeStyle = resolved.modeStyle;
    final transitionDuration = ExpressiveMotion.duration(
      context,
      itemTransitionDuration,
    );
    _ItemPresence presenceOf(String diaryId) {
      final exiting =
          pendingHideDiaryIds.contains(diaryId) ||
          frame.exiting.contains(diaryId);
      return _ItemPresence(
        exiting: exiting,
        appearing:
            !exiting &&
            (appearingDiaryIds.contains(diaryId) ||
                frame.entering.contains(diaryId)),
        ghost: frame.exiting.contains(diaryId),
        duration: transitionDuration,
        // 瀑布流原尺寸淡入淡出，其余卡片的让位交给 FLIP（见 ListItemPresence）。
        resize: !isWaterfall,
      );
    }

    // 瀑布流模式：多列卡片，卡片包含封面（如有）和摘要。
    if (isWaterfall) {
      return DiaryWaterfallSliver(
        diaries: items,
        columns: resolved.columns,
        sideMargin: modeStyle.sideMargin,
        cardGap: modeStyle.cardGap,
        makeRoom: frame.makeRoom,
        itemBuilder: (BuildContext context, int index) {
          final diary = items[index];
          final diaryId = diary.diary.diaryId;
          return KeyedSubtree(
            key: DiaryWaterfallSliver.itemKey(diaryId),
            child: _makeRoom(
              frame.makeRoom,
              diaryId,
              _revealItem(
                index,
                _launchReveal(
                  index,
                  _buildDiaryItem(
                    context,
                    diary: diary,
                    resolved: resolved,
                    presence: presenceOf(diaryId),
                  ),
                ),
              ),
            ),
          );
        },
      );
    }

    // 普通列表同样使用独立圆角表面；间距代替粗分割线，和瀑布流共享视觉层级。
    // 每项都挂启动编排槽位（结构恒定）；首屏之后的项落在同一槽位，编排结束
    // 后它们本就是落定态。通过 findChildIndexCallback 按日记 id 复用元素、
    // 通过 itemKeys 保持视口锚点稳定，删改条目时后续卡片不再整批重挂闪烁。
    final listItemKeys = <Object>[for (final item in items) item.diary.diaryId];
    final listIndexByKey = <String, int>{
      for (var i = 0; i < items.length; i++)
        'list_${items[i].diary.diaryId}': i,
    };
    return MakeRoomSliverList(
      makeRoom: frame.makeRoom,
      itemKeys: listItemKeys,
      delegate: SliverChildBuilderDelegate(
        (BuildContext context, int index) {
          final diary = items[index];
          final diaryId = diary.diary.diaryId;
          final isLast = index == items.length - 1;
          // 分组标题按宿主列表的下标取；退场项没有。
          final sourceIndex = frame.sourceIndexOf(index);
          final sectionHeader = sourceIndex == null
              ? null
              : sectionHeaderBuilder?.call(context, sourceIndex);
          final presence = presenceOf(diaryId);
          return KeyedSubtree(
            key: ValueKey<String>('list_$diaryId'),
            child: _makeRoom(
              frame.makeRoom,
              diaryId,
              _launchReveal(
                index,
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: modeStyle.sideMargin,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (sectionHeader != null)
                        _revealPlain(index, sectionHeader),
                      _revealItem(
                        index,
                        _buildDiaryItem(
                          context,
                          diary: diary,
                          resolved: resolved,
                          presence: presence,
                        ),
                      ),
                      // 卡片间距随卡片一起收起 / 展开：收起结束时下方的卡片
                      // 已经贴上来，不再跳一下。
                      if (!isLast)
                        ListItemPresence(
                          key: const ValueKey<String>('card_gap'),
                          visible: !presence.exiting,
                          appearing: presence.appearing,
                          duration: presence.duration,
                          child: SizedBox(
                            width: double.infinity,
                            height: modeStyle.cardGap,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
        childCount: items.length,
        addAutomaticKeepAlives: false,
        findChildIndexCallback: (Key key) =>
            key is ValueKey<String> ? listIndexByKey[key.value] : null,
      ),
    );
  }

  /// 包一层让位动画（[controller] 为 null 时原样返回）。
  Widget _makeRoom(
    MakeRoomController? controller,
    String diaryId,
    Widget child,
  ) {
    return controller == null
        ? child
        : MakeRoomItem(tag: diaryId, controller: controller, child: child);
  }

  Widget _buildDiaryItem(
    BuildContext context, {
    required DiaryWithTags diary,
    required DiaryCardResolvedStyle resolved,
    required _ItemPresence presence,
  }) {
    final diaryId = diary.diary.diaryId;
    final anchor = AppPlatform.isDesktop ? selectionAnchor : null;
    // 新建日记发表后整页收回的落点（MorphLiveTarget）：平时原样绘制。
    Widget card = MorphLiveTarget(
      tag: DiaryCreateMorph.cardTag(diaryId),
      borderRadius: resolved.cornerRadius,
      child: DiaryCard(
        diary: diary,
        resolved: resolved,
        selected: selectedDiaryIds.contains(diaryId),
        isSelectionMode: isSelectionMode,
        maxVisibleTags: maxVisibleTags,
        onOpenEditor: onOpenEditor,
        // 长按勾选同样记作范围起点。
        onToggleSelection: anchor == null
            ? onToggleSelection
            : (String id, bool force) {
                anchor.id = id;
                onToggleSelection(id, force);
              },
        enableCoverHero: enableCoverHero,
        opensLockedCapsulePage: opensLockedCapsulePage,
        commentCount: commentCounts[diaryId] ?? 0,
        highlightTerms: highlightTerms,
        onTapIntercept: anchor == null
            ? null
            : (DiaryWithTags tapped) => handleDiaryModifierTap(
                order: <String>[for (final item in diaries) item.diary.diaryId],
                diaryId: tapped.diary.diaryId,
                anchor: anchor,
                toggle: onToggleSelection,
              ),
      ),
    );
    // 双栏时每张卡都包一层阅读环（结构恒定，换选时卡片不重建），环随卡片
    // 一起左滑；单栏时不包。
    if (readingRing) {
      card = DiaryCardReadingRing(
        diaryId: diaryId,
        active: diaryId == readingDiaryId,
        radius: resolved.cornerRadius,
        locator: readingCardLocator,
        child: card,
      );
    }
    // 桌面右键菜单包在最外层（含阅读环）；多选模式下不响应，结构不变。
    final actions = menuActions;
    if (actions != null && AppPlatform.isDesktop) {
      card = DiaryCardContextMenu(
        diary: diary,
        actions: actions,
        enabled: !isSelectionMode,
        child: card,
      );
    }
    final below = belowCardBuilder?.call(context, diary);
    if (below != null) {
      card = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[card, below],
      );
    }
    final animatedBaseItem = _buildAnimatedDiaryItem(
      diaryId: diaryId,
      presence: presence,
      child: card,
    );

    // 普通列表始终保留侧滑包装，避免进入选择模式时重建子树，从而让首次
    // 长按也能完整播放选中反馈；选择模式仅关闭滑动。未传 [onArchiveDiary]
    // （功能管理里关闭了侧滑归档）时不包。
    // 桌面上不提供左滑：鼠标拖动卡片会误触发归档，右键菜单已提供同样的操作。
    final Widget item;
    if (!resolved.compact && onArchiveDiary != null && !AppPlatform.isDesktop) {
      final colorScheme = Theme.of(context).colorScheme;
      item = DiarySwipeActionItem(
        diaryId: diaryId,
        enabled: !isSelectionMode,
        icon: swipeActionIcon,
        actionColor: swipeActionBackgroundColor ?? colorScheme.primaryContainer,
        actionIconColor: swipeActionIconColor ?? colorScheme.onPrimaryContainer,
        borderRadius: resolved.cornerRadius,
        onSwiped: () => onArchiveDiary!(diaryId),
        // 右滑留给日记页拉出日记本卡组（卡片只有左滑归档）。
        releaseStartDrags: true,
        child: animatedBaseItem,
      );
    } else {
      item = animatedBaseItem;
    }
    // 数据里已经没有、只在原位置退场的项不可点按（点开的会是一篇已不存在
    // 的日记）；结构恒定，退场开始时子树不重挂。
    return IgnorePointer(ignoring: presence.ghost, child: item);
  }

  Widget _buildAnimatedDiaryItem({
    required String diaryId,
    required _ItemPresence presence,
    required Widget child,
  }) {
    return ListItemPresence(
      key: ValueKey<String>('presence_$diaryId'),
      visible: !presence.exiting,
      appearing: presence.appearing,
      duration: presence.duration,
      resize: presence.resize,
      // 玻璃卡片的进出场走 GlassReveal，不进透明度层。
      glass: _glass,
      child: child,
    );
  }
}

/// 一项此刻的进出场状态：宿主的收起 / 出现与 [DiaryListChangeHost] 的
/// 退场 / 入场合并后的结果。
class _ItemPresence {
  const _ItemPresence({
    required this.exiting,
    required this.appearing,
    required this.ghost,
    required this.duration,
    required this.resize,
  });

  final bool exiting;
  final bool appearing;

  /// 数据里已经没有、只在原位置退场（不可点按）。
  final bool ghost;
  final Duration duration;
  final bool resize;
}
