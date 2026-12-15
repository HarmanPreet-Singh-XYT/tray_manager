import Cocoa
import FlutterMacOS

/// Streams every mouse-button press on the desktop to Dart.
///
/// The tray icon itself belongs to nativeapi and reports only whole left and
/// right clicks. This adds what it does not: the middle button, the modifier
/// keys held during a click, and clicks anywhere else (for closing a popup).
///
/// Two monitors are needed: a global one sees presses in other apps, a local one
/// sees presses in this app, which includes the status bar item. Mouse events
/// need no accessibility permission, unlike keyboard ones. Nothing is installed
/// until Dart listens, and everything is removed when it stops.
public class TrayManagerPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  private var globalMonitor: Any?
  private var localMonitor: Any?
  private var sink: FlutterEventSink?

  deinit {
    // The engine can go away without cancelling the stream.
    removeMonitors()
  }

  public static func register(with registrar: FlutterPluginRegistrar) {
    let instance = TrayManagerPlugin()
    let channel = FlutterEventChannel(
      name: "tray_manager/mouse", binaryMessenger: registrar.messenger)
    channel.setStreamHandler(instance)
  }

  public func onListen(
    withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    // A Dart hot restart listens again without cancelling first.
    removeMonitors()
    sink = events
    let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
      self?.send(event)
    }
    localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
      self?.send(event)
      // A local monitor sits in the event path: hand the event on untouched.
      return event
    }
    return nil
  }

  public func onCancel(withArguments arguments: Any?) -> FlutterError? {
    removeMonitors()
    sink = nil
    return nil
  }

  private func removeMonitors() {
    if let monitor = globalMonitor {
      NSEvent.removeMonitor(monitor)
    }
    if let monitor = localMonitor {
      NSEvent.removeMonitor(monitor)
    }
    globalMonitor = nil
    localMonitor = nil
  }

  private func send(_ event: NSEvent) {
    guard let sink = sink, let primary = NSScreen.screens.first else {
      return
    }
    // Same flip as nativeapi uses for every coordinate: against the primary
    // screen, so the point compares with tray icon and window bounds.
    // The event's own position, not where the cursor is by the time this runs.
    // A press that has a window is in that window's coordinates; one without
    // (every press in another app) is already in screen coordinates.
    var location = event.locationInWindow
    if let window = event.window {
      location = window.convertPoint(toScreen: location)
    }
    let flags = event.modifierFlags
    var modifiers = 0
    if flags.contains(.shift) { modifiers |= 1 }
    if flags.contains(.control) { modifiers |= 2 }
    if flags.contains(.option) { modifiers |= 4 }
    if flags.contains(.command) { modifiers |= 8 }
    sink([
      "x": Double(location.x),
      "y": Double(primary.frame.size.height - location.y),
      "button": event.buttonNumber,
      "modifiers": modifiers,
    ])
  }
}
