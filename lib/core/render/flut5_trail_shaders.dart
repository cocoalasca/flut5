import 'dart:ui' show BlendMode;

/// The WebGL programs of a `Flut5TrailSurface`.
///
/// They have to give every pixel the colour it has when Flutter draws the same
/// mesh with `shaders/flut5_shapes.frag` and `shaders/flut5_sprites.frag`. So
/// what a shape covers and where a sprite lies is worked out by the same text:
/// those shaders include `shaders/flut5_shapes.glsl`, and the programs here get
/// it as `functions`, see `Flut5Shaders.shapeFunctions`. They only read their
/// images differently, by number instead of by name.
abstract final class Flut5TrailShaders() {
  static const String _version = '#version 300 es\n';
  static const String _precision =
      'precision highp float;\nprecision highp sampler2D;\n';
  static const String _header = '$_version$_precision';

  /// Covers everything with one triangle.
  static const String everywhere = '''$_header
void main() {
  vec2 corner = vec2(gl_VertexID & 1, gl_VertexID >> 1);
  gl_Position = vec4(corner * 4.0 - 1.0, 0.0, 1.0);
}
''';

  /// One colour, premultiplied.
  static final String fill = '''${_start(isMixed: false)}
uniform vec4 u_color;
void main() {
  show(u_color);
}
''';

  /// The trail as it is, its first row at the top.
  static const String copy = '''$_header
uniform sampler2D u_trail;
uniform float u_height;
out vec4 frag_color;
void main() {
  ivec2 at = ivec2(gl_FragCoord.x, u_height - gl_FragCoord.y);
  frag_color = texelFetch(u_trail, at, 0);
}
''';

  /// A picture over everything.
  static const String picture = '''$_header
uniform sampler2D u_picture;
uniform vec2 u_pixels;
out vec4 frag_color;
void main() {
  frag_color = texture(u_picture, gl_FragCoord.xy / u_pixels);
}
''';

  /// Corners of a mesh. Colours come as the bytes of an ARGB number, the lowest
  /// one first.
  static const String corners = '''$_header
layout(location = 0) in vec2 a_position;
layout(location = 1) in vec2 a_coordinates;
layout(location = 2) in vec4 a_color;
uniform vec2 u_size;
out vec2 v_coordinates;
out vec4 v_color;
void main() {
  v_coordinates = a_coordinates;
  v_color = vec4(a_color.zyx * a_color.w, a_color.w);
  gl_Position = vec4(a_position / u_size * 2.0 - 1.0, 0.0, 1.0);
}
''';

  /// The same for corners with a blend mode each, see [_mixedOutput].
  static const String mixedCorners = '''$_header
layout(location = 0) in vec2 a_position;
layout(location = 1) in vec2 a_coordinates;
layout(location = 2) in vec4 a_color;
layout(location = 3) in float a_mode;
uniform vec2 u_size;
out vec2 v_coordinates;
out vec4 v_color;
out vec3 v_mode;
const vec3 kModes[4] = vec3[4](
  vec3(1.0, 1.0, 0.0), vec3(1.0, 0.0, 0.0),
  vec3(1.0, 0.0, 1.0), vec3(0.0, 1.0, -1.0));
void main() {
  v_coordinates = a_coordinates;
  v_color = vec4(a_color.zyx * a_color.w, a_color.w);
  v_mode = kModes[int(a_mode + 0.5)];
  gl_Position = vec4(a_position / u_size * 2.0 - 1.0, 0.0, 1.0);
}
''';

  /// The modes in the order of the numbers that [mixedCorners] takes.
  static const List<BlendMode> mixedModes = [
    BlendMode.srcOver,
    BlendMode.plus,
    BlendMode.screen,
    BlendMode.multiply,
  ];

  /// How the pixels of a program start whose `show` gives one its colour, as far
  /// as the clip leaves it. For [mixedCorners] it [isMixed].
  static String _start({required bool isMixed}) => isMixed
      ? '$_version#extension GL_EXT_blend_func_extended : require\n'
            '$_precision$_clip$_mixedOutput'
      : '$_header$_clip$_plainOutput';

  /// The clip is an upright rect: its middle and half its size, in pixels, and
  /// how round its corners are, or less than 0 if there is no clip. A pixel
  /// takes as much of the colour as is covered: each way from the side of the
  /// clip that is nearest, but never more than the clip is wide. At a round
  /// corner the distance to the arc may leave less.
  static const String _clip = '''
uniform vec4 u_clip;
uniform float u_clip_radius;
float clip_coverage() {
  if (u_clip_radius < 0.0) return 1.0;
  vec2 inside = u_clip.zw - abs(gl_FragCoord.xy - u_clip.xy);
  vec2 covered = clamp(min(inside + 0.5, 2.0 * u_clip.zw), 0.0, 1.0);
  float coverage = covered.x * covered.y;
  float radius = u_clip_radius;
  if (radius > 0.0 && inside.x < radius && inside.y < radius) {
    float inside_arc = radius - length(radius - inside);
    coverage = min(coverage, clamp(inside_arc + 0.5, 0.0, 1.0));
  }
  return coverage;
}
''';

