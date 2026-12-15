import 'dart:async';
import 'dart:ui' show Offset, Rect, Size;

import 'package:flutter/foundation.dart';
import 'package:nativeapi/nativeapi.dart' as nativeapi;
import 'package:tray_manager/src/popup/config.dart';
import 'package:tray_manager/src/popup/host.dart';
import 'package:tray_manager/src/popup/mouse_monitor.dart';
import 'package:tray_manager/src/popup/placement.dart';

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
    _host.onBlur = _onBlur;
    _host.onDisplaysChanged = reposition;
  }

  final TrayPopupConfig config;
  final PopupHost _host;

  // The popup that currently has each window, so that two popups on one window
  // never save each other's popup state as "the way it was".
  static final Map<int, TrayPopup> _openByWindow = <int, TrayPopup>{};

  Size _size;
  Object? _saved;
  Timer? _autoHideTimer;
  StreamSubscription<TrayMouseEvent>? _mouseSubscription;
  // Guards measure against a monotonic clock: the wall clock can jump.
  final Stopwatch _clock = Stopwatch()..start();
  Duration? _shownAt;
  Duration? _blurHiddenAt;
  bool _disposed = false;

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
  /// False when there is no window, when the window is fullscreen (it cannot
  /// sit under the icon), or when the window is in use as a normal window and
  /// [TrayPopupConfig.whenWindowVisible] says to focus it instead.
  Future<bool> show() async {
    if (_disposed || !_host.hasWindow) {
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
      _saved = _host.capture();
      _openByWindow[windowId] = this;
      if (_host.isMinimized) {
        _host.unminimize();
      }
      if (_host.isMaximized) {
        _host.unmaximize();
      }
      _host.applyStyle(config);
    }

    _place();

    _shownAt = _clock.elapsed;
    _blurHiddenAt = null;
    _host.show(inactive: config.nonActivating);
    if (!config.nonActivating) {
      _host.focus();
    }
    _isVisible.value = true;
    if (config.hideOnClickOutside) {
      _mouseSubscription ??= _host.mouseEvents?.listen(_onMouse);
    }

    _autoHideTimer?.cancel();
    final autoHideAfter = config.autoHideAfter;
    if (autoHideAfter != null) {
      _autoHideTimer = Timer(autoHideAfter, hide);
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
    _isVisible.value = false;
    _mouseSubscription?.cancel();
    _mouseSubscription = null;
    _release();
  }

  /// Hides the window without any popup state: for a popup-only app to put its
  /// startup window away. Not for hiding the popup; use [hide].
  void hideWindow() {
    if (!_isVisible.value) {
      _host.hide();
    }
  }

  /// Opens the popup, or hides it if it is open. A click that closed the popup
  /// by blurring it first does not open it again; see
  /// [TrayPopupConfig.reopenGuard].
  Future<void> toggle() async {
    if (_isVisible.value) {
      return hide();
    }
    final blurHiddenAt = _blurHiddenAt;
    if (blurHiddenAt != null &&
        _clock.elapsed - blurHiddenAt < config.reopenGuard) {
      return;
    }
    await show();
  }

  /// Changes the popup's size, for content that grows or shrinks. Takes effect
  /// at once if the popup is open, and is what later [show]s use.
  void resize(Size size) {
    _size = size;
    if (_isVisible.value) {
      _place();
    }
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
    await hide();
    _disposed = true;
    _host.dispose();
    _isVisible.dispose();
  }

  void _release() {
    final saved = _saved;
    _saved = null;
    final windowId = _host.windowId;
    if (identical(_openByWindow[windowId], this)) {
      _openByWindow.remove(windowId);
    }
    if (saved != null) {
      _host.restore(saved);
    }
  }

  void _place() {
    _host.setContentSize(_size);
    // The frame the platform actually gave: it may differ from what was asked
    // for (minimum sizes, a title bar).
    final frame = _host.frameSize;
    final anchor = _anchorRect();
    _host.setPosition(
      computePopupPosition(
        anchor: anchor,
        size: frame,
        workArea: _host.workAreaAround(anchor),
        alignment: config.alignment,
        direction: config.direction,
        offset: config.offset,
        margin: config.screenMargin,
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

  void _onMouse(TrayMouseEvent event) {
    if (!_isVisible.value || _host.bounds.contains(event.position)) {
      return;
    }
    final shownAt = _shownAt;
    if (shownAt != null && _clock.elapsed - shownAt < config.blurGrace) {
      return;
    }
    // Same as a blur: if this press is on the tray icon, the click that
    // follows must not open the popup again.
    _blurHiddenAt = _clock.elapsed;
    hide();
  }

  void _onBlur() {
    if (!config.hideOnBlur || !_isVisible.value) {
      return;
    }
    final shownAt = _shownAt;
    if (shownAt != null && _clock.elapsed - shownAt < config.blurGrace) {
      return;
    }
    _blurHiddenAt = _clock.elapsed;
    hide();
  }
}
