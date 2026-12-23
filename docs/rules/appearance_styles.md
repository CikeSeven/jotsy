# 外观样式：日记卡片、心情色、预览页、导航栏

> 专题约束，与 AGENTS.md 同等效力；改动本主题前先读本文件，新规则写在这里。界面规格见 DESIGN.md §5.1 / §2.3 / §5.8 / §5.19 / §5.38。

## 样式设置
- 必须：卡片、预览页、导航栏样式各只存一个 JSON 键（当前样式 + 最多 12 份“我的样式”），随备份导出、失败回滚。
- 必须：键为 `diaryCardStyleRaw`、`diaryPreviewStyleRaw`（含阅读行为）、`app.settings.home_bar_style`（含行为，备份里没有时不恢复）；禁止另加零散键。
- 必须：（阅读）行为不随预设与样式码改变；样式编辑页共用 `StyleEditorScaffold` 与 `StyleDraftController`，禁止复制一份。
- 必须：条件出现的设置行统一经 `SettingsReveal` 展开收起。

## 日记卡片与预览页
- 必须：卡片只经 `DiaryCard` + `DiaryCardResolvedStyle` 渲染，禁止各页另拼；默认值逐项等于 DESIGN.md §5.1。
- 必须：时间线布局的外观样式独立存 `DiaryCardStyleSettings.timelineStyle`（`DiaryTimelineStyle`，41 项含独立玻璃开关，稀疏 JSON）、时间线我的样式存 `savedTimeline`、行为设置存 `timelineBehavior`（`DiaryTimelineBehavior`，17 项，不随预设与样式码覆盖），均随单键 `diaryCardStyleRaw` 备份导出且向后兼容旧 `current.timeline`；时间线预设（`DiaryTimelinePresets`）、我的样式、样式码（`jotsy-timeline:v1:`）、重置与全部外观项均与列表 / 瀑布流完全隔离、互不影响；气泡卡片尖角经 `DiaryCardSurfaceSpec.borderRadius` 交给 `DiarySelectionSurface` 绘制。
- 必须：卡片样式页预览工具栏支持 `列表 / 瀑布流 / 时间线` 三态切换；选到时间线时底部切为 7 个专属标签（预设、外观、轨道与日期、内容、留言、插入 [行为]、交互 [行为]），复用 `StyleEditorScaffold` 与 `StyleLibraryTab`，并由独立的 `DiaryTimelineStyleEditorController` 编排读写。
- 必须：未解封的时间胶囊只套用表面样式，正文仍封存，心情色与标签色回退主题色。
- 必须：卡片“显示所属日记本”只取列表查询带出的日记本，禁止卡片自查；日记本功能关闭时视为关、值保留。
- 必须：预览页只经 `DiaryPreviewContent` + `DiaryPreviewResolvedStyle` 渲染，默认值等于 DESIGN.md §5.8。
- 禁止：预览页样式重复设置正文字体排版（只在 `DiaryTypography`），或再加顶栏按钮开关。
- 必须：“顶栏标题”的 `label` 值表示页头滚过后浮出这篇的标题，沿用旧值名、不做存档迁移。

## 心情色
- 必须：心情颜色只经 `DiaryMoodPalette`，禁止自行按心情符号换算；十档相邻色相至少约 20°（测试兜底）。
- 必须：用户改的心情符号与颜色只存 `app.settings.mood_options` / `app.settings.mood_colors`，随备份、局域网同步时始终同步，只在心情符号页编辑。
- 禁止：日历年视图与探索心情图表改用心情色板（只经 `MoodBandPalette`）。

