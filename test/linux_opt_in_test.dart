import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tray_manager/popup.dart';

import 'fake_host.dart';

void main() {
  const quick = TrayPopupConfig(size: Size(300, 400), blurGrace: Duration.zero);

  void onLinux() {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      TrayPopup.enableOnLinux = false;
    });
  }

  test('popups are on everywhere except Linux, where they are opt-in', () {
    expect(TrayPopup.isEnabled, isTrue);
    for (final platform in [
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.android,
    ]) {
      debugDefaultTargetPlatformOverride = platform;
      expect(TrayPopup.isEnabled, isTrue, reason: '$platform');
    }
    onLinux();
    expect(TrayPopup.isEnabled, isFalse);
    TrayPopup.enableOnLinux = true;
    expect(TrayPopup.isEnabled, isTrue);
  });

  test('on Linux, show does nothing and leaves the window alone', () async {
    onLinux();
    final host = FakeHost(visible: true);
    final popup = TrayPopup.withHost(host, config: quick);
    expect(await popup.show(), isFalse);
    expect(await popup.toggle().then((_) => popup.isVisible.value), isFalse);
    expect(popup.isVisible.value, isFalse);
    expect(host.log, isEmpty);
    expect(host.styled, isFalse);
    expect(host.visible, isTrue);
  });

  test(
    'on Linux, hideWindow keeps the window: it is the app\'s only UI',
    () async {
      onLinux();
      final host = FakeHost(visible: true);
      final popup = TrayPopup.withHost(host, config: quick);
      popup.hideWindow();
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(host.visible, isTrue);
      expect(host.log, isEmpty);
    },
  );

  test('on Linux, showWindow still brings the normal window up', () async {
    onLinux();
    final host = FakeHost(minimized: true);
    final popup = TrayPopup.withHost(host, config: quick);
    await popup.showWindow();
    expect(host.visible, isTrue);
    expect(host.minimized, isFalse);
  });

  test('on Linux, enableOnLinux turns popups on', () async {
    onLinux();
    TrayPopup.enableOnLinux = true;
    final host = FakeHost();
    final popup = TrayPopup.withHost(host, config: quick);
    expect(await popup.show(), isTrue);
    expect(host.styled, isTrue);
    await popup.hide();
    expect(host.styled, isFalse);
  });

  test(
    'on Linux, enableOnLinux makes hideWindow hide the startup window',
    () async {
      onLinux();
      TrayPopup.enableOnLinux = true;
      final host = FakeHost(visible: true);
      final popup = TrayPopup.withHost(host, config: quick);
      popup.hideWindow(settle: Duration.zero);
      expect(host.visible, isFalse);
    },
  );
}
