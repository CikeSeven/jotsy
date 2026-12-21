# 桌面小组件

> 专题约束，与 AGENTS.md 同等效力；改动本主题前先读本文件，新规则写在这里。界面规格见 DESIGN.md §5.36。

## 范围与分工
- 必须：数据小组件与应用内工作室只在 Android（`AppPlatform.supportsHomeWidgets`），其他平台不出现设置入口、不发布快照；与插件打交道只经 `HomeWidgetGateway`。
- 例外：iOS（`AppPlatform.supportsWidgetKitShortcuts`）只在系统 WidgetKit 中提供日期和快捷入口，使用四语系统资源。禁止读取应用数据库或共享日记、待办及媒体内容。冷启动和运行中点按只接受固定的写日记与待办链接，拒绝自带参数的其他动作，沿用统一导航、功能开关与应用锁。下文数据快照、Glance 预览和写入规则只适用于 Android。
- 必须：数据、隐私过滤、文案与配色在 Dart 侧算进快照，原生 Glance 只渲染；禁止在 Kotlin 重写查询、私密判断、农历或复数规则。

## 快照
- 必须：快照只由 `HomeWidgetSnapshotBuilder` 构建、存单个键；原生遇到更高的格式版本只画认得的字段。
- 必须：按日期变化的内容逐日预算 14 天，超出时只显示公历日期与星期，不显示可能过期的内容。
- 必须：那年今日、最近日记与热力档位和探索页 / 首页同一口径；照片只交本机路径，不把文件交给桌面进程。
- 必须：上限为未完成待办 80、今天完成 20、进行中打卡 16（限额内优先保留已配置或正在预览的单选打卡；无法收录时小尺寸单选不静默替换成其他可直接记一笔的项目）、今天专注记录 6、摘要 140 字、最近日记 8 篇、照片回忆 40 篇、热力图 53 周、心情年历全年 365/366 天与跨年近 13 周。
- 必须：专注小组件进行中导出 `endsAtMs` 与按待办跨日作息格式化的 `endsAtLabel`；原生渲染发现本机时刻已超过 `endsAtMs` 时自动回退为空闲态，并在 `endsAt + 3s` 排定时重画。
- 必须：打卡快照与 `TodoHabitBoard` / `TodoHabitStyle` 同口径，保留完整看板的 `doneCount` / `dueCount` 汇总与未来 14 天排期 `days`（缺少当天排期时原生退化为只打开详情，写入端同时复核排期与 `canLogOn`）；“至多”打卡不在桌面变形为九瓣饼干，超量改用警示色（浓郁底色下使用高对比度 `errorContainer` / `onErrorContainer`）；未配置快捷步长（`quickLogValue == null`）时不导出 `step`，桌面点按退化为打开详情；休息日与非打卡日不提供桌面直接记一次；1×1 已达成的“至少”打卡点按打开详情以免盲记；宽版（4×1 / 4×2 / 4×4）单选模式仅展示选定项目，4×4 行数按容器实际高度扣减顶底摘要后决定。
- 必须：新增界面语言须在 `home_widget_plurals.dart` 登记复数代表数（测试兜底）。
- 必须：快照字段变化时同步改 Kotlin 解析，并用 `UPDATE_WIDGET_FIXTURE=1` 重新生成原生测试夹具。

## 同步与刷新
- 必须：快照只由 `HomeWidgetSyncController` 写入，没有小组件且小组件页没开时不做、内容不变不写。
- 必须：新增种类、数据节或数据来源的表时同步登记重画计划与监听的表（含 `todoCheckins` 与 `todoFocusProvider`）；每天排好之后 14 天按各自生效日分界整点（默认零点）的重画（快速记录 / 单键快捷另按问候时段、时光进度另按整点、专注与单键快捷在进行中另按 `endsAt + 3s` 排重画）。

## 设置与配置
- 必须：设置只存 `app.settings.home_widgets`，是本机偏好：不随备份导出、不参与局域网同步。
- 必须：预设与“我的样式”只换外观、不动内容；我的样式与样式码复用 `SavedStyles` / `StyleCodeFormat`，禁止另写。
- 必须：“添加到桌面”先存为待领取（排除请求前已存在的同类实例），15 分钟内由桌面上第一个新增的未配置同类实例领走；请求固定统一经 `WidgetPinHelper` 校验系统返回值与国产 ROM 快捷方式权限并在静默无响应时给出权限引导。
- 必须：编辑桌面上已有实例时经 `AppWidgetManager.getAppWidgetOptions` 读取并展示当前桌面真实尺寸（不显示可切换尺寸按钮组以免误导用户，返回前台时重新同步尺寸），并提示在桌面上长按拖动边框调整大小；设计新小组件时在尺寸按钮旁显式标明仅用于预览。
- 必须：快速记录与单键快捷的「问 AI」动作统一按 `aiHubAvailableProvider` 口径门控（AI 总开关、服务配置与对话/回顾模块均须可用）。
- 必须：`WidgetConfigureActivity` 只做中转，先 `setResult(RESULT_OK)`，以免启动器移除刚放下的小组件。
- 例外：不在 `AppFeatures` 登记开关；所需功能关闭时组件库隐藏该种类、桌面上的显示“已在功能管理中关闭”。

