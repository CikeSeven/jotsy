package com.jotsy.diary

import android.Manifest
import android.app.Activity
import android.app.AppOpsManager
import android.app.Application
import android.content.ContentProvider
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.pm.PackageManager
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.os.Process
import android.provider.CalendarContract
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.FlutterException
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.StandardMethodCodec
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import java.nio.ByteBuffer
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [29, 34])
class TodoSystemCalendarManagerTest {
  private lateinit var context: Application
  private lateinit var provider: FakeCalendarContentProvider

  @Before
  fun setUp() {
    context = RuntimeEnvironment.getApplication()
    context.getSharedPreferences(TodoSystemCalendarStore.PREFS_NAME, Context.MODE_PRIVATE)
      .edit()
      .clear()
      .commit()
    provider = Robolectric.setupContentProvider(FakeCalendarContentProvider::class.java, CalendarContract.AUTHORITY)
    provider.reset()
    shadowOf(context).grantPermissions(
      Manifest.permission.READ_CALENDAR,
      Manifest.permission.WRITE_CALENDAR,
    )
  }

  @After
  fun tearDown() {
    val appOps = context.getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
    shadowOf(appOps).setMode(
      AppOpsManager.OPSTR_READ_CALENDAR,
      Process.myUid(),
      context.packageName,
      AppOpsManager.MODE_ALLOWED,
    )
    shadowOf(appOps).setMode(
      AppOpsManager.OPSTR_WRITE_CALENDAR,
      Process.myUid(),
      context.packageName,
      AppOpsManager.MODE_ALLOWED,
    )
    context.getSharedPreferences(TodoSystemCalendarStore.PREFS_NAME, Context.MODE_PRIVATE)
      .edit()
      .clear()
      .commit()
  }

  private fun sampleEvent(
    syncKey: String = "todo:t1:2026-12-10:due",
    todoId: String = "t1",
    occurrence: String = "2026-12-10",
    title: String = "Pay bills",
    notes: String = "Synced from Jotsy",
    startAtMillis: Long = 1_800_000_000_000L,
    endAtMillis: Long = 1_800_001_800_000L,
    alarmOffsetsMinutes: List<Int> = listOf(0, 15),
    fingerprint: String = "fp-1",
  ) = IncomingCalendarEvent(
    syncKey = syncKey,
    todoId = todoId,
    occurrence = occurrence,
    title = title,
    notes = notes,
    startAtMillis = startAtMillis,
    endAtMillis = endAtMillis,
    alarmOffsetsMinutes = alarmOffsetsMinutes,
    fingerprint = fingerprint,
  )

  @Test
  fun `listWritableCalendars filters read-only or deleted and prioritizes visible primary`() {
    provider.addCalendar(
      id = 1L,
      name = "Holidays",
      accountName = "holidays",
      accountType = "com.google",
      accessLevel = CalendarContract.Calendars.CAL_ACCESS_READ,
      visible = 1,
      isPrimary = 0,
    )
    provider.addCalendar(
      id = 2L,
      name = "Local",
      accountName = "local",
      accountType = CalendarContract.ACCOUNT_TYPE_LOCAL,
      accessLevel = CalendarContract.Calendars.CAL_ACCESS_OWNER,
      visible = 1,
      isPrimary = 0,
    )
    provider.addCalendar(
      id = 3L,
      name = "Main Cloud",
      accountName = "me@example.com",
      accountType = "com.xiaomi.account",
      accessLevel = CalendarContract.Calendars.CAL_ACCESS_OWNER,
      visible = 1,
      isPrimary = 1,
    )
    provider.addCalendar(
      id = 4L,
      name = "Deleted",
      accountName = "old",
      accountType = "com.google",
      accessLevel = CalendarContract.Calendars.CAL_ACCESS_OWNER,
      visible = 1,
      isPrimary = 0,
      deleted = 1,
    )

    val writable = TodoSystemCalendarManager.listWritableCalendars(context)
    assertEquals(listOf(3L, 2L), writable.map { it.id })
    assertTrue(writable.first().isPrimary)
  }

