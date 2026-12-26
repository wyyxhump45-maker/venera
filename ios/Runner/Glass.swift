import Flutter
import UIKit

final class GlassFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(_ messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(withFrame frame: CGRect, viewIdentifier id: Int64, arguments args: Any?) -> FlutterPlatformView {
    let options = args as? [String: Any] ?? [:]
    let dark = options["dark"] as? Bool == true
    if let kind = options["kind"] as? String {
      switch kind {
      case "settings":
        return SettingsList(frame: frame, id: id, messenger: messenger, options: options)
      case "reader":
        return ReaderPanel(frame: frame, id: id, messenger: messenger, options: options)
      default: break
      }
    }
    if options["symbol"] != nil {
      return GlassControlHost(frame, id: id, messenger: messenger, options: options, dark: dark)
    }
    if #available(iOS 26.0, *), let titles = options["titles"] as? [String], !titles.isEmpty {
      return SystemTabs(frame, id: id, messenger: messenger, titles: titles,
        selected: options["selected"] as? Int ?? 0, dark: dark)
    }
    return GlassHost(frame, id: id, messenger: messenger, options: options)
  }
}

// Keep UIKit's own gesture recognizers, lens, hit testing and selected-item
// animation. A custom tint plate or an enclosing effect view flattens the lens.
@available(iOS 26.0, *)
private final class SystemTabs: NSObject, FlutterPlatformView, UITabBarDelegate {
  private let bar = UITabBar()
  private let channel: FlutterMethodChannel

  init(_ frame: CGRect, id: Int64, messenger: FlutterBinaryMessenger,
       titles: [String], selected: Int, dark: Bool) {
    channel = FlutterMethodChannel(name: "venera/tabs/\(id)", binaryMessenger: messenger)
    super.init()
    bar.frame = frame
    bar.overrideUserInterfaceStyle = dark ? .dark : .light
    let icons = ["house.fill", "bookmark.fill", "safari.fill", "square.grid.2x2.fill"]
    bar.items = titles.enumerated().map { i, title in
      UITabBarItem(title: title, image: UIImage(systemName: icons[i % icons.count]), tag: i)
    }
    bar.delegate = self
    select(selected)
    channel.setMethodCallHandler { [weak self] call, reply in
      guard call.method == "sync", let i = call.arguments as? Int else {
        reply(FlutterMethodNotImplemented)
        return
      }
      self?.select(i)
      reply(nil)
    }
  }

  private func select(_ index: Int) {
    guard let items = bar.items, items.indices.contains(index),
          bar.selectedItem !== items[index] else { return }
    bar.selectedItem = items[index]
  }

  func tabBar(_ tabBar: UITabBar, didSelect item: UITabBarItem) {
    channel.invokeMethod("select", arguments: item.tag)
  }

  func view() -> UIView { bar }
  deinit { channel.setMethodCallHandler(nil) }
}

// Leave highlighting and spring timing to UIKit. Do not stretch the
// wrapper again while the system is already animating a press.
private final class GlassControlHost: NSObject, FlutterPlatformView {
  private let root = UIView()
  private let channel: FlutterMethodChannel

