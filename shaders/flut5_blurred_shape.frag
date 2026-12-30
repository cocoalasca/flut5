#version 460 core
// A rect, a rounded rect, an ellipse or a line, blurred together with its
// outline: the picture a layer with a blur would leave, worked out in one go.
// See Flut5BlurredShape.
//
// How much of the bell curve around a pixel lies in a rect is known exactly:
// what lies between its sides, times what lies between its top and bottom. A
// shape with round corners is a pile of rows, each as wide as the shape is
// there. And an outline is what the shape around it has more than the one
// inside.
#include <flutter/runtime_effect.glsl>

precision highp float;

// The middle of the shape, and which way its x axis points.
uniform vec2 u_middle;
uniform vec2 u_along;
// From the middle to the edges, and how far round corners reach along both axes.
uniform vec2 u_half;
uniform vec2 u_radii;
// How far the outline reaches to either side, and the radius of the corners it
// draws around sharp ones.
uniform float u_reach;
uniform float u_join;
// 1 / (sigma * sqrt(2))
uniform float u_focus;
// Where the engine cuts the bell curve off, times u_focus, and what makes up
// for what is missing.
uniform float u_end;
uniform float u_gain;
// Premultiplied.
uniform vec4 u_fill;
uniform vec4 u_stroke;

out vec4 frag_color;

const int kRows = 8;
// Rows further away than this, times u_focus, are taken together.
const float kFarthest = 2.4;

// How much of the bell curve lies between -x and x. That is erf(x), within
// 0.0005 (Abramowitz and Stegun, 7.1.27).
vec2 bell(vec2 x) {
  vec2 a = min(abs(x), u_end);
  vec2 d = 1.0 + a * (0.278393 + a * (0.230389 + a * (0.000972 + a * 0.078108)));
  d *= d;
  return sign(x) * (1.0 - 1.0 / (d * d)) * u_gain;
}

// How much of the blur around `at` lies between -size and size.
float between(float at, float size) {
  vec2 ends = bell(vec2(size + at, size - at) * u_focus);
  return 0.5 * (ends.x + ends.y);
}

float blurred(vec2 at, vec2 size, vec2 radii) {
  float light = 0.0;
  if (min(size.x, size.y) > 0.0) {
    if (min(radii.x, radii.y) <= 0.0) {
      light = between(at.x, size.x) * between(at.y, size.y);
    } else {
      radii = min(radii, size);
      vec2 straight = size - radii;
      float far = min(kFarthest, u_end) / u_focus;
      float top = clamp(at.y - far, -size.y, size.y);
      float bottom = clamp(at.y + far, -size.y, size.y);
      float high = (bottom - top) / float(kRows);
      float above = bell(vec2((-size.y - at.y) * u_focus)).x;
      for (int i = 0; i < kRows; i++) {
        float middle = top + (float(i) + 0.5) * high;
        float end = i == kRows - 1 ? size.y : top + float(i + 1) * high;
        float below = bell(vec2((end - at.y) * u_focus)).x;
        float bend = clamp((abs(middle) - straight.y) / radii.y, 0.0, 1.0);
        float wide = straight.x + radii.x * sqrt(1.0 - bend * bend);
        light += 0.5 * (below - above) * between(at.x, wide);
        above = below;
      }
    }
  }
  return light;
}

void main() {
  vec2 away = FlutterFragCoord().xy - u_middle;
  vec2 at = vec2(dot(away, u_along), dot(away, vec2(-u_along.y, u_along.x)));
  vec4 color;
  if (u_reach > 0.0) {
    bool is_round = min(u_radii.x, u_radii.y) > 0.0;
    vec2 outer_radii = is_round ? u_radii + u_reach : vec2(u_join);
    float outer = blurred(at, u_half + u_reach, outer_radii);
    float inner = blurred(at, u_half - u_reach, max(u_radii - u_reach, vec2(0.0)));
    color = u_stroke * (outer - inner);
    if (u_fill.a > 0.0) {
      // The outline covers the fill as far as it reaches inside.
      float filled = blurred(at, u_half, u_radii);
      color += u_fill * (filled - u_stroke.a * (filled - inner));
    }
  } else {
    color = u_fill * blurred(at, u_half, u_radii);
  }
  frag_color = color;
}
