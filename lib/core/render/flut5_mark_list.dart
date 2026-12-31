import 'dart:typed_data';
import 'dart:ui' show BlendMode, StrokeCap;

import 'items/flut5_marks_render_item.dart';

/// Points, lines, rects, circles and ellipses of plain colours as bare numbers,
/// in the order they were drawn.
///
/// For browsers, where a mesh takes them all in one canvas call anyway. A paint
/// and an item for each would only be made to be read once: in debug mode they
/// took half of the time of a sketch with 20,000 points of many colours.
///
/// Each mark is two words, what it is and its colour as ARGB, and as many
/// numbers as that takes: see the constants.
class Flut5MarkList() {
  /// A point, or a filled circle: x, y and radius.
  static const int dot = 0;

  /// The outline of a circle: x, y, radius and width.
  static const int ring = 1;

  /// A line whose ends are flat, one with round ends and one with square ends, in
  /// the order of [StrokeCap]: both ends as x and y, and the width.
  static const int line = 2;

  /// A filled rect: left, top, right and bottom.
  static const int box = 5;

  /// The outline of a rect with sharp corners: left, top, right, bottom and
  /// width.
  static const int frame = 6;

  /// A filled ellipse: left, top, right and bottom.
  static const int oval = 7;

  /// The outline of an ellipse: left, top, right, bottom and width.
  static const int hoop = 8;

  /// A filled rect with round corners: left, top, right, bottom and radius.
  static const int card = 9;

  /// The outline of one: left, top, right, bottom, radius and width.
  static const int cardFrame = 10;

  /// A filled rect that is turned: x and y of its middle, the way from there to
  /// the middle of its right side, and half its height.
  static const int turnedBox = 11;

  /// The outline of one with sharp corners: the same and the width.
  static const int turnedFrame = 12;

  /// A filled triangle: x and y of its three corners.
  static const int triangle = 13;

  /// The outline of one with sharp corners: the same and the width.
  static const int triangleFrame = 14;

  /// A filled ellipse that is turned: the numbers of a [turnedBox] around it.
  static const int turnedOval = 15;

  /// The outline of one: the same and the width.
  static const int turnedHoop = 16;

  /// A filled rect with round corners that is turned: the numbers of a
  /// [turnedBox] and the radius.
  static const int turnedCard = 17;

  /// The outline of one: the same and the width.
  static const int turnedCardFrame = 18;

  /// How many numbers each of them takes.
  static const List<int> sizes = [
    ...[3, 4, 5, 5, 5, 4, 5, 4, 5, 5, 6, 5, 6, 6, 7],
    ...[5, 6, 6, 7],
  ];

  /// Whether [kind] is the outline of a shape. One that is filled as well is two
  /// marks, first the filled one and then this with the same numbers.
  static bool isOutline(int kind) => switch (kind) {
    ring || frame || hoop || cardFrame || turnedFrame || triangleFrame => true,
    turnedHoop || turnedCardFrame => true,
    _ => false,
  };

  static bool isLine(int kind) => kind >= line && kind < box;

  /// Whether [kind] is one with a middle and the way to its right side.
  static bool isTurned(int kind) =>
      kind >= turnedOval || kind == turnedBox || kind == turnedFrame;

  /// Whether [outline] goes around what [filled] fills.
  static bool goesAround(int outline, int filled) =>
      outline == filled + 1 && isOutline(outline);

  static const int _mostNumbers = 7;

  /// Marks in one item. A mesh that is full is only drawn between two items.
  static const int _mostMarks = 8192;

  /// Room for the marks of a frame. New in each, so that an item which is kept
  /// longer stays as it is.
  Int32List _words = Int32List(0);
  Float32List _numbers = Float32List(0);
  int _wordsInLastFrame = 0;
  int _numbersInLastFrame = 0;
  int _wordsInFrame = 0;
  int _numbersInFrame = 0;

  // Where the open item starts, and where the next mark goes.
  int _firstWord = 0;
  int _firstNumber = 0;
  int _word = 0;
  int _number = 0;

  bool get isEmpty => _word == _firstWord;
  bool get isNotEmpty => _word != _firstWord;
  bool get isFull => _word - _firstWord >= 2 * _mostMarks;

  /// Forgets everything, for the next frame.
  void clear() {
    if (_words.isEmpty) return;
    _wordsInLastFrame = _wordsInFrame + _word - _firstWord;
    _numbersInLastFrame = _numbersInFrame + _number - _firstNumber;
    _wordsInFrame = _numbersInFrame = 0;
    _words = Int32List(0);
    _numbers = Float32List(0);
    _firstWord = _firstNumber = _word = _number = 0;
  }

