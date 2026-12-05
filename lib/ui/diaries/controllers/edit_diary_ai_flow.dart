// ignore_for_file: invalid_use_of_protected_member

part of 'package:node_diary/ui/diaries/pages/edit_diary_page.dart';

/// 编辑页的 AI 功能：写作面板（工具栏、`/` 菜单、选区菜单打开）、智能填写
/// （⋮ 菜单、标题旁按钮）与图片描述（正文图片菜单）。
///
/// 面板状态机：关闭 → 打开（建会话、记下选区、正文锁定、收起键盘）→ 生成
/// （会话流式接收，可停止）→ 应用（一次事务写回正文、关闭面板）或关闭
/// （会话释放，进行中的生成随之取消）。私密日记在用户没允许时不打开，只
/// 提示原因。
///
/// 生成中标识：
/// - AI 生成标题：标题旁按钮切换为加载态并可点击停止，同时在页面顶部挂出
///   [AiActivityPill]（滚出标题区也可见，可一键跳回或停止）；
/// - AI 推荐标签与心情：通过隐私确认后立即弹出 [showAiSuggestionLoadingSheet]
///   在面板内显示加载、停止与失败重试；
/// - AI 描述图片：通过隐私确认后在对应图片块叠放加载徽章（防重，菜单切换
///   为“停止描述图片”），同时在页面顶部挂出 [AiActivityPill]（可跳回图片
///   或停止）。
extension EditDiaryAiFlow on EditDiaryController {
  /// 发给 AI 的“这篇日记”：标题、正文、日期与心情、标签取编辑中的值。
  AiContextDiary aiDiarySnapshot() {
    final meta = _state._meta.value;
    final tags = _state.ref.read(tagListProvider).value ?? const <Tag>[];
    return AiContextDiary(
      diaryId: _state.widget.diaryId ?? '',
      title: _state._titleController.text,
      contentText: _state._currentContentText,
      createdAt: _state._draftPublishAt ?? DateTime.now(),
      isArchived: false,
      mood: meta.moodEmoji,
      weather: meta.weather,
      location: meta.location,
      tags: [
        for (final tag in tags)
          if (meta.tagIds.contains(tag.id)) tag.name,
      ],
    );
  }

  /// 当前编辑中的日记（含尚未落库的新建草稿）是否属于私密日记本。
  Future<bool> isCurrentDiaryPrivate() async {
    final ref = _state.ref;
    final diaryId = _state.widget.diaryId;
    if (diaryId != null &&
        await ref.read(appDatabaseProvider).isDiaryPrivate(diaryId)) {
      return true;
    }
    final notebookIds = _state._meta.value.notebookIds;
    if (notebookIds.isEmpty) return false;
    final hierarchy = NotebookHierarchy(
      await ref.read(appDatabaseProvider).getNotebooks(),
    );
    return notebookIds.any(
      (id) => hierarchy.effectiveVisibilityOf(id) != NotebookVisibility.normal,
    );
  }

  /// 这篇日记能不能用单篇 AI 功能：已有日记看它是否私密；新建日记看要
  /// 收进的日记本里有没有私密的。不能用时提示原因。
  Future<bool> _aiAllowed() async {
    final ref = _state.ref;
    if (ref.read(aiPreferencesProvider).privacy.allowPrivate) return true;
    final isPrivate = await isCurrentDiaryPrivate();
    if (!_state.mounted) return false;
    if (isPrivate) {
      _showHint(_state.context.l10n.aiPanelPrivateBlocked);
      return false;
    }
    return true;
  }

  /// 写作灵感权限判断（复用单篇 AI 隐私边界）。
  Future<bool> aiAllowedForPrompts() => _aiAllowed();

  void _upsertAiActivity(AiActivityItem item) {
    if (!_state.mounted) return;
    final current = _state._aiActivities.value;
    _state._aiActivities.value = <AiActivityItem>[
      for (final existing in current)
        if (existing.id != item.id) existing,
      item,
    ];
  }

  void _removeAiActivity(String id) {
    if (!_state.mounted) return;
    final current = _state._aiActivities.value;
    if (!current.any((item) => item.id == id)) return;
    _state._aiActivities.value = <AiActivityItem>[
      for (final existing in current)
        if (existing.id != id) existing,
    ];
  }

