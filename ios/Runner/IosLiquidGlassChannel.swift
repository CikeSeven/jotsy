import Flutter
import UIKit

/// 主引擎查询运行时与 SDK 的交集。旧 Xcode 编译时不引用玻璃类型。
enum IosLiquidGlassChannel {
  @MainActor static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "com.jotsy.diary/ios_liquid_glass",
      binaryMessenger: registrar.messenger()
    )
    #if compiler(>=6.2)
    // 同一引擎只允许一个原生弹层，旧系统依旧只响应能力查询。
    let modal: (FlutterMethodCall, @escaping FlutterResult) -> Void
    if #available(iOS 26.0, *) {
      let presenter = IosModalPresenter()
      modal = { call, result in
        presenter.handle(call, from: registrar.viewController, result: result)
      }
    } else {
      modal = { _, result in result(FlutterMethodNotImplemented) }
    }
    #endif
    channel.setMethodCallHandler { call, result in
      #if compiler(>=6.2)
      if call.method == "presentModal" || call.method == "dismissModal" {
        modal(call, result)
        return
      }
      #endif
      guard call.method == "isAvailable" else {
        result(FlutterMethodNotImplemented)
        return
      }
      result(isAvailable)
    }

    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      registrar.register(
        IosNativeTabBarFactory(messenger: registrar.messenger()),
        withId: IosNativeTabBarFactory.viewType
      )
      registrar.register(
        IosNativeCreateFabFactory(messenger: registrar.messenger()),
        withId: IosNativeCreateFabFactory.viewType
      )
      registrar.register(IosLiquidGlassIslandFactory(), withId: IosLiquidGlassIslandFactory.viewType)
      registrar.register(
        IosLiquidGlassButtonsFactory(messenger: registrar.messenger()),
        withId: IosLiquidGlassButtonsFactory.viewType
      )
    }
    #endif
  }

  private static var isAvailable: Bool {
    #if compiler(>=6.2)
    if #available(iOS 26.0, *) { return true }
    #endif
    return false
  }
}

#if compiler(>=6.2)
/// 标题浮岛、编辑工具栏与弹层共用的纯材质层。明暗切换由 Flutter 只重建背景层。
/// 只放大顶栏的合成范围。Flutter 按原岛命中，UIKit 也要把透明外沿和
/// 圆角留给下层；背景岛仍不接收触摸。非顶栏材质直接使用原视图。
final class IosTopBarGlassFrame: UIView {
  private let content: UIView
  private let outset: CGFloat

  static func wrap(_ content: UIView, outset: Double?) -> UIView {
    guard let outset, outset.isFinite, outset > 0 else { return content }
    return IosTopBarGlassFrame(content: content, outset: outset)
  }

  private init(content: UIView, outset: CGFloat) {
    self.content = content
    self.outset = outset
    super.init(frame: content.frame)
    clipsToBounds = true
    isAccessibilityElement = false
    addSubview(content)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func layoutSubviews() {
    super.layoutSubviews()
    content.frame = bounds.width > 2 * outset && bounds.height > 2 * outset
      ? bounds.insetBy(dx: outset, dy: outset) : .zero
  }

  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
    content.isUserInteractionEnabled && content.point(inside: convert(point, to: content), with: event)
  }
}

@available(iOS 26.0, *)
final class IosLiquidGlassIslandFactory: NSObject, FlutterPlatformViewFactory {
  static let viewType = "jotsy/ios_liquid_glass_island"

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(
    withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?
  ) -> FlutterPlatformView {
    let options = args as? [String: Any]
    return IosLiquidGlassIslandView(
      frame: frame,
      dark: options?["dark"] as? Bool,
      topBarOutset: options?["topBarOutset"] as? Double,
      cornerRadius: options?["cornerRadius"] as? Double,
      topCornersOnly: options?["topCornersOnly"] as? Bool ?? false
    )
  }
}

@available(iOS 26.0, *)
private final class IosLiquidGlassIslandView: NSObject, FlutterPlatformView {
  private let surface: UIView

  init(frame: CGRect, dark: Bool?, topBarOutset: Double?, cornerRadius: Double?, topCornersOnly: Bool) {
    let effect = UIGlassEffect(style: .regular)
    effect.isInteractive = false
    let glass = UIVisualEffectView(effect: effect)
    glass.frame = frame
    // 工具栏展开面板时高度会变化，圆角不能跟着高度放大；旧标题岛仍随尺寸成胶囊。
    if let cornerRadius, cornerRadius.isFinite, cornerRadius >= 0 {
      // 贴底面板让玻璃直接延伸到屏幕底边，不能只在 Flutter 侧裁剪透明圆角。
      glass.cornerConfiguration = topCornersOnly
        ? .uniformEdges(topRadius: .fixed(cornerRadius), bottomRadius: .fixed(0))
        : .uniformCorners(radius: .fixed(cornerRadius))
    } else {
      glass.cornerConfiguration = .capsule()
    }
    if let dark {
      glass.overrideUserInterfaceStyle = dark ? .dark : .light
    }
    // 按钮、菜单和读屏焦点都归 Flutter，不在材质层另建操作控件。
    glass.isUserInteractionEnabled = false
    glass.isAccessibilityElement = false
    glass.accessibilityElementsHidden = true
    surface = IosTopBarGlassFrame.wrap(glass, outset: topBarOutset)
    surface.isUserInteractionEnabled = false
    surface.accessibilityElementsHidden = true
    super.init()
  }

  func view() -> UIView { surface }
}
#endif

extension UIColor {
  convenience init(jotsyARGB argb: UInt32) {
    self.init(
      red: CGFloat((argb >> 16) & 255) / 255,
      green: CGFloat((argb >> 8) & 255) / 255,
      blue: CGFloat(argb & 255) / 255,
      alpha: CGFloat((argb >> 24) & 255) / 255
    )
  }
}
