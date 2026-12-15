import 'dart:math' as math;
import 'dart:ui' as ui show Image;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../../core/services/app_platform.dart';
import '../../../widgets/image_viewer_hero.dart';
import '../../../widgets/text_selection_menu/app_selection_area.dart';
import '../../models/diary_preview_style/diary_preview_style.dart';
import '../../viewmodels/diary_preview_resolved_style.dart';
import '../../viewmodels/diary_text_appearance.dart';
import '../diary_media_viewport_gate.dart';
import '../diary_pangu_text.dart';
import '../publish_diary_cover_sliver.dart';
import 'diary_preview_surface.dart';
import 'diary_preview_title_selection.dart';

/// 预览页头图（sliver）：通栏或内嵌的 [PublishDiaryCoverSliver]，是列表封面
/// 共享元素的落点。分享长图期间换成固定高度的 [DiaryPreviewStaticCover]，复用
/// 与在线预览完全一致的 [PublishDiaryCoverFrame]，保证比例、边距、圆角与裁切
/// 逐像素一致。
class DiaryPreviewCover extends StatelessWidget {
  const DiaryPreviewCover({
    super.key,
    required this.heroTag,
    required this.source,
    required this.resolved,
    required this.staticCover,
    required this.onTap,
    this.placeholder,
    this.staticBackground,
  });

  /// 共享元素标签（列表封面飞入的落点、点按进看图页的起点）。
  final Object? heroTag;
  final String source;
  final DiaryPreviewResolvedStyle resolved;
  final bool staticCover;

  /// 列表封面抓取的画面：飞入的落点与解码前的占位。
  final ui.Image? placeholder;
  final ValueChanged<ImageViewerHero?> onTap;

  /// 静态头图框底色（长图导出时传入长图底色；null 时取 [resolved.background]）。
  final Color? staticBackground;

  @override
  Widget build(BuildContext context) {
    if (staticCover) {
      return SliverToBoxAdapter(
        child: DiaryPreviewStaticCover(
          source: source,
          resolved: resolved,
          background: staticBackground,
        ),
      );
    }
    if (resolved.coverInColumn) {
      return _buildInColumn(context);
    }
    final geometry = diaryPreviewCoverGeometry(resolved, 0);
    return PublishDiaryCoverSliver(
      cover: source,
      maxExtentHeight: geometry.extent,
      padding: geometry.padding,
      borderRadius: geometry.radius,
      heroTag: heroTag,
      placeholder: placeholder,
      onTap: onTap,
      // 头图框底色与页面底同源：让位给页面背景时透明，不在背景上留色块。
      background: diaryPreviewPageColors(context, resolved).page,
      fillFrame: geometry.fill,
      collapseEffect: resolved.style.cover.fadeOnScroll,
    );
  }

  /// 宽窗口：头图是正文列里的圆角卡片，左右与标题、正文的文字对齐，铺满
  /// 卡片并裁掉超出部分（长图顶部对齐，规则同 [PublishDiaryCoverSliver] 的
  /// 铺满模式）。头图横跨整个视口宽度的 sliver，所以两侧留白里要算上正文列
  /// 居中后外侧的空白（见 [diaryPreviewCoverGeometry]）。
  Widget _buildInColumn(BuildContext context) {
    return SliverLayoutBuilder(
      builder: (BuildContext context, SliverConstraints constraints) {
        final geometry = diaryPreviewCoverGeometry(
          resolved,
          constraints.crossAxisExtent,
        );
        return PublishDiaryCoverSliver(
          cover: source,
          maxExtentHeight: geometry.extent,
          padding: geometry.padding,
          borderRadius: geometry.radius,
          heroTag: heroTag,
          placeholder: placeholder,
          onTap: onTap,
          background: diaryPreviewPageColors(context, resolved).page,
          fillFrame: true,
          collapseEffect: resolved.style.cover.fadeOnScroll,
        );
      },
    );
  }
}

/// 分享长图用的静态头图（普通 Box 版本）：直接复用 [PublishDiaryCoverFrame]，
/// 与在线预览展开态在几何、圆角、铺满 / 完整模式及长图顶部对齐解码上逐像素一致。
/// 外层固定为 `geometry.extent` 高度，并经 [DiaryMediaViewportGate] 门控，长图
/// 渲染后半段时自动释放封面纹理。
class DiaryPreviewStaticCover extends StatelessWidget {
  const DiaryPreviewStaticCover({
    super.key,
    required this.source,
    required this.resolved,
    this.background,
  });

  final String source;
  final DiaryPreviewResolvedStyle resolved;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final bg = background ?? resolved.background;
    Widget buildForWidth(double width) {
      final geometry = diaryPreviewCoverGeometry(resolved, width);
      return SizedBox(
        width: double.infinity,
        height: geometry.extent,
        child: DiaryMediaViewportGate(
          builder: (BuildContext context, bool active) {
            if (!active) {
              return ColoredBox(color: bg);
            }
            return PublishDiaryCoverFrame(
              cover: source,
              decodeHeight: geometry.extent,
              padding: geometry.padding,
              borderRadius: geometry.radius,
              background: bg,
              fillFrame: geometry.fill,
            );
          },
        ),
      );
    }

