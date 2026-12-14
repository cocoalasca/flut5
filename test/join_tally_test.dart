// How long batching across colours rests when hardly a shape goes back into
// the batch of its colour: longer the longer that lasts, never beyond a set
// length, and from the shortest again once shapes join.
import 'package:flut5/core/render/flut5_join_tally.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Feeds [tally] one stretch in which [joins] tries join, and returns the
/// rest it asks for at the end of it. No try before the last may ask for one.
int _restAfterStretch(Flut5JoinTally tally, {required int joins}) {
  for (var i = 0; i < Flut5JoinTally.stretchLength - 1; i++) {
    expect(tally.restAfterTry(joined: i < joins), 0);
  }
  return tally.restAfterTry(joined: joins >= Flut5JoinTally.stretchLength);
}

void main() {
  group('The tally of joins', () {
    test('asks for no rest while enough shapes join', () {
      final tally = Flut5JoinTally();
      for (var stretch = 0; stretch < 5; stretch++) {
        expect(
          _restAfterStretch(tally, joins: Flut5JoinTally.leastJoinsInStretch),
          0,
        );
      }
    });

    test('rests after a stretch one join short', () {
      final tally = Flut5JoinTally();
      expect(
        _restAfterStretch(tally, joins: Flut5JoinTally.leastJoinsInStretch - 1),
        Flut5JoinTally.shortestRest,
      );
    });

    test('rests twice as long each time, up to the longest', () {
      final tally = Flut5JoinTally();
      final rests = [
        for (var stretch = 0; stretch < 7; stretch++)
          _restAfterStretch(tally, joins: 0),
      ];
      expect(rests, [16384, 32768, 65536, 131072, 131072, 131072, 131072]);
      expect(rests.first, Flut5JoinTally.shortestRest);
      expect(rests.last, Flut5JoinTally.longestRest);
    });

    test('starts from the shortest again once a stretch joins', () {
      final tally = Flut5JoinTally();
      for (var stretch = 0; stretch < 6; stretch++) {
        _restAfterStretch(tally, joins: 0);
      }
      expect(_restAfterStretch(tally, joins: 500), 0);
      expect(_restAfterStretch(tally, joins: 0), Flut5JoinTally.shortestRest);
      expect(
        _restAfterStretch(tally, joins: 0),
        Flut5JoinTally.shortestRest * 2,
      );
    });
  });

  group('Points after a long run of one-off colours', () {
    /// Draws [count] points and returns how many items they took. One-off
    /// points get a colour of their own each and land on each other; the
    /// others take two colours in turn and keep apart.
    int itemsFor(Flut5Engine e, int count, {required bool oneOff}) {
      e.renderQueue.flushPending();
      final before = e.renderQueue.itemCount;
      for (var i = 0; i < count; i++) {
        if (oneOff) {
          e.stroke(Color(0xFF000000 | (i * 7919) & 0xFFFFFF));
          e.point(20 + (i % 3), 20);
        } else {
          e.stroke(i.isEven ? Colors.red : Colors.blue);
          e.point(8.0 * (i % 400), 8.0 * ((i ~/ 400) % 300));
        }
      }
      e.renderQueue.flushPending();
      return e.renderQueue.itemCount - before;
    }

    const stretch = Flut5JoinTally.stretchLength;

    test('batch again within the longest rest', () {
      final e = Flut5Engine()..strokeWeight(2);
      // Enough fruitless stretches for the rest to be at its longest.
      const oneOffs = 400000;
      expect(itemsFor(e, oneOffs, oneOff: true), oneOffs);
      itemsFor(e, Flut5JoinTally.longestRest + 2 * stretch, oneOff: false);
      expect(itemsFor(e, 2000, oneOff: false), lessThanOrEqualTo(2));
    });

    test('batch again within the shortest rest once some have joined', () {
      final e = Flut5Engine()..strokeWeight(2);
      itemsFor(e, 400000, oneOff: true);
      itemsFor(e, Flut5JoinTally.longestRest + 2 * stretch, oneOff: false);
      // One fruitless stretch at most ends in these.
      itemsFor(e, 2 * stretch, oneOff: true);
      itemsFor(e, Flut5JoinTally.shortestRest + 2 * stretch, oneOff: false);
      expect(itemsFor(e, 2000, oneOff: false), lessThanOrEqualTo(2));
    });
  });
}
