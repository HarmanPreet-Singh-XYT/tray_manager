import 'dart:ui' show Color, Offset, Rect, Size;

import 'package:nativeapi/nativeapi.dart' as nativeapi;
import 'package:nativeapi_flutter/nativeapi_flutter.dart'
    show
        ColorToNative,
        NativeSizeToSize,
        PointToOffset,
        RectToNative,
        RectangleToRect,
        SizeToNative;
import 'package:tray_manager/src/popup/config.dart';
import 'package:tray_manager/src/popup/mouse_monitor.dart';

/// Everything [TrayPopup] needs from the system, so that its decisions can be
/// tested without a native library.
abstract class PopupHost {
  /// False when there is no window to turn into a popup.
  bool get hasWindow;

  /// Identifies the window; popups sharing one window share its state.
  int get windowId;

  bool get isVisible;
  bool get isMinimized;
  bool get isMaximized;
  bool get isFullScreen;

  /// The window's outer frame in global logical coordinates.
  Rect get bounds;

  /// The tray icon's bounds, empty where the system does not tell.
  Rect trayBounds();

  Offset cursor();

  /// The usable area of the display the [anchor] is on.
  Rect workAreaAround(Rect anchor);

  /// Everything [restore] needs to put the window back as it is now.
  Object capture();

  /// Puts the window back as [snapshot] has it. With [keepVisible] the window
  /// stays on screen (and un-minimized) whatever it was before; [placeBounds]
  /// picks the frame from the saved one instead of using it as it is.
  void restore(
    Object snapshot, {
    bool keepVisible = false,
    Rect Function(Rect saved)? placeBounds,
  });

  /// Turns the window into a popup as [config] describes.
  void applyStyle(TrayPopupConfig config);

  void unminimize();
  void unmaximize();
  void setContentSize(Size size);

  /// The size of the window frame, which is what is placed.
  Size get frameSize;
  void setPosition(Offset position);
  void show({required bool inactive});
  void hide();
  void focus();

  /// Every mouse press on the desktop; null where there is no such thing.
  Stream<TrayMouseEvent>? get mouseEvents;

  /// Called when the window loses focus.
  void Function()? onBlur;

  /// Called when the displays changed.
  void Function()? onDisplaysChanged;

  void dispose();
}

/// [PopupHost] on a nativeapi window (the app's own by default).
class NativePopupHost extends PopupHost {
  NativePopupHost(this._trayIcon, [nativeapi.Window? window])
    : _window = window;

  final nativeapi.TrayIcon _trayIcon;
  nativeapi.Window? _window;
  nativeapi.ListenerId? _windowListenerId;
  nativeapi.ListenerId? _displayListenerId;

  nativeapi.Window? get _resolved {
    final window = _window ??= nativeapi.WindowManager.instance.getCurrent();
    if (window != null && _windowListenerId == null) {
      _windowListenerId = window.addListener((event) {
        if (event is nativeapi.WindowBlurredEvent) {
          onBlur?.call();
        }
      });
      _displayListenerId = nativeapi.DisplayManager.instance.addListener((_) {
        onDisplaysChanged?.call();
      });
    }
    return window;
  }

  @override
  Stream<TrayMouseEvent>? get mouseEvents => TrayMouseMonitor.instance.events;

  @override
  bool get hasWindow => _resolved != null;

  @override
  int get windowId => _resolved?.id ?? -1;

  @override
  bool get isVisible => _resolved?.isVisible ?? false;

  @override
  bool get isMinimized => _resolved?.isMinimized ?? false;

  @override
  bool get isMaximized => _resolved?.isMaximized ?? false;

  @override
  bool get isFullScreen => _resolved?.isFullScreen ?? false;

  @override
  Rect get bounds => _resolved?.bounds.toRect() ?? Rect.zero;

  @override
  Rect trayBounds() => _trayIcon.getBounds().toRect();

  @override
  Offset cursor() =>
      nativeapi.DisplayManager.instance.getCursorPosition().toOffset();

  @override
  Rect workAreaAround(Rect anchor) {
    final manager = nativeapi.DisplayManager.instance;
    nativeapi.Display? best;
    for (final display in manager.getAll()) {
      final frame = Rect.fromLTWH(
        display.position.x,
        display.position.y,
        display.size.width,
        display.size.height,
      );
      // The icon sits in the bar, which is on the display but not in its
      // work area, so the whole frame is what is tested.
      if (frame.contains(anchor.center)) {
        best = display;
        break;
      }
    }
    best ??= manager.getPrimary();
    if (best == null) {
      // No display information: do not constrain.
      return const Rect.fromLTRB(-1e9, -1e9, 1e9, 1e9);
    }
    return best.workArea.toRect();
  }

  @override
  Object capture() => _Snapshot(_resolved!);

  @override
  void restore(
    Object snapshot, {
    bool keepVisible = false,
    Rect Function(Rect saved)? placeBounds,
  }) => (snapshot as _Snapshot).applyTo(
    _resolved!,
    keepVisible: keepVisible,
    placeBounds: placeBounds,
  );

