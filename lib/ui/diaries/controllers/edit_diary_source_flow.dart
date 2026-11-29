// ignore_for_file: invalid_use_of_protected_member

part of 'package:node_diary/ui/diaries/pages/edit_diary_page.dart';

/// 源码模式下的解析缓存：避免防抖期间多次读取 JSON / 纯文本重复解析整篇文档。
typedef _DiarySourceSnapshot = ({
  String text,
  bool defaultMediaThumbnail,
  Map<String, Object?> document,
  String json,
  String plainText,
  bool changed,
});

/// 编辑页的“Markdown 源码”视图切换（#427）：在所见即所得富文本与对称 Markdown
/// 源码之间切换，支持直接查看与编辑，切回富文本时以单次可撤销事务无损写回。
///
/// 输入：当前正文块文档（`DiaryEditorController`）与用户在源码输入框里的文字；
/// 输出：顶栏切换按钮、源码编辑器组件与同步后的持久化快照；
/// 副作用：切换时管理焦点与面板冲突，编辑源码时排程草稿/自动保存或更新手动保存
/// 未保存状态，切回富文本或同步媒体/灵感前以独立可撤销事务写入正文。
extension _EditDiarySourceFlow on _EditDiaryPageState {
  /// 当前正文是否有可见内容（供草稿非空校验、模板套用与 AI 标题按钮共用）。
  bool get _hasBodyContent {
    if (!_sourceMode) return _contentController.hasContent;
    final session = _sourceSession;
    if (session == null || _sourceController.text == session.initialText) {
      return _contentController.hasContent;
    }
    return diaryBlocksHaveVisibleContent(_resolveSourceSnapshot().document);
  }

  /// 计算（或命中缓存）当前源码对应的块文档、存储 JSON 与纯文本镜像。
  _DiarySourceSnapshot _resolveSourceSnapshot() {
    final text = _sourceController.text;
    final defaultThumb = _contentController.defaultMediaThumbnail;
    final cached = _sourceSnapshotCache;
    if (cached != null &&
        cached.text == text &&
        cached.defaultMediaThumbnail == defaultThumb) {
      return cached;
    }
    final session = _sourceSession;
    if (session == null) {
      final doc = _contentController.document.toJson();
      final snapshot = (
        text: text,
        defaultMediaThumbnail: defaultThumb,
        document: doc,
        json: _contentController.contentJson,
        plainText: _contentController.plainText,
        changed: false,
      );
      _sourceSnapshotCache = snapshot;
      return snapshot;
    }
    final applied = session.apply(text, defaultMediaThumbnail: defaultThumb);
    final snapshot = applied.changed
        ? (
            text: text,
            defaultMediaThumbnail: defaultThumb,
            document: applied.document,
            json: encodeDiaryBlocks(applied.document),
            plainText: diaryBlocksPlainText(applied.document),
            changed: true,
          )
        : (
            text: text,
            defaultMediaThumbnail: defaultThumb,
            document: applied.document,
            json: _contentController.contentJson,
            plainText: _contentController.plainText,
            changed: false,
          );
    _sourceSnapshotCache = snapshot;
    return snapshot;
  }

  void _onSourceTextChanged() {
    if (!_sourceMode || _syncingSourceText) return;
    _sourceSnapshotCache = null;
    _controller.onCreateDraftInputChanged();
  }

  /// 右上角顶栏与桌面 `Ctrl / ⌘ + /` 的统一入口。
  void _toggleSourceMode() {
    if (_saving ||
        _recordingPanelOpen ||
        _sourceImportLocked ||
        _mediaImportController.isBusy ||
        _mindMapSession != null) {
      return;
    }
    if (_sourceMode) {
      _exitSourceMode();
    } else {
      _enterSourceMode();
    }
  }

