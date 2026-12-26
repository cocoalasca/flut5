import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

/// Small images side by side on a large one, to read the pixels of all of them
/// at once.
///
/// Each time pixels are read, the app and the GPU wait for each other. A label
/// here and there is an image of its own, so a sketch may have hundreds.
class Flut5ImageSheet() {
  /// Larger images are read by themselves.
  static const int longestSide = 256;

  static const int _width = 1024;
  static const int _mostRows = 1024;

  final List<_Place> _places = [];

  // Where the next one goes, in rows as high as the highest in them.
  int _left = 0;
  int _top = 0;
  int _rowHeight = 0;

  bool get isEmpty => _places.isEmpty;

  /// The images on it, in order, and the clones it draws. Those are for whoever
  /// reads it to dispose of.
  Iterable<ui.Image> get images => _places.map((place) => place.image);
  Iterable<ui.Image> get clones => _places.map((place) => place.clone);

  static bool suits(ui.Image image) =>
      image.width <= longestSide && image.height <= longestSide;

  /// Puts [image] on it. Returns whether there was room.
  bool add(ui.Image image) {
    if (_left + image.width > _width) {
      _left = 0;
      _top += _rowHeight;
      _rowHeight = 0;
    }
    if (_top + image.height > _mostRows) return false;
    _places.add(_Place(image, image.clone(), _left, _top));
    _left += image.width;
    _rowHeight = math.max(_rowHeight, image.height);
    return true;
  }

  /// The premultiplied pixels of each of [images], in the same order.
  Future<List<Uint8List>> read() async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    for (final place in _places) {
      final corner = ui.Offset(place.left.toDouble(), place.top.toDouble());
      canvas.drawImage(place.clone, corner, _copyPaint);
    }
    final picture = recorder.endRecording();
    // Images in few different sizes are made faster.
    var rows = 64;
    while (rows < _top + _rowHeight) {
      rows *= 2;
    }
    ui.Image? sheet;
    try {
      sheet = await picture.toImage(_width, rows);
      final pixels = await sheet.toByteData();
      return [for (final place in _places) _cut(pixels!, place)];
    } finally {
      picture.dispose();
      sheet?.dispose();
    }
  }

  static Uint8List _cut(ByteData pixels, _Place place) {
    final rowLength = 4 * place.image.width, rows = place.image.height;
    final all = pixels.buffer.asUint8List(pixels.offsetInBytes);
    final cut = Uint8List(rowLength * rows);
    for (var row = 0; row < rows; row++) {
      final from = 4 * ((place.top + row) * _width + place.left);
      cut.setRange(row * rowLength, (row + 1) * rowLength, all, from);
    }
    return cut;
  }

  static final ui.Paint _copyPaint = ui.Paint()
    ..blendMode = ui.BlendMode.src
    ..filterQuality = ui.FilterQuality.none
    ..isAntiAlias = false;
}

class _Place(
  final ui.Image image,
  final ui.Image clone,
  final int left,
  final int top,
);
