import UIKit

#if compiler(>=6.2)
  /// 通用单选列表。行的说明、选中态和后续选择器来自同一份快照；不解析待办语义。
  @available(iOS 26.0, *)
  final class IosChoicesController: UITableViewController {
    private let rows: [[String: Any]]
    private let respond: (Any?) -> Void

    init?(_ args: [String: Any], respond: @escaping (Any?) -> Void) {
      guard args["kind"] as? String == "choices", let rows = args["rows"] as? [[String: Any]],
        !rows.isEmpty
      else { return nil }
      self.rows = rows
      self.respond = respond
      super.init(style: .plain)
      title = args["title"] as? String
      preferredContentSize = CGSize(width: 400, height: rows.count * 54 + 12)
      navigationItem.leftBarButtonItem = UIBarButtonItem(
        title: args["cancel"] as? String,
        style: .plain, target: self, action: #selector(cancel))
    }

    required init?(coder: NSCoder) { nil }
    @objc private func cancel() { respond(nil) }

    override func viewDidLoad() {
      super.viewDidLoad()
      tableView.backgroundColor = .clear
      tableView.estimatedRowHeight = 54
      tableView.rowHeight = UITableView.automaticDimension
      tableView.register(UITableViewCell.self, forCellReuseIdentifier: "choice")
    }

    override func viewWillAppear(_ animated: Bool) {
      super.viewWillAppear(animated)
      // 从二级日期选择器返回后恢复列表高度。
      navigationController?.sheetPresentationController?.invalidateDetents()
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
      rows.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath)
      -> UITableViewCell
    {
      let row = rows[path.row]
      let cell = tableView.dequeueReusableCell(withIdentifier: "choice", for: path)
      cell.backgroundColor = .clear
      var content = UIListContentConfiguration.valueCell()
      content.text = row["title"] as? String
      content.secondaryText = row["detail"] as? String
      content.textProperties.numberOfLines = 0
      content.secondaryTextProperties.numberOfLines = 0
      content.directionalLayoutMargins = .init(top: 16, leading: 20, bottom: 16, trailing: 20)
      if let font = row["fontFamily"] as? String, let code = row["codePoint"] as? Int {
        content.image = GlassGlyph.image(family: font, codePoint: code, size: 18)
      }
      if row["destructive"] as? Bool == true {
        content.textProperties.color = .systemRed
        content.imageProperties.tintColor = .systemRed
      }
      cell.contentConfiguration = content
      let selected = row["selected"] as? Bool == true
      cell.accessoryType =
        selected ? .checkmark : row["picker"] != nil ? .disclosureIndicator : .none
      cell.accessibilityTraits = selected ? [.button, .selected] : .button
      return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
      let index = path.row
      if let args = rows[index]["picker"] as? [String: Any],
        let picker = IosDateTimeController(
          args,
          respond: { [respond] value in
            if let value { respond(["index": index, "selection": value]) }
          })
      {
        navigationController?.pushViewController(
          picker, animated: !UIAccessibility.isReduceMotionEnabled)
        navigationController?.sheetPresentationController?.invalidateDetents()
      } else {
        respond(["index": index])
      }
    }
  }
#endif
