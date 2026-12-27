import 'package:flut5/flut5.dart';
import 'package:flutter_test/flutter_test.dart';

class _OutlineSketch({super.flut5}) extends Flut5;

const _square = <PathCommand>[
  MoveToCommand(0, 0),
  LineToCommand(100, 0),
  LineToCommand(100, 100),
  LineToCommand(0, 100),
  CloseCommand(),
];

const _squareAdvance = 137.0;

/// 'x' and '😀' are a square, 'O' a square ring (two contours), 'i' a stem
/// plus a dot (two disconnected contours). Space is unmapped, so it falls
/// back to the empty glyph 0.
Flut5Font _font() => Flut5Font.internal(
  unitsPerEm: 100,
  numGlyphs: 4,
  numberOfHMetrics: 4,
  charToGlyph: const {120: 1, 79: 2, 105: 3, 0x1f600: 1},
  glyphs: [
    Flut5Glyph.empty,
    Flut5Glyph(commands: _square, xMin: 0, yMin: 0, xMax: 100, yMax: 100),
    Flut5Glyph(
      commands: [
        ..._square,
        const MoveToCommand(20, 20),
        const LineToCommand(20, 80),
        const LineToCommand(80, 80),
        const LineToCommand(80, 20),
        const CloseCommand(),
      ],
      xMin: 0,
      yMin: 0,
      xMax: 100,
      yMax: 100,
    ),
    Flut5Glyph(
      commands: const [
        MoveToCommand(0, 0),
        LineToCommand(20, 0),
        LineToCommand(20, 60),
        LineToCommand(0, 60),
        CloseCommand(),
        MoveToCommand(0, 80),
        LineToCommand(20, 80),
        LineToCommand(20, 100),
        LineToCommand(0, 100),
        CloseCommand(),
      ],
      xMin: 0,
      yMin: 0,
      xMax: 20,
      yMax: 100,
    ),
  ],
  advanceWidths: const [50, 137, 137, 40],
  lsbs: const [0, 0, 0, 0],
);

/// [PathCommand] has no value equality; records do.
Object _commandKey(PathCommand command) => switch (command) {
  MoveToCommand(:final x, :final y) => ('M', x, y),
  LineToCommand(:final x, :final y) => ('L', x, y),
  QuadToCommand(:final cx, :final cy, :final x, :final y) => (
    'Q',
    cx,
    cy,
    x,
    y,
  ),
  CubicToCommand(
    :final cx1,
    :final cy1,
    :final cx2,
    :final cy2,
    :final x,
    :final y,
  ) =>
    ('C', cx1, cy1, cx2, cy2, x, y),
  CloseCommand() => 'Z',
};

