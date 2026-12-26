import 'dart:collection';

/// Internal map with sliding frame expiration and allocation-free cache hits.
///
/// Entries are ordered by last use. Expiration visits only the expired prefix;
/// inspecting entries/values for capacity eviction does not refresh their age.
class Flut5ExpiringCache<K, V>(
  final int Function()? currentFrame, {
  final void Function(V)? onExpire,

  /// Told of every entry that leaves, expired or not, except when [clear]
  /// empties the cache. An index kept beside the cache can drop it then.
  final void Function(Flut5ExpiringEntry<K, V>)? onRemove,
}) extends MapBase<K, V> {
  final _entries = HashMap<K, Flut5ExpiringEntry<K, V>>();

  /// Where the ring of entries starts and ends: after it comes the one that
  /// wasn't used for the longest time, before it the one used last.
  final Flut5ExpiringLink _ends = _Ends();
  int _frame = 0;

  @pragma('vm:prefer-inline')
  int _now() {
    final fn = currentFrame;
    return fn != null ? fn() : _frame;
  }

  /// Updates the cached frame counter used when [currentFrame] is `null`.
  @pragma('vm:prefer-inline')
  void syncFrame(int frame) => _frame = frame;

  @override
  V? operator [](Object? key) {
    final entry = _entries[key];
    if (entry == null) return null;
    _touch(entry);
    return entry.value;
  }

  void _touch(Flut5ExpiringLink entry) {
    final frame = _now();
    if (entry.lastUsedFrame == frame) return;
    entry
      ..lastUsedFrame = frame
      .._unlink()
      .._linkBefore(_ends);
  }

  /// The entry holding [key], for [touch] — a caller that keeps hold of a
  /// value can then mark it used without hashing its key again. `null` when
  /// [key] is absent. The entry is dead once its key is removed or expires;
  /// touching it then would put it back among the entries still to expire.
  Flut5ExpiringEntry<K, V>? entryOf(Object? key) => _entries[key];

  /// Counts a use of [entry], exactly as reading its key would.
  void touch(Flut5ExpiringLink entry) => _touch(entry);

  @override
  void operator []=(K key, V value) => put(key, value);

  /// Keeps [value] under [key], and returns the entry that holds it, as
  /// [entryOf] would.
  Flut5ExpiringEntry<K, V> put(K key, V value) {
    final existing = _entries[key];
    if (existing != null) {
      existing.value = value;
      _touch(existing);
      return existing;
    }
    final entry = Flut5ExpiringEntry<K, V>._(key, value);
    _entries[key] = entry;
    entry
      ..lastUsedFrame = _now()
      .._linkBefore(_ends);
    return entry;
  }

  @override
  Iterable<K> get keys => _entries.keys;

  @override
  Iterable<V> get values => _entries.values.map((entry) => entry.value);

  @override
  Iterable<MapEntry<K, V>> get entries =>
      _entries.values.map((entry) => MapEntry(entry.key, entry.value));

  @override
  int get length => _entries.length;

  @override
  bool containsKey(Object? key) => _entries.containsKey(key);

  @override
  V? remove(Object? key) {
    final entry = _entries.remove(key);
    if (entry == null) return null;
    entry._unlink();
    onRemove?.call(entry);
    return entry.value;
  }

  @override
  void clear() {
    for (var link = _ends._newer; !identical(link, _ends);) {
      final next = link!._newer;
      link
        .._older = null
        .._newer = null;
      link = next;
    }
    _ends
      .._older = _ends
      .._newer = _ends;
    _entries.clear();
  }

  /// Removes the lowest-priority values while [shouldEvict] is true.
  /// Heap construction is linear and each victim costs O(log n); ordinary
  /// cache hits need no additional bookkeeping. The snapshot holds entries,
  /// not allocated MapEntry wrappers, and never refreshes expiration ages.
  /// Callbacks must not insert entries or access values through this cache.
  void evictWhile(
    bool Function() shouldEvict,
    int Function(V, V) compare,
    void Function(V) onEvict,
  ) {
    if (!shouldEvict() || _entries.isEmpty) return;
    final heap = _entries.values.toList(growable: false);
    var size = heap.length;
    void siftDown(int root) {
      final entry = heap[root];
      while (root * 2 + 1 < size) {
        var child = root * 2 + 1;
        if (child + 1 < size &&
            compare(heap[child + 1].value, heap[child].value) < 0) {
          child++;
        }
        if (compare(entry.value, heap[child].value) <= 0) break;
        heap[root] = heap[child];
        root = child;
      }
      heap[root] = entry;
    }

    for (var i = (size >> 1) - 1; i >= 0; i--) {
      siftDown(i);
    }
    while (size > 0 && shouldEvict()) {
      final entry = heap[0];
      size--;
      if (size > 0) {
        heap[0] = heap[size];
        siftDown(0);
      }
      remove(entry.key);
      onEvict(entry.value);
    }
  }

  /// Removes entries unused for [timeoutFrames], disposing owned resources.
  /// Returns `true` if at least one entry expired.
  bool expire(int timeoutFrames) {
    final cutoff = _now() - timeoutFrames;
    var expired = false;
    while (true) {
      final oldest = _ends._newer!;
      if (identical(oldest, _ends) || oldest.lastUsedFrame > cutoff) break;
      final entry = oldest as Flut5ExpiringEntry<K, V>;
      expired = true;
      remove(entry.key);
      onExpire?.call(entry.value);
    }
    return expired;
  }

  /// Drops least-recently-used entries until at most [maxEntries] remain.
  void trimOldest(int maxEntries) {
    while (_entries.length > maxEntries && _entries.isNotEmpty) {
      final entry = _ends._newer as Flut5ExpiringEntry<K, V>;
      remove(entry.key);
      onExpire?.call(entry.value);
    }
  }
}

/// What links an entry of a [Flut5ExpiringCache] to those used just before and
/// just after it.
///
/// It has no type parameters on purpose. Debug builds on the web check those of
/// everything that is handed over, which took longer than all the rest of a use.
sealed class Flut5ExpiringLink() {
  Flut5ExpiringLink? _older;
  Flut5ExpiringLink? _newer;
  int lastUsedFrame = 0;

  /// Whether it is still in its cache.
  bool get isKept => _newer != null;

  void _linkBefore(Flut5ExpiringLink next) {
    final previous = next._older!;
    _older = previous;
    _newer = next;
    previous._newer = this;
    next._older = this;
  }

  void _unlink() {
    final older = _older!, newer = _newer!;
    older._newer = newer;
    newer._older = older;
    _older = null;
    _newer = null;
  }
}

final class _Ends() extends Flut5ExpiringLink {
  this {
    _older = this;
    _newer = this;
  }
}

/// One key and value of a [Flut5ExpiringCache].
final class Flut5ExpiringEntry<K, V>._(final K key, var V value)
    extends Flut5ExpiringLink;
