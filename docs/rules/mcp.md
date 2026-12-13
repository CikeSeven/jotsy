# MCP 服务

> 专题约束，与 AGENTS.md 同等效力；改动本主题前先读本文件，新规则写在这里。

- 必须：MCP 服务独立于内置 AI 助手（不依赖 `AppFeatures.ai` 与 `AiProviderStore`），由 `AppFeatures.mcp`（默认关闭）与 `AppPlatform.supportsMcp` 联合门控；关闭开关或未启用服务时不绑定端口、不碰网络。
- 必须：MCP 对外暴露的工具清单、参数 schema、集中校验、引用解析、隐私过滤与执行逻辑直接复用 `lib/ui/ai/tools/ai_tool_registry.dart`（`aiTools`），禁止另起一套平行工具实现；`mcp` 开关与 MCP 自身配置禁止接入 `set_feature_enabled` 或 `change_settings`，只给 `open_page`（`mcp_settings`）。
- 必须：传输层采用纯 Dart `dart:io` Streamable HTTP（默认仅监听 `127.0.0.1`，端点 `/mcp`），禁止引入第三方 MCP SDK；所有非预检请求须经常量时间 Bearer Token 校验、Host / Origin 防 DNS Rebinding 校验与请求体限长。
- 必须：本机配置与访问令牌收进单个本机键 `app.mcp.config`（`McpConfigStore`），不随备份导出、不参与局域网同步；重新生成令牌时立即清空全部活跃会话。
- 必须：默认只读；写入类（`AiToolEffect.write`）与删除类（`AiToolEffect.destructive`）工具分别由 `allowWrites`、`allowDeletes` 独立门控；私密日记本、回收站、未解封胶囊与共享的 AI 隐私排除项一律硬拦截。
- 必须：MCP 写 / 删工具串行执行并经 `EditingSessionRegistry` 冲突检查与占锁；每次调用记入运行期内存历史，带撤销载荷的改动支持经 `AiTool.undo` 撤销（冲突走 `AiUndoConflict` 确认）。
