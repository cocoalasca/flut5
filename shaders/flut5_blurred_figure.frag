#version 460 core
// A few rects, rounded rects, ellipses and lines, blurred together as one
// picture: what a layer with a blur would leave of them. See Flut5BlurredFigure.
//
// The picture is a sum of filled shapes, each blurred by itself. That takes
// shapes that are apart from each other or lie inside each other. One on top of
// another adds what its colour has more than the one below, or less.
#include <flutter/runtime_effect.glsl>

precision highp float;

const int kMost = 12;

// The blur, see flut5_bell.glsl.
uniform float u_focus;
uniform float u_end;
uniform float u_gain;
// How many shapes there are.
uniform float u_count;
// Three for each: its middle and which way its x axis points, how far it is from
// there to its edges and how far its round corners reach along both axes, and
// its colour, premultiplied.
uniform vec4 u_shapes[36];

out vec4 frag_color;

#include "flut5_bell.glsl"

void main() {
  vec2 pixel = FlutterFragCoord().xy;
  vec4 color = vec4(0.0);
  for (int i = 0; i < kMost; i++) {
    if (float(i) >= u_count) break;
    vec4 place = u_shapes[3 * i];
    vec4 size = u_shapes[3 * i + 1];
    vec2 away = pixel - place.xy;
    vec2 at = vec2(dot(away, place.zw), dot(away, vec2(-place.w, place.z)));
    color += u_shapes[3 * i + 2] * blurred(at, size.xy, size.zw);
  }
  color = clamp(color, 0.0, 1.0);
  frag_color = vec4(min(color.rgb, color.aaa), color.a);
}
