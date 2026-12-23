import Flutter
import UIKit

#if compiler(>=6.2)
@available(iOS 26.0, *)
final class IosNativeTabBarFactory: NSObject, FlutterPlatformViewFactory {
  static let viewType = "com.jotsy.diary/ios_native_tab_bar"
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
    IosNativeTabBarView(
      frame: frame,
      state: args as? [String: Any] ?? [:],
      channel: FlutterMethodChannel(
        name: "\(Self.viewType)_\(viewId)", binaryMessenger: messenger
      )
    )
  }
}

/// 只在 Flutter 的平台视图容器里绘制 UIKit 底栏。Flutter 持有首页导航状态，
/// 此处应用首帧快照与后续字段差异，并把原生用户操作发回同一个实例通道。
@available(iOS 26.0, *)
private final class IosNativeTabBarView: NSObject, FlutterPlatformView, UITabBarDelegate {
  private let container: PassthroughTabBarContainerView
  private let tabBar = UITabBar()
  private let channel: FlutterMethodChannel
  private var state: [String: Any] = [:]
  private var rows: [[String: String]] = []
  private var plus: InlineCreateIsland?
  private var target: TabBarLayout?

  init(frame: CGRect, state: [String: Any], channel: FlutterMethodChannel) {
    container = PassthroughTabBarContainerView(frame: frame)
    self.channel = channel
    super.init()

    container.backgroundColor = .clear
    container.isOpaque = false
    container.clipsToBounds = false
    container.traitOverrides.horizontalSizeClass = .compact
    tabBar.clipsToBounds = false
    tabBar.itemPositioning = .fill
    tabBar.delegate = self
    container.tabBar = tabBar
    container.addSubview(tabBar)

    apply(state, initial: true)
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "updateState" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let changes = call.arguments as? [String: Any] else {
        result(FlutterError(code: "invalid_state", message: nil, details: nil))
        return
      }
      self?.apply(changes, initial: false)
      result(nil)
    }
  }

  deinit {
    channel.setMethodCallHandler(nil)
  }

  func view() -> UIView { container }

  func tabBar(_ tabBar: UITabBar, didSelect item: UITabBarItem) {
    // 此时系统透镜已起步。用 Flutter 预送的目标几何立即接上，避免等切页的
    // 第一帧绘制完成后才改变栏宽。回传时相同的目标会被去重。
    if let action = state["inlineAction"] as? [String: Any],
       let ids = action["visibleTabIds"] as? [String], let id = item.accessibilityIdentifier {
      let visible = ids.contains(id)
      let current = action["visible"] as? Bool == true
      let key = current == visible ? "layout" : "alternateLayout"
      if let layout = TabBarLayout(state[key], actionVisible: visible), layout != target {
        plus?.isUserInteractionEnabled = false
        transition(to: layout, animated: true)
      }
    }
    channel.invokeMethod(
      "onTabTapped", arguments: ["index": item.tag, "id": item.accessibilityIdentifier ?? ""]
    )
  }

  private func apply(_ changes: [String: Any], initial: Bool) {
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
    if let accent = changes["accentColor"] as? NSNumber {
      tabBar.tintColor = UIColor(jotsyARGB: accent.uint32Value)
    }

    let action = state["inlineAction"] as? [String: Any]
    let visible = action?["enabled"] as? Bool == true && action?["visible"] as? Bool == true
    if action != nil, plus == nil {
      let island = InlineCreateIsland()
      island.onTap = { [weak self] in
        self?.channel.invokeMethod("onInlineCreateTap", arguments: nil)
      }
      island.onLongPress = { [weak self] in
        self?.channel.invokeMethod("onInlineCreateLongPress", arguments: nil)
      }
      plus = island
      container.actionView = island
      container.addSubview(island)
    }
    plus?.configure(action, visible: visible, tint: tabBar.tintColor)

    if changes["selectedIndex"] != nil || changes["items"] != nil ||
        changes["showLabels"] != nil || changes["labelMode"] != nil {
      updateTabs(changes)
    }
    // 主题和可用状态的更新可能先于最新的选中项抵达，不能用旧几何覆盖正在进行的切换。
    if changes["layout"] != nil, let layout = TabBarLayout(state["layout"], actionVisible: visible) {
      transition(to: layout, animated: !initial && changes["items"] == nil)
    }
    if action == nil, plus?.isHidden == true { removePlus() }
  }

  private func removePlus() {
    plus?.removeFromSuperview()
    plus = nil
  }

  private func transition(to layout: TabBarLayout, animated: Bool) {
    guard layout != target else { return }
    let previous = target
    target = layout
    let rtl = state["rtl"] as? Bool == true
    if let plus = plus, plus.isHidden, layout.actionVisible {
      // 首次出现时也从胶囊的外缘展开，不从尚未布局的原点飞入。
      plus.place(in: layout, collapsedAt: previous?.pill ?? layout.pill, rtl: rtl)
      plus.isHidden = false
    }
    let update = {
      self.tabBar.frame = layout.tabFrame
      self.tabBar.layoutIfNeeded()
      self.plus?.place(in: layout, collapsedAt: layout.actionVisible ? nil : layout.pill, rtl: rtl)
    }
    let finish: (Bool) -> Void = { [weak self] finished in
      guard finished, let self = self, self.target == layout, !layout.actionVisible else { return }
      self.plus?.isHidden = true
      if !(self.state["inlineAction"] is [String: Any]) {
        self.removePlus()
      }
    }
    if animated, state["reduceMotion"] as? Bool != true, !UIAccessibility.isReduceMotionEnabled,
       let duration = state["animationDuration"] as? Double {
      UIView.animate(
        springDuration: duration, bounce: 0,
        options: [.beginFromCurrentState, .allowUserInteraction],
        animations: update, completion: finish
      )
    } else {
      UIView.performWithoutAnimation(update)
      finish(true)
    }
  }

  private func updateTabs(_ changes: [String: Any]) {
    let newRows = changes["items"] as? [[String: Any]]
    if let newRows = newRows {
      rows = newRows.map { $0.compactMapValues { $0 as? String } }
    }
    let index = min(max(state["selectedIndex"] as? Int ?? 0, 0), rows.count - 1)
    let labelMode = state["labelMode"] as? String
    let showLabels = state["showLabels"] as? Bool ?? true
    func title(at offset: Int) -> String? {
      showLabels && (labelMode != "selected" || offset == index) ? rows[offset]["label"] : nil
    }
    if newRows != nil || changes["showLabels"] != nil || changes["labelMode"] != nil {
      // UIKit 带文字与纯图标的布局不同。创建一批项时直接提供标题，
      // 避免先按纯图标排版、再补文字导致未选中项的文字基线偏低。
      tabBar.items = rows.enumerated().map { index, row in
        let image = row["sfSymbol"].flatMap { UIImage(systemName: $0) }
          ?? UIImage(systemName: "circle")
        let item = UITabBarItem(title: title(at: index), image: image, tag: index)
        item.accessibilityIdentifier = row["id"]
        item.accessibilityLabel = row["label"]
        return item
      }
    }
    let items = tabBar.items ?? []
    if labelMode == "selected", changes["selectedIndex"] != nil {
      for (offset, item) in items.enumerated() {
        let label = title(at: offset)
        if item.title != label { item.title = label }
      }
    }
    let selected = index >= 0 ? items[index] : nil
    if tabBar.selectedItem !== selected { tabBar.selectedItem = selected }
  }
}

