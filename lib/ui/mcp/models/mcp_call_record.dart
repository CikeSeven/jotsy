// MCP 工具调用记录模型（供 MCP 设置页展示调用历史、涉及对象与一键撤销）。
//
// 职责边界：
// - 只存本机运行期内存（最新 100 条），不落库、不随备份与同步；
// - 复用内置 AI 工具的 [AiToolGroup]、[AiToolEffect]、[AiToolSubject] 与
//   [AiToolNavigation]，保证卡片展示、点击跳转与撤销逻辑与内置 AI 完全一致。

import 'package:meta/meta.dart';

import '../../ai/models/ai_tool_subject.dart';
import '../../ai/tools/ai_tool.dart';

enum McpCallStatus { succeeded, failed, undone }

@immutable
class McpCallRecord {
  const McpCallRecord({
    required this.id,
    required this.toolName,
    required this.group,
    required this.effect,
    required this.label,
    required this.status,
    required this.calledAt,
    required this.durationMs,
    this.clientName,
    this.summary,
    this.error,
    this.subjects = const <AiToolSubject>[],
    this.undo,
    this.navigation,
  });

  final String id;
  final String toolName;
  final AiToolGroup group;
  final AiToolEffect effect;

  /// 工具调用的可读标题（经 `AiTool.labelWith` / `AiTool.label` 生成）。
  final String label;
  final McpCallStatus status;
  final DateTime calledAt;
  final int durationMs;

  /// 发起调用的 MCP 客户端名称（来自 `initialize.clientInfo.name`）。
  final String? clientName;
  final String? summary;
  final String? error;
  final List<AiToolSubject> subjects;

  /// 写 / 删工具返回的撤销载荷，交回 `AiTool.undo`。
  final Map<String, Object?>? undo;

  /// `open_page` 返回的页面导航信息。
  final AiToolNavigation? navigation;

  bool get canUndo => status == McpCallStatus.succeeded && undo != null;

  McpCallRecord copyWith({McpCallStatus? status}) => McpCallRecord(
    id: id,
    toolName: toolName,
    group: group,
    effect: effect,
    label: label,
    status: status ?? this.status,
    calledAt: calledAt,
    durationMs: durationMs,
    clientName: clientName,
    summary: summary,
    error: error,
    subjects: subjects,
    undo: undo,
    navigation: navigation,
  );
}
