import UIKit

// Isolated UIKit smoke test only. Replace the Flutter transport, never UIKit,
// and compile the production Glass.swift without touching the Runner project.
typealias FlutterResult = (Any?) -> Void
let FlutterMethodNotImplemented = NSObject()
struct FlutterMethodCall { let method: String; let arguments: Any? }
class FlutterBinaryMessenger { var events: [(String, Int)] = [] }
protocol FlutterPlatformViewFactory {}
protocol FlutterPlatformView { func view() -> UIView }
protocol FlutterMessageCodec {}
class FlutterStandardMessageCodec: NSObject, FlutterMessageCodec {
  static func sharedInstance() -> FlutterStandardMessageCodec { .init() }
}
class FlutterMethodChannel {
  let messenger: FlutterBinaryMessenger
  init(name: String, binaryMessenger: FlutterBinaryMessenger) { messenger = binaryMessenger }
  func setMethodCallHandler(_ handler: ((FlutterMethodCall, @escaping FlutterResult) -> Void)?) {}
  func invokeMethod(_ name: String, arguments: Any?) {
    if let i = arguments as? Int { messenger.events.append((name, i)) }
  }
}

@main
final class Probe: UIResponder, UIApplicationDelegate {
  var window: UIWindow?
  let root = UIViewController()
  let bus = FlutterBinaryMessenger()
  var controls: [FlutterPlatformView] = []
  func application(_ application: UIApplication,
                   didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
    let scene = UIWindow(frame: UIScreen.main.bounds)
    root.view.backgroundColor = .systemGroupedBackground
    scene.rootViewController = root
    window = scene
    scene.makeKeyAndVisible()
    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.run() }
    return true
  }
  func find<T: UIView>(_ type: T.Type, in view: UIView) -> T? {
    if let result = view as? T { return result }
    for child in view.subviews {
      if let result = find(type, in: child) { return result }
    }
    return nil
  }
  func run() {
    let factory = GlassFactory(bus)
    func add(_ y: CGFloat, _ height: CGFloat, _ options: [String: Any]) -> UIView {
      let bounds = CGRect(x: 0, y: y, width: 352, height: height)
      let host = factory.create(withFrame: bounds, viewIdentifier: Int64(controls.count), arguments: options)
      controls.append(host)
      let view = host.view()
      view.frame = bounds
      root.view.addSubview(view)
      view.layoutIfNeeded()
      return view
    }
    let titles = ["Home","Favorites","Explore","Categories"]
    let tabs = add(680, 96, ["titles": titles, "selected": 1]) as! UITabBar
    precondition(tabs.selectedItem?.tag == 1 && tabs.items?.count == 4)
    let settings = add(70, 424, ["kind":"settings", "items":(0..<8).map { "Entry \($0)" }]) as! UITableView
    precondition(settings.numberOfSections == 3 && settings.numberOfRows(inSection: 0) == 4)
    settings.delegate?.tableView?(settings, didSelectRowAt: IndexPath(row: 1, section: 1))
    precondition(bus.events.last?.0 == "row" && bus.events.last?.1 == 5)
    let panel = add(530, 105, ["kind":"reader", "page":2, "total":31,
      "icons":["heart","timer","list.bullet","arrow.down.to.line","square.and.arrow.up"]])
    let slider = find(UISlider.self, in: panel)!
    precondition(slider.value == 2 && slider.maximumValue == 31 && slider.bounds.width > 50)
    slider.value = 9
    slider.sendActions(for:.touchUpInside)
    precondition(bus.events.count == 2 && bus.events.last?.0 == "page" && bus.events.last?.1 == 9)
    GlassPresentation.present("jump", options: ["title":"Jump to page", "maximum":31,
      "current":1, "hint":"1 – 31", "confirm":"Jump", "cancel":"Cancel"], from:root) { _ in }
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
      let dialog = self.root.presentedViewController as! UIAlertController
      let field = dialog.textFields!.first!
      let submit = dialog.preferredAction!
      let rect = field.convert(field.bounds, to: self.window)
      precondition(field.window != nil && field.bounds.width > 30 && field.bounds.height > 8)
      precondition(self.window!.bounds.contains(rect) && !field.isHidden && field.alpha > 0)
      for (input, expected) in [("",false), ("0",false), ("32",false), ("a",false), ("1",true), ("31",true)] {
        field.text = input
        field.sendActions(for: .editingChanged)
        precondition(submit.isEnabled == expected)
      }
      let result = "PASS iOS \(UIDevice.current.systemVersion) tabs=4 settings=8 page=9 jump=\(rect) validation=6"
      let dir = FileManager.default.urls(for:.documentDirectory, in:.userDomainMask)[0]
      try! result.write(to:dir.appendingPathComponent("result.txt"), atomically:true, encoding:.utf8)
    }
  }
}
