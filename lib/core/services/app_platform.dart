import 'package:flutter/foundation.dart';

import 'ios_liquid_glass_platform.dart';

/// 应用运行平台与按平台区分的能力开关。
///
/// 一律由 [defaultTargetPlatform]（加 [kIsWeb]）推出，而不是 `dart:io` 的
/// `Platform`：widget 测试默认按 Android 运行、保持移动端行为，需要验证桌面
/// 分支时用 `debugDefaultTargetPlatformOverride` 切换即可。
///
/// 这里只回答“界面要不要提供这个功能”。真正调用原生 MethodChannel 的地方
/// 仍在调用旁用 `Platform.isAndroid` 等运行时判断——那些通道只在真机的
/// Android 工程里注册，测试覆盖了目标平台也不能去调用它们。
abstract final class AppPlatform {
  static TargetPlatform get _platform => defaultTargetPlatform;

  static bool get isAndroid => !kIsWeb && _platform == TargetPlatform.android;
  static bool get isIOS => !kIsWeb && _platform == TargetPlatform.iOS;
  static bool get isLinux => !kIsWeb && _platform == TargetPlatform.linux;
  static bool get isWindows => !kIsWeb && _platform == TargetPlatform.windows;
  static bool get isMacOS => !kIsWeb && _platform == TargetPlatform.macOS;

  /// 手机（Android / iOS）。
  static bool get isMobile => isAndroid || isIOS;

  /// 桌面（Linux / Windows / macOS）。
  static bool get isDesktop => isLinux || isWindows || isMacOS;

  /// 系统和 Runner SDK 的能力。关闭本机偏好后仍需显示重新开启的入口。
  static bool get supportsIosLiquidGlass =>
      isIOS && IosLiquidGlassPlatform.isAvailable;

  static Listenable get iosLiquidGlassAvailabilityChanges =>
      IosLiquidGlassPlatform.availabilityChanges;

  static bool get supportsIosLiquidGlassTabBar => supportsIosLiquidGlass;

  /// UIKit 材质会改变页面底色。默认沿用 Flutter 顶栏，独立于底栏液态玻璃。
  static bool get useIosNativeTopBarBlur =>
      const bool.fromEnvironment('JOTSY_IOS_NATIVE_TOP_BAR_BLUR') && isIOS;

  /// 系统身份验证（应用锁、上锁日记本）：local_auth 没有 Linux 实现。
  static bool get supportsDeviceAuth =>
      isAndroid || isIOS || isWindows || isMacOS;

  /// 只认生物识别的验证（应用密码的指纹 / 面容快捷解锁）：Windows Hello 不支持
  /// `biometricOnly`，Linux 没有 local_auth 实现。
  static bool get supportsBiometricOnly => isAndroid || isIOS || isMacOS;

  /// 按包名直接分享到指定应用（微信、QQ 等）：只有 Android 原生分享通道。
  static bool get supportsShareTargets => isAndroid;

  /// 系统分享面板（文字与文件）：share_plus 在 Linux 上没有实现 `shareXFiles`。
  static bool get supportsSystemFileShare =>
      isAndroid || isIOS || isWindows || isMacOS;

  /// 图片 / 视频存进系统相册（gal）；桌面没有相册概念，改为“另存为…”对话框。
  static bool get savesImagesToGallery => isMobile;

  /// 正文内嵌播放视频：video_player 没有 Linux / Windows 实现，改为交给
  /// 系统播放器打开的封面卡片。
  static bool get supportsInlineVideo => isAndroid || isIOS || isMacOS;

  /// 云端笔记的网页登录（webview_flutter 与读取 Cookie 的原生通道只在手机上）。
  static bool get supportsCloudNotesLogin => isMobile;

  /// 应用内下载并安装新版本：只有 Android 能把安装包交给系统安装器。
  static bool get supportsInAppInstall => isAndroid;

  /// 自动定位与按坐标获取天气：定位解析与高德 / 和风密钥都只经 Android 通道
  /// 提供，其他平台只能手动填写地点与天气。
  static bool get supportsAutoLocation => isAndroid;

  /// 录音：record 在 Windows 用系统 Media Foundation，可直接使用；Linux 的
  /// record_linux 靠外部命令 `parecord`（PulseAudio / PipeWire 工具）采音、
  /// `ffmpeg` 编码，许多发行版默认不装，启动时找不到命令只会抛 ProcessException，
  /// 所以 Linux 按不支持处理。
  static bool get supportsAudioRecording =>
      isAndroid || isIOS || isWindows || isMacOS;

