#version 460 core
// Draws a mesh of shapes only, see Flut5ShapeMesh.
#include <flutter/runtime_effect.glsl>

#include "flut5_shapes.glsl"

out vec4 frag_color;

void main() {
  frag_color = vec4(shape_coverage(FlutterFragCoord().xy));
}
