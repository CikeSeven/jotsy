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
