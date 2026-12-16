import 'dart:async';
import 'dart:ui' show Offset, Rect;

import 'package:flutter/foundation.dart'
    show FlutterError, FlutterErrorDetails, debugPrint, setEquals;
import 'package:flutter/widgets.dart' show ErrorDescription;
import 'package:nativeapi/nativeapi.dart' as nativeapi;
import 'package:nativeapi_flutter/nativeapi_flutter.dart' show RectangleToRect;
import 'package:tray_manager/src/popup/mouse_monitor.dart';
import 'package:tray_manager/src/popup/tray_popup.dart';

/// What happens when the user does something to the tray icon.
///
/// Use one of the ready-made actions, [TrayAction.popup] for a specific popup,
/// or [TrayAction.run] for anything else.
class TrayAction {
  const TrayAction._(this._run);

  final FutureOr<void> Function(TrayBinding binding) _run;

  /// Nothing.
  static const none = TrayAction._(_doNothing);

  /// Toggle the binding's popup.
  static const togglePopup = TrayAction._(_togglePopup);

  /// Open the binding's popup.
  static const showPopup = TrayAction._(_showPopup);

  /// Close the binding's popup.
  static const hidePopup = TrayAction._(_hidePopup);

  /// Show the normal window: the open popup turns into it, otherwise the window
  /// is shown as it is. Needs the binding's popup; see [TrayPopup.showWindow].
  static const showWindow = TrayAction._(_showWindow);

  /// Turn the open popup into the normal window; see
  /// [TrayPopup.promoteToWindow].
  factory TrayAction.promotePopup({
    TrayWindowPlacement placement = TrayWindowPlacement.previous,
  }) => TrayAction._(
    (binding) => binding.popup?.promoteToWindow(placement: placement),
  );

  /// Open the native context menu set on the tray icon.
  static const showMenu = TrayAction._(_showMenu);

  /// Toggle [popup] instead of the binding's own, e.g. a different popup per
  /// click.
  factory TrayAction.popup(TrayPopup popup) =>
      TrayAction._((binding) => popup.toggle(clickedAgo: binding._heldBack));

  /// Run [callback].
  factory TrayAction.run(FutureOr<void> Function() callback) =>
      TrayAction._((_) => callback());

  /// Run several actions in order.
  factory TrayAction.all(Iterable<TrayAction> actions) {
    final list = List<TrayAction>.of(actions);
    return TrayAction._((binding) async {
      for (final action in list) {
        await action._run(binding);
      }
    });
  }

  static void _doNothing(TrayBinding binding) {}
  static Future<void> _togglePopup(TrayBinding binding) async =>
      binding.popup?.toggle(clickedAgo: binding._heldBack);
  static Future<void> _showPopup(TrayBinding binding) async =>
      binding.popup?.show();
  static Future<void> _hidePopup(TrayBinding binding) async =>
      binding.popup?.hide();
  static Future<void> _showWindow(TrayBinding binding) async =>
      binding.popup?.showWindow();
  static void _showMenu(TrayBinding binding) {
    // Two things open at once look broken; the menu wins.
    binding.popup?.hide();
    binding.trayIcon.openContextMenu();
  }
}

/// Connects tray icon events to [TrayAction]s.
///
/// ```dart
/// final binding = TrayBinding(
///   trayIcon: trayIcon,
///   popup: TrayPopup(trayIcon: trayIcon),
///   onClick: TrayAction.togglePopup,
///   onRightClick: TrayAction.showMenu,
/// );
/// ```
///
/// [resolver] sees every event first and can pick the action itself, say
/// depending on app state; returning null leaves the choice to the fields.
///
/// A plain click is told apart from the first half of a double click by
/// waiting [doubleClickDelay] before running [onClick]; without [onDoubleClick]
/// nothing waits. `Duration.zero` never waits, and then a double click runs
/// [onClick] first. After a double click, clicks are ignored for
/// [doubleClickSettle], because some platforms report a click for the second
/// release.
///
/// The system reports no hover over a tray icon, so [onHoverEnter] and
/// [onHoverExit] are found by watching the cursor against the icon's bounds
/// every [hoverPollInterval]; the watching only runs while one of them is set.
/// [onHoverEnter] fires once the cursor has stayed on the icon for
/// [hoverDelay]. The open popup counts as part of the icon, so moving from the
/// icon onto it is not leaving; [onHoverExit] fires once the cursor has been
/// off both for [hoverExitDelay]. Where the icon's bounds are unknown (Linux)
/// neither fires.
class TrayBinding {
  TrayBinding({
    required this.trayIcon,
    this.popup,
    this.onClick = TrayAction.togglePopup,
    this.onRightClick = TrayAction.none,
    this.onDoubleClick = TrayAction.none,
    this.onMiddleClick = TrayAction.none,
    this.modifierClicks = const <Set<TrayModifier>, TrayAction>{},
    this.onHoverEnter = TrayAction.none,
    this.onHoverExit = TrayAction.none,
    this.hoverDelay = const Duration(milliseconds: 250),
    this.hoverExitDelay = const Duration(milliseconds: 300),
    this.hoverPollInterval = const Duration(milliseconds: 100),
    this.doubleClickDelay = const Duration(milliseconds: 300),
    this.doubleClickSettle = const Duration(milliseconds: 500),
    this.resolver,
  }) {
    _listenerId = trayIcon.addListener(_onEvent);
    assert(() {
      if (trayIcon.getContextMenuTrigger() ==
              nativeapi.ContextMenuTrigger.clicked &&
          !identical(onClick, TrayAction.none)) {
        debugPrint(
          'TrayBinding: the tray icon opens its native menu on a left click '
          'and onClick is set too, so both will open. Use '
          'setContextMenuTrigger(ContextMenuTrigger.rightClicked) or '
          'onClick: TrayAction.none.',
        );
      }
      return true;
    }());
    if (_router.needsMonitor) {
      _mouseSubscription = TrayMouseMonitor.instance.events.listen(_onMouse);
    }
    if (!identical(onHoverEnter, TrayAction.none) ||
        !identical(onHoverExit, TrayAction.none)) {
      _hoverTimer = Timer.periodic(hoverPollInterval, (_) => _pollHover());
    }
  }

