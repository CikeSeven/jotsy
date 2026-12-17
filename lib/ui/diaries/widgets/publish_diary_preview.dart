import 'package:flutter/material.dart';
import '../controllers/diary_editor_controller.dart';
import 'diary_editor/diary_editor.dart';
import 'diary_editor/diary_sliver_page.dart';
import 'diary_pangu_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_style.dart';
import 'package:node_diary/ui/diaries/models/new_diary_draft.dart';
import 'package:node_diary/ui/diaries/providers/diary_preview_style_provider.dart';
import 'package:node_diary/ui/diaries/providers/diary_typography_provider.dart';

/// 发布页的标题与正文预览（只读），与编辑页、预览页同一套正文排版，所见即
/// 发布后的样子。
///
/// 正文在发布页不会变：文档解析、“有无可见内容”的判断与嵌入渲染器都只在
/// 创建时算一次；只有正文排版设置变化（监听 diaryTextAppearanceProvider）
/// 才重建。面板上的任何操作都不会重建这里。
class PublishDiaryPreview extends ConsumerStatefulWidget {
  const PublishDiaryPreview({
    super.key,
    required this.draft,
    this.readCover,
    this.scrollController,
    this.leadingSlivers = const <Widget>[],
    this.trailingSlivers = const <Widget>[],
    this.horizontalExtra = 0,
    this.keyboardDismissBehavior = ScrollViewKeyboardDismissBehavior.manual,
  });

  final NewDiaryDraft draft;

  /// 读取当前最新封面（如发布页底部面板刚更换封面后，正文点“查看”打开看图页
  /// 时能包含最新封面）；省略时回退到 [draft.cover]。
  final String? Function()? readCover;

  /// 提供时通过 `DiarySliverPageBuilder` 真虚拟化正文，并与 [leadingSlivers] /
  /// [trailingSlivers] 共享同一 `CustomScrollView`；省略时退回普通 `Column`（供单测直接嵌套）。
  final ScrollController? scrollController;
  final List<Widget> leadingSlivers;
  final List<Widget> trailingSlivers;
  final double horizontalExtra;
  final ScrollViewKeyboardDismissBehavior keyboardDismissBehavior;

  @override
  ConsumerState<PublishDiaryPreview> createState() =>
      _PublishDiaryPreviewState();
}

class _PublishDiaryPreviewState extends ConsumerState<PublishDiaryPreview> {
  late final DiaryEditorController _controller;
  late final bool _hasVisibleContent;
  @override
  void initState() {
    super.initState();
    _controller = DiaryEditorController.fromContent(
      widget.draft.contentDocJson,
      readOnly: true,
    )..imageViewerCoverSource = _currentCoverSource;
    _hasVisibleContent = _controller.hasContent;
  }

  String? _currentCoverSource() =>
      widget.readCover?.call() ?? widget.draft.cover;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appearance = ref.watch(diaryTextAppearanceProvider);
    final foldLongImages = ref.watch(
      diaryPreviewBehaviorProvider.select(
        (b) => b.longImageMode == DiaryPreviewLongImageMode.fold,
      ),
    );
    final theme = Theme.of(context);
    final title = widget.draft.title.trim();
    final titleWidget = DiaryPanguText(
      title.isEmpty ? context.l10n.autoT0095 : title,
      panguSpacing: appearance.typography.panguSpacing,
      style: appearance.titleStyle(
        theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800),
      ),
    );
    final scrollController = widget.scrollController;
    if (scrollController != null) {
      final horizontal = 16.0 + widget.horizontalExtra;
      final headerSlivers = <Widget>[
        ...widget.leadingSlivers,
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(horizontal, 4, horizontal, 16),
            child: titleWidget,
          ),
        ),
      ];
      if (!_hasVisibleContent) {
        return CustomScrollView(
          controller: scrollController,
          keyboardDismissBehavior: widget.keyboardDismissBehavior,
          slivers: <Widget>[
            ...headerSlivers,
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: horizontal),
                child: Text(
                  context.l10n.autoT0139,
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ),
            ...widget.trailingSlivers,
          ],
        );
      }
      return DiaryEditor(
        controller: _controller,
        appearance: appearance,
        scrollController: scrollController,
        foldLongImages: foldLongImages,
        sliverPage: DiarySliverPageConfig(
          headerSlivers: headerSlivers,
          footerSlivers: widget.trailingSlivers,
          keyboardDismissBehavior: widget.keyboardDismissBehavior,
          bodyHorizontalPadding: horizontal,
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          titleWidget,
          const SizedBox(height: 16),
          if (!_hasVisibleContent)
            Text(context.l10n.autoT0139, style: theme.textTheme.bodyMedium)
          else
            DiaryEditor(
              controller: _controller,
              appearance: appearance,
              shrinkWrap: true,
              foldLongImages: foldLongImages,
            ),
        ],
      ),
    );
  }
}
