import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show Offset, Rect, Size;

import 'package:flutter/foundation.dart';
import 'package:nativeapi/nativeapi.dart' as nativeapi;
import 'package:tray_manager/src/popup/config.dart';
import 'package:tray_manager/src/popup/host.dart';
import 'package:tray_manager/src/popup/mouse_monitor.dart';
import 'package:tray_manager/src/popup/placement.dart';

/// Where the window goes when a popup becomes the normal window; see
/// [TrayPopup.promoteToWindow].
enum TrayWindowPlacement {
  /// Where and how big the window was before the popup took it.
  previous,

  /// The size it had before, centered on the display the popup is on.
  center,

  /// Right where the popup is, at the popup's size.
  popup,
}

/// A window that opens next to a tray icon and shows Flutter UI instead of a
/// native menu.
///
/// By default the popup is the app's own window (the one running this Flutter
/// view). [show] saves how that window is, turns it into a popup, moves it next
/// to the tray icon and brings it up; [hide] puts the window back the way it
/// was: if the user had it open as a normal window it goes back to its place
/// and style, if it was hidden it is hidden again. That works on the stable
/// channel, without Flutter's experimental multi-window API. Pass [window] to
/// use another native window.
///
/// Until the first [show] nothing about the window is touched. Several popups
/// may share one window (a different one per click, say); only one is open at a
/// time, and opening one closes the other.
class TrayPopup {
  TrayPopup({
    required nativeapi.TrayIcon trayIcon,
    TrayPopupConfig config = const TrayPopupConfig(),
    nativeapi.Window? window,
  }) : this.withHost(NativePopupHost(trayIcon, window), config: config);

  @visibleForTesting
  TrayPopup.withHost(this._host, {this.config = const TrayPopupConfig()})
    : _size = config.size {
    _host.onBlur = () => _guard(_onBlur);
    _host.onDisplaysChanged = () => _guard(reposition);
  }

  /// Whether popups are turned on for Linux. Off by default: on Linux the tray
  /// host decides what the app hears (GNOME's AppIndicator reports only a double
  /// click, never a click or a right click), the popup's window cannot be placed
  /// on Wayland, and a Wayland window that was hidden comes back without its
  /// content. A native menu is the dependable choice there, so while this is off
  /// a [TrayPopup] on Linux does nothing: [show] returns false and [hideWindow]
  /// leaves the window alone, so the app stays a normal app with its tray menu.
  ///
  /// Set it to true early in `main`, before the first popup is shown, to use
  /// popups on Linux anyway (X11 is the safest session for them). It changes
  /// nothing on other platforms.
  static bool enableOnLinux = false;

  /// Whether popups work on this platform right now: always except on Linux,
  /// where [enableOnLinux] decides.
  static bool get isEnabled =>
      defaultTargetPlatform != TargetPlatform.linux || enableOnLinux;

  final TrayPopupConfig config;
  final PopupHost _host;

  // The popup that currently has each window, so that two popups on one window
  // never save each other's popup state as "the way it was".
  static final Map<int, TrayPopup> _openByWindow = <int, TrayPopup>{};

  // Counts the times this library put a window on screen, so that hideWindow can
  // tell its own shows from the embedder's.
  static int _windowShows = 0;

  Size _size;
  Object? _saved;
  Timer? _autoHideTimer;
  Timer? _startupWatch;
  StreamSubscription<TrayMouseEvent>? _mouseSubscription;
  // Guards measure against a monotonic clock: the wall clock can jump.
  final Stopwatch _clock = Stopwatch()..start();
  Duration? _shownAt;
  Duration? _blurHiddenAt;
  bool _disposed = false;
  // Whether the window was on screen before the popup took it, and a count that
  // lets a show that is waiting for a frame notice it was closed meanwhile.
  bool _windowWasVisible = false;
  int _epoch = 0;
  // While a show waits for the first frame, a resize needs one more.
  bool _opening = false;
  bool _resizedWhileOpening = false;
  bool _placePending = false;

  final ValueNotifier<bool> _isVisible = ValueNotifier<bool>(false);

  /// Whether the popup is on screen.
  ValueListenable<bool> get isVisible => _isVisible;

  /// The popup's frame in global logical coordinates while it is on screen.
  Rect? get bounds => _isVisible.value ? _host.bounds : null;

  /// Whether the platform can draw [effect] behind the popup.
  static bool isSupported(nativeapi.VisualEffect effect) =>
      nativeapi.Window.isVisualEffectSupported(effect);

