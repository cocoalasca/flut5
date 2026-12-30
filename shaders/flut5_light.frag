#version 460 core
// Adds light to what is there without covering more of it, see Flut5Light.
#include <flutter/runtime_effect.glsl>

precision mediump float;

uniform vec3 u_light;

out vec4 frag_color;

void main() {
  frag_color = vec4(u_light, 0.0);
}
