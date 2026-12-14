import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../app_surface/models/app_surface_enums.dart';
import '../../../app_surface/widgets/app_page_backdrop.dart';
import '../../../widgets/snack_bar_clearance.dart';
import '../../models/diary_preview_style/diary_preview_style.dart';
import '../../viewmodels/diary_preview_resolved_style.dart';
import 'diary_preview_host.dart';
import 'diary_preview_overlays.dart';
import 'diary_preview_top_bar.dart';

/// 预览页底色与实色顶栏底色（“背景与材质”接入后的取值）。
///
/// 只在纸张“跟随主题”（[DiaryPreviewResolvedStyle.paperFollowsTheme]）且
/// 上方确实画了背景时让位给背景，其余情况都是原来的 [DiaryPreviewResolvedStyle.background]，
/// 所以默认设置下与接入前逐像素一致。背景来自：
/// - 独立预览页：`DiaryPreviewPage` 包的预览区域背景；
/// - 设置页“预览页样式”的实时预览：预览自己包了同一个预览区域背景
///   （`StylePreviewBackground`），按同一规则让位，调样式时看到的就是
///   正式页面的样子；
/// - 宽窗口双栏的右栏（[DiaryPreviewHostScope]）：自己不画背景，透出宿主
///   日记页的背景；
/// - 其他位置（处在别的区域背景之下）不让位。
///
/// 背景是图片时顶栏保持不透明（纸色 / 主题 surface，含配色基调换的主题），
/// 纯色背景时顶栏与页面同色，与无背景时“顶栏 = 页面色”的观感一致。
///
/// 背景把图片遮罩交给页面画时（“背景遮罩随基调染色”，见
/// [diaryPreviewScaffoldColor]）这里的 page 仍是透明：遮罩只由页面 Scaffold
/// 画一次，头图框等按 page 取底色的地方不再叠一层。
({Color page, Color bar}) diaryPreviewPageColors(
  BuildContext context,
  DiaryPreviewResolvedStyle resolved,
) {
  final backdrop = _yieldingBackdrop(context, resolved);
  if (backdrop == null) {
    return (page: resolved.background, bar: resolved.background);
  }
  return (
    page: backdrop.deferredScrim != null
        ? Colors.transparent
        : backdrop.pageColor,
    bar: backdrop.hasImage ? resolved.background : backdrop.solidBarColor,
  );
}

/// 预览页 Scaffold 的底色：通常与 [diaryPreviewPageColors] 的 page 相同。
///
/// 背景交出了图片遮罩时（[AppPageBackdrop.deferredScrim]，预览页开了“背景
/// 遮罩随基调染色”）由 Scaffold 画遮罩：这篇取到了基调颜色时换成染过的
/// 颜色（[DiaryPreviewResolvedStyle.scrimTint]），不透明度沿用背景设置里的
/// 遮罩，深浅不变；取不到时就是背景原来的中性遮罩。遮罩画在每一篇自己的
/// 页面里，左右翻页时各篇的颜色随页面滑动，背景图本身不动。
Color diaryPreviewScaffoldColor(
  BuildContext context,
  DiaryPreviewResolvedStyle resolved,
) {
  final backdrop = _yieldingBackdrop(context, resolved);
  if (backdrop == null) {
    return resolved.background;
  }
  final scrim = backdrop.deferredScrim;
  if (scrim == null) {
    return backdrop.pageColor;
  }
  final tint = resolved.scrimTint;
  return tint == null ? scrim : tint.withValues(alpha: scrim.a);
}

/// 导出长图使用的不透明底色：与当前预览页视觉底色保持一致。
///
/// - 选了纸色或无页面背景时与 [DiaryPreviewResolvedStyle.background] 相同；
/// - 纸张跟随主题且预览区域设了纯色背景时沿用该纯色；
/// - 纸张跟随主题且预览区域设了图片背景时取背景遮罩合成后的估计色（开了
///   “背景遮罩随基调染色”时基于未叠遮罩的图片均色单次叠上基调染色遮罩，不重复
///   叠加中性遮罩），保证超长图既与预览色调一致，又不会拉伸变形或出现平铺拼接线。
///
/// 在 `DiaryPreviewHostScope` 之外调用（如 `DiaryPreviewView._buildDetailPage`）
/// 时，经 [embedded] 显式告知是否嵌入双栏右栏。
Color diaryPreviewLongImageBackground(
  BuildContext context,
  DiaryPreviewResolvedStyle resolved, {
  bool? embedded,
}) {
  final backdrop = _yieldingBackdrop(context, resolved, embedded: embedded);
  if (backdrop == null) {
    return resolved.background.withValues(alpha: 1);
  }
  if (!backdrop.hasImage) {
    return backdrop.solidBarColor.withValues(alpha: 1);
  }
  final scrim = backdrop.deferredScrim;
  final tint = resolved.scrimTint;
  if (scrim != null && tint != null && scrim.a > 0) {
    final under =
        backdrop.imageBaseColor?.withValues(alpha: 1) ??
        _unblendScrim(backdrop.estimatedColor, scrim);
    return Color.alphaBlend(tint.withValues(alpha: scrim.a), under);
  }
  return backdrop.estimatedColor.withValues(alpha: 1);
}

Color _unblendScrim(Color blended, Color scrim) {
  final a = scrim.a;
  if (a <= 0 || a >= 1) {
    return blended.withValues(alpha: 1);
  }
  final inv = 1 - a;
  return Color.from(
    alpha: 1,
    red: ((blended.r - scrim.r * a) / inv).clamp(0.0, 1.0),
    green: ((blended.g - scrim.g * a) / inv).clamp(0.0, 1.0),
    blue: ((blended.b - scrim.b * a) / inv).clamp(0.0, 1.0),
  );
}

