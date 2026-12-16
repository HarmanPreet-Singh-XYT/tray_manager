> **tray_manager is built on [nativeapi](https://github.com/libnativeapi/nativeapi)**, a
> Flutter binding of one C++ core library ([libnativeapi/nativeapi](https://github.com/libnativeapi/nativeapi))
> shared by macOS, Windows and Linux. Coming from 0.5.x? See [Upgrading from 0.5.x](#upgrading-from-05x).

> **Issues:** Please report bugs and feature requests in [nativeapi issues](https://github.com/libnativeapi/nativeapi/issues). Include the package name, version, operating system, and a minimal reproduction.

# tray_manager

[![pub version][pub-image]][pub-url] [![][discord-image]][discord-url]

[pub-image]: https://img.shields.io/pub/v/tray_manager.svg
[pub-url]: https://pub.dev/packages/tray_manager
[discord-image]: https://img.shields.io/discord/884679008049037342.svg
[discord-url]: https://discord.gg/zPa6EZ2jqb

This package lets Flutter desktop apps put an icon, with a tooltip, a title and a context
menu, in the system tray.

English | [简体中文](./README-ZH.md)

---

<!-- START doctoc generated TOC please keep comment here to allow auto update -->
<!-- DON'T EDIT THIS SECTION, INSTEAD RE-RUN doctoc TO UPDATE -->

- [Platform Support](#platform-support)
- [Screenshots](#screenshots)
- [Known Issues](#known-issues)
  - [Not Showing in GNOME](#not-showing-in-gnome)
- [Quick Start](#quick-start)
  - [Installation](#installation)
    - [Requirements](#requirements)
  - [Usage](#usage)
    - [Upgrading from 0.5.x](#upgrading-from-05x)
    - [Moving to the native API](#moving-to-the-native-api)
  - [Tray popup](#tray-popup)
    - [Your UI in the popup](#your-ui-in-the-popup)
    - [Your own menu instead of the native one](#your-own-menu-instead-of-the-native-one)
    - [A small popup and the full window](#a-small-popup-and-the-full-window)
    - [Popups on Linux](#popups-on-linux-off-by-default)
- [Who's using it?](#whos-using-it)
- [API](#api)
  - [Native API](#native-api)
- [License](#license)

<!-- END doctoc generated TOC please keep comment here to allow auto update -->

## Platform Support

| Linux | macOS | Windows |
| :---: | :---: | :-----: |
|  ✔️   |  ✔️   |   ✔️    |

The tray icon, tooltip and menus work on all three. The tray popup (below) is Dart on top of
this. It is on by default on macOS and Windows and **off by default on Linux** (opt in with
`TrayPopup.enableOnLinux = true`); the Linux column shows what it does once enabled:

| Tray popup | macOS | Windows | Linux |
| --- | :---: | :---: | :---: |
| Popup opens next to the icon | ✔️ | ✔️ (any taskbar edge) | cursor position, no icon position is reported |
| Left click opens it | ✔️ | ✔️ | KDE ✔️; GNOME only reports a double click, so bind `onDoubleClick` |
| Right click (`onRightClick`) | ✔️ | ✔️ | KDE ✔️; GNOME shows its own menu |
| Double click | ✔️ | ✔️ | ✔️ (made from two clicks) |
| Middle click, modifier click | ✔️ | ✔️ | ❌ |
| Hover (`onHoverEnter`/`onHoverExit`) | ✔️ | ✔️ | ❌ |
| `hideOnBlur` | ✔️ | sometimes does not fire | if the window system reports focus |
| `hideOnClickOutside` (default on) | ✔️ | ✔️ (not over windows run as administrator) | ❌ |
| Window flags (frameless, on top, no taskbar entry, ...) | ✔️ | ✔️ | X11 mostly; Wayland is up to the compositor, and a hidden window comes back blank |
| Visual effects (blur, acrylic, mica) | ✔️ | ✔️ | compositor dependent; check `TrayPopup.isSupported` |
| Stays on screen, `content` sizing, `TrayPopupView`, several popups | ✔️ | ✔️ | ✔️ |

macOS is where the popup was developed and tested. Windows and Linux are checked against real
machines as they are tested: see [Popups on Linux](#popups-on-linux-off-by-default) and the notes under
"Things to know". Nothing about the existing API changed, so an app that never imports
`popup.dart` behaves as before on every platform.

## Screenshots

| macOS                                                                                     | Linux                                                                                     | Windows                                                                                          |
| ----------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------ |
| ![](https://github.com/leanflutter/tray_manager/blob/main/screenshots/macos.png?raw=true) | ![](https://github.com/leanflutter/tray_manager/blob/main/screenshots/linux.png?raw=true) | ![image](https://github.com/leanflutter/tray_manager/blob/main/screenshots/windows.png?raw=true) |

## Known Issues

### Not Showing in GNOME

On Linux the tray icon is a StatusNotifierItem, which needs a panel that hosts them. KDE Plasma and most other desktops do; GNOME does only with the [AppIndicator](https://github.com/ubuntu/gnome-shell-extension-appindicator) extension (Ubuntu ships it enabled).

## Quick Start

### Installation

Add this to your package's pubspec.yaml file:

```yaml
dependencies:
  tray_manager: ^0.10.0
```

Or

```yaml
dependencies:
  tray_manager:
    git:
      url: https://github.com/leanflutter/tray_manager.git
      ref: main
```

#### Requirements

- Flutter 3.50 / Dart 3.14 or later, macOS 10.15 or later.
- Linux build machines need GTK 3, X11 and Xi development files. The tray icon is a
  StatusNotifierItem over D-Bus, so `libayatana-appindicator3-dev` is no longer needed.

```
sudo apt-get install libgtk-3-dev libx11-dev libxi-dev
```

### Usage

```dart
import 'package:tray_manager/tray_manager.dart';

final trayIcon = TrayIcon.create()!;
trayIcon.icon = ImageAsset.fromAsset('images/tray_icon.png');
trayIcon.setTooltip('tray_manager');

final menu = Menu.create()!;
final showWindowItem = MenuItem.createWithLabelAndType(
  'Show Window',
  MenuItemType.normal,
)!;
showWindowItem.addListener((event) {
  if (event is MenuItemClickedEvent) {
    // Show the application window.
  }
});
menu.addItem(showWindowItem);
menu.addSeparator();
menu.addItem(MenuItem.createWithLabelAndType('Exit App', MenuItemType.normal));

trayIcon.setContextMenu(menu);
trayIcon.setContextMenuTrigger(ContextMenuTrigger.rightClicked);
trayIcon.setVisible(true);
```

The default context-menu trigger is `none`; setting a menu alone does not enable it.
On Linux the panel displays the exported menu, so an automatic trigger is required.
`openContextMenu()` is available on macOS and Windows; Linux panels control when the
menu opens. The legacy API enables the Linux menu trigger in `setContextMenu()`.

> The [example app](./example) of this plugin covers the 0.5.x compatible API. For the
> full example — several icons, animated icons, every native property — see nativeapi's
> [tray_icon_example](https://github.com/libnativeapi/nativeapi/tree/main/examples/flutter_tray_icon_example).

#### Upgrading from 0.5.x

Code written for `tray_manager` 0.5.x keeps working by importing
`package:tray_manager/legacy.dart` instead of `package:tray_manager/tray_manager.dart`.
It provides the old `trayManager`, `TrayListener`, `Menu` and `MenuItem`
(`menu_base` is no longer a dependency) on top of the native API.

The import has to change on purpose: `legacy.dart` is a bridge, not the future of this
package. Its classes are marked `@Deprecated` and **will be removed in a later
release** — move to the native API above when you can.

```dart
import 'package:tray_manager/legacy.dart';

await trayManager.setIcon('images/tray_icon.png');
await trayManager.setToolTip('tray_manager');
await trayManager.setContextMenu(
  Menu(
    items: [
      MenuItem(key: 'show_window', label: 'Show Window'),
      MenuItem.separator(),
      MenuItem(key: 'exit_app', label: 'Exit App'),
    ],
  ),
);
```

What differs from 0.5.x:

- Builds need Flutter 3.50 / Dart 3.14 and macOS 10.15 (0.5.x: Flutter 3.3, macOS 10.11).
- A click is reported when it completes, as `onTrayIconMouseDown` immediately followed by
  `onTrayIconMouseUp` (same for the right button). 0.5.x sent the two separately on macOS
  and only the first on Windows. On Linux, KDE reports a left click and a right click; GNOME's
  panel reports every click as a double click and shows the menu itself.
- Calls a platform has no use for are ignored instead of throwing
  `MissingPluginException`: `setTitle` and `setIconPosition` on Windows; `setIconPosition`,
  `popUpContextMenu` and `getBounds` (which answers `null`) on Linux. `setToolTip` now
  works on Linux.
- `setIcon` throws an `ArgumentError` when the image cannot be loaded, on every
  platform. Windows takes `.png` as well as `.ico` now.
- `bringAppToFront` of `popUpContextMenu` is accepted but ignored.
- `MenuItem.onClick` runs once per click, also when no `TrayListener` is
  registered.
- `label`, `toolTip`, `checked` and `disabled` of a `MenuItem` update the
  visible menu as soon as they are assigned; adding or removing items still
  needs another `setContextMenu` call.
- `sublabel`, `onHighlight` and `onLoseHighlight` are kept but unused.

#### Moving to the native API

| 0.5.x (`legacy.dart`) | Native API (`tray_manager.dart`) |
| --- | --- |
| `trayManager` (one icon per app) | `TrayIcon.create()` — as many as you need; keep the object, `dispose()` it when done |
| `setIcon('images/icon.png')` | `trayIcon.icon = ImageAsset.fromAsset('images/icon.png')` (also `Image.fromFile`, `Image.fromBase64`) |
| `setIcon(isTemplate:, iconSize:, iconPosition:)`, `setIconPosition` | `trayIcon.isIconTemplate`, `trayIcon.iconSize`, `trayIcon.iconPosition` |
| `setToolTip(text)` / `setTitle(text)` | `trayIcon.setTooltip(text)` / `trayIcon.setTitle(text)` — `null` clears; `getTooltip()` / `getTitle()` read back |
| `setContextMenu(Menu(items: [...]))` | `Menu.create()`, `menu.addItem(MenuItem.createWithLabelAndType(label, MenuItemType.normal))`, `menu.addSeparator()`, then `trayIcon.setContextMenu(menu)` and `trayIcon.setContextMenuTrigger(ContextMenuTrigger.rightClicked)` |
| `MenuItem.checkbox(checked:)`, `disabled:`, `toolTip:` | `MenuItemType.checkbox` with `item.state` (set it yourself in the click listener; a click does not toggle it), `item.isEnabled`, `item.tooltip` |
| `MenuItem.submenu(submenu:)` | `MenuItemType.submenu` with `item.submenu = otherMenu` |
| `MenuItem(onClick:)`, `onTrayMenuItemClick` + `menuItem.key` | `item.addListener((event) { if (event is MenuItemClickedEvent) ... })` per item |
| `popUpContextMenu()` from `onTrayIconRightMouseDown` | `trayIcon.setContextMenuTrigger(ContextMenuTrigger.rightClicked)`; macOS and Windows also support `trayIcon.openContextMenu()` |
| `TrayListener` | `trayIcon.addListener((event) { switch (event) { case TrayIconClickedEvent(): ... } })` — also `TrayIconRightClickedEvent`, `TrayIconDoubleClickedEvent` (on Linux: KDE reports clicks and right clicks, GNOME only double clicks) |
| `getBounds()` | `trayIcon.getBounds()` (synchronous; physical pixels on Windows, an empty `Rect` on Linux) |
| `destroy()` | `trayIcon.dispose()` |

Keep a reference to every `TrayIcon` for as long as it should be shown: a wrapper that is
garbage-collected releases its native handle, and that removes the icon. A `Menu` or
`MenuItem` that is attached stays alive natively, but keep the ones you want to change
later.

### Tray popup

`package:tray_manager/popup.dart` opens your own Flutter UI next to the tray icon, like the
panels VPN, music and system-monitor apps show, instead of a native menu. The popup is the
app's own window: it is made frameless, moved under (or over, in a bottom taskbar) the icon,
shown, and hidden again when it loses focus. This uses stable Flutter APIs only.

```dart
import 'package:flutter/widgets.dart' hide Image; // nativeapi's Image clashes with Flutter's
import 'package:tray_manager/popup.dart';
import 'package:tray_manager/tray_manager.dart';

final trayIcon = TrayIcon.create()!
  ..icon = ImageAsset.fromAsset('images/tray_icon.png')
  ..setVisible(true);

final popup = TrayPopup(
  trayIcon: trayIcon,
  config: const TrayPopupConfig(size: Size(320, 360)),
);

final binding = TrayBinding(
  trayIcon: trayIcon,
  popup: popup,
  onClick: TrayAction.togglePopup,
  onRightClick: TrayAction.showMenu, // the native menu set on the icon
);
```

The window starts visible: in an app whose only window is the popup, call `popup.hideWindow()` from the first frame's callback. It keeps the window hidden for a moment even if the platform shows it later (the Windows runner does, after the first frame). Wrap the popup's content
in `TrayPopupDismissOnEscape` to close it with Escape.

With the 0.5.x API: `await trayManager.setPopup(const TrayPopupConfig(), onClick: TrayAction.togglePopup)`.
The `TrayListener` callbacks keep firing.

What you can change, all in `TrayPopupConfig`:

| | |
| --- | --- |
| Where | `anchor` (tray icon or cursor), `anchorResolver`, `alignment`, `direction` (`auto` picks the side facing the screen), `offset`, `screenMargin` |
| Size | `size`, `sizing` (`fixed` or `content`), `minSize`, `maxSize` |
| Window | `frameless`, `alwaysOnTop`, `showInTaskbar`, `visibleOnAllWorkspaces`, `nonActivating`, `resizable`, `hasShadow`, `opacity`, `backgroundColor`, `visibleOnFullScreen`, `visualEffect` (blur, acrylic, mica; check `TrayPopup.isSupported`) |
| Closing | `hideOnBlur`, `hideOnClickOutside`, `blurGrace`, `reopenGuard`, `autoHideAfter`, or `popup.hide()` yourself |
| Shared window | `whenWindowVisible`: `takeOver` (default) or `focusWindow`; see below |

What the icon does is up to `TrayBinding`: `onClick`, `onRightClick`, `onDoubleClick`,
`onMiddleClick`, `onHoverEnter` and `onHoverExit` each take a `TrayAction` (`none`, `togglePopup`, `showPopup`,
`hidePopup`, `showMenu`, `TrayAction.popup(other)`, `TrayAction.run(callback)`,
`TrayAction.all([...])`), and `resolver` can choose per event, for example by app state.
`modifierClicks` maps a left click with exactly the given modifier keys to an action instead of
`onClick`:

```dart
TrayBinding(
  trayIcon: trayIcon,
  popup: popup,
  onMiddleClick: TrayAction.run(togglePause),
  modifierClicks: {
    {TrayModifier.shift}: TrayAction.run(openSettings),
    {TrayModifier.meta, TrayModifier.alt}: TrayAction.showMenu,
  },
);
```
Hover is found by watching the cursor against the icon's bounds, so it needs bounds (not Linux).

#### Your UI in the popup

The popup is the app's own window, so the UI it shows is part of your widget tree.
`TrayPopupView` shows your popup UI while the popup is open and your normal UI otherwise:

```dart
runApp(
  WidgetsApp(
    color: const Color(0xFF000000),
    builder: (context, _) => TrayPopupView(
      popup: popup,
      popupBuilder: (context) => const MyTrayPanel(),   // the popup
      child: const MyApp(),                              // the normal window
    ),
  ),
);
```

- The switch is in step with the window: the popup's content is drawn while the window is still
  invisible, so the old content never shows at the popup's size.
- **Size.** `TrayPopupConfig(size: ...)` is a fixed size (`popup.resize(size)` changes it later).
  With `sizing: TrayPopupSizing.content` the window instead follows the size of your content as it
  changes, between `minSize` and `maxSize` (default up to 640×900). The content then gets loose
  constraints and should size itself (`Column(mainAxisSize: MainAxisSize.min)`, `SizedBox`, ...);
  anything that expands to fill takes `maxSize`.
- **Your normal UI keeps its state** while the popup is open (scroll positions, form input,
  navigation): it stays in the tree, unseen, laid out at the size it had, with its animations
  paused and without focus. `maintainState: false` removes it and builds it again instead.
- A content-sized popup never gets bigger than the display (minus `screenMargin`), and a size of
  nothing or not a number is ignored.
- Inside `popupBuilder`, `TrayPopupScope.of(context)` is the popup, so a button can call
  `hide()` or `promoteToWindow()` without being handed it. Escape closes the popup
  (`dismissOnEscape: false` turns that off).
- Several popups on one window: nest the views, the inner one as the `child` of the outer.

#### Your own menu instead of the native one

A right click can open a second popup, styled like the rest of your app, in place of the
native menu. Each popup has its own size, placement and options, and they share the app's one
window, so opening one closes the other:

```dart
final main = TrayPopup(trayIcon: trayIcon, config: const TrayPopupConfig(size: Size(320, 420)));
final menu = TrayPopup(
  trayIcon: trayIcon,
  config: const TrayPopupConfig(size: Size(200, 240), alignment: TrayPopupAlignment.end),
);
TrayBinding(
  trayIcon: trayIcon,
  popup: main,
  onClick: TrayAction.togglePopup,
  onRightClick: TrayAction.popup(menu),
);

// Nest the views, the inner one is the outer one's `child`:
TrayPopupView(
  popup: main,
  popupBuilder: (_) => const MainPanel(),
  child: TrayPopupView(popup: menu, popupBuilder: (_) => const MenuPanel(), child: const MyApp()),
);
```

Do not set a native menu on the icon (or call `setContextMenuTrigger(ContextMenuTrigger.none)`),
or both would open. On Linux, GNOME shows the exported menu itself and never reports the right
click, so there a native menu is the only right-click option.

#### A small popup and the full window

Right-click can keep the native menu, a click can open the popup, and a double click can open the
full app. The popup can have an "Open app" button too:

```dart
final popup = TrayPopup(trayIcon: trayIcon);
TrayBinding(
  trayIcon: trayIcon,
  popup: popup,
  onClick: TrayAction.togglePopup,       // the small popup
  onRightClick: TrayAction.showMenu,     // the old menu of buttons
  onDoubleClick: TrayAction.showWindow,  // the full window
);

// In the popup's UI:
onPressed: () => popup.promoteToWindow(placement: TrayWindowPlacement.center),
```

- `promoteToWindow` turns the open popup into the normal window: it stays on screen, gets its old
  style back (frame, taskbar entry, shadow, minimum size) and goes to `placement`: `previous`
  (where and how big it was), `center` (its old size, centered on the display) or `popup` (right
  where the popup is). Without a popup open it is `showWindow`. `focus: false` leaves focus alone.
- `showWindow` brings the window up un-minimized without restyling it; if a popup has the
  window, that popup becomes it. `TrayAction.showWindow` and `TrayAction.promotePopup(...)` are the
  tray-icon versions.
- **A double click starts with a click.** So a plain click waits `doubleClickDelay` (300 ms)
  before it runs, but only when `onDoubleClick` is set; `Duration.zero` never waits, and then a
  double click runs `onClick` first. Windows also reports a click for the second release, so
  clicks are ignored for `doubleClickSettle` (500 ms) after a double click.

When the popup and the app's main window are the same window, `TrayPopup` handles it for you:

- **The window is open and in use when the icon is clicked.** With `takeOver` (the default) the
  window becomes the popup, and `hide()` gives it back exactly as it was: same frame, style,
  and maximized or minimized state. With `focusWindow` the click just brings the window to the
  front and opens no popup. A fullscreen window is never taken over.
- **The window was hidden.** It is hidden again when the popup closes. `hide()` never touches a
  window that is not showing a popup.
- **Several popups** (say a different one per click) share the window one at a time; opening
  one closes the other and the window always returns to how the *user* had it.
- **Clicking the icon to close the popup** blurs it first, which would close and reopen it in
  one click; `reopenGuard` prevents that.
- **Hover popups:** the open popup counts as part of the icon, so moving the cursor onto it does
  not close it; `onHoverExit` waits `hoverExitDelay` after the cursor has left both.
- **The native menu** (`TrayAction.showMenu`) closes the popup first. If the icon's native menu
  trigger is `clicked` and `onClick` is set too, both would open; debug builds print a warning.
- **Content that changes size:** `popup.resize(size)`. **Displays changing** while it is open
  moves it back under the icon.

#### Popups on Linux: off by default

On Linux `TrayPopup` does nothing unless you turn it on, and the tray's native menu is the
dependable choice. With popups off, `popup.show()` returns false, `hideWindow()` leaves the
window alone, and `TrayAction.showWindow` still brings the window up, so an app keeps working as a
normal app with its tray menu. Your code needs no `if (Platform.isLinux)`; `TrayPopup.isEnabled`
tells you whether popups are on. To use them anyway, early in `main`:

```dart
TrayPopup.enableOnLinux = true;
```

Why it is off. Linux trays are StatusNotifierItems: the panel owns the icon, and what an app
hears depends on the desktop.

| | Linux |
|---|---|
| GNOME (AppIndicator extension) | the app hears **only a double click** (reported as `TrayIconDoubleClickedEvent`). A click and a right click only open the exported menu and never reach the app, so a popup bound to `onClick` can never open: bind it to `onDoubleClick` |
| KDE and most other hosts | click, right click (when the host does not show the menu itself) and double click arrive; not tested by this package's author |
| Popup next to the icon | no icon position is reported: it opens at the cursor |
| Wayland | the compositor places windows, so the popup cannot be put next to the icon. **A window that was hidden and is shown again comes back without its Flutter content (a blank window).** A popup-only app, which hides its window, is broken from the first click; an app with a normal window that never hides it still works |
| X11 | the popup works: placement, size, restoring the window, opacity |
| Always on top, off the taskbar, all workspaces | usually on X11; up to the compositor on Wayland |
| `hideOnBlur` | yes, if the window system reports the focus change |
| `hideOnClickOutside`, hover, middle click, modifier click | **off**: there is no mouse monitor on Linux and no icon position, so use `hideOnBlur`, Escape or `autoHideAfter` |
| Visual effects (blur, ...) | depend on the compositor; check `TrayPopup.isSupported` |

This package adds no native code of its own on Linux, so the build needs nothing beyond what it
needed before. GNOME shows no tray icons without the AppIndicator extension. If the window cannot
be made invisible while its content switches (opacity needs a compositor on X11), a brief flash can
return when the popup opens or closes. The examples take `--dart-define=LINUX_POPUP=true` to turn
popups on.

Things to know:

- **macOS:** a tray app has no window on screen most of the time, and Flutter's template quits
  when the last window closes. In `macos/Runner/AppDelegate.swift` make
  `applicationShouldTerminateAfterLastWindowClosed` return `false`. To keep the app out of the
  Dock, set `LSUIElement` in `Info.plist`.
- **Linux** differs most, and popups are off there by default; see [Popups on Linux](#popups-on-linux-off-by-default).
- `nonActivating` popups never lose focus, so `hideOnBlur` cannot close them; use
  `hideOnClickOutside`, `autoHideAfter` or `onHoverExit`.
- A transparent `backgroundColor` with `hasShadow` can show a faint outline around rounded
  content; set `hasShadow: false` and draw your own shadow if that bothers you.
- **The mouse monitor.** The system tray API reports only whole left and right clicks. Middle-click,
  modifier keys during a click and `hideOnClickOutside` use a small native monitor that ships with
  this package: Swift on macOS (no permission needed for mouse events) and a low-level mouse hook
  on Windows. There is none on Linux, where those features do nothing. A refused hook prints a
  debug message instead of failing silently, and `hideOnBlur` still dismisses popups. It only
  listens while one of them is in use. `TrayMouseMonitor.instance.events` is the raw stream.
- **Windows:** a hidden (overflow) tray icon reports the bounds of the overflow button, so hover
  and middle-click there cannot tell the two apart. The mouse monitor does not see presses
  in windows running as administrator, because Windows keeps input to a more privileged window
  from a less privileged hook. Windows may also refuse to give a window the focus when it did
  not come from a click in your app, so `hideOnBlur` can fail to fire; that is why
  `hideOnClickOutside` is on by default.
- **Closing the popup window** (a window menu or Cmd+W) closes the app's window itself, which a
  popup cannot take back. Hide it with `popup.hide()`, `hideOnBlur` or Escape instead, and
  disable close in your menus for a popup-only app.
- **A window with a locked aspect ratio** keeps it when the popup is resized; clear it first if
  the window had one. A main window's minimum size is lifted while it is the popup and put back
  afterwards.
- **Hot restart** while the popup is open leaves the native window styled as a popup; restart the
  app. (A hot *reload* is fine.)
- **Examples.** `example/lib/popup_playground.dart` (`flutter run -t lib/popup_playground.dart`)
  is a playground: every `TrayPopupConfig` option and every tray action (click, right click,
  double click, middle, shift+click, hover) can be changed live, with a log of what each did.
  `example/lib/popup_main.dart` is the small VPN-style panel with the popup as its only window.

## Who's using it?

- [Airclap](https://airclap.app/) - Send any file to any device. cross platform, ultra fast and easy to use.
- [Biyi (比译)](https://biyidev.com/) - A convenient translation and dictionary app.
- [scrcpy buddy 🤝](https://github.com/Codertainment/scrcpy_buddy) - A GUI for [scrcpy](https://github.com/Genymobile/scrcpy) built with Fluent Design.

## API

### Native API

`tray_manager` now re-exports tray-related APIs from `nativeapi`, including
`TrayIcon`, `TrayManager`, `Menu`, `MenuItem`, `Image`, and tray/menu events.
Import `package:tray_manager/legacy.dart` only for code that still uses the
0.5.x API.

## License

[MIT](./LICENSE)
