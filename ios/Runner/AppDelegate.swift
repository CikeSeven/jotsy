import Darwin
import Flutter
import UIKit
import UserNotifications
import WebKit
// 待办提醒：通知按钮在后台 isolate 里处理，要给它注册插件。
import flutter_local_notifications

@main
@objc class AppDelegate: FlutterAppDelegate {
  private var memoryChannel: FlutterMethodChannel?
  private var memoryObservers: [NSObjectProtocol] = []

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
    // 待办提醒：通知上的“完成 / 稍后提醒”在后台 isolate 里处理，让它也能
    // 调用插件；应用在前台时照样弹出通知（见 flutter_local_notifications）。
    FlutterLocalNotificationsPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    GeneratedPluginRegistrant.register(with: self)
    if let registrar = registrar(forPlugin: "JotsyBackupFileSaver") {
      BackupFileSaver.register(with: registrar)
    }
    if let registrar = registrar(forPlugin: "JotsyLocalBackupFolder") {
      LocalBackupFolder.register(with: registrar)
    }
    if let registrar = registrar(forPlugin: "JotsyWebCookies") {
      registerWebCookies(with: registrar)
    }
    if let registrar = registrar(forPlugin: "JotsyNotifications") {
      registerNotifications(with: registrar)
    }
    if let registrar = registrar(forPlugin: "JotsyScreenWake") {
      registerScreenWake(with: registrar)
    }
    if let registrar = registrar(forPlugin: "JotsyMemory") {
      registerMemory(with: registrar)
    }
    observeMemoryLifecycle()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private func observeMemoryLifecycle() {
    let center = NotificationCenter.default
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
        forName: UIApplication.didEnterBackgroundNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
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
