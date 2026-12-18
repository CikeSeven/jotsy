import 'app_diagnostics.dart';
import 'cloud_backup_incremental_state.dart';
import 'cloud_backup_models.dart';
import 'local_backup_models.dart';

enum _BackupOutcome { skipped }

/// 自动备份会把失败转换为状态返回，不能仅凭 Future 完成判断上传成功。
Future<T> traceBackup<T>(
  DiagnosticOperation? operation,
  Future<T> Function() action,
) {
  final log = AppDiagnostics.active;
  if (operation == null || log == null) return action();
  final automatic =
      operation == DiagnosticOperation.localAutoBackup ||
      operation == DiagnosticOperation.cloudAutoBackup;
  return _record(log.begin(operation), action, automatic: automatic);
}

Future<T> _record<T>(
  DiagnosticSpan trace,
  Future<T> Function() action, {
  required bool automatic,
}) async {
  try {
    final result = await action();
    if (result is CloudAutoBackupStatus) {
      trace.finish(
        outcome: result.outcome,
        failure: result.failure,
        bytes: result.bytes,
      );
    } else if (automatic && result == null) {
      trace.finish(outcome: _BackupOutcome.skipped);
    } else {
      trace.finish();
    }
    return result;
  } catch (error) {
    trace.finish(
      error: error,
      failure: switch (error) {
        CloudBackupException e => e.failure,
        LocalBackupException e => e.failure,
        _ => null,
      },
      status: error is CloudBackupException ? error.statusCode : null,
    );
    rethrow;
  }
}
