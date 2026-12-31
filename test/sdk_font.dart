import 'dart:io';

import 'package:flutter/services.dart';

/// Loads the Roboto that comes with every Flutter SDK as [family].
///
/// Unlike the font of the test environment it has letters of all widths,
/// kerning ("AV") and joined letters ("fi").
Future<void> loadSdkFont(String family) {
  final sdk = Platform.environment['FLUTTER_ROOT'];
  if (sdk == null) throw StateError('Run this with `flutter test`.');
  const path = 'bin/cache/artifacts/material_fonts/Roboto-Regular.ttf';
  final bytes = File('$sdk/$path').readAsBytesSync();
  final loader = FontLoader(family)
    ..addFont(Future.value(ByteData.sublistView(bytes)));
  return loader.load();
}