/// 预览页让位给的页面背景；不让位（选了纸色、上方没画背景、处在别的区域
/// 背景之下）时为 null。
AppPageBackdrop? _yieldingBackdrop(
  BuildContext context,
  DiaryPreviewResolvedStyle resolved, {
  bool? embedded,
}) {
  if (!resolved.paperFollowsTheme) {
    return null;
  }
  final backdrop = AppPageBackdrop.maybeOf(context);
  if (backdrop == null || !backdrop.hasBackground) {
    return null;
  }
  final isEmbedded = embedded ?? DiaryPreviewHostScope.isEmbedded(context);
  final applies = backdrop.area == AppBackgroundArea.preview || isEmbedded;
  return applies ? backdrop : null;
}

/// 一篇预览的页面外壳：纸色底（或让位给页面背景，见 [diaryPreviewPageColors]）
/// 的 Scaffold、整页主题（配色基调或纸张深浅
/// 不同时），以及叠在内容上的浮岛顶栏（[chrome]）、阅读进度线、回到顶部、
/// 可选的底部浮层（正文查找栏，贴着页面底边、键盘弹起时随正文区上移）与
/// 可选的遮罩（导出时的加载遮罩）。正式页面与设置页的实时预览共用，两处的
/// 外观因此一致。
class DiaryPreviewSurface extends StatelessWidget {
  const DiaryPreviewSurface({
    super.key,
    required this.resolved,
    required this.scrollController,
    required this.content,
    this.chrome,
    this.bottomBar,
    this.tocOverlay,
    this.tocCardOpen,
    this.overlay,
  });

  final DiaryPreviewResolvedStyle resolved;
  final ScrollController scrollController;
  final Widget content;

  /// 浮岛顶栏的内容；null 时不画浮岛（翻页器把浮岛提到所有页之上，见
  /// `DiaryPreviewPager`）。
  final DiaryPreviewChrome? chrome;

  /// 贴着页面底边的浮层（正文查找栏）；有它时“回到顶部”让位。
  final Widget? bottomBar;

  /// 标题目录覆盖层（#406）：放在 [DiaryPreviewTopBarHost] 内部，使单篇与
  /// 翻页器两种宿主下都能直接经 `FloatingTopBarCover` 查询遮挡并锁定浮岛。
  final Widget? tocOverlay;

  /// 目录浮动卡片是否打开：打开期间“回到顶部”按钮平滑隐藏让位。
  final ValueListenable<bool>? tocCardOpen;

  /// 铺满整页的最上层（不拦截时应自行 IgnorePointer）。
  final Widget? overlay;

  @override
  Widget build(BuildContext context) {
    final page = resolved.style.page;
    final overlay = this.overlay;
    final bottomBar = this.bottomBar;
    final chrome = this.chrome;
    final tocOverlay = this.tocOverlay;
    final bodyWithToc = tocOverlay == null
        ? content
        : Stack(
            fit: StackFit.expand,
            children: <Widget>[
              content,
              Positioned.fill(
                key: const ValueKey<String>('tocOverlay'),
                child: tocOverlay,
              ),
            ],
          );
    final scaffold = SnackBarClearanceHost(
      child: Scaffold(
        backgroundColor: diaryPreviewScaffoldColor(context, resolved),
        body: SafeArea(
          top: false,
          child: Stack(
            children: <Widget>[
              if (chrome == null)
                bodyWithToc
              else
                DiaryPreviewTopBarHost(
                  entry: DiaryPreviewChromeEntry(
                    chrome: chrome,
                    resolved: resolved,
                    barColor: diaryPreviewPageColors(context, resolved).bar,
                    scrollController: scrollController,
                  ),
                  child: bodyWithToc,
                ),
              // 叠层带 key：开关某一层时其余层的状态不会错位复用。
              if (page.progress == DiaryPreviewProgress.line)
                Positioned(
                  key: const ValueKey<String>('progress'),
                  top: MediaQuery.paddingOf(context).top,
                  left: 0,
                  right: 0,
                  child: DiaryPreviewProgressLine(controller: scrollController),
                ),
              if (page.backToTop && bottomBar == null)
                PositionedDirectional(
                  key: const ValueKey<String>('backToTop'),
                  end: 16,
                  bottom: 16,
                  child: DiaryPreviewBackToTop(
                    controller: scrollController,
                    suppressed: tocCardOpen,
                  ),
                ),
              if (bottomBar != null)
                Positioned(
                  key: const ValueKey<String>('bottomBar'),
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: SnackBarClearanceArea(child: bottomBar),
                ),
              if (overlay != null)
                Positioned.fill(
                  key: const ValueKey<String>('overlay'),
                  child: overlay,
                ),
            ],
          ),
        ),
      ),
    );
    // 换了配色基调或纸张深浅时整页换一套主题（见 DiaryPreviewResolvedStyle），
    // 默认样式时 resolved.theme 就是应用主题。始终包这一层：主题在两种之间
    // 切换时组件树结构不变，页面状态（滚动位置、正文控制器）得以保留。
    // 同步包上 DefaultSelectionStyle：Text / AppSelectionArea 只读它而不读
    // Theme.colorScheme，否则“心情色 + 纸书”或深浅翻转纸张里标题选区高亮会
    // 停留在外层 MaterialApp 的主题色（#570）。
    final colors = resolved.theme.colorScheme;
    final selectionTheme = resolved.theme.textSelectionTheme;
    return Theme(
      data: resolved.theme,
      child: DefaultSelectionStyle(
        selectionColor:
            selectionTheme.selectionColor ??
            colors.primary.withValues(alpha: 0.40),
        cursorColor: selectionTheme.cursorColor ?? colors.primary,
        child: scaffold,
      ),
    );
  }
}