  /// 进入 Markdown 源码模式：收起富文本专属浮层，基于当前块文档生成对称源码。
  void _enterSourceMode() {
    if (_sourceMode || _mindMapSession != null) return;
    _readingToc.closeOverlayIfOpen();
    _contentController.blockSelection.exit(DiaryBlockSelectionExit.release);
    if (_findOpen) {
      _contentController.find.close();
      _findExitPending = false;
    }
    if (_recordingPanelOpen) _closeRecordingPanel();
    if (_aiPanelOpen) _controller.closeAiPanel();
    if (_metaPanelOpen) unawaited(_editPanelController.collapse());

    final hadBodyFocus = _contentFocusNode.hasFocus;
    final session = DiaryMarkdownSourceSession.fromDocument(
      _contentController.document.toJson(),
      context.l10n,
    );
    _syncingSourceText = true;
    try {
      _sourceController.resetSource(
        session.initialText,
        embedMarks: session.marks,
      );
    } finally {
      _syncingSourceText = false;
    }
    _sourceSnapshotCache = null;
    setState(() {
      _sourceSession = session;
      _sourceMode = true;
    });
    if (hadBodyFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _sourceMode) _sourceFocusNode.requestFocus();
      });
    }
  }

  /// 退出 Markdown 源码模式：若有实质改动则以单次可撤销事务写回块文档。
  void _exitSourceMode({bool restoreFocus = true}) {
    if (!_sourceMode) return;
    final hadSourceFocus = _sourceFocusNode.hasFocus;
    _commitSourceToEditor();
    setState(() {
      _sourceMode = false;
      _sourceSession = null;
      _sourceSnapshotCache = null;
    });
    if (restoreFocus && hadSourceFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_sourceMode) _contentFocusNode.requestFocus();
      });
    }
  }

  /// 将当前源码修改以独立可撤销事务写回 [_contentController]（无改动时跳过，
  /// 保留原撤销栈）。
  ///
  /// 始终记录撤销：若以 `recordUndo: false` 整篇替换，历史富文本撤销项仍指向
  /// 替换前的旧块路径，后续继续撤销会写错段落。若写回后仍停留在源码模式
  /// （如媒体导入或 AI 灵感插入前预提交），同步推进 [_sourceSession] 基线，
  /// 避免稍后切回富文本时重复压入同一份撤销记录。
  void _commitSourceToEditor() {
    if (!_sourceMode || _sourceSession == null) return;
    final snapshot = _resolveSourceSnapshot();
    if (!snapshot.changed) return;
    _contentController.replaceDocument(
      snapshot.document,
      recordUndo: true,
      updateSelection: true,
    );
    _sourceSession = DiaryMarkdownSourceSession.fromDocument(
      snapshot.document,
      context.l10n,
    );
    _sourceSnapshotCache = null;
  }

  /// 当 [_contentController] 在外部发生更新（如重载、套用模板、插入媒体/灵感）
  /// 且当前停留在源码模式时，按最新块文档刷新源码会话与文本框。
  void _refreshSourceFromEditor() {
    if (!_sourceMode || !mounted) return;
    final session = DiaryMarkdownSourceSession.fromDocument(
      _contentController.document.toJson(),
      context.l10n,
    );
    _syncingSourceText = true;
    try {
      _sourceController.resetSource(
        session.initialText,
        embedMarks: session.marks,
      );
    } finally {
      _syncingSourceText = false;
    }
    _sourceSession = session;
    _sourceSnapshotCache = null;
  }

  /// 源码模式下的回到顶部（阅读式浮岛标题胶囊点按）。
  Future<void> _revealSourceTop() async {
    if (!_sourceScrollController.hasClients) return;
    final duration = ExpressiveMotion.duration(
      context,
      ExpressiveMotion.medium,
    );
    if (duration == Duration.zero) {
      _sourceScrollController.jumpTo(0);
      return;
    }
    await _sourceScrollController.animateTo(
      0,
      duration: duration,
      curve: ExpressiveMotion.spatial,
    );
  }

  /// 右上角顶栏的“Markdown 源码 / 富文本”切换按钮：富文本时为 `code`，
  /// 源码模式时切为主色 `eye`，以 [ExpressiveIconSwap] 平滑过渡。
  Widget _buildSourceModeToggleButton() {
    final l10n = context.l10n;
    final busy =
        _saving ||
        _recordingPanelOpen ||
        _sourceImportLocked ||
        _mediaImportController.isBusy;
    final active = _sourceMode;
    return IconButton(
      tooltip: active
          ? l10n.diaryEditorRichTextMode
          : l10n.diaryEditorSourceMode,
      onPressed: busy ? null : _toggleSourceMode,
      icon: ExpressiveIconSwap(
        switchKey: active,
        child: active
            ? FaIcon(
                FontAwesomeIcons.eye,
                size: 16,
                color: Theme.of(context).colorScheme.primary,
              )
            : const FaIcon(FontAwesomeIcons.code, size: 16),
      ),
    );
  }

  /// 源码模式的整页正文（共用同一份页头、页尾与左右边距）。
  Widget _buildSourceEditor(
    BuildContext context, {
    required double gutter,
    required bool contentLocked,
    required DiaryTextAppearance appearance,
    required Widget header,
    required Widget footer,
    required Color? bodyColor,
  }) {
    return DiaryMarkdownSourceEditor(
      controller: _sourceController,
      focusNode: _sourceFocusNode,
      scrollController: _sourceScrollController,
      appearance: appearance,
      gutter: gutter,
      header: header,
      footer: footer,
      placeholder: context.l10n.autoT0133,
      bottomCover: _editorBottomCover(),
      bodyColor: bodyColor,
      readOnly:
          contentLocked || _sourceImportLocked || _mediaImportController.isBusy,
    );
  }
}
