import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'diary_editor_controller.dart';
import 'diary_editor_insert.dart';
import 'package:node_diary/core/database/file_embed_codec.dart';
import 'package:node_diary/core/services/app_platform.dart';
import 'package:node_diary/core/services/audio_duration_probe.dart';
import 'package:node_diary/core/services/diary_camera_capture_service.dart';
import 'package:node_diary/core/services/diary_media_storage_service.dart';
import 'package:node_diary/core/services/diary_video_gallery_service.dart';
import 'package:node_diary/core/services/storage/managed_media_dedup.dart';
import 'package:node_diary/ui/diaries/models/diary_imported_media.dart';
import 'package:node_diary/ui/diaries/models/image_insertion.dart';
import 'package:node_diary/ui/diaries/models/media_insertion.dart';
import 'package:path/path.dart' as p;

typedef DiaryMediaPicker = Future<List<PlatformFile>?> Function(DiaryMediaKind);
typedef DiaryMediaImporter =
    Future<DiaryFileAttachment> Function(PlatformFile, DiaryMediaKind);

enum DiaryMediaImportOutcome {
  inserted,
  cancelled,
  failed,
  permissionDenied,
  pickerUnavailable,
  busy,
  unsupported,

  /// 拍照 / 录像：没有相机权限（用户拒绝，或之前选了“不再询问”）。
  cameraPermissionDenied,

  /// iOS 录像需要单独的麦克风授权，拒绝后仍可拍照。
  microphonePermissionDenied,

  /// 拍照 / 录像：设备没有相机或可用的相机应用。
  cameraUnavailable,
}

/// 编排系统选文件（或系统相机拍摄）→ 私有目录复制 → 正文插入；不构建 UI，
/// 不保存数据库。页面退出或正文控制器更换会使当前操作失效，并清理尚未提交
/// 的文件。
///
/// 选文件（附件）与桌面拖放进来的音频（#251）：扩展名是音频、且本机播放器
/// 读得出时长的，复制进 `diary_recordings/` 做成录音块，在正文里直接播放；
/// 读不出的（本机播不了）照旧当附件。时长在复制前对来源文件读取。
class DiaryMediaImportController extends ChangeNotifier {
  DiaryMediaImportController({
    DiaryMediaPicker? picker,
    DiaryMediaPicker? capturer,
    DiaryMediaImporter? importer,
    AudioDurationProbe? audioDurationProbe,
  }) : _picker = picker ?? _pickFiles,
       _capturer = capturer ?? DiaryCameraCaptureService.capture,
       _importer = importer ?? _importFile,
       _audioDurationProbe = audioDurationProbe ?? probeAudioDuration;

  final DiaryMediaPicker _picker;

  /// 拍照 / 录像的文件来源（默认交给系统相机，见 [captureAndInsert]）。
  final DiaryMediaPicker _capturer;
  final DiaryMediaImporter _importer;
  final AudioDurationProbe _audioDurationProbe;
  DiaryMediaKind? _activeKind;
  bool _disposed = false;
  bool _copying = false;
  int _generation = 0;

  bool get isBusy => _activeKind != null;
  bool get isCopying => _copying;
  DiaryMediaKind? get activeKind => _activeKind;

  void cancel() => _generation++;

