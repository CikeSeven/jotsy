# 日记列表、打开与预览

> 专题约束，与 AGENTS.md 同等效力；改动本主题前先读本文件，新规则写在这里。界面规格见 DESIGN.md §5.2 / §5.8 / §5.17 / §5.24 / §5.33。

## 打开日记
- 必须：“打开日记时直接编辑”（默认关）开启时跳过预览页；导图日记一律直接进编辑页（见 `mind_maps.md`）。
- 禁止：未解封的时间胶囊与查不到的日记绕过预览页（封存页）；宽窗口右栏选中不算打开。
- 必须：从搜索结果打开时带上搜索词，打开查找栏并跳到第一处、不弹键盘（见 `editor.md`）。
- 必须：可点开的日记卡片包 `ContainerTransformSource`，经 `openDiaryPage(origin:)` 从卡片展开；卡片画面从页面层截取，容器接管后经 `ContainerTransformSourceVisibility` 暂停原卡片绘制（保留布局），拍下层快照前必须先隐藏原卡片（展开 / 收回露出原位置时不再留着原卡片），停稳、归位或提前移除路由时当帧恢复。
- 禁止：转场容器透出列表、给原卡片套 `Opacity`，或换回 SDK `SnapshotWidget`（玻璃卡片会变透明）。
- 必须：等待路由入场结束只经 `RouteEntranceWaiter`，禁止直接读路由 `animation`。

## 预览页
- 必须：左右翻页只经 `DiaryPreviewPage(sequence:)`，顺序取进入时的列表并冻结，单篇入口不传。
- 例外：直接编辑时 `openDiaryPage` 把同一份顺序交给 `DiaryEditSequencePage`，编辑页只在正文末尾经“上一篇 / 下一篇”卡片换篇（#539）；续接列表只经 `loadFullDiaryPreviewSequence`。
- 禁止：另写翻页手势识别器，或在预览页内放横向滚动容器（会抢走翻页）。
- 必须：删除结果带被删日记 id，入口按它撤销；勾选待办只经 `updateDiaryContent`（`updateDiary` 会移出归档）。
- 必须：双击正文进编辑只在手机上、阅读行为开启（默认开）时生效，禁止改成双击识别器（单击会等超时）。
- 必须：预览页标题在允许选字且非截取长图时经 `AppSelectionArea` 开放选择复制，页头与页尾不触发正文选区（#510、#570）；仅桌面端经 `DiaryDesktopTitleSelectionArea` 将选区扩至整行 `DiaryPreviewColumn` 留白区并按原横坐标映射上下留白落点到相邻文字行（手机端保持紧贴文字盒的选区范围以保留 `PageView` 从留白处横滑翻页）；`DiaryPagerPageFrame` 对非当前缓存页套 `ExcludeFocus` 且桌面换篇时由 `DiaryPagerView` 收回焦点到 `DesktopPageKeys`；`DiaryPreviewSurface` 切换页面主题时同步更新 `DefaultSelectionStyle`。
- 必须：预览页与编辑页的“更多”条目只经 `diaryMoreMenuItems` 分组，禁止改回底部面板或另拼一份。
- 必须：标题目录（#406）只在正文存在 ≥ 2 个非空标题时显示（细条另要求正文 > 1.5 屏，宽窗口常驻栏只看标题数）；细条只认点按与纵向拖动，横向滑动让给翻页与系统手势返回；阅读式编辑页键盘升起时隐藏，点击目录只滚动、禁止移动光标或弹出键盘；虚拟列表跳转禁止走双列表 `ItemScrollController.scrollTo`。
- 必须：正文查找有命中时（#504），若标题目录正在显示则在细条刻度、浮动卡片与宽窗口常驻侧栏标出含关键词的章节（区分当前匹配、显示命中数，首标题前的命中单独给出文首入口），点按含命中的章节直达该章首处匹配并同步查找栏当前项；若无标题或目录未显示（含关闭目录开关、编辑页键盘升起、新建编辑页），则在屏幕最右侧临时展示按全文加权位置分布的关键词刻度条（`DiaryFindOverviewRail`，只认点按与纵向拖动，横向让给翻页与系统返回），点按或拖动直达最近匹配且不移动光标、不弹键盘。
- 必须：标题目录开关（`DiaryPreviewBehavior.headingToc`，默认开）随 `diaryPreviewStyleRaw` 备份且不随预设 / 样式码改变；宽窗口“常驻 / 收起为细条”（`app.settings.diary_toc_sidebar_pinned`，默认开）为本机偏好，不随备份、不同步。
- 必须：记住滚动位置开关（`DiaryPreviewBehavior.rememberScrollPosition`，默认开，#426）随 `diaryPreviewStyleRaw` 备份且不随预设 / 样式码改变；各篇的滚动锚点以本机 LRU 键 `app.settings.diary_scroll_positions` 保存（不随备份、不同步，关开关或覆盖恢复时清空），在预览页与阅读式编辑页之间按顶层块 + 块内偏移双向同步；从搜索结果打开（`initialFind != null`）时跳过恢复，用户开始拖动或聚焦编辑时立即中止恢复。

