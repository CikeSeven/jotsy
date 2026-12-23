# Apple 平台适配清单

范围：`apple` 分支的 iPhone 和 iPad。macOS 另核对更新页、应用图标、平台能力门控与构建。

**当前进度：第六阶段首版已接入，待真机验收。** 本批包含 iOS 主屏幕和锁屏快捷入口、前台手动局域网同步、已开始录音的后台延续。没有移植 Android 数据小组件、自动发现或后台同步。第四阶段的复杂表单、列表长按滑选和部分工具栏仍保留 Flutter 交互。

勾选表示已接入或完成该项检查，不代表真机通过。第一阶段两项 P0（Face ID、iPad 系统分享）和第二、三阶段的设备复测仍需补齐。

## 2026-12-21 · 1.8.0 (38) 合并后回归

- [x] **Flutter**：设置目录 510 项、应用锁与启动及平台服务相关 91 项通过（非全量）。[Apple 设置搜索测试](../test/ui/settings/apple_settings_search_test.dart)覆盖明暗主题、四语、迟到探测与开关关闭后的定位。格式与静态分析通过。
- [x] **iPhone 17 Pro 模拟器 · iOS 26.5 · Debug**：RunnerTests 26 项通过，含 [5 项遮罩测试](../ios/RunnerTests/AppSwitcherPrivacyTests.swift)，以及原生玻璃返回键的读屏按钮角色、禁用与恢复。遮罩测试使用真实场景和私有通知中心，不代表系统切换器实拍或 VoiceOver 真机通过。
- [x] **Apple 构建**：本地 iOS 模拟器与 macOS Debug 构建通过。修正 macOS 配置文件开头的 BOM；新增 Apple 相关变更的无签名 [CI 构建检查](../.github/workflows/ci.yml)，本地构建不能替代远端 CI 或签名真机验证。

## 已接入与待复测

- [x] **首页底栏**：支持的 iOS 26+ 窄窗口使用原生液态玻璃，支持自定义首页、Tab 顺序和显隐；宽窗口沿用侧边栏。
- [x] **首页新建按钮**：支持底栏上方和并排两种位置，保留待办长按、滚动收起和提示条避让。
- [x] **首页顶部**：顶栏背景默认使用 Flutter，保留色调、渐隐和分隔线设置；[首页操作组](../lib/ui/widgets/page_header.dart)跟随原生玻璃开关，日记的 AI（可选）/ 草稿箱 / 更多、待办的搜索 / 更多、日历的今天 / 更多各共用一颗 UIKit 胶囊，探索单按钮用圆钮。保留草稿数字和筛选角标；待办中等宽度下带长按切换视图的新建操作整组保留 Flutter。仅在编译时传入 `--dart-define=JOTSY_IOS_NATIVE_TOP_BAR_BLUR=true` 才使用 UIKit 渐隐模糊。
- [x] **首页操作组验收**：[日记](../test/ui/diaries/sections/diary_head_section_test.dart)、[日历与待办](../test/ui/widgets/ios_home_header_actions_test.dart)覆盖窄屏、角标位置、RTL、连续排序、多选切换和整组回退。iPhone 17 Pro 模拟器 / iOS 26.5 独立示例在明暗模式下实点草稿箱、AI、草稿角标、回到今天和更多 → 排序方式；正式入口复核日记页右侧双按钮胶囊。
- [x] **设置 → 外观 → iOS 原生液态玻璃**：本机开关控制首页底栏、新建按钮、共用浮岛、二级页标准顶栏按钮、悬浮工具栏，以及第四阶段的面板、标准对话框、菜单与选择器。关闭后恢复 Flutter 样式及自定义选项。
- [ ] **真机复测启动修复**：已保留迟到的原生回复，并在首次未得到明确结果时补查一次。模拟器明暗主题与相关组件测试已通过；在曾出现问题的 iPhone 上多次冷启动，确认开关与底栏均能恢复，再关闭开关重启，确认不会误开启。若仍报错，记录第一条异常、系统版本和启动方式，不预设报错与玻璃消失同源。

入口：[原生能力探测](../lib/core/services/ios_liquid_glass_platform.dart) · [开关与状态订阅](../lib/ui/settings/providers/ios_liquid_glass_provider.dart) · [首页组件](../lib/ui/home/widgets/home_bar/) · [原生通道](../ios/Runner/IosLiquidGlassChannel.swift)

## 第一阶段：功能兼容性

P0 优先处理可能阻断操作的问题；P1 修正界面与实际能力不一致的地方；P2 统一视觉细节。以下为代码检查结果，未将潜在风险当作已复现的故障。

### P0 · 身份验证与分享

- [x] **Face ID**：[Info.plist](../ios/Runner/Info.plist) 已声明 `NSFaceIDUsageDescription`，系统授权文案支持简体中文、英文、日文和俄文，默认回退英文。[设备认证服务](../lib/core/services/device_auth_service.dart) 的验证、锁定和降级策略不变。30 项相关测试通过。
  - [ ] **待真机验收**：在支持 Face ID 的真机上核对首次授权文案，允许后分别解锁应用和上锁日记本。取消验证、拒绝授权或未录入面容时，确认仍按原有策略处理，未经验证不能解锁。
