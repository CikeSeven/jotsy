import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/app_platform.dart';
import '../../../core/services/app_service.dart';
import '../../widgets/container_transform/container_transform_route.dart';
import '../../widgets/image_viewer_hero.dart';
import '../../widgets/live_photo/live_photo_playback_controller.dart';
import '../../widgets/route_entrance_waiter.dart';
import '../controllers/diary_audio_player_controller.dart';
import '../controllers/diary_open_flow.dart';
import '../controllers/diary_preview_sequence_loader.dart';
import '../controllers/diary_video_player_controller.dart';
import '../models/diary_edit_neighbors.dart';
import '../models/diary_find_query.dart';
import '../models/diary_preview_sequence.dart';
import '../providers/diary_detail_provider.dart';
import '../widgets/diary_card/diary_card.dart' show diaryCardTransitionTag;
import '../widgets/diary_reading_editor/diary_edit_active_scope.dart';
import 'edit_diary_page.dart';

/// 直接编辑且从列表按顺序打开时的编辑页宿主（#539）：同一个路由里按进入时
/// 冻结的列表顺序（[DiaryPreviewSequence]）换篇，每次只挂一篇
/// [EditDiaryPage]（换篇的滑动途中短暂两篇）。
///
/// 为什么不左右滑动：编辑页上横向手势要留给选字、拖光标、段落把手与小图
/// 排序；换篇只经正文末尾的“上一篇 / 下一篇”卡片（编辑页先收尾，见
/// `EditDiaryPersistenceFlow.openNeighbor`）。为什么不另推路由：换篇后返回仍要回到列表，
/// 删除结果也要交回最初的入口给出撤销。
///
/// 输入：顺序快照、最初那篇及其入口数据。输出：当前这篇的编辑页；路由
/// 结束时入口经 [tracker] 知道此刻是哪一篇（删除的就是它）。副作用：换篇后
/// 把卡片转场的返回目标换成当前这篇（同预览翻页），暂停正在播放的媒体。
///
/// 相邻篇：沿顺序分批扫描最近一篇能直接编辑的——跳过已移入回收站、未解封的
/// 时间胶囊、查不到的日记与导图日记（整页是导图工作区，到那里就没有下一篇
/// 可点），不设总扫描上限，直到找到或到达列表末尾。只订阅已解析出的两侧
/// 邻篇详情（更新标题与响应外部删除），点按换篇时始终从数据库刷新目标篇的
/// 最新版本再初始化编辑器。列表还有没加载的部分时，路由入场结束后（以及换到
/// 离末尾 3 篇以内或向后扫到当前片段末尾仍未找到时）一次取出全部 id 接在后面。
class DiaryEditSequencePage extends ConsumerStatefulWidget {
  const DiaryEditSequencePage({
    super.key,
    required this.sequence,
    required this.diaryId,
    required this.tracker,
    this.initialDetail,
    this.coverHero,
    this.initialFind,
  });

  final DiaryPreviewSequence sequence;
  final String diaryId;
  final DiaryEditSequenceTracker tracker;
  final DiaryWithTags? initialDetail;

  /// 最初那篇的封面画面：只交给最初那一个编辑页（它销毁时释放）。
  final ImageViewerHero? coverHero;

  /// 每一篇打开时带着的查找条件（从搜索结果打开：每一篇都是搜索结果）。
  final DiaryFindQuery? initialFind;

  @override
  ConsumerState<DiaryEditSequencePage> createState() =>
      _DiaryEditSequencePageState();
}

class _DiaryEditSequencePageState extends ConsumerState<DiaryEditSequencePage> {
  /// 换到离末尾这么近时，若还没接上列表剩下的部分就立即去取。
  static const int _loadAheadPages = 3;

  late List<String> _ids;
  late int _index;
  late bool _complete;
  bool _loadingRest = false;
  bool _switching = false;
  bool _forward = true;
  int _visit = 0;
  int _prevScanGen = 0;
  int _nextScanGen = 0;
  DiaryEditNeighbor? _previous;
  DiaryEditNeighbor? _next;
  ImageViewerHero? _coverHero;
  final RouteEntranceWaiter _entrance = RouteEntranceWaiter();

  /// 当前编辑页的首帧数据：最初取入口传入，换篇时取刚从数据库读出的最新版。
  DiaryWithTags? _currentSeed;

  /// 上次交出的编辑页与它的输入：宿主因相邻篇详情变化而重建时，输入没变
  /// 就原样交回，编辑页不跟着重建。
  ({String id, int visit, DiaryEditNeighbors neighbors})? _pageInputs;
  Widget? _page;

  String get _currentId => _ids[_index];

