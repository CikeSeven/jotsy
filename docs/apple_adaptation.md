# Apple 平台适配清单

范围：`apple` 分支的 iPhone 和 iPad。盘点日期：2026-12-14，基线为 `cfc723aa`（已合入 `main` 的 `670be85c`），另含工作区中的液态玻璃启动修复、Face ID 权限声明和 iPad 系统分享适配。

两项 P0 已接入，待设备验收。后续建议沿「首页 → 阅读 → 编辑 → 返回」适配原生界面。下列优先级是开发建议，不代表已排期；勾选表示已接入，真机验证单独记录。尚未开放的平台能力属于候选功能，不是本次合并引入的回归。

## 已接入与待复测

- [x] **首页底栏**：支持的 iOS 26+ 窄窗口使用原生液态玻璃，支持自定义首页、Tab 顺序和显隐；宽窗口沿用侧边栏。
- [x] **首页新建按钮**：支持底栏上方和并排两种位置，保留待办长按、滚动收起和提示条避让。
- [x] **首页顶部**：默认使用原版 Flutter 顶栏，保留色调、渐隐和分隔线设置，独立于底栏液态玻璃开关。仅在编译时传入 `--dart-define=JOTSY_IOS_NATIVE_TOP_BAR_BLUR=true` 才使用 UIKit 渐隐模糊。
- [x] **设置 → 外观 → iOS 原生液态玻璃**：本机开关控制首页底栏、新建按钮和共用浮岛，关闭后恢复 Flutter 样式及自定义选项。
- [ ] **真机复测启动修复**：工作区已保留迟到的原生回复，并在首次未得到明确结果时补查一次。模拟器明暗主题与相关组件测试已通过；在曾出现问题的 iPhone 上多次冷启动，确认开关与底栏均能恢复，再关闭开关重启，确认不会误开启。若仍报错，记录第一条异常、系统版本和启动方式，不预设报错与玻璃消失同源。

入口：[原生能力探测](../lib/core/services/ios_liquid_glass_platform.dart) · [开关与状态订阅](../lib/ui/settings/providers/ios_liquid_glass_provider.dart) · [首页组件](../lib/ui/home/widgets/home_bar/) · [原生通道](../ios/Runner/IosLiquidGlassChannel.swift)

## 第一阶段：功能兼容性

P0 优先处理可能阻断操作的问题；P1 修正界面与实际能力不一致的地方；P2 统一视觉细节。以下为代码检查结果，未将潜在风险当作已复现的故障。

### P0 · 身份验证与分享

- [x] **Face ID**：[Info.plist](../ios/Runner/Info.plist) 已声明 `NSFaceIDUsageDescription`，系统授权文案支持简体中文、英文、日文和俄文，默认回退英文。[设备认证服务](../lib/core/services/device_auth_service.dart) 的验证、锁定和降级策略不变。30 项相关测试通过。
  - [ ] **待完整构建及真机验收**：完整构建 iOS 应用后，在支持 Face ID 的真机上核对首次授权文案，允许后分别解锁应用和上锁日记本。取消验证、拒绝授权或未录入面容时，确认仍按原有策略处理，未经验证不能解锁。
- [x] **iPad 系统分享**：原有 9 处 `share_plus` 调用已统一到 [SystemShare](../lib/core/services/system_share.dart)。分享前记录来源窗口和控件坐标，异步导出后无需再访问已卸载的控件；旋转或分屏缩放后改用当前窗口中心作为 `sharePositionOrigin`。原窗口失效时取消分享，用户取消后可重试。204 项相关测试通过。
  - 覆盖：[日记文字及文件](../lib/ui/diaries/controllers/diary_share_controller.dart)、[长图](../lib/ui/diaries/controllers/diary_long_image_delivery.dart)、[日记导出](../lib/ui/diaries/controllers/diary_export_controller.dart)、[选中文字](../lib/ui/widgets/text_selection_menu/app_text_context_menu.dart)、[AI 文字](../lib/ui/ai/controllers/ai_save_as_diary_flow.dart)、[AI 对话导出](../lib/ui/ai/controllers/ai_chat_export_flow.dart)、[思维导图](../lib/ui/mind_maps/controllers/mind_map_io_flow.dart)、[日历](../lib/ui/calendar/controllers/calendar_year_actions.dart)。
  - [ ] **待 iPad 设备验收**：竖屏、横屏和分屏下分别分享文字和文件，确认面板锚定在当前窗口内，取消后能再次分享。异步导出期间收起来源菜单、旋转设备或调整分屏大小，确认分享面板仍在窗口内正常弹出；复测 iPhone 原有分享流程。

### P1 · 更新与本地网络

