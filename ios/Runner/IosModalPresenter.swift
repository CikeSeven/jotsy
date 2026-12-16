import Flutter
import UIKit

#if compiler(>=6.2)
  /// 只在当前 Flutter 引擎对应的控制器上呈现。nil 回复表示没有呈现，可以回退；
  /// 已呈现的弹层始终回复字典（空字典为取消），不能因取消再弹一层 Flutter。
  @available(iOS 26.0, *)
  @MainActor final class IosModalPresenter: NSObject, UISheetPresentationControllerDelegate {
    private var active: (id: Int, controller: UIViewController, result: FlutterResult)?
    private var animated = true

    func handle(
      _ call: FlutterMethodCall, from host: UIViewController?, result: @escaping FlutterResult
    ) {
      guard let args = call.arguments as? [String: Any], let id = args["id"] as? Int else {
        result(nil)
        return
      }
      if call.method == "dismissModal" {
        finish(id, value: nil, animated: false)
        result(nil)
        return
      }
      guard call.method == "presentModal" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let host, host.viewIfLoaded?.window != nil, host.presentedViewController == nil,
        active == nil, !host.isBeingDismissed
      else {
        result(nil)
        return
      }
      let controller: UIViewController
      let respond: (Any?) -> Void = { [weak self] value in self?.finish(id, value: value) }
      animated = !UIAccessibility.isReduceMotionEnabled && args["reduceMotion"] as? Bool != true
      if args["kind"] as? String == "alert" {
        guard let rows = args["actions"] as? [[String: Any]], !rows.isEmpty else {
          result(nil)
          return
        }
        let alert = UIAlertController(
          title: args["title"] as? String, message: args["message"] as? String,
          preferredStyle: .alert
        )
        for (index, row) in rows.enumerated() {
          let style: UIAlertAction.Style =
            row["destructive"] as? Bool == true
            ? .destructive
            : row["cancel"] as? Bool == true ? .cancel : .default
          let action = UIAlertAction(title: row["title"] as? String, style: style) { _ in
            respond(index)
          }
          alert.addAction(action)
        }
        controller = alert
      } else {
        let content: UIViewController
        if let picker = IosDateTimeController(args, respond: respond) {
          content = picker
        } else if let choices = IosChoicesController(args, respond: respond) {
          content = choices
        } else {
          result(nil)
          return
        }
        let navigation = UINavigationController(rootViewController: content)
        navigation.modalPresentationStyle = .pageSheet
        guard let sheet = navigation.sheetPresentationController else {
          result(nil)
          return
        }
        // UIAlertController 的呈现代理由系统独占，只有 sheet 需要监听下拉关闭。
        sheet.delegate = self
        sheet.prefersGrabberVisible = true
        sheet.prefersEdgeAttachedInCompactHeight = true
        sheet.prefersScrollingExpandsWhenScrolledToEdge = false
        sheet.detents = [
          .custom { [weak navigation] context in
            let height = navigation?.topViewController?.preferredContentSize.height ?? 0
            return min(height + 74, context.maximumDetentValue)
          }
        ]
        controller = navigation
      }
      controller.overrideUserInterfaceStyle = args["dark"] as? Bool == true ? .dark : .light
      active = (id, controller, result)
      NotificationCenter.default.addObserver(
        self, selector: #selector(background), name: UIScene.didEnterBackgroundNotification,
        object: host.view.window?.windowScene
      )
      host.present(controller, animated: animated)
    }

    @objc private func background() {
      // 原生窗口高于 Flutter 应用锁。离开前台即撤销，不将选择当成确认。
      if let active { finish(active.id, value: nil, animated: false) }
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
      guard let active, active.controller === presentationController.presentedViewController else {
        return
      }
      finish(active.id, value: nil)
    }

    private func finish(_ id: Int, value: Any?, animated: Bool? = nil) {
      guard let session = active, session.id == id else { return }
      active = nil
      NotificationCenter.default.removeObserver(self)
      let reply = { session.result(value.map { ["value": $0] } ?? [:]) }
      let controller = session.controller
      // 等真正退场再交回结果。发表日期 → 时间会立刻再次 present，不能和前一次争用 host。
      if controller.isBeingDismissed, let transition = controller.transitionCoordinator,
        transition.animate(alongsideTransition: nil, completion: { _ in reply() })
      {
        return
      }
      if controller.presentingViewController != nil && !controller.isBeingDismissed {
        controller.dismiss(animated: animated ?? self.animated, completion: reply)
      } else {
        reply()
      }
    }
  }
#endif