## 隐私
- 必须：私密日记（含继承）与未到期时间胶囊的任何内容永远不进快照。
- 必须：应用锁开着时日记内容各节（`diaries`、`onThisDay`、`recent`、`photos`）与日记本节（`notebooks`）不写、显示锁定占位；纪念日、待办、打卡、专注、心情月历 / 年历、本周、时光进度与写作统计照常显示（今日速览 4×4 的那年今日格单独显示锁定占位）。
- 必须：只列可写 / 非私密的日记本，本子之后不合规时退回默认；点按打开前按当前私密与功能开关复核。
- 必须：启动器列表里的预览只画示例数据。

## 桌面上的操作
- 必须：不打开应用的点按（心情、勾选待办、打卡记一次）写库只经 `applyHomeWidgetAction`，原生先乐观更新（打卡按单次点按 `opId` 与时间戳逐笔对账，已进入快照 `ops` 的单笔立即移除）；后台动作经 `WidgetBackgroundActionReceiver` 在轻后台引擎挂载 `TodoNotificationsChannel`，打卡写库后立即对账提醒，并在读取 `SharedPreferences`（含 `focus_run`、设置与 AI 配置）前调用 `reload()` 避免跨引擎旧缓存。
- 必须：后台回调先转交主 isolate，主 isolate 收到即刻回执，不在时才自己写库，同一次点按带 `opId` 写入端幂等去重，禁止两个连接重复写入（同待办通知按钮）。
- 必须：勾选待办只完成显示的那一次，截止日已被推进时不写；接收器不导出。
- 必须：心情脸与应用的 `DayMoodFace` 同步，改一端须改另一端。
- 必须：在 `android/app/proguard-rules.pro` 保留全部 `ActionCallback` 子类的无参构造与 `GlanceAppWidget` 子类名，以免 R8 full mode 裁掉构造导致发布包里桌面交互静默失效，或改写类名导致覆盖升级后重画找不到实例；乐观重画按 `AppWidgetManager` 登记的接收器查实例，不依赖 Glance 缓存的 provider 类名。

## 点按与打开
- 必须：链接目标名两端一致，认不出的只打开应用；打开走 AGENTS.md §6 的统一入口，应用锁遮罩在上。

## 文案与配色
- 必须：文字一律来自快照（ARB）。例外：启动器列表的名称、描述与兜底文字为 Android 资源，四种语言同步。
- 必须：“跟随壁纸”的色槽改动须同步各 values 目录；颜色昼夜成对，位图画白色再着色。

## 版式
- 必须：桌面实例使用 `SizeMode.Exact` 读取启动器实际容器尺寸（`previewSizeMode` 用 `SizeMode.Responsive`）；水平自适应控件使用 `fillMaxWidth` / `defaultWeight`，禁止在外部 `modifier` 后叠加固定 `.width(...)` 覆盖弹性宽度。
- 必须：按尺寸阈值分档，禁止比较 `LocalSize` 等于某一档；Glance 容器最多 10 个子项，长列表另包 `Column`。
- 必须：单行小组件（`height < 110dp`）外圆角统一全胶囊（`height / 2`）；程序化形状、波浪进度条 / 环与年历像素点经 Kotlin `Canvas` 位图绘制，照片上标签用实色胶囊底、禁止暗色遮罩与渐变。
- 必须：可用尺寸三处一致：`widget_info_*.xml`、Kotlin 分档、`HomeWidgetCellSize.sizesOf`；默认 4 列宽的 `widget_info_*.xml` 须同时声明 `targetCellWidth="4"` 与不低于 `276dp` 的 `minWidth`，防止按 `minWidth` 折算的启动器落成 3 列。

## 预览与新增
- 禁止：应用内预览另写 Flutter 版外观，只经 PlatformView 复用同一份 Glance 代码。
- 必须：示例数据、默认外观或版式变了时重画启动器静态预览图。
- 必须：新增种类同时改 Dart 种类与快照、工作室选项、Kotlin 小组件、Manifest、`widget_info_*.xml` 与四份文案，并补渲染测试。
