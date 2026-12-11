import 'dart:typed_data';
import 'dart:ui' as ui;

/// Non-intrusive [Canvas] proxy that forwards every call to [_inner] while
/// recording exact per-frame draw and state call counts.
///
/// Always used on a single post-window replay into a throwaway
/// [ui.PictureRecorder] so live FPS measurements pay zero proxy overhead.
class CountingCanvas(final ui.Canvas _inner) implements ui.Canvas {
  int drawPathCount = 0;
  int drawCircleCount = 0;
  int drawRectCount = 0;
  int drawRRectCount = 0;
  int drawDRRectCount = 0;
  int drawOvalCount = 0;
  int drawArcCount = 0;
  int drawLineCount = 0;
  int drawPointsCount = 0;
  int drawRawPointsCount = 0;
  int drawAtlasCount = 0;
  int drawRawAtlasCount = 0;
  int drawImageCount = 0;
  int drawImageRectCount = 0;
  int drawImageNineCount = 0;
  int drawParagraphCount = 0;
  int drawVerticesCount = 0;
  int drawColorCount = 0;
  int drawPaintCount = 0;
  int drawPictureCount = 0;
  int drawShadowCount = 0;
  int drawOtherCount = 0;

  int saveCount = 0;
  int saveLayerCount = 0;
  int restoreCount = 0;
  int clipRectCount = 0;
  int clipRRectCount = 0;
  int clipPathCount = 0;
  int transformOpsCount = 0;

  int get totalDrawCalls =>
      drawPathCount +
      drawCircleCount +
      drawRectCount +
      drawRRectCount +
      drawDRRectCount +
      drawOvalCount +
      drawArcCount +
      drawLineCount +
      drawPointsCount +
      drawRawPointsCount +
      drawAtlasCount +
      drawRawAtlasCount +
      drawImageCount +
      drawImageRectCount +
      drawImageNineCount +
      drawParagraphCount +
      drawVerticesCount +
      drawColorCount +
      drawPaintCount +
      drawPictureCount +
      drawShadowCount +
      drawOtherCount;

  int get totalStateCalls =>
      saveCount +
      saveLayerCount +
      restoreCount +
      clipRectCount +
      clipRRectCount +
      clipPathCount +
      transformOpsCount;

  int get totalCanvasCalls => totalDrawCalls + totalStateCalls;

  Map<String, Object> toJson() => {
    'total_canvas_calls': totalCanvasCalls,
    'total_draw_calls': totalDrawCalls,
    'draw_breakdown': {
      if (drawPathCount > 0) 'drawPath': drawPathCount,
      if (drawCircleCount > 0) 'drawCircle': drawCircleCount,
      if (drawRectCount > 0) 'drawRect': drawRectCount,
      if (drawRRectCount > 0) 'drawRRect': drawRRectCount,
      if (drawDRRectCount > 0) 'drawDRRect': drawDRRectCount,
      if (drawOvalCount > 0) 'drawOval': drawOvalCount,
      if (drawArcCount > 0) 'drawArc': drawArcCount,
      if (drawLineCount > 0) 'drawLine': drawLineCount,
      if (drawPointsCount > 0) 'drawPoints': drawPointsCount,
      if (drawRawPointsCount > 0) 'drawRawPoints': drawRawPointsCount,
      if (drawAtlasCount > 0) 'drawAtlas': drawAtlasCount,
      if (drawRawAtlasCount > 0) 'drawRawAtlas': drawRawAtlasCount,
      if (drawImageCount > 0) 'drawImage': drawImageCount,
      if (drawImageRectCount > 0) 'drawImageRect': drawImageRectCount,
      if (drawImageNineCount > 0) 'drawImageNine': drawImageNineCount,
      if (drawParagraphCount > 0) 'drawParagraph': drawParagraphCount,
      if (drawVerticesCount > 0) 'drawVertices': drawVerticesCount,
      if (drawColorCount > 0) 'drawColor': drawColorCount,
      if (drawPaintCount > 0) 'drawPaint': drawPaintCount,
      if (drawPictureCount > 0) 'drawPicture': drawPictureCount,
      if (drawShadowCount > 0) 'drawShadow': drawShadowCount,
      if (drawOtherCount > 0) 'drawOther': drawOtherCount,
    },
    'state_calls': {
      'save': saveCount,
      'saveLayer': saveLayerCount,
      'restore': restoreCount,
      'clipRect': clipRectCount,
      'clipRRect': clipRRectCount,
      'clipPath': clipPathCount,
      'transform_ops': transformOpsCount,
    },
  };