  void _makeRoom() {
    final words = _word - _firstWord, numbers = _number - _firstNumber;
    final wordRoom = _roomFor(words + 2, _wordsInLastFrame - _wordsInFrame);
    final numberRoom = _roomFor(
      numbers + _mostNumbers,
      _numbersInLastFrame - _numbersInFrame,
    );
    _words = Int32List(wordRoom)..setRange(0, words, _words, _firstWord);
    _numbers = Float32List(numberRoom)
      ..setRange(0, numbers, _numbers, _firstNumber);
    _firstWord = _firstNumber = 0;
    _word = words;
    _number = numbers;
  }

  static int _roomFor(int needed, int expected) {
    final room = 2 * needed;
    return (room > expected ? room : expected) + 64;
  }

  void _start(int kind, int color) {
    if (_word + 2 > _words.length || _number + _mostNumbers > _numbers.length) {
      _makeRoom();
    }
    final words = _words, word = _word;
    words[word] = kind;
    words[word + 1] = color;
    _word = word + 2;
  }

  void addDot(double x, double y, double radius, int color) {
    _start(dot, color);
    final numbers = _numbers, at = _number;
    numbers[at] = x;
    numbers[at + 1] = y;
    numbers[at + 2] = radius;
    _number = at + 3;
  }

  void addRing(double x, double y, double radius, double width, int color) {
    _start(ring, color);
    final numbers = _numbers, at = _number;
    numbers[at] = x;
    numbers[at + 1] = y;
    numbers[at + 2] = radius;
    numbers[at + 3] = width;
    _number = at + 4;
  }

  /// Adds one of the kinds with four numbers and a [width].
  void addWide(
    int kind,
    double a,
    double b,
    double c,
    double d,
    double width,
    int color,
  ) {
    _start(kind, color);
    final numbers = _numbers, at = _number;
    numbers[at] = a;
    numbers[at + 1] = b;
    numbers[at + 2] = c;
    numbers[at + 3] = d;
    numbers[at + 4] = width;
    _number = at + 5;
  }

  /// Adds one of the kinds with five numbers, and a [width] if it is an outline.
  void addFive(
    int kind,
    double a,
    double b,
    double c,
    double d,
    double e,
    double width,
    int color,
  ) {
    _start(kind, color);
    final numbers = _numbers, at = _number, size = sizes[kind];
    numbers[at] = a;
    numbers[at + 1] = b;
    numbers[at + 2] = c;
    numbers[at + 3] = d;
    numbers[at + 4] = e;
    if (size == 6) numbers[at + 5] = width;
    _number = at + size;
  }

  /// Adds a [turnedCard], or its outline if it has a [width].
  void addTurnedCard(
    double x,
    double y,
    double sideX,
    double sideY,
    double halfHeight,
    double radius,
    double width,
    int color,
  ) {
    _start(width == 0 ? turnedCard : turnedCardFrame, color);
    final numbers = _numbers, at = _number;
    numbers[at] = x;
    numbers[at + 1] = y;
    numbers[at + 2] = sideX;
    numbers[at + 3] = sideY;
    numbers[at + 4] = halfHeight;
    numbers[at + 5] = radius;
    if (width != 0) numbers[at + 6] = width;
    _number = width == 0 ? at + 6 : at + 7;
  }

  /// Adds a triangle, or its outline if it has a [width].
  void addTriangle(
    double ax,
    double ay,
    double bx,
    double by,
    double cx,
    double cy,
    double width,
    int color,
  ) {
    _start(width == 0 ? triangle : triangleFrame, color);
    final numbers = _numbers, at = _number;
    numbers[at] = ax;
    numbers[at + 1] = ay;
    numbers[at + 2] = bx;
    numbers[at + 3] = by;
    numbers[at + 4] = cx;
    numbers[at + 5] = cy;
    if (width != 0) numbers[at + 6] = width;
    _number = width == 0 ? at + 6 : at + 7;
  }

  /// Adds one of the kinds with four numbers.
  void addFilled(int kind, double a, double b, double c, double d, int color) {
    _start(kind, color);
    final numbers = _numbers, at = _number;
    numbers[at] = a;
    numbers[at + 1] = b;
    numbers[at + 2] = c;
    numbers[at + 3] = d;
    _number = at + 4;
  }

  // ── The newest mark ───────────────────────────────────────────────────

  int get lastKind => _words[_word - 2];

  /// The number at [index] of the newest mark.
  double lastNumber(int index) => _numbers[_number - sizes[lastKind] + index];

  void removeLast() {
    _number -= sizes[lastKind];
    _word -= 2;
  }

  /// The marks since the last call as an item, which blends them with [mode].
  ///
  /// [holdsPoints] as in [MarksRenderItem.holdsPoints].
  MarksRenderItem take(BlendMode mode, {bool holdsPoints = false}) {
    final item = MarksRenderItem(
      _words,
      _numbers,
      mode,
      firstWord: _firstWord,
      wordEnd: _word,
      firstNumber: _firstNumber,
      holdsPoints: holdsPoints,
    );
    _wordsInFrame += _word - _firstWord;
    _numbersInFrame += _number - _firstNumber;
    _firstWord = _word;
    _firstNumber = _number;
    return item;
  }
}
