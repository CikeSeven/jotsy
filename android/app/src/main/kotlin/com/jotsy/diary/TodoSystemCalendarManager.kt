package com.jotsy.diary

import android.Manifest
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.pm.PackageManager
import android.database.Cursor
import android.net.Uri
import android.provider.CalendarContract
import android.util.Log
import androidx.core.content.ContextCompat
import java.util.TimeZone

/**
 * Writable calendar metadata discovered from Android's [CalendarContract.Calendars].
 */
data class SystemCalendarAccountInfo(
  val id: Long,
  val name: String,
  val accountName: String,
  val accountType: String,
  val colorValue: Int?,
  val isPrimary: Boolean,
  val visible: Boolean,
  val syncEvents: Boolean,
  val isLocal: Boolean,
  val isAppOwned: Boolean,
  val preferredReminderMethod: Int,
) {
  fun toMethodMap(): Map<String, Any?> = mapOf(
    "id" to id.toString(),
    "name" to name,
    "accountName" to accountName,
    "accountType" to accountType,
    "colorValue" to colorValue,
    "isPrimary" to isPrimary,
    "isLocal" to isLocal,
    "isAppOwned" to isAppOwned,
  )
}

/**
 * Incoming planned event payload from Dart.
 */
data class IncomingCalendarEvent(
  val syncKey: String,
  val todoId: String,
  val occurrence: String,
  val title: String,
  val notes: String,
  val startAtMillis: Long,
  val endAtMillis: Long,
  val alarmOffsetsMinutes: List<Int>,
  val fingerprint: String,
) {
  companion object {
    fun fromMethodMap(raw: Map<*, *>?): IncomingCalendarEvent? {
      if (raw == null) return null
      val syncKey = (raw["syncKey"] as? String)?.trim() ?: return null
      val todoId = (raw["todoId"] as? String)?.trim() ?: return null
      val occurrence = (raw["occurrence"] as? String)?.trim() ?: ""
      val title = (raw["title"] as? String)?.trim() ?: return null
      val notes = (raw["notes"] as? String) ?: ""
      val startAtMillis = (raw["startAtMillis"] as? Number)?.toLong() ?: return null
      val endAtMillis = (raw["endAtMillis"] as? Number)?.toLong() ?: return null
      val fingerprint = (raw["fingerprint"] as? String)?.trim() ?: ""
      if (syncKey.isEmpty() || title.isEmpty() || endAtMillis <= startAtMillis) return null
      val offsetsRaw = raw["alarmOffsetsMinutes"] as? List<*>
      val offsets = offsetsRaw
        ?.mapNotNull { (it as? Number)?.toInt() }
        ?.filter { it >= 0 }
        ?.distinct()
        ?.sorted()
        ?: emptyList()
      return IncomingCalendarEvent(
        syncKey = syncKey,
        todoId = todoId,
        occurrence = occurrence,
        title = title,
        notes = notes,
        startAtMillis = startAtMillis,
        endAtMillis = endAtMillis,
        alarmOffsetsMinutes = offsets,
        fingerprint = fingerprint,
      )
    }
  }
}

/**
 * Core Android `CalendarContract` engine shared by foreground UI, background notification actions,
 * and home widget quick-completion.
 *
 * OEM compatibility safeguards (Xiaomi HyperOS/MIUI, Huawei HarmonyOS/EMUI, OPPO ColorOS,
 * vivo OriginOS, Samsung One UI, AOSP/Pixel):
 * 1. Prefer existing visible primary/system calendars over creating a standalone `LOCAL` calendar
 *    because many Chinese OEM calendar apps hide third-party `LOCAL` calendars or skip alarms on
 *    them by default. Still allow explicit creation or fallback when a device has zero calendars.
 * 2. Always write timed events (`ALL_DAY = 0`) with explicit `EVENT_TIMEZONE`, `HAS_ALARM = 1`,
 *    `AVAILABILITY_FREE`, and explicit rows in `CalendarContract.Reminders`, respecting each
 *    calendar's `ALLOWED_REMINDERS` (`METHOD_ALERT` preferred, `METHOD_DEFAULT` fallback).
 * 3. Tag every created event with `CUSTOM_APP_PACKAGE` + `CUSTOM_APP_URI = jotsy://calendar-reminder/<key>`
 *    plus a local persisted map so reconciliation can update/clean cleanly and NEVER touch any
 *    non-Jotsy user event.
 * 4. Delete events through standard `Events.CONTENT_URI` (not `CALLER_IS_SYNCADAPTER`) so synced
 *    cloud calendars propagate deletions properly instead of resurrecting deleted items.
 */
