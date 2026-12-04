import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../database/app_database.dart';
import 'backup_constants.dart';
import 'diary_media_sweeper.dart';
import 'settings_service.dart';
import 'app_data_directory.dart';

/// 按引用回收日记媒体文件（图片、视频、附件、录音、封面）与选择器缓存。
///
/// 为什么不在编辑时直接删：移除图片、替换封面之后，用户仍可能撤销或放弃
/// 修改，已保存的日记也还指向旧文件；复制粘贴还会让多篇日记共用同一文件。
/// 所以编辑期只改文档，文件统一在这里回收：
/// - 引用来源：全部日记（含归档、回收站、时间胶囊）的正文/封面/metadata，
///   新建日记草稿，日记本载荷（封面放在 `diary_covers/`，只被日记本
///   引用），留言的图片列（留言图片与正文图片同在 `diary_images/`；
///   删除留言或彻底删除日记后，图片在这里按宽限期回收，撤销期间不受影响），
///   以及 AI 对话里用户附带的图片（`ai_messages.images`，同在
///   `diary_images/`；AI 把它加进日记后两处共用一个文件，删了对话日记照常）；
/// - 宽限期：[gracePeriod] 内写入的文件一律保留，覆盖“刚导入还没保存”的会话；
/// - 触发：启动后延迟一次（[scheduleStartupSweep]）、回收站彻底删除后一次。
///   请求串行执行，后一次一定读取到前一次之后的引用快照。
///
/// 主 isolate 只查询数据库和读取草稿；JSON 遍历与文件扫描在后台 isolate 中
/// 进行。任何一步失败都整轮放弃、不删除任何文件。
class DiaryMediaCleanupService {
  DiaryMediaCleanupService({
    required this._database,
    required this._settings,
    Future<Directory> Function()? documentsDirectory,
    Future<Directory> Function()? temporaryDirectory,
    DateTime Function()? clock,
    this.gracePeriod = const Duration(hours: 24),
    this.startupDelay = const Duration(seconds: 30),
  }) : _documentsDirectory = documentsDirectory ?? appDataRootDirectory,
       _temporaryDirectory = temporaryDirectory ?? getTemporaryDirectory,
       _clock = clock ?? DateTime.now;

  final AppDatabase _database;
  final Future<SettingsService> Function() _settings;
  final Future<Directory> Function() _documentsDirectory;
  final Future<Directory> Function() _temporaryDirectory;
  final DateTime Function() _clock;
  final Duration gracePeriod;
  final Duration startupDelay;

  Future<DiaryMediaSweepReport?> _tail = Future.value();
  Timer? _startupTimer;
  bool _startupScheduled = false;
  bool _disposed = false;

  /// 启动后只安排一次，延迟执行以免与首屏加载争抢 IO。
  void scheduleStartupSweep() {
    if (_startupScheduled || _disposed) return;
    _startupScheduled = true;
    _startupTimer = Timer(startupDelay, () {
      _startupTimer = null;
      unawaited(sweep());
    });
  }

  /// 排队执行一轮回收；失败返回 null，不向调用方抛出。
  ///
  /// [gracePeriod] 默认取构造时的宽限期。存储管理里用户主动清理时传零、
  /// [includeCaches] 为 false（只清托管媒体目录）：那条路径先确认没有编辑
  /// 页、撤销提示已关闭，并独占托管媒体写入闸门（`ManagedMediaWriteGate`，
  /// 局域网同步、HEIC 修复这些先放文件后写库的流程都在闸门里），刚放进来
  /// 还没写库的文件不会被抢先删掉。其他调用方不经闸门，必须留宽限期。
  Future<DiaryMediaSweepReport?> sweep({
    Duration? gracePeriod,
    bool includeCaches = true,
  }) => _tail = _tail.then(
    (_) => _sweepSafely(gracePeriod ?? this.gracePeriod, includeCaches),
  );

  /// 正在执行（已经开始读引用、遍历文件）的回收轮数，进程内所有实例合计。
  static int _running = 0;
  static Completer<void>? _idle;

  /// 等正在执行的回收都结束（没有时立即返回）。
  ///
  /// 导入时复用已有文件（`ManagedMediaDedup`）先把文件的修改时间设为现在，
  /// 再等这里：之后开始的回收都会因宽限期保留它，而改时间之前就已经判定
  /// 要删它的那一轮，等它结束后再看文件还在不在。
  static Future<void> whenSweepsIdle() =>
      _running == 0 ? Future<void>.value() : (_idle ??= Completer()).future;

  Future<DiaryMediaSweepReport?> _sweepSafely(
    Duration gracePeriod,
    bool includeCaches,
  ) async {
    if (_disposed) return null;
    _running++;
    try {
      return await _sweepOnce(gracePeriod, includeCaches);
    } finally {
      if (--_running == 0) {
        final idle = _idle;
        _idle = null;
        idle?.complete();
      }
    }
  }

