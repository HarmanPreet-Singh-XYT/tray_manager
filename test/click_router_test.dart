import 'dart:ui';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tray_manager/popup.dart';
import 'package:tray_manager/src/popup/tray_binding.dart';

void main() {
  const icon = Rect.fromLTWH(1000, 0, 24, 24);
  final now = DateTime(2026, 12, 15, 12);
  final middle = TrayAction.run(() {});
  final withShift = TrayAction.run(() {});
  final withCmdAlt = TrayAction.run(() {});

  ClickRouter router() => ClickRouter(
    onMiddleClick: middle,
    modifierClicks: {
      {TrayModifier.shift}: withShift,
      {TrayModifier.meta, TrayModifier.alt}: withCmdAlt,
    },
  );

  TrayMouseEvent press(
    TrayMouseButton button, {
    Offset at = const Offset(1010, 10),
    Set<TrayModifier> modifiers = const {},
  }) => TrayMouseEvent(position: at, button: button, modifiers: modifiers);

  test('a middle press on the icon is the middle action', () {
    expect(router().press(press(TrayMouseButton.middle), icon, now), middle);
  });

  test('a middle press elsewhere is not', () {
    expect(
      router().press(
        press(TrayMouseButton.middle, at: const Offset(10, 10)),
        icon,
        now,
      ),
      isNull,
    );
  });

  test('a router with no middle action does not claim the press', () {
    expect(
      ClickRouter().press(press(TrayMouseButton.middle), icon, now),
      isNull,
    );
  });

  test('a shift-click picks the shift action for the click that follows', () {
    final r = router();
    r.press(
      press(TrayMouseButton.left, modifiers: {TrayModifier.shift}),
      icon,
      now,
    );
    expect(r.leftClick(now), withShift);
  });

  test('modifiers must match exactly, in any order', () {
    final r = router();
    r.press(
      press(
        TrayMouseButton.left,
        modifiers: {TrayModifier.alt, TrayModifier.meta},
      ),
      icon,
      now,
    );
    expect(r.leftClick(now), withCmdAlt);

    r.press(
      press(
        TrayMouseButton.left,
        modifiers: {TrayModifier.shift, TrayModifier.control},
      ),
      icon,
      now,
    );
    expect(r.leftClick(now), isNull);
  });

  test('a plain click is left to onClick', () {
    final r = router();
    r.press(press(TrayMouseButton.left), icon, now);
    expect(r.leftClick(now), isNull);
  });

  test('the press is used once', () {
    final r = router();
    r.press(
      press(TrayMouseButton.left, modifiers: {TrayModifier.shift}),
      icon,
      now,
    );
    expect(r.leftClick(now), withShift);
    expect(r.leftClick(now), isNull);
  });

  test('a stale press is dropped', () {
    final r = router();
    r.press(
      press(TrayMouseButton.left, modifiers: {TrayModifier.shift}),
      icon,
      now,
    );
    expect(r.leftClick(now.add(const Duration(seconds: 5))), isNull);
  });

  test('a clock that went backwards makes the press stale', () {
    final r = router();
    r.press(
      press(TrayMouseButton.left, modifiers: {TrayModifier.shift}),
      icon,
      now,
    );
    expect(r.leftClick(now.subtract(const Duration(hours: 1))), isNull);
  });

  test('a press away from the icon is not a click on it', () {
    final r = router();
    r.press(
      press(
        TrayMouseButton.left,
        at: const Offset(10, 10),
        modifiers: {TrayModifier.shift},
      ),
      icon,
      now,
    );
    expect(r.leftClick(now), isNull);
  });

  test('needsMonitor only when something uses it', () {
    expect(ClickRouter().needsMonitor, isFalse);
    expect(router().needsMonitor, isTrue);
  });

  test('TrayMouseEvent reads the native map', () {
    final event = TrayMouseEvent.fromMap({
      'x': 10,
      'y': 20.5,
      'button': 2,
      'modifiers': 1 | 8,
    });
    expect(event.position, const Offset(10, 20.5));
    expect(event.button, TrayMouseButton.middle);
    expect(event.modifiers, {TrayModifier.shift, TrayModifier.meta});
  });

  test('a native event without coordinates takes the cursor position', () {
    final event = TrayMouseEvent.fromMap({
      'button': 0,
      'modifiers': 0,
    }, cursor: () => const Offset(7, 8));
    expect(event.position, const Offset(7, 8));
    expect(event.button, TrayMouseButton.left);
  });

  group('DoubleClickGate', () {
    DoubleClickGate gate(Duration Function() now, {bool enabled = true}) =>
        DoubleClickGate(
          delay: const Duration(milliseconds: 300),
          settle: const Duration(milliseconds: 500),
          enabled: enabled,
          now: now,
        );

    test('holds a click back, then runs it', () {
      fakeAsync((async) {
        var runs = 0;
        gate(() => async.elapsed).click(() => runs++);
        async.elapse(const Duration(milliseconds: 299));
        expect(runs, 0);
        async.elapse(const Duration(milliseconds: 2));
        expect(runs, 1);
      });
    });

    test('a double click cancels the held click', () {
      fakeAsync((async) {
        var runs = 0;
        final g = gate(() => async.elapsed)..click(() => runs++);
        async.elapse(const Duration(milliseconds: 100));
        g.doubleClick();
        async.elapse(const Duration(seconds: 1));
        expect(runs, 0);
      });
    });

    test('a second click while one is held back is a double click', () {
      fakeAsync((async) {
        var runs = 0;
        final g = gate(() => async.elapsed);
        expect(g.click(() => runs++), isFalse);
        async.elapse(const Duration(milliseconds: 146));
        expect(g.click(() => runs++), isTrue);
        expect(g.isSettling, isTrue);
        async.elapse(const Duration(seconds: 1));
        expect(runs, 0);
      });
    });

    test('a second click after the first one ran is a click, not a pair', () {
      fakeAsync((async) {
        var runs = 0;
        final g = gate(() => async.elapsed);
        g.click(() => runs++);
        async.elapse(const Duration(milliseconds: 400));
        expect(runs, 1);
        expect(g.click(() => runs++), isFalse);
        async.elapse(const Duration(milliseconds: 400));
        expect(runs, 2);
      });
    });

    test('without a double click action two clicks are two clicks', () {
      fakeAsync((async) {
        var runs = 0;
        final g = gate(() => async.elapsed, enabled: false);
        expect(g.click(() => runs++), isFalse);
        expect(g.click(() => runs++), isFalse);
        expect(runs, 2);
      });
    });

    test('clicks just after a double click are settling', () {
      fakeAsync((async) {
        final g = gate(() => async.elapsed)..doubleClick();
        expect(g.isSettling, isTrue);
        async.elapse(const Duration(milliseconds: 501));
        expect(g.isSettling, isFalse);
      });
    });

    test('without a double click action nothing waits', () {
      fakeAsync((async) {
        var runs = 0;
        gate(() => async.elapsed, enabled: false).click(() => runs++);
        expect(runs, 1);
      });
    });

    test('dispose drops a held click', () {
      fakeAsync((async) {
        var runs = 0;
        gate(() => async.elapsed)
          ..click(() => runs++)
          ..dispose();
        async.elapse(const Duration(seconds: 1));
        expect(runs, 0);
      });
    });
  });
}
