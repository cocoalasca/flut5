import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'flut5_shaders.dart';

/// Descriptor for one analytical-AA disc tile inside [Flut5GpuSdfAtlas].
class const Flut5SdfDiscTier(final double radius, final double cx, final double cy) {
  /// Half-extent of the quad sampled from the atlas (1 px outside [radius] so
  /// bilinear interpolation reaches strictly zero coverage at the edges).
  double get halfExtent => radius + 1.0;
}

/// Process-wide 512×512 analytical-AA SDF coverage atlas for `gpuBatchDraw(true)`.
///
/// Baked once lazily via `shaders/flut5_sdf_atlas.frag` into a `ui.Image` and
/// bound as a cached `ui.ImageShader` so `Canvas.drawVertices(..., BlendMode.modulate, paint)`
/// hits the direct zero-offscreen GPU path across Impeller, CanvasKit, skwasm,
/// and native Skia.
abstract final class Flut5GpuSdfAtlas() {
  static const int atlasSize = 512;
  static const double whiteU = 6.0;
  static const double whiteV = 6.0;

  static const Flut5SdfDiscTier _tier1 = Flut5SdfDiscTier(1.0, 13.0, 7.0);
  static const Flut5SdfDiscTier _tier2 = Flut5SdfDiscTier(2.0, 24.0, 8.0);
  static const Flut5SdfDiscTier _tier3 = Flut5SdfDiscTier(3.0, 484.0, 108.0);
  static const Flut5SdfDiscTier _tier4 = Flut5SdfDiscTier(4.0, 38.0, 10.0);
  static const Flut5SdfDiscTier _tier6 = Flut5SdfDiscTier(6.0, 458.0, 108.0);
  static const Flut5SdfDiscTier _tier8 = Flut5SdfDiscTier(8.0, 58.0, 14.0);
  static const Flut5SdfDiscTier _tier12 = Flut5SdfDiscTier(12.0, 458.0, 78.0);
  static const Flut5SdfDiscTier _tier16 = Flut5SdfDiscTier(16.0, 90.0, 22.0);
  static const Flut5SdfDiscTier _tier24 = Flut5SdfDiscTier(24.0, 458.0, 32.0);
  static const Flut5SdfDiscTier _tier32 = Flut5SdfDiscTier(32.0, 146.0, 38.0);
  static const Flut5SdfDiscTier _tier48 = Flut5SdfDiscTier(48.0, 376.0, 56.0);
  static const Flut5SdfDiscTier _tier64 = Flut5SdfDiscTier(64.0, 250.0, 70.0);
  static const Flut5SdfDiscTier _tier96 = Flut5SdfDiscTier(96.0, 410.0, 242.0);
  static const Flut5SdfDiscTier _tier128 = Flut5SdfDiscTier(
    128.0,
    134.0,
    374.0,
  );

  /// All analytical-AA disc tiers baked into the atlas, ordered by radius.
  static const List<Flut5SdfDiscTier> tiers = [
    _tier1,
    _tier2,
    _tier3,
    _tier4,
    _tier6,
    _tier8,
    _tier12,
    _tier16,
    _tier24,
    _tier32,
    _tier48,
    _tier64,
    _tier96,
    _tier128,
  ];

  static final Float64List _identity4 = Float64List.fromList(<double>[
    1, 0, 0, 0,
    0, 1, 0, 0,
    0, 0, 1, 0,
    0, 0, 0, 1,
  ]);

  static ui.Image? _image;
  static ui.Image? _retiredFallbackImage;
  static ui.Image? _retiredFallbackImagePrev;
  static ui.ImageShader? _shader;
  static bool _bakedWithShader = false;
  static final Map<BlendMode, Paint> _paints = {};

  /// Whether the cached atlas was baked with the fragment shader (`true`) or
  /// the temporary Canvas fallback (`false`).
  static bool get bakedWithShader => _bakedWithShader;

