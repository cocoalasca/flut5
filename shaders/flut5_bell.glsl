// How much of a blur lies in a rect, a rounded rect or an ellipse, for the
// shaders that work it out without a layer. They have these uniforms:
// - u_focus: 1 / (sigma * sqrt(2))
// - u_end: where the engine cuts the bell curve off, times u_focus
// - u_gain: what makes up for what is missing from there on
//
// How much of the bell curve around a pixel lies in a rect is known exactly:
// what lies between its sides, times what lies between its top and bottom. A
// shape with round corners is a pile of rows, each as wide as the shape is
// there.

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

vec3 bell3(vec3 x) {
  vec3 a = min(abs(x), u_end);
  vec3 d = 1.0 + a * (0.278393 + a * (0.230389 + a * (0.000972 + a * 0.078108)));
  d *= d;
  return sign(x) * (1.0 - 1.0 / (d * d)) * u_gain;
}

// How much of the blur around `at` lies between -size and size.
float between(float at, float size) {
  vec2 ends = bell(vec2(size + at, size - at) * u_focus);
  return 0.5 * (ends.x + ends.y);
}

// How much of it lies in a circle whose middle is `away`. Turned so that this is
// along the rows, those above and below look the same and change slowly from one
// to the next: three of them are within 2 of 255 levels.
float in_circle(float away, float radius) {
  float most = min(min(kFarthest, u_end) / u_focus, radius);
  vec3 middles = vec3(1.0, 3.0, 5.0) / 6.0 * most;
  vec3 ends = bell3(vec3(most / 3.0, most / 1.5, radius) * u_focus);
  vec3 shares = ends - vec3(0.0, ends.xy);
  vec3 wide = sqrt(max(radius * radius - middles * middles, 0.0));
  return 0.5 * dot(shares, bell3((wide + away) * u_focus) + bell3((wide - away) * u_focus));
}

float in_rows(vec2 at, vec2 size, vec2 radii) {
  vec2 straight = size - radii;
  float most = min(kFarthest, u_end) / u_focus;
  float top = clamp(at.y - most, -size.y, size.y);
  float bottom = clamp(at.y + most, -size.y, size.y);
  float high = (bottom - top) / float(kRows);
  float above = bell(vec2((-size.y - at.y) * u_focus)).x;
  float light = 0.0;
  for (int i = 0; i < kRows; i++) {
    float middle = top + (float(i) + 0.5) * high;
    float end = i == kRows - 1 ? size.y : top + float(i + 1) * high;
    float below = bell(vec2((end - at.y) * u_focus)).x;
    float bend = clamp((abs(middle) - straight.y) / radii.y, 0.0, 1.0);
    float wide = straight.x + radii.x * sqrt(1.0 - bend * bend);
    light += 0.5 * (below - above) * between(at.x, wide);
    above = below;
  }
  return light;
}

// How much of it lies in a shape. That only takes work near its edges.
float blurred(vec2 at, vec2 size, vec2 radii) {
  float light = 0.0;
  if (min(size.x, size.y) > 0.0) {
    vec2 away = abs(at);
    float reach = u_end / u_focus;
    float outside = max(away.x - size.x, away.y - size.y);
    if (outside < reach) {
      if (min(radii.x, radii.y) <= 0.0) {
        light = outside < -reach ? 1.0 : between(at.x, size.x) * between(at.y, size.y);
      } else if (radii == size && size.x == size.y) {
        float far = length(at);
        // What the engine blurs with is a square, whose corners reach further.
        if (far < size.x - min(1.4143 * reach, 2.2 / u_focus)) {
          light = 1.0;
        } else if (far < size.x + reach) {
          light = in_circle(far, size.x);
        }
      } else {
        radii = min(radii, size);
        // Where no round corner is near, it is a rect.
        vec2 straight = size - radii - reach;
        if (away.x < straight.x || away.y < straight.y) {
          light = outside < -reach ? 1.0 : between(at.x, size.x) * between(at.y, size.y);
        } else {
          light = in_rows(at, size, radii);
        }
      }
    }
  }
  return light;
}
