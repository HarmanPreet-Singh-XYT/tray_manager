import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:tray_manager/src/popup/config.dart';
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

/// What a popup shows: [popupBuilder] while [popup] is open, [child] otherwise.
///
/// The app's one window is both the popup and the normal window, so the content
/// has to change with it. This does that, in step with the window (the popup's
/// content is drawn before the window appears, so the old content is never seen
/// at the popup's size). Put it where the app's root widget would be:
///
/// ```dart
/// TrayPopupView(
///   popup: popup,
///   popupBuilder: (context) => const MyTrayPanel(),
///   child: const MyApp(),
/// )
/// ```
///
/// With [TrayPopupSizing.content] the window follows the size of the popup's
/// content, up to [TrayPopupConfig.maxSize]; the content gets loose constraints
/// and should size itself (a `Column` with `mainAxisSize: MainAxisSize.min`, a
/// `SizedBox`, ...). With `fixed` the content fills the window.
///
/// Inside [popupBuilder], [TrayPopupScope.of] is the popup. For several popups on
/// one window nest the views: the inner one is the [child] of the outer.
class TrayPopupView extends StatelessWidget {
  const TrayPopupView({
    super.key,
    required this.popup,
    required this.popupBuilder,
    required this.child,
    this.dismissOnEscape = true,
    this.maintainState = true,
  });

  final TrayPopup popup;
  final WidgetBuilder popupBuilder;

  /// Shown whenever the popup is not open.
  final Widget child;

  /// Closes the popup on Escape; see [TrayPopupDismissOnEscape].
  final bool dismissOnEscape;

  /// Keeps [child] alive, with its state (scroll positions, form input,
  /// navigation), while the popup is open: it stays in the tree, unseen, laid
  /// out at the size it had, with its animations paused and without focus. With
  /// false it is removed and built again when the popup closes.
  final bool maintainState;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: popup.isVisible,
      child: child,
      builder: (context, open, closed) {
        Widget? content;
        if (open) {
          content = TrayPopupScope(
            popup: popup,
            child: Builder(builder: popupBuilder),
          );
          if (dismissOnEscape) {
            content = TrayPopupDismissOnEscape(popup: popup, child: content);
          }
          if (popup.config.sizing == TrayPopupSizing.content) {
            content = _FitToContent(popup: popup, child: content);
          }
        }
        if (!maintainState) {
          return content ?? closed!;
        }
        // The child keeps its place in the tree (first of the stack) so that
        // its state survives the popup opening.
        return Stack(
          fit: StackFit.expand,
          children: [
            Offstage(
              offstage: open,
              child: TickerMode(
                enabled: !open,
                child: ExcludeFocus(
                  excluding: open,
                  child: _KeepSize(open: open, child: closed!),
                ),
              ),
            ),
            ?content,
          ],
        );
      },
    );
  }
}

// Lays the child out at the size it had while the popup was closed, so that
// the popup's (usually smaller) window does not relayout it, or break a layout
// that depends on its size.
class _KeepSize extends StatefulWidget {
  const _KeepSize({required this.open, required this.child});

  final bool open;
  final Widget child;

  @override
  State<_KeepSize> createState() => _KeepSizeState();
}

class _KeepSizeState extends State<_KeepSize> {
  BoxConstraints? _last;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (!widget.open) {
          _last = constraints;
        }
        final use = _last ?? constraints;
        // The same widgets whether open or not, or the child's state is lost.
        return OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: use.maxWidth,
          maxWidth: use.maxWidth,
          minHeight: use.maxHeight,
          maxHeight: use.maxHeight,
          child: widget.child,
        );
      },
    );
  }
}

/// Gives the popup in [TrayPopupView.popupBuilder]'s subtree to
/// [TrayPopupScope.of], so its content can close or promote it without being
/// handed the popup.
class TrayPopupScope extends InheritedWidget {
  const TrayPopupScope({super.key, required this.popup, required super.child});

  final TrayPopup popup;

  /// The popup the content is shown in; throws if there is none.
  static TrayPopup of(BuildContext context) {
    final popup = maybeOf(context);
    assert(popup != null, 'No TrayPopupScope above this context.');
    return popup!;
  }

  static TrayPopup? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TrayPopupScope>()?.popup;

  @override
  bool updateShouldNotify(TrayPopupScope oldWidget) =>
      !identical(popup, oldWidget.popup);
}

// Lays the content out at its own size, whatever the window's, and tells the
// popup that size so the window can follow.
class _FitToContent extends StatelessWidget {
  const _FitToContent({required this.popup, required this.child});

  final TrayPopup popup;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final config = popup.config;
    return OverflowBox(
      alignment: Alignment.topLeft,
      minWidth: 0,
      minHeight: 0,
      maxWidth: config.maxSize.width,
      maxHeight: config.maxSize.height,
      child: _Measure(onSize: popup.resize, child: child),
    );
  }
}

class _Measure extends SingleChildRenderObjectWidget {
  const _Measure({required this.onSize, required super.child});

  final ValueChanged<Size> onSize;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMeasure(onSize);

  @override
  void updateRenderObject(BuildContext context, _RenderMeasure renderObject) {
    renderObject.onSize = onSize;
  }
}

class _RenderMeasure extends RenderProxyBox {
  _RenderMeasure(this.onSize);

  ValueChanged<Size> onSize;
  Size? _reported;

  @override
  void performLayout() {
    super.performLayout();
    if (size == _reported) {
      return;
    }
    final measured = _reported = size;
    // Not during layout: resizing the window changes the layout.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (attached) {
        onSize(measured);
      }
    });
  }
}
