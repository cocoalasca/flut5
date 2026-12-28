part of 'flut5_physics_engine.dart';

/// The pairs of particles that are close enough to touch soon.
///
/// Finding them takes far longer than testing them. So they are found with
/// some room to spare, and the list serves every collision pass until a
/// particle has used that room up. Then only the pairs change that it leaves
/// or comes into; all others keep their place, and what is known about them.
///
/// Particles of the same soft body are left out. Its springs hold them apart,
/// and colliding them too would fight the springs wherever neighbors overlap.
final class _NearbyPairs() {
  /// How far a particle may move before its pairs are looked for again, as a
  /// share of the average radius. In a crowd that moves faster than this in
  /// every step, more room would not save a search but make it longer.
  static const double _roomInRadii = 0.3, _roomWhenFast = 0.1;

  /// Where the particles were when they were filed, for finding the ones near
  /// something.
  final _ParticleGrid grid = _ParticleGrid();

  int count = 0;

  /// The two particles of each pair, the older one first. Two exactly on top
  /// of each other always split the same way like that.
  Int32List a = Int32List(0), b = Int32List(0);

  /// The squared distance below which the two of a pair touch, give or take
  /// [_RestingParticles.touchMargin].
  Float64List reachSquared = Float64List(0);

  /// How hard the two of a pair must be pushed to change the speed between
  /// them by one, and how hard they must be rubbed to change the slip between
  /// them by one.
  Float64List pushPerSpeed = Float64List(0), rubPerSlip = Float64List(0);

  /// How hard the two of a pair pushed each other apart at the end of the last
  /// step, and how hard friction pushed them along each other. See
  /// [_RestingParticles].
  Float64List pressure = Float64List(0), grip = Float64List(0);

  /// The places in this list of the pairs that touched in the last pass, in
  /// ascending order.
  Int32List touching = Int32List(0);
  int touchingCount = 0;

  /// The places of the pairs whose [pressure] and [grip] may not be zero, in
  /// ascending order.
  Int32List pressing = Int32List(0);
  int pressingCount = 0;

  // What each particle had when it was filed: its place, how far it reaches,
  // and how far it was looked for from there. The list holds exactly the pairs
  // whose two would see each other from there.
  int _filedCount = 0;
  Float64List _filedX = Float64List(0), _filedY = Float64List(0);
  Float64List _filedReach = Float64List(0), _searchReach = Float64List(0);
  double _room = 0;

  // The same before it was filed anew. The pairs that saw each other then are
  // in the list already.
  Float64List _lastX = Float64List(0), _lastY = Float64List(0);
  Float64List _lastSearchReach = Float64List(0);

  // Two of the same group never pair up: a number for each soft body, and one
  // for each particle outside of them.
  Int32List _group = Int32List(0);

  // The particles that have used their room up, and a mark on each of them.
  int _moverCount = 0;
  Int32List _movers = Int32List(0);
  Uint8List _isMover = Uint8List(0);

  bool _gridIsOutdated = true, _pairsAreOutdated = true;

  /// Notes that the engine's particles are other ones now.
  void outdate() => _gridIsOutdated = true;

  void clear() {
    count = touchingCount = pressingCount = _filedCount = 0;
    outdate();
  }

  /// Brings the list up to date with where the particles are. [reach] is how
  /// far from its center each one can touch another.
  @_standsAlone
  void refresh(_ParticleState particles, Float64List reach) {
    _file(particles, reach, mayMove: _room, withPairs: true);
    if (_pairsAreOutdated) {
      _fileAll(particles, reach);
      _updateAllPairs();
    }
    if (_unorderedCount > 32 + count ~/ 4) {
      _putInOrder();
      _measuredCount = 0;
    }
    _measurePairs(particles);
  }

  /// Brings only [grid] up to date, and only so far that every particle is
  /// less than half a cell from where it was filed.
  void refreshGrid(_ParticleState particles, Float64List reach) => _file(
    particles,
    reach,
    mayMove: math.max(_room, grid.cellSize / 2 - 1),
    withPairs: !_pairsAreOutdated,
  );

  /// Files the particles anew that are farther than [mayMove] from where they
  /// were filed.
  void _file(
    _ParticleState particles,
    Float64List reach, {
    required double mayMove,
    required bool withPairs,
  }) {
    if (_gridIsOutdated || !_findMovers(particles, reach, mayMove)) {
      _fileAll(particles, reach);
      if (withPairs) {
        _updateAllPairs();
      } else {
        _pairsAreOutdated = true;
      }
    } else if (_moverCount > 0) {
      _fileMovers(particles);
      if (withPairs) _updatePairsOfMovers();
      _forgetMovers();
    }
  }