  init(_ frame: CGRect, id: Int64, messenger: FlutterBinaryMessenger,
       options: [String: Any], dark: Bool) {
    channel = FlutterMethodChannel(name: "venera/control/\(id)", binaryMessenger: messenger)
    super.init()
    root.frame = frame
    root.overrideUserInterfaceStyle = dark ? .dark : .light
    let container = UIView(frame: root.bounds)
    container.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    root.addSubview(container)
    let button = UIButton(type: .system)
    button.frame = container.bounds
    button.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    let name = options["symbol"] as? String ?? ""
    let label = options["label"] as? String ?? ""
    let text = options["text"] as? String
    let highlight = options["prominent"] as? Bool == true
    let icon = name.isEmpty ? nil : UIImage(systemName: name,
      withConfiguration: UIImage.SymbolConfiguration(pointSize: text == nil ? 19 : 16, weight: .semibold))
    if #available(iOS 26.0, *) {
      var config: UIButton.Configuration = highlight ? .prominentGlass() : .glass()
      config.cornerStyle = .capsule
      config.contentInsets = .zero
      config.image = icon
      config.title = text
      config.imagePadding = 6
      config.baseForegroundColor = highlight ? .white : .label
      if highlight { config.baseBackgroundColor = .systemBlue }
      button.configuration = config
    } else {
      let backdrop = MaterialSurface(frame: container.bounds, radius: 24, interactive: false)
      backdrop.isUserInteractionEnabled = false
      backdrop.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      container.addSubview(backdrop)
      button.tintColor = .systemBlue
      button.setTitleColor(.systemBlue, for: .normal)
      button.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
      button.setTitle(text, for: .normal)
      button.setImage(icon, for: .normal)
    }
    button.titleLabel?.adjustsFontSizeToFitWidth = true
    button.titleLabel?.minimumScaleFactor = 0.7
    button.accessibilityLabel = label
    button.isEnabled = options["enabled"] as? Bool ?? true
    if let entries = options["menu"] as? [String], !entries.isEmpty {
      let symbols = options["icons"] as? [String] ?? []
      button.menu = UIMenu(children: entries.enumerated().map { i, title in
        let symbol = symbols.indices.contains(i) ? symbols[i] : ""
        return UIAction(title: title, image: symbol.isEmpty ? nil : UIImage(systemName: symbol)) {
          [weak self] _ in self?.channel.invokeMethod("action", arguments: i)
        }
      })
      button.showsMenuAsPrimaryAction = true
    } else {
      button.addTarget(self, action: #selector(pressed), for: .touchUpInside)
    }
    container.addSubview(button)
  }

  @objc private func pressed() { channel.invokeMethod("action", arguments: 0) }
  func view() -> UIView { root }
}

private final class GlassHost: NSObject, FlutterPlatformView {
  private let surface: MaterialSurface
  private var channel: FlutterMethodChannel?

  init(_ frame: CGRect, id: Int64, messenger: FlutterBinaryMessenger, options: [String: Any]) {
    let titles = options["titles"] as? [String] ?? []
    let tabs = !titles.isEmpty
    let radius = (options["radius"] as? NSNumber)?.doubleValue ?? 28
    surface = MaterialSurface(frame: frame, radius: CGFloat(radius), interactive: false)
    super.init()
    surface.overrideUserInterfaceStyle = options["dark"] as? Bool == true ? .dark : .light
    surface.isUserInteractionEnabled = tabs
    surface.accessibilityElementsHidden = !tabs
    guard tabs else { return }
    let channel = FlutterMethodChannel(name: "venera/tabs/\(id)", binaryMessenger: messenger)
    self.channel = channel
    let strip = FrostedTabs(titles: titles, selected: options["selected"] as? Int ?? 0)
    strip.frame = surface.contentView.bounds
    strip.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    surface.contentView.addSubview(strip)
    strip.didChoose = { [weak channel] index in channel?.invokeMethod("select", arguments: index) }
    channel.setMethodCallHandler { [weak strip] call, reply in
      guard call.method == "sync", let index = call.arguments as? Int else {
        reply(FlutterMethodNotImplemented)
        return
      }
      strip?.sync(index)
      reply(nil)
    }
  }

  func view() -> UIView { surface }
  deinit { channel?.setMethodCallHandler(nil) }
}

private final class MaterialSurface: UIVisualEffectView {
  private let radius: CGFloat
  private let interactive: Bool

  init(frame: CGRect, radius: CGFloat, interactive: Bool) {
    self.radius = radius
    self.interactive = interactive
    super.init(effect: nil)
    self.frame = frame
    clipsToBounds = true
    layer.cornerCurve = .continuous
    refresh()
    NotificationCenter.default.addObserver(self, selector: #selector(refresh),
      name: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil)
  }

  required init?(coder: NSCoder) { fatalError("Programmatic view") }

  override func layoutSubviews() {
    super.layoutSubviews()
    layer.cornerRadius = min(radius, bounds.height / 2)
  }

  @objc private func refresh() {
    let solid = UIAccessibility.isReduceTransparencyEnabled
    backgroundColor = solid ? .secondarySystemBackground : .clear
    if solid {
      effect = nil
    } else if #available(iOS 26.0, *) {
      let material = UIGlassEffect()
      material.isInteractive = interactive
      effect = material
    } else {
      effect = UIBlurEffect(style: .systemMaterial)
    }
  }
}