  @Test
  fun `reconcile creates timed events with reminders, updates on change, and never touches user events`() {
    provider.addCalendar(
      id = 10L,
      name = "Primary",
      accountName = "user@example.com",
      accountType = "com.google",
      accessLevel = CalendarContract.Calendars.CAL_ACCESS_OWNER,
      visible = 1,
      isPrimary = 1,
      allowedReminders = "0,1",
    )
    // Pre-existing user event that Jotsy must never touch.
    val userEventId = provider.insertUserEvent(calendarId = 10L, title = "Dentist")

    val first = TodoSystemCalendarManager.reconcile(
      context = context,
      events = listOf(sampleEvent()),
      preferredCalendarId = null,
      appCalendarName = "Jotsy To-dos",
      appCalendarColor = 0xFF1E6586.toInt(),
      allowCreateFallbackCalendar = true,
    )
    assertEquals(1, first["syncedCount"])
    assertEquals(1, first["createdCount"])
    assertEquals("10", first["calendarId"])

    val managedId = TodoSystemCalendarStore.loadRecords(context).values.single().eventId
    val storedEvent = provider.events[managedId]!!
    assertEquals(0, storedEvent.getAsInteger(CalendarContract.Events.ALL_DAY))
    assertEquals(1, storedEvent.getAsInteger(CalendarContract.Events.HAS_ALARM))
    assertEquals(
      CalendarContract.Events.AVAILABILITY_FREE,
      storedEvent.getAsInteger(CalendarContract.Events.AVAILABILITY),
    )
    assertEquals(context.packageName, storedEvent.getAsString(CalendarContract.Events.CUSTOM_APP_PACKAGE))
    assertEquals(
      "${TodoSystemCalendarManager.CUSTOM_URI_PREFIX}todo:t1:2026-12-10:due",
      storedEvent.getAsString(CalendarContract.Events.CUSTOM_APP_URI),
    )
    assertEquals(listOf(0, 15), provider.remindersFor(managedId).map { it.minutes }.sorted())
    assertTrue(provider.remindersFor(managedId).all { it.method == CalendarContract.Reminders.METHOD_ALERT })

    // Reconcile identical payload: zero writes.
    val noop = TodoSystemCalendarManager.reconcile(
      context = context,
      events = listOf(sampleEvent()),
      preferredCalendarId = null,
      appCalendarName = "Jotsy To-dos",
      appCalendarColor = 0xFF1E6586.toInt(),
      allowCreateFallbackCalendar = true,
    )
    assertEquals(0, noop["createdCount"])
    assertEquals(0, noop["updatedCount"])
    assertEquals(0, noop["deletedCount"])

    // Update fingerprint: updates in-place keeping the same eventId.
    val updated = TodoSystemCalendarManager.reconcile(
      context = context,
      events = listOf(sampleEvent(title = "Pay rent", alarmOffsetsMinutes = listOf(30), fingerprint = "fp-2")),
      preferredCalendarId = null,
      appCalendarName = "Jotsy To-dos",
      appCalendarColor = 0xFF1E6586.toInt(),
      allowCreateFallbackCalendar = true,
    )
    assertEquals(1, updated["updatedCount"])
    assertEquals(managedId, TodoSystemCalendarStore.loadRecords(context).values.single().eventId)
    assertEquals("Pay rent", provider.events[managedId]!!.getAsString(CalendarContract.Events.TITLE))
    assertEquals(listOf(30), provider.remindersFor(managedId).map { it.minutes })

    // Clear all managed events leaves user's own Dentist event intact.
    val cleared = TodoSystemCalendarManager.clearAllManagedEvents(context)
    assertEquals(1, cleared)
    assertFalse(provider.events.containsKey(managedId))
    assertTrue(provider.events.containsKey(userEventId))
  }

  @Test
  fun `falls back to METHOD_DEFAULT when calendar ALLOWED_REMINDERS excludes METHOD_ALERT`() {
    provider.addCalendar(
      id = 20L,
      name = "Restricted Method Cal",
      accountName = "corp@example.com",
      accountType = "com.exchange",
      accessLevel = CalendarContract.Calendars.CAL_ACCESS_CONTRIBUTOR,
      visible = 1,
      isPrimary = 1,
      allowedReminders = "0",
    )

    TodoSystemCalendarManager.reconcile(
      context = context,
      events = listOf(sampleEvent(alarmOffsetsMinutes = listOf(10))),
      preferredCalendarId = 20L,
      appCalendarName = "Jotsy",
      appCalendarColor = 0xFF1E6586.toInt(),
      allowCreateFallbackCalendar = false,
    )

    val eventId = TodoSystemCalendarStore.loadRecords(context).values.single().eventId
    val reminder = provider.remindersFor(eventId).single()
    assertEquals(CalendarContract.Reminders.METHOD_DEFAULT, reminder.method)
    assertEquals(10, reminder.minutes)
  }

