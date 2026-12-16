import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:tray_manager/popup.dart';
import 'package:tray_manager/src/popup/tray_binding.dart' show isCursorOver;

void main() {
  const size = Size(300, 400);
  // A 1920x1080 display with a 24px menu bar on top.
  const topBar = Rect.fromLTRB(0, 24, 1920, 1080);
  // The same display with a 40px taskbar at the bottom.
  const bottomBar = Rect.fromLTRB(0, 0, 1920, 1040);

  group('resolvePopupDirection', () {
    test('opens below an icon in a top bar and above one in a bottom bar', () {
      expect(
        resolvePopupDirection(const Rect.fromLTWH(1700, 0, 24, 24), topBar),
        TrayPopupDirection.below,
      );
      expect(
        resolvePopupDirection(
          const Rect.fromLTWH(1700, 1040, 24, 40),
          bottomBar,
        ),
        TrayPopupDirection.above,
      );
    });

    test('opens beside an icon in a side bar', () {
      const leftBar = Rect.fromLTRB(60, 0, 1920, 1080);
      const rightBar = Rect.fromLTRB(0, 0, 1860, 1080);
      expect(
        resolvePopupDirection(const Rect.fromLTWH(0, 900, 60, 24), leftBar),
        TrayPopupDirection.right,
      );
      expect(
        resolvePopupDirection(const Rect.fromLTWH(1860, 900, 60, 24), rightBar),
        TrayPopupDirection.left,
      );
    });
  });

  group('computePopupPosition', () {
    test('centers below the icon with the gap', () {
      final position = computePopupPosition(
        anchor: const Rect.fromLTWH(1000, 0, 24, 24),
        size: size,
        workArea: topBar,
        offset: const Offset(0, 6),
      );
      expect(position, const Offset(1012 - 150, 30));
    });

    test('opens above a taskbar icon, its bottom edge a gap over the icon', () {
      final position = computePopupPosition(
        anchor: const Rect.fromLTWH(1000, 1040, 24, 40),
        size: size,
        workArea: bottomBar,
        offset: const Offset(0, 6),
      );
      expect(position.dy + size.height, 1040 - 6);
    });

    test('aligns to the start and end edges of the icon', () {
      const anchor = Rect.fromLTWH(1000, 0, 24, 24);
      expect(
        computePopupPosition(
          anchor: anchor,
          size: size,
          workArea: topBar,
          alignment: TrayPopupAlignment.start,
          offset: Offset.zero,
        ).dx,
        1000,
      );
      expect(
        computePopupPosition(
          anchor: anchor,
          size: size,
          workArea: topBar,
          alignment: TrayPopupAlignment.end,
          offset: Offset.zero,
        ).dx,
        1024 - 300,
      );
    });

    test('slides along the edge by offset.dx', () {
      final position = computePopupPosition(
        anchor: const Rect.fromLTWH(1000, 0, 24, 24),
        size: size,
        workArea: topBar,
        offset: const Offset(10, 0),
      );
      expect(position.dx, 1012 - 150 + 10);
    });

    test('is kept inside the work area by the margin', () {
      final right = computePopupPosition(
        anchor: const Rect.fromLTWH(1900, 0, 20, 24),
        size: size,
        workArea: topBar,
        margin: 8,
      );
      expect(right.dx, 1920 - 8 - 300);

      final left = computePopupPosition(
        anchor: const Rect.fromLTWH(0, 0, 20, 24),
        size: size,
        workArea: topBar,
        margin: 8,
      );
      expect(left.dx, 8);
    });

    test('a zero-size anchor, like the cursor, works', () {
      final position = computePopupPosition(
        anchor: const Rect.fromLTWH(500, 500, 0, 0),
        size: size,
        workArea: topBar,
        direction: TrayPopupDirection.above,
        offset: Offset.zero,
      );
      expect(position, const Offset(350, 100));
    });

    test('a popup larger than the area lines up with its top-left corner', () {
      final position = computePopupPosition(
        anchor: const Rect.fromLTWH(1000, 0, 24, 24),
        size: const Size(3000, 3000),
        workArea: topBar,
        margin: 8,
      );
      expect(position, const Offset(8, 24));
    });

    test('beside a side bar, centers vertically on the icon', () {
      final position = computePopupPosition(
        anchor: const Rect.fromLTWH(0, 500, 60, 24),
        size: size,
        workArea: const Rect.fromLTRB(60, 0, 1920, 1080),
        offset: const Offset(0, 6),
      );
      expect(position, const Offset(66, 512 - 200));
    });
  });

  group('isCursorOver', () {
    const icon = Rect.fromLTWH(100, 0, 24, 24);

    test('is true on the icon and false off it', () {
      expect(isCursorOver(icon, 110, 10), isTrue);
      expect(isCursorOver(icon, 99, 10), isFalse);
      expect(isCursorOver(icon, 110, 30), isFalse);
    });

    test('an icon without known bounds is never hovered', () {
      expect(isCursorOver(Rect.zero, 0, 0), isFalse);
    });
  });

  group('TrayPopupConfig', () {
    test('defaults make a plain popover', () {
      const config = TrayPopupConfig();
      expect(config.frameless, isTrue);
      expect(config.alwaysOnTop, isTrue);
      expect(config.showInTaskbar, isFalse);
      expect(config.hideOnBlur, isTrue);
      expect(config.direction, TrayPopupDirection.auto);
      expect(config.anchor, TrayPopupAnchor.trayIcon);
    });

    test('copyWith changes only what it is given', () {
      const config = TrayPopupConfig(size: Size(100, 100), hideOnBlur: false);
      final copy = config.copyWith(alwaysOnTop: false);
      expect(copy.alwaysOnTop, isFalse);
      expect(copy.size, const Size(100, 100));
      expect(copy.hideOnBlur, isFalse);
    });
  });

  group('a Windows taskbar on any edge', () {
    // A 1920x1080 display. The work area is what the taskbar leaves; an icon
    // sits inside the taskbar, so outside the work area.
    const frame = Rect.fromLTWH(0, 0, 1920, 1080);
    const icon = Size(24, 24);

    Offset place(Rect anchor, Rect workArea, {Rect? displayFrame}) =>
        computePopupPosition(
          anchor: anchor,
          size: size,
          workArea: workArea,
          offset: const Offset(0, 6),
          frame: displayFrame,
        );

    test('bottom: above the icon, clear of the taskbar', () {
      const work = Rect.fromLTRB(0, 0, 1920, 1032);
      final at = place(const Rect.fromLTWH(1700, 1044, 24, 24), work);
      expect(at.dy + size.height, lessThanOrEqualTo(1032));
      // 6 above the icon would reach into the taskbar (it starts at 1032), so
      // the popup ends where the taskbar starts.
      expect(at.dy, 1032 - 400);
    });

    test('top: below the icon, clear of the taskbar', () {
      const work = Rect.fromLTRB(0, 48, 1920, 1080);
      final at = place(const Rect.fromLTWH(1700, 12, 24, 24), work);
      expect(at.dy, greaterThanOrEqualTo(48));
    });

    test('left: to the right of the icon, clear of the taskbar', () {
      const work = Rect.fromLTRB(64, 0, 1920, 1080);
      final at = place(const Rect.fromLTWH(20, 1000, 24, 24), work);
      expect(at.dx, greaterThanOrEqualTo(64));
      // Centered on the icon vertically, pushed up to stay on the display.
      expect(at.dy + size.height, lessThanOrEqualTo(1080));
    });

    test('right: to the left of the icon, clear of the taskbar', () {
      const work = Rect.fromLTRB(0, 0, 1856, 1080);
      final at = place(const Rect.fromLTWH(1876, 1000, 24, 24), work);
      expect(at.dx + size.width, lessThanOrEqualTo(1856));
    });

    test('a primary display that is not at the origin', () {
      // Two displays side by side; the primary is the right one.
      const work = Rect.fromLTRB(1920, 0, 3840, 1032);
      final at = place(const Rect.fromLTWH(3620, 1044, 24, 24), work);
      expect(at.dx, greaterThanOrEqualTo(1920));
      expect(at.dx + size.width, lessThanOrEqualTo(3840));
      expect(at.dy + size.height, lessThanOrEqualTo(1032));
    });

    group(
      'a taskbar that hides itself (the work area is the whole display)',
      () {
        // While the taskbar is shown the icon is inside the display, so it is
        // inside the work area too; only the display's edge says where the bar is.
        test('bottom', () {
          expect(
            resolvePopupDirection(
              const Rect.fromLTWH(1700, 1044, 24, 24),
              frame,
              frame: frame,
            ),
            TrayPopupDirection.above,
          );
        });

        test('top', () {
          expect(
            resolvePopupDirection(
              const Rect.fromLTWH(1700, 12, 24, 24),
              frame,
              frame: frame,
            ),
            TrayPopupDirection.below,
          );
        });

        test('left: beside the icon, not above it', () {
          expect(
            resolvePopupDirection(
              const Rect.fromLTWH(20, 960, 24, 24),
              frame,
              frame: frame,
            ),
            TrayPopupDirection.right,
          );
        });

        test('right: beside the icon, not above it', () {
          expect(
            resolvePopupDirection(
              Rect.fromLTWH(1876, 960, icon.width, icon.height),
              frame,
              frame: frame,
            ),
            TrayPopupDirection.left,
          );
        });

        test('a cursor anchor in the middle of the screen is unaffected', () {
          expect(
            resolvePopupDirection(
              const Rect.fromLTWH(960, 300, 0, 0),
              frame,
              frame: frame,
            ),
            TrayPopupDirection.below,
          );
        });

        test(
          'a cursor anchor near the left edge is not taken for a taskbar',
          () {
            expect(
              resolvePopupDirection(
                const Rect.fromLTWH(30, 300, 0, 0),
                frame,
                frame: frame,
              ),
              TrayPopupDirection.below,
            );
          },
        );

        test('without the display frame nothing changes', () {
          expect(
            resolvePopupDirection(const Rect.fromLTWH(20, 960, 24, 24), frame),
            TrayPopupDirection.above,
          );
        });
      },
    );
  });
}