- [x] **iPad 系统分享**：原有 9 处 `share_plus` 调用已统一到 [SystemShare](../lib/core/services/system_share.dart)。分享前记录来源窗口和控件坐标，异步导出后无需再访问已卸载的控件；旋转或分屏缩放后改用当前窗口中心作为 `sharePositionOrigin`。原窗口失效时取消分享，用户取消后可重试。204 项相关测试通过。
  - 覆盖：[日记文字及文件](../lib/ui/diaries/controllers/diary_share_controller.dart)、[长图](../lib/ui/diaries/controllers/diary_long_image_delivery.dart)、[日记导出](../lib/ui/diaries/controllers/diary_export_controller.dart)、[选中文字](../lib/ui/widgets/text_selection_menu/app_text_context_menu.dart)、[AI 文字](../lib/ui/ai/controllers/ai_save_as_diary_flow.dart)、[AI 对话导出](../lib/ui/ai/controllers/ai_chat_export_flow.dart)、[思维导图](../lib/ui/mind_maps/controllers/mind_map_io_flow.dart)、[日历](../lib/ui/calendar/controllers/calendar_year_actions.dart)。
  - [ ] **待 iPad 设备验收**：竖屏、横屏和分屏下分别分享文字和文件，确认面板锚定在当前窗口内，取消后能再次分享。异步导出期间收起来源菜单、旋转设备或调整分屏大小，确认分享面板仍在窗口内正常弹出；复测 iPhone 原有分享流程。

### P1 · 更新与本地网络

- [x] **软件更新**：iOS / macOS 的[更新页](../lib/ui/settings/pages/app_update_page.dart)只展示版本、更新内容、手动检查与失败重试。不匹配缓存 APK，不显示自动检查、下载线路、下载、安装或跳过版本。[页面测试](../test/ui/settings/app_update_page_test.dart)使用模拟服务覆盖有新版本、首次断网和复查失败后重试；模拟器另验证了真实服务返回新版本的展示，离线重试仍为模拟测试。
- [x] **MCP 本地网络用途说明**：[iOS 配置](../ios/Runner/Info.plist)已声明 `NSLocalNetworkUsageDescription`，支持简体中文、英文、日文和俄文，默认回退英文。[macOS 配置](../macos/Runner/Info.plist)保留日记同步说明并补充 MCP 用途。MCP 服务默认关闭，启动后默认只监听本机；[允许局域网访问](../lib/ui/mcp/pages/mcp_settings_page.dart)需单独开启，不会启用 iOS 日记同步。
  - [x] **iOS Release 包检查（未签名）**：核对了包内 `Info.plist` 的英文回退值和四份 `InfoPlist.strings`，均与[源文件](../ios/Runner/)一致。
  - [ ] **待真机验收**：用非调试包分别验证仅本机、开启局域网访问、拒绝系统权限和关闭服务。记录是否出现授权提示，并从另一台设备实测连接，不以弹窗判定是否可用。

### 设置搜索

- [x] **原生玻璃与手动检查更新**：[搜索目录](../lib/ui/settings/providers/settings_search_provider.dart)跟随本机原生能力探测，不因关闭玻璃偏好而隐藏开关。iOS / macOS 的软件更新条目只提供手动检查，不再匹配自动检查或下载线路。
- [ ] **设备复测**：浅色和深色分别搜索「iOS 原生液态玻璃」，点按应定位到外观页的总开关；关闭后仍能搜到并重新打开。不支持的平台只提供原有玻璃材质设置。iPhone 和 Mac 搜「检查更新」应进入手动检查页，搜「下载线路」不应出现该结果。

### P2 · 品牌图标

- [x] **应用内图标**：[关于页](../lib/ui/settings/pages/about_page.dart)和[软件更新页](../lib/ui/settings/sections/app_update_status_section.dart)共用 [SettingsAppIcon](../lib/ui/settings/widgets/settings_app_icon.dart)。iPhone、iPad 和 Mac 按应用主题显示 [AppIcon.icon](../assets/app_icon/AppIcon.icon/) 的明暗版本，其他平台沿用 `mingcute_icon.png`。[页面测试](../test/ui/settings/app_update_page_test.dart)覆盖五个平台的明暗主题和两处图标尺寸。
  - [x] **明暗主题检查**：已核对 iOS Release 包内两张图标与导出文件一致，并检查 Flutter 组件渲染。复测时分别在浅色、深色主题进入“设置 → 关于 → 检查最新版本”，确认两页使用同一外观，圆角及高光未被裁切。
  - 更新原生图标时，用 Icon Composer 从同一工程导出 iOS 的 `Default` 和 `Dark` 外观（288 × 288，保留透明圆角），分别替换 [default.png](../assets/app_icon/apple/default.png) 和 [dark.png](../assets/app_icon/apple/dark.png)。

