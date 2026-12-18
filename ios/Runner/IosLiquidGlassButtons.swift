import Flutter
import UIKit

#if compiler(>=6.2)
/// Flutter 提供动作快照与页面布局。按钮图标、触摸、按压反馈和读屏均归 UIKit，
/// 原生菜单选择与普通点击分开回传 ID，业务与导航仍由页面处理。
@available(iOS 26.0, *)
final class IosLiquidGlassButtonsFactory: NSObject, FlutterPlatformViewFactory {
  static let viewType = "jotsy/ios_liquid_glass_buttons"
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
    IosLiquidGlassButtonsView(
      frame: frame,
      state: args as? [String: Any] ?? [:],
      channel: FlutterMethodChannel(
        name: "\(Self.viewType)_\(viewId)", binaryMessenger: messenger
      )
    )
  }
}

@available(iOS 26.0, *)
private final class IosLiquidGlassButtonsView: NSObject, FlutterPlatformView {
  private let group: GlassButtonGroup
  private let surface: UIView
  private let channel: FlutterMethodChannel

  init(frame: CGRect, state: [String: Any], channel: FlutterMethodChannel) {
    group = GlassButtonGroup(frame: frame)
    surface = IosTopBarGlassFrame.wrap(group, outset: state["topBarOutset"] as? Double)
    self.channel = channel
    super.init()
    group.onAction = { [weak self] id in
      guard let self else { return }
      if let activation = self.group.activation(for: id) {
        self.channel.invokeMethod("onAction", arguments: [
          "id": id, "activation": activation,
        ])
      } else {
        self.channel.invokeMethod("onAction", arguments: id)
      }
    }
    group.onMenuAction = { [weak self] id in
      self?.channel.invokeMethod("onMenuAction", arguments: id)
    }
    group.apply(state)
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "updateState" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let changes = call.arguments as? [String: Any] else {
        result(FlutterError(code: "invalid_state", message: nil, details: nil))
        return
      }
      self?.group.apply(changes)
      result(nil)
    }
  }

  deinit {
    channel.setMethodCallHandler(nil)
  }

  func view() -> UIView { surface }
}

@available(iOS 26.0, *)
final class GlassButtonGroup: UIView {
  var onAction: ((String) -> Void)?
  var onMenuAction: ((String) -> Void)?
  private var back = false
  private var toolbar = false
  private var barHeight: CGFloat = 0
  private static let toolbarRadius = 18.0
  private var glass: UIVisualEffectView?
  private var items: [GlassAction] = []
  private var buttons: [String: UIButton] = [:]

  func apply(_ changes: [String: Any]) {
    // 弹层或滑出动画可能在手指松开前接管。停掉跟踪而不是禁用每个按钮，
    // 让遮罩下面的图标保持原色，返回时也不必重新创建整组玻璃。
    if let interactive = changes["interactive"] as? Bool, interactive != isUserInteractionEnabled {
      isUserInteractionEnabled = interactive
      accessibilityElementsHidden = !interactive
      if !interactive {
        cancelInteractions()
      }
    }
    if let dark = changes["dark"] as? Bool {
      overrideUserInterfaceStyle = dark ? .dark : .light
    }
    if let rtl = changes["rtl"] as? Bool {
      semanticContentAttribute = rtl ? .forceRightToLeft : .forceLeftToRight
      setNeedsLayout()
    }
    if let height = changes["barHeight"] as? Double {
      barHeight = height.isFinite ? max(0, height) : 0
      setNeedsLayout()
    }
    let newToolbar = changes["toolbar"] as? Bool ?? toolbar
    let newBack = !newToolbar && (changes["back"] as? Bool ?? back)
    let rows = changes["items"] as? [[String: Any]]
    let toolbarChanged = newToolbar != toolbar
    guard rows != nil || newBack != back || toolbarChanged else { return }
    let previous = items
    let modeChanged = newBack != back || toolbarChanged
    toolbar = newToolbar
    back = newBack
    if let rows {
      var ids = Set<String>()
      items = rows.compactMap { GlassAction($0, toolbar: toolbar) }
        .filter { ids.insert($0.id).inserted }
    } else if toolbarChanged {
      // 工具栏和顶栏的命中几何不同，没有新快照时不响应旧格子。
      items = []
    }
    if back { items = Array(items.prefix(1)) }
    let ids = Set(items.map(\.id))
    for id in buttons.keys where toolbarChanged || !ids.contains(id) {
      let button = buttons.removeValue(forKey: id)
      if let button { cancelInteraction(on: button) }
      button?.removeFromSuperview()
    }

    // 返回键自带玻璃；动作组只共享一片可互动的玻璃，不给各格再套玻璃。
    if back || (!toolbar && items.isEmpty) {
      glass?.removeFromSuperview()
      glass = nil
    } else if glass == nil {
      let effect = UIGlassEffect(style: .regular)
      effect.isInteractive = true
      let capsule = UIVisualEffectView(effect: effect)
      addSubview(capsule)
      glass = capsule
    }
    if let glass, modeChanged || previous.isEmpty {
      glass.cornerConfiguration = toolbar
        ? .uniformCorners(radius: .fixed(Self.toolbarRadius)) : .capsule()
    }
    let host = glass?.contentView ?? self
    // 按 ID 复用，插入、重排和状态更新不重复注册 target，也不重置读屏焦点。
    for item in items {
      let button: UIButton
      if let existing = buttons[item.id] {
        button = existing
      } else {
        button = toolbar ? GlassToolbarButton(frame: .zero) : GlassTopBarButton(type: .system)
        button.accessibilityIdentifier = item.id
        buttons[item.id] = button
      }
      if button.superview !== host { host.addSubview(button) }
      let old = previous.first { $0.id == item.id }
      if !item.enabled || old?.activation != item.activation ||
        (old?.menu == nil) != (item.menu == nil) {
        cancelInteraction(on: button)
      }
      if modeChanged || old != item { item.configure(button, back: back) }
      if toolbarChanged || old == nil || old?.menu != item.menu {
        configureActivation(button, menu: item.menu)
      }
    }
    accessibilityElements = items.compactMap { buttons[$0.id] }
    setNeedsLayout()
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    if window == nil { cancelInteractions() }
  }

