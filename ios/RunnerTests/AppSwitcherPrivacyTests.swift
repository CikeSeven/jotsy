#if DEBUG
  import UIKit
  import XCTest

  @testable import Runner

  /// 只向私有中心发通知。真实 scene 也包含宿主窗口，退出同步测试前必须恢复整个 scene。
  final class AppSwitcherPrivacyTests: XCTestCase {
    @MainActor private func withTestWindow(
      hidden: Bool = false, level: UIWindow.Level = .normal,
      _ body: @MainActor (UIWindow, NotificationCenter, UIWindowScene) throws -> Void
    ) throws {
      let foreground: [UIScene.ActivationState] = [.foregroundActive, .foregroundInactive]
      let scene = try XCTUnwrap(
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first {
          $0.session.role == .windowApplication && foreground.contains($0.activationState)
        })
      let center = NotificationCenter()
      let privacy = AppSwitcherPrivacy(center: center)
      let window = UIWindow(windowScene: scene)
      window.windowLevel = level
      window.rootViewController = UIViewController()
      window.isHidden = hidden
      window.layoutIfNeeded()
      window.addSubview(UIView(frame: window.bounds))

      try withExtendedLifetime(privacy) {
        defer {
          center.post(name: UIScene.didActivateNotification, object: scene)
          window.isHidden = true
          window.rootViewController = nil
          window.windowScene = nil
        }
        XCTAssertFalse(window.isKeyWindow)
        try body(window, center, scene)
      }
    }

    @MainActor func testBackgroundImmediatelyCoversContentInLightAndDarkAndTracksResize() throws {
      try withTestWindow { window, center, scene in
        let original = window.subviews
        center.post(name: UIScene.didEnterBackgroundNotification, object: scene)

        let cover = try XCTUnwrap(window.subviews.last { !original.contains($0) })
        XCTAssertEqual(window.subviews, original + [cover])
        XCTAssertEqual(cover.frame, window.bounds)
        XCTAssertFalse(cover.isHidden)
        XCTAssertTrue(cover.isOpaque)
        XCTAssertEqual(cover.alpha, 1)
        XCTAssertFalse(cover.isUserInteractionEnabled)
        XCTAssertFalse(cover.isAccessibilityElement)
        XCTAssertTrue(cover.accessibilityElementsHidden)
        for style in [UIUserInterfaceStyle.light, .dark] {
          window.overrideUserInterfaceStyle = style
          window.layoutIfNeeded()
          let traits = UITraitCollection(userInterfaceStyle: style)
          let color = try XCTUnwrap(cover.backgroundColor).resolvedColor(with: traits)
          XCTAssertEqual(color, UIColor.systemBackground.resolvedColor(with: traits))
          XCTAssertEqual(color.cgColor.alpha, 1)
        }

        let initialSize = window.bounds.size
        window.bounds.size = CGSize(width: initialSize.width / 2, height: initialSize.height / 2)
        window.layoutIfNeeded()
        XCTAssertNotEqual(window.bounds.size, initialSize)
        XCTAssertEqual(cover.frame, window.bounds)
      }
    }

    @MainActor func testTransientInactivityAndInvalidObjectsDoNotChangeCoverage() throws {
      try withTestWindow { window, center, scene in
        let original = window.subviews
        center.post(name: UIScene.willDeactivateNotification, object: scene)
        XCTAssertEqual(window.subviews, original)
        center.post(name: UIScene.didActivateNotification, object: scene)
        XCTAssertEqual(window.subviews, original)

        center.post(name: UIScene.didEnterBackgroundNotification, object: nil)
        center.post(name: UIScene.didEnterBackgroundNotification, object: window)
        XCTAssertEqual(window.subviews, original)
        center.post(name: UIScene.didEnterBackgroundNotification, object: scene)
        let covered = window.subviews
        XCTAssertEqual(covered.count, original.count + 1)
        center.post(name: UIScene.didActivateNotification, object: window)
        center.post(name: UIScene.didDisconnectNotification, object: nil)
        XCTAssertEqual(window.subviews, covered)
      }
    }

    @MainActor func testRepeatedBackgroundAndActivationDoNotStackCovers() throws {
      try withTestWindow { window, center, scene in
        let original = window.subviews
        let controller = try XCTUnwrap(window.rootViewController)
        for _ in 0..<2 {
          for _ in 0..<2 {
            center.post(name: UIScene.didEnterBackgroundNotification, object: scene)
            XCTAssertEqual(window.subviews.count, original.count + 1)
          }
          for _ in 0..<2 {
            center.post(name: UIScene.didActivateNotification, object: scene)
            XCTAssertEqual(window.subviews, original)
            XCTAssertTrue(window.rootViewController === controller)
            XCTAssertFalse(window.isKeyWindow)
          }
        }
      }
    }

    @MainActor func testDisconnectRemovesCoverWithoutActivation() throws {
      try withTestWindow { window, center, scene in
        let original = window.subviews
        center.post(name: UIScene.didEnterBackgroundNotification, object: scene)
        XCTAssertEqual(window.subviews.count, original.count + 1)
        center.post(name: UIScene.didDisconnectNotification, object: scene)
        XCTAssertEqual(window.subviews, original)
      }
    }

    @MainActor func testBackgroundIgnoresHiddenAndNonNormalWindows() throws {
      try withTestWindow(hidden: true) { window, center, scene in
        let original = window.subviews
        center.post(name: UIScene.didEnterBackgroundNotification, object: scene)
        XCTAssertTrue(window.isHidden)
        XCTAssertEqual(window.subviews, original)
      }
      try withTestWindow(level: .alert) { window, center, scene in
        let original = window.subviews
        center.post(name: UIScene.didEnterBackgroundNotification, object: scene)
        XCTAssertEqual(window.subviews, original)
      }
    }
  }
#endif