private final class FrostedTabs: UIView {
  var didChoose: ((Int) -> Void)?
  private let lens = UIView()
  private var buttons = [UIButton]()
  private var selected: Int
  private var lastSize = CGSize.zero
  private var slot: CGFloat { max(1, (bounds.width - 10) / CGFloat(buttons.count)) }

  init(titles: [String], selected: Int) {
    self.selected = selected
    super.init(frame: .zero)
    lens.isUserInteractionEnabled = false
    lens.backgroundColor = UIColor.tertiarySystemFill
    lens.layer.cornerCurve = .continuous
    addSubview(lens)
    let icons = ["house.fill", "bookmark.fill", "safari.fill", "square.grid.2x2.fill"]
    for (index, title) in titles.enumerated() {
      let button = UIButton(type: .custom)
      button.tag = index
      button.accessibilityLabel = title
      button.addTarget(self, action: #selector(tapped(_:)), for: .touchUpInside)
      let configuration = UIImage.SymbolConfiguration(pointSize: 20, weight: .medium)
      let image = UIImageView(image: UIImage(systemName: icons[index % icons.count], withConfiguration: configuration))
      image.contentMode = .scaleAspectFit
      let label = UILabel()
      label.text = title
      label.font = UIFont.systemFont(ofSize: 11, weight: .semibold)
      label.minimumScaleFactor = 0.75
      label.adjustsFontSizeToFitWidth = true
      label.textAlignment = .center
      label.tag = 101
      let stack = UIStackView(arrangedSubviews: [image, label])
      stack.isUserInteractionEnabled = false
      stack.axis = .vertical
      stack.spacing = 3
      stack.translatesAutoresizingMaskIntoConstraints = false
      button.addSubview(stack)
      NSLayoutConstraint.activate([
        stack.centerYAnchor.constraint(equalTo: button.centerYAnchor),
        stack.leadingAnchor.constraint(equalTo: button.leadingAnchor, constant: 3),
        stack.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: -3),
        image.heightAnchor.constraint(equalToConstant: 23)
      ])
      addSubview(button)
      buttons.append(button)
    }
    updateLabels()
  }

  required init?(coder: NSCoder) { fatalError("Programmatic view") }

  private func updateLabels() {
    for button in buttons {
      let active = button.tag == selected
      button.accessibilityTraits = active ? [.button, .selected] : [.button]
      button.tintColor = active ? .systemBlue : .label
      (button.viewWithTag(101) as? UILabel)?.textColor = button.tintColor
    }
  }

  private func centerX(_ index: Int) -> CGFloat { 5 + (CGFloat(index) + 0.5) * slot }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard lastSize != bounds.size else { return }
    lastSize = bounds.size
    for button in buttons {
      button.frame = CGRect(x: 5 + CGFloat(button.tag) * slot, y: 0, width: slot, height: bounds.height)
    }
    lens.bounds.size = CGSize(width: slot, height: max(0, bounds.height - 10))
    lens.center = CGPoint(x: centerX(selected), y: bounds.midY)
    lens.layer.cornerRadius = lens.bounds.height / 2
  }

  private func settle(_ index: Int) {
    guard buttons.indices.contains(index) else { return }
    selected = index
    updateLabels()
    lens.center.x = centerX(index)
  }

  func sync(_ index: Int) {
    if index != selected { settle(index) }
  }

  @objc private func tapped(_ sender: UIButton) {
    settle(sender.tag)
    didChoose?(sender.tag)
  }
}

