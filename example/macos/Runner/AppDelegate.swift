import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  // A tray app keeps running with no window on screen: the popup hides its only
  // window every time it loses focus.
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
