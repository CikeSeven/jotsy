// ignore_for_file: invalid_use_of_protected_member

part of 'package:node_diary/ui/diaries/pages/edit_diary_page.dart';

extension EditDiaryMediaFlow on EditDiaryController {
  Future<void> importMedia(DiaryMediaKind kind) async {
    if (_state._saving || _state._recordingPanelOpen) return;
    final controller = _state._contentController;
    final route = ModalRoute.of(_state.context);
    final outcome = await _state._mediaImportController.pickAndInsert(
      controller: controller,
      kind: kind,
      isCurrent: () =>
          _state.mounted &&
          identical(_state._contentController, controller) &&
          !_state._saving &&
          (route?.isCurrent ?? true),
    );
    await _reportMediaOutcome(outcome);
  }

  /// 工具栏图片 / 视频按钮菜单里的“拍照 / 录像”与 `/` 命令：打开系统相机，
  /// 拍到的照片或视频插在光标处（[DiaryMediaImportController.captureAndInsert]，
  /// 与选文件同一条链路与同样的失败提示）。保存中、录音面板开着或已有导入
  /// 在进行时忽略。
  Future<void> captureMedia(DiaryMediaKind kind) async {
    if (_state._saving || _state._recordingPanelOpen) return;
    final controller = _state._contentController;
    final route = ModalRoute.of(_state.context);
    final outcome = await _state._mediaImportController.captureAndInsert(
      controller: controller,
      kind: kind,
      isCurrent: () =>
          _state.mounted &&
          identical(_state._contentController, controller) &&
          !_state._saving &&
          (route?.isCurrent ?? true),
    );
    await _reportMediaOutcome(outcome);
  }

