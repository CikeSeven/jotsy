import Flutter
import UIKit
import XCTest

class RunnerTests: XCTestCase {

  func testExample() {
    // If you add code to the Runner application, consider adding tests here.
    // See https://developer.apple.com/documentation/xctest for more information about using XCTest.
  }

}

#if DEBUG
@testable import Runner

final class LanSyncNoBackupDirectoryTests: XCTestCase {
  private func temporarySupport() throws -> URL {
    let files = FileManager.default
    let support = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try files.createDirectory(at: support, withIntermediateDirectories: true)
    addTeardownBlock { try FileManager.default.removeItem(at: support) }
    return support
  }

  private func excludedFromBackup(_ url: URL) throws -> Bool? {
    let fresh = URL(fileURLWithPath: url.path)
    return try fresh.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
  }

  @MainActor func testExcludesOnlyLanSyncParentAndReappliesFlagOnReuse() throws {
    let support = try temporarySupport()
    let sibling = support.appendingPathComponent("other", isDirectory: true)
    try FileManager.default.createDirectory(at: sibling, withIntermediateDirectories: false)
    let supportBefore = try excludedFromBackup(support)
    let siblingBefore = try excludedFromBackup(sibling)

    var directory = try AppDelegate.lanSyncNoBackupDirectory(in: support)
    XCTAssertEqual(directory.path, support.appendingPathComponent("lan_sync_no_backup").path)
    XCTAssertEqual(try excludedFromBackup(directory), true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = false
    try directory.setResourceValues(values)
    XCTAssertNotEqual(try excludedFromBackup(directory), true)
    let reused = try AppDelegate.lanSyncNoBackupDirectory(in: support)
    XCTAssertEqual(reused.path, directory.path)
    XCTAssertEqual(try excludedFromBackup(reused), true)
    XCTAssertEqual(try excludedFromBackup(support), supportBefore)
    XCTAssertEqual(try excludedFromBackup(sibling), siblingBefore)
  }

  @MainActor func testConflictingFileIsNotReplacedOrExcluded() throws {
    let support = try temporarySupport()
    let file = support.appendingPathComponent("lan_sync_no_backup")
    let content = Data("existing".utf8)
    try content.write(to: file)
    let before = try excludedFromBackup(file)
    XCTAssertThrowsError(try AppDelegate.lanSyncNoBackupDirectory(in: support))
    XCTAssertEqual(try Data(contentsOf: file), content)
    XCTAssertEqual(try excludedFromBackup(file), before)
  }

  @MainActor func testSymbolicLinkDoesNotExcludeAnotherDirectory() throws {
    let support = try temporarySupport()
    let sibling = support.appendingPathComponent("other", isDirectory: true)
    let files = FileManager.default
    try files.createDirectory(at: sibling, withIntermediateDirectories: false)
    try files.createSymbolicLink(
      at: support.appendingPathComponent("lan_sync_no_backup"), withDestinationURL: sibling
    )
    let before = try excludedFromBackup(sibling)
    XCTAssertThrowsError(try AppDelegate.lanSyncNoBackupDirectory(in: support))
    XCTAssertEqual(try excludedFromBackup(sibling), before)
  }
}
#endif

#if compiler(>=6.2) && DEBUG
@available(iOS 26.0, *)
final class GlassIslandSurfaceTests: XCTestCase {
  @MainActor private func surface(_ args: [String: Any]?) throws -> UIVisualEffectView {
    let view = IosLiquidGlassIslandFactory().create(
      withFrame: CGRect(x: 0, y: 0, width: 320, height: 48), viewIdentifier: 1, arguments: args
    )
    return try XCTUnwrap(view.view() as? UIVisualEffectView)
  }