object TodoSystemCalendarManager {
  private const val TAG = "TodoSystemCalendar"
  private const val APP_ACCOUNT_NAME = "jotsy_local_calendar"
  internal const val CUSTOM_URI_PREFIX = "jotsy://calendar-reminder/"
  private val syncLock = Any()

  fun hasPermissions(context: Context): Boolean {
    val read = ContextCompat.checkSelfPermission(context, Manifest.permission.READ_CALENDAR)
    val write = ContextCompat.checkSelfPermission(context, Manifest.permission.WRITE_CALENDAR)
    return read == PackageManager.PERMISSION_GRANTED && write == PackageManager.PERMISSION_GRANTED
  }

  fun listWritableCalendars(context: Context): List<SystemCalendarAccountInfo> {
    if (!hasPermissions(context)) return emptyList()
    val storedAppCalId = TodoSystemCalendarStore.getAppCalendarId(context)
    val rows = queryWritableCalendars(context, includePrimaryColumn = true)
      ?: queryWritableCalendars(context, includePrimaryColumn = false)
      ?: return emptyList()

    return rows.map { row ->
      val appOwned = row.isAppOwned || (storedAppCalId > 0L && row.id == storedAppCalId)
      if (appOwned != row.isAppOwned) row.copy(isAppOwned = true) else row
    }.sortedWith(calendarComparator)
  }

  fun createAppCalendar(
    context: Context,
    displayName: String,
    colorValue: Int,
  ): SystemCalendarAccountInfo? = synchronized(syncLock) {
    if (!hasPermissions(context)) {
      throw SecurityException("Calendar permission not granted.")
    }
    val safeName = displayName.trim().ifEmpty { "Jotsy" }
    val existing = listWritableCalendars(context).firstOrNull { it.isAppOwned }
    if (existing != null) {
      updateAppCalendarMetadata(context, existing, safeName, colorValue)
      TodoSystemCalendarStore.saveAppCalendarId(context, existing.id)
      return listWritableCalendars(context).firstOrNull { it.id == existing.id } ?: existing
    }

    // Try standard ACCOUNT_TYPE_LOCAL first; some OEM ROMs reject "LOCAL" so fall back to packageName.
    val accountTypes = listOf(CalendarContract.ACCOUNT_TYPE_LOCAL, context.packageName)
    for (accountType in accountTypes) {
      val createdId = insertLocalCalendar(context, safeName, colorValue, accountType)
      if (createdId != null && createdId > 0L) {
        TodoSystemCalendarStore.saveAppCalendarId(context, createdId)
        val found = listWritableCalendars(context).firstOrNull { it.id == createdId }
        if (found != null) return found
        return SystemCalendarAccountInfo(
          id = createdId,
          name = safeName,
          accountName = APP_ACCOUNT_NAME,
          accountType = accountType,
          colorValue = colorValue,
          isPrimary = false,
          visible = true,
          syncEvents = true,
          isLocal = true,
          isAppOwned = true,
          preferredReminderMethod = CalendarContract.Reminders.METHOD_ALERT,
        )
      }
    }
    return null
  }

