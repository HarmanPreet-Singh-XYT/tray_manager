import 'dart:async' show Timer;
import 'dart:ui' show Color, Offset, Rect, Size;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;

import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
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

  /// The whole display around [anchor], bars included; null if unknown.
  Rect? displayFrameAround(Rect anchor) => null;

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

  /// Makes the window invisible without hiding it: a hidden window gets no
  /// frames, an invisible one does. Idempotent. [reveal] undoes it.
  void conceal();
  void reveal();

  /// Whether a frame is being built or drawn right now. Changing the native
  /// window then can start another frame inside it, which Flutter does not allow.
  bool get inFrame;

  /// Completes once a frame has been drawn (or soon, if none can be: a hidden
  /// window may get no frames). Lets content that depends on the popup being
  /// open switch while the window is still hidden.
  Future<void> nextFrame();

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

  nativeapi.Display? _displayAround(Rect anchor) {
    final manager = nativeapi.DisplayManager.instance;
    for (final display in manager.getAll()) {
      // The icon sits in the bar, which is on the display but not in its
      // work area, so the whole frame is what is tested.
      if (_frameOf(display).contains(anchor.center)) {
        return display;
      }
    }
    return manager.getPrimary();
  }

  static Rect _frameOf(nativeapi.Display display) => Rect.fromLTWH(
    display.position.x,
    display.position.y,
    display.size.width,
    display.size.height,
  );

  @override
  Rect? displayFrameAround(Rect anchor) {
    final display = _displayAround(anchor);
    return display == null ? null : _frameOf(display);
  }

  @override
  Rect workAreaAround(Rect anchor) {
    final display = _displayAround(anchor);
    if (display == null) {
      // No display information: do not constrain.
      return const Rect.fromLTRB(-1e9, -1e9, 1e9, 1e9);
    }
    return display.workArea.toRect();
  }

  @override
  Object capture() {
    // Shortly after a restore the window can still report the wrong frame (GTK
    // goes on measuring its decorations for a while, and a window put back at
    // 640x867 has read 572x799 half a second later). Nobody resizes a window
    // in that time, so the frame it was given is the one to save; reading it
    // back would shrink the window a little on every quick reopen.
    final restoredAt = _restoredAt;
    final recent =
        defaultTargetPlatform == TargetPlatform.linux &&
        restoredAt != null &&
        _restoreClock.elapsed - restoredAt < const Duration(seconds: 2);
    final saved = recent ? _restoredFrame : null;
    _settleTimer?.cancel();
    _sizeTimer?.cancel();
    return _Snapshot(
      _resolved!,
      opacity: _concealedOpacity ?? _opacityOf(_resolved!),
      bounds: saved,
    );
  }

  final Stopwatch _restoreClock = Stopwatch()..start();
  Duration? _restoredAt;
  Rect? _restoredFrame;

  // On Linux a window's frame size depends on its decorations (the shadow and
  // the title bar), and GTK and the window manager only change those after the
  // restyle that [restore] has just asked for. Bounds set in the same call are
  // worked out with the popup's decorations and land too small (a 640x867
  // window came back as 428x593). Setting them again once the decorations have
  // changed gives the saved frame, so this repeats until the window has it.
  Timer? _settleTimer;

  void _settleBounds(nativeapi.Window window, Rect target) {
    if (defaultTargetPlatform != TargetPlatform.linux) {
      return;
    }
    var attempts = 0;
    _settleTimer = Timer.periodic(const Duration(milliseconds: 50), (timer) {
      final now = window.bounds.toRect();
      final settled =
          (now.left - target.left).abs() < 1.5 &&
          (now.top - target.top).abs() < 1.5 &&
          (now.width - target.width).abs() < 1.5 &&
          (now.height - target.height).abs() < 1.5;
      if (settled || ++attempts > 12) {
        timer.cancel();
        return;
      }
      window.bounds = target.toNative();
    });
  }

  @override
  void restore(
    Object snapshot, {
    bool keepVisible = false,
    Rect Function(Rect saved)? placeBounds,
  }) {
    final window = _resolved!;
    final concealed = _concealedOpacity != null;
    _settleTimer?.cancel();
    _sizeTimer?.cancel();
    final target = (snapshot as _Snapshot).applyTo(
      window,
      keepVisible: keepVisible,
      placeBounds: placeBounds,
    );
    _setOpacity = snapshot.opacity;
    _restoredAt = _restoreClock.elapsed;
    _restoredFrame = target;
    _settleBounds(window, target);
    if (concealed) {
      // The snapshot's opacity is what reveal brings back; stay invisible
      // until then.
      _concealedOpacity = snapshot.opacity;
      window.opacity = 0;
    }
  }

  @override
  void applyStyle(TrayPopupConfig config) {
    _settleTimer?.cancel();
    final window = _resolved!;
    // Each of these is a native call that can relayout the window, so one that
    // would change nothing is skipped.
    if (window.isFrameless != config.frameless) {
      window.setFrameless(config.frameless);
    }
    if (window.isAlwaysOnTop != config.alwaysOnTop) {
      window.isAlwaysOnTop = config.alwaysOnTop;
    }
    if (window.isVisibleInTaskbar != config.showInTaskbar) {
      window.isVisibleInTaskbar = config.showInTaskbar;
    }
    if (window.isVisibleOnAllWorkspaces != config.visibleOnAllWorkspaces) {
      window.isVisibleOnAllWorkspaces = config.visibleOnAllWorkspaces;
    }
    if (window.isNonActivating != config.nonActivating) {
      window.isNonActivating = config.nonActivating;
    }
    if (window.isResizable != config.resizable) {
      window.isResizable = config.resizable;
    }
    if (window.hasShadow != config.hasShadow) {
      window.hasShadow = config.hasShadow;
    }
    // A main window's minimum size must not stop the popup being smaller.
    const noMinimum = nativeapi.Size(width: 0, height: 0);
    final minimum = window.minimumSize;
    if (minimum.width != 0 || minimum.height != 0) {
      window.minimumSize = noMinimum;
    }
    if (nativeapi.Window.isVisibleOnFullScreenSupported() &&
        window.isVisibleOnFullScreen != config.visibleOnFullScreen) {
      window.setVisibleOnFullScreen(config.visibleOnFullScreen);
    }
    final effect = config.visualEffect;
    if (effect != null && window.visualEffect != effect) {
      window.setVisualEffect(effect);
    }
    final opacity = config.opacity;
    if (opacity != null && _opacityOf(window) != opacity) {
      _setOpacity = opacity;
      window.opacity = opacity;
    }
    final Color? backgroundColor = config.backgroundColor;
    if (backgroundColor != null) {
      window.backgroundColor = backgroundColor.toNative();
    }
  }

  double? _concealedOpacity;

  @override
  void conceal() {
    final window = _resolved;
    if (window == null || _concealedOpacity != null) {
      return;
    }
    _concealedOpacity = _opacityOf(window);
    window.opacity = 0;
  }

  // GTK cannot be asked for a window's opacity (nativeapi answers 1 on Linux,
  // whatever was set), so there the last value this host set is the one to
  // bring back; without it the popup's own opacity would be lost on reveal.
  double? _setOpacity;

  double _opacityOf(nativeapi.Window window) =>
      defaultTargetPlatform == TargetPlatform.linux
      ? (_setOpacity ?? 1.0)
      : window.opacity;

  @override
  void reveal() {
    final opacity = _concealedOpacity;
    if (opacity == null) {
      return;
    }
    _concealedOpacity = null;
    _setOpacity = opacity;
    _resolved?.opacity = opacity;
  }

  @override
  bool get inFrame =>
      SchedulerBinding.instance.schedulerPhase != SchedulerPhase.idle;

  @override
  Future<void> nextFrame() => Future.any<void>([
    SchedulerBinding.instance.endOfFrame,
    Future<void>.delayed(const Duration(milliseconds: 60)),
  ]);

  @override
  void unminimize() => _resolved?.restore();

  @override
  void unmaximize() => _resolved?.unmaximize();

  @override
  void setContentSize(Size size) {
    final window = _resolved;
    if (window == null) {
      return;
    }
    window.contentSize = size.toNative();
    _settleContentSize(window, size);
  }

  // The same race as [_settleBounds], from the other side: the request is made
  // right after the restyle that made the window fixed-size, and GTK can then
  // hold the window at its old size (a 300x200 popup came up 692x919).
  Timer? _sizeTimer;

  void _settleContentSize(nativeapi.Window window, Size target) {
    _sizeTimer?.cancel();
    if (defaultTargetPlatform != TargetPlatform.linux) {
      return;
    }
    // The size is also sent again whatever the window reports: while the
    // restyle is under way what it reports is worked out with the old frame.
    var ticks = 0;
    _sizeTimer = Timer.periodic(const Duration(milliseconds: 50), (timer) {
      ticks++;
      final now = window.contentSize.toSize();
      final matches =
          (now.width - target.width).abs() < 1.5 &&
          (now.height - target.height).abs() < 1.5;
      if (ticks > 12) {
        timer.cancel();
      } else if (!matches || ticks == 1 || ticks == 3 || ticks == 6) {
        window.contentSize = target.toNative();
      }
    });
  }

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
    _settleTimer?.cancel();
    _sizeTimer?.cancel();
    reveal();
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
  // [opacity] is the window's own when it is concealed (the window reads 0).
  _Snapshot(nativeapi.Window window, {double? opacity, Rect? bounds})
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
      opacity = opacity ?? window.opacity,
      minimumSize = window.minimumSize,
      backgroundColor = window.backgroundColor,
      bounds = bounds ?? window.bounds.toRect(),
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

  /// Returns the frame the window was asked to have.
  Rect applyTo(
    nativeapi.Window window, {
    required bool keepVisible,
    Rect Function(Rect saved)? placeBounds,
  }) {
    if (window.isFrameless != isFrameless) {
      window.setFrameless(isFrameless);
    }
    if (window.isAlwaysOnTop != isAlwaysOnTop) {
      window.isAlwaysOnTop = isAlwaysOnTop;
    }
    if (window.isVisibleInTaskbar != isVisibleInTaskbar) {
      window.isVisibleInTaskbar = isVisibleInTaskbar;
    }
    if (window.isVisibleOnAllWorkspaces != isVisibleOnAllWorkspaces) {
      window.isVisibleOnAllWorkspaces = isVisibleOnAllWorkspaces;
    }
    if (window.isNonActivating != isNonActivating) {
      window.isNonActivating = isNonActivating;
    }
    if (window.isResizable != isResizable) {
      window.isResizable = isResizable;
    }
    if (window.hasShadow != hasShadow) {
      window.hasShadow = hasShadow;
    }
    if (window.visualEffect != visualEffect) {
      window.setVisualEffect(visualEffect);
    }
    // Not compared first: on Linux the window cannot say what it has.
    window.opacity = opacity;
    window
      ..minimumSize = minimumSize
      ..backgroundColor = backgroundColor;
    final onFullScreen = isVisibleOnFullScreen;
    if (onFullScreen != null && window.isVisibleOnFullScreen != onFullScreen) {
      window.setVisibleOnFullScreen(onFullScreen);
    }
    final target = placeBounds?.call(bounds) ?? bounds;
    window.bounds = target.toNative();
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
    return target;
  }
}
