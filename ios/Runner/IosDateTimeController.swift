import UIKit

#if compiler(>=6.2)
  /// 只交换公历年月日、墙钟时分。不转换 Unix 时间戳，避免时区、夏令时和跨日偏好
  /// 改写用户选择。日期范围、时制和按钮文案由同一份 Flutter 选择器配置提供。
  @available(iOS 26.0, *)
  final class IosDateTimeController: UIViewController {
    private let picker = UIDatePicker()
    private let configuration: [String: Any]
    private let respond: (Any?) -> Void
    private let isDay: Bool
    private let calendar: Calendar
    private var alternate = false
    private let input = UIStackView()
    private let hours = UITextField()
    private let minutes = UITextField()
    private var modeToggle: UIBarButtonItem?
    private var uses24Hours: Bool { configuration["use24Hour"] as? Bool == true }
    private lazy var period = UISegmentedControl(items: [calendar.amSymbol, calendar.pmSymbol])

    init?(_ args: [String: Any], respond: @escaping (Any?) -> Void) {
      guard let kind = args["kind"] as? String, kind == "date" || kind == "time",
        let initial = args["initial"] as? [Int]
      else { return nil }
      configuration = args
      self.respond = respond
      isDay = kind == "date"
      var gregorian = Calendar(identifier: .gregorian)
      gregorian.timeZone = .gmt
      gregorian.locale = Locale(identifier: args["locale"] as? String ?? Locale.current.identifier)
      calendar = gregorian
      super.init(nibName: nil, bundle: nil)
      picker.datePickerMode = isDay ? .date : .time
      picker.preferredDatePickerStyle = .wheels
      var locale = Locale.Components(locale: gregorian.locale ?? .current)
      if !isDay { locale.hourCycle = uses24Hours ? .zeroToTwentyThree : .oneToTwelve }
      picker.locale = Locale(components: locale)
      picker.calendar = gregorian
      picker.timeZone = .gmt
      guard let start = date(initial) else { return nil }
      if isDay {
        guard let lower = date(args["first"] as? [Int]), let upper = date(args["last"] as? [Int]),
          lower <= start && start <= upper
        else { return nil }
        picker.minimumDate = lower
        picker.maximumDate = upper
      }
      picker.date = start
      title = args["title"] as? String
      preferredContentSize = CGSize(width: 400, height: 236)
    }

    required init?(coder: NSCoder) { nil }

    private func date(_ parts: [Int]?) -> Date? {
      guard let parts else { return nil }
      if isDay, parts.count == 3, (1...9999).contains(parts[0]) {
        let components = DateComponents(year: parts[0], month: parts[1], day: parts[2])
        guard components.isValidDate(in: calendar) else { return nil }
        return calendar.date(from: components)
      }
      if !isDay, parts.count == 2, (0..<24).contains(parts[0]), (0..<60).contains(parts[1]) {
        return calendar.date(
          from: DateComponents(year: 2000, month: 1, day: 1, hour: parts[0], minute: parts[1]))
      }
      return nil
    }

    override func viewDidLoad() {
      super.viewDidLoad()
      let cancel = UIBarButtonItem(
        title: configuration["cancel"] as? String, style: .plain,
        target: self, action: #selector(cancelPicker))
      let done = UIBarButtonItem(
        title: configuration["confirm"] as? String, style: .prominent,
        target: self, action: #selector(confirmPicker))
      navigationItem.leftBarButtonItem = cancel
      navigationItem.rightBarButtonItem = done
      if let family = configuration["fontFamily"] as? String,
        let code = configuration["codePoint"] as? Int
      {
        let toggle = UIBarButtonItem(
          image: GlassGlyph.image(family: family, codePoint: code, size: 17),
          style: .plain, target: self, action: #selector(switchMode))
        toggle.accessibilityLabel = configuration["alternate"] as? String
        navigationItem.rightBarButtonItems = [done, toggle]
        modeToggle = toggle
      }
      // 日历与手输共用滚动区，分屏或键盘盖住一部分面板时仍能滚到所有控件。
      let scroll = UIScrollView()
      scroll.translatesAutoresizingMaskIntoConstraints = false
      view.addSubview(scroll)
      let content = UIStackView(arrangedSubviews: [picker])
      content.axis = .vertical
      content.translatesAutoresizingMaskIntoConstraints = false
      scroll.addSubview(content)
      let guide = scroll.contentLayoutGuide
      let safeArea = view.safeAreaLayoutGuide
      let bottom = scroll.bottomAnchor.constraint(equalTo: safeArea.bottomAnchor)
      bottom.priority = .defaultHigh
      let aboveKeyboard = scroll.bottomAnchor.constraint(
        lessThanOrEqualTo: view.keyboardLayoutGuide.topAnchor)
      aboveKeyboard.priority = UILayoutPriority(999)
      NSLayoutConstraint.activate([
        scroll.topAnchor.constraint(equalTo: safeArea.topAnchor),
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 0),
        bottom,
        scroll.bottomAnchor.constraint(lessThanOrEqualTo: safeArea.bottomAnchor),
        aboveKeyboard,
        scroll.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor),
        scroll.trailingAnchor.constraint(equalTo: safeArea.trailingAnchor),
        content.topAnchor.constraint(equalTo: guide.topAnchor),
        content.bottomAnchor.constraint(equalTo: guide.bottomAnchor),
        content.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 12),
        content.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -12),
        content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -24),
      ])
      if !isDay {
        installInput()
        content.addArrangedSubview(input)
      }
    }

    private func installInput() {
      input.isHidden = true
      input.axis = .vertical
      input.spacing = 8
      input.alignment = .center
      input.isLayoutMarginsRelativeArrangement = true
      input.directionalLayoutMargins = .init(top: 16, leading: 0, bottom: 16, trailing: 0)
      let separator = UILabel()
      separator.text = ":"
      separator.isAccessibilityElement = false
      for field in [hours, minutes] {
        field.keyboardType = .numberPad
        field.textAlignment = .center
        field.font = .preferredFont(forTextStyle: .title2)
        field.adjustsFontForContentSizeCategory = true
        field.borderStyle = .roundedRect
        field.widthAnchor.constraint(greaterThanOrEqualToConstant: 62).isActive = true
        field.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
        field.accessibilityLabel =
          configuration[field === hours ? "hourLabel" : "minuteLabel"] as? String
        field.addTarget(self, action: #selector(validateInput), for: .editingChanged)
        field.addTarget(field, action: #selector(UITextField.selectAll(_:)), for: .editingDidBegin)
      }
      let time = UIStackView(arrangedSubviews: [hours, separator, minutes])
      time.spacing = 8
      time.alignment = .center
      input.addArrangedSubview(time)
      if !uses24Hours { input.addArrangedSubview(period) }
    }

    private func parseField(_ field: UITextField) -> Int? {
      guard let text = field.text, (1...2).contains(text.count),
        text.utf8.allSatisfy({ (48...57).contains($0) })
      else { return nil }
      return Int(text)
    }

    private var typedTime: Date? {
      guard let hour = parseField(hours), let minute = parseField(minutes),
        (uses24Hours ? 0...23 : 1...12).contains(hour)
      else { return nil }
      return date([uses24Hours ? hour : hour % 12 + 12 * period.selectedSegmentIndex, minute])
    }

    @objc private func validateInput() {
      navigationItem.rightBarButtonItem?.isEnabled = typedTime != nil
    }

    @objc private func switchMode() {
      alternate.toggle()
      if isDay {
        picker.preferredDatePickerStyle = alternate ? .inline : .wheels
      } else {
        if alternate {
          let hour = calendar.component(.hour, from: picker.date)
          hours.text = String(format: "%02d", uses24Hours ? hour : (hour + 11) % 12 + 1)
          minutes.text = String(format: "%02d", calendar.component(.minute, from: picker.date))
          period.selectedSegmentIndex = hour / 12
        } else {
          if let typedTime { picker.date = typedTime }
          view.endEditing(true)
          navigationItem.rightBarButtonItem?.isEnabled = true
        }
        picker.isHidden = alternate
        input.isHidden = !alternate
        if alternate { hours.becomeFirstResponder() }
      }
      if let toggle = modeToggle {
        toggle.isSelected = alternate
        toggle.accessibilityLabel = configuration[alternate ? "title" : "alternate"] as? String
      }
      if alternate {
        preferredContentSize.height =
          isDay ? 380 : input.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).height
      } else {
        preferredContentSize.height = 236
      }
      let sheet = navigationController?.sheetPresentationController
      sheet?.animateChanges { sheet?.invalidateDetents() }
    }

    @objc private func cancelPicker() {
      if let navigationController, navigationController.viewControllers.count > 1 {
        navigationController.popViewController(animated: !UIAccessibility.isReduceMotionEnabled)
      } else {
        respond(nil)
      }
    }

    @objc private func confirmPicker() {
      guard let value = !isDay && alternate ? typedTime : picker.date else { return }
      let fields: [Calendar.Component] = isDay ? [.year, .month, .day] : [.hour, .minute]
      respond(fields.map { calendar.component($0, from: value) })
    }
  }
#endif
