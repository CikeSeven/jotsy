import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

import '../database/ai_message_images.dart';
import '../database/diary_blocks/diary_blocks_media.dart';
import '../database/diary_comment_images.dart';
import 'app_background_storage_service.dart';
import 'app_memory_manager.dart';
import 'backup_archive_io.dart';
import 'backup_constants.dart';
import 'backup_payload.dart';
import 'cloud_backup_incremental_format.dart';
import 'cloud_backup_incremental_io.dart';
import 'cloud_backup_incremental_packs.dart';
import 'cloud_backup_incremental_prune.dart';
import 'cloud_backup_incremental_scan.dart';
import 'cloud_backup_incremental_state.dart';
import 'cloud_backup_models.dart';
import 'diary_audio_storage_service.dart';
import 'diary_media_storage_service.dart';
import 'lan_sync/sync/sync_media_index.dart';
import 'local_backup_models.dart';

/// 本地备份完整性校验与增量快照导出独立 ZIP 工具。
///
/// 职责边界：
/// - 只读校验本地文件夹里的完整 ZIP 与增量快照，不修改本机数据库、设置或任何
///   备份文件；
/// - 完整 ZIP 经 [BackupArchiveIO.verifyZipEntries] 零落盘流式校验全部条目
///   （AES HMAC / CRC32 / 路径安全），再核对载荷引用的全部媒体是否齐全；
/// - 增量快照核对索引、快照载荷哈希、所需媒体包是否齐全，并支持深度解包逐一
///   校验每个引用媒体的 SHA-256；
/// - 将任意历史增量快照重建为标准完整备份 ZIP（兼容“数据管理 → 导入数据”）。
class LocalBackupVerifier {
  const LocalBackupVerifier._();

  /// 校验一份完整 ZIP 备份的完整性。
  ///
  /// 密码错误抛 [CloudIncrementalPasswordException]（供界面重新询问密码）。
  static Future<LocalBackupVerificationResult> verifyZip({
    required CloudBackupRemote remote,
    required CloudBackupEntry entry,
    required Directory scratch,
    String? password,
    void Function(LocalBackupPhase phase)? onPhase,
    CloudBackupProgress? onProgress,
  }) async {
    final normalizedPassword = _normalizePassword(password);
    final zipFile = File(p.join(scratch.path, 'verify_${entry.fileName}'));
    onPhase?.call(LocalBackupPhase.reading);
    await remote.download(
      entry: entry,
      target: zipFile,
      onProgress: onProgress,
    );
    try {
      final totalBytes = await zipFile.length();
      final encrypted = await BackupArchiveIO.isPasswordProtected(zipFile.path);
      if (encrypted && normalizedPassword == null) {
        throw const CloudIncrementalPasswordException('zip');
      }
      onPhase?.call(LocalBackupPhase.verifying);
      final Set<String> verifiedEntries;
      try {
        verifiedEntries = await BackupArchiveIO.verifyZipEntries(
          zipFile.path,
          password: normalizedPassword,
        );
      } on FormatException catch (error) {
        if (error.message.toLowerCase().contains('password')) {
          throw const CloudIncrementalPasswordException('zip');
        }
        return LocalBackupVerificationResult(
          passed: false,
          isIncremental: false,
          fileName: entry.fileName,
          createdAt: entry.createdAt ?? entry.updatedAt,
          encrypted: encrypted,
          totalBytes: totalBytes,
          errorMessage: error.message,
        );
      }

      final payloadDir = await scratch.createTemp('verify_payload_');
      try {
        await BackupArchiveIO.extract(
          zipFile.path,
          payloadDir,
          password: normalizedPassword,
          only: const <String>{
            backupPayloadFileName,
            diaryPackagePayloadFileName,
          },
        );
        final fullFile = File(p.join(payloadDir.path, backupPayloadFileName));
        final pkgFile = File(
          p.join(payloadDir.path, diaryPackagePayloadFileName),
        );
        final payloadFile = await fullFile.exists()
            ? fullFile
            : (await pkgFile.exists() ? pkgFile : null);
        if (payloadFile == null) {
          return LocalBackupVerificationResult(
            passed: false,
            isIncremental: false,
            fileName: entry.fileName,
            createdAt: entry.createdAt ?? entry.updatedAt,
            encrypted: encrypted,
            totalBytes: totalBytes,
            errorMessage: 'missing backup_data.json',
          );
        }
        final payload = BackupPayload.decode(await payloadFile.readAsString());
        final referencedMedia = _collectPayloadMediaKeys(payload);
        var missingMedia = 0;
        for (final key in referencedMedia) {
          if (!verifiedEntries.contains(key)) {
            missingMedia++;
          }
        }
        return LocalBackupVerificationResult(
          passed: missingMedia == 0,
          isIncremental: false,
          fileName: entry.fileName,
          createdAt: entry.createdAt ?? entry.updatedAt,
          encrypted: encrypted,
          totalBytes: totalBytes,
          diaryCount: payload.diaries.length,
          tagCount: payload.tags.length,
          notebookCount: payload.notebooks.length,
          todoCount: payload.todos.length,
          anniversaryCount: payload.anniversaries.length,
          templateCount: payload.diaryTemplates.length,
          mediaCount: referencedMedia.length,
          verifiedMediaCount: referencedMedia.length - missingMedia,
          missingMediaCount: missingMedia,
        );
      } on FormatException catch (error) {
        return LocalBackupVerificationResult(
          passed: false,
          isIncremental: false,
          fileName: entry.fileName,
          createdAt: entry.createdAt ?? entry.updatedAt,
          encrypted: encrypted,
          totalBytes: totalBytes,
          errorMessage: error.message,
        );
      } finally {
        if (await payloadDir.exists()) await payloadDir.delete(recursive: true);
      }
    } finally {
      if (await zipFile.exists()) await zipFile.delete();
    }
  }

