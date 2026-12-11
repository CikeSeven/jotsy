package com.jotsy.diary.widgets

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import androidx.annotation.Keep
import com.dexterous.flutterlocalnotifications.FlutterLocalNotificationsPlugin
import com.jotsy.diary.TodoNotificationsChannel
import com.jotsy.diary.TodoSystemCalendarChannel
import es.antonborri.home_widget.HomeWidgetPlugin
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.pathprovider.PathProviderPlugin
import io.flutter.plugins.sharedpreferences.SharedPreferencesPlugin
import io.flutter.view.FlutterCallbackInformation
import java.util.ArrayDeque

/**
 * 接收桌面小组件操作广播（`jotsy://widget-action/...`），经精简无头引擎交给 Dart 处理。
 *
 * 与 `TodoBackgroundActionCoordinator` 保持一致：不自动注册全部 26 个插件，仅挂载小组件写库、
 * 刷新快照与待办/打卡提醒对账实际需要的通道（含 [TodoNotificationsChannel] 与
 * [TodoSystemCalendarChannel]），避免冷后台打卡触发 `MissingPluginException` 而漏同步提醒。
 */
@Keep
class WidgetBackgroundActionReceiver : BroadcastReceiver() {
  override fun onReceive(context: Context, intent: Intent) {
    val uri = intent.data?.toString()
    if (uri.isNullOrBlank()) return
    val pendingResult = goAsync()
    WidgetBackgroundActionCoordinator.dispatch(context.applicationContext, uri, pendingResult)
  }
}

object WidgetBackgroundActionCoordinator : MethodChannel.MethodCallHandler {
  private const val CHANNEL_NAME = "home_widget/background"
  private const val FINISH_TIMEOUT_MS = 15_000L

  private val lock = Any()
  private val mainHandler = Handler(Looper.getMainLooper())
  private val queuedUris = ArrayDeque<String>()
  private val pendingResults = ArrayList<BroadcastReceiver.PendingResult>()

  private var engine: FlutterEngine? = null
  private var backgroundChannel: MethodChannel? = null
  private var notificationsChannel: TodoNotificationsChannel? = null
  private var calendarChannel: TodoSystemCalendarChannel? = null
  private var engineReady = false
  private var inFlight = false
  private var timeoutRunnable: Runnable? = null

  fun dispatch(
    context: Context,
    uri: String,
    pendingResult: BroadcastReceiver.PendingResult,
  ) {
    val appContext = context.applicationContext
    prepareHandle(appContext)
    val shouldStartEngine: Boolean
    val shouldDrainNow: Boolean
    synchronized(lock) {
      queuedUris.addLast(uri)
      pendingResults.add(pendingResult)
      scheduleSafetyTimeoutLocked()
      shouldStartEngine = engine == null
      shouldDrainNow = engineReady && !inFlight
    }
    if (shouldStartEngine) {
      mainHandler.post { startEngine(appContext) }
    } else if (shouldDrainNow) {
      mainHandler.post { drainNext(appContext) }
    }
  }

  private fun startEngine(context: Context) {
    val dispatcherHandle = HomeWidgetPlugin.getDispatcherHandle(context)
    if (dispatcherHandle == 0L) {
      finishAll()
      return
    }
    var created: FlutterEngine? = null
    try {
      val loader = FlutterInjector.instance().flutterLoader()
      loader.startInitialization(context)
      loader.ensureInitializationComplete(context, null)
      val callbackInfo = FlutterCallbackInformation.lookupCallbackInformation(dispatcherHandle)
      if (callbackInfo == null) {
        finishAll()
        return
      }
      // 仅注册小组件后台写库、快照与提醒对账所需插件与通道（同 TodoBackgroundActionCoordinator）。
      val newEngine = FlutterEngine(context, null, false)
      created = newEngine
      newEngine.plugins.add(PathProviderPlugin())
      newEngine.plugins.add(SharedPreferencesPlugin())
      newEngine.plugins.add(HomeWidgetPlugin())
      newEngine.plugins.add(FlutterLocalNotificationsPlugin())
      val messenger = newEngine.dartExecutor.binaryMessenger
      val bgChannel = MethodChannel(messenger, CHANNEL_NAME).apply {
        setMethodCallHandler(this@WidgetBackgroundActionCoordinator)
      }
      val notifChannel =
        TodoNotificationsChannel(
          context = context,
          messenger = messenger,
          activityProvider = { null },
        )
      val calChannel =
        TodoSystemCalendarChannel(
          context = context,
          messenger = messenger,
          activityProvider = { null },
        )
      synchronized(lock) {
        engine = newEngine
        backgroundChannel = bgChannel
        notificationsChannel = notifChannel
        calendarChannel = calChannel
        engineReady = false
      }
      newEngine.dartExecutor.executeDartCallback(
        DartExecutor.DartCallback(context.assets, loader.findAppBundlePath(), callbackInfo),
      )
    } catch (_: Throwable) {
      val notStored = synchronized(lock) { engine !== created }
      if (notStored) runCatching { created?.destroy() }
      finishAll()
    }
  }

