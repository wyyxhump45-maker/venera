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
    GlassHost(frame, id: id, messenger: messenger, options: args as? [String: Any] ?? [:])
  }
}

// Flutter draws toolbar labels and actions above decorative views. Only the
// tab strip handles touches natively, so scrolling and reader gestures stay in Flutter.
private final class GlassHost: NSObject, FlutterPlatformView {
  private let surface: MaterialSurface
  private var channel: FlutterMethodChannel?

  init(_ frame: CGRect, id: Int64, messenger: FlutterBinaryMessenger, options: [String: Any]) {
    let titles = options["titles"] as? [String] ?? []
    let tabs = !titles.isEmpty
    let radius = (options["radius"] as? NSNumber)?.doubleValue ?? 28
    surface = MaterialSurface(frame: frame, radius: CGFloat(radius), interactive: tabs)
    super.init()
    surface.overrideUserInterfaceStyle = options["dark"] as? Bool == true ? .dark : .light
    surface.isUserInteractionEnabled = tabs
    surface.accessibilityElementsHidden = !tabs
    guard tabs else { return }
    let channel = FlutterMethodChannel(name: "venera/tabs/\(id)", binaryMessenger: messenger)
    self.channel = channel
    let strip = TabStrip(titles: titles, selected: options["selected"] as? Int ?? 0)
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

private final class TabStrip: UIView {
  var didChoose: ((Int) -> Void)?
  private let lens = UIView()
  private var buttons = [UIButton]()
  private var selected: Int
  private var dragging = false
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
    if #available(iOS 26.0, *) {
      addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(pan(_:))))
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
    let move = {
      self.lens.center.x = self.centerX(index)
      self.lens.transform = .identity
    }
    if #available(iOS 26.0, *), !UIAccessibility.isReduceMotionEnabled {
      UIView.animate(withDuration: 0.4, delay: 0, usingSpringWithDamping: 0.78,
        initialSpringVelocity: 0.2, options: [.allowUserInteraction, .beginFromCurrentState],
        animations: move, completion: nil)
    } else { move() }
  }

  func sync(_ index: Int) {
    if index != selected && !dragging { settle(index) }
  }

  @objc private func tapped(_ sender: UIButton) {
    settle(sender.tag)
    didChoose?(sender.tag)
  }

  @objc private func pan(_ gesture: UIPanGestureRecognizer) {
    let x = min(max(gesture.location(in: self).x, centerX(0)), centerX(buttons.count - 1))
    switch gesture.state {
    case .began, .changed:
      dragging = true
      if !UIAccessibility.isReduceMotionEnabled {
        lens.center.x = x
        lens.transform = CGAffineTransform(scaleX: 1.06, y: 1.08)
      }
    case .ended:
      dragging = false
      let index = min(buttons.count - 1, max(0, Int((x - 5) / slot)))
      settle(index)
      didChoose?(index)
    case .cancelled, .failed:
      dragging = false
      settle(selected)
    default: break
    }
  }
}