  /// 校验一份增量快照（索引、快照载荷 SHA-256、所有引用媒体包及其内部 SHA-256）。
  static Future<LocalBackupVerificationResult> verifyIncremental({
    required CloudBackupRemote remote,
    required CloudBackupLocalState state,
    required String targetId,
    required IncrementalSnapshotRef snapshot,
    required Directory scratch,
    required CloudSleep sleep,
    String? password,
    bool deep = true,
    void Function(LocalBackupPhase phase)? onPhase,
    CloudBackupProgress? onProgress,
  }) async {
    final normalizedPassword = _normalizePassword(password);
    final io = IncrementalRemoteIO(
      remote: remote,
      state: state,
      targetId: targetId,
      scratch: scratch,
      sleep: sleep,
    );
    final snapEntry = snapshot.snapshot;
    if (snapEntry == null) {
      return LocalBackupVerificationResult(
        passed: false,
        isIncremental: true,
        fileName: snapshot.index.fileName,
        createdAt: snapshot.time,
        encrypted: false,
        totalBytes: snapshot.index.size ?? 0,
        errorMessage: 'missing snapshot file',
      );
    }

    onPhase?.call(LocalBackupPhase.reading);
    final IncrementalIndex index;
    final String payloadJson;
    try {
      // 完整性校验必须绕过本机索引缓存，直接读取并验证目录中的真实 .idx 文件。
      index = await io.readIndex(
        snapshot.index,
        password: normalizedPassword,
        bypassCache: true,
      );
      payloadJson = await io.readSnapshotPayload(
        snapEntry,
        password: normalizedPassword,
      );
    } on FormatException catch (error) {
      return LocalBackupVerificationResult(
        passed: false,
        isIncremental: true,
        fileName: snapshot.index.fileName,
        createdAt: snapshot.time,
        encrypted: normalizedPassword != null,
        totalBytes: (snapshot.index.size ?? 0) + (snapEntry.size ?? 0),
        errorMessage: error.message,
      );
    }
    onPhase?.call(LocalBackupPhase.verifying);
    final _IncrementalPayloadSummary summary;
    try {
      // 在后台 isolate 里完成 JSON 解码、SHA-256 核对、载荷校验与媒体键提取，
      // 只把轻量计数与媒体键集合带回主 isolate，避免在后续下载并校验多个媒体包
      // 期间同时常驻 payloadJson + decodedJson + BackupPayload 三份整库数据。
      final raw = payloadJson;
      summary = await Isolate.run(
        () => _verifyIncrementalPayloadSync(raw, index.payloadSha256),
        debugName: 'backup.verifyIncrementalPayload',
      );
    } on FormatException catch (error) {
      return LocalBackupVerificationResult(
        passed: false,
        isIncremental: true,
        fileName: snapshot.index.fileName,
        createdAt: snapshot.time,
        encrypted: index.encrypted,
        totalBytes: (snapshot.index.size ?? 0) + (snapEntry.size ?? 0),
        errorMessage: error.message,
      );
    }

    final files = await io.listFiles();
    final filesByName = <String, CloudBackupEntry>{
      for (final file in files) file.fileName: file,
    };

    final hashesByPack = <String, Set<String>>{};
    final unmappedHashes = <String>{};
    for (final ref in index.media.values) {
      final packName = index.packs[ref.sha256];
      if (packName != null) {
        hashesByPack.putIfAbsent(packName, () => <String>{}).add(ref.sha256);
      } else {
        unmappedHashes.add(ref.sha256);
      }
    }

    var totalBytes = (snapshot.index.size ?? 0) + (snapEntry.size ?? 0);
    final missingPacks = <String>[];
    final presentPacks = <CloudBackupEntry>[];
    for (final packName in hashesByPack.keys) {
      final packEntry = filesByName[packName];
      if (packEntry == null) {
        missingPacks.add(packName);
      } else {
        presentPacks.add(packEntry);
        totalBytes += packEntry.size ?? 0;
      }
    }

    final corruptedHashes = <String>{};
    final missingHashes = <String>{
      ...unmappedHashes,
      for (final packName in missingPacks) ...hashesByPack[packName]!,
    };

    if (deep && presentPacks.isNotEmpty) {
      final packTotalBytes = presentPacks.fold<int>(
        0,
        (sum, entry) => sum + (entry.size ?? 0),
      );
      var processedBytes = 0;
      for (final packEntry in presentPacks) {
        final wantedHashes = hashesByPack[packEntry.fileName]!;
        final packFile = await io.download(packEntry);
        final extractDir = await scratch.createTemp('verify_pack_');
        try {
          await BackupArchiveIO.extract(
            packFile.path,
            extractDir,
            password: normalizedPassword,
            only: wantedHashes,
          );
          for (final hash in wantedHashes) {
            final extracted = File(p.join(extractDir.path, hash));
            if (!await extracted.exists()) {
              missingHashes.add(hash);
            } else if (await syncSha256OfFile(extracted) != hash) {
              corruptedHashes.add(hash);
            }
          }
        } on FormatException {
          corruptedHashes.addAll(wantedHashes);
        } finally {
          if (await extractDir.exists()) {
            await extractDir.delete(recursive: true);
          }
          if (await packFile.exists()) await packFile.delete();
        }
        processedBytes += packEntry.size ?? 0;
        onProgress?.call(
          processedBytes,
          packTotalBytes > 0 ? packTotalBytes : null,
        );
      }
    }

    var missingMediaKeys = 0;
    var corruptedMediaKeys = 0;
    for (final ref in index.media.values) {
      if (missingHashes.contains(ref.sha256)) {
        missingMediaKeys++;
      } else if (corruptedHashes.contains(ref.sha256)) {
        corruptedMediaKeys++;
      }
    }
    // 核对载荷中实际引用的全部托管媒体（含设置背景图）是否都已登记在索引中；
    // 备份前已从磁盘丢失的媒体不会进入 index.media，必须在此检出。
    final unindexedMediaCount = summary.referencedMedia
        .where((key) => !index.media.containsKey(key))
        .length;
    missingMediaKeys += unindexedMediaCount;
    final mediaCount = index.media.length + unindexedMediaCount;
    final verifiedMedia = mediaCount - missingMediaKeys - corruptedMediaKeys;
    final passed =
        missingPacks.isEmpty &&
        missingMediaKeys == 0 &&
        corruptedMediaKeys == 0;

    AppMemoryManager.instance.requestNativeTrimAfterHeavyWork();
    return LocalBackupVerificationResult(
      passed: passed,
      isIncremental: true,
      fileName: snapshot.index.fileName,
      createdAt: snapshot.time,
      encrypted: index.encrypted,
      totalBytes: totalBytes,
      diaryCount: summary.diaryCount,
      tagCount: summary.tagCount,
      notebookCount: summary.notebookCount,
      todoCount: summary.todoCount,
      anniversaryCount: summary.anniversaryCount,
      templateCount: summary.templateCount,
      mediaCount: mediaCount,
      verifiedMediaCount: verifiedMedia < 0 ? 0 : verifiedMedia,
      missingMediaCount: missingMediaKeys,
      corruptedMediaCount: corruptedMediaKeys,
      missingPackNames: List<String>.unmodifiable(missingPacks..sort()),
    );
  }

