import CoreText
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
  private let channel: FlutterMethodChannel

  init(frame: CGRect, state: [String: Any], channel: FlutterMethodChannel) {
    group = GlassButtonGroup(frame: frame)
    self.channel = channel
    super.init()
    group.onAction = { [weak self] id in
      self?.channel.invokeMethod("onAction", arguments: id)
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

  func view() -> UIView { group }
}

@available(iOS 26.0, *)
final class GlassButtonGroup: UIView {
  var onAction: ((String) -> Void)?
  var onMenuAction: ((String) -> Void)?
  private var back = false
  private var glass: UIVisualEffectView?
  private var items: [GlassAction] = []
  private var buttons: [String: UIButton] = [:]

  func apply(_ changes: [String: Any]) {
    if let dark = changes["dark"] as? Bool {
      overrideUserInterfaceStyle = dark ? .dark : .light
    }
    if let rtl = changes["rtl"] as? Bool {
      semanticContentAttribute = rtl ? .forceRightToLeft : .forceLeftToRight
      setNeedsLayout()
    }
    let newBack = changes["back"] as? Bool ?? back
    let rows = changes["items"] as? [[String: Any]]
    guard rows != nil || newBack != back else { return }
    let previous = items
    let modeChanged = newBack != back
    back = newBack
    if let rows {
      var ids = Set<String>()
      items = rows.compactMap(GlassAction.init).filter { ids.insert($0.id).inserted }
    }
    if back { items = Array(items.prefix(1)) }
    let ids = Set(items.map(\.id))
    for id in buttons.keys where !ids.contains(id) {
      let button = buttons.removeValue(forKey: id)
      button?.contextMenuInteraction?.dismissMenu()
      button?.cancelTracking(with: nil)
      button?.removeFromSuperview()
    }

    // 返回键自带玻璃；动作组只共享一片可互动的玻璃，不给各格再套玻璃。
    if back || items.isEmpty {
      glass?.removeFromSuperview()
      glass = nil
    } else if glass == nil {
      let effect = UIGlassEffect(style: .regular)
      effect.isInteractive = true
      let capsule = UIVisualEffectView(effect: effect)
      capsule.cornerConfiguration = .capsule()
      addSubview(capsule)
      glass = capsule
    }
    let host = glass?.contentView ?? self
    // 按 ID 复用，插入、重排和状态更新不重复注册 target，也不重置读屏焦点。
    for item in items {
      let button: UIButton
      if let existing = buttons[item.id] {
        button = existing
      } else {
        button = UIButton(type: .system)
        button.accessibilityIdentifier = item.id
        buttons[item.id] = button
      }
      if button.superview !== host { host.addSubview(button) }
      let old = previous.first { $0.id == item.id }
      if modeChanged || old != item { item.configure(button, back: back) }
      if old == nil || old?.menu != item.menu {
        configureActivation(button, menu: item.menu)
      }
      if !item.enabled { button.contextMenuInteraction?.dismissMenu() }
    }
    accessibilityElements = items.compactMap { buttons[$0.id] }
    setNeedsLayout()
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
      guard let self, let button, button.isEnabled, let id = button.accessibilityIdentifier,
            self.buttons[id] === button,
            self.items.first(where: { $0.id == id })?.menu?.allows(actionID) == true else { return }
      self.onMenuAction?(actionID)
    }
  }

  @objc private func activate(_ button: UIButton) {
    guard button.isEnabled, let id = button.accessibilityIdentifier, buttons[id] === button else {
      return
    }
    onAction?(id)
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard !items.isEmpty else { return }
    glass?.frame = bounds
    // Flutter 决定整个岛的实时宽度（常态每格 48pt），不加系统工具栏边距。
    let width = bounds.width / CGFloat(items.count)
    let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
    for (index, item) in items.enumerated() {
      let slot = rtl ? items.count - 1 - index : index
      buttons[item.id]?.frame = CGRect(
        x: CGFloat(slot) * width, y: 0, width: width, height: bounds.height
      )
    }
  }

  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
    guard !items.isEmpty, bounds.contains(point) else { return false }
    return UIBezierPath(roundedRect: bounds, cornerRadius: min(bounds.width, bounds.height) / 2)
      .contains(point)
  }
}

@available(iOS 26.0, *)
private struct GlassAction: Equatable {
  let id: String
  let label: String
  let enabled: Bool
  let codePoint: Int
  let fontFamily: String
  let size: CGFloat
  let color: UInt32
  let menu: GlassMenu?

