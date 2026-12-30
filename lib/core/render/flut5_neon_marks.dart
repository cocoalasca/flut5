import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/painting.dart';

import 'flut5_light.dart';
import 'flut5_mark_list.dart';
import 'flut5_neon_look.dart';
import 'flut5_render_item.dart';
import 'flut5_traced_path.dart';
import 'items/flut5_circle_render_item.dart';
import 'items/flut5_ellipse_render_item.dart';
import 'items/flut5_marks_render_item.dart';
import 'items/flut5_path_render_item.dart';
import 'items/flut5_rect_render_item.dart';

/// The marks of an item in a `beginNeon()` group: those that are filled, and
/// those drawn with the stroke, which it makes light and tubes of.
class Flut5NeonMarks(final MarksRenderItem _item) {
  /// The filled ones, or `null` if there are none.
  late final MarksRenderItem? fills = _strokeCount == 0
      ? _item
      : _strokeCount == _item.count
      ? null
      : _only(strokes: false);

  late final MarksRenderItem? _strokes = _strokeCount == 0
      ? null
      : _strokeCount == _item.count
      ? _item
      : _only(strokes: true);

  /// How wide the widest stroke is, or -1 if there is none.
  double get widest => _seen.widest;
  int get _strokeCount => _seen.count;
  late final ({int count, double widest}) _seen = _look();

  bool _isStroke(int kind) =>
      _item.holdsPoints ||
      Flut5MarkList.isOutline(kind) ||
      Flut5MarkList.isLine(kind);

  static double _widthOf(int kind, Float32List numbers, int at) =>
      kind == Flut5MarkList.dot
      ? 2 * numbers[at + 2]
      : numbers[at + Flut5MarkList.sizes[kind] - 1];

  ({int count, double widest}) _look() {
    final words = _item.words, numbers = _item.numbers;
    var at = _item.firstNumber, count = 0, widest = -1.0;
    for (var word = _item.firstWord; word < _item.wordEnd; word += 2) {
      final kind = words[word];
      if (_isStroke(kind)) {
        count++;
        widest = math.max(widest, _widthOf(kind, numbers, at));
      }
      at += Flut5MarkList.sizes[kind];
    }
    return (count: count, widest: widest);
  }

  MarksRenderItem _only({required bool strokes}) {
    final words = _item.words, numbers = _item.numbers;
    final kept = _MarkWriter(_item.count, _numberCount);
    var at = _item.firstNumber;
    for (var word = _item.firstWord; word < _item.wordEnd; word += 2) {
      final kind = words[word];
      if (_isStroke(kind) == strokes) {
        kept.copy(kind, words[word + 1], numbers, at);
      }
      at += Flut5MarkList.sizes[kind];
    }
    return kept.take(_item.mode, holdsPoints: _item.holdsPoints)!;
  }

  late final int _numberCount = _countNumbers();

  int _countNumbers() {
    var count = 0;
    for (var word = _item.firstWord; word < _item.wordEnd; word += 2) {
      count += Flut5MarkList.sizes[_item.words[word]];
    }
    return count;
  }

  // ── Light ─────────────────────────────────────────────────────────────

