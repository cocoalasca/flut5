#version 460 core
// Bakes a 512×512 premultiplied-white coverage atlas for Flut5's opt-in
// `gpuBatchDraw(true)` vertex batcher:
//   - A 4×4 solid white patch at [4..8, 4..8] (center 6, 6) for AA-feathered
//     polygons, rectangles, lines, and rings.
//   - Fourteen analytical-AA disc tiles (R = 1, 2, 3, 4, 6, 8, 12, 16, 24, 32,
//     48, 64, 96, 128) with >= 4 px zero-alpha gutters so worst-case texel-to-
//     pixel scaling stays within <= 1.19× across r_phys in [1..150], preserving
//     crisp 1-physical-pixel edges at full DPR (1×, 2×, 3×).
#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 u_size;

out vec4 frag_color;

float discCov(vec2 p, vec2 center, float radius) {
  return clamp(radius + 0.5 - length(p - center), 0.0, 1.0);
}

// main() has a single exit for Windows ANGLE D3D shader compiler safety.
void main() {
  vec2 p = FlutterFragCoord().xy * (512.0 / max(u_size, vec2(1.0)));

  float cov = step(4.0, p.x) * step(p.x, 8.0) * step(4.0, p.y) * step(p.y, 8.0);
  cov = max(cov, discCov(p, vec2(13.0, 7.0), 1.0));
  cov = max(cov, discCov(p, vec2(24.0, 8.0), 2.0));
  cov = max(cov, discCov(p, vec2(484.0, 108.0), 3.0));
  cov = max(cov, discCov(p, vec2(38.0, 10.0), 4.0));
  cov = max(cov, discCov(p, vec2(458.0, 108.0), 6.0));
  cov = max(cov, discCov(p, vec2(58.0, 14.0), 8.0));
  cov = max(cov, discCov(p, vec2(458.0, 78.0), 12.0));
  cov = max(cov, discCov(p, vec2(90.0, 22.0), 16.0));
  cov = max(cov, discCov(p, vec2(458.0, 32.0), 24.0));
  cov = max(cov, discCov(p, vec2(146.0, 38.0), 32.0));
  cov = max(cov, discCov(p, vec2(376.0, 56.0), 48.0));
  cov = max(cov, discCov(p, vec2(250.0, 70.0), 64.0));
  cov = max(cov, discCov(p, vec2(410.0, 242.0), 96.0));
  cov = max(cov, discCov(p, vec2(134.0, 374.0), 128.0));

  frag_color = vec4(cov);
}