  init?(_ row: [String: Any]) {
    guard let id = row["id"] as? String, !id.isEmpty,
          let label = row["label"] as? String,
          let enabled = row["enabled"] as? Bool,
          let codePoint = row["codePoint"] as? Int,
          let family = row["fontFamily"] as? String,
          let size = row["size"] as? Double, size.isFinite, size > 0, size <= 48,
          let color = row["color"] as? NSNumber else { return nil }
    self.id = id
    self.label = label
    self.enabled = enabled
    self.codePoint = codePoint
    fontFamily = family
    self.size = size
    self.color = color.uint32Value
    menu = (row["menu"] as? [[String: Any]]).map(GlassMenu.init)
  }

  @MainActor func configure(_ button: UIButton, back: Bool) {
    let tint = UIColor(jotsyARGB: color)
    var configuration: UIButton.Configuration = back ? .glass() : .plain()
    configuration.cornerStyle = .capsule
    configuration.contentInsets = .zero
    configuration.baseForegroundColor = tint
    let image = GlassGlyph.image(family: fontFamily, codePoint: codePoint, size: size)
      ?? UIImage(systemName: back ? "chevron.left" : "questionmark",
                 withConfiguration: UIImage.SymbolConfiguration(pointSize: size))
    configuration.image = back ? image?.imageFlippedForRightToLeftLayoutDirection() : image
    // 停用色由 Flutter 主题给出（例如保存成功的主色对勾），不要再灰化一次。
    if !enabled { configuration.imageColorTransformer = .init { _ in tint } }
    button.configuration = configuration
    button.isEnabled = enabled && menu?.isEmpty != true
    button.accessibilityLabel = label
  }
}

/// 只从本应用打包的清单取字体。用 CGFont 直接读字形，不全局注册字体，
/// 避免和 Flutter 字体子集或系统中同名的不同版本冲突。
enum GlassGlyph {
  private static let assets: [String: String] = {
    guard let url = assetURL("FontManifest.json"), let data = try? Data(contentsOf: url),
          let manifest = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
    else { return [:] }
    var result: [String: String] = [:]
    for entry in manifest {
      guard let family = entry["family"] as? String,
            family.hasPrefix("packages/font_awesome_flutter/"),
            let fonts = entry["fonts"] as? [[String: Any]],
            let asset = fonts.first?["asset"] as? String else { continue }
      result[family] = asset
      result[(family as NSString).lastPathComponent] = asset
    }
    return result
  }()
  @MainActor private static var fonts: [String: CGFont] = [:]
  @MainActor private static let images = NSCache<NSString, UIImage>()

  private static func assetURL(_ asset: String) -> URL? {
    Bundle.main.url(forResource: FlutterDartProject.lookupKey(forAsset: asset), withExtension: nil)
  }

  @MainActor static func image(family: String, codePoint: Int, size: CGFloat) -> UIImage? {
    guard size.isFinite, size > 0, size <= 48, let asset = assets[family],
          let scalar = Unicode.Scalar(codePoint) else { return nil }
    // 菜单版本或选中项改变时复用模板图；明暗与危险色由 UIKit 着色。
    let key = "\(asset):\(codePoint):\(size)" as NSString
    if let image = images.object(forKey: key) { return image }
    if fonts[asset] == nil {
      guard let url = assetURL(asset), let provider = CGDataProvider(url: url as CFURL) else {
        return nil
      }
      fonts[asset] = CGFont(provider)
    }
    guard let font = fonts[asset] else { return nil }
    let ctFont = CTFontCreateWithGraphicsFont(font, size, nil, nil)
    let characters = Array(String(scalar).utf16)
    var glyphs = [CGGlyph](repeating: 0, count: characters.count)
    guard CTFontGetGlyphsForCharacters(ctFont, characters, &glyphs, characters.count),
          glyphs[0] != 0, let path = CTFontCreatePathForGlyph(ctFont, glyphs[0], nil) else {
      return nil
    }
    let box = path.boundingBoxOfPath
    guard !box.isEmpty else { return nil }
    let canvas = CGSize(width: ceil(box.width), height: ceil(box.height))
    let image = UIGraphicsImageRenderer(size: canvas).image { renderer in
      let context = renderer.cgContext
      context.translateBy(x: canvas.width / 2 - box.midX, y: canvas.height / 2 + box.midY)
      context.scaleBy(x: 1, y: -1)
      context.addPath(path)
      context.fillPath()
    }.withRenderingMode(.alwaysTemplate)
    images.setObject(image, forKey: key)
    return image
  }
}
#endif