// A native alert owns the input field, keyboard and validation. These are
// presented over the Flutter host rather than in a second clipped overlay.
enum GlassPresentation {
  static func present(_ method: String, options: [String: Any], from host: UIViewController,
                      reply: @escaping FlutterResult) {
    guard method == "jump" || method == "choose" else {
      reply(FlutterMethodNotImplemented)
      return
    }
    let jump = method == "jump"
    let wide = host.traitCollection.userInterfaceIdiom == .pad
    let alert = UIAlertController(title: options["title"] as? String, message: options["hint"] as? String,
                                  preferredStyle: jump || wide ? .alert : .actionSheet)
    alert.overrideUserInterfaceStyle = options["dark"] as? Bool == true ? .dark : .light
    if jump {
      let current = options["current"] as? Int ?? 1
      let maximum = options["maximum"] as? Int
      alert.addTextField { field in
        field.keyboardType = .numberPad
        field.placeholder = String(current)
        field.textAlignment = .center
        field.accessibilityLabel = options["title"] as? String
        field.textColor = .label
        field.clearButtonMode = .whileEditing
      }
      let submit = UIAlertAction(title: options["confirm"] as? String, style: .default) { [weak alert] _ in
        reply(Int(alert?.textFields?.first?.text ?? ""))
      }
      submit.isEnabled = false
      alert.addAction(submit)
      alert.preferredAction = submit
      alert.textFields?.first?.addAction(UIAction { [weak alert, weak submit] _ in
        let value = Int(alert?.textFields?.first?.text ?? "") ?? 0
        submit?.isEnabled = value > 0 && value <= (maximum ?? Int.max)
      }, for: .editingChanged)
    } else {
      let labels = options["items"] as? [String] ?? []
      let current = options["selected"] as? Int
      for (index, label) in labels.enumerated() {
        alert.addAction(UIAlertAction(title: index == current ? "✓  " + label : label,
                                     style: .default) { _ in reply(index) })
      }
    }
    alert.addAction(UIAlertAction(title: options["cancel"] as? String, style: .cancel) { _ in reply(nil) })
    host.present(alert, animated: !UIAccessibility.isReduceMotionEnabled)
  }
}

// One UIKit list for the compact settings root. The Flutter route at each
// index still owns the actual settings, user data and save callbacks.
private final class SettingsList: NSObject, FlutterPlatformView, UITableViewDataSource, UITableViewDelegate {
  private let table: UITableView
  private let titles: [String]
  private let sections = [[0, 1, 2, 3], [4, 5], [6, 7]]
  private let symbols = ["safari.fill", "book.fill", "paintpalette.fill", "bookmark.fill",
                         "square.grid.2x2.fill", "globe", "info.circle.fill", "hammer.fill"]
  private let colors: [UIColor] = [.systemBlue, .systemOrange, .systemIndigo, .systemPink,
                                  .systemGray, .systemGreen, .systemBlue, .systemGray]
  private let channel: FlutterMethodChannel

  init(frame: CGRect, id: Int64, messenger: FlutterBinaryMessenger, options: [String: Any]) {
    titles = options["items"] as? [String] ?? []
    channel = FlutterMethodChannel(name: "venera/widget/\(id)", binaryMessenger: messenger)
    table = UITableView(frame: frame, style: .insetGrouped)
    super.init()
    table.overrideUserInterfaceStyle = options["dark"] as? Bool == true ? .dark : .light
    table.contentInsetAdjustmentBehavior = .never
    table.contentInset.bottom = CGFloat((options["bottom"] as? NSNumber)?.doubleValue ?? 0)
    table.rowHeight = UITableView.automaticDimension
    table.estimatedRowHeight = 52
    table.dataSource = self
    table.delegate = self
  }

  func view() -> UIView { table }
  func numberOfSections(in tableView: UITableView) -> Int { sections.count }
  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    sections[section].count
  }
  func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
    let cell = tableView.dequeueReusableCell(withIdentifier: "entry")
      ?? UITableViewCell(style: .default, reuseIdentifier: "entry")
    let i = sections[path.section][path.row]
    guard titles.indices.contains(i) else { return cell }
    var config = cell.defaultContentConfiguration()
    config.text = titles[i]
    config.textProperties.font = .preferredFont(forTextStyle: .body)
    config.textProperties.numberOfLines = 0
    let badge = UIGraphicsImageRenderer(size: CGSize(width: 30, height: 30)).image { _ in
      colors[i].setFill()
      UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: 30, height: 30), cornerRadius: 7).fill()
      if let image = UIImage(systemName: symbols[i], withConfiguration:
          UIImage.SymbolConfiguration(pointSize: 16, weight: .medium)) {
        image.withTintColor(.white, renderingMode: .alwaysOriginal).draw(
          at: CGPoint(x: (30 - image.size.width) / 2, y: (30 - image.size.height) / 2))
      }
    }
    config.image = badge.withRenderingMode(.alwaysOriginal)
    config.imageToTextPadding = 12
    cell.contentConfiguration = config
    cell.accessoryType = .disclosureIndicator
    return cell
  }
  func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
    tableView.deselectRow(at: path, animated: true)
    channel.invokeMethod("row", arguments: sections[path.section][path.row])
  }
}