  @Test
  fun `creates dedicated local calendar when device has none and reuses it on repeat calls`() {
    val first = TodoSystemCalendarManager.createAppCalendar(context, "Jotsy To-dos", 0xFF1E6586.toInt())
    assertNotNull(first)
    assertTrue(first!!.isAppOwned)
    assertEquals(1, provider.calendars.size)

    val second = TodoSystemCalendarManager.createAppCalendar(context, "Jotsy Renamed", 0xFF123456.toInt())
    assertEquals(first.id, second?.id)
    assertEquals(1, provider.calendars.size)
  }

  @Test
  fun `cancelOccurrenceIfPermitted removes only matching occurrence and snooze`() {
    provider.addCalendar(
      id = 30L,
      name = "Main",
      accountName = "me@example.com",
      accountType = "com.google",
      accessLevel = CalendarContract.Calendars.CAL_ACCESS_OWNER,
      visible = 1,
      isPrimary = 1,
    )

    TodoSystemCalendarManager.reconcile(
      context = context,
      events = listOf(
        sampleEvent(syncKey = "todo:t1:2026-12-10:due", todoId = "t1", occurrence = "2026-12-10", fingerprint = "a"),
        sampleEvent(syncKey = "todo:t1:snooze", todoId = "t1", occurrence = "2026-12-10", fingerprint = "b"),
        sampleEvent(syncKey = "todo:t1:2026-12-11:due", todoId = "t1", occurrence = "2026-12-11", fingerprint = "c"),
        sampleEvent(syncKey = "todo:t2:2026-12-10:due", todoId = "t2", occurrence = "2026-12-10", fingerprint = "d"),
      ),
      preferredCalendarId = 30L,
      appCalendarName = "Jotsy",
      appCalendarColor = 0xFF1E6586.toInt(),
      allowCreateFallbackCalendar = false,
    )

    TodoSystemCalendarManager.cancelOccurrenceIfPermitted(context, "t1", "2026-12-10")
    val remainingKeys = TodoSystemCalendarStore.loadRecords(context).keys
    assertEquals(setOf("todo:t1:2026-12-11:due", "todo:t2:2026-12-10:due"), remainingKeys)
  }

  @Test
  fun `channel checkPermission and reconcile work end-to-end`() {
    provider.addCalendar(
      id = 40L,
      name = "Work",
      accountName = "work@example.com",
      accountType = "com.google",
      accessLevel = CalendarContract.Calendars.CAL_ACCESS_OWNER,
      visible = 1,
      isPrimary = 1,
    )
    val messenger = AsyncTestChannelMessenger()
    val channel = TodoSystemCalendarChannel(context, messenger, activityProvider = { null })
    try {
      assertEquals("granted", messenger.call("checkPermission"))
      val calendars = messenger.call("listWritableCalendars") as List<*>
      assertEquals(1, calendars.size)
      val summary = messenger.call(
        "reconcileEvents",
        mapOf(
          "preferredCalendarId" to "40",
          "appCalendarName" to "Jotsy",
          "appCalendarColor" to 0xFF1E6586.toInt(),
          "allowCreateFallbackCalendar" to true,
          "events" to listOf(
            mapOf(
              "syncKey" to "todo:c1:2026-12-10:due",
              "todoId" to "c1",
              "occurrence" to "2026-12-10",
              "title" to "Sync via channel",
              "notes" to "",
              "startAtMillis" to 1_800_000_000_000L,
              "endAtMillis" to 1_800_001_800_000L,
              "alarmOffsetsMinutes" to listOf(0),
              "fingerprint" to "fp-c1",
            ),
          ),
        ),
      ) as Map<*, *>
      assertEquals(1, summary["syncedCount"])
      assertEquals(1, messenger.call("clearAllManagedEvents"))
    } finally {
      channel.dispose()
    }
  }