  /// 熄屏 / 切到后台继续录音（#251）：Android 经 microphone 类型的前台服务
  /// （原生 `RecordingForegroundService`，后台应用没有它只能录到静音），桌面
  /// 窗口最小化本来就不影响采音。iOS 没有配置后台音频模式，离开应用仍暂停。
  static bool get supportsBackgroundRecording =>
      isAndroid || isWindows || isMacOS;

  /// 局域网同步：Android 与桌面都能开组播发现、监听端口。iOS 14+ 需要受限的
  /// 组播权限（com.apple.developer.networking.multicast）与本地网络权限说明，
  /// 本项目没有配置，所以不列入。
  static bool get supportsLanSync =>
      isAndroid || isLinux || isWindows || isMacOS;

  /// 扫码配对：mobile_scanner 没有 Linux / Windows 实现，桌面只负责显示二维码，
  /// 由手机来扫。
  static bool get supportsQrScan => isAndroid;

  /// 把 HEIF 系图片（HEIC / HEIF / AVIF）转成 JPEG：只有 Android 原生通道
  /// （系统 ImageDecoder，Android 9+）。桌面的 Flutter 解码器不认这些格式，
  /// 所以由手机在图片进库时转码、并修复已存的旧图（`heif_image_converter.dart`）。
  static bool get supportsHeifToJpeg => isAndroid;

  /// 存储管理里的压缩（图片重编码、视频转码）、视频元数据与缩略图、设备
  /// 剩余空间：只有 Android 原生通道（系统 ImageDecoder、Media3 Transformer、
  /// MediaMetadataRetriever、StatFs，见 `storage/media_compressor.dart`）。
  /// 桌面替代：存储管理照常查看占用、删除与清理，不出现压缩入口，视频显示
  /// 图标占位，不显示设备空间。
  static bool get supportsMediaCompression => isAndroid;

  /// 正文里直接拍照 / 录像：只有 Android 原生通道（交给系统相机应用，
  /// `diary_camera_capture_service.dart`）。桌面没有可调用的相机应用，iOS
  /// 没有接这条通道，那里的图片 / 视频按钮仍直接打开选择器。
  static bool get supportsCameraCapture => isAndroid;

  /// 文字选区菜单里的“分享”：手机上 share_plus 把选中的文字交给系统分享
  /// 面板。桌面不提供——Linux 没有系统分享，桌面的右键菜单按习惯只放剪切 /
  /// 复制 / 粘贴这类编辑操作，要分享时复制后粘贴到别的应用。
  static bool get supportsTextShare => isMobile;

  /// 文字选区菜单里其他应用提供的文字处理（翻译、添加到笔记等）：只有
  /// Android 的 `ACTION_PROCESS_TEXT`（Flutter 的 `DefaultProcessTextService`）
  /// 能查询并调用，其他平台的查询总是返回空列表。
  static bool get supportsProcessText => isAndroid;

  /// 应用锁的“锁屏时上锁”：只有 Android 原生通道（`AppLockChannel` 监听
  /// `ACTION_SCREEN_OFF`）能知道手机熄屏。iOS 没有接这条通道；桌面没有可靠
  /// 的锁屏通知，改用“闲置时上锁”（[supportsIdleLock]）。
  static bool get supportsScreenOffLock => isAndroid;

  /// 防截屏（窗口 `FLAG_SECURE`：截屏、录屏与最近任务里都只有黑屏）：只有
  /// Android 有这个窗口标志，其他平台不提供开关。
  static bool get supportsSecureScreen => isAndroid;

  /// 应用锁的“闲置时上锁”：只在桌面。闲置按指针与实体键盘事件判断，手机上
  /// 用软键盘写日记不产生这两种事件（输入法直接改输入框），写着写着会被锁上；
  /// 手机熄屏本身就是闲置，由“锁屏时上锁”负责。
  static bool get supportsIdleLock => isDesktop;

  /// 待办提醒的系统通知：flutter_local_notifications 在 Android、iOS、macOS、
  /// Linux、Windows 都能弹出通知。
  static bool get supportsReminders =>
      isAndroid || isIOS || isMacOS || isLinux || isWindows;

  /// 应用没在运行时也能按时提醒：只有手机交给系统闹钟定时（Android 的
  /// AlarmManager、iOS 的本地通知）。Linux 的插件不支持定时，Windows 未打包成
  /// MSIX 时取消已排的通知不可靠。桌面一律在应用运行期间用进程内计时器
  /// 按时弹出，设置页写明“应用运行时才会提醒”。
  static bool get supportsBackgroundReminders => isAndroid || isIOS;