  fun reconcile(
    context: Context,
    events: List<IncomingCalendarEvent>,
    preferredCalendarId: Long?,
    appCalendarName: String,
    appCalendarColor: Int,
    allowCreateFallbackCalendar: Boolean,
  ): Map<String, Any?> = synchronized(syncLock) {
    if (!hasPermissions(context)) {
      throw SecurityException("Calendar permission not granted.")
    }

    val writable = listWritableCalendars(context)
    val target = resolveTargetCalendar(
      context = context,
      writable = writable,
      preferredCalendarId = preferredCalendarId,
      appCalendarName = appCalendarName,
      appCalendarColor = appCalendarColor,
      allowCreateFallbackCalendar = allowCreateFallbackCalendar,
    )

    if (target == null) {
      if (events.isEmpty()) {
        clearAllManagedEventsLocked(context)
        return mapOf(
          "syncedCount" to 0,
          "createdCount" to 0,
          "updatedCount" to 0,
          "deletedCount" to 0,
          "calendarId" to null,
          "calendarName" to null,
        )
      }
      throw IllegalStateException("no_writable_calendar")
    }

    val stored = TodoSystemCalendarStore.loadRecords(context)
    val liveByKey = LinkedHashMap<String, LiveManagedEvent>()

    // 1. Verify persisted records still exist and are not soft-deleted.
    for ((key, record) in stored) {
      val liveCalendarId = queryLiveEventCalendarId(context, record.eventId)
      if (liveCalendarId != null) {
        liveByKey[key] = LiveManagedEvent(
          syncKey = key,
          eventId = record.eventId,
          calendarId = liveCalendarId,
          fingerprint = record.fingerprint,
        )
      }
    }

    // 2. Discover any orphaned Jotsy-tagged events (e.g. after cache wipe or crash mid-sync).
    val orphanDuplicates = ArrayList<Long>()
    for (tagged in queryTaggedManagedEvents(context)) {
      val existing = liveByKey[tagged.syncKey]
      if (existing == null) {
        liveByKey[tagged.syncKey] = tagged
      } else if (existing.eventId != tagged.eventId) {
        orphanDuplicates.add(tagged.eventId)
      }
    }

    val desiredByKey = LinkedHashMap<String, IncomingCalendarEvent>()
    for (event in events) {
      desiredByKey[event.syncKey] = event
    }

    var createdCount = 0
    var updatedCount = 0
    var deletedCount = 0

    for (dupId in orphanDuplicates) {
      if (deleteEventSafely(context, dupId)) deletedCount++
    }

    // 3. Delete events no longer desired.
    for ((key, live) in liveByKey) {
      if (!desiredByKey.containsKey(key)) {
        if (deleteEventSafely(context, live.eventId)) deletedCount++
      }
    }

    // 4. Create, update, or keep desired events.
    val nextStored = LinkedHashMap<String, ManagedCalendarRecord>()
    for ((key, desired) in desiredByKey) {
      val existing = liveByKey[key]
      if (existing != null &&
        existing.calendarId == target.id &&
        existing.fingerprint.isNotEmpty() &&
        existing.fingerprint == desired.fingerprint
      ) {
        nextStored[key] = ManagedCalendarRecord(
          syncKey = key,
          eventId = existing.eventId,
          calendarId = target.id,
          fingerprint = desired.fingerprint,
          todoId = desired.todoId,
          occurrence = desired.occurrence,
          endAtMillis = desired.endAtMillis,
        )
        continue
      }

      if (existing != null && existing.calendarId == target.id) {
        if (updateEvent(context, existing.eventId, desired, target)) {
          updatedCount++
          nextStored[key] = ManagedCalendarRecord(
            syncKey = key,
            eventId = existing.eventId,
            calendarId = target.id,
            fingerprint = desired.fingerprint,
            todoId = desired.todoId,
            occurrence = desired.occurrence,
            endAtMillis = desired.endAtMillis,
          )
          continue
        }
        // In-place update failed (e.g. removed concurrently); delete and recreate.
        deleteEventSafely(context, existing.eventId)
      } else if (existing != null) {
        // Target calendar changed: remove from old calendar first.
        if (deleteEventSafely(context, existing.eventId)) deletedCount++
      }

      val newEventId = insertEvent(context, desired, target)
      if (newEventId != null && newEventId > 0L) {
        createdCount++
        nextStored[key] = ManagedCalendarRecord(
          syncKey = key,
          eventId = newEventId,
          calendarId = target.id,
          fingerprint = desired.fingerprint,
          todoId = desired.todoId,
          occurrence = desired.occurrence,
          endAtMillis = desired.endAtMillis,
        )
      }
    }

    TodoSystemCalendarStore.saveRecords(context, nextStored)
    return mapOf(
      "syncedCount" to nextStored.size,
      "createdCount" to createdCount,
      "updatedCount" to updatedCount,
      "deletedCount" to deletedCount,
      "calendarId" to target.id.toString(),
      "calendarName" to target.name,
    )
  }

