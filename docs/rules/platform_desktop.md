# 平台门控、宽窗口与桌面键鼠

> 专题约束，与 AGENTS.md 同等效力；改动本主题前先读本文件，新规则写在这里。界面规格见 DESIGN.md §5.22。

## 平台能力与桌面替代

- 必须：测试经 `debugDefaultTargetPlatformOverride` 切换平台。
- 必须：桌面的保存到相册与导出改为“另存为…”（`DesktopSaveService`）；Linux 分享面板改为复制文字与保存图片；附件交给系统打开。
- 必须：Linux / Windows 正文视频改为交给系统播放器的封面卡；非手机的长图拼接在 Dart 中完成。
- 必须：只在手机：自动定位与天气、这天的照片、云端笔记登录、选中文字分享；应用内安装只在 Android，桌面去浏览器下载。
- 必须：日记录音只在 Android、iOS 和 Windows 开放；macOS 在补齐麦克风用途说明和音频输入授权前隐藏录音入口。iOS 只延续用户前台主动发起的录音（见 `media.md`）；Android 经前台服务继续采音，Windows 窗口最小化时继续采音。
- 必须：局域网同步在手机和桌面开放；iOS 仅前台、已知地址连接，不开广播、组播和后台同步；扫码配对与其他应用的文字操作只在 Android。
- 必须：Linux 应用锁只能用应用密码（见 `app_lock.md`）；生物识别只在 Android / iOS / macOS；锁屏时上锁与防截屏只在 Android，桌面改为闲置时上锁。
- 必须：待办提醒在桌面只在应用运行期间弹出、锁屏隐藏通知内容只在 Android（见 `todos.md`）；屏幕圆角只在 Android 读取；Android 提供数据小组件，iOS 只提供 WidgetKit 快捷入口（见 `home_widgets.md`）。
- 必须：待办本地日历提醒联动只在 Android（`CalendarContract`）、iOS / macOS（`EventKit`，macOS 沙盒须声明 `com.apple.security.personal-information.calendars`）提供自动写入（`AppPlatform.supportsSystemCalendarSync`）；Windows / Linux 无统一本地日历写入存储，改为经 `DesktopSaveService` 导出标准 `.ics` 日程文件（`AppPlatform.supportsCalendarIcsExport`）。
- 必须：桌面端窗口大小、位置与最大化状态在原生 runner 创建窗口前恢复，运行期防抖并在关闭前落盘；纯本机状态（Linux / Windows 存于系统默认应用支持目录 `window_state.json`，macOS 经 `NSWindow.frameAutosaveName`），不随自定义数据目录迁移、不随备份导出、不参与局域网同步；最小化与全屏不得覆写普通态几何；恢复时校验当前显示器工作区与 DPI（外接屏断开居中回主屏），Linux Wayland 不记录也不调用全局窗口定位。
- 必须：桌面端全屏切换（如专注纯净模式）只经 `DesktopWindowService`（原生通道 `com.jotsy.diary/desktop_window`，Windows 为无边框全屏、Linux 为 `gtk_window_fullscreen` 并同步隐藏 `GtkHeaderBar`、macOS 为原生全屏 Space）；退出时按进入前状态还原，且若进入前已由用户手动全屏则不擅自退出；全屏期间禁止覆写普通态窗口几何。

## 宽窗口

- 必须：滚动内容以 `AppContentWidth.gutter` 作左右内边距居中，不滚动的内容用 `CenteredContent`；禁止散写最大宽度。
- 必须：新增二级页经 `FormWidth` + `AppTopBar(contentMaxWidth:)` 限宽；首页各 Tab 页头禁止随内容列内收（#308）。
- 必须：跨 600 切换底栏 / 侧栏时保留各 Tab 页面状态；`DiariesListSection` 的调用方必须传 `availableWidth`。
- 必须：日记双栏的选中只在页面内存、不持久化、与多选互不影响。

## 键鼠

- 必须：预览页与看图页翻页只经 `DesktopPageArrows` / `DesktopPageKeys`；页面快捷键包在 `DesktopPageKeys` 外面，否则正文没焦点时收不到。
- 必须：正文的复制 / 粘贴菜单在桌面只在右键时弹出，手机为选中后自动浮出。
- 必须：桌面关闭卡片左滑归档；手机列表左滑只经 `DiarySwipeActionItem`，禁止改回 `Dismissible`。
- 必须：文件拖放插入只在编辑页正文；“始终显示工具栏”开关在桌面隐藏（桌面常显）。

## Android 返回

- 禁止：Android 预测性返回；页面转场只经主题 `appPageTransitionsTheme`，manifest 的 `enableOnBackInvokedCallback` 保持 false（`android_no_predictive_back_test.dart` 兜底）。
- 例外：从卡片点开日记的容器转场不用于 iOS / macOS，那两个平台保留左缘侧滑返回（见 `diary_list_preview.md`）。
- 必须：Android 任务根的首个路由按返回只退到桌面、保留进程与页面状态；禁止在 Dart 里用 `SystemNavigator.pop` / `exit` 退出应用（#196）。
