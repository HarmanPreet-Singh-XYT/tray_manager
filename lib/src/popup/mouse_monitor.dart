import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, debugPrint, defaultTargetPlatform, visibleForTesting;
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
/// Backed by a small native part (macOS and Windows) that only listens while
/// someone listens to [events]. On Linux there is none, so [events] never emits
/// there: the tray reports no icon position to match a middle click against, and
/// Wayland hides other apps' clicks.
class TrayMouseMonitor {
  TrayMouseMonitor._();

  static final TrayMouseMonitor instance = TrayMouseMonitor._();

  static const EventChannel _channel = EventChannel('tray_manager/mouse');

  Stream<TrayMouseEvent>? _events;

  /// Reads one message from the native side; null if it is not a press or
  /// cannot be placed. A press whose position cannot be read is dropped:
  /// guessing one would make a click on the popup look like one outside it.
  @visibleForTesting
  static TrayMouseEvent? decode(
    Object? data, {
    Offset Function() cursor = _cursor,
  }) {
    if (data is! Map) {
      return null;
    }
    try {
      return TrayMouseEvent.fromMap(data, cursor: cursor);
    } catch (error) {
      debugPrint('tray_manager: dropped a mouse press: $error');
      return null;
    }
  }

  Stream<TrayMouseEvent> get events => _events ??= _supported
      ? _listen()
      : const Stream<TrayMouseEvent>.empty().asBroadcastStream();

  static bool get _supported => defaultTargetPlatform != TargetPlatform.linux;

  Stream<TrayMouseEvent> _listen() =>
      _channel.receiveBroadcastStream().transform(
        StreamTransformer<dynamic, TrayMouseEvent>.fromHandlers(
          handleData: (data, sink) {
            final event = decode(data);
            if (event != null) {
              sink.add(event);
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

Offset _cursor() =>
    nativeapi.DisplayManager.instance.getCursorPosition().toOffset();