  override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
    if (call.method == "HomeWidget.backgroundInitialized") {
      val appContext =
        synchronized(lock) {
          engineReady = true
          engine
        }
      result.success(null)
      if (appContext != null) {
        drainNext(null)
      }
    } else {
      result.notImplemented()
    }
  }

  private fun drainNext(context: Context?) {
    val nextUri: String?
    val channel: MethodChannel?
    synchronized(lock) {
      if (!engineReady || inFlight) return
      nextUri = queuedUris.pollFirst()
      if (nextUri == null) {
        finishIdleLocked()
        return
      }
      inFlight = true
      channel = backgroundChannel
    }
    val callbackHandle =
      context?.let { HomeWidgetPlugin.getHandle(it) }
        ?: lastCallbackHandle
    if (channel == null || callbackHandle == 0L) {
      finishAll()
      return
    }
    channel.invokeMethod(
      "",
      listOf(callbackHandle, nextUri),
      object : MethodChannel.Result {
        override fun success(value: Any?) = onOneFinished()
        override fun error(code: String, message: String?, details: Any?) = onOneFinished()
        override fun notImplemented() = onOneFinished()
      },
    )
  }

  @Volatile private var lastCallbackHandle: Long = 0L

  internal fun prepareHandle(context: Context) {
    lastCallbackHandle = HomeWidgetPlugin.getHandle(context)
  }

  private fun onOneFinished() {
    val hasMore: Boolean
    synchronized(lock) {
      inFlight = false
      hasMore = queuedUris.isNotEmpty()
      if (!hasMore) {
        finishIdleLocked()
        return
      }
    }
    if (hasMore) {
      mainHandler.post { drainNext(null) }
    }
  }

  private fun scheduleSafetyTimeoutLocked() {
    timeoutRunnable?.let { mainHandler.removeCallbacks(it) }
    val runnable = Runnable { finishAll() }
    timeoutRunnable = runnable
    mainHandler.postDelayed(runnable, FINISH_TIMEOUT_MS)
  }

  private fun cancelSafetyTimeoutLocked() {
    timeoutRunnable?.let { mainHandler.removeCallbacks(it) }
    timeoutRunnable = null
  }

  private fun finishIdleLocked() {
    cancelSafetyTimeoutLocked()
    val results = ArrayList(pendingResults)
    pendingResults.clear()
    mainHandler.post {
      for (r in results) runCatching { r.finish() }
      destroyEngineIfIdle()
    }
  }

  private fun finishAll() {
    val results: List<BroadcastReceiver.PendingResult>
    synchronized(lock) {
      queuedUris.clear()
      inFlight = false
      cancelSafetyTimeoutLocked()
      results = ArrayList(pendingResults)
      pendingResults.clear()
    }
    for (r in results) runCatching { r.finish() }
    mainHandler.post { destroyEngineIfIdle() }
  }

  private fun destroyEngineIfIdle() {
    val engineToDestroy: FlutterEngine?
    val bgToClear: MethodChannel?
    val notifToDispose: TodoNotificationsChannel?
    val calToDispose: TodoSystemCalendarChannel?
    synchronized(lock) {
      if (queuedUris.isNotEmpty() || pendingResults.isNotEmpty() || inFlight) return
      engineToDestroy = engine
      bgToClear = backgroundChannel
      notifToDispose = notificationsChannel
      calToDispose = calendarChannel
      engine = null
      backgroundChannel = null
      notificationsChannel = null
      calendarChannel = null
      engineReady = false
    }
    bgToClear?.setMethodCallHandler(null)
    notifToDispose?.dispose()
    calToDispose?.dispose()
    runCatching { engineToDestroy?.destroy() }
  }
}
