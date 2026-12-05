package com.jotsy.diary

import android.annotation.SuppressLint
import android.app.Activity
import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Native support for LAN sync on Android (docs/lan_sync.md §3, §5.1, §9).
 *
 * - `acquireMulticastLock` / `releaseMulticastLock`: lets UDP broadcast/multicast discovery packets
 *   reach Dart instead of being filtered by the Wi-Fi driver.
 * - `deviceName`: user-editable device name (`Settings.Global.DEVICE_NAME`, API 25+), falling back
 *   to `Build.MODEL`.
 * - `noBackupDirectory`: `Context.noBackupFilesDir`, excluded from Auto Backup & migration.
 * - `setBackgroundKeepAlive` / `updateBackgroundNotice`: manages [LanSyncForegroundService]
 *   (`connectedDevice`) so backgrounded Jotsy stays unfrozen and reachable on the LAN.
 * - `setTransferActive`: holds a low-latency `WifiLock` and time-bounded partial `WakeLock` ONLY
 *   while an active sync session is running so screen-off / Wi-Fi power-save never drops transfers.
 * - `isIgnoringBatteryOptimizations` / `requestIgnoreBatteryOptimizations` / `openAutoStartSettings`:
 *   guides Android / OEM users to exempt Jotsy from aggressive background killers.
 * - Native → Dart pushes: `onNetworkChanged` (via [ConnectivityManager.NetworkCallback]) and
 *   `onSystemWake` (via screen-on / Doze-exit broadcasts).
 */