## 第二至四阶段：原生界面

保留 Jotsy 的主题色、排版和交互逻辑，优先适配共用组件。现有 Flutter 玻璃与 UIKit 原生液态玻璃是两套不同的实现；不将所有半透明表面都替换为原生视图。

### 第二阶段 · 浮岛顶栏

- [x] **自定义浮岛外壳**：标题、AI 人设、导图视图切换等自定义内容沿用 `FloatingIsland` 的原生玻璃背景，前景与交互仍由 Flutter 负责。状态栏渐隐带和首页顶栏不变。
- [x] **原生返回键和右侧操作组（代码接入）**：在支持液态玻璃的 iOS 26+、总开关开启且非高对比度时，由 UIKit 绘制并响应返回圆钮和同一颗胶囊内的操作按钮。“更多”菜单和子菜单复用统一条目定义，由 UIKit 展开；普通按钮经 `onAction` 回传稳定 ID，菜单选择只经 `onMenuAction` 回传带版本的条目 ID。无法完整表达的自定义菜单整组回退 Flutter。
- [x] **已有日记左缘返回**：iOS 阅读式编辑未改动或已保存时可从屏幕左缘返回，不增加左右滑动换篇。防抖中、写库中或失败、手动未存、查找、文字或段落选区及面板打开时不放行；仍可点返回处理页内交互或保存确认。被拦下的横拖可能选中正文，保存后还需收起选区才能侧滑。新建和导图不切换到此策略。见[退出控制](../lib/ui/diaries/widgets/diary_reading_editor/diary_edit_pop_scope.dart)及[回归测试](../test/ui/diaries/pages/edit_diary_ios_back_test.dart)。
- [x] **Flutter 通道回归（模拟 UIKit 回调）**：已覆盖明暗主题、禁用与危险项、子菜单、同名菜单换篇、迟到事件及 Flutter 回退。新建日记页经菜单回调打开“查找与替换”，第一次返回只关查找，第二次退出编辑页。未据此判定原生触摸、菜单展示或读屏效果。
- [x] **上轮模拟器 · 实际编辑页**：从首页新建日记，在明、暗主题下均能从编辑页顶栏“更多”展开 UIKit 菜单。
- [x] **上轮模拟器 · 独立测试入口**：展开二级菜单并选择一项，动作只执行一次。这不代表各业务页的子菜单或真机交互已验收。
- [ ] **原生交互验收（设备明暗模式）**：按住返回键和操作键、滑出取消、松手，确认有系统反馈且单击只执行一次。检查读屏标签和焦点顺序；滚动收起再展开，确认按钮可点、圆角与岛间空白不挡内容。关闭总开关或开启高对比度，复测 Flutter 按钮及菜单；在旧系统与非 iOS 平台检查回退。
- [ ] **更多菜单验收（设备明暗模式）**：从右侧“更多”展开 UIKit 菜单和子菜单，确认锚点跟随按钮、没有叠弹 Flutter 菜单。核对图标、说明、分组、禁用、勾选与危险标记；取消不执行，选择只执行一次，保留常驻项。翻页或切换状态后不响应旧菜单；用测试数据检查危险动作仍有原有确认流程。
- [ ] **日记逐页验收（设备明暗模式）**：新建时切换源码，中文组词中打开并取消菜单，检查输入焦点和组词状态；通过“更多”打开查找，返回关闭查找，再用纸飞机进入发布页；预览带头图的长日记，滚动、翻页、点标题回顶，进入阅读式编辑后保存并侧滑返回。检查封存标题及加载、出错页的返回按钮，双栏嵌入时不多出返回岛。
- [ ] **AI 与导图逐页验收（设备明暗模式）**：AI 对话切换空白与有消息状态，检查标题菜单、输入焦点及滚动；导图查看、编辑时切换画布与大纲，狭窄时从“更多”切换，确认岛间空白不拦截拖动和缩放。

入口：[浮岛外壳](../lib/ui/widgets/floating_top_bar/floating_island.dart) · [操作组](../lib/ui/widgets/floating_top_bar/floating_action_island.dart) · [滚动显隐](../lib/ui/widgets/floating_top_bar/floating_top_bar.dart) · [原生按钮](../ios/Runner/IosLiquidGlassButtons.swift) · [菜单转换](../lib/ui/widgets/expressive_menu/ios_expressive_menu.dart) · [原生菜单](../ios/Runner/IosLiquidGlassMenu.swift) · [通道回归测试](../test/ui/widgets/ios_liquid_glass_buttons_test.dart)

### 第三阶段 · 编辑器和导图工具栏（截至 `8cd11bcc`）