private struct TabBarLayout: Equatable {
  // 独立 UITabBar 在可见的 62pt 胶囊左右、底部各留有 21pt 系统边距。
  static let gutter: CGFloat = 21
  let pill: CGRect
  let actionCenter: CGPoint
  let actionVisible: Bool

  init?(_ payload: Any?, actionVisible: Bool) {
    guard let geometry = payload as? [Double], geometry.count == 5 else { return nil }
    pill = CGRect(x: geometry[0], y: geometry[1], width: geometry[2], height: geometry[3])
    actionCenter = CGPoint(x: geometry[4] + pill.height / 2, y: pill.midY)
    self.actionVisible = actionVisible
  }

  var tabFrame: CGRect {
    CGRect(x: pill.minX - Self.gutter, y: pill.minY,
           width: pill.width + 2 * Self.gutter, height: pill.height + Self.gutter)
  }
}

private final class PassthroughTabBarContainerView: UIView {
  weak var tabBar: UITabBar?
  weak var actionView: UIView?

  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    guard isUserInteractionEnabled, !isHidden, alpha > 0.01 else { return nil }

    if let action = actionView, action.isUserInteractionEnabled {
      let local = convert(point, to: action)
      if !action.isHidden, UIBezierPath(ovalIn: action.bounds).contains(local) {
        return action.hitTest(local, with: event)
      }
    }
    guard let tabBar = tabBar else { return nil }
    // 命中按 UIKit 当帧绘制的轮廓，避免弹簧中途使用已到终点的 frame。
    let frame = tabBar.layer.presentation()?.frame ?? tabBar.frame
    let gutter = TabBarLayout.gutter
    let pill = frame.inset(by: UIEdgeInsets(top: 0, left: gutter, bottom: gutter, right: gutter))
    guard !pill.isEmpty,
          UIBezierPath(roundedRect: pill, cornerRadius: pill.height / 2).contains(point)
    else { return nil }
    // 连点时系统各项已经按目标宽度排版。按当前可见位置映射回目标坐标，
    // 让手指落在正在移动的图标上时仍命中该项。
    let fraction = (point.x - pill.minX) / pill.width
    let localX = gutter + fraction * (tabBar.bounds.width - 2 * gutter)
    return tabBar.hitTest(CGPoint(x: localX, y: point.y - pill.minY), with: event)
  }
}

