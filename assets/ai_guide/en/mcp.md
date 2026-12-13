---
id: mcp
title: MCP server
summary: Run a local Streamable HTTP MCP server to expose Jotsy's built-in AI tools to external AI clients
features: [mcp]
platforms: []
destinations: [mcp_settings, settings_features]
keywords: [MCP, Model Context Protocol, Streamable HTTP, external AI, Claude, Cursor, Cherry Studio, token, port, LAN, permissions, undo]
---
The MCP server lets external AI clients such as Cursor, Claude Desktop, Claude Code, Windsurf, and Cherry Studio call the exact same built-in tool suite as Jotsy's own AI assistant (diaries, to-dos, habits, notebooks, tags, templates, calendar, memory, and safe settings). It works independently without turning on the built-in AI assistant or adding any LLM API key.

## Setup and connection
1. Go to Settings → Features and turn on "MCP server" (off by default).
2. Open Settings → MCP server and switch on "Run MCP server". While Jotsy is running, the server listens locally at `http://127.0.0.1:38472/mcp` (the port can be changed under "Port").
3. Tap "Client config" to copy a ready-to-paste JSON snippet or Claude Code CLI command that already includes your device-local Bearer access token.
4. To connect from another device on the same Wi-Fi, turn on "Allow LAN access" so the server binds to `0.0.0.0` and shows your LAN addresses; every request still requires the Bearer token.

## Tools and permissions
- **Same built-in tools**: Tap "Tools" to browse every tool currently exposed. The list follows your enabled app features (to-dos, templates, comments, notebooks, AI memory) and MCP permissions.
- **Read-only by default**: Newly enabled MCP servers expose lookup and navigation tools only. Turn on "Allow modifying data" to permit creates/edits, "Allow deleting data" to permit recycle-bin moves and deletions, and "Allow viewing photos" to control `view_images`.
- **Call history and undo**: Every external call appears under "Recent calls" with clickable chips for affected diaries, to-dos, or notebooks. Any write or delete call can be reverted with one tap on "Undo".

## Privacy and security
- Private notebooks, the recycle bin, and sealed time capsules are never exposed over MCP. Write calls are refused while an editor page in Jotsy is actively editing to prevent overwriting unsaved work.
- Open "Data scope & exclusions" to choose which metadata fields, excluded notebooks/tags, and per-call word limits apply (shared with the built-in AI assistant).
- Your access token stays on this device only and is excluded from backups and LAN sync. Regenerate it at any time to disconnect clients using the old token.
