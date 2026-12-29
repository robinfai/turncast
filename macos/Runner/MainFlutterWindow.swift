import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var bridge: FlutterMethodChannel?
  @IBAction func showModelSettings(_ sender: Any?) {
    bridge?.invokeMethod("showModelSettings", arguments: nil)
  }

  override func awakeFromNib() {
    _ = umask(0o077)
    let controller = FlutterViewController()
    contentViewController = controller
    let visible = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1240, height: 850)
    minSize = NSSize(width: 930, height: 570)
    setContentSize(NSSize(width: min(1360, visible.width - 48), height: min(850, visible.height - 56)))
    title = "Turncast"
    titleVisibility = .hidden
    titlebarAppearsTransparent = true
    styleMask.insert(.fullSizeContentView)
    if #available(macOS 11.0, *) { titlebarSeparatorStyle = .none }
    appearance = NSAppearance(named: UserDefaults.standard.bool(forKey: "darkTheme") ? .darkAqua : .aqua)
    center()
    let channel = FlutterMethodChannel(name: "turncast/window", binaryMessenger: controller.engine.binaryMessenger)
    self.bridge = channel
    channel.setMethodCallHandler { [weak self] call, result in
      let docs = Documents.shared
      let name = call.arguments as? String ?? "history"
      switch call.method {
      case "openSettingsOnLaunch":
        result(ProcessInfo.processInfo.arguments.contains("--model-settings"))
      case "loadModels":
        result(UserDefaults.standard.string(forKey: "modelProfiles"))
      case "saveModels":
        guard let settings = call.arguments as? String else {
          result(FlutterError(code: "invalid_settings", message: "Expected preferences", details: nil))
          return
        }
        UserDefaults.standard.set(settings, forKey: "modelProfiles")
        result(nil)
      case "isDark": result(UserDefaults.standard.bool(forKey: "darkTheme"))
      case "setDark":
        let dark = call.arguments as? Bool ?? false
        UserDefaults.standard.set(dark, forKey: "darkTheme")
        self?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        result(nil)
      case "home": result(docs.home)
      case "restore": result(docs.restore(name))
      case "choose": docs.choose(name, result: result)
      case "drag":
        if let event = NSApp.currentEvent { self?.performDrag(with: event) }
        result(nil)
      case "zoom": self?.zoom(nil); result(nil)
      default: result(FlutterMethodNotImplemented)
      }
    }
    RegisterGeneratedPlugins(registry: controller)
    super.awakeFromNib()
  }
}