  /// 在源码模式下包裹一次可能多批提交的媒体导入（桌面拖放 / 当天照片）：
  /// - 开始前移出源码焦点并锁死源码输入框（覆盖批间空隙，避免等待复制期间的
  ///   键盘输入在刷新时被冲掉），并把已有源码改动以独立可撤销事务同步到正文；
  /// - 结束后按 `controller.revision` 是否变化刷新源码：只要有任意一批已提交
  ///   （哪怕后续批次失败），立即把新媒体标记同步回源码，避免下次保存覆盖。
  Future<T> _runWithSourceSync<T>(
    Future<T> Function(editor.DiaryEditorController controller) action,
  ) async {
    final controller = _state._contentController;
    final wasSourceMode = _state._sourceMode;
    final hadSourceFocus = wasSourceMode && _state._sourceFocusNode.hasFocus;
    if (wasSourceMode) {
      _state._sourceFocusNode.unfocus();
      _state.setState(() => _state._sourceImportLocked = true);
      _state._commitSourceToEditor();
    }
    final revisionBefore = controller.revision;
    try {
      return await action(controller);
    } finally {
      if (_state.mounted &&
          _state._sourceMode &&
          identical(_state._contentController, controller) &&
          controller.revision != revisionBefore) {
        _state._refreshSourceFromEditor();
      }
      if (_state.mounted && _state._sourceImportLocked) {
        _state.setState(() => _state._sourceImportLocked = false);
      }
      if (hadSourceFocus && _state.mounted && _state._sourceMode) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_state.mounted &&
              _state._sourceMode &&
              !_state._sourceImportLocked) {
            _state._sourceFocusNode.requestFocus();
          }
        });
      }
    }
  }

  /// 桌面上把文件拖进正文：插在光标处（没有选区时接在正文末尾），与工具栏
  /// 选文件同一条链路与同样的失败提示（见
  /// [DiaryMediaImportController.insertFiles]）。保存中、录音面板开着或已有
  /// 导入在进行时忽略。
  Future<void> insertDroppedFiles(List<String> paths) async {
    if (paths.isEmpty ||
        _state._saving ||
        _state._recordingPanelOpen ||
        _state._sourceImportLocked) {
      return;
    }
    final route = ModalRoute.of(_state.context);
    final outcome = await _runWithSourceSync(
      (controller) => _state._mediaImportController.insertFiles(
        controller: controller,
        paths: paths,
        isCurrent: () =>
            _state.mounted &&
            identical(_state._contentController, controller) &&
            !_state._saving &&
            (route?.isCurrent ?? true),
      ),
    );
    await _reportMediaOutcome(outcome);
  }

  Future<void> _reportMediaOutcome(DiaryMediaImportOutcome outcome) async {
    if (!_state.mounted) return;
    final l10n = _state.context.l10n;
    final message = switch (outcome) {
      DiaryMediaImportOutcome.failed => l10n.diaryMediaImportFailed,
      DiaryMediaImportOutcome.permissionDenied =>
        l10n.diaryMediaImportPermissionDenied,
      DiaryMediaImportOutcome.pickerUnavailable =>
        l10n.diaryMediaPickerUnavailable,
      DiaryMediaImportOutcome.unsupported => l10n.diaryMediaImportUnsupported,
      DiaryMediaImportOutcome.cameraPermissionDenied =>
        l10n.diaryMediaCameraPermissionDenied,
      DiaryMediaImportOutcome.microphonePermissionDenied =>
        l10n.recordingPermissionDenied,
      DiaryMediaImportOutcome.cameraUnavailable =>
        l10n.diaryMediaCameraUnavailable,
      _ => null,
    };
    if (message == null) return;
    await HomeHintVisibilityScope.showTrackedSnackBar(
      context: _state.context,
      snackBar: SnackBar(content: Text(message)),
    );
  }

  /// 当前日记面板草稿里的显式封面路径；未设封面时为 null。
  /// 供正文看图页与头图点按实时拼装图片列表，与预览页顺序保持一致。
  String? currentCoverSource() => _state._meta.value.cover;

  /// 判断正文图片 [source] 是否已是当前日记封面：
  /// - 优先按规范化路径与托管媒体定位键比对（覆盖已复用 `diary_images/` 的
  ///   新建、编辑与重新打开的场景）；
  /// - 再兜底本次会话从正文图片设为封面时记录的源图与封面路径（覆盖 HEIC
  ///   转码或并发写入门未复用导致封面路径与正文图路径不同的场景）。
  bool isBodyImageCover(String source) {
    final currentCover = _state._meta.value.cover?.trim();
    final trimmed = source.trim();
    if (currentCover == null || currentCover.isEmpty || trimmed.isEmpty) {
      return false;
    }
    final normalizedSource = p.normalize(trimmed);
    if (normalizedSource == p.normalize(currentCover)) {
      return true;
    }
    final sourceKey = diaryMediaKeyOf(normalizedSource);
    if (sourceKey != null && sourceKey == diaryMediaKeyOf(currentCover)) {
      return true;
    }
    return _state._imageCoverPath == currentCover &&
        _state._imageCoverSource == normalizedSource;
  }

  /// 把正文里的一张本地图片设为日记封面。
  ///
  /// 经 [DiaryMetaActions.setCoverFromFile] 入库：若 `diary_images/` 已有
  /// 逐字节相同的文件（正常导入的正文图），`ManagedMediaDedup` 会直接共用
  /// 那份文件而不留下重复副本；未转码的 HEIC 图则在支持转码的平台自动转成
  /// JPEG。新建模式写进草稿并排程保存，编辑模式经 `_onMetaChanged` 刷新
  /// 阅读式头图并自动保存。
  Future<void> setBodyImageCover(String source) async {
    final actions = _state._metaActions;
    if (_state._saving ||
        actions.importingCover.value ||
        (_state._isEditEntry && !_state._initialized)) {
      return;
    }
    final trimmed = source.trim();
    if (trimmed.isEmpty) return;
    final applied = await actions.setCoverFromFile(_state.context, trimmed);
    final cover = _state._meta.value.cover;
    if (!applied || !_state.mounted || cover == null) return;
    _state._imageCoverSource = p.normalize(trimmed);
    _state._imageCoverPath = cover;
    _onCoverApplied();
  }

  /// 从正文图片菜单取消当前日记封面。
  void clearBodyImageCover() {
    if (_state._saving || (_state._isEditEntry && !_state._initialized)) {
      return;
    }
    _state._imageCoverSource = null;
    _state._imageCoverPath = null;
    _state._metaActions.clearCover();
    if (_state._isCreateEntry) scheduleCreateDraftAutoSave();
    _showHint(_state.context.l10n.diaryImageMenuCoverCleared);
  }

  /// 设为封面成功后的统一收尾：新建模式排程草稿保存并提示可在发布页查看或
  /// 更换；编辑模式已由 `_onMetaChanged` 触发保存与页头刷新，只提示已设为封面。
  void _onCoverApplied() {
    final l10n = _state.context.l10n;
    if (_state._isCreateEntry) {
      scheduleCreateDraftAutoSave();
      _showHint(l10n.diaryDayPhotosCoverSet);
    } else {
      // 编辑页没有发布页，提示里不提它。
      _showHint(l10n.diaryDayPhotosCoverSetEdit);
    }
  }
}

