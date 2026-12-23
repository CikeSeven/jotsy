import Flutter
import UIKit

/// 首页顶栏的背景层。Flutter 决定可见范围，UIKit 只采样下方内容和绘制色调。
final class IosTopBarBlurFactory: NSObject, FlutterPlatformViewFactory {
  static let viewType = "com.jotsy.diary/ios_top_bar_blur"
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
    IosTopBarBlurView(
      frame: frame,
      state: args as? [String: Any] ?? [:],
      channel: FlutterMethodChannel(
        name: "\(Self.viewType)_\(viewId)", binaryMessenger: messenger
      )
    )
  }
}

private final class IosTopBarBlurView: NSObject, FlutterPlatformView {
  private let blur = TopBarBlur(effect: UIBlurEffect(style: .systemUltraThinMaterial))
  private let channel: FlutterMethodChannel

  init(frame: CGRect, state: [String: Any], channel: FlutterMethodChannel) {
    self.channel = channel
    super.init()
    blur.frame = frame
    blur.isUserInteractionEnabled = false
    blur.accessibilityElementsHidden = true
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

  func view() -> UIView { blur }

  private func apply(_ changes: [String: Any]) {
    if let brightness = changes["brightness"] as? String {
      blur.overrideUserInterfaceStyle = brightness == "dark" ? .dark : .light
    }
    if let fill = changes["fill"] as? NSNumber {
      blur.contentView.backgroundColor = UIColor(jotsyARGB: fill.uint32Value)
    }
    if let fraction = changes["fadeFraction"] as? Double {
      blur.fadeFraction = CGFloat(fraction)
    }
  }
}

private final class TopBarBlur: UIVisualEffectView {
  var fadeFraction: CGFloat = 0.5 {
    didSet {
      if oldValue != fadeFraction { setNeedsLayout() }
    }
  }

  private let fadeMask = TopBarFadeMask()

  override func layoutSubviews() {
    super.layoutSubviews()
    guard !bounds.isEmpty else { return }
    let start = CGPoint(x: 0.5, y: 1 - fadeFraction)
    let gradient = fadeMask.layer as! CAGradientLayer
    guard fadeMask.frame != bounds || gradient.startPoint != start else { return }
    // UIKit 会复制 mask 给内部的效果层。尺寸变化时重新赋值，避免旋转或展开
    // 标签栏后，底色和背后的模糊用着两份不同高度的遮罩。
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    fadeMask.frame = bounds
    gradient.startPoint = start
    mask = fadeMask
    CATransaction.commit()
  }
}

private final class TopBarFadeMask: UIView {
  override class var layerClass: AnyClass { CAGradientLayer.self }

  override init(frame: CGRect) {
    super.init(frame: frame)
    let gradient = layer as! CAGradientLayer
    gradient.endPoint = CGPoint(x: 0.5, y: 1)
    // 标题位于渐隐段内，前半段保留足够的模糊，避免滚过的字和图标穿进标题。
    // 只改变遮罩透明度，靠近下缘时再平滑过渡到清晰列表。
    let strengths: [CGFloat] = [1, 0.99, 0.97, 0.9, 0.58, 0.18, 0.04, 0]
    gradient.locations = [0, 0.32, 0.5, 0.64, 0.78, 0.9, 0.96, 1]
    gradient.colors = strengths.map { UIColor(white: 1, alpha: $0).cgColor }
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
