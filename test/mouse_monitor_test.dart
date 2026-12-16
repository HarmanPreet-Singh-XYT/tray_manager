import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tray_manager/popup.dart';

void main() {
  const press = <String, Object?>{'button': 0, 'modifiers': 0};

  test('a press without a position is placed where the cursor is', () {
    final event = TrayMouseMonitor.decode(
      press,
      cursor: () => const Offset(7, 9),
    );
    expect(event?.position, const Offset(7, 9));
  });

  test('a press that carries its position does not read the cursor', () {
    final event = TrayMouseMonitor.decode(<String, Object?>{
      ...press,
      'x': 12.0,
      'y': 34.0,
    }, cursor: () => throw StateError('not needed'));
    expect(event?.position, const Offset(12, 34));
  });

  test('a press whose cursor cannot be read is dropped, not placed at 0,0', () {
    final event = TrayMouseMonitor.decode(
      press,
      cursor: () => throw StateError('no cursor'),
    );
    expect(event, isNull);
  });

  test('something that is not a press is ignored', () {
    expect(TrayMouseMonitor.decode('nope'), isNull);
    expect(TrayMouseMonitor.decode(null), isNull);
  });

  test('on Linux there is no monitor: the stream is empty and does not fail', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    // A fresh instance state is not available (it is a singleton), so check the
    // stream a listener would get on a platform without the native part.
    final events = await TrayMouseMonitor.instance.events.toList();
    expect(events, isEmpty);
  });
}