- [ ] **软件更新**：[更新页](../lib/ui/settings/pages/app_update_page.dart) 展示自动检查和下载线路，但 [自动检查逻辑](../lib/ui/settings/controllers/app_update_controller.dart) 在 iOS 上直接返回。保留版本信息、更新日志和手动检查；隐藏无效开关及不适用的安装操作。模拟有新版本和网络失败，确认不展示 Android 安装包信息，失败后可重试。
- [ ] **MCP 局域网访问（待验证）**：[MCP 设置页](../lib/ui/mcp/pages/mcp_settings_page.dart) 可开启局域网访问，项目未配置面向用户的 `NSLocalNetworkUsageDescription`。用非调试构建验证默认仅本机、主动开启局域网、拒绝权限和关闭服务四种状态，再按实际需求补说明或限制入口。不要把 Flutter 调试用途说明当作正式版配置。此项与日记局域网同步无关。

### P2 · 品牌图标

- [ ] **应用内图标**：[关于页](../lib/ui/settings/pages/about_page.dart) 和 [软件更新页](../lib/ui/settings/sections/app_update_status_section.dart) 仍引用 `mingcute_icon.png`。对照 [Apple 应用图标](../assets/app_icon/AppIcon.icon/) 核对图形、留白和明暗背景；统一 Apple 平台展示资源，其他平台不变。

## 第二至四阶段：原生界面

保留 Jotsy 的主题色、排版和交互逻辑，优先适配共用组件。现有 Flutter 玻璃与 UIKit 原生液态玻璃是两套不同的实现；不将所有半透明表面都替换为原生视图。

### 第二阶段 · 浮岛顶栏

- [x] **自定义浮岛外壳**：标题、AI 人设、导图视图切换等自定义内容沿用 `FloatingIsland` 的原生玻璃背景，前景与交互仍由 Flutter 负责。状态栏渐隐带和首页顶栏不变。
- [x] **原生返回键和右侧操作组（代码接入）**：在支持液态玻璃的 iOS 26+、总开关开启且非高对比度时，由 UIKit 绘制并响应返回圆钮和同一颗胶囊内的操作按钮。“更多”菜单和子菜单复用统一条目定义，由 UIKit 展开；普通按钮经 `onAction` 回传稳定 ID，菜单选择只经 `onMenuAction` 回传带版本的条目 ID。无法完整表达的自定义菜单整组回退 Flutter。
- [x] **Flutter 通道回归（模拟 UIKit 回调）**：已覆盖明暗主题、禁用与危险项、子菜单、同名菜单换篇、迟到事件及 Flutter 回退。新建日记页经菜单回调打开“查找与替换”，第一次返回只关查找，第二次退出编辑页。未据此判定原生触摸、菜单展示或读屏效果。
- [ ] **原生交互验收（设备明暗模式）**：按住返回键和操作键、滑出取消、松手，确认有系统反馈且单击只执行一次。检查读屏标签和焦点顺序；滚动收起再展开，确认按钮可点、圆角与岛间空白不挡内容。关闭总开关或开启高对比度，复测 Flutter 按钮及菜单；在旧系统与非 iOS 平台检查回退。
- [ ] **更多菜单验收（设备明暗模式）**：从右侧“更多”展开 UIKit 菜单和子菜单，确认锚点跟随按钮、没有叠弹 Flutter 菜单。核对图标、说明、分组、禁用、勾选与危险标记；取消不执行，选择只执行一次，保留常驻项。翻页或切换状态后不响应旧菜单；用测试数据检查危险动作仍有原有确认流程。
- [ ] **日记逐页验收（设备明暗模式）**：新建时切换源码，中文组词中打开并取消菜单，检查输入焦点和组词状态；通过“更多”打开查找，返回关闭查找，再用纸飞机进入发布页；预览带头图的长日记，滚动、翻页、点标题回顶，进入阅读式编辑后保存并侧滑返回。检查封存标题及加载、出错页的返回按钮，双栏嵌入时不多出返回岛。
- [ ] **AI 与导图逐页验收（设备明暗模式）**：AI 对话切换空白与有消息状态，检查标题菜单、输入焦点及滚动；导图查看、编辑时切换画布与大纲，狭窄时从“更多”切换，确认岛间空白不拦截拖动和缩放。

入口：[浮岛外壳](../lib/ui/widgets/floating_top_bar/floating_island.dart) · [操作组](../lib/ui/widgets/floating_top_bar/floating_action_island.dart) · [滚动显隐](../lib/ui/widgets/floating_top_bar/floating_top_bar.dart) · [原生按钮](../ios/Runner/IosLiquidGlassButtons.swift) · [菜单转换](../lib/ui/widgets/expressive_menu/ios_expressive_menu.dart) · [原生菜单](../ios/Runner/IosLiquidGlassMenu.swift) · [通道回归测试](../test/ui/widgets/ios_liquid_glass_buttons_test.dart)

