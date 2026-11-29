<!--
This README describes the package. If you publish this package to pub.dev,
this README's contents appear on the landing page for your package.

For information about how to write a good package README, see the guide for
[writing package pages](https://dart.dev/tools/pub/writing-package-pages).

For general information about developing packages, see the Dart guide for
[creating packages](https://dart.dev/guides/libraries/create-packages)
and the Flutter guide for
[developing packages and plugins](https://flutter.dev/to/develop-packages).
-->

TODO: Put a short description of the package here that helps potential users
know whether this package might be useful for them.

## Features

TODO: List what your package can do. Maybe include images, gifs, or videos.

## Getting started

Requires Dart 3.14 or later and Flutter 3.50 or later. The package, bundled
example, and sibling demos use primary constructors.

Flutter 3.50 deprecates `package:flutter/material.dart` in favour of the
standalone `material_ui` package. flut5 works in apps built with either, but
its slider picks up your app's theme only from a `material_ui` app, so
migrating is recommended:

```sh
flutter pub add material_ui
dart fix --apply --code=migrate_design_widgets
```

Run `flutter pub get` after upgrading Flutter, then restart the Dart analysis
server in your editor so it picks up the new SDK and language version.

## Usage

TODO: Include short and useful examples for package users. Add longer examples
to `/example` folder.

```dart
const like = 'sample';
```

Text caches expire entries after **600 unused Flutter frames** by default. A
cache hit refreshes the entry's lifetime. Set the timeout from any sketch:

```dart
textCacheTimeout(1200); // Keep entries for up to 1200 unused frames.
final timeout = textCacheTimeout(); // Read the shared setting.
```

The timeout applies to text textures, layouts, and measurements across all
sketches. Values must be positive integers. Cleanup runs after painting and
releases expired textures; existing cache size and byte limits still apply.
Frames are counted once per Flutter frame, regardless of canvas count. At
60 FPS, 600 frames is about 10 seconds; expiration pauses while no frames run.

### Using `dart:math` in a sketch

Import `dart:math` with a prefix:

```dart
import 'dart:math' as math;
```

Without the prefix, a bare name in that file refers to `dart:math`'s version
rather than the one your sketch inherits from `Flut5`. That matters for `sin`,
`cos`, `tan`, `asin`, `acos`, `atan` and `atan2`: flut5's versions follow
`angleMode`, while `dart:math`'s always use radians. With `angleMode =
.degrees`, a bare `sin(90)` in such a file returns `0.89` instead of `1.0`,
with no error or warning.

With the prefix, `sin(x)` is flut5's and `math.sin(x)` is `dart:math`'s:

```dart
import 'dart:math' as math;

class MySketch extends Flut5Sketch {
  @override
  void setup() => angleMode = .degrees;

  @override
  void draw() {
    final y = sin(90); // 1.0: flut5's sin follows angleMode
    final r = math.sqrt(2) * math.pi;
    final rng = math.Random();
    final p = math.Point(3, 4);
  }
}
```

To use some `dart:math` names without the prefix, list them with `show` and
leave the trigonometry names out:

```dart
import 'dart:math' show Point, Random, pi; // used bare
import 'dart:math' as math; // everything else, as math.
```

`exp` is in both libraries as well, but returns the same value either way.
Inside a sketch, `flut5.sin(x)` always calls flut5's version.

## Additional information

TODO: Tell users more about the package: where to find more information, how to
contribute to the package, how to file issues, what response they can expect
from the package authors, and more.
