// ignore_for_file: library_private_types_in_public_api, invalid_use_of_protected_member

part of 'package:node_diary/ui/diaries/pages/edit_diary_page.dart';

/// 编辑页业务控制器。
///
/// 职责边界：
/// - 新建模式：草稿箱里这一份草稿的自动保存、续写恢复与发布后删除；
/// - 协调已有笔记的自动 / 手动保存、删除与新建发布跳转链路；
/// - 不构建 UI，仅协调页面状态与数据层。
class EditDiaryController {
  EditDiaryController(this._state) {
    _editAutoSave = DebouncedAutoSaveController<EditDiarySnapshot>(
      debounce: const Duration(milliseconds: 500),
      readSnapshot: _captureEditSnapshot,
      writeSnapshot: _persistEditSnapshot,
      onError: (error) {
        if (_state.mounted) {
          _showHint(_state.context.l10n.autoT0087(error.toString()));
        }
      },
      // 设置为手动保存时只在点保存时写库（见 EditDiaryPersistenceFlow）。
      manual: () => manualEditSave,
      confirmManualExit: _confirmDesktopExit,
    );
    _draftAutoSave = DebouncedAutoSaveController<NewDiaryDraftSnapshot>(
      debounce: const Duration(milliseconds: 1300),
      // 只套用了模板、或带进来的内容还没动过，不算草稿（见 createSnapshotOf）。
      readSnapshot: () => createSnapshotOf(_state._currentCreateDraft),
      writeSnapshot: _persistCreateDraft,
      // 快照保持未存，下一次输入、返回或切后台重试；桌面失败会阻止窗口
      // 关闭，必须给出原因，不能让用户只看到关闭按钮没有反应。
      onError: (error) {
        debugPrint('Create draft autosave failed: $error');
        if (AppPlatform.isDesktop && _state.mounted) {
          _showHint(_state.context.l10n.autoT0087(error.toString()));
        }
      },
    );
  }

  /// 页面状态引用，承载控制器需要读写的输入与临时状态。
  final _EditDiaryPageState _state;
  late final DebouncedAutoSaveController<EditDiarySnapshot> _editAutoSave;
  (String, int, String?)? _lastEditInput;
  late final DebouncedAutoSaveController<NewDiaryDraftSnapshot> _draftAutoSave;

  /// 编辑态发表时间文案（精确到分钟）；详情回填前为 null。
  String? get publishTimeLabelForEdit {
    final publishAt = _state._draftPublishAt;
    if (publishAt == null) {
      return null;
    }
    return _state.context.l10n.formatDateTimeMinute(
      publishAt,
      boundary: _state.ref.read(diaryDayBoundaryProvider),
    );
  }

  /// 替换正文控制器时同步管理监听，避免旧控制器泄漏。
  void replaceContentController(editor.DiaryEditorController nextController) {
    _state._mediaImportController.cancel();
    _state._contentController.removeListener(onCreateDraftInputChanged);
    _state._contentController.dispose();
    _state._contentController = nextController;
    _state._contentController.imageCoverActions = _state._imageCoverActions;
    _state._contentController.imageViewerCoverSource = currentCoverSource;
    _state._contentController.addListener(onCreateDraftInputChanged);
    _state._readingQuoteAnnotations.attachEditor(nextController);
    _state._readingToc.updateEditorController(nextController);
    if (_state._sourceMode) {
      _state._refreshSourceFromEditor();
    }
  }

  /// 新建草稿的快照：只套用了模板（`snapshotFor`）或带进来的初始内容
  /// （[EditDiaryPage.createSeed]）原样未动时按“没有内容”处理——自动保存不
  /// 写草稿、返回不留草稿，“返回时直接发表”也不发表。
  NewDiaryDraftSnapshot createSnapshotOf(NewDiaryDraft draft) {
    final snapshot = _state._templates.snapshotFor(draft);
    final seed = _state._createSeedBaseline;
    if (seed == null ||
        !snapshot.hasContent ||
        draft.title != seed.$1 ||
        draft.contentDocJson != seed.$2) {
      return snapshot;
    }
    return (
      payload: snapshot.payload,
      title: snapshot.title,
      contentText: snapshot.contentText,
      hasContent: false,
    );
  }

