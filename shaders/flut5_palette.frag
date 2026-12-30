#version 460 core
// Snaps every pixel of an image to the nearest colour of a palette, judged
// in OKLab so "nearest" means nearest to the eye. Drawn 1:1 over the image
// as a paint shader — used on beginPixelate()'s one-pixel-per-block image.
// Every pixel comes out solid or empty: one at least half covered takes its
// palette colour in full, one below that is left empty.
#include <flutter/runtime_effect.glsl>

precision highp float;

// Image size in pixels.
uniform vec2 u_size;
// Number of palette colours.
uniform float u_count;
uniform sampler2D u_image;
// The palette, u_count × 3 pixels:
//   row 0 (v = 0.5 / 3.0): premultiplied output colour (RGBA8)
//   row 1 (v = 1.5 / 3.0): high 8 bits of CPU-precomputed OKLab (L, a+0.5, b+0.5)
//   row 2 (v = 2.5 / 3.0): low  8 bits of CPU-precomputed OKLab (L, a+0.5, b+0.5)
// Storing 16-bit OKLab in rows 1–2 skips `pow()` inside the palette loop while
// keeping quantization error below 8e-6 per channel.
uniform sampler2D u_palette;

// The least coverage a pixel needs to be drawn.
const float kMinCoverage = 0.5;
const float kRowColor = 0.5 / 3.0;
const float kRowLabHi = 1.5 / 3.0;
const float kRowLabLo = 2.5 / 3.0;

out vec4 frag_color;

#include "flut5_oklab.glsl"

// The palette colour nearest [target], an OKLab colour: returned premultiplied
// straight from row 0 of u_palette.
vec4 nearestPaletteColour(vec3 target) {
  float best = 1e20;
  float bestU = 0.5 / u_count;
  for (int i = 0; i < 4096; i++) {
    if (float(i) >= u_count) {
      break;
    }
    float u = (float(i) + 0.5) / u_count;
    vec3 hi = texture(u_palette, vec2(u, kRowLabHi)).rgb;
    vec3 lo = texture(u_palette, vec2(u, kRowLabLo)).rgb;
    vec3 lab = (hi * 256.0 + lo) / 257.0 - vec3(0.0, 0.5, 0.5);
    vec3 d = lab - target;
    float distance = dot(d, d);
    if (distance < best) {
      best = distance;
      bestU = u;
    }
  }
  return texture(u_palette, vec2(bestU, kRowColor));
}

// main() has a single exit: early returns next to texture samplers can crash
// the Direct3D shader compiler under ANGLE on Windows
// (https://github.com/flutter/flutter/issues/190809).
void main() {
  vec4 pixel = texture(u_image, FlutterFragCoord().xy / u_size);
  // Empty unless at least half covered.
  vec4 colour = vec4(0.0);
  if (pixel.a >= kMinCoverage) {
    colour = nearestPaletteColour(oklab(unpremultiply(pixel)));
  }
  frag_color = colour;
}
