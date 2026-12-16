import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart' show FlutterError, FlutterErrorDetails;
import 'package:flutter_test/flutter_test.dart';
import 'package:tray_manager/popup.dart';

import 'fake_host.dart';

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

  group('hideWindow at startup', () {
    const settle = Duration(milliseconds: 300);
    const tick = Duration(milliseconds: 120);

    test('hides the window again when the embedder shows it later', () async {
      final host = FakeHost(id: 410, visible: true);
      final popup = TrayPopup.withHost(host, config: quick);
      popup.hideWindow(settle: settle);
      expect(host.visible, isFalse);
      host.visible = true; // the runner shows it after the first frame
      await Future<void>.delayed(tick);
      expect(host.visible, isFalse);
      await popup.dispose();
    });

    test('leaves a window the app showed on purpose', () async {
      final host = FakeHost(id: 411, visible: true);
      final popup = TrayPopup.withHost(host, config: quick);
      popup.hideWindow(settle: settle);
      await popup.showWindow();
      await Future<void>.delayed(tick);
      expect(host.visible, isTrue);
      await popup.dispose();
    });

    test('stops watching after the settle time', () async {
      final host = FakeHost(id: 412, visible: true);
      final popup = TrayPopup.withHost(host, config: quick);
      popup.hideWindow(settle: const Duration(milliseconds: 100));
      await Future<void>.delayed(const Duration(milliseconds: 250));
      host.visible = true;
      await Future<void>.delayed(tick);
      expect(host.visible, isTrue);
      await popup.dispose();
    });

    test('a zero settle hides once and does not watch', () async {
      final host = FakeHost(id: 413, visible: true);
      final popup = TrayPopup.withHost(host, config: quick);
      popup.hideWindow(settle: Duration.zero);
      host.visible = true;
      await Future<void>.delayed(tick);
      expect(host.visible, isTrue);
      await popup.dispose();
    });
  });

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

    test(
      'a click held back for a double click is judged from the click',
      () async {
        final host = FakeHost();
        final popup = TrayPopup.withHost(
          host,
          config: quick.copyWith(
            reopenGuard: const Duration(milliseconds: 150),
          ),
        );
        await popup.show();
        host.blur();
        // The click came right after the blur but ran 300 ms later.
        await Future<void>.delayed(const Duration(milliseconds: 300));
        await popup.toggle(clickedAgo: const Duration(milliseconds: 280));
        expect(popup.isVisible.value, isFalse);
      },
    );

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

  test(
    'a menu popup of its own size replaces the main popup and back',
    () async {
      final host = FakeHost(id: 8, visible: true);
      final main = TrayPopup.withHost(
        host,
        config: quick.copyWith(size: const Size(320, 420)),
      );
      final menu = TrayPopup.withHost(
        host,
        config: quick.copyWith(
          size: const Size(180, 200),
          alignment: TrayPopupAlignment.end,
        ),
      );
      await main.show();
      expect(host.frame, const Size(320, 420));
      await menu.show();
      expect(main.isVisible.value, isFalse);
      expect(menu.isVisible.value, isTrue);
      expect(host.frame, const Size(180, 200));
      await main.show();
      expect(menu.isVisible.value, isFalse);
      expect(host.frame, const Size(320, 420));
      await main.hide();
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

    test('is on by default, and can be turned off', () async {
      final host = FakeHost();
      final popup = TrayPopup.withHost(host, config: quick);
      await popup.show();
      host.mouse.add(press(const Offset(10, 900)));
      expect(popup.isVisible.value, isFalse);

      final offHost = FakeHost();
      final off = TrayPopup.withHost(
        offHost,
        config: quick.copyWith(hideOnClickOutside: false),
      );
      await off.show();
      offHost.mouse.add(press(const Offset(10, 900)));
      expect(off.isVisible.value, isTrue);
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
      'dispose lets go of the host even if the window cannot be restored',
      () async {
        final host = FakeHost(id: 302);
        final popup = TrayPopup.withHost(host, config: quick);
        await popup.show();
        host.failRestore = true;
        await expectLater(popup.dispose(), throwsA(isA<StateError>()));
        expect(host.log, contains('dispose'));
      },
    );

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

  group('while opening', () {
    test('a blur before the first frame does not close the popup', () async {
      final host = FakeHost(id: 601);
      final popup = TrayPopup.withHost(host, config: quick);
      final gate = host.frameGate = Completer<void>();
      final opening = popup.show();
      await Future<void>.delayed(Duration.zero);
      host.blur();
      expect(popup.isVisible.value, isTrue);
      host.frameGate = null;
      gate.complete();
      expect(await opening, isTrue);
      expect(popup.isVisible.value, isTrue);
    });

    test('a press outside before the first frame does not close it', () async {
      final host = FakeHost(id: 602);
      final popup = TrayPopup.withHost(
        host,
        config: quick.copyWith(hideOnClickOutside: true),
      );
      final gate = host.frameGate = Completer<void>();
      final opening = popup.show();
      await Future<void>.delayed(Duration.zero);
      host.mouse.add(
        const TrayMouseEvent(
          position: Offset(5, 900),
          button: TrayMouseButton.left,
          modifiers: <TrayModifier>{},
        ),
      );
      expect(popup.isVisible.value, isTrue);
      host.frameGate = null;
      gate.complete();
      await opening;
    });

    test('a second show waits for the first instead of activating', () async {
      final host = FakeHost(id: 603);
      final popup = TrayPopup.withHost(host, config: quick);
      final gate = host.frameGate = Completer<void>();
      final first = popup.show();
      await Future<void>.delayed(Duration.zero);
      expect(await popup.show(), isTrue);
      expect(host.log, isNot(contains('show')));
      expect(host.log, isNot(contains('focus')));
      host.frameGate = null;
      gate.complete();
      await first;
      expect(host.log, containsAllInOrder(['reveal', 'show', 'focus']));
    });

    test('a failure while opening leaves nothing invisible behind', () async {
      final host = FakeHost(id: 604)..failStyle = true;
      final popup = TrayPopup.withHost(host, config: quick);
      await expectLater(popup.show(), throwsStateError);
      expect(popup.isVisible.value, isFalse);
      expect(host.log, contains('reveal'));
      // And it can be used again.
      host.failStyle = false;
      expect(await popup.show(), isTrue);
    });
  });

  group('sizes', () {
    const content = TrayPopupConfig(
      sizing: TrayPopupSizing.content,
      blurGrace: Duration.zero,
      minSize: Size(100, 100),
      maxSize: Size(9999, 9999),
    );

    test('a size of nothing, or not a number, is ignored', () async {
      final host = FakeHost(id: 611);
      final popup = TrayPopup.withHost(host, config: content);
      await popup.show();
      host.log.clear();
      popup.resize(Size.zero);
      popup.resize(const Size(double.infinity, 50));
      popup.resize(const Size(double.nan, 50));
      popup.resize(const Size(-5, 50));
      expect(host.log, isEmpty);
    });

    test('a minSize bigger than maxSize does not throw', () async {
      final host = FakeHost(id: 612);
      final popup = TrayPopup.withHost(
        host,
        config: content.copyWith(
          minSize: const Size(500, 500),
          maxSize: const Size(200, 200),
        ),
      );
      await popup.show();
      popup.resize(const Size(300, 300));
      expect(host.frame, const Size(500, 500));
    });

    test('content bigger than the display is kept inside it', () async {
      final host = FakeHost(id: 613);
      final popup = TrayPopup.withHost(host, config: content);
      await popup.show();
      popup.resize(const Size(5000, 5000));
      // The display's work area is 1920 x 1056; the margin is 8 on each side.
      expect(host.frame, const Size(1904, 1040));
    });

    test('a fixed size is not clamped by min and max', () async {
      final host = FakeHost(id: 614);
      final popup = TrayPopup.withHost(
        host,
        config: const TrayPopupConfig(
          maxSize: Size(50, 50),
          blurGrace: Duration.zero,
        ),
      );
      await popup.show();
      popup.resize(const Size(400, 300));
      expect(host.frame, const Size(400, 300));
    });
  });

  group('resizing from inside a frame', () {
    test('the window follows after the frame, not during it', () async {
      final host = FakeHost(id: 621);
      final popup = TrayPopup.withHost(
        host,
        config: const TrayPopupConfig(
          sizing: TrayPopupSizing.content,
          blurGrace: Duration.zero,
        ),
      );
      await popup.show();
      host.log.clear();
      host.inFrame = true;
      popup.resize(const Size(222, 111));
      expect(host.log, isEmpty);
      host.inFrame = false;
      await Future<void>.delayed(Duration.zero);
      expect(host.log, contains('size 222x111'));
    });

    test(
      'a size reported during the first frame is applied before reveal',
      () async {
        final host = FakeHost(id: 622);
        final popup = TrayPopup.withHost(
          host,
          config: const TrayPopupConfig(
            sizing: TrayPopupSizing.content,
            blurGrace: Duration.zero,
          ),
        );
        final gate = host.frameGate = Completer<void>();
        final opening = popup.show();
        await Future<void>.delayed(Duration.zero);
        host.inFrame = true;
        popup.resize(const Size(240, 130));
        host.inFrame = false;
        host.frameGate = null;
        gate.complete();
        await opening;
        expect(
          host.log,
          containsAllInOrder(['size 240x130', 'frame', 'reveal']),
        );
        expect(host.frame, const Size(240, 130));
      },
    );
  });
}