  /// Opens the popup, or moves it where it belongs if it is open. Returns
  /// whether the popup is on screen afterwards.
  ///
  /// False when popups are off on this platform ([enableOnLinux]), when there is
  /// no window, when the window is fullscreen (it cannot
  /// sit under the icon), or when the window is in use as a normal window and
  /// [TrayPopupConfig.whenWindowVisible] says to focus it instead.
  Future<bool> show() async {
    if (_disposed || !isEnabled || !_host.hasWindow) {
      return false;
    }

    final windowId = _host.windowId;
    final other = _openByWindow[windowId];
    if (other != null && !identical(other, this)) {
      await other.hide();
    }

    if (!_isVisible.value) {
      if (_host.isFullScreen) {
        _host.focus();
        return false;
      }
      if (_host.isVisible &&
          config.whenWindowVisible == TrayPopupWindowConflict.focusWindow) {
        _host.focus();
        return false;
      }
      _windowShows++;
      _saved = _host.capture();
      _windowWasVisible = _host.isVisible;
      _openByWindow[windowId] = this;
      // A focus change while the window restyles is not the user leaving.
      _shownAt = _clock.elapsed;
      final epoch = ++_epoch;
      try {
        if (_host.isMinimized) {
          _host.unminimize();
        }
        if (_host.isMaximized) {
          _host.unmaximize();
        }
        _host.applyStyle(config);
        // Invisible, not hidden: only a window that is on screen draws frames.
        // Otherwise the old content shows for a frame at the popup's size.
        _host.conceal();
        _place();
        _host.show(inactive: true);
        // The content that depends on the popup being open switches while the
        // window is invisible, and is drawn before anyone sees it.
        _opening = true;
        _resizedWhileOpening = false;
        _isVisible.value = true;
        await _host.nextFrame();
        _flushPlace();
        if (_resizedWhileOpening && _epoch == epoch) {
          // The content was measured and the window resized: draw it at the new
          // size before anyone sees it.
          await _host.nextFrame();
        }
      } catch (_) {
        // Never leave an invisible window behind.
        if (_epoch == epoch) {
          _abortOpen();
        }
        rethrow;
      }
      if (_epoch == epoch) {
        _opening = false;
      }
      if (_epoch != epoch || !_isVisible.value || _disposed) {
        return false;
      }
      _host.reveal();
    } else {
      _place();
      if (_opening) {
        // The show that is already under way finishes the job.
        return true;
      }
    }

    _shownAt = _clock.elapsed;
    _blurHiddenAt = null;
    _host.show(inactive: config.nonActivating);
    if (!config.nonActivating) {
      _host.focus();
    }
    _isVisible.value = true;
    if (config.hideOnClickOutside) {
      _mouseSubscription ??= _host.mouseEvents?.listen(
        (event) => _guard(() => _onMouse(event)),
      );
    }

    _autoHideTimer?.cancel();
    final autoHideAfter = config.autoHideAfter;
    if (autoHideAfter != null) {
      _autoHideTimer = Timer(autoHideAfter, () => _guard(hide));
    }
    return true;
  }

  /// Puts the popup away and the window back as it was. Does nothing if the
  /// popup is not open, so it never touches a window that is in use normally.
  Future<void> hide() async {
    _autoHideTimer?.cancel();
    _autoHideTimer = null;
    if (!_isVisible.value) {
      return;
    }
    final reshow = _windowWasVisible;
    _isVisible.value = false;
    _opening = false;
    _epoch++;
    _mouseSubscription?.cancel();
    _mouseSubscription = null;
    // The window goes away while it is put back and the content switches, so
    // the popup's content is never seen at the normal window's size.
    if (reshow) {
      _host.conceal();
    } else {
      _host.hide();
    }
    _release();
    if (reshow) {
      await _revealRestored(focus: false);
    } else {
      // Hidden again: give it its own opacity back, not the concealed one.
      _host.reveal();
    }
  }

  void _abortOpen() {
    _epoch++;
    _opening = false;
    _isVisible.value = false;
    _mouseSubscription?.cancel();
    _mouseSubscription = null;
    try {
      _release();
    } catch (_) {
      // The window may be gone; the rest still has to happen.
    }
    _host.reveal();
  }

  // Makes a window that is back to normal visible once its content is drawn,
  // unless a popup took it again meanwhile (that one reveals it).
  Future<void> _revealRestored({required bool focus}) async {
    final epoch = _epoch;
    await _host.nextFrame();
    if (_epoch != epoch || _isVisible.value) {
      return;
    }
    _host.reveal();
    if (focus) {
      _host.show(inactive: false);
      _host.focus();
    }
  }

