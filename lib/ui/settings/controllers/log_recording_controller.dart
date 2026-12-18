// 页面只管理本机记录列表与文件操作。录制由 LogRecorder 持有，返回上一页
// 或切到编辑器不释放会话，手动停止和自动停止都刷新历史。
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../../core/services/backup_file_save_service.dart';
import '../../../core/services/log_recorder.dart';
import '../../../l10n/app_localizations.dart';
import '../../home/widgets/home_hint_visibility_scope.dart';
import '../../widgets/app_modal/app_dialog.dart';

class LogRecordingController extends ChangeNotifier {
  LogRecordingController(this.recorder) {
    recorder.addListener(_changed);
    history = recorder.history();
  }

  final LogRecorder recorder;
  late Future<List<RecordedLog>> history;
  bool busy = false;
  bool _disposed = false;

  void _changed() {
    if (recorder.phase == LogPhase.saved || recorder.phase == LogPhase.failed) {
      history = recorder.history();
    }
    notifyListeners();
  }

  void reload() {
    history = recorder.history();
    notifyListeners();
  }

  Future<void> export(BuildContext context, RecordedLog log) async {
    if (busy) return;
    busy = true;
    notifyListeners();
    final l10n = context.l10n;
    try {
      final path = await BackupFileSaveService.saveFile(
        file: log.file,
        fileName: p.basename(log.file.path),
        dialogTitle: l10n.desktopSaveAs,
        mimeType: 'text/plain',
        extension: 'txt',
      );
      if (context.mounted && path != null && path.isNotEmpty) {
        _hint(context, l10n.logRecordingExported);
      }
    } catch (_) {
      if (context.mounted) _hint(context, l10n.logRecordingFileError);
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> delete(BuildContext context, RecordedLog log) async {
    if (busy) return;
    final l10n = context.l10n;
    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (context) {
        final colors = Theme.of(context).colorScheme;
        return AlertDialog(
          title: Text(l10n.logRecordingDelete),
          content: Text(l10n.formatDateTimeMinute(log.started)),
          actions: [
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: colors.onSurfaceVariant,
              ),
              onPressed: () => Navigator.pop(context, false),
              child: Text(l10n.commonCancel),
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: colors.error),
              onPressed: () => Navigator.pop(context, true),
              child: Text(l10n.commonDelete),
            ),
          ],
        );
      },
    );
    if (confirmed != true || _disposed) return;
    try {
      await log.file.delete();
    } catch (_) {
      if (context.mounted) _hint(context, l10n.logRecordingFileError);
    }
    if (!_disposed) reload();
  }

  void _hint(BuildContext context, String message) {
    HomeHintVisibilityScope.showTrackedSnackBar(
      context: context,
      snackBar: SnackBar(content: Text(message)),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    recorder.removeListener(_changed);
    super.dispose();
  }
}