  @MainActor func testToolbarKeepsFixedCornersAndLetsFlutterHandleInput() throws {
    for dark in [false, true] {
      let view = try surface(["dark": dark, "cornerRadius": 18.0])
      XCTAssertEqual(view.overrideUserInterfaceStyle, dark ? .dark : .light)
      XCTAssertEqual(view.cornerConfiguration, .uniformCorners(radius: .fixed(18)))
      view.frame.size.height = 192
      XCTAssertEqual(view.cornerConfiguration, .uniformCorners(radius: .fixed(18)))
      XCTAssertFalse(try XCTUnwrap(view.effect as? UIGlassEffect).isInteractive)
      XCTAssertNil(view.hitTest(CGPoint(x: 20, y: 20), with: nil))
      XCTAssertFalse(view.canBecomeFirstResponder)
      XCTAssertFalse(view.isAccessibilityElement)
      XCTAssertTrue(view.accessibilityElementsHidden)
    }
  }

  @MainActor func testTitleAndInvalidRadiiKeepCapsule() throws {
    let title = try surface(nil)
    XCTAssertEqual(title.cornerConfiguration, .capsule())
    XCTAssertEqual(title.overrideUserInterfaceStyle, .unspecified)
    XCTAssertEqual(try surface(["dark": true]).cornerConfiguration, .capsule())
    for radius in [-1.0, Double.nan, Double.infinity] {
      XCTAssertEqual(try surface(["cornerRadius": radius]).cornerConfiguration, .capsule())
    }
  }
}

@available(iOS 26.0, *)
final class GlassButtonGroupTests: XCTestCase {
  private func item(_ id: String, enabled: Bool = true) -> [String: Any] {
    ["id": id, "label": id, "enabled": enabled, "fontFamily": "FontAwesomeSolid",
     "codePoint": 0xf142, "size": 16.0, "color": 0xff123456]
  }

  private func tool(_ id: String, center: Double, enabled: Bool = true) -> [String: Any] {
    var row = item(id, enabled: enabled)
    row["centerX"] = center
    row["extent"] = 40.0
    row["selected"] = false
    row["selectedColor"] = 0xff334455
    return row
  }