    if (!resolved.coverInColumn) {
      return buildForWidth(0);
    }
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) =>
          buildForWidth(constraints.maxWidth),
    );
  }
}

/// 头图在可用宽度 [width] 下的几何：画面外的留边、圆角、是否铺满裁切，以及
/// 头部总高（含上边距）。预览页的头图 sliver 与阅读式编辑页的头图共用。
///
/// - 手机（[DiaryPreviewResolvedStyle.coverInColumn] 为 false）：通栏贴边、
///   无圆角；内嵌时左右按正文边距、上留 4、按样式圆角。与宽度无关。
/// - 宽窗口：正文列里的圆角卡片，两侧留白算上正文列居中后外侧的空白，上留
///   [DiaryPreviewResolvedStyle.columnCoverTop]，总是铺满。
({EdgeInsets padding, BorderRadius radius, bool fill, double extent})
diaryPreviewCoverGeometry(DiaryPreviewResolvedStyle resolved, double width) {
  final cover = resolved.style.cover;
  if (resolved.coverInColumn) {
    final column = resolved.maxContentWidth ?? width;
    final side =
        math.max(0.0, (width - column) / 2) + resolved.horizontalPadding;
    const top = DiaryPreviewResolvedStyle.columnCoverTop;
    return (
      padding: EdgeInsets.fromLTRB(side, top, side, 0),
      radius: BorderRadius.circular(resolved.columnCoverRadius),
      fill: true,
      // 上边距包在头部高度里（与内嵌模式一致），画面本身仍是 coverHeight 高。
      extent: resolved.coverHeight + top,
    );
  }
  final inset = cover.mode == DiaryPreviewCoverMode.inset;
  return (
    padding: inset
        ? EdgeInsets.fromLTRB(
            resolved.horizontalPadding,
            4,
            resolved.horizontalPadding,
            0,
          )
        : EdgeInsets.zero,
    radius: inset ? BorderRadius.circular(cover.radius) : BorderRadius.zero,
    fill: cover.fit == DiaryPreviewCoverFit.cover,
    extent: resolved.coverHeight,
  );
}

/// 预览页标题（sliver）：以 headlineSmall 为基准按样式缩放字号、设字重、
/// 对齐与颜色；字体跟随正文字体设置（[DiaryTextAppearance.titleStyle]）。
///
/// 仅在桌面端且开启 [selectable] 时经 [DiaryDesktopTitleSelectionArea] 把
/// [AppSelectionArea] 扩到整行 [DiaryPreviewColumn]（覆盖上下留白、左右内边距
/// 与限宽居中外留白，并把留白起手坐标按横向位置映射到相邻文字行），避免
/// “纸书”等居中样式拖选落空或反方向错位；手机端保持紧贴文字盒的原有选区
/// 范围，不让 Android `SelectableRegion` 在留白区抢走 `PageView` 横滑翻页（#570）。
class DiaryPreviewTitle extends StatelessWidget {
  const DiaryPreviewTitle({
    super.key,
    required this.title,
    required this.appearance,
    required this.resolved,
    required this.topPadding,
    this.bottomPadding = 0,
    this.selectable = false,
  });

  final String title;
  final DiaryTextAppearance appearance;
  final DiaryPreviewResolvedStyle resolved;
  final double topPadding;
  final double bottomPadding;

  /// 允许选择与复制标题文字（长图导出或关闭“长按选择文字”时为 false）。
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    final desktopSelection = selectable && AppPlatform.isDesktop;
    final titleBox = DiaryPreviewTitleBox(
      title: title,
      appearance: appearance,
      resolved: resolved,
      // 桌面由外层整行统一包裹 AppSelectionArea，避免嵌套两层选区；手机维持
      // 原有紧贴文字盒的选区范围。
      selectable: selectable && !desktopSelection,
    );
    if (desktopSelection) {
      return SliverToBoxAdapter(
        child: DiaryDesktopTitleSelectionArea(
          resolved: resolved,
          topPadding: topPadding,
          bottomPadding: bottomPadding,
          titleBox: titleBox,
        ),
      );
    }
    return SliverToBoxAdapter(
      child: DiaryPreviewColumn(
        resolved: resolved,
        top: topPadding,
        bottom: bottomPadding,
        child: titleBox,
      ),
    );
  }
}

/// 预览页标题本体（不含列宽与边距），滚动预览与离屏长图共用。
class DiaryPreviewTitleBox extends StatelessWidget {
  const DiaryPreviewTitleBox({
    super.key,
    required this.title,
    required this.appearance,
    required this.resolved,
    this.selectable = false,
  });

  final String title;
  final DiaryTextAppearance appearance;
  final DiaryPreviewResolvedStyle resolved;