  fun clearAllManagedEvents(context: Context): Int = synchronized(syncLock) {
    clearAllManagedEventsLocked(context)
  }

  /**
   * Fast background cancellation (used by home widget and notification actions when app UI is dead).
   */
  fun cancelOccurrenceIfPermitted(context: Context, todoId: String, occurrence: String?) {
    if (todoId.isBlank() || !hasPermissions(context)) return
    synchronized(syncLock) {
      val stored = TodoSystemCalendarStore.loadRecords(context)
      if (stored.isEmpty()) return
      val keysToRemove = ArrayList<String>()
      for ((key, record) in stored) {
        if (record.todoId != todoId) continue
        val matchesOccurrence =
          occurrence == null ||
            record.occurrence == occurrence ||
            key.endsWith(":snooze")
        if (matchesOccurrence) {
          deleteEventSafely(context, record.eventId)
          keysToRemove.add(key)
        }
      }
      if (keysToRemove.isNotEmpty()) {
        for (key in keysToRemove) {
          stored.remove(key)
        }
        TodoSystemCalendarStore.saveRecords(context, stored)
      }
    }
  }

  private fun clearAllManagedEventsLocked(context: Context): Int {
    if (!hasPermissions(context)) return 0
    val idsToDelete = LinkedHashSet<Long>()
    for (record in TodoSystemCalendarStore.loadRecords(context).values) {
      idsToDelete.add(record.eventId)
    }
    for (tagged in queryTaggedManagedEvents(context)) {
      idsToDelete.add(tagged.eventId)
    }
    var deleted = 0
    for (eventId in idsToDelete) {
      if (deleteEventSafely(context, eventId)) deleted++
    }
    TodoSystemCalendarStore.clearRecords(context)
    return deleted
  }

  private fun resolveTargetCalendar(
    context: Context,
    writable: List<SystemCalendarAccountInfo>,
    preferredCalendarId: Long?,
    appCalendarName: String,
    appCalendarColor: Int,
    allowCreateFallbackCalendar: Boolean,
  ): SystemCalendarAccountInfo? {
    if (preferredCalendarId != null) {
      writable.firstOrNull { it.id == preferredCalendarId }?.let { return it }
    }
    writable.firstOrNull()?.let { return it }
    if (!allowCreateFallbackCalendar) return null
    return createAppCalendar(context, appCalendarName, appCalendarColor)
  }

