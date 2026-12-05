import Cocoa
import Darwin
import FlutterMacOS
import Network
import UserNotifications

class MainFlutterWindow: NSWindow {
  private static let frameAutosaveKey = "MainFlutterWindow"
  private static let defaultContentSize = NSSize(width: 1280, height: 800)
  private static let minContentSize = NSSize(width: 400, height: 600)
  private static let desktopWindowChannelName = "com.jotsy.diary/desktop_window"
  private static let memoryChannelName = "com.jotsy.diary/memory"
  private static let lanSyncChannelName = "com.jotsy.diary/lan_sync"

  private var desktopWindowChannel: FlutterMethodChannel?
  private var memoryChannel: FlutterMethodChannel?
  private var lanSyncChannel: FlutterMethodChannel?
  private var lanSyncKeepAliveActivity: NSObjectProtocol?
  private var lanSyncTransferActivity: NSObjectProtocol?
  private var lanSyncWakeObserver: NSObjectProtocol?
  private var lanSyncPathMonitor: NWPathMonitor?
  private var lastLanSyncNetworkSignature: String?
  private var memoryPressureSource: DispatchSourceMemoryPressure?
  private var backgroundTrimWorkItem: DispatchWorkItem?
  private var desiredFullScreen: Bool?
  private var isTransitioningFullScreen = false
  private var enteredFullScreenByApp = false
  private var fullScreenObservers: [NSObjectProtocol] = []
  private var memoryObservers: [NSObjectProtocol] = []

  deinit {
    backgroundTrimWorkItem?.cancel()
    memoryPressureSource?.cancel()
    lanSyncPathMonitor?.cancel()
    lanSyncPathMonitor = nil
    setLanSyncKeepAlive(false)
    setLanSyncTransferActive(false)
    if let wakeObserver = lanSyncWakeObserver {
      NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
      lanSyncWakeObserver = nil
    }
    let center = NotificationCenter.default
    for observer in fullScreenObservers {
      center.removeObserver(observer)
    }
    for observer in memoryObservers {
      center.removeObserver(observer)
    }
  }

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    // Match Linux/Windows minimum logical viewport so compact layouts never clip.
    self.contentMinSize = Self.minContentSize
    self.collectionBehavior.insert(.fullScreenPrimary)

    if !self.setFrameUsingName(Self.frameAutosaveKey) {
      var targetSize = Self.defaultContentSize
      if let visibleFrame = (self.screen ?? NSScreen.main)?.visibleFrame {
        let contentBounds = self.contentRect(forFrameRect: visibleFrame)
        targetSize.width = min(
          targetSize.width,
          max(Self.minContentSize.width, contentBounds.width)
        )
        targetSize.height = min(
          targetSize.height,
          max(Self.minContentSize.height, contentBounds.height)
        )
      }
      self.setContentSize(targetSize)
      self.center()
    }
    self.setFrameAutosaveName(Self.frameAutosaveKey)

    RegisterGeneratedPlugins(registry: flutterViewController)
    LocalBackupFolder.register(
      with: flutterViewController.registrar(forPlugin: "JotsyLocalBackupFolder")
    )
    registerDesktopWindowChannel(with: flutterViewController)
    registerMemoryChannel(with: flutterViewController)
    registerLanSyncChannel(with: flutterViewController)
    registerTodoNotificationCategories(with: flutterViewController)
    observeFullScreenNotifications()
    observeMemoryLifecycle()
    observeLanSyncSystemEvents()

