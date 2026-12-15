/// Counts, a stretch of tries at a time, how many of the points, lines,
/// circles or rects that tried to go back into the open batch of their
/// colour did, and says how long batching across colours should rest when
/// hardly any did. The render queue keeps one for its point batches, one
/// for its line batches and one for its image batches, where the picture an
/// image draws takes the place of the colour.
///
/// A stretch is long enough to outlast a cycle of colours: a wheel of 360
/// hues taken in turn fails 360 times in a row before its first colour comes
/// round, and from then on most points join (measured: 10,000 points in 360
/// hues took 10,000 calls when batching gave up after 64 failures in a row,
/// and 1,741 with this tally). It asks for a share of joins, not for one:
/// lines that cross all the time find room now and then, which used to keep
/// the checks going for nothing.
///
/// A sketch that never repeats a colour, or whose shapes always overlap,
/// pays for the tries and gets nothing back, and a try costs several times
/// what queueing the shape does. So the rest grows while the stretches stay
/// fruitless: [shortestRest] paint changes after the first, twice that after
/// the next, up to [longestRest]. Such a sketch then spends one paint change
/// in 129 on trying (measured: 800 rects and 600 circles, each a colour of
/// its own, cost a frame 23 % more to queue with one in 17, and 6 % with
/// this). The first stretch that joins enough puts the rest back to the
/// shortest.
final class Flut5JoinTally() {
  /// Tries in a stretch.
  static const int stretchLength = 1024;

  /// Joins a stretch needs so that batching goes on without a rest.
  static const int leastJoinsInStretch = stretchLength ~/ 8;

  /// Paint changes to rest for after the first fruitless stretch: sixteen
  /// stretches, so one paint change in seventeen is a try.
  static const int shortestRest = 16 * stretchLength;

  /// The most paint changes to rest for, however long nothing has joined.
  /// It is also how long a sketch that starts to repeat its colours can
  /// wait for its first shared call: a second or two of frames at most.
  static const int longestRest = 8 * shortestRest;

  int _tries = 0;
  int _joins = 0;
  int _nextRest = shortestRest;

  /// Notes one try. Returns how many paint changes to rest for when it is
  /// the last of a stretch in which fewer than [leastJoinsInStretch] joined,
  /// and 0 otherwise.
  int restAfterTry({required bool joined}) {
    if (joined) _joins++;
    if (++_tries < stretchLength) return 0;
    final fruitless = _joins < leastJoinsInStretch;
    _tries = 0;
    _joins = 0;
    if (!fruitless) {
      _nextRest = shortestRest;
      return 0;
    }
    final rest = _nextRest;
    if (_nextRest < longestRest) _nextRest *= 2;
    return rest;
  }
}
