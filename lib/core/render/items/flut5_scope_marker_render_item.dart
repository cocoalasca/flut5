import '../flut5_render_item.dart';

/// Where a `beginPixelate()` or `beginBlur()` scope starts or ends in the render
/// queue.
///
/// A replay that comes across one may go on with another canvas, or on pixels of
/// another size: see `Flut5ScopePasses`.
abstract class ScopeMarkerRenderItem() extends Flut5RenderItem {
  /// Whether a scope starts here. If not, one ends.
  bool get begins => true;
}