  void _setImageNodeDescribing(String nodeId, bool describing) {
    if (_state._contentController.isDisposed) return;
    final current = _state._contentController.describingImageNodeIds.value;
    if (describing) {
      if (current.contains(nodeId)) return;
      _state._contentController.describingImageNodeIds.value = <String>{
        ...current,
        nodeId,
      };
    } else {
      if (!current.contains(nodeId)) return;
      _state._contentController.describingImageNodeIds.value = <String>{
        for (final id in current)
          if (id != nodeId) id,
      };
    }
  }

  bool _hasImageAnchor(String nodeId) {
    if (!_state.mounted || _state._contentController.isDisposed) return false;
    if (_state._sourceMode) {
      return _state._sourceOffsetForImageNode(nodeId) != null;
    }
    for (final node in editor.walkDiaryEditorNodes(
      _state._contentController.document,
    )) {
      if (node.id == nodeId) return true;
    }
    return false;
  }

  /// 同步当前进行中的图片描述活动胶囊定位动作：在富文本/源码切换或编辑正文后，
  /// 有可用锚点时允许点胶囊跳回对应图片/媒体标记，无锚点时禁用点击但保留停止按钮。
  void syncImageActivityAnchors() {
    if (!_state.mounted || _state._aiImageTokens.isEmpty) return;
    final current = _state._aiActivities.value;
    if (current.isEmpty) return;
    var changed = false;
    final next = <AiActivityItem>[];
    for (final item in current) {
      if (!item.id.startsWith('image:')) {
        next.add(item);
        continue;
      }
      final key = item.id.substring('image:'.length);
      final canJump = !key.startsWith('image:') && _hasImageAnchor(key);
      final hadTap = item.onTap != null;
      if (canJump == hadTap) {
        next.add(item);
        continue;
      }
      changed = true;
      next.add(
        AiActivityItem(
          id: item.id,
          label: item.label,
          startedAt: item.startedAt,
          onStop: item.onStop,
          onTap: canJump ? () => _revealImageNode(key) : null,
          ready: item.ready,
          actionLabel: item.actionLabel,
        ),
      );
    }
    if (changed) _state._aiActivities.value = next;
  }

  void _revealImageNode(String nodeId) {
    if (!_state.mounted || _state._contentController.isDisposed) return;
    if (_state._sourceMode) {
      final offset = _state._sourceOffsetForImageNode(nodeId);
      if (offset != null) unawaited(_state._revealSourceOffset(offset));
      return;
    }
    for (final node in editor.walkDiaryEditorNodes(
      _state._contentController.document,
    )) {
      if (node.id == nodeId) {
        unawaited(_state._readingScroll.revealNode(node));
        return;
      }
    }
  }

  /// 图片与文字共用单篇权限判断，包含草稿的日记本与继承的私密性；在读取
  /// 图片和发请求之前拦截，避免图片菜单只看模块开关就上传私密内容。
  Future<String?> describeImageWithAi(String source, {String? nodeId}) async {
    final hasNodeId = nodeId != null && nodeId.isNotEmpty;
    final key = hasNodeId
        ? nodeId
        : 'image:${_state._aiImageTokens.length}:${source.hashCode}';
    if (_state._aiImageTokens.containsKey(key)) return null;
    if (!await _aiAllowed() || !_state.mounted) return null;
    // 异步权限检查返回后重新校验槽位，避免并发触发覆盖旧令牌导致无法停止。
    if (_state._aiImageTokens.containsKey(key)) return null;
    final token = HttpCancelToken();
    _state._aiImageTokens[key] = token;
    final activityId = 'image:$key';
    try {
      return await describeAiImage(
        _state.context,
        _state.ref,
        source,
        cancelToken: token,
        onRequestStarted: () {
          if (!_state.mounted ||
              !identical(_state._aiImageTokens[key], token) ||
              token.isCancelled) {
            return;
          }
          if (hasNodeId) _setImageNodeDescribing(nodeId, true);
          _upsertAiActivity(
            AiActivityItem(
              id: activityId,
              label: _state.context.l10n.aiImageDescribing,
              startedAt: DateTime.now(),
              onStop: () => stopDescribeImageWithAi(key),
              onTap: hasNodeId && _hasImageAnchor(nodeId)
                  ? () => _revealImageNode(nodeId)
                  : null,
            ),
          );
        },
      );
    } finally {
      // 仅当该请求仍持有当前槽位令牌时清理状态：停止后立即重新描述同一张图时，
      // 旧请求晚退出不得把新请求的徽章、胶囊与停止入口清掉。
      if (identical(_state._aiImageTokens[key], token)) {
        _state._aiImageTokens.remove(key);
        if (hasNodeId) _setImageNodeDescribing(nodeId, false);
        _removeAiActivity(activityId);
      }
    }
  }