  @override
  void initState() {
    super.initState();
    final ids = widget.sequence.ids;
    final index = ids.indexOf(widget.diaryId);
    if (index < 0) {
      // 入口给的顺序里没有这一篇（不应发生）：只编辑这一篇，不再接后续。
      _ids = <String>[widget.diaryId];
      _index = 0;
      _complete = true;
    } else {
      _ids = List<String>.of(ids);
      _index = index;
      _complete = widget.sequence.query == null;
    }
    _coverHero = widget.coverHero;
    _currentSeed = widget.initialDetail;
    _scanNeighbor(-1);
    _scanNeighbor(1);
    _entrance.schedule(this, () => unawaited(_loadRest()));
  }

  @override
  void dispose() {
    _entrance.dispose();
    super.dispose();
  }

  Future<void> _loadRest() async {
    if (_complete || _loadingRest) return;
    _loadingRest = true;
    try {
      final ids = await loadFullDiaryPreviewSequence(
        ref.read(appDatabaseProvider),
        widget.sequence,
      );
      if (!mounted) return;
      final current = _currentId;
      setState(() {
        _ids = ids;
        // 当前这篇的下标不变（只在快照之后追加）；保险起见按 id 重新定位。
        final at = ids.indexOf(current);
        if (at >= 0) _index = at;
        _complete = true;
      });
      // 若向后扫描此前已扫完未加载完的片段仍未找到邻篇，补全列表后继续扫。
      if (_next == null) _scanNeighbor(1);
    } catch (_) {
      // 取不到就只在已加载的部分里换篇，不打断编辑。
    } finally {
      _loadingRest = false;
    }
  }

  /// 详情 [detail] 能否在编辑页里打开：查得到、未移入回收站、不是未解封的
  /// 胶囊、不是导图。
  static bool _editable(DiaryWithTags? detail) =>
      canOpenDiaryInEditor(detail, now: DateTime.now()) &&
      !isMindMapDiary(detail);

  bool _isScanCurrent(int direction, int generation) =>
      mounted && generation == (direction > 0 ? _nextScanGen : _prevScanGen);

  /// 发起 [direction]（-1 上一篇 / +1 下一篇）的分批扫描，旧扫描自动失效。
  void _scanNeighbor(int direction) {
    final generation = direction > 0 ? ++_nextScanGen : ++_prevScanGen;
    unawaited(_findNeighbor(direction: direction, generation: generation));
  }

  Future<void> _findNeighbor({
    required int direction,
    required int generation,
  }) async {
    final DiaryEditNeighbor? found;
    try {
      found = await findEditableDiaryNeighbor(
        database: ref.read(appDatabaseProvider),
        ids: _ids,
        startIndex: _index,
        direction: direction,
        isCancelled: () => !_isScanCurrent(direction, generation),
      );
    } catch (error) {
      if (mounted) {
        debugPrint('Scanning neighboring diaries failed: $error');
      }
      return;
    }
    if (!_isScanCurrent(direction, generation)) return;
    // 向后扫到当前片段末尾仍无结果且还有未拉取的列表尾部时，立即补全列表。
    if (found == null && direction > 0 && !_complete) {
      unawaited(_loadRest());
    }
    final current = direction > 0 ? _next : _previous;
    if (current == found) return;
    setState(() {
      if (direction > 0) {
        _next = found;
      } else {
        _previous = found;
      }
    });
  }

  /// 仅订阅已定位到的单侧邻篇详情：外部编辑或同步后同步最新标题，若变为
  /// 不可编辑（如被移入回收站或封存）则立即重扫该方向以跳过它。
  DiaryEditNeighbor? _watchNeighbor(int direction, DiaryEditNeighbor? scanned) {
    if (scanned == null) return null;
    final provider = diaryDetailProvider(scanned.diaryId);
    ref.listen<AsyncValue<DiaryWithTags?>>(provider, (_, next) {
      if (next.hasValue && !next.isRefreshing && !_editable(next.value)) {
        _scanNeighbor(direction);
      }
    });
    final async = ref.watch(provider);
    if (async.hasValue && !async.isRefreshing) {
      final detail = async.value;
      if (!_editable(detail)) return null;
      return DiaryEditNeighbor(
        diaryId: scanned.diaryId,
        title: detail?.diary.title,
      );
    }
    return scanned;
  }

  void _openNeighbor(String diaryId) => unawaited(_open(diaryId));