  /// Lists the particles that are farther than [mayMove] from where they were
  /// filed. Returns `false` if it is better to file all of them again.
  @pragma('vm:unsafe:no-bounds-checks')
  @_standsAlone
  bool _findMovers(
    _ParticleState particles,
    Float64List reach,
    double mayMove,
  ) {
    final count = particles.count;
    // In a hashed grid, single particles can't be filed anew.
    final mostMovers = grid.isHashed ? 0 : count ~/ 12;
    final x = particles.x, y = particles.y;
    final filedX = _filedX, filedY = _filedY, filedReach = _filedReach;
    final movers = _movers;
    final limit = mayMove * mayMove;
    var moverCount = 0;
    for (var i = 0; i < count; i++) {
      if (reach[i] != filedReach[i]) return false;
      final movedX = x[i] - filedX[i], movedY = y[i] - filedY[i];
      final moved = movedX * movedX + movedY * movedY;
      if (moved <= limit) continue;
      // Coming from or going to where no cell is: infinite, or not a number.
      if (!moved.isFinite) return false;
      if (moverCount == mostMovers) return false;
      movers[moverCount++] = i;
    }
    _moverCount = moverCount;
    return grid.laterCount + moverCount <= count ~/ 2;
  }

  @_standsAlone
  void _fileAll(_ParticleState particles, Float64List reach) {
    final count = particles.count;
    if (_filedX.length < count) _growParticles(count * 2);
    // The new ones weren't anywhere before.
    _filedX.fillRange(_filedCount, count, double.nan);
    _filedY.fillRange(_filedCount, count, double.nan);
    _filedCount = count;
    final lastX = _filedX, lastY = _filedY, lastSearchReach = _searchReach;
    _filedX = _lastX..setRange(0, count, particles.x);
    _filedY = _lastY..setRange(0, count, particles.y);
    _searchReach = _lastSearchReach;
    _lastX = lastX;
    _lastY = lastY;
    _lastSearchReach = lastSearchReach;
    for (var i = 0; i < count; i++) {
      // The pairs they are in reach farther now, or less far.
      if (_filedReach[i] != reach[i]) _reachesHaveChanged = true;
      _filedReach[i] = reach[i];
    }

    _room = _isFast(particles)
        ? _roomWhenFast * particles.averageRadius
        : _roomInRadii * particles.averageRadius;
    final softBody = particles.softBody;
    for (var i = 0; i < count; i++) {
      _searchReach[i] = reach[i] + _room;
      final body = softBody[i];
      _group[i] = body == _ParticleState.isLoose ? -1 - i : body;
    }
    grid.file(count, _filedX, _filedY, _searchReach, _group);
    _gridIsOutdated = false;
  }

  /// Whether so many particles have moved farther since they were filed than
  /// the usual room that they would all have to be filed again.
  @pragma('vm:unsafe:no-bounds-checks')
  bool _isFast(_ParticleState particles) {
    final x = _filedX, y = _filedY, lastX = _lastX, lastY = _lastY;
    final room = _roomInRadii * particles.averageRadius;
    final limit = room * room;
    var fast = 0;
    for (var i = 0; i < _filedCount; i++) {
      final movedX = x[i] - lastX[i], movedY = y[i] - lastY[i];
      if (movedX * movedX + movedY * movedY > limit) fast++;
    }
    return fast > _filedCount ~/ 4;
  }

  /// After [_fileAll]: drops the pairs whose two don't see each other any more,
  /// and adds those that do now.
  void _updateAllPairs() {
    final count = _filedCount;
    if (_pairsAreOutdated) {
      _pairsAreOutdated = false;
      this.count = touchingCount = pressingCount = _measuredCount = 0;
      _lastX.fillRange(0, count, double.nan);
    } else {
      _dropPartedPairs(ofMovers: false);
      if (_reachesHaveChanged) _measuredCount = 0;
    }
    _reachesHaveChanged = false;
    // Without a size anywhere, no two particles can touch.
    if (grid.largestRadius > 0) {
      if (grid.isHashed) {
        _findInHashedCells();
      } else {
        _findInCells();
      }
      _findOfLargeParticles();
    }
    _lastX.setRange(0, count, _filedX);
    _lastY.setRange(0, count, _filedY);
    _lastSearchReach.setRange(0, count, _searchReach);
  }