  @Test
  fun `OEM ranking prefers Xiaomi and vivo built-in calendars over work or special calendars`() {
    // Hard-excluded virtual calendars (even when ROM marks CAL_ACCESS_OWNER).
    provider.addCalendar(
      id = 1L,
      name = "Xiaomi Birthdays",
      accountName = "birthday",
      accountType = "com.xiaomi.calendar.birthday",
      accessLevel = CalendarContract.Calendars.CAL_ACCESS_OWNER,
      visible = 1,
      isPrimary = 0,
    )
    provider.addCalendar(
      id = 2L,
      name = "Contacts",
      accountName = "addressbook#contacts@group.v.calendar.google.com",
      accountType = "com.google",
      accessLevel = CalendarContract.Calendars.CAL_ACCESS_OWNER,
      visible = 1,
      isPrimary = 0,
    )
    // Special auxiliary calendar (writable local feed that should sink to the bottom).
    provider.addCalendar(
      id = 3L,
      name = "中国节假日",
      accountName = "account_name_holiday",
      accountType = CalendarContract.ACCOUNT_TYPE_LOCAL,
      accessLevel = CalendarContract.Calendars.CAL_ACCESS_OWNER,
      visible = 1,
      isPrimary = 0,
    )
    // Third-party work collaboration accounts (DingTalk & Feishu).
    provider.addCalendar(
      id = 4L,
      name = "钉钉日程",
      accountName = "staff@corp.cn",
      accountType = "com.alibaba.android.rimet",
      accessLevel = CalendarContract.Calendars.CAL_ACCESS_OWNER,
      visible = 1,
      isPrimary = 0,
      syncEvents = 1,
    )
    provider.addCalendar(
      id = 5L,
      name = "飞书日历",
      accountName = "staff@lark.cn",
      accountType = "com.ss.android.lark",
      accessLevel = CalendarContract.Calendars.CAL_ACCESS_OWNER,
      visible = 1,
      isPrimary = 0,
      syncEvents = 1,
    )
    // Built-in Xiaomi local calendar (no IS_PRIMARY flag, typical on MIUI / HyperOS).
    provider.addCalendar(
      id = 6L,
      name = "我的日历",
      accountName = "account_name_local",
      accountType = CalendarContract.ACCOUNT_TYPE_LOCAL,
      accessLevel = CalendarContract.Calendars.CAL_ACCESS_OWNER,
      visible = 1,
      isPrimary = 0,
      syncEvents = 1,
    )
    // Built-in vivo cloud calendar (no IS_PRIMARY flag).
    provider.addCalendar(
      id = 7L,
      name = "vivo 日历",
      accountName = "vivo_user",
      accountType = "com.vivo.account",
      accessLevel = CalendarContract.Calendars.CAL_ACCESS_OWNER,
      visible = 1,
      isPrimary = 0,
      syncEvents = 1,
    )

    val writable = TodoSystemCalendarManager.listWritableCalendars(context)
    // Hard-excluded birthday & contacts calendars are absent.
    assertFalse(writable.any { it.id == 1L || it.id == 2L })
    // Built-in OEM calendars come first, ahead of DingTalk/Feishu, and Holiday sinks last.
    assertEquals(listOf(6L, 7L, 4L, 5L, 3L), writable.map { it.id })
  }

  @Test
  fun `vivo plain local calendar still ranks ahead of third-party work calendars`() {
    provider.addCalendar(
      id = 11L,
      name = "企业微信",
      accountName = "corp@wework",
      accountType = "com.tencent.wework",
      accessLevel = CalendarContract.Calendars.CAL_ACCESS_OWNER,
      visible = 1,
      isPrimary = 0,
      syncEvents = 1,
    )
    provider.addCalendar(
      id = 12L,
      name = "本地账户",
      accountName = "Local",
      accountType = CalendarContract.ACCOUNT_TYPE_LOCAL,
      accessLevel = CalendarContract.Calendars.CAL_ACCESS_OWNER,
      visible = 1,
      isPrimary = 0,
      syncEvents = 1,
    )

    val writable = TodoSystemCalendarManager.listWritableCalendars(context)
    assertEquals(listOf(12L, 11L), writable.map { it.id })
  }

