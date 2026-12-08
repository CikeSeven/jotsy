# 跨日作息（新的一天开始时间）

> 专题约束，与 AGENTS.md 同等效力；改动本主题前先读本文件，新规则写在这里。

## 模型与存储
- 必须：设置收在单个 JSON 键 `app.settings.day_start`（`DayStartSettings`），逐字段容错；全部为默认（00:00、双范围开启、24+ 小时制）时删键不写冗余数据，随备份导出并随局域网“同步设置”同步。
- 必须：分界整点限定为 `00:00–06:00`（0 表示自然日关闭，对应 24–30 小时制）；日记生态（`diaryBoundary`）与待办 / 打卡 / 专注（`todoBoundary`）各自独立开关，关闭某范围时该范围退回 `DayBoundary.midnight`。
- 必须：数据库持久化始终存真实墙钟时间戳（`created_at` / `updated_at` / `started_at` 等），跨日分界只作逻辑日解读与查询区间偏移，禁止改写已有时间戳或因该功能做数据库表迁移。
- 必须：逻辑日与时间区间换算统一经 `DayBoundary`（使用日历分量构造，禁止直接加减 24 小时，以免夏令时切换日偏移）；SQLite 按月 / 按日聚合经 `'localtime'` 后再加 `'-N hours'` 修饰符。

## 生效范围与边界
- 必须：日记生态（新建 / 补写、卡片 / 预览、时间线、日历、这天的心情 / 照片、探索、智能日记本、AI、桌面小组件日记节）读取 `diaryDayBoundaryProvider` / `DiaryDayBoundaryScope`；待办 / 打卡 / 专注（含通知记一笔与桌面小组件待办 / 专注节）读取 `todoDayBoundaryProvider`。
- 必须：纯日期时间胶囊的解封日与纯日期的纪念日基准日不做跨日平移；日历的纯日期胶囊创建入口以真实时钟判定是否仍晚于当前时刻。
- 必须：应用从后台切回前台时同时刷新 `diaryTodayProvider` 与 `todoTodayProvider`，确保跨过分界整点后“今天”即时翻天。

## 展示与设置入口
- 必须：跨日延续时段（`00:00 <= t < startHour`）的时刻展示提供 24+ 小时制（默认，`25:30`）与次日标注（`次日 01:30` 等）二选一，统一经 `AppLocalizations.formatClockTime` / `formatLogicalMinuteOfDay`；窄轨道节点传 `compact: true`。
- 必须：设置入口放在 设置 → 通用（`SettingsDayStartTile` → `DayStartSettingsPage`）；当 `AppFeatures.todos` 关闭时隐藏待办范围开关，但保留其已存布尔值。
- 例外：默认 00:00（`DayBoundary.midnight`）时，日期、时刻、查询 SQL 与桌面小组件快照输出必须与关闭前完全一致。
