import Cocoa
import FlutterMacOS

// The sandbox only receives user-selected directories or the opened history document.
final class Documents {
  static let shared = Documents()
  private var active: [String: URL] = [:]
  private var tried = Set<String>()
  let home = String(cString: getpwuid(getuid()).pointee.pw_dir)
  func location(_ name: String) -> URL {
    let dir = name == "history" ? "Library/Application Support/Turncast/History.turncast" : "." + name
    return URL(fileURLWithPath: home).appendingPathComponent(dir, isDirectory: true)
  }
  func accept(_ url: URL, as name: String) -> Bool {
    let path = url.standardizedFileURL.path
    let target = location(name)
    let setup = name == "history" && path == target.deletingLastPathComponent().path
    guard path == target.path || setup else { return false }
    if active[name] == nil {
      _ = url.startAccessingSecurityScopedResource()
      if setup {
        do {
          try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        } catch {
          url.stopAccessingSecurityScopedResource()
          return false
        }
      }
      active[name] = url
    }
    if let data = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) {
      UserDefaults.standard.set(data, forKey: "document." + name)
    }
    return true
  }
  func restore(_ name: String) -> Bool {
    if active[name] != nil { return true }
    if name == "history" {
      let opened = location(name)
      if FileManager.default.isReadableFile(atPath: opened.appendingPathComponent("turncast.json").path) {
        return accept(opened, as: name)
      }
    }
    if !tried.insert(name).inserted { return false }
    var stale = false
    guard let data = UserDefaults.standard.data(forKey: "document." + name),
      let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI],
                           relativeTo: nil, bookmarkDataIsStale: &stale) else { return false }
    return accept(url, as: name)
  }
  func choose(_ name: String, result: @escaping FlutterResult) {
    guard ["history", "codex", "claude"].contains(name) else { result(false); return }
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.treatsFilePackagesAsDirectories = true
    panel.showsHiddenFiles = true
    panel.allowsMultipleSelection = false
    panel.directoryURL = location(name)
    panel.canCreateDirectories = true
    panel.prompt = "授权此目录"
    panel.message = "请选择 " + location(name).path
    if name == "history" {
      panel.directoryURL = location(name).deletingLastPathComponent().deletingLastPathComponent()
      panel.message = "请选择 Turncast 文件夹或其中的 History.turncast。首次使用时，请在 Application Support 中新建并选择 Turncast 文件夹。"
    }
    panel.begin { response in
      guard response == .OK, let url = panel.url else { result(false); return }
      result(self.accept(url, as: name))
    }
  }
}

@main
class AppDelegate: FlutterAppDelegate {
  override func application(_ application: NSApplication, open urls: [URL]) {
    for url in urls where url.isFileURL {
      _ = Documents.shared.accept(url, as: "history")
    }
  }
  override func application(_ sender: NSApplication, openFiles filenames: [String]) {
    let opened = filenames.contains { Documents.shared.accept(URL(fileURLWithPath: $0), as: "history") }
    sender.reply(toOpenOrPrint: opened ? .success : .failure)
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
}