  void _fileMovers(_ParticleState particles) {
    for (var i = 0; i < _moverCount; i++) {
      final mover = _movers[i];
      _isMover[mover] = 1;
      final x = _filedX[mover] = particles.x[mover];
      final y = _filedY[mover] = particles.y[mover];
      if (!grid.isLarge(mover)) grid.refile(mover, x, y);
    }
  }

  void _updatePairsOfMovers() {
    _dropPartedPairs(ofMovers: true);
    for (var i = 0; i < _moverCount; i++) {
      _findAroundMover(_movers[i]);
    }
  }

  void _forgetMovers() {
    for (var i = 0; i < _moverCount; i++) {
      final mover = _movers[i];
      _isMover[mover] = 0;
      _lastX[mover] = _filedX[mover];
      _lastY[mover] = _filedY[mover];
    }
    _moverCount = 0;
  }

  /// Drops the pairs whose two don't see each other any more. With [ofMovers],
  /// only pairs with a mover in them can be among those.
  @pragma('vm:unsafe:no-bounds-checks')
  @_standsAlone
  void _dropPartedPairs({required bool ofMovers}) {
    final a = this.a, b = this.b, isMover = _isMover;
    final x = _filedX, y = _filedY, reach = _searchReach;
    final measuredCount = _measuredCount;
    var kept = 0, keptMeasured = 0, nextPressing = 0, keptPressing = 0;
    for (var pair = 0; pair < count; pair++) {
      final one = a[pair], other = b[pair];
      final isPressing =
          nextPressing < pressingCount && pressing[nextPressing] == pair;
      if (isPressing) nextPressing++;
      if (!ofMovers || isMover[one] + isMover[other] > 0) {
        final dx = x[other] - x[one], dy = y[other] - y[one];
        final near = reach[one] + reach[other];
        if (!(dx * dx + dy * dy < near * near)) continue;
      }
      if (isPressing) pressing[keptPressing++] = kept;
      if (kept != pair) {
        a[kept] = one;
        b[kept] = other;
        pressure[kept] = pressure[pair];
        grip[kept] = grip[pair];
        reachSquared[kept] = reachSquared[pair];
        pushPerSpeed[kept] = pushPerSpeed[pair];
        rubPerSlip[kept] = rubPerSlip[pair];
      }
      kept++;
      if (pair < measuredCount) keptMeasured = kept;
    }
    pressingCount = keptPressing;
    count = kept;
    _measuredCount = keptMeasured;
    touchingCount = 0;
  }

  /// Adds the pairs that [mover] has come into.
  @pragma('vm:unsafe:no-bounds-checks')
  void _findAroundMover(int mover) {
    final x = _filedX[mover], y = _filedY[mover];
    final itsReach = _searchReach[mover];
    // A filed particle's edge is at most half a cell from its center.
    final reach = itsReach + grid.cellSize / 2;
    final firstColumn = grid.columnAt(x - reach);
    final lastColumn = grid.columnAt(x + reach);
    final lastRow = grid.rowAt(y + reach);
    final cellStarts = grid.cellStarts, filed = grid.filedParticles;
    final filedX = grid.filedX, filedY = grid.filedY;
    final filedReach = grid.filedRadius;
    for (var row = grid.rowAt(y - reach); row <= lastRow; row++) {
      final rowStart = row * grid.columns;
      final end = cellStarts[rowStart + lastColumn + 1];
      for (var slot = cellStarts[rowStart + firstColumn]; slot < end; slot++) {
        final dx = filedX[slot] - x, dy = filedY[slot] - y;
        final near = itsReach + filedReach[slot];
        // Never true for a slot that a mover has left.
        if (dx * dx + dy * dy < near * near) _addToMover(mover, filed[slot]);
      }
      for (var column = firstColumn; column <= lastColumn; column++) {
        var later = grid.laterFirst[rowStart + column];
        while (later >= 0) {
          if (_areNear(mover, later)) _addToMover(mover, later);
          later = grid.laterNext[later];
        }
      }
    }
    for (var slot = 0; slot < grid.largeCount; slot++) {
      final large = grid.largeParticles[slot];
      if (_areNear(mover, large)) _addToMover(mover, large);
    }
  }

  void _addToMover(int mover, int other) {
    // Two movers find each other, but only one of them may add the pair.
    if (_isMover[other] == 1 && other < mover) return;
    _addNear(mover, other);
  }

