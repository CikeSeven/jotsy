import Flutter
import UIKit
import XCTest

class RunnerTests: XCTestCase {

  func testExample() {
    // If you add code to the Runner application, consider adding tests here.
    // See https://developer.apple.com/documentation/xctest for more information about using XCTest.
  }

}

#if compiler(>=6.2) && DEBUG
@testable import Runner

@available(iOS 26.0, *)
final class GlassButtonGroupTests: XCTestCase {
  private func item(_ id: String, enabled: Bool = true) -> [String: Any] {
    ["id": id, "label": id, "enabled": enabled, "fontFamily": "FontAwesomeSolid",
     "codePoint": 0xf142, "size": 16.0, "color": 0xff123456]
  }

  @MainActor func testReordersButtonsWithoutDuplicatingTheirActions() throws {
    let group = GlassButtonGroup(frame: CGRect(x: 0, y: 0, width: 96, height: 48))
    var calls: [String] = []
    group.onAction = { calls.append($0) }
    group.apply(["items": [item("first"), item("last")], "dark": false, "rtl": false])
    group.layoutIfNeeded()
    let button = try XCTUnwrap(group.accessibilityElements?.first as? UIButton)
    XCTAssertEqual(button.frame, CGRect(x: 0, y: 0, width: 48, height: 48))
    XCTAssertFalse(group.point(inside: CGPoint(x: 1, y: 1), with: nil))
    group.apply(["rtl": true, "dark": true])
    group.layoutIfNeeded()
    XCTAssertEqual(button.frame.minX, 48)
    XCTAssertEqual(group.overrideUserInterfaceStyle, .dark)
    group.apply(["items": [item("new", enabled: false), item("first")]])
    group.layoutIfNeeded()
    XCTAssertTrue(group.accessibilityElements?.last as? UIButton === button)
    XCTAssertEqual(button.frame.minX, 0)
    XCTAssertEqual((group.accessibilityElements?.first as? UIButton)?.isEnabled, false)
    button.sendActions(for: .primaryActionTriggered)
    XCTAssertEqual(calls, ["first"])
  }

  @MainActor func testMoreButtonOnlyDispatchesCurrentEnabledMenuActions() throws {
    let group = GlassButtonGroup(frame: CGRect(x: 0, y: 0, width: 48, height: 48))
    var calls: [String] = []
    group.onAction = { _ in XCTFail("打开菜单不能触发普通按钮回调") }
    group.onMenuAction = { calls.append($0) }
    var more = item("more")
    group.apply(["items": [more]])
    let button = try XCTUnwrap(group.accessibilityElements?.first as? UIButton)
    let option: [String: Any] = ["kind": "action", "id": "v1:toggle", "label": "Toggle",
                                 "selected": true, "summary": "Detail", "closeOnActivate": false]
    let rows: [[String: Any]] = [
      ["kind": "submenu", "label": "Options", "children": [option]],
      ["kind": "divider"], ["kind": "divider"],
      ["kind": "action", "id": "v1:delete", "label": "Delete", "enabled": false,
       "destructive": true],
    ]
    more["menu"] = rows
    group.apply(["items": [more]])
    XCTAssertTrue(button.showsMenuAsPrimaryAction)
    XCTAssertNil(button.actions(forTarget: group, forControlEvent: .primaryActionTriggered))
    let groups = try XCTUnwrap(button.menu?.children as? [UIMenu])
    XCTAssertEqual(groups.count, 2)
    XCTAssertTrue(groups.allSatisfy { $0.options.contains(.displayInline) })
    let submenu = try XCTUnwrap(groups.first?.children.first as? UIMenu)
    let toggle = try XCTUnwrap(submenu.children.first as? UIAction)
    XCTAssertEqual(toggle.state, .on)
    XCTAssertEqual(toggle.subtitle, "Detail")
    XCTAssertTrue(toggle.attributes.contains(.keepsMenuPresented))
    let delete = try XCTUnwrap(groups.last?.children.first as? UIAction)
    XCTAssertTrue(delete.attributes.contains([.disabled, .destructive]))
    button.sendAction(toggle)
    XCTAssertEqual(calls, ["v1:toggle"])
    more["menu"] = [["kind": "action", "id": "v2:toggle", "label": "Toggle"]]
    group.apply(["items": [more]])
    button.sendAction(toggle)
    XCTAssertEqual(calls, ["v1:toggle"])
    more["menu"] = [[String: Any]]()
    group.apply(["items": [more]])
    XCTAssertNil(button.menu)
    XCTAssertFalse(button.isEnabled)
  }
}
#endif