extension EditDiaryDayPhotosFlow on EditDiaryController {
  /// 把“这天拍的照片”里勾选的照片与视频插入正文光标处。
  ///
  /// 复用媒体导入链路（复制到日记私有目录 → 插入 → 失败回滚），只是文件
  /// 来源换成相册里已选好的条目，不再打开系统选择器。勾选按拍摄时间排列，
  /// 相邻的同类条目分成一段（图片一段、视频一段），逐段经 pickAndInsert
  /// 插入，每段从上一段插完后的光标处接着插，正文里的先后与拍摄时间一致
  /// （与桌面拖放多个文件同一做法）。某段失败或被取消就停下，已插入的段
  /// 保留；一段里全部读不到（打开页面后被删掉）时跳过这段继续。读不到的
  /// 条目跳过并提示；成功插入的在提示条里标为“已插入”。无论成败都释放
  /// 插件为读取原文件生成的缓存副本。
  Future<void> insertDayPhotos() async {
    if (_state._saving ||
        _state._recordingPanelOpen ||
        _state._sourceImportLocked) {
      return;
    }
    final dayPhotos = _state._dayPhotos;
    final photos = dayPhotos.selectedPhotos;
    if (photos.isEmpty) return;
    final library = dayPhotos.library;
    final route = ModalRoute.of(_state.context);
    final runs = <(DiaryMediaKind, List<DayPhoto>)>[];
    for (final photo in photos) {
      final kind = photo.isVideo ? DiaryMediaKind.video : DiaryMediaKind.image;
      if (runs.isNotEmpty && runs.last.$1 == kind) {
        runs.last.$2.add(photo);
      } else {
        runs.add((kind, <DayPhoto>[photo]));
      }
    }
    final missing = <DayPhoto>{};
    final outcome = await _runWithSourceSync((controller) async {
      var lastOutcome = DiaryMediaImportOutcome.cancelled;
      try {
        for (final (kind, run) in runs) {
          final runMissing = <DayPhoto>{};
          lastOutcome = await _state._mediaImportController.pickAndInsert(
            controller: controller,
            kind: kind,
            isCurrent: () =>
                _state.mounted &&
                identical(_state._contentController, controller) &&
                !_state._saving &&
                (route?.isCurrent ?? true),
            picker: (_) async {
              final files = <PlatformFile>[];
              for (final photo in run) {
                final file = await library.fileOf(photo);
                if (file == null) {
                  runMissing.add(photo);
                } else {
                  files.add(file);
                }
              }
              return files;
            },
          );
          missing.addAll(runMissing);
          if (lastOutcome == DiaryMediaImportOutcome.inserted) {
            if (_state.mounted) {
              dayPhotos.markInserted(run.where((p) => !runMissing.contains(p)));
            }
            continue;
          }
          // 这一段全部读不到：pickAndInsert 按“没有文件”报取消，跳过接着插。
          if (lastOutcome == DiaryMediaImportOutcome.cancelled &&
              runMissing.length == run.length) {
            continue;
          }
          break;
        }
      } finally {
        await library.releaseFiles();
      }
      return lastOutcome;
    });
    if (!_state.mounted) return;
    final l10n = _state.context.l10n;
    final message = switch (outcome) {
      DiaryMediaImportOutcome.failed => l10n.diaryMediaImportFailed,
      DiaryMediaImportOutcome.permissionDenied =>
        l10n.diaryMediaImportPermissionDenied,
      DiaryMediaImportOutcome.pickerUnavailable =>
        l10n.diaryMediaPickerUnavailable,
      _ when missing.isNotEmpty => l10n.diaryDayPhotosMissing(missing.length),
      _ => null,
    };
    if (message == null) return;
    await HomeHintVisibilityScope.showTrackedSnackBar(
      context: _state.context,
      snackBar: SnackBar(content: Text(message)),
    );
  }