  @pragma('vm:unsafe:no-bounds-checks')
  bool _areNear(int one, int other) {
    final dx = _filedX[other] - _filedX[one];
    final dy = _filedY[other] - _filedY[one];
    final near = _searchReach[one] + _searchReach[other];
    return dx * dx + dy * dy < near * near;
  }

  /// Adds the pair of [one] and [other], which are near each other, unless it
  /// is in the list already or they are in the same group.
  @pragma('vm:unsafe:no-bounds-checks')
  void _addNear(int one, int other) {
    if (_group[one] == _group[other]) return;
    final dx = _lastX[other] - _lastX[one], dy = _lastY[other] - _lastY[one];
    final near = _lastSearchReach[one] + _lastSearchReach[other];
    if (dx * dx + dy * dy < near * near) return;
    if (count == a.length) _growPairs(math.max(64, count * 2));
    final pair = count++;
    a[pair] = one < other ? one : other;
    b[pair] = one < other ? other : one;
    pressure[pair] = grip[pair] = 0;
    _unorderedCount++;
  }

  /// Finds the new pairs among all filed particles in the dense [grid], which
  /// was just filled.
  ///
  /// Each pair of cells is visited from one side only: a particle looks at
  /// the rest of its own cell, the cell to its right and the three cells
  /// below. The cells above and to its left have already looked at it.
  @pragma('vm:unsafe:no-bounds-checks')
  @_standsAlone
  void _findInCells() {
    _placeLast();
    final columns = grid.columns, rows = grid.rows;
    final cellStarts = grid.cellStarts, groupOfCell = grid.groupOfCell;
    final xs = grid.filedX, ys = grid.filedY, reaches = grid.filedRadius;
    final lastXs = grid.lastX, lastYs = grid.lastY;
    final lastReaches = grid.lastRadius;
    var foundA = _foundA, foundB = _foundB;
    var found = 0;
    for (var row = 0; row < rows; row++) {
      final hasRowBelow = row + 1 < rows;
      for (var column = 0; column < columns; column++) {
        final cell = row * columns + column;
        final cellStart = cellStarts[cell], cellEnd = cellStarts[cell + 1];
        if (cellStart == cellEnd) continue;
        // Inside a soft body, all cells around hold only its own particles.
        final group = groupOfCell[cell];
        final hasOneGroup = group != _ParticleGrid.noGroup;

        // Cells side by side are side by side in the list too, so the rest
        // of this cell and the cell to its right are one run, and the three
        // cells below are another.
        final isLast = column + 1 == columns;
        var rightEnd = isLast ? cellEnd : cellStarts[cell + 2];
        if (hasOneGroup && !isLast && groupOfCell[cell + 1] == group) {
          rightEnd = cellEnd;
        }
        var belowStart = 0, belowEnd = 0;
        if (hasRowBelow) {
          final cellBelow = cell + columns;
          var first = column > 0 ? cellBelow - 1 : cellBelow;
          var last = isLast ? cellBelow : cellBelow + 1;
          if (hasOneGroup) {
            while (first <= last && groupOfCell[first] == group) {
              first++;
            }
            while (first < last && groupOfCell[last] == group) {
              last--;
            }
          }
          if (first <= last) {
            belowStart = cellStarts[first];
            belowEnd = cellStarts[last + 1];
          }
        }
        // Then this cell's own particles don't pair up either.
        final isAlone = hasOneGroup && cellEnd - cellStart > 1;
        for (var slot = cellStart; slot < cellEnd; slot++) {
          final x = xs[slot], y = ys[slot], reach = reaches[slot];
          final lastX = lastXs[slot], lastY = lastYs[slot];
          final lastReach = lastReaches[slot];
          var other = isAlone ? cellEnd : slot + 1, end = rightEnd;
          if (foundA.length < found + rightEnd - slot + belowEnd - belowStart) {
            _growFound(found + _filedCount);
            foundA = _foundA;
            foundB = _foundB;
          }
          for (var run = 0; run < 2; run++) {
            for (; other < end; other++) {
              final dx = xs[other] - x, dy = ys[other] - y;
              final near = reach + reaches[other];
              final lastDx = lastXs[other] - lastX;
              final lastDy = lastYs[other] - lastY;
              final lastNear = lastReach + lastReaches[other];
              // Positive when the two are apart, and when they were near
              // before. In one condition: most of the ones that are near were
              // so before, and the processor would often guess wrong which
              // are near.
              final isApart = dx * dx + dy * dy - near * near;
              final wasNear =
                  lastNear * lastNear - (lastDx * lastDx + lastDy * lastDy);
              // Also true for one that wasn't anywhere before. [_addIfNear]
              // sorts out the ones that are exactly on the edge.
              if (!(math.max(isApart, wasNear) > 0)) {
                foundA[found] = slot;
                foundB[found++] = other;
              }
            }
            other = belowStart;
            end = belowEnd;
          }
        }
      }
    }
    final filed = grid.filedParticles;
    for (var i = 0; i < found; i++) {
      _addIfNear(filed[foundA[i]], filed[foundB[i]]);
    }
  }

