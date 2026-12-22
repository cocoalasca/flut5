#version 460 core
// Draws a mesh of shapes and sprites, see Flut5ShapeMesh.
#include <flutter/runtime_effect.glsl>

#include "flut5_shapes.glsl"

// Browsers promise 16 samplers.
uniform vec2 u_sizes[12];
uniform sampler2D u_image_0;
uniform sampler2D u_image_1;
uniform sampler2D u_image_2;
uniform sampler2D u_image_3;
uniform sampler2D u_image_4;
uniform sampler2D u_image_5;
uniform sampler2D u_image_6;
uniform sampler2D u_image_7;
uniform sampler2D u_image_8;
uniform sampler2D u_image_9;
uniform sampler2D u_image_10;
uniform sampler2D u_image_11;

out vec4 frag_color;

// Sprites lie up and to the left of what shapes use, those of each image in a
// field of their own: four rows of three, with some room around the image.
const vec2 kSpriteOrigin = vec2(1024.0, 64.0);
const float kField = 8192.0;

vec4 sprite_color(vec2 coords) {
  vec2 place = -coords - kSpriteOrigin;
  vec2 field = floor((place + 64.0) / kField);
  place -= field * kField;
  float image = field.x + 3.0 * field.y;
  vec4 color;
  if (image < 5.5) {
    if (image < 2.5) {
      if (image < 0.5) {
        color = texture(u_image_0, place / u_sizes[0]);
      } else {
        if (image < 1.5) {
          color = texture(u_image_1, place / u_sizes[1]);
        } else {
          color = texture(u_image_2, place / u_sizes[2]);
        }
      }
    } else {
      if (image < 3.5) {
        color = texture(u_image_3, place / u_sizes[3]);
      } else {
        if (image < 4.5) {
          color = texture(u_image_4, place / u_sizes[4]);
        } else {
          color = texture(u_image_5, place / u_sizes[5]);
        }
      }
    }
  } else {
    if (image < 8.5) {
      if (image < 6.5) {
        color = texture(u_image_6, place / u_sizes[6]);
      } else {
        if (image < 7.5) {
          color = texture(u_image_7, place / u_sizes[7]);
        } else {
          color = texture(u_image_8, place / u_sizes[8]);
        }
      }
    } else {
      if (image < 9.5) {
        color = texture(u_image_9, place / u_sizes[9]);
      } else {
        if (image < 10.5) {
          color = texture(u_image_10, place / u_sizes[10]);
        } else {
          color = texture(u_image_11, place / u_sizes[11]);
        }
      }
    }
  }
  return color;
}

void main() {
  vec2 coords = FlutterFragCoord().xy;
  vec4 color;
  if (coords.x < -512.0 && coords.y < 0.0) {
    color = sprite_color(coords);
  } else {
    color = vec4(shape_coverage(coords));
  }
  frag_color = color;
}
