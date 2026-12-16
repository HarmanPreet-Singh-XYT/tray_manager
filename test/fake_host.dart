import 'dart:async';
import 'dart:ui';

import 'package:tray_manager/popup.dart';
import 'package:tray_manager/src/popup/host.dart';

/// A window that records what was done to it.
class FakeHost extends PopupHost {
  FakeHost({
    this.id = 1,
    this.visible = false,
    this.minimized = false,
    this.maximized = false,
    this.fullScreen = false,
    this.tray = const Rect.fromLTWH(1000, 0, 24, 24),
    this.frame = const Size(300, 400),
  });

  final int id;
  bool visible;
  bool minimized;
  bool maximized;
  bool fullScreen;
  Rect tray;
  Size frame;
  Offset position = const Offset(5, 5);
  Offset cursorAt = const Offset(500, 500);
  bool styled = false;
  bool failRestore = false;
  bool failStyle = false;
  @override
  bool inFrame = false;
  final List<String> log = <String>[];

  final StreamController<TrayMouseEvent> mouse =
      StreamController<TrayMouseEvent>.broadcast(sync: true);

  @override
  Stream<TrayMouseEvent>? get mouseEvents => mouse.stream;

  @override
  bool get hasWindow => true;
  @override
  int get windowId => id;
  @override
  bool get isVisible => visible;
  @override
  bool get isMinimized => minimized;
  @override
  bool get isMaximized => maximized;
  @override
  bool get isFullScreen => fullScreen;
  @override
  Rect get bounds => position & frame;
  @override
  Rect trayBounds() => tray;
  @override
  Offset cursor() => cursorAt;
  @override
  Rect workAreaAround(Rect anchor) => const Rect.fromLTRB(0, 24, 1920, 1080);

  @override
  Object capture() {
    log.add('capture');
    return (styled, visible, minimized, maximized, position & frame);
  }

  @override
  void restore(
    Object snapshot, {
    bool keepVisible = false,
    Rect Function(Rect saved)? placeBounds,
  }) {
    if (failRestore) {
      throw StateError('the window is gone');
    }
    log.add(keepVisible ? 'restoreKeep' : 'restore');
    final (s, v, mi, ma, r) = snapshot as (bool, bool, bool, bool, Rect);
    final placed = placeBounds?.call(r) ?? r;
    styled = s;
    visible = keepVisible || v;
    minimized = keepVisible ? false : mi;
    maximized = ma;
    position = placed.topLeft;
    frame = placed.size;
  }

  @override
  void applyStyle(TrayPopupConfig config) {
    if (failStyle) {
      throw StateError('cannot restyle');
    }
    log.add('style');
    styled = true;
  }

  /// When set, nextFrame waits for it.
  Completer<void>? frameGate;

  @override
  void conceal() => log.add('conceal');
  @override
  void reveal() => log.add('reveal');

  @override
  Future<void> nextFrame() async {
    log.add('frame');
    await frameGate?.future;
  }

  @override
  void unminimize() {
    log.add('unminimize');
    minimized = false;
  }

  @override
  void unmaximize() {
    log.add('unmaximize');
    maximized = false;
  }

  @override
  void setContentSize(Size size) {
    log.add('size ${size.width.round()}x${size.height.round()}');
    frame = size;
  }

  @override
  Size get frameSize => frame;
  @override
  void setPosition(Offset p) => position = p;
  @override
  void show({required bool inactive}) {
    log.add(inactive ? 'showInactive' : 'show');
    visible = true;
  }

  @override
  void hide() {
    log.add('hide');
    visible = false;
  }

  @override
  void focus() => log.add('focus');
  @override
  void dispose() => log.add('dispose');

  void blur() => onBlur?.call();
}