  /// The slots of the pairs that [_findInCells] has found so far.
  Int32List _foundA = Int32List(0), _foundB = Int32List(0);

  void _growFound(int needed) {
    _foundA = Int32List(needed * 2)..setAll(0, _foundA);
    _foundB = Int32List(needed * 2)..setAll(0, _foundB);
  }

  /// Lists in [grid] where the filed particles were before.
  @pragma('vm:unsafe:no-bounds-checks')
  @_standsAlone
  void _placeLast() {
    final filed = grid.filedParticles;
    final lastX = grid.lastX, lastY = grid.lastY, lastReach = grid.lastRadius;
    final end = grid.cellStarts[grid.columns * grid.rows];
    for (var slot = 0; slot < end; slot++) {
      final particle = filed[slot];
      lastX[slot] = _lastX[particle];
      lastY[slot] = _lastY[particle];
      lastReach[slot] = _lastSearchReach[particle];
    }
  }

  void _addIfNear(int one, int other) {
    if (_areNear(one, other)) _addNear(one, other);
  }

  /// Finds the new pairs among all filed particles in the hashed [grid]: each
  /// particle with the rest of its own cell and the four cells after it.
  void _findInHashedCells() {
    final filed = grid.filedParticles;
    final cellX = grid.cellX, cellY = grid.cellY;
    final hashNext = grid.hashNext;
    for (var slot = 0; slot < grid.filedCount; slot++) {
      final particle = filed[slot];
      final column = cellX[particle], row = cellY[particle];
      // The chain of a bucket is in the order of creation, so every later
      // particle of the same cell comes after this one.
      for (var next = hashNext[particle]; next >= 0; next = hashNext[next]) {
        if (cellX[next] == column && cellY[next] == row) {
          _addIfNear(particle, next);
        }
      }
      _addNearOfHashedCell(particle, column + 1, row);
      _addNearOfHashedCell(particle, column - 1, row + 1);
      _addNearOfHashedCell(particle, column, row + 1);
      _addNearOfHashedCell(particle, column + 1, row + 1);
    }
  }

  void _addNearOfHashedCell(int particle, int column, int row) {
    final cellX = grid.cellX, cellY = grid.cellY;
    final hashNext = grid.hashNext;
    var other = grid.hashHeads[grid.hashSlot(column, row)];
    while (other >= 0) {
      if (cellX[other] == column && cellY[other] == row) {
        _addIfNear(particle, other);
      }
      other = hashNext[other];
    }
  }

  /// Finds the new pairs of each particle too big for [grid]'s cells: with the
  /// filed particles around it, and with the other big ones.
  void _findOfLargeParticles() {
    if (grid.largeCount == 0) return;
    for (var slot = 0; slot < grid.largeCount; slot++) {
      _findAroundLarge(grid.largeParticles[slot]);
    }
    _findAmongLarge();
  }

  void _findAroundLarge(int large) {
    final x = _filedX[large], y = _filedY[large];
    // A filed particle's edge is at most half a cell from its center.
    final reach = _searchReach[large] + grid.cellSize / 2;
    final filed = grid.filedParticles;
    if (!grid.isHashed) {
      final firstColumn = grid.columnAt(x - reach);
      final lastColumn = grid.columnAt(x + reach);
      final lastRow = grid.rowAt(y + reach);
      final cellStarts = grid.cellStarts;
      final columns = grid.columns;
      for (var row = grid.rowAt(y - reach); row <= lastRow; row++) {
        // Cells side by side are side by side in the list too.
        final end = cellStarts[row * columns + lastColumn + 1];
        for (
          var slot = cellStarts[row * columns + firstColumn];
          slot < end;
          slot++
        ) {
          _addIfNear(large, filed[slot]);
        }
      }
      return;
    }
    if (!grid.hashedBoxIsWalkable(x - reach, y - reach, x + reach, y + reach)) {
      for (var slot = 0; slot < grid.filedCount; slot++) {
        _addIfNear(large, filed[slot]);
      }
      return;
    }
    final lastColumn = grid.hashColumnAt(x + reach);
    final lastRow = grid.hashRowAt(y + reach);
    for (var row = grid.hashRowAt(y - reach); row <= lastRow; row++) {
      for (
        var column = grid.hashColumnAt(x - reach);
        column <= lastColumn;
        column++
      ) {
        _addNearOfHashedCell(large, column, row);
      }
    }
  }

