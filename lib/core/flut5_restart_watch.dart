import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show kDebugMode, kIsWasm, kIsWeb, visibleForTesting;
import 'package:flutter/widgets.dart';

/// Keeps an app that a hot restart in the browser is about to replace from
/// drawing.
///
/// Such an app runs on for a moment after the web engine has taken its view
/// away. The engine drops the frame that was asked for before that. But one
/// asked for in that moment has it start a frame service that nothing ends
/// (Flutter 3.50), and each frame throws "Trying to render a disposed
/// EngineFlutterView". If every frame asks for the next, that goes on after the
/// restart. A canvas that rests between two draws is open to this, one that
/// always waits for a frame isn't.
///
/// So a canvas asks for no frame while [isBeingRestarted]. If anything else
/// asks for one, like the focus that leaves with the view, the frame finds
/// nothing to draw on.
///
/// Only debug builds to JavaScript can be restarted this way. Everywhere else
/// this does nothing.
class Flut5RestartWatch(
  /// The view the canvas is in, `null` before it was built.
  final ui.FlutterView? Function() _view,
) {
  /// Stands in for whether the app can be hot restarted in a browser.
  @visibleForTesting
  static bool? debugIsUsed;

  static bool get _isUsed =>
      kDebugMode && (debugIsUsed ?? (kIsWeb && !kIsWasm));

  int? _callbackId;

  /// Whether the engine has taken the view away.
  bool get isBeingRestarted {
    if (!_isUsed) return false;
    final view = _view();
    return view != null &&
        view.platformDispatcher.view(id: view.viewId) == null;
  }

  /// Looks at the start of every frame, without asking for any.
  void start() {
    if (_isUsed) _lookAtNextFrame();
  }

  void dispose() {
    final id = _callbackId;
    if (id != null) WidgetsBinding.instance.cancelFrameCallbackWithId(id);
    _callbackId = null;
  }

  void _lookAtNextFrame({bool again = false}) {
    _callbackId = WidgetsBinding.instance.scheduleFrameCallback(
      _onFrame,
      rescheduling: again,
      scheduleNewFrame: false,
    );
  }

  void _onFrame(Duration _) {
    if (isBeingRestarted) {
      _callbackId = null;
      _stopRendering();
    } else {
      _lookAtNextFrame(again: true);
    }
  }

  /// Takes the view from those Flutter renders at the end of a frame.
  void _stopRendering() {
    final binding = WidgetsBinding.instance;
    final id = _view()?.viewId;
    for (final rendered in binding.renderViews.toList()) {
      if (rendered.flutterView.viewId == id) binding.removeRenderView(rendered);
    }
  }
}