  /// 编辑页收尾后换成 [diaryId]：每次换篇都先从数据库刷新目标篇的最新版本
  /// （同时刷新 `diaryDetailProvider`，避免目标编辑器误用相邻卡片的旧缓存），
  /// 再核对能否直接编辑；若已被删除或封存则留在原地并重扫该方向邻篇。
  Future<void> _open(String diaryId) async {
    if (_switching) return;
    _switching = true;
    if (AppPlatform.isIOS) setState(() {});
    // 临时保活，确保 `ref.refresh(...future)` 期间不会被 autoDispose 中途回收。
    final sub = ref.listenManual(diaryDetailProvider(diaryId), (_, _) {});
    try {
      final DiaryWithTags? loaded;
      try {
        loaded = await ref.refresh(diaryDetailProvider(diaryId).future);
      } catch (error) {
        if (mounted) {
          debugPrint('Loading the next diary to edit failed: $error');
        }
        return;
      }
      if (!mounted) return;
      final target = _ids.indexOf(diaryId);
      if (target < 0) return;
      if (!_editable(loaded)) {
        if (target != _index) {
          _scanNeighbor(target > _index ? 1 : -1);
        }
        return;
      }
      final previousId = _currentId;
      // 收起旧一篇的键盘与选区：它还要滑出一小段才销毁。
      FocusManager.instance.primaryFocus?.unfocus();
      setState(() {
        _forward = target > _index;
        _index = target;
        _visit += 1;
        _currentSeed = loaded;
        // 封面画面只属于最初那一个编辑页（它销毁时释放），换回来也不再用。
        _coverHero = null;
        _previous = null;
        _next = null;
      });
      if (previousId != diaryId) {
        // 离开前那一篇可能刚保存过：使旧缓存失效，相邻卡片能及时反映新标题。
        ref.invalidate(diaryDetailProvider(previousId));
      }
      _scanNeighbor(-1);
      _scanNeighbor(1);
      widget.tracker.moveTo(diaryId);
      ContainerTransformPageRoute.setReturnTag(
        context,
        diaryCardTransitionTag(diaryId),
      );
      unawaited(DiaryAudioPlayerController.pauseActive());
      unawaited(DiaryVideoPlayerController.pauseActive());
      unawaited(LivePhotoPlaybackController.stopActive(releasePlayer: true));
      if (target >= _ids.length - _loadAheadPages) unawaited(_loadRest());
    } finally {
      sub.close();
      _switching = false;
      if (mounted && AppPlatform.isIOS) setState(() {});
    }
  }

  Widget _pageFor(String id, DiaryEditNeighbors neighbors) {
    final inputs = (id: id, visit: _visit, neighbors: neighbors);
    final cached = _page;
    if (cached != null && _pageInputs == inputs) return cached;
    _pageInputs = inputs;
    return _page = EditDiaryPage(
      key: ValueKey<String>('diary-edit-sequence-$id-$_visit'),
      diaryId: id,
      initialDetail: _currentSeed,
      coverHero: _coverHero,
      initialFind: widget.initialFind,
      neighbors: neighbors,
    );
  }

  @override
  Widget build(BuildContext context) {
    final id = _currentId;
    final page = _pageFor(
      id,
      DiaryEditNeighbors(
        previous: _watchNeighbor(-1, _previous),
        next: _watchNeighbor(1, _next),
        // 方法引用：每次构建都相等，相邻篇不变时编辑页不跟着重建。
        onOpen: _openNeighbor,
      ),
    );
    final currentKey = page.key;
    final forward = _forward;
    // 换篇时整页横向滑动（新一篇从前进方向滑入、旧的一篇反向滑出），不用
    // 透明度：页面里有玻璃浮岛，不能放进淡入淡出。减少动画时直接换。两页
    // 用同一条先快后慢的曲线，新页始终压着旧页的边，中间不会露出空隙。
    return AnimatedSwitcher(
      duration: ExpressiveMotion.duration(context, ExpressiveMotion.medium),
      switchInCurve: ExpressiveMotion.effects,
      switchOutCurve: ExpressiveMotion.effects,
      layoutBuilder: (Widget? current, List<Widget> previous) {
        final pages = Stack(
          fit: StackFit.expand,
          children: <Widget>[...previous, ?current],
        );
        // 读邻篇和两页交叠期间不能启动 iOS 侧滑。系统返回仍由当前篇收尾。
        if (!AppPlatform.isIOS) return pages;
        return PopScope(canPop: !_switching && previous.isEmpty, child: pages);
      },
      // 每次构建都给新的闭包：换篇那一刻滑走的旧页按新的方向更新转场。
      // 结构恒为 DiaryEditActiveScope(IgnorePointer(ExcludeFocus(SlideTransition)))：
      // 旧页变成“滑走”时只改参数，不换掉它的元素（否则旧页的状态会被重建），
      // 同时立即通知旧页停用 PopScope、快捷键与焦点，只由当前页处理返回。
      transitionBuilder: (Widget child, Animation<double> animation) {
        final incoming = child.key == currentKey;
        final from = incoming == forward ? 1.0 : -1.0;
        return DiaryEditActiveScope(
          active: incoming,
          child: IgnorePointer(
            ignoring: !incoming,
            child: ExcludeFocus(
              excluding: !incoming,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: Offset(from, 0),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
          ),
        );
      },
      child: page,
    );
  }
}