  private func cancelInteractions() {
    for button in buttons.values { cancelInteraction(on: button) }
  }

  private func cancelInteraction(on button: UIButton) {
    button.cancelTracking(with: nil)
    button.contextMenuInteraction?.dismissMenu()
  }

  func activation(for id: String) -> Int? {
    items.first { $0.id == id }?.activation
  }

  private func configureActivation(_ button: UIButton, menu: GlassMenu?) {
    // 同一格可在普通动作与菜单之间切换。打开菜单本身绝不触发普通动作。
    button.removeTarget(self, action: #selector(activate(_:)), for: .primaryActionTriggered)
    guard let menu else {
      button.contextMenuInteraction?.dismissMenu()
      button.showsMenuAsPrimaryAction = false
      button.menu = nil
      button.addTarget(self, action: #selector(activate(_:)), for: .primaryActionTriggered)
      return
    }
    menu.install(on: button) { [weak self, weak button] actionID in
      // UIKit 持有展开时的菜单副本；换篇或按钮移除后不能再执行旧版本操作。
      guard let self, self.isUserInteractionEnabled, let button, button.isEnabled,
            let id = button.accessibilityIdentifier,
            self.buttons[id] === button,
            self.items.first(where: { $0.id == id })?.menu?.allows(actionID) == true else { return }
      self.onMenuAction?(actionID)
    }
  }

  @objc private func activate(_ button: UIButton) {
    guard isUserInteractionEnabled, button.isEnabled,
          let id = button.accessibilityIdentifier, buttons[id] === button,
          let item = items.first(where: { $0.id == id }), item.menu == nil else {
      return
    }
    onAction?(id)
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    glass?.frame = bounds
    guard !items.isEmpty else { return }
    let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
    if toolbar {
      // 面板动画只改变外壳高度，整排按钮始终锚在可见卡片的底部。
      for item in items {
        buttons[item.id]?.frame = item.slot?.frame(in: bounds, barHeight: barHeight, rtl: rtl) ?? .zero
      }
      return
    }
    // Flutter 决定整个岛的实时宽度（常态每格 48pt），不加系统工具栏边距。
    let width = bounds.width / CGFloat(items.count)
    for (index, item) in items.enumerated() {
      let slot = rtl ? items.count - 1 - index : index
      buttons[item.id]?.frame = CGRect(
        x: CGFloat(slot) * width, y: 0, width: width, height: bounds.height
      )
    }
  }

  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
    guard isUserInteractionEnabled, !items.isEmpty, bounds.contains(point) else { return false }
    if toolbar {
      // 面板区域需要完整透传给 Flutter；这里和 Dart 侧同时限制命中，
      // 不能让底下整片交互玻璃抢走上方颜色面板、输入框和滚动手势。
      guard point.y >= bounds.maxY - barHeight,
            UIBezierPath(roundedRect: bounds, cornerRadius: Self.toolbarRadius).contains(point)
      else { return false }
      let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
      return items.contains { item in
        guard item.enabled, let slot = item.slot else { return false }
        return slot.frame(in: bounds, barHeight: barHeight, rtl: rtl).contains(point)
      }
    }
    return UIBezierPath(roundedRect: bounds, cornerRadius: min(bounds.width, bounds.height) / 2)
      .contains(point)
  }
}

@available(iOS 26.0, *)
private final class GlassTopBarButton: UIButton {
  // 菜单和按钮反馈由 UIKit 处理，打开菜单时正文仍持有输入法的 first responder。
  override var canBecomeFirstResponder: Bool { false }
}
#endif
