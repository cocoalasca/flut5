import 'dart:js_interop';

import 'package:flutter/foundation.dart' show kIsWasm;

@JS('crossOriginIsolated')
external bool? get _crossOriginIsolated;

/// Whether Flutter draws its pictures on a thread next to the app's. Only the
/// WebAssembly renderer can, on pages that may share memory between threads.
final bool hasRenderWorker = kIsWasm && (_crossOriginIsolated ?? false);
