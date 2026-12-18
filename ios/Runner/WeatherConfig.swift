import Flutter
import Foundation

/// 延用 Android 的天气通道契约。只向主引擎提供打包时显式配置的字段；
/// 不读取用户设置、定位信息或签名文件，未配置时由上层选择降级路径。
enum WeatherConfig {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "com.jotsy.diary/config", binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      let key: String
      switch call.method {
      case "getQWeatherCredentialId": key = "JotsyQWeatherCredentialId"
      case "getQWeatherApiKey": key = "JotsyQWeatherApiKey"
      case "getQWeatherApiHost": key = "JotsyQWeatherApiHost"
      default:
        result(FlutterMethodNotImplemented)
        return
      }
      let value = (Bundle.main.object(forInfoDictionaryKey: key) as? String)?
        .trimmingCharacters(in: .whitespacesAndNewlines)
      guard let value, !value.isEmpty, !value.hasPrefix("$(") else {
        result(nil)
        return
      }
      result(value)
    }
  }
}
