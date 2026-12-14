// 在 Drift 最外层记录实际执行结果（含事务和批处理）。语句只用于识别
// schema 内已声明的表，不记录 SQL、参数、行内容或 insert 返回的主键。
import 'package:drift/drift.dart';

import '../services/app_diagnostics.dart';

class DatabaseDiagnostics extends QueryInterceptor {
  Set<String>? _tables;
  static final _table = RegExp(
    r'\b(?:FROM|INTO|UPDATE)\s+["`\[]?([a-zA-Z_0-9]+)',
    caseSensitive: false,
  );

  @override
  Future<bool> ensureOpen(QueryExecutor executor, QueryExecutorUser user) {
    if (AppDiagnostics.active != null && user is GeneratedDatabase) {
      _tables ??= user.allTables.map((table) => table.actualTableName).toSet();
    }
    return executor.ensureOpen(user);
  }

  Future<T> _query<T>(
    DbOperation operation,
    Future<T> Function() action, {
    String? sql,
    int? batchSize,
  }) {
    final log = AppDiagnostics.active;
    if (log == null) return action();
    final name = sql == null ? null : _table.firstMatch(sql)?[1];
    return log.database(
      operation,
      action,
      table: _tables?.contains(name) == true ? name : null,
      batchSize: batchSize,
    );
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _query(
    DbOperation.select,
    () => executor.runSelect(statement, args),
    sql: statement,
  );

  @override
  Future<int> runInsert(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _query(
    DbOperation.insert,
    () => executor.runInsert(statement, args),
    sql: statement,
  );

  @override
  Future<int> runUpdate(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _query(
    DbOperation.update,
    () => executor.runUpdate(statement, args),
    sql: statement,
  );

  @override
  Future<int> runDelete(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _query(
    DbOperation.delete,
    () => executor.runDelete(statement, args),
    sql: statement,
  );

  @override
  Future<void> runCustom(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _query(
    DbOperation.custom,
    () => executor.runCustom(statement, args),
    sql: statement,
  );

  @override
  Future<void> runBatched(
    QueryExecutor executor,
    BatchedStatements statements,
  ) => _query(
    DbOperation.batch,
    () => executor.runBatched(statements),
    batchSize: statements.arguments.length,
  );

  @override
  Future<void> commitTransaction(TransactionExecutor inner) =>
      _query(DbOperation.commit, inner.send);

  @override
  Future<void> rollbackTransaction(TransactionExecutor inner) =>
      _query(DbOperation.rollback, inner.rollback);
}