  /// 图片菜单触发“AI 描述图片”的完整流程：请求描述、经 `diary_ai_editing.dart`
  /// 写回正文，并用编辑页上下文弹出带“撤销”的提示条（长文滚动导致原图片块
  /// 卸载后依然稳定展示撤销提示；若期间切到源码模式也会同步刷新源码）。
  Future<void> describeAndInsertImageWithAi(
    editor.Node node,
    String source,
  ) async {
    final targetId = node.id;
    final fallbackOriginalPath = node.path;
    final text = await describeImageWithAi(source, nodeId: targetId);
    if (text == null ||
        !_state.mounted ||
        _state._contentController.isDisposed ||
        _state._contentController.readOnly) {
      return;
    }
    final inSourceMode = _state._sourceMode;
    List<int>? fallbackPath = fallbackOriginalPath;
    if (inSourceMode) {
      final markOffset = _state._sourceOffsetForImageNode(targetId);
      _state._commitSourceToEditor();
      if (markOffset == null) {
        fallbackPath = null;
      } else if (_state._sourceSession != null) {
        final located = _state._sourceSession!.locateSourceOffset(markOffset);
        fallbackPath = located?.path;
      }
    }
    final inserted = insertDiaryAiImageDescription(
      _state._contentController,
      text: text,
      anchorNodeId: targetId,
      fallbackPath: fallbackPath,
    );
    if (inserted == null) return;
    if (inSourceMode) _state._refreshSourceFromEditor();
    if (!_state.mounted) return;
    final l10n = _state.context.l10n;
    unawaited(
      HomeHintVisibilityScope.showTrackedSnackBar(
        context: _state.context,
        snackBar: SnackBar(
          persist: false,
          content: Text(l10n.aiImageDescribed),
          action: SnackBarAction(
            label: l10n.commonUndo,
            onPressed: () {
              if (!_state.mounted ||
                  _state._contentController.isDisposed ||
                  _state._contentController.readOnly) {
                return;
              }
              final undoInSource = _state._sourceMode;
              if (undoInSource) _state._commitSourceToEditor();
              final undone = undoDiaryAiInsertedBlock(
                _state._contentController,
                inserted,
              );
              if (undone && undoInSource) _state._refreshSourceFromEditor();
            },
          ),
        ),
      ),
    );
  }

  /// 停止指定图片节点的 AI 描述任务（立即撤下徽章与活动胶囊）。
  void stopDescribeImageWithAi(String nodeId) {
    final token = _state._aiImageTokens.remove(nodeId);
    token?.cancel();
    _setImageNodeDescribing(nodeId, false);
    _removeAiActivity('image:$nodeId');
  }

  /// 停止正在进行的 AI 生成标题。
  void stopAiTitle() {
    final token = _state._aiTitleToken;
    _state._aiTitleToken = null;
    token?.cancel();
    if (_state.mounted) {
      _state._aiTitleGenerating.value = false;
      _removeAiActivity('title');
      if (_state._aiBusy) _state.setState(() => _state._aiBusy = false);
    }
  }

  /// 打开 / 关闭 AI 写作面板。[action] 给出时打开后立即执行它（`/` 菜单的
  /// “AI 续写”）。
  Future<void> toggleAiPanel({AiActionInfo? action}) async {
    if (_state._aiSession != null) {
      closeAiPanel();
      return;
    }
    if (_state._recordingPanelOpen || _state._mediaImportController.isBusy) {
      return;
    }
    // 先记下选区：确认私密时的 await 期间焦点可能变化。
    final selection = _state._contentController.selection;
    if (!await _aiAllowed() || !_state.mounted) return;
    if (_state._aiSession != null ||
        _state._recordingPanelOpen ||
        _state._mediaImportController.isBusy) {
      return;
    }
    final session = AiWritingSession(
      editor: _state._contentController,
      selection: selection,
    );
    _state.setState(() => _state._aiSession = session);
    FocusManager.instance.primaryFocus?.unfocus();
    if (action != null) await runAiAction(action);
  }

  void closeAiPanel() {
    final session = _state._aiSession;
    if (session == null) return;
    _state.setState(() => _state._aiSession = null);
    // 等面板这一帧卸载后再释放：面板的监听还挂在会话上。
    WidgetsBinding.instance.addPostFrameCallback((_) => session.dispose());
  }