  /// 填进带进来的初始内容，并记下填好后的样子作为“原样未动”的基准。
  void applyCreateSeed(EditDiaryCreateSeed seed) {
    editor.Document document;
    try {
      document = editor.diaryEditorDocument(seed.contentDocJson);
    } catch (_) {
      document = editor.diaryEditorDocument('');
    }
    _state.setState(() {
      _state._titleController.text = seed.title;
      replaceContentController(
        editor.DiaryEditorController(
          document: document,
          selection: editor.Selection.single(path: [0], startOffset: 0),
          linkSource: _state._linkSource,
        ),
      );
    });
    final seeded = _state._currentCreateDraft;
    _state._createSeedBaseline = (seeded.title, seeded.contentDocJson);
  }

  /// 新建模式保存草稿，已有笔记直接自动保存；详情回填阶段不触发写入。
  void onCreateDraftInputChanged() {
    syncImageActivityAnchors();
    if (_state._isCreateEntry) {
      _state._templates.onEditorChanged();
      scheduleCreateDraftAutoSave();
      return;
    }
    if (AppPlatform.isIOS && _state._isEditEntry) {
      // 标题、正文、源码都把选区变化与输入发给同一个监听者。纯选区变化
      // 由 PopScope 独立监听，不应重启保存计时、撤销已经确认的落盘状态。
      final input = _editInput;
      if (_lastEditInput == input) return;
      _lastEditInput = input;
    }
    scheduleEditAutoSave();
  }

  /// 1.3 秒防抖自动保存草稿；续写的草稿在恢复完成前不排程（见
  /// [prepareCreateEntry]）。
  void scheduleCreateDraftAutoSave() => _draftAutoSave.schedule();

  /// 立即补存防抖窗口里的输入（返回、切后台、页面销毁时调用）。
  Future<bool> flushCreateDraft() => _draftAutoSave.flush();

  /// 写入草稿表：有内容时新建或更新这一份；内容删光时删除这一行，但保留
  /// id——接着再写字仍是同一份草稿（按同一 id 重新插入），不会多出一份。
  ///
  /// 页面卸载后仍可能执行（返回时补存），只用页面初始化时缓存的数据库。
  Future<void> _persistCreateDraft(NewDiaryDraftSnapshot snapshot) async {
    final database = _state._database;
    if (!snapshot.hasContent) {
      final draftId = _state._createDraftId;
      if (draftId != null) await database.deleteDiaryDrafts([draftId]);
      return;
    }
    _state._createDraftId = await database.saveDiaryDraft(
      draftId: _state._createDraftId,
      title: snapshot.title,
      contentText: snapshot.contentText,
      payload: snapshot.payload,
    );
  }

  /// 新建页初始化：先沿用上次选择的地址层级，再按需恢复草稿。两步串行，
  /// 草稿里保存的层级一定覆盖默认值，而不依赖两个异步回调的执行顺序。
  /// 新建页不展示面板，层级只随草稿带进发布页，因此无需 setState。
  ///
  /// 自动保存的基线在内容就位后才设定：新建空白取空白页，续写取恢复后的
  /// 内容。在那之前输入不会排程写入——否则恢复前打的几个字可能先把这份
  /// 草稿覆盖成只剩这几个字；只打开不修改也不会刷新草稿的编辑时间。
  Future<void> prepareCreateEntry({required String? draftId}) async {
    final precision = await DiaryLocationPreference.load(_state.ref);
    if (!_state.mounted) return;
    _state._meta.setPrecision(precision);
    if (draftId != null) {
      final restored = await restoreCreateDraft(draftId);
      if (!_state.mounted) return;
      // 这份草稿已不在（例如刚在别处删除）：当作新建空白，另存一份新草稿。
      if (!restored) _state._createDraftId = null;
    } else if (_state.widget.createSeed case final seed?) {
      // 带进来的内容代替模板；原样未动不算草稿（见 createSnapshotOf）。
      applyCreateSeed(seed);
    } else if (_state.widget.createInitialAction ==
        DiaryCreateInitialAction.mindMap) {
      // 直接新建思维导图不自动套用文字模板，保持空白正文以便立即切入导图。
    } else {
      // 入口带来的模板或自动套用的模板要算进基线：原样未动时它不是草稿。
      await applyInitialTemplate();
      if (!_state.mounted) return;
    }
    _draftAutoSave.initialize(_state._currentCreateDraft.toSnapshot());
    // 等待期间若已输入，基线已含这些内容；再排一次，让它们按正常防抖落盘。
    _draftAutoSave.schedule();
  }

