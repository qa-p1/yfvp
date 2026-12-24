import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  /// What yfvp was opened with, until the app asks for it.
  private var early: [String] = []
  private var channel: FlutterMethodChannel?
  private var ready = false

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  /// Files that the Finder opens with yfvp, or that were dropped on its icon.
  override func application(_ application: NSApplication, open urls: [URL]) {
    let l = urls.map { $0.isFileURL ? $0.path : $0.absoluteString }
    if ready { channel?.invokeMethod("open", arguments: l) } else { early += l }
  }

  func talk(_ messenger: FlutterBinaryMessenger) {
    let c = FlutterMethodChannel(name: "yfvp/mac", binaryMessenger: messenger)
    c.setMethodCallHandler { [weak self] call, result in
      guard let self, call.method == "ready" else { return result(FlutterMethodNotImplemented) }
      self.ready = true
      result(self.early)
      self.early = []
    }
    channel = c
  }
}