  @MainActor func testToolbarUsesOneInteractiveSurfaceAndOnlyHitsEnabledBottomSlots() throws {
    for dark in [false, true] {
      let group = GlassButtonGroup(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
      let undo = tool("undo", center: 28, enabled: false)
      let more = tool("more", center: 292)
      group.apply(["toolbar": true, "barHeight": 44.0, "dark": dark, "rtl": false,
                   "items": [undo, more]])
      group.layoutIfNeeded()
      XCTAssertEqual(group.overrideUserInterfaceStyle, dark ? .dark : .light)
      let surfaces = group.subviews.compactMap { $0 as? UIVisualEffectView }
      XCTAssertEqual(surfaces.count, 1)
      let glass = try XCTUnwrap(surfaces.first)
      XCTAssertTrue(try XCTUnwrap(glass.effect as? UIGlassEffect).isInteractive)
      XCTAssertEqual(glass.cornerConfiguration, .uniformCorners(radius: .fixed(18)))
      let button = try XCTUnwrap(group.accessibilityElements?.last as? GlassToolbarButton)
      XCTAssertTrue(button.superview === glass.contentView)
      XCTAssertFalse(button.canBecomeFirstResponder)
      XCTAssertFalse(button.showsMenuAsPrimaryAction)
      XCTAssertEqual(button.frame, CGRect(x: 272, y: 2, width: 40, height: 40))
      group.frame.size.height = 204
      group.layoutIfNeeded()
      XCTAssertEqual(glass.frame, group.bounds)
      XCTAssertEqual(button.frame, CGRect(x: 272, y: 162, width: 40, height: 40))
      XCTAssertNil(group.hitTest(CGPoint(x: 292, y: 159), with: nil))
      XCTAssertNil(group.hitTest(CGPoint(x: 28, y: 182), with: nil))
      XCTAssertNil(group.hitTest(CGPoint(x: 160, y: 182), with: nil))
      XCTAssertTrue(group.hitTest(CGPoint(x: 292, y: 182), with: nil) === button)
      group.apply(["rtl": true, "barHeight": 52.0])
      group.layoutIfNeeded()
      XCTAssertEqual(button.center, CGPoint(x: 28, y: 178))
      XCTAssertTrue(group.hitTest(button.center, with: nil) === button)
      XCTAssertFalse(group.point(inside: CGPoint(x: 292, y: 178), with: nil))
    }
  }

  @MainActor func testMediaMenuKeepsToolbarNativeAndRejectsStaleSelections() throws {
    for dark in [false, true] {
      let group = GlassButtonGroup(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
      var calls: [String] = []
      group.onAction = { calls.append($0) }
      group.onMenuAction = { calls.append($0) }
      let more = tool("more", center: 292)
      var image = tool("image", center: 28)
      image["menu"] = [
        ["kind": "action", "id": "v1:album", "label": "Album"],
        ["kind": "action", "id": "v1:capture", "label": "Camera"],
      ]
      group.apply(["toolbar": true, "barHeight": 44.0, "dark": dark, "items": [image, more]])
      group.layoutIfNeeded()
      let button = try XCTUnwrap(group.accessibilityElements?.first as? GlassToolbarButton)
      let toggle = try XCTUnwrap(group.accessibilityElements?.last as? GlassToolbarButton)
      XCTAssertTrue(button.showsMenuAsPrimaryAction)
      XCTAssertFalse(button.canBecomeFirstResponder)
      XCTAssertFalse(toggle.showsMenuAsPrimaryAction)
      XCTAssertEqual(button.menu?.children.map(\.title), ["Album", "Camera"])
      let capture = try XCTUnwrap(button.menu?.children.last as? UIAction)
      button.sendAction(capture)
      toggle.sendActions(for: .primaryActionTriggered)
      XCTAssertEqual(calls, ["v1:capture", "more"])
      group.apply(["items": [tool("image", center: 28, enabled: false), more]])
      XCTAssertNil(button.menu)
      button.sendAction(capture)
      XCTAssertEqual(calls, ["v1:capture", "more"])
    }
  }

  @MainActor func testToolbarUpdatesSelectionDotAndIgnoresDisabledOrRemovedActions() throws {
    let group = GlassButtonGroup(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
    var calls: [String] = []
    group.onAction = { calls.append($0) }
    var more = tool("more", center: 292)
    more["dotColor"] = 0xff445566
    more["value"] = "Active"
    let undo = tool("undo", center: 28)
    group.apply(["toolbar": true, "barHeight": 44.0, "items": [undo, more]])
    group.layoutIfNeeded()
    let original = try XCTUnwrap(group.accessibilityElements?.first as? UIButton)
    let toggle = try XCTUnwrap(group.accessibilityElements?.last as? UIButton)
    XCTAssertEqual(toggle.accessibilityValue, "Active")
    let marker = try XCTUnwrap(toggle.subviews.first {
      $0.frame == CGRect(x: 28, y: 6, width: 6, height: 6)
    })
    XCTAssertFalse(marker.isAccessibilityElement)
    XCTAssertFalse(marker.isUserInteractionEnabled)
    toggle.sendActions(for: .primaryActionTriggered)
    var expanded = tool("more", center: 292)
    expanded["selected"] = true
    group.apply(["items": [tool("undo", center: 28, enabled: false), expanded]])
    XCTAssertTrue(group.accessibilityElements?.last as? UIButton === toggle)
    XCTAssertTrue(toggle.isSelected)
    XCTAssertTrue(toggle.accessibilityTraits.contains(.selected))
    XCTAssertNil(toggle.accessibilityValue)
    XCTAssertNil(marker.superview)
    original.sendActions(for: .primaryActionTriggered)
    // 先重新启用再移除，避免仅靠 isEnabled 让旧实例的身份校验误通过。
    group.apply(["items": [undo, expanded]])
    XCTAssertTrue(original.isEnabled)
    original.sendActions(for: .primaryActionTriggered)
    XCTAssertEqual(calls, ["more", "undo"])
    group.apply(["items": [expanded]])
    group.apply(["items": [undo, expanded]])
    original.sendActions(for: .primaryActionTriggered)
    let replacement = try XCTUnwrap(group.accessibilityElements?.first as? UIButton)
    XCTAssertFalse(original === replacement)
    replacement.sendActions(for: .primaryActionTriggered)
    XCTAssertEqual(calls, ["more", "undo", "undo"])
    group.apply(["interactive": false, "items": [undo, more]])
    XCTAssertTrue(group.accessibilityElementsHidden)
    XCTAssertFalse(toggle.accessibilityTraits.contains(.selected))
    toggle.sendActions(for: .primaryActionTriggered)
    XCTAssertEqual(calls, ["more", "undo", "undo"])
  }

  @MainActor func testTopBarCompositesOutsideTheCapsuleWithoutExpandingItsHitArea() throws {
    let group = GlassButtonGroup(frame: .zero)
    group.apply(["items": [item("first"), item("last")]])
    let surface = IosTopBarGlassFrame.wrap(group, outset: 16)
    surface.frame = CGRect(x: 0, y: 0, width: 128, height: 80)
    surface.layoutIfNeeded()
    XCTAssertTrue(surface.clipsToBounds)
    XCTAssertEqual(group.frame, CGRect(x: 16, y: 16, width: 96, height: 48))
    XCTAssertFalse(surface.point(inside: CGPoint(x: 50, y: 12), with: nil))
    XCTAssertFalse(surface.point(inside: CGPoint(x: 17, y: 17), with: nil))
    let center = CGPoint(x: 40, y: 40)
    XCTAssertTrue(surface.point(inside: center, with: nil))
    let first = try XCTUnwrap(group.accessibilityElements?.first as? UIButton)
    var calls: [String] = []
    group.onAction = { calls.append($0) }
    group.apply(["interactive": false])
    XCTAssertTrue(group.accessibilityElementsHidden)
    XCTAssertFalse(surface.point(inside: center, with: nil))
    first.sendActions(for: .primaryActionTriggered)
    XCTAssertTrue(calls.isEmpty)
    group.apply(["interactive": true])
    surface.frame.size.width = 80
    surface.layoutIfNeeded()
    XCTAssertEqual(group.frame, CGRect(x: 16, y: 16, width: 48, height: 48))
    XCTAssertFalse(group.accessibilityElementsHidden)
    first.sendActions(for: .primaryActionTriggered)
    XCTAssertEqual(calls, ["first"])
  }

  @MainActor func testReordersButtonsWithoutDuplicatingTheirActions() throws {
    let group = GlassButtonGroup(frame: CGRect(x: 0, y: 0, width: 96, height: 48))
    var calls: [String] = []
    group.onAction = { calls.append($0) }
    group.apply(["items": [item("first"), item("last")], "dark": false, "rtl": false])
    group.layoutIfNeeded()
    let button = try XCTUnwrap(group.accessibilityElements?.first as? UIButton)
    XCTAssertEqual(button.accessibilityLabel, "first")
    XCTAssertFalse(button.canBecomeFirstResponder)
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

  @MainActor func testBackButtonKeepsAccessibilityAndStopsDispatchWhenDisabled() throws {
    let group = GlassButtonGroup(frame: CGRect(x: 0, y: 0, width: 48, height: 48))
    var back = item("back")
    back["label"] = "返回"
    back["activation"] = 1
    group.apply(["back": true, "items": [back]])
    let button = try XCTUnwrap(group.accessibilityElements?.first as? UIButton)
    XCTAssertEqual(button.accessibilityLabel, "返回")
    XCTAssertTrue(button.accessibilityTraits.contains(.button))
    XCTAssertFalse(button.canBecomeFirstResponder)
    var activations: [Int] = []
    group.onAction = { id in
      if let activation = group.activation(for: id) { activations.append(activation) }
    }
    defer { group.onAction = nil }
    button.sendActions(for: .primaryActionTriggered)
    back["enabled"] = false
    back["activation"] = nil
    group.apply(["items": [back]])
    XCTAssertFalse(button.isEnabled)
    XCTAssertTrue(button.accessibilityTraits.contains([.button, .notEnabled]))
    button.sendActions(for: .primaryActionTriggered)
    back["enabled"] = true
    back["activation"] = 2
    group.apply(["items": [back]])
    XCTAssertTrue(group.accessibilityElements?.first as? UIButton === button)
    XCTAssertTrue(button.accessibilityTraits.contains(.button))
    XCTAssertFalse(button.accessibilityTraits.contains(.notEnabled))
    button.sendActions(for: .primaryActionTriggered)
    XCTAssertEqual(activations, [1, 2])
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