  Future<void> runAiAction(AiActionInfo action) async {
    final session = _state._aiSession;
    if (session == null || !_state.mounted) return;
    final isPrivate = await isCurrentDiaryPrivate();
    if (!_state.mounted || !identical(_state._aiSession, session)) return;
    await runAiWriting(
      _state.context,
      _state.ref,
      session,
      action: action,
      diary: aiDiarySnapshot(),
      isPrivate: isPrivate,
    );
  }

  Future<void> runAiInstruction(String instruction) async {
    final session = _state._aiSession;
    if (session == null || !_state.mounted) return;
    final isPrivate = await isCurrentDiaryPrivate();
    if (!_state.mounted || !identical(_state._aiSession, session)) return;
    await runAiWriting(
      _state.context,
      _state.ref,
      session,
      instruction: instruction,
      diary: aiDiarySnapshot(),
      isPrivate: isPrivate,
    );
  }

  /// 写回结果并关闭面板：先解锁正文（面板打开时正文只读），再一次事务
  /// 写入，撤销一步回到原样。
  void applyAiResult(AiActionOutput output) {
    final session = _state._aiSession;
    if (session == null) return;
    final applied = session.apply(output);
    if (!applied) return;
    closeAiPanel();
    scheduleEditAutoSave();
    onCreateDraftInputChanged();
  }

  /// `/` 菜单的 AI 命令。
  Future<void> handleAiSlash(DiaryAiSlashCommand command) async {
    switch (command) {
      case DiaryAiSlashCommand.write:
        await toggleAiPanel();
      case DiaryAiSlashCommand.continueWriting:
        final l10n = _state.context.l10n;
        final prefs = _state.ref.read(aiPreferencesProvider);
        final action = aiWritingActions(
          l10n,
          l10n,
          prefs,
          includeHidden: true,
        ).firstWhere((item) => item.id == AiWritingAction.continueWriting.id);
        await toggleAiPanel(action: action);
      case DiaryAiSlashCommand.prompts:
        await _state._openAiPrompts();
    }
  }

  /// ⋮ 菜单与标题旁按钮：生成标题、推荐标签与心情。[titleOnly] 时在标题栏
  /// 与顶部活动胶囊显示进度并直接填入（可撤销）；否则通过隐私确认后立即弹出
  /// 建议面板在面板内加载并供勾选。
  Future<void> suggestWithAi({required bool titleOnly}) async {
    if (_state._aiBusy || !await _aiAllowed() || !_state.mounted) return;
    // 异步权限检查期间连点可能同时通过前面的 _aiBusy 门禁；回到此处再次校验，
    // 防止并发抢占并覆盖 _aiTitleToken，导致前一条在途请求失去停止入口。
    if (_state._aiBusy) return;
    final ref = _state.ref;
    final tags = ref.read(tagListProvider).value ?? const <Tag>[];
    final moods = ref.read(moodOptionsProvider).value ?? const <String>[];
    final tagNames = <String>[for (final tag in tags) tag.name];
    if (titleOnly) {
      await _suggestTitleOnly(tagNames: tagNames, moods: moods);
      return;
    }
    await _suggestMetaWithSheet(tags: tags, tagNames: tagNames, moods: moods);
  }

  Future<void> _suggestTitleOnly({
    required List<String> tagNames,
    required List<String> moods,
  }) async {
    if (_state._aiBusy || _state._aiTitleToken != null) return;
    final token = HttpCancelToken();
    _state._aiTitleToken = token;
    _state.setState(() => _state._aiBusy = true);
    AiSuggestion? suggestion;
    try {
      final isPrivate = await isCurrentDiaryPrivate();
      if (!_state.mounted || token.isCancelled) return;
      suggestion = await requestAiSuggestion(
        _state.context,
        _state.ref,
        diary: aiDiarySnapshot(),
        tags: tagNames,
        moods: moods,
        isPrivate: isPrivate,
        cancelToken: token,
        onRequestStarted: () {
          if (!_state.mounted ||
              !identical(_state._aiTitleToken, token) ||
              token.isCancelled) {
            return;
          }
          _state._aiTitleGenerating.value = true;
          _upsertAiActivity(
            AiActivityItem(
              id: 'title',
              label: _state.context.l10n.aiGeneratingTitle,
              startedAt: DateTime.now(),
              onStop: stopAiTitle,
              onTap: () => unawaited(
                _state._sourceMode
                    ? _state._revealSourceTop()
                    : _state._readingScroll.revealTop(),
              ),
            ),
          );
        },
      );
    } finally {
      // 仅当令牌仍归属本次请求时复位界面状态：停止后立即重新发起时，旧请求
      // 晚退出不得关闭新请求的加载按钮、移除活动胶囊或提前解锁 _aiBusy。
      if (identical(_state._aiTitleToken, token)) {
        _state._aiTitleToken = null;
        if (_state.mounted) {
          _state._aiTitleGenerating.value = false;
          _removeAiActivity('title');
          if (_state._aiBusy) _state.setState(() => _state._aiBusy = false);
        }
      }
    }
    if (token.isCancelled ||
        suggestion == null ||
        suggestion.isEmpty ||
        !_state.mounted) {
      return;
    }
    final title = suggestion.title;
    if (title == null) {
      _showHint(_state.context.l10n.aiSuggestNothing);
      return;
    }
    _applyAiTitle(title);
  }

