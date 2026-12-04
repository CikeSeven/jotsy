import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/app_service.dart';

/// “导出日记”页的轻量候选：全部未删除、已解封的日记元数据（含归档），
/// 不含富文本正文，由页面按日期范围与标签筛选；真正点击导出时再按需读取完整篇目。
final diaryExportCandidatesProvider =
    StreamProvider.autoDispose<List<DiaryExportCandidate>>((Ref ref) {
      return ref.watch(appDatabaseProvider).watchActiveDiaryExportCandidates();
    });