  // The large particles in order along the axis they are more spread out on.
  Int32List _largeInOrder = Int32List(0);

  /// Finds the new pairs among the large particles: sweeps along whichever
  /// axis they are more spread out on, so a tall column stays cheap too.
  void _findAmongLarge() {
    final count = grid.largeCount;
    if (count < 2) return;
    final large = grid.largeParticles;
    var left = double.infinity, right = double.negativeInfinity;
    var top = double.infinity, bottom = double.negativeInfinity;
    for (var slot = 0; slot < count; slot++) {
      final x = _filedX[large[slot]], y = _filedY[large[slot]];
      left = math.min(left, x);
      right = math.max(right, x);
      top = math.min(top, y);
      bottom = math.max(bottom, y);
    }
    final along = bottom - top > right - left ? _filedY : _filedX;
    final reach = _searchReach;
    if (_largeInOrder.length < count) {
      _largeInOrder = _NumberLists.integers(count * 2);
    }
    final order = Int32List.sublistView(_largeInOrder, 0, count)
      ..setRange(0, count, large)
      ..sort((a, b) => (along[a] - reach[a]).compareTo(along[b] - reach[b]));
    for (var i = 0; i < count; i++) {
      final one = order[i];
      final end = along[one] + reach[one];
      for (var j = i + 1; j < count; j++) {
        final other = order[j];
        if (along[other] - reach[other] > end) break;
        _addIfNear(one, other);
      }
    }
  }

  // How many pairs, from the first, have [_measurePairs] behind them.
  int _measuredCount = 0;

  /// Whether some particles reach farther or less far than when their pairs
  /// were measured.
  bool _reachesHaveChanged = false;

  bool get isUnmeasured => _measuredCount < count;

  /// Works out anew what stays the same for each pair, as the masses of some
  /// particles have changed.
  void remeasure(_ParticleState particles) {
    _measuredCount = 0;
    _measurePairs(particles);
  }

  /// Works out what stays the same for each pair, where that isn't done yet.
  @pragma('vm:unsafe:no-bounds-checks')
  @_standsAlone
  void _measurePairs(_ParticleState particles) {
    final inverseMass = particles.inverseMass;
    final turningRadius = particles.turningRadius;
    for (var pair = _measuredCount; pair < count; pair++) {
      final one = a[pair], other = b[pair];
      final reach = _filedReach[one] + _filedReach[other];
      reachSquared[pair] = reach * reach;
      final massA = inverseMass[one], massB = inverseMass[other];
      final sum = massA + massB;
      if (sum == 0) {
        // Neither can be moved: never close enough to collide.
        reachSquared[pair] = 0;
        pushPerSpeed[pair] = rubPerSlip[pair] = 0;
        continue;
      }
      pushPerSpeed[pair] = 1 / sum;
      // For a solid disc, a push at its edge changes its spin by twice as much
      // as its speed. One without a radius has nothing to turn.
      final turnA = turningRadius[one] > 0 ? 2 * massA : 0.0;
      final turnB = turningRadius[other] > 0 ? 2 * massB : 0.0;
      rubPerSlip[pair] = 1 / (sum + turnA + turnB);
    }
    _measuredCount = count;
  }

  // How many pairs came to the end of the list since [_putInOrder].
  int _unorderedCount = 0;

  // The pairs row by row, and round by round inside each row. Then where each
  // row and round begins, which round each pair is in, and a bit for each
  // round a particle has a pair in.
  Int32List _byRow = Int32List(0), _byRound = Int32List(0);
  Int32List _rowStarts = Int32List(0);
  final Int32List _roundStarts = Int32List(_rounds + 1);
  Int32List _keyOfPair = Int32List(0), _roundsOf = Int32List(0);
  static const int _rounds = 31;

  // Where [a], [b], [pressure] and [grip] are put in order.
  Int32List _spareA = Int32List(0), _spareB = Int32List(0);
  Float64List _sparePressure = Float64List(0), _spareGrip = Float64List(0);