## iOS 原生液态玻璃
- 必须：仅在 `AppPlatform.supportsIosLiquidGlass` 成立时，在「设置 → 外观」顶部提供默认开启的总开关。所有液态玻璃组件共用 `iosLiquidGlassEnabledProvider`，关闭后即时恢复相应的 Flutter 组件与自定义入口。
- 必须：开关是本机外观偏好，单独存于 `app.settings.ios_liquid_glass`，禁止随备份、局域网同步、预设或样式码迁移。切换时须保留当前样式、行为和「我的样式」。
- 必须：iOS 首页顶栏的同侧标准操作合并成一组（DESIGN.md §5.4），角标不得拦截按钮或重复读屏；不能保留原交互时整组回退，禁止只给其中一个按钮加玻璃。
- 必须：iOS 原生顶栏的投影和按压效果须纳入弹层遮罩的合成范围，不得扩大按钮命中区；被弹层遮挡或收起时停止原生交互。浮岛滑动不得覆盖系统状态栏，标题在临界位置小幅回摆时不得反复显隐。
- 必须：共用 `AppTopBar` 仅在支持原生玻璃、总开关开启且非高对比度时转换标准按钮；保留原回调、禁用状态与读屏标签。原生按钮的外侧留白按 DESIGN.md §5.4 统一处理，禁止在各页重复加距。指定底色、整栏已模糊或栏高不足 48dp 时沿用 Flutter；无法完整表达的操作按左、右两组分别回退，禁止叠放两套可点击控件。
- 必须：原生模式下，导航栏样式页可直接关闭总开关。仅展示顶栏色调、不透明度与分隔线、底栏文字模式与新建按钮位置、应用首页、导航栏顺序、下滑收起与设置入口。隐藏 Flutter 底栏预览、整套预设与重置、由系统控制的尺寸和指示器选项。

## 导航栏
- 禁止：再引入贴底实色底栏、材质开关、SDK `NavigationBar` 或实色顶栏选项。
- 必须：颜色与几何只经 `HomeBarResolvedStyle` 解析，栏高、格高、指示器圆角只由形状参数推导。
- 例外：iOS 26+ 且 SDK 支持、原生液态玻璃开启时，窄窗口首页底栏经 `AppPlatform.supportsIosLiquidGlassTabBar` 在 `Scaffold.bottomNavigationBar` 内挂原生液态玻璃视图。材质、尺寸与选中透镜由 UIKit 决定，明暗、主色、文字模式、可见 Tab 与并排新建入口跟随应用。宽窗口仍用侧边栏。
- 必须：同一 iOS 能力门控下，窄窗口首页的「底栏上方」新建按钮（含单 Tab 时的全局入口）也用原生液态玻璃。保留本地化文字、主色、待办长按和提示条避让；按钮须随首页图层进出、空白圆角穿透，启动和滚动显隐禁止套透明度层。
- 必须：iOS 原生底栏采用并排新建时，按钮隐藏要释放横向空间，让底栏在选中透镜滑动的同时展宽并居中。按钮再次出现时同步收窄，两块玻璃在过渡中保持分离。连续切换从当前画面接续，禁止因状态回传重播过渡。系统开启减少动态效果时直接切换布局。
- 必须：原生底栏空白区允许操作下方内容；启动和滚动显隐沿用位移，禁止把 `UiKitView` 放进透明度层。全局新建按钮与提示条按原生槽位占高避让。
- 禁止：开放栏高、指示器圆角、描边、模糊等单项；范围只在 `HomeBarStyleLimits`（`home_bar_style_test.dart` 兜底）。
- 必须：JSON 相对默认值稀疏编码，旧字段忽略不迁移；改默认值须有意为之并在 `HomeBarStyle` 注释写明。
- 必须：内置预设保持偶数；改玻璃配方后截图核对每个预设明暗下都像玻璃，改形状后核对 360 宽放下五项不收窄（`home_bar_resolved_style_test.dart` 兜底）。
- 必须：多片拼成的顶栏只用一块玻璃（最下面一片画并往上铺），禁止各片各画一块（接缝出线）。
- 必须：顶栏下缘渐变 / 分隔线 / 实边只由 `topBarFades` 决定；渐变时栏内自带底色的控件改用 `topBarControlFill`。
- 必须：iOS 首页各 Tab 的渐隐模糊默认由 Flutter 绘制，仅允许通过编译参数切换为单层 UIKit 材质，独立于底栏液态玻璃的系统能力与用户开关。渐隐范围跟随顶栏可见高度，保留应用明暗和用户色调，禁止拦截手势或遮挡前景。导航栏样式预览始终由 Flutter 绘制。
- 禁止：用 `ShaderMask` / `Opacity` 或叠多层模糊做顶栏渐变（只经 `GlassSurface.fadeToBottom`），或借它做颜色过渡。
- 必须：新增首页 Tab 经 `HomeChromeScope` 取样式、`HomeTopBarSurface` 画顶栏，末尾补底部安全区。
- 必须：设置入口的位置只存 `HomeBarBehavior.settingsPlacement`（默认导航栏）：在导航栏时日记页“更多”菜单不列设置，在菜单时导航栏没有设置 Tab，两处禁止同时出现；导航栏顺序只存 `HomeBarBehavior.tabOrder`（完整 5 项规整排列，隐藏项保留槽位），应用首页只存 `HomeBarBehavior.initialTab`（仅限内容 Tab，排除设置，关闭时运行时回退日记并保留原值）；三者均随 `app.settings.home_bar_style` 持久化且不随预设、样式码与外观重置覆盖；可见 Tab 集合与顺序只经 `visibleHomeTabs` 推出，生效首页只经 `resolveInitialHomeTab` 解析。