  private fun queryWritableCalendars(
    context: Context,
    includePrimaryColumn: Boolean,
  ): List<SystemCalendarAccountInfo>? {
    val projection = buildList {
      add(CalendarContract.Calendars._ID)
      add(CalendarContract.Calendars.CALENDAR_DISPLAY_NAME)
      add(CalendarContract.Calendars.ACCOUNT_NAME)
      add(CalendarContract.Calendars.ACCOUNT_TYPE)
      add(CalendarContract.Calendars.CALENDAR_COLOR)
      add(CalendarContract.Calendars.CALENDAR_ACCESS_LEVEL)
      add(CalendarContract.Calendars.VISIBLE)
      add(CalendarContract.Calendars.SYNC_EVENTS)
      add(CalendarContract.Calendars.ALLOWED_REMINDERS)
      if (includePrimaryColumn) add(CalendarContract.Calendars.IS_PRIMARY)
    }.toTypedArray()

    val selection =
      "${CalendarContract.Calendars.CALENDAR_ACCESS_LEVEL} >= ? AND " +
        "(${CalendarContract.Calendars.DELETED} IS NULL OR ${CalendarContract.Calendars.DELETED} = 0)"
    val args = arrayOf(CalendarContract.Calendars.CAL_ACCESS_CONTRIBUTOR.toString())

    return try {
      context.contentResolver.query(
        CalendarContract.Calendars.CONTENT_URI,
        projection,
        selection,
        args,
        null,
      )?.use { cursor ->
        val list = ArrayList<SystemCalendarAccountInfo>()
        while (cursor.moveToNext()) {
          parseCalendarRow(context, cursor)?.let { list.add(it) }
        }
        list
      } ?: emptyList()
    } catch (error: IllegalArgumentException) {
      if (includePrimaryColumn) {
        Log.w(TAG, "Calendar provider rejected IS_PRIMARY projection; retrying without it.", error)
        null
      } else {
        Log.w(TAG, "Calendar provider query failed.", error)
        emptyList()
      }
    } catch (error: Exception) {
      Log.w(TAG, "Could not list writable calendars.", error)
      emptyList()
    }
  }

  private fun parseCalendarRow(context: Context, cursor: Cursor): SystemCalendarAccountInfo? {
    val idIndex = cursor.getColumnIndex(CalendarContract.Calendars._ID)
    if (idIndex < 0) return null
    val id = cursor.getLong(idIndex)
    if (id <= 0L) return null

    val displayName = cursor.stringOrEmpty(CalendarContract.Calendars.CALENDAR_DISPLAY_NAME)
    val accountName = cursor.stringOrEmpty(CalendarContract.Calendars.ACCOUNT_NAME)
    val accountType = cursor.stringOrEmpty(CalendarContract.Calendars.ACCOUNT_TYPE)
    val colorIndex = cursor.getColumnIndex(CalendarContract.Calendars.CALENDAR_COLOR)
    val color = if (colorIndex >= 0 && !cursor.isNull(colorIndex)) cursor.getInt(colorIndex) else null
    val visible = cursor.intOrDefault(CalendarContract.Calendars.VISIBLE, 1) != 0
    val syncEvents = cursor.intOrDefault(CalendarContract.Calendars.SYNC_EVENTS, 1) != 0
    val isPrimary = cursor.intOrDefault(CalendarContract.Calendars.IS_PRIMARY, 0) != 0
    val allowedReminders = cursor.stringOrEmpty(CalendarContract.Calendars.ALLOWED_REMINDERS)

    val isLocal = accountType.equals(CalendarContract.ACCOUNT_TYPE_LOCAL, ignoreCase = true) ||
      accountType == context.packageName ||
      accountType.contains("local", ignoreCase = true)
    val isAppOwned = accountName == APP_ACCOUNT_NAME &&
      (accountType == CalendarContract.ACCOUNT_TYPE_LOCAL || accountType == context.packageName)

    val resolvedName = displayName.ifEmpty { accountName.ifEmpty { "Calendar #$id" } }
    return SystemCalendarAccountInfo(
      id = id,
      name = resolvedName,
      accountName = accountName,
      accountType = accountType,
      colorValue = color,
      isPrimary = isPrimary,
      visible = visible,
      syncEvents = syncEvents,
      isLocal = isLocal,
      isAppOwned = isAppOwned,
      preferredReminderMethod = resolveReminderMethod(allowedReminders),
    )
  }

  private fun resolveReminderMethod(allowedReminders: String): Int {
    if (allowedReminders.isBlank()) return CalendarContract.Reminders.METHOD_ALERT
    val methods = allowedReminders.split(',').mapNotNull { it.trim().toIntOrNull() }.toSet()
    return when {
      methods.contains(CalendarContract.Reminders.METHOD_ALERT) ->
        CalendarContract.Reminders.METHOD_ALERT
      methods.contains(CalendarContract.Reminders.METHOD_DEFAULT) ->
        CalendarContract.Reminders.METHOD_DEFAULT
      else -> CalendarContract.Reminders.METHOD_DEFAULT
    }
  }

