import 'dart:math' as math;
import 'dart:ui' show Offset, Rect, Size;

/// How the popup lines up with the anchor along the edge it hangs from.
enum TrayPopupAlignment { start, center, end }

/// Which side of the anchor the popup opens on.
enum TrayPopupDirection {
  /// Picks the side facing the middle of the screen: below an icon in a top
  /// menu bar, above one in a bottom taskbar, beside one in a side taskbar.
  auto,
  below,
  above,
  left,
  right,
}

// How far from a display edge an icon can be and still be in a taskbar there.
const double _barReach = 100;

/// The side [TrayPopupDirection.auto] settles on for [anchor] on a display
/// whose usable area is [workArea].
///
/// A taskbar or menu bar is the part of the display outside [workArea], so an
/// anchor beyond one of its sides is sitting in a bar on that side.
///
/// A taskbar that hides itself takes no room from the work area, so its icons
/// are inside it. With the display's [frame] given, an [anchor] that has an
/// extent (an icon, not a point such as the cursor) and sits within
/// [_barReach] of a display edge is taken to be in a bar on that edge.
TrayPopupDirection resolvePopupDirection(
  Rect anchor,
  Rect workArea, {
  Rect? frame,
}) {
  final center = anchor.center;
  if (center.dx < workArea.left) return TrayPopupDirection.right;
  if (center.dx > workArea.right) return TrayPopupDirection.left;
  if (frame != null && !anchor.isEmpty) {
    final edges = <TrayPopupDirection, double>{
      TrayPopupDirection.right: anchor.left - frame.left,
      TrayPopupDirection.left: frame.right - anchor.right,
      TrayPopupDirection.below: anchor.top - frame.top,
      TrayPopupDirection.above: frame.bottom - anchor.bottom,
    };
    final nearest = edges.entries.reduce((a, b) => b.value < a.value ? b : a);
    if (nearest.value <= _barReach) {
      return nearest.key;
    }
  }
  return center.dy < workArea.center.dy
      ? TrayPopupDirection.below
      : TrayPopupDirection.above;
}

/// The top-left corner for a popup of [size] next to [anchor].
///
/// All rectangles share the coordinate system windows are positioned in
/// (global, top-left origin, logical pixels). An [anchor] with no extent, such
/// as the cursor, works the same as an icon. [offset] nudges the result after
/// alignment: `dx` along the anchor's edge, `dy` as the gap away from it, for
/// every direction. [frame] is the display's full rectangle, see
/// [resolvePopupDirection]. The result is kept inside [workArea], [margin] away from its
/// edges along the anchor's side.
Offset computePopupPosition({
  required Rect anchor,
  required Size size,
  required Rect workArea,
  TrayPopupAlignment alignment = TrayPopupAlignment.center,
  TrayPopupDirection direction = TrayPopupDirection.auto,
  Offset offset = Offset.zero,
  double margin = 8,
  Rect? frame,
}) {
  final side = direction == TrayPopupDirection.auto
      ? resolvePopupDirection(anchor, workArea, frame: frame)
      : direction;

  final double x;
  final double y;
  switch (side) {
    case TrayPopupDirection.below:
    case TrayPopupDirection.above:
    case TrayPopupDirection.auto:
      x =
          switch (alignment) {
            TrayPopupAlignment.start => anchor.left,
            TrayPopupAlignment.center => anchor.center.dx - size.width / 2,
            TrayPopupAlignment.end => anchor.right - size.width,
          } +
          offset.dx;
      y = side == TrayPopupDirection.above
          ? anchor.top - size.height - offset.dy
          : anchor.bottom + offset.dy;
    case TrayPopupDirection.left:
    case TrayPopupDirection.right:
      y =
          switch (alignment) {
            TrayPopupAlignment.start => anchor.top,
            TrayPopupAlignment.center => anchor.center.dy - size.height / 2,
            TrayPopupAlignment.end => anchor.bottom - size.height,
          } +
          offset.dx;
      x = side == TrayPopupDirection.left
          ? anchor.left - size.width - offset.dy
          : anchor.right + offset.dy;
  }

  // The side facing the anchor is only kept on screen, so the gap to the bar
  // is the offset and nothing else; the other sides keep the margin.
  final vertical =
      side == TrayPopupDirection.below || side == TrayPopupDirection.above;
  final xMargin = vertical ? margin : 0.0;
  final yMargin = vertical ? 0.0 : margin;
  return Offset(
    _clamp(x, workArea.left + xMargin, workArea.right - xMargin - size.width),
    _clamp(y, workArea.top + yMargin, workArea.bottom - yMargin - size.height),
  );
}

// Unlike num.clamp this tolerates min > max, which is what a popup larger than
// the screen gives: it lines up with the top-left instead of throwing.
double _clamp(double value, double min, double max) =>
    math.max(min, math.min(value, max));
