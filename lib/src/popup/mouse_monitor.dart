import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';
import 'package:nativeapi/nativeapi.dart' as nativeapi;
import 'package:nativeapi_flutter/nativeapi_flutter.dart' show PointToOffset;

enum TrayMouseButton { left, right, middle, other }

enum TrayModifier { shift, control, alt, meta }

/// A mouse button going down somewhere on screen.
class TrayMouseEvent {
  const TrayMouseEvent({
    required this.position,
    required this.button,
    this.modifiers = const <TrayModifier>{},
  });

  /// In the coordinate system windows are positioned in: global, top-left
  /// origin, logical pixels.
  final Offset position;
  final TrayMouseButton button;
  final Set<TrayModifier> modifiers;

  /// Reads the map the native side sends: `button` (0 left, 1 right, 2 middle,
  /// higher other), `modifiers` (1 shift, 2 control, 4 alt, 8 meta), and `x`
  /// and `y` when the native side knows them. Without them the position is
  /// where [cursor] says the mouse is, which is in the same coordinates as the
  /// tray icon and windows by construction.
  factory TrayMouseEvent.fromMap(
    Map<Object?, Object?> map, {
    Offset Function()? cursor,
  }) {
    final button = switch (map['button']) {
      0 => TrayMouseButton.left,
      1 => TrayMouseButton.right,
      2 => TrayMouseButton.middle,
      _ => TrayMouseButton.other,
    };
    final flags = (map['modifiers'] as int?) ?? 0;
    return TrayMouseEvent(
      position: map['x'] is num && map['y'] is num
          ? Offset((map['x'] as num).toDouble(), (map['y'] as num).toDouble())
          : (cursor?.call() ?? Offset.zero),
      button: button,
      modifiers: <TrayModifier>{
        if (flags & 1 != 0) TrayModifier.shift,
        if (flags & 2 != 0) TrayModifier.control,
        if (flags & 4 != 0) TrayModifier.alt,
        if (flags & 8 != 0) TrayModifier.meta,
      },
    );
  }

  @override
  String toString() => 'TrayMouseEvent($position, $button, $modifiers)';
}

/// Every mouse-button press on the desktop, including in other apps, which is
/// what the system tray API does not report: the middle button, modifier keys
/// held during a click, and clicks away from a popup.
///
/// Backed by a small native part (macOS, Windows, and Linux on X11) that only
/// listens while someone listens to [events]. Where the platform does not allow
/// it (Wayland), [events] simply never emits.
class TrayMouseMonitor {
  TrayMouseMonitor._();

  static final TrayMouseMonitor instance = TrayMouseMonitor._();

  static const EventChannel _channel = EventChannel('tray_manager/mouse');

  Stream<TrayMouseEvent>? _events;

  Stream<TrayMouseEvent> get events =>
      _events ??= _channel.receiveBroadcastStream().transform(
        StreamTransformer<dynamic, TrayMouseEvent>.fromHandlers(
          handleData: (data, sink) {
            if (data is Map) {
              sink.add(TrayMouseEvent.fromMap(data, cursor: _cursor));
            }
          },
          handleError: (error, stackTrace, sink) {
            // No native part on this platform (MissingPluginException) or it
            // could not start listening (say a refused hook): the features that
            // need it do nothing, which is not for every listener to handle.
            if (error is! MissingPluginException) {
              debugPrint('tray_manager: mouse monitor unavailable: $error');
            }
          },
        ),
      );
}

// Where the cursor is now. A failure here must not become an error on the
// stream for every listener; the press is then reported at the origin, which is
// outside any popup and icon.
Offset _cursor() {
  try {
    return nativeapi.DisplayManager.instance.getCursorPosition().toOffset();
  } catch (error) {
    debugPrint('tray_manager: cannot read the cursor position: $error');
    return Offset.zero;
  }
}
