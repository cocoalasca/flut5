#version 460 core
// Turns every pixel of an image into one of a few colours, in the pattern of a
// Game Boy: a colour in between is a mix of two of them, spread over squares of
// 4x4 pixels. Drawn 1:1 over the image as a paint shader. Every pixel comes out
// solid or empty: what is half see-through covers half of the pixels.
#include <flutter/runtime_effect.glsl>

precision highp float;

const int kMostShades = 16;
// Up to this many palette colours, every pair of them is tried.
const int kMostPaired = 16;

// Image size in pixels.
uniform vec2 u_size;
// The share of the lighter colour at which half of the pixels take it, above 0
// and below 1.
uniform float u_threshold;
// Number of colours.
uniform float u_count;
// How light the ink is and which shade that is. For the palette: how much hues
// count, from 0 to 1, and -1.
uniform vec2 u_ink;
// Shades of the ink from dark to light, premultiplied.
uniform vec4 u_shades[16];
uniform sampler2D u_image;
// See flut5_palette.frag. Any image if there are shades.
uniform sampler2D u_palette;

const float kRowColor = 0.5 / 3.0;
const float kRowLabHi = 1.5 / 3.0;
const float kRowLabLo = 2.5 / 3.0;

// How much worse a mix is the more its pixels differ from each other, which makes
// a coarse pattern. A little off in colour looks better than that.
const float kCoarseness = 0.02;

out vec4 frag_color;

#include "flut5_oklab.glsl"

// 0 2
// 3 1, in quarters.
float bayer2(vec2 cell) {
  cell = mod(cell, 2.0);
  return fract(cell.x * 0.5 + cell.y * 0.75);
}

// How much of something a pixel needs to show it: each of 16 steps from 1/32 to
// 31/32 once in every 4x4 pixels.
float cutAt(vec2 cell) {
  return bayer2(floor(cell * 0.5)) * 0.25 + bayer2(cell) + 0.03125;
}

// Moves u_threshold to a half. 0 and 1 stay, so solid colours do too.
float weigh(float share) {
  float more = share * (1.0 - u_threshold);
  return more / (more + (1.0 - share) * u_threshold);
}

// Makes a share within [slack] of a solid colour one. The image has 8 bits per
// channel, and fewer that count the more see-through a pixel is, so a share is
// never exact. This has to come before weigh(), which can enlarge the error.
float settle(float share, float slack) {
  slack = clamp(slack, 0.03125, 0.5);
  return share < slack ? 0.0 : (share > 1.0 - slack ? 1.0 : share);
}

// The shade for a pixel of [lightness], which may be [noise] off.
vec4 shadeFor(float lightness, float cut, float noise) {
  float last = u_count - 1.0;
  bool isDarker = lightness <= u_ink.x;
  float shadesPerLightness = isDarker
      ? u_ink.y / max(u_ink.x, 1e-4)
      : (last - u_ink.y) / max(1.0 - u_ink.x, 1e-4);
  float at = clamp(u_ink.y + (lightness - u_ink.x) * shadesPerLightness, 0.0, last);
  float index = floor(at);
  if (weigh(settle(at - index, noise * shadesPerLightness)) > cut) index += 1.0;
  vec4 colour = u_shades[0];
  for (int i = 1; i < kMostShades; i++) {
    if (float(i) == index) colour = u_shades[i];
  }
  return colour;
}

vec3 labAt(float u) {
  vec3 hi = texture(u_palette, vec2(u, kRowLabHi)).rgb;
  vec3 lo = texture(u_palette, vec2(u, kRowLabLo)).rgb;
  vec3 lab = (hi * 256.0 + lo) / 257.0 - vec3(0.0, 0.5, 0.5);
  return lab * vec3(1.0, u_ink.xx);
}

const float kNoMix = 1e20;

// How much of [other] to mix into [from] to get closest to [target], and how
// good that is, less being better.
vec2 mixOf(vec3 from, vec3 other, vec3 target) {
  vec3 way = other - from;
  float apart = dot(way, way);
  float share = dot(target - from, way) / max(apart, 1e-9);
  vec3 off = from + share * way - target;
  bool isMix = apart > 1e-9 && share > 0.0 && share < 1.0;
  float uneven = share * (1.0 - share) * apart;
  return vec2(share, isMix ? dot(off, off) + kCoarseness * uneven : kNoMix);
}

// Two colours of the palette, where they are in it, and how much of the second
// one to mix in.
struct Mix {
  vec3 first;
  vec3 second;
  float firstU;
  float secondU;
  float share;
};

