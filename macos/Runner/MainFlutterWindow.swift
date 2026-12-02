import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private static let frameAutosaveKey = "MainFlutterWindow"
  private static let defaultContentSize = NSSize(width: 1280, height: 800)
  private static let minContentSize = NSSize(width: 400, height: 600)
  private static let desktopWindowChannelName = "com.jotsy.diary/desktop_window"

  private var desktopWindowChannel: FlutterMethodChannel?
  private var desiredFullScreen: Bool?
  private var isTransitioningFullScreen = false
  private var enteredFullScreenByApp = false
  private var fullScreenObservers: [NSObjectProtocol] = []

  deinit {
    let center = NotificationCenter.default
    for observer in fullScreenObservers {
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
    observeFullScreenNotifications()

    super.awakeFromNib()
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
