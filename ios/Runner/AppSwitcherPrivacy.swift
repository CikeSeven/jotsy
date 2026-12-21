import UIKit

/// 只保护系统切换器快照，不判断应用锁，也不改变 Flutter 的验证或焦点状态。
@MainActor
final class AppSwitcherPrivacy: NSObject {
  private final class Cover: UIView {}

  init(center: NotificationCenter = .default) {
    super.init()
    // Face ID、权限框和控制中心也会暂时让场景失活；只有真正进入后台才遮挡。
    center.addObserver(
      self, selector: #selector(conceal(_:)), name: UIScene.didEnterBackgroundNotification,
      object: nil)
    for event in [UIScene.didActivateNotification, UIScene.didDisconnectNotification] {
      center.addObserver(self, selector: #selector(reveal(_:)), name: event, object: nil)
    }
  }

  @objc private func conceal(_ notification: Notification) {
    guard let scene = notification.object as? UIWindowScene else { return }
    // 系统可能在通知返回后立即取快照，不能等待 Dart、下一帧或淡入动画。
    UIView.performWithoutAnimation {
      for window in scene.windows where !window.isHidden && window.windowLevel == .normal {
        if let cover = window.subviews.first(where: { $0 is Cover }) {
          window.bringSubviewToFront(cover)
          continue
        }
        let cover = Cover(frame: window.bounds)
        cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        cover.backgroundColor = .systemBackground
        cover.isOpaque = true
        cover.isUserInteractionEnabled = false
        cover.accessibilityElementsHidden = true

        let name = UILabel(frame: cover.bounds)
        name.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        name.text = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
        name.font = .preferredFont(forTextStyle: .title2)
        name.textColor = .secondaryLabel
        name.textAlignment = .center
        cover.addSubview(name)
        window.addSubview(cover)
      }
    }
  }

  @objc private func reveal(_ notification: Notification) {
    guard let scene = notification.object as? UIWindowScene else { return }
    // 回来时窗口可能已隐藏或不再是主窗口，仍须清理本场景的旧遮罩。
    for window in scene.windows {
      for cover in window.subviews where cover is Cover {
        cover.removeFromSuperview()
      }
    }
  }
}
