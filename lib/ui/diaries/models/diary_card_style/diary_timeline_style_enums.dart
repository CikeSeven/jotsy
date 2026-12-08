/// 时间线布局专属样式与行为枚举。
///
/// 持久化按 `Enum.name` 存取：改名即改存储格式，新增值只能追加；旧版本或
/// 备份里出现未知名字时只让该字段回退到默认值。
library;

/// 时间线卡片形态。
enum TimelineCardMaterial { bubble, card, flat }

/// 时间线卡片底色来源。
enum TimelineCardTint { theme, mood }

/// 时间线疏密档位。
enum TimelineDensity { compact, standard, relaxed }

/// 左侧时间轨道线型。
enum TimelineRailStyle { solid, dashed, none }

/// 左侧轨道节点样式。
enum TimelineNodeStyle { face, emoji, dot, time, thumb }

/// 左侧轨道节点尺寸。
enum TimelineNodeSize { s, m, l }

/// 日期锚形态。
enum TimelineAnchorStyle { big, label, none }

/// 时间线分组粒度。
enum TimelineGroupBy { day, week, month }

/// 月份分隔卡形态。
enum TimelineMonthCardStyle { mood, stats, none }

/// 每条日记的时间写法。
enum TimelineTimeFormat { clock, relative, period, none }

/// 没写标题时的展示方式。
enum TimelineUntitledMode { body, first }

/// 点击“展开全文”时的动作。
enum TimelineExpandMode { inline, open }

/// 正文图片展示方式。
enum TimelineImageLayout { grid, hero, strip, none }

/// 留言条数截取方式。
enum TimelineCommentPick { latest, earliest, ends }

/// 留言排列顺序。
enum TimelineCommentOrder { asc, desc }

/// 留言超出显示条数时的操作。
enum TimelineCommentMore { link, expand }

/// 留言块外观样式。
enum TimelineCommentStyle { block, thread, bubble }

/// 留言时间写法。
enum TimelineCommentTime { after, date }

/// “那年今日”回溯范围（行为）。
enum TimelineOtdRange { day, week }

/// 当天完成的待办与打卡展示方式（行为）。
enum TimelineTodosMode { fold, list, none }

/// 未解封时间胶囊的展示方式（行为）。
enum TimelineCapsuleMode { countdown, lock }

/// 单击日期锚的动作（行为）。
enum TimelineAnchorTap { start, jump, calendar }

/// 条目左滑动作（行为）。
enum TimelineSwipeAction { archive, none }

/// 时间线入场动效（行为）。
enum TimelineEntranceStyle { grow, fade, none }
