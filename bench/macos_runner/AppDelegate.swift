import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  private var activity: NSObjectProtocol?

  override func applicationWillFinishLaunching(_ notification: Notification) {
    // Takes neither the focus nor a place in the Dock.
    NSApp.setActivationPolicy(.accessory)
    // Keeps the system from slowing down an app in the background.
    activity = ProcessInfo.processInfo.beginActivity(
      options: [.userInitiated, .latencyCritical], reason: "Benchmark")
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    true
  }
}