  /// 将某份历史增量快照重建为标准独立完整备份 ZIP（写至临时目录并返回文件，
  /// 调用方负责保存后删除）。优先复用本机内容相同的媒体，缺失内容从包中解出。
  static Future<File> exportIncrementalSnapshotToZip({
    required CloudBackupRemote remote,
    required CloudBackupLocalState state,
    required Directory dataRoot,
    required String targetId,
    required IncrementalSnapshotRef snapshot,
    required Directory temporary,
    required CloudSleep sleep,
    String? snapshotPassword,
    String? outputZipPassword,
    void Function(LocalBackupPhase phase)? onPhase,
    CloudBackupProgress? onProgress,
  }) async {
    final normalizedSnapPwd = _normalizePassword(snapshotPassword);
    final normalizedOutPwd = _normalizePassword(outputZipPassword);
    final working = await temporary.createTemp('local_export_snap_');
    try {
      final io = IncrementalRemoteIO(
        remote: remote,
        state: state,
        targetId: targetId,
        scratch: working,
        sleep: sleep,
      );
      final snapEntry = snapshot.snapshot;
      if (snapEntry == null) {
        throw CloudBackupException(CloudBackupFailure.notFound, snapshot.stem);
      }

      onPhase?.call(LocalBackupPhase.reading);
      final index = await io.readIndex(
        snapshot.index,
        password: normalizedSnapPwd,
      );
      final staging = Directory(p.join(working.path, 'staging'));
      await staging.create(recursive: true);
      // 载荷读取、校验与落盘限定在独立作用域内：之后进入媒体复制与打包阶段时
      // 原始 JSON 与解码树立即释放，不再占用内存。
      await _writeVerifiedSnapshotPayloadToStaging(
        io: io,
        snapEntry: snapEntry,
        expectedHash: index.payloadSha256,
        password: normalizedSnapPwd,
        stagingPayloadPath: p.join(staging.path, backupPayloadFileName),
      );

      final (localMedia, localFiles) = await scanIncrementalMedia(
        dataRoot: dataRoot,
        mediaIndex: state.mediaIndex,
      );
      final byHash = <String, IncrementalLocalFile>{};
      for (final entry in localMedia.entries) {
        byHash.putIfAbsent(entry.value.sha256, () => localFiles[entry.key]!);
      }

      final packsNeeded = <String, Map<String, List<String>>>{};
      for (final entry in index.media.entries) {
        final key = entry.key;
        final ref = entry.value;
        if (!isValidIncrementalMediaKey(key)) {
          throw FormatException('增量备份索引的媒体路径不合法：$key');
        }
        final localCandidate = localMedia[key]?.sha256 == ref.sha256
            ? localFiles[key]
            : byHash[ref.sha256];
        if (localCandidate != null) {
          final dest = File(stagingPathOf(staging, key));
          await dest.parent.create(recursive: true);
          await File(localCandidate.path).copy(dest.path);
          if (await syncSha256OfFile(dest) == ref.sha256) {
            continue;
          }
          await dest.delete();
        }
        packsNeeded
            .putIfAbsent(
              index.packs[ref.sha256]!,
              () => <String, List<String>>{},
            )
            .putIfAbsent(ref.sha256, () => <String>[])
            .add(key);
      }

      if (packsNeeded.isNotEmpty) {
        final remoteFiles = <String, CloudBackupEntry>{
          for (final file in await io.listFiles()) file.fileName: file,
        };
        final entries = <CloudBackupEntry>[];
        for (final packName in packsNeeded.keys) {
          final entry = remoteFiles[packName];
          if (entry == null) {
            throw CloudBackupException(CloudBackupFailure.notFound, packName);
          }
          entries.add(entry);
        }
        final total = entries.every((e) => e.size != null)
            ? entries.fold<int>(0, (sum, e) => sum + e.size!)
            : null;
        final packScratch = Directory(p.join(working.path, 'pack_scratch'));
        await packScratch.create(recursive: true);
        var done = 0;
        for (final entry in entries) {
          final packFile = await io.download(
            entry,
            onProgress: (transferred, _) =>
                onProgress?.call(done + transferred, total),
          );
          try {
            final missing = await placeIncrementalPackContents(
              pack: packFile,
              targets: packsNeeded[entry.fileName]!,
              staging: staging,
              scratch: packScratch,
              password: normalizedSnapPwd,
            );
            if (missing.isNotEmpty) {
              throw FormatException('增量备份的媒体包已损坏：${entry.fileName}');
            }
            done += await packFile.length();
          } finally {
            if (await packFile.exists()) await packFile.delete();
          }
        }
      }

      onPhase?.call(LocalBackupPhase.packing);
      final outputPath = p.join(
        temporary.path,
        'jotsy_export_${DateTime.now().microsecondsSinceEpoch}.zip',
      );
      await BackupArchiveIO.encodeDirectory(
        staging,
        outputZipPath: outputPath,
        password: normalizedOutPwd,
      );
      AppMemoryManager.instance.requestNativeTrimAfterHeavyWork();
      return File(outputPath);
    } finally {
      if (await working.exists()) await working.delete(recursive: true);
    }
  }