  Future<DiaryMediaSweepReport?> _sweepOnce(
    Duration gracePeriod,
    bool includeCaches,
  ) async {
    try {
      final documentsPath = (await _documentsDirectory()).path;
      final temporaryPath = (await _temporaryDirectory()).path;
      final now = _clock();
      // 先在后台 isolate 预检托管目录里有没有已过宽限期的文件或空子目录：
      // 没有任何候选时跳过整库 SQLite 引用读取，减少启动后无谓的全表文本搬运。
      final hasManagedCandidates = await _hasExpiredManagedMediaInBackground(
        documentsPath,
        now,
        gracePeriod,
      );
      if (!hasManagedCandidates && !includeCaches) {
        return const DiaryMediaSweepReport(deletedFiles: 0, freedBytes: 0);
      }
      final request = hasManagedCandidates
          ? await _buildRequest(
              documentsPath: documentsPath,
              temporaryPath: temporaryPath,
              now: now,
              gracePeriod: gracePeriod,
              includeCaches: includeCaches,
            )
          : DiaryMediaSweepRequest(
              documentsPath: documentsPath,
              temporaryPath: temporaryPath,
              referenceSources: const <String?>[],
              now: now,
              gracePeriod: gracePeriod,
              includeCaches: true,
              sweepManagedMedia: false,
            );
      final report = await _runInBackground(request);
      if (report.deletedFiles > 0) {
        debugPrint(
          'Diary media cleanup removed ${report.deletedFiles} files '
          '(${report.freedBytes} bytes).',
        );
      }
      return report;
    } catch (error, stackTrace) {
      debugPrint('Diary media cleanup skipped: $error\n$stackTrace');
      return null;
    }
  }

  static Expression<bool> _containsAnyMediaDir(Expression<String> column) {
    Expression<bool> expr = column.contains(backupMediaDirectories.first);
    for (var i = 1; i < backupMediaDirectories.length; i++) {
      expr = expr | column.contains(backupMediaDirectories[i]);
    }
    return expr;
  }

  Future<DiaryMediaSweepRequest> _buildRequest({
    required String documentsPath,
    required String temporaryPath,
    required DateTime now,
    required Duration gracePeriod,
    required bool includeCaches,
  }) async {
    // 只从 SQLite 读出包含托管目录名或非空封面的行，纯文字日记/留言/AI 消息
    // 在数据库层直接过滤，避免整库正文被读进 Dart 堆再拷贝到后台 isolate。
    final diaries = _database.diaries;
    final rows =
        await (_database.selectOnly(diaries)
              ..addColumns([diaries.content, diaries.cover, diaries.metadata])
              ..where(
                (diaries.cover.isNotNull() & diaries.cover.equals('').not()) |
                    _containsAnyMediaDir(diaries.content) |
                    _containsAnyMediaDir(diaries.metadata),
              ))
            .get();
    // 草稿箱里的正文与封面同样引用托管目录下的文件：整份草稿 JSON 作为来源。
    final drafts = _database.diaryDrafts;
    final draftRows =
        await (_database.selectOnly(drafts)
              ..addColumns([drafts.payload])
              ..where(_containsAnyMediaDir(drafts.payload)))
            .get();
    // 日记本封面只出现在 notebooks.payload 的 JSON 里，整份载荷作为来源。
    final notebooks = _database.notebooks;
    final notebookRows =
        await (_database.selectOnly(notebooks)
              ..addColumns([notebooks.payload])
              ..where(_containsAnyMediaDir(notebooks.payload)))
            .get();
    // 留言图片只出现在 diary_comments.images 的 JSON 数组里。
    final comments = _database.diaryComments;
    final commentRows =
        await (_database.selectOnly(comments)
              ..addColumns([comments.images])
              ..where(_containsAnyMediaDir(comments.images)))
            .get();
    // AI 对话里用户附带的图片只出现在 ai_messages.images 的 JSON 数组里。
    final messages = _database.aiMessages;
    final messageRows =
        await (_database.selectOnly(messages)
              ..addColumns([messages.images])
              ..where(_containsAnyMediaDir(messages.images)))
            .get();
    final settings = await _settings();
    final referenceSources = <String?>[];
    for (final row in rows) {
      final content = row.read(diaries.content);
      if (content != null && content.isNotEmpty) referenceSources.add(content);
      final cover = row.read(diaries.cover);
      if (cover != null && cover.isNotEmpty) referenceSources.add(cover);
      final metadata = row.read(diaries.metadata);
      if (metadata != null && metadata.isNotEmpty) {
        referenceSources.add(metadata);
      }
    }
    for (final row in draftRows) {
      final payload = row.read(drafts.payload);
      if (payload != null && payload.isNotEmpty) referenceSources.add(payload);
    }
    for (final row in notebookRows) {
      final payload = row.read(notebooks.payload);
      if (payload != null && payload.isNotEmpty) referenceSources.add(payload);
    }
    for (final row in commentRows) {
      final images = row.read(comments.images);
      if (images != null && images.isNotEmpty) referenceSources.add(images);
    }
    for (final row in messageRows) {
      final images = row.read(messages.images);
      if (images != null && images.isNotEmpty) referenceSources.add(images);
    }
    // 旧版本的单份草稿迁进草稿箱前仍算引用（迁移成功后此键清空）。
    final legacyDraft = settings.createDiaryDraftRaw;
    if (legacyDraft != null && legacyDraft.isNotEmpty) {
      referenceSources.add(legacyDraft);
    }
    return DiaryMediaSweepRequest(
      documentsPath: documentsPath,
      temporaryPath: temporaryPath,
      referenceSources: referenceSources,
      now: now,
      gracePeriod: gracePeriod,
      includeCaches: includeCaches,
    );
  }

  static Future<bool> _hasExpiredManagedMediaInBackground(
    String documentsPath,
    DateTime now,
    Duration gracePeriod,
  ) => Isolate.run(
    () => hasExpiredManagedMediaCandidates(
      documentsPath: documentsPath,
      now: now,
      gracePeriod: gracePeriod,
    ),
  );

  /// 静态方法保证闭包只捕获请求本身，不会把数据库等不可发送对象带进 isolate。
  static Future<DiaryMediaSweepReport> _runInBackground(
    DiaryMediaSweepRequest request,
  ) => Isolate.run(() => sweepDiaryMediaFiles(request));

  void dispose() {
    _disposed = true;
    _startupTimer?.cancel();
    _startupTimer = null;
  }
}