  static const String _plainOutput = '''
out vec4 frag_color;
void show(vec4 color) {
  frag_color = color * clip_coverage();
}
''';

  /// Has the GPU blend each pixel in a mode of its own. With `s` for the colour
  /// and `a` for its opacity, what is there is multiplied by `1 - a` to put the
  /// colour over it, by `1` to add it, by `1 - s` for a screen, and by
  /// `1 - a + s` to multiply, on something opaque. Only that adds nothing.
  static const String _mixedOutput = '''
in vec3 v_mode;
layout(location = 0, index = 0) out vec4 frag_color;
layout(location = 0, index = 1) out vec4 frag_taken;
void show(vec4 color) {
  color *= clip_coverage();
  frag_color = color * v_mode.x;
  frag_taken = color.a * v_mode.y + color * v_mode.z;
}
''';

  static String shapes(String functions, {bool isMixed = false}) =>
      '''${_start(isMixed: isMixed)}
in vec2 v_coordinates;
in vec4 v_color;
$functions
void main() {
  show(v_color * shape_coverage(v_coordinates));
}
''';

  static String shapesAndSprites(String functions, {bool isMixed = false}) =>
      '''${_start(isMixed: isMixed)}
in vec2 v_coordinates;
in vec4 v_color;
uniform sampler2D u_images[12];
$functions
vec4 sprite_color(vec2 coords) {
  vec2 place = sprite_place(coords);
  switch (int(sprite_image(coords) + 0.5)) {
$_imageCases
  }
  return vec4(0.0);
}

void main() {
  vec2 coords = v_coordinates;
  vec4 color;
  if (is_sprite(coords)) {
    color = sprite_color(coords);
  } else {
    color = vec4(shape_coverage(coords));
  }
  show(v_color * color);
}
''';

  static const String _imageCases = '''
    case 0: return texture(u_images[0], place / vec2(textureSize(u_images[0], 0)));
    case 1: return texture(u_images[1], place / vec2(textureSize(u_images[1], 0)));
    case 2: return texture(u_images[2], place / vec2(textureSize(u_images[2], 0)));
    case 3: return texture(u_images[3], place / vec2(textureSize(u_images[3], 0)));
    case 4: return texture(u_images[4], place / vec2(textureSize(u_images[4], 0)));
    case 5: return texture(u_images[5], place / vec2(textureSize(u_images[5], 0)));
    case 6: return texture(u_images[6], place / vec2(textureSize(u_images[6], 0)));
    case 7: return texture(u_images[7], place / vec2(textureSize(u_images[7], 0)));
    case 8: return texture(u_images[8], place / vec2(textureSize(u_images[8], 0)));
    case 9: return texture(u_images[9], place / vec2(textureSize(u_images[9], 0)));
    case 10: return texture(u_images[10], place / vec2(textureSize(u_images[10], 0)));
    case 11: return texture(u_images[11], place / vec2(textureSize(u_images[11], 0)));''';

  /// A run of sprites, one per instance, in the form of `Canvas.drawRawAtlas`.
  ///
  /// Each is nearer than those before it, for the depth test: `u_first` is the
  /// place in the run of the first one to draw, `u_count` how many it has.
  /// Sprites less opaque than `u_least_alpha` are left out.
  static const String run = '''$_header
layout(location = 0) in vec4 a_transform;
layout(location = 1) in vec4 a_rect;
layout(location = 2) in vec4 a_color;
uniform vec2 u_size;
uniform mat2 u_axes;
uniform vec2 u_origin;
uniform float u_first;
uniform float u_count;
uniform float u_least_alpha;
uniform sampler2D u_image;
invariant gl_Position;
out vec2 v_place;
out vec4 v_color;
void main() {
  vec2 corner = vec2(gl_VertexID & 1, gl_VertexID >> 1);
  vec2 local = corner * (a_rect.zw - a_rect.xy);
  vec2 along = a_transform.xy;
  vec2 at = local.x * along + local.y * vec2(-along.y, along.x);
  at = u_axes * (at + a_transform.zw) + u_origin;
  v_place = (a_rect.xy + local) / vec2(textureSize(u_image, 0));
  v_color = vec4(a_color.zyx * a_color.w, a_color.w);
  float nearness = (u_first + float(gl_InstanceID)) / u_count;
  gl_Position = vec4(at / u_size * 2.0 - 1.0, 1.0 - 2.0 * nearness, 1.0);
  if (a_color.w < u_least_alpha) gl_Position = vec4(2.0, 2.0, 0.0, 1.0);
}
''';

  static final String runPixels = '''${_start(isMixed: false)}
in vec2 v_place;
in vec4 v_color;
uniform sampler2D u_image;
void main() {
  show(v_color * texture(u_image, v_place));
}
''';

  /// Only the pixels of a run that hide what is under them.
  static final String runCover = '''${_start(isMixed: false)}
in vec2 v_place;
in vec4 v_color;
uniform sampler2D u_image;
void main() {
  show(v_color * texture(u_image, v_place));
  if (frag_color.a < 0.9999) discard;
}
''';
}