## 阅读式编辑页与保存
- 必须：编辑已有日记一律是阅读式版式，只经预览页样式与共用部件绘制；新建日记保持表单式。
- 必须：点标签 / 日记本胶囊、分享、导出、AI 回应与删除前先补存，失败留在本页。
- 必须：被盖住时立即补存；回到最上层时读库比对，已删除则退出、别处改过则换成库里内容。
- 禁止：回到前台时把内存副本直接写回；删除只经 `softDeleteDiary(touchUpdatedAt: false)`。
- 必须：写库方式只看 `DiaryEditPrefs`（单个 JSON 键，随备份导出、失败回滚），默认自动保存。
- 必须：手动保存只经“保存”、Ctrl / ⌘ + S 与 `showUnsavedChangesDialog` 的“保存并退出”写库，其余时机一律不写。
- 必须：iOS 阅读式编辑仅在当前内容已确认保存、没有在途写入且无优先处理的页内交互时允许左缘返回。换篇、写库失败或拖动中又有输入时不得绕过补存或手动保存确认；退出时仍须记录阅读位置。
- 必须：编辑页换篇（#539）同返回一样经 `openNeighbor` 先收尾，能离开才换；换篇在同一个路由里换掉 `EditDiaryPage`，返回只退一次、删除结果交回换到的那一篇 id。
- 禁止：编辑页加左右滑动翻页、换篇另推路由或 `pushReplacement`（丢失删除撤销）；相邻篇跳过已删除日记、未解封胶囊与导图日记。
- 必须：编辑页“回到顶部”只经 `DiaryEditorScrollHandle.revealTop`（先 `jumpTo` 再弹回），进度与已滚屏数只经 `readDiaryEditorScrollMetrics`，与标题目录共用。

## 搜索
- 必须：搜索会话只在 `DiarySearchController`，页内条件不回写首页筛选。
- 必须：关键词只经 `splitSearchTerms`（最多 8 个、LIKE 转义），查询、留言命中与高亮共用，禁止另写。
- 必须：筛选只经 `DiarySearchFilters`（每项一条智能日记本规则），它与“含归档”都传到结果数与翻页。
- 必须：未解封胶囊只按标题匹配、不标命中；隐藏日记本可搜到、上锁的排除（见 `notebooks.md`）。
- 必须：“存为智能日记本”只经 `runSaveSearchAsSmartNotebook`，范围与“含归档”不进规则。
- 必须：最近搜索（只记关键词）与排序只存本机键 `app.search.preferences`，不随备份、不同步。
- 必须：`openDiaryTagSearch` 从日记本统计页进入时带这本的范围，其余为全局搜索。
- 必须：胶囊形搜索框（搜索页、标签子页）统一经 `SearchPillField`。

