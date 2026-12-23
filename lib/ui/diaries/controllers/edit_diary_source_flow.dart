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
/// 副作用：切换时保持双向滚动与光标锚点对齐并处理焦点/面板冲突，编辑源码时排程
/// 草稿/自动保存或更新手动保存未保存状态，切回富文本或同步媒体/灵感前以独立可撤销
/// 事务写入正文。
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

  /// 进入 Markdown 源码模式：收起富文本专属浮层，基于当前块文档生成对称源码，
  /// 并把滚动位置与可见光标对齐到切走前的屏幕位置。
  void _enterSourceMode() {
    if (_sourceMode || _mindMapSession != null) return;
    final syncGen = ++_sourceScrollSyncGeneration;
    _readingScrollMemory?.onUserInteraction();

    final hadBodyFocus = _contentFocusNode.hasFocus;
    final session = DiaryMarkdownSourceSession.fromDocument(
      _contentController.document.toJson(),
      context.l10n,
    );
    // 必须在关闭面板与卸载富文本编辑器之前采样视口与光标坐标。
    final anchor = captureRichToSourceAnchor(
      scrollHandle: _readingScroll,
      controller: _contentController,
      session: session,
      hadBodyFocus: hadBodyFocus,
    );

    _readingToc.closeOverlayIfOpen();
    _contentController.blockSelection.exit(DiaryBlockSelectionExit.release);
    if (_findOpen) {
      _contentController.find.close();
      _findExitPending = false;
    }
    if (_recordingPanelOpen) _closeRecordingPanel();
    if (_aiPanelOpen) _controller.closeAiPanel();
    if (_metaPanelOpen) unawaited(_editPanelController.collapse());

    _syncingSourceText = true;
    try {
      _sourceController.resetSource(
        session.initialText,
        embedMarks: session.marks,
        selectionOffset: anchor.sourceCaretOffset,
      );
    } finally {
      _syncingSourceText = false;
    }
    _sourceSnapshotCache = null;
    setState(() {
      _sourceSession = session;
      _sourceMode = true;
    });
    _controller.syncImageActivityAnchors();
    scheduleSourceScrollRestore(
      anchor: anchor,
      session: session,
      scrollController: _sourceScrollController,
      fieldKey: _sourceFieldKey,
      isActive: () =>
          mounted && _sourceMode && syncGen == _sourceScrollSyncGeneration,
      requestFocus: () {
        if (!_sourceFocusNode.hasFocus) _sourceFocusNode.requestFocus();
      },
    );
  }

  /// 退出 Markdown 源码模式：捕获当前源码滚动位置与光标，若有实质改动则以单次
  /// 可撤销事务写回块文档，并让新挂载的富文本编辑器停在同一位置。
  void _exitSourceMode({bool restoreFocus = true}) {
    if (!_sourceMode) return;
    final syncGen = ++_sourceScrollSyncGeneration;
    final hadSourceFocus = _sourceFocusNode.hasFocus;
    final editedMarkdown = _sourceController.text;
    final sourceSelection = _sourceController.selection;
    final snapshot = _resolveSourceSnapshot();
    final canonicalSession = snapshot.changed || _sourceSession == null
        ? DiaryMarkdownSourceSession.fromDocument(
            snapshot.document,
            context.l10n,
          )
        : _sourceSession!;
    final targetDoc = snapshot.changed
        ? editor.Document.fromJson(snapshot.document)
        : _contentController.document;
    // 必须在卸载源码编辑器之前从活着的 RenderEditable 采样。
    final anchor = captureSourceToRichAnchor(
      scrollController: _sourceScrollController,
      editable: findSourceRenderEditable(_sourceFieldKey.currentContext),
      editedMarkdown: editedMarkdown,
      sourceSelection: sourceSelection,
      hadSourceFocus: hadSourceFocus,
      canonicalSession: canonicalSession,
      targetDocument: targetDoc,
    );

    if (snapshot.changed) {
      _contentController.replaceDocument(
        snapshot.document,
        recordUndo: true,
        updateSelection: true,
        afterSelection: anchor.targetSelection,
      );
    } else if (anchor.targetSelection != null) {
      _contentController.state.selection = anchor.targetSelection;
    }

    final doc = _contentController.document;
    // 首帧一律以视口顶缘锚点（alignment == 0）挂载，避免在 ScrollablePositionedList
    // 中留下非零 Viewport.anchor，导致后续收起软键盘时页面整体下移（#434）；
    // 光标行的屏幕纵坐标由下面的 scheduleRichScrollRestore 按像素对齐。
    final nextInitialIndex = resolveEditorInitialScrollIndex(
      doc,
      anchor.topAnchor,
      hasHeader: true,
    );
    final int fallbackScrollIndex;
    if (anchor.caretDyInViewport != null &&
        anchor.caretBlockIndex != null &&
        doc.root.children.isNotEmpty) {
      final clamped = anchor.caretBlockIndex!.clamp(
        0,
        doc.root.children.length - 1,
      );
      fallbackScrollIndex = 1 + diaryThumbnailRowLeader(doc.root, clamped);
    } else {
      fallbackScrollIndex = nextInitialIndex;
    }

    setState(() {
      _initialScrollIndex = nextInitialIndex;
      _sourceMode = false;
      _sourceSession = null;
      _sourceSnapshotCache = null;
    });
    // 切回富文本后清空源码输入控制器，避免保留整篇 Markdown 副本直到退出编辑页。
    _sourceController.clear();
    _controller.syncImageActivityAnchors();
    scheduleRichScrollRestore(
      anchor: anchor,
      scrollHandle: _readingScroll,
      controller: _contentController,
      fallbackScrollIndex: fallbackScrollIndex,
      restoreFocus: restoreFocus && anchor.restoreFocus,
      isActive: () =>
          mounted && !_sourceMode && syncGen == _sourceScrollSyncGeneration,
      requestFocus: () {
        if (!_contentFocusNode.hasFocus) _contentFocusNode.requestFocus();
      },
    );
  }

  /// 在源码模式下直接退出编辑页时，把当前源码视口锚点写入滚动记忆，确保底层
  /// 预览页回到与源码一致的位置。
  void _recordSourceScrollPositionForExit() {
    if (!_sourceMode ||
        !_isEditEntry ||
        !_rememberScrollPosition ||
        _readingScrollStore == null ||
        widget.diaryId == null) {
      return;
    }
    final snapshot = _resolveSourceSnapshot();
    final canonicalSession = snapshot.changed || _sourceSession == null
        ? DiaryMarkdownSourceSession.fromDocument(
            snapshot.document,
            context.l10n,
          )
        : _sourceSession!;
    final captured = captureSourceScrollPosition(
      scrollController: _sourceScrollController,
      editable: findSourceRenderEditable(_sourceFieldKey.currentContext),
      editedMarkdown: _sourceController.text,
      canonicalSession: canonicalSession,
    );
    if (!captured.measurable) return;
    _readingScrollStore!.record(
      widget.diaryId!,
      captured.position,
      writer: _sourceFieldKey,
      flush: true,
    );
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
  /// 且当前停留在源码模式时，按最新块文档刷新源码会话与文本框，尽量保留当前光标位置。
  void _refreshSourceFromEditor() {
    if (!_sourceMode || !mounted) return;
    final previousText = _sourceController.text;
    final previousSelection = _sourceController.selection;
    final session = DiaryMarkdownSourceSession.fromDocument(
      _contentController.document.toJson(),
      context.l10n,
    );
    final richSel = _contentController.selection;
    final nextOffset =
        (richSel == null
            ? null
            : session.sourceOffsetForPosition(
                richSel.end.path,
                richSel.end.offset,
              )) ??
        (previousSelection.isValid
            ? mapEditedSourceOffsetToCanonical(
                editedMarkdown: previousText,
                editedOffset: previousSelection.extentOffset,
                canonicalMarkdown: session.initialText,
              )
            : 0);
    _syncingSourceText = true;
    try {
      _sourceController.resetSource(
        session.initialText,
        embedMarks: session.marks,
        selectionOffset: nextOffset,
      );
    } finally {
      _syncingSourceText = false;
    }
    _sourceSession = session;
    _sourceSnapshotCache = null;
    _controller.syncImageActivityAnchors();
  }

  /// 返回指定图片节点在当前源码文本框中的 UTF-16 字符偏移；未处于源码模式、
  /// 节点不存在或对应媒体占位标记已被删去时返回 null。
  int? _sourceOffsetForImageNode(String nodeId) {
    if (!_sourceMode || _contentController.isDisposed) return null;
    final session = _sourceSession;
    if (session == null) return null;
    editor.Node? node;
    for (final item in editor.walkDiaryEditorNodes(
      _contentController.document,
    )) {
      if (item.id == nodeId) {
        node = item;
        break;
      }
    }
    if (node == null) return null;
    final mark = session.markForPath(node.path);
    if (mark == null) return null;
    final index = _sourceController.text.indexOf(mark);
    return index < 0 ? null : index;
  }

  /// 源码模式下平滑滚到指定字符偏移附近（留出顶栏与活动胶囊间距）。
  Future<void> _revealSourceOffset(int charOffset) async {
    final target = resolveSourceOffsetScrollTarget(
      scrollController: _sourceScrollController,
      editable: findSourceRenderEditable(_sourceFieldKey.currentContext),
      charOffset: charOffset,
      textLength: _sourceController.text.length,
      topPadding:
          MediaQuery.viewPaddingOf(context).top + FloatingTopBar.extent + 56,
    );
    if (target == null) return;
    final duration = ExpressiveMotion.duration(
      context,
      ExpressiveMotion.medium,
    );
    if (duration == Duration.zero) {
      _sourceScrollController.jumpTo(target);
      return;
    }
    await _sourceScrollController.animateTo(
      target,
      duration: duration,
      curve: ExpressiveMotion.spatial,
    );
  }

  /// 源码模式下的回到顶部（阅读式浮岛标题胶囊 / AI 标题活动胶囊点按）。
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

  /// 源码模式下的滚到底部页尾（AI 回应活动胶囊点按）。
  Future<void> _revealSourceBottom() async {
    if (!_sourceScrollController.hasClients) return;
    final target = _sourceScrollController.position.maxScrollExtent;
    final duration = ExpressiveMotion.duration(
      context,
      ExpressiveMotion.medium,
    );
    if (duration == Duration.zero) {
      _sourceScrollController.jumpTo(target);
      return;
    }
    await _sourceScrollController.animateTo(
      target,
      duration: duration,
      curve: ExpressiveMotion.spatial,
    );
  }

  /// 右上角顶栏的“Markdown 源码 / 富文本”切换按钮：富文本时为 `markdown`
  /// （与工具栏“行内代码”的 `code` 区分，#460），源码模式时切为主色 `eye`，
  /// 以 [ExpressiveIconSwap] 平滑过渡。
  FloatingIslandButton _buildSourceModeToggleButton() {
    final l10n = context.l10n;
    final busy =
        _saving ||
        _recordingPanelOpen ||
        _sourceImportLocked ||
        _mediaImportController.isBusy;
    final active = _sourceMode;
    return FloatingIslandButton(
      id: 'toggleSourceMode',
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
            : const FaIcon(FontAwesomeIcons.markdown, size: 16),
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
      fieldKey: _sourceFieldKey,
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
