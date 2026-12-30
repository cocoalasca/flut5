import 'package:flutter/widgets.dart';

import '../flut5_neon_look.dart';
import 'flut5_scope_marker_render_item.dart';

/// Opens a `beginNeon()` group in the render queue.
///
/// Draws nothing itself, and no replay ever comes across one: before that,
/// `Flut5NeonGroups` puts what the group looks like in place of it and of
/// everything up to its [NeonEndRenderItem].
class NeonBeginRenderItem(
  final Flut5NeonLook look, {

  /// How many pixels there are in a logical one around the group.
  required final double pixelRatio,
}) extends ScopeMarkerRenderItem {
  @override
  void execute(Canvas canvas) {}
}

/// Closes the innermost open [NeonBeginRenderItem] group.
class NeonEndRenderItem() extends ScopeMarkerRenderItem {
  @override
  bool get begins => false;

  @override
  void execute(Canvas canvas) {}
}