List<Object> _commandKeys(Iterable<PathCommand> commands) =>
    commands.map(_commandKey).toList();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('joined per-character outlines equal the whole-string outlines', () {
    final font = _font();
    const text = 'xO i😀x';
    for (final spacing in [-150.0, -30.25, 0.0, 3.125]) {
      final reason = 'letterSpacing $spacing';

      final charPaths = font.textToCharPaths(
        text,
        12.5,
        40,
        100,
        letterSpacing: spacing,
      );
      expect(
        _commandKeys(charPaths.expand((commands) => commands)),
        _commandKeys(
          font.textToPaths(text, 12.5, 40, 100, letterSpacing: spacing),
        ),
        reason: reason,
      );

      final charContours = font.textToCharContours(
        text,
        12.5,
        40,
        100,
        sampleFactor: 0.3,
        letterSpacing: spacing,
      );
      expect(
        charContours.expand((contours) => contours).toList(),
        font.textToContours(
          text,
          12.5,
          40,
          100,
          sampleFactor: 0.3,
          letterSpacing: spacing,
        ),
        reason: reason,
      );

      final charPoints = font.textToCharPoints(
        text,
        12.5,
        40,
        100,
        sampleFactor: 0.3,
        letterSpacing: spacing,
      );
      expect(
        charPoints.expand((points) => points).toList(),
        font.textToPoints(
          text,
          12.5,
          40,
          100,
          sampleFactor: 0.3,
          letterSpacing: spacing,
        ),
        reason: reason,
      );
    }
  });

  test('one entry per code point; holes and parts stay with their char', () {
    final font = _font();
    const text = 'O i😀';

    final contours = font.textToCharContours(text, 0, 0, 100);
    expect(contours, hasLength(4), reason: 'the emoji is one code point');
    expect(contours[0], hasLength(2), reason: 'O keeps its counter');
    expect(contours[1], isEmpty, reason: 'space keeps its slot');
    expect(contours[2], hasLength(2), reason: 'i keeps its dot');
    expect(contours[3], hasLength(1));

    final paths = font.textToCharPaths(text, 0, 0, 100);
    expect(paths.map((commands) => commands.isEmpty), [
      false,
      true,
      false,
      false,
    ]);

    final points = font.textToCharPoints(text, 0, 0, 100);
    expect(points, hasLength(4));
    expect(points[1], isEmpty);
    expect(points[0], hasLength(contours[0][0].length + contours[0][1].length));

    expect(font.textToCharPaths('', 0, 0, 100), isEmpty);
    expect(font.textToCharPoints('', 0, 0, 100), isEmpty);
    expect(font.textToCharContours('', 0, 0, 100), isEmpty);
  });

  test('each character sits at its pen position', () {
    final paths = _font().textToCharPaths('xx', 10, 20, 100, letterSpacing: 20);
    final secondOrigin = paths[1].first as MoveToCommand;
    // One advance, plus spacing inserted once between the glyphs.
    expect(secondOrigin.x, 10 + _squareAdvance + 20);
    expect(secondOrigin.y, 20);
  });

  test('returned points are fresh per call and safe to mutate', () {
    final font = _font();
    final first = font.textToCharPoints('x', 0, 0, 100);
    final original = first[0][0].x;
    first[0][0].x = 999;
    first[0].clear();

    final second = font.textToCharPoints('x', 0, 0, 100);
    expect(second[0], isNotEmpty);
    expect(second[0][0].x, original);
    expect(font.textToCharContours('x', 0, 0, 100)[0][0][0].x, original);
  });

  test('engine applies sketch settings, per-call overrides, and forwards', () {
    final font = _font();
    final engine = Flut5Engine()
      ..textSize(100)
      ..letterSpacing(10);
    final sketch = _OutlineSketch(flut5: engine);

    expect(
      _commandKeys(
        engine.textToCharPaths('xO', 5, 6, font: font).expand((c) => c),
      ),
      _commandKeys(font.textToPaths('xO', 5, 6, 100, letterSpacing: 10)),
    );
    expect(
      engine.textToCharContours('xO', 5, 6, font: font),
      font.textToCharContours('xO', 5, 6, 100, letterSpacing: 10),
    );
    expect(
      engine.textToCharPoints('xO', 5, 6, font: font),
      font.textToCharPoints('xO', 5, 6, 100, letterSpacing: 10),
    );

    expect(
      engine.textToCharPoints(
        'xO',
        5,
        6,
        font: font,
        fontSize: 50,
        letterSpacing: 0,
        sampleFactor: 2,
      ),
      font.textToCharPoints('xO', 5, 6, 50, sampleFactor: 2),
    );

    expect(
      _commandKeys(
        sketch.textToCharPaths('xO', 5, 6, font: font).expand((c) => c),
      ),
      _commandKeys(
        engine.textToCharPaths('xO', 5, 6, font: font).expand((c) => c),
      ),
    );
    expect(
      sketch.textToCharContours('xO', 5, 6, font: font),
      engine.textToCharContours('xO', 5, 6, font: font),
    );
    expect(
      sketch.textToCharPoints('xO', 5, 6, font: font),
      engine.textToCharPoints('xO', 5, 6, font: font),
    );
  });

  test('sketch methods pass every override on', () {
    final font = _font();
    final sketch = _OutlineSketch(flut5: Flut5Engine());

    final paths = font.textToPaths('xO', 5, 6, 50, letterSpacing: 7);
    expect(
      _commandKeys(
        sketch.textToPaths(
          'xO',
          5,
          6,
          font: font,
          fontSize: 50,
          letterSpacing: 7,
        ),
      ),
      _commandKeys(paths),
    );
    expect(
      _commandKeys(
        sketch
            .textToCharPaths(
              'xO',
              5,
              6,
              font: font,
              fontSize: 50,
              letterSpacing: 7,
            )
            .expand((c) => c),
      ),
      _commandKeys(paths),
    );

    List<Flut5Vector> sampled(double factor, double threshold) =>
        font.textToPoints(
          'xO',
          5,
          6,
          50,
          sampleFactor: factor,
          simplifyThreshold: threshold,
          letterSpacing: 7,
        );
    // Both have to matter here, or a dropped one would go unnoticed. Apart,
    // because simplifying a square leaves its corners at any density.
    expect(sampled(2, 0).length, isNot(sampled(0.5, 0).length));
    expect(sampled(2, 0.5).length, isNot(sampled(2, 0).length));

    for (final (factor, threshold) in [(2.0, 0.0), (2.0, 0.5)]) {
      final points = sampled(factor, threshold);
      expect(
        sketch.textToPoints(
          'xO',
          5,
          6,
          font: font,
          fontSize: 50,
          letterSpacing: 7,
          sampleFactor: factor,
          simplifyThreshold: threshold,
        ),
        points,
      );
      expect(
        sketch
            .textToCharPoints(
              'xO',
              5,
              6,
              font: font,
              fontSize: 50,
              letterSpacing: 7,
              sampleFactor: factor,
              simplifyThreshold: threshold,
            )
            .expand((c) => c),
        points,
      );
      expect(
        sketch
            .textToContours(
              'xO',
              5,
              6,
              font: font,
              fontSize: 50,
              letterSpacing: 7,
              sampleFactor: factor,
              simplifyThreshold: threshold,
            )
            .expand((c) => c),
        points,
      );
      expect(
        sketch
            .textToCharContours(
              'xO',
              5,
              6,
              font: font,
              fontSize: 50,
              letterSpacing: 7,
              sampleFactor: factor,
              simplifyThreshold: threshold,
            )
            .expand((c) => c)
            .expand((c) => c),
        points,
      );
    }
  });

  test('without a font the engine returns empty lists', () {
    final engine = Flut5Engine();
    expect(engine.textToCharPaths('x', 0, 0), isEmpty);
    expect(engine.textToCharPoints('x', 0, 0), isEmpty);
    expect(engine.textToCharContours('x', 0, 0), isEmpty);
  });
}