// The best mix of any two colours. Grey is one of black and white, even if red is
// nearer.
Mix mixOfAny(vec3 target) {
  // Read once: this is most of the work.
  vec3 labs[kMostPaired];
  float nearest = 1e20;
  int first = 0;
  for (int i = 0; i < kMostPaired; i++) {
    if (float(i) >= u_count) break;
    labs[i] = labAt((float(i) + 0.5) / u_count);
    vec3 off = labs[i] - target;
    float distance = dot(off, off);
    if (distance < nearest) {
      nearest = distance;
      first = i;
    }
  }
  float firstU = (float(first) + 0.5) / u_count;
  vec3 firstLab = labAt(firstU);
  Mix found = Mix(firstLab, firstLab, firstU, firstU, 0.0);
  // If nothing mixed into the nearest one helps, the target is that colour, or
  // lies beyond all of them.
  bool isBetween = false;
  for (int i = 0; i < kMostPaired; i++) {
    if (float(i) >= u_count) break;
    if (dot(labs[i] - firstLab, target - firstLab) > 0.0) isBetween = true;
  }
  if (isBetween) {
    // As mixOf(), written out for speed. A mix has to beat the nearest colour
    // alone: if that is the target but for rounding, no mix with it may count, and
    // one of two others would win.
    float best = nearest;
    int bestFirst = first;
    int bestSecond = first;
    for (int i = 0; i < kMostPaired; i++) {
      if (float(i) >= u_count) break;
      vec3 from = labs[i];
      vec3 aim = target - from;
      float reach = dot(aim, aim);
      for (int next = 1; next < kMostPaired; next++) {
        if (float(i + next) >= u_count) break;
        vec3 way = labs[i + next] - from;
        float apart = dot(way, way);
        float along = dot(aim, way);
        float gain = along * along / max(apart, 1e-9);
        float badness = reach - gain + kCoarseness * (along - gain);
        if (badness < best && along > 0.0 && along < apart) {
          best = badness;
          bestFirst = i;
          bestSecond = i + next;
        }
      }
    }
    if (best < nearest) {
      float bestFirstU = (float(bestFirst) + 0.5) / u_count;
      float bestSecondU = (float(bestSecond) + 0.5) / u_count;
      vec3 one = labAt(bestFirstU);
      vec3 other = labAt(bestSecondU);
      found = Mix(one, other, bestFirstU, bestSecondU, mixOf(one, other, target).x);
    }
  }
  return found;
}

// The best mix with the nearest colour. In a long palette there is something
// close to every colour.
Mix mixOfNearest(vec3 target) {
  float nearest = 1e20;
  float firstU = 0.5 / u_count;
  vec3 first = vec3(0.0);
  for (int i = 0; i < 4096; i++) {
    if (float(i) >= u_count) break;
    float u = (float(i) + 0.5) / u_count;
    vec3 lab = labAt(u);
    vec3 off = lab - target;
    float distance = dot(off, off);
    if (distance < nearest) {
      nearest = distance;
      firstU = u;
      first = lab;
    }
  }
  float best = kNoMix;
  Mix found = Mix(first, first, firstU, firstU, 0.0);
  for (int i = 0; i < 4096; i++) {
    if (float(i) >= u_count) break;
    float u = (float(i) + 0.5) / u_count;
    vec3 lab = labAt(u);
    vec2 mixed = mixOf(first, lab, target);
    if (mixed.y < best) {
      best = mixed.y;
      found = Mix(first, lab, firstU, u, mixed.x);
    }
  }
  return found;
}

// The palette colour for a pixel of [target], which may be [noise] off.
vec4 paletteColourFor(vec3 target, float cut, float noise) {
  Mix found = u_count <= float(kMostPaired)
      ? mixOfAny(target)
      : mixOfNearest(target);
  float apart = max(length(found.second - found.first), 1e-4);
  float share = settle(found.share, noise / apart);
  // Counted for the lighter one, whichever comes first: else the pattern would
  // turn over halfway between them.
  bool isLighter = found.second.x > found.first.x ||
      (found.second.x == found.first.x && found.secondU > found.firstU);
  float lightU = isLighter ? found.secondU : found.firstU;
  float darkU = isLighter ? found.firstU : found.secondU;
  float lightShare = isLighter ? share : 1.0 - share;
  float u = weigh(lightShare) > cut ? lightU : darkU;
  return texture(u_palette, vec2(u, kRowColor));
}

// main() has a single exit, see flut5_palette.frag.
void main() {
  vec2 at = FlutterFragCoord().xy;
  vec4 pixel = texture(u_image, at / u_size);
  float cut = cutAt(floor(at));
  float covered = weigh(pixel.a);
  vec4 colour = vec4(0.0);
  if (covered > cut) {
    vec3 lab = oklab(unpremultiply(pixel));
    // Among the pixels that are drawn, all steps are there again.
    cut /= covered;
    float noise = 0.004 / pixel.a;
    colour = u_ink.y < 0.0
        ? paletteColourFor(lab * vec3(1.0, u_ink.xx), cut, noise)
        : shadeFor(lab.x, cut, noise);
  }
  frag_color = colour;
}
