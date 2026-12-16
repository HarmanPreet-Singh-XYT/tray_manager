import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tray_manager/popup.dart';

import 'fake_host.dart';

void main() {
  int ids = 500;

  Widget app(Widget child) =>
      Directionality(textDirection: TextDirection.ltr, child: child);

  testWidgets('shows the child while closed and the popup content while open', (
    tester,
  ) async {
    final host = FakeHost(id: ++ids);
    final popup = TrayPopup.withHost(
      host,
      config: const TrayPopupConfig(blurGrace: Duration.zero),
    );
    await tester.pumpWidget(
      app(
        TrayPopupView(
          popup: popup,
          popupBuilder: (_) => const Text('panel'),
          child: const Text('main'),
        ),
      ),
    );
    expect(find.text('main'), findsOneWidget);
    expect(find.text('panel'), findsNothing);

    await tester.runAsync(popup.show);
    await tester.pump();
    expect(find.text('panel'), findsOneWidget);
    expect(find.text('main'), findsNothing);

    await tester.runAsync(popup.hide);
    await tester.pump();
    expect(find.text('main'), findsOneWidget);
  });

  testWidgets('the content is in place before the window is revealed', (
    tester,
  ) async {
    final host = FakeHost(id: ++ids);
    final popup = TrayPopup.withHost(host);
    final seenAtReveal = <bool>[];
    await tester.pumpWidget(
      app(
        TrayPopupView(
          popup: popup,
          popupBuilder: (_) => const Text('panel'),
          child: const Text('main'),
        ),
      ),
    );
    // isVisible flips before the window shows, which is what the view follows.
    popup.isVisible.addListener(
      () => seenAtReveal.add(host.log.contains('reveal')),
    );
    await tester.runAsync(popup.show);
    expect(seenAtReveal.first, isFalse);
  });

  testWidgets('TrayPopupScope gives the content its popup', (tester) async {
    final host = FakeHost(id: ++ids);
    final popup = TrayPopup.withHost(host);
    TrayPopup? seen;
    await tester.pumpWidget(
      app(
        TrayPopupView(
          popup: popup,
          popupBuilder: (context) {
            seen = TrayPopupScope.of(context);
            return const SizedBox();
          },
          child: const SizedBox(),
        ),
      ),
    );
    await tester.runAsync(popup.show);
    await tester.pump();
    expect(seen, same(popup));
  });

  testWidgets('Escape closes the popup, unless turned off', (tester) async {
    final host = FakeHost(id: ++ids);
    final popup = TrayPopup.withHost(host);
    await tester.pumpWidget(
      app(
        TrayPopupView(
          popup: popup,
          popupBuilder: (_) => const Text('panel'),
          child: const SizedBox(),
        ),
      ),
    );
    await tester.runAsync(popup.show);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    expect(popup.isVisible.value, isFalse);
  });

  group('sizing', () {
    Future<FakeHost> open(
      WidgetTester tester,
      TrayPopupConfig config,
      Widget content,
    ) async {
      final host = FakeHost(id: ++ids);
      final popup = TrayPopup.withHost(host, config: config);
      await tester.pumpWidget(
        app(
          TrayPopupView(
            popup: popup,
            popupBuilder: (_) => content,
            child: const SizedBox(),
          ),
        ),
      );
      await tester.runAsync(popup.show);
      await tester.pump();
      await tester.pump();
      return host;
    }

    testWidgets('content sizing makes the window the size of the content', (
      tester,
    ) async {
      final host = await open(
        tester,
        const TrayPopupConfig(sizing: TrayPopupSizing.content),
        const SizedBox(width: 200, height: 120),
      );
      expect(host.frame, const Size(200, 120));
    });

    testWidgets('it follows the content as it changes', (tester) async {
      final host = FakeHost(id: ++ids);
      final popup = TrayPopup.withHost(
        host,
        config: const TrayPopupConfig(sizing: TrayPopupSizing.content),
      );
      final height = ValueNotifier<double>(100);
      await tester.pumpWidget(
        app(
          TrayPopupView(
            popup: popup,
            popupBuilder: (_) => ValueListenableBuilder<double>(
              valueListenable: height,
              builder: (_, h, _) => SizedBox(width: 150, height: h),
            ),
            child: const SizedBox(),
          ),
        ),
      );
      await tester.runAsync(popup.show);
      await tester.pump();
      await tester.pump();
      expect(host.frame, const Size(150, 100));
      height.value = 260;
      await tester.pump();
      await tester.pump();
      expect(host.frame, const Size(150, 260));
    });

    testWidgets('it stays between minSize and maxSize', (tester) async {
      const config = TrayPopupConfig(
        sizing: TrayPopupSizing.content,
        minSize: Size(100, 100),
        maxSize: Size(300, 300),
      );
      final small = await open(
        tester,
        config,
        const SizedBox(width: 20, height: 20),
      );
      expect(small.frame, const Size(100, 100));
      final big = await open(
        tester,
        config,
        const SizedBox(width: 900, height: 900),
      );
      expect(big.frame, const Size(300, 300));
    });

    testWidgets('fixed sizing keeps the configured size', (tester) async {
      final host = await open(
        tester,
        const TrayPopupConfig(size: Size(320, 360)),
        const SizedBox(width: 50, height: 50),
      );
      expect(host.frame, const Size(320, 360));
    });

    testWidgets('a size measured during opening gets one more frame', (
      tester,
    ) async {
      final host = FakeHost(id: ++ids);
      final popup = TrayPopup.withHost(
        host,
        config: const TrayPopupConfig(sizing: TrayPopupSizing.content),
      );
      await tester.pumpWidget(
        app(
          TrayPopupView(
            popup: popup,
            popupBuilder: (_) => const SizedBox(width: 210, height: 90),
            child: const SizedBox(),
          ),
        ),
      );
      // The first frame is drawn only when the test says so.
      final firstFrame = host.frameGate = Completer<void>();
      late Future<bool> opening;
      await tester.runAsync(() async {
        opening = popup.show();
        await Future<void>.delayed(Duration.zero);
      });
      await tester.pump(); // builds the content, which is measured
      await tester.pump(); // the post-frame callback has resized the window
      expect(host.frame, const Size(210, 90));
      host.frameGate = null;
      firstFrame.complete();
      await tester.runAsync(() => opening);
      expect(host.log.where((e) => e == 'frame'), hasLength(2));
      expect(host.log, containsAllInOrder(['frame', 'frame', 'reveal']));
    });
  });

  group('the main UI while the popup is open', () {
    // A child with state that would be lost if it were rebuilt.
    final created = <int>[];
    Widget counter() => _Counter(onCreate: () => created.add(created.length));

    Future<TrayPopup> pump(
      WidgetTester tester, {
      bool maintainState = true,
    }) async {
      created.clear();
      final popup = TrayPopup.withHost(FakeHost(id: ++ids));
      await tester.pumpWidget(
        app(
          TrayPopupView(
            popup: popup,
            maintainState: maintainState,
            popupBuilder: (_) => const Text('panel'),
            child: counter(),
          ),
        ),
      );
      return popup;
    }

    testWidgets('keeps its state by default', (tester) async {
      final popup = await pump(tester);
      await tester.tap(find.byType(_Counter));
      await tester.pump();
      expect(find.text('count 1'), findsOneWidget);

      await tester.runAsync(popup.show);
      await tester.pump();
      expect(find.text('panel'), findsOneWidget);
      // Still there, unseen: not hit-testable, not painted.
      expect(find.text('count 1', skipOffstage: true), findsNothing);
      expect(find.text('count 1', skipOffstage: false), findsOneWidget);

      await tester.runAsync(popup.hide);
      await tester.pump();
      expect(find.text('count 1'), findsOneWidget);
      expect(created, hasLength(1));
    });

    testWidgets('is rebuilt with maintainState: false', (tester) async {
      final popup = await pump(tester, maintainState: false);
      await tester.tap(find.byType(_Counter));
      await tester.pump();
      await tester.runAsync(popup.show);
      await tester.pump();
      await tester.runAsync(popup.hide);
      await tester.pump();
      expect(find.text('count 0'), findsOneWidget);
      expect(created, hasLength(2));
    });

    testWidgets('does not take taps while the popup is open', (tester) async {
      final popup = await pump(tester);
      await tester.runAsync(popup.show);
      await tester.pump();
      await tester.tapAt(const Offset(10, 10));
      await tester.runAsync(popup.hide);
      await tester.pump();
      expect(find.text('count 0'), findsOneWidget);
    });

    testWidgets('is laid out at the size it had, not the popup\'s', (
      tester,
    ) async {
      final popup = TrayPopup.withHost(FakeHost(id: ++ids));
      Size? seen;
      await tester.pumpWidget(
        app(
          TrayPopupView(
            popup: popup,
            popupBuilder: (_) => const SizedBox(width: 50, height: 50),
            child: LayoutBuilder(
              builder: (_, constraints) {
                seen = constraints.biggest;
                return const SizedBox.expand();
              },
            ),
          ),
        ),
      );
      final normal = seen;
      await tester.binding.setSurfaceSize(const Size(200, 150));
      await tester.runAsync(popup.show);
      await tester.pump();
      expect(seen, normal);
      await tester.binding.setSurfaceSize(null);
    });
  });
}

class _Counter extends StatefulWidget {
  const _Counter({required this.onCreate});

  final VoidCallback onCreate;

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int count = 0;

  @override
  void initState() {
    super.initState();
    widget.onCreate();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () => setState(() => count++),
    child: Center(child: Text('count $count')),
  );
}