  /// Orders the list from top to bottom, so that a pass takes weight down
  /// through a pile, and so that pairs next to each other have no particle in
  /// common.
  ///
  /// Each pair starts from where the one before has left its particles. When
  /// two in a row share one, the processor has to finish the first before it
  /// can begin the second; when they don't, it works on several at once. So
  /// the pairs of each row of the grid are put into rounds, in which each
  /// particle comes up only once.
  void _putInOrder() {
    _unorderedCount = 0;
    final rows = _sortByRow();
    var start = 0;
    for (var row = 0; row < rows; row++) {
      final end = _rowStarts[row];
      if (start < end) _sortByRound(start, end);
      start = end;
    }
    _moveTo(_byRound);
  }

  /// Fills [_byRow], with the end of each row in [_rowStarts]. Returns how
  /// many rows there are.
  @_standsAlone
  int _sortByRow() {
    final rows = grid.isHashed ? 1 : grid.rows;
    if (_rowStarts.length <= rows) _rowStarts = Int32List(rows * 2 + 1);
    final starts = _rowStarts..fillRange(0, rows + 1, 0);
    final rowOfPair = _keyOfPair;
    for (var pair = 0; pair < count; pair++) {
      final row = grid.isHashed ? 0 : grid.rowAt(_filedY[a[pair]]);
      rowOfPair[pair] = row;
      starts[row + 1]++;
    }
    for (var row = 0; row < rows; row++) {
      starts[row + 1] += starts[row];
    }
    for (var pair = 0; pair < count; pair++) {
      _byRow[starts[rowOfPair[pair]]++] = pair;
    }
    return rows;
  }

  /// Fills [_byRound] with the part of [_byRow] from [start] to [end].
  @_standsAlone
  void _sortByRound(int start, int end) {
    final roundsOf = _roundsOf, roundOf = _keyOfPair;
    final starts = _roundStarts..fillRange(0, _rounds + 1, 0);
    for (var i = start; i < end; i++) {
      final one = a[_byRow[i]], other = b[_byRow[i]];
      final taken = roundsOf[one] | roundsOf[other];
      // The lowest bit that is free in both. Those that find none go last.
      final free = ~taken & (taken + 1) & 0x3fffffff;
      final round = free == 0 ? _rounds - 1 : free.bitLength - 1;
      roundsOf[one] |= free;
      roundsOf[other] |= free;
      roundOf[i] = round;
      starts[round + 1]++;
    }
    for (var round = 0; round < _rounds; round++) {
      starts[round + 1] += starts[round];
    }
    for (var i = start; i < end; i++) {
      final pair = _byRow[i];
      _byRound[start + starts[roundOf[i]]++] = pair;
      roundsOf[a[pair]] = roundsOf[b[pair]] = 0;
    }
  }

  /// Moves the pairs so that the one at `order[i]` is at i.
  @_standsAlone
  void _moveTo(Int32List order) {
    final isPressing = _isMarked;
    for (var i = 0; i < pressingCount; i++) {
      isPressing[pressing[i]] = 1;
    }
    pressingCount = touchingCount = 0;
    for (var i = 0; i < count; i++) {
      final pair = order[i];
      _spareA[i] = a[pair];
      _spareB[i] = b[pair];
      _sparePressure[i] = pressure[pair];
      _spareGrip[i] = grip[pair];
      if (isPressing[pair] == 0) continue;
      isPressing[pair] = 0;
      pressing[pressingCount++] = i;
    }
    final lastA = a, lastB = b, lastPressure = pressure, lastGrip = grip;
    a = _spareA;
    b = _spareB;
    pressure = _sparePressure;
    grip = _spareGrip;
    _spareA = lastA;
    _spareB = lastB;
    _sparePressure = lastPressure;
    _spareGrip = lastGrip;
  }

  // A mark for each pair. All zero, except inside of a method.
  Uint8List _isMarked = Uint8List(0);