- [x] **共用外壳（上轮接入）**：支持液态玻璃的 iOS 26+ 开启总开关且未开高对比度时，[悬浮工具栏外壳](../lib/ui/diaries/widgets/diary_floating_toolbar_surface.dart)使用 18 dp 圆角的原生玻璃。查找栏、AI 写作面板和[导图工具坞](../lib/ui/mind_maps/widgets/mind_map_dock.dart)等仍只用[原生背景](../ios/Runner/IosLiquidGlassChannel.swift)，前景交互由 Flutter 负责。录音和发布信息面板不在本批范围。
  - **iOS 预览查找栏例外**：仅当预览实际使用多篇翻页器且翻页动效为整页淡入时，查找栏从静止到滑动、回弹或翻页结束都保留 Flutter 材质，不随滑动进度切换。单篇预览（即使偏好设为淡入）、平移和层叠翻页仍按共用外壳的条件选择材质。
- [x] **日记与模板编辑器 · 原生常驻行（本轮接入）**：整张卡片只用一层玻璃，底行由 UIKit 绘制和响应常驻按钮，复用 `jotsy/ios_liquid_glass_buttons` 的工具栏模式。按工具 ID 经 `onAction` 调用原命令，`indent` / `outdent` 分别增加和减少缩进；“更多工具”在上方展开 Flutter 面板，不是顶栏的 UIKit 菜单。常驻图片和视频按钮使用 UIKit 来源菜单；只有导入动画在常驻行时才因加载效果回退 Flutter。
- [x] **本轮 Widget · [常驻按钮](../test/ui/diaries/widgets/ios_liquid_glass_toolbar_buttons_test.dart)**：模拟平台通道，验证明暗主题、排序和缩放、`RenderUiKitView` 命中边界、内联面板、加粗及缩进写入、禁用与过期事件。另覆盖[拍摄来源菜单](../test/ui/diaries/widgets/ios_liquid_glass_toolbar_media_test.dart)、开关切换时组字和焦点保留，以及进入查找后旧底行事件失效。这些测试不能验证 UIKit 实际触摸和系统输入法。
- [x] **本轮 Widget · [模板工具过滤](../test/ui/diary_templates/pages/diary_template_editor_toolbar_test.dart)**：已修复补全排序时隐藏工具重新出现的问题。原生常驻行和 Flutter “更多工具”面板均遵守模板限制和用户隐藏设置。本轮 Flutter 合并回归共 21 份测试文件，212 项全部通过。

#### 本轮模拟器实测 · 新建日记原生常驻行

- [x] **深色 · 原生视图**：8 个 UIKit 按钮共用一个 `UIVisualEffectView`，`UIGlassEffect.isInteractive=1`、`touch=1`，收起时尺寸为 378 × 44 pt，四角半径均为 18 pt。
- [x] **浅色、深色 · “更多工具”按压**：按住后滑出松手取消，长按后在按钮内松手展开，短点可展开、收起 Flutter 面板。深色下 `testCancel`、`testPress`、`testPanel` 3 项均通过，长按持续 4 秒；操作前后加粗键、“更多工具”键和键盘位置保持不变。
- [x] **深色 · 格式与输入**：使用原生加粗按钮后可连续输入，展开“更多工具”后可使用 Flutter 删除线工具，返回正文编辑时键盘可恢复。

#### 上轮仅外壳的回归与模拟器实测（不代表原生按钮已验收）

- [x] **Widget 回归（模拟平台通道）**：[工具栏测试](../test/ui/diaries/widgets/ios_liquid_glass_toolbar_test.dart)覆盖明暗参数、点击与语义、内联面板伸缩、开关及回退、设置样条。模拟原生探测迟到，检查展开的自定义颜色面板、输入焦点、选区与组字保留。此项不验证 UIKit 的实际渲染或系统输入法。
- [x] **Widget · [导图工具坞](../test/ui/mind_maps/mind_map_dock_glass_test.dart)（3 项）**：浅色、深色下切换工具时复用 18 dp 原生外壳，插入面板可操作；高对比度下回退 Flutter，仍可添加主题。
- [x] **Widget · [预览查找栏](../test/ui/diaries/pages/diary_preview_find_test.dart)（5 项）**：多篇整页淡入前、中、后分别保留 Flutter 经典或玻璃材质；单篇设置淡入、多篇平移和层叠仍保留原生背景。
- [x] **模拟器 · 新建日记（iPhone 17 Pro，iOS 26.5，Debug）**：在实际新建日记页，浅色和深色下展开、收起“更多工具”时，键盘均保持弹出，工具栏按钮位置一致。深色下开启加粗后接着输入 `77`，取消加粗后继续输入 `88`，两次输入均成功。深色下收起“更多工具”后，运行时确认背景为 `UIVisualEffectView` + `UIGlassEffect`，尺寸为 378 × 44 pt，四角半径均为 18 pt，背景不接收触摸（`touch=0` 仅指上轮被动外壳）；点按正文空白区后，键盘和工具栏均恢复。

#### 待验收

