package com.jotsy.diary

import android.content.Context
import android.content.SharedPreferences
import org.json.JSONArray
import org.json.JSONObject

/**
 * Persisted mapping record for a single calendar event created and managed by Jotsy.
 */
data class ManagedCalendarRecord(
  val syncKey: String,
  val eventId: Long,
  val calendarId: Long,
  val fingerprint: String,
  val todoId: String,
  val occurrence: String,
  val endAtMillis: Long,
) {
  fun toJson(): JSONObject = JSONObject().apply {
    put("syncKey", syncKey)
    put("eventId", eventId)
    put("calendarId", calendarId)
    put("fingerprint", fingerprint)
    put("todoId", todoId)
    put("occurrence", occurrence)
    put("endAtMillis", endAtMillis)
  }

  companion object {
    fun fromJson(node: JSONObject?): ManagedCalendarRecord? {
      if (node == null) return null
      val syncKey = node.optString("syncKey", "").trim()
      val eventId = node.optLong("eventId", -1L)
      val calendarId = node.optLong("calendarId", -1L)
      if (syncKey.isEmpty() || eventId <= 0L || calendarId <= 0L) return null
      return ManagedCalendarRecord(
        syncKey = syncKey,
        eventId = eventId,
        calendarId = calendarId,
        fingerprint = node.optString("fingerprint", ""),
        todoId = node.optString("todoId", ""),
        occurrence = node.optString("occurrence", ""),
        endAtMillis = node.optLong("endAtMillis", 0L),
      )
    }
  }
}

/**
 * Device-local persistence for synced calendar event mappings and permission prompt state.
 */
object TodoSystemCalendarStore {
  internal const val PREFS_NAME = "jotsy_todo_system_calendar"
  private const val KEY_RECORDS = "managed_records_v1"
  private const val KEY_PERMISSION_REQUESTED = "permission_requested_v1"
  private const val KEY_APP_CALENDAR_ID = "app_calendar_id_v1"

  private fun prefs(context: Context): SharedPreferences =
    context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

  fun loadRecords(context: Context): LinkedHashMap<String, ManagedCalendarRecord> {
    val raw = prefs(context).getString(KEY_RECORDS, null) ?: return LinkedHashMap()
    val result = LinkedHashMap<String, ManagedCalendarRecord>()
    try {
      val array = JSONArray(raw)
      for (index in 0 until array.length()) {
        val record = ManagedCalendarRecord.fromJson(array.optJSONObject(index)) ?: continue
        result[record.syncKey] = record
      }
    } catch (_: Exception) {
      // Corrupt cache falls back cleanly; orphan scan recovers managed events via CUSTOM_APP_URI.
    }
    return result
  }

  fun saveRecords(context: Context, records: Map<String, ManagedCalendarRecord>) {
    val array = JSONArray()
    for (record in records.values) {
      array.put(record.toJson())
    }
    prefs(context).edit().putString(KEY_RECORDS, array.toString()).apply()
  }

  fun clearRecords(context: Context) {
    prefs(context).edit().remove(KEY_RECORDS).apply()
  }

  fun wasPermissionRequested(context: Context): Boolean =
    prefs(context).getBoolean(KEY_PERMISSION_REQUESTED, false)

  fun markPermissionRequested(context: Context) {
    prefs(context).edit().putBoolean(KEY_PERMISSION_REQUESTED, true).apply()
  }

  fun getAppCalendarId(context: Context): Long {
    val id = prefs(context).getLong(KEY_APP_CALENDAR_ID, -1L)
    return if (id > 0L) id else -1L
  }

  fun saveAppCalendarId(context: Context, calendarId: Long) {
    if (calendarId <= 0L) {
      prefs(context).edit().remove(KEY_APP_CALENDAR_ID).apply()
    } else {
      prefs(context).edit().putLong(KEY_APP_CALENDAR_ID, calendarId).apply()
    }
  }
}
