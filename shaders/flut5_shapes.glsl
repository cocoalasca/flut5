// How much of a pixel the shapes of a mesh cover, and where its sprites lie, see
// Flut5ShapeMesh. Flutter's shaders include this file, and the WebGL programs of
// trails are put together with its text, see Flut5TrailShaders. So it can only
// use what both understand.
//
// A mesh has room for two numbers per corner besides the colour: its texture
// coordinates. They say where a pixel lies in its shape:
//
//   y < 0   Straight edges. x and -y - 16 are the distances to the nearest
//           edge each way, in device pixels, negative outside.
//   y >= 0  Round edges. The plane is divided into square cells, and the place
//           in the cell is the place in the circle. Up to kDiscsEnd there is a
//           cell for each radius of a filled circle, enlarged so that every one
//           has the same precision. Where x < 0, everything but the circle is
//           covered. Below are the outlines around circles, at their own size:
//           a column for each radius, and a row for each width. And where
//           x < 0 there, filled ellipses, all as a circle of one size: a column
//           for each radius from side to side, a row for each up and down.

precision highp float;

const float kDiscCell = 392.0;
const float kDiscsEnd = 3920.0;
const float kRingCell = 136.0;
const float kThinnestRing = 60.0;
const float kOvalCell = 200.0;

float covered(float distance_inside) {
  return clamp(distance_inside + 0.5, 0.0, 1.0);
}

float disc_coverage(vec2 coords) {
  bool is_hole = coords.x < 0.0;
  coords.x = abs(coords.x);
  vec2 cell = floor(coords / kDiscCell);
  vec2 place = coords - (cell + 0.5) * kDiscCell;
  float radius = 64.0 + 0.5 * cell.x;
  float coverage = covered((radius - length(place)) * exp2(1.0 - cell.y));
  return is_hole ? 1.0 - coverage : coverage;
}

float ring_coverage(vec2 coords) {
  vec2 cell = floor(coords / kRingCell);
  vec2 place = coords - (cell + 0.5) * kRingCell;
  float octave = floor(cell.x / 64.0);
  float radius = (1.0 + cell.x / 64.0 - octave) * exp2(octave);
  float width = (cell.y + kThinnestRing) / 64.0;
  float inside = radius - length(place);
  return covered(inside) - covered(inside - width);
}

// Skia's way: the distance to the edge is how far the value of the ellipse's
// equation is from that of the edge, by how fast it changes there.
float oval_coverage(vec2 coords) {
  vec2 cell = floor(coords / kOvalCell);
  vec2 place = (coords - (cell + 0.5) * kOvalCell) / 64.0;
  vec2 slope = place * exp2(cell / -32.0);
  float steepness = max(length(slope), 0.0001);
  return covered(0.5 * (1.0 - dot(place, place)) / steepness);
}

float shape_coverage(vec2 coords) {
  float coverage;
  if (coords.y < 0.0) {
    coverage = covered(min(coords.x, -coords.y - 16.0));
  } else if (coords.y < kDiscsEnd) {
    coverage = disc_coverage(coords);
  } else {
    if (coords.x < 0.0) {
      coverage = oval_coverage(vec2(-coords.x, coords.y - kDiscsEnd));
    } else {
      coverage = ring_coverage(coords - vec2(0.0, kDiscsEnd));
    }
  }
  return coverage;
}

// Sprites lie up and to the left of what shapes use, those of each image in a
// field of their own: four rows of three, with some room around the image.
const vec2 kSpriteOrigin = vec2(1024.0, 64.0);
const float kField = 8192.0;

bool is_sprite(vec2 coords) {
  return coords.x < -512.0 && coords.y < 0.0;
}

vec2 sprite_field(vec2 coords) {
  return floor((-coords - kSpriteOrigin + 64.0) / kField);
}

// Which image a sprite is from.
float sprite_image(vec2 coords) {
  vec2 field = sprite_field(coords);
  return field.x + 3.0 * field.y;
}

// The place in that image, in its pixels.
vec2 sprite_place(vec2 coords) {
  return -coords - kSpriteOrigin - sprite_field(coords) * kField;
}