- [ ] **模拟器 · 模板编辑器（浅色、深色）**：核对原生常驻行、整卡单层玻璃和面板尺寸。调整排序、大小与隐藏项，检查常驻行和“更多工具”均无媒体、录音、插入时间、AI 和用户隐藏项。点按加粗及“更多工具”，确认面板可点按和滚动。
- [ ] **模拟器 · 编辑器补充场景**：检查撤销、重做、增减缩进的选中、禁用及单次执行。日记页切到查找、关闭查找再返回正文，确认旧按钮不响应，恢复编辑后仍可输入。
- [ ] **模拟器 · 明暗主题**：在新建日记页升降键盘，切换颜色、代码块面板，打开和关闭查找；在模板编辑和导图中展开工具栏。检查圆角和背景跟随尺寸、没有残影或双重模糊，按钮可点。关闭总开关或开启高对比度，检查回退；在材质设置中切换经典与玻璃，样条始终展示对应 Flutter 样式。
- [ ] **模拟器 · 预览查找栏**：开启原生液态玻璃，在多篇整页淡入模式下打开查找，缓慢滑动后取消，再完成一次翻页，确认查找栏始终使用 Flutter、没有材质跳变。保持淡入偏好从单篇入口打开，另测多篇平移和层叠，确认符合条件时仍显示 UIKit 背景。
- [ ] **真机 · 明暗主题**：用中文输入法在日记、模板、查找框中组字，切换面板或收放键盘，检查光标、选区、焦点与候选词，不误删、不重复插入。滚动长正文，切换导图节点、拖动和缩放画布，确认没有裁切、遮挡、误触；用 VoiceOver 检查背景不能获得焦点，按钮可正常操作。

### 第四阶段 · 二级页面与弹层

- [x] **二级页顶栏**：[AppTopBar](../lib/ui/widgets/app_top_bar.dart) 的自动返回、显式返回 / 取消、标准操作组（含草稿箱全选 / 删除、回收站和媒体页全选）及可转换的更多菜单复用原生浮岛通道。左右两组独立回退；自定义底色、已有整栏模糊、栏高不足或高对比度保留 Flutter。
- [x] **Widget 与模拟通道**：[顶栏布局及回收站](../test/ui/widgets/app_top_bar_ios_test.dart)覆盖大字号、限宽、返回 / 取消切换与旧事件；[操作组](../test/ui/widgets/app_top_bar_ios_actions_test.dart)覆盖禁用、菜单和自定义回退；[发布页](../test/ui/diaries/pages/ios_publish_top_bar_test.dart)注入写库失败，确认原生返回保留页面，重试成功后仅返回一次日记 ID。
- [x] **2026-12-15 · 第一层回归**：39 份相关 Flutter 测试、441 项通过（非全量）；含[备份忙碌时拦截原生返回](../test/ui/settings/local_backup_page_test.dart)、[换篇衔接及明暗主题左缘返回](../test/ui/diaries/pages/diary_edit_sequence_page_test.dart)。阅读式编辑的保存与手势边界使用内存库和 Widget 手势验证，未据此判定真机输入法通过。
- [x] **二级页顶栏边距回归**：11 份相关 Flutter 测试、87 项通过。覆盖 402 pt 模板页左右各 16 pt、320 pt 非对称安全区与长标题、宽窗口内容列、从右向左布局和 Flutter 回退。
- [x] **iPhone 17 Pro 模拟器 · iOS 26.5 · Debug · 明暗模式**：通过外观页关闭、恢复原生玻璃；进入日记模板、新建模板并逐层返回，实测模板页返回圆钮（48 × 48 pt）与操作胶囊（96 × 48 pt）左右各留 16 pt，与下方卡片边缘对齐；检查空回收站及“关于 → 检查最新版本”，能展示版本和更新说明，无下载或安装入口。“关于”页本身使用独立 `AboutHeader`，仍为 Flutter。
- [ ] **真机明暗模式**：复测外观开关、模板编辑、发布页、备份忙碌状态和回收站多选。检查首行无遮挡、按下滑出可取消、VoiceOver 顺序与标签正确。已有日记分别测试慢拖取消、保存后侧滑、手动未存、输入法组字和换篇中返回。
- [x] **底部面板与对话框**：支持的 iOS 26+、开启总开关且非高对比度时，[统一弹层入口](../lib/ui/widgets/app_modal/)将普通纯文字确认交给 [UIAlertController](../ios/Runner/IosModalPresenter.swift)，使用系统操作和危险样式，不再叠加 Flutter 遮罩。待办改期由 [UIKit 列表](../ios/Runner/IosChoicesController.swift)呈现。复杂业务面板仍保留 Flutter 内容，使用浅遮罩和贴底轻弹；输入对话框保留组字，标准操作不再跟随 MD3 改变形状。全屏、显式材质和自定义外壳不替换。
- [x] **更多与长按菜单**：[日记首页排序和布局](../lib/ui/diaries/sections/diary_view_options_menu.dart)改用 `UIButton` + `UIMenu`，不在主次菜单之间搬动玻璃，也不叠黑色遮罩。[多选栏](../lib/ui/diaries/sections/diary_head_section.dart)的取消、归档、删除及更多都由 UIKit 响应。其他列表及长按菜单保留 Flutter 定位和滑选，待办优先级不改。减少动态效果或高对比度时用不透明菜单。
- [x] **日期与时间**：[共用入口](../lib/ui/widgets/app_modal/app_date_time_picker.dart)优先用 [UIDatePicker](../ios/Runner/IosDateTimeController.swift) 和系统 sheet，保留滚轮、月历、时分手输和取消。日记、时间胶囊、日历、纪念日、待办、模板共用；传递公历年月日或墙钟时分，取消不提交。原生呈现失败时可用 Flutter 滚轮。探索页双日期区间和发布页内嵌的胶囊精度选择不变。
- [x] **Widget 与模拟通道**：[底部面板](../test/ui/widgets/app_modal/ios_liquid_glass_sheet_test.dart)覆盖拖动、关闭锁和键盘；[对话框](../test/ui/widgets/app_modal/ios_liquid_glass_dialog_test.dart)覆盖大字、取消、删除及高对比度切换时保留组字；[菜单](../test/ui/widgets/ios_expressive_menu_test.dart)覆盖边缘、子菜单、滑选与禁用；[选择器](../test/ui/widgets/app_modal/app_date_time_picker_test.dart)覆盖早年日期、24 小时制、跨日归属、手输与取消。
- [x] **系统弹层与顶栏合并回归**：正式入口 `lib/main.dart` 的 iOS 模拟器 Debug 构建通过。两批测试文件去重后重跑，59 份相关 Flutter 测试共 525 项通过（非全量）。[系统弹层通道测试](../test/ui/widgets/app_modal/ios_system_modal_test.dart)覆盖删除与取消、失效回调、日期时刻校验、改期及排序菜单；[多选栏](../test/ui/diaries/sections/diary_head_section_test.dart)覆盖取消全选后不执行删除。
- [x] **iPhone 17 Pro 模拟器 · iOS 26.5 · 独立测试入口**：使用示例数据加载实际组件与原生通道。浅色、深色均用 XCUITest 点系统删除框“取消”，再展开首页更多 → 排序方式，检查子菜单和选中项。另检查待办改期、进入日期再返回、发表日期切到月历、确认后进入时间并切换到手输；未操作用户日记。此项不代表真机手势或全部业务页验收。
- [ ] **弹层设备复测**：iPhone 明暗主题下复测中文输入、下拉取消、删除确认与 VoiceOver；iPad 横竖屏和分屏下检查边缘长按、子菜单进退、滚轮和输入框不被遮挡。旧系统、关闭总开关和高对比度下复测回退。