  /// Turns the open popup into the normal window instead of putting the window
  /// away: it keeps showing, gets its old style (frame, taskbar entry, shadow,
  /// minimum size, ...) back, and goes to [placement]. For a button in the popup
  /// that says "open the full app".
  ///
  /// If the popup is not open this is [showWindow]. A window that was maximized
  /// before the popup is maximized again.
  Future<void> promoteToWindow({
    TrayWindowPlacement placement = TrayWindowPlacement.previous,
    bool focus = true,
  }) async {
    _autoHideTimer?.cancel();
    _autoHideTimer = null;
    if (!_isVisible.value) {
      return showWindow(focus: focus);
    }
    final popupBounds = _host.bounds;
    final workArea = _host.workAreaAround(popupBounds);
    _isVisible.value = false;
    _opening = false;
    _epoch++;
    _mouseSubscription?.cancel();
    _mouseSubscription = null;
    _host.conceal();
    _release(
      keepVisible: true,
      placeBounds: switch (placement) {
        TrayWindowPlacement.previous => null,
        TrayWindowPlacement.popup => (_) => popupBounds,
        TrayWindowPlacement.center => (saved) => _centered(
          saved.size,
          workArea,
        ),
      },
    );
    await _revealRestored(focus: focus);
  }

  /// Brings the normal window up: closes the popup into it if the popup is
  /// open, otherwise shows the window (un-minimized, in front) as it is. It does
  /// not restyle a window that is not a popup.
  Future<void> showWindow({bool focus = true}) async {
    if (_disposed || !_host.hasWindow) {
      return;
    }
    if (_isVisible.value) {
      return promoteToWindow(focus: focus);
    }
    final other = _openByWindow[_host.windowId];
    if (other != null) {
      // Another popup has the window: that one becomes the window.
      return other.promoteToWindow(focus: focus);
    }
    _windowShows++;
    if (_host.isMinimized) {
      _host.unminimize();
    }
    _host.show(inactive: false);
    if (focus) {
      _host.focus();
    }
  }

  /// Hides the window without any popup state: for a popup-only app to put its
  /// startup window away. Not for hiding the popup; use [hide].
  ///
  /// Call it from the first frame's callback. Some embedders show the window
  /// themselves once the first frame is drawn (the Windows runner does), which
  /// would undo the hide, so for [settle] the window is hidden again whenever it
  /// reappears without this library having shown it (a popup, [showWindow]).
  /// Pass [Duration.zero] to hide once and not watch.
  void hideWindow({Duration settle = const Duration(milliseconds: 1500)}) {
    _startupWatch?.cancel();
    _startupWatch = null;
    if (!isEnabled) {
      // Without popups the window is the app's only UI: hiding it would leave
      // nothing to show (see [enableOnLinux]).
      return;
    }
    if (_isVisible.value) {
      return;
    }
    _host.hide();
    if (settle <= Duration.zero) {
      return;
    }
    final shows = _windowShows;
    final until = _clock.elapsed + settle;
    _startupWatch = Timer.periodic(const Duration(milliseconds: 50), (timer) {
      if (_disposed || _windowShows != shows || _clock.elapsed >= until) {
        timer.cancel();
        _startupWatch = null;
        return;
      }
      if (!_isVisible.value && _host.isVisible) {
        _guard(_host.hide);
      }
    });
  }

  /// Opens the popup, or hides it if it is open. A click that closed the popup
  /// by blurring it first does not open it again; see
  /// [TrayPopupConfig.reopenGuard].
  ///
  /// [clickedAgo] is how long ago the click that asks for this happened, for a
  /// click that was held back before it got here (see
  /// [TrayBinding.doubleClickDelay]); [TrayPopupConfig.reopenGuard] counts from
  /// the click, not from now.
  Future<void> toggle({Duration clickedAgo = Duration.zero}) async {
    if (_isVisible.value) {
      return hide();
    }
    final blurHiddenAt = _blurHiddenAt;
    if (blurHiddenAt != null &&
        _clock.elapsed - clickedAgo - blurHiddenAt < config.reopenGuard) {
      return;
    }
    await show();
  }

  /// Changes the popup's size, for content that grows or shrinks. Takes effect
  /// at once if the popup is open, and is what later [show]s use.
  ///
  /// With [TrayPopupSizing.content] the size is kept between
  /// [TrayPopupConfig.minSize] and [TrayPopupConfig.maxSize].
  void resize(Size size) {
    if (!size.width.isFinite ||
        !size.height.isFinite ||
        size.width <= 0 ||
        size.height <= 0) {
      // A window of no size is not a popup; measuring an empty widget is the
      // usual way to get here.
      return;
    }
    final clamped = _clampSize(size);
    if (clamped == _size) {
      return;
    }
    _size = clamped;
    if (!_isVisible.value) {
      return;
    }
    if (_opening) {
      _resizedWhileOpening = true;
    }
    if (_host.inFrame) {
      // The content reports its size from inside a frame, and resizing the
      // window there would start a frame inside the frame. The size is known
      // now; the window follows as soon as the frame is over (and a show that
      // is waiting for that frame applies it itself before revealing).
      _placePending = true;
      scheduleMicrotask(_flushPlace);
    } else {
      _place();
    }
  }