@available(iOS 26.0, *)
private final class InlineCreateIsland: UIVisualEffectView {
  private let glass = UIGlassEffect(style: .regular)
  private let button = UIButton(type: .system)
  private lazy var longPress = UILongPressGestureRecognizer(
    target: self, action: #selector(didLongPress(_:))
  )
  var onTap: (() -> Void)?
  var onLongPress: (() -> Void)?

  init() {
    super.init(effect: nil)
    glass.isInteractive = true
    cornerConfiguration = .capsule()
    isHidden = true

    let symbol = UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold)
    button.setImage(UIImage(systemName: "plus", withConfiguration: symbol), for: .normal)
    button.frame = contentView.bounds
    button.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    button.alpha = 0
    button.addTarget(self, action: #selector(didTap), for: .touchUpInside)
    button.addGestureRecognizer(longPress)
    contentView.addSubview(button)
  }

  required init?(coder: NSCoder) { nil }

  func configure(_ action: [String: Any]?, visible: Bool, tint: UIColor) {
    isUserInteractionEnabled = visible && action?["interactive"] as? Bool == true
    accessibilityElementsHidden = !visible
    // 切页时仅拦住操作。切换 UIButton 的 disabled 状态会令加号先变灰再闪回主色。
    button.tintColor = tint
    button.accessibilityLabel = action?["label"] as? String
    let hint = action?["longPressHint"] as? String
    button.accessibilityHint = hint
    longPress.isEnabled = isUserInteractionEnabled && action?["hasLongPress"] as? Bool == true
    if longPress.isEnabled, let hint = hint {
      button.accessibilityCustomActions = [UIAccessibilityCustomAction(name: hint) { [weak self] _ in
        guard let self = self, self.longPress.isEnabled else { return false }
        self.activateLongPress()
        return true
      }]
    } else {
      button.accessibilityCustomActions = nil
    }
  }

  func place(in layout: TabBarLayout, collapsedAt pill: CGRect?, rtl: Bool) {
    let diameter = layout.pill.height
    bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
    // 圆钮和栏宽使用同一条弹簧。从收拢端到展开端，圆钮靠内一侧始终
    // 跟随胶囊外缘，避免玻璃重叠产生双重折射。非零缩放保证变换可逆。
    if let pill = pill {
      center = CGPoint(x: rtl ? pill.minX : pill.maxX, y: pill.midY)
      transform = CGAffineTransform(scaleX: 0.01, y: 0.01)
      // 同时收掉玻璃采样，防止最后几帧在胶囊边缘残留高光点。
      effect = nil
      button.alpha = 0
    } else {
      center = layout.actionCenter
      transform = .identity
      effect = glass
      button.alpha = 1
    }
  }

  @objc private func didTap() {
    if isUserInteractionEnabled { onTap?() }
  }

  @objc private func didLongPress(_ recognizer: UILongPressGestureRecognizer) {
    if recognizer.state == .began, isUserInteractionEnabled { activateLongPress() }
  }

  private func activateLongPress() {
    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    onLongPress?()
  }
}
#endif