  @Test
  fun `AppOps silent block like Xiaomi blank pass reports permanentlyDenied and blocks reconcile`() {
    val appOps = context.getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
    shadowOf(appOps).setMode(
      AppOpsManager.OPSTR_WRITE_CALENDAR,
      Process.myUid(),
      context.packageName,
      AppOpsManager.MODE_IGNORED,
    )

    assertTrue(TodoSystemCalendarManager.isBlockedByAppOps(context))
    assertFalse(TodoSystemCalendarManager.hasPermissions(context))

    val messenger = AsyncTestChannelMessenger()
    val channel = TodoSystemCalendarChannel(context, messenger, activityProvider = { null })
    try {
      assertEquals("permanentlyDenied", messenger.call("checkPermission"))
      assertEquals("permanentlyDenied", messenger.call("requestPermission"))
    } finally {
      channel.dispose()
    }

    try {
      TodoSystemCalendarManager.reconcile(
        context = context,
        events = listOf(sampleEvent()),
        preferredCalendarId = null,
        appCalendarName = "Jotsy",
        appCalendarColor = 0xFF1E6586.toInt(),
        allowCreateFallbackCalendar = true,
      )
      fail("Expected SecurityException when AppOps blocks WRITE_CALENDAR")
    } catch (_: SecurityException) {
      // Expected.
    }
  }

  @Test
  fun `partial permission callback grant is never treated as granted`() {
    shadowOf(context).denyPermissions(
      Manifest.permission.READ_CALENDAR,
      Manifest.permission.WRITE_CALENDAR,
    )
    val activity = Robolectric.buildActivity(Activity::class.java).create().get()
    val messenger = AsyncTestChannelMessenger()
    val channel = TodoSystemCalendarChannel(context, messenger, activityProvider = { activity })
    try {
      // Simulate OEM returning only READ_CALENDAR=GRANTED (missing WRITE_CALENDAR).
      val partialStatus = messenger.callAsyncAndTrigger("requestPermission") {
        channel.onRequestPermissionsResult(
          TodoSystemCalendarChannel.PERMISSION_REQUEST_CODE,
          arrayOf(Manifest.permission.READ_CALENDAR),
          intArrayOf(PackageManager.PERMISSION_GRANTED),
        )
      }
      assertTrue(partialStatus != "granted")

      // Subsequent checkPermission remains "denied" so OEM "Ask every time" can still prompt.
      assertEquals("denied", messenger.call("checkPermission"))

      // Empty arrays (interrupted dialog) must not report permanentlyDenied.
      val cancelledStatus = messenger.callAsyncAndTrigger("requestPermission") {
        channel.onRequestPermissionsResult(
          TodoSystemCalendarChannel.PERMISSION_REQUEST_CODE,
          emptyArray(),
          IntArray(0),
        )
      }
      assertEquals("denied", cancelledStatus)
    } finally {
      channel.dispose()
    }
  }

  @Test
  fun `createAppCalendar never falls back to packageName when LOCAL calendar creation is rejected`() {
    provider.rejectCalendarAccountTypes.add(CalendarContract.ACCOUNT_TYPE_LOCAL)

    val created = TodoSystemCalendarManager.createAppCalendar(context, "Jotsy", 0xFF1E6586.toInt())
    assertNull(created)
    assertTrue(provider.calendars.isEmpty())
  }

  @Test
  fun `insert and update retry without CUSTOM_APP columns and reminders fall back to METHOD_ALARM`() {
    provider.addCalendar(
      id = 50L,
      name = "OEM Custom Cal",
      accountName = "oem_local",
      accountType = "com.xiaomi.account",
      accessLevel = CalendarContract.Calendars.CAL_ACCESS_OWNER,
      visible = 1,
      isPrimary = 1,
      allowedReminders = "0,1,4",
    )
    provider.rejectCustomAppColumns = true
    provider.rejectReminderMethods.addAll(
      listOf(
        CalendarContract.Reminders.METHOD_ALERT,
        CalendarContract.Reminders.METHOD_DEFAULT,
      ),
    )

    val first = TodoSystemCalendarManager.reconcile(
      context = context,
      events = listOf(sampleEvent(alarmOffsetsMinutes = listOf(5))),
      preferredCalendarId = 50L,
      appCalendarName = "Jotsy",
      appCalendarColor = 0xFF1E6586.toInt(),
      allowCreateFallbackCalendar = false,
    )
    assertEquals(1, first["syncedCount"])
    assertEquals(1, first["createdCount"])

    val managedId = TodoSystemCalendarStore.loadRecords(context).values.single().eventId
    val stored = provider.events[managedId]!!
    assertNull(stored.getAsString(CalendarContract.Events.CUSTOM_APP_PACKAGE))
    assertEquals(CalendarContract.Events.STATUS_CONFIRMED, stored.getAsInteger(CalendarContract.Events.STATUS))
    val reminder = provider.remindersFor(managedId).single()
    assertEquals(CalendarContract.Reminders.METHOD_ALARM, reminder.method)
    assertEquals(5, reminder.minutes)

    // In-place update also succeeds via local store + fallback without CUSTOM_APP_* columns.
    val updated = TodoSystemCalendarManager.reconcile(
      context = context,
      events = listOf(sampleEvent(title = "Updated on OEM", alarmOffsetsMinutes = listOf(10), fingerprint = "fp-oem-2")),
      preferredCalendarId = 50L,
      appCalendarName = "Jotsy",
      appCalendarColor = 0xFF1E6586.toInt(),
      allowCreateFallbackCalendar = false,
    )
    assertEquals(1, updated["updatedCount"])
    assertEquals("Updated on OEM", provider.events[managedId]!!.getAsString(CalendarContract.Events.TITLE))
  }

