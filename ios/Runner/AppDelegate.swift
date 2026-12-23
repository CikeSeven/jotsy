#if canImport(CoreHaptics)
import CoreHaptics
#endif
import Darwin
import Flutter
import UIKit
import UserNotifications
import WebKit
// 待办提醒：通知按钮在后台 isolate 里处理，要给它注册插件。
import flutter_local_notifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let appSwitcherPrivacy = AppSwitcherPrivacy()
  private var memoryChannel: FlutterMethodChannel?
  private var memoryObservers: [NSObjectProtocol] = []
  private var holdHapticPlayerStorage: AnyObject?

  deinit {
    let center = NotificationCenter.default
    for observer in memoryObservers {
      center.removeObserver(observer)
    }
  }

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // 严格收紧共享 URLCache 内存上限，避免在 iOS Jetsam 约束下常驻大块 HTTP 缓存。
    URLCache.shared = URLCache(
      memoryCapacity: 2 * 1024 * 1024,
      diskCapacity: 16 * 1024 * 1024,
      diskPath: nil
    )
    UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    observeMemoryLifecycle()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    // 通知按钮可在后台 isolate 中调用插件，后台引擎有独立的注册表。
    FlutterLocalNotificationsPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    // Main storyboard 创建 Scene 时，主引擎才可用于注册插件和原生通道。
    let registry = engineBridge.pluginRegistry
    GeneratedPluginRegistrant.register(with: registry)
    if let registrar = registry.registrar(forPlugin: "JotsyBackupFileSaver") {
      BackupFileSaver.register(with: registrar)
    }
    if let registrar = registry.registrar(forPlugin: "JotsyLocalBackupFolder") {
      LocalBackupFolder.register(with: registrar)
    }
    if let registrar = registry.registrar(forPlugin: "JotsyDiaryCameraCapture") {
      DiaryCameraCapture.register(with: registrar)
    }
    if let registrar = registry.registrar(forPlugin: "JotsyImageTranscode") {
      ImageTranscode.register(with: registrar)
    }
    if let registrar = registry.registrar(forPlugin: "JotsyVideoTools") {
      VideoTools.register(with: registrar)
    }
    if let registrar = registry.registrar(forPlugin: "JotsyLocationGeocoder") {
      LocationGeocoder.register(with: registrar)
    }
    if let registrar = registry.registrar(forPlugin: "JotsyWeatherConfig") {
      WeatherConfig.register(with: registrar)
    }
    if let registrar = registry.registrar(forPlugin: "JotsyWebCookies") {
      registerWebCookies(with: registrar)
    }
    if let registrar = registry.registrar(forPlugin: "JotsyNotifications") {
      registerNotifications(with: registrar)
    }
    if let registrar = registry.registrar(forPlugin: "JotsySystemCalendar") {
      SystemCalendarBridge.register(with: registrar)
    }
    if let registrar = registry.registrar(forPlugin: "JotsyScreenWake") {
      registerScreenWake(with: registrar)
    }
    if let registrar = registry.registrar(forPlugin: "JotsyHoldHaptics") {
      registerHoldHaptics(with: registrar)
    }
    if let registrar = registry.registrar(forPlugin: "JotsyMemory") {
      registerMemory(with: registrar)
    }
    if let registrar = registry.registrar(forPlugin: "JotsyDiagnosticLogs") {
      registerDiagnosticLogs(with: registrar)
    }
    if let registrar = registry.registrar(forPlugin: "JotsyLanSync") {
      registerLanSync(with: registrar)
    }
    // 顶栏使用所有支持版本均有的 UIKit 模糊，独立于 iOS 26 液态玻璃探测。
    if let registrar = registry.registrar(forPlugin: "JotsyTopBarBlur") {
      registrar.register(
        IosTopBarBlurFactory(messenger: registrar.messenger()), withId: IosTopBarBlurFactory.viewType
      )
    }
    if let registrar = registry.registrar(forPlugin: "JotsyIosLiquidGlass") {
      IosLiquidGlassChannel.register(with: registrar)
    }
  }

  private func registerDiagnosticLogs(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "com.jotsy.diary/diagnostic_logs",
      binaryMessenger: registrar.messenger()
    )
    // 旧版测试包可能已经写过日志。启动时保护已有目录，不为未录制的用户创建目录。
    _ = try? Self.diagnosticLogDirectory(create: false)
    channel.setMethodCallHandler { call, result in
      guard call.method == "prepareDirectory" else {
        result(FlutterMethodNotImplemented)
        return
      }
      do {
        result(try Self.diagnosticLogDirectory(create: true)?.path)
      } catch {
        result(FlutterError(code: "log_directory", message: nil, details: nil))
      }
    }
  }

  private static func diagnosticLogDirectory(create: Bool) throws -> URL? {
    let files = FileManager.default
    let documents = try files.url(
      for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: create
    )
    var directory = documents.appendingPathComponent("diagnostic_logs", isDirectory: true)
    if create {
      try files.createDirectory(at: directory, withIntermediateDirectories: true)
    } else if !files.fileExists(atPath: directory.path) {
      return nil
    }
    // 仅排除日志子目录。设置失败时不允许 Dart 将本轮日志写入可备份的位置。
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try directory.setResourceValues(values)
    return directory
  }

  private func registerLanSync(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "com.jotsy.diary/lan_sync",
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      guard call.method == "noBackupDirectory" else {
        result(FlutterMethodNotImplemented)
        return
      }
      do {
        let support = try FileManager.default.url(
          for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        result(try Self.lanSyncNoBackupDirectory(in: support).path)
      } catch {
        result(FlutterError(code: "lan_sync_directory", message: nil, details: nil))
      }
    }
  }

  static func lanSyncNoBackupDirectory(in applicationSupport: URL) throws -> URL {
    let files = FileManager.default
    var directory = applicationSupport.appendingPathComponent("lan_sync_no_backup", isDirectory: true)
    try files.createDirectory(at: directory, withIntermediateDirectories: true)
    let attributes = try files.attributesOfItem(atPath: directory.path)
    guard attributes[.type] as? FileAttributeType == .typeDirectory else {
      throw CocoaError(.fileWriteFileExists)
    }
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try directory.setResourceValues(values)
    return directory
  }

  private func observeMemoryLifecycle() {
    let center = NotificationCenter.default
    // 内存警告仍由进程接收，触觉取消和退后台清理跟随窗口所在的 Scene。
    memoryObservers = [
      center.addObserver(
        forName: UIApplication.didReceiveMemoryWarningNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        guard let self = self else { return }
        self.purgeNativeMemory(includeWebKit: true)
        self.memoryChannel?.invokeMethod("onMemoryPressure", arguments: ["level": "pressure"])
      },
      center.addObserver(
        forName: UIScene.willDeactivateNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        self?.cancelHoldHaptics()
      },
      center.addObserver(
        forName: UIScene.didEnterBackgroundNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        self?.cancelHoldHaptics()
        self?.purgeNativeMemory(includeWebKit: true)
      },
    ]
  }

  private func registerMemory(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "com.jotsy.diary/memory",
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "trimMemory":
        let args = call.arguments as? [String: Any]
        let level = args?["level"] as? String ?? "postWork"
        self?.purgeNativeMemory(includeWebKit: level != "postWork")
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    memoryChannel = channel
  }

  private func purgeNativeMemory(includeWebKit: Bool) {
    URLCache.shared.removeAllCachedResponses()
    if includeWebKit {
      DispatchQueue.main.async {
        WKWebsiteDataStore.default().removeData(
          ofTypes: [WKWebsiteDataTypeMemoryCache],
          modifiedSince: .distantPast
        ) {}
      }
    }
    _ = malloc_zone_pressure_relief(nil, 0)
  }

  /// 专注计时期间保持屏幕常亮。
  private func registerScreenWake(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "com.jotsy.diary/screen_wake",
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "setKeepScreenOn":
        let args = call.arguments as? [String: Any]
        let enabled = args?["enabled"] as? Bool ?? false
        DispatchQueue.main.async {
          UIApplication.shared.isIdleTimerDisabled = enabled
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// 长按确认按钮时的持续渐强触觉反馈（CoreHaptics，iOS 13+）。
  private func registerHoldHaptics(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "com.jotsy.diary/hold_haptics",
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(false)
        return
      }
      #if canImport(CoreHaptics)
      if #available(iOS 13.0, *) {
        let player = self.resolveHoldHapticPlayer()
        switch call.method {
        case "startHold":
          let args = call.arguments as? [String: Any]
          let durationMs = (args?["durationMs"] as? NSNumber)?.intValue ?? 0
          let startProgress = (args?["startProgress"] as? NSNumber)?.doubleValue ?? 0.0
          result(player.startHold(durationMs: durationMs, startProgress: startProgress))
        case "cancelHold":
          player.cancel()
          result(nil)
        case "completeHold":
          result(player.complete())
        default:
          result(FlutterMethodNotImplemented)
        }
        return
      }
      #endif
      switch call.method {
      case "startHold", "completeHold":
        result(false)
      case "cancelHold":
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func cancelHoldHaptics() {
    #if canImport(CoreHaptics)
    if #available(iOS 13.0, *) {
      (holdHapticPlayerStorage as? HoldHapticPlayer)?.cancel()
    }
    #endif
  }

  #if canImport(CoreHaptics)
  @available(iOS 13.0, *)
  private func resolveHoldHapticPlayer() -> HoldHapticPlayer {
    if let existing = holdHapticPlayerStorage as? HoldHapticPlayer {
      return existing
    }
    let created = HoldHapticPlayer()
    holdHapticPlayerStorage = created
    return created
  }
  #endif

  /// 待办提醒：打开本应用的系统设置页。
  private func registerNotifications(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "com.jotsy.diary/notifications",
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "openNotificationSettings":
        guard let url = URL(string: UIApplication.openSettingsURLString) else {
          result(false)
          return
        }
        UIApplication.shared.open(url) { opened in result(opened) }
      case "registerTodoCategory":
        guard let args = call.arguments as? [String: Any],
          let id = args["id"] as? String,
          let rows = args["actions"] as? [[String: String]] else {
          result(FlutterError(code: "invalid_category", message: nil, details: nil))
          return
        }
        let actions = rows.compactMap { row -> UNNotificationAction? in
          guard let id = row["id"], let title = row["title"] else { return nil }
          return UNNotificationAction(identifier: id, title: title, options: [])
        }
        let center = UNUserNotificationCenter.current()
        center.getNotificationCategories { current in
          var categories = Set(current.filter { $0.identifier != id })
          categories.insert(UNNotificationCategory(
            identifier: id, actions: actions, intentIdentifiers: [], options: []
          ))
          center.setNotificationCategories(categories)
          DispatchQueue.main.async { result(nil) }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// 云端笔记导入：读取网页视图（默认数据存储）中对某个 https 地址生效的
  /// Cookie，拼成请求头格式返回；webview_flutter 没有读取接口。
  private func registerWebCookies(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "com.jotsy.diary/web_cookies",
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "getCookies":
        guard let arguments = call.arguments as? [String: Any],
          let raw = arguments["url"] as? String,
          let url = URL(string: raw),
          url.scheme == "https",
          let host = url.host?.lowercased() else {
          result(FlutterError(code: "invalid_url", message: "Only https URLs are supported.", details: nil))
          return
        }
        let path = url.path.isEmpty ? "/" : url.path
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
          let matched = cookies.filter { cookie in
            let domain = cookie.domain.lowercased()
            let bare = domain.hasPrefix(".") ? String(domain.dropFirst()) : domain
            let domainMatches = host == bare || host.hasSuffix("." + bare)
            return domainMatches && path.hasPrefix(cookie.path)
          }
          let header = matched.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
          result(header.isEmpty ? nil : header)
        }
      case "flush":
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}

#if canImport(CoreHaptics)
/// 基于 CoreHaptics 的长按“连续递进小震动”播放器（iOS 13+）。
///
/// 由多颗瞬态微震颗粒组成（间隔由 74ms 渐密至 42ms，强度 0.26 → 0.84、锐度
/// 0.52 → 0.86），结尾留出 40ms 收口空隙后由干脆的瞬态冲击落定，松手或退后台即停。
@available(iOS 13.0, *)
private final class HoldHapticPlayer {
  private var engine: CHHapticEngine?
  private var activePlayer: CHHapticPatternPlayer?

  private func ensureEngine() -> CHHapticEngine? {
    guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else {
      return nil
    }
    if engine == nil {
      do {
        let created = try CHHapticEngine()
        created.isAutoShutdownEnabled = true
        created.resetHandler = { [weak self] in
          self?.activePlayer = nil
          try? self?.engine?.start()
        }
        created.stoppedHandler = { [weak self] _ in
          self?.activePlayer = nil
        }
        engine = created
      } catch {
        return nil
      }
    }
    do {
      try engine?.start()
      return engine
    } catch {
      return nil
    }
  }

  func startHold(durationMs: Int, startProgress: Double) -> Bool {
    guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else {
      return false
    }
    cancel()
    let clampedMs = min(max(durationMs, 0), 10_000)
    let clampedProgress = min(max(startProgress, 0.0), 1.0)
    let leadIn: TimeInterval = (clampedProgress <= 0.01 && clampedMs > 120) ? 0.045 : 0.0
    let activeSec = Double(clampedMs) / 1000.0 - leadIn - 0.040
    if activeSec < 0.015 {
      return true
    }
    guard let engine = ensureEngine() else {
      return false
    }

    var events: [CHHapticEvent] = []
    events.reserveCapacity(14)
    var elapsed: TimeInterval = 0.0
    while elapsed <= activeSec {
      let frac = min(max(elapsed / activeSec, 0.0), 1.0)
      let p = clampedProgress + (1.0 - clampedProgress) * frac
      let intensity = Float(0.26 + (0.84 - 0.26) * pow(p, 1.35))
      let sharpness = Float(0.52 + (0.86 - 0.52) * pow(p, 1.1))
      events.append(
        CHHapticEvent(
          eventType: .hapticTransient,
          parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
          ],
          relativeTime: leadIn + elapsed
        )
      )
      let stepInterval = 0.074 - 0.032 * pow(p, 1.1)
      elapsed += max(0.042, stepInterval)
    }

    guard !events.isEmpty else {
      return true
    }

    do {
      let pattern = try CHHapticPattern(events: events, parameters: [])
      let player = try engine.makePlayer(with: pattern)
      try player.start(atTime: CHHapticTimeImmediate)
      activePlayer = player
      return true
    } catch {
      return false
    }
  }

  func cancel() {
    if let player = activePlayer {
      try? player.stop(atTime: CHHapticTimeImmediate)
      activePlayer = nil
    }
  }

  func complete() -> Bool {
    guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else {
      return false
    }
    cancel()
    guard let engine = ensureEngine() else {
      return false
    }
    let snap = CHHapticEvent(
      eventType: .hapticTransient,
      parameters: [
        CHHapticEventParameter(parameterID: .hapticIntensity, value: 1.0),
        CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.75),
      ],
      relativeTime: 0
    )
    do {
      let pattern = try CHHapticPattern(events: [snap], parameters: [])
      let player = try engine.makePlayer(with: pattern)
      try player.start(atTime: CHHapticTimeImmediate)
      activePlayer = player
      return true
    } catch {
      return false
    }
  }
}
#endif