    super.awakeFromNib()
  }

  private func registerLanSyncChannel(with controller: FlutterViewController) {
    let registrar = controller.registrar(forPlugin: "JotsyLanSync")
    let channel = FlutterMethodChannel(
      name: Self.lanSyncChannelName,
      binaryMessenger: registrar.messenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case "setBackgroundKeepAlive":
        let args = call.arguments as? [String: Any]
        let enabled = args?["enabled"] as? Bool ?? false
        self.setLanSyncKeepAlive(enabled)
        result(true)
      case "updateBackgroundNotice":
        result(nil)
      case "setTransferActive":
        let args = call.arguments as? [String: Any]
        let active = args?["active"] as? Bool ?? false
        self.setLanSyncTransferActive(active)
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.lanSyncChannel = channel
  }

  /// Disables macOS App Nap throttling while LAN sync background mode is enabled so
  /// minimized / hidden windows keep sending UDP beacons and answering TCP connections,
  /// while still allowing the Mac to sleep normally when idle.
  private func setLanSyncKeepAlive(_ enabled: Bool) {
    if enabled {
      guard lanSyncKeepAliveActivity == nil else { return }
      lanSyncKeepAliveActivity = ProcessInfo.processInfo.beginActivity(
        options: [.userInitiatedAllowingIdleSystemSleep, .suddenTerminationDisabled],
        reason: "Jotsy LAN Sync background service"
      )
    } else if let activity = lanSyncKeepAliveActivity {
      ProcessInfo.processInfo.endActivity(activity)
      lanSyncKeepAliveActivity = nil
    }
  }

  /// Prevents idle system sleep strictly during an active LAN sync session transfer.
  private func setLanSyncTransferActive(_ active: Bool) {
    if active {
      guard lanSyncTransferActivity == nil else { return }
      lanSyncTransferActivity = ProcessInfo.processInfo.beginActivity(
        options: [.userInitiated, .idleSystemSleepDisabled],
        reason: "Jotsy LAN Sync active transfer"
      )
    } else if let activity = lanSyncTransferActivity {
      ProcessInfo.processInfo.endActivity(activity)
      lanSyncTransferActivity = nil
    }
  }

  private func observeLanSyncSystemEvents() {
    lanSyncWakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.didWakeNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      self?.lanSyncChannel?.invokeMethod("onSystemWake", arguments: nil)
    }

    let monitor = NWPathMonitor()
    monitor.pathUpdateHandler = { [weak self] path in
      let interfaces = path.availableInterfaces
        .map { "\($0.name):\($0.type)" }
        .sorted()
        .joined(separator: ",")
      let signature = "\(path.status)|\(interfaces)"
      DispatchQueue.main.async {
        guard let self = self else { return }
        if self.lastLanSyncNetworkSignature == nil {
          self.lastLanSyncNetworkSignature = signature
          return
        }
        if signature != self.lastLanSyncNetworkSignature {
          self.lastLanSyncNetworkSignature = signature
          self.lanSyncChannel?.invokeMethod("onNetworkChanged", arguments: nil)
        }
      }
    }
    monitor.start(queue: DispatchQueue(label: "com.jotsy.diary.lan_sync.network_monitor"))
    self.lanSyncPathMonitor = monitor
  }

  private func registerTodoNotificationCategories(with controller: FlutterViewController) {
    let channel = FlutterMethodChannel(
      name: "com.jotsy.diary/notifications",
      binaryMessenger: controller.engine.binaryMessenger
    )
    channel.setMethodCallHandler { call, result in
      guard call.method == "registerTodoCategory" else {
        result(FlutterMethodNotImplemented)
        return
      }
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
    }
  }

  private func registerMemoryChannel(with controller: FlutterViewController) {
    let registrar = controller.registrar(forPlugin: "JotsyMemory")
    let channel = FlutterMethodChannel(
      name: Self.memoryChannelName,
      binaryMessenger: registrar.messenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case "trimMemory":
        let args = call.arguments as? [String: Any]
        let level = args?["level"] as? String ?? "postWork"
        self.purgeNativeMemory(clearUrlCache: level != "postWork")
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.memoryChannel = channel
  }

  private func observeMemoryLifecycle() {
    let source = DispatchSource.makeMemoryPressureSource(
      eventMask: [.warning, .critical],
      queue: .main
    )
    source.setEventHandler { [weak self] in
      guard let self = self else { return }
      self.memoryChannel?.invokeMethod("onMemoryPressure", arguments: ["level": "pressure"])
      self.purgeNativeMemory()
    }
    source.resume()
    self.memoryPressureSource = source

    let center = NotificationCenter.default
    memoryObservers = [
      center.addObserver(
        forName: NSApplication.didHideNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        self?.scheduleBackgroundTrim()
      },
      center.addObserver(
        forName: NSWindow.didMiniaturizeNotification,
        object: self,
        queue: .main
      ) { [weak self] _ in
        self?.scheduleBackgroundTrim()
      },
      center.addObserver(
        forName: NSApplication.didUnhideNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        self?.cancelBackgroundTrim()
      },
      center.addObserver(
        forName: NSWindow.didDeminiaturizeNotification,
        object: self,
        queue: .main
      ) { [weak self] _ in
        self?.cancelBackgroundTrim()
      },
    ]
  }

  private func scheduleBackgroundTrim() {
    backgroundTrimWorkItem?.cancel()
    let work = DispatchWorkItem { [weak self] in
      guard let self = self else { return }
      if NSApp.isHidden || self.isMiniaturized {
        self.memoryChannel?.invokeMethod("onMemoryPressure", arguments: ["level": "background"])
        self.purgeNativeMemory()
      }
    }
    backgroundTrimWorkItem = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: work)
  }

  private func cancelBackgroundTrim() {
    backgroundTrimWorkItem?.cancel()
    backgroundTrimWorkItem = nil
  }

  private func purgeNativeMemory(clearUrlCache: Bool = true) {
    if clearUrlCache {
      URLCache.shared.removeAllCachedResponses()
    }
    _ = malloc_zone_pressure_relief(nil, 0)
  }

  private func registerDesktopWindowChannel(with controller: FlutterViewController) {
    let registrar = controller.registrar(forPlugin: "JotsyDesktopWindow")
    let channel = FlutterMethodChannel(
      name: Self.desktopWindowChannelName,
      binaryMessenger: registrar.messenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case "setFullScreen":
        guard let args = call.arguments as? [String: Any],
              let enabled = args["enabled"] as? Bool else {
          result(
            FlutterError(
              code: "INVALID_ARGS",
              message: "Expected a map with boolean 'enabled'.",
              details: nil
            )
          )
          return
        }
        self.handleSetFullScreen(enabled)
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.desktopWindowChannel = channel
  }

  private func observeFullScreenNotifications() {
    let center = NotificationCenter.default
    fullScreenObservers = [
      center.addObserver(
        forName: NSWindow.willEnterFullScreenNotification,
        object: self,
        queue: .main
      ) { [weak self] _ in
        self?.isTransitioningFullScreen = true
      },
      center.addObserver(
        forName: NSWindow.willExitFullScreenNotification,
        object: self,
        queue: .main
      ) { [weak self] _ in
        self?.isTransitioningFullScreen = true
      },
      center.addObserver(
        forName: NSWindow.didEnterFullScreenNotification,
        object: self,
        queue: .main
      ) { [weak self] _ in
        guard let self = self else { return }
        self.isTransitioningFullScreen = false
        if self.desiredFullScreen == true {
          self.desiredFullScreen = nil
        } else {
          self.applyPendingFullScreenIfIdle()
        }
      },
      center.addObserver(
        forName: NSWindow.didExitFullScreenNotification,
        object: self,
        queue: .main
      ) { [weak self] _ in
        guard let self = self else { return }
        self.isTransitioningFullScreen = false
        if self.desiredFullScreen != true {
          self.desiredFullScreen = nil
          self.enteredFullScreenByApp = false
        } else {
          self.applyPendingFullScreenIfIdle()
        }
      },
    ]
  }

  private func handleSetFullScreen(_ enabled: Bool) {
    let currentlyFullScreen = self.styleMask.contains(.fullScreen)
    if enabled {
      if currentlyFullScreen && !self.isTransitioningFullScreen {
        // Already fullscreen (user-initiated or active); do not claim ownership
        // so exiting zen mode preserves user-initiated fullscreen.
        self.desiredFullScreen = nil
        return
      }
      self.enteredFullScreenByApp = true
      self.desiredFullScreen = true
    } else {
      guard self.enteredFullScreenByApp else {
        self.desiredFullScreen = nil
        return
      }
      if !currentlyFullScreen && !self.isTransitioningFullScreen {
        self.enteredFullScreenByApp = false
        self.desiredFullScreen = nil
        return
      }
      self.desiredFullScreen = false
    }
    self.applyPendingFullScreenIfIdle()
  }

  private func applyPendingFullScreenIfIdle() {
    guard !self.isTransitioningFullScreen, let target = self.desiredFullScreen else {
      return
    }
    let currentlyFullScreen = self.styleMask.contains(.fullScreen)
    if currentlyFullScreen == target {
      self.desiredFullScreen = nil
      if !target {
        self.enteredFullScreenByApp = false
      }
      return
    }
    // Let AppKit's willEnter/willExit notifications flip isTransitioningFullScreen
    // so a refused transition cannot leave the flag stuck at true.
    self.toggleFullScreen(nil)
  }
}