  static Future<void> _writeVerifiedSnapshotPayloadToStaging({
    required IncrementalRemoteIO io,
    required CloudBackupEntry snapEntry,
    required String expectedHash,
    required String? password,
    required String stagingPayloadPath,
  }) async {
    final payloadJson = await io.readSnapshotPayload(
      snapEntry,
      password: password,
    );
    await Isolate.run(() {
      final decodedJson = jsonDecode(payloadJson);
      if (decodedJson is! Map<String, dynamic> ||
          incrementalPayloadSha256(decodedJson) != expectedHash) {
        throw const FormatException('增量备份快照的载荷与索引不匹配');
      }
      File(stagingPayloadPath).writeAsStringSync(payloadJson, flush: true);
    }, debugName: 'backup.verifyExportPayload');
  }

  static _IncrementalPayloadSummary _verifyIncrementalPayloadSync(
    String payloadJson,
    String expectedHash,
  ) {
    final decodedJson = jsonDecode(payloadJson);
    if (decodedJson is! Map<String, dynamic> ||
        incrementalPayloadSha256(decodedJson) != expectedHash) {
      throw const FormatException('snapshot payload hash mismatch');
    }
    final payload = BackupPayload.fromJson(decodedJson);
    final referencedMedia = _collectPayloadMediaKeys(payload);
    return _IncrementalPayloadSummary(
      diaryCount: payload.diaries.length,
      tagCount: payload.tags.length,
      notebookCount: payload.notebooks.length,
      todoCount: payload.todos.length,
      anniversaryCount: payload.anniversaries.length,
      templateCount: payload.diaryTemplates.length,
      referencedMedia: referencedMedia,
    );
  }