  private fun insertLocalCalendar(
    context: Context,
    displayName: String,
    colorValue: Int,
    accountType: String,
  ): Long? {
    val uri = syncAdapterCalendarUri(APP_ACCOUNT_NAME, accountType)
    val values = ContentValues().apply {
      put(CalendarContract.Calendars.ACCOUNT_NAME, APP_ACCOUNT_NAME)
      put(CalendarContract.Calendars.ACCOUNT_TYPE, accountType)
      put(CalendarContract.Calendars.NAME, APP_ACCOUNT_NAME)
      put(CalendarContract.Calendars.CALENDAR_DISPLAY_NAME, displayName)
      put(CalendarContract.Calendars.CALENDAR_COLOR, colorValue)
      put(CalendarContract.Calendars.CALENDAR_ACCESS_LEVEL, CalendarContract.Calendars.CAL_ACCESS_OWNER)
      put(CalendarContract.Calendars.OWNER_ACCOUNT, APP_ACCOUNT_NAME)
      put(CalendarContract.Calendars.VISIBLE, 1)
      put(CalendarContract.Calendars.SYNC_EVENTS, 1)
      put(CalendarContract.Calendars.CALENDAR_TIME_ZONE, TimeZone.getDefault().id)
      put(
        CalendarContract.Calendars.ALLOWED_REMINDERS,
        "${CalendarContract.Reminders.METHOD_DEFAULT},${CalendarContract.Reminders.METHOD_ALERT}",
      )
    }
    return try {
      context.contentResolver.insert(uri, values)?.lastPathSegment?.toLongOrNull()
    } catch (error: Exception) {
      Log.w(TAG, "Creating local calendar with accountType=$accountType failed.", error)
      null
    }
  }

  private fun updateAppCalendarMetadata(
    context: Context,
    calendar: SystemCalendarAccountInfo,
    displayName: String,
    colorValue: Int,
  ) {
    if (calendar.name == displayName && calendar.colorValue == colorValue) return
    try {
      val uri = ContentUris.withAppendedId(
        syncAdapterCalendarUri(calendar.accountName, calendar.accountType),
        calendar.id,
      )
      val values = ContentValues().apply {
        put(CalendarContract.Calendars.CALENDAR_DISPLAY_NAME, displayName)
        put(CalendarContract.Calendars.CALENDAR_COLOR, colorValue)
        put(CalendarContract.Calendars.VISIBLE, 1)
        put(CalendarContract.Calendars.SYNC_EVENTS, 1)
      }
      context.contentResolver.update(uri, values, null, null)
    } catch (error: Exception) {
      Log.w(TAG, "Updating app calendar metadata failed.", error)
    }
  }

  private fun syncAdapterCalendarUri(accountName: String, accountType: String): Uri =
    CalendarContract.Calendars.CONTENT_URI.buildUpon()
      .appendQueryParameter(CalendarContract.CALLER_IS_SYNCADAPTER, "true")
      .appendQueryParameter(CalendarContract.Calendars.ACCOUNT_NAME, accountName)
      .appendQueryParameter(CalendarContract.Calendars.ACCOUNT_TYPE, accountType)
      .build()

  private fun queryLiveEventCalendarId(context: Context, eventId: Long): Long? {
    val uri = ContentUris.withAppendedId(CalendarContract.Events.CONTENT_URI, eventId)
    val projection = arrayOf(
      CalendarContract.Events.CALENDAR_ID,
      CalendarContract.Events.DELETED,
    )
    return try {
      context.contentResolver.query(uri, projection, null, null, null)?.use { cursor ->
        if (!cursor.moveToFirst()) return@use null
        val deleted = cursor.intOrDefault(CalendarContract.Events.DELETED, 0)
        if (deleted != 0) return@use null
        val calIdIndex = cursor.getColumnIndex(CalendarContract.Events.CALENDAR_ID)
        if (calIdIndex < 0) null else cursor.getLong(calIdIndex)
      }
    } catch (_: Exception) {
      null
    }
  }