  /// Adds the light of the strokes to [out], not blurred yet.
  /// The group shows them [scale] times as large, draws the light on pixels of
  /// which there are at least [leastPixels] in a unit, and blurs it by [blur].
  void addGlowTo(
    List<Flut5RenderItem> out,
    Flut5NeonLook look, {
    required double scale,
    required double leastPixels,
    required double blur,
  }) {
    final item = _strokes;
    if (item == null) return;
    final words = item.words, numbers = item.numbers;
    final glow = _MarkWriter(item.count, _numberCount);
    final pixel = 1 / leastPixels, spread = look.spread / scale;
    // A corner that is this much too round looks the same once it is blurred.
    final unseen = blur / scale * _unseenShare;
    var at = item.firstNumber;
    for (var word = item.firstWord; word < item.wordEnd; word += 2) {
      final kind = words[word], color = words[word + 1];
      final wide = _widthOf(kind, numbers, at) + 2 * spread, half = wide / 2;
      final a = numbers[at], b = numbers[at + 1], c = numbers[at + 2];
      final size = Flut5MarkList.sizes[kind];

      // What no mark can be: with a hole that is smaller than a pixel, or with
      // other corners.
      Flut5RenderItem? apart;
      // Outlines that leave nothing free inside of them any more are filled.
      switch (kind) {
        case Flut5MarkList.dot:
          glow.add(kind, color, a, b, half);
        case Flut5MarkList.ring:
          if (c <= half) {
            glow.add(Flut5MarkList.dot, color, a, b, c + half);
          } else if (c - half < pixel) {
            final paint = _paintOf(color, wide);
            apart = CircleRenderItem(Offset(a, b), c, null, paint);
          } else {
            glow.add(kind, color, a, b, c, wide);
          }
        case Flut5MarkList.frame || Flut5MarkList.hoop:
          final d = numbers[at + 3];
          final short = math.min(c - a, d - b), long = math.max(c - a, d - b);
          final isRect = kind == Flut5MarkList.frame;
          if (short <= wide) {
            glow.add(
              isRect ? Flut5MarkList.box : Flut5MarkList.oval,
              color,
              a - half,
              b - half,
              c + half,
              d + half,
            );
          } else if (isRect
              ? short - wide < pixel
              // The ends of a flat one bend too sharply for a single band.
              : short * short / long / 2 - half < pixel / 2) {
            final box = Rect.fromLTRB(a, b, c, d);
            final paint = _paintOf(color, wide);
            apart = isRect
                ? RectRenderItem(box, null, null, paint)
                : EllipseRenderItem(box, null, paint);
          } else {
            glow.add(kind, color, a, b, c, d, wide);
          }
        case Flut5MarkList.cardFrame:
          final d = numbers[at + 3], radius = numbers[at + 4];
          // A mark is as round on its inner side.
          final leastRadius = half + pixel * 1.001;
          final short = math.min(c - a, d - b);
          if (short <= wide) {
            glow.add(
              Flut5MarkList.card,
              color,
              a - half,
              b - half,
              c + half,
              d + half,
              radius + half,
            );
          } else if (radius >= leastRadius) {
            glow.add(kind, color, a, b, c, d, radius, wide);
          } else if (leastRadius - radius <= unseen &&
              2 * leastRadius <= short) {
            glow.add(kind, color, a, b, c, d, leastRadius, wide);
          } else {
            final card = RRect.fromLTRBR(a, b, c, d, Radius.circular(radius));
            final paint = _paintOf(color, wide);
            apart = RectRenderItem(Rect.zero, card, null, paint);
          }
        case Flut5MarkList.turnedFrame:
          final sideY = numbers[at + 3], halfHeight = numbers[at + 4];
          final halfWidth = math.sqrt(c * c + sideY * sideY);
          final short = 2 * math.min(halfWidth, halfHeight);
          if (short <= wide) {
            final longer = 1 + half / halfWidth;
            glow.add(
              Flut5MarkList.turnedBox,
              color,
              a,
              b,
              c * longer,
              sideY * longer,
              halfHeight + half,
            );
          } else if (short - wide < pixel) {
            final down = halfHeight / halfWidth;
            final downX = -sideY * down, downY = c * down;
            final corners = Float32List.fromList([
              ...[a - c - downX, b - sideY - downY],
              ...[a + c - downX, b + sideY - downY],
              ...[a + c + downX, b + sideY + downY],
              ...[a - c + downX, b - sideY + downY],
            ]);
            apart = _polygon(corners, _paintOf(color, wide));
          } else {
            glow.add(kind, color, a, b, c, sideY, halfHeight, wide);
          }
        case Flut5MarkList.triangleFrame:
          // Marks have sharp corners.
          final corners = Float32List(6)..setRange(0, 6, numbers, at);
          final paint = _paintOf(color, wide)..strokeJoin = StrokeJoin.round;
          apart = _polygon(corners, paint);
        default:
          final d = numbers[at + 3];
          var more = 0.0;
          if (kind == Flut5MarkList.line + StrokeCap.butt.index) {
            // A flat end has light in front of it as well.
            final alongX = c - a, alongY = d - b;
            final length = math.sqrt(alongX * alongX + alongY * alongY);
            if (length > 0) more = spread / length;
          }
          final moreX = (c - a) * more, moreY = (d - b) * more;
          glow.add(
            kind,
            color,
            a - moreX,
            b - moreY,
            c + moreX,
            d + moreY,
            wide,
          );
      }
      if (apart != null) {
        final marks = glow.take(BlendMode.srcOver);
        if (marks != null) out.add(marks);
        out.add(apart);
      }
      at += size;
    }
    final marks = glow.take(BlendMode.srcOver);
    if (marks != null) out.add(marks);
  }

