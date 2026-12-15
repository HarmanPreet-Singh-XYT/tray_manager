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

/// The side [TrayPopupDirection.auto] settles on for [anchor] on a display
/// whose usable area is [workArea].
///
/// A taskbar or menu bar is the part of the display outside [workArea], so an
/// anchor beyond one of its sides is sitting in a bar on that side.
TrayPopupDirection resolvePopupDirection(Rect anchor, Rect workArea) {
  final center = anchor.center;
  if (center.dx < workArea.left) return TrayPopupDirection.right;
  if (center.dx > workArea.right) return TrayPopupDirection.left;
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
/// every direction. The result is kept inside [workArea], [margin] away from its
/// edges along the anchor's side.
Offset computePopupPosition({
  required Rect anchor,
  required Size size,
  required Rect workArea,
  TrayPopupAlignment alignment = TrayPopupAlignment.center,
  TrayPopupDirection direction = TrayPopupDirection.auto,
  Offset offset = Offset.zero,
  double margin = 8,
}) {
  final side = direction == TrayPopupDirection.auto
      ? resolvePopupDirection(anchor, workArea)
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
