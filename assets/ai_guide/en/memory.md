---
id: memory
title: AI Memory
summary: Let AI remember preferences, people, and ongoing updates across chats; review, consolidate, import/export, and privacy boundaries.
features: [ai]
platforms: []
destinations: [ai_memory, ai_settings]
keywords: [memory, AI memory, remember, forget, consolidate, pending review, people, places, preferences, about me, patterns, export memory, import memory, no memory, LAN sync]
---
AI Memory is off by default. When enabled, it lets AI carry your preferences, important people, and ongoing updates across conversations, reflections, writing prompts, recaps, and writing actions without re-explaining yourself every time.

## Turn it on and browse
1. Go to Settings → AI assistant → Memory and turn on "Use memory" (or toggle Memory under Features in AI settings).
2. Any previous "About me" notes are migrated into pinned memories automatically, and the old screen focuses on "Writing style".
3. Memories are grouped into Preferences, About you, People & places, Periods & events, Follow-ups, Patterns, and Other. Tap any item to edit, pin, mark as ended, archive, view its sources or edit history, or move it to Recently deleted (recoverable for 30 days, or purge permanently at any time).

## How memories are created
- **Written by you**: tap "New memory" on the Memory page, or tap "Remember this" beside one of your messages in chat to save locally without sending a network request.
- **Saved in chat**: with "Let AI save memories in chat" enabled, AI saves preferences or useful facts with an undoable card, and always asks for confirmation before forgetting anything. You can turn on "Don't use memory in this chat" per conversation from the title menu or the composer `+` menu.
- **Consolidation**: tap "Consolidate" on the Memory page (or "Consolidate memories from this recap" on a finished recap) to review new entries and chats incrementally using your fast model, with a report supporting per-item undo as well as full-run undo. Diary inferences go to "Pending review" by default. An off-by-default "Automatic consolidation" toggle is also available in Memory options for already-acknowledged providers.
- **Patterns & import/export**: optional local-stats pattern detection (non-diagnostic, always pending review) lives in Memory options. The Memory page `⋮` menu lets you export JSON or Markdown, or paste memories exported from ChatGPT or Claude into Pending review.

## Privacy and sync
- Private notebooks, the recycle bin, sealed time capsules, and AI privacy exclusions are never extracted or recalled; single-entry AI actions on private entries never read or write memories.
- AI writes and external imports block sensitive IDs, bank cards, passwords/keys, phone numbers, and exact street addresses locally; items you type manually on the Memory page are not blocked.
- Deleting a chat always keeps existing memories. Memories and entity cards are included in full backups and LAN sync.