  static const List<String> _coverDirectories = <String>[
    'diary_covers',
    DiaryMediaStorageService.imagesDirectoryName,
  ];
  static const List<String> _imageDirectories = <String>[
    DiaryMediaStorageService.imagesDirectoryName,
  ];
  static const List<String> _audioDirectories = <String>[
    DiaryAudioStorageService.directoryName,
  ];
  static const List<String> _fileDirectories = <String>[
    DiaryMediaStorageService.videosDirectoryName,
    DiaryMediaStorageService.attachmentsDirectoryName,
  ];

  /// 收集备份载荷里结构化引用的全部托管媒体键（与 `BackupPayload.rebindMedia`
  /// 严格同一口径：按正文块类型提取图片/录音/视频/附件、日记与日记本与草稿
  /// 封面、留言图片、AI 消息附图，以及设置 `appSurfaceRaw` 引用的背景图）。
  ///
  /// 不扫描普通段落文字与代码文本，避免把正文中形如 `diary_images/example.jpg`
  /// 的纯文本误判为缺失附件。
  static Set<String> _collectPayloadMediaKeys(BackupPayload payload) {
    final keys = <String>{};

    void addPath(String? raw, List<String> allowedDirectories) {
      final key = _managedMediaKeyOf(raw, allowedDirectories);
      if (key != null) keys.add(key);
    }

    void addContentBlocks(String? content) {
      if (content == null || content.trim().isEmpty) return;
      for (final media in diaryContentMedia(content)) {
        final dirs = switch (media.kind) {
          DiaryBlockMediaKind.image => _imageDirectories,
          DiaryBlockMediaKind.audio => _audioDirectories,
          DiaryBlockMediaKind.video ||
          DiaryBlockMediaKind.attachment => _fileDirectories,
        };
        addPath(media.path, dirs);
      }
    }

    for (final diary in payload.diaries) {
      addContentBlocks(diary.content);
      addPath(diary.cover, _coverDirectories);
    }
    for (final draft in payload.diaryDrafts) {
      final decoded = _tryDecodeMap(draft.payload);
      if (decoded == null) continue;
      final content = decoded['contentDocJson'];
      if (content is String) addContentBlocks(content);
      final cover = decoded['cover'];
      if (cover is String) addPath(cover, _coverDirectories);
    }
    for (final notebook in payload.notebooks) {
      final decoded = _tryDecodeMap(notebook.payload);
      if (decoded == null) continue;
      final cover = decoded['cover'];
      if (cover is String) addPath(cover, _coverDirectories);
    }
    for (final comment in payload.diaryComments) {
      for (final image in decodeDiaryCommentImages(comment.images)) {
        addPath(image, _imageDirectories);
      }
    }
    for (final message in payload.aiMessages) {
      for (final image in decodeAiMessageImages(message.images)) {
        if (image == kAiMessageImageRemoved) continue;
        addPath(image, _imageDirectories);
      }
    }
    keys.addAll(_collectSettingsBackgroundKeys(payload.settings));
    return keys;
  }