  Future<void> _suggestMetaWithSheet({
    required List<Tag> tags,
    required List<String> tagNames,
    required List<String> moods,
  }) async {
    _state.setState(() => _state._aiBusy = true);
    AiSuggestionPrepared? prepared;
    try {
      final isPrivate = await isCurrentDiaryPrivate();
      if (!_state.mounted) return;
      prepared = await prepareAiSuggestion(
        _state.context,
        _state.ref,
        diary: aiDiarySnapshot(),
        tags: tagNames,
        moods: moods,
        isPrivate: isPrivate,
      );
    } finally {
      if (_state.mounted) _state.setState(() => _state._aiBusy = false);
    }
    if (prepared == null || !_state.mounted) return;
    final selectedNames = {
      for (final tag in tags)
        if (_state._meta.value.tagIds.contains(tag.id)) tag.name,
    };
    final ready = prepared;
    final choice = await showAiSuggestionLoadingSheet(
      _state.context,
      loader:
          (
            BuildContext sheetContext,
            HttpCancelToken token, {
            required bool isRetry,
            required VoidCallback onRequestStarted,
          }) async {
            AiSuggestionPrepared currentPrepared = ready;
            if (isRetry) {
              // 手动重试必须重新走 confirmAiSend，满足“每次都问”等隐私确认规则。
              final latestTags =
                  _state.ref.read(tagListProvider).value ?? const <Tag>[];
              final latestMoods =
                  _state.ref.read(moodOptionsProvider).value ??
                  const <String>[];
              final isPrivate = await isCurrentDiaryPrivate();
              if (!sheetContext.mounted || token.isCancelled) {
                throw const AiException(AiFailureKind.cancelled);
              }
              final refreshed = await prepareAiSuggestion(
                sheetContext,
                _state.ref,
                diary: aiDiarySnapshot(),
                tags: <String>[for (final tag in latestTags) tag.name],
                moods: latestMoods,
                isPrivate: isPrivate,
              );
              if (refreshed == null || token.isCancelled) {
                throw const AiException(AiFailureKind.cancelled);
              }
              currentPrepared = refreshed;
            }
            onRequestStarted();
            return executeAiSuggestion(currentPrepared, cancelToken: token);
          },
      selectedTags: selectedNames,
    );
    if (choice == null || choice.isEmpty || !_state.mounted) return;
    if (choice.title case final title?) _applyAiTitle(title);
    final names = [...choice.tags, ...choice.newTags];
    if (names.isNotEmpty) {
      final color = Theme.of(_state.context).colorScheme.primary.toARGB32();
      final result = await _state.ref
          .read(appDatabaseProvider)
          .ensureTagsByName([
            for (final name in names) (name: name, color: color),
          ]);
      for (final id in result.ids.values) {
        _state._meta.setTagSelected(id, true);
      }
    }
    if (choice.mood case final mood?) _state._meta.setMood(mood);
    if (_state.mounted) _showHint(_state.context.l10n.aiSuggestApplied);
  }

  /// 填入标题；原来有标题时提示条带撤销，恢复原标题。
  void _applyAiTitle(String title) {
    final previous = _state._titleController.text;
    _state._titleController.text = title;
    final l10n = _state.context.l10n;
    unawaited(
      HomeHintVisibilityScope.showTrackedSnackBar(
        context: _state.context,
        snackBar: SnackBar(
          persist: false,
          content: Text(l10n.aiSuggestTitleApplied),
          action: previous.isEmpty
              ? null
              : SnackBarAction(
                  label: l10n.commonUndo,
                  onPressed: () {
                    if (_state.mounted) _state._titleController.text = previous;
                  },
                ),
        ),
      ),
    );
  }
}
