import 'dart:ui' as ui;

/// The `skip` of tests that look at pixels only browsers draw.
///
/// Browsers draw with Skia. `flutter test --enable-impeller` draws the same calls a
/// little differently, so there such a test says nothing about either of them.
final String? skipOnImpeller = ui.ImageFilter.isShaderFilterSupported
    ? 'Browsers draw with Skia'
    : null;
