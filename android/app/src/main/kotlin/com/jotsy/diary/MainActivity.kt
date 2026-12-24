package com.jotsy.diary

import android.annotation.SuppressLint
import android.app.Activity
import android.content.ComponentCallbacks2
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import android.webkit.CookieManager
import androidx.activity.OnBackPressedCallback
import androidx.fragment.app.Fragment
import androidx.fragment.app.FragmentManager
import com.jotsy.diary.widgets.WidgetBitmapCaches
import com.jotsy.diary.widgets.WidgetPreviewFactory
import io.flutter.embedding.android.FlutterFragment
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.IOException

class MainActivity : FlutterFragmentActivity() {
  private val configChannelName = "com.jotsy.diary/config"
  private val backupFileSaverChannelName = "com.jotsy.diary/backup_file_saver"
  private val webCookiesChannelName = "com.jotsy.diary/web_cookies"
  private val screenWakeChannelName = "com.jotsy.diary/screen_wake"
  private val appLifecycleChannelName = "com.jotsy.diary/app_lifecycle"
  private val memoryChannelName = "com.jotsy.diary/memory"
  private val backupFileSaverRequestCode = 7621
  private var diagnosticEvents: DiagnosticEvents? = null
  private var configChannel: MethodChannel? = null
  private var webCookiesChannel: MethodChannel? = null
  private var backupFileSaverChannel: MethodChannel? = null
  private var screenWakeChannel: MethodChannel? = null
  private var appLifecycleChannel: MethodChannel? = null
  private var memoryChannel: MethodChannel? = null
  private var pendingBackupSaveResult: MethodChannel.Result? = null
  private var pendingBackupSourcePath: String? = null
  private var galleryVideoPicker: DiaryGalleryVideoPicker? = null
  private var cameraCapture: DiaryCameraCapture? = null
  private var shareLauncher: DiaryShareLauncher? = null
  private var longImageSlicer: DiaryLongImageSlicer? = null
  private var imageTranscoder: DiaryImageTranscoder? = null
  private var videoTools: DiaryVideoTools? = null
  private var appUpdateInstaller: AppUpdateInstaller? = null
  private var lanSyncChannel: LanSyncChannel? = null
  private var appLockChannel: AppLockChannel? = null
  private var displayCornersChannel: DisplayCornersChannel? = null
  private var recordingServiceChannel: RecordingServiceChannel? = null
  private var diaryAudioPlayerChannel: DiaryAudioPlayerChannel? = null
  private var todoNotificationsChannel: TodoNotificationsChannel? = null
  private var todoSystemCalendarChannel: TodoSystemCalendarChannel? = null
  private var widgetPreviewFactory: WidgetPreviewFactory? = null
  private var launchSplashThemeChannel: LaunchSplashThemeChannel? = null
  private var localBackupFolderChannel: LocalBackupFolderChannel? = null
  private var holdHapticChannel: HoldHapticChannel? = null
  private var restoredFromSavedState = false

  override fun onCreate(savedInstanceState: Bundle?) {
    restoredFromSavedState = savedInstanceState != null
    // Android 经 savedInstanceState 重建（含“不保留活动”、进程重建、配置变更）时，
    // FlutterFragmentActivity.ensureFlutterFragmentCreated() 会直接复用 FragmentManager
    // 恢复的既有 FlutterFragment，不再调 createFlutterFragment()。须在 super.onCreate
    // 之前挂接 onFragmentPreAttached（早于 FlutterFragment.onAttach 与引擎创建），
    // 剥离旧 arguments 里的冷启动品牌图形/闪屏档位参数（DESIGN.md §4.3）。
    val restoreSanitizer = if (restoredFromSavedState) {
      installRestoredFragmentLaunchArgSanitizer(supportFragmentManager)
    } else {
      null
    }
    handOffSplashScreenToFlutter()
    // Registered before super.onCreate so it sits below FlutterFragment's callback; see
    // [leaveToHomeScreen].
    onBackPressedDispatcher.addCallback(leaveToHomeScreen)
    super.onCreate(savedInstanceState)
    if (restoreSanitizer != null) {
      supportFragmentManager.unregisterFragmentLifecycleCallbacks(restoreSanitizer)
      sanitizeRestoredFlutterFragments(supportFragmentManager)
    }
    alignWindowWithLaunchSplash()
  }