  @override
  void save() {
    saveCount++;
    _inner.save();
  }

  @override
  void saveLayer(ui.Rect? bounds, ui.Paint paint) {
    saveLayerCount++;
    _inner.saveLayer(bounds, paint);
  }

  @override
  void restore() {
    restoreCount++;
    _inner.restore();
  }

  @override
  void restoreToCount(int count) {
    restoreCount++;
    _inner.restoreToCount(count);
  }

  @override
  int getSaveCount() => _inner.getSaveCount();

  @override
  void translate(double dx, double dy) {
    transformOpsCount++;
    _inner.translate(dx, dy);
  }

  @override
  void scale(double sx, [double? sy]) {
    transformOpsCount++;
    _inner.scale(sx, sy);
  }

  @override
  void rotate(double radians) {
    transformOpsCount++;
    _inner.rotate(radians);
  }

  @override
  void skew(double sx, double sy) {
    transformOpsCount++;
    _inner.skew(sx, sy);
  }

  @override
  void transform(Float64List matrix4) {
    transformOpsCount++;
    _inner.transform(matrix4);
  }

  @override
  Float64List getTransform() => _inner.getTransform();

  @override
  void clipRect(
    ui.Rect rect, {
    ui.ClipOp clipOp = ui.ClipOp.intersect,
    bool doAntiAlias = true,
  }) {
    clipRectCount++;
    _inner.clipRect(rect, clipOp: clipOp, doAntiAlias: doAntiAlias);
  }

  @override
  void clipRRect(ui.RRect rrect, {bool doAntiAlias = true}) {
    clipRRectCount++;
    _inner.clipRRect(rrect, doAntiAlias: doAntiAlias);
  }

  @override
  void clipRSuperellipse(
    ui.RSuperellipse rsuperellipse, {
    bool doAntiAlias = true,
  }) {
    clipRRectCount++;
    _inner.clipRSuperellipse(rsuperellipse, doAntiAlias: doAntiAlias);
  }

  @override
  void clipPath(ui.Path path, {bool doAntiAlias = true}) {
    clipPathCount++;
    _inner.clipPath(path, doAntiAlias: doAntiAlias);
  }

  @override
  ui.Rect getLocalClipBounds() => _inner.getLocalClipBounds();

  @override
  ui.Rect getDestinationClipBounds() => _inner.getDestinationClipBounds();

  @override
  void drawColor(ui.Color color, ui.BlendMode blendMode) {
    drawColorCount++;
    _inner.drawColor(color, blendMode);
  }

  @override
  void drawLine(ui.Offset p1, ui.Offset p2, ui.Paint paint) {
    drawLineCount++;
    _inner.drawLine(p1, p2, paint);
  }

  @override
  void drawPaint(ui.Paint paint) {
    drawPaintCount++;
    _inner.drawPaint(paint);
  }

  @override
  void drawRect(ui.Rect rect, ui.Paint paint) {
    drawRectCount++;
    _inner.drawRect(rect, paint);
  }

  @override
  void drawRRect(ui.RRect rrect, ui.Paint paint) {
    drawRRectCount++;
    _inner.drawRRect(rrect, paint);
  }

  @override
  void drawDRRect(ui.RRect outer, ui.RRect inner, ui.Paint paint) {
    drawDRRectCount++;
    _inner.drawDRRect(outer, inner, paint);
  }

