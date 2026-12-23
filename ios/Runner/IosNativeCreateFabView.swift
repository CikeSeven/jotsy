import Flutter
import UIKit

#if compiler(>=6.2)
@available(iOS 26.0, *)
final class IosNativeCreateFabFactory: NSObject, FlutterPlatformViewFactory {
  static let viewType = "com.jotsy.diary/ios_native_create_fab"
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(
    withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?
  ) -> FlutterPlatformView {
    IosNativeCreateFabView(
      frame: frame,
      state: args as? [String: Any] ?? [:],
      channel: FlutterMethodChannel(
        name: "\(Self.viewType)_\(viewId)", binaryMessenger: messenger
      )
    )
  }
}

/// Flutter 负责浮动位置及可用状态；UIKit 保留原生玻璃按压形变和读屏动作。
@available(iOS 26.0, *)
private final class IosNativeCreateFabView: NSObject, FlutterPlatformView {
  private let container: CreateCapsuleContainer
  private let button = UIButton(type: .system)
  private let channel: FlutterMethodChannel
  private var state: [String: Any] = [:]
  private lazy var longPress = UILongPressGestureRecognizer(
    target: self, action: #selector(didLongPress(_:))
  )

  init(frame: CGRect, state: [String: Any], channel: FlutterMethodChannel) {
    container = CreateCapsuleContainer(frame: frame)
    self.channel = channel
    super.init()
    container.backgroundColor = .clear
    container.isOpaque = false
    container.clipsToBounds = false
    button.frame = container.bounds
    button.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    button.accessibilityIdentifier = "home_create_fab"
    container.addSubview(button)
    button.addTarget(self, action: #selector(didTap), for: .primaryActionTriggered)
    button.addGestureRecognizer(longPress)
    apply(state)

    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "updateState" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let changes = call.arguments as? [String: Any] else {
        result(FlutterError(code: "invalid_state", message: nil, details: nil))
        return
      }
      self?.apply(changes)
      result(nil)
    }
  }

  deinit {
    channel.setMethodCallHandler(nil)
  }

  func view() -> UIView { container }

  private func apply(_ changes: [String: Any]) {
    state.merge(changes) { _, new in new }

    if let dark = changes["brightness"] as? String {
      container.overrideUserInterfaceStyle = dark == "dark" ? .dark : .light
    }
    if let highContrast = changes["highContrast"] as? Bool {
      container.traitOverrides.accessibilityContrast = highContrast ? .high : .normal
    }
    if let rtl = changes["rtl"] as? Bool {
      container.semanticContentAttribute = rtl ? .forceRightToLeft : .forceLeftToRight
    }
    if changes["label"] != nil || changes["fontSize"] != nil ||
        changes["accentColor"] != nil {
      // 使用与底栏并排按钮相近的透光玻璃；主色留给加号和文字。
      var configuration = UIButton.Configuration.glass()
      configuration.cornerStyle = .capsule
      configuration.title = state["label"] as? String
      configuration.titleLineBreakMode = .byTruncatingTail
      configuration.image = UIImage(systemName: "plus")
      configuration.preferredSymbolConfigurationForImage = .init(
        pointSize: 20, weight: .semibold
      )
      configuration.imagePadding = 8
      configuration.contentInsets = .init(top: 0, leading: 18, bottom: 0, trailing: 18)
      let fontSize = state["fontSize"] as? Double ?? 15
      configuration.titleTextAttributesTransformer = .init { defaults in
        var attributes = defaults
        attributes.font = .systemFont(ofSize: fontSize, weight: .semibold)
        return attributes
      }
      if let argb = state["accentColor"] as? NSNumber {
        let foreground = UIColor(jotsyARGB: argb.uint32Value)
        configuration.baseForegroundColor = foreground
        configuration.imageColorTransformer = .init { _ in foreground }
      }
      button.configuration = configuration
      button.accessibilityLabel = configuration.title
    }

    let interactive = state["interactive"] as? Bool == true
    container.isUserInteractionEnabled = interactive
    container.accessibilityElementsHidden = !interactive
    let hint = state["longPressHint"] as? String
    longPress.isEnabled = interactive && hint != nil
    button.accessibilityHint = hint
    if let hint = hint, interactive {
      button.accessibilityCustomActions = [UIAccessibilityCustomAction(name: hint) { [weak self] _ in
        self?.activateLongPress() ?? false
      }]
    } else {
      button.accessibilityCustomActions = nil
    }
  }

  @objc private func didTap() {
    if container.isUserInteractionEnabled {
      channel.invokeMethod("onCreateTap", arguments: nil)
    }
  }

  @objc private func didLongPress(_ recognizer: UILongPressGestureRecognizer) {
    if recognizer.state == .began { _ = activateLongPress() }
  }

  private func activateLongPress() -> Bool {
    guard longPress.isEnabled else { return false }
    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    channel.invokeMethod("onCreateLongPress", arguments: nil)
    return true
  }
}

private final class CreateCapsuleContainer: UIView {
  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
    UIBezierPath(roundedRect: bounds, cornerRadius: bounds.height / 2).contains(point)
  }
}
#endif
