// A tray popup: click the tray icon and a custom Flutter panel opens under it.
//
//   flutter run -t lib/popup_main.dart
//
// The app's only window is the popup. It starts hidden; TrayPopup moves it next
// to the icon, shows it, and hides it again when it loses focus.

import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart' hide Image;
import 'package:tray_manager/popup.dart';
import 'package:tray_manager/tray_manager.dart';

void main() {
  // Popups are off on Linux unless the app opts in (see TrayPopup.enableOnLinux):
  //   flutter run -d linux -t popup_main.dart --dart-define=LINUX_POPUP=true
  TrayPopup.enableOnLinux = const bool.fromEnvironment('LINUX_POPUP');
  if (Platform.isLinux && !TrayPopup.enableOnLinux) {
    debugPrint(
      'Popups are off on Linux. Run with --dart-define=LINUX_POPUP=true to try '
      'them (an Xorg session is the safest; see the README).',
    );
  }
  runApp(const PopupExampleApp());
}

class PopupExampleApp extends StatefulWidget {
  const PopupExampleApp({super.key});

  @override
  State<PopupExampleApp> createState() => _PopupExampleAppState();
}

class _PopupExampleAppState extends State<PopupExampleApp> {
  late final TrayIcon _trayIcon;
  late final TrayPopup _popup;
  late final TrayBinding _binding;
  StreamSubscription<TrayMouseEvent>? _mouseLog;
  Image? _icon;

  @override
  void initState() {
    super.initState();
    _trayIcon = TrayIcon.create()!;
    _icon = ImageAsset.fromAsset('images/tray_icon.png');
    _trayIcon
      ..icon = _icon
      ..isIconTemplate = Platform.isMacOS
      ..setTooltip('tray_manager popup')
      ..setVisible(true);

    _popup = TrayPopup(
      trayIcon: _trayIcon,
      config: const TrayPopupConfig(
        size: Size(320, 360),
        backgroundColor: Color(0x00000000),
      ),
    );
    _binding = TrayBinding(
      trayIcon: _trayIcon,
      popup: _popup,
      onClick: TrayAction.togglePopup,
      // The system tray API does not report the middle button; the mouse
      // monitor does.
      onMiddleClick: TrayAction.togglePopup,
      // A double click opens the full window; the single click before it waits
      // a moment (doubleClickDelay) so the popup does not flash open first.
      onDoubleClick: TrayAction.showWindow,
    );
    // `--dart-define=LOG_MOUSE=true` prints every mouse press the monitor sees.
    if (const bool.fromEnvironment('LOG_MOUSE')) {
      _mouseLog = TrayMouseMonitor.instance.events.listen(
        (event) => debugPrint('mouse $event'),
      );
    }

    // The window is created visible; put it away until the icon is clicked.
    // hideWindow keeps it hidden if the embedder shows it after the first frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _popup.hideWindow();
      // `--dart-define=AUTO_SHOW=true` opens the popup once, for screenshots.
      if (const bool.fromEnvironment('AUTO_SHOW')) {
        Future<void>.delayed(const Duration(seconds: 1), _popup.show);
      }
    });
  }

  @override
  void dispose() {
    _mouseLog?.cancel();
    _binding.dispose();
    _popup.dispose();
    _icon?.dispose();
    _trayIcon.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return WidgetsApp(
      color: const Color(0xFF1B1B1F),
      debugShowCheckedModeBanner: false,
      // The popup's panel while the popup is open, the app's own page otherwise
      // (shown when the window is opened with a double click or "Open app").
      builder: (context, _) => TrayPopupView(
        popup: _popup,
        popupBuilder: (_) => VpnPanel(
          onOpen: () =>
              _popup.promoteToWindow(placement: TrayWindowPlacement.center),
          onQuit: () => exit(0),
        ),
        child: const MainPage(),
      ),
    );
  }
}

/// The app's normal window.
class MainPage extends StatelessWidget {
  const MainPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: Color(0xFF1B1B1F),
      child: Center(
        child: Text(
          'VPN app window\nClick the tray icon for the popup.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Color(0xFFEDEDF0), fontSize: 14),
        ),
      ),
    );
  }
}

class VpnPanel extends StatefulWidget {
  const VpnPanel({super.key, required this.onOpen, required this.onQuit});

  final VoidCallback onOpen;
  final VoidCallback onQuit;

  @override
  State<VpnPanel> createState() => _VpnPanelState();
}

class _VpnPanelState extends State<VpnPanel> {
  bool _connected = true;
  bool _killSwitch = false;
  bool _autoConnect = true;

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFF00B8D4);
    return Container(
      margin: const EdgeInsets.all(8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF1B1B1F),
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 12)],
      ),
      child: DefaultTextStyle(
        style: const TextStyle(color: Color(0xFFEDEDF0), fontSize: 13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _stat('00:00:06', 'Connection time'),
                _stat('146.70.175.92', 'VPN IP address', end: true),
              ],
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF26262B),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Netherlands',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const Text(
                    'Amsterdam',
                    style: TextStyle(color: Color(0xFF9A9AA3), fontSize: 11),
                  ),
                  const SizedBox(height: 10),
                  _Button(
                    label: _connected ? 'Disconnect' : 'Connect',
                    color: accent,
                    onTap: () => setState(() => _connected = !_connected),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _toggle(
              'Kill Switch',
              _killSwitch,
              (v) => setState(() => _killSwitch = v),
            ),
            _toggle(
              'Auto-connect',
              _autoConnect,
              (v) => setState(() => _autoConnect = v),
            ),
            const Spacer(),
            GestureDetector(
              onTap: widget.onOpen,
              child: const Text(
                'Open app',
                textAlign: TextAlign.center,
                style: TextStyle(color: accent),
              ),
            ),
            const SizedBox(height: 8),
            GestureDetector(
              onTap: widget.onQuit,
              child: const Text(
                'Quit',
                textAlign: TextAlign.center,
                style: TextStyle(color: accent),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stat(String value, String label, {bool end = false}) {
    return Column(
      crossAxisAlignment: end
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
        Text(
          label,
          style: const TextStyle(color: Color(0xFF9A9AA3), fontSize: 11),
        ),
      ],
    );
  }

  Widget _toggle(String label, bool value, ValueChanged<bool> onChanged) {
    return GestureDetector(
      onTap: () => onChanged(!value),
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label),
            Container(
              width: 40,
              height: 22,
              padding: const EdgeInsets.all(2),
              alignment: value ? Alignment.centerRight : Alignment.centerLeft,
              decoration: BoxDecoration(
                color: value
                    ? const Color(0xFF00B8D4)
                    : const Color(0xFF55555C),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Container(
                width: 18,
                height: 18,
                decoration: const BoxDecoration(
                  color: Color(0xFFFFFFFF),
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Button extends StatelessWidget {
  const _Button({
    required this.label,
    required this.color,
    required this.onTap,
  });

  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: const TextStyle(
            color: Color(0xFF00222A),
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
