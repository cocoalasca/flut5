import 'package:flut5/text/flut5_expiring_cache.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late List<int> expired;
  late List<String> removed;
  late Flut5ExpiringCache<String, int> cache;

  setUp(() {
    expired = [];
    removed = [];
    cache = Flut5ExpiringCache(
      null,
      onExpire: expired.add,
      onRemove: (entry) => removed.add(entry.key),
    );
  });

  test('entries expire in the order of their last use', () {
    for (var i = 0; i < 4; i++) {
      cache
        ..syncFrame(i)
        ..['$i'] = i;
    }
    cache.syncFrame(4);
    expect(cache['1'], 1);
    cache.syncFrame(5);
    cache.touch(cache.entryOf('0')!);

    expect(cache.expire(2), isTrue);
    expect(expired, [2, 3]);
    expect(cache.expire(1), isTrue);
    expect(expired, [2, 3, 1]);
    expect(cache.expire(1), isFalse);
    expect(cache.keys, ['0']);
    expect(removed, ['2', '3', '1']);
  });

  test('put returns the entry that holds the value', () {
    final entry = cache.put('a', 1);
    expect(entry.value, 1);
    expect(entry.isKept, isTrue);
    expect(cache.entryOf('a'), same(entry));
    expect(cache.put('a', 2), same(entry));
    expect(cache['a'], 2);
    expect(cache.length, 1);
  });

  test('an entry knows when it has left the cache', () {
    final first = cache.put('first', 1);
    final middle = cache.put('middle', 2);
    final last = cache.put('last', 3);
    cache.remove('middle');
    expect([first.isKept, middle.isKept, last.isKept], [true, false, true]);
    cache.clear();
    expect([first.isKept, last.isKept], [false, false]);

    cache
      ..['next'] = 4
      ..syncFrame(9);
    expect(cache.expire(1), isTrue);
    expect(cache, isEmpty);
    expect(expired, [4]);
  });

  test('trimOldest drops the ones not used for the longest time', () {
    for (var i = 0; i < 5; i++) {
      cache
        ..syncFrame(i)
        ..['$i'] = i;
    }
    cache.syncFrame(5);
    cache.touch(cache.entryOf('0')!);
    cache.trimOldest(2);
    expect(cache.keys, unorderedEquals(['0', '4']));
    cache.trimOldest(0);
    expect(cache, isEmpty);
  });
}