  static Map<String, dynamic>? _tryDecodeMap(String raw) {
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  /// 按与 `BackupMediaPaths.rewritePath` 一致的规则，把单个结构化媒体路径
  /// 规整为托管相对键（如 `diary_images/a.jpg`）；远程 URL、外部路径或
  /// 含越界 `..` 的路径返回 null。
  static String? _managedMediaKeyOf(
    String? sourcePath,
    List<String> directoryNames,
  ) {
    final source = sourcePath?.trim();
    if (source == null || source.isEmpty) return null;
    final uri = Uri.tryParse(source);
    if (uri != null &&
        uri.hasScheme &&
        uri.scheme != 'file' &&
        !RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(source)) {
      return null;
    }
    final localSource = uri?.scheme == 'file'
        ? Uri.decodeComponent(uri!.path)
        : source;
    final segments = p.posix
        .split(localSource.replaceAll('\\', '/'))
        .where((segment) => segment.isNotEmpty && segment != '.')
        .toList(growable: false);
    for (final directoryName in directoryNames) {
      final directoryIndex = segments.lastIndexOf(directoryName);
      if (directoryIndex < 0 || directoryIndex + 1 >= segments.length) {
        continue;
      }
      final relativePath = p.posix.normalize(
        p.posix.joinAll(segments.skip(directoryIndex + 1)),
      );
      if (p.posix.isAbsolute(relativePath) ||
          relativePath == '..' ||
          relativePath.startsWith('../')) {
        return null;
      }
      return '$directoryName/$relativePath';
    }
    return null;
  }

  /// 从备份设置 `appSurfaceRaw` 提取被引用的背景图键（`app_backgrounds/<文件名>`），
  /// 与 `AppSurfaceSettings.referencedImages` 及 `sync_canonical_settings.dart`
  /// 覆盖同一范围（`global.image` 与 `areas.<区域>.background.image`）。
  static Set<String> _collectSettingsBackgroundKeys(
    Map<String, dynamic>? settings,
  ) {
    final raw =
        settings?[backupSettingsKeyOf(
          AppBackgroundStorageService.directoryName,
        )];
    if (raw is! String || raw.trim().isEmpty) return const <String>{};
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return const <String>{};
    }
    if (decoded is! Map) return const <String>{};
    final keys = <String>{};
    void collectBackground(Object? background) {
      if (background is! Map) return;
      final image = background['image'];
      if (image is! String) return;
      final trimmed = image.trim();
      if (AppBackgroundStorageService.isValidName(trimmed)) {
        keys.add('${AppBackgroundStorageService.directoryName}/$trimmed');
      }
    }

    collectBackground(decoded['global']);
    final areas = decoded['areas'];
    if (areas is Map) {
      for (final area in areas.values) {
        if (area is Map) {
          collectBackground(area['background']);
        }
      }
    }
    return keys;
  }

  static String? _normalizePassword(String? raw) {
    final value = raw?.trim();
    return value == null || value.isEmpty ? null : value;
  }
}

class _IncrementalPayloadSummary {
  const _IncrementalPayloadSummary({
    required this.diaryCount,
    required this.tagCount,
    required this.notebookCount,
    required this.todoCount,
    required this.anniversaryCount,
    required this.templateCount,
    required this.referencedMedia,
  });

  final int diaryCount;
  final int tagCount;
  final int notebookCount;
  final int todoCount;
  final int anniversaryCount;
  final int templateCount;
  final Set<String> referencedMedia;
}
