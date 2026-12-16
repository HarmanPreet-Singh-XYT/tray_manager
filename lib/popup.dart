/// A Flutter window that opens next to the tray icon, for a custom popup UI in
/// place of a native menu.
///
/// Separate from `package:tray_manager/tray_manager.dart` so apps that do not
/// use it do not carry it.
library;

export 'package:nativeapi/nativeapi.dart' show VisualEffect;

export 'src/popup/config.dart';
export 'src/popup/placement.dart'
    show
        TrayPopupAlignment,
        TrayPopupDirection,
        computePopupPosition,
        resolvePopupDirection;
export 'src/popup/mouse_monitor.dart';
export 'src/popup/popup_widgets.dart';
export 'src/popup/tray_binding.dart'
    hide ClickRouter, DoubleClickGate, isCursorOver;
export 'src/popup/tray_popup.dart' show TrayPopup, TrayWindowPlacement;
