#version 460 core
// A rect, a rounded rect, an ellipse or a line, blurred together with its
// outline: the picture a layer with a blur would leave, worked out in one go.
// See Flut5BlurredShape.
//
// An outline is what the shape around it has more than the one inside.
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
// The blur, see flut5_bell.glsl.
uniform float u_focus;
uniform float u_end;
uniform float u_gain;
// Premultiplied.
uniform vec4 u_fill;
uniform vec4 u_stroke;

out vec4 frag_color;

#include "flut5_bell.glsl"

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
