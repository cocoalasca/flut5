// `rgb(...)` and `rgba(...)` strings written the plain way are read without
// making any string. Every answer has to be the one of the full parser, whose
// rules are written out again here: split at commas, trim, parse as a double.

import 'dart:math' as math;

import 'package:flut5/core/flut5_color_resolver.dart';
import 'package:flutter_test/flutter_test.dart';

int? _channelByRule(String token) {
  final text = token.trim();
  if (text.isEmpty) return null;
  if (text.endsWith('%')) {
    final percent = double.tryParse(text.substring(0, text.length - 1).trim());
    if (percent == null || !percent.isFinite) return null;
    return flut5ClampByte((percent * 255.0) / 100.0);
  }
  final value = double.tryParse(text);
  if (value == null || !value.isFinite) return null;
  return flut5ClampByte(value);
}

int? _alphaByRule(String token) {
  final text = token.trim();
  if (text.isEmpty) return null;
  if (text.endsWith('%')) {
    final percent = double.tryParse(text.substring(0, text.length - 1).trim());
    if (percent == null || !percent.isFinite) return null;
    return flut5ClampByte((percent * 255.0) / 100.0);
  }
  final value = double.tryParse(text);
  if (value == null || !value.isFinite) return null;
  return flut5ClampByte(value * 255.0);
}

/// The colour of an `rgb(...)` string by the rules of the full parser.
int? _colourByRule(String raw) {
  final text = raw.trim();
  if (text.length < 4 || !text.endsWith(')')) return null;
  final lower = text.toLowerCase();
  final int bodyStart;
  if (lower.startsWith('rgb(')) {
    bodyStart = 4;
  } else if (lower.startsWith('rgba(')) {
    bodyStart = 5;
  } else {
    return null;
  }
  final parts = text.substring(bodyStart, text.length - 1).split(',');
  if (parts.length != 3 && parts.length != 4) return null;
  final red = _channelByRule(parts[0]);
  final green = _channelByRule(parts[1]);
  final blue = _channelByRule(parts[2]);
  if (red == null || green == null || blue == null) return null;
  var alpha = 255;
  if (parts.length == 4) {
    final parsedAlpha = _alphaByRule(parts[3]);
    if (parsedAlpha == null) return null;
    alpha = parsedAlpha;
  }
  return flut5PackArgb(alpha, red, green, blue);
}

void main() {
  test('every whole-number channel gives the byte it names', () {
    for (var value = 0; value <= 300; value++) {
      final expected = value > 255 ? 255 : value;
      expect(
        flut5TryParseColorString('rgb($value, 0, 7)'),
        flut5PackArgb(255, expected, 0, 7),
      );
      expect(
        flut5TryParseColorString('rgb(3,$value,0)'),
        flut5PackArgb(255, 3, expected, 0),
      );
      expect(
        flut5TryParseColorString('rgba(1, 2, $value, 1)'),
        flut5PackArgb(255, 1, 2, expected),
      );
    }
  });

  test('every alpha of up to three decimals gives the byte of the rule', () {
    for (var thousandths = 0; thousandths <= 1200; thousandths++) {
      final whole = thousandths ~/ 1000;
      final fraction = (thousandths % 1000).toString().padLeft(3, '0');
      for (final alphaText in [
        '$whole.$fraction',
        if (whole == 0) '.$fraction',
        // Two decimals and one, where the value has them.
        if (thousandths % 10 == 0) '$whole.${fraction.substring(0, 2)}',
        if (thousandths % 100 == 0) '$whole.${fraction.substring(0, 1)}',
        if (thousandths % 1000 == 0) '$whole',
      ]) {
        final text = 'rgba(10, 20, 30, $alphaText)';
        expect(
          flut5TryParseColorString(text),
          _colourByRule(text),
          reason: text,
        );
        expect(
          flut5TryParseColorString(text)! >>> 24,
          flut5ClampByte(double.parse(alphaText) * 255.0),
          reason: text,
        );
      }
    }
  });

  test('strings of every plain shape give the colour of the rule', () {
    final random = math.Random(17);
    String blanks() =>
        const ['', '', ' ', '  ', '\t', ' \t '][random.nextInt(6)];
    String digits(int most) {
      final count = 1 + random.nextInt(most);
      return [for (var i = 0; i < count; i++) random.nextInt(10)].join();
    }

    String channel() => switch (random.nextInt(6)) {
      0 => digits(12),
      1 => '0${random.nextInt(256)}',
      _ => '${random.nextInt(300)}',
    };
    String alpha() => switch (random.nextInt(8)) {
      0 => digits(3),
      1 => '.${digits(18)}',
      2 => '${digits(2)}.${digits(17)}',
      3 => '0.${digits(4)}',
      4 => '1',
      5 => '0',
      _ => '0.${random.nextInt(100)}',
    };

    for (var i = 0; i < 40000; i++) {
      final name = const ['rgb', 'rgba', 'RGB', 'RGBA', 'Rgb', 'rGbA'][i % 6];
      final parts = [
        channel(),
        channel(),
        channel(),
        if (random.nextInt(3) != 0) alpha(),
      ];
      final body = [for (final part in parts) '${blanks()}$part${blanks()}'];
      final text = '${blanks()}$name(${body.join(',')})${blanks()}';
      expect(flut5TryParseColorString(text), _colourByRule(text), reason: text);
    }
  });

  test('anything unusual still gets the answer of the full parser', () {
    const unusual = [
      'rgb(100%, 0%, 50%)',
      'rgba(255, 0, 0, 50%)',
      'rgb(1e2, 2, 3)',
      'rgb(+5, 2, 3)',
      'rgb(-5, 2, 3)',
      'rgb(1.5, 2.49, 2.5)',
      'rgb(1., 2, 3)',
      'rgba(1, 2, 3, 1.)',
      'rgba(1, 2, 3, +.5)',
      'rgba(1, 2, 3, -0.5)',
      'rgba(1, 2, 3, 5e-1)',
      'rgba(1, 2, 3, 0.5.1)',
      'rgba(1, 2, 3, .)',
      'rgba(1, 2, 3, )',
      'rgba(1, 2, 3,)',
      'rgba(1, 2, 3, 0.5, 6)',
      'rgb(1, 2)',
      'rgb(1, 2, )',
      'rgb(, 2, 3)',
      'rgb(1 2, 3, 4)',
      'rgb(1, 2, 3))',
      'rgb((1, 2, 3)',
      'rgb(1, 2, 3',
      'rgb 1, 2, 3)',
      'rgbb(1, 2, 3)',
      'rgc(1, 2, 3)',
      'rgba(1, 2, 3, NaN)',
      'rgba(1, 2, 3, Infinity)',
      'rgb(Infinity, 2, 3)',
      'rgb(0x10, 2, 3)',
      'rgb(1 , 2, 3)',
      'rgb(1,\n2, 3)',
      'rgb(１, 2, 3)',
      'rgb()',
      'rgb(',
      'rgba',
      'rgb)',
      'r()',
      'rgb(1,2,3)x',
      'rgba(999999999, 1234567890123, 0, 0.123456789012345678)',
      'rgba(0, 0, 0, 0.0000000000000001)',
      'rgba(0, 0, 0, 123456789012345.6)',
    ];
    for (final text in unusual) {
      expect(flut5TryParseColorString(text), _colourByRule(text), reason: text);
    }
  });
}