  final nativeapi.TrayIcon trayIcon;
  final TrayPopup? popup;
  final TrayAction onClick;
  final TrayAction onRightClick;
  final TrayAction onDoubleClick;

  /// Needs the mouse monitor, so not on Wayland.
  final TrayAction onMiddleClick;

  /// A left click with exactly these modifier keys held, instead of [onClick].
  /// Needs the mouse monitor, so not on Wayland.
  final Map<Set<TrayModifier>, TrayAction> modifierClicks;
  final TrayAction onHoverEnter;
  final TrayAction onHoverExit;
  final Duration hoverDelay;
  final Duration hoverExitDelay;
  final Duration hoverPollInterval;
  final Duration doubleClickDelay;
  final Duration doubleClickSettle;
  final TrayAction? Function(nativeapi.TrayIconEvent event)? resolver;

  nativeapi.ListenerId? _listenerId;
  Timer? _hoverTimer;
  // Hover timing uses a monotonic clock: the wall clock can jump.
  final Stopwatch _clock = Stopwatch()..start();
  late final DoubleClickGate _gate = DoubleClickGate(
    delay: doubleClickDelay,
    settle: doubleClickSettle,
    enabled: !identical(onDoubleClick, TrayAction.none),
    now: () => _clock.elapsed,
  );
  Duration? _clickedAt;
  Duration get _heldBack {
    final at = _clickedAt;
    return at == null ? Duration.zero : _clock.elapsed - at;
  }

  Duration? _hoverSince;
  Duration? _outsideSince;
  bool _hovering = false;
  late final ClickRouter _router = ClickRouter(
    onMiddleClick: onMiddleClick,
    modifierClicks: modifierClicks,
  );
  StreamSubscription<TrayMouseEvent>? _mouseSubscription;

  /// Stops reacting to the tray icon. Does not dispose [popup].
  void dispose() {
    _mouseSubscription?.cancel();
    _mouseSubscription = null;
    _hoverTimer?.cancel();
    _hoverTimer = null;
    _gate.dispose();
    final listenerId = _listenerId;
    if (listenerId != null) {
      trayIcon.removeListener(listenerId);
      _listenerId = null;
    }
  }

  Future<void> _onEvent(nativeapi.TrayIconEvent event) async {
    final custom = resolver?.call(event);
    switch (event) {
      case nativeapi.TrayIconClickedEvent():
        if (_gate.isSettling) {
          return;
        }
        final action = custom ?? _router.leftClick(DateTime.now());
        if (action != null) {
          return _dispatch(action);
        }
        final clickedAt = _clock.elapsed;
        final doubled = _gate.click(() {
          // A click held back for a possible double click reaches the popup
          // late; it has to say how late, or `reopenGuard` would have run out.
          _clickedAt = clickedAt;
          // The action starts synchronously, so it reads `_clickedAt` before
          // this resets it.
          unawaited(_dispatch(onClick));
          _clickedAt = null;
        });
        // Two clicks in a row: a double click the platform did not report.
        return doubled ? _dispatch(onDoubleClick) : null;
      case nativeapi.TrayIconDoubleClickedEvent():
        // A platform that does report it may have been synthesized just now.
        if (_gate.isSettling) {
          return;
        }
        _gate.doubleClick();
        return _dispatch(custom ?? onDoubleClick);
      case nativeapi.TrayIconRightClickedEvent():
        return _dispatch(custom ?? onRightClick);
    }
  }

