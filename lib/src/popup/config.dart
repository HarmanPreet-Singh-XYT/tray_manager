import 'dart:ui' show Color, Offset, Rect, Size;

import 'package:nativeapi/nativeapi.dart' as nativeapi;
import 'package:tray_manager/src/popup/placement.dart';

/// What a popup is anchored to.
enum TrayPopupAnchor {
  /// The tray icon. Falls back to [cursor] where the system does not tell where
  /// the icon is (Linux).
  trayIcon,

  /// The mouse cursor.
  cursor,
}

/// How the popup's size is decided.
enum TrayPopupSizing {
  /// [TrayPopupConfig.size], until [TrayPopup.resize] says otherwise.
  fixed,

  /// The size of the popup's content: with a `TrayPopupView` the window follows
  /// the content as it changes, between [TrayPopupConfig.minSize] and
  /// [TrayPopupConfig.maxSize]. [TrayPopupConfig.size] is only used until the
  /// content has been measured.
  content,
}

/// What [TrayPopup.show] does when the window it would use is already on screen
/// as a normal window, say the app's main window the user is working in.
enum TrayPopupWindowConflict {
  /// Turn the window into the popup, and give it back exactly as it was (frame,
  /// style, maximized or minimized state) when the popup hides.
  takeOver,

  /// Bring the window to the front and open no popup.
  focusWindow,
}

/// How a [TrayPopup] looks, behaves and where it opens.
///
/// Every field has a default that makes a plain popover: frameless, on top,
/// out of the taskbar, below or above the icon, gone when it loses focus.
class TrayPopupConfig {
  const TrayPopupConfig({
    this.size = const Size(360, 480),
    this.sizing = TrayPopupSizing.fixed,
    this.minSize = Size.zero,
    this.maxSize = const Size(640, 900),
    this.anchor = TrayPopupAnchor.trayIcon,
    this.anchorResolver,
    this.alignment = TrayPopupAlignment.center,
    this.direction = TrayPopupDirection.auto,
    this.offset = const Offset(0, 6),
    this.screenMargin = 8,
    this.hideOnBlur = true,
    this.hideOnClickOutside = true,
    this.blurGrace = const Duration(milliseconds: 150),
    this.reopenGuard = const Duration(milliseconds: 250),
    this.autoHideAfter,
    this.whenWindowVisible = TrayPopupWindowConflict.takeOver,
    this.frameless = true,
    this.alwaysOnTop = true,
    this.showInTaskbar = false,
    this.visibleOnAllWorkspaces = true,
    this.visibleOnFullScreen = true,
    this.nonActivating = false,
    this.resizable = false,
    this.hasShadow = true,
    this.visualEffect,
    this.opacity,
    this.backgroundColor,
  });

  /// The content size of the window, in logical pixels.
  final Size size;

  final TrayPopupSizing sizing;

  /// The limits for [TrayPopupSizing.content]; the window is never smaller or
  /// bigger, and content larger than [maxSize] is clipped.
  final Size minSize;
  final Size maxSize;

  final TrayPopupAnchor anchor;

  /// Replaces [anchor] when set: returns the rectangle to open next to, in
  /// global logical coordinates, or null to fall back to [anchor].
  final Rect? Function()? anchorResolver;

  final TrayPopupAlignment alignment;
  final TrayPopupDirection direction;

  /// `dx` slides the popup along the anchor's edge, `dy` is the gap to it.
  final Offset offset;

  /// The distance kept free between the popup and the edge of the usable area.
  final double screenMargin;

  /// Hide when the window loses focus.
  final bool hideOnBlur;

  /// Hide when the mouse is pressed anywhere outside the popup, in this app or
  /// another. Unlike [hideOnBlur] this also works for a [nonActivating] popup,
  /// which never loses focus because it never had it. On by default, because
  /// the window focus events behind [hideOnBlur] are not reliable everywhere
  /// (on Windows they sometimes do not arrive). Needs the mouse monitor,
  /// so it does nothing on Wayland.
  final bool hideOnClickOutside;

