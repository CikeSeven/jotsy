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
      if isDay, parts.count == 3 {
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
      }
      if !isDay, parts.count == 2 {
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
      }
      // 矮屏和分屏允许系统日历纵向滚动，不能把月份或最后一周裁掉。
      let scroll = UIScrollView()
      scroll.translatesAutoresizingMaskIntoConstraints = false
      view.addSubview(scroll)
      picker.translatesAutoresizingMaskIntoConstraints = false
      scroll.addSubview(picker)
      let guide = scroll.contentLayoutGuide
      NSLayoutConstraint.activate([
        scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
        scroll.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
        scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
        scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
        picker.topAnchor.constraint(equalTo: guide.topAnchor),
        picker.bottomAnchor.constraint(equalTo: guide.bottomAnchor),
        picker.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 12),
        picker.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -12),
        picker.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -24),
      ])
      if !isDay { installInput() }
    }

    private func installInput() {
      input.isHidden = true
      input.spacing = 8
      input.alignment = .center
      input.translatesAutoresizingMaskIntoConstraints = false
      view.addSubview(input)
      let separator = UILabel()
      separator.text = ":"
      for field in [hours, minutes] {
        field.keyboardType = .numberPad
        field.textAlignment = .center
        field.font = .preferredFont(forTextStyle: .title2)
        field.adjustsFontForContentSizeCategory = true
        field.borderStyle = .roundedRect
        field.widthAnchor.constraint(equalToConstant: 62).isActive = true
        field.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
        field.accessibilityLabel =
          configuration[field === hours ? "hourLabel" : "minuteLabel"] as? String
        field.addTarget(self, action: #selector(validateInput), for: .editingChanged)
        field.addTarget(field, action: #selector(UITextField.selectAll(_:)), for: .editingDidBegin)
      }
      for field in [hours, separator, minutes] { input.addArrangedSubview(field) }
      if !uses24Hours { input.addArrangedSubview(period) }
      NSLayoutConstraint.activate([
        input.centerXAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerXAnchor),
        input.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
        input.widthAnchor.constraint(
          lessThanOrEqualTo: view.safeAreaLayoutGuide.widthAnchor, constant: -24),
      ])
    }

    private var typedTime: Date? {
      guard let h = hours.text, let m = minutes.text, h.count <= 2, m.count <= 2,
        let hour = Int(h), let minute = Int(m), (0..<60).contains(minute),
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
      if let toggle = navigationItem.rightBarButtonItems?.last {
        toggle.isSelected = alternate
        toggle.accessibilityLabel = configuration[alternate ? "title" : "alternate"] as? String
      }
      preferredContentSize.height = alternate ? (isDay ? 380 : 104) : 236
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
