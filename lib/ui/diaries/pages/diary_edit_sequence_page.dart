import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../core/database/app_database.dart';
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
/// 相邻篇：沿顺序找最近一篇能直接编辑的——跳过未解封的时间胶囊、查不到的
/// 日记（两者只能在预览页看）与导图日记（整页是导图工作区，到那里就没有
/// 下一篇可点）。只订阅两侧这两篇的详情（取标题、预热数据），点按时再按
/// 最新数据核对一次。列表还有没加载的部分时，路由入场结束后（以及换到离
/// 末尾 3 篇以内时）一次取出全部 id 接在后面。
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

  /// 找相邻篇时最多往一侧看这么多篇（连续的胶囊 / 导图很少见）。
  static const int _maxNeighborScan = 20;

  late List<String> _ids;
  late int _index;
  late bool _complete;
  bool _loadingRest = false;
  bool _forward = true;
  ImageViewerHero? _coverHero;
  final RouteEntranceWaiter _entrance = RouteEntranceWaiter();

  /// 换篇时手里已有的这一篇（相邻篇订阅所得），作新编辑页的首帧数据。
  DiaryWithTags? _currentSeed;

  /// 上次交出的编辑页与它的输入：宿主因相邻篇详情变化而重建时，输入没变
  /// 就原样交回，编辑页不跟着重建。
  ({String id, DiaryEditNeighbors neighbors})? _pageInputs;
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
    } catch (_) {
      // 取不到就只在已加载的部分里换篇，不打断编辑。
    } finally {
      _loadingRest = false;
    }
  }

  /// 能不能在编辑页里打开 [detail]：查得到、不是未解封的胶囊、不是导图。
  static bool _editable(DiaryWithTags? detail) =>
      canOpenDiaryInEditor(detail, now: DateTime.now()) &&
      !isMindMapDiary(detail);

  /// 这一篇此刻知道多少：已订阅到结果（可能是查不到的 null）、或列表快照里
  /// 有；都没有时 known 为 false（还在读）。[watch] 时订阅详情。
  ({bool known, DiaryWithTags? detail}) _detailState(
    String id, {
    required bool watch,
  }) {
    final provider = diaryDetailProvider(id);
    final value = watch ? ref.watch(provider) : ref.read(provider);
    if (value.hasValue) return (known: true, detail: value.value);
    final seed = widget.sequence.seeds[id];
    if (seed != null) return (known: true, detail: seed);
    return (known: false, detail: null);
  }

  /// [direction] 一侧最近一篇可直接编辑的（还不知道详情的先当作可以，点按时
  /// 再核对）。
  DiaryEditNeighbor? _neighbor(int direction) {
    var steps = 0;
    for (
      var i = _index + direction;
      i >= 0 && i < _ids.length && steps < _maxNeighborScan;
      i += direction, steps++
    ) {
      final id = _ids[i];
      final state = _detailState(id, watch: true);
      if (state.known && !_editable(state.detail)) continue;
      return DiaryEditNeighbor(diaryId: id, title: state.detail?.diary.title);
    }
    return null;
  }

  void _openNeighbor(String diaryId) => unawaited(_open(diaryId));

  /// 编辑页收尾后换成 [diaryId]：按最新数据再核对一次能否直接编辑（刚被
  /// 封存、删除或还没读到时去库里读），不能就留在原地（极少见）。
  Future<void> _open(String diaryId) async {
    var state = _detailState(diaryId, watch: false);
    if (!state.known) {
      try {
        final loaded = await ref
            .read(appDatabaseProvider)
            .getDiaryWithTagsByDiaryId(diaryId);
        state = (known: true, detail: loaded);
      } catch (error) {
        debugPrint('Loading the next diary to edit failed: $error');
        return;
      }
    }
    if (!mounted || !_editable(state.detail)) return;
    final target = _ids.indexOf(diaryId);
    if (target < 0) return;
    // 收起旧一篇的键盘与选区：它还要滑出一小段才销毁。
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _forward = target > _index;
      _index = target;
      _currentSeed = state.detail;
      // 封面画面只属于最初那一个编辑页（它销毁时释放），换回来也不再用。
      _coverHero = null;
    });
    widget.tracker.moveTo(diaryId);
    ContainerTransformPageRoute.setReturnTag(
      context,
      diaryCardTransitionTag(diaryId),
    );
    unawaited(DiaryAudioPlayerController.pauseActive());
    unawaited(DiaryVideoPlayerController.pauseActive());
    unawaited(LivePhotoPlaybackController.stopActive(releasePlayer: true));
    if (target >= _ids.length - _loadAheadPages) unawaited(_loadRest());
  }

  Widget _pageFor(String id, DiaryEditNeighbors neighbors) {
    final inputs = (id: id, neighbors: neighbors);
    final cached = _page;
    if (cached != null && _pageInputs == inputs) return cached;
    _pageInputs = inputs;
    return _page = EditDiaryPage(
      key: ValueKey<String>('diary-edit-sequence-$id'),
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
        previous: _neighbor(-1),
        next: _neighbor(1),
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
      layoutBuilder: (Widget? current, List<Widget> previous) => Stack(
        fit: StackFit.expand,
        children: <Widget>[...previous, ?current],
      ),
      // 每次构建都给新的闭包：换篇那一刻滑走的旧页按新的方向更新转场。
      // 结构恒为 IgnorePointer(SlideTransition)：旧页变成“滑走”时只改
      // 参数，不换掉它的元素（否则旧页的状态会被重建）。
      transitionBuilder: (Widget child, Animation<double> animation) {
        final incoming = child.key == currentKey;
        final from = incoming == forward ? 1.0 : -1.0;
        return IgnorePointer(
          ignoring: !incoming,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: Offset(from, 0),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        );
      },
      child: page,
    );
  }
}