// The slider and all reader shortcuts share one platform view. Changes
// while scrubbing update the local counter only; commit a single page on release.
private final class ReaderPanel: NSObject, FlutterPlatformView {
  private let root = UIView()
  private let group = UIVisualEffectView(effect: nil)
  private let rail = UIVisualEffectView(effect: nil)
  private let dock = UIVisualEffectView(effect: nil)
  private let track = UISlider()
  private let counter = UILabel()
  private let shortcuts = UIStackView()
  private let channel: FlutterMethodChannel
  private var page = 1
  private var total = 1
  private var initialized = false

  init(frame: CGRect, id: Int64, messenger: FlutterBinaryMessenger, options: [String: Any]) {
    channel = FlutterMethodChannel(name: "venera/widget/\(id)", binaryMessenger: messenger)
    super.init()
    root.frame = frame
    root.overrideUserInterfaceStyle = options["dark"] as? Bool == true ? .dark : .light
    group.frame = root.bounds
    group.autoresizingMask = [.flexibleHeight, .flexibleWidth]
    root.addSubview(group)
    for part in [rail, dock] {
      part.translatesAutoresizingMaskIntoConstraints = false
      part.clipsToBounds = true
      part.layer.cornerRadius = 24
      part.layer.cornerCurve = .continuous
      group.contentView.addSubview(part)
    }
    NSLayoutConstraint.activate([
      rail.topAnchor.constraint(equalTo: group.contentView.topAnchor),
      rail.leftAnchor.constraint(equalTo: group.contentView.leftAnchor),
      rail.rightAnchor.constraint(equalTo: group.contentView.rightAnchor),
      rail.heightAnchor.constraint(equalToConstant: 48),
      dock.bottomAnchor.constraint(equalTo: group.contentView.bottomAnchor),
      dock.widthAnchor.constraint(lessThanOrEqualTo: group.contentView.widthAnchor),
      dock.centerXAnchor.constraint(equalTo: group.contentView.centerXAnchor),
      dock.heightAnchor.constraint(equalToConstant: 48)
    ])
    let labels = options["labels"] as? [String] ?? []
    let icons = options["icons"] as? [String] ?? []
    let reversed = options["reverse"] as? Bool == true
    let first = button(reversed ? "forward.end.fill" : "backward.end.fill", index: 0, labels: labels)
    let last = button(reversed ? "backward.end.fill" : "forward.end.fill", index: 1, labels: labels)
    track.semanticContentAttribute = reversed ? .forceRightToLeft : .forceLeftToRight
    track.accessibilityLabel = options["progress"] as? String
    track.minimumValue = 1
    track.addTarget(self, action: #selector(preview), for: .valueChanged)
    track.addTarget(self, action: #selector(commit), for: [.touchUpInside, .touchUpOutside])
    track.addTarget(self, action: #selector(reset), for: .touchCancel)
    let tap = UITapGestureRecognizer(target: self, action: #selector(seek(_:)))
    tap.cancelsTouchesInView = false
    track.addGestureRecognizer(tap)
    counter.textAlignment = .center
    counter.adjustsFontSizeToFitWidth = true
    counter.minimumScaleFactor = 0.65
    counter.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    let row = UIStackView(arrangedSubviews: [first, track, counter, last])
    row.spacing = 5
    row.semanticContentAttribute = .forceLeftToRight
    row.alignment = .center
    rail.contentView.addSubview(row)
    fill(row, in: rail.contentView)
    counter.widthAnchor.constraint(equalToConstant: 66).isActive = true
    first.widthAnchor.constraint(equalToConstant: 44).isActive = true
    last.widthAnchor.constraint(equalToConstant: 44).isActive = true
    shortcuts.distribution = .fillEqually
    for (offset, icon) in icons.enumerated() {
      shortcuts.addArrangedSubview(button(icon, index: offset + 2, labels: labels))
    }
    dock.contentView.addSubview(shortcuts)
    fill(shortcuts, in: dock.contentView)
    let preferred = dock.widthAnchor.constraint(equalToConstant: CGFloat(icons.count * 57 + 12))
    preferred.priority = .defaultHigh
    preferred.isActive = true
    refreshMaterial()
    configure(options)
    NotificationCenter.default.addObserver(self, selector: #selector(refreshMaterial),
      name: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil)
    channel.setMethodCallHandler { [weak self] call, reply in
      if call.method == "update", let values = call.arguments as? [String: Any] {
        self?.configure(values)
        reply(nil)
      } else { reply(FlutterMethodNotImplemented) }
    }
    if #available(iOS 26.0, *), !UIAccessibility.isReduceMotionEnabled,
       !UIAccessibility.isReduceTransparencyEnabled {
      dock.transform = CGAffineTransform(translationX: 0, y: -18)
      DispatchQueue.main.async { [weak self] in
        UIView.animate(withDuration: 0.24, delay: 0, options: [.curveEaseOut, .allowUserInteraction],
                       animations: { self?.dock.transform = .identity })
      }
    }
  }

  @objc private func refreshMaterial() {
    let solid = UIAccessibility.isReduceTransparencyEnabled
    if #available(iOS 26.0, *), !solid {
      let material = UIGlassContainerEffect()
      material.spacing = 6
      group.effect = material
    } else { group.effect = nil }
    for part in [rail, dock] {
      part.backgroundColor = solid ? .secondarySystemBackground : .clear
      if solid { part.effect = nil }
      else if #available(iOS 26.0, *) { part.effect = UIGlassEffect() }
      else { part.effect = UIBlurEffect(style: .systemMaterial) }
    }
  }

  private func fill(_ view: UIView, in parent: UIView) {
    view.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      view.topAnchor.constraint(equalTo: parent.topAnchor),
      view.bottomAnchor.constraint(equalTo: parent.bottomAnchor),
      view.leftAnchor.constraint(equalTo: parent.leftAnchor),
      view.rightAnchor.constraint(equalTo: parent.rightAnchor)
    ])
  }

  private func button(_ icon: String, index: Int, labels: [String]) -> UIButton {
    let item = UIButton(type: .system)
    item.setImage(UIImage(systemName: icon), for: .normal)
    item.tintColor = icon == "heart.fill" ? .systemPink : .label
    item.accessibilityLabel = labels.indices.contains(index) ? labels[index] : icon
    item.tag = index
    item.addTarget(self, action: #selector(performAction(_:)), for: .touchUpInside)
    item.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
    return item
  }

  @objc private func performAction(_ sender: UIButton) {
    channel.invokeMethod("action", arguments: sender.tag)
  }

  private func configure(_ options: [String: Any]) {
    page = options["page"] as? Int ?? 1
    total = max(1, options["total"] as? Int ?? 1)
    track.maximumValue = Float(max(2, total))
    track.isEnabled = total > 1
    if !track.isTracking { reset() }
    initialized = true
  }

  private func display(_ current: Int) {
    counter.text = "\(current) / \(total)"
    track.accessibilityValue = counter.text
  }
  @objc private func reset() { track.value = Float(page); display(page) }
  @objc private func preview() {
    display(Int(track.value.rounded()))
    if !track.isTracking && initialized { commit() }
  }
  @objc private func seek(_ tap: UITapGestureRecognizer) {
    guard total > 1 else { return }
    let x = tap.location(in: track).x
    var fraction = max(0, min(1, (x - 14) / max(1, track.bounds.width - 28)))
    if track.semanticContentAttribute == .forceRightToLeft { fraction = 1 - fraction }
    track.value = 1 + Float(fraction) * Float(total - 1)
    commit()
  }
  @objc private func commit() {
    let target = min(total, max(1, Int(track.value.rounded())))
    if target == page { reset(); return }
    page = target
    reset()
    UISelectionFeedbackGenerator().selectionChanged()
    channel.invokeMethod("page", arguments: target)
  }
  func view() -> UIView { root }
  deinit { channel.setMethodCallHandler(nil) }
}
