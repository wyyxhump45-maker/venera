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

// UIKit owns the glass highlight and refraction. Translate the control's
// container slightly in window coordinates, without fighting its highlight.
private final class TrackingButton: UIButton {
  private var start: CGPoint?
  private var pulled = false

  override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
    start = touch.location(in: window)
    pulled = false
    return super.beginTracking(touch, with: event)
  }

  override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
    if let start = start {
      let point = touch.location(in: window)
      let dx = point.x - start.x, dy = point.y - start.y
      let distance = hypot(dx, dy)
      if distance > 28 { pulled = true }
      if #available(iOS 26.0, *), !UIAccessibility.isReduceMotionEnabled {
        let gain = 13 / (distance + 28)
        let stretch = min(distance / 260, 0.085)
        let angle = atan2(dy, dx)
        superview?.transform = CGAffineTransform(translationX: dx * gain, y: dy * gain)
          .rotated(by: angle).scaledBy(x: 1 + stretch, y: 1 - stretch * 0.45).rotated(by: -angle)
      }
    }
    let tracking = super.continueTracking(touch, with: event)
    if !tracking { restore() }
    return tracking
  }

  private func restore() {
    start = nil
    guard let container = superview, !container.transform.isIdentity else { return }
    UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.38,
      delay: 0, usingSpringWithDamping: 0.68, initialSpringVelocity: 0,
      options: [.beginFromCurrentState, .allowUserInteraction],
      animations: { container.transform = .identity }, completion: nil)
  }

  override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
    restore()
    super.endTracking(touch, with: event)
  }

  override func cancelTracking(with event: UIEvent?) {
    restore()
    super.cancelTracking(with: event)
  }

  override func sendAction(_ action: Selector, to target: Any?, for event: UIEvent?) {
    if pulled && event?.type == .touches { return }
    super.sendAction(action, to: target, for: event)
  }
}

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
    let button = TrackingButton(frame: container.bounds)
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
    let backing = MaterialSurface(frame: frame, radius: CGFloat(radius), interactive: false)
    surface = backing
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
