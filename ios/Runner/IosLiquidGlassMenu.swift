import UIKit

#if compiler(>=6.2)
/// 把 Flutter 动作树转成按钮自己的 UIKit 菜单。分组只影响展示，真正执行时
/// 使用 Dart 发来的版本化 ID，不把菜单的位置或显示文字作为业务标识。
@available(iOS 26.0, *)
struct GlassMenu: Equatable {
  private let groups: [[Entry]]
  var isEmpty: Bool { groups.isEmpty }

  init(_ rows: [[String: Any]]) {
    var groups: [[Entry]] = []
    var current: [Entry] = []
    for row in rows {
      if row["kind"] as? String == "divider" {
        if !current.isEmpty { groups.append(current) }
        current = []
      } else if let entry = Entry(row) {
        current.append(entry)
      }
    }
    if !current.isEmpty { groups.append(current) }
    self.groups = groups
  }

  func allows(_ id: String) -> Bool {
    groups.joined().contains { item in
      item.enabled && (item.children?.allows(id) ?? (item.id == id))
    }
  }

  @MainActor func install(on button: UIButton, select: @escaping (String) -> Void) {
    guard !isEmpty else {
      button.contextMenuInteraction?.dismissMenu()
      button.showsMenuAsPrimaryAction = false
      button.menu = nil
      return
    }
    let root = build(path: "jotsy.floating.menu", select: select)
    button.preferredMenuElementOrder = .fixed
    button.menu = root
    button.showsMenuAsPrimaryAction = true
    // keepsMenuPresented 允许连续切换选项。UIKit 会分别请求更新当前展开的
    // 每一级，用稳定的层级路径找到新菜单，不用带版本的动作 ID 匹配层级。
    button.contextMenuInteraction?.updateVisibleMenu { visible in
      root.findMenu(visible.identifier) ?? visible.replacingChildren([])
    }
  }

  @MainActor private func build(
    path: String, parent: Entry? = nil, select: @escaping (String) -> Void
  ) -> UIMenu {
    var children: [UIMenuElement] = []
    for (section, group) in groups.enumerated() {
      let groupPath = "\(path).\(section)"
      let elements = group.enumerated().map { index, item in
        item.element(path: "\(groupPath).\(index)", select: select)
      }
      if groups.count == 1 {
        children = elements
      } else {
        children.append(
          UIMenu(identifier: .init(groupPath), options: .displayInline, children: elements)
        )
      }
    }
    let menu = UIMenu(
      title: parent?.label ?? "", image: parent?.image, identifier: .init(path),
      options: parent?.destructive == true ? .destructive : [], children: children
    )
    menu.subtitle = parent?.summary
    return menu
  }

  private struct Entry: Equatable {
    let id: String
    let label: String
    let enabled: Bool
    let selected: Bool?
    let destructive: Bool
    let summary: String?
    let closeOnActivate: Bool
    let codePoint: Int?
    let fontFamily: String?
    let size: CGFloat
    let children: GlassMenu?

    init?(_ row: [String: Any]) {
      guard let kind = row["kind"] as? String, kind == "action" || kind == "submenu",
            let label = row["label"] as? String else { return nil }
      id = row["id"] as? String ?? ""
      guard kind == "submenu" || !id.isEmpty else { return nil }
      self.label = label
      enabled = row["enabled"] as? Bool ?? true
      selected = row["selected"] as? Bool
      destructive = row["destructive"] as? Bool ?? false
      summary = row["summary"] as? String
      closeOnActivate = row["closeOnActivate"] as? Bool ?? true
      codePoint = row["codePoint"] as? Int
      fontFamily = row["fontFamily"] as? String
      size = row["size"] as? Double ?? 16
      children = kind == "submenu" ? GlassMenu(row["children"] as? [[String: Any]] ?? []) : nil
    }

    @MainActor var image: UIImage? {
      guard let fontFamily, let codePoint else { return nil }
      return GlassGlyph.image(family: fontFamily, codePoint: codePoint, size: size)
    }

    @MainActor func element(path: String, select: @escaping (String) -> Void) -> UIMenuElement {
      if let children, enabled, !children.isEmpty {
        return children.build(path: path, parent: self, select: select)
      }
      // UIMenu 自身没有 disabled 属性。禁用或空的子菜单保留为不可操作的
      // 同名行，避免展开空面板或绕过父级禁用状态。
      var attributes: UIMenuElement.Attributes = []
      if !enabled || children != nil { attributes.insert(.disabled) }
      if destructive { attributes.insert(.destructive) }
      if !closeOnActivate { attributes.insert(.keepsMenuPresented) }
      let action = UIAction(
        title: label, image: image, identifier: .init(id.isEmpty ? path : id),
        attributes: attributes, state: selected == true ? .on : .off
      ) { [id] action in
        if !action.attributes.contains(.disabled) { select(id) }
      }
      action.subtitle = summary
      return action
    }
  }
}

private extension UIMenu {
  func findMenu(_ id: UIMenu.Identifier) -> UIMenu? {
    if identifier == id { return self }
    for case let menu as UIMenu in children {
      if let match = menu.findMenu(id) { return match }
    }
    return nil
  }
}
#endif