  @override
  void drawRSuperellipse(ui.RSuperellipse rsuperellipse, ui.Paint paint) {
    drawOtherCount++;
    _inner.drawRSuperellipse(rsuperellipse, paint);
  }

  @override
  void drawOval(ui.Rect rect, ui.Paint paint) {
    drawOvalCount++;
    _inner.drawOval(rect, paint);
  }

  @override
  void drawCircle(ui.Offset c, double radius, ui.Paint paint) {
    drawCircleCount++;
    _inner.drawCircle(c, radius, paint);
  }

  @override
  void drawArc(
    ui.Rect rect,
    double startAngle,
    double sweepAngle,
    bool useCenter,
    ui.Paint paint,
  ) {
    drawArcCount++;
    _inner.drawArc(rect, startAngle, sweepAngle, useCenter, paint);
  }

  @override
  void drawPath(ui.Path path, ui.Paint paint) {
    drawPathCount++;
    _inner.drawPath(path, paint);
  }

  @override
  void drawImage(ui.Image image, ui.Offset offset, ui.Paint paint) {
    drawImageCount++;
    _inner.drawImage(image, offset, paint);
  }

  @override
  void drawImageRect(
    ui.Image image,
    ui.Rect src,
    ui.Rect dst,
    ui.Paint paint,
  ) {
    drawImageRectCount++;
    _inner.drawImageRect(image, src, dst, paint);
  }

  @override
  void drawImageNine(
    ui.Image image,
    ui.Rect center,
    ui.Rect dst,
    ui.Paint paint,
  ) {
    drawImageNineCount++;
    _inner.drawImageNine(image, center, dst, paint);
  }

  @override
  void drawPicture(ui.Picture picture) {
    drawPictureCount++;
    _inner.drawPicture(picture);
  }

  @override
  void drawParagraph(ui.Paragraph paragraph, ui.Offset offset) {
    drawParagraphCount++;
    _inner.drawParagraph(paragraph, offset);
  }

  @override
  void drawPoints(
    ui.PointMode pointMode,
    List<ui.Offset> points,
    ui.Paint paint,
  ) {
    drawPointsCount++;
    _inner.drawPoints(pointMode, points, paint);
  }

  @override
  void drawRawPoints(
    ui.PointMode pointMode,
    Float32List points,
    ui.Paint paint,
  ) {
    drawRawPointsCount++;
    _inner.drawRawPoints(pointMode, points, paint);
  }

  @override
  void drawVertices(
    ui.Vertices vertices,
    ui.BlendMode blendMode,
    ui.Paint paint,
  ) {
    drawVerticesCount++;
    _inner.drawVertices(vertices, blendMode, paint);
  }

  @override
  void drawAtlas(
    ui.Image atlas,
    List<ui.RSTransform> transforms,
    List<ui.Rect> rects,
    List<ui.Color>? colors,
    ui.BlendMode? blendMode,
    ui.Rect? cullRect,
    ui.Paint paint,
  ) {
    drawAtlasCount++;
    _inner.drawAtlas(
      atlas,
      transforms,
      rects,
      colors,
      blendMode,
      cullRect,
      paint,
    );
  }

  @override
  void drawRawAtlas(
    ui.Image atlas,
    Float32List rstTransforms,
    Float32List rects,
    Int32List? colors,
    ui.BlendMode? blendMode,
    ui.Rect? cullRect,
    ui.Paint paint,
  ) {
    drawRawAtlasCount++;
    _inner.drawRawAtlas(
      atlas,
      rstTransforms,
      rects,
      colors,
      blendMode,
      cullRect,
      paint,
    );
  }

  @override
  void drawShadow(
    ui.Path path,
    ui.Color color,
    double elevation,
    bool transparentOccluder,
  ) {
    drawShadowCount++;
    _inner.drawShadow(path, color, elevation, transparentOccluder);
  }
}