## 第五阶段：拍摄、媒体与地点

功能由 [AppPlatform](../lib/core/services/app_platform.dart) 控制，不依赖液态玻璃开关。关闭玻璃仍能拍摄和定位。新增的系统授权用途与应用文案覆盖四语，[隐私说明](privacy.html)已同步中英文。

- [x] **拍照和录像**：[系统相机](../ios/Runner/DiaryCameraCapture.swift)从编辑器的图片 / 视频来源菜单进入，拍照只申请相机，录像另申请麦克风。只交付应用私有缓存中的副本，不自动写入相册。无相机、取消、拒绝和退后台不插入媒体。
- [x] **HEIC / HEIF**：[ImageIO](../ios/Runner/ImageTranscode.swift) 根据系统解码能力转成 JPEG，方向归正，保留拍摄信息。带内嵌视频的实况照片继续走 [Motion Photo 重封装](../lib/core/services/heif_image_converter.dart)；不可解码或重封装失败保留原件。
- [x] **图片与视频压缩**：沿用存储管理和引用替换流程。[AVFoundation](../ios/Runner/VideoTools.swift) 支持探测、缩略图、H.264 / AAC、进度与取消。多视频轨、多音轨或不支持的音频布局不转码。校验后才发布新文件；取消、失败或无明显收益不替换原件。批量取消时已完成项照常提交。
- [x] **剩余空间**：[DeviceSpace](../ios/Runner/DeviceSpace.swift) 读取应用所在卷的总容量和可用容量，结果未知或矛盾时隐藏容量卡。应用占用以本地扫描为准，不上传设备容量。
- [x] **定位和天气**：点定位时才申请前台授权，由 [Core Location](../ios/Runner/LocationGeocoder.swift) 解析地址；大致位置不填道路与门牌。拒绝、断网和超时保留已有内容，均可手填。关闭「自动获取地点与天气」后，选用历史地点也不查天气。

### 天气配置和边界

