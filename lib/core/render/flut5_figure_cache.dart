import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWasm;

import 'flut5_join_tally.dart';
import 'flut5_traced_path.dart';

/// Keeps the corners that figures have in a mesh. Most sketches draw a leaf, a
/// heart or a star with the same numbers in every frame, and only turn it and
/// put it somewhere else. Then there is no need to follow its curves again.
///
/// A figure has to come twice before it is kept, and it leaves once it wasn't
/// drawn for a while. The meshes of one sketch share a cache, and it goes with
/// them.
class Flut5FigureCache() {
  /// With `--wasm` it takes longer to copy corners than to find them.
  static const bool isUsed = !kIsWasm;

  /// How much all figures may take. Once they do, others are drawn as they were
  /// before: one would only push out another that is drawn as well.
  static const int mostBytes = 8 << 20;

  /// A figure leaves after one to two times as many frames without it.
  static const int _framesPerTurn = 120;

  /// Figures that are new in every frame are forgotten in such portions.
  static const int _mostSeen = 4096;

  // Those that were drawn since the last turn, and the rest.
  Map<int, Flut5KeptFigure> _recent = {};
  Map<int, Flut5KeptFigure> _older = {};
  int _recentBytes = 0;
  int _olderBytes = 0;
  int _frame = 0;

  /// The keys of figures that came once.
  final Set<int> _seen = {};

  final Flut5JoinTally _tally = Flut5JoinTally();
  int _figuresToSkip = 0;

  /// Whether one didn't fit since the last turn.
  bool _isFull = false;

  int get bytes => _recentBytes + _olderBytes;
  int get count => _recent.length + _older.length;

  /// Whether to leave the next figure alone. In a sketch where hardly any is
  /// of use again, only one in many is looked at.
  bool get skipsNext {
    if (_figuresToSkip == 0) return false;
    _figuresToSkip--;
    return true;
  }

  /// A key for the figure of [path] with this [look], or `null` if there are
  /// numbers in it that no key can be made of.
  static int? keyOf(Flut5TracedPath path, Flut5FigureLook look) {
    final hash = path.hashFigure(look.hash);
    return hash.abs() < _largestHash ? (hash * _keysPerUnit).toInt() : null;
  }

  // Together they make a whole number in JavaScript too.
  static const double _largestHash = 4e9;
  static const double _keysPerUnit = 1e6;

  /// The figure of [path] with this [look], if it is kept. Goes by all of its
  /// numbers: two figures may have one [key].
  Flut5KeptFigure? find(int key, Flut5TracedPath path, Flut5FigureLook look) {
    var figure = _recent[key];
    if (figure == null) {
      figure = _older.remove(key);
      if (figure == null) return null;
      _olderBytes -= figure.bytes;
      _putRecent(key, figure);
    }
    if (!figure.look.isSameAs(look) ||
        !path.hasFigure(figure.steps, figure.numbers)) {
      return null;
    }
    _noteTry(isWorthIt: figure.positions != null);
    return figure;
  }

  /// Notes that a figure isn't kept. Returns whether it came before and there is
  /// room for it.
  bool comesBack(int key) {
    final isBack = _seen.contains(key);
    if (!isBack) {
      if (_seen.length == _mostSeen) _seen.clear();
      _seen.add(key);
    }
    _noteTry(isWorthIt: false);
    return isBack && !_isFull;
  }

  /// To keep a figure takes longer than to draw it once. Only those that were
  /// kept before count: a sketch that changes its figures every other frame would
  /// lose time otherwise.
  void _noteTry({required bool isWorthIt}) =>
      _figuresToSkip = _tally.restAfterTry(joined: isWorthIt);

  void keep(int key, Flut5KeptFigure figure) {
    final before = _recent.remove(key);
    if (before != null) _recentBytes -= before.bytes;
    _isFull = bytes + figure.bytes > mostBytes;
    if (!_isFull) _putRecent(key, figure);
  }

  void _putRecent(int key, Flut5KeptFigure figure) {
    _recent[key] = figure;
    _recentBytes += figure.bytes;
  }

  void noteFrameEnded() {
    if (!isUsed || ++_frame % _framesPerTurn != 0) return;
    _seen.clear();
    _older = _recent;
    _olderBytes = _recentBytes;
    _recent = {};
    _recentBytes = 0;
    _isFull = false;
  }
}

/// What else the corners of a figure depend on, besides its own numbers.
class const Flut5FigureLook(
  /// How many device pixels a unit of its outline's width is long, and how many
  /// of those units one of the figure's own.
  final double scale,
  final double growth,

  /// How wide its outline is, or -1 if it is filled.
  final double width,

  /// The choices that make a difference, packed into a number.
  final int choices,
) {
  double get hash => scale + growth * 3.7 + width * 7.3 + choices * 11.9;

  bool isSameAs(Flut5FigureLook other) =>
      scale == other.scale &&
      growth == other.growth &&
      width == other.width &&
      choices == other.choices;
}

/// The corners of a figure, in its own coordinates.
class Flut5KeptFigure(
  final Flut5FigureLook look,

  /// What it was made of, see [Flut5TracedPath.hasFigure].
  final Uint8List steps,
  final Float64List numbers,

  /// `x, y` pairs, and the texture coordinates of each. `null` if the figure
  /// has to be drawn in another way.
  final Float32List? positions,
  final Float32List? coordinates,
) {
  /// About what the objects themselves take in a browser.
  static const int _bytesAround = 800;

  late final int bytes =
      _bytesAround +
      steps.lengthInBytes +
      numbers.lengthInBytes +
      (positions?.lengthInBytes ?? 0) +
      (coordinates?.lengthInBytes ?? 0);
}