class LanSyncChannel(
  private val activity: Activity,
  messenger: BinaryMessenger,
) {
  private val context: Context = activity.applicationContext
  private val channel = MethodChannel(messenger, CHANNEL_NAME)
  private val mainHandler = Handler(Looper.getMainLooper())
  private var multicastLock: WifiManager.MulticastLock? = null
  private var wifiLock: WifiManager.WifiLock? = null
  private var wakeLock: PowerManager.WakeLock? = null
  private var serviceRequested = false
  private var disposed = false

  private var networkCallback: ConnectivityManager.NetworkCallback? = null
  private var wakeReceiver: BroadcastReceiver? = null
  private var seenInitialNetwork = false
  private var lastLinkAddresses: Set<String> = emptySet()

  init {
    channel.setMethodCallHandler { call, result ->
      when (call.method) {
        "acquireMulticastLock" -> result.success(acquireMulticastLock())
        "releaseMulticastLock" -> {
          releaseMulticastLock()
          result.success(null)
        }
        "deviceName" -> result.success(deviceName())
        "noBackupDirectory" -> result.success(context.noBackupFilesDir.absolutePath)
        "setBackgroundKeepAlive" -> {
          val args = call.arguments as? Map<*, *>
          val enabled = args?.get("enabled") as? Boolean ?: false
          result.success(
            if (enabled) {
              startOrUpdateBackgroundService(LanSyncServiceNoticeData.fromArguments(args))
            } else {
              stopBackgroundService()
              true
            },
          )
        }
        "updateBackgroundNotice" -> {
          updateBackgroundNotice(LanSyncServiceNoticeData.fromArguments(call.arguments))
          result.success(null)
        }
        "setTransferActive" -> {
          val args = call.arguments as? Map<*, *>
          val active = args?.get("active") as? Boolean ?: false
          setTransferActive(active)
          result.success(null)
        }
        "isIgnoringBatteryOptimizations" -> {
          result.success(TodoReminderManager.isIgnoringBatteryOptimizations(context))
        }
        "requestIgnoreBatteryOptimizations" -> {
          result.success(requestIgnoreBatteryOptimizations())
        }
        "openAutoStartSettings" -> {
          result.success(OemBackgroundSettings.openAutoStartOrAppSettings(context, activity))
        }
        else -> result.notImplemented()
      }
    }
    registerNetworkCallback()
    registerWakeReceiver()
  }

  fun dispose() {
    disposed = true
    unregisterNetworkCallback()
    unregisterWakeReceiver()
    stopBackgroundService()
    setTransferActive(false)
    releaseMulticastLock()
    channel.setMethodCallHandler(null)
  }

  private fun startOrUpdateBackgroundService(notice: LanSyncServiceNoticeData): Boolean {
    if (disposed) return false
    if (LanSyncForegroundService.isRunning) {
      serviceRequested = true
      updateBackgroundNotice(notice)
      return true
    }
    val intent = notice.putInto(Intent(activity, LanSyncForegroundService::class.java))
    return try {
      ContextCompat.startForegroundService(activity, intent)
      serviceRequested = true
      true
    } catch (_: Exception) {
      // ForegroundServiceStartNotAllowedException on Android 12+ when already backgrounded;
      // Dart retries on next foreground resume.
      serviceRequested = false
      false
    }
  }

  private fun updateBackgroundNotice(notice: LanSyncServiceNoticeData) {
    if (!LanSyncForegroundService.isRunning || disposed) return
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
      ContextCompat.checkSelfPermission(context, android.Manifest.permission.POST_NOTIFICATIONS) !=
      PackageManager.PERMISSION_GRANTED
    ) {
      return
    }
    try {
      context.getSystemService(NotificationManager::class.java)
        ?.notify(LanSyncForegroundService.NOTIFICATION_ID, notice.build(context))
    } catch (_: RuntimeException) {
      // Ignore notification update errors on restricted OEM builds.
    }
  }

  private fun stopBackgroundService() {
    if (!serviceRequested && !LanSyncForegroundService.isRunning) return
    serviceRequested = false
    try {
      context.stopService(Intent(context, LanSyncForegroundService::class.java))
    } catch (_: RuntimeException) {
      // Already stopped.
    }
  }

  @SuppressLint("WakelockTimeout")
  private fun setTransferActive(active: Boolean) {
    if (active) {
      acquireWifiLock()
      acquireWakeLock()
    } else {
      releaseWakeLock()
      releaseWifiLock()
    }
  }

  private fun acquireMulticastLock(): Boolean {
    return try {
      val lock = multicastLock ?: run {
        val wifi = context.getSystemService(Context.WIFI_SERVICE) as? WifiManager
          ?: return false
        wifi.createMulticastLock("jotsy-lan-sync").apply { setReferenceCounted(false) }
          .also { multicastLock = it }
      }
      if (!lock.isHeld) {
        lock.acquire()
      }
      true
    } catch (_: SecurityException) {
      false
    } catch (_: RuntimeException) {
      false
    }
  }

  private fun releaseMulticastLock() {
    try {
      multicastLock?.let { if (it.isHeld) it.release() }
    } catch (_: RuntimeException) {
      // Already released by the system.
    }
  }

  @Suppress("DEPRECATION")
  private fun acquireWifiLock() {
    try {
      val lock = wifiLock ?: run {
        val wifi = context.getSystemService(Context.WIFI_SERVICE) as? WifiManager
          ?: return
        // WIFI_MODE_FULL_LOW_LATENCY (API 29+) only keeps Wi-Fi active while screen-on and
        // foreground. WIFI_MODE_FULL_HIGH_PERF still prevents Wi-Fi sleep while screen-off on
        // API 24–33; on API 34+ the platform no longer honors HIGH_PERF for screen-off, so fall
        // back to LOW_LATENCY and rely on connectedDevice FGS + battery exemption + TCP keepalive.
        val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
          WifiManager.WIFI_MODE_FULL_LOW_LATENCY
        } else {
          WifiManager.WIFI_MODE_FULL_HIGH_PERF
        }
        wifi.createWifiLock(mode, "jotsy-lan-sync-transfer").apply { setReferenceCounted(false) }
          .also { wifiLock = it }
      }
      if (!lock.isHeld) {
        lock.acquire()
      }
    } catch (_: RuntimeException) {
      // Best-effort only.
    }
  }

  private fun releaseWifiLock() {
    try {
      wifiLock?.let { if (it.isHeld) it.release() }
    } catch (_: RuntimeException) {
      // Already released.
    }
  }

  private fun acquireWakeLock() {
    try {
      val lock = wakeLock ?: run {
        val power = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
          ?: return
        power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "jotsy:lan-sync-transfer")
          .apply { setReferenceCounted(false) }
          .also { wakeLock = it }
      }
      // Bounded safety timeout (10 minutes) guarantees the CPU wake lock can never leak forever.
      lock.acquire(TRANSFER_WAKELOCK_TIMEOUT_MS)
    } catch (_: SecurityException) {
      // Best-effort only.
    } catch (_: RuntimeException) {
      // Best-effort only.
    }
  }

  private fun releaseWakeLock() {
    try {
      wakeLock?.let { if (it.isHeld) it.release() }
    } catch (_: RuntimeException) {
      // Already released or timed out.
    }
  }

  private fun registerNetworkCallback() {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return
    val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
      ?: return
    val callback = object : ConnectivityManager.NetworkCallback() {
      override fun onAvailable(network: Network) {
        if (!seenInitialNetwork) {
          seenInitialNetwork = true
          return
        }
        notifyDart("onNetworkChanged")
      }

      override fun onLinkPropertiesChanged(network: Network, linkProperties: LinkProperties) {
        val addresses = linkProperties.linkAddresses
          .mapNotNull { it.address?.hostAddress }
          .toSet()
        if (lastLinkAddresses.isEmpty()) {
          lastLinkAddresses = addresses
          return
        }
        if (addresses != lastLinkAddresses) {
          lastLinkAddresses = addresses
          notifyDart("onNetworkChanged")
        }
      }

      override fun onLost(network: Network) {
        lastLinkAddresses = emptySet()
        notifyDart("onNetworkChanged")
      }
    }
    try {
      cm.registerDefaultNetworkCallback(callback)
      networkCallback = callback
    } catch (_: SecurityException) {
      // ACCESS_NETWORK_STATE missing on unusual devices.
    } catch (_: RuntimeException) {
      // System rejected callback registration (e.g. too many callbacks).
    }
  }

  private fun unregisterNetworkCallback() {
    val callback = networkCallback ?: return
    networkCallback = null
    try {
      val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
      cm?.unregisterNetworkCallback(callback)
    } catch (_: RuntimeException) {
      // Already unregistered.
    }
  }

  private fun registerWakeReceiver() {
    val filter = IntentFilter(Intent.ACTION_SCREEN_ON)
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
      filter.addAction(PowerManager.ACTION_DEVICE_IDLE_MODE_CHANGED)
    }
    val receiver = object : BroadcastReceiver() {
      override fun onReceive(ctx: Context?, intent: Intent?) {
        when (intent?.action) {
          Intent.ACTION_SCREEN_ON -> notifyDart("onSystemWake")
          PowerManager.ACTION_DEVICE_IDLE_MODE_CHANGED -> {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
              val power = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
              if (power != null && !power.isDeviceIdleMode) {
                notifyDart("onSystemWake")
              }
            }
          }
        }
      }
    }
    try {
      // On API 33+, RECEIVER_NOT_EXPORTED still receives protected system broadcasts
      // (ACTION_SCREEN_ON / ACTION_DEVICE_IDLE_MODE_CHANGED) while blocking third-party
      // spoofing. On API < 33, ContextCompat.RECEIVER_NOT_EXPORTED attaches a synthetic
      // app-private permission that drops system broadcasts, so call registerReceiver directly.
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
        context.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
      } else {
        @Suppress("UnspecifiedRegisterReceiverFlag")
        context.registerReceiver(receiver, filter)
      }
      wakeReceiver = receiver
    } catch (_: RuntimeException) {
      // Best-effort only.
    }
  }

  private fun unregisterWakeReceiver() {
    val receiver = wakeReceiver ?: return
    wakeReceiver = null
    try {
      context.unregisterReceiver(receiver)
    } catch (_: RuntimeException) {
      // Already unregistered.
    }
  }

  private fun notifyDart(method: String) {
    if (disposed) return
    mainHandler.post {
      if (!disposed) {
        try {
          channel.invokeMethod(method, null)
        } catch (_: RuntimeException) {
          // Engine already detached.
        }
      }
    }
  }

  private fun requestIgnoreBatteryOptimizations(): Boolean {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
    val directIntent = Intent(
      Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
      Uri.parse("package:${context.packageName}"),
    )
    if (launchSettingsIntent(directIntent)) return true
    val listIntent = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
    if (launchSettingsIntent(listIntent)) return true
    return launchSettingsIntent(TodoNotificationsChannel.appDetailsIntent(context))
  }

  private fun launchSettingsIntent(intent: Intent): Boolean {
    return try {
      activity.startActivity(intent)
      true
    } catch (_: Exception) {
      false
    }
  }

  private fun deviceName(): String {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N_MR1) {
      val name = try {
        Settings.Global.getString(context.contentResolver, Settings.Global.DEVICE_NAME)
      } catch (_: RuntimeException) {
        null
      }
      if (!name.isNullOrBlank()) {
        return name.trim()
      }
    }
    return Build.MODEL ?: "Android"
  }

  companion object {
    const val CHANNEL_NAME = "com.jotsy.diary/lan_sync"
    private const val TRANSFER_WAKELOCK_TIMEOUT_MS = 10L * 60L * 1000L
  }
}