  static const double _unseenShare = .35;

  static Paint _paintOf(int color, double width) => Paint()
    ..color = Color(color & 0xFFFFFFFF)
    ..style = PaintingStyle.stroke
    ..strokeWidth = width;

  static PathRenderItem _polygon(Float32List corners, Paint paint) {
    final path = Flut5TracedPath.create()..moveTo(corners[0], corners[1]);
    for (var i = 2; i < corners.length; i += 2) {
      path.lineTo(corners[i], corners[i + 1]);
    }
    path.close();
    return PathRenderItem(path, null, paint, corners: corners);
  }

  // ── Tubes ─────────────────────────────────────────────────────────────

  /// Adds what the tubes get in [round] of [rounds] to [out]. There are [pixels]
  /// in a unit.
  void addTubesTo(
    List<Flut5RenderItem> out,
    Flut5NeonLook look,
    int round,
    int rounds, {
    required double pixels,
  }) {
    final item = _strokes;
    if (item == null) return;
    final words = item.words, numbers = item.numbers, mode = item.mode;
    final hasSteps =
        look.brightness > 0 &&
        Flut5NeonBlend.of(mode, true) != Flut5NeonBlend.none;
    if (!hasSteps) {
      if (round == 0) out.add(item);
      return;
    }
    final turns = _turns ??= _TubeTurns(item, rounds, pixels);
    final from = turns.starts[round], to = turns.starts[round + 1];
    final tubes = _MarkWriter(to - from, turns.numberCounts[round]);
    for (var i = from; i < to; i++) {
      final word = turns.words[i], at = turns.numbers[i];
      final kind = words[word], ink = words[word + 1];
      final steps = turns.stepsOf(i);
      final step = turns.steps[i];
      final white = look.brightness * steps.whites[step];
      final int color;
      if (step > 0 && mode == BlendMode.screen) {
        final before = look.brightness * steps.whites[step - 1];
        final share = Flut5NeonSteps.shareToAdd(white, before);
        color = ((ink >>> 24 & 0xFF) * share).round() << 24 | 0xFFFFFF;
      } else {
        color = _whitened(ink, white);
      }
      tubes.copy(kind, color, numbers, at);
      tubes.narrowLast(steps.widths[step]);
    }
    final drawn = tubes.take(mode, holdsPoints: item.holdsPoints);
    if (drawn != null) out.add(drawn);
    if (round == rounds - 1 && turns.addedCount > 0) {
      out.add(_addedLight(turns, look));
    }
  }

  /// Everything that strokes get which can't be covered, see
  /// [Flut5NeonBlend.add].
  MarksRenderItem _addedLight(_TubeTurns turns, Flut5NeonLook look) {
    final item = _strokes!, words = item.words, numbers = item.numbers;
    final light = _MarkWriter(turns.addedCount, turns.addedNumberCount);
    var at = item.firstNumber, mark = 0;
    for (var word = item.firstWord; word < item.wordEnd; word += 2) {
      final kind = words[word], ink = words[word + 1];
      final steps = Flut5NeonSteps.withCount(turns.counts[mark++]);
      if (_blendOf(item.mode, ink).addsLight) {
        for (var step = 1; step < steps.count; step++) {
          final color = Flut5Light.missing(
            ink,
            look.brightness * steps.whites[step - 1],
            look.brightness * steps.whites[step],
          );
          light.copy(kind, color, numbers, at);
          light.narrowLast(steps.widths[step]);
        }
      }
      at += Flut5MarkList.sizes[kind];
    }
    return light.take(
      BlendMode.plus,
      holdsPoints: item.holdsPoints,
      isLight: Flut5Light.canDraw,
    )!;
  }

  static Flut5NeonBlend _blendOf(BlendMode mode, int ink) =>
      Flut5NeonBlend.of(mode, ink >>> 24 & 0xFF == 0xFF);

  _TubeTurns? _turns;

  static int _whitened(int color, double white) {
    int channel(int shift) {
      final value = color >>> shift & 0xFF;
      return (value + (255 - value) * white).round() << shift;
    }

    return color & 0xFF000000 | channel(16) | channel(8) | channel(0);
  }
}

/// Which marks of an item are drawn in which round, so that one thick stroke
/// doesn't have all the thin ones looked at in each of its twelve.
class _TubeTurns(MarksRenderItem item, int rounds, double pixels) {
  /// Where the marks of each round start in the lists below.
  final Int32List starts = Int32List(rounds + 1);
  final Int32List numberCounts = Int32List(rounds);