  @Test
  fun `reconcile throws calendar_write_failed when every event insert is rejected`() {
    provider.addCalendar(
      id = 60L,
      name = "Broken Cal",
      accountName = "user",
      accountType = CalendarContract.ACCOUNT_TYPE_LOCAL,
      accessLevel = CalendarContract.Calendars.CAL_ACCESS_OWNER,
      visible = 1,
      isPrimary = 1,
    )
    provider.failAllEventInserts = true

    try {
      TodoSystemCalendarManager.reconcile(
        context = context,
        events = listOf(sampleEvent()),
        preferredCalendarId = 60L,
        appCalendarName = "Jotsy",
        appCalendarColor = 0xFF1E6586.toInt(),
        allowCreateFallbackCalendar = false,
      )
      fail("Expected IllegalStateException(calendar_write_failed)")
    } catch (error: IllegalStateException) {
      assertEquals("calendar_write_failed", error.message)
    }
  }

  private class AsyncTestChannelMessenger : BinaryMessenger {
    private var handler: BinaryMessenger.BinaryMessageHandler? = null

    override fun send(channel: String, message: ByteBuffer?) = Unit
    override fun send(channel: String, message: ByteBuffer?, callback: BinaryMessenger.BinaryReply?) = Unit
    override fun setMessageHandler(channel: String, handler: BinaryMessenger.BinaryMessageHandler?) {
      this.handler = handler
    }

    fun call(method: String, arguments: Any? = null): Any? {
      var decoded: Any? = null
      var failure: FlutterException? = null
      val latch = CountDownLatch(1)
      val bytes = StandardMethodCodec.INSTANCE.encodeMethodCall(MethodCall(method, arguments))
      bytes.flip()
      handler!!.onMessage(bytes) { reply ->
        reply!!.flip()
        try {
          decoded = StandardMethodCodec.INSTANCE.decodeEnvelope(reply)
        } catch (error: FlutterException) {
          failure = error
        } finally {
          latch.countDown()
        }
      }
      // Pump main looper while waiting for background executor to post back to mainHandler.
      val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(5)
      while (latch.count > 0 && System.nanoTime() < deadline) {
        shadowOf(RuntimeEnvironment.getApplication().mainLooper).idle()
        latch.await(20, TimeUnit.MILLISECONDS)
      }
      assertEquals("MethodChannel call $method timed out", 0L, latch.count)
      failure?.let { throw it }
      return decoded
    }

    fun callAsyncAndTrigger(method: String, arguments: Any? = null, trigger: () -> Unit): Any? {
      var decoded: Any? = null
      var failure: FlutterException? = null
      val latch = CountDownLatch(1)
      val bytes = StandardMethodCodec.INSTANCE.encodeMethodCall(MethodCall(method, arguments))
      bytes.flip()
      handler!!.onMessage(bytes) { reply ->
        reply!!.flip()
        try {
          decoded = StandardMethodCodec.INSTANCE.decodeEnvelope(reply)
        } catch (error: FlutterException) {
          failure = error
        } finally {
          latch.countDown()
        }
      }
      trigger()
      val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(5)
      while (latch.count > 0 && System.nanoTime() < deadline) {
        shadowOf(RuntimeEnvironment.getApplication().mainLooper).idle()
        latch.await(20, TimeUnit.MILLISECONDS)
      }
      assertEquals("MethodChannel call $method timed out", 0L, latch.count)
      failure?.let { throw it }
      return decoded
    }
  }

