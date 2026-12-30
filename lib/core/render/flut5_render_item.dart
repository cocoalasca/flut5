import 'package:flutter/widgets.dart';

import 'flut5_shape_mesh.dart';
import 'flut5_soft_subject.dart';

/// Base class for all drawing commands stored in the Flut5 render queue.
///
/// Contains the data and state necessary to correctly draw the object
/// later in the render pass when the queue is executed.
abstract class Flut5RenderItem() {
  /// Executes the deferred drawing command onto the provided [Canvas].
  void execute(Canvas canvas);

  /// Axis-aligned bounding box of this item's drawn geometry, expressed in the
  /// item's *local* coordinate space (before any queued transform is applied).
  ///
  /// Returns `null` for items that draw no measurable content (transforms,
  /// clips, full-canvas backgrounds). Used by
  /// `Flut5RenderQueue.contentBoundsFrom` to size a scroll-mode container's
  /// content. Stroke width is intentionally ignored — the small inflation is
  /// not worth the per-item cost.
  Rect? get bounds => null;

  /// Everything this item paints, in its local coordinates, for items whose
  /// paint can't be worked out from [bounds] — text, whose glyphs reach past
  /// its layout box. `null` for every other item. Read through
  /// `flut5PaintBounds`, which handles those.
  Rect? get inkBounds => null;

  /// Whether the canvas is back on the transform it had once [execute]
  /// returns, so what a replay read from it still holds for the next item.
  /// Off by default: an item that says nothing is assumed to move it.
  bool get keepsCanvasTransform => false;

  /// Whether it is drawn from an image that has no smaller copies of itself.
  /// Drawn at less than half its size, some of the pixels would be left out.
  bool get isFromSharpImage => false;

  /// Adds everything this item draws to [mesh], where the browser draws it
  /// together with its neighbours, and returns how many canvas calls that
  /// saves. `0` if [mesh] can't take all of it; it is then put back to what
  /// it was before.
  int addToMesh(Flut5ShapeMesh mesh) => 0;

  /// Adds what this item draws on top of [executeUnderRest] to [mesh], like
  /// [addToMesh]. For items that a mesh can't take all of: the rest of them
  /// should still look the way it does in meshes. `0` if there is no such part.
  int addRestToMesh(Flut5ShapeMesh mesh) => 0;

  /// Draws what [addRestToMesh] leaves out.
  void executeUnderRest(Canvas canvas) {}

  /// What is drawn, for an image of it blurred. `null` if it can't be kept as
  /// one, or has another way to be drawn.
  Flut5SoftSubject? get softSubject => null;
}