  /// Selects the SDF disc tier whose radius is closest (in log scale) to
  /// [physicalRadius], keeping sampling within <= 1.19× of 1:1 texel-to-pixel
  /// ratio across `r_phys ∈ [1..150]`.
  static Flut5SdfDiscTier tierForRadius(double physicalRadius) {
    if (physicalRadius <= 1.414) return _tier1;
    if (physicalRadius <= 2.449) return _tier2;
    if (physicalRadius <= 3.464) return _tier3;
    if (physicalRadius <= 4.899) return _tier4;
    if (physicalRadius <= 6.928) return _tier6;
    if (physicalRadius <= 9.798) return _tier8;
    if (physicalRadius <= 13.856) return _tier12;
    if (physicalRadius <= 19.596) return _tier16;
    if (physicalRadius <= 27.713) return _tier24;
    if (physicalRadius <= 39.192) return _tier32;
    if (physicalRadius <= 55.426) return _tier48;
    if (physicalRadius <= 78.384) return _tier64;
    if (physicalRadius <= 110.851) return _tier96;
    return _tier128;
  }

  /// Whether [mode] leaves destination pixels unchanged when source coverage is
  /// zero (`src = vec4(0)`).
  ///
  /// Masking Porter-Duff modes (`clear`, `src`, `dst`, `srcIn`, `dstIn`,
  /// `srcOut`, `dstATop`, `modulate`) alter pixels inside a quad's transparent
  /// corners, so callers fall back to standard canvas drawing for them.
  static bool isGpuBatchableBlendMode(BlendMode mode) {
    return switch (mode) {
      BlendMode.clear ||
      BlendMode.src ||
      BlendMode.dst ||
      BlendMode.srcIn ||
      BlendMode.dstIn ||
      BlendMode.srcOut ||
      BlendMode.dstATop ||
      BlendMode.modulate => false,
      _ => true,
    };
  }

  /// Returns a cached [Paint] bound to the SDF atlas [ui.ImageShader] for
  /// [blendMode], baking (or upgrading from Canvas fallback to shader) lazily.
  static Paint paintFor(BlendMode blendMode) {
    _ensureAtlas();
    return _paints.putIfAbsent(
      blendMode,
      () => Paint()
        ..shader = _shader
        ..blendMode = blendMode
        ..isAntiAlias = true,
    );
  }

  /// Releases any retired fallback image after two subsequent frames have
  /// completed (safe for multi-threaded skwasm worker rasterization).
  static void noteFrameEnded() {
    final prev = _retiredFallbackImagePrev;
    if (prev != null) {
      _retiredFallbackImagePrev = null;
      prev.dispose();
    }
    final retired = _retiredFallbackImage;
    if (retired != null) {
      _retiredFallbackImage = null;
      _retiredFallbackImagePrev = retired;
    }
  }

  static void _ensureAtlas() {
    final program = Flut5Shaders.sdfAtlas;
    if (_image != null && (_bakedWithShader || program == null)) {
      return;
    }

    final ui.Image nextImage;
    final bool usedShader;
    if (program != null) {
      final shader = program.fragmentShader()
        ..setFloat(0, atlasSize.toDouble())
        ..setFloat(1, atlasSize.toDouble());
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(
        const Rect.fromLTWH(0, 0, 512, 512),
        Paint()
          ..shader = shader
          ..blendMode = BlendMode.src,
      );
      final picture = recorder.endRecording();
      nextImage = picture.toImageSync(atlasSize, atlasSize);
      picture.dispose();
      shader.dispose();
      usedShader = true;
    } else {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      final solid = Paint()
        ..color = const Color(0xFFFFFFFF)
        ..isAntiAlias = false;
      canvas.drawRect(const Rect.fromLTWH(4, 4, 4, 4), solid);
      final aa = Paint()
        ..color = const Color(0xFFFFFFFF)
        ..isAntiAlias = true;
      for (final tier in tiers) {
        canvas.drawCircle(Offset(tier.cx, tier.cy), tier.radius, aa);
      }
      final picture = recorder.endRecording();
      nextImage = picture.toImageSync(atlasSize, atlasSize);
      picture.dispose();
      usedShader = false;
    }

    if (_image != null) {
      _retiredFallbackImage?.dispose();
      _retiredFallbackImage = _image;
    }
    _image = nextImage;
    _bakedWithShader = usedShader;
    _shader = ui.ImageShader(
      nextImage,
      TileMode.clamp,
      TileMode.clamp,
      _identity4,
      filterQuality: FilterQuality.low,
    );
    _paints.clear();
  }
}
