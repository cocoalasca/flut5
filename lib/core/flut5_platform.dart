import 'package:flutter/foundation.dart'
    show
        TargetPlatform,
        defaultTargetPlatform,
        kDebugMode,
        kIsWasm,
        kIsWeb,
        kProfileMode,
        kReleaseMode;

/// What a sketch is running on, as [Flut5Platform.target] reports it.
///
/// Every browser is [web], whatever device it runs on. To tell a phone's
/// browser from a laptop's, read [Flut5Platform.isMobile] or
/// [Flut5Platform.isDesktop].
enum Flut5Target() {
  web,
  android,
  iOS,
  macOS,
  windows,
  linux,
  fuchsia,
}

/// How the app was compiled, as [Flut5Platform.buildMode] reports it.
///
/// * [debug] — `flutter run`: hot reload and asserts, no optimization.
///   Several times slower than the other two, so don't judge a sketch's
///   performance here.
/// * [profile] — `flutter run --profile`: release speed, plus the hooks
///   DevTools needs to measure it.
/// * [release] — `flutter run --release` and shipped builds.
enum Flut5BuildMode() {
  debug,
  profile,
  release,
}

/// Where the sketch runs and how it was built, read from any sketch as
/// `platform`.
///
/// ```dart
/// if (platform.isWeb) { ... }
/// if (platform.isMobile) textSize(24); // phones and tablets, browsers too
/// if (platform.target == .macOS) { ... }
/// if (platform.isWasm) { ... }
/// if (platform.isDebug) { ... }
/// ```
///
/// None of it changes while the app runs: the compiler fixes every answer
/// except the operating system, which Flutter reads once at startup. Outside
/// a sketch, use [Flut5Platform.current].
final class const Flut5Platform._() {
  /// The one instance, the same one every sketch reads as `platform`.
  static const Flut5Platform current = Flut5Platform._();

  /// What the sketch is running on.
  ///
  /// Every browser reports [Flut5Target.web], whatever the device;
  /// [isMobile] and [isDesktop] still say what is underneath it.
  Flut5Target get target {
    if (kIsWeb) return .web;
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => .android,
      TargetPlatform.iOS => .iOS,
      TargetPlatform.macOS => .macOS,
      TargetPlatform.windows => .windows,
      TargetPlatform.linux => .linux,
      TargetPlatform.fuchsia => .fuchsia,
    };
  }

  /// True in a browser, on any device. Same as `target == .web`.
  bool get isWeb => kIsWeb;

  /// True on phones and tablets (Android, iOS and iPadOS), both in an app and
  /// in their browsers.
  ///
  /// On the web, Flutter reads the operating system from the browser. An
  /// iPad asking for desktop sites still counts as iOS, and a browser Flutter
  /// can't identify counts as Android.
  bool get isMobile => switch (defaultTargetPlatform) {
    TargetPlatform.android || TargetPlatform.iOS => true,
    TargetPlatform.macOS ||
    TargetPlatform.windows ||
    TargetPlatform.linux ||
    TargetPlatform.fuchsia => false,
  };

  /// True on macOS, Windows and Linux, both in an app and in their browsers.
  bool get isDesktop => switch (defaultTargetPlatform) {
    TargetPlatform.macOS ||
    TargetPlatform.windows ||
    TargetPlatform.linux => true,
    TargetPlatform.android ||
    TargetPlatform.iOS ||
    TargetPlatform.fuchsia => false,
  };

  /// True on the web when the app was compiled to WebAssembly
  /// (`flutter build web --wasm`); false when it was compiled to JavaScript
  /// and on every native platform.
  ///
  /// A `--wasm` build falls back to its JavaScript copy in browsers that
  /// can't run WasmGC, and reads false there: this reports what is running,
  /// not what was asked for.
  bool get isWasm => kIsWasm;

  /// How the app was compiled: debug, profile or release.
  Flut5BuildMode get buildMode {
    if (kReleaseMode) return .release;
    if (kProfileMode) return .profile;
    return .debug;
  }

  /// True in a debug build. Same as `buildMode == .debug`.
  bool get isDebug => kDebugMode;

  @override
  String toString() =>
      'Flut5Platform(target: ${target.name}, isMobile: $isMobile, '
      'isDesktop: $isDesktop, isWasm: $isWasm, buildMode: ${buildMode.name})';
}