  private fun queryTaggedManagedEvents(context: Context): List<LiveManagedEvent> {
    val projection = arrayOf(
      CalendarContract.Events._ID,
      CalendarContract.Events.CALENDAR_ID,
      CalendarContract.Events.CUSTOM_APP_URI,
      CalendarContract.Events.DELETED,
    )
    val selection =
      "${CalendarContract.Events.CUSTOM_APP_PACKAGE} = ? AND " +
        "${CalendarContract.Events.CUSTOM_APP_URI} LIKE ? AND " +
        "(${CalendarContract.Events.DELETED} IS NULL OR ${CalendarContract.Events.DELETED} = 0)"
    val args = arrayOf(context.packageName, "$CUSTOM_URI_PREFIX%")
    return try {
      context.contentResolver.query(
        CalendarContract.Events.CONTENT_URI,
        projection,
        selection,
        args,
        null,
      )?.use { cursor ->
        val list = ArrayList<LiveManagedEvent>()
        while (cursor.moveToNext()) {
          val deleted = cursor.intOrDefault(CalendarContract.Events.DELETED, 0)
          if (deleted != 0) continue
          val eventId = cursor.longOrDefault(CalendarContract.Events._ID, -1L)
          val calendarId = cursor.longOrDefault(CalendarContract.Events.CALENDAR_ID, -1L)
          val customUri = cursor.stringOrEmpty(CalendarContract.Events.CUSTOM_APP_URI)
          if (eventId <= 0L || calendarId <= 0L || !customUri.startsWith(CUSTOM_URI_PREFIX)) {
            continue
          }
          val syncKey = customUri.removePrefix(CUSTOM_URI_PREFIX)
          if (syncKey.isNotEmpty()) {
            list.add(
              LiveManagedEvent(
                syncKey = syncKey,
                eventId = eventId,
                calendarId = calendarId,
                fingerprint = "",
              ),
            )
          }
        }
        list
      } ?: emptyList()
    } catch (error: Exception) {
      Log.w(TAG, "Querying tagged calendar events failed.", error)
      emptyList()
    }
  }

  private fun insertEvent(
    context: Context,
    event: IncomingCalendarEvent,
    calendar: SystemCalendarAccountInfo,
  ): Long? {
    val values = buildEventValues(context, event, calendar.id)
    val eventId = try {
      context.contentResolver.insert(CalendarContract.Events.CONTENT_URI, values)
        ?.lastPathSegment
        ?.toLongOrNull()
    } catch (error: Exception) {
      Log.w(TAG, "Inserting calendar event ${event.syncKey} failed.", error)
      null
    } ?: return null

    replaceReminders(context, eventId, event.alarmOffsetsMinutes, calendar.preferredReminderMethod)
    return eventId
  }

  private fun updateEvent(
    context: Context,
    eventId: Long,
    event: IncomingCalendarEvent,
    calendar: SystemCalendarAccountInfo,
  ): Boolean {
    val uri = ContentUris.withAppendedId(CalendarContract.Events.CONTENT_URI, eventId)
    val values = buildEventValues(context, event, calendar.id)
    val rows = try {
      context.contentResolver.update(uri, values, null, null)
    } catch (error: Exception) {
      Log.w(TAG, "Updating calendar event $eventId failed.", error)
      return false
    }
    if (rows <= 0) return false
    replaceReminders(context, eventId, event.alarmOffsetsMinutes, calendar.preferredReminderMethod)
    return true
  }

  private fun buildEventValues(
    context: Context,
    event: IncomingCalendarEvent,
    calendarId: Long,
  ): ContentValues = ContentValues().apply {
    put(CalendarContract.Events.CALENDAR_ID, calendarId)
    put(CalendarContract.Events.TITLE, event.title)
    put(CalendarContract.Events.DESCRIPTION, event.notes)
    put(CalendarContract.Events.DTSTART, event.startAtMillis)
    put(CalendarContract.Events.DTEND, event.endAtMillis)
    put(CalendarContract.Events.EVENT_TIMEZONE, TimeZone.getDefault().id)
    put(CalendarContract.Events.ALL_DAY, 0)
    put(CalendarContract.Events.HAS_ALARM, if (event.alarmOffsetsMinutes.isNotEmpty()) 1 else 0)
    put(CalendarContract.Events.AVAILABILITY, CalendarContract.Events.AVAILABILITY_FREE)
    put(CalendarContract.Events.CUSTOM_APP_PACKAGE, context.packageName)
    put(CalendarContract.Events.CUSTOM_APP_URI, "$CUSTOM_URI_PREFIX${event.syncKey}")
  }