## 浮岛顶栏
- 必须：预览、阅读式编辑、新建、导图、封存、出错页与 AI 对话页的顶栏只经 `FloatingTopBarHost`（`lib/ui/widgets/floating_top_bar/`）画浮岛；禁止给这些页的 Scaffold 设 `appBar` 或另拼浮岛。
- 必须：仅在支持液态玻璃的 iOS 26+、总开关开启且非高对比度时使用原生浮岛。返回圆钮和右侧单颗操作胶囊的按钮、图标、触摸反馈与读屏交给 UIKit；禁止在原生按钮上再叠 Flutter 按钮或重复语义节点。标题、导图视图切换等自定义岛只替换外壳，保留 Flutter 前景与交互。禁止叠加原版底色、边框、阴影或模糊；不改变状态栏渐隐带和首页顶栏。
- 例外：仅原生操作胶囊的“更多”按钮、展开菜单与子菜单由 UIKit 呈现。页面须经 `FloatingIslandButton.menu` 复用统一的 `ExpressiveMenuItem`、`ExpressiveSubmenuItem` 与分隔线，禁止另写一套菜单或同时弹出 Flutter 菜单。遇到无法无损表达的自定义条目时须整组回退，不得丢弃条目。回退时按钮和菜单须完整恢复 Flutter 原版，菜单仍经 `ExpressiveMenuButton` / `ExpressiveMenuAnchor`。
- 必须：原生动作与菜单保留本地化标签、图标、顺序、禁用、勾选、危险标记、说明和选后关闭策略；一次选择只执行一次当前有效的动作。按钮按稳定标识、菜单项按带版本的标识分派；禁止仅凭下标或文案分派，禁止响应隐藏、禁用、已移除或过期的动作及已卸载视图的回调。
- 必须：浮岛随滚动显隐只经 `ScrollChromeHider`（与首页底栏共用），禁止另写判定。
- 必须：状态栏渐隐带只经 `FloatingTopBarStatusStrip`（`GlassSurface.fadeToBottom`，`fadeFraction: 1`）画、浮岛叠在它之上；禁止恢复上半截不透明实体或只垫状态栏的硬边（高对比度除外）。
- 必须：渐隐带从最顶端（含状态栏）即保持半透明（经典 0.75、玻璃随 `glass.fill`）、底边收在状态栏下 36dp、不做背景模糊；压在上面的玻璃浮岛照常模糊，同一区域只有这一层模糊。
- 必须：翻页时浮岛只经 `DiaryPreviewChromeBoard` 画在所有页之上；禁止放回各页里（会随页面滑走）。
- 必须：动作胶囊统一经 `FloatingActionIsland.buttons` 描述动作，动态按钮须有稳定标识并声明显隐，Flutter 路径使用 `FloatingIslandSlot`；禁止整套按钮交叉淡化替换（同一按钮会同时出现两份）。
- 禁止：浮岛顶栏的页面恢复整条顶栏底色或“日记”二字标题。

## 切换 Tab
- 必须：页面位移只由真弹簧 `springPage` 推动，跨页临时顺序只经 `HomeTabPageOrder`，景深只经 `HomeTabDepth`。
- 禁止：回到固定时长 `animateToPage`、“先跳隔壁再滑一页”或切页途中丢弃点按。
- 禁止：给页面套 `Opacity` / `FadeTransition` 或离屏层做退远；景深静止时不得产生图层（`home_tab_depth_test.dart` 兜底）。
- 禁止：对没完整显示过的 Tab 拍景深快照（会冻结成空页）；减少动画与宽窗口不拍快照。
