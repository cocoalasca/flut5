import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointMode;

import 'package:flutter/widgets.dart';

import '../flut5_light.dart';
import '../flut5_mark_list.dart';
import '../flut5_render_item.dart';
import '../flut5_shape_mesh.dart';

/// Marks of a [Flut5MarkList] that follow each other, blended with one [mode].
class MarksRenderItem(
  final Int32List words,
  final Float32List numbers,
  final BlendMode mode, {
  required final int firstWord,
  required final int wordEnd,
  required final int firstNumber,

  /// Whether its dots are points, which are drawn with the stroke. Only known in
  /// a `beginNeon()` group. There an item holds no other marks then.
  final bool holdsPoints = false,

  /// Whether they only add light, see [Flut5Light]. The [mode] is
  /// [BlendMode.plus] then.
  final bool isLight = false,
}) extends Flut5RenderItem {
  @override
  late final Rect? bounds = _bounds();

  /// The strokes are in [bounds] already.
  @override
  Rect? get inkBounds => bounds;

  @override
  bool get keepsCanvasTransform => true;

  int get count => (wordEnd - firstWord) ~/ 2;

  /// How wide the smallest of them is where it is narrowest, inside its outline
  /// if it has one.
  double get smallestSize {
    var smallest = double.infinity, at = firstNumber;
    for (var word = firstWord; word < wordEnd; word += 2) {
      final kind = words[word], size = Flut5MarkList.sizes[kind];
      double from(int first, int second) =>
          numbers[at + second] - numbers[at + first];
      final isRound = kind == Flut5MarkList.dot || kind == Flut5MarkList.ring;
      double narrowest;
      if (isRound) {
        narrowest = 2 * numbers[at + 2];
      } else if (kind < Flut5MarkList.box) {
        narrowest = _lengthOf(from(0, 2), from(1, 3));
      } else if (kind < Flut5MarkList.turnedBox) {
        narrowest = math.min(from(0, 2), from(1, 3));
      } else if (Flut5MarkList.isTurned(kind)) {
        narrowest =
            2 *
            math.min(
              _lengthOf(numbers[at + 2], numbers[at + 3]),
              numbers[at + 4],
            );
      } else {
        final alongX = from(0, 2), alongY = from(1, 3);
        final downX = from(0, 4), downY = from(1, 5);
        final around =
            _lengthOf(alongX, alongY) +
            _lengthOf(downX, downY) +
            _lengthOf(downX - alongX, downY - alongY);
        narrowest = 2 * (alongX * downY - alongY * downX).abs() / around;
      }
      if (Flut5MarkList.isOutline(kind)) narrowest -= numbers[at + size - 1];
      smallest = math.min(smallest, narrowest);
      at += size;
    }
    return smallest;
  }

  static double _lengthOf(double x, double y) => math.sqrt(x * x + y * y);

  Rect? _bounds() {
    double left = double.infinity, top = double.infinity;
    double right = double.negativeInfinity, bottom = double.negativeInfinity;
    var at = firstNumber;
    for (var word = firstWord; word < wordEnd; word += 2) {
      final kind = words[word], size = Flut5MarkList.sizes[kind];
      final x = numbers[at], y = numbers[at + 1];
      double farX = x, farY = y, reach = 0;
      final isTurned = Flut5MarkList.isTurned(kind);
      final isTriangle = kind >= Flut5MarkList.triangle && !isTurned;
      if (kind == Flut5MarkList.dot || kind == Flut5MarkList.ring) {
        reach = numbers[at + 2];
      } else if (isTurned) {
        final sideX = numbers[at + 2], sideY = numbers[at + 3];
        final halfHeight = numbers[at + 4];
        reach = math.sqrt(
          sideX * sideX + sideY * sideY + halfHeight * halfHeight,
        );
      } else {
        farX = numbers[at + 2];
        farY = numbers[at + 3];
      }
      if (kind == Flut5MarkList.ring) {
        reach += numbers[at + 3] / 2;
      } else if (isTriangle) {
        // As far as a corner reaches out that isn't cut off.
        if (size == 7) reach = numbers[at + 6] * 2;
        final lastX = numbers[at + 4], lastY = numbers[at + 5];
        left = math.min(left, lastX - reach);
        top = math.min(top, lastY - reach);
        right = math.max(right, lastX + reach);
        bottom = math.max(bottom, lastY + reach);
      } else if (Flut5MarkList.isOutline(kind) || Flut5MarkList.isLine(kind)) {
        // Square ends and sharp corners reach this far.
        reach += numbers[at + size - 1] * math.sqrt1_2;
      }
      left = math.min(left, math.min(x, farX) - reach);
      top = math.min(top, math.min(y, farY) - reach);
      right = math.max(right, math.max(x, farX) + reach);
      bottom = math.max(bottom, math.max(y, farY) + reach);
      at += size;
    }
    return left > right ? null : Rect.fromLTRB(left, top, right, bottom);
  }

  /// Draws each mark the way it is drawn by itself.
  @override
  void execute(Canvas canvas) {
    final fill = Paint()..blendMode = mode;
    final stroke = Paint()
      ..blendMode = mode
      ..style = PaintingStyle.stroke;
    var at = firstNumber;
    for (var word = firstWord; word < wordEnd; word += 2) {
      final kind = words[word];
      var color = Color(words[word + 1] & 0xFFFFFFFF);
      if (isLight) {
        final isLit = word > firstWord && words[word - 1] == words[word + 1];
        if (!isLit) {
          Flut5Light.shineLike(fill, words[word + 1]);
          stroke.shader = fill.shader;
        }
        color = const Color(0xFF000000);
      }
      final a = numbers[at], b = numbers[at + 1], c = numbers[at + 2];
      switch (kind) {
        case Flut5MarkList.dot:
          canvas.drawCircle(Offset(a, b), c, fill..color = color);
        case Flut5MarkList.ring:
          canvas.drawCircle(
            Offset(a, b),
            c,
            stroke
              ..color = color
              ..strokeWidth = numbers[at + 3],
          );
        case Flut5MarkList.card || Flut5MarkList.cardFrame:
          canvas.drawRRect(
            RRect.fromLTRBR(
              a,
              b,
              c,
              numbers[at + 3],
              Radius.circular(numbers[at + 4]),
            ),
            kind == Flut5MarkList.card
                ? (fill..color = color)
                : (stroke
                    ..color = color
                    ..strokeWidth = numbers[at + 5]),
          );
        case Flut5MarkList.triangle || Flut5MarkList.triangleFrame:
          canvas.drawPath(
            Path()
              ..moveTo(a, b)
              ..lineTo(c, numbers[at + 3])
              ..lineTo(numbers[at + 4], numbers[at + 5])
              ..close(),
            kind == Flut5MarkList.triangle
                ? (fill..color = color)
                : (stroke
                    ..color = color
                    ..strokeWidth = numbers[at + 6]),
          );
        case Flut5MarkList.turnedBox || Flut5MarkList.turnedFrame:
          final sideY = numbers[at + 3];
          final down = numbers[at + 4] / math.sqrt(c * c + sideY * sideY);
          final downX = -sideY * down, downY = c * down;
          canvas.drawPath(
            Path()
              ..moveTo(a - c - downX, b - sideY - downY)
              ..lineTo(a + c - downX, b + sideY - downY)
              ..lineTo(a + c + downX, b + sideY + downY)
              ..lineTo(a - c + downX, b - sideY + downY)
              ..close(),
            kind == Flut5MarkList.turnedBox
                ? (fill..color = color)
                : (stroke
                    ..color = color
                    ..strokeWidth = numbers[at + 5]),
          );
        case >= Flut5MarkList.turnedOval:
          _drawTurned(canvas, kind, at, color, fill, stroke);
        default:
          final d = numbers[at + 3];
          if (kind == Flut5MarkList.box) {
            canvas.drawRect(Rect.fromLTRB(a, b, c, d), fill..color = color);
          } else if (kind == Flut5MarkList.oval) {
            canvas.drawOval(Rect.fromLTRB(a, b, c, d), fill..color = color);
          } else {
            stroke
              ..color = color
              ..strokeWidth = numbers[at + 4];
            if (kind == Flut5MarkList.frame) {
              canvas.drawRect(Rect.fromLTRB(a, b, c, d), stroke);
            } else if (kind == Flut5MarkList.hoop) {
              canvas.drawOval(Rect.fromLTRB(a, b, c, d), stroke);
            } else {
              canvas.drawRawPoints(
                PointMode.lines,
                Float32List.sublistView(numbers, at, at + 4),
                stroke..strokeCap = StrokeCap.values[kind - Flut5MarkList.line],
              );
            }
          }
      }
      at += Flut5MarkList.sizes[kind];
    }
  }

  static final Float64List _matrix = Float64List(16)
    ..[10] = 1
    ..[15] = 1;

  /// Draws a turned ellipse or card as an upright one on a turned canvas.
  void _drawTurned(
    Canvas canvas,
    int kind,
    int at,
    Color color,
    Paint fill,
    Paint stroke,
  ) {
    final sideX = numbers[at + 2], sideY = numbers[at + 3];
    final halfWidth = _lengthOf(sideX, sideY), halfHeight = numbers[at + 4];
    final cos = sideX / halfWidth, sin = sideY / halfWidth;
    final box = Rect.fromLTRB(-halfWidth, -halfHeight, halfWidth, halfHeight);
    final paint = Flut5MarkList.isOutline(kind) ? stroke : fill;
    paint.color = color;
    if (identical(paint, stroke)) {
      stroke.strokeWidth = numbers[at + Flut5MarkList.sizes[kind] - 1];
    }
    canvas
      ..save()
      ..transform(
        _matrix
          ..[0] = cos
          ..[1] = sin
          ..[4] = -sin
          ..[5] = cos
          ..[12] = numbers[at]
          ..[13] = numbers[at + 1],
      );
    if (kind < Flut5MarkList.turnedCard) {
      canvas.drawOval(box, paint);
    } else {
      final radius = Radius.circular(numbers[at + 5]);
      canvas.drawRRect(RRect.fromRectAndRadius(box, radius), paint);
    }
    canvas.restore();
  }

  @override
  int addToMesh(Flut5ShapeMesh mesh) => mesh.addMarks(
    words,
    numbers,
    mode,
    firstWord,
    wordEnd,
    firstNumber,
    isLight: isLight,
  );
}
