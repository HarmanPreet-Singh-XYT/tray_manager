import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart' show FlutterError, FlutterErrorDetails;
import 'package:flutter_test/flutter_test.dart';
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

void main() {
  const quick = TrayPopupConfig(size: Size(300, 400), blurGrace: Duration.zero);

  test('show turns the window into a popup under the icon', () async {
    final host = FakeHost();
    final popup = TrayPopup.withHost(host, config: quick);
    expect(await popup.show(), isTrue);
    expect(popup.isVisible.value, isTrue);
    expect(host.styled, isTrue);
    expect(host.visible, isTrue);
    expect(host.position, const Offset(1012 - 150, 30));
    expect(host.log, containsAllInOrder(['capture', 'style', 'show', 'focus']));
  });

  test('hide puts a window that was hidden back to hidden', () async {
    final host = FakeHost();
    final popup = TrayPopup.withHost(host, config: quick);
    await popup.show();
    await popup.hide();
    expect(host.visible, isFalse);
    expect(host.styled, isFalse);
    expect(popup.isVisible.value, isFalse);
  });

  test('a window open as a normal window is given back as it was', () async {
    final host = FakeHost(visible: true);
    host.position = const Offset(100, 100);
    final popup = TrayPopup.withHost(host, config: quick);
    await popup.show();
    expect(host.position, isNot(const Offset(100, 100)));
    await popup.hide();
    expect(host.visible, isTrue);
    expect(host.position, const Offset(100, 100));
    expect(host.styled, isFalse);
  });

  test('whenWindowVisible: focusWindow leaves a window in use alone', () async {
    final host = FakeHost(visible: true);
    final popup = TrayPopup.withHost(
      host,
      config: quick.copyWith(
        whenWindowVisible: TrayPopupWindowConflict.focusWindow,
      ),
    );
    expect(await popup.show(), isFalse);
    expect(host.log, ['focus']);
    expect(popup.isVisible.value, isFalse);
  });

  test('a fullscreen window is never taken over', () async {
    final host = FakeHost(visible: true, fullScreen: true);
    final popup = TrayPopup.withHost(host, config: quick);
    expect(await popup.show(), isFalse);
    expect(host.log, ['focus']);
  });

  test('a minimized or maximized window is restored first, and back', () async {
    final host = FakeHost(visible: true, minimized: true, maximized: true);
    final popup = TrayPopup.withHost(host, config: quick);
    await popup.show();
    expect(host.minimized, isFalse);
    expect(host.maximized, isFalse);
    await popup.hide();
    expect(host.minimized, isTrue);
    expect(host.maximized, isTrue);
  });

  test('hide does nothing when the popup is not open', () async {
    final host = FakeHost(visible: true);
    final popup = TrayPopup.withHost(host, config: quick);
    await popup.hide();
    expect(host.log, isEmpty);
    expect(host.visible, isTrue);
  });

  test(
    'hideWindow hides a startup window, but not under an open popup',
    () async {
      final host = FakeHost(visible: true);
      final popup = TrayPopup.withHost(host, config: quick);
      popup.hideWindow();
      expect(host.visible, isFalse);
      await popup.show();
      host.log.clear();
      popup.hideWindow();
      expect(host.log, isEmpty);
    },
  );

  test('toggle opens and closes', () async {
    final host = FakeHost();
    final popup = TrayPopup.withHost(host, config: quick);
    await popup.toggle();
    expect(popup.isVisible.value, isTrue);
    await popup.toggle();
    expect(popup.isVisible.value, isFalse);
  });

  group('blur', () {
    test('hides the popup', () async {
      final host = FakeHost();
      final popup = TrayPopup.withHost(host, config: quick);
      await popup.show();
      host.blur();
      expect(popup.isVisible.value, isFalse);
    });

    test('is ignored when hideOnBlur is off', () async {
      final host = FakeHost();
      final popup = TrayPopup.withHost(
        host,
        config: quick.copyWith(hideOnBlur: false),
      );
      await popup.show();
      host.blur();
      expect(popup.isVisible.value, isTrue);
    });

    test('is ignored while the window is coming up', () async {
      final host = FakeHost();
      final popup = TrayPopup.withHost(
        host,
        config: quick.copyWith(blurGrace: const Duration(seconds: 10)),
      );
      await popup.show();
      host.blur();
      expect(popup.isVisible.value, isTrue);
    });

    test('the click that closed it does not reopen it', () async {
      final host = FakeHost();
      final popup = TrayPopup.withHost(host, config: quick);
      await popup.show();
      host.blur();
      await popup.toggle();
      expect(popup.isVisible.value, isFalse);
    });

    test('a later click opens it again', () async {
      final host = FakeHost();
      final popup = TrayPopup.withHost(
        host,
        config: quick.copyWith(reopenGuard: Duration.zero),
      );
      await popup.show();
      host.blur();
      await popup.toggle();
      expect(popup.isVisible.value, isTrue);
    });
  });

  test(
    'two popups on one window never save each other as the original',
    () async {
      final host = FakeHost(id: 7, visible: true);
      host.position = const Offset(100, 100);
      final first = TrayPopup.withHost(host, config: quick);
      final second = TrayPopup.withHost(host, config: quick);
      await first.show();
      await second.show();
      expect(first.isVisible.value, isFalse);
      expect(second.isVisible.value, isTrue);
      await second.hide();
      // Back to what the user had, not to the first popup's frame.
      expect(host.position, const Offset(100, 100));
      expect(host.styled, isFalse);
      expect(host.visible, isTrue);
    },
  );

  test('without tray bounds the popup opens at the cursor', () async {
    final host = FakeHost(tray: Rect.zero);
    host.cursorAt = const Offset(800, 600);
    final popup = TrayPopup.withHost(
      host,
      config: quick.copyWith(direction: TrayPopupDirection.above),
    );
    await popup.show();
    expect(host.position, const Offset(650, 600 - 400 - 6));
  });

  test('anchorResolver beats the tray icon', () async {
    final host = FakeHost();
    final popup = TrayPopup.withHost(
      host,
      config: quick.copyWith(
        anchorResolver: () => const Rect.fromLTWH(200, 0, 20, 20),
        alignment: TrayPopupAlignment.start,
      ),
    );
    await popup.show();
    expect(host.position.dx, 200);
  });

  test('resize changes an open popup and later ones', () async {
    final host = FakeHost();
    final popup = TrayPopup.withHost(host, config: quick);
    await popup.show();
    popup.resize(const Size(200, 100));
    expect(host.frame, const Size(200, 100));
    await popup.hide();
    await popup.show();
    expect(host.frame, const Size(200, 100));
  });

  test('autoHideAfter hides it', () async {
    final host = FakeHost();
    final popup = TrayPopup.withHost(
      host,
      config: quick.copyWith(autoHideAfter: const Duration(milliseconds: 30)),
    );
    await popup.show();
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(popup.isVisible.value, isFalse);
  });

  test('dispose gives the window back', () async {
    final host = FakeHost(visible: true);
    final popup = TrayPopup.withHost(host, config: quick);
    await popup.show();
    await popup.dispose();
    expect(host.styled, isFalse);
    expect(host.log.last, 'dispose');
    expect(await popup.show(), isFalse);
  });

  test('nonActivating shows without taking focus', () async {
    final host = FakeHost();
    final popup = TrayPopup.withHost(
      host,
      config: quick.copyWith(nonActivating: true),
    );
    await popup.show();
    expect(host.log, contains('showInactive'));
    expect(host.log, isNot(contains('focus')));
  });

  test('a display change moves an open popup', () async {
    final host = FakeHost();
    final popup = TrayPopup.withHost(host, config: quick);
    await popup.show();
    host.tray = const Rect.fromLTWH(1500, 0, 24, 24);
    host.onDisplaysChanged?.call();
    expect(host.position.dx, 1512 - 150);
  });

  group('hideOnClickOutside', () {
    TrayMouseEvent press(Offset at) =>
        TrayMouseEvent(position: at, button: TrayMouseButton.left);

    test('a press outside hides a non-activating popup', () async {
      final host = FakeHost();
      final popup = TrayPopup.withHost(
        host,
        config: quick.copyWith(nonActivating: true, hideOnClickOutside: true),
      );
      await popup.show();
      host.mouse.add(press(const Offset(10, 900)));
      expect(popup.isVisible.value, isFalse);
    });

    test('a press inside leaves it', () async {
      final host = FakeHost();
      final popup = TrayPopup.withHost(
        host,
        config: quick.copyWith(hideOnClickOutside: true),
      );
      await popup.show();
      host.mouse.add(press(host.bounds.center));
      expect(popup.isVisible.value, isTrue);
    });

    test('is off by default', () async {
      final host = FakeHost();
      final popup = TrayPopup.withHost(host, config: quick);
      await popup.show();
      host.mouse.add(press(const Offset(10, 900)));
      expect(popup.isVisible.value, isTrue);
    });

    test(
      'a press on the icon closes it without the click reopening it',
      () async {
        final host = FakeHost();
        final popup = TrayPopup.withHost(
          host,
          config: quick.copyWith(hideOnClickOutside: true),
        );
        await popup.show();
        host.mouse.add(press(host.tray.center));
        await popup.toggle();
        expect(popup.isVisible.value, isFalse);
      },
    );

    test('stops listening once hidden', () async {
      final host = FakeHost();
      final popup = TrayPopup.withHost(
        host,
        config: quick.copyWith(hideOnClickOutside: true),
      );
      await popup.show();
      await popup.hide();
      expect(host.mouse.hasListener, isFalse);
    });
  });

  group('promoteToWindow', () {
    test('keeps the window showing, with its old style and frame', () async {
      final host = FakeHost(id: 201, visible: false)
        ..position = const Offset(40, 60);
      final popup = TrayPopup.withHost(host, config: quick);
      await popup.show();
      await popup.promoteToWindow();
      expect(popup.isVisible.value, isFalse);
      expect(host.visible, isTrue);
      expect(host.styled, isFalse);
      expect(host.position, const Offset(40, 60));
      expect(host.log, containsAllInOrder(['restoreKeep', 'show', 'focus']));
    });

    test('center puts the old size in the middle of the display', () async {
      final host = FakeHost(id: 202)..frame = const Size(800, 600);
      final popup = TrayPopup.withHost(host, config: quick);
      await popup.show();
      await popup.promoteToWindow(placement: TrayWindowPlacement.center);
      expect(host.frame, const Size(800, 600));
      expect(host.bounds.center, const Offset(960, 552));
    });

    test('popup placement stays where the popup was', () async {
      final host = FakeHost(id: 203);
      final popup = TrayPopup.withHost(host, config: quick);
      await popup.show();
      final at = host.bounds;
      await popup.promoteToWindow(placement: TrayWindowPlacement.popup);
      expect(host.bounds, at);
      expect(host.styled, isFalse);
    });

    test('a minimized window comes back un-minimized', () async {
      final host = FakeHost(id: 204, visible: true, minimized: true);
      final popup = TrayPopup.withHost(host, config: quick);
      await popup.show();
      await popup.promoteToWindow();
      expect(host.minimized, isFalse);
      expect(host.visible, isTrue);
    });

    test('without focus it does not focus', () async {
      final host = FakeHost(id: 205);
      final popup = TrayPopup.withHost(host, config: quick);
      await popup.show();
      host.log.clear();
      await popup.promoteToWindow(focus: false);
      expect(host.log, isNot(contains('focus')));
    });

    test('a later hide does nothing to the window', () async {
      final host = FakeHost(id: 206);
      final popup = TrayPopup.withHost(host, config: quick);
      await popup.show();
      await popup.promoteToWindow();
      host.log.clear();
      await popup.hide();
      expect(host.log, isEmpty);
      expect(host.visible, isTrue);
    });

    test('the popup can open again afterwards', () async {
      final host = FakeHost(id: 207);
      final popup = TrayPopup.withHost(host, config: quick);
      await popup.show();
      await popup.promoteToWindow();
      expect(await popup.show(), isTrue);
      expect(popup.isVisible.value, isTrue);
      expect(host.styled, isTrue);
    });
  });

  group('showWindow', () {
    test('shows a hidden window without restyling it', () async {
      final host = FakeHost(id: 208);
      final popup = TrayPopup.withHost(host, config: quick);
      await popup.showWindow();
      expect(host.visible, isTrue);
      expect(host.styled, isFalse);
      expect(host.log, ['show', 'focus']);
    });

    test('un-minimizes first', () async {
      final host = FakeHost(id: 209, visible: true, minimized: true);
      final popup = TrayPopup.withHost(host, config: quick);
      await popup.showWindow();
      expect(host.log.first, 'unminimize');
    });

    test('an open popup becomes the window', () async {
      final host = FakeHost(id: 210);
      final popup = TrayPopup.withHost(host, config: quick);
      await popup.show();
      await popup.showWindow();
      expect(popup.isVisible.value, isFalse);
      expect(host.styled, isFalse);
      expect(host.visible, isTrue);
    });

    test('a sibling popup on the same window is the one promoted', () async {
      final host = FakeHost(id: 211);
      final a = TrayPopup.withHost(host, config: quick);
      final b = TrayPopup.withHost(host, config: quick);
      await a.show();
      await b.showWindow();
      expect(a.isVisible.value, isFalse);
      expect(host.styled, isFalse);
    });
  });

  group('errors from the system', () {
    test(
      'a blur that cannot restore the window is reported, not unhandled',
      () async {
        final host = FakeHost(id: 301);
        final popup = TrayPopup.withHost(host, config: quick);
        await popup.show();
        final reported = <FlutterErrorDetails>[];
        final previous = FlutterError.onError;
        FlutterError.onError = reported.add;
        addTearDown(() => FlutterError.onError = previous);
        host.failRestore = true;
        host.blur();
        await Future<void>.delayed(Duration.zero);
        expect(reported, hasLength(1));
        expect(reported.single.exception, isA<StateError>());
        expect(popup.isVisible.value, isFalse);
      },
    );
  });

  group('no flash of the wrong content', () {
    test('the content switches and draws before the window shows', () async {
      final host = FakeHost(id: 401);
      final popup = TrayPopup.withHost(host, config: quick);
      var openWhenShown = false;
      final gate = host.frameGate = Completer<void>();
      final opening = popup.show();
      await Future<void>.delayed(Duration.zero);
      // Content can already switch (isVisible) while the window is away.
      expect(popup.isVisible.value, isTrue);
      expect(host.log, contains('frame'));
      expect(host.log, isNot(contains('show')));
      gate.complete();
      await opening;
      openWhenShown = host.visible;
      expect(openWhenShown, isTrue);
      expect(
        host.log,
        containsAllInOrder([
          'style',
          'conceal',
          'showInactive',
          'frame',
          'reveal',
        ]),
      );
    });

    test('a window that was showing is made invisible, not hidden', () async {
      final host = FakeHost(id: 402, visible: true);
      final popup = TrayPopup.withHost(host, config: quick);
      await popup.show();
      expect(host.log, containsAllInOrder(['capture', 'style', 'conceal']));
      expect(host.log, isNot(contains('hide')));
    });

    test('closing conceals, restores, draws, then reveals', () async {
      final host = FakeHost(id: 403, visible: true);
      final popup = TrayPopup.withHost(host, config: quick);
      await popup.show();
      host.log.clear();
      await popup.hide();
      expect(host.log, ['conceal', 'restore', 'frame', 'reveal']);
      expect(host.visible, isTrue);
    });

    test('a window that was hidden stays hidden after closing', () async {
      final host = FakeHost(id: 404);
      final popup = TrayPopup.withHost(host, config: quick);
      await popup.show();
      host.log.clear();
      await popup.hide();
      expect(host.log, isNot(contains('frame')));
      expect(host.log, containsAllInOrder(['hide', 'restore', 'reveal']));
      expect(host.visible, isFalse);
    });

    test('closing while it waits for the first frame never shows it', () async {
      final host = FakeHost(id: 405);
      final popup = TrayPopup.withHost(host, config: quick);
      final gate = host.frameGate = Completer<void>();
      final opening = popup.show();
      await Future<void>.delayed(Duration.zero);
      host.frameGate = null;
      await popup.hide();
      gate.complete();
      expect(await opening, isFalse);
      expect(host.visible, isFalse);
      expect(popup.isVisible.value, isFalse);
    });

    test(
      'opening again while it waits to be put back is the only one to reveal',
      () async {
        final host = FakeHost(id: 406, visible: true);
        final popup = TrayPopup.withHost(host, config: quick);
        await popup.show();
        host.log.clear();
        final gate = host.frameGate = Completer<void>();
        final closing = popup.hide();
        await Future<void>.delayed(Duration.zero);
        host.frameGate = null;
        await popup.show();
        gate.complete();
        await closing;
        expect(popup.isVisible.value, isTrue);
        // Only the new popup reveals the window, not the closing that lost.
        expect(host.log.where((e) => e == 'reveal'), hasLength(1));
      },
    );
  });
}
