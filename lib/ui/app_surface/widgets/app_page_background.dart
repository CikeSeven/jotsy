import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../core/services/app_diagnostics.dart';
import '../../widgets/glass/glass_backdrop_sample.dart';
import '../../widgets/keyboard_visibility.dart';
import '../controllers/app_background_slot.dart';
import '../models/app_surface_settings.dart';
import '../providers/app_surface_settings_provider.dart';
import '../services/app_background_image_cache.dart';
import '../viewmodels/app_resolved_background.dart';
import 'app_background_layers_view.dart';
import 'app_page_backdrop.dart';

export 'app_page_backdrop.dart';

/// 页面背景：在页面（通常是 Scaffold）下面画 [area] 区域的背景，并经
/// [AppPageBackdrop] 告诉子树该用什么底色。
///
/// 用法：包在路由页面的最外层，页面 Scaffold 的 `backgroundColor` 改为
/// `AppPageBackdrop.pageColorOf(context)`（在本组件之下的 context 读）。
///
/// - 背景由页面自己画，随路由一起转场；铺满本组件（即路由）的大小，在
///   Scaffold 外面，键盘弹出时不缩放、不移动；
/// - 设置变化（含明暗切换）时交叉淡入，规则见 [AppBackgroundSlot]；
/// - 默认设置（无背景）下只插入一个 InheritedWidget 与一个 KeyedSubtree，
///   不画任何东西，页面与接入前逐像素一致。设置要求画背景时才在页面下面
///   垫一层 Stack；页面挂在 GlobalKey 下，两种结构切换时整棵搬过去、不重建
///   （滚动位置、输入焦点都保留）。结构只随“设置要不要背景”切换，不随
///   解码完成切换，打开页面时图片解码回来不会搬动正在输入的编辑器。
///
/// [deferScrim]：图片背景不画遮罩，改经 [AppPageBackdrop.deferredScrim] 交给
/// 页面自己画（页面底色 [AppPageBackdrop.pageColor] 也换成这层遮罩，普通
/// 页面不必改动）。用于遮罩颜色随页面内容变化、又要跟着页面一起滑动的
/// 场景——预览页“背景遮罩随基调染色”：背景图在翻页器外面不动，每篇按
/// 自己的基调色画遮罩、随页面滑过。[AppPageBackgroundCopy] 同样不画遮罩。
class AppPageBackground extends ConsumerStatefulWidget {
  const AppPageBackground({
    super.key,
    required this.area,
    required this.child,
    this.deferScrim = false,
  }) : background = null;

  /// 设置页预览用：画给定的 [background]（如编辑中的草稿），不读已保存的
  /// 设置。图片解码、缓存、遮罩与交叉淡入与正式页面同一套管线；解码尺寸
  /// 取本组件之上 MediaQuery 的尺寸，预览把它换成所模拟手机的尺寸，模糊
  /// 半径与真实页面一致（尺寸相同时还能直接命中真实页面的解码缓存）。
  const AppPageBackground.preview({
    super.key,
    required this.area,
    required AppBackground this.background,
    required this.child,
    this.deferScrim = false,
  });

  final AppBackgroundArea area;

  /// 图片遮罩交给页面画（见类注释）。
  final bool deferScrim;

  /// 指定要画的背景；为 null 时读 [area] 已保存的设置。
  final AppBackground? background;
  final Widget child;

  @override
  ConsumerState<AppPageBackground> createState() => _AppPageBackgroundState();
}