  /// 通知的锁屏可见性（“锁屏时隐藏内容”）：只有 Android 能逐条设置；iOS
  /// 由系统设置统一决定是否在锁屏显示预览。
  static bool get supportsNotificationVisibility => isAndroid;

  /// 待办提醒联动系统本地日历：Android 经 `CalendarContract`、iOS / macOS 经
  /// `EventKit` 自动写入日程与系统提醒；Windows（非打包 Win32 且新版 Outlook
  /// 已取代 UWP 日历存储）与 Linux（GNOME EDS / KDE Akonadi 分裂且无统一
  /// XDG 日历 Portal）改为提供 `.ics` 导出（[supportsCalendarIcsExport]）。
  static bool get supportsSystemCalendarSync => isAndroid || isIOS || isMacOS;

  /// 不支持自动写入系统本地日历的桌面平台（Windows / Linux），提供标准
  /// RFC 5545 `.ics` 日程导出作为桌面替代。
  static bool get supportsCalendarIcsExport => isWindows || isLinux;

  /// 点开日记时从卡片展开成整页、返回时缩回卡片（`ContainerTransformPageRoute`）。
  /// iOS / macOS 不用：那里的页面转场带系统的左缘侧滑返回（Cupertino），换成
  /// 容器展开就没有侧滑返回了，仍按主题转场推入。
  static bool get supportsContainerTransform => !isIOS && !isMacOS;

  /// 读屏幕自带的圆角（`DisplayCorners`，Android 12+ 的 WindowInsets）：容器
  /// 展开的整页终点圆角取它。其他平台没有这个通道，终点为直角。
  static bool get supportsDisplayCorners => isAndroid;

  /// 系统闪屏跟随主题色（`LaunchSplashTheme`）：只有 Android 有可换配色的系统
  /// 闪屏，且要 13+（`setSplashScreenTheme`，更早的版本由原生端忽略）。其他
  /// 平台的启动层只铺底色、不画品牌图形，没什么可同步的。
  static bool get supportsLaunchSplashTheme => isAndroid;

  /// 桌面小组件（Jetpack Glance + home_widget）：只做了 Android；iOS 需要另写
  /// WidgetKit 扩展，桌面系统没有桌面小组件。不支持时设置里不出现入口，也
  /// 不同步快照（docs/rules/home_widgets.md）。
  static bool get supportsHomeWidgets => isAndroid;

  /// 自定义数据存储位置（桌面端）：桌面应用支持将数据库、媒体与本机状态迁移
  /// 到用户指定的文件夹；手机版固定使用系统分配的沙盒文档目录。
  static bool get supportsCustomDataDirectory => isDesktop;

  /// 专注计时时保持屏幕常亮：只在手机端生效（Android `FLAG_KEEP_SCREEN_ON`、
  /// iOS `isIdleTimerDisabled`），桌面端不需要此开关。
  static bool get supportsKeepScreenOn => isMobile;

  /// 长按确认（如专注页长按结束）时的持续渐强触觉反馈：只在手机端生效
  /// （Android 原生 `Vibrator` 波形 / iOS `CoreHaptics`，不支持时退回递进式
  /// `HapticFeedback`），桌面端没有震动马达，静默跳过。
  static bool get supportsHoldHaptics => isMobile;

  /// 桌面端无边框 / 原生全屏（专注纯净模式等）：经 `com.jotsy.diary/desktop_window`
  /// 原生通道在 Windows / Linux / macOS 切换全屏，手机端仍经 `SystemChrome`
  /// 切换 `immersiveSticky`。
  static bool get supportsDesktopFullScreen => isDesktop;

  /// 本地备份是否经原生持久化目录通道读写（Android SAF 树 URI、iOS / macOS
  /// 安全作用域书签）；Linux / Windows 直接读写系统目录路径。
  static bool get usesNativeLocalBackupFolder => isAndroid || isIOS || isMacOS;

  /// 本地备份是否支持“在文件管理器中打开”目录。
  static bool get supportsLocalBackupFolderOpen => isDesktop || isAndroid;

  /// 本地 MCP Streamable HTTP 服务：依赖 `dart:io` `HttpServer`，除 Web 外全平台可用。
  static bool get supportsMcp => !kIsWeb;
}
