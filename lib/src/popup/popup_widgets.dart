import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:tray_manager/src/popup/tray_popup.dart';

/// Hides [popup] when Escape is pressed while the popup has keyboard focus.
///
/// Put it around the popup's content. It takes focus when built, so Escape
/// works without the user clicking inside first; give [focusNode] to keep
/// focus control yourself.
class TrayPopupDismissOnEscape extends StatelessWidget {
  const TrayPopupDismissOnEscape({
    super.key,
    required this.popup,
    required this.child,
    this.focusNode,
  });

  final TrayPopup popup;
  final Widget child;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): popup.hide,
      },
      child: Focus(autofocus: true, focusNode: focusNode, child: child),
    );
  }
}
