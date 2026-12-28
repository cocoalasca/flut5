part of 'flut5_physics_engine.dart';

/// Whether this runs as JavaScript, where whole numbers are doubles too. Not
/// so in a browser that runs WebAssembly.
const bool _isJavaScript = identical(1, 1.0);

/// Lists of numbers that don't get in each other's way in the processor's
/// cache, however many of them are read at the same index.
///
/// JavaScript starts every larger list at the beginning of a memory page.
/// The same index of each is then in the same small corner of the cache, which
/// has room for eight: with more lists, each number has to be fetched from
/// farther away every time. Here each list starts a bit further into its page
/// than the one before. Elsewhere lists don't start at a page, and a part of
/// a list is slower than a whole one.
///
/// The longest loops over such lists don't check their indices
/// (`vm:unsafe:no-bounds-checks`), which takes about a fifth off their time in
/// native apps. A wrong index there reads or overwrites other memory instead of
/// throwing. So they may only use indices that the engine made itself, below
/// the count it has made room for. One that comes from a position has to be
/// clamped first, as [_ParticleGrid.columnAt] does it.
abstract final class _NumberLists() {
  static const int _pageInBytes = 16384, _shiftInBytes = 704;
  static int _shift = 0;

  static int _nextShift() => _shift = (_shift + _shiftInBytes) % _pageInBytes;

  /// A list of [length] zeros.
  static Float64List doubles(int length) {
    if (!_isJavaScript) return Float64List(length);
    final start = _nextShift() ~/ Float64List.bytesPerElement;
    return Float64List.sublistView(Float64List(start + length), start);
  }

  /// A list of [length] zeros that takes whole numbers.
  static Int32List integers(int length) {
    if (!_isJavaScript) return Int32List(length);
    final start = _nextShift() ~/ Int32List.bytesPerElement;
    return Int32List.sublistView(Int32List(start + length), start);
  }
}

/// For the steps with the long loops: keeps each of them a function of its own
/// in WebAssembly. Each is only called from one place, so its compiler would
/// put nearly the whole engine into a single function. The browser can't keep
/// the numbers of a loop at hand in one that large: updates take about a fifth
/// longer then.
const pragma _standsAlone = pragma('wasm:never-inline');

/// [value] without its sign. Where the sign is as good as random, this is a
/// good deal faster than [double.abs]: that one branches on it, and the
/// processor then guesses wrong half of the time.
@pragma('vm:prefer-inline')
double _sizeOf(double value) => math.max(value, -value);
