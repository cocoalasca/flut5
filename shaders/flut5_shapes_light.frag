#version 460 core
// Draws a mesh of shapes that only add light, see Flut5ShapeMesh and Flut5Light.
#include <flutter/runtime_effect.glsl>

#include "flut5_shapes.glsl"

out vec4 frag_color;

void main() {
  frag_color = vec4(vec3(shape_coverage(FlutterFragCoord().xy)), 0.0);
}
