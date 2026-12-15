import Flutter
import UIKit

/// 主引擎查询运行时与 SDK 的交集。旧 Xcode 编译时不引用玻璃类型。
enum IosLiquidGlassChannel {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "com.jotsy.diary/ios_liquid_glass",
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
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
/// 标题浮岛与编辑工具栏共用的纯材质层。明暗切换由 Flutter 只重建背景层。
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
      cornerRadius: options?["cornerRadius"] as? Double
    )
  }
}

@available(iOS 26.0, *)
private final class IosLiquidGlassIslandView: NSObject, FlutterPlatformView {
  private let glass: UIVisualEffectView

  init(frame: CGRect, dark: Bool?, cornerRadius: Double?) {
    let effect = UIGlassEffect(style: .regular)
    effect.isInteractive = false
    glass = UIVisualEffectView(effect: effect)
    super.init()
    glass.frame = frame
    // 工具栏展开面板时高度会变化，圆角不能跟着高度放大；旧标题岛仍随尺寸成胶囊。
    if let cornerRadius, cornerRadius.isFinite, cornerRadius >= 0 {
      glass.cornerConfiguration = .uniformCorners(radius: .fixed(cornerRadius))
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
  }

  func view() -> UIView { glass }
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