  /// 从草稿箱读出 [draftId] 并填进编辑页；返回是否恢复成功。
  Future<bool> restoreCreateDraft(String draftId) async {
    final database = _state._database;
    final row = await database.getDiaryDraft(draftId);
    if (row == null || !_state.mounted) {
      return false;
    }

    try {
      final decoded = jsonDecode(row.payload);
      if (decoded is! Map<String, dynamic>) {
        return false;
      }
      final restoredDraft = NewDiaryDraft.fromJson(
        decoded.cast<String, Object?>(),
      );
      // 草稿可能放了很久，期间被删除的标签不能再带进发布页。
      final existingTagIds = (await database.watchAllTags().first)
          .map((tag) => tag.id)
          .toSet();
      if (!_state.mounted) {
        return false;
      }

      // 优先恢复富文本文档；若 JSON 不可用则降级为纯文本，保证可读可编辑。
      editor.Document restoredDocument;
      try {
        restoredDocument = editor.diaryEditorDocument(
          restoredDraft.contentDocJson,
        );
      } catch (_) {
        restoredDocument = editor.diaryEditorDocument(
          restoredDraft.contentText,
        );
      }

      final restoredMeta = DiaryMetaDraft.fromNewDiaryDraft(
        restoredDraft.copyWith(
          selectedTagIds: restoredDraft.selectedTagIds
              .where(existingTagIds.contains)
              .toSet(),
        ),
      );
      _state.setState(() {
        _state._titleController.text = restoredDraft.title;
        _state._createDateOverride =
            restoredDraft.createdAtOverride ?? _state._createDateOverride;
        _state._metadataJson = restoredDraft.metadataJson;
        // 与发表日期覆盖值同一规则：草稿自带胶囊设置时以草稿为准，否则保留
        // 入口预设的解封日（见 EditDiaryPage.createCapsuleUnlockAt）。
        _state._meta.restore(
          restoredMeta.capsule == null
              ? restoredMeta.copyWith(capsule: _state._meta.value.capsule)
              : restoredMeta,
        );
        replaceContentController(
          editor.DiaryEditorController(
            document: restoredDocument,
            selection: editor.Selection.single(path: [0], startOffset: 0),
            linkSource: _state._linkSource,
          ),
        );
      });
      _state._syncDayPhotos();
      return true;
    } catch (_) {
      // 草稿反序列化失败时静默忽略，避免阻断新建流程。
      return false;
    }
  }

  /// 发布成功后收尾：先关闭草稿自动保存并等进行中的写入结束，再删除这份
  /// 草稿。顺序不能反：防抖窗口里已开始的写入若晚于删除落盘，会把已发布的
  /// 草稿写回草稿箱。不依赖页面状态，页面被移除后继续完成。
  Future<void> _deletePublishedDraft() async {
    await _draftAutoSave.close();
    final draftId = _state._createDraftId;
    if (draftId != null) {
      await _state._database.deleteDiaryDrafts([draftId]);
    }
  }

  /// 保存前校验：至少需要标题或正文其一非空。
  bool validateDraft() {
    final title = _state._titleController.text.trim();
    if (title.isEmpty && !_state._hasBodyContent) {
      unawaited(
        HomeHintVisibilityScope.showTrackedSnackBar(
          context: _state.context,
          snackBar: SnackBar(content: Text(_state.context.l10n.autoT0086)),
        ),
      );
      return false;
    }
    if (!isValidMetadataJsonObject(_state._metadataJson)) {
      unawaited(
        HomeHintVisibilityScope.showTrackedSnackBar(
          context: _state.context,
          snackBar: SnackBar(content: Text(_state.context.l10n.autoT0203)),
        ),
      );
      return false;
    }
    return true;
  }