  /// [picker] 替换本次的文件来源（如“这天拍的照片”已在页面里选好），
  /// 复制、插入、取消与失败回滚仍走同一条链路。[discardPickerCopies] 为
  /// false 时结束后不清理来源文件的“选择器缓存副本”：来源是用户自己的文件
  /// （桌面拖放）时，哪怕它恰好位于缓存目录里也不能删。
  Future<DiaryMediaImportOutcome> pickAndInsert({
    required DiaryEditorController controller,
    required DiaryMediaKind kind,
    required bool Function() isCurrent,
    DiaryMediaPicker? picker,
    bool discardPickerCopies = true,
  }) async {
    if (_disposed) return DiaryMediaImportOutcome.cancelled;
    if (isBusy) return DiaryMediaImportOutcome.busy;
    if (kIsWeb) return DiaryMediaImportOutcome.unsupported;
    final generation = ++_generation;
    final document = controller.document;
    var selection = diaryEditorInsertionSelection(controller);
    final anchors = [
      _MediaAnchor(
        document.nodeAtPath(selection.start.path)!,
        selection.start.offset,
      ),
      _MediaAnchor(
        document.nodeAtPath(selection.end.path)!,
        selection.end.offset,
      ),
    ];
    var anchorValid = true;
    bool canCommit() =>
        !_disposed &&
        generation == _generation &&
        anchorValid &&
        isCurrent() &&
        identical(controller.document, document);

    // 保存“指向内容的锚点”，而不是追随任意后台事务的 afterSelection。
    // 修改段前文字时按原生 Delta diff 移动偏移；段落移动时按节点 id 追踪。
    // 锚点所在块被删除就取消导入，不能误插到替补该路径的另一段里。
    final subscription = controller.state.transactionStream.listen((event) {
      if (event.$1 != af.TransactionTime.after) return;
      final nodes = {
        for (final node in walkDiaryEditorNodes(document)) node.id: node,
      };
      for (final anchor in anchors) {
        final node = nodes[anchor.node.id];
        if (node == null) {
          anchorValid = false;
          return;
        }
        anchor.follow(node);
      }
      selection = af.Selection(
        start: anchors[0].position,
        end: anchors[1].position,
      );
    });
    final imported = <DiaryImportedMedia>[];
    List<PlatformFile>? files;
    String? previousContent;
    af.Selection? previousSelection;
    _activeKind = kind;
    notifyListeners();
    try {
      files = await (picker ?? _picker)(kind);
      if (!canCommit() || files == null || files.isEmpty) {
        return DiaryMediaImportOutcome.cancelled;
      }
      _copying = true;
      notifyListeners();
      final cancelled = await ManagedMediaDedup.runBatch(() async {
        for (final file in files!) {
          final (fileKind, duration) = await _resolveKind(kind, file);
          if (!canCommit()) return true;
          imported.add(
            DiaryImportedMedia(
              kind: fileKind,
              file: await _importer(file, fileKind),
              duration: duration,
            ),
          );
          if (!canCommit()) return true;
        }
        return false;
      });
      if (cancelled) return DiaryMediaImportOutcome.cancelled;
      await subscription.cancel();
      if (!canCommit()) return DiaryMediaImportOutcome.cancelled;
      previousContent = controller.contentJson;
      previousSelection = controller.selection;
      if (kind == DiaryMediaKind.image) {
        insertDiaryImages(
          controller: controller,
          imagePaths: imported.map((media) => media.file.path).toList(),
          selection: selection,
        );
      } else {
        insertDiaryMediaBlocks(
          controller: controller,
          selection: selection,
          embeds: [for (final media in imported) media.toNode()],
        );
      }
      imported.clear(); // 正文取得文件所有权，取消/失败清理不得删除已提交文件。
      return DiaryMediaImportOutcome.inserted;
    } catch (error, stackTrace) {
      final current = canCommit();
      if (previousContent != null && current) {
        controller.restoreContent(
          previousContent,
          selection: previousSelection,
        );
      }
      debugPrint('Diary media import failed: $error\n$stackTrace');
      if (!current) return DiaryMediaImportOutcome.cancelled;
      return classifyError(error);
    } finally {
      await subscription.cancel();
      for (final media in imported) {
        try {
          await DiaryMediaStorageService.deleteManagedDiaryFile(
            media.file.path,
          );
        } catch (error) {
          debugPrint('Uncommitted diary file cleanup failed: $error');
        }
      }
      // 无论成功与否，选择器在缓存里的中转副本都已无用（视频可达数百 MB）。
      if (discardPickerCopies) {
        for (final file in files ?? const <PlatformFile>[]) {
          await DiaryMediaStorageService.discardPickerCopy(file.path);
        }
      }
      if (!_disposed) {
        _copying = false;
        _activeKind = null;
        notifyListeners();
      }
    }
  }

  /// 用系统相机拍一张照片（[kind] 为图片）或一段视频（[kind] 为视频）插入
  /// 光标处：与选文件同一条链路（锚点跟随、复制到私有目录、失败回滚、清理
  /// 暂存），只是文件来源换成相机。附件没有拍摄入口；不支持拍摄的平台
  /// 返回 unsupported（入口本应已隐藏）。
  Future<DiaryMediaImportOutcome> captureAndInsert({
    required DiaryEditorController controller,
    required DiaryMediaKind kind,
    required bool Function() isCurrent,
  }) async {
    if (kind == DiaryMediaKind.attachment ||
        kind == DiaryMediaKind.audio ||
        !AppPlatform.supportsCameraCapture) {
      return DiaryMediaImportOutcome.unsupported;
    }
    return pickAndInsert(
      controller: controller,
      kind: kind,
      isCurrent: isCurrent,
      picker: _capturer,
    );
  }

  /// 将选文件 / 系统相机拍摄 / 导入过程中的异常归一为 [DiaryMediaImportOutcome]，
  /// 供正文与导图等媒体导入入口共用同一套错误分类。
  static DiaryMediaImportOutcome classifyError(Object error) {
    if (error is PlatformException) {
      if (error.code == 'permission_denied') {
        return DiaryMediaImportOutcome.permissionDenied;
      }
      if (error.code == 'gallery_unavailable') {
        return DiaryMediaImportOutcome.pickerUnavailable;
      }
      if (error.code == 'camera_permission_denied') {
        if (error.details case {'permission': 'microphone'}) {
          return DiaryMediaImportOutcome.microphonePermissionDenied;
        }
        return DiaryMediaImportOutcome.cameraPermissionDenied;
      }
      if (error.code == 'camera_unavailable') {
        return DiaryMediaImportOutcome.cameraUnavailable;
      }
    }
    if (error is FileSystemException &&
        const {1, 13}.contains(error.osError?.errorCode)) {
      return DiaryMediaImportOutcome.permissionDenied;
    }
    return DiaryMediaImportOutcome.failed;
  }