## 首页列表与标签
- 必须：布局存 `app.settings.diary_layout_mode`（随备份导出），取值为 `list` / `waterfall` / `timeline`，未选过或认不出时为瀑布流；时间线仅作用于首页日记 Tab（含首页内切换的日记本），归档、搜索结果与日历卡片列表维持列表布局。
- 必须：时间线布局不作为 `AppFeatures` 功能开关；按时间（发表或编辑时间）或普通日记本“书序”排列，选“按标题”时自动按发表时间降序排列并保留原偏好值；置顶日记只列在独立 `SliverToBoxAdapter` 置顶横条（不进 `SliverList`、启动与切换同步预热防闪现）、主时间轴传 `ignorePinned: true` 不跨日期或章节插队；排序为“最早的在前”时以 `CustomScrollView(reverse: true)` 默认落底今天，置顶 / 此刻 / 那年今日 / 轨道 / 箭头与回程全部反向，底层按最新端分页并向上加载历史。
- 必须：时间线吸顶日期锚经 `CompositedTransformTarget` / `CompositedTransformFollower` 绑定日记本标签栏下缘零帧同步移动、不与标签行重叠；“回到今天”仅在远离今天且朝今天方向滚动一定距离后显示、反向滚离或靠近今天自动收起；快速滚动条在时间线模式下经 `FastScrollItemMap` 做日记下标 ↔ sliver 行下标映射并支持 `reverse`；“跳到…”、最近有日记日落点规则、回程票与日历“在时间线中查看”均经 `DiaryTimelineController` 编排。
- 必须：只有列表布局与开启左滑归档行为的时间线布局可左滑归档，瀑布流不挂侧滑（易与切 Tab 混淆误归档，#311）。
- 必须：标签筛选单击只选这一个、再点取消，长按（桌面 Ctrl / ⌘ 点击）进多选；禁止让单击恢复成增减（#196）。
- 必须：列表整体切换只经 `DiaryListSwitchMotion`，禁止给列表套整块淡入淡出。
- 必须：列表就在眼前换数据（增删、换位、改高）的动效只经 `DiariesListSection(animateChanges:)`（首页与归档页开启），宿主刻意直接拿掉的日记经 `hiddenDiaryIds` 传入；禁止让瀑布流卡片逐帧改高（会换列乱跳）。
- 必须：日记列表与瀑布流均经 `findChildIndexCallback` 按日记 id 复用存活卡片并经稳定键保持视口锚点；禁止通过给瀑布流 sliver 换 key 整棵重建来清旧布局（会导致整表闪烁并在下滑后弹回上半部分）。
- 必须：切换标签后只经 `jumpDiaryListToStart` 回到列表开头，禁止跳到最顶（刊头会弹出）。
- 必须：标签子页排序只存 `app.settings.tag_picker_sort`（随备份导出），检索词只在内存里。
- 必须：拼音归组、排序与检索只经 `NameIndexKey`；拼音表由脚本生成、禁止手改，禁止引入整本字典的库。
- 必须：批量改标签只经 `applyDiaryTagBatch`（单事务、不动更新时间），撤销只经 `restoreDiaryTagBatch`。

## 快速滚动条
- 必须：只经 `DiariesFastScroller`，按“第几篇”换算，总篇数只经同口径、不带正文的 `watchDiaryTimeline`。
- 禁止：跳往未加载部分时逐页追加，或远距离直接 `jumpTo`（须逐帧限步）。
- 必须：替换 `pagedDiariesProvider` 且会滚动长列表的测试，同时替换 `diaryTimelineProvider`。

## 功能提示
- 必须：一次性提示进度只存本机键 `app.settings.feature_tips`（不随备份、不同步），新提示登记为 `FeatureTip`。
- 禁止：把缓存的整份进度写回；只经 `SettingsService.updateFeatureTips` 改自己那条。
- 必须：标签“下拉展开”提示只在入场编排后、不在多选且一行放不下时出现，每次冷启动最多一次。
- 必须：下拉提示累计 3 次或展开过一次后不再出现；多选提示每次启动最多一次，长按过即不再出现。