  void _flushPlace() {
    if (!_placePending) {
      return;
    }
    _placePending = false;
    if (_isVisible.value) {
      _place();
    }
  }

  Size _clampSize(Size size) {
    if (config.sizing != TrayPopupSizing.content) {
      return size;
    }
    // minSize wins if the two disagree; clamp itself would throw.
    final minWidth = math.max(config.minSize.width, 1.0);
    final minHeight = math.max(config.minSize.height, 1.0);
    return Size(
      size.width.clamp(minWidth, math.max(config.maxSize.width, minWidth)),
      size.height.clamp(minHeight, math.max(config.maxSize.height, minHeight)),
    );
  }

  /// Moves an open popup to where [show] would put it now, for when the icon or
  /// the display changed under it.
  void reposition() {
    if (_isVisible.value) {
      _place();
    }
  }

  /// Hides the popup, gives the window back, and lets go of it.
  Future<void> dispose() async {
    if (_disposed) {
      return;
    }
    _startupWatch?.cancel();
    _startupWatch = null;
    try {
      await hide();
    } finally {
      // Even if putting the window back failed, the popup lets go of it.
      _disposed = true;
      _host.dispose();
      _isVisible.dispose();
    }
  }

  void _release({
    bool keepVisible = false,
    Rect Function(Rect saved)? placeBounds,
  }) {
    final saved = _saved;
    _saved = null;
    final windowId = _host.windowId;
    if (identical(_openByWindow[windowId], this)) {
      _openByWindow.remove(windowId);
    }
    if (saved != null) {
      _host.restore(saved, keepVisible: keepVisible, placeBounds: placeBounds);
    }
  }

  // Callbacks from the system and timers have no caller to take an error: a
  // window that went away under the popup must not surface as an unhandled one.
  void _guard(FutureOr<void> Function() run) {
    try {
      final result = run();
      if (result is Future<void>) {
        result.catchError(_report);
      }
    } catch (error, stackTrace) {
      _report(error, stackTrace);
    }
  }

  void _report(Object error, StackTrace stackTrace) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        library: 'tray_manager',
        context: ErrorDescription('while updating a tray popup'),
      ),
    );
  }

  static Rect _centered(Size size, Rect workArea) => Rect.fromCenter(
    center: workArea.center,
    width: size.width,
    height: size.height,
  );

  void _place() {
    final anchor = _anchorRect();
    final workArea = _host.workAreaAround(anchor);
    var size = _size;
    if (config.sizing == TrayPopupSizing.content) {
      // Content may be bigger than a small display.
      size = Size(
        math.min(
          size.width,
          math.max(workArea.width - 2 * config.screenMargin, 1),
        ),
        math.min(
          size.height,
          math.max(workArea.height - 2 * config.screenMargin, 1),
        ),
      );
    }
    _host.setContentSize(size);
    // The frame the platform actually gave: it may differ from what was asked
    // for (minimum sizes, a title bar).
    final frame = _host.frameSize;
    _host.setPosition(
      computePopupPosition(
        anchor: anchor,
        size: frame,
        workArea: workArea,
        alignment: config.alignment,
        direction: config.direction,
        offset: config.offset,
        margin: config.screenMargin,
        frame: _host.displayFrameAround(anchor),
      ),
    );
  }

  Rect _anchorRect() {
    final custom = config.anchorResolver?.call();
    if (custom != null) {
      return custom;
    }
    if (config.anchor == TrayPopupAnchor.trayIcon) {
      final bounds = _host.trayBounds();
      if (!bounds.isEmpty) {
        return bounds;
      }
    }
    // A zero-size anchor at the cursor behaves like a tiny icon.
    final Offset cursor = _host.cursor();
    return Rect.fromLTWH(cursor.dx, cursor.dy, 0, 0);
  }

  FutureOr<void> _onMouse(TrayMouseEvent event) {
    if (!_isVisible.value ||
        _opening ||
        _host.bounds.contains(event.position)) {
      return null;
    }
    final shownAt = _shownAt;
    if (shownAt != null && _clock.elapsed - shownAt < config.blurGrace) {
      return null;
    }
    // Same as a blur: if this press is on the tray icon, the click that
    // follows must not open the popup again.
    _blurHiddenAt = _clock.elapsed;
    return hide();
  }

  FutureOr<void> _onBlur() {
    if (!config.hideOnBlur || !_isVisible.value || _opening) {
      return null;
    }
    final shownAt = _shownAt;
    if (shownAt != null && _clock.elapsed - shownAt < config.blurGrace) {
      return null;
    }
    _blurHiddenAt = _clock.elapsed;
    return hide();
  }
}