  /// Where each mark is in the item, and which of how many steps it is drawn in.
  late final Int32List words;
  late final Int32List numbers;
  late final Uint8List steps;
  late final Uint8List _counts;

  /// In how many steps each mark of the item is drawn.
  final Uint8List counts = Uint8List(item.count);

  /// How many marks add light in the end, and how many numbers they take.
  int addedCount = 0;
  int addedNumberCount = 0;

  this {
    final marks = item.words, sizes = Flut5MarkList.sizes;
    final adds = Uint8List(item.count);
    var at = item.firstNumber, mark = 0;
    for (var word = item.firstWord; word < item.wordEnd; word += 2) {
      final kind = marks[word], size = sizes[kind];
      final width = Flut5NeonMarks._widthOf(kind, item.numbers, at);
      final count = Flut5NeonSteps.of(width * pixels).count;
      if (Flut5NeonMarks._blendOf(item.mode, marks[word + 1]).addsLight) {
        adds[mark] = 1;
        addedCount += count - 1;
        addedNumberCount += (count - 1) * size;
      }
      counts[mark] = count;
      for (var step = 0; step < (adds[mark] == 1 ? 1 : count); step++) {
        final round = step * rounds ~/ count;
        starts[round + 1]++;
        numberCounts[round] += size;
      }
      mark++;
      at += size;
    }
    for (var round = 0; round < rounds; round++) {
      starts[round + 1] += starts[round];
    }
    final total = starts[rounds], next = Int32List.fromList(starts);
    words = Int32List(total);
    numbers = Int32List(total);
    steps = Uint8List(total);
    _counts = Uint8List(total);
    at = item.firstNumber;
    mark = 0;
    for (var word = item.firstWord; word < item.wordEnd; word += 2) {
      final count = counts[mark];
      for (var step = 0; step < (adds[mark] == 1 ? 1 : count); step++) {
        final to = next[step * rounds ~/ count]++;
        words[to] = word;
        numbers[to] = at;
        steps[to] = step;
        _counts[to] = count;
      }
      mark++;
      at += sizes[marks[word]];
    }
  }

  Flut5NeonSteps stepsOf(int i) => Flut5NeonSteps.withCount(_counts[i]);
}

/// Room for a known number of marks.
class _MarkWriter(int marks, int numbers) {
  final Int32List _words = Int32List(2 * marks);
  final Float32List _numbers = Float32List(numbers);
  int _word = 0;
  int _number = 0;

  void add(
    int kind,
    int color,
    double a,
    double b,
    double c, [
    double d = 0,
    double e = 0,
    double f = 0,
  ]) {
    _words[_word++] = kind;
    _words[_word++] = color;
    final numbers = _numbers, at = _number, size = Flut5MarkList.sizes[kind];
    numbers[at] = a;
    numbers[at + 1] = b;
    numbers[at + 2] = c;
    if (size > 3) numbers[at + 3] = d;
    if (size > 4) numbers[at + 4] = e;
    if (size > 5) numbers[at + 5] = f;
    _number = at + size;
  }

  /// Adds the mark whose numbers start at [from] of [numbers].
  void copy(int kind, int color, Float32List numbers, int from) {
    _words[_word++] = kind;
    _words[_word++] = color;
    final own = _numbers, size = Flut5MarkList.sizes[kind];
    for (var i = 0; i < size; i++) {
      own[_number + i] = numbers[from + i];
    }
    _number += size;
  }

  /// Makes the last mark's stroke that [share] as wide. Of a point that is its
  /// radius.
  void narrowLast(double share) => _numbers[_number - 1] *= share;

  int _firstWord = 0;
  int _firstNumber = 0;

  /// An item of the marks added since this was last asked for, or `null` if
  /// there are none.
  MarksRenderItem? take(
    BlendMode mode, {
    bool holdsPoints = false,
    bool isLight = false,
  }) {
    if (_word == _firstWord) return null;
    final item = MarksRenderItem(
      _words,
      _numbers,
      mode,
      firstWord: _firstWord,
      wordEnd: _word,
      firstNumber: _firstNumber,
      holdsPoints: holdsPoints,
      isLight: isLight,
    );
    _firstWord = _word;
    _firstNumber = _number;
    return item;
  }
}
