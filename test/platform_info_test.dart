// `platform`: target, isWeb, isMobile, isDesktop, isWasm, buildMode, isDebug.
// `flutter test` runs natively in debug, so the web and build-mode answers
// are fixed here; the operating system is swept with Flutter's own override.
import 'package:flut5/flut5.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

class _Helper({super.flut5}) extends Flut5;

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  const platform = Flut5Platform.current;

  const expectedTargets = <TargetPlatform, Flut5Target>{
    TargetPlatform.android: Flut5Target.android,
    TargetPlatform.iOS: Flut5Target.iOS,
    TargetPlatform.macOS: Flut5Target.macOS,
    TargetPlatform.windows: Flut5Target.windows,
    TargetPlatform.linux: Flut5Target.linux,
    TargetPlatform.fuchsia: Flut5Target.fuchsia,
  };

  test('target names the operating system off the web', () {
    for (final MapEntry(key: os, value: expected) in expectedTargets.entries) {
      debugDefaultTargetPlatformOverride = os;
      expect(platform.target, expected, reason: '$os');
    }
  });

  test('isMobile and isDesktop split the operating systems', () {
    const mobile = {TargetPlatform.android, TargetPlatform.iOS};
    const desktop = {
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
    };
    for (final os in TargetPlatform.values) {
      debugDefaultTargetPlatformOverride = os;
      expect(platform.isMobile, mobile.contains(os), reason: '$os');
      expect(platform.isDesktop, desktop.contains(os), reason: '$os');
    }
  });

  test('a native debug test run is not web or wasm and builds in debug', () {
    expect(platform.isWeb, isFalse);
    expect(platform.isWasm, isFalse);
    expect(platform.buildMode, Flut5BuildMode.debug);
    expect(platform.isDebug, isTrue);
  });

  test('sketches and the engine read the one shared instance', () {
    final engine = Flut5Engine();
    final helper = _Helper(flut5: engine);
    expect(identical(engine.platform, Flut5Platform.current), isTrue);
    expect(identical(helper.platform, Flut5Platform.current), isTrue);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    // The dot shorthands the docs show compile against both enums.
    expect(helper.platform.target == .iOS, isTrue);
    expect(helper.platform.buildMode == .debug, isTrue);
  });

  test('toString lists every answer', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    expect(
      platform.toString(),
      'Flut5Platform(target: macOS, isMobile: false, isDesktop: true, '
      'isWasm: false, buildMode: debug)',
    );
  });
}