  /// 允许选择与复制标题文字（经 [AppSelectionArea]，离屏长图始终为 false）。
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    final text = DiaryPanguText(
      title,
      panguSpacing: appearance.typography.panguSpacing,
      textAlign: diaryPreviewTitleAlign(resolved.style.title),
      style: diaryPreviewTitleTextStyle(context, resolved, appearance),
    );
    if (!selectable) return text;
    return AppSelectionArea(child: text);
  }
}

/// 预览标题的文字样式：以 headlineSmall 为基准按样式缩放字号、设字重与
/// 颜色，字体跟随正文字体设置。预览页标题与阅读式编辑页的标题输入框共用，
/// 两处的标题因此一模一样。
TextStyle? diaryPreviewTitleTextStyle(
  BuildContext context,
  DiaryPreviewResolvedStyle resolved,
  DiaryTextAppearance appearance,
) {
  final style = resolved.style.title;
  final base = Theme.of(context).textTheme.headlineSmall;
  final weight = switch (style.weight) {
    DiaryPreviewTitleWeight.regular => FontWeight.w400,
    DiaryPreviewTitleWeight.medium => FontWeight.w500,
    DiaryPreviewTitleWeight.bold => FontWeight.w700,
    DiaryPreviewTitleWeight.heavy => FontWeight.w800,
  };
  final fontSize = base?.fontSize;
  final scaled = base?.copyWith(
    fontWeight: weight,
    fontSize: style.scale == 1 || fontSize == null
        ? null
        : fontSize * style.scale,
    color: resolved.titleColor,
  );
  return appearance.titleStyle(scaled);
}

/// 预览标题的对齐：居中时为 [TextAlign.center]，靠左时为 null（跟随书写
/// 方向）。
TextAlign? diaryPreviewTitleAlign(DiaryPreviewTitleStyle style) =>
    style.align == DiaryPreviewAlign.center ? TextAlign.center : null;

/// 标题区与正文之间的分隔线（sliver）：横跨正文列（左右边距与正文相同），
/// 粗 [thickness]，颜色见 [DiaryPreviewResolvedStyle.titleDividerColor]。上方
/// 留 [top]（标题区下缘到线），线到正文的距离由正文区的上边距给出。
class DiaryPreviewTitleDivider extends StatelessWidget {
  const DiaryPreviewTitleDivider({
    super.key,
    required this.resolved,
    required this.top,
  });

  /// 与正文里的分隔线块同粗（DESIGN §3.2 的 1dp 细线）。
  static const double thickness = 1;

  final DiaryPreviewResolvedStyle resolved;
  final double top;

  @override
  Widget build(BuildContext context) {
    return DiaryPreviewSection(
      resolved: resolved,
      top: top,
      child: line(resolved),
    );
  }

  /// 分隔线本身（不含留边），阅读式编辑页的页头也用它。
  static Widget line(DiaryPreviewResolvedStyle resolved) => SizedBox(
    width: double.infinity,
    height: thickness,
    child: ColoredBox(color: resolved.titleDividerColor),
  );
}

/// 预览页里的一段内容（sliver）：左右按样式留边，开启“限制正文宽度”时在
/// 宽屏上居中排到最大宽度。
class DiaryPreviewSection extends StatelessWidget {
  const DiaryPreviewSection({
    super.key,
    required this.resolved,
    required this.child,
    this.top = 0,
    this.bottom = 0,
  });

  final DiaryPreviewResolvedStyle resolved;
  final Widget child;
  final double top;
  final double bottom;

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: DiaryPreviewColumn(
        resolved: resolved,
        top: top,
        bottom: bottom,
        child: child,
      ),
    );
  }
}

/// [DiaryPreviewSection] 的盒子版本：左右按样式留边，开启“限制正文宽度”
/// 时在宽屏上居中排到最大宽度。不在 sliver 里的阅读版式（阅读式编辑页的
/// 页头与页尾）用它与预览页对齐。
class DiaryPreviewColumn extends StatelessWidget {
  const DiaryPreviewColumn({
    super.key,
    required this.resolved,
    required this.child,
    this.top = 0,
    this.bottom = 0,
  });

  final DiaryPreviewResolvedStyle resolved;
  final Widget child;
  final double top;
  final double bottom;

  @override
  Widget build(BuildContext context) {
    final padded = Padding(
      padding: EdgeInsets.fromLTRB(
        resolved.horizontalPadding,
        top,
        resolved.horizontalPadding,
        bottom,
      ),
      child: child,
    );
    final maxWidth = resolved.maxContentWidth;
    return maxWidth == null
        ? padded
        // 定宽而不是只限最大宽度：Align 放松了约束，标题这类短内容会缩成
        // 自身宽度再被居中，不再与正文左对齐。maxContentWidth 只在比可用
        // 宽度窄时给出，定宽不会溢出。
        : Align(
            alignment: Alignment.topCenter,
            child: SizedBox(width: maxWidth, child: padded),
          );
  }
}
