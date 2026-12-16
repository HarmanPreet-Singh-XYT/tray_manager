// A playground for tray popups: every option the library has, changed live.
//
//   flutter run -t lib/popup_playground.dart
//
// The app's one window is both things. It starts as a normal window showing
// these controls; clicking the tray icon turns it into the popup (the content
// switches to a small panel) and hiding the popup gives the window back as it
// was. Every change rebuilds the popup and the tray bindings at once, and each
// action also writes a line to the log at the bottom, so you can see what a
// click, a double click, a middle click or a hover did.
//
// Anything not listed here is in the README ("Tray popup").

import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart' hide Image;
import 'package:nativeapi/nativeapi.dart' as nativeapi show Size, WindowManager;
import 'package:tray_manager/popup.dart';
import 'package:tray_manager/tray_manager.dart';

import 'widgets/option_chip.dart';
import 'widgets/palette.dart';

void main() {
  // Popups are off on Linux unless the app opts in (see TrayPopup.enableOnLinux):
  //   flutter run -d linux -t popup_playground.dart --dart-define=LINUX_POPUP=true
  TrayPopup.enableOnLinux = const bool.fromEnvironment('LINUX_POPUP');
  if (Platform.isLinux && !TrayPopup.enableOnLinux) {
    debugPrint(
      'Popups are off on Linux. Run with --dart-define=LINUX_POPUP=true to try '
      'them (an Xorg session is the safest; see the README).',
    );
  }
  runApp(const PlaygroundApp());
}

/// What a tray event can be set to do.
enum Act {
  none,
  toggle,
  show,
  hide,
  showWindow,
  promote,
  menu;

  String get label => switch (this) {
    none => 'nothing',
    toggle => 'toggle popup',
    show => 'show popup',
    hide => 'hide popup',
    showWindow => 'open window',
    promote => 'popup → window',
    menu => 'native menu',
  };
}

class PlaygroundApp extends StatelessWidget {
  const PlaygroundApp({super.key});

  @override
  Widget build(BuildContext context) {
    return WidgetsApp(
      title: 'tray_manager popup playground',
      color: Palette.light.accent,
      debugShowCheckedModeBanner: false,
      builder: (context, _) {
        final palette = Palette.of(context);
        return DefaultTextStyle(
          style: TextStyle(fontSize: 12, height: 1.3, color: palette.text),
          child: const Playground(),
        );
      },
    );
  }
}

class Playground extends StatefulWidget {
  const Playground({super.key});

  @override
  State<Playground> createState() => _PlaygroundState();
}

class _PlaygroundState extends State<Playground> {
  // --- the popup ----------------------------------------------------------
  Size size = const Size(320, 360);
  TrayPopupSizing sizing = const bool.fromEnvironment('FIT')
      ? TrayPopupSizing.content
      : TrayPopupSizing.fixed;
  TrayPopupAnchor anchor = TrayPopupAnchor.trayIcon;
  TrayPopupAlignment alignment = TrayPopupAlignment.center;
  TrayPopupDirection direction = TrayPopupDirection.auto;
  double offsetX = 0;
  double offsetY = 6;
  double screenMargin = 8;
  bool hideOnBlur = true;
  bool hideOnClickOutside = true;
  int blurGraceMs = 150;
  int reopenGuardMs = 250;
  int autoHideSeconds = 0;
  TrayPopupWindowConflict whenWindowVisible = TrayPopupWindowConflict.takeOver;
  bool frameless = true;
  bool alwaysOnTop = true;
  bool showInTaskbar = false;
  bool visibleOnAllWorkspaces = true;
  bool visibleOnFullScreen = true;
  bool nonActivating = false;
  bool resizable = false;
  bool hasShadow = true;
  VisualEffect effect = VisualEffect.none;
  double opacity = 1;
  int backgroundChoice = 1; // 0 default, 1 transparent, 2 solid

  // --- the tray icon ------------------------------------------------------
  Act onClick = Act.toggle;
  Act onRightClick = Act.menu;
  Act onDoubleClick = Act.showWindow;
  Act onMiddleClick = Act.toggle;
  Act onShiftClick = Act.none;
  Act onHoverEnter = Act.none;
  Act onHoverExit = Act.none;
  int doubleClickDelayMs = 300;
  bool logMouse = false;

