import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// Wraps every test file.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  if (kIsWeb && !kIsWasm) _answerAssetRequests();
  await testMain();
}

/// Tests in a browser have no assets, and nobody answers when a sketch asks
/// for its fonts: it would wait forever instead of starting.
///
/// Not in WebAssembly. Reading the pixels of an image there waits for whoever
/// asked first, and what a sketch asks for in a widget test never finishes.
void _answerAssetRequests() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMessageHandler('flutter/assets', (_) async => null);
}