  /**
   * Back on the first Flutter route (nothing left for Dart to pop) sends the app to the home
   * screen instead of finishing the activity, like pressing Home: the engine, the Dart state and
   * the screen the user was on (the notebook they were reading) stay as they were (#196).
   *
   * How a root back gets here: [FlutterFragmentActivity.onBackPressed] hands every back press to
   * Dart; when Dart has nothing to pop it calls `SystemNavigator.pop`, and FlutterFragment
   * disables its own callback and re-dispatches through [onBackPressedDispatcher]. With no other
   * callback the dispatcher's fallback is [Activity.onBackPressed], which finishes the activity
   * (and with it the engine) on Android 11 and below and on some vendor builds of newer versions.
   * This callback is the lowest-priority one, so it only ever sees that re-dispatch.
   *
   * Only when this activity is the root of its task: moving the task would otherwise also hide
   * whichever app started us, so then the default (finish, back to that app) runs instead.
   */
  private val leaveToHomeScreen = object : OnBackPressedCallback(true) {
    override fun handleOnBackPressed() {
      if (isTaskRoot) {
        moveTaskToBack(true)
        return
      }
      isEnabled = false
      onBackPressedDispatcher.onBackPressed()
      isEnabled = true
    }
  }

  /**
   * Android 12+: hands the system splash screen over to the first Flutter frame, which paints the
   * same background and brand mark in the same place (Flutter's documented approach).
   *
   * - Lay the window out edge-to-edge so the Flutter view and the splash screen share the whole
   *   screen as their frame and centre the mark at the same point; Android 15+ enforces this
   *   anyway, so 12-14 now match it.
   * - Without a listener the system plays its own exit (icon fade, radial reveal and a 20dp
   *   slide-up of the app window), dragging Flutter's copy of the mark while the native one fades,
   *   which reads as a ghosted double. Removing the splash at once lets Flutter continue the same
   *   picture in the same frame; Dart then runs the whole reveal.
   * - SplashScreenView.remove() resets the system bars to their pre-Dart values, so the style
   *   Dart has set is applied again afterwards.
   */
  @SuppressLint("NewApi")
  @Suppress("DEPRECATION")
  private fun handOffSplashScreenToFlutter() {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
      return
    }
    window.setDecorFitsSystemWindows(false)
    splashScreen.setOnExitAnimationListener { splashScreenView ->
      splashScreenView.remove()
      window.setDecorFitsSystemWindows(false)
      supportFragmentManager.fragments
        .filterIsInstance<FlutterFragment>()
        .firstOrNull()
        ?.updateSystemUiOverlays()
    }
  }

  /**
   * Aligns the Activity window behind `FlutterSurfaceView` with the launch splash after
   * `super.onCreate`: `FlutterFragmentActivity` switches to `NormalTheme` and applies a legacy
   * `0x40000000` status bar scrim plus `DEFAULT_SYSTEM_UI` flags; matching the active splash
   * background colour and restoring edge-to-edge transparency prevents white/black/scrim flashes
   * during OEM app-open window animations.
   */
  @Suppress("DEPRECATION")
  private fun alignWindowWithLaunchSplash() {
    window.setBackgroundDrawable(
      ColorDrawable(LaunchSplashThemeChannel.resolveBackgroundColor(this)),
    )
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
      window.isNavigationBarContrastEnforced = false
    }
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
      window.setDecorFitsSystemWindows(false)
      if (Build.VERSION.SDK_INT < Build.VERSION_CODES.VANILLA_ICE_CREAM) {
        window.statusBarColor = Color.TRANSPARENT
        window.navigationBarColor = Color.TRANSPARENT
      }
    }
  }

  /**
   * Tells Dart what the native launch screen shows, so its first frame continues the same picture:
   * the brand mark on Android 12+ cold starts, and on 13+ also the theme-colour slot the splash
   * was drawn with when it is not the default one (see [LaunchSplashThemeChannel]).
   *
   * Skips the brand mark when recreating from saved instance state: Android does not display a
   * cold-start splash screen there, so painting the mark would flash it out of nowhere.
   */
  private fun launchEntrypointArgs(): List<String> {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || restoredFromSavedState) {
      return emptyList()
    }
    val slot = LaunchSplashThemeChannel.recordedSlot(this)
      ?: return listOf(LAUNCH_BRAND_MARK_ARG)
    return listOf(LAUNCH_BRAND_MARK_ARG, "$LAUNCH_SPLASH_THEME_ARG_PREFIX$slot")
  }

  /**
   * Appends the launch-screen flag to whatever entrypoint arguments the intent carries; the
   * default createFlutterFragment passes this list to the new engine.
   */
  override fun getDartEntrypointArgs(): List<String>? =
    (super.getDartEntrypointArgs().orEmpty() + launchEntrypointArgs()).ifEmpty { null }

  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    galleryVideoPicker?.dispose()
    galleryVideoPicker = DiaryGalleryVideoPicker(
      this,
      flutterEngine.dartExecutor.binaryMessenger,
    )
    cameraCapture?.dispose()
    cameraCapture = DiaryCameraCapture(this, flutterEngine.dartExecutor.binaryMessenger)
    shareLauncher?.dispose()
    shareLauncher = DiaryShareLauncher(this, flutterEngine.dartExecutor.binaryMessenger)
    longImageSlicer?.dispose()
    longImageSlicer = DiaryLongImageSlicer(this, flutterEngine.dartExecutor.binaryMessenger)
    imageTranscoder?.dispose()
    imageTranscoder = DiaryImageTranscoder(this, flutterEngine.dartExecutor.binaryMessenger)
    videoTools?.dispose()
    videoTools = DiaryVideoTools(this, flutterEngine.dartExecutor.binaryMessenger)
    appUpdateInstaller?.dispose()
    appUpdateInstaller = AppUpdateInstaller(this, flutterEngine.dartExecutor.binaryMessenger)
    lanSyncChannel?.dispose()
    lanSyncChannel = LanSyncChannel(this, flutterEngine.dartExecutor.binaryMessenger)
    appLockChannel?.dispose()
    appLockChannel = AppLockChannel(this, flutterEngine.dartExecutor.binaryMessenger)
    displayCornersChannel?.dispose()
    displayCornersChannel =
      DisplayCornersChannel(this, flutterEngine.dartExecutor.binaryMessenger)
    // 系统闪屏跟随主题色（lib/app/launch_splash_theme.dart）。
    launchSplashThemeChannel?.dispose()
    launchSplashThemeChannel =
      LaunchSplashThemeChannel(this, flutterEngine.dartExecutor.binaryMessenger)
    // 熄屏 / 切到后台继续录音的前台服务（RecordingForegroundService.kt）。
    recordingServiceChannel?.dispose()
    recordingServiceChannel =
      RecordingServiceChannel(this, flutterEngine.dartExecutor.binaryMessenger)
    // 正文录音播放通道：直接调用 MediaPlayer.start()，规避 audioplayers_android 在
    // EMUI 8–9 上借 setPlaybackParams 起播导致暂停报错（#632）。
    diaryAudioPlayerChannel?.dispose()
    diaryAudioPlayerChannel =
      DiaryAudioPlayerChannel(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
    // 本地备份：Android SAF 持久化目录授权与流式读写通道（LocalBackupFolderChannel.kt）。
    localBackupFolderChannel?.dispose()
    localBackupFolderChannel =
      LocalBackupFolderChannel(this, flutterEngine.dartExecutor.binaryMessenger)
    // 长按确认时的持续渐强触觉反馈通道（HoldHapticChannel.kt）。
    holdHapticChannel?.dispose()
    holdHapticChannel =
      HoldHapticChannel(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
    // 桌面小组件的应用内预览：用桌面上同一份 Glance 代码画出来（widgets/WidgetPreviewView.kt）。
    widgetPreviewFactory?.dispose()
    widgetPreviewFactory =
      WidgetPreviewFactory(
        applicationContext,
        flutterEngine.dartExecutor.binaryMessenger,
        activityProvider = { this },
      ).also {
        flutterEngine.platformViewsController.registry
          .registerViewFactory(WidgetPreviewFactory.VIEW_TYPE, it)
      }
    clearInlineChannels()
    diagnosticEvents = DiagnosticEvents(flutterEngine.dartExecutor.binaryMessenger)
    configChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, configChannelName).apply {
      setMethodCallHandler { call, result ->
        when (call.method) {
          "getAmapWebApiKey" -> {
            val key = BuildConfig.AMAP_WEB_API_KEY.trim()
            result.success(if (key.isEmpty()) null else key)
          }
          "getQWeatherCredentialId" -> {
            val value = BuildConfig.QWEATHER_CREDENTIAL_ID.trim()
            result.success(if (value.isEmpty()) null else value)
          }
          "getQWeatherApiKey" -> {
            val value = BuildConfig.QWEATHER_API_KEY.trim()
            result.success(if (value.isEmpty()) null else value)
          }
          "getQWeatherApiHost" -> {
            val value = BuildConfig.QWEATHER_API_HOST.trim()
            result.success(if (value.isEmpty()) null else value)
          }
          else -> result.notImplemented()
        }
      }
    }
    // 待办提醒：原生 AlarmClock 调度、电池优化与自启动跳转通道（TodoNotificationsChannel.kt）。
    todoNotificationsChannel?.dispose()
    todoNotificationsChannel = TodoNotificationsChannel(
      applicationContext,
      flutterEngine.dartExecutor.binaryMessenger,
      activityProvider = { this },
    )
    // 待办本地日历提醒联动：CalendarContract 权限与差量日程同步通道（TodoSystemCalendarChannel.kt）。
    todoSystemCalendarChannel?.dispose()
    todoSystemCalendarChannel = TodoSystemCalendarChannel(
      applicationContext,
      flutterEngine.dartExecutor.binaryMessenger,
      activityProvider = { this },
    )
    // 云端笔记导入：读取网页视图中登录后的 Cookie（含 HttpOnly），只返回给
    // 调用方请求的那个地址。webview_flutter 只提供设置与清除，没有读取接口。
    webCookiesChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, webCookiesChannelName).apply {
      setMethodCallHandler { call, result ->
        when (call.method) {
          "getCookies" -> {
            val url = call.argument<String>("url")
            if (url.isNullOrBlank() || !url.startsWith("https://")) {
              result.error("invalid_url", "Only https URLs are supported.", null)
            } else {
              result.success(CookieManager.getInstance().getCookie(url))
            }
          }
          "flush" -> {
            CookieManager.getInstance().flush()
            result.success(null)
          }
          else -> result.notImplemented()
        }
      }
    }
    backupFileSaverChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, backupFileSaverChannelName).apply {
      setMethodCallHandler { call, result ->
        when (call.method) {
          "saveBackupFile" -> startBackupFileSave(
            sourcePath = call.argument<String>("sourcePath"),
            fileName = call.argument<String>("fileName"),
            mimeType = call.argument<String>("mimeType"),
            result = result,
          )
          else -> result.notImplemented()
        }
      }
    }
    screenWakeChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, screenWakeChannelName).apply {
      setMethodCallHandler { call, result ->
        when (call.method) {
          "setKeepScreenOn" -> {
            val enabled = call.argument<Boolean>("enabled") ?: false
            runOnUiThread {
              if (enabled) {
                window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
              } else {
                window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
              }
            }
            result.success(null)
          }
          else -> result.notImplemented()
        }
      }
    }
    appLifecycleChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, appLifecycleChannelName).apply {
      setMethodCallHandler { call, result ->
        when (call.method) {
          "exitApp" -> {
            result.success(null)
            runOnUiThread { finishAndRemoveTask() }
          }
          else -> result.notImplemented()
        }
      }
    }
    // 统一内存回收双向通道：Dart 侧后台/压力清理触发原生小组件位图缓存回收，
    // 系统 onTrimMemory / onLowMemory 同时反向通知 Dart 侧。
    memoryChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, memoryChannelName).apply {
      setMethodCallHandler { call, result ->
        when (call.method) {
          "trimMemory" -> {
            val level = call.argument<String>("level") ?: "postWork"
            if (level != "postWork") {
              WidgetBitmapCaches.evictAll()
            }
            result.success(null)
          }
          else -> result.notImplemented()
        }
      }
    }
  }

  private fun clearInlineChannels() {
    diagnosticEvents?.dispose()
    diagnosticEvents = null
    configChannel?.setMethodCallHandler(null)
    configChannel = null
    webCookiesChannel?.setMethodCallHandler(null)
    webCookiesChannel = null
    backupFileSaverChannel?.setMethodCallHandler(null)
    backupFileSaverChannel = null
    screenWakeChannel?.setMethodCallHandler(null)
    screenWakeChannel = null
    appLifecycleChannel?.setMethodCallHandler(null)
    appLifecycleChannel = null
    memoryChannel?.setMethodCallHandler(null)
    memoryChannel = null
  }

  @Suppress("DEPRECATION")
  override fun onTrimMemory(level: Int) {
    super.onTrimMemory(level)
    diagnosticEvents?.emit("trimMemory", level)
    if (level >= ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN ||
      level >= ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW
    ) {
      WidgetBitmapCaches.evictAll()
    }
    if (level >= ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW &&
      level != ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN
    ) {
      memoryChannel?.invokeMethod("onMemoryPressure", mapOf("level" to "pressure"))
    }
  }

  override fun onLowMemory() {
    super.onLowMemory()
    diagnosticEvents?.emit("lowMemory")
    WidgetBitmapCaches.evictAll()
    memoryChannel?.invokeMethod("onMemoryPressure", mapOf("level" to "pressure"))
  }

  private fun startBackupFileSave(
    sourcePath: String?,
    fileName: String?,
    mimeType: String?,
    result: MethodChannel.Result,
  ) {
    if (pendingBackupSaveResult != null) {
      result.error("already_active", "Another backup save request is already active.", null)
      return
    }
    if (sourcePath.isNullOrBlank()) {
      result.error("missing_source", "Backup source path is empty.", null)
      return
    }
    val sourceFile = File(sourcePath)
    if (!sourceFile.exists() || !sourceFile.isFile) {
      result.error("missing_source", "Backup source file does not exist.", null)
      return
    }

    val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
      addCategory(Intent.CATEGORY_OPENABLE)
      type = mimeType?.takeIf { it.isNotBlank() } ?: "application/zip"
      putExtra(Intent.EXTRA_TITLE, fileName?.takeIf { it.isNotBlank() } ?: sourceFile.name)
      addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
    }

    pendingBackupSaveResult = result
    pendingBackupSourcePath = sourcePath
    try {
      startActivityForResult(intent, backupFileSaverRequestCode)
    } catch (error: Exception) {
      clearPendingBackupSave()
      result.error("save_unavailable", error.message, null)
    }
  }

  /**
   * Every activity this app starts (plugins' pickers, the camera, share sheets, `startActivity`)
   * ends up here; the app lock uses it to tell such trips apart from the user leaving the app.
   */
  @Deprecated("Deprecated in Java")
  override fun startActivityForResult(intent: Intent, requestCode: Int, options: Bundle?) {
    appLockChannel?.onActivityLaunched()
    diagnosticEvents?.emit("activityLaunch")
    @Suppress("DEPRECATION")
    super.startActivityForResult(intent, requestCode, options)
  }

  override fun onPause() {
    diagnosticEvents?.emit("pause")
    holdHapticChannel?.cancel()
    super.onPause()
  }

  override fun onResume() {
    super.onResume()
    diagnosticEvents?.emit("resume")
    appLockChannel?.onResumed()
  }

  override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
    diagnosticEvents?.emit("activityResult", resultCode)
    if (galleryVideoPicker?.onActivityResult(requestCode, resultCode, data) == true) {
      return
    }
    if (cameraCapture?.onActivityResult(requestCode, resultCode, data) == true) {
      return
    }
    if (localBackupFolderChannel?.onActivityResult(requestCode, resultCode, data) == true) {
      return
    }
    if (requestCode != backupFileSaverRequestCode) {
      super.onActivityResult(requestCode, resultCode, data)
      return
    }

    val result = pendingBackupSaveResult
    val sourcePath = pendingBackupSourcePath
    clearPendingBackupSave()

    if (result == null) {
      return
    }
    if (resultCode != Activity.RESULT_OK) {
      result.success(null)
      return
    }

    val targetUri = data?.data
    if (sourcePath == null || targetUri == null) {
      result.error("missing_target", "Backup save target is missing.", null)
      return
    }

    Thread {
      try {
        copyBackupFileToUri(sourcePath, targetUri)
        runOnUiThread { result.success(targetUri.toString()) }
      } catch (error: Exception) {
        runOnUiThread { result.error("copy_failed", error.message, null) }
      }
    }.start()
  }

  override fun onRequestPermissionsResult(
    requestCode: Int,
    permissions: Array<String>,
    grantResults: IntArray,
  ) {
    diagnosticEvents?.emit("permissionDeniedCount", grantResults.count { it != 0 })
    if (cameraCapture?.onRequestPermissionsResult(requestCode, grantResults) == true) {
      return
    }
    if (todoSystemCalendarChannel?.onRequestPermissionsResult(requestCode, permissions, grantResults) == true) {
      return
    }
    super.onRequestPermissionsResult(requestCode, permissions, grantResults)
  }

  private fun copyBackupFileToUri(sourcePath: String, targetUri: Uri) {
    val outputStream = contentResolver.openOutputStream(targetUri)
      ?: throw IOException("Cannot open backup save target.")
    FileInputStream(File(sourcePath)).use { input ->
      outputStream.use { output ->
        val buffer = ByteArray(64 * 1024)
        while (true) {
          val read = input.read(buffer)
          if (read < 0) {
            break
          }
          output.write(buffer, 0, read)
        }
        output.flush()
      }
    }
  }

  private fun clearPendingBackupSave() {
    pendingBackupSaveResult = null
    pendingBackupSourcePath = null
  }

  override fun onDestroy() {
    galleryVideoPicker?.dispose()
    galleryVideoPicker = null
    cameraCapture?.dispose()
    cameraCapture = null
    shareLauncher?.dispose()
    shareLauncher = null
    longImageSlicer?.dispose()
    longImageSlicer = null
    imageTranscoder?.dispose()
    imageTranscoder = null
    videoTools?.dispose()
    videoTools = null
    appUpdateInstaller?.dispose()
    appUpdateInstaller = null
    lanSyncChannel?.dispose()
    lanSyncChannel = null
    appLockChannel?.dispose()
    appLockChannel = null
    displayCornersChannel?.dispose()
    displayCornersChannel = null
    launchSplashThemeChannel?.dispose()
    launchSplashThemeChannel = null
    recordingServiceChannel?.dispose()
    recordingServiceChannel = null
    diaryAudioPlayerChannel?.dispose()
    diaryAudioPlayerChannel = null
    localBackupFolderChannel?.dispose()
    localBackupFolderChannel = null
    holdHapticChannel?.dispose()
    holdHapticChannel = null
    todoNotificationsChannel?.dispose()
    todoNotificationsChannel = null
    todoSystemCalendarChannel?.dispose()
    todoSystemCalendarChannel = null
    widgetPreviewFactory?.dispose()
    widgetPreviewFactory = null
    clearInlineChannels()
    pendingBackupSaveResult?.success(null)
    clearPendingBackupSave()
    super.onDestroy()
  }

  companion object {
    // Must match FlutterFragment.ARG_DART_ENTRYPOINT_ARGS.
    internal const val ARG_DART_ENTRYPOINT_ARGS = "dart_entrypoint_args"
    // Must match launchBrandMarkEntrypointArg in lib/app/launch_brand_mark.dart.
    internal const val LAUNCH_BRAND_MARK_ARG = "--launch-brand-mark"
    // Must match launchSplashThemeArgPrefix in lib/app/launch_splash_theme.dart.
    internal const val LAUNCH_SPLASH_THEME_ARG_PREFIX = "--launch-splash-theme="

    /**
     * Strips cold-start launch splash arguments (`--launch-brand-mark` and
     * `--launch-splash-theme=...`) from a restored [FlutterFragment]'s arguments bundle while
     * leaving any other Dart entrypoint arguments untouched.
     */
    internal fun stripColdStartLaunchArgs(arguments: Bundle?) {
      val args = arguments?.getStringArrayList(ARG_DART_ENTRYPOINT_ARGS) ?: return
      val filtered = args.filterNot {
        it == LAUNCH_BRAND_MARK_ARG || it.startsWith(LAUNCH_SPLASH_THEME_ARG_PREFIX)
      }
      if (filtered.size == args.size) {
        return
      }
      if (filtered.isEmpty()) {
        arguments.remove(ARG_DART_ENTRYPOINT_ARGS)
      } else {
        arguments.putStringArrayList(ARG_DART_ENTRYPOINT_ARGS, ArrayList(filtered))
      }
    }

    /**
     * Registers a fragment lifecycle callback that cleans cold-start launch arguments from any
     * restored [FlutterFragment] before `onAttach()` runs (and therefore before the engine reads
     * `getDartEntrypointArgs()`).
     */
    internal fun installRestoredFragmentLaunchArgSanitizer(
      fragmentManager: FragmentManager,
      matchesFragment: (Fragment) -> Boolean = { it is FlutterFragment },
    ): FragmentManager.FragmentLifecycleCallbacks {
      val callback = object : FragmentManager.FragmentLifecycleCallbacks() {
        override fun onFragmentPreAttached(
          fm: FragmentManager,
          f: Fragment,
          context: Context,
        ) {
          if (matchesFragment(f)) {
            stripColdStartLaunchArgs(f.arguments)
          }
        }
      }
      fragmentManager.registerFragmentLifecycleCallbacks(callback, false)
      return callback
    }

    internal fun sanitizeRestoredFlutterFragments(
      fragmentManager: FragmentManager,
      matchesFragment: (Fragment) -> Boolean = { it is FlutterFragment },
    ) {
      fragmentManager.fragments.forEach { fragment ->
        if (matchesFragment(fragment)) {
          stripColdStartLaunchArgs(fragment.arguments)
        }
      }
    }
  }
}
