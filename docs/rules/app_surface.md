# 背景与材质（玻璃）

> 专题约束，与 AGENTS.md 同等效力；改动本主题前先读本文件，新规则写在这里。界面规格见 DESIGN.md §5.23。

## 设置与数据

- 必须：背景与材质只存 `AppSurfaceSettings`（单个 JSON 键 `app.settings.app_surface`），随完整备份导出、只在备份含该字段时恢复，导入失败回滚。
- 必须：背景图只经 `AppBackgroundStorageService` 拷进 `app_backgrounds/`，设置只存文件名；该目录只登记在 `backupSettingsMediaDirectories`，禁止加进日记媒体目录（会被媒体回收误删）。
- 必须：区域背景的生效值与可选来源只经 `AppSurfaceSettings` 解析（成环时退回自己的值），禁止页面自行沿来源链取值。

## 页面背景

- 必须：首页 Tab 经 `AppPagedBackground` 画背景；直接落在背景图上的文字经 `AppPageBackdrop.onBackgroundTextStyle`。
- 必须：影响布局的判断只看 `wantsBackground`，禁止用 `hasBackground`（解码完成才变，内容会跳）。
- 必须：首页 Tab 顶栏下的间距与状态栏垫色只经 `HomeTopBarSurface.contentGapOf` / `HomeStatusBarFill`，禁止各 Tab 自行处理。
- 必须：样式编辑页的预览经 `StyleEditorScaffold(previewArea:)` 画所模拟区域的背景，禁止另画。
- 必须：预览页按基调染色遮罩时，背景不画遮罩、由每篇页面画，禁止叠两层。

## 玻璃

- 必须：Flutter 玻璃只经 `AppGlassSurface`，卡片与分组经 `AppCardSurface`，FAB 经 `AppGlassFab`，输入填充经 `AppGlassField` / `OnGlass`，底层都是 `GlassSurface`。
- 例外：日记卡片的玻璃只经 `DiarySelectionSurface`；对话框的整页磨砂只在 `app_dialog.dart`。
- 必须：底部面板、标准对话框与锚定菜单仅在支持原生液态玻璃的 iOS 26+、总开关开启且非高对比度时使用原生材质；菜单在减少动态效果时也须回退不透明表面。仅作背景的原生视图不得接收触摸、焦点或读屏，不得再叠加 Flutter 模糊、阴影、描边或整层淡入。自定义对话框外壳及显式材质须保留原样。
- 必须：原生模式下，标准纯文字确认、待办改期、单日与时刻选择优先交给系统控制器；日记首页的排序、布局和多选操作使用原生按钮和菜单。禁止为系统弹层再画 Flutter 遮罩或重复响应触摸；取消、路由退出及过期回调不得提交选择，只有原生未能呈现时才可回退。
- 必须：单日与时刻选择弹层统一经 `showAppDatePicker` / `showAppTimePicker`，保留日历或手输入口、日期上下限和时制；取消不得提交暂选值。区间和页面内嵌滚轮不受此限。
- 必须：共用悬浮工具栏 `DiaryFloatingToolbarSurface` 仅在支持原生液态玻璃的 iOS 26+、总开关开启、非高对比度且非材质设置样条时使用 UIKit 背景，其余按 Flutter 工具栏材质显示。原生背景须保持 18 dp 圆角，随卡片伸缩，不叠加 Flutter 底色、阴影或模糊。
- 必须：启用原生玻璃时，日记和模板编辑器的常驻工具行与上方内联面板共用一张玻璃卡片，禁止叠放第二层玻璃。原生行仅在可用按钮区域接收触摸，由 UIKit 提供按钮语义，不重复挂载 Flutter 按钮；上方面板仍由 Flutter 响应。整行回退时以及查找栏、AI 写作面板、导图工具坞等场景仅使用原生背景，背景不拦截触摸、不参与焦点遍历和读屏。
- 例外：iOS 日记预览实际使用多篇翻页器且采用整页淡入时，查找栏必须始终保留 Flutter 工具栏材质，禁止随滑动进度切换材质。单篇预览（即使偏好设为淡入）以及平移、层叠翻页仍按共用外壳规则处理。
- 必须：主题自带底色的 Chip、输入框、开关轨道只经 `AppGlassControlsTheme` 换底；自定底色的小控件经 `AppGlassField.of` 取未选中态底色。
- 必须：模糊策略只经 `AppGlassBlur`（各组件口径见 DESIGN.md §5.23）。
- 必须：提示条玻璃只经 `AppGlassSnackBarTheme`，禁止在 `showTrackedSnackBar` 或调用处另拼。
- 必须：内容玻璃的静态取样只经 `GlassBackdropSample`，只在背景单一且已落定时启用，其余用实时模糊。
- 必须：相邻多片玻璃共用同一 `BackdropGroup`；自上而下渐隐的玻璃例外。
- 必须：越界效果只经 `AppScrollBehavior`，禁止各处恢复 SDK 拉伸或改 physics 来规避玻璃丢模糊。