  /// 按扩展名判断一份文件插入成哪种块：图片、视频、音频（导入时还要读得
  /// 出时长，见 [_resolveKind]），其余（文档等）与工具栏“文件”一样作为附件。
  static DiaryMediaKind kindForPath(String path) {
    final extension = p.extension(path).toLowerCase();
    if (diaryImportImageExtensions.contains(extension)) {
      return DiaryMediaKind.image;
    }
    if (diaryImportVideoExtensions.contains(extension)) {
      return DiaryMediaKind.video;
    }
    if (diaryImportAudioExtensions.contains(extension)) {
      return DiaryMediaKind.audio;
    }
    return DiaryMediaKind.attachment;
  }

  /// 一份选来的文件实际存成哪种：附件 / 音频里扩展名是音频、且本机播放器
  /// 读得出时长的做成录音块（带时长），其余音频与文件都是附件；图片、视频
  /// 不变。没有本地路径（只有数据流）时读不了时长，按附件处理。
  Future<(DiaryMediaKind, Duration?)> _resolveKind(
    DiaryMediaKind kind,
    PlatformFile file,
  ) async {
    if (kind != DiaryMediaKind.attachment && kind != DiaryMediaKind.audio) {
      return (kind, null);
    }
    final path = file.path;
    final name = file.name.isEmpty ? (path ?? '') : file.name;
    if (path != null && path.isNotEmpty && isDiaryImportAudioName(name)) {
      final duration = await _audioDurationProbe(path);
      if (duration != null) return (DiaryMediaKind.audio, duration);
    }
    return (DiaryMediaKind.attachment, null);
  }

  /// 把本机文件（桌面上拖进正文的文件）插入正文：与工具栏选文件同一条链路
  /// （复制到私有目录 → 插入 → 失败回滚），只是文件来源换成 [paths]。
  ///
  /// 文件夹与已不存在的路径跳过；按原顺序把相邻的同类文件分成一段，逐段经
  /// [pickAndInsert] 插入（每段从当时的光标处接着插），某段没有插入（失败、
  /// 取消、忙）就停下并返回它的结果。全部跳过时返回 cancelled。
  Future<DiaryMediaImportOutcome> insertFiles({
    required DiaryEditorController controller,
    required List<String> paths,
    required bool Function() isCurrent,
  }) async {
    final runs = <(DiaryMediaKind, List<PlatformFile>)>[];
    for (final path in paths) {
      final file = File(path);
      if (!file.existsSync()) continue;
      final kind = kindForPath(path);
      final picked = PlatformFile(
        name: p.basename(path),
        size: file.lengthSync(),
        path: path,
      );
      if (runs.isNotEmpty && runs.last.$1 == kind) {
        runs.last.$2.add(picked);
      } else {
        runs.add((kind, <PlatformFile>[picked]));
      }
    }
    var outcome = DiaryMediaImportOutcome.cancelled;
    for (final (kind, files) in runs) {
      outcome = await pickAndInsert(
        controller: controller,
        kind: kind,
        isCurrent: isCurrent,
        picker: (_) async => files,
        discardPickerCopies: false,
      );
      if (outcome != DiaryMediaImportOutcome.inserted) return outcome;
    }
    return outcome;
  }

  static Future<List<PlatformFile>?> _pickFiles(DiaryMediaKind kind) async {
    // Android 原生入口使用所选文件的临时授权，不依赖整个视频库的读取权限。
    if (AppPlatform.isAndroid && kind == DiaryMediaKind.video) {
      return DiaryVideoGalleryService.pickAndroidVideos();
    }
    final result = await FilePicker.platform.pickFiles(
      type: switch (kind) {
        DiaryMediaKind.image => FileType.image,
        DiaryMediaKind.video => FileType.video,
        DiaryMediaKind.attachment => FileType.any,
        DiaryMediaKind.audio => FileType.audio,
      },
      allowMultiple: true,
      withData: false,
      withReadStream: true,
    );
    return result?.files;
  }

  static Future<DiaryFileAttachment> _importFile(
    PlatformFile file,
    DiaryMediaKind kind,
  ) => DiaryMediaStorageService.importFile(
    kind: kind,
    fileName: file.name,
    sourcePath: file.path,
    readStream: file.readStream,
    bytes: file.bytes,
  );

  @override
  void dispose() {
    _disposed = true;
    cancel();
    super.dispose();
  }
}

class _MediaAnchor {
  _MediaAnchor(this.node, this.offset) : delta = node.delta;
  af.Node node;
  int offset;
  af.Delta? delta;
  af.Position get position => af.Position(path: node.path, offset: offset);
  void follow(af.Node next) {
    final updated = next.delta;
    if (delta != null && updated != null) {
      var cursor = 0;
      var shift = 0;
      for (final op in delta!.diff(updated)) {
        if (op is af.TextInsert) {
          if (cursor <= offset) shift += op.length;
        } else if (op is af.TextDelete) {
          if (cursor < offset) shift -= op.length.clamp(0, offset - cursor);
          cursor += op.length;
        } else {
          cursor += op.length;
        }
      }
      offset = (offset + shift).clamp(0, updated.length);
    }
    node = next;
    delta = updated;
  }
}