  /// A blur this soon after showing is ignored; some platforms bounce focus
  /// while the window comes up.
  final Duration blurGrace;

  /// A [TrayPopup.toggle] this soon after a blur hid the popup does not open it
  /// again. Clicking the tray icon to close a popup blurs it first, so without
  /// this the same click would close and reopen it.
  final Duration reopenGuard;

  /// Hide this long after showing, if set.
  final Duration? autoHideAfter;

  /// See [TrayPopupWindowConflict]. A fullscreen window is never taken over.
  final TrayPopupWindowConflict whenWindowVisible;

  final bool frameless;
  final bool alwaysOnTop;
  final bool showInTaskbar;
  final bool visibleOnAllWorkspaces;

  /// Show over apps that are fullscreen (macOS).
  final bool visibleOnFullScreen;

  /// Show without taking focus. A non-activating popup never receives a blur,
  /// so [hideOnBlur] has no effect on it.
  final bool nonActivating;

  final bool resizable;
  final bool hasShadow;

  /// A system backdrop (blur, acrylic, mica, ...) behind the content, where the
  /// platform has one; see `TrayPopup.isSupported`.
  final nativeapi.VisualEffect? visualEffect;

  /// 0.0 (invisible) to 1.0 (opaque).
  final double? opacity;

  /// Behind the Flutter content. Transparent shows the backdrop or the desktop.
  final Color? backgroundColor;

  TrayPopupConfig copyWith({
    Size? size,
    TrayPopupSizing? sizing,
    Size? minSize,
    Size? maxSize,
    TrayPopupAnchor? anchor,
    Rect? Function()? anchorResolver,
    TrayPopupAlignment? alignment,
    TrayPopupDirection? direction,
    Offset? offset,
    double? screenMargin,
    bool? hideOnBlur,
    bool? hideOnClickOutside,
    Duration? blurGrace,
    Duration? reopenGuard,
    Duration? autoHideAfter,
    TrayPopupWindowConflict? whenWindowVisible,
    bool? frameless,
    bool? alwaysOnTop,
    bool? showInTaskbar,
    bool? visibleOnAllWorkspaces,
    bool? visibleOnFullScreen,
    bool? nonActivating,
    bool? resizable,
    bool? hasShadow,
    nativeapi.VisualEffect? visualEffect,
    double? opacity,
    Color? backgroundColor,
  }) {
    return TrayPopupConfig(
      size: size ?? this.size,
      sizing: sizing ?? this.sizing,
      minSize: minSize ?? this.minSize,
      maxSize: maxSize ?? this.maxSize,
      anchor: anchor ?? this.anchor,
      anchorResolver: anchorResolver ?? this.anchorResolver,
      alignment: alignment ?? this.alignment,
      direction: direction ?? this.direction,
      offset: offset ?? this.offset,
      screenMargin: screenMargin ?? this.screenMargin,
      hideOnBlur: hideOnBlur ?? this.hideOnBlur,
      hideOnClickOutside: hideOnClickOutside ?? this.hideOnClickOutside,
      blurGrace: blurGrace ?? this.blurGrace,
      reopenGuard: reopenGuard ?? this.reopenGuard,
      autoHideAfter: autoHideAfter ?? this.autoHideAfter,
      whenWindowVisible: whenWindowVisible ?? this.whenWindowVisible,
      frameless: frameless ?? this.frameless,
      alwaysOnTop: alwaysOnTop ?? this.alwaysOnTop,
      showInTaskbar: showInTaskbar ?? this.showInTaskbar,
      visibleOnAllWorkspaces:
          visibleOnAllWorkspaces ?? this.visibleOnAllWorkspaces,
      visibleOnFullScreen: visibleOnFullScreen ?? this.visibleOnFullScreen,
      nonActivating: nonActivating ?? this.nonActivating,
      resizable: resizable ?? this.resizable,
      hasShadow: hasShadow ?? this.hasShadow,
      visualEffect: visualEffect ?? this.visualEffect,
      opacity: opacity ?? this.opacity,
      backgroundColor: backgroundColor ?? this.backgroundColor,
    );
  }
}