  class FakeCalendarContentProvider : ContentProvider() {
    data class ReminderRow(val id: Long, val eventId: Long, val minutes: Int, val method: Int)

    val calendars = LinkedHashMap<Long, ContentValues>()
    val events = LinkedHashMap<Long, ContentValues>()
    val rejectCalendarAccountTypes = HashSet<String>()
    val rejectReminderMethods = HashSet<Int>()
    var rejectCustomAppColumns = false
    var failAllEventInserts = false
    private val reminders = ArrayList<ReminderRow>()
    private var nextCalendarId = 100L
    private var nextEventId = 1000L
    private var nextReminderId = 10000L

    fun reset() {
      calendars.clear()
      events.clear()
      reminders.clear()
      rejectCalendarAccountTypes.clear()
      rejectReminderMethods.clear()
      rejectCustomAppColumns = false
      failAllEventInserts = false
      nextCalendarId = 100L
      nextEventId = 1000L
      nextReminderId = 10000L
    }

    fun addCalendar(
      id: Long,
      name: String,
      accountName: String,
      accountType: String,
      accessLevel: Int,
      visible: Int,
      isPrimary: Int,
      syncEvents: Int = 1,
      deleted: Int = 0,
      allowedReminders: String = "0,1",
    ) {
      calendars[id] = ContentValues().apply {
        put(CalendarContract.Calendars._ID, id)
        put(CalendarContract.Calendars.CALENDAR_DISPLAY_NAME, name)
        put(CalendarContract.Calendars.ACCOUNT_NAME, accountName)
        put(CalendarContract.Calendars.ACCOUNT_TYPE, accountType)
        put(CalendarContract.Calendars.CALENDAR_COLOR, 0xFF1E6586.toInt())
        put(CalendarContract.Calendars.CALENDAR_ACCESS_LEVEL, accessLevel)
        put(CalendarContract.Calendars.VISIBLE, visible)
        put(CalendarContract.Calendars.SYNC_EVENTS, syncEvents)
        put(CalendarContract.Calendars.IS_PRIMARY, isPrimary)
        put(CalendarContract.Calendars.DELETED, deleted)
        put(CalendarContract.Calendars.ALLOWED_REMINDERS, allowedReminders)
      }
    }

    fun insertUserEvent(calendarId: Long, title: String): Long {
      val id = nextEventId++
      events[id] = ContentValues().apply {
        put(CalendarContract.Events._ID, id)
        put(CalendarContract.Events.CALENDAR_ID, calendarId)
        put(CalendarContract.Events.TITLE, title)
        put(CalendarContract.Events.DELETED, 0)
      }
      return id
    }

    fun remindersFor(eventId: Long): List<ReminderRow> = reminders.filter { it.eventId == eventId }

    override fun onCreate(): Boolean = true

    override fun query(
      uri: Uri,
      projection: Array<out String>?,
      selection: String?,
      selectionArgs: Array<out String>?,
      sortOrder: String?,
    ): Cursor {
      val path = uri.path.orEmpty()
      val cols = projection ?: emptyArray()
      val cursor = MatrixCursor(cols)
      when {
        path.startsWith("/calendars") -> {
          val minAccess = selectionArgs?.firstOrNull()?.toIntOrNull() ?: 0
          for (values in calendars.values) {
            val access = values.getAsInteger(CalendarContract.Calendars.CALENDAR_ACCESS_LEVEL) ?: 0
            val deleted = values.getAsInteger(CalendarContract.Calendars.DELETED) ?: 0
            if (access < minAccess || deleted != 0) continue
            cursor.addRow(cols.map { col -> values.get(col) }.toTypedArray())
          }
        }
        path.startsWith("/events/") -> {
          val id = uri.lastPathSegment?.toLongOrNull()
          val values = if (id != null) events[id] else null
          if (values != null) {
            cursor.addRow(cols.map { col -> values.get(col) }.toTypedArray())
          }
        }
        path.startsWith("/events") -> {
          val pkg = selectionArgs?.getOrNull(0)
          val uriLike = selectionArgs?.getOrNull(1)?.removeSuffix("%")
          for (values in events.values) {
            val deleted = values.getAsInteger(CalendarContract.Events.DELETED) ?: 0
            if (deleted != 0) continue
            if (pkg != null && values.getAsString(CalendarContract.Events.CUSTOM_APP_PACKAGE) != pkg) {
              continue
            }
            if (uriLike != null &&
              values.getAsString(CalendarContract.Events.CUSTOM_APP_URI)?.startsWith(uriLike) != true
            ) {
              continue
            }
            cursor.addRow(cols.map { col -> values.get(col) }.toTypedArray())
          }
        }
      }
      return cursor
    }

