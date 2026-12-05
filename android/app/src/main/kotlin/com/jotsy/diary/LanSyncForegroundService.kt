package com.jotsy.diary

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat

/**
 * Keeps the Jotsy process unfrozen and its LAN sync sockets reachable while the app is in the
 * background on Android (docs/lan_sync.md §9).
 *
 * Uses `foregroundServiceType="connectedDevice"` backed by `CHANGE_WIFI_MULTICAST_STATE`, which
 * avoids Android 15+'s 6-hour `dataSync` cumulative foreground-service timeout and requires no
 * dangerous runtime permissions.
 *
 * Only runs when the user has paired at least one device and "Background sync" is enabled. Stops
 * immediately when disabled, all peers are unpaired, or the user swipes the task away from recents
 * ([onTaskRemoved]). Never restarts itself ([START_NOT_STICKY]), and guards against `null` intents
 * so Android 14+ never crashes on service recreation.
 */
class LanSyncForegroundService : Service() {
  override fun onBind(intent: Intent?): IBinder? = null

  override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
    if (intent == null) {
      isRunning = false
      stopSelf()
      return START_NOT_STICKY
    }
    val notice = LanSyncServiceNoticeData.fromIntent(intent)
    val notification = notice.build(this)
    try {
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
        startForeground(
          NOTIFICATION_ID,
          notification,
          ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE,
        )
      } else {
        startForeground(NOTIFICATION_ID, notification)
      }
      isRunning = true
    } catch (_: Exception) {
      // Android 12+ / 14+ may reject starting a foreground service under restricted states;
      // fail safely without crashing so foreground sync still works normally.
      isRunning = false
      stopSelf()
    }
    return START_NOT_STICKY
  }

  // Swiping the app away from recents destroys the Flutter engine: remove the notification too.
  override fun onTaskRemoved(rootIntent: Intent?) {
    isRunning = false
    stopSelf()
  }

  override fun onDestroy() {
    isRunning = false
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
      stopForeground(STOP_FOREGROUND_REMOVE)
    } else {
      @Suppress("DEPRECATION")
      stopForeground(true)
    }
    super.onDestroy()
  }

  companion object {
    const val NOTIFICATION_ID = 7252
    const val CHANNEL_ID = "lan_sync_background"

    /** Reflects whether [startForeground] actually succeeded and the service has not stopped. */
    @Volatile
    var isRunning: Boolean = false
      internal set
  }
}

/**
 * Notification texts pushed from Dart so the notification matches Jotsy's in-app language.
 */
internal data class LanSyncServiceNoticeData(
  val channelName: String,
  val title: String,
  val text: String,
) {
  fun putInto(intent: Intent): Intent = intent
    .putExtra(EXTRA_CHANNEL, channelName)
    .putExtra(EXTRA_TITLE, title)
    .putExtra(EXTRA_TEXT, text)

  fun build(context: Context): Notification {
    val manager = context.getSystemService(NotificationManager::class.java)
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
      manager?.createNotificationChannel(
        NotificationChannel(
          LanSyncForegroundService.CHANNEL_ID,
          channelName,
          NotificationManager.IMPORTANCE_LOW,
        ).apply {
          setShowBadge(false)
          setSound(null, null)
          enableVibration(false)
        },
      )
    }
    val builder = NotificationCompat.Builder(context, LanSyncForegroundService.CHANNEL_ID)
      .setSmallIcon(R.drawable.ic_stat_lan_sync)
      .setContentTitle(title)
      .setContentText(text)
      .setOngoing(true)
      .setSilent(true)
      .setOnlyAlertOnce(true)
      .setShowWhen(false)
      .setCategory(NotificationCompat.CATEGORY_SERVICE)
      .setPriority(NotificationCompat.PRIORITY_LOW)
      .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
      .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
    openAppIntent(context)?.let { builder.setContentIntent(it) }
    return builder.build()
  }

  private fun openAppIntent(context: Context): PendingIntent? {
    val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
      ?: return null
    launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
    return PendingIntent.getActivity(
      context,
      REQUEST_CODE,
      launch,
      PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )
  }

  companion object {
    private const val REQUEST_CODE = 7252
    private const val EXTRA_CHANNEL = "channelName"
    private const val EXTRA_TITLE = "title"
    private const val EXTRA_TEXT = "text"

    private const val DEFAULT_CHANNEL = "LAN sync"
    private const val DEFAULT_TITLE = "LAN sync active"
    private const val DEFAULT_TEXT = "Keeping devices connected in the background"

    fun fromIntent(intent: Intent?): LanSyncServiceNoticeData = LanSyncServiceNoticeData(
      channelName = intent?.getStringExtra(EXTRA_CHANNEL)?.ifBlank { null } ?: DEFAULT_CHANNEL,
      title = intent?.getStringExtra(EXTRA_TITLE)?.ifBlank { null } ?: DEFAULT_TITLE,
      text = intent?.getStringExtra(EXTRA_TEXT)?.ifBlank { null } ?: DEFAULT_TEXT,
    )

    fun fromArguments(arguments: Any?): LanSyncServiceNoticeData {
      val map = arguments as? Map<*, *>
      return LanSyncServiceNoticeData(
        channelName = (map?.get("channelName") as? String)?.ifBlank { null } ?: DEFAULT_CHANNEL,
        title = (map?.get("title") as? String)?.ifBlank { null } ?: DEFAULT_TITLE,
        text = (map?.get("text") as? String)?.ifBlank { null } ?: DEFAULT_TEXT,
      )
    }
  }
}
