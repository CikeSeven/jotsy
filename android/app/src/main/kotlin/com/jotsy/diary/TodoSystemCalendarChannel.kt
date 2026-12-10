package com.jotsy.diary

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import androidx.core.app.ActivityCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * MethodChannel `com.jotsy.diary/system_calendar` for Android.
 *
 * All [android.content.ContentResolver] I/O runs on a single background executor so UI frames
 * never stall while listing calendars or reconciling events. Runtime permissions are requested
 * via the foreground [Activity] and resolved through [onRequestPermissionsResult].
 */
class TodoSystemCalendarChannel(
  private val context: Context,
  messenger: BinaryMessenger,
  private val activityProvider: () -> Activity?,
) : MethodChannel.MethodCallHandler {
  private val channel = MethodChannel(messenger, CHANNEL_NAME)
  private val mainHandler = Handler(Looper.getMainLooper())
  private val executor: ExecutorService = Executors.newSingleThreadExecutor()
  private var pendingPermissionResult: MethodChannel.Result? = null
  @Volatile private var disposed = false

  init {
    channel.setMethodCallHandler(this)
  }

  fun dispose() {
    disposed = true
    channel.setMethodCallHandler(null)
    val pending = pendingPermissionResult
    pendingPermissionResult = null
    pending?.success("denied")
    executor.shutdownNow()
  }

  fun onRequestPermissionsResult(
    requestCode: Int,
    permissions: Array<String>,
    grantResults: IntArray,
  ): Boolean {
    if (requestCode != PERMISSION_REQUEST_CODE) return false
    val result = pendingPermissionResult
    pendingPermissionResult = null
    if (result == null) return true

    // Interrupted / cancelled system dialog (empty arrays per Android contract): never treat as
    // permanently denied.
    if (permissions.isEmpty() || grantResults.isEmpty()) {
      result.success(currentPermissionStatus())
      return true
    }

    val readGrantedInResult = permissions.indices.any { index ->
      permissions[index] == Manifest.permission.READ_CALENDAR &&
        grantResults.getOrNull(index) == PackageManager.PERMISSION_GRANTED
    }
    val writeGrantedInResult = permissions.indices.any { index ->
      permissions[index] == Manifest.permission.WRITE_CALENDAR &&
        grantResults.getOrNull(index) == PackageManager.PERMISSION_GRANTED
    }
    val blockedByAppOps = TodoSystemCalendarManager.isBlockedByAppOps(context)
    val granted = TodoSystemCalendarManager.hasPermissions(context) ||
      (readGrantedInResult && writeGrantedInResult && !blockedByAppOps)
    if (granted) {
      result.success("granted")
      return true
    }
    if (blockedByAppOps) {
      result.success("permanentlyDenied")
      return true
    }
    result.success(deniedStatusAfterRequest())
    return true
  }

  override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
    when (call.method) {
      "checkPermission" -> {
        result.success(currentPermissionStatus())
      }
      "requestPermission" -> {
        requestCalendarPermissions(result)
      }
      "openCalendarSettings" -> {
        result.success(openAppSettings())
      }
      "listWritableCalendars" -> {
        runAsync(result) {
          TodoSystemCalendarManager.listWritableCalendars(context).map { it.toMethodMap() }
        }
      }
      "createAppCalendar" -> {
        val displayName = call.argument<String>("displayName") ?: "Jotsy"
        val colorValue = call.argument<Number>("colorValue")?.toInt() ?: DEFAULT_CALENDAR_COLOR
        runAsync(result) {
          TodoSystemCalendarManager.createAppCalendar(context, displayName, colorValue)?.toMethodMap()
        }
      }
      "getSyncedKeys" -> {
        runAsync(result) {
          TodoSystemCalendarStore.loadRecords(context).keys.toList()
        }
      }
      "reconcileEvents" -> {
        val preferredCalendarId = call.argument<String>("preferredCalendarId")?.toLongOrNull()
        val appCalendarName = call.argument<String>("appCalendarName") ?: "Jotsy"
        val appCalendarColor = call.argument<Number>("appCalendarColor")?.toInt() ?: DEFAULT_CALENDAR_COLOR
        val allowCreateFallback = call.argument<Boolean>("allowCreateFallbackCalendar") ?: true
        val rawEvents = call.argument<List<*>>("events").orEmpty()
        val events = rawEvents.mapNotNull { IncomingCalendarEvent.fromMethodMap(it as? Map<*, *>) }
        runAsync(result) {
          TodoSystemCalendarManager.reconcile(
            context = context,
            events = events,
            preferredCalendarId = preferredCalendarId,
            appCalendarName = appCalendarName,
            appCalendarColor = appCalendarColor,
            allowCreateFallbackCalendar = allowCreateFallback,
          )
        }
      }
      "clearAllManagedEvents" -> {
        runAsync(result) {
          TodoSystemCalendarManager.clearAllManagedEvents(context)
        }
      }
      "cancelOccurrence" -> {
        val todoId = call.argument<String>("todoId") ?: ""
        val occurrence = call.argument<String>("occurrence")
        runAsync(result) {
          TodoSystemCalendarManager.cancelOccurrenceIfPermitted(context, todoId, occurrence)
          null
        }
      }
      else -> result.notImplemented()
    }
  }

  private fun currentPermissionStatus(): String {
    if (TodoSystemCalendarManager.hasPermissions(context)) return "granted"
    // Runtime permission is granted yet OEM AppOps (e.g. Xiaomi MIUI / HyperOS blank-pass or
    // silent write revocation) blocks calendar access: re-requesting via ActivityCompat is a no-op,
    // so guide directly to App Settings.
    if (TodoSystemCalendarManager.isBlockedByAppOps(context)) return "permanentlyDenied"
    // Return "denied" (not preemptively "permanentlyDenied") so Android 11+ / MIUI / vivo
    // "Ask every time" or dismissed first-time prompts still get a real system dialog when the
    // user taps Enable; if truly permanently denied, requestPermissions resolves in ~10ms with
    // "permanentlyDenied" and offers/opens App Settings immediately.
    return "denied"
  }

  private fun deniedStatusAfterRequest(): String {
    val activity = activityProvider() ?: return "denied"
    val canAskAgain =
      ActivityCompat.shouldShowRequestPermissionRationale(activity, Manifest.permission.READ_CALENDAR) ||
        ActivityCompat.shouldShowRequestPermissionRationale(activity, Manifest.permission.WRITE_CALENDAR)
    return if (!canAskAgain && TodoSystemCalendarStore.wasPermissionRequested(context)) {
      "permanentlyDenied"
    } else {
      "denied"
    }
  }

  private fun requestCalendarPermissions(result: MethodChannel.Result) {
    if (TodoSystemCalendarManager.hasPermissions(context)) {
      result.success("granted")
      return
    }
    if (TodoSystemCalendarManager.isBlockedByAppOps(context)) {
      result.success("permanentlyDenied")
      return
    }
    val activity = activityProvider()
    if (activity == null) {
      result.success("denied")
      return
    }
    if (pendingPermissionResult != null) {
      result.error("already_active", "Another calendar permission request is active.", null)
      return
    }
    pendingPermissionResult = result
    TodoSystemCalendarStore.markPermissionRequested(context)
    try {
      ActivityCompat.requestPermissions(
        activity,
        arrayOf(Manifest.permission.READ_CALENDAR, Manifest.permission.WRITE_CALENDAR),
        PERMISSION_REQUEST_CODE,
      )
    } catch (error: Exception) {
      pendingPermissionResult = null
      result.error("permission_request_failed", error.message, null)
    }
  }

  private fun openAppSettings(): Boolean {
    val intent = TodoNotificationsChannel.appDetailsIntent(context)
    val activity = activityProvider()
    return try {
      if (activity != null) {
        activity.startActivity(intent)
      } else {
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        context.startActivity(intent)
      }
      true
    } catch (_: Exception) {
      false
    }
  }

  private fun runAsync(result: MethodChannel.Result, block: () -> Any?) {
    if (disposed) {
      result.error("disposed", "System calendar channel was disposed.", null)
      return
    }
    executor.execute {
      try {
        val value = block()
        mainHandler.post {
          if (!disposed) result.success(value)
        }
      } catch (error: SecurityException) {
        mainHandler.post {
          if (!disposed) result.error("permission_denied", error.message, null)
        }
      } catch (error: IllegalStateException) {
        val code = if (error.message == "no_writable_calendar") {
          "no_writable_calendar"
        } else {
          "calendar_error"
        }
        mainHandler.post {
          if (!disposed) result.error(code, error.message, null)
        }
      } catch (error: Exception) {
        mainHandler.post {
          if (!disposed) result.error("calendar_error", error.message, null)
        }
      }
    }
  }

  companion object {
    const val CHANNEL_NAME = "com.jotsy.diary/system_calendar"
    const val PERMISSION_REQUEST_CODE = 7631
    private const val DEFAULT_CALENDAR_COLOR = 0xFF1E6586.toInt()
  }
}