    override fun insert(uri: Uri, values: ContentValues?): Uri? {
      if (values == null) return null
      val path = uri.path.orEmpty()
      return when {
        path.startsWith("/calendars") -> {
          val accountType = values.getAsString(CalendarContract.Calendars.ACCOUNT_TYPE)
          if (accountType != null && rejectCalendarAccountTypes.contains(accountType)) {
            return null
          }
          val id = nextCalendarId++
          val copy = ContentValues(values).apply {
            put(CalendarContract.Calendars._ID, id)
            put(CalendarContract.Calendars.DELETED, 0)
            put(CalendarContract.Calendars.IS_PRIMARY, 0)
          }
          calendars[id] = copy
          ContentUris.withAppendedId(CalendarContract.Calendars.CONTENT_URI, id)
        }
        path.startsWith("/events") -> {
          if (failAllEventInserts) return null
          if (rejectCustomAppColumns &&
            (values.containsKey(CalendarContract.Events.CUSTOM_APP_PACKAGE) ||
              values.containsKey(CalendarContract.Events.CUSTOM_APP_URI))
          ) {
            throw IllegalArgumentException("CUSTOM_APP columns rejected by OEM provider")
          }
          val id = nextEventId++
          val copy = ContentValues(values).apply {
            put(CalendarContract.Events._ID, id)
            put(CalendarContract.Events.DELETED, 0)
          }
          events[id] = copy
          ContentUris.withAppendedId(CalendarContract.Events.CONTENT_URI, id)
        }
        path.startsWith("/reminders") -> {
          val method = values.getAsInteger(CalendarContract.Reminders.METHOD) ?: 0
          if (rejectReminderMethods.contains(method)) {
            throw IllegalArgumentException("Reminder method $method rejected")
          }
          val id = nextReminderId++
          val eventId = values.getAsLong(CalendarContract.Reminders.EVENT_ID) ?: return null
          val minutes = values.getAsInteger(CalendarContract.Reminders.MINUTES) ?: 0
          reminders.add(ReminderRow(id, eventId, minutes, method))
          ContentUris.withAppendedId(CalendarContract.Reminders.CONTENT_URI, id)
        }
        else -> null
      }
    }

    override fun update(
      uri: Uri,
      values: ContentValues?,
      selection: String?,
      selectionArgs: Array<out String>?,
    ): Int {
      if (values == null) return 0
      val path = uri.path.orEmpty()
      val id = uri.lastPathSegment?.toLongOrNull() ?: return 0
      return when {
        path.startsWith("/calendars/") -> {
          val existing = calendars[id] ?: return 0
          existing.putAll(values)
          1
        }
        path.startsWith("/events/") -> {
          if (rejectCustomAppColumns &&
            (values.containsKey(CalendarContract.Events.CUSTOM_APP_PACKAGE) ||
              values.containsKey(CalendarContract.Events.CUSTOM_APP_URI))
          ) {
            throw IllegalArgumentException("CUSTOM_APP columns rejected on update")
          }
          val existing = events[id] ?: return 0
          existing.putAll(values)
          1
        }
        else -> 0
      }
    }

    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int {
      val path = uri.path.orEmpty()
      return when {
        path.startsWith("/events/") -> {
          val id = uri.lastPathSegment?.toLongOrNull() ?: return 0
          if (events.remove(id) != null) 1 else 0
        }
        path.startsWith("/reminders") -> {
          val eventId = selectionArgs?.firstOrNull()?.toLongOrNull() ?: return 0
          val before = reminders.size
          reminders.removeAll { it.eventId == eventId }
          before - reminders.size
        }
        else -> 0
      }
    }

    override fun getType(uri: Uri): String? = null
  }
}
