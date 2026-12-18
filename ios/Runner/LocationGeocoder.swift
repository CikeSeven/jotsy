import CoreLocation
import Flutter
import UIKit

/// 接收 geolocator 已授权取得的 WGS84 坐标，只做一次系统逆地理编码。
/// 不申请权限、不启动定位、不记录坐标；只返回日记地址层级所需的字段。
final class LocationGeocoder: NSObject, FlutterPlugin {
  private var active: (geocoder: CLGeocoder, timeout: DispatchWorkItem, result: FlutterResult)?

  override init() {
    super.init()
    NotificationCenter.default.addObserver(
      self, selector: #selector(enteredBackground(_:)),
      name: UIApplication.didEnterBackgroundNotification, object: nil
    )
  }

  @objc private func enteredBackground(_ notification: Notification) {
    // 不能只在回调时检查 applicationState：回包前可能已经重新回到前台。
    cancel(code: "unavailable")
  }

  private func cancel(code: String) {
    guard let request = active else { return }
    active = nil
    request.timeout.cancel()
    request.geocoder.cancelGeocode()
    request.result(FlutterError(code: code, message: nil, details: nil))
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "com.jotsy.diary/location_geocoder",
      binaryMessenger: registrar.messenger()
    )
    registrar.addMethodCallDelegate(LocationGeocoder(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "reverseGeocode" else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard let args = call.arguments as? [String: Any],
      let latitude = args["latitude"] as? Double,
      let longitude = args["longitude"] as? Double,
      CLLocationCoordinate2DIsValid(CLLocationCoordinate2D(latitude: latitude, longitude: longitude))
    else {
      result(FlutterError(code: "invalid_position", message: nil, details: nil))
      return
    }
    guard UIApplication.shared.applicationState != .background, active == nil else {
      result(FlutterError(code: "unavailable", message: nil, details: nil))
      return
    }

    // 日记允许离线切换到道路与门牌层级，不能从一行本地化地址反向拆词。
    // CLGeocoder 在最低支持的 iOS 15 上也能返回这些独立字段。
    let geocoder = CLGeocoder()
    let location = CLLocation(latitude: latitude, longitude: longitude)
    // 系统回调和超时都在主队列。先清空 active 再取消，防止迟到的回调
    // 重复完成 FlutterResult，或把下一次重试误认为上一次请求。
    let timeout = DispatchWorkItem { [weak self, weak geocoder] in
      guard let self, let geocoder, self.active?.geocoder === geocoder else { return }
      self.cancel(code: "network")
    }
    active = (geocoder, timeout, result)
    DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: timeout)
    geocoder.reverseGeocodeLocation(location) { [weak self, weak geocoder] places, error in
      guard let self, let geocoder, let request = self.active, request.geocoder === geocoder
      else { return }
      self.active = nil
      request.timeout.cancel()
      let result = request.result
      // 退后台后不再用迟到的地址触发后续天气请求。
      guard UIApplication.shared.applicationState != .background else {
        result(FlutterError(code: "unavailable", message: nil, details: nil))
        return
      }
      if let place = places?.first {
        let fields: [String: String?] = [
          "administrativeArea": place.administrativeArea,
          "locality": place.locality,
          "subAdministrativeArea": place.subAdministrativeArea,
          "subLocality": place.subLocality,
          "thoroughfare": place.thoroughfare,
          "subThoroughfare": place.subThoroughfare,
        ]
        result(fields.compactMapValues { $0 })
        return
      }
      // 不把系统错误原文或完整 placemark 带进日志或日记。
      let code: String
      switch (error as? CLError)?.code {
      case .network: code = "network"
      case .denied: code = "permission_denied"
      case .geocodeFoundNoResult, .geocodeFoundPartialResult, nil:
        code = error is URLError ? "network" : "no_address"
      default: code = "unavailable"
      }
      result(FlutterError(code: code, message: nil, details: nil))
    }
  }
}