### 第三阶段 · 编辑器和导图工具栏

- [ ] **日记与模板编辑器**：先替换[悬浮工具栏外壳](../lib/ui/diaries/widgets/diary_floating_toolbar_surface.dart)，保留按钮排序、尺寸和现有命令。中文组字时展开格式、颜色、更多面板，再收放键盘；检查光标、选区和输入焦点，确认不误删、不重复插入、不遮挡正文。
- [ ] **思维导图工具栏**：检查[底部工具栏](../lib/ui/mind_maps/widgets/mind_map_dock.dart)与辅助面板。切换节点、展开面板并拖动画布，确认没有双重模糊、裁切或点击穿透。

### 第四阶段 · 二级页面与弹层

- [ ] **二级页顶栏**：从 [AppTopBar](../lib/ui/widgets/app_top_bar.dart) 入手，先验证外观设置、日记发布、备份和回收站。检查返回、右侧操作、长标题和大字号，避免顶栏遮住首行内容。
- [ ] **底部面板与对话框**：通过[统一弹层入口](../lib/ui/widgets/app_modal/)评估原生材质。测试键盘升降、下拉关闭、取消和危险操作确认。
- [ ] **其他页面的更多与长按菜单**：从[共用菜单](../lib/ui/widgets/expressive_menu/)评估适配。检查屏幕边缘定位、长按反馈、点击空白关闭以及 iPad 分屏。
- [ ] **日期和时间选择器（待评估）**：对照日记日期、待办提醒和探索自定义区间，验证跨日作息、区间边界与取消不写入；无法保留原有语义时沿用现有控件。

## 第五至六阶段：平台能力候选项

目前能力范围以 [AppPlatform](../lib/core/services/app_platform.dart) 和[平台规则](rules/platform_desktop.md)为准。涉及现有平台限制的项目，先确定权限、数据处理和降级方案，再同步修订对应规则与测试，不能只打开入口。

| 阶段 | 候选项 | 首次验收重点 |
|---|---|---|
| 五 | 拍照、录像 | 在正文直接拍摄并插入；取消或拒绝授权后仍能从相册选择。 |
| 五 | HEIC / HEIF 转码 | 评估 ImageIO；检查方向、画质、重复导入和失败时原件保留。 |
| 五 | 图片、视频压缩 | 评估 ImageIO / AVFoundation；验证压缩结果可读，取消或失败不损坏原文件。 |
| 五 | 设备剩余空间 | 存储管理展示可用空间，读取失败时不误报为零。 |
| 五 | 自动定位与天气 | 分别评估 Core Location 和天气服务；拒绝定位、离线时保留手动填写。 |
| 六 | 主屏幕小组件 | 评估 WidgetKit 与共享快照；验证刷新、点击跳转及私密内容过滤。 |
| 六 | 锁屏小组件 | 单独评估锁屏可见信息；未解锁时不泄露日记内容。 |
| 待评估 | 日记局域网同步 | 评估发现方式、本地网络访问及组播权限；验证配对、断线和编辑冲突。 |
| 待评估 | 后台录音 | 评估后台音频模式；真机验证锁屏、来电中断、恢复和文件完整性。 |
| 待验证 | 后台预览隐私 | 先检查应用切换器快照是否露出敏感正文；若有泄露，优先处理并复测解锁返回。 |

## 每批界面改动的回归检查

- [ ] **开关与降级**：在「设置 → 外观」反复切换原生液态玻璃，确认已适配组件同步切换，自定义样式与「我的样式」未丢失。不支持原生玻璃时仍可使用 Flutter 界面。
- [ ] **明暗与可访问性**：以纯色和图片背景分别切换浅色、深色、高对比度、减少动态效果和大字号，检查文字、图标、焦点与按钮命中范围。
- [ ] **布局与导航**：在 iPhone 和 iPad 分屏下跨过 600dp 断点，修改首页、Tab 顺序和新建位置；确认选中页不跳变，底栏与侧栏互斥，提示条不遮挡操作。
- [ ] **记录证据**：写明设备、系统版本、构建模式、复现步骤和结果；组件测试与真机结论分开记录。涉及录音或播放时按仓库要求记录真机结果。

相关约束：[外观样式](rules/appearance_styles.md) · [背景与材质](rules/app_surface.md) · [编辑器](rules/editor.md) · [分享导出](rules/export_share.md) · [应用锁](rules/app_lock.md) · [MCP](rules/mcp.md) · [媒体](rules/media.md) · [桌面小组件](rules/home_widgets.md) · [局域网同步](rules/lan_sync.md)