  /// 从顶栏菜单打开“这天的照片”面板（新建与编辑都可用，不看编辑器开关）。
  ///
  /// 先按当前日期同步一次（防止日期刚改、控制器还停在旧的一天），再
  /// [DiaryDayPhotosController.browse] 发起读取（只查询授权，不弹权限框），
  /// 然后打开面板；面板点“插入”返回 true，与提示条“全部”同一条插入链路。
  Future<void> openDayPhotos() async {
    if (_state._saving ||
        _state._recordingPanelOpen ||
        _state._mediaImportController.isBusy) {
      return;
    }
    _state._syncDayPhotos();
    final dayPhotos = _state._dayPhotos;
    if (!dayPhotos.canBrowse) return;
    dayPhotos.browse();
    final insert = await showDiaryDayPhotosSheet(
      _state.context,
      controller: dayPhotos,
      onSetCover: (photo) => unawaited(setDayPhotoCover(photo)),
      onClearCover: clearDayPhotoCover,
    );
    if (insert == true && _state.mounted) await insertDayPhotos();
  }

  /// 把“这天拍的照片”里的一张设为日记封面。
  ///
  /// 封面拷贝到封面私有目录（与发布页选封面同一条链路）。新建模式写进新建
  /// 草稿并排程草稿保存，发布页打开即显示这张封面，仍可更换；编辑模式经
  /// _onMetaChanged → _markEditPanelDirty 随日记自动保存，不排程新建草稿：
  /// 编辑模式下新建草稿的自动保存从未初始化，排程只是空操作，但显式按模式
  /// 区分，免得日后初始化方式一变就往草稿箱写出多余的草稿。原图只读，结束
  /// 后释放插件为读取原图生成的缓存副本。
  Future<void> setDayPhotoCover(DayPhoto photo) async {
    final actions = _state._metaActions;
    // 视频不能当封面（界面上也不提供），防御性地忽略。
    if (photo.isVideo || _state._saving || actions.importingCover.value) {
      return;
    }
    final dayPhotos = _state._dayPhotos;
    final library = dayPhotos.library;
    var applied = false;
    try {
      final file = await library.fileOf(photo);
      if (!_state.mounted) return;
      final path = file?.path;
      if (path == null) {
        _showHint(_state.context.l10n.diaryDayPhotosMissing(1));
        return;
      }
      applied = await actions.setCoverFromFile(_state.context, path);
    } catch (error) {
      debugPrint('Day photo cover failed: $error');
      if (_state.mounted) {
        _showHint(_state.context.l10n.publishCoverImportFailed);
      }
    } finally {
      await library.releaseFiles();
    }
    final cover = _state._meta.value.cover;
    if (!applied || !_state.mounted || cover == null) return;
    dayPhotos.markCover(photo, cover);
    _onCoverApplied();
  }

  /// 取消由“这天的照片”设定的封面；角标经 _onMetaChanged 同步消失。编辑
  /// 模式同样经 _onMetaChanged 自动保存，只有新建模式排程草稿。
  void clearDayPhotoCover() {
    if (_state._saving) return;
    _state._metaActions.clearCover();
    if (_state._isCreateEntry) scheduleCreateDraftAutoSave();
  }
}