  private fun replaceReminders(
    context: Context,
    eventId: Long,
    offsetsMinutes: List<Int>,
    preferredMethod: Int,
  ) {
    try {
      context.contentResolver.delete(
        CalendarContract.Reminders.CONTENT_URI,
        "${CalendarContract.Reminders.EVENT_ID} = ?",
        arrayOf(eventId.toString()),
      )
    } catch (error: Exception) {
      Log.w(TAG, "Clearing reminders for event $eventId failed.", error)
    }
    for (minutes in offsetsMinutes) {
      val inserted = insertSingleReminder(context, eventId, minutes, preferredMethod)
      if (!inserted && preferredMethod != CalendarContract.Reminders.METHOD_DEFAULT) {
        insertSingleReminder(context, eventId, minutes, CalendarContract.Reminders.METHOD_DEFAULT)
      }
    }
  }

  private fun insertSingleReminder(
    context: Context,
    eventId: Long,
    minutes: Int,
    method: Int,
  ): Boolean {
    val values = ContentValues().apply {
      put(CalendarContract.Reminders.EVENT_ID, eventId)
      put(CalendarContract.Reminders.MINUTES, minutes)
      put(CalendarContract.Reminders.METHOD, method)
    }
    return try {
      context.contentResolver.insert(CalendarContract.Reminders.CONTENT_URI, values) != null
    } catch (error: Exception) {
      Log.w(TAG, "Inserting reminder (method=$method, minutes=$minutes) for event $eventId failed.", error)
      false
    }
  }

  private fun deleteEventSafely(context: Context, eventId: Long): Boolean {
    return try {
      context.contentResolver.delete(
        CalendarContract.Reminders.CONTENT_URI,
        "${CalendarContract.Reminders.EVENT_ID} = ?",
        arrayOf(eventId.toString()),
      )
      val uri = ContentUris.withAppendedId(CalendarContract.Events.CONTENT_URI, eventId)
      context.contentResolver.delete(uri, null, null) > 0
    } catch (error: Exception) {
      Log.w(TAG, "Deleting calendar event $eventId failed.", error)
      false
    }
  }

  private data class LiveManagedEvent(
    val syncKey: String,
    val eventId: Long,
    val calendarId: Long,
    val fingerprint: String,
  )

  private val calendarComparator = Comparator<SystemCalendarAccountInfo> { a, b ->
    fun rank(info: SystemCalendarAccountInfo): Int = when {
      info.isPrimary && info.visible && !info.isAppOwned -> 0
      info.visible && info.syncEvents && !info.isLocal && !info.isAppOwned -> 1
      info.visible && !info.isAppOwned -> 2
      info.visible && info.isAppOwned -> 3
      !info.isAppOwned -> 4
      else -> 5
    }
    val byRank = rank(a).compareTo(rank(b))
    if (byRank != 0) byRank else a.id.compareTo(b.id)
  }

  private fun Cursor.stringOrEmpty(column: String): String {
    val index = getColumnIndex(column)
    return if (index >= 0 && !isNull(index)) getString(index)?.trim().orEmpty() else ""
  }

  private fun Cursor.intOrDefault(column: String, fallback: Int): Int {
    val index = getColumnIndex(column)
    return if (index >= 0 && !isNull(index)) getInt(index) else fallback
  }

  private fun Cursor.longOrDefault(column: String, fallback: Long): Long {
    val index = getColumnIndex(column)
    return if (index >= 0 && !isNull(index)) getLong(index) else fallback
  }
}