- 在忽略的 `ios/Flutter/LocalWeather.xcconfig` 可选配置 `QWEATHER_API_HOST`（和风域名，不含协议）、`QWEATHER_API_KEY` 和 `QWEATHER_CREDENTIAL_ID`。凭据会进入应用包，不能当作服务器密钥。只有有效的 Host 和 Key 同时存在时，发布页才会对空白天气自动补查和风；编辑旧日记不自动补查。
- 普通构建没有配置时仍能定位和手填。个人非商业构建可显式加 `--dart-define=JOTSY_IOS_PERSONAL_WEATHER=true`。未配置和风时，用户主动点天气并逐次确认，才向 [Open-Meteo](https://open-meteo.com/) 发送经纬度（保留一位小数）。不发送地址或正文，不记录授权；定位、选历史地点和和风请求失败都不会静默改用此服务。

### 已验证

- [x] **Flutter**：自用开关开启时 33 份相关测试共 298 项通过（非全量），含明暗主题下的[原生工具栏菜单分派](../test/ui/diaries/widgets/ios_liquid_glass_toolbar_media_test.dart)、[定位开关](../test/ui/diaries/pages/ios_location_weather_test.dart)、[授权与手填竞争](../test/ui/diaries/controllers/ios_diary_meta_actions_test.dart)、取消和目标路径竞争。关闭自用天气开关再测平台门控与地点操作，14 项通过。`flutter analyze`、格式和四语 ARB 检查通过。
- [x] **iPhone 16e 模拟器 · iOS 26.5 · Debug**：通过真实 Runner 的 14 项 XCTest，覆盖[原生菜单与常驻按钮](../ios/RunnerTests/RunnerTests.swift)（明暗主题、禁用、旧事件）、[图片转码](../ios/RunnerTests/ImageTranscodeTests.swift)、[容量](../ios/RunnerTests/DeviceSpaceTests.swift)、[竖屏无声视频转码与缩略图、取消及目标冲突](../ios/RunnerTests/VideoTranscoderTests.swift)。不代表真机相机、麦克风或硬件编码已通过。
- [x] **交叉检查**：使用合成 MOV 样本在 macOS AVFoundation 检查旋转、音画偏移、单声道、双声道、无声、取消与暂存清理。使用柏林公开示例坐标实测个人天气服务的 HTTPS 请求与解析；未使用设备定位，未实测和风凭据。
- [x] **自用 Release**：正式入口 `lib/main.dart` 的 iOS arm64 构建 `1.7.0 (37)` 已通过签名、目标设备描述文件、四语权限资源和容量隐私清单检查。开启逐次确认的个人天气查询，不含和风密钥。
- [x] **iPhone 15 Pro · iOS 27.3 · Release**：经 USB 覆盖安装同版本的自签包并启动，复查进程来自新安装的应用包。未卸载或清空数据；此项仅确认安装和进程启动，以下业务与授权场景待实测。

### 真机 Dogfooding（浅色与深色各走一遍）

- [ ] **新建日记 → 图片 / 视频**：先取消菜单，检查键盘、焦点和常驻行；再拍照、竖屏录一段有声视频，重开日记检查方向、声音和缩略图。权限拒绝后仍可选相册；拒绝麦克风不影响拍照。
- [ ] **选相册 HEIC / 实况照片**：检查旋转、预览和重新打开；从「这天的照片」导入实况后长按播放。保留系统相册原件。
- [ ] **设置 → 存储管理**：核对设备容量。用测试副本分别压缩图片和视频，播放检查方向与声音；再取消一段较长视频，确认取消的原件仍可播放。
- [ ] **纸飞机 → 详细信息 → 地点 / 天气**：允许大致位置、拒绝定位和断网后分别检查回填与手填。自用包点天气先取消再允许，确认只在允许后查询，返回或改填时不覆盖手填结果。

## 平台能力核对

| 能力 | iPhone / iPad | macOS |
|---|---|---|
| 日记局域网同步 | 前台手动配对和同步，可展示一次性二维码。不开 UDP 广播、组播、自动发现或后台同步。 | 门控开启，已接线网络变化、休眠唤醒与 App Nap 保活；配对和实际传输待设备联验。 |
| MCP | 可启用，服务默认关闭，启用后默认仅监听本机。局域网访问独立开启，设备权限验收见第一阶段。 | 有网络客户端及服务端沙盒权限，沿用同一开关与监听策略。 |
| 日记录音 | 前台主动开始后可在锁屏或退后台时继续，系统中断后由用户手动恢复。 | Runner 缺少麦克风用途说明和音频输入授权，隐藏录音入口。恢复门控前需补齐原生配置，在签名包上验证麦克风授权、拒绝、最小化期间采音和保存。 |
| 待办系统日历 | 经 EventKit 写入。在用户开启联动或点权限行时申请访问。 | 同走 EventKit；Debug、Profile 和 Release 已声明日历沙盒授权。 |
| 应用锁与生物识别 | 可用应用密码或系统验证。仅生物识别的快捷解锁还需设备已录入面容或指纹。「锁屏时上锁」和防截屏入口隐藏。 | 同样支持应用密码或系统验证；桌面提供闲置时上锁。 |
| 媒体与分享 | 系统分享面板、保存到相册与正文内嵌视频可用。 | 系统分享和正文内嵌视频可用，保存走「另存为」。存储管理仍可查看应用占用与清理，拍摄、转码、媒体压缩和自动地点入口隐藏。 |

- [ ] **系统日历与桌面替代验收**　在 iPhone 和 Mac 上分别允许和拒绝日历完整访问，核对接受后创建的提醒，以及完成待办后清理对应日程。Mac 上复测「另存为」、系统分享和已有视频内嵌播放，分别检查浅色和深色主题。

### iOS 应用切换器预览

- [x] **后台快照遮罩**：[原生遮罩](../ios/Runner/AppSwitcherPrivacy.swift)在场景退后台时同步覆盖该场景可见的普通窗口，只显示系统底色和应用名；场景激活或断开时移除。应用锁关闭时也保护预览，避免已解锁的上锁日记本出现在快照中。仅暂时失活不加遮罩；不改变验证策略，也不阻止前台截屏或录屏。
- [ ] **设备复测**：iPhone 和 iPad 分屏下，浅色、深色各用测试日记检查应用锁关闭、「离开后从不」与「立即」。打开上锁日记本，编辑文字或弹出菜单后退到主屏幕，再打开切换器，预期卡片不显示正文或弹层。切回后按原策略验证，不残留遮罩；再试 Face ID、分享取消和连续切换，确认没有误锁或丢失输入。

## 第六阶段：iOS 快捷入口、前台同步与后台录音

### 2026-12-21 · 1.8.0 (38) 首版回归

- [x] **模拟器**：Debug 构建通过，Runner 嵌入同版本、四语的 WidgetKit 扩展。iPhone 17 Pro（浅色、待办开启）和 iPad Air 11 英寸 M4（深色、待办关闭）均为 iOS 26.5。用 XCUITest 向已完成引导的正式应用发送扩展链接，核对冷、热启动截图：写日记均进入编辑器；待办开启时进入待办，关闭时留在原页面。未实点系统主屏幕或锁屏上的组件。
- [x] **Flutter**：相关回归 890 项通过、1 项可选基准跳过，首页切换另 28 项通过。四语 ARB、格式、静态分析通过。局域网使用回环连接，录音使用模拟通道，均不代替设备联验。
- [ ] **iPhone 模拟器原生回归**：两次运行 RunnerTests 均为 29 项中 28 项通过，包括 3 项同步目录排除备份测试。[视频转码取消测试](../ios/RunnerTests/VideoTranscoderTests.swift)在进度为 1 时收到完成结果，输出文件仍存在。该用例未通过，不能视为全绿。

### 首版范围与设备检查

| 项目 | 首版范围 | 真机验收步骤与预期 |
|---|---|---|
| 主屏幕小组件 | iOS 15+ [WidgetKit 扩展](../ios/JotsyWidgets/JotsyWidgets.swift)。小号显示日期和写日记入口，中号提供写日记和待办入口。不共享日记、待办或媒体快照，不提供 Android 工作室。 | 明暗主题分别添加两种尺寸，确认日期跨日更新；冷启动和运行中点按应到达对应页面。关闭待办功能后点击不得进入待办。 |
| 锁屏小组件 | iOS 16+ 圆形写日记入口，只显示图标。 | 在支持的锁屏上添加，检查锁定时无内容外泄；开启应用锁后点按，确认未验证不能访问日记，解锁后只打开一次编辑器。 |
| 日记局域网同步 | [前台连接](../lib/core/services/lan_sync/lan_sync_service_lifecycle.dart)：手输地址核对码配对，或展示二维码供 Android 扫描。按已知地址手动同步；配对状态单独排除系统备份。 | 先拒绝本地网络权限再允许，确认能重试。两台设备用测试日记核对配对、媒体传输、断线重连和编辑冲突；配对中退后台应取消，旧二维码作废，回到前台可重试。 |
| 后台录音 | [录音控制器](../lib/ui/diaries/controllers/diary_recording_controller.dart)只延续用户已在前台开始的录音。开始过程中离开会取消，不在后台自行开录或恢复。 | 拒绝后不应录音。允许后录一段，锁屏、切应用再切回，试听确认无静音缺段；来电中断后手动续录，保存并复听。取消或结束后确认麦克风已释放。 |

## 每批界面改动的回归检查

- [ ] **开关与降级**：在「设置 → 外观」反复切换原生液态玻璃，确认已适配组件同步切换，自定义样式与「我的样式」未丢失。不支持原生玻璃时仍可使用 Flutter 界面。
- [ ] **明暗与可访问性**：以纯色和图片背景分别切换浅色、深色、高对比度、减少动态效果和大字号，检查文字、图标、焦点与按钮命中范围。
- [ ] **布局与导航**：在 iPhone 和 iPad 分屏下跨过 600dp 断点，修改首页、Tab 顺序和新建位置；确认选中页不跳变，底栏与侧栏互斥，提示条不遮挡操作。
- [ ] **记录证据**：写明设备、系统版本、构建模式、复现步骤和结果；组件测试与真机结论分开记录。涉及录音或播放时按仓库要求记录真机结果。

相关约束：[外观样式](rules/appearance_styles.md) · [背景与材质](rules/app_surface.md) · [编辑器](rules/editor.md) · [分享导出](rules/export_share.md) · [应用锁](rules/app_lock.md) · [MCP](rules/mcp.md) · [媒体](rules/media.md) · [桌面小组件](rules/home_widgets.md) · [局域网同步](rules/lan_sync.md)