class _AppPageBackgroundState extends ConsumerState<AppPageBackground>
    with TickerProviderStateMixin {
  late final AppBackgroundSlot _slot = AppBackgroundSlot(
    vsync: this,
    cache: ref.read(appBackgroundImageCacheProvider),
  )..addListener(_handleSlotChanged);

  /// 留给后续内容玻璃共用背景读取（见 [AppPageBackdrop.contentBackdropKey]）。
  final BackdropKey _contentBackdropKey = BackdropKey();

  /// 内容玻璃取样的 Leader（挂在背景图层外面，见 [GlassBackdropSample]）。
  final GlassBackdropLink _contentGlassLink = GlassBackdropLink();
  final GlobalKey _childKey = GlobalKey(debugLabel: 'AppPageBackground child');
  bool _built = false;

  void _handleSlotChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _slot
      ..removeListener(_handleSlotChanged)
      ..dispose();
    _contentGlassLink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // 在 build 中同步推进背景状态（只改内部状态、不通知）：首帧就能拿到
    // 已缓存的背景，页面随路由滑入时背景已经在那里。
    _slot.update(
      target: AppResolvedBackground.resolve(
        widget.background ?? ref.watch(appAreaBackgroundProvider(widget.area)),
        scheme,
      ),
      logicalSize: MediaQuery.sizeOf(context),
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
      fadeDuration: ExpressiveMotion.duration(context, ExpressiveMotion.medium),
      animate: _built,
    );
    if (!_built) AppDiagnostics.active?.screen(widget.area);
    _built = true;
    // 被别的路由盖着时（推上了新页面、底部面板或对话框）页面不跟着键盘动：
    // 键盘升降不再让看不见的页面逐帧重建、重新布局（见 KeyboardShield）。
    final covered = !(ModalRoute.isCurrentOf(context) ?? true);
    Widget child = KeyedSubtree(
      key: _childKey,
      child: KeyboardShield(shielded: covered, child: widget.child),
    );
    if (_slot.wantsBackground || _slot.isPainting) {
      final layers = _slot.layers;
      // 图层只在画背景的这一支交给子树（AppPageBackgroundCopy 用），默认
      // 设置下的结构不多出节点。
      final drawScrim = !widget.deferScrim;
      child = _AppPageBackgroundLayersScope(
        layers: layers,
        drawScrim: drawScrim,
        child: Stack(
          fit: StackFit.passthrough,
          children: <Widget>[
            Positioned.fill(
              child: CompositedTransformTarget(
                link: _contentGlassLink,
                child: AppBackgroundLayersView(
                  layers: layers,
                  drawScrim: drawScrim,
                ),
              ),
            ),
            child,
          ],
        ),
      );
    }
    return AppPageBackdropScope(
      backdrop: _slot.backdrop(
        area: widget.area,
        scheme: scheme,
        contentBackdropKey: _contentBackdropKey,
        contentGlassLink: _contentGlassLink,
        deferScrim: widget.deferScrim,
      ),
      child: child,
    );
  }
}

/// 在页面内容里再画一份所在 [AppPageBackground] 的背景：同一组图层（同一张
/// 已解码的图、同样的 cover 对齐与遮罩、交叉淡入同步），铺满本组件。
///
/// 用途：页面里某块“与页面同尺寸”的内容需要自带不透明的底，又要看起来
/// 与页面背景无缝——如预览页翻页器在层叠 / 淡入转场下，每篇各自垫一份，
/// 两篇重叠时不会互相透出。尺寸与页面背景相同、位置重合时与下面的页面背景
/// 逐像素一致；随内容平移 / 缩放时背景跟着动（这正是它与页面背景的区别）。
///
/// 没有祖先背景、或背景什么也没画时不画任何东西（[SizedBox.expand]）；画了
/// 背景时最下面垫一层页面底色，保证不透明（见 `AppBackgroundLayersView.opaque`）。
class AppPageBackgroundCopy extends StatelessWidget {
  const AppPageBackgroundCopy({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<_AppPageBackgroundLayersScope>();
    final layers = scope?.layers;
    if (scope == null || layers == null || layers.isEmpty) {
      return const SizedBox.expand();
    }
    return AppBackgroundLayersView(
      layers: layers,
      opaque: true,
      drawScrim: scope.drawScrim,
    );
  }
}

/// 单独画一整块 [area] 区域的页面背景，不放页面内容：与在该区域打开的
/// 页面背景看起来一样（同一份设置、同一张已解码的图、同样的 cover 对齐与
/// 遮罩），且始终不透明——没有背景时是页面底色，图片还在解码、正在淡入
/// 时下面也垫着页面底色。
///
/// 用途：页面之外需要一块“页面的底”——容器展开（`ContainerTransformPageRoute.backdrop`）
/// 时垫在页面下面，与页面作为一整层显隐，不能单独保持不透明地留到收回
/// 末段。按区域读设置，不随页面里的内容（如预览页各篇的纸色、
/// 按基调染色的遮罩）变化，那些在页面淡入时自然过渡过去。
class AppPageBackgroundFill extends StatelessWidget {
  const AppPageBackgroundFill({super.key, required this.area});

  final AppBackgroundArea area;

  @override
  Widget build(BuildContext context) {
    // 最下面垫页面底色：没有背景、图片还在解码或正在淡入时也不透出下层。
    return ColoredBox(
      color: AppPageBackdrop.plain(Theme.of(context).colorScheme).pageColor,
      child: AppPageBackground(area: area, child: const SizedBox.expand()),
    );
  }
}

/// 把背景图层交给 [AppPageBackgroundCopy]。`layers` 每次构建都是新的只读
/// 列表，按元素比较：图层不变时不通知依赖者。
class _AppPageBackgroundLayersScope extends InheritedWidget {
  const _AppPageBackgroundLayersScope({
    required this.layers,
    required this.drawScrim,
    required super.child,
  });

  final List<AppBackgroundLayer> layers;
  final bool drawScrim;

  @override
  bool updateShouldNotify(_AppPageBackgroundLayersScope oldWidget) =>
      drawScrim != oldWidget.drawScrim || !listEquals(layers, oldWidget.layers);
}