  /// Forgets the pushes of all pairs that no longer touch. The rest are the
  /// ones that press on each other in the next step, except for those with a
  /// particle of a soft body: that holds its own in place.
  @pragma('vm:unsafe:no-bounds-checks')
  @_standsAlone
  void keepPushesOfTouching(_ParticleState particles) {
    final isTouching = _isMarked;
    final softBody = particles.softBody;
    const isLoose = _ParticleState.isLoose;
    var kept = 0;
    for (var i = 0; i < touchingCount; i++) {
      final pair = touching[i];
      if (softBody[a[pair]] != isLoose || softBody[b[pair]] != isLoose) {
        continue;
      }
      isTouching[pair] = 1;
      touching[kept++] = pair;
    }
    touchingCount = kept;
    for (var i = 0; i < pressingCount; i++) {
      final pair = pressing[i];
      if (isTouching[pair] == 0) pressure[pair] = grip[pair] = 0;
    }
    for (var i = 0; i < touchingCount; i++) {
      final pair = touching[i];
      isTouching[pair] = 0;
      pressing[i] = pair;
    }
    pressingCount = touchingCount;
  }

  /// Forgets the pushes of all pairs.
  void forgetPushes() {
    for (var i = 0; i < pressingCount; i++) {
      pressure[pressing[i]] = grip[pressing[i]] = 0;
    }
    pressingCount = 0;
  }

  /// Forgets the pushes of all pairs with a particle that is lost.
  void forgetPushesOfLost(_ParticleState particles) {
    var kept = 0;
    for (var i = 0; i < pressingCount; i++) {
      final pair = pressing[i];
      if (particles.isLost(a[pair]) || particles.isLost(b[pair])) {
        pressure[pair] = grip[pair] = 0;
      } else {
        pressing[kept++] = pair;
      }
    }
    pressingCount = kept;
  }

  /// Keeps the list usable when particles leave the engine's: [newPlaces]
  /// tells where each one will be, or `-1` for one that goes.
  void renumber(Int32List newPlaces) {
    var kept = 0, nextPressing = 0, keptPressing = 0;
    for (var pair = 0; pair < count; pair++) {
      final isPressing =
          nextPressing < pressingCount && pressing[nextPressing] == pair;
      if (isPressing) nextPressing++;
      final newA = newPlaces[a[pair]], newB = newPlaces[b[pair]];
      if (newA < 0 || newB < 0) continue;
      if (isPressing) pressing[keptPressing++] = kept;
      a[kept] = newA;
      b[kept] = newB;
      pressure[kept] = pressure[pair];
      grip[kept] = grip[pair];
      kept++;
    }
    count = kept;
    pressingCount = keptPressing;
    touchingCount = _measuredCount = 0;

    var left = 0;
    for (var i = 0; i < _filedCount; i++) {
      if (newPlaces[i] < 0) continue;
      _filedX[left] = _filedX[i];
      _filedY[left] = _filedY[i];
      _searchReach[left] = _searchReach[i];
      left++;
    }
    _filedCount = left;
    outdate();
  }

  void _growParticles(int capacity) {
    _filedX = _NumberLists.doubles(capacity)..setRange(0, _filedCount, _filedX);
    _filedY = _NumberLists.doubles(capacity)..setRange(0, _filedCount, _filedY);
    _searchReach = _NumberLists.doubles(capacity)
      ..setRange(0, _filedCount, _searchReach);
    _filedReach = _NumberLists.doubles(capacity);
    _lastX = _NumberLists.doubles(capacity);
    _lastY = _NumberLists.doubles(capacity);
    _lastSearchReach = _NumberLists.doubles(capacity);
    _group = _NumberLists.integers(capacity);
    _movers = _NumberLists.integers(capacity);
    _isMover = Uint8List(capacity);
    _roundsOf = _NumberLists.integers(capacity);
  }

  void _growPairs(int capacity) {
    Float64List larger(Float64List list) =>
        _NumberLists.doubles(capacity)..setRange(0, count, list);
    a = _NumberLists.integers(capacity)..setRange(0, count, a);
    b = _NumberLists.integers(capacity)..setRange(0, count, b);
    pressure = larger(pressure);
    grip = larger(grip);
    reachSquared = larger(reachSquared);
    pushPerSpeed = larger(pushPerSpeed);
    rubPerSlip = larger(rubPerSlip);
    touching = _NumberLists.integers(capacity);
    pressing = _NumberLists.integers(capacity)
      ..setRange(0, pressingCount, pressing);
    _spareA = _NumberLists.integers(capacity);
    _spareB = _NumberLists.integers(capacity);
    _sparePressure = _NumberLists.doubles(capacity);
    _spareGrip = _NumberLists.doubles(capacity);
    _byRow = _NumberLists.integers(capacity);
    _byRound = _NumberLists.integers(capacity);
    _keyOfPair = _NumberLists.integers(capacity);
    _isMarked = Uint8List(capacity);
  }
}