  @override
  void applyStyle(TrayPopupConfig config) {
    final window = _resolved!;
    window
      ..setFrameless(config.frameless)
      ..isAlwaysOnTop = config.alwaysOnTop
      ..isVisibleInTaskbar = config.showInTaskbar
      ..isVisibleOnAllWorkspaces = config.visibleOnAllWorkspaces
      ..isNonActivating = config.nonActivating
      ..isResizable = config.resizable
      ..hasShadow = config.hasShadow
      // A main window's minimum size must not stop the popup being smaller.
      ..minimumSize = const nativeapi.Size(width: 0, height: 0);
    if (nativeapi.Window.isVisibleOnFullScreenSupported()) {
      window.setVisibleOnFullScreen(config.visibleOnFullScreen);
    }
    final effect = config.visualEffect;
    if (effect != null) {
      window.setVisualEffect(effect);
    }
    final opacity = config.opacity;
    if (opacity != null) {
      window.opacity = opacity;
    }
    final Color? backgroundColor = config.backgroundColor;
    if (backgroundColor != null) {
      window.backgroundColor = backgroundColor.toNative();
    }
  }

  @override
  void unminimize() => _resolved?.restore();

  @override
  void unmaximize() => _resolved?.unmaximize();

  @override
  void setContentSize(Size size) => _resolved?.contentSize = size.toNative();

  @override
  Size get frameSize => _resolved?.size.toSize() ?? Size.zero;

  @override
  void setPosition(Offset position) =>
      _resolved?.position = nativeapi.Point(x: position.dx, y: position.dy);

  @override
  void show({required bool inactive}) {
    final window = _resolved;
    if (inactive) {
      window?.showInactive();
    } else {
      window?.show();
    }
  }

  @override
  void hide() => _resolved?.hide();

  @override
  void focus() => _resolved?.focus();

  @override
  void dispose() {
    final window = _window;
    final windowListener = _windowListenerId;
    if (window != null && windowListener != null) {
      window.removeListener(windowListener);
    }
    _windowListenerId = null;
    final displayListener = _displayListenerId;
    if (displayListener != null) {
      nativeapi.DisplayManager.instance.removeListener(displayListener);
    }
    _displayListenerId = null;
  }
}

// A window as it was before it became a popup.
class _Snapshot {
  _Snapshot(nativeapi.Window window)
    : isFrameless = window.isFrameless,
      isAlwaysOnTop = window.isAlwaysOnTop,
      isVisibleInTaskbar = window.isVisibleInTaskbar,
      isVisibleOnAllWorkspaces = window.isVisibleOnAllWorkspaces,
      isVisibleOnFullScreen = nativeapi.Window.isVisibleOnFullScreenSupported()
          ? window.isVisibleOnFullScreen
          : null,
      isNonActivating = window.isNonActivating,
      isResizable = window.isResizable,
      hasShadow = window.hasShadow,
      visualEffect = window.visualEffect,
      opacity = window.opacity,
      minimumSize = window.minimumSize,
      backgroundColor = window.backgroundColor,
      bounds = window.bounds.toRect(),
      wasVisible = window.isVisible,
      wasMinimized = window.isMinimized,
      wasMaximized = window.isMaximized;

  final bool isFrameless;
  final bool isAlwaysOnTop;
  final bool isVisibleInTaskbar;
  final bool isVisibleOnAllWorkspaces;
  final bool? isVisibleOnFullScreen;
  final bool isNonActivating;
  final bool isResizable;
  final bool hasShadow;
  final nativeapi.VisualEffect visualEffect;
  final double opacity;
  final nativeapi.Size minimumSize;
  final nativeapi.Color backgroundColor;
  final Rect bounds;
  final bool wasVisible;
  final bool wasMinimized;
  final bool wasMaximized;

  void applyTo(
    nativeapi.Window window, {
    required bool keepVisible,
    Rect Function(Rect saved)? placeBounds,
  }) {
    window
      ..setFrameless(isFrameless)
      ..isAlwaysOnTop = isAlwaysOnTop
      ..isVisibleInTaskbar = isVisibleInTaskbar
      ..isVisibleOnAllWorkspaces = isVisibleOnAllWorkspaces
      ..isNonActivating = isNonActivating
      ..isResizable = isResizable
      ..hasShadow = hasShadow
      ..setVisualEffect(visualEffect)
      ..opacity = opacity
      ..minimumSize = minimumSize
      ..backgroundColor = backgroundColor;
    final onFullScreen = isVisibleOnFullScreen;
    if (onFullScreen != null) {
      window.setVisibleOnFullScreen(onFullScreen);
    }
    window.bounds = (placeBounds?.call(bounds) ?? bounds).toNative();
    if (wasMaximized) {
      window.maximize();
    }
    if (!keepVisible) {
      if (wasMinimized) {
        window.minimize();
      }
      if (!wasVisible) {
        window.hide();
      }
    }
  }
}