  // An action is user code; its failure is reported, not left to surface as an
  // unhandled error from a timer or a native callback.
  Future<void> _dispatch(TrayAction action) async {
    try {
      await action._run(this);
    } catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'tray_manager',
          context: ErrorDescription('while running a tray action'),
        ),
      );
    }
  }

  void _onMouse(TrayMouseEvent event) {
    final action = _router.press(
      event,
      trayIcon.getBounds().toRect(),
      DateTime.now(),
    );
    if (action != null) {
      _dispatch(action);
    }
  }

  void _pollHover() {
    final cursor = nativeapi.DisplayManager.instance.getCursorPosition();
    final overIcon = isCursorOver(
      trayIcon.getBounds().toRect(),
      cursor.x,
      cursor.y,
    );
    final popupBounds = popup?.bounds;
    final overPopup =
        popupBounds != null && popupBounds.contains(Offset(cursor.x, cursor.y));
    final now = _clock.elapsed;

    if (overIcon || overPopup) {
      _outsideSince = null;
      if (overIcon && !_hovering) {
        final since = _hoverSince ??= now;
        if (now - since >= hoverDelay) {
          _hovering = true;
          _dispatch(onHoverEnter);
        }
      }
    } else {
      _hoverSince = null;
      if (_hovering) {
        final since = _outsideSince ??= now;
        if (now - since >= hoverExitDelay) {
          _hovering = false;
          _outsideSince = null;
          _dispatch(onHoverExit);
        }
      }
    }
  }
}

/// Tells a plain click from the first half of a double click: a click is held
/// back for [delay] when a double click is [enabled], and dropped if the double
/// click arrives. Clicks right after a double click, within [settle], are
/// reported as [isSettling] so they can be ignored.
class DoubleClickGate {
  DoubleClickGate({
    required this.delay,
    required this.settle,
    required this.enabled,
    required this.now,
  });

  final Duration delay;
  final Duration settle;
  final bool enabled;
  final Duration Function() now;

  Timer? _timer;
  Duration? _doubleAt;

  bool get isSettling {
    final at = _doubleAt;
    return at != null && now() - at < settle;
  }

  /// Runs [run] now, or after [delay] unless a double click comes first.
  ///
  /// Returns true when this click is the second of a pair, which is a double
  /// click even though the platform did not say so (macOS reports two plain
  /// clicks); [run] is dropped then and the caller handles the double click.
  bool click(void Function() run) {
    if (!enabled || delay <= Duration.zero) {
      run();
      return false;
    }
    if (_timer != null) {
      doubleClick();
      return true;
    }
    _timer = Timer(delay, () {
      _timer = null;
      run();
    });
    return false;
  }

  void doubleClick() {
    _timer?.cancel();
    _timer = null;
    _doubleAt = now();
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
  }
}

/// Decides what the extra clicks the system does not report mean.
///
/// A modifier-click arrives in two parts: the native press, which carries the
/// modifier keys, then the tray icon's own click event, which does not. The
/// press is remembered for [window] and applied to the click that follows.
class ClickRouter {
  ClickRouter({
    this.onMiddleClick = TrayAction.none,
    this.modifierClicks = const <Set<TrayModifier>, TrayAction>{},
    this.window = const Duration(seconds: 2),
  });

  final TrayAction onMiddleClick;
  final Map<Set<TrayModifier>, TrayAction> modifierClicks;
  final Duration window;

  Set<TrayModifier>? _pressModifiers;
  DateTime? _pressAt;

  /// A mouse press anywhere. Returns the action if it was a middle-click on the
  /// icon at [iconBounds].
  TrayAction? press(TrayMouseEvent event, Rect iconBounds, DateTime now) {
    if (!isCursorOver(iconBounds, event.position.dx, event.position.dy)) {
      return null;
    }
    switch (event.button) {
      case TrayMouseButton.middle:
        return identical(onMiddleClick, TrayAction.none) ? null : onMiddleClick;
      case TrayMouseButton.left:
        _pressModifiers = event.modifiers;
        _pressAt = now;
      case TrayMouseButton.right:
      case TrayMouseButton.other:
        break;
    }
    return null;
  }

  /// The action for a completed left click, if the modifiers held during it
  /// have one; null means the plain click action applies.
  TrayAction? leftClick(DateTime now) {
    final modifiers = _pressModifiers;
    final at = _pressAt;
    _pressModifiers = null;
    _pressAt = null;
    if (modifiers == null || modifiers.isEmpty || at == null) {
      return null;
    }
    final age = now.difference(at);
    // A clock that went backwards makes the press stale, not fresh.
    if (age.isNegative || age > window) {
      return null;
    }
    for (final entry in modifierClicks.entries) {
      if (setEquals(entry.key, modifiers)) {
        return entry.value;
      }
    }
    return null;
  }

  /// Whether anything here needs the mouse monitor.
  bool get needsMonitor =>
      !identical(onMiddleClick, TrayAction.none) || modifierClicks.isNotEmpty;
}

/// Whether the point is on an icon with these [bounds]; an icon with no known
/// bounds is never hovered.
bool isCursorOver(Rect bounds, double x, double y) =>
    !bounds.isEmpty && bounds.contains(Offset(x, y));