  // --- plumbing -----------------------------------------------------------
  late final TrayIcon _trayIcon;
  Image? _icon;
  TrayPopup? _popup;
  TrayBinding? _binding;
  StreamSubscription<TrayMouseEvent>? _mouseLog;
  final List<String> _events = <String>[];
  // Kept so the native items outlive the menu's own references.
  final List<MenuItem> _menuItems = <MenuItem>[];
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    _trayIcon = TrayIcon.create()!;
    _icon = ImageAsset.fromAsset('images/tray_icon.png');
    _trayIcon
      ..icon = _icon
      ..isIconTemplate = Platform.isMacOS
      ..setTooltip('tray_manager playground')
      // The bindings decide what a right click does, so the icon opens no menu
      // of its own.
      ..setContextMenuTrigger(ContextMenuTrigger.none)
      ..setVisible(true);
    _trayIcon.setContextMenu(_buildMenu());
    if (const bool.fromEnvironment('TRACE')) {
      _trayIcon.addListener((event) => _log('raw ${event.runtimeType}'));
      TrayMouseMonitor.instance.events.listen(
        (event) => _log('raw mouse ${event.button.name} at ${event.position}'),
      );
    }
    _rebuild();
    // Room for the controls: the window starts as a normal window.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      nativeapi.WindowManager.instance.getCurrent()?.contentSize =
          const nativeapi.Size(width: 640, height: 820);
      // `--dart-define=AUTO_SHOW=true` opens the popup once, for testing.
      if (const bool.fromEnvironment('AUTO_SHOW')) {
        Future<void>.delayed(const Duration(seconds: 1), () async {
          final watch = Stopwatch()..start();
          await _popup?.show();
          debugPrint('show took ${watch.elapsedMilliseconds} ms');
          await Future<void>.delayed(const Duration(seconds: 2));
          watch.reset();
          await _popup?.hide();
          debugPrint('hide took ${watch.elapsedMilliseconds} ms');
        });
      }
    });
  }

  @override
  void dispose() {
    _closed = true;
    _mouseLog?.cancel();
    _binding?.dispose();
    _popup?.dispose();
    _icon?.dispose();
    _trayIcon.dispose();
    super.dispose();
  }

  // The menu TrayAction.showMenu opens: an item is created, given a click
  // listener, and added.
  Menu? _buildMenu() {
    final menu = Menu.create();
    if (menu == null) {
      return null;
    }
    void add(String label, void Function() onClick) {
      final item = MenuItem.createWithLabelAndType(label, MenuItemType.normal);
      if (item == null) {
        return;
      }
      item.addListener((event) {
        if (event is MenuItemClickedEvent) {
          onClick();
        }
      });
      _menuItems.add(item);
      menu.addItem(item);
    }

    add('Open playground', () => _popup?.showWindow());
    menu.addSeparator();
    add('Quit', () => exit(0));
    return menu;
  }

  void _log(String line) {
    // `--dart-define=TRACE=true` also prints every line, with the time, to the
    // console (and `flutter run`'s log), for finding out what a platform sends.
    if (const bool.fromEnvironment('TRACE')) {
      debugPrint('${DateTime.now().toIso8601String()} $line');
    }
    if (_closed || !mounted) {
      return;
    }
    setState(() {
      _events.insert(0, line);
      if (_events.length > 12) {
        _events.removeLast();
      }
    });
  }

  TrayAction _action(String trigger, Act act) {
    final TrayAction real = switch (act) {
      Act.none => TrayAction.none,
      Act.toggle => TrayAction.togglePopup,
      Act.show => TrayAction.showPopup,
      Act.hide => TrayAction.hidePopup,
      Act.showWindow => TrayAction.showWindow,
      Act.promote => TrayAction.promotePopup(
        placement: TrayWindowPlacement.center,
      ),
      Act.menu => TrayAction.showMenu,
    };
    if (identical(real, TrayAction.none)) {
      // Left as the real "nothing": it costs no delay and no mouse monitor.
      return real;
    }
    return TrayAction.all([
      TrayAction.run(() => _log('$trigger → ${act.label}')),
      real,
    ]);
  }

  TrayPopupConfig _config() => TrayPopupConfig(
    size: size,
    sizing: sizing,
    anchor: anchor,
    alignment: alignment,
    direction: direction,
    offset: Offset(offsetX, offsetY),
    screenMargin: screenMargin,
    hideOnBlur: hideOnBlur,
    hideOnClickOutside: hideOnClickOutside,
    blurGrace: Duration(milliseconds: blurGraceMs),
    reopenGuard: Duration(milliseconds: reopenGuardMs),
    autoHideAfter: autoHideSeconds == 0
        ? null
        : Duration(seconds: autoHideSeconds),
    whenWindowVisible: whenWindowVisible,
    frameless: frameless,
    alwaysOnTop: alwaysOnTop,
    showInTaskbar: showInTaskbar,
    visibleOnAllWorkspaces: visibleOnAllWorkspaces,
    visibleOnFullScreen: visibleOnFullScreen,
    nonActivating: nonActivating,
    resizable: resizable,
    hasShadow: hasShadow,
    visualEffect: effect == VisualEffect.none ? null : effect,
    opacity: opacity == 1 ? null : opacity,
    backgroundColor: switch (backgroundChoice) {
      1 => const Color(0x00000000),
      2 => const Color(0xFF1B1B1F),
      _ => null,
    },
  );

  // Builds the popup and the bindings from the settings above, replacing the
  // old ones (an open popup is closed and the window given back first).
  Future<void> _rebuild() async {
    final oldBinding = _binding;
    final oldPopup = _popup;
    oldBinding?.dispose();
    oldPopup?.isVisible.removeListener(_onVisible);
    await oldPopup?.dispose();
    if (_closed) {
      return;
    }

    final popup = TrayPopup(trayIcon: _trayIcon, config: _config());
    popup.isVisible.addListener(_onVisible);
    final binding = TrayBinding(
      trayIcon: _trayIcon,
      popup: popup,
      onClick: _action('click', onClick),
      onRightClick: _action('right click', onRightClick),
      onDoubleClick: _action('double click', onDoubleClick),
      onMiddleClick: _action('middle click', onMiddleClick),
      modifierClicks: {
        if (onShiftClick != Act.none)
          {TrayModifier.shift}: _action('shift+click', onShiftClick),
      },
      onHoverEnter: _action('hover', onHoverEnter),
      onHoverExit: _action('hover left', onHoverExit),
      doubleClickDelay: Duration(milliseconds: doubleClickDelayMs),
    );

    _mouseLog?.cancel();
    _mouseLog = null;
    if (logMouse) {
      _mouseLog = TrayMouseMonitor.instance.events.listen(
        (event) => _log(
          'mouse ${event.button.name} '
          '${event.modifiers.map((m) => m.name).join('+')}',
        ),
      );
    }

    if (!mounted) {
      return;
    }
    setState(() {
      _popup = popup;
      _binding = binding;
    });
  }

  void _onVisible() {
    if (mounted) {
      setState(() {});
      final line = _popup!.isVisible.value ? 'popup opened' : 'popup closed';
      debugPrint(line);
      _log(line);
    }
  }

  // A setting changed: apply it and rebuild.
  void _set(VoidCallback change) {
    setState(change);
    _rebuild();
  }

  @override
  Widget build(BuildContext context) {
    final popup = _popup;
    if (popup == null) {
      return _settings(context);
    }
    // The popup's content while it is open, the controls otherwise.
    return TrayPopupView(
      popup: popup,
      popupBuilder: (_) =>
          _PopupPanel(fit: sizing == TrayPopupSizing.content, size: size),
      child: Builder(builder: _settings),
    );
  }

  // ---- the controls ------------------------------------------------------

  Widget _chips<T>(
    List<T> values,
    T current,
    void Function(T) onPick, [
    String Function(T)? label,
  ]) => Wrap(
    spacing: 5,
    runSpacing: 5,
    children: [
      for (final value in values)
        OptionChip(
          label: label?.call(value) ?? '$value',
          selected: value == current,
          onTap: () => _set(() => onPick(value)),
        ),
    ],
  );

  Widget _row(String label, Widget chips) =>
      OptionRow(label: label, children: [chips]);

  Widget _toggle(String label, bool value, void Function(bool) onPick) => _row(
    label,
    _chips<bool>([true, false], value, onPick, (v) => v ? 'on' : 'off'),
  );

  Widget _act(String label, Act current, void Function(Act) onPick) =>
      _row(label, _chips<Act>(Act.values, current, onPick, (a) => a.label));

  Widget _title(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(10, 14, 10, 4),
    child: Text(
      text,
      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
    ),
  );

  Widget _settings(BuildContext context) {
    final palette = Palette.of(context);
    final effects = VisualEffect.values
        .where((e) => e == VisualEffect.none || TrayPopup.isSupported(e))
        .toList();
    return Container(
      color: palette.background,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _title('Tray icon: what each action does'),
              _act('click', onClick, (v) => onClick = v),
              _act('right click', onRightClick, (v) => onRightClick = v),
              _act('double click', onDoubleClick, (v) => onDoubleClick = v),
              _row(
                'dbl delay',
                _chips<int>(
                  [0, 300, 600],
                  doubleClickDelayMs,
                  (v) => doubleClickDelayMs = v,
                  (v) => v == 0 ? 'none' : '$v ms',
                ),
              ),
              _act('middle', onMiddleClick, (v) => onMiddleClick = v),
              _act('shift+click', onShiftClick, (v) => onShiftClick = v),
              _act('hover', onHoverEnter, (v) => onHoverEnter = v),
              _act('hover exit', onHoverExit, (v) => onHoverExit = v),
              _toggle('log mouse', logMouse, (v) => logMouse = v),
              const Padding(
                padding: EdgeInsets.fromLTRB(10, 4, 10, 0),
                child: Hint(
                  'Middle, shift+click, hover and the mouse log need the mouse '
                  'monitor / icon bounds; see the README for what each '
                  'platform can do.',
                ),
              ),
              _title('Popup: size and place'),
              _row(
                'size',
                _chips<Size>(
                  const [Size(280, 320), Size(320, 360), Size(420, 560)],
                  size,
                  (v) => size = v,
                  (v) => '${v.width.round()}×${v.height.round()}',
                ),
              ),
              _row(
                'sizing',
                _chips<TrayPopupSizing>(
                  TrayPopupSizing.values,
                  sizing,
                  (v) => sizing = v,
                  (v) => v == TrayPopupSizing.fixed ? 'fixed' : 'fit content',
                ),
              ),
              _row(
                'anchor',
                _chips<TrayPopupAnchor>(
                  TrayPopupAnchor.values,
                  anchor,
                  (v) => anchor = v,
                  (v) => v.name,
                ),
              ),
              _row(
                'align',
                _chips<TrayPopupAlignment>(
                  TrayPopupAlignment.values,
                  alignment,
                  (v) => alignment = v,
                  (v) => v.name,
                ),
              ),
              _row(
                'direction',
                _chips<TrayPopupDirection>(
                  TrayPopupDirection.values,
                  direction,
                  (v) => direction = v,
                  (v) => v.name,
                ),
              ),
              _row(
                'gap',
                _chips<double>(
                  const [0, 6, 20],
                  offsetY,
                  (v) => offsetY = v,
                  (v) => '${v.round()} px',
                ),
              ),
              _row(
                'slide',
                _chips<double>(
                  const [-60, 0, 60],
                  offsetX,
                  (v) => offsetX = v,
                  (v) => '${v.round()} px',
                ),
              ),
              _row(
                'margin',
                _chips<double>(
                  const [0, 8, 32],
                  screenMargin,
                  (v) => screenMargin = v,
                  (v) => '${v.round()} px',
                ),
              ),
              _title('Popup: closing'),
              _toggle('on blur', hideOnBlur, (v) => hideOnBlur = v),
              _toggle(
                'click outside',
                hideOnClickOutside,
                (v) => hideOnClickOutside = v,
              ),
              _row(
                'auto hide',
                _chips<int>(
                  const [0, 3, 8],
                  autoHideSeconds,
                  (v) => autoHideSeconds = v,
                  (v) => v == 0 ? 'never' : '$v s',
                ),
              ),
              _row(
                'blur grace',
                _chips<int>(
                  const [0, 150, 500],
                  blurGraceMs,
                  (v) => blurGraceMs = v,
                  (v) => '$v ms',
                ),
              ),
              _row(
                'reopen',
                _chips<int>(
                  const [0, 250, 600],
                  reopenGuardMs,
                  (v) => reopenGuardMs = v,
                  (v) => '$v ms',
                ),
              ),
              _row(
                'if window open',
                _chips<TrayPopupWindowConflict>(
                  TrayPopupWindowConflict.values,
                  whenWindowVisible,
                  (v) => whenWindowVisible = v,
                  (v) => v.name,
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(10, 4, 10, 0),
                child: Hint(
                  'This window is the popup too: while it is open as a normal '
                  'window, a click either takes it over (and gives it back '
                  'afterwards) or just focuses it.',
                ),
              ),
              _title('Popup: window'),
              _toggle('frameless', frameless, (v) => frameless = v),
              _toggle('on top', alwaysOnTop, (v) => alwaysOnTop = v),
              _toggle('taskbar', showInTaskbar, (v) => showInTaskbar = v),
              _toggle(
                'all spaces',
                visibleOnAllWorkspaces,
                (v) => visibleOnAllWorkspaces = v,
              ),
              _toggle(
                'fullscreen',
                visibleOnFullScreen,
                (v) => visibleOnFullScreen = v,
              ),
              _toggle('no focus', nonActivating, (v) => nonActivating = v),
              _toggle('resizable', resizable, (v) => resizable = v),
              _toggle('shadow', hasShadow, (v) => hasShadow = v),
              _row(
                'effect',
                _chips<VisualEffect>(
                  effects,
                  effect,
                  (v) => effect = v,
                  (v) => v.name,
                ),
              ),
              _row(
                'opacity',
                _chips<double>(
                  const [1, 0.9, 0.7],
                  opacity,
                  (v) => opacity = v,
                  (v) => '${(v * 100).round()}%',
                ),
              ),
              _row(
                'background',
                _chips<int>(
                  const [0, 1, 2],
                  backgroundChoice,
                  (v) => backgroundChoice = v,
                  (v) => const ['default', 'transparent', 'solid'][v],
                ),
              ),
              _title('Try it'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    OptionChip(
                      label: 'open popup now',
                      onTap: () => _popup?.show(),
                    ),
                    OptionChip(
                      label: 'minimize, then click the icon',
                      onTap: () => _popup?.hideWindow(),
                    ),
                    OptionChip(label: 'quit', onTap: () => exit(0)),
                  ],
                ),
              ),
              _title('Log'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text(
                  _events.isEmpty ? 'Click the tray icon.' : _events.join('\n'),
                  style: palette.mono,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The content while the window is the popup. With `fit` it has the size of its
/// content (the window follows it); otherwise it fills the window.
class _PopupPanel extends StatefulWidget {
  const _PopupPanel({required this.fit, required this.size});

  final bool fit;
  final Size size;

  @override
  State<_PopupPanel> createState() => _PopupPanelState();
}

class _PopupPanelState extends State<_PopupPanel> {
  int _extra = 0;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    final popup = TrayPopupScope.of(context);
    final fit = widget.fit;
    final body = Column(
      mainAxisSize: fit ? MainAxisSize.min : MainAxisSize.max,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Popup',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        const Hint('Escape, a click elsewhere or the icon closes it.'),
        const SizedBox(height: 12),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            OptionChip(label: 'close', onTap: popup.hide),
            if (fit) ...[
              OptionChip(label: 'more', onTap: () => setState(() => _extra++)),
              OptionChip(
                label: 'less',
                onTap: () => setState(() => _extra = 0),
              ),
            ] else ...[
              OptionChip(
                label: 'bigger',
                onTap: () => popup.resize(
                  Size(widget.size.width + 80, widget.size.height + 100),
                ),
              ),
              OptionChip(
                label: 'smaller',
                onTap: () => popup.resize(widget.size),
              ),
            ],
          ],
        ),
        for (var i = 0; i < _extra; i++)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('Extra row ${i + 1}: the window grows with it.'),
          ),
        const SizedBox(height: 12),
        const Text('Open the full window'),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final placement in TrayWindowPlacement.values)
              OptionChip(
                label: placement.name,
                onTap: () => popup.promoteToWindow(placement: placement),
              ),
          ],
        ),
        if (fit) const SizedBox(height: 12) else const Spacer(),
        OptionChip(label: 'quit', onTap: () => exit(0)),
      ],
    );
    return Container(
      margin: const EdgeInsets.all(8),
      padding: const EdgeInsets.all(14),
      width: fit ? 300 : null,
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.border),
      ),
      child: body,
    );
  }
}
