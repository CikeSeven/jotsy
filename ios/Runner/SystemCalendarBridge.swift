import CoreGraphics
import EventKit
import Flutter
import Foundation
import UIKit

/// iOS `EventKit` bridge for MethodChannel `com.jotsy.diary/system_calendar`.
///
/// - Handles iOS 17+ granular calendar permissions (`requestFullAccessToEvents`, `.fullAccess`,
///   `.writeOnly`) while staying compatible with deployment target iOS 12.0 (`requestAccess`).
/// - Tags every event via `event.url = jotsy://calendar-reminder/<encodedKey>` alongside a
///   persisted `UserDefaults` record map so reconciliation only updates/deletes Jotsy events.
final class SystemCalendarBridge: NSObject, FlutterPlugin {
  private static let channelName = "com.jotsy.diary/system_calendar"
  private static let recordsDefaultsKey = "jotsy_todo_system_calendar_records_v1"
  private static let appCalendarIdDefaultsKey = "jotsy_todo_system_calendar_app_id_v1"
  private static let urlPrefix = "jotsy://calendar-reminder/"
  private static let defaultColorValue = 0xFF1E6586

  private let eventStore = EKEventStore()
  private let queue = DispatchQueue(label: "com.jotsy.diary.system_calendar")

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: channelName,
      binaryMessenger: registrar.messenger()
    )
    let instance = SystemCalendarBridge()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "checkPermission":
      result(currentPermissionStatus())
    case "requestPermission":
      requestCalendarPermission(result: result)
    case "openCalendarSettings":
      openCalendarSettings(result: result)
    case "listWritableCalendars":
      queue.async { [weak self] in
        guard let self = self else {
          DispatchQueue.main.async { result([]) }
          return
        }
        let calendars = self.listWritableCalendars().map { $0.toMethodMap() }
        DispatchQueue.main.async { result(calendars) }
      }
    case "createAppCalendar":
      let args = call.arguments as? [String: Any]
      let displayName = (args?["displayName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
      let colorValue = (args?["colorValue"] as? NSNumber)?.intValue ?? Self.defaultColorValue
      queue.async { [weak self] in
        guard let self = self else {
          DispatchQueue.main.async { result(nil) }
          return
        }
        do {
          let created = try self.createAppCalendar(
            displayName: (displayName?.isEmpty == false) ? displayName! : "Jotsy",
            colorValue: colorValue
          )
          DispatchQueue.main.async { result(created?.toMethodMap()) }
        } catch let error as CalendarBridgeError {
          DispatchQueue.main.async {
            result(FlutterError(code: error.code, message: error.message, details: nil))
          }
        } catch {
          DispatchQueue.main.async {
            result(FlutterError(code: "calendar_error", message: error.localizedDescription, details: nil))
          }
        }
      }
    case "getSyncedKeys":
      queue.async { [weak self] in
        let keys = Array((self?.loadRecords() ?? [:]).keys)
        DispatchQueue.main.async { result(keys) }
      }
    case "reconcileEvents":
      let args = call.arguments as? [String: Any] ?? [:]
      let preferredCalendarId = (args["preferredCalendarId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
      let appCalendarName = (args["appCalendarName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
      let appCalendarColor = (args["appCalendarColor"] as? NSNumber)?.intValue ?? Self.defaultColorValue
      let allowCreateFallback = args["allowCreateFallbackCalendar"] as? Bool ?? true
      let rawEvents = args["events"] as? [[String: Any]] ?? []
      let incoming = rawEvents.compactMap(IncomingEvent.from)
      queue.async { [weak self] in
        guard let self = self else {
          DispatchQueue.main.async { result(nil) }
          return
        }
        do {
          let summary = try self.reconcile(
            events: incoming,
            preferredCalendarId: (preferredCalendarId?.isEmpty == false) ? preferredCalendarId : nil,
            appCalendarName: (appCalendarName?.isEmpty == false) ? appCalendarName! : "Jotsy",
            appCalendarColor: appCalendarColor,
            allowCreateFallback: allowCreateFallback
          )
          DispatchQueue.main.async { result(summary) }
        } catch let error as CalendarBridgeError {
          DispatchQueue.main.async {
            result(FlutterError(code: error.code, message: error.message, details: nil))
          }
        } catch {
          DispatchQueue.main.async {
            result(FlutterError(code: "calendar_error", message: error.localizedDescription, details: nil))
          }
        }
      }
    case "clearAllManagedEvents":
      queue.async { [weak self] in
        guard let self = self else {
          DispatchQueue.main.async { result(0) }
          return
        }
        let deleted = self.clearAllManagedEvents()
        DispatchQueue.main.async { result(deleted) }
      }
    case "cancelOccurrence":
      let args = call.arguments as? [String: Any] ?? [:]
      let todoId = (args["todoId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      let occurrence = (args["occurrence"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
      queue.async { [weak self] in
        self?.cancelOccurrence(
          todoId: todoId,
          occurrence: (occurrence?.isEmpty == false) ? occurrence : nil
        )
        DispatchQueue.main.async { result(nil) }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func hasFullAccess() -> Bool {
    let status = EKEventStore.authorizationStatus(for: .event)
    if #available(iOS 17.0, *) {
      return status == .fullAccess
    } else {
      return status == .authorized
    }
  }

  private func currentPermissionStatus() -> String {
    let status = EKEventStore.authorizationStatus(for: .event)
    if #available(iOS 17.0, *) {
      switch status {
      case .fullAccess:
        return "granted"
      case .writeOnly:
        return "writeOnly"
      case .notDetermined:
        return "denied"
      case .denied:
        return "permanentlyDenied"
      case .restricted:
        return "restricted"
      @unknown default:
        return "denied"
      }
    } else {
      switch status {
      case .authorized:
        return "granted"
      case .notDetermined:
        return "denied"
      case .denied:
        return "permanentlyDenied"
      case .restricted:
        return "restricted"
      default:
        return "denied"
      }
    }
  }

  private func requestCalendarPermission(result: @escaping FlutterResult) {
    if hasFullAccess() {
      result("granted")
      return
    }
    let status = EKEventStore.authorizationStatus(for: .event)
    if status == .denied || status == .restricted {
      result(currentPermissionStatus())
      return
    }
    let finish: (Bool) -> Void = { [weak self] _ in
      self?.queue.async {
        self?.eventStore.reset()
        let next = self?.currentPermissionStatus() ?? "denied"
        DispatchQueue.main.async { result(next) }
      }
    }
    if #available(iOS 17.0, *) {
      eventStore.requestFullAccessToEvents { granted, _ in
        finish(granted)
      }
    } else {
      eventStore.requestAccess(to: .event) { granted, _ in
        finish(granted)
      }
    }
  }

  private func openCalendarSettings(result: @escaping FlutterResult) {
    guard let url = URL(string: UIApplication.openSettingsURLString) else {
      result(false)
      return
    }
    DispatchQueue.main.async {
      UIApplication.shared.open(url, options: [:]) { opened in
        result(opened)
      }
    }
  }

  private func listWritableCalendars() -> [CalendarAccountRow] {
    guard hasFullAccess() else { return [] }
    let defaultId = eventStore.defaultCalendarForNewEvents?.calendarIdentifier
    let storedAppId = UserDefaults.standard.string(forKey: Self.appCalendarIdDefaultsKey)
    let calendars = eventStore.calendars(for: .event).filter { $0.allowsContentModifications }
    let rows = calendars.map { calendar -> CalendarAccountRow in
      let isPrimary = (calendar.calendarIdentifier == defaultId)
      let isLocal = calendar.source.sourceType == .local
      let isAppOwned = (storedAppId != nil && calendar.calendarIdentifier == storedAppId)
      return CalendarAccountRow(
        id: calendar.calendarIdentifier,
        name: calendar.title.isEmpty ? calendar.calendarIdentifier : calendar.title,
        accountName: calendar.source.title,
        accountType: Self.sourceTypeLabel(calendar.source.sourceType),
        colorValue: Self.argbValue(from: calendar.cgColor),
        isPrimary: isPrimary,
        isLocal: isLocal,
        isAppOwned: isAppOwned
      )
    }
    return rows.sorted { a, b in
      let rankA = a.isPrimary ? 0 : (a.isAppOwned ? 2 : 1)
      let rankB = b.isPrimary ? 0 : (b.isAppOwned ? 2 : 1)
      if rankA != rankB { return rankA < rankB }
      return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
    }
  }

  private func createAppCalendar(displayName: String, colorValue: Int) throws -> CalendarAccountRow? {
    guard hasFullAccess() else {
      throw CalendarBridgeError(code: "permission_denied", message: "Calendar full access not granted.")
    }
    if let existingId = UserDefaults.standard.string(forKey: Self.appCalendarIdDefaultsKey),
       let existing = eventStore.calendar(withIdentifier: existingId),
       existing.allowsContentModifications {
      if existing.title != displayName {
        existing.title = displayName
      }
      if let cgColor = Self.makeCGColor(argb: colorValue) {
        existing.cgColor = cgColor
      }
      try? eventStore.saveCalendar(existing, commit: true)
      return listWritableCalendars().first { $0.id == existing.calendarIdentifier }
    }

    guard let source = resolveWritableSource() else {
      throw CalendarBridgeError(code: "no_writable_calendar", message: "No writable calendar source found.")
    }
    let calendar = EKCalendar(for: .event, eventStore: eventStore)
    calendar.title = displayName
    calendar.source = source
    if let cgColor = Self.makeCGColor(argb: colorValue) {
      calendar.cgColor = cgColor
    }
    try eventStore.saveCalendar(calendar, commit: true)
    UserDefaults.standard.set(calendar.calendarIdentifier, forKey: Self.appCalendarIdDefaultsKey)
    return listWritableCalendars().first { $0.id == calendar.calendarIdentifier }
  }

  private func resolveWritableSource() -> EKSource? {
    if let defaultSource = eventStore.defaultCalendarForNewEvents?.source {
      return defaultSource
    }
    let sources = eventStore.sources
    if let cloud = sources.first(where: { $0.sourceType == .calDAV }) {
      return cloud
    }
    if let exchange = sources.first(where: { $0.sourceType == .exchange }) {
      return exchange
    }
    return sources.first(where: { $0.sourceType == .local }) ?? sources.first
  }

  private func reconcile(
    events: [IncomingEvent],
    preferredCalendarId: String?,
    appCalendarName: String,
    appCalendarColor: Int,
    allowCreateFallback: Bool
  ) throws -> [String: Any?] {
    guard hasFullAccess() else {
      throw CalendarBridgeError(code: "permission_denied", message: "Calendar full access not granted.")
    }

    let target = try resolveTargetCalendar(
      preferredCalendarId: preferredCalendarId,
      appCalendarName: appCalendarName,
      appCalendarColor: appCalendarColor,
      allowCreateFallback: allowCreateFallback
    )

    guard let targetCalendar = target else {
      if events.isEmpty {
        _ = clearAllManagedEvents()
        return [
          "syncedCount": 0,
          "createdCount": 0,
          "updatedCount": 0,
          "deletedCount": 0,
          "calendarId": nil,
          "calendarName": nil,
        ]
      }
      throw CalendarBridgeError(code: "no_writable_calendar", message: "No writable calendar available.")
    }

    let stored = loadRecords()
    var liveByKey: [String: (event: EKEvent, eventId: String, fingerprint: String)] = [:]
    for (key, record) in stored {
      if let event = eventStore.event(withIdentifier: record.eventId) {
        liveByKey[key] = (event: event, eventId: record.eventId, fingerprint: record.fingerprint)
      }
    }

    var desiredByKey: [String: IncomingEvent] = [:]
    for item in events {
      desiredByKey[item.syncKey] = item
    }

    var createdCount = 0
    var updatedCount = 0
    var deletedCount = 0
    var pendingNew: [(IncomingEvent, EKEvent)] = []
    var nextRecords: [String: ManagedRecord] = [:]

    for (key, live) in liveByKey where desiredByKey[key] == nil {
      do {
        try eventStore.remove(live.event, span: .thisEvent, commit: false)
        deletedCount += 1
      } catch {
        // Ignore already-deleted events.
      }
    }

    for (key, desired) in desiredByKey {
      if let live = liveByKey[key],
         live.event.calendar?.calendarIdentifier == targetCalendar.calendarIdentifier {
        let resolvedEventId = live.event.eventIdentifier ?? live.eventId
        if live.fingerprint == desired.fingerprint {
          nextRecords[key] = ManagedRecord(
            syncKey: key,
            eventId: resolvedEventId,
            calendarId: targetCalendar.calendarIdentifier,
            fingerprint: desired.fingerprint,
            todoId: desired.todoId,
            occurrence: desired.occurrence,
            endAtMillis: desired.endAtMillis
          )
          continue
        }
        apply(desired, to: live.event, calendar: targetCalendar)
        try eventStore.save(live.event, span: .thisEvent, commit: false)
        updatedCount += 1
        nextRecords[key] = ManagedRecord(
          syncKey: key,
          eventId: resolvedEventId,
          calendarId: targetCalendar.calendarIdentifier,
          fingerprint: desired.fingerprint,
          todoId: desired.todoId,
          occurrence: desired.occurrence,
          endAtMillis: desired.endAtMillis
        )
        continue
      }

      if let live = liveByKey[key] {
        try? eventStore.remove(live.event, span: .thisEvent, commit: false)
        deletedCount += 1
      }

      let created = EKEvent(eventStore: eventStore)
      apply(desired, to: created, calendar: targetCalendar)
      try eventStore.save(created, span: .thisEvent, commit: false)
      createdCount += 1
      pendingNew.append((desired, created))
    }

    do {
      try eventStore.commit()
    } catch {
      eventStore.reset()
      throw error
    }

    for (desired, created) in pendingNew {
      if let identifier = created.eventIdentifier, !identifier.isEmpty {
        nextRecords[desired.syncKey] = ManagedRecord(
          syncKey: desired.syncKey,
          eventId: identifier,
          calendarId: targetCalendar.calendarIdentifier,
          fingerprint: desired.fingerprint,
          todoId: desired.todoId,
          occurrence: desired.occurrence,
          endAtMillis: desired.endAtMillis
        )
      }
    }

    saveRecords(nextRecords)
    return [
      "syncedCount": nextRecords.count,
      "createdCount": createdCount,
      "updatedCount": updatedCount,
      "deletedCount": deletedCount,
      "calendarId": targetCalendar.calendarIdentifier,
      "calendarName": targetCalendar.title,
    ]
  }

  private func resolveTargetCalendar(
    preferredCalendarId: String?,
    appCalendarName: String,
    appCalendarColor: Int,
    allowCreateFallback: Bool
  ) throws -> EKCalendar? {
    if let preferredId = preferredCalendarId,
       let preferred = eventStore.calendar(withIdentifier: preferredId),
       preferred.allowsContentModifications {
      return preferred
    }
    if let defaultCalendar = eventStore.defaultCalendarForNewEvents,
       defaultCalendar.allowsContentModifications {
      return defaultCalendar
    }
    if let firstWritable = eventStore.calendars(for: .event).first(where: { $0.allowsContentModifications }) {
      return firstWritable
    }
    if !allowCreateFallback {
      return nil
    }
    guard let created = try createAppCalendar(displayName: appCalendarName, colorValue: appCalendarColor) else {
      return nil
    }
    return eventStore.calendar(withIdentifier: created.id)
  }

  private func clearAllManagedEvents() -> Int {
    guard hasFullAccess() else { return 0 }
    let stored = loadRecords()
    var deleted = 0
    for record in stored.values {
      if let event = eventStore.event(withIdentifier: record.eventId) {
        do {
          try eventStore.remove(event, span: .thisEvent, commit: false)
          deleted += 1
        } catch {
          // Best-effort cleanup.
        }
      }
    }
    if deleted > 0 {
      do {
        try eventStore.commit()
      } catch {
        eventStore.reset()
      }
    }
    UserDefaults.standard.removeObject(forKey: Self.recordsDefaultsKey)
    return deleted
  }

  private func cancelOccurrence(todoId: String, occurrence: String?) {
    guard !todoId.isEmpty, hasFullAccess() else { return }
    var stored = loadRecords()
    var removedKeys: [String] = []
    for (key, record) in stored where record.todoId == todoId {
      let matches = occurrence == nil || record.occurrence == occurrence || key.hasSuffix(":snooze")
      if !matches { continue }
      if let event = eventStore.event(withIdentifier: record.eventId) {
        try? eventStore.remove(event, span: .thisEvent, commit: false)
      }
      removedKeys.append(key)
    }
    guard !removedKeys.isEmpty else { return }
    do {
      try eventStore.commit()
    } catch {
      eventStore.reset()
      return
    }
    for key in removedKeys {
      stored.removeValue(forKey: key)
    }
    saveRecords(stored)
  }

  private func apply(_ incoming: IncomingEvent, to event: EKEvent, calendar: EKCalendar) {
    event.calendar = calendar
    event.title = incoming.title
    event.notes = incoming.notes
    event.isAllDay = false
    event.startDate = Date(timeIntervalSince1970: Double(incoming.startAtMillis) / 1000.0)
    event.endDate = Date(timeIntervalSince1970: Double(incoming.endAtMillis) / 1000.0)
    event.timeZone = TimeZone.current
    event.availability = .free
    let encodedKey = incoming.syncKey.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? incoming.syncKey
    event.url = URL(string: "\(Self.urlPrefix)\(encodedKey)")
    event.alarms = incoming.alarmOffsetsMinutes.map { minutes in
      EKAlarm(relativeOffset: -TimeInterval(minutes * 60))
    }
  }

  private func loadRecords() -> [String: ManagedRecord] {
    guard let data = UserDefaults.standard.data(forKey: Self.recordsDefaultsKey),
          let list = try? JSONDecoder().decode([ManagedRecord].self, from: data) else {
      return [:]
    }
    var map: [String: ManagedRecord] = [:]
    for item in list {
      map[item.syncKey] = item
    }
    return map
  }

  private func saveRecords(_ records: [String: ManagedRecord]) {
    if records.isEmpty {
      UserDefaults.standard.removeObject(forKey: Self.recordsDefaultsKey)
      return
    }
    if let data = try? JSONEncoder().encode(Array(records.values)) {
      UserDefaults.standard.set(data, forKey: Self.recordsDefaultsKey)
    }
  }

  private static func sourceTypeLabel(_ type: EKSourceType) -> String {
    switch type {
    case .local: return "local"
    case .exchange: return "exchange"
    case .calDAV: return "caldav"
    case .mobileMe: return "icloud"
    case .subscribed: return "subscribed"
    case .birthdays: return "birthdays"
    @unknown default: return "other"
    }
  }

  private static func argbValue(from cgColor: CGColor?) -> Int? {
    guard let cgColor = cgColor else { return nil }
    let rgb = CGColorSpaceCreateDeviceRGB()
    guard let converted = cgColor.converted(to: rgb, intent: .defaultIntent, options: nil),
          let components = converted.components,
          components.count >= 3 else {
      return nil
    }
    let r = max(0, min(255, Int(round(components[0] * 255.0))))
    let g = max(0, min(255, Int(round(components[1] * 255.0))))
    let b = max(0, min(255, Int(round(components[2] * 255.0))))
    let a = components.count >= 4 ? max(0, min(255, Int(round(components[3] * 255.0)))) : 255
    return (a << 24) | (r << 16) | (g << 8) | b
  }

  private static func makeCGColor(argb: Int) -> CGColor? {
    let a = CGFloat((argb >> 24) & 0xFF) / 255.0
    let r = CGFloat((argb >> 16) & 0xFF) / 255.0
    let g = CGFloat((argb >> 8) & 0xFF) / 255.0
    let b = CGFloat(argb & 0xFF) / 255.0
    return CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [r, g, b, a])
  }
}

private struct CalendarBridgeError: Error {
  let code: String
  let message: String
}

private struct CalendarAccountRow {
  let id: String
  let name: String
  let accountName: String
  let accountType: String
  let colorValue: Int?
  let isPrimary: Bool
  let isLocal: Bool
  let isAppOwned: Bool

  func toMethodMap() -> [String: Any?] {
    [
      "id": id,
      "name": name,
      "accountName": accountName,
      "accountType": accountType,
      "colorValue": colorValue,
      "isPrimary": isPrimary,
      "isLocal": isLocal,
      "isAppOwned": isAppOwned,
    ]
  }
}

private struct IncomingEvent {
  let syncKey: String
  let todoId: String
  let occurrence: String
  let title: String
  let notes: String
  let startAtMillis: Int64
  let endAtMillis: Int64
  let alarmOffsetsMinutes: [Int]
  let fingerprint: String

  static func from(_ raw: [String: Any]) -> IncomingEvent? {
    guard let syncKey = (raw["syncKey"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
          !syncKey.isEmpty,
          let todoId = (raw["todoId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
          let title = (raw["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
          !title.isEmpty,
          let startAtMillis = (raw["startAtMillis"] as? NSNumber)?.int64Value,
          let endAtMillis = (raw["endAtMillis"] as? NSNumber)?.int64Value,
          endAtMillis > startAtMillis else {
      return nil
    }
    let occurrence = (raw["occurrence"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let notes = raw["notes"] as? String ?? ""
    let fingerprint = (raw["fingerprint"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let rawOffsets = raw["alarmOffsetsMinutes"] as? [NSNumber] ?? []
    let offsets = Array(Set(rawOffsets.map { $0.intValue }.filter { $0 >= 0 })).sorted()
    return IncomingEvent(
      syncKey: syncKey,
      todoId: todoId,
      occurrence: occurrence,
      title: title,
      notes: notes,
      startAtMillis: startAtMillis,
      endAtMillis: endAtMillis,
      alarmOffsetsMinutes: offsets,
      fingerprint: fingerprint
    )
  }
}

private struct ManagedRecord: Codable {
  let syncKey: String
  let eventId: String
  let calendarId: String
  let fingerprint: String
  let todoId: String
  let occurrence: String
  let endAtMillis: Int64
}
