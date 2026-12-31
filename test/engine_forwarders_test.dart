// Sketches extend Flut5 and write circle() where the engine is meant. That
// takes a line in lib/flut5.dart for every public member of the engine, and a
// forgotten one goes unnoticed: flut5.circle() works all the same.
//
// Reads the source, since Dart can't list the members of a class at run time in
// a Flutter test. That works because `dart format` puts every declaration of a
// class exactly two spaces in.
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// What the library calls on the engine itself and a sketch has no use for.
const Set<String> _forTheLibraryOnly = {
  // The canvas widget: size, frame rate, loop and cursor.
  'updateEnvironmentSize',
  'updateEnvironmentProps',
  'advanceEnvironmentFrame',
  'screenUpright',
  'attachLoopControls',
  'detachLoopControls',
  'devicePixelRatio',
  'preloadRegisteredFonts',
  'cursorNotifier',
  'disposeCursor',
  // The snapshots of a persistent background.
  'setFrameSnapshot',
  'frameSnapshotCalibrationRun',
  'effectiveFrameSnapshotFilterQuality',
  'noteFramesPerSnapshot',
  'noteFramePainted',
  'isFrameSnapshotInFlight',
  'frameSnapshotEpoch',
  'noteFrameSnapshotDropped',
  'beginFrameSnapshotCapture',
  'completeFrameSnapshotCapture',
  'isFrameSnapshotShown',
  'noteFrameSnapshotShown',
  'noteTrailBatchPending',
  // Paints on their way into the render queue.
  'strokeGradientRect',
  'plainStrokeArgb',
  'plainStrokeWeight',
  'plainStrokeCap',
  'plainStrokeJoin',
  'snapshotStrokeArgb',
  'snapshotStrokePaintForShape',
  'fillGradientRect',
  'ditherInk',
  'plainFillArgb',
  'snapshotFillArgb',
  'snapshotFillPaintForShape',
  // Containers and layouts a sketch left open.
  'closeUnbalancedLayouts',
  'closeUnbalancedContainers',
};

/// All code of the library.
final String _source = [
  for (final file in Directory('lib').listSync(recursive: true))
    if (file is File && file.path.endsWith('.dart')) file.readAsStringSync(),
].join('\n');

/// The class or mixin called [name], from its first line to its last.
String _sourceOf(String name) => RegExp(
  '^[a-z ]*(?:class|mixin) $name\\b.*?^}',
  multiLine: true,
  dotAll: true,
).firstMatch(_source)!.group(0)!;

/// The names of all methods, getters, setters and fields that [name] declares
/// and that are neither private nor static.
Set<String> _publicMembersOf(String name) => {
  for (final match in RegExp(
    // Two spaces, a type or none, and the name before what can follow one.
    r'^  (?!static |const |factory |//)(?=[\w(])(?:[^=;{]*? )??(?:[gs]et )?'
    r'([a-z]\w*)(?:<[^>]*>)?(?:\(| =|;| \{)',
    multiLine: true,
  ).allMatches(_sourceOf(name)))
    match.group(1)!,
};

void main() {
  test('every public member of the engine has its short form in Flut5', () {
    final mixins = RegExp(r'with\s+([\w\s,]+)\{')
        .firstMatch(_sourceOf('Flut5Engine'))!
        .group(1)!
        .split(',');
    final engine = {
      for (final name in ['Flut5Engine', ...mixins.map((name) => name.trim())])
        ..._publicMembersOf(name),
    };
    final sketch = {
      ..._publicMembersOf('Flut5'),
      ..._publicMembersOf('Flut5EventMixin'),
    };
    // The search still knows a method, a getter, a setter and a field.
    expect(
      engine,
      containsAll(['circle', 'mouseX', 'textFont', 'renderQueue', 'canvas']),
    );
    expect(engine.length, greaterThan(300));

    final missing = [
      for (final name in engine.difference(sketch))
        if (!name.startsWith('debug') && !_forTheLibraryOnly.contains(name))
          name,
    ];
    expect(
      missing,
      isEmpty,
      reason: 'Add a line for each to the class Flut5 in lib/flut5.dart',
    );
    expect(
      _forTheLibraryOnly.difference(engine),
      isEmpty,
      reason: 'These are gone from the engine: take them off the list',
    );
  });
}