  /// 修改已发布日记的发表时间，与其他面板字段一样自动保存。
  ///
  /// 发表时间写入 created_at 而不在 metadata 里，所以只排程自动保存、不标记
  /// 面板脏位：标记会整体重组 metadata（刷新 generatedAt、设备信息等），改
  /// 时间不该波及这些字段。选回原来那一分钟时选择器原样返回旧值，快照不变，
  /// 不会写库，也就不会刷新“最后编辑”时间。
  Future<void> pickPublishAtForEdit() async {
    final current = _state._draftPublishAt;
    if (current == null || _state._saving) {
      return;
    }
    final picked = await showPublishTimePicker(
      _state.context,
      current: current,
    );
    if (picked == null || !_state.mounted) {
      return;
    }
    _state.setState(() => _state._draftPublishAt = picked);
    // 改到另一天：“这天的照片”随之换成新的日子（在事件回调里，不在 build 中）。
    _state._syncDayPhotos();
    scheduleEditAutoSave();
  }

  /// 发布页写库成功时调用：删除这份草稿（见 [_deletePublishedDraft]）。
  ///
  /// 发布页进入即发表，此后编辑页还留在它下面，直到发布页退场
  /// （[_leaveAfterPublish]）；草稿自动保存已关闭，切后台与销毁时的补存都
  /// 不会把草稿写回来。草稿清理不依赖页面状态，页面被移除后继续完成。
  void _handlePublished(String diaryId) {
    unawaited(_deletePublishedDraft());
  }

  /// 发布页即将退场时调用：把编辑页静默移出路由栈，返回直接回到列表。
  ///
  /// 必须赶在发布页退场之前：导航器只允许在上层路由静止且不透明时立即移除
  /// 下层路由，若等发布页开始退场再移除，会被推迟到退场结束——编辑页先露出
  /// 再瞬间消失。也不在写库成功时就移除：那时新日记 id 就会交给打开者，列表
  /// 的新卡片出现动画会在发布页底下提前播完。现在发布页滑走时露出的直接是
  /// 列表；新日记 id 作为编辑页的结果交给打开者，列表据此播放新卡片的出现
  /// 动画。
  void _leaveAfterPublish(String diaryId) {
    final route = ModalRoute.of(_state.context);
    if (route != null && route.isActive) {
      Navigator.of(_state.context).removeRoute(route, diaryId);
    }
  }

  /// 发布：打开发布页，发布页一打开就写库（见 PublishDiaryPage）。
  ///
  /// 发表成功后编辑页由发布页退场时移出路由栈，不会再回到这里；写库失败时
  /// 发布页提示并退回本页，草稿原样保留，可以再次发布。
  Future<void> openPublishPage() async {
    if (!validateDraft()) {
      return;
    }

    Widget page(BuildContext context) => PublishDiaryPage(
      onPublished: _handlePublished,
      onLeave: _leaveAfterPublish,
      initialDraft: _state._currentCreateDraft,
    );
    // 编辑页是从新建按钮展开的：发布页照常按主题转场推入，发表后返回时
    // 整页落进列表里的新卡片（见 DiaryCreateMorph.publishLanding）。
    final morph = MorphPageRoute.maybeOf(_state.context);
    await Navigator.of(_state.context).push<Object>(
      morph == null
          ? MaterialPageRoute<Object>(builder: page)
          : MorphPageRoute<Object>(
              builder: page,
              originRoute: morph.originRoute,
              backdrop: const AppPageBackgroundFill(
                area: AppBackgroundArea.editor,
              ),
              landing: DiaryCreateMorph.publishLanding,
            ),
    );
  }

  String _buildMetadataJsonForEdit({DateTime? generatedAt}) {
    return PublishMetadataComposer.composeDraft(
      draft: _state._meta.value,
      contentText: _state._currentContentText,
      generatedAt: generatedAt ?? DateTime.now(),
      // 编辑页面板不管胶囊与导入来源：沿用原 metadata 里的这些块。
      preserve: _decodeMetadataObject(_state._metadataJson),
    );
  }

  Map<String, Object?>? _decodeMetadataObject(String raw) {
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, Object?> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  /// 页面内轻提示。不返回 Future，原因同 PublishDiaryController.showHint：
  /// 等提示条关闭会把 finally 里的 loading 复位拖后约 4 秒。
  void _showHint(String message) {
    if (!_state.mounted) {
      return;
    }
    unawaited(
      HomeHintVisibilityScope.showTrackedSnackBar(
        context: _state.context,
        snackBar: SnackBar(content: Text(message)),
      ),
    );
  }
}
