extends Node3D
# JUST SURVIVE - Godot 4 vertical slice: "Valley collapse" (earthquake).
# Everything is built in code so the project is just: project.godot, main.tscn, main.gd.
# Two looks, switched from the menu (saved in user://style.cfg):
#   cel: flat two-tone lighting, rim light, bold ink outlines, full resolution
#   ps1: low-res chunky pixels, 15-bit colour + dither, wobbling vertices, warping textures
#   pastel: soft flat shading, no outlines, muted pastel palette, thick layered mist, sun haze
#   retro: 90s software-renderer shooter look - chunky pixels, gritty high-contrast textures,
#          stepped lighting that darkens in bands with distance, a small hard-banded palette

const LEVEL_LEN := 1400.0
const GRAV := 26.0
const JUMP_V := 9.5
const LANE_LIMIT := 5.0
const MAX_HEALTH := 3
const WALL_X := 10.0
const SPAN := 11.0            # width of full-width hazards across the canyon

# shared by every toon material: box-projected UVs and the cel light model
const TOON_COMMON := """
varying vec3 wp;
varying vec3 wn;
vec2 box_uv(vec3 p, vec3 n) {
	vec3 a = abs(n);
	if (a.y > a.x && a.y > a.z) return p.xz;
	if (a.x > a.z) return p.zy;
	return p.xy;
}
void light() {
	float lit = smoothstep(0.0, 0.05, dot(NORMAL, LIGHT));
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * mix(0.36, 1.0, lit) / PI;
	float rim = smoothstep(0.64, 0.68, 1.0 - max(dot(NORMAL, VIEW), 0.0)) * lit;
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * rim * 0.4 / PI;
}
"""

# pastel: soft wrap-around light with gentle shadows, no rim, no hard bands
const SOFT_COMMON := """
varying vec3 wp;
varying vec3 wn;
vec2 box_uv(vec3 p, vec3 n) {
	vec3 a = abs(n);
	if (a.y > a.x && a.y > a.z) return p.xz;
	if (a.x > a.z) return p.zy;
	return p.xy;
}
void light() {
	float lit = smoothstep(-0.35, 0.75, dot(NORMAL, LIGHT));
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * mix(0.58, 1.0, lit) / PI;
}
"""

# retro: lighting in hard steps
const RETRO_COMMON := """
varying vec3 wp;
varying vec3 wn;
vec2 box_uv(vec3 p, vec3 n) {
	vec3 a = abs(n);
	if (a.y > a.x && a.y > a.z) return p.xz;
	if (a.x > a.z) return p.zy;
	return p.xy;
}
void light() {
	float lit = floor(clamp(dot(NORMAL, LIGHT), 0.0, 1.0) * 3.0 + 0.5) / 3.0;
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * mix(0.5, 1.0, lit) / PI;
}
"""

const RETRO_SHADER := """
shader_type spatial;
render_mode specular_disabled;
uniform sampler2D tex : filter_nearest, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float tex_scale = 0.5;
uniform float tex_amt = 0.3;
uniform float emit = 0.0;
uniform float dim_amt = 0.5;
uniform float dim_range = 70.0;
%s
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
}
void fragment() {
	// gritty: the little noise textures pushed to high contrast, sampled without smoothing
	vec3 t = texture(tex, box_uv(wp, wn) * tex_scale).rgb;
	t = mix(vec3(0.92), clamp((t - 0.8) * 2.2 + 0.9, 0.15, 1.25), 0.8);
	vec3 c = tint.rgb * t;
	// light diminishing: surfaces get darker in steps the farther away they are
	float dim = 1.0 - floor(clamp(length(VERTEX) / dim_range, 0.0, 1.0) * 6.0) / 6.0 * dim_amt;
	ALBEDO = c * dim;
	EMISSION = c * emit;
	ROUGHNESS = 1.0;
}
"""

const RETRO_POST_SHADER := """
shader_type canvas_item;
uniform vec2 res = vec2(180.0, 320.0);
uniform vec3 warm = vec3(1.04, 0.97, 0.9);
void fragment() {
	vec3 c = texture(TEXTURE, UV).rgb;
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(vec3(l), c, 1.15);
	c = (c - 0.5) * 1.12 + 0.5;
	c *= warm;
	// a small palette: every channel snapped to 12 levels, with a fine 4x4 ordered dither
	// so smooth gradients like the sky blend instead of banding
	ivec2 q = ivec2(mod(FRAGCOORD.xy, 4.0));
	int bi = q.x + q.y * 4;
	float bayer[16] = float[](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
	c += (bayer[bi] / 16.0 - 0.47) / 11.0;
	c = floor(clamp(c, 0.0, 1.0) * 11.0 + 0.5) / 11.0;
	COLOR = vec4(c, 1.0);
}
"""

const PASTEL_POST_SHADER := """
shader_type canvas_item;
uniform vec2 res = vec2(1080.0, 1920.0);
void fragment() {
	vec3 c = texture(TEXTURE, UV).rgb;
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(vec3(l), c, 0.88);
	c = c * 0.88 + vec3(0.09, 0.09, 0.08);
	float g = 1.0 - smoothstep(0.0, 0.85, distance(UV * vec2(1.0, 1.4), vec2(0.28, 0.06)));
	c += vec3(1.0, 0.95, 0.72) * g * g * 0.22;
	COLOR = vec4(c, 1.0);
}
"""

const TOON_SHADER := """
shader_type spatial;
render_mode specular_disabled;
uniform sampler2D tex : filter_linear_mipmap, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float tex_scale = 0.5;
uniform float tex_amt = 0.3;
uniform float emit = 0.0;
%s
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
}
void fragment() {
	vec3 t = texture(tex, box_uv(wp, wn) * tex_scale).rgb;
	vec3 c = tint.rgb * mix(vec3(1.0), t * 1.15, tex_amt);
	ALBEDO = c;
	EMISSION = c * emit;
	ROUGHNESS = 1.0;
}
"""

const CEL_ROAD_SHADER := """
shader_type spatial;
render_mode specular_disabled;
uniform sampler2D tex : filter_linear_mipmap, repeat_enable;
uniform vec4 asphalt : source_color;
uniform vec4 track : source_color;
uniform vec4 mud : source_color;
uniform vec4 line : source_color;
uniform vec4 dash : source_color;
uniform float end1 = 420.0;
uniform float end2 = 980.0;
%s
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = vec3(0.0, 1.0, 0.0);
}
void fragment() {
	float d = -wp.z;
	float ax = abs(wp.x);
	vec3 col;
	if (d < end1) {
		col = asphalt.rgb;
		if (ax > 1.95 && ax < 2.1) col = line.rgb;
		if (ax < 0.08 && mod(d, 8.0) < 4.0) col = dash.rgb;
	} else if (d < end2) {
		col = track.rgb;
	} else {
		col = mud.rgb;
	}
	ALBEDO = col * mix(1.0, texture(tex, wp.xz * 0.5).r * 1.15, 0.2);
	ROUGHNESS = 1.0;
}
"""

# ink outlines: each object gets an inside-out copy pushed out a fixed number of pixels
# along smoothed normals (averaged per corner so box edges don't split apart)
# sea surface: gentle vertex swell, streaks of foam from the noise texture
const WATER_SHADER := """
shader_type spatial;
render_mode specular_disabled;
uniform sampler2D tex : filter_linear_mipmap, repeat_enable;
uniform vec4 deep : source_color;
uniform vec4 shallow : source_color;
uniform vec4 foam : source_color;
%s
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float h = sin(wp.x * 0.45 + TIME * 1.6) * 0.1 + sin(wp.z * 0.28 - TIME * 1.1) * 0.12 + sin((wp.x + wp.z) * 0.7 + TIME * 2.3) * 0.05;
	VERTEX.y += h;
	wp.y += h;
	NORMAL = normalize(vec3(-cos(wp.x * 0.45 + TIME * 1.6) * 0.05, 1.0, -cos(wp.z * 0.28 - TIME * 1.1) * 0.04));
}
void fragment() {
	float n = texture(tex, wp.xz * 0.05 + vec2(TIME * 0.015, -TIME * 0.04)).r * 0.6 + texture(tex, wp.xz * 0.17 + vec2(-TIME * 0.03, -TIME * 0.06)).r * 0.4;
	float f = smoothstep(0.8, 0.93, n + 0.08 * sin(wp.z * 0.5 + TIME * 2.0));
	vec3 c = mix(deep.rgb, shallow.rgb, n * 0.8);
	ALBEDO = mix(c, foam.rgb, f);
	ROUGHNESS = 0.7;
}
"""

const INK_SHADER := """
shader_type spatial;
render_mode unshaded, cull_front, specular_disabled;
uniform vec4 line_color : source_color = vec4(0.1, 0.07, 0.1, 1.0);
uniform float width = 2.5;
void vertex() {
	vec4 clip = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	vec3 n = mat3(MODELVIEW_MATRIX) * NORMAL;
	vec2 dir = (PROJECTION_MATRIX * vec4(n, 0.0)).xy;
	dir = length(dir) > 1e-5 ? normalize(dir) : vec2(0.0);
	float w = width * clamp(20.0 / max(clip.w, 0.1), 0.6, 1.0);
	clip.xy += dir * w * 2.0 / VIEWPORT_SIZE * clip.w;
	POSITION = clip;
}
void fragment() {
	ALBEDO = line_color.rgb;
}
"""

const CEL_POST_SHADER := """
shader_type canvas_item;
uniform vec2 res = vec2(1080.0, 1920.0);
void fragment() {
	vec3 c = texture(TEXTURE, UV).rgb;
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	COLOR = vec4(mix(vec3(l), c, 1.18), 1.0);
}
"""

# shared vertex stage: world-space box-projected UVs, vertex snapping, affine UVs
const PSX_VERTEX := """
const vec2 SNAP = vec2(100.0, 180.0);
varying vec3 uvw;
varying vec3 wp;
vec4 psx_position(vec3 v, mat4 mv, mat4 proj) {
	vec4 clip = proj * mv * vec4(v, 1.0);
	if (clip.w > 0.0) {
		vec3 ndc = clip.xyz / clip.w;
		ndc.xy = floor(ndc.xy * SNAP + 0.5) / SNAP;
		clip.xyz = ndc * clip.w;
	}
	return clip;
}
vec2 box_uv(vec3 p, vec3 n) {
	vec3 a = abs(n);
	if (a.y > a.x && a.y > a.z) return p.xz;
	if (a.x > a.z) return p.zy;
	return p.xy;
}
"""

const PSX_SHADER := """
shader_type spatial;
render_mode vertex_lighting, specular_disabled, diffuse_lambert;
uniform sampler2D tex : filter_nearest, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float tex_scale = 0.5;
uniform float emit = 0.0;
%s
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 wn = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
	vec2 uv = box_uv(wp, wn) * tex_scale;
	POSITION = psx_position(VERTEX, MODELVIEW_MATRIX, PROJECTION_MATRIX);
	uvw = vec3(uv * POSITION.w, POSITION.w);
}
void fragment() {
	vec3 c = texture(tex, uvw.xy / uvw.z).rgb * tint.rgb;
	ALBEDO = c;
	EMISSION = c * emit;
	ROUGHNESS = 1.0;
}
"""

const PSX_ROAD_SHADER := """
shader_type spatial;
render_mode vertex_lighting, specular_disabled, diffuse_lambert;
uniform sampler2D tex : filter_nearest, repeat_enable;
uniform vec4 asphalt : source_color;
uniform vec4 track : source_color;
uniform vec4 mud : source_color;
uniform vec4 line : source_color;
uniform vec4 dash : source_color;
uniform float end1 = 420.0;
uniform float end2 = 980.0;
%s
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	POSITION = psx_position(VERTEX, MODELVIEW_MATRIX, PROJECTION_MATRIX);
	uvw = vec3(wp.xz * 0.5 * POSITION.w, POSITION.w);
}
void fragment() {
	float d = -wp.z;
	float ax = abs(wp.x);
	vec3 col;
	if (d < end1) {
		col = asphalt.rgb;
		if (ax > 2.0 && ax < 2.12) col = line.rgb;
		if (ax < 0.07 && mod(d, 8.0) < 4.0) col = dash.rgb;
	} else if (d < end2) {
		col = track.rgb;
	} else {
		col = mud.rgb;
	}
	ALBEDO = col * texture(tex, uvw.xy / uvw.z).rgb;
	ROUGHNESS = 1.0;
}
"""

const PSX_POST_SHADER := """
shader_type canvas_item;
uniform vec2 res = vec2(200.0, 360.0);
const float BAYER[16] = float[16](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	ivec2 p = ivec2(floor(UV * res)) % 4;
	float d = BAYER[p.x + p.y * 4] / 16.0 - 0.5;
	c.rgb = floor(c.rgb * 31.0 + d + 0.5) / 31.0;
	COLOR = vec4(c.rgb, 1.0);
}
"""

# ultra: an add-on to whichever look is chosen, never a replacement. Each style keeps its own
# shaders, resolution, palette snapping and outlines; Ultra only adds real sun shadows (the
# style light() functions multiply ATTENUATION, so shadows follow each style's own banding),
# ambient occlusion, glow on bright/emissive things, and anti-aliasing for the smooth styles.

# palettes per look; the vars below are filled from PAL[style] in _ready
var PAL := {
	"cel": {
		"FOG": [Color8(252, 214, 168), Color8(240, 196, 146), Color8(206, 146, 104)],
		"SKY_TOP": [Color8(86, 146, 214), Color8(150, 110, 120)],
		"DANGER": Color8(200, 96, 60), "SKIN": Color8(150, 96, 62), "SLEEVE": Color8(36, 46, 88), "GLOVE": Color8(40, 36, 44),
		"TRUNK": Color8(156, 74, 48), "FOLIAGE": [Color8(72, 164, 82), Color8(52, 136, 66)], "SNAP_TIP": Color8(240, 210, 152),
		"ROCK": Color8(180, 168, 156), "WOOD": Color8(176, 114, 62), "WOOD_DARK": Color8(112, 72, 44), "DUST": Color8(214, 196, 172),
		"DIRT": Color8(204, 154, 98), "WALL": Color8(204, 176, 146), "CLOUD": Color8(226, 222, 216), "CLOUD_UNDER": Color8(206, 160, 168),
		"SMOKE": Color8(66, 58, 62), "SUN": Color(1.0, 0.88, 0.74),
		"CAR_COLORS": [Color8(228, 62, 52), Color8(242, 238, 228), Color8(52, 122, 216), Color8(252, 198, 40), Color8(70, 172, 92)],
		"ROAD": [Color8(86, 90, 108), Color8(204, 162, 110), Color8(152, 108, 72), Color8(252, 252, 246), Color8(255, 204, 40)],
	},
	"ps1": {
		"FOG": [Color8(240, 206, 162), Color8(222, 184, 138), Color8(184, 136, 100)],
		"SKY_TOP": [Color8(96, 146, 206), Color8(140, 108, 110)],
		"DANGER": Color8(170, 84, 50), "SKIN": Color8(140, 92, 60), "SLEEVE": Color8(50, 42, 46), "GLOVE": Color8(38, 34, 36),
		"TRUNK": Color8(124, 62, 42), "FOLIAGE": [Color8(52, 88, 56), Color8(40, 72, 46)], "SNAP_TIP": Color8(214, 184, 138),
		"ROCK": Color8(150, 142, 132), "WOOD": Color8(120, 84, 58), "WOOD_DARK": Color8(80, 56, 40), "DUST": Color8(210, 190, 164),
		"DIRT": Color8(150, 122, 90), "WALL": Color8(176, 166, 152), "CLOUD": Color8(206, 200, 194), "CLOUD_UNDER": Color8(176, 146, 146),
		"SMOKE": Color8(58, 50, 50), "SUN": Color(1.0, 0.86, 0.72),
		"CAR_COLORS": [Color8(168, 52, 44), Color8(214, 208, 194), Color8(64, 96, 140), Color8(196, 160, 60), Color8(78, 110, 80)],
		"ROAD": [Color8(96, 96, 104), Color8(168, 140, 104), Color8(118, 92, 68), Color8(222, 222, 212), Color8(236, 192, 52)],
	},
	"pastel": {
		"FOG": [Color8(252, 222, 186), Color8(244, 208, 172), Color8(222, 172, 146)],
		"SKY_TOP": [Color8(132, 186, 204), Color8(186, 142, 140)],
		"DANGER": Color8(214, 124, 100), "SKIN": Color8(198, 146, 116), "SLEEVE": Color8(70, 98, 116), "GLOVE": Color8(64, 64, 74),
		"TRUNK": Color8(112, 82, 72), "FOLIAGE": [Color8(78, 126, 110), Color8(60, 106, 94)], "SNAP_TIP": Color8(242, 226, 194),
		"ROCK": Color8(198, 188, 174), "WOOD": Color8(188, 144, 108), "WOOD_DARK": Color8(132, 100, 84), "DUST": Color8(232, 220, 202),
		"DIRT": Color8(216, 188, 154), "WALL": Color8(228, 212, 190), "CLOUD": Color8(242, 238, 230), "CLOUD_UNDER": Color8(222, 192, 188),
		"SMOKE": Color8(112, 106, 110), "SUN": Color(1.0, 0.96, 0.86),
		"CAR_COLORS": [Color8(222, 114, 100), Color8(242, 236, 224), Color8(112, 152, 192), Color8(238, 202, 122), Color8(122, 172, 142)],
		"ROAD": [Color8(132, 138, 148), Color8(216, 188, 152), Color8(178, 142, 114), Color8(246, 244, 236), Color8(242, 208, 112)],
	},
	"retro": {
		"FOG": [Color8(204, 220, 230), Color8(196, 200, 196), Color8(184, 168, 150)],
		"SKY_TOP": [Color8(52, 120, 210), Color8(70, 120, 186)],
		"DANGER": Color8(170, 40, 30), "SKIN": Color8(196, 140, 100), "SLEEVE": Color8(96, 120, 70), "GLOVE": Color8(84, 70, 54),
		"TRUNK": Color8(126, 90, 60), "FOLIAGE": [Color8(84, 146, 60), Color8(62, 118, 48)], "SNAP_TIP": Color8(220, 196, 144),
		"ROCK": Color8(160, 152, 140), "WOOD": Color8(160, 112, 68), "WOOD_DARK": Color8(110, 78, 52), "DUST": Color8(200, 180, 150),
		"DIRT": Color8(176, 140, 96), "WALL": Color8(150, 158, 120), "CLOUD": Color8(240, 240, 236), "CLOUD_UNDER": Color8(190, 196, 204),
		"SMOKE": Color8(70, 62, 58), "SUN": Color(1.0, 0.97, 0.9),
		"CAR_COLORS": [Color8(150, 40, 30), Color8(170, 160, 140), Color8(70, 80, 96), Color8(170, 130, 50), Color8(70, 90, 56)],
		"ROAD": [Color8(120, 118, 116), Color8(186, 156, 112), Color8(150, 116, 84), Color8(226, 222, 212), Color8(230, 190, 60)],
	},
}
var style := "cel"
var lite := false              # Light detail: lower render resolution, fewer objects
var ultra := false             # Ultra detail: the chosen style plus shadows, SSAO and glow (desktop)
var phone := false             # running on a phone or in a web browser
var fps_label: Label           # frame-rate readout, shown only in debug/test builds
var fps_t := 0.0
var fps_worst := 0.0
var perf_log := "--perf" in _args()   # print the readout to the console too
var perf_dumped := false
var shots_taken := {}
var shots_done := false
# test-only flags (debug builds): --god can't be hurt in the sky, --autorift flies into the rip
var test_god := (_dev_ok() and "--god" in _args() or bool(Engine.get_meta("dev_god", false)))
var test_autorift := _dev_ok() and "--autorift" in _args()

# --perf only: which meshes in the scene cost the most triangles (grouped by shape and parent)
func _perf_dump() -> void:
	var groups := {}
	var stack: Array = [world]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D and (n as MeshInstance3D).is_visible_in_tree() and (n as MeshInstance3D).mesh:
			var mi := n as MeshInstance3D
			var tris := 0
			for s in mi.mesh.get_surface_count():
				var arr := mi.mesh.surface_get_arrays(s)
				var idx = arr[Mesh.ARRAY_INDEX]
				tris += (idx.size() if idx != null and idx.size() > 0 else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
			var ink := mi.material_override == ink_mat and ink_mat != null
			var key := "%s %s tris=%d parent=%s" % ["INK" if ink else "", mi.mesh.get_class(), tris, mi.get_parent().name]
			var g: Array = groups.get(key, [0, 0])
			groups[key] = [g[0] + 1, g[1] + tris]
	var keys := groups.keys()
	keys.sort_custom(func(a, b): return groups[a][1] > groups[b][1])
	var total := 0
	for k in keys:
		total += groups[k][1]
	print("PERFDUMP total_tris=%d groups=%d" % [total, keys.size()])
	for k in keys.slice(0, 20):
		print("PERFDUMP %7d tris  x%-4d %s" % [groups[k][1], groups[k][0], k])
var detail_btn: Button
var FOG: Array
var SKY_TOP: Array
var DANGER: Color
var SKIN: Color
var SLEEVE: Color
var GLOVE: Color
var TRUNK: Color
var FOLIAGE: Array
var SNAP_TIP: Color
var ROCK: Color
var WOOD: Color
var WOOD_DARK: Color
var DUST: Color
var DIRT: Color
var CAR_COLORS: Array
var slab_t := 4.0
var smoke_cols: Array = []
var style_btn: Button

# ---- levels: quake (on foot) then tsunami (in a kayak)
# ---- wingsuit skydive
const SKY_ALT0 := 1400.0      # altitude at the start of the glide
const SKY_SLOPE := 0.4        # glide path drops 0.4 m per metre forward
const SKY_CHUTE := 240.0      # pull the chute at this altitude
const SKY_FWD := 50.0         # forward speed
var ly := 0.0                 # height above/below the glide path (up/down)
var vly := 0.0
var sky_root: Node3D
var sky_wings: Node3D
var buddy: Node3D
var canopy: Node3D
var chute_t := 0.0
var chute_alt := 0.0
var meteor_t := 8.0
var cloud_z := 0.0
func sky_path(d: float) -> float:
	return SKY_ALT0 - SKY_SLOPE * d
func sky_alt() -> float:
	return sky_path(dist) + ly

var TPAL := {
	"cel": {"FOG": [Color8(150, 170, 180), Color8(122, 148, 162), Color8(94, 122, 140)], "SKY": [Color8(60, 76, 92), Color8(44, 52, 66)],
		"SEA": Color8(26, 74, 96), "SEA2": Color8(52, 118, 140), "FOAM": Color8(236, 246, 248), "BLD": [Color8(214, 206, 196), Color8(196, 186, 172), Color8(176, 182, 188), Color8(222, 200, 176)],
		"KAYAK": Color8(232, 86, 46), "PADDLE": Color8(252, 206, 60)},
	"ps1": {"FOG": [Color8(130, 146, 154), Color8(108, 128, 140), Color8(84, 106, 122)], "SKY": [Color8(56, 68, 82), Color8(40, 46, 58)],
		"SEA": Color8(24, 60, 78), "SEA2": Color8(44, 96, 114), "FOAM": Color8(220, 230, 232), "BLD": [Color8(176, 170, 162), Color8(160, 152, 140), Color8(146, 150, 156), Color8(184, 166, 146)],
		"KAYAK": Color8(196, 74, 40), "PADDLE": Color8(214, 176, 54)},
	"pastel": {"FOG": [Color8(190, 214, 206), Color8(170, 200, 196), Color8(146, 180, 182)], "SKY": [Color8(110, 156, 160), Color8(90, 126, 136)],
		"SEA": Color8(68, 124, 134), "SEA2": Color8(116, 168, 170), "FOAM": Color8(242, 246, 242), "BLD": [Color8(234, 222, 206), Color8(222, 206, 188), Color8(202, 210, 208), Color8(238, 216, 192)],
		"KAYAK": Color8(232, 122, 92), "PADDLE": Color8(244, 212, 122)},
	"retro": {"FOG": [Color8(204, 222, 234), Color8(192, 212, 226), Color8(176, 198, 214)], "SKY": [Color8(52, 122, 212), Color8(66, 132, 214)],
		"SEA": Color8(30, 96, 126), "SEA2": Color8(58, 140, 156), "FOAM": Color8(230, 238, 236), "BLD": [Color8(214, 202, 184), Color8(194, 182, 164), Color8(184, 188, 192), Color8(222, 196, 166)],
		"KAYAK": Color8(214, 72, 36), "PADDLE": Color8(232, 186, 64)},
}
var level := "quake"
var retry_level := "quake"
var jt := 0.0                 # jump / intro cinematic clock
var flash := 0.0:             # white screen flash: lightning, the splash
	set(v):
		flash = v if v <= flash else flash + (v - flash) * fx_flash
var boost := 0.0              # paddle burst timer
var brace := false
var whirl_pull := 0.0
var bolt_t := 3.0
var water: MeshInstance3D
var sea: Node3D               # the sea below the cliff at the end of the quake level
var wave: Node3D              # the tsunami chasing you
var bow: Node3D
var paddle: Node3D
var dust: CPUParticles3D
var cap_label: Label
var cap_t := 0.0
var flash_rect: ColorRect
var black_rect: ColorRect
var level_btn: Button

# ---- opening cinematic: driving through the redwoods when the quake hits
var cine_seen := false
var cine_quaked := false
var tree_hit := false
var hole_made := false
var said_run := false
var car_z := 0.0
var car_node: Node3D = null
var fall_tree: Node3D = null
var cockpit: Node3D
var wheel: Node3D
var cine_eye := 1.25
var cine_yaw := 0.0
var cine_pitch := 0.0
var skip_btn: Button

# ---- tour: plays every set piece back to back without playing (menu button)
var tour := -1
var tour_t := 0.0
var tour_speed := 0.0
var tour_prev_retry := "quake"
var tour_btn: Button

# ---- seaplane rescue at the end of the tsunami level
var plane: Node3D
var prop: Node3D
var ramp: Node3D
var out_of_kayak := false
var r_freeze := 0.0           # dist frozen at the start of the pull-out, so the town stays put below
var r_kayak: Node3D = null    # the kayak you leave behind, for the wave to swallow
var r_crash := false

# where the front of the wave is during the rescue (world z), on its own timeline so it visibly
# gains: ~25 m back while you board, ~7 m off the ramp as the plane starts its run, ~3 m at lift-off,
# then the plane pulls away from it
const RAMP_END := 5.6         # end of the lowered ramp, behind the plane's origin
func _wave_front(t: float) -> float:
	var start_gap := 7.0
	if t < 10.5:
		return lerp(r_p0 + 12.0, r_p0 - 85.0 + RAMP_END + start_gap, t / 10.5)
	if t < 13.0:
		# measured from the end of the ramp as the plane makes its run: 7 m closing to 3 m
		var u := (t - 10.5) / 2.5
		return r_p0 - 85.0 - 40.0 * u * u + RAMP_END + lerp(start_gap, 3.0, u)
	return r_p0 - 125.0 + RAMP_END + 3.0 - 15.0 * (t - 13.0)
const PULL_T := 14.8
const RESCUE_END := 22.0
var cine_roll := 0.0
var r_p0 := 0.0               # player z when the rescue starts
var r_dist0 := 0.0
var r_spray_t := 0.0

var state := "menu"          # menu, play, end
var dist := 0.0              # distance travelled (positive)
var px := 0.0                # lateral position
var py := 0.0                # height above ground
var vy := 0.0
var jumps := 0
var duck_t := 0.0
var health := MAX_HEALTH
# difficulty: 0 Easy, 1 Medium, 2 Hard, 3 Hard + Parkour
const DIFF_NAMES := ["Easy", "Medium", "Hard", "Hard + Parkour"]
const DIFF_SPEED := [0.85, 1.0, 1.12, 1.22]     # how fast you run / paddle (and everything comes at you)
const DIFF_GAP := [1.4, 1.0, 0.8, 0.68]         # spacing between obstacles
const DIFF_HAZ := [1.45, 1.0, 0.78, 0.65]       # time between boulders, mudslides, tremors, lightning
const DIFF_HP := [3, 3, 2, 1]                   # hearts you can have
const DIFF_CATCHUP := [0.6, 0.25, 0.12, 0.05]   # how fast you pull away from the disaster when running clean
# the skydive (and space) on top of those: more room between things, meteors aimed less tightly
# at you, and longer to recover after a hit, on the easier settings
const SKY_EASE := [1.6, 1.35, 1.0, 0.9]          # multiplies the gaps between obstacles and meteors
const SKY_AIM := [8.0, 6.5, 4.0, 3.0]           # how far to the side meteors are aimed from you (m)
const SKY_INVULN := [2.5, 2.0, 1.2, 1.0]        # seconds you can't be hit again after a hit
var difficulty := 1
var diff_btn: Button
func max_hp() -> int:
	return DIFF_HP[difficulty]
var stamina := 1.0
var chase := 22.0            # gap between player and the collapsing wall
var invuln := 0.0
var hurt := 0.0
var shake := 0.0:
	set(v):
		shake = v if v <= shake else shake + (v - shake) * fx_shake
var buzz_t := 0.0
var boulder_t := 2.0
var mud_t := 6.0
var vx := 0.0                # lateral velocity: steering has inertia, tremors drag you
var ruptured := false
var climaxed := false
var tr_t := 0.0              # current tremor: time, duration (0 = none), direction, strength
var tr_dur := 0.0
var tr_dir := 0.0
var tr_mag := 0.0
var tr_env := 0.0
var next_tr := 0.0
var lean_dir := 1.0          # which way the ground tilts in the climax
var step_side := 1.0

# procedural audio (no sound files): rumble, heartbeat, breathing, footsteps
const SR := 11025.0
const TAB_N := 32768          # ~3 s of precomputed noise, looped
var tab_rum := PackedFloat32Array()
var tab_breath := PackedFloat32Array()
var tab_brown := PackedFloat32Array()
var tab_i := 0
var audio: AudioStreamPlayer
var playback: AudioStreamGeneratorPlayback
var music: Node             # stage music from stems (music.gd), if music/<stage>/ has any
var a_brown := 0.0
var a_rum := 0.0
var a_lp1 := 0.0
var a_lp2 := 0.0
var a_breath_ph := 0.0
var a_rum_gain := 0.08
var a_breath_gain := 0.0
var a_breath_rate := 0.8
var a_thumps: Array = []     # [t, volume, phase]; t < 0 means it starts later
var a_hits: Array = []       # [t, volume] short noise bursts: footsteps, impacts
var hb_t := 0.5
var beat := 0.0              # 1 on each heartbeat, decays; drives the red pulse
var next_z := -25.0
var next_tree_z := 0.0
var tree_i := 0
var run_ph := 0.0
var ground_h := 0.0           # height of the ground under you (raised road slabs)
var run_time := 0.0          # seconds spent running this level; the breathing follows it
var look_dir := 0            # -1 left, 1 right, 2 behind
var gyro_yaw := 0.0
var held := {"l": false, "r": false, "d": false, "u": false}

var world: Node3D
var svc: SubViewportContainer
var post_mat: ShaderMaterial
var cam: Camera3D
var env: Environment
var sky_mat: ProceduralSkyMaterial
var sun: DirectionalLight3D
var ground: Node3D
var road: MeshInstance3D
var ground_mat: ShaderMaterial
var road_mat: ShaderMaterial
var side_walls: Array = []
var wall: Node3D
var hands: Array = []
var things: Array = []       # obstacle dictionaries
var mats := {}
var texs := {}
var toon_shader: Shader
var ink_mat: ShaderMaterial
var ink_cache := {}
var shadow_mat: StandardMaterial3D
var vignette_mat: ShaderMaterial
var hp_box: Control
var hearts: Array = []       # [glow TextureRect, heart TextureRect] per heart
var pct_label: Label
var title_label: Label
var sub_label: Label
var menu_box: Control
var play_btn: Button
var look_row: Control
# every button and label lives in ui_root: kept inside the screen's safe area (notches,
# rounded corners, home indicator) and scaled down when that area is smaller than UI_DESIGN
var ui_root: Control
const UI_DESIGN := Vector2(1080, 1920)

func _ready() -> void:
	randomize()
	# the UI keeps running while paused; the 3D world (and its particles) is pausable
	process_mode = Node.PROCESS_MODE_ALWAYS
	S.show_fps = OS.is_debug_build()     # test builds show the frame rate, as before
	_load_style()
	_load_progress()
	if perf_log:
		S.show_fps = true
	_setup_input()
	var pal: Dictionary = PAL[style]
	FOG = pal.FOG
	SKY_TOP = pal.SKY_TOP
	DANGER = pal.DANGER
	SKIN = pal.SKIN
	SLEEVE = pal.SLEEVE
	GLOVE = pal.GLOVE
	TRUNK = pal.TRUNK
	FOLIAGE = pal.FOLIAGE
	SNAP_TIP = pal.SNAP_TIP
	ROCK = pal.ROCK
	WOOD = pal.WOOD
	WOOD_DARK = pal.WOOD_DARK
	DUST = pal.DUST
	DIRT = pal.DIRT
	CAR_COLORS = pal.CAR_COLORS
	_build_viewport()
	_build_world()
	_build_ui()
	_build_audio()
	_fill_scenery()
	_build_overlays()
	_apply_settings()
	_show_menu("JUST SURVIVE", "Valley collapse\nRun. Jump. Duck. Don't stop.", "RUN")
	if Engine.has_meta("reopen_settings"):
		_open_settings(str(Engine.get_meta("reopen_settings")))
		Engine.remove_meta("reopen_settings")
	var args := _args()
	if "--sky" in args:
		retry_level = "sky"
	if "--bike" in args:
		retry_level = "bike"
	if "--car" in args:
		retry_level = "car"
	var deep_at := -1.0
	for a in args:
		if a == "--deep":
			deep_at = 0.0
		elif a == "--deephole":
			deep_at = -2.0
		elif a.begins_with("--deepat="):
			deep_at = float(a.get_slice("=", 1))
	if deep_at != -1.0:
		# test: into the deep, partway through it, or paddling straight at a building with a hole
		retry_level = "tsunami"
		_start()
		state = "play"
		chase = 12.0
		if deep_at == -2.0:
			_clear_things()
			next_z = -1e9
			_spawn_topple(-dist - 70.0)
			# not simply the last thing added: a big one adds its squid arm after itself
			var td: Dictionary = things.filter(func(x): return x.t == "topple").back()
			if not td.hole:
				td["hole"] = true
				_squid_arm(td, td.n, td.hh, td.len * 2.0)
			px = td.hx
		else:
			_start_deep()
			jt = 0.69
			_update_deepfall(0.02)
			if deep_at > 0.0:
				dist = LEVEL_LEN * deep_at
				deep_said = _deep_zone(dist)
				next_z = -dist - 40.0
				next_tree_z = -dist + 16.0
				_fill_scenery()
	var under_at := -1.0
	for a in args:
		if a == "--under":
			under_at = 0.0
		elif a == "--underend":
			under_at = 0.92
		elif a.begins_with("--underat="):
			under_at = float(a.get_slice("=", 1))
	if under_at >= 0.0:
		# test: straight into the secret underworld, optionally partway through it
		retry_level = "quake"
		_start()
		if state == "cine":
			_finish_cine()
		_start_under()
		jt = 0.69
		_update_underfall(0.02)
		if under_at > 0.0:
			dist = LEVEL_LEN * under_at
			under_said = _under_zone(dist)
			next_z = -dist - 40.0
			next_tree_z = -dist + 16.0
			_fill_scenery()
	if "--skyend" in args:
		retry_level = "sky"
		_start()
		jt = 5.99
		_update_skyintro(0.02)
		crash_on = false
		plane.visible = false
		if crash_smoke != null:
			crash_smoke.queue_free()
			crash_smoke = null
		ly = 0.0
		dist = (SKY_ALT0 - SKY_CHUTE - 40.0) / SKY_SLOPE
		next_z = -dist - 60.0
		cloud_z = -dist
	if "--rainbow" in args:
		# test: straight onto the rainbow bridge
		retry_level = "car"
		_start()
		for k in SECRETS:
			found[k] = true
		_start_rainbow()
	if "--space" in args or "--spaceend" in args:
		# test: straight through the rift into space, optionally near the black hole at the end
		retry_level = "sky"
		_start()
		jt = 5.99
		_update_skyintro(0.02)
		crash_on = false
		plane.visible = false
		if crash_smoke != null:
			crash_smoke.queue_free()
			crash_smoke = null
		_enter_rift()
		jt = 0.59
		_update_riftfall(0.02)
		if "--spaceend" in args:
			dist = BH_GRAB_AT - 150.0
			next_z = -dist - 60.0
	if "--tsunami" in args:
		retry_level = "tsunami"
	if "--autostart" in args:
		_start()
	if "--carend" in args and bike_on:
		# test: in the car, just short of the junction
		cockpit.visible = true
		for a in hands:
			a.visible = true
		_hold_hands(wheel, Vector3(-0.15, 0.1, 0.02), Vector3(0.15, 0.1, 0.02), Vector3(-60, 0, 0))
		_car_lights(true)
		landed_t = 20.0
		bike_t = 5.0
		_start_carrun(J_T - 260.0, 0.0, 30.0)
		invuln = 1e9
	if "--bikeend" in args and bike_on:
		# test: start just short of the end of the trail
		bt = BIKE_LEN - 70.0
		blava_t = bt - 100.0
		bnext = BIKE_LEN
		bike_t = 3.0
		bspeed = BIKE_TOP
		bike_from_land = false
	if "--nocine" in args and state == "cine":
		_finish_cine()
	if "--tour" in args:
		_start_tour()
	for a in args:
		if a.begins_with("--tourat="):
			# test: the tour from scene N
			_start_tour()
			tour = int(a.get_slice("=", 1)) - 1
			_tour_next()
	if "--cave" in args:
		cine_seen = true
		_start()
		ruptured = true
		_spawn_cave(-dist - 30.0)
	if "--rescue" in args:
		_reset_run(false)
		dist = LEVEL_LEN - 3.0
		next_tree_z = -dist + 40.0
		_set_level("tsunami")
		retry_level = "tsunami"
		state = "play"
		px = 0.0
		menu_box.visible = false
	if "--jump" in args:
		if state == "cine":
			_finish_cine()
		dist = LEVEL_LEN - 40.0
		next_z = -dist - 30.0
		next_tree_z = -dist
		_fill_scenery()
	# test: open an overlay at start (--settings=game|controls|display, --devmenu, --pausemenu)
	for a in args:
		if a.begins_with("--settings="):
			_open_settings(a.get_slice("=", 1))
	if "--devmenu" in args:
		_open_dev()
	if "--pausemenu" in args:
		_pause()
	if "--onboard" in args:
		_open_onboard(Callable())
	elif "--extras" in args:
		_open_ov(extras_box)
	elif "--endcard" in args or "--endwin" in args:
		var win := "--endwin" in args
		_finish_run("YOU SURVIVED" if win else "YOU DIDN'T MAKE IT", "You made it through every level." if win else "You ran into a fallen redwood. Jump it.",
			win, {"key": "quake", "prog": 0.37, "area": "Valley collapse", "test": true})
	elif not onboarded and OS.has_feature("mobile") and ov_stack.is_empty() and state == "menu":
		_open_onboard(Callable())

func _load_style() -> void:
	phone = OS.has_feature("web") or OS.has_feature("mobile")
	lite = phone
	var cfg := ConfigFile.new()
	if cfg.load("user://style.cfg") == OK:
		style = cfg.get_value("look", "style", style)
		lite = cfg.get_value("look", "lite", lite)
		# phones start on Light, but can opt into Ultra (shadows, glow, anti-aliasing; the
		# mobile/web renderers skip its SSAO/SSIL). It costs frame rate, so it's never the default.
		ultra = cfg.get_value("look", "ultra", false) and not lite
		difficulty = cfg.get_value("look", "difficulty", difficulty)
		surprise = cfg.get_value("look", "surprise", surprise)
		for k in SET_DEFAULTS:
			S[k] = cfg.get_value("settings", k, S[k])
		if typeof(S.look_buttons) == TYPE_BOOL:
			S.look_buttons = "behind" if S.look_buttons else "off"
	for a in _args():
		match a:
			"--ps1": style = "ps1"
			"--cel": style = "cel"
			"--pastel": style = "pastel"
			"--retro": style = "retro"
			"--lite":
				lite = true
				ultra = false
			"--full":
				lite = false
				ultra = false
			"--ultra":
				lite = false
				ultra = true

func _save_and_reload(key: String, value) -> void:
	_save_settings({key: value})
	self[key] = value  # keep the live value in step, or the next settings save writes the old one back
	get_tree().paused = false
	get_tree().reload_current_scene()

func _toggle_style() -> void:
	_save_and_reload("style", {"cel": "ps1", "ps1": "pastel", "pastel": "retro", "retro": "cel"}.get(style, "cel"))

# Light -> Full -> Ultra -> Light
func _toggle_detail() -> void:
	if lite:
		lite = false
		ultra = false
	elif not ultra:
		ultra = true
	else:
		lite = true
		ultra = false
	_save_and_reload("lite", lite)

# ---------------------------------------------------------------- render target
func _build_viewport() -> void:
	var layer := CanvasLayer.new()
	layer.layer = -1
	add_child(layer)
	layer.process_mode = Node.PROCESS_MODE_PAUSABLE
	svc = SubViewportContainer.new()
	svc.set_anchors_preset(Control.PRESET_FULL_RECT)
	svc.stretch = true
	svc.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST if style in ["ps1", "retro"] else CanvasItem.TEXTURE_FILTER_LINEAR
	svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ps := Shader.new()
	ps.code = {"cel": CEL_POST_SHADER, "ps1": PSX_POST_SHADER, "pastel": PASTEL_POST_SHADER, "retro": RETRO_POST_SHADER}[style]
	post_mat = ShaderMaterial.new()
	post_mat.shader = ps
	svc.material = post_mat
	layer.add_child(svc)
	var svp := SubViewport.new()
	svp.own_world_3d = true
	svp.msaa_3d = Viewport.MSAA_DISABLED
	var pixel_style := style in ["ps1", "retro"]
	if ultra:
		# pastel gets soft shadow edges; cel and the pixel styles get crisp, hard-edged ones
		RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_HIGH if style == "pastel" else RenderingServer.SHADOW_QUALITY_HARD)
	if not pixel_style and ultra:
		svp.msaa_3d = Viewport.MSAA_4X
		svp.use_debanding = true
	elif not pixel_style and not lite:
		svp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	svp.handle_input_locally = false
	svc.add_child(svp)
	world = Node3D.new()
	svp.add_child(world)
	get_viewport().size_changed.connect(_on_resize)
	_on_resize()

func _on_resize() -> void:
	var vs := get_viewport().get_visible_rect().size
	# cel wants full resolution for crisp ink (~640 rows in Light detail); ps1 renders at ~360 rows
	# (Ultra keeps the style's resolution: the pixel styles stay chunky)
	var rows := 360.0 if style == "ps1" else (360.0 if style == "retro" else (640.0 if lite else 100000.0))
	var shrink := maxi(1, int(round(vs.y / rows)))
	svc.stretch_shrink = shrink
	post_mat.set_shader_parameter("res", vs / shrink)
	_screen_changed(vs)

# ---------------------------------------------------------------- textures / materials / meshes
# tiny 32x32 greyscale textures, multiplied by a tint in the shader
func _tex(kind: String) -> ImageTexture:
	if texs.has(kind):
		return texs[kind]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(kind)
	var img := Image.create(32, 32, false, Image.FORMAT_RGB8)
	for y in 32:
		for x in 32:
			var n := rng.randf()
			var v := 0.8 + 0.2 * n
			match kind:
				"planks":
					v = 0.8 + 0.12 * n + 0.06 * sin(x * 0.9 + y * 0.3)
					if y % 8 == 0:
						v = 0.5
					elif (x + (y / 8) * 11) % 16 == 0:
						v = 0.6
				"bark":
					v = 0.72 + 0.14 * n + (0.14 if (x + y / 6) % 5 < 2 else 0.0)
				"needles":
					v = 0.62 + 0.38 * n * n
				"strata":
					v = 0.74 + 0.1 * n + 0.16 * sin(y * 0.8 + sin(x * 0.35) * 1.6)
				"dirt":
					v = 0.68 + 0.3 * n
					if rng.randf() < 0.05:
						v = 0.5
				"asphalt":
					v = 0.82 + 0.18 * n
				"skin":
					v = 0.94 + 0.06 * n
				"water":
					v = 0.55 + 0.22 * sin(x * 0.55 + sin(y * 0.4) * 2.2) + 0.22 * sin(y * 0.5 + sin(x * 0.33) * 2.0) + 0.06 * n
				"windows":
					v = 0.9 + 0.06 * n
					if x % 8 >= 2 and x % 8 <= 5 and y % 8 >= 1 and y % 8 <= 5:
						var cell := fmod(sin((x / 8) * 12.9898 + (y / 8) * 78.233) * 43758.5453, 1.0)
						v = 1.0 if cell > 0.72 else 0.3
				"metal":
					v = 0.9 + 0.1 * n
					if y % 16 == 0:
						v = 0.55
			v = clamp(v, 0.0, 1.0)
			img.set_pixel(x, y, Color(v, v, v))
	var t := ImageTexture.create_from_image(img)
	texs[kind] = t
	return t

func _mat(c: Color, kind: String = "noise", scale: float = 0.5, emit: float = 0.0) -> ShaderMaterial:
	var key := "%s|%s|%s|%s" % [c.to_html(), kind, scale, emit]
	if mats.has(key):
		return mats[key]
	if toon_shader == null:
		toon_shader = Shader.new()
		toon_shader.code = {"cel": TOON_SHADER % TOON_COMMON, "ps1": PSX_SHADER % PSX_VERTEX, "pastel": TOON_SHADER % SOFT_COMMON, "retro": RETRO_SHADER % RETRO_COMMON}[style]
	var m := ShaderMaterial.new()
	m.shader = toon_shader
	m.set_shader_parameter("tex", _tex(kind))
	m.set_shader_parameter("tint", c)
	m.set_shader_parameter("tex_scale", scale)
	# Ultra: glowing things (lava, lights, fire) burn a bit brighter so the glow picks them up
	m.set_shader_parameter("emit", emit * 1.6 if ultra else emit)
	if style == "pastel":
		m.set_shader_parameter("tex_amt", 0.07)
	if style == "retro" and level != "sky":
		m.set_shader_parameter("dim_amt", 0.22)
		m.set_shader_parameter("dim_range", 140.0)
	if style == "retro" and level == "sky":
		m.set_shader_parameter("dim_amt", 0.12)
		m.set_shader_parameter("dim_range", 900.0)
	mats[key] = m
	return m

# molten rock: the base colour also glows, and every lava material pulses together
var lava_mats: Array = []
func _lava_mat(c: Color, glow: float) -> ShaderMaterial:
	var key := "lava|%s|%s" % [c.to_html(), glow]
	if mats.has(key):
		return mats[key]
	var m: ShaderMaterial = _mat(c, "noise", 0.8, glow).duplicate()
	m.set_meta("glow", glow)
	mats[key] = m
	lava_mats.append(m)
	return m

# glowing, and not swallowed by the fog (the asteroid, seen through the ash)
func _nofog(c: Color) -> StandardMaterial3D:
	var m := _unshaded(c)
	m.disable_fog = true
	return m

func _unshaded(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m

func _mi(mesh: Mesh, pos: Vector3, m: Material, parent: Node = null, ink: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.position = pos
	if parent == null:
		parent = world
	parent.add_child(mi)
	if ink and style == "cel":
		var o := MeshInstance3D.new()
		o.mesh = _ink_mesh(mesh)
		o.material_override = _ink()
		o.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.add_child(o)
	return mi

func _ink() -> ShaderMaterial:
	if ink_mat == null:
		var sh := Shader.new()
		sh.code = INK_SHADER
		ink_mat = ShaderMaterial.new()
		ink_mat.shader = sh
		ink_mat.set_shader_parameter("width", max(1.5, 4.0 * get_viewport().get_visible_rect().size.y / float(svc.stretch_shrink) / 960.0))
	return ink_mat

# copy of the mesh whose normals are averaged across every vertex sharing a position
func _ink_mesh(mesh: Mesh) -> ArrayMesh:
	var key := mesh.get_instance_id()
	if ink_cache.has(key):
		return ink_cache[key]
	var arrays := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var acc := {}
	for i in verts.size():
		var k := verts[i].snapped(Vector3.ONE * 0.001)
		acc[k] = acc.get(k, Vector3.ZERO) + norms[i]
	var nn := PackedVector3Array()
	nn.resize(verts.size())
	for i in verts.size():
		var v: Vector3 = acc[verts[i].snapped(Vector3.ONE * 0.001)]
		nn[i] = v.normalized() if v.length() > 1e-5 else norms[i]
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = verts
	out[Mesh.ARRAY_NORMAL] = nn
	out[Mesh.ARRAY_INDEX] = arrays[Mesh.ARRAY_INDEX]
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
	ink_cache[key] = am
	return am

func _box(size: Vector3, pos: Vector3, m: Material, parent: Node = null) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = size
	return _mi(bm, pos, m, parent)

func _node(pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	world.add_child(n)
	return n

func _rock_mesh(r: float) -> SphereMesh:
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 1.5
	sm.radial_segments = 6
	sm.rings = 3
	return sm

func _cone(r: float, h: float, segs: int = 6) -> CylinderMesh:
	var cm := CylinderMesh.new()
	cm.top_radius = 0.0
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = segs
	cm.rings = 1
	return cm

func _cyl(r: float, h: float, segs: int = 6) -> CylinderMesh:
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = segs
	cm.rings = 1
	return cm

# ---------------------------------------------------------------- world
func _build_world() -> void:
	sky_mat = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = SKY_TOP[0]
	sky_mat.sky_horizon_color = FOG[0]
	sky_mat.ground_horizon_color = FOG[0]
	sky_mat.ground_bottom_color = Color8(124, 100, 72)
	sky_mat.sun_angle_max = 40.0
	var sky := Sky.new()
	sky.sky_material = sky_mat

	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = amb_base()
	env.fog_enabled = true
	env.fog_light_color = FOG[0]
	env.fog_density = fog_base()
	env.fog_sky_affect = 0.35
	if ultra:
		# no filmic tonemap or saturation change: the style's own colours and post filter stay in charge
		env.glow_enabled = true
		env.glow_intensity = 0.5
		env.glow_bloom = 0.03
		env.glow_hdr_threshold = 1.0
		env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
		# ambient occlusion and bounced light: desktop renderer only (phones/web don't support them)
		env.ssao_enabled = not phone
		env.ssao_radius = 1.2
		env.ssao_intensity = 1.2 if style == "pastel" else 1.6
		if style in ["cel", "pastel"] and not phone:
			env.ssil_enabled = true
			env.ssil_intensity = 0.6
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)

	# sun high behind the runner's right shoulder, so faces toward the camera are lit
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = SUNRISE
	sun.light_color = Color(1.0, 0.84, 0.62)
	sun.light_energy = sun_base()
	sun.shadow_enabled = ultra
	if ultra:
		sun.directional_shadow_max_distance = 140.0
		sun.shadow_blur = 1.2 if style == "pastel" else 0.0
		sun.shadow_bias = 0.05
	world.add_child(sun)

	cam = Camera3D.new()
	cam.fov = 80
	cam.near = 0.05
	cam.far = 140 if lite else 220
	world.add_child(cam)
	_build_hands()
	_build_dust()
	_build_clouds()

	# big flat surfaces are subdivided so affine texture warping stays PS1-subtle, not broken
	# dirt either side of the road only: overlapping flat planes z-fight once vertices snap
	var pm := PlaneMesh.new()
	pm.size = Vector2(28, 260)
	pm.subdivide_width = 5
	pm.subdivide_depth = 90
	ground = _node(Vector3.ZERO)
	for s in [-1, 1]:
		if ground_mat == null:
			ground_mat = _mat(DIRT, "dirt", 0.3).duplicate()
		_mi(pm, Vector3(s * (2.2 + 14.0), 0, 0), ground_mat, ground, false)

	var rm := PlaneMesh.new()
	rm.size = Vector2(4.4, 260)
	rm.subdivide_width = 2
	rm.subdivide_depth = 130
	var rs := Shader.new()
	rs.code = {"cel": CEL_ROAD_SHADER % TOON_COMMON, "ps1": PSX_ROAD_SHADER % PSX_VERTEX, "pastel": CEL_ROAD_SHADER % SOFT_COMMON, "retro": CEL_ROAD_SHADER.replace("filter_linear_mipmap", "filter_nearest").replace("* 1.15, 0.2)", "* 1.25, 0.48)") % RETRO_COMMON}[style]
	var road_m := ShaderMaterial.new()
	road_m.shader = rs
	road_m.set_shader_parameter("tex", _tex("asphalt"))
	var rc: Array = PAL[style].ROAD
	road_m.set_shader_parameter("asphalt", rc[0])
	road_m.set_shader_parameter("track", rc[1])
	road_m.set_shader_parameter("mud", rc[2])
	road_m.set_shader_parameter("line", rc[3])
	road_m.set_shader_parameter("dash", rc[4])
	road_m.set_shader_parameter("end1", LEVEL_LEN * 0.3)
	road_m.set_shader_parameter("end2", LEVEL_LEN * 0.7)
	road_mat = road_m
	road = _mi(rm, Vector3(0, 0.01, 0), road_m, null, false)

	# mountainsides rising from the valley floor
	for s in [-1.0, 1.0]:
		side_walls.append(_mountainside(s))

	_build_chase()
	_build_water()
	_build_kayak()
	_build_plane()
	_build_sky()
	shadow_mat = _unshaded(Color(0, 0, 0, 0.45))

# how far out the mountainside is at height h: steep at the foot, easing off higher up
func _wall_x(h: float) -> float:
	return WALL_X + 0.5 * h + 0.003 * h * h

const WALL_P := 40.0    # the mountainside repeats every 40 m, so it can hop along with you unseen
func _wall_bump(z: float, h: float) -> float:
	var w := TAU / WALL_P
	return 2.2 * sin(z * w * 2.0 + h * 0.13) + 1.3 * sin(z * w * 3.0 - h * 0.27 + 1.7) + 0.7 * sin(z * w * 5.0 + h * 0.6)

# one side of the valley: a rugged slope of rock at the foot, grass and dark pine patches,
# bare rock higher up and snow on the tops; one mesh per colour so the look's shading applies
func _mountainside(s: float) -> Node3D:
	var root := _node(Vector3.ZERO)
	var pal: Dictionary = PAL[style]
	var kinds := {"rock": [pal.WALL, "strata", 0.12], "grass": [(pal.FOLIAGE[0] as Color).lightened(0.12), "needles", 0.4],
		"pine": [pal.FOLIAGE[1], "needles", 0.6], "high": [(pal.ROCK as Color).lerp(pal.WALL, 0.5), "strata", 0.1],
		"snow": [Color8(240, 242, 246), "skin", 0.3]}
	var sts := {}
	for k in kinds:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		sts[k] = st
	var nz := 65 if lite else 130
	var hs := [0.0, 2.0, 5.0, 9.0, 14.0, 20.0, 27.0, 35.0, 44.0, 54.0, 65.0, 78.0, 92.0]
	var pt := func(z: float, k: int) -> Vector3:
		var h: float = hs[k]
		var top: float = 6.0 * sin(z * TAU / WALL_P + 0.8) + 4.0 * sin(z * TAU / WALL_P * 3.0)
		if k == hs.size() - 1:
			h += top
		var b: float = _wall_bump(z, h) * clampf(h / 6.0, 0.0, 1.0) * (0.5 + h / 60.0)
		return Vector3(s * (_wall_x(h) + b), h, z)
	for j in nz:
		var z0: float = -130.0 + 260.0 * float(j) / nz
		var z1: float = -130.0 + 260.0 * float(j + 1) / nz
		for k in hs.size() - 1:
			var a: Vector3 = pt.call(z0, k)
			var b: Vector3 = pt.call(z1, k)
			var c: Vector3 = pt.call(z0, k + 1)
			var e: Vector3 = pt.call(z1, k + 1)
			var hm: float = (a.y + e.y) * 0.5
			var zm: float = (z0 + z1) * 0.5
			var n: float = sin(zm * TAU / WALL_P * 2.0 + hm * 0.21) + 0.6 * sin(zm * TAU / WALL_P * 7.0 - hm * 0.5)
			var kind := "grass"
			if hm < 3.0 + n:
				kind = "rock"
			elif hm > 66.0 + 6.0 * n:
				kind = "snow"
			elif hm > 46.0 + 7.0 * n:
				kind = "high"
			elif n > 0.55:
				kind = "pine"
			var st: SurfaceTool = sts[kind]
			# face the valley whichever side we're on
			if s > 0.0:
				for v in [a, c, b, b, c, e]:
					st.add_vertex(v)
			else:
				for v in [a, b, c, b, e, c]:
					st.add_vertex(v)
	for k in kinds:
		var st: SurfaceTool = sts[k]
		st.generate_normals()
		var kd: Array = kinds[k]
		_mi(st.commit(), Vector3.ZERO, _mat(kd[0], kd[1], kd[2]), root, false)
	return root

# the collapse chasing you in the quake: a rolling bank of dust and rubble;
# the tsunami chasing you in the kayak: a leaning wall of water with a foaming crest
func _build_chase() -> void:
	wall = _node(Vector3.ZERO)
	_box(Vector3(2 * WALL_X, 16, 4), Vector3(0, 8, 0), _mat(Color8(118, 94, 72), "dirt", 0.3), wall)
	var billow := SphereMesh.new()
	billow.radius = 4.0
	billow.height = 6.2
	billow.radial_segments = 7
	billow.rings = 4
	for i in 7:
		var b := _mi(billow, Vector3(-WALL_X + 1.5 + i * 2.9, 16 + randf_range(-0.5, 1.5), randf_range(-1, 1)), _mat(Color8(140, 118, 92), "dirt", 0.3), wall)
		b.scale = Vector3.ONE * randf_range(0.8, 1.2)
	var tp: Dictionary = TPAL[style]
	wave = _node(Vector3.ZERO)
	var sea_m := _mat(tp.SEA2, "water", 0.08, 0.25)
	var deep_m := _mat(tp.SEA, "water", 0.08, 0.2)
	var foam_m := _mat(tp.FOAM, "noise", 0.3, 0.3)
	var W := 2 * WALL_X + 20
	# the surge in front: a leaning face with foam, thrown up by what is falling behind it
	var face := _box(Vector3(W, 8, 6), Vector3(0, 4.0, 2), sea_m, wave)
	face.rotation.x = -0.3
	_box(Vector3(W, 2, 0.3), Vector3(0, -2.8, -3.1), deep_m, face)
	for i in 3:
		_box(Vector3(randf_range(6.0, 16.0), 0.5, 0.3), Vector3(randf_range(-W * 0.45, W * 0.45), -2.6 + i * 2.4 + randf_range(-0.5, 0.5), -3.15), foam_m, face)
	_box(Vector3(W, 2.5, 7), Vector3(0, 1.2, -1.5), foam_m, wave)
	var crest := SphereMesh.new()
	crest.radius = 2.6
	crest.height = 4.2
	crest.radial_segments = 7
	crest.rings = 4
	for i in 12:
		var c := _mi(crest, Vector3(-W * 0.5 + 2.0 + i * (W - 4.0) / 11.0, 8.3 + randf_range(-0.6, 1.0), -2.0 + randf_range(-1.0, 0.8)), foam_m, wave)
		c.scale = Vector3(randf_range(0.9, 1.3), randf_range(0.7, 1.0), randf_range(0.9, 1.3))
	wave.visible = false

func _water_mat() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = WATER_SHADER % {"cel": TOON_COMMON, "ps1": PSX_VERTEX, "pastel": SOFT_COMMON, "retro": RETRO_COMMON}[style]
	if style == "retro":
		sh.code = sh.code.replace("filter_linear_mipmap", "filter_nearest")
	var m := ShaderMaterial.new()
	m.shader = sh
	var tp: Dictionary = TPAL[style]
	m.set_shader_parameter("tex", _tex("water"))
	m.set_shader_parameter("deep", tp.SEA)
	m.set_shader_parameter("shallow", tp.SEA2)
	m.set_shader_parameter("foam", tp.FOAM)
	return m

# the sea: a scrolling plane for the kayak level, and a static one far below the cliff
# at the end of the quake level, with the kayak waiting on it
func _build_water() -> void:
	var pm := PlaneMesh.new()
	pm.size = Vector2(60, 260)
	pm.subdivide_width = 12
	pm.subdivide_depth = 90
	water = _mi(pm, Vector3.ZERO, _water_mat(), null, false)
	water.visible = false
	sea = _node(Vector3(0, -11.0, -LEVEL_LEN - 130.0))
	var big := PlaneMesh.new()
	big.size = Vector2(400, 300)
	big.subdivide_width = 16
	big.subdivide_depth = 24
	_mi(big, Vector3(0, 0, -20), _water_mat(), sea, false)
	_kayak_model(sea, Vector3(0, 0.12, 114.0))

func _kayak_model(parent: Node3D, pos: Vector3) -> Node3D:
	var tp: Dictionary = TPAL[style]
	var k := Node3D.new()
	k.position = pos
	parent.add_child(k)
	var hull := _mat(tp.KAYAK, "metal", 1.0)
	_box(Vector3(0.78, 0.3, 2.4), Vector3(0, 0.1, 0), hull, k)
	var nose := _mi(_cone(0.39, 1.5, 5), Vector3(0, 0.1, -1.95), hull, k)
	nose.rotation.x = -PI * 0.5
	var tail := _mi(_cone(0.39, 1.3, 5), Vector3(0, 0.1, 1.85), hull, k)
	tail.rotation.x = PI * 0.5
	_box(Vector3(0.6, 0.1, 1.0), Vector3(0, 0.3, 0.1), _mat(Color8(40, 36, 40)), k)
	return k

# a cargo floatplane with a hollow hold: floor, walls, roof and a rear gate that hinges down
# into the water as a loading ramp. Nose toward -z; the hold runs z -3.5..3.5, floor at y 0.9.
const RAMP_OPEN := 0.4
func _build_plane() -> void:
	plane = _node(Vector3.ZERO)
	var white := _mat(Color8(242, 238, 228), "metal", 1.0)
	var red := _mat(Color8(228, 62, 52), "metal", 1.0)
	var grey := _mat(Color8(120, 124, 132), "metal", 1.0)
	var dark := _mat(Color8(44, 52, 66), "metal", 1.0)
	var inner := _mat(Color8(150, 154, 160), "metal", 1.0)
	var floor_m := _mat(Color8(78, 80, 86), "planks", 1.0)
	# the hold
	_box(Vector3(2.8, 0.14, 7.0), Vector3(0, 0.83, 0), floor_m, plane)
	_box(Vector3(2.8, 0.14, 7.0), Vector3(0, 3.17, 0), white, plane)
	for sgn in [-1.0, 1.0]:
		_box(Vector3(0.14, 2.2, 7.0), Vector3(sgn * 1.33, 2.0, 0), inner, plane)
		_box(Vector3(0.06, 0.3, 7.0), Vector3(sgn * 1.42, 1.6, 0), red, plane)
		for zz in [-2.4, -0.8, 0.8, 2.4]:
			_box(Vector3(0.12, 2.1, 0.12), Vector3(sgn * 1.22, 2.0, zz), dark, plane)
		for zz in [-2.0, 0.5]:
			_box(Vector3(0.5, 0.5, 0.06), Vector3(sgn * 1.26, 2.1, zz), dark, plane)
	_box(Vector3(2.8, 2.2, 0.14), Vector3(0, 2.0, -3.5), inner, plane)
	_box(Vector3(1.8, 0.6, 0.06), Vector3(0, 2.4, -3.42), dark, plane)
	_box(Vector3(1.0, 0.1, 0.1), Vector3(0, 3.08, -2.0), _mat(Color8(255, 240, 200), "skin", 1.0, 2.0), plane)
	for i in 3:
		var crate := _box(Vector3(0.7, 0.6, 0.7), Vector3(-0.85 + i * 0.85, 1.2, -2.8), _mat(WOOD, "planks", 1.0), plane)
		crate.rotation.y = randf_range(-0.1, 0.1)
	# nose, wing, tail, floats, prop
	_along(_taper(1.1, 0.25, 2.0, 7), Vector3(0, 2.0, -3.5), Vector3(0, 2.0, -5.5), white, plane)
	_box(Vector3(13.0, 0.2, 2.2), Vector3(0, 3.35, -0.8), white, plane)
	_box(Vector3(13.0, 0.22, 0.3), Vector3(0, 3.36, -1.8), red, plane)
	_box(Vector3(0.16, 2.0, 1.4), Vector3(0, 4.2, 2.9), white, plane)
	_box(Vector3(0.18, 0.7, 0.6), Vector3(0, 4.8, 3.2), red, plane)
	_box(Vector3(4.0, 0.14, 1.2), Vector3(0, 4.4, 3.0), white, plane)
	for sgn in [-1.0, 1.0]:
		_box(Vector3(0.8, 0.6, 7.6), Vector3(sgn * 1.9, 0.3, 0.0), grey, plane)
		_along(_taper(0.4, 0.1, 1.3, 5), Vector3(sgn * 1.9, 0.3, -3.8), Vector3(sgn * 1.9, 0.5, -5.1), grey, plane)
		for zz in [-2.2, 2.2]:
			_box(Vector3(0.14, 0.7, 0.14), Vector3(sgn * 1.7, 0.6, zz), dark, plane)
		var strut := _box(Vector3(0.1, 0.1, 2.6), Vector3(sgn * 3.6, 2.6, -0.8), dark, plane)
		strut.rotation.z = -sgn * 0.5
	prop = Node3D.new()
	prop.position = Vector3(0, 2.0, -5.6)
	plane.add_child(prop)
	_box(Vector3(0.16, 2.6, 0.07), Vector3.ZERO, dark, prop)
	_box(Vector3(2.6, 0.16, 0.07), Vector3.ZERO, dark, prop)
	_mi(_rock_mesh(0.26), Vector3.ZERO, grey, prop)
	# the rear gate: hinged at the floor's back edge, swings down to become the ramp
	ramp = Node3D.new()
	ramp.position = Vector3(0, 0.9, 3.5)
	ramp.rotation.x = -PI * 0.5
	plane.add_child(ramp)
	_box(Vector3(2.7, 0.12, 2.3), Vector3(0, 0, 1.15), white, ramp)
	_box(Vector3(2.5, 0.04, 2.1), Vector3(0, 0.08, 1.15), floor_m, ramp)
	for i in 5:
		_box(Vector3(2.4, 0.04, 0.08), Vector3(0, 0.11, 0.3 + i * 0.42), dark, ramp)
	plane.visible = false

# a wingsuit flyer lying flat, head toward -z: suit, wing fabric, container, legs, helmet.
# The pose is applied to the child node "pose".
func _build_flyer(root: Node3D, suit_c: Color, trim_c: Color, helmet_c: Color, cam_mount: bool) -> void:
	var bb := Node3D.new()
	bb.name = "pose"
	root.add_child(bb)
	var suit := _mat(suit_c, "noise", 3.0)
	var trim := _mat(trim_c, "metal", 3.0)
	var dark := _mat(Color8(26, 26, 30), "metal", 3.0)
	var helmet := _mat(helmet_c, "metal", 3.0)
	_box(Vector3(0.44, 0.24, 0.72), Vector3.ZERO, suit, bb)
	_box(Vector3(0.34, 0.13, 0.5), Vector3(0, 0.16, 0.04), dark, bb)
	_box(Vector3(0.36, 0.035, 0.08), Vector3(0, 0.235, -0.1), trim, bb)
	var hd := _mi(_rock_mesh(0.15), Vector3(0, 0.08, -0.5), helmet, bb)
	hd.scale = Vector3(1.0, 1.25, 1.15)
	_box(Vector3(0.06, 0.06, 0.34), Vector3(0, 0.27, -0.5), _mat(Color8(214, 52, 40), "metal", 3.0), bb)
	if cam_mount:
		_box(Vector3(0.07, 0.06, 0.08), Vector3(0.06, 0.26, -0.56), dark, bb)
	for sx in [-0.12, 0.12]:
		_box(Vector3(0.15, 0.15, 0.82), Vector3(sx, -0.01, 0.76), suit, bb)
		_box(Vector3(0.14, 0.2, 0.16), Vector3(sx, -0.06, 1.2), dark, bb)
	var fan := func(pts: Array, m: Material) -> void:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_normal(Vector3.UP)
		for i in range(1, pts.size() - 1):
			for tri in [[pts[0], pts[i], pts[i + 1]], [pts[0], pts[i + 1], pts[i]]]:
				for v in tri:
					st.add_vertex(v)
		_mi(st.commit(), Vector3.ZERO, m, bb, false)
	for sgn in [-1.0, 1.0]:
		var sh := Vector3(sgn * 0.22, 0.02, -0.22)
		var hand := Vector3(sgn * 1.02, 0.1, -0.12)
		fan.call([sh, hand, Vector3(sgn * 0.85, 0.06, 0.16), Vector3(sgn * 0.5, 0.02, 0.32), Vector3(sgn * 0.2, 0.0, 0.36)], suit)
		fan.call([hand, Vector3(sgn * 1.0, 0.09, -0.02), Vector3(sgn * 0.84, 0.07, 0.22), Vector3(sgn * 0.85, 0.06, 0.16)], trim)
		_along(_cyl(0.05, 1.0, 6), sh, hand, suit, bb)
		_along(_cyl(0.022, 1.0, 4), Vector3(sgn * 0.6, 0.065, -0.15), Vector3(sgn * 0.45, 0.035, 0.3), trim, bb)
		_mi(_rock_mesh(0.06), hand + Vector3(sgn * 0.04, 0, -0.02), dark, bb)
	fan.call([Vector3(0, 0, 0.36), Vector3(-0.22, -0.01, 1.12), Vector3(0, -0.01, 1.2), Vector3(0.22, -0.01, 1.12)], suit)

# a winding mountain valley you fly down: grassy slopes, rock where it's steep, pine forest,
# a river on the valley floor; the floor stays ~260 m below the glide path until the landing
var vnoise: FastNoiseLite
const LAND_Z := -(SKY_ALT0 - SKY_CHUTE) / SKY_SLOPE - 90.0
func _valley_cx(z: float) -> float:
	var settle: float = clamp((z - LAND_Z) / 700.0, 0.0, 1.0)
	return (110.0 * sin(z * 0.0016) + 45.0 * sin(z * 0.0043 + 1.3)) * settle

func _valley_h(x: float, z: float) -> float:
	var floor_y: float = max(0.0, sky_path(-z) - 260.0)
	var d: float = absf(x - _valley_cx(z))
	var ridge: float = 820.0 + 420.0 * vnoise.get_noise_2d(z * 0.6, 50.0)
	var rise: float = ridge * pow(clamp((d - 70.0) / 640.0, 0.0, 1.0), 1.4)
	var detail: float = 140.0 * vnoise.get_noise_2d(x * 1.4, z * 1.4) * clamp((d - 60.0) / 200.0, 0.0, 1.0)
	var h := floor_y + rise + detail + 4.0 * vnoise.get_noise_2d(x * 6.0, z * 6.0)
	# a flat clearing of lava rock at the landing site
	var flat: float = clamp(1.0 - Vector2(x, z - LAND_Z).length() / 260.0, 0.0, 1.0)
	return lerp(h, 0.0, clamp(flat * 2.0, 0.0, 1.0))

func _build_valley() -> void:
	vnoise = FastNoiseLite.new()
	vnoise.seed = 1234
	vnoise.frequency = 0.004
	vnoise.fractal_octaves = 4
	var nx := 60 if lite else 96
	var nz := 120 if lite else 190
	var x0 := -1600.0
	var x1 := 1600.0
	var z0 := 300.0
	var z1 := -4400.0
	var hs: Array = []
	for j in nz + 1:
		var row := PackedFloat32Array()
		row.resize(nx + 1)
		var z: float = lerp(z0, z1, float(j) / nz)
		for i in nx + 1:
			var x: float = lerp(x0, x1, float(i) / nx)
			row[i] = _valley_h(x, z)
		hs.append(row)
	var grass := [Color8(104, 146, 70), Color8(88, 134, 62), Color8(122, 152, 80)]
	var forest := Color8(52, 98, 50)
	var rock := Color8(118, 104, 96)
	var rock2 := Color8(88, 80, 78)
	var snow := Color8(244, 246, 252)
	var snow2 := Color8(214, 224, 240)
	var river := Color8(178, 196, 204)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var vert := func(i: int, j: int) -> void:
		var x: float = lerp(x0, x1, float(i) / nx)
		var z: float = lerp(z0, z1, float(j) / nz)
		var h: float = hs[j][i]
		# slope from neighbours
		var hx: float = hs[j][min(i + 1, nx)] - hs[j][max(i - 1, 0)]
		var hz: float = hs[min(j + 1, nz)][i] - hs[max(j - 1, 0)][i]
		var dx: float = (x1 - x0) / nx * 2.0
		var dz: float = absf(z1 - z0) / nz * 2.0
		var slope: float = Vector2(hx / dx, hz / dz).length()
		var n: float = vnoise.get_noise_2d(x * 3.0, z * 3.0)
		var c: Color = grass[int(absf(n) * 7.0) % 3]
		if n > 0.25:
			c = forest
		if slope > 1.15:
			c = rock.lerp(rock2, clamp(n + 0.5, 0.0, 1.0))
		elif slope > 0.9:
			c = c.lerp(rock, 0.5)
		# snow above the snowline (lower further from the valley), drifting onto rock
		var above: float = h - max(0.0, sky_path(-z) - 260.0)
		var snowline: float = 300.0 + 90.0 * n
		if above > snowline:
			c = snow if slope < 1.6 else snow2
		elif above > snowline - 60.0:
			c = c.lerp(snow, clamp((above - snowline + 60.0) / 60.0, 0.0, 1.0) * (0.5 if slope > 1.15 else 0.9))
		if absf(x - _valley_cx(z)) < 22.0 and h < max(0.0, sky_path(-z) - 260.0) + 6.0:
			c = river
		st.set_color(_pastelize(c))
		st.add_vertex(Vector3(x, h, z))
	for j in nz:
		for i in nx:
			vert.call(i, j)
			vert.call(i + 1, j + 1)
			vert.call(i + 1, j)
			vert.call(i, j)
			vert.call(i, j + 1)
			vert.call(i + 1, j + 1)
	st.generate_normals()
	var tm := StandardMaterial3D.new()
	tm.vertex_color_use_as_albedo = true
	tm.vertex_color_is_srgb = true
	tm.roughness = 1.0
	if style == "ps1":
		tm.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	var terrain := MeshInstance3D.new()
	terrain.mesh = st.commit()
	terrain.material_override = tm
	sky_root.add_child(terrain)
	# pine forest scattered on the gentler slopes, as one multimesh
	var pine := CylinderMesh.new()
	pine.top_radius = 0.0
	pine.bottom_radius = 3.2
	pine.height = 14.0
	pine.radial_segments = 6
	pine.rings = 1
	var pm := StandardMaterial3D.new()
	pm.albedo_color = Color8(38, 66, 38)
	pm.roughness = 1.0
	pine.material = pm
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = pine
	var want := 700 if lite else 1600
	var xf: Array = []
	var tries := 0
	while xf.size() < want and tries < want * 6:
		tries += 1
		var x: float = randf_range(x0 * 0.6, x1 * 0.6)
		var z: float = randf_range(z1, z0)
		var d: float = absf(x - _valley_cx(z))
		if d < 40.0:
			continue
		var h: float = _valley_h(x, z)
		var hx: float = _valley_h(x + 6.0, z) - _valley_h(x - 6.0, z)
		var hz: float = _valley_h(x, z + 6.0) - _valley_h(x, z - 6.0)
		if Vector2(hx, hz).length() / 12.0 > 0.6 or h - max(0.0, sky_path(-z) - 260.0) > 160.0:
			continue
		if vnoise.get_noise_2d(x * 3.0, z * 3.0) < -0.05 and randf() < 0.7:
			continue
		var sc: float = randf_range(0.7, 1.5)
		xf.append(Transform3D(Basis().scaled(Vector3(sc, sc * randf_range(0.9, 1.3), sc)), Vector3(x, h + 6.0 * sc, z)))
	mm.instance_count = xf.size()
	for k in xf.size():
		mm.set_instance_transform(k, xf[k])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	sky_root.add_child(mmi)

const PEAK_CUT := 140.0
const PEAK_RIM := 300.0

# height of the volcano-in-disguise at radius r, angle a (local to volc_root)
func _peak_h(r: float, a: float) -> float:
	var n: float = vnoise.get_noise_2d(cos(a) * r * 1.6 + 9000.0, sin(a) * r * 1.6 - 4000.0)
	var gully: float = pow(absf(sin(a * 4.5 + 2.0 * n)), 4.0)
	if r <= PEAK_CUT:
		var u: float = r / PEAK_CUT
		return PEAK_RIM + 150.0 * pow(1.0 - u, 1.1) + (30.0 * n - 22.0 * gully) * u * (1.0 - u) * 4.0
	# spurs: the foot reaches further out along a few ridgelines
	var spur: float = 0.5 + 0.5 * sin(a * 3.0 + 0.7) * cos(a * 2.0 - 0.3)
	var rb: float = 560.0 + 230.0 * spur + 60.0 * vnoise.get_noise_2d(a * 90.0, 7000.0)
	var t: float = clamp((r - PEAK_CUT) / (rb - PEAK_CUT), 0.0, 1.0)
	var h: float = PEAK_RIM * pow(1.0 - t, 1.9)
	# lopsided shoulders: a high one to the west, a lower one to the east-north
	var sh1: float = exp(-pow(wrapf(a - 2.6, -PI, PI), 2.0) * 3.0)
	var sh2: float = exp(-pow(wrapf(a - 5.6, -PI, PI), 2.0) * 5.0)
	h += (95.0 * sh1 + 55.0 * sh2) * sin(PI * pow(t, 0.7)) * smoothstep(PEAK_CUT, PEAK_CUT + 60.0, r)
	# gullies cut down the flanks, plus rough rock
	var k: float = smoothstep(PEAK_CUT, PEAK_CUT + 60.0, r)
	h -= k * (30.0 * gully * (1.0 - t) - 34.0 * n * (1.0 - t))
	# beyond its foot the skirt keeps sinking, so it never floats over a lower valley floor
	return h - 30.0 * t - maxf(0.0, r - rb) * 1.5

# in the pastel look: snow turns warm cream, everything else drifts toward soft sage.
# in the retro look: snow goes dirty grey and everything else drifts toward rusty brown
func _pastelize(c: Color) -> Color:
	if style == "retro":
		if c.get_luminance() > 0.72:
			return c.lerp(Color8(236, 228, 214), 0.4)
		if c.g > c.r * 1.05:
			return c.lerp(Color8(92, 150, 66), 0.3).lightened(0.04)
		return c.lerp(Color8(160, 150, 130), 0.35).lightened(0.05)
	if style != "pastel":
		return c
	if c.get_luminance() > 0.72:
		return c.lerp(Color8(252, 238, 220), 0.7)
	return c.lerp(Color8(112, 150, 136), 0.4).lightened(0.08)

func _peak_mesh(r0: float, r1: float, yoff: float) -> MeshInstance3D:
	var nr := 10 if lite else 16
	if r0 > 0.0:
		nr = 16 if lite else 26
	var na := 36 if lite else 60
	var snow := Color8(244, 246, 252)
	var snow2 := Color8(208, 220, 238)
	var rock := Color8(112, 102, 98)
	var rock2 := Color8(82, 76, 76)
	var scree := Color8(140, 128, 110)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var vert := func(i: int, j: int) -> void:
		var r: float = r0 + (r1 - r0) * pow(float(i) / nr, 1.25) if r0 > 0.0 else r1 * pow(float(i) / nr, 0.8)
		var a: float = TAU * float(j % na) / na
		var h: float = _peak_h(r, a)
		var slope: float = absf(_peak_h(r + 6.0, a) - _peak_h(maxf(r - 6.0, 0.0), a)) / 12.0
		var n: float = vnoise.get_noise_2d(cos(a) * r * 4.0, sin(a) * r * 4.0)
		var c: Color = rock.lerp(rock2, clamp(n + 0.5, 0.0, 1.0))
		if h < 70.0:
			c = c.lerp(scree, 0.6)
		var line: float = 150.0 + 70.0 * n
		if h > line:
			c = snow if slope < 1.7 else c.lerp(snow2, 0.55)
		elif h > line - 50.0:
			c = c.lerp(snow2, clamp((h - line + 50.0) / 50.0, 0.0, 1.0) * 0.8)
		st.set_color(_pastelize(c))
		st.add_vertex(Vector3(cos(a) * r, h + yoff, sin(a) * r))
	for i in nr:
		for j in na:
			vert.call(i, j)
			vert.call(i + 1, j)
			vert.call(i, j + 1)
			vert.call(i + 1, j)
			vert.call(i + 1, j + 1)
			vert.call(i, j + 1)
	st.generate_normals()
	var tm := StandardMaterial3D.new()
	tm.vertex_color_use_as_albedo = true
	tm.vertex_color_is_srgb = true
	tm.roughness = 1.0
	if style == "ps1":
		tm.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = tm
	return mi

func _build_sky() -> void:
	sky_root = _node(Vector3.ZERO)
	_build_valley()
	valley_parts = sky_root.get_children()
	# the landing site: black lava rock at the foot of an erupting volcano
	var land_z := -(SKY_ALT0 - SKY_CHUTE) / SKY_SLOPE - 90.0
	var basalt := _mat(Color8(84, 76, 74), "strata", 0.02)
	var scorch := _mi(_cyl(1.0, 0.4, 20), Vector3(0, -0.17, land_z), _mat(Color8(132, 124, 108), "dirt", 0.02), sky_root, false)
	# (its top sits just above the ground, so the bike's wheels aren't buried in it)
	scorch.scale = Vector3(320, 1, 320)
	var vz := land_z - 760.0
	volc_z = vz
	# just another small snow-covered peak at the end of the valley: rocky base, snowfields,
	# a pointed summit. It swells as you get closer. Nothing hints at what it is.
	volc_root = Node3D.new()
	volc_root.position = Vector3(0, 0, vz)
	sky_root.add_child(volc_root)
	# one continuous sculpted mountain (ridges, spurs, rocky flanks, snowfields), built as a
	# polar heightfield. The top cone is its own mesh so it can slump away in the eruption.
	volc_root.add_child(_peak_mesh(PEAK_CUT, 900.0, 0.0))
	volc_summit = Node3D.new()
	volc_summit.position = Vector3(0, PEAK_RIM, 0)
	volc_root.add_child(volc_summit)
	volc_summit.add_child(_peak_mesh(0.0, PEAK_CUT, -PEAK_RIM))
	var steam := StandardMaterial3D.new()
	steam.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	steam.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	steam.albedo_color = Color(0.92, 0.94, 0.96, 0.4)
	var puff := SphereMesh.new()
	puff.radial_segments = 10
	puff.rings = 6
	volc_steam = []
	for k in 4:
		var sp := _mi(puff, Vector3(k * 6.0, 400.0 + k * 35.0, 30.0), steam, volc_root, false)
		sp.scale = Vector3.ONE * (20.0 + k * 10.0)
		sp.visible = false
		volc_steam.append(sp)
	# the eruption, hidden until you're on the ground: the north face blows out sideways
	# toward you (like Mount St Helens), a grey-brown blast cloud rolls down the valley, and
	# an ash column climbs out of the open crater
	volc_fire = Node3D.new()
	volc_root.add_child(volc_fire)
	_mi(_cyl(140.0, 4.0, 14), Vector3(0, 300.0, 0), _mat(Color8(255, 110, 30), "noise", 0.05, 2.0), volc_fire, false)
	var ash := StandardMaterial3D.new()
	ash.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ash.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ash.albedo_color = Color(0.24, 0.21, 0.2, 0.97)
	var ash_lit := _unshaded(Color(0.86, 0.38, 0.14, 0.95))
	volc_ash = []
	for k in 12:
		var pb := _mi(puff, Vector3(randf_range(-30, 30), 340.0 + k * 80.0, randf_range(-30, 30)), ash_lit if k < 3 else ash, volc_fire, false)
		pb.scale = Vector3.ONE * (90.0 + k * 35.0)
		volc_ash.append(pb)
	var blast_m := StandardMaterial3D.new()
	blast_m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	blast_m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	blast_m.albedo_color = Color(0.42, 0.37, 0.32, 0.92)
	volc_blast = []
	for k in (16 if lite else 30):
		var bm := _mi(puff, Vector3(0, 380.0, 120.0), blast_m, volc_fire, false)
		var spread := randf_range(-0.7, 0.7)
		volc_blast.append([bm, Vector3(sin(spread), 0.0, cos(spread)), randf_range(0.0, 0.9), randf_range(520.0, 700.0), randf_range(60.0, 130.0)])
	if not lite:
		var glow := OmniLight3D.new()
		glow.light_color = Color(1.0, 0.5, 0.2)
		glow.light_energy = 5.0
		glow.omni_range = 700.0
		glow.position = Vector3(0, 340.0, 0)
		volc_fire.add_child(glow)
	# the mushroom cap that spreads out at the top of the column
	volc_cap = []
	for k in (8 if lite else 14):
		var cp := _mi(puff, Vector3.ZERO, ash, volc_fire, false)
		volc_cap.append([cp, TAU * k / (8 if lite else 14) + randf_range(-0.2, 0.2), randf_range(0.8, 1.2)])
	# the explosion cloud: the summit is blasted to pieces inside a billowing ball of ash
	volc_burst = []
	var burst_lit := _unshaded(Color(0.62, 0.36, 0.22, 0.97))
	for k in (12 if lite else 20):
		var dirb := Vector3(randf_range(-1, 1), randf_range(0.1, 0.9), randf_range(-1, 1)).normalized()
		var bp := _mi(puff, Vector3(0, 400.0, 0), burst_lit if k % 4 == 0 else ash, volc_fire, false)
		volc_burst.append([bp, dirb, randf_range(220.0, 380.0), randf_range(90.0, 170.0)])
	# lava fountains jetting out of the open crater
	var lava := _unshaded(Color(1.0, 0.5, 0.12, 1.0))
	volc_jets = []
	for k in 7:
		var a := TAU * k / 7.0
		var jm := _mi(_taper(26.0 + 8.0 * (k % 3), 4.0, 1.0, 6), Vector3(cos(a) * 55.0, 300.0, sin(a) * 55.0), lava, volc_fire, false)
		volc_jets.append(jm)
	# the shockwave: a ring of dust racing out across the valley floor
	volc_shock = MeshInstance3D.new()
	var ring := TorusMesh.new()
	ring.inner_radius = 0.86
	ring.outer_radius = 1.0
	ring.rings = 32 if lite else 48
	ring.ring_segments = 6
	volc_shock.mesh = ring
	volc_shock_mat = _unshaded(Color(0.93, 0.88, 0.8, 0.8))
	volc_shock.material_override = volc_shock_mat
	volc_root.add_child(volc_shock)
	volc_shock.visible = false
	volc_fire.visible = false
	sky_root.visible = false
	# you, seen over your own shoulder, and your buddy flying ahead; same build, different suits
	sky_wings = _node(Vector3.ZERO)
	_build_flyer(sky_wings, Color8(196, 40, 36), Color8(30, 30, 34), Color8(240, 240, 242), true)
	sky_wings.visible = false
	buddy = _node(Vector3.ZERO)
	_build_flyer(buddy, Color8(46, 98, 214), Color8(250, 214, 50), Color8(232, 232, 236), false)
	buddy.visible = false
	sky_wings.visible = false
	# the canopy, opened at the end
	canopy = Node3D.new()
	world.add_child(canopy)
	var cols := [Color8(214, 58, 48), Color8(248, 246, 240), Color8(46, 98, 196)]
	for i in 7:
		var a := -0.9 + i * 0.3
		var cell := _box(Vector3(0.9, 0.18, 2.2), Vector3(sin(a) * 3.0, cos(a) * 1.2 - 1.2, 0), _mat(cols[i % 3], "metal", 1.0), canopy)
		cell.rotation.z = -a * 0.6
	for sgn in [-1.0, 1.0]:
		_along(_cyl(0.01, 1.0, 3), Vector3(sgn * 2.4, -0.8, 0), Vector3(sgn * 0.3, -3.4, 0.8), _mat(Color8(40, 40, 44)), canopy)
	canopy.visible = false

# the kayak's bow ahead of the camera and the paddle in your hands (kayak level only)
func _build_kayak() -> void:
	var tp: Dictionary = TPAL[style]
	bow = Node3D.new()
	bow.position = Vector3(0, -0.62, -1.3)
	cam.add_child(bow)
	var hull := _mat(tp.KAYAK, "metal", 1.0)
	_box(Vector3(0.7, 0.26, 2.0), Vector3(0, 0, -0.4), hull, bow)
	var nose := _mi(_cone(0.35, 1.4, 5), Vector3(0, 0, -2.1), hull, bow)
	nose.rotation.x = -PI * 0.5
	_box(Vector3(0.64, 0.08, 0.9), Vector3(0, 0.14, 0.5), _mat(Color8(40, 36, 40)), bow)
	_box(Vector3(0.06, 0.03, 1.6), Vector3(0, 0.14, -0.6), _mat(Color8(40, 36, 40)), bow)
	bow.visible = false
	paddle = Node3D.new()
	paddle.position = Vector3(0, -0.25, -0.55)
	cam.add_child(paddle)
	var shaft := _mi(_cyl(0.018, 2.2, 6), Vector3.ZERO, _mat(Color8(60, 56, 60), "metal", 2.0), paddle)
	shaft.rotation.z = PI * 0.5
	for sgn in [-1.0, 1.0]:
		var blade := _box(Vector3(0.34, 0.2, 0.03), Vector3(sgn * 1.08, 0, 0), _mat(tp.PADDLE, "metal", 2.0), paddle)
		blade.rotation.x = sgn * 0.35
	paddle.visible = false
	_build_cockpit()

# the driver's seat: dashboard, bonnet, pillars, wheel; hands grip the wheel during the opening
func _build_cockpit() -> void:
	cockpit = Node3D.new()
	cam.add_child(cockpit)
	var dark := _mat(Color8(50, 46, 54), "metal", 2.0)
	var leather := _mat(Color8(26, 24, 28), "noise", 3.0)
	var chrome := _mat(Color8(210, 214, 220), "metal", 1.0, 0.25)
	var paint := _mat(Color8(196, 34, 30), "metal", 1.0, 0.08)
	_box(Vector3(1.7, 0.34, 0.6), Vector3(0.34, -0.5, -0.78), dark, cockpit)
	# chrome trim along the dash, and two glowing gauges behind the wheel
	_box(Vector3(1.7, 0.025, 0.03), Vector3(0.34, -0.335, -0.49), chrome, cockpit)
	for gx in [-0.08, 0.08]:
		var g := _mi(_cyl(0.065, 0.02, 16), Vector3(gx, -0.36, -0.5), _mat(Color8(255, 150, 60), "skin", 1.0, 1.4), cockpit, false)
		g.rotation.x = PI * 0.5 - 0.3
		var rim2 := _mi(_cyl(0.075, 0.015, 16), Vector3(gx, -0.36, -0.505), chrome, cockpit, false)
		rim2.rotation.x = PI * 0.5 - 0.3
		var needle := _box(Vector3(0.006, 0.05, 0.004), Vector3(gx, -0.345, -0.488), _mat(Color8(255, 255, 255), "skin", 1.0, 1.0), cockpit)
		needle.rotation.z = 0.6 if gx < 0.0 else -0.4
	_box(Vector3(1.74, 0.07, 1.5), Vector3(0.34, -0.58, -1.9), paint, cockpit)
	for sgn in [-1.0, 1.0]:
		var pillar := _box(Vector3(0.09, 1.1, 0.09), Vector3(0.34 + sgn * 0.88, 0.0, -0.75), dark, cockpit)
		pillar.rotation.x = -0.35
	_box(Vector3(1.9, 0.08, 0.4), Vector3(0.34, 0.68, -0.45), dark, cockpit)
	var col := _box(Vector3(0.08, 0.08, 0.5), Vector3(0, -0.35, -0.55), dark, cockpit)
	col.rotation.x = -0.6
	wheel = Node3D.new()
	wheel.position = Vector3(0, -0.22, -0.42)
	wheel.rotation.x = 1.05
	# steering spins the wheel round its own column (local y), after the tilt toward you
	wheel.rotation_order = EULER_ORDER_XZY
	cockpit.add_child(wheel)
	var rim := TorusMesh.new()
	rim.inner_radius = 0.17
	rim.outer_radius = 0.2
	rim.rings = 16
	rim.ring_segments = 8
	_mi(rim, Vector3.ZERO, leather, wheel)
	_box(Vector3(0.36, 0.04, 0.03), Vector3.ZERO, dark, wheel)
	_box(Vector3(0.04, 0.17, 0.03), Vector3(0, -0.09, 0), dark, wheel)
	_mi(_cyl(0.05, 0.03, 12), Vector3.ZERO, chrome, wheel, false).rotation.x = PI * 0.5
	# a coffee cup on the dash (only out for the drive to dawn)
	cup = Node3D.new()
	cockpit.add_child(cup)
	cup.position = Vector3(0.62, -0.28, -0.62)
	_mi(_cyl(0.04, 0.1, 12), Vector3(0, 0.05, 0), _mat(Color8(236, 232, 224), "skin", 1.0), cup)
	_mi(_cyl(0.034, 0.01, 12), Vector3(0, 0.097, 0), _mat(Color8(70, 40, 24), "noise", 1.0), cup, false)
	var hdl := TorusMesh.new()
	hdl.inner_radius = 0.016
	hdl.outer_radius = 0.026
	var hm := _mi(hdl, Vector3(0.045, 0.05, 0), _mat(Color8(236, 232, 224), "skin", 1.0), cup, false)
	hm.rotation.x = PI * 0.5
	cup.visible = false
	cockpit.visible = false

# puffy cartoon clouds in the strip of sky above the canyon; they ride along with you
var clouds: Node3D
func _build_clouds() -> void:
	clouds = _node(Vector3.ZERO)
	var top := StandardMaterial3D.new()
	top.albedo_color = PAL[style].CLOUD
	top.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	top.disable_fog = true
	var under := StandardMaterial3D.new()
	under.albedo_color = PAL[style].CLOUD_UNDER
	under.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	under.disable_fog = true
	# far-off flat-coloured blobs: a low-poly sphere looks identical, and Godot's default
	# (64 x 32 = 4224 triangles each, ~65 of them) was ~95% of every frame's triangles on phones
	var puff := SphereMesh.new()
	puff.radius = 1.0
	puff.height = 2.0
	puff.radial_segments = 12
	puff.rings = 6
	for g in (4 if lite else 7):
		var c := Node3D.new()
		c.position = Vector3(randf_range(-26, 26), randf_range(60, 95), -randf_range(70, 200))
		clouds.add_child(c)
		var w := randf_range(9.0, 18.0)
		for k in randi_range(4, 6):
			var px2 := randf_range(-w, w) * 0.6
			var r := randf_range(4.0, 8.0) * (1.0 - absf(px2) / (w * 1.2))
			var b := _mi(puff, Vector3(px2, randf_range(0.0, 2.5), randf_range(-3, 3)), top, c, false)
			b.scale = Vector3(r * 1.4, r * 0.8, r)
			var u := _mi(puff, Vector3(px2, -r * 0.35, randf_range(-3, 3)), under, c, false)
			u.scale = Vector3(r * 1.3, r * 0.6, r * 0.9)
	# smoke columns rising from beyond the canyon walls
	var smoke := StandardMaterial3D.new()
	smoke.albedo_color = PAL[style].SMOKE
	smoke.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for g in (3 if lite else 5):
		var side := -1.0 if g % 2 == 0 else 1.0
		var col := Node3D.new()
		col.position = Vector3(side * randf_range(13.0, 24.0), 0, -randf_range(60, 190))
		clouds.add_child(col)
		var lean := randf_range(-0.12, 0.12)
		var pieces: Array = []
		for k in 9:
			var y := 20.0 + k * 7.5
			var r := 2.2 + k * 0.9
			var b := _mi(puff, Vector3(lean * y, y, 0), smoke, col, false)
			b.scale = Vector3(r, r * 0.8, r)
			pieces.append([b, randf() * TAU])
		smoke_cols.append(pieces)

# fists seen from behind while running: jacket sleeve, cuff, gloved palm, four curled
# fingers with bare knuckles, thumb tucked along the inside
func _build_hands() -> void:
	var skin := _mat(SKIN, "skin", 8.0)
	var glove := _mat(GLOVE, "noise", 8.0)
	var jacket := _mat(SLEEVE, "noise", 8.0)
	var sleeve := CylinderMesh.new()
	sleeve.top_radius = 0.036
	sleeve.bottom_radius = 0.046
	sleeve.height = 0.42
	sleeve.radial_segments = 7
	var cuff := CylinderMesh.new()
	cuff.top_radius = 0.044
	cuff.bottom_radius = 0.046
	cuff.height = 0.05
	cuff.radial_segments = 7
	for s in [-1, 1]:
		var arm := Node3D.new()
		arm.position = Vector3(s * 0.11, -0.3, -0.5)
		cam.add_child(arm)
		var sl := _mi(sleeve, Vector3(s * 0.035, -0.24, 0.03), jacket, arm)
		sl.rotation_degrees = Vector3(-10, 0, s * 14)
		var cf := _mi(cuff, Vector3(s * 0.008, -0.06, 0.008), glove, arm)
		cf.rotation_degrees = Vector3(-10, 0, s * 14)
		var fist := Node3D.new()
		fist.rotation_degrees = Vector3(-18, s * 8, s * 6)
		arm.add_child(fist)
		_box(Vector3(0.084, 0.082, 0.056), Vector3.ZERO, glove, fist)
		for i in 4:
			var fx := -0.03 + i * 0.02
			var kn := _box(Vector3(0.018, 0.024, 0.034), Vector3(fx, 0.03, -0.038), skin, fist)
			kn.rotation_degrees = Vector3(-30, 0, 0)
			var cu := _box(Vector3(0.018, 0.036, 0.02), Vector3(fx, -0.002, -0.052), skin, fist)
			cu.rotation_degrees = Vector3(-8, 0, 0)
		var th := _box(Vector3(0.022, 0.046, 0.026), Vector3(-s * 0.05, 0.004, -0.018), skin, fist)
		th.rotation_degrees = Vector3(-20, 0, -s * 28)
		hands.append(arm)

func _build_dust() -> void:
	dust = CPUParticles3D.new()
	var q := QuadMesh.new()
	var dm := StandardMaterial3D.new()
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.vertex_color_use_as_albedo = true
	dust.local_coords = false
	dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	if level == "sky":
		# wind: thin streaks hanging in the air that you rush past
		dust.amount = 60 if lite else 140
		dust.lifetime = 1.0
		dust.preprocess = 1.0
		dust.emission_box_extents = Vector3(10, 7, 30)
		dust.direction = Vector3(0, 1, 0)
		dust.spread = 0.0
		dust.gravity = Vector3.ZERO
		dust.initial_velocity_min = 0.0
		dust.initial_velocity_max = 0.0
		var wb := BoxMesh.new()
		wb.size = Vector3(0.02, 0.02, 2.5)
		var wm := StandardMaterial3D.new()
		wm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		wm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		wm.albedo_color = Color(1, 1, 1, 0.45)
		wb.material = wm
		dust.mesh = wb
		dust.local_coords = false
		dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		dust.position = Vector3(0, 0, -40)
		cam.add_child(dust)
		return
	if level == "tsunami":
		# rain: fast thin streaks falling through the view
		dust.amount = 160 if lite else 320
		dust.lifetime = 1.1
		dust.preprocess = 1.1
		dust.emission_box_extents = Vector3(10, 1, 14)
		dust.direction = Vector3(0.15, -1, 0)
		dust.spread = 3.0
		dust.gravity = Vector3(0, -22, 0)
		dust.initial_velocity_min = 12.0
		dust.initial_velocity_max = 16.0
		q.size = Vector2(0.025, 0.3)
		dm.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
		dust.color = Color8(200, 216, 228, 120)
		dust.position = Vector3(0, 7, -12)
	else:
		dust.amount = 100 if lite else 220
		dust.lifetime = 3.0
		dust.preprocess = 3.0
		dust.emission_box_extents = Vector3(9, 4, 14)
		dust.direction = Vector3(0, 1, 0)
		dust.spread = 180.0
		dust.gravity = Vector3(0, -0.2, 0)
		dust.initial_velocity_min = 0.1
		dust.initial_velocity_max = 0.5
		q.size = Vector2(0.07, 0.07)
		dm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		dust.color = Color(DUST, 0.6)
		dust.position = Vector3(0, 1, -16)
	q.material = dm
	dust.mesh = q
	cam.add_child(dust)

func _burst(pos: Vector3, n: int, c: Color) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = n
	p.lifetime = 1.3
	p.direction = Vector3(0, 1, 0)
	p.spread = 70.0
	p.initial_velocity_min = 3.0
	p.initial_velocity_max = 8.0
	p.gravity = Vector3(0, -14, 0)
	var bm := BoxMesh.new()
	bm.size = Vector3(0.18, 0.18, 0.18)
	bm.material = _mat(c)
	p.mesh = bm
	p.position = pos
	world.add_child(p)
	p.emitting = true
	get_tree().create_timer(2.0).timeout.connect(p.queue_free)

func _clear_things() -> void:
	for t in things:
		if is_instance_valid(t.n):
			t.n.queue_free()
		if t.has("marker") and is_instance_valid(t.marker):
			t.marker.queue_free()
	things.clear()

func _add_thing(t: String, n: Node3D, x: float, z: float, hw: float, ln: float = 0.0, h: float = 0.0) -> Dictionary:
	var d := {"t": t, "n": n, "x": x, "z": z, "hw": hw, "len": ln, "h": h, "y": 0.0, "done": false}
	things.append(d)
	return d

# where a fallen trunk (built by _fallen_redwood from ta to tb) crosses the line at x:
# [world z of its centre line, height of its centre line, its radius there]
func _trunk_at(d: Dictionary, x: float) -> Array:
	var a: Vector3 = d.ta
	var b: Vector3 = d.tb
	var t: float = clamp((x - a.x) / (b.x - a.x), 0.0, 1.0)
	var c: Vector3 = a.lerp(b, t)
	return [d.z + c.z, c.y, d.tr * (1.0 - 0.62 * t)]

# ---------------------------------------------------------------- roadside scenery
func _fill_scenery() -> void:
	var ahead: float = 60.0 if lite else 90.0
	while next_tree_z > -dist - ahead:
		if under:
			if next_tree_z < -LEVEL_LEN + 0.5:
				break
			_spawn_under_seg(next_tree_z)
			next_tree_z -= UNDER_SEG
			continue
		if deep:
			if next_tree_z < -LEVEL_LEN - 40.0:
				break
			_spawn_deep_seg(next_tree_z)
			next_tree_z -= DEEP_SEG
			continue
		if level == "quake":
			if next_tree_z < -LEVEL_LEN + 8.0:
				break
			_spawn_trees(next_tree_z)
			next_tree_z -= 6.5 if lite else 5.0
		else:
			_spawn_shore(next_tree_z)
			next_tree_z -= 7.0 if lite else 5.5

# flooded town: buildings rising out of the water, palms, floating debris
func _spawn_shore(z: float) -> void:
	var tp: Dictionary = TPAL[style]
	tree_i += 1
	for sgn in [-1.0, 1.0]:
		if tree_i % 2 == 0 or randf() < 0.4:
			var w := randf_range(6.0, 9.0)
			var h := randf_range(9.0, 24.0)
			var dpt := randf_range(5.0, 9.0)
			var b := _node(Vector3(sgn * (8.6 + w * 0.5 + randf_range(0.0, 1.5)), -randf_range(0.5, 3.0), z - 2.0))
			var col: Color = tp.BLD[randi() % tp.BLD.size()]
			_box(Vector3(w, h, dpt), Vector3(0, h * 0.5, 0), _mat(col, "windows", 0.5), b)
			_box(Vector3(w + 0.4, 0.5, dpt + 0.4), Vector3(0, h + 0.2, 0), _mat(Color8(70, 66, 70)), b)
			b.rotation.z = -sgn * randf_range(0.0, 0.08)
			b.rotation.x = randf_range(-0.04, 0.04)
			var d := _add_thing("bld", b, b.position.x, z - 2.0, 0, 0.0, h)
			d["side"] = sgn
			d["k"] = -1.0
			d["tilt0"] = b.rotation.z
		if randf() < 0.45:
			_palm(Vector3(sgn * randf_range(6.2, 8.6), -0.2, z - randf_range(0, 4)), -sgn)
	# drifting debris between the buildings and the lane
	if randf() < 0.5:
		var sgn2 := -1.0 if randf() < 0.5 else 1.0
		var d := _node(Vector3(sgn2 * randf_range(5.6, 8.8), 0.0, z - randf_range(0, 5)))
		if randf() < 0.5:
			var barrel := _mi(_cyl(0.36, 0.95, 7), Vector3(0, 0.18, 0), _mat(Color8(52, 90, 150), "metal", 1.0), d)
			barrel.rotation = Vector3(PI * 0.5, randf() * TAU, 0)
		else:
			var plank := _box(Vector3(0.4, 0.1, randf_range(1.6, 3.0)), Vector3(0, 0.05, 0), _mat(WOOD, "planks", 1.0), d)
			plank.rotation.y = randf() * TAU
		_add_thing("scenery", d, d.position.x, d.position.z, 0)

# palms: a curved, tapering trunk and arched fronds that droop at the tips. Each variant is
# merged into two meshes (trunk + coconuts, fronds) and reused, so a street full of them stays cheap.
var palm_cache: Array = []

func _palm_variant() -> Array:
	var h := randf_range(6.5, 10.0)
	var segs := 5
	var seg_h := h / segs
	var bend := randf_range(0.05, 0.11)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var xf := Transform3D.IDENTITY
	for i in segs:
		xf = xf * Transform3D(Basis(Vector3.BACK, bend * (0.5 if i == 0 else 1.0)), Vector3.ZERO)
		var cyl := CylinderMesh.new()
		cyl.bottom_radius = lerp(0.3, 0.15, float(i) / segs)
		cyl.top_radius = lerp(0.3, 0.15, float(i + 1) / segs)
		cyl.height = seg_h * 1.06
		cyl.radial_segments = 6
		cyl.rings = 1
		st.append_from(cyl, 0, xf * Transform3D(Basis(), Vector3(0, seg_h * 0.5, 0)))
		# a ridge ring at each joint, like the scars on a real palm trunk
		var ring := CylinderMesh.new()
		ring.bottom_radius = cyl.top_radius * 1.18
		ring.top_radius = cyl.top_radius * 1.05
		ring.height = 0.12
		ring.radial_segments = 6
		ring.rings = 1
		st.append_from(ring, 0, xf * Transform3D(Basis(), Vector3(0, seg_h, 0)))
		xf = xf * Transform3D(Basis(), Vector3(0, seg_h, 0))
	var crown := xf
	var nut := SphereMesh.new()
	nut.radius = 0.16
	nut.height = 0.3
	nut.radial_segments = 6
	nut.rings = 3
	for k in 4:
		var a := TAU * k / 4.0 + 0.4
		st.append_from(nut, 0, crown * Transform3D(Basis(), Vector3(cos(a) * 0.2, -0.22, sin(a) * 0.2)))
	var trunk_mesh := st.commit()
	var sf := SurfaceTool.new()
	sf.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 7 if lite else 9
	for i in n:
		var fr := crown * Transform3D(Basis(Vector3.UP, TAU * i / n + randf_range(-0.2, 0.2)), Vector3.ZERO)
		fr = fr * Transform3D(Basis(Vector3.RIGHT, randf_range(0.2, 0.5)), Vector3.ZERO)
		var lens := [1.3, 1.2, 1.0]
		var wids := [0.7, 0.62, 0.36]
		for j in 3:
			var L: float = lens[j] * randf_range(0.9, 1.15)
			var w: float = wids[j]
			# each frond section is two leaflet halves folded into a shallow V
			for side in [-1.0, 1.0]:
				var half := BoxMesh.new()
				half.size = Vector3(w * 0.5, 0.04, L)
				sf.append_from(half, 0, fr * Transform3D(Basis(Vector3.BACK, -side * 0.35), Vector3(side * w * 0.24, 0, -L * 0.5)))
			fr = fr * Transform3D(Basis(), Vector3(0, 0, -L * 0.96))
			fr = fr * Transform3D(Basis(Vector3.RIGHT, -randf_range(0.4, 0.6)), Vector3.ZERO)
	return [trunk_mesh, sf.commit()]

func _palm(pos: Vector3, lean: float) -> void:
	if palm_cache.size() < 5:
		palm_cache.append(_palm_variant())
	var v: Array = palm_cache[randi() % palm_cache.size()]
	var t := _node(pos)
	# variants bend toward -x; turn them round to lean the other way
	t.rotation.y = (0.0 if lean > 0.0 else PI) + randf_range(-0.35, 0.35)
	t.scale = Vector3.ONE * randf_range(0.9, 1.1)
	_mi(v[0], Vector3.ZERO, _mat(Color8(150, 118, 84), "bark", 1.5), t)
	_mi(v[1], Vector3.ZERO, _mat(FOLIAGE[randi() % 2], "needles", 1.0), t)
	_add_thing("scenery", t, pos.x, pos.z, 0)

func _spawn_trees(z: float) -> void:
	var p := dist / LEVEL_LEN
	var broken := 0.6 if ruptured else 0.04
	tree_i += 1
	for s in [-1, 1]:
		if randf() < 0.22:
			continue
		var t := _node(Vector3(s * randf_range(7.6, 10.0), 0, z - randf_range(0, 4)))
		var h := randf_range(16.0, 28.0)
		var snapped := randf() < broken
		_redwood_parts(t, h, snapped)
		if snapped:
			t.rotation.z = randf_range(-0.15, 0.15)
		t.rotation.y = randf() * TAU
		_add_thing("scenery", t, t.position.x, t.position.z, 0)
	# scattered boulders between the trees
	if randf() < 0.35:
		var s2 := -1.0 if randf() < 0.5 else 1.0
		var rk := _node(Vector3(s2 * randf_range(5.6, 9.2), 0, z - randf_range(0, 5)))
		var m := _mi(_rock_mesh(randf_range(0.4, 0.9)), Vector3(0, 0.25, 0), _mat(ROCK, "noise", 1.2), rk)
		m.rotation = Vector3(randf(), randf() * TAU, randf())
		_add_thing("scenery", rk, rk.position.x, rk.position.z, 0)
	# rubble piled at the foot of the canyon walls
	if randf() < 0.5:
		var s3 := -1.0 if randf() < 0.5 else 1.0
		var pile := _node(Vector3(s3 * randf_range(8.6, 9.6), 0, z - randf_range(0, 5)))
		for k in randi_range(2, 4):
			var r := randf_range(0.5, 1.3)
			var m2 := _mi(_rock_mesh(r), Vector3(randf_range(-0.8, 0.8), r * 0.4, randf_range(-1.2, 1.2)), _mat(ROCK, "noise", 1.2), pile)
			m2.rotation = Vector3(randf(), randf() * TAU, randf())
		_add_thing("scenery", pile, pile.position.x, pile.position.z, 0)
	if ruptured:
		var s4 := -1.0 if randf() < 0.5 else 1.0
		if randf() < 0.45:
			# a heaved slab of road jutting up on the verge
			var sl := _box(Vector3(randf_range(2.0, 3.5), 0.4, randf_range(2.5, 4.5)), Vector3(s4 * randf_range(6.0, 7.5), 0.5, z - randf_range(0, 4)), _mat(PAL[style].ROAD[0], "asphalt", 1.0))
			sl.rotation = Vector3(randf_range(-0.5, 0.5), randf_range(-0.6, 0.6), s4 * randf_range(0.3, 0.8))
			_add_thing("scenery", sl, sl.position.x, sl.position.z, 0)
		if randf() < 0.22:
			# a car thrown off the road, upside down or on its side
			var wc := _node(Vector3(-s4 * randf_range(6.5, 8.0), 0, z - randf_range(0, 4)))
			_car_body(wc, _mat(CAR_COLORS[randi() % CAR_COLORS.size()], "metal", 1.0))
			wc.rotation = Vector3(randf_range(-0.2, 0.2), randf() * TAU, PI if randf() < 0.5 else PI * 0.5)
			wc.position.y = 1.75 if absf(wc.rotation.z - PI) < 0.01 else 0.95
			_add_thing("scenery", wc, wc.position.x, wc.position.z, 0)
		if randf() < 0.18:
			# dust boiling up from a collapse off to the side
			var plume := _node(Vector3(s4 * randf_range(6.0, 9.0), 0, z - randf_range(0, 5)))
			var pm2 := _unshaded(Color(0.78, 0.68, 0.54, 0.45))
			var puff := SphereMesh.new()
			puff.radius = 1.0
			puff.height = 1.8
			puff.radial_segments = 8
			puff.rings = 4
			for k in 5:
				var pf := _mi(puff, Vector3(randf_range(-0.8, 0.8), 1.0 + k * 1.3, randf_range(-0.8, 0.8)), pm2, plume, false)
				pf.scale = Vector3.ONE * (1.4 + k * 0.5)
			_add_thing("scenery", plume, plume.position.x, plume.position.z, 0)
	# the road is already broken: hairline crack decals from the start
	if randf() < 0.3:
		_spawn_crack(randf_range(-4.0, 4.0), z - randf_range(0, 5), true)
	# utility poles every 30 m on the right; after the quake they lean out over the road
	# with torn wires hanging down
	if tree_i % 6 == 0:
		var pole := _node(Vector3(5.4, 0, z))
		var pm := _mat(WOOD_DARK, "bark", 1.5)
		_box(Vector3(0.24, 8.0, 0.24), Vector3(0, 4.0, 0), pm, pole)
		_box(Vector3(1.8, 0.16, 0.16), Vector3(0, 7.4, 0), pm, pole)
		for k in [-0.7, 0.0, 0.7]:
			_box(Vector3(0.1, 0.2, 0.1), Vector3(k, 7.6, 0), _mat(Color8(150, 170, 160), "metal", 2.0), pole)
		if ruptured:
			pole.rotation.z = randf_range(-0.1, 0.55)
			pole.rotation.x = randf_range(-0.12, 0.12)
			for k in [-0.7, 0.7]:
				var wl := randf_range(3.0, 6.0)
				var wire := _box(Vector3(0.04, wl, 0.04), Vector3(k, 7.6 - wl * 0.5, 0.3), _mat(Color8(30, 28, 30)), pole)
				wire.rotation_degrees = Vector3(randf_range(-25, 25), 0, randf_range(-20, 20))
		_add_thing("scenery", pole, pole.position.x, z, 0)

# place a Y-axis mesh (cylinder, cone) so it runs from a to b
func _along(mesh: Mesh, a: Vector3, b: Vector3, m: Material, parent: Node3D) -> MeshInstance3D:
	var mid := (a + b) * 0.5
	var mi := _mi(mesh, mid, m, parent)
	var d := (b - a).normalized()
	var gt := parent.global_transform
	mi.look_at_from_position(gt * mid, gt * b, Vector3.RIGHT if absf(d.y) > 0.99 else Vector3.UP)
	mi.rotate_object_local(Vector3.RIGHT, -PI * 0.5)   # mesh +Y (the thin end) now points at b
	return mi

func _taper(r0: float, r1: float, L: float, segs: int = 6) -> CylinderMesh:
	var cm := CylinderMesh.new()
	cm.bottom_radius = r0
	cm.top_radius = r1
	cm.height = L
	cm.radial_segments = segs
	cm.rings = 1
	return cm

# a redwood lying from root ball (a) to tip (b): torn roots, tapering trunk, canopy near the tip
func _fallen_redwood(parent: Node3D, a: Vector3, b: Vector3, r0: float, crown: bool = true) -> void:
	var bark := _mat(TRUNK, "bark", 1.5)
	var dirt := _mat(Color8(96, 66, 44), "dirt", 1.0)
	var L := a.distance_to(b)
	_along(_taper(r0, r0 * 0.38, L), a, b, bark, parent)
	var dir := (b - a).normalized()
	# root ball: a clod of earth with roots splaying back the way the tree came from
	var clod := _mi(_rock_mesh(r0 * 1.7), a, dirt, parent)
	clod.scale = Vector3(0.6, 1.0, 1.0)
	for i in 6:
		var ang := i / 6.0 * TAU
		var out := -dir * r0 * 1.4 + Vector3(0, cos(ang), sin(ang)) * r0 * 1.6 + Vector3(0, r0 * 0.6, 0)
		_along(_taper(r0 * 0.32, 0.04, r0 * 1.8, 4), a, a + out, bark, parent)
	if not crown:
		# the crown sheared off on impact: a splintered stump at the tip
		_along(_taper(r0 * 0.42, 0.05, r0 * 2.2, 4), b - dir * r0 * 0.3, b + dir * r0 * 1.9 + Vector3(0, r0 * 0.6, 0), _mat(SNAP_TIP, "bark", 1.5), parent)
		return
	# canopy near the tip: three cones, tips toward the end of the tree
	for i in 3:
		var t0 := 0.76 + i * 0.08
		var ca := a + dir * L * t0
		var cb := ca + dir * (L * 0.2)
		_along(_taper(2.0 - i * 0.3, 0.0, L * 0.2, 7), ca - dir * L * 0.08, cb, _mat(FOLIAGE[i % 2], "needles", 0.9), parent)

# a redwood: thick tapering trunk, foliage only in the upper third
func _redwood_parts(t: Node3D, h: float, snapped: bool) -> void:
	var th := h * (0.4 if snapped else 1.0)
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.3 if not snapped else 0.6
	trunk.bottom_radius = 0.95
	trunk.height = th
	trunk.radial_segments = 6
	_mi(trunk, Vector3(0, th * 0.5, 0), _mat(TRUNK, "bark", 1.5), t)
	if snapped:
		_mi(_cone(0.6, 2.2, 5), Vector3(0, th + 1.1, 0), _mat(SNAP_TIP, "bark", 1.5), t)
	else:
		for i in 4:
			_mi(_cone((1.6 + i * 0.9), h * 0.3, 7), Vector3(0, h * (0.92 - 0.13 * i), 0), _mat(FOLIAGE[i % 2], "needles", 0.9), t)

# ---------------------------------------------------------------- hazards
# an earthquake rupture: jagged zig-zag outline with a wandering centre line, pointed ends
# where it doesn't run into the canyon wall, a lit far wall fading to black, heaved slabs
# along the lips and hairline cracks spreading out. Built in local space: u runs along the
# rupture, v across it. along=true turns it to run down the road.
const TAPER := 1.2

func _add_fissure(xc: float, z: float, w: float, ln: float, tl: bool, tr: bool, along: bool = false) -> void:
	var fis := _node(Vector3(xc, 0, z))
	if along:
		fis.rotation.y = PI * 0.5
	var n := maxi(6, int(w / 0.3))
	var us: Array = []
	var fs: Array = []
	var ns: Array = []
	var es: Array = []
	var ph := randf() * TAU
	var wav := randf_range(0.6, 1.6)
	for i in n + 1:
		var t := float(i) / n
		var u := -w * 0.5 + w * t
		if i > 0 and i < n:
			u += randf_range(-0.08, 0.08)
		var e := 1.0
		if tl:
			e = min(e, smoothstep(0.0, TAPER, u + w * 0.5))
		if tr:
			e = min(e, smoothstep(0.0, TAPER, w * 0.5 - u))
		var half: float = ln * 0.5 * max(e, 0.04)
		var cz := (sin(t * TAU * wav * w / 10.0 + ph) * 0.35 + randf_range(-0.1, 0.1)) * e
		var zig := (0.16 if i % 2 == 0 else -0.16) * e
		us.append(u)
		fs.append(cz - half * randf_range(0.7, 1.25) + zig)
		ns.append(cz + half * randf_range(0.7, 1.25) + zig)
		es.append(e)

	# opening: flat strips across the hole: lit far wall, then molten rock glowing up out of
	# the depths (red at the edges, orange, a yellow-white core), then the dark near lip
	var bands := [[0.0, 0.2, Color8(10, 8, 7), 0.0],
		[0.2, 0.32, Color8(150, 24, 8), 1.2],
		[0.32, 0.43, Color8(232, 92, 16), 1.6],
		[0.43, 0.59, Color8(255, 214, 70), 2.2],
		[0.59, 0.7, Color8(232, 92, 16), 1.6],
		[0.7, 0.82, Color8(150, 24, 8), 1.2],
		[0.82, 1.0, Color8(10, 8, 7), 0.0]]
	var y := 0.08
	for band in bands:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_normal(Vector3.UP)
		for i in n:
			var q: Array = []
			for c in [i, i + 1]:
				var fv: float = fs[c]
				var nv: float = ns[c]
				q.append(Vector3(us[c], y, lerp(fv, nv, band[0])))
				q.append(Vector3(us[c], y, lerp(fv, nv, band[1])))
			# q: [col i top, col i bottom, col i+1 top, col i+1 bottom]; both windings
			for tri in [[0, 2, 3], [0, 3, 1], [0, 3, 2], [0, 1, 3]]:
				for j in tri:
					st.add_vertex(q[j])
		_mi(st.commit(), Vector3.ZERO, _lava_mat(band[2], band[3]) if band[3] > 0.0 else _mat(band[2], "skin", 0.8), fis, false)
	# the glow lights up the lips and anything nearby
	if not lite:
		var gl := OmniLight3D.new()
		gl.light_color = Color(1.0, 0.45, 0.12)
		gl.light_energy = 2.2
		gl.omni_range = minf(maxf(w, ln) * 0.6 + 3.0, 9.0)
		gl.position = Vector3(0, 0.6, 0)
		fis.add_child(gl)

	# heaved slabs along both lips, matching whatever surface they broke out of
	var on_road := absf(xc) < 2.2 if along else false
	var crack_m := _lava_mat(Color8(130, 26, 8), 1.0)
	for i in range(0, n + 1, 2):
		if es[i] < 0.5:
			continue
		var wx: float = xc if along else xc + us[i]
		var lip_m: ShaderMaterial
		if on_road or (not along and absf(wx) < 2.2):
			lip_m = _mat(PAL[style].ROAD[0], "asphalt", 1.0) if -z < LEVEL_LEN * 0.3 else _mat(PAL[style].ROAD[1], "dirt", 1.0)
		else:
			lip_m = _mat(DIRT, "dirt", 1.0)
		for sgn in [-1.0, 1.0]:
			if randf() < 0.3:
				continue
			var v: float = fs[i] if sgn < 0 else ns[i]
			var slab := _box(Vector3(randf_range(0.35, 0.65), 0.09, randf_range(0.3, 0.5)), Vector3(us[i], 0.1, v + sgn * 0.2), lip_m, fis)
			slab.rotation = Vector3(-sgn * randf_range(0.12, 0.4), randf_range(-0.5, 0.5), randf_range(-0.2, 0.2))
	# hairline cracks spreading out from the lips
	for k in randi_range(5, 10):
		var i := randi() % (n + 1)
		if es[i] < 0.5:
			continue
		var sgn := -1.0 if randf() < 0.5 else 1.0
		var v: float = fs[i] if sgn < 0 else ns[i]
		var L := randf_range(0.6, 2.0)
		var ang := randf_range(-0.8, 0.8)
		var dir := Vector3(sin(ang), 0, sgn * cos(ang))
		var cr := _box(Vector3(0.05, 0.02, L), Vector3(us[i], 0.09, v) + dir * L * 0.5, crack_m, fis)
		cr.rotation.y = ang if sgn > 0 else PI - ang

	# collision covers the open part, not the hairline tips
	var a0 := -w * 0.5 + (TAPER * 0.8 if tl else 0.0)
	var a1 := w * 0.5 - (TAPER * 0.8 if tr else 0.0)
	if along:
		_add_thing("fissure", fis, xc, z, ln * 0.4, a1 - a0)
	else:
		_add_thing("fissure", fis, xc + (a0 + a1) * 0.5, z, (a1 - a0) * 0.5, ln * 0.85)

func _spawn_fissure(z: float, p: float) -> float:
	var r := randf()
	var ln := randf_range(2.2, 3.6) + randf_range(0.0, 2.0) * p
	var side := -1.0 if randf() < 0.5 else 1.0
	if r < 0.35:
		# full-width rupture from wall to wall: jump it
		_add_fissure(0.0, z, 2.0 * WALL_X, ln, false, false)
		return ln
	if r < 0.65:
		# rupture from one wall that peters out: steer round its tip
		var gap := randf_range(-0.8, 0.8)
		_add_half(z, ln, side, gap)
		return ln
	if r < 0.85:
		# staggered pair: weave left then right
		var g := randf_range(-0.5, 0.5)
		var z2 := z - ln - randf_range(5.0, 8.0)
		var ln2 := randf_range(2.2, 3.8)
		_add_half(z, ln, side, g)
		_add_half(z2, ln2, -side, g - side)
		return z - z2 + ln2
	# long crack splitting down the road: stay out of it
	var cx := randf_range(-3.0, 3.0)
	var long := randf_range(9.0, 16.0)
	_add_fissure(cx, z - long * 0.5, long, randf_range(1.3, 2.3), true, true, true)
	return long

# a rupture from the left (side -1) or right (side 1) wall ending in a point at x = tip
func _add_half(z: float, ln: float, side: float, tip: float) -> void:
	if side < 0:
		var w := tip + WALL_X
		_add_fissure(-WALL_X + w * 0.5, z, w, ln, false, true)
	else:
		var w := WALL_X - tip
		_add_fissure(tip + w * 0.5, z, w, ln, true, false)

func _spawn_row(z: float) -> float:
	var p: float = clamp(dist / LEVEL_LEN, 0.0, 1.0)
	var r := randf()
	var x := randf_range(-LANE_LIMIT, LANE_LIMIT)
	if under:
		return _spawn_under_row(z)
	if deep:
		return _spawn_deep_row(z)
	if level == "tsunami":
		if r < 0.18:
			_spawn_topple(z)
			return 12.0
		elif r < 0.38:
			_spawn_boat(z)
		elif r < 0.66:
			return _spawn_whirl(z)
		elif r < 0.74:
			# drifting log across half the channel: steer round it
			var sgn := -1.0 if randf() < 0.5 else 1.0
			var lg := _node(Vector3(sgn * 2.8, 0.05, z))
			var log_m := _mi(_cyl(0.36, SPAN * 0.5, 7), Vector3.ZERO, _mat(TRUNK, "bark", 1.5), lg)
			log_m.rotation.z = PI * 0.5
			lg.rotation.y = randf_range(-0.3, 0.3)
			_add_thing("log", lg, sgn * 2.8, z, SPAN * 0.25, 0.6, 1.0)
		elif r < 0.88 and health < max_hp():
			var kit := _node(Vector3(x, 0.5, z))
			_box(Vector3(0.8, 0.8, 0.8), Vector3.ZERO, _mat(Color8(240, 236, 226), "skin", 2.0), kit)
			_box(Vector3(0.84, 0.2, 0.84), Vector3.ZERO, _mat(Color8(210, 44, 40), "skin", 2.0), kit)
			_box(Vector3(0.2, 0.84, 0.84), Vector3.ZERO, _mat(Color8(210, 44, 40), "skin", 2.0), kit)
			_add_thing("medkit", kit, x, z, 0.8)
		return 0.0
	if ruptured and r > 0.92 and not _has_cave() and dist < LEVEL_LEN - 300.0:
		return _spawn_cave(z)
	if (difficulty == 3 and r < 0.32) or (r < 0.14 and ruptured):
		return _spawn_ramp(z)
	if r < 0.2:
		var rock := _node(Vector3(x, 0, z))
		var rm := _mi(_rock_mesh(1.25), Vector3(0, 0.7, 0), _mat(ROCK, "noise", 1.0), rock)
		rm.rotation = Vector3(randf() * 0.4, randf() * TAU, randf() * 0.4)
		rm.scale = Vector3(randf_range(1.0, 1.25), 1.0, randf_range(0.85, 1.1))
		_add_thing("rock", rock, x, z, 1.2, 1.3, 1.5)
	elif r < 0.32:
		# a whole redwood down across the road, roots at one wall, canopy at the other: jump it
		var sgn := -1.0 if randf() < 0.5 else 1.0
		var lg := _node(Vector3(0, 0, z))
		var la := Vector3(sgn * 9.4, 0.75, randf_range(-0.6, 0.6))
		var lb := Vector3(-sgn * 13.0, 0.55, randf_range(-1.5, 1.5))
		_fallen_redwood(lg, la, lb, 0.95)
		var ld := _add_thing("log", lg, 0, z, SPAN * 0.5, 0.5, 0.95)
		ld["ta"] = la
		ld["tb"] = lb
		ld["tr"] = 0.95
	elif r < 0.42:
		_spawn_car(z)
	elif r < 0.62:
		return _spawn_fissure(z, p)
	elif r < 0.8:
		# a redwood that fell but hung up on the far wall: its trunk leans across at head height, slide under
		var sgn2 := -1.0 if randf() < 0.5 else 1.0
		var beam := _node(Vector3(0, 0, z))
		var ba := Vector3(sgn2 * 9.4, 1.1, randf_range(-0.5, 0.5))
		var bb := Vector3(-sgn2 * 9.8, 2.9, randf_range(-1.2, 1.2))
		_fallen_redwood(beam, ba, bb, 0.8, false)
		var rubble := _mi(_rock_mesh(1.2), Vector3(-sgn2 * 9.4, 0.6, 0), _mat(ROCK, "noise", 1.2), beam)
		rubble.scale = Vector3(1.4, 0.8, 1.6)
		var bd := _add_thing("beam", beam, 0, z, 30)
		bd["ta"] = ba
		bd["tb"] = bb
		bd["tr"] = 0.8
	elif r < 0.9 and health < max_hp():
		var kit := _node(Vector3(x, 0.8, z))
		_box(Vector3(0.8, 0.8, 0.8), Vector3.ZERO, _mat(Color8(240, 236, 226), "skin", 2.0), kit)
		_box(Vector3(0.84, 0.2, 0.84), Vector3.ZERO, _mat(Color8(210, 44, 40), "skin", 2.0), kit)
		_box(Vector3(0.2, 0.84, 0.84), Vector3.ZERO, _mat(Color8(210, 44, 40), "skin", 2.0), kit)
		var glow := OmniLight3D.new()
		glow.light_color = Color(1.0, 0.5, 0.4)
		glow.light_energy = 1.5
		glow.omni_range = 3.0
		kit.add_child(glow)
		_add_thing("medkit", kit, x, z, 0.8)
	return 0.0

# abandoned car blocking part of the road
# the road heaves up into a ramp as you approach, with a chasm opening just past its lip.
# Run up it and jump off the top; roll off the end without jumping and you drop into the gap.
const RAMP_L := 9.0
const RAMP_H := 2.7
const RAMP_GAP := 8.5
func _has_cave() -> bool:
	for d in things:
		if d.t == "cave":
			return true
	return false

func _spawn_ramp(z: float) -> float:
	var road_m := _mat(PAL[style].ROAD[0], "asphalt", 1.0)
	var root := _node(Vector3(0, 0, z))
	var pivot := Node3D.new()
	root.add_child(pivot)
	_box(Vector3(SPAN, 0.4, RAMP_L), Vector3(0, -0.2, -RAMP_L * 0.5), road_m, pivot)
	# road markings on the slab, so it reads as the road itself lifting
	_box(Vector3(0.14, 0.02, RAMP_L * 0.9), Vector3(0, 0.01, -RAMP_L * 0.5), _mat(PAL[style].ROAD[4], "skin", 1.0), pivot)
	for sgn in [-1.0, 1.0]:
		_box(Vector3(0.14, 0.02, RAMP_L * 0.95), Vector3(sgn * 2.0, 0.01, -RAMP_L * 0.5), _mat(PAL[style].ROAD[3], "skin", 1.0), pivot)
	# broken lip: jagged chunks and bent rebar at the far end
	for i in 9:
		var cx := -SPAN * 0.5 + (i + 0.5) * SPAN / 9.0
		var chunk := _box(Vector3(SPAN / 9.0 + 0.1, 0.4, randf_range(0.3, 0.8)), Vector3(cx, -0.2, -RAMP_L - 0.1), road_m, pivot)
		chunk.rotation = Vector3(randf_range(-0.3, 0.3), randf_range(-0.2, 0.2), randf_range(-0.15, 0.15))
	for i in 7:
		var bar := _mi(_cyl(0.03, randf_range(0.6, 1.4), 4), Vector3(randf_range(-5.0, 5.0), -0.1, -RAMP_L - 0.3), _mat(Color8(90, 60, 40), "metal", 2.0), pivot)
		bar.rotation = Vector3(randf_range(1.0, 1.8), randf_range(-0.4, 0.4), 0)
	# earth exposed under the lifted end
	var dirt := _box(Vector3(SPAN, 1.0, 1.4), Vector3(0, 0.0, -RAMP_L + 0.6), _mat(Color8(96, 66, 44), "dirt", 1.0), root)
	dirt.scale.y = 0.01
	var d := _add_thing("ramp", root, 0, z, SPAN * 0.5, RAMP_L, 0.0)
	d["pivot"] = pivot
	d["dirt"] = dirt
	d["k"] = -1.0
	d["e"] = 0.0
	d["ang"] = atan(RAMP_H / RAMP_L)
	pivot.visible = false
	dirt.visible = false
	# about one in three erupt right under your feet instead of ahead of you
	d["under"] = randf() < 0.35
	d["under_at"] = randf_range(1.5, 3.0)
	# the chasm past the lip, hidden until the road erupts
	_add_fissure(0.0, z - RAMP_L - RAMP_GAP * 0.5 - 0.3, 2.0 * WALL_X, RAMP_GAP, false, false)
	var fis: Node3D = things[things.size() - 1].n
	fis.visible = false
	d["fis"] = fis
	return RAMP_L + RAMP_GAP + 1.0

func _ramp_height(z: float, x: float) -> float:
	var h := 0.0
	if absf(x) > SPAN * 0.5:
		return 0.0
	for d in things:
		if d.t != "ramp" or d.k <= 0.0:
			continue
		var s0: float = d.z - z
		if s0 >= 0.0 and s0 <= RAMP_L:
			h = max(h, s0 * sin(d.ang * d.e))
	return h

func _update_ramp(d: Dictionary, dt: float, pz: float) -> void:
	if d.k < 0.0:
		# pops up about half a second before you reach it, whatever your speed
		var run_v: float = (11.0 + 7.0 * clamp(dist / LEVEL_LEN, 0.0, 1.0)) * DIFF_SPEED[difficulty]
		var go: bool = pz < d.z - d.under_at if d.under else d.z > pz - (run_v * 0.5 + 1.0)
		if go:
			d.k = 0.0
			d.pivot.visible = true
			d.dirt.visible = true
			if is_instance_valid(d.fis):
				d.fis.visible = true
			shake = max(shake, 0.9)
			a_thumps.append([0.0, 1.5, 0.0])
			a_hits.append([0.0, 4.0])
			_buzz(300)
			_burst(Vector3(0, 0.5, d.z - RAMP_L), 30, DIRT)
			_say("JUMP!")
		return
	if d.k < 1.0:
		d.k = min(1.0, d.k + dt / 0.2)
		var e: float = 1.0 - pow(1.0 - d.k, 3.0)
		d.e = e
		d.pivot.rotation.x = d.ang * e
		var lip: float = RAMP_L * sin(d.ang * e)
		d.dirt.scale.y = max(0.01, lip)
		d.dirt.position.y = lip * 0.5
		if fmod(d.k, 0.2) < dt * 1.5:
			_burst(Vector3(randf_range(-5.0, 5.0), 0.4, d.z - randf_range(0.0, RAMP_L)), 6, DIRT)

# a stretch of road drops away into the ground. Jump the opening to stay on top, or ride the
# falling slab down into a short cave; at its far end a ramp brings you back up to the road.
const CAVE_D := 4.2           # depth of the cave floor
const CAVE_LD := 7.5          # drop ramp length (the opening you can jump)
const CAVE_LT := 14.0         # tunnel length
const CAVE_LU := 7.5          # exit ramp length
const CAVE_HW := 5.6          # half width
func _spawn_cave(z: float) -> float:
	var total := CAVE_LD + CAVE_LT + CAVE_LU
	var root := _node(Vector3(0, 0, z))
	var rock := _mat(Color8(92, 74, 62), "strata", 0.4)
	var rock_dark := _mat(Color8(64, 52, 46), "strata", 0.4)
	var road_m := _mat(PAL[style].ROAD[0], "asphalt", 1.0)
	# the road slab that drops away under you (hinged at the near edge)
	var drop := Node3D.new()
	root.add_child(drop)
	var dl := sqrt(CAVE_LD * CAVE_LD + CAVE_D * CAVE_D)
	_box(Vector3(CAVE_HW * 2.0, 0.3, dl), Vector3(0, -0.15, -dl * 0.5), road_m, drop)
	_box(Vector3(0.14, 0.02, dl * 0.9), Vector3(0, 0.01, -dl * 0.5), _mat(PAL[style].ROAD[4], "skin", 1.0), drop)
	# tunnel floor, walls, ceiling, stalactites
	_box(Vector3(CAVE_HW * 2.0, 0.3, CAVE_LT + 0.4), Vector3(0, -CAVE_D - 0.15, -CAVE_LD - CAVE_LT * 0.5), rock_dark, root)
	for sgn in [-1.0, 1.0]:
		_box(Vector3(0.4, CAVE_D + 0.3, total), Vector3(sgn * (CAVE_HW + 0.2), -CAVE_D * 0.5, -total * 0.5), rock, root)
	_box(Vector3(CAVE_HW * 2.0 + 0.8, 0.45, CAVE_LT), Vector3(0, -0.28, -CAVE_LD - CAVE_LT * 0.5), rock, root)
	for i in 10:
		var st := _mi(_cone(randf_range(0.2, 0.4), randf_range(0.6, 1.4), 5), Vector3(randf_range(-4.5, 4.5), -0.9, -CAVE_LD - randf_range(1.0, CAVE_LT - 1.0)), rock, root)
		st.rotation.x = PI
	for i in 6:
		var bd := _mi(_rock_mesh(randf_range(0.3, 0.6)), Vector3(randf_range(-4.8, 4.8) * (1.0 if i % 2 else -1.0), -CAVE_D + 0.2, -CAVE_LD - randf_range(0.5, CAVE_LT - 0.5)), rock_dark, root)
		bd.position.x = (4.6 + randf() * 0.6) * (1.0 if i % 2 else -1.0)
	if not lite:
		for k in 2:
			var lamp := OmniLight3D.new()
			lamp.light_color = Color(1.0, 0.72, 0.4)
			lamp.light_energy = 2.2
			lamp.omni_range = 9.0
			lamp.position = Vector3(0, -1.2, -CAVE_LD - CAVE_LT * (0.3 + 0.4 * k))
			root.add_child(lamp)
			_mi(_rock_mesh(0.15), lamp.position, _mat(Color8(255, 200, 120), "skin", 1.0, 3.0), root, false)
	# exit ramp back up to the road (hinged at the top, far end)
	var up := Node3D.new()
	up.position = Vector3(0, 0, -total)
	up.rotation.x = atan(CAVE_D / CAVE_LU)
	root.add_child(up)
	var ul := sqrt(CAVE_LU * CAVE_LU + CAVE_D * CAVE_D)
	_box(Vector3(CAVE_HW * 2.0, 0.3, ul), Vector3(0, -0.15, ul * 0.5), rock_dark, up)
	# torn edges of asphalt around both openings
	for edge_z in [0.0, -CAVE_LD, -CAVE_LD - CAVE_LT, -total]:
		for i in 8:
			var chunk := _box(Vector3(1.3, 0.25, randf_range(0.3, 0.7)), Vector3(-CAVE_HW + 0.7 + i * 1.4, 0.05, edge_z + randf_range(-0.2, 0.2)), road_m, root)
			chunk.rotation = Vector3(randf_range(-0.25, 0.25), randf_range(-0.2, 0.2), randf_range(-0.1, 0.1))
	root.visible = false
	var d := _add_thing("cave", root, 0, z, CAVE_HW, total, 0.0)
	d["drop"] = drop
	d["k"] = -1.0
	d["e"] = 0.0
	return total + 4.0

# 0 at the start of the cave, increasing as you go through it; -1 if you're not over it
func _cave_s(d: Dictionary, z: float, x: float) -> float:
	var s0: float = d.z - z
	if s0 < 0.0 or s0 > d.len or absf(x) > CAVE_HW:
		return -1.0
	return s0

func _ground_at(z: float, x: float, y: float) -> float:
	var h := 0.0
	for d in things:
		if d.t != "cave" or d.k < 0.0:
			continue
		var s0 := _cave_s(d, z, x)
		if s0 < 0.0:
			continue
		if s0 < CAVE_LD:
			h = -CAVE_D * (s0 / CAVE_LD) * d.e
		elif s0 < CAVE_LD + CAVE_LT:
			# solid road on top of the tunnel; cave floor if you're inside it
			h = 0.0 if y > -0.6 else -CAVE_D
		else:
			h = -CAVE_D * (1.0 - (s0 - CAVE_LD - CAVE_LT) / CAVE_LU)
	return max(h, _ramp_height(z, x)) if h >= 0.0 else h

func _cave_ceiling(z: float, y: float) -> float:
	for d in things:
		if d.t != "cave" or d.k < 0.0:
			continue
		var s0 := _cave_s(d, z, px)
		if s0 >= CAVE_LD and s0 < CAVE_LD + CAVE_LT and y < -0.6:
			return -CAVE_D + 2.1
	return 1e9

# while a cave is open the scrolling road and ground are swapped for fixed strips laid around
# the two openings, so the holes are real gaps (no shader tricks; some phone GPUs choke on them)
func _cave_surface(d: Dictionary) -> void:
	var root: Node3D = d.n
	var total: float = d.len
	var spans := [[130.0, 0.0], [-CAVE_LD, -CAVE_LD - CAVE_LT], [-total, -total - 170.0]]
	for sp in spans:
		var L: float = sp[0] - sp[1]
		var zc: float = (sp[0] + sp[1]) * 0.5
		var rm := PlaneMesh.new()
		rm.size = Vector2(4.4, L)
		rm.subdivide_depth = int(L / 2.0)
		_mi(rm, Vector3(0, 0.01, zc), road_mat, root, false)
		for sgn in [-1.0, 1.0]:
			var gm := PlaneMesh.new()
			gm.size = Vector2(28.0, L)
			gm.subdivide_depth = int(L / 3.0)
			_mi(gm, Vector3(sgn * 16.2, 0, zc), ground_mat, root, false)
			var g2 := PlaneMesh.new()
			g2.size = Vector2(CAVE_HW - 2.2, L)
			_mi(g2, Vector3(sgn * (2.2 + (CAVE_HW - 2.2) * 0.5), -0.005, zc), ground_mat, root, false)
	# beside the openings: ground only outside the hole
	for sp in [[0.0, -CAVE_LD], [-CAVE_LD - CAVE_LT, -total]]:
		var L2: float = sp[0] - sp[1]
		for sgn in [-1.0, 1.0]:
			var gm2 := PlaneMesh.new()
			gm2.size = Vector2(30.0 - CAVE_HW, L2)
			_mi(gm2, Vector3(sgn * (CAVE_HW + (30.0 - CAVE_HW) * 0.5), 0, (sp[0] + sp[1]) * 0.5), ground_mat, root, false)
	road.visible = false
	ground.visible = false

func _update_cave(d: Dictionary, dt: float, pz: float) -> void:
	if d.k < 0.0:
		var run_v: float = (11.0 + 7.0 * clamp(dist / LEVEL_LEN, 0.0, 1.0)) * DIFF_SPEED[difficulty]
		if d.z > pz - (run_v * 0.6 + 2.0):
			d.k = 0.0
			d.n.visible = true
			var total: float = d.len
			_cave_surface(d)
			shake = max(shake, 1.0)
			a_thumps.append([0.0, 1.6, 0.0])
			a_hits.append([0.0, 5.0])
			_buzz(350)
			_burst(Vector3(0, 0.4, d.z - CAVE_LD * 0.5), 30, DIRT)
			_say("THE ROAD'S GIVING WAY!")
		return
	if d.k < 1.0:
		d.k = min(1.0, d.k + dt / 0.35)
		d.e = 1.0 - pow(1.0 - d.k, 3.0)
		d.drop.rotation.x = -atan(CAVE_D / CAVE_LD) * d.e

# ---------------------------------------------------------------- secret level: the underworld
# Ride a collapsing road slab down into the cave under the valley and you fall through into a
# secret level: the world of the mole people, caverns of stalagmites and shafts of light, an
# underground lake, and at last a cave mouth in the sea cliff where you jump for the kayak.
# It runs on the quake level's rules (level stays "quake"); `under` swaps the world around you.
var under := false
var under_built := false
var under_said := 0
var under_lamp: OmniLight3D = null
var under_water_m: ShaderMaterial = null
const UNDER_SEG := 8.0

# 0 the mole people, 1 the caverns, 2 the underground lake, 3 the way out
func _under_zone(d: float) -> int:
	var p := d / LEVEL_LEN
	if p < 0.32:
		return 0
	if p < 0.64:
		return 1
	if p < 0.93:
		return 2
	return 3

func _under_look(zone: int) -> Dictionary:
	match zone:
		0:
			return {"rock": Color8(120, 68, 44), "floor": Color8(82, 50, 36), "form": Color8(150, 92, 60), "hw": 10.0, "ceil": 13.0}
		1:
			return {"rock": Color8(146, 124, 100), "floor": Color8(164, 144, 114), "form": Color8(228, 214, 184), "hw": 9.0, "ceil": 10.0}
		2:
			return {"rock": Color8(132, 88, 58), "floor": Color8(96, 74, 58), "form": Color8(220, 176, 124), "hw": 15.0, "ceil": 11.0}
	return {"rock": Color8(118, 104, 90), "floor": Color8(110, 98, 86), "form": Color8(150, 136, 120), "hw": 12.0, "ceil": 9.0}

func _start_under() -> void:
	_found("under")
	state = "underfall"
	jt = 0.0
	under_built = false
	vx = 0.0
	_say("SECRET PASSAGE!")
	cap_t = 2.0
	shake = 1.0
	a_hits.append([0.0, 4.0])
	a_thumps.append([0.0, 1.6, 0.0])
	_buzz(300)

# tumbling down a shaft into the dark, then the underworld fades up around you
func _update_underfall(dt: float) -> void:
	jt += dt
	shake = maxf(shake - dt, 0.3)
	if not under_built:
		dist += 5.0 * dt
		py -= 9.0 * dt
		black_rect.color = Color(0, 0, 0, clampf(jt / 0.6, 0.0, 1.0))
		if jt >= 0.7:
			_build_under()
		return
	black_rect.color = Color(0, 0, 0, clampf(1.0 - (jt - 1.0) / 0.8, 0.0, 1.0))
	if jt >= 1.8:
		black_rect.color = Color(0, 0, 0, 0)
		state = "play"
		_say("THE WORLD OF THE MOLE PEOPLE")
		cap_t = 3.0

func _build_under() -> void:
	under_built = true
	_clear_things()
	under = true
	under_said = 0
	# finding the secret patches you up a little
	health = mini(health + 1, max_hp())
	dist = 0.0
	px = 0.0
	py = 0.0
	vy = 0.0
	vx = 0.0
	jumps = 0
	ground_h = 0.0
	chase = 22.0
	next_z = -45.0
	next_tree_z = 16.0
	tree_i = 0
	ruptured = true
	climaxed = false
	tr_dur = 0.0
	tr_env = 0.0
	next_tr = 5.0
	boulder_t = 4.0
	road.visible = false
	ground.visible = false
	for w in side_walls:
		w.visible = false
	wall.visible = false
	clouds.visible = false
	sea.visible = true
	# the daylight comes from the way out, low and golden, straight ahead
	sun.rotation_degrees = Vector3(-16, 172, 0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	if under_lamp == null:
		under_lamp = OmniLight3D.new()
		under_lamp.light_color = Color(1.0, 0.86, 0.66)
		under_lamp.light_energy = 0.9
		under_lamp.omni_range = 15.0
		under_lamp.position = Vector3(0, 0.3, -1.5)
		cam.add_child(under_lamp)
	under_lamp.visible = true
	_build_under_mouth()
	_fill_scenery()

# the cave's own air: warm and smoky by the mole people, pale in the caverns, cold over the
# lake, then daylight pouring in at the mouth
func _under_atmosphere() -> void:
	var p: float = clamp(dist / LEVEL_LEN, 0.0, 1.0)
	var fogs := [Color8(78, 34, 16), Color8(52, 48, 44), Color8(30, 26, 30)]
	var ambs := [Color8(176, 100, 62), Color8(156, 150, 140), Color8(112, 106, 124)]
	var k1 := _smooth((p - 0.30) / 0.06)
	var k2 := _smooth((p - 0.62) / 0.06)
	# the air clears first so the bright opening shows at the end of the tunnel, then daylight
	# floods in over the last stretch
	var clear := _smooth((p - 0.84) / 0.1)
	var out := _smooth((p - 0.92) / 0.08)
	var fog_out := _smooth((p - 0.97) / 0.03)
	if state == "jump":
		out = 1.0
		fog_out = 1.0
	var fc: Color = (fogs[0] as Color).lerp(fogs[1], k1).lerp(fogs[2], k2)
	var amb: Color = (ambs[0] as Color).lerp(ambs[1], k1).lerp(ambs[2], k2)
	env.fog_light_color = fc.lerp(Color8(250, 232, 196), fog_out)
	env.fog_density = lerpf(lerpf(0.016, 0.004, clear), fog_base() * 0.6, fog_out)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = amb.lerp(Color8(255, 240, 222), out)
	env.ambient_light_energy = lerpf(1.1, 1.0, out) + flash * 0.9
	sky_mat.sky_horizon_color = fc.lerp(Color8(246, 222, 170), out)
	sky_mat.ground_horizon_color = fc.lerp(Color8(200, 190, 160), out)
	sky_mat.sky_top_color = fc.darkened(0.5).lerp(Color8(96, 150, 214), out).lerp(Color(1, 1, 1), flash * 0.5)
	sun.light_color = Color(1.0, 0.86, 0.62)
	sun.light_energy = lerpf(0.08, sun_base(), out) + flash * 1.5

# one 8 m stretch of cave: floor, walls, ceiling and whatever lives in this part of it
func _spawn_under_seg(z: float) -> void:
	tree_i += 1
	var zone := _under_zone(-z + UNDER_SEG * 0.5)
	var lk := _under_look(zone)
	var hw: float = lk.hw
	var ch: float = lk.ceil + sin(z * 0.07) * 1.5
	var rock := _mat(lk.rock, "strata", 0.25)
	var form := _mat(lk.form, "noise", 0.8)
	var seg := _node(Vector3(0, 0, z - UNDER_SEG * 0.5))
	var L := UNDER_SEG + 0.3
	if zone == 2:
		# a rock causeway across black, still water
		_box(Vector3(11.6, 1.0, L), Vector3(0, -0.5, 0), _mat(lk.floor, "dirt", 0.5), seg)
		if under_water_m == null:
			under_water_m = _water_mat()
			under_water_m.set_shader_parameter("deep", Color8(8, 10, 14))
			under_water_m.set_shader_parameter("shallow", Color8(26, 30, 34))
			under_water_m.set_shader_parameter("foam", Color8(52, 46, 40))
		var wm := PlaneMesh.new()
		wm.size = Vector2(hw - 5.8, L)
		for s in [-1.0, 1.0]:
			_mi(wm, Vector3(s * (5.8 + (hw - 5.8) * 0.5), -0.45, 0), under_water_m, seg, false)
	else:
		_box(Vector3(hw * 2.0, 1.0, L), Vector3(0, -0.5, 0), _mat(lk.floor, "dirt", 0.5), seg)
	for s in [-1.0, 1.0]:
		_box(Vector3(2.0, ch + 1.0, L), Vector3(s * (hw + 1.0), ch * 0.5, 0), rock, seg)
		for k in 2:
			var r := randf_range(1.0, 2.4)
			var lump := _mi(_rock_mesh(r), Vector3(s * (hw - r * 0.3), randf_range(0.2, ch * 0.7), randf_range(-3.5, 3.5)), rock, seg)
			lump.rotation = Vector3(randf(), randf() * TAU, randf())
	_box(Vector3(hw * 2.0 + 4.0, 1.0, L), Vector3(0, ch + 0.5, 0), rock, seg)
	# stalactites, thickest over the lake
	for k in (3 if zone == 0 or zone == 3 else 7):
		var sl := randf_range(0.8, 3.2 if zone == 2 else 2.2)
		var st := _mi(_cone(randf_range(0.15, 0.45), sl, 5), Vector3(randf_range(-hw + 0.5, hw - 0.5), ch - sl * 0.5, randf_range(-3.8, 3.8)), rock if zone == 0 else form, seg, false)
		st.rotation.x = PI
	match zone:
		0:
			# the mole people's village: torches, mud-dome huts, folk watching you pass
			var s0 := -1.0 if tree_i % 2 == 0 else 1.0
			if tree_i % 3 == 0:
				_under_torch(seg, Vector3(s0 * (hw - 0.4), 1.6, randf_range(-2.0, 2.0)))
			if randf() < 0.5:
				var s := -1.0 if randf() < 0.5 else 1.0
				var mp := _mole_person(Vector3(s * randf_range(6.6, hw - 1.2), 0, randf_range(-3.0, 3.0)), randf_range(0.9, 1.15), seg)
				mp.rotation.y = randf_range(-0.5, 0.5)
			if tree_i % 4 == 1:
				var hs := -s0
				var hm := SphereMesh.new()
				hm.radius = 2.0
				hm.height = 3.0
				hm.radial_segments = 9
				hm.rings = 5
				var hx := hs * (hw - 2.2)
				_mi(hm, Vector3(hx, 0.3, 0), _mat(Color8(104, 70, 50), "dirt", 0.6), seg)
				_box(Vector3(0.3, 1.5, 1.0), Vector3(hx - hs * 1.95, 0.75, 0), _mat(Color8(16, 10, 8)), seg)
				_box(Vector3(0.05, 0.9, 0.5), Vector3(hx - hs * 2.12, 0.75, 0), _mat(Color8(255, 150, 60), "skin", 1.0, 2.0), seg)
			if randf() < 0.4:
				var cs := -1.0 if randf() < 0.5 else 1.0
				_box(Vector3(0.22, 0.05, L * 0.8), Vector3(cs * randf_range(6.0, 8.0), 0.02, 0), _lava_mat(Color8(255, 120, 40), 1.6), seg)
		1:
			# stalagmites along the sides, and light falling from holes in the roof
			for k in randi_range(2, 4):
				var s := -1.0 if randf() < 0.5 else 1.0
				_stalagmite(seg, Vector3(s * randf_range(5.8, hw - 0.5), 0, randf_range(-3.5, 3.5)), randf_range(1.5, 5.5), form)
			if tree_i % 5 == 0:
				var sx := randf_range(-hw + 2.0, hw - 2.0)
				var shaft := _mi(_cyl(1.4, ch, 10), Vector3(sx, ch * 0.5, 0), _nofog(Color(1.0, 0.98, 0.9, 0.09)), seg, false)
				shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				var pool := _mi(_cyl(1.5, 0.04, 12), Vector3(sx, 0.03, 0), _nofog(Color(1.0, 0.97, 0.85, 0.35)), seg, false)
				pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				_mi(_cyl(1.5, 0.04, 12), Vector3(sx, ch - 0.02, 0), _nofog(Color(1.0, 1.0, 0.95, 1.0)), seg, false)
				if not lite:
					var sl2 := OmniLight3D.new()
					sl2.light_color = Color(1.0, 0.97, 0.88)
					sl2.light_energy = 2.0
					sl2.omni_range = 9.0
					sl2.position = Vector3(sx, 1.5, 0)
					seg.add_child(sl2)
		2:
			# stone columns standing in the water, lit warm and cold from below
			if randf() < 0.6:
				var s := -1.0 if randf() < 0.5 else 1.0
				var cx := s * randf_range(7.5, hw - 1.5)
				_column(seg, Vector3(cx, -0.45, randf_range(-3.0, 3.0)), ch + 0.45, form)
				if not lite and tree_i % 2 == 0:
					var cl := OmniLight3D.new()
					cl.light_color = Color(1.0, 0.6, 0.3) if tree_i % 4 == 0 else Color(0.5, 0.7, 1.0)
					cl.light_energy = 3.0
					cl.omni_range = 10.0
					cl.position = Vector3(cx - s * 1.5, 0.3, 0)
					seg.add_child(cl)
		3:
			for k in 2:
				var s := -1.0 if randf() < 0.5 else 1.0
				var bm := _mi(_rock_mesh(randf_range(0.6, 1.4)), Vector3(s * randf_range(6.5, hw - 1.0), 0.3, randf_range(-3.0, 3.0)), rock, seg)
				bm.rotation = Vector3(randf(), randf() * TAU, randf())
	_add_thing("scenery", seg, 0, z - UNDER_SEG * 0.5, 0)

func _under_torch(parent: Node3D, pos: Vector3) -> void:
	_mi(_cyl(0.06, 0.9, 5), pos, _mat(Color8(70, 48, 34), "bark", 1.0), parent, false)
	_mi(_cone(0.18, 0.5, 5), pos + Vector3(0, 0.65, 0), _mat(Color8(255, 130, 40), "skin", 1.0, 2.5), parent, false)
	if not lite:
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.6, 0.3)
		l.light_energy = 2.4
		l.omni_range = 12.0
		l.position = pos + Vector3(0, 0.9, 0)
		parent.add_child(l)

func _stalagmite(parent: Node3D, pos: Vector3, h: float, m: Material) -> void:
	_mi(_cone(h * 0.2 + 0.15, h, 6), pos + Vector3(0, h * 0.5, 0), m, parent)
	if h > 2.0:
		var s2 := h * randf_range(0.4, 0.6)
		_mi(_cone(s2 * 0.2 + 0.1, s2, 5), pos + Vector3(h * 0.12, s2 * 0.5, h * 0.08), m, parent)

# a stalagmite and a stalactite grown together into one column
func _column(parent: Node3D, pos: Vector3, h: float, m: Material) -> void:
	_mi(_cone(1.0, h * 0.55, 7), pos + Vector3(0, h * 0.275, 0), m, parent)
	var top := _mi(_cone(0.9, h * 0.55, 7), pos + Vector3(0, h - h * 0.275, 0), m, parent)
	top.rotation.x = PI
	_mi(_cyl(0.22, h * 0.5, 6), pos + Vector3(0, h * 0.5, 0), m, parent)

# one of the mole people: ragged robe, hunched back, a big bald knobbly head, huge pale eyes
# and long clawed arms reaching out. Faces +z.
func _mole_person(pos: Vector3, sc: float, parent: Node3D = null) -> Node3D:
	var m := Node3D.new()
	m.position = pos
	m.scale = Vector3.ONE * sc
	(parent if parent != null else world).add_child(m)
	var skin := _mat(Color8(150, 118, 92), "noise", 1.6)
	var robe := _mat(Color8(64, 46, 40), "noise", 1.0)
	var dark := _mat(Color8(30, 22, 20))
	var white := _mat(Color8(240, 236, 222), "skin", 1.0, 0.6)
	_mi(_cone(0.46, 1.15, 6), Vector3(0, 0.575, 0), robe, m)
	var back := _mi(_rock_mesh(0.42), Vector3(0, 1.18, -0.06), skin, m)
	back.scale = Vector3(1.0, 1.0, 0.95)
	var head := SphereMesh.new()
	head.radius = 0.3
	head.height = 0.62
	head.radial_segments = 8
	head.rings = 5
	_mi(head, Vector3(0, 1.52, 0.12), skin, m)
	for i in 4:
		_box(Vector3(0.36 - i * 0.05, 0.05, 0.07), Vector3(0, 1.73 - i * 0.035, 0.2 - i * 0.12), skin, m)
	for sx in [-1.0, 1.0]:
		_mi(_ball(0.1, 8), Vector3(sx * 0.12, 1.55, 0.36), white, m, false)
		_mi(_ball(0.045, 6), Vector3(sx * 0.12, 1.55, 0.45), dark, m, false)
		var arm := _mi(_cyl(0.07, 0.75, 5), Vector3(sx * 0.36, 1.05, 0.22), skin, m)
		arm.rotation.x = -1.1
		for c in 3:
			var cl := _mi(_cone(0.03, 0.2, 4), Vector3(sx * 0.36 + (c - 1) * 0.05, 0.9, 0.6), dark, m, false)
			cl.rotation.x = PI * 0.5
	_box(Vector3(0.14, 0.03, 0.02), Vector3(0, 1.4, 0.4), dark, m)
	return m

# the way out: a wide, low arch in the sea cliff, autumn woods on the headlands either side and
# across the water, and the sun blazing low in the opening
func _build_under_mouth() -> void:
	var z0 := -LEVEL_LEN
	var root := _node(Vector3(0, 0, z0))
	var rock := _mat(Color8(118, 104, 90), "strata", 0.25)
	var rock_d := _mat(Color8(92, 80, 70), "strata", 0.25)
	_box(Vector3(80, 80, 3), Vector3(-47, 0, 1.5), rock, root)
	_box(Vector3(80, 80, 3), Vector3(47, 0, 1.5), rock, root)
	_box(Vector3(14.2, 40, 3), Vector3(0, 28.5, 1.5), rock, root)
	_box(Vector3(14.2, 50, 3), Vector3(0, -25.0, 1.5), rock, root)
	# rough the opening's edges into an arch
	for i in 11:
		var a := PI * float(i) / 10.0
		var r := randf_range(1.6, 2.6)
		var lump := _mi(_rock_mesh(r), Vector3(cos(a) * 7.4, 0.6 + sin(a) * 8.2, randf_range(-0.5, 1.0)), rock, root)
		lump.rotation = Vector3(randf(), randf() * TAU, randf())
	var grass := _mat(Color8(150, 150, 70), "needles", 0.4)
	for s in [-1.0, 1.0]:
		_box(Vector3(40, 14, 70), Vector3(s * 30.0, -7.0, -35.0), rock_d, root)
		_box(Vector3(40, 0.6, 70), Vector3(s * 30.0, 0.3, -35.0), grass, root)
		for k in 10:
			_autumn_tree(root, Vector3(s * randf_range(12.0, 40.0), 0.6, randf_range(-6.0, -66.0)), randf_range(5.0, 10.0))
	_box(Vector3(260, 10, 60), Vector3(0, -6.0, -150.0), rock_d, root)
	_box(Vector3(260, 0.6, 60), Vector3(0, -0.7, -150.0), grass, root)
	for k in (16 if lite else 34):
		_autumn_tree(root, Vector3(randf_range(-110.0, 110.0), -0.4, randf_range(-125.0, -175.0)), randf_range(7.0, 14.0))
	# a sunburst where the sun sits in the sky
	var star := Node3D.new()
	root.add_child(star)
	star.position = sun.global_transform.basis.z * 160.0 + Vector3(0, 0, -20)
	_mi(_soft_ball(Color(1.0, 0.96, 0.82, 0.95)), Vector3.ZERO, null, star, false).scale = Vector3.ONE * 7.0
	var ray_m := _nofog(Color(1.0, 0.97, 0.86, 0.5))
	for i in 16:
		var ray := _mi(BoxMesh.new(), Vector3.ZERO, ray_m, star, false)
		var ln := 34.0 if i % 2 == 0 else 20.0
		(ray.mesh as BoxMesh).size = Vector3(0.6, ln, 0.1)
		ray.rotation.z = TAU * float(i) / 16.0
		ray.position = Vector3(-sin(ray.rotation.z), cos(ray.rotation.z), 0) * ln * 0.5
		ray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_add_thing("scenery", root, 0, z0, 0, 0.0)

func _autumn_tree(parent: Node3D, pos: Vector3, h: float) -> void:
	var cols := [Color8(232, 150, 40), Color8(214, 90, 36), Color8(240, 196, 60), Color8(120, 150, 60)]
	_mi(_cyl(h * 0.035, h * 0.6, 5), pos + Vector3(0, h * 0.3, 0), _mat(Color8(80, 62, 50), "bark", 1.0), parent, false)
	var c: Color = cols[randi() % cols.size()]
	for k in 3:
		var b := _mi(_rock_mesh(h * 0.22), pos + Vector3(randf_range(-0.6, 0.6) * h * 0.15, h * (0.6 + k * 0.12), randf_range(-0.6, 0.6) * h * 0.15), _mat(c, "needles", 0.5), parent, false)
		b.rotation.y = randf() * TAU

# the obstacles down here
func _spawn_under_row(z: float) -> float:
	if -z > LEVEL_LEN - 70.0:
		return 20.0
	var zone := _under_zone(-z)
	var r := randf()
	var x := randf_range(-LANE_LIMIT + 0.5, LANE_LIMIT - 0.5)
	# health is more plentiful down here than up top
	if health < max_hp() and randf() < 0.25:
		var kit := _node(Vector3(x, 0.8, z))
		_box(Vector3(0.8, 0.8, 0.8), Vector3.ZERO, _mat(Color8(240, 236, 226), "skin", 2.0), kit)
		_box(Vector3(0.84, 0.2, 0.84), Vector3.ZERO, _mat(Color8(210, 44, 40), "skin", 2.0), kit)
		_box(Vector3(0.2, 0.84, 0.84), Vector3.ZERO, _mat(Color8(210, 44, 40), "skin", 2.0), kit)
		_add_thing("medkit", kit, x, z, 0.8)
		return 0.0
	match zone:
		0:
			if r < 0.45:
				_under_mole_cross(z)
			elif r < 0.75:
				_under_stalagmite(z, zone, x)
			else:
				_under_drip(z, zone)
		1:
			if r < 0.4:
				_under_stalagmite(z, zone, x)
				_under_stalagmite(z - randf_range(5.0, 9.0), zone, clampf(x + randf_range(-4.0, 4.0), -LANE_LIMIT, LANE_LIMIT))
				return 9.0
			elif r < 0.75:
				_under_drip(z, zone)
			else:
				_under_mole_cross(z)
		_:
			if r < 0.45:
				var n := _node(Vector3(x, 0, z))
				var lk := _under_look(zone)
				_column(n, Vector3.ZERO, lk.ceil, _mat(lk.form, "noise", 0.8))
				var d := _add_thing("rock", n, x, z, 0.75, 0.9, 99.0)
				d["why"] = "You ran into a stone column."
				d["keep"] = true
			elif r < 0.75:
				_under_drip(z, zone)
			else:
				_under_stalagmite(z, zone, x)
	return 0.0

# a knee-high cluster of stalagmites: jump it
func _under_stalagmite(z: float, zone: int, x: float) -> void:
	var lk := _under_look(zone)
	var n := _node(Vector3(x, 0, z))
	var m := _mat(lk.form, "noise", 0.8)
	_mi(_cone(0.75, 1.5, 6), Vector3(0, 0.75, 0), m, n)
	_mi(_cone(0.35, 0.9, 5), Vector3(0.45, 0.45, 0.2), m, n)
	_mi(_cone(0.3, 0.7, 5), Vector3(-0.4, 0.35, -0.25), m, n)
	var d := _add_thing("rock", n, x, z, 0.7, 0.8, 1.3)
	d["why"] = "You ran into a stalagmite. Jump over them."

# a low rock bridge across the cave, fringed with stalactites: duck under it
func _under_drip(z: float, zone: int) -> void:
	var lk := _under_look(zone)
	var root := _node(Vector3(0, 0, z))
	var w: float = lk.hw * 2.0
	_box(Vector3(w, 1.2, 1.4), Vector3(0, 3.0, 0), _mat(lk.rock, "strata", 0.25), root)
	var form := _mat(lk.form, "noise", 0.8)
	for i in int(w / 0.7):
		var l := randf_range(0.5, 1.0)
		var c := _mi(_cone(randf_range(0.12, 0.22), l, 5), Vector3(-w * 0.5 + 0.35 + i * 0.7 + randf_range(-0.15, 0.15), 2.4 - l * 0.5, randf_range(-0.6, 0.6)), form, root, i % 3 == 0)
		c.rotation.x = PI
	_add_thing("drip", root, 0, z, w * 0.5, 0.8, 0.0)

# one of the mole people steps out and shuffles across the path as you come up
func _under_mole_cross(z: float) -> void:
	var s := -1.0 if randf() < 0.5 else 1.0
	var m := _mole_person(Vector3(s * 7.0, 0, z), 1.0)
	m.rotation.y = -s * PI * 0.5
	var d := _add_thing("mole", m, s * 7.0, z, 0.6, 0.6, 1.8)
	d["side"] = s
	d["k"] = -1.0
	d["go_at"] = randf_range(18.0, 30.0)
	d["v"] = randf_range(3.5, 5.0)
	d["ph"] = 0.0

# ---------------------------------------------------------------- secret level: the deep
# Paddle into the hole in a big fallen building and you're pulled down into the drowned world
# under the flood: the kingdom of the merpeople (coral, kelp, sunken ruins, light from the
# surface), then the dark trench of the squid people, then up for air - where the seaplane
# finds you. Runs on the tsunami's rules (level stays "tsunami"); a kraken wearing a shell of
# shipwreck junk takes the wave's place behind you.
var deep := false
var deep_pending := false
var deep_built := false
var deep_said := 0
var deep_lamp: OmniLight3D = null
var kraken: Node3D = null
var kraken_arms: Array = []
const DEEP_SEG := 8.0
const DEEP_FLOOR := -6.0

# 0 the merpeople, 1 the squid people's trench, 2 up to the surface
func _deep_zone(d: float) -> int:
	var p := d / LEVEL_LEN
	if p < 0.48:
		return 0
	if p < 0.9:
		return 1
	return 2

func _start_deep() -> void:
	_found("deep")
	state = "deepfall"
	jt = 0.0
	deep_built = false
	vx = 0.0
	boost = 0.0
	_say("INTO THE BUILDING!")
	cap_t = 2.0
	shake = 1.0
	a_hits.append([0.0, 4.0])
	a_thumps.append([0.0, 1.4, 0.0])
	_buzz(300)

func _update_deepfall(dt: float) -> void:
	jt += dt
	shake = maxf(shake - dt, 0.2)
	if not deep_built:
		dist += 4.0 * dt
		black_rect.color = Color(0, 0, 0, clampf(jt / 0.6, 0.0, 1.0))
		if jt >= 0.7:
			_build_deep()
		return
	black_rect.color = Color(0, 0, 0, clampf(1.0 - (jt - 1.0) / 0.8, 0.0, 1.0))
	if jt >= 1.8:
		black_rect.color = Color(0, 0, 0, 0)
		state = "play"
		_say("THE FLOODED TOWER: HOME OF THE MERPEOPLE")
		cap_t = 3.0

func _build_deep() -> void:
	deep_built = true
	_clear_things()
	deep = true
	deep_said = 0
	dist = 0.0
	px = 0.0
	py = 0.0
	vx = 0.0
	chase = 22.0
	boost = 0.0
	brace = false
	whirl_pull = 0.0
	next_z = -45.0
	next_tree_z = 16.0
	tree_i = 0
	# still in the kayak, still on the water - but inside the building now (and out of the rain)
	if is_instance_valid(dust):
		dust.visible = false
	water.visible = true
	wave.visible = false
	clouds.visible = false
	out_of_kayak = false
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	if deep_lamp == null:
		deep_lamp = OmniLight3D.new()
		deep_lamp.light_color = Color(1.0, 0.95, 0.85)
		deep_lamp.light_energy = 0.6
		deep_lamp.omni_range = 14.0
		deep_lamp.position = Vector3(0, 0.2, -1.5)
		cam.add_child(deep_lamp)
	deep_lamp.visible = true
	if kraken == null:
		_build_kraken()
	kraken.visible = true
	kraken.position = Vector3(0, -1.6, -dist + chase + 7.0)
	_build_deep_exit()
	_fill_scenery()

# out through the far side of the building into the open flood again, and the seaplane
func _surface_from_deep() -> void:
	flash = 1.2
	next_tree_z = -dist + 40.0
	_set_level("tsunami")
	chase = 14.0
	_say("YOU'RE OUT!")
	a_hits.append([0.0, 3.0])
	_start_rescue()

func _deep_atmosphere() -> void:
	var p: float = clamp(dist / LEVEL_LEN, 0.0, 1.0)
	var k1 := _smooth((p - 0.45) / 0.07)
	var up := _smooth((p - 0.88) / 0.12)
	# dim office light by the merpeople, near-dark and purple on the squid people's floors,
	# daylight from the broken far wall at the end
	var fc: Color = Color8(118, 126, 128).lerp(Color8(40, 32, 60), k1).lerp(Color8(190, 206, 212), up)
	env.fog_light_color = fc
	# thick enough that the corridor fades out instead of ending, and the sky is all fog
	env.fog_density = lerpf(0.03, 0.012, up)
	env.fog_sky_affect = 1.0
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color8(206, 200, 184).lerp(Color8(120, 96, 170), k1).lerp(Color8(230, 236, 240), up)
	env.ambient_light_energy = lerpf(1.0, 0.85, k1) + flash * 0.9
	sky_mat.sky_horizon_color = fc
	sky_mat.ground_horizon_color = fc
	sky_mat.sky_top_color = fc.lightened(0.2 + 0.3 * up)
	sun.light_color = Color(1.0, 0.95, 0.88)
	sun.light_energy = lerpf(0.2, sun_base(), up) + flash * 1.5

# the kraken swims after you; its arms never stop moving
func _update_deep_fx(dt: float) -> void:
	var tt := Time.get_ticks_msec() * 0.001
	kraken.position = Vector3(sin(tt * 0.6) * 1.5, -1.6 + sin(tt * 1.3) * 0.4, -dist + chase + 7.0)
	for i in kraken_arms.size():
		var arm: Node3D = kraken_arms[i]
		arm.rotation.x = -0.25 + sin(tt * 2.2 + i * 0.8) * 0.35
		arm.rotation.z = sin(tt * 1.7 + i * 1.3) * 0.25
	var uz := _deep_zone(dist)
	if uz > deep_said:
		deep_said = uz
		_say(["", "THE SQUID PEOPLE'S FLOORS", "DAYLIGHT! GET OUT OF THE BUILDING!"][uz])
		cap_t = 2.6

# one 8 m stretch of the flooded building: walls with windows and doors, a ceiling of tiles and
# strip lights, and whatever is floating or living on this floor
const DEEP_HW := 9.0
func _spawn_deep_seg(z: float) -> void:
	tree_i += 1
	var zone := _deep_zone(-z + DEEP_SEG * 0.5)
	var seg := _node(Vector3(0, 0, z - DEEP_SEG * 0.5))
	var L := DEEP_SEG + 0.3
	var hw := DEEP_HW if zone != 2 else 13.0
	var ch := 4.6 if zone == 0 else (4.0 if zone == 1 else 11.0)
	var wall_c: Color = Color8(206, 198, 182) if zone == 0 else (Color8(92, 84, 104) if zone == 1 else Color8(214, 210, 200))
	var wall := _mat(wall_c, "noise", 0.4)
	var trim := _mat(Color8(70, 66, 70), "metal", 1.0)
	var dark := _mat(Color8(18, 16, 20))
	# outside wall (left): a row of windows full of grey daylight; inside wall (right): doors
	_box(Vector3(0.4, ch + 3.0, L), Vector3(-hw - 0.2, ch * 0.5 - 1.5, 0), wall, seg)
	_box(Vector3(0.4, ch + 3.0, L), Vector3(hw + 0.2, ch * 0.5 - 1.5, 0), wall, seg)
	if zone != 1 or tree_i % 3 == 0:
		var pane := _mat(Color8(196, 214, 222), "skin", 1.0, 1.1 if zone != 1 else 0.5)
		_box(Vector3(0.05, 2.0, L * 0.7), Vector3(-hw + 0.02, 2.0, 0), pane, seg)
		_box(Vector3(0.12, 2.2, 0.25), Vector3(-hw + 0.05, 2.0, L * 0.4), trim, seg)
	if tree_i % 2 == 0:
		_box(Vector3(0.06, 2.2, 1.1), Vector3(hw - 0.02, 0.9, randf_range(-2.5, 2.5)), dark, seg)
	# skirting tide-line of grime where the water came up to
	_box(Vector3(0.06, 0.25, L), Vector3(-hw + 0.03, 0.15, 0), _mat(Color8(60, 70, 62)), seg)
	_box(Vector3(0.06, 0.25, L), Vector3(hw - 0.03, 0.15, 0), _mat(Color8(60, 70, 62)), seg)
	if zone != 2:
		# the ceiling: tiles, a strip light (some dead), and cables hanging where tiles fell
		_box(Vector3(hw * 2.0 + 0.8, 0.3, L), Vector3(0, ch + 0.15, 0), _mat(Color8(226, 222, 212) if zone == 0 else Color8(70, 64, 84), "noise", 0.3), seg)
		var lit := randf() < (0.7 if zone == 0 else 0.2)
		for lx in [-4.0, 4.0]:
			_box(Vector3(0.5, 0.06, 2.6), Vector3(lx, ch - 0.03, 0), _mat(Color8(250, 250, 240), "skin", 1.0, 2.2 if lit else 0.0), seg)
		if lit and tree_i % 2 == 0 and not lite:
			var ol := OmniLight3D.new()
			ol.light_color = Color(0.95, 0.98, 1.0)
			ol.light_energy = 1.6
			ol.omni_range = 9.0
			ol.position = Vector3(0, ch - 0.6, 0)
			seg.add_child(ol)
		if randf() < 0.4:
			var gap := randf_range(-6.0, 6.0)
			_box(Vector3(1.2, 0.05, 1.2), Vector3(gap, ch - 0.01, randf_range(-2.0, 2.0)), dark, seg)
			for c in 3:
				var cab := _mi(_cyl(0.02, randf_range(0.8, 2.0), 4), Vector3(gap + randf_range(-0.5, 0.5), ch - 0.8, randf_range(-1.0, 1.0)), dark, seg, false)
				cab.rotation.z = randf_range(-0.3, 0.3)
	else:
		# the atrium: tall, the glass roof smashed open, daylight pouring down
		for k in 2:
			var s := -1.0 if k == 0 else 1.0
			_box(Vector3(0.3, 0.3, L), Vector3(s * hw * 0.5, ch, 0), trim, seg)
		if tree_i % 2 == 0:
			var shaft := _mi(_cyl(2.2, ch + 2.0, 10), Vector3(randf_range(-6.0, 6.0), ch * 0.5, 0), _nofog(Color(1.0, 0.98, 0.9, 0.08)), seg, false)
			shaft.rotation.z = 0.2
			shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# square columns holding the floors up
	if tree_i % 2 == 1:
		for s in [-1.0, 1.0]:
			_box(Vector3(0.8, ch + 2.0, 0.8), Vector3(s * (hw - 1.6), ch * 0.5 - 1.0, 0), wall, seg)
	match zone:
		0:
			# offices: cubicle walls, desks and chairs adrift, paper everywhere; merpeople at home
			var grey := _mat(Color8(120, 126, 134), "noise", 0.6)
			var wood := _mat(Color8(150, 112, 76), "planks", 1.0)
			for k in randi_range(1, 3):
				var s := -1.0 if randf() < 0.5 else 1.0
				var part := _box(Vector3(0.1, 1.3, randf_range(1.5, 3.0)), Vector3(s * randf_range(6.0, hw - 0.8), 0.3, randf_range(-3.0, 3.0)), grey, seg)
				part.rotation = Vector3(randf_range(-0.2, 0.2), randf_range(-0.6, 0.6), randf_range(-0.3, 0.3))
			if randf() < 0.6:
				var s := -1.0 if randf() < 0.5 else 1.0
				var desk := _box(Vector3(1.6, 0.08, 0.8), Vector3(s * randf_range(5.8, hw - 1.0), 0.06, randf_range(-3.0, 3.0)), wood, seg)
				desk.rotation.y = randf() * TAU
			for k in randi_range(2, 5):
				var paper := _box(Vector3(0.21, 0.005, 0.3), Vector3(randf_range(-hw + 1.0, hw - 1.0), 0.04, randf_range(-3.8, 3.8)), _mat(Color8(244, 242, 236), "skin", 1.0), seg)
				paper.rotation.y = randf() * TAU
			if randf() < 0.35:
				var s := -1.0 if randf() < 0.5 else 1.0
				var mp := _merperson(Vector3(s * randf_range(6.2, hw - 1.0), -0.9, randf_range(-3.0, 3.0)), randf_range(0.9, 1.1), seg)
				mp.rotation.y = randf_range(-0.6, 0.6) - s * 0.5
		1:
			# the squid people's floors: lights out, walls slimed with glowing growths and egg clusters
			var glows := [Color8(60, 240, 230), Color8(250, 90, 200), Color8(140, 120, 255)]
			for k in randi_range(3, 6):
				var s := -1.0 if randf() < 0.5 else 1.0
				_mi(_ball(randf_range(0.08, 0.22), 6), Vector3(s * (hw - 0.1), randf_range(0.3, ch - 0.3), randf_range(-3.8, 3.8)), _mat(glows[randi() % glows.size()], "skin", 1.0, 3.0), seg, false)
			if randf() < 0.35:
				var s := -1.0 if randf() < 0.5 else 1.0
				var eggs := Vector3(s * (hw - 0.3), randf_range(1.0, 3.0), randf_range(-3.0, 3.0))
				for e in 7:
					_mi(_ball(randf_range(0.12, 0.2), 6), eggs + Vector3(0, randf_range(-0.4, 0.4), randf_range(-0.4, 0.4)), _mat(Color8(230, 170, 190), "skin", 1.0, 0.6), seg, false)
			if tree_i % 3 == 0 and not lite:
				var gl := OmniLight3D.new()
				gl.light_color = Color(0.6, 0.4, 1.0) if tree_i % 2 == 0 else Color(0.3, 1.0, 0.9)
				gl.light_energy = 2.2
				gl.omni_range = 10.0
				gl.position = Vector3(randf_range(-6.0, 6.0), 1.2, 0)
				seg.add_child(gl)
			if randf() < 0.4:
				var s := -1.0 if randf() < 0.5 else 1.0
				var sp := _squidperson(Vector3(s * randf_range(6.2, hw - 1.0), -1.2, randf_range(-3.0, 3.0)), randf_range(1.0, 1.25), seg)
				sp.rotation.y = randf_range(-0.5, 0.5) - s * 0.5
			if randf() < 0.2:
				# a jammed-open lift door with a black shaft behind it
				_box(Vector3(0.08, 2.4, 1.6), Vector3(hw - 0.04, 1.0, 0), _mat(Color8(150, 150, 156), "metal", 1.0), seg)
				_box(Vector3(0.06, 2.4, 0.7), Vector3(hw - 0.08, 1.0, 0), dark, seg)
		2:
			if randf() < 0.4:
				var s := -1.0 if randf() < 0.5 else 1.0
				var palm_pot := _mi(_cyl(0.5, 0.8, 8), Vector3(s * randf_range(6.0, 11.0), 0.1, 0), _mat(Color8(90, 84, 80), "noise", 1.0), seg)
				palm_pot.rotation.z = randf_range(-0.4, 0.4)
	_add_thing("scenery", seg, 0, z - DEEP_SEG * 0.5, 0)

# the far end: the outside wall blown open, the flood and the daylight beyond
func _build_deep_exit() -> void:
	var z0 := -LEVEL_LEN
	var root := _node(Vector3(0, 0, z0))
	var wall := _mat(Color8(214, 210, 200), "windows", 0.5)
	_box(Vector3(20, 20, 0.6), Vector3(-15.5, 8.0, 0), wall, root)
	_box(Vector3(20, 20, 0.6), Vector3(15.5, 8.0, 0), wall, root)
	_box(Vector3(11.2, 12, 0.6), Vector3(0, 11.5, 0), wall, root)
	for i in 12:
		var a := PI * float(i) / 11.0
		var chunk := _box(Vector3(randf_range(0.6, 1.2), randf_range(0.4, 0.9), 0.7), Vector3(cos(a) * 5.4, 0.3 + sin(a) * 5.2, 0), wall, root)
		chunk.rotation = Vector3(randf_range(-0.4, 0.4), randf_range(-0.4, 0.4), a + randf_range(-0.3, 0.3))
	for k in 6:
		var bar := _mi(_cyl(0.03, randf_range(0.8, 1.6), 4), Vector3(randf_range(-5.0, 5.0), randf_range(4.0, 5.4), 0.2), _mat(Color8(90, 60, 40), "metal", 2.0), root, false)
		bar.rotation = Vector3(randf_range(0.6, 1.4), 0, randf_range(-0.4, 0.4))
	_add_thing("scenery", root, 0, z0, 0, 0.0)

# a merperson: scaly green-teal, a crest of fins over the head, long webbed arms and a fish tail
# in place of legs. Faces +z.
func _merperson(pos: Vector3, sc: float, parent: Node3D = null) -> Node3D:
	var m := Node3D.new()
	m.position = pos
	m.scale = Vector3.ONE * sc
	(parent if parent != null else world).add_child(m)
	var skin := _mat(Color8(64, 124, 110), "noise", 2.0)
	var fin := _mat(Color8(40, 96, 100), "noise", 1.0)
	var dark := _mat(Color8(10, 16, 18), "skin", 1.0, 0.2)
	var torso := _mi(_rock_mesh(0.34), Vector3(0, 0.9, 0), skin, m)
	torso.scale = Vector3(1.0, 1.5, 0.75)
	var head := _mi(_ball(0.22, 8), Vector3(0, 1.45, 0.05), skin, m)
	head.scale = Vector3(0.9, 1.15, 1.0)
	for i in 5:
		var c := _mi(_cone(0.06, 0.38, 4), Vector3(0, 1.64 - i * 0.05, 0.12 - i * 0.09), fin, m, false)
		c.rotation.x = -0.6 - i * 0.2
	for sx in [-1.0, 1.0]:
		_mi(_ball(0.045, 6), Vector3(sx * 0.08, 1.48, 0.22), dark, m, false)
		var arm := _mi(_cyl(0.05, 0.7, 5), Vector3(sx * 0.32, 0.95, 0.12), skin, m)
		arm.rotation = Vector3(-1.0, 0, sx * 0.3)
		_box(Vector3(0.2, 0.02, 0.22), Vector3(sx * 0.38, 0.72, 0.42), fin, m)
		var gill := _mi(_cone(0.05, 0.3, 4), Vector3(sx * 0.2, 1.42, -0.02), fin, m, false)
		gill.rotation.z = -sx * 1.2
	for i in 5:
		var r := 0.27 - i * 0.045
		_mi(_ball(r, 7), Vector3(0, 0.45 - i * 0.24, -0.08 - i * 0.14), skin, m)
	var tail := _box(Vector3(0.8, 0.04, 0.4), Vector3(0, -0.72, -0.82), fin, m)
	tail.rotation.x = 0.5
	var dorsal := _mi(_cone(0.12, 0.5, 4), Vector3(0, 1.0, -0.28), fin, m, false)
	dorsal.rotation.x = -0.8
	return m

# a squid person: pale and spotted red, a bulb of a head crowned with curling tentacles, one huge
# pale-blue eye and one small dark one, and tentacles for arms and legs. Faces +z.
func _squidperson(pos: Vector3, sc: float, parent: Node3D = null) -> Node3D:
	var m := Node3D.new()
	m.position = pos
	m.scale = Vector3.ONE * sc
	(parent if parent != null else world).add_child(m)
	var skin := _mat(Color8(236, 196, 176), "skin", 1.0)
	var red := _mat(Color8(206, 80, 76), "noise", 2.0)
	var white := _mat(Color8(240, 244, 248), "skin", 1.0, 0.4)
	var blue := _mat(Color8(110, 190, 240), "skin", 1.0, 0.8)
	var dark := _mat(Color8(20, 14, 14))
	var body := _mi(_taper(0.14, 0.24, 0.9, 6), Vector3(0, 1.3, 0), skin, m)
	body.scale.z = 0.8
	_mi(_ball(0.2, 7), Vector3(0, 0.85, 0), skin, m)
	var head := _mi(_ball(0.3, 9), Vector3(0, 2.0, 0.02), red, m)
	head.scale = Vector3(1.0, 1.15, 0.95)
	_mi(_ball(0.14, 8), Vector3(0.1, 2.02, 0.24), white, m, false)
	_mi(_ball(0.08, 6), Vector3(0.11, 2.02, 0.33), blue, m, false)
	_mi(_ball(0.04, 6), Vector3(0.11, 2.02, 0.39), dark, m, false)
	_mi(_ball(0.06, 6), Vector3(-0.15, 2.06, 0.22), _mat(Color8(120, 80, 30), "skin", 1.0, 0.3), m, false)
	for i in 4:
		var a := -0.9 + i * 0.6
		_bead_tentacle(m, Vector3(sin(a) * 0.2, 2.25, -0.05), Vector3(sin(a) * 0.6, 1.0, -0.2), Vector3(sin(a) * 0.15, -0.25, 0.05), 6, 0.06, 0.1, red)
	for sx in [-1.0, 1.0]:
		_bead_tentacle(m, Vector3(sx * 0.24, 1.65, 0.0), Vector3(sx * 0.6, -0.5, 0.5), Vector3(0, -0.2, 0.08), 9, 0.07, 0.12, red)
		_bead_tentacle(m, Vector3(sx * 0.12, 0.8, 0.0), Vector3(sx * 0.3, -1.0, 0.05), Vector3(sx * 0.12, -0.02, 0.0), 8, 0.08, 0.11, skin)
	return m

# a chain of shrinking beads that bends a little more at every bead
func _bead_tentacle(parent: Node3D, a: Vector3, dir: Vector3, curl: Vector3, n: int, r0: float, step: float, m: Material) -> void:
	var p := a
	var d := dir.normalized()
	for i in n:
		_mi(_ball(r0 * (1.0 - float(i) / n * 0.7), 6), p, m, parent, false)
		p += d * step
		d = (d + curl).normalized()

# the thing behind you: a huge purple octopus wearing a heap of shipwreck junk like a hermit
# crab's shell, glowing yellow eyes, a round mouth ringed with teeth, eight arms reaching.
# Faces -z, toward you.
func _build_kraken() -> void:
	kraken = _node(Vector3.ZERO)
	kraken_arms.clear()
	var skin := _mat(Color8(118, 66, 118), "noise", 1.0)
	var belly := _mat(Color8(196, 110, 126), "noise", 1.0)
	var glow := _mat(Color8(255, 220, 70), "skin", 1.0, 2.5)
	var dark := _mat(Color8(20, 8, 14))
	var head := _mi(_ball(3.2, 14), Vector3(0, 3.2, 0), skin, kraken)
	head.scale = Vector3(1.1, 1.0, 1.0)
	for sx in [-1.0, 1.0]:
		_mi(_ball(0.5, 10), Vector3(sx * 1.4, 3.8, -2.75), glow, kraken, false)
		_box(Vector3(0.12, 0.6, 0.1), Vector3(sx * 1.4, 3.8, -3.2), dark, kraken)
		var brow := _box(Vector3(1.2, 0.3, 0.6), Vector3(sx * 1.4, 4.4, -2.6), skin, kraken)
		brow.rotation.z = -sx * 0.35
	var mouth := _mi(_ball(1.0, 12), Vector3(0, 2.2, -2.9), dark, kraken, false)
	mouth.scale = Vector3(1.0, 1.0, 0.4)
	for i in 10:
		var a := TAU * float(i) / 10.0
		var tooth := _mi(_cone(0.12, 0.45, 4), Vector3(cos(a) * 0.85, 2.2 + sin(a) * 0.85, -3.15), _mat(Color8(250, 244, 220), "skin", 1.0), kraken, false)
		tooth.rotation.z = a + PI * 0.5
	# the shell of junk: crates, barrels, a ship's lantern, an anchor and a trident
	var wood := _mat(Color8(130, 92, 56), "planks", 1.0)
	var iron := _mat(Color8(80, 84, 90), "metal", 1.0)
	for i in 9:
		var jp := Vector3(randf_range(-2.4, 2.4), randf_range(5.4, 7.2), randf_range(-1.6, 2.2))
		if i % 3 == 0:
			var bar := _mi(_cyl(0.5, 1.1, 8), jp, wood, kraken)
			bar.rotation = Vector3(randf(), randf(), randf())
		else:
			var crate := _box(Vector3.ONE * randf_range(0.8, 1.4), jp, wood, kraken)
			crate.rotation = Vector3(randf_range(-0.6, 0.6), randf(), randf_range(-0.6, 0.6))
	_mi(_ball(0.3, 8), Vector3(1.6, 7.0, -0.6), _mat(Color8(255, 200, 90), "skin", 1.0, 3.0), kraken, false)
	var shaft := _mi(_cyl(0.08, 5.0, 5), Vector3(-1.8, 8.0, 0.4), iron, kraken)
	shaft.rotation.z = 0.35
	for k in 3:
		var prong := _mi(_cone(0.1, 0.7, 4), Vector3(-1.8 - 0.85 + (k - 1) * 0.25, 10.4, 0.4), iron, kraken)
		prong.rotation.z = 0.35
	var anchor := _box(Vector3(0.2, 2.2, 0.2), Vector3(2.2, 6.6, 1.2), iron, kraken)
	anchor.rotation.z = -0.5
	# eight arms: each a pivot under the head with a tapering, curling arm baked into it
	for i in 8:
		var a := -PI * 0.15 + PI * 1.3 * float(i) / 7.0
		var piv := Node3D.new()
		piv.position = Vector3(cos(a) * 2.0, 1.0, -sin(a) * 1.2 - 0.6)
		kraken.add_child(piv)
		kraken_arms.append(piv)
		var out := Vector3(cos(a) * 0.9, -0.15, -1.0).normalized()
		var p := Vector3.ZERO
		var r := 0.55
		for s in 7:
			var nxt := p + out * 1.4
			_along(_taper(r, r * 0.8, 1.45, 6), p, nxt, skin if s % 2 == 0 else belly, piv)
			p = nxt
			r *= 0.8
			out = (out + Vector3(cos(a) * 0.15, 0.12, 0.05)).normalized()
	kraken.visible = false

# the obstacles down here
func _spawn_deep_row(z: float) -> float:
	if -z > LEVEL_LEN - 50.0:
		return 20.0
	var zone := _deep_zone(-z)
	var r := randf()
	var x := randf_range(-LANE_LIMIT + 0.5, LANE_LIMIT - 0.5)
	if health < max_hp() and randf() < 0.1:
		var kit := _node(Vector3(x, 0.5, z))
		_box(Vector3(0.8, 0.8, 0.8), Vector3.ZERO, _mat(Color8(240, 236, 226), "skin", 2.0), kit)
		_box(Vector3(0.84, 0.2, 0.84), Vector3.ZERO, _mat(Color8(210, 44, 40), "skin", 2.0), kit)
		_box(Vector3(0.2, 0.84, 0.84), Vector3.ZERO, _mat(Color8(210, 44, 40), "skin", 2.0), kit)
		_add_thing("medkit", kit, x, z, 0.8)
		return 0.0
	if r < 0.35:
		# someone swims across your path
		var s := -1.0 if randf() < 0.5 else 1.0
		var holder := _node(Vector3(s * 7.0, 0, z))
		if zone == 0:
			_merperson(Vector3(0, -0.9, 0), 1.0, holder)
		else:
			_squidperson(Vector3(0, -1.2, 0), 0.95, holder)
		holder.rotation.y = -s * PI * 0.5
		var d := _add_thing("mole", holder, s * 7.0, z, 0.6, 0.6, 1.8)
		d["side"] = s
		d["k"] = -1.0
		d["go_at"] = randf_range(18.0, 30.0)
		d["v"] = randf_range(3.5, 5.0)
		d["ph"] = 0.0
		d["why"] = "A merperson dragged you under. Steer around them." if zone == 0 else "A squid person wrapped you in its tentacles. Steer around them."
	elif r < 0.62:
		# a fallen air duct sagging across the corridor, cables dangling: duck under it (down)
		var root := _node(Vector3(0, 0, z))
		var duct := _box(Vector3(DEEP_HW * 2.0, 0.6, 0.9), Vector3(0, 1.2, 0), _mat(Color8(170, 174, 180), "metal", 1.0), root)
		duct.rotation.z = randf_range(-0.03, 0.03)
		for i in 8:
			var cab := _mi(_cyl(0.025, randf_range(0.15, 0.35), 4), Vector3(randf_range(-7.0, 7.0), 0.82, randf_range(-0.3, 0.3)), _mat(Color8(30, 28, 30)), root, false)
			cab.rotation.z = randf_range(-0.4, 0.4)
		var d := _add_thing("drip", root, 0, z, DEEP_HW, 0.8, 0.0)
		d["why"] = "A fallen air duct knocked you out of the kayak. Duck under them (down)."
	else:
		# office furniture adrift: a desk on end, a filing cabinet, a vending machine
		var n := _node(Vector3(x, 0, z))
		var kind := randi() % 3
		if kind == 0:
			var desk := _box(Vector3(1.6, 0.8, 0.8), Vector3(0, 0.3, 0), _mat(Color8(150, 112, 76), "planks", 1.0), n)
			desk.rotation = Vector3(randf_range(-0.3, 0.3), randf() * TAU, randf_range(-0.4, 0.4))
		elif kind == 1:
			var cab := _box(Vector3(0.6, 1.4, 0.7), Vector3(0, 0.3, 0), _mat(Color8(130, 136, 140), "metal", 1.0), n)
			cab.rotation = Vector3(randf_range(-0.3, 0.3), randf() * TAU, randf_range(-0.3, 0.3))
		else:
			var vm := _box(Vector3(1.0, 1.9, 0.8), Vector3(0, 0.5, 0), _mat(Color8(200, 50, 46), "metal", 1.0), n)
			vm.rotation = Vector3(randf_range(-0.2, 0.2), randf() * TAU, randf_range(-0.3, 0.3))
			_box(Vector3(0.7, 1.0, 0.05), Vector3(0, 0.3, 0.42), _mat(Color8(220, 240, 255), "skin", 1.0, 1.2), vm)
		var d := _add_thing("rock", n, x, z, 0.75, 0.8, 99.0)
		d["why"] = "You crashed into floating office furniture."
		d["keep"] = true
	return 0.0

func _spawn_car(z: float) -> void:
	var x := randf_range(1.2, 3.8) * (-1.0 if randf() < 0.5 else 1.0)
	var car := _node(Vector3(x, 0, z))
	var paint := _mat(CAR_COLORS[randi() % CAR_COLORS.size()], "metal", 1.0)
	_car_body(car, paint)
	car.rotation.y = randf_range(-0.35, 0.35)
	car.rotation.z = randf_range(-0.05, 0.05)
	var flip := randf()
	if flip < 0.2:
		car.rotation.z = PI          # on its roof
		car.position.y = 1.75
	elif flip < 0.4:
		car.rotation.z = PI * 0.5 * (-1.0 if randf() < 0.5 else 1.0)   # on its side
		car.position.y = 0.95
	var d := _add_thing("car", car, x, z, 1.0, 2.2, 1.6)
	if randf() < 0.5:
		_add_fire(car, d, 1.1, 1.75, 1.4)

func _car_body(car: Node3D, paint: Material) -> void:
	_box(Vector3(1.9, 0.75, 4.2), Vector3(0, 0.65, 0), paint, car)
	_box(Vector3(1.7, 0.62, 2.2), Vector3(0, 1.33, 0.2), _mat(Color8(52, 66, 80), "metal", 1.0), car)
	_box(Vector3(1.72, 0.08, 2.0), Vector3(0, 1.66, 0.2), paint, car)
	for lx in [-0.95, 0.95]:
		for lz in [-1.35, 1.35]:
			var wh := _mi(_cyl(0.34, 0.26, 7), Vector3(lx, 0.34, lz), _mat(Color8(34, 32, 32)), car)
			wh.rotation.z = PI * 0.5
	for lx in [-0.6, 0.6]:
		_box(Vector3(0.3, 0.16, 0.05), Vector3(lx, 0.78, 2.11), _mat(Color8(250, 230, 170), "skin", 1.0, 1.0), car)

# flames low on the deck and higher on the roof, a column of black smoke, a flickering glow
func _add_fire(node: Node3D, d: Dictionary, y_deck: float, y_roof: float, z_front: float) -> void:
	var flames: Array = []
	var fo := _mat(Color8(255, 110, 20), "skin", 1.0, 2.0)
	var fy := _mat(Color8(255, 220, 90), "skin", 1.0, 2.5)
	for k in 4:
		var fp := Vector3(randf_range(-0.6, 0.6), y_deck if k < 2 else y_roof, z_front if k < 2 else randf_range(-0.6, 0.6))
		var f := _mi(_cone(0.42, 1.5, 5), fp + Vector3(0, 0.6, 0), fo, node, false)
		var f2 := _mi(_cone(0.22, 0.9, 5), fp + Vector3(0, 0.35, 0), fy, node, false)
		flames.append([f, fp, randf() * TAU])
		flames.append([f2, fp, randf() * TAU])
	var sm := _mat(PAL[style].SMOKE, "noise", 0.6)
	var smoke: Array = []
	for k in 6:
		var b := _mi(_rock_mesh(0.5), Vector3(0, y_roof + 0.3 + k * 0.9, 0), sm, node, false)
		smoke.append([b, k * 0.9])
	var glow: OmniLight3D = null
	if not lite:
		glow = OmniLight3D.new()
		glow.light_color = Color(1.0, 0.55, 0.2)
		glow.light_energy = 2.0
		glow.omni_range = 7.0
		glow.position = Vector3(0, y_roof, 0.8)
		node.add_child(glow)
	d["flames"] = flames
	d["smoke"] = smoke
	d["glow"] = glow
	d["ft"] = 0.0
	d["y_roof"] = y_roof

# a drifting boat blocking part of the channel; half of them are on fire
# a building on the waterfront ahead that topples across half the channel as you approach.
# It lands as a wall on its side of the water and throws a surge back toward you on that side:
# steer to the open side.
func _spawn_topple(z: float) -> void:
	var tp: Dictionary = TPAL[style]
	var side := -1.0 if randf() < 0.5 else 1.0
	# now and then a really big one: it lands with a hole smashed in it at the waterline,
	# glowing from inside - the secret way down to the merpeople
	var big := not deep and randf() < 0.4
	var h := randf_range(14.0, 16.0) if big else randf_range(11.0, 12.5)
	var w := randf_range(6.0, 7.5)
	var b := _node(Vector3(side * (WALL_X + 1.0), -0.6, z))
	var col: Color = tp.BLD[randi() % tp.BLD.size()]
	_box(Vector3(5.0, h, w), Vector3(0, h * 0.5, 0), _mat(col, "windows", 0.5), b)
	_box(Vector3(5.4, 0.5, w + 0.4), Vector3(0, h + 0.2, 0), _mat(Color8(70, 66, 70)), b)
	var d := _add_thing("topple", b, side * 2.6, z, 2.7, w * 0.5, 1.6)
	d["side"] = side
	d["k"] = -1.0
	d["hh"] = h
	d["surge"] = null
	d["sz"] = 0.0
	d["hole"] = big
	d["hx"] = side * 4.0
	d["col"] = col
	if big:
		_squid_arm(d, b, h, w)

# the reason the big ones fall: a giant squid's arm, so huge it coils right round the tower.
# The coils are part of the building and go down with it; the arm itself rises out of the
# flood behind and is re-laid every frame from there to the coils, dragging it over.
func _squid_arm(d: Dictionary, b: Node3D, h: float, w: float) -> void:
	var side: float = d.side
	var skin := _mat(Color8(168, 66, 92), "noise", 1.0)
	var pale := _mat(Color8(236, 180, 186), "skin", 1.0)
	var hz: float = w * 0.5 + 0.35
	for ry in [h * 0.55, h * 0.7]:
		var cs := [Vector3(-2.85, ry, -hz), Vector3(2.85, ry, -hz), Vector3(2.85, ry + 0.4, hz), Vector3(-2.85, ry + 0.4, hz)]
		for i in 4:
			_along(_taper(0.62, 0.55, (cs[i] - cs[(i + 1) % 4]).length(), 7), cs[i], cs[(i + 1) % 4], skin, b)
			_mi(_ball(0.66, 8), cs[i], skin, b)
		for k in 6:
			_mi(_ball(0.16, 6), Vector3(randf_range(-2.4, 2.4), ry - 0.4, hz + 0.45), pale, b, false)
	# the tip curls up over the roof
	var tip := Vector3(-side * 2.2, h * 0.7, 0)
	var dir := Vector3(0, 1, 0)
	for i in 7:
		_mi(_ball(0.5 - i * 0.055, 7), tip, skin, b)
		tip += dir * 0.6
		dir = (dir + Vector3(side * 0.35, -0.05, 0)).normalized()
	# the arm: rising out of the water well behind the building on its own side
	var holder := _node(Vector3.ZERO)
	var segs: Array = []
	for i in 10:
		var r0: float = lerpf(1.9, 0.75, float(i) / 10.0)
		var mi := _mi(_taper(r0, r0 * 0.92, 1.0, 8), Vector3.ZERO, skin if i % 2 == 0 else pale, holder)
		segs.append(mi)
	d["arm_segs"] = segs
	d["arm_anchor"] = Vector3(side * 26.0, -2.0, d.z - 6.0)
	d["arm_attach"] = Vector3(side * 2.9, h * 0.62, 0)
	_add_thing("scenery", holder, 0, d.z, 0, d.len)     # same length as the building, so they're removed together
	_squid_arm_update(d)

func _squid_arm_update(d: Dictionary) -> void:
	var a: Vector3 = d.arm_anchor
	var bpt: Vector3 = (d.n as Node3D).global_transform * (d.arm_attach as Vector3)
	var c: Vector3 = (a + bpt) * 0.5 + Vector3(0, 9.0, 0)
	var segs: Array = d.arm_segs
	var n := segs.size()
	for i in n:
		var t0 := float(i) / n
		var t1 := float(i + 1) / n
		var p0: Vector3 = a.lerp(c, t0).lerp(c.lerp(bpt, t0), t0)
		var p1: Vector3 = a.lerp(c, t1).lerp(c.lerp(bpt, t1), t1)
		if not is_instance_valid(segs[i]):     # before the typed variable: assigning a freed node to it is an error
			return
		var mi: MeshInstance3D = segs[i]
		var seg_d := p1 - p0
		mi.look_at_from_position((p0 + p1) * 0.5, p1, Vector3.RIGHT if absf(seg_d.normalized().y) > 0.99 else Vector3.UP)
		mi.rotate_object_local(Vector3.RIGHT, -PI * 0.5)
		mi.scale = Vector3(1.0, seg_d.length() * 1.08, 1.0)

# the smashed opening in a big fallen building's face, right at the waterline, lit teal from
# somewhere far below. Paddle into it.
func _topple_hole(d: Dictionary) -> void:
	var hn := _node(Vector3(d.hx, 0, d.z + d.len + 0.08))
	_box(Vector3(2.8, 1.7, 0.2), Vector3(0, 0.55, 0), _mat(Color8(6, 16, 20)), hn)
	_box(Vector3(2.2, 1.2, 0.05), Vector3(0, 0.45, 0.06), _mat(Color8(40, 220, 210), "skin", 1.0, 1.6), hn)
	# broken concrete and bent rebar round the rim
	var rim := _mat(d.col, "windows", 0.5)
	for i in 9:
		var a := TAU * float(i) / 9.0
		var chunk := _box(Vector3(randf_range(0.5, 0.9), randf_range(0.3, 0.6), 0.4), Vector3(cos(a) * 1.5, 0.55 + sin(a) * 0.95, 0.1), rim, hn)
		chunk.rotation = Vector3(randf_range(-0.4, 0.4), randf_range(-0.4, 0.4), a + randf_range(-0.3, 0.3))
	if not lite:
		var gl := OmniLight3D.new()
		gl.light_color = Color(0.3, 1.0, 0.95)
		gl.light_energy = 3.0
		gl.omni_range = 7.0
		gl.position = Vector3(0, 0.6, 1.2)
		hn.add_child(gl)
	_add_thing("scenery", hn, d.hx, d.z + d.len, 0)

func _update_topple(d: Dictionary, dt: float, pz: float) -> void:
	var n: Node3D = d.n
	var side: float = d.side
	var tp: Dictionary = TPAL[style]
	if d.has("arm_segs") and d.k < 1.0:
		_squid_arm_update(d)
	if d.k < 0.0:
		# starts going when you're ~40 m away, so you see the whole fall
		if d.z > pz - 40.0:
			d.k = 0.0
			if d.hole:
				_say("A GIANT SQUID!")
				cap_t = 2.0
			a_thumps.append([0.0, 1.0, 0.0])
			a_hits.append([0.0, 2.0])
			_burst(n.position + Vector3(-side * 1.0, 2.0, 0), 12, Color8(150, 142, 136))
		return
	if d.k < 1.0:
		d.k = min(1.0, d.k + dt / 1.5)
		n.rotation.z = side * (PI * 0.5) * d.k * d.k
		if d.k >= 1.0:
			# impact: a wall of spray and a surge rolling back toward you on that side
			var hitp := Vector3(side * 3.0, 0.5, d.z)
			_burst(hitp, 34, tp.FOAM)
			_burst(hitp + Vector3(0, 2.0, 0), 14, Color8(150, 142, 136))
			shake = max(shake, 1.0)
			flash = max(flash, 0.25)
			a_hits.append([0.0, 6.0])
			a_thumps.append([0.0, 1.6, 0.0])
			_buzz(300)
			if d.hole:
				_squid_arm_update(d)
				_topple_hole(d)
				_say("THROUGH THE HOLE, OR AROUND?")
				cap_t = 2.4
				return
			var s := _node(Vector3(side * 2.6, 0, d.z + d.len))
			_box(Vector3(5.6, 1.4, 1.6), Vector3(0, 0.6, 0), _mat(tp.SEA2, "water", 0.08, 0.25), s)
			_box(Vector3(5.8, 0.6, 1.0), Vector3(0, 1.4, -0.2), _mat(tp.FOAM, "noise", 0.3, 0.3), s)
			for i in 4:
				var c := _mi(_rock_mesh(0.7), Vector3(-2.2 + i * 1.5, 1.6, -0.2), _mat(tp.FOAM, "noise", 0.3, 0.3), s)
				c.scale = Vector3(1.3, 0.7, 1.0)
			d.surge = s
			d.sz = d.z + d.len
		return
	# the surge rolls toward you along its half of the channel and dies out after ~30 m
	if d.surge != null and is_instance_valid(d.surge):
		d.sz += 15.0 * dt
		var s2: Node3D = d.surge
		s2.position.z = d.sz
		var life: float = clamp(1.0 - (d.sz - d.z) / 30.0, 0.0, 1.0)
		s2.scale = Vector3(1.0, max(0.05, life), 1.0)
		# the surge's visible edge stops just short of the centre line
		if not d.done and abs(d.sz - pz) < 1.2 and px * side > -0.6:
			d.done = true
			_hit(1, "The wave from a falling building swamped you. Steer to the open side.")
			_burst(Vector3(px, 0.6, pz - 1.0), 18, tp.FOAM)
			vx = -side * 7.0
		if life <= 0.0:
			s2.queue_free()
			d.surge = null

func _spawn_boat(z: float) -> void:
	var tp: Dictionary = TPAL[style]
	var x := randf_range(1.0, 3.8) * (-1.0 if randf() < 0.5 else 1.0)
	var boat := _node(Vector3(x, 0, z))
	var paint := _mat(CAR_COLORS[randi() % CAR_COLORS.size()], "metal", 1.0)
	var white := _mat(Color8(242, 240, 232), "metal", 1.0)
	_box(Vector3(2.2, 0.9, 5.0), Vector3(0, 0.35, 0.3), paint, boat)
	var nose := _mi(_cone(1.1, 1.9, 5), Vector3(0, 0.35, -3.1), paint, boat)
	nose.rotation.x = -PI * 0.5
	nose.scale = Vector3(1.0, 1.0, 0.8)
	_box(Vector3(2.0, 0.25, 4.6), Vector3(0, 0.9, 0.4), white, boat)
	_box(Vector3(1.5, 1.0, 1.7), Vector3(0, 1.5, 0.6), white, boat)
	_box(Vector3(1.52, 0.4, 1.3), Vector3(0, 1.6, 0.5), _mat(Color8(50, 64, 80), "metal", 1.0), boat)
	_box(Vector3(0.08, 2.6, 0.08), Vector3(0, 2.8, -0.6), _mat(Color8(60, 56, 60), "metal", 2.0), boat)
	boat.rotation.y = randf_range(-0.4, 0.4)
	boat.rotation.z = randf_range(-0.18, 0.18)
	var d := _add_thing("boat", boat, x, z, 1.1, 2.6, 1.6)
	if randf() < 0.5:
		_add_fire(boat, d, 1.05, 2.1, 1.2)

# whirlpool: a raised foaming rim, a bowl that darkens to a black eye, spiral foam arms and
# spray that circle it. It pulls you in and slows you; reach the eye and it drags you under.
const WHIRL_EYE := 0.9
func _whirl_y(r: float, R: float) -> float:
	return 0.34 + 0.3 * pow(r / R, 1.6)

func _spawn_whirl(z: float) -> float:
	var tp: Dictionary = TPAL[style]
	var R := randf_range(2.4, 3.6)
	var x := randf_range(-3.6, 3.6)
	var w := _node(Vector3(x, 0, z))
	var spin := Node3D.new()
	w.add_child(spin)
	# the bowl: bands from sea-green at the rim to black at the eye, visible from both sides
	var cols: Array = [tp.SEA2, tp.SEA, Color8(16, 44, 58), Color8(8, 20, 28), Color8(2, 5, 8)]
	var segs := 20
	for band in 5:
		var r0: float = R * (1.0 - band / 5.0)
		var r1: float = R * (1.0 - (band + 1) / 5.0)
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_normal(Vector3.UP)
		for i in segs:
			var a0 := i * TAU / segs
			var a1 := (i + 1) * TAU / segs
			# twist each band a little so the bowl reads as a spiral
			var tw0 := band * 0.35
			var tw1 := (band + 1) * 0.35
			var q := [Vector3(cos(a0 + tw0) * r0, _whirl_y(r0, R), sin(a0 + tw0) * r0), Vector3(cos(a1 + tw0) * r0, _whirl_y(r0, R), sin(a1 + tw0) * r0),
				Vector3(cos(a1 + tw1) * r1, _whirl_y(r1, R), sin(a1 + tw1) * r1), Vector3(cos(a0 + tw1) * r1, _whirl_y(r1, R), sin(a0 + tw1) * r1)]
			for tri in [[0, 1, 2], [0, 2, 3], [0, 2, 1], [0, 3, 2]]:
				for j in tri:
					st.add_vertex(q[j])
		_mi(st.commit(), Vector3.ZERO, _mat(cols[band], "water", 0.2), spin, false)
	# a churning foam rim, raised above the sea around it
	var tor := TorusMesh.new()
	tor.inner_radius = R * 0.92
	tor.outer_radius = R * 1.12
	tor.rings = 24
	tor.ring_segments = 6
	var rim := _mi(tor, Vector3(0, 0.55, 0), _mat((tp.SEA2 as Color).lerp(tp.FOAM, 0.75), "noise", 0.4, 0.2), w, false)
	rim.scale = Vector3(1, 0.28, 1)
	# spiral foam arms sweeping into the eye
	var foam := _mat(tp.FOAM, "noise", 0.4, 0.3)
	var streak := _mat((tp.SEA2 as Color).lerp(tp.FOAM, 0.55), "noise", 0.4, 0.15)
	for arm in 5:
		for j in 14:
			var t := j / 14.0
			var r := R * (0.95 - 0.82 * t)
			var ang := arm * TAU / 5.0 + t * 3.6
			var bit := _box(Vector3(0.09 * (1.0 - 0.5 * t) + 0.03, 0.03, 0.42 * (1.0 - 0.5 * t) + 0.12), Vector3(cos(ang) * r, _whirl_y(r, R) + 0.025, sin(ang) * r), streak, spin)
			bit.rotation.y = -ang
	# the black eye
	var eye := _cyl(WHIRL_EYE * 0.6, 0.02, 12)
	_mi(eye, Vector3(0, 0.33, 0), _mat(Color8(0, 0, 0)), spin, false)
	# spray circling the rim
	var spray := CPUParticles3D.new()
	spray.amount = 10 if lite else 24
	spray.lifetime = 1.0
	spray.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	spray.emission_ring_axis = Vector3.UP
	spray.emission_ring_radius = R
	spray.emission_ring_inner_radius = R * 0.85
	spray.emission_ring_height = 0.1
	spray.direction = Vector3(0, 1, 0)
	spray.spread = 25.0
	spray.initial_velocity_min = 1.0
	spray.initial_velocity_max = 2.5
	spray.gravity = Vector3(0, -6, 0)
	spray.tangential_accel_min = 6.0
	spray.tangential_accel_max = 9.0
	var sb := BoxMesh.new()
	sb.size = Vector3(0.12, 0.12, 0.12)
	sb.material = foam
	spray.mesh = sb
	spray.position.y = 0.6
	w.add_child(spray)
	var d := _add_thing("whirl", w, x, z, R, R, 0.0)
	d["spin"] = spin
	return R * 2.0

# dragged into a whirlpool: spun round and pulled under, then game over
var suck_x := 0.0
var suck_z := 0.0
var suck_a := 0.0
func _start_sucked(wx: float, wz: float) -> void:
	state = "sucked"
	jt = 0.0
	suck_x = wx
	suck_z = wz
	suck_a = cam.rotation.y
	shake = 1.0
	a_hits.append([0.0, 4.0])
	a_thumps.append([0.0, 1.6, 0.0])
	_buzz(600)
	_say("PULLED UNDER")

func _update_sucked(dt: float) -> void:
	jt += dt
	var k: float = clamp(jt / 1.6, 0.0, 1.0)
	px = lerp(px, suck_x, min(1.0, dt * 4.0))
	dist = lerp(dist, -suck_z, min(1.0, dt * 4.0))
	suck_a += dt * (4.0 + 10.0 * k)
	shake = 0.8
	if jt > 0.4 and fmod(jt, 0.3) < dt:
		_burst(Vector3(px, 0.6, -dist), 8, TPAL[style].FOAM)
	if jt >= 1.9:
		_end(false, "The whirlpool dragged you under.")

func _sucked_cam() -> void:
	var k: float = clamp(jt / 1.6, 0.0, 1.0)
	cam.rotation.y = suck_a
	cam.rotation.z = 0.5 * k
	cam.rotation.x = deg_to_rad(-20.0 - 45.0 * k)
	cam.position.y = 1.0 - 1.4 * k * k
	flash_rect.color = Color(0.0, 0.05, 0.08, clamp((jt - 1.0) / 0.8, 0.0, 1.0))

# lightning: a dark patch spreads on the water, then a bolt comes down with a flash and thunder
func _spawn_strike() -> void:
	var x: float = clamp(px + randf_range(-3.0, 3.0), -LANE_LIMIT + 0.3, LANE_LIMIT - 0.3)
	var z := -dist - (10.0 + 6.0 * dist / LEVEL_LEN) * 1.1 - randf_range(10.0, 20.0)
	var disc := CylinderMesh.new()
	disc.top_radius = 1.8
	disc.bottom_radius = 1.8
	disc.height = 0.02
	disc.radial_segments = 10
	var mk := _mi(disc, Vector3(x, 0.33, z), _unshaded(Color(0.78, 0.5, 1.0, 0.6)), null, false)
	mk.scale = Vector3(0.2, 1, 0.2)
	var d := _add_thing("strike", mk, x, z, 1.7)
	d["y"] = 1.1
	a_thumps.append([0.0, 0.5, 0.0])

func _bolt(x: float, z: float) -> void:
	var tp: Dictionary = TPAL[style]
	var b := _node(Vector3(x, 0, z))
	var geo := Node3D.new()
	b.add_child(geo)
	var core := _mat(Color8(232, 196, 255), "skin", 1.0, 6.0)
	var halo := _mat(Color8(160, 80, 255), "skin", 1.0, 3.0)
	var cur := Vector3(randf_range(-5.0, 5.0), 60.0, randf_range(-5.0, 5.0))
	var branches := 0
	while cur.y > 0.2:
		var nxt := Vector3(cur.x + randf_range(-1.8, 1.8), max(0.0, cur.y - randf_range(4.0, 7.0)), cur.z + randf_range(-1.8, 1.8))
		if nxt.y < 6.0:
			nxt = Vector3(0, 0, 0)
		_bolt_seg(geo, cur, nxt, 0.34, core)
		_bolt_seg(geo, cur, nxt, 0.9, halo)
		if branches < 2 and cur.y < 40.0 and randf() < 0.45:
			branches += 1
			var tip := cur + Vector3(randf_range(-7.0, 7.0), -randf_range(6.0, 12.0), randf_range(-7.0, 7.0))
			_bolt_seg(geo, cur, tip, 0.22, core)
			_bolt_seg(geo, cur, tip, 0.6, halo)
		cur = nxt
	if not lite:
		var l := OmniLight3D.new()
		l.light_color = Color(0.75, 0.45, 1.0)
		l.light_energy = 18.0
		l.omni_range = 40.0
		l.position = Vector3(0, 8, 0)
		geo.add_child(l)
	# the strike throws up a column of water and a ring of foam spreads out from it
	var col := Node3D.new()
	b.add_child(col)
	_mi(_taper(0.8, 0.3, 4.5, 7), Vector3(0, 2.25, 0), _mat(tp.FOAM, "noise", 0.3, 0.8), col, false)
	for i in 5:
		var ang := i / 5.0 * TAU
		var jet := _mi(_taper(0.25, 0.0, 2.6, 4), Vector3(cos(ang) * 0.8, 3.4, sin(ang) * 0.8), _mat(tp.FOAM, "noise", 0.3, 0.8), col, false)
		jet.rotation = Vector3(sin(ang) * 0.5, 0, -cos(ang) * 0.5)
	col.scale = Vector3(1, 0.01, 1)
	var tor := TorusMesh.new()
	tor.inner_radius = 0.72
	tor.outer_radius = 1.0
	tor.rings = 16
	tor.ring_segments = 6
	var ring := _mi(tor, Vector3(0, 0.36, 0), _mat(tp.FOAM, "noise", 0.3, 0.5), b, false)
	ring.scale = Vector3(0.5, 0.25, 0.5)
	var d := _add_thing("bolt", b, x, z, 0)
	d["age"] = 0.0
	d["geo"] = geo
	d["col"] = col
	d["ring"] = ring

func _bolt_seg(parent: Node3D, a: Vector3, b: Vector3, w: float, m: Material) -> void:
	var L := a.distance_to(b)
	if L < 0.01:
		return
	var seg := _box(Vector3(w, L, w), (a + b) * 0.5, m, parent)
	var gt := parent.global_transform
	seg.look_at_from_position(gt * ((a + b) * 0.5), gt * b, Vector3.RIGHT if absf((b - a).normalized().y) > 0.99 else Vector3.UP)
	seg.rotate_object_local(Vector3.RIGHT, PI * 0.5)

# a tremor jolts the ground: shake, sideways drag, looser footing, and fresh cracks
# bursting open around you (the first one right at your feet)
func _start_tremor(mag: float, dir: float, dur: float) -> void:
	tr_t = 0.0
	tr_dur = dur
	tr_dir = dir
	tr_mag = mag
	_buzz(int(dur * 1000.0), clamp(mag, 0.3, 1.0))
	a_thumps.append([0.0, 0.9 * mag, 0.0])
	for i in int(round(3.0 + mag * 3.0)):
		if i == 0:
			_spawn_crack(px + randf_range(-0.8, 0.8), -dist - randf_range(1.6, 3.4))
		else:
			_spawn_crack(randf_range(-4.5, 4.5), -dist - randf_range(3.0, 22.0))

# branching crack pattern: 5-7 forks of three tapering segments, grows in over 0.25 s
func _spawn_crack(x: float, z: float, quiet: bool = false) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	var ol := SurfaceTool.new()
	ol.begin(Mesh.PRIMITIVE_TRIANGLES)
	ol.set_normal(Vector3.UP)
	var y := 0.1
	for b in randi_range(5, 7):
		var ang := randf() * TAU
		var p0 := Vector2.ZERO
		var w0 := 0.08
		for k in 3:
			ang += randf_range(-0.6, 0.6)
			var p1 := p0 + Vector2(cos(ang), sin(ang) * 1.6) * randf_range(0.5, 1.5) * (1.0 - k * 0.2)
			var w1 := w0 * 0.6
			var nrm := (p1 - p0).orthogonal().normalized()
			var q := [Vector3(p0.x + nrm.x * w0, y, p0.y + nrm.y * w0), Vector3(p0.x - nrm.x * w0, y, p0.y - nrm.y * w0),
				Vector3(p1.x + nrm.x * w1, y, p1.y + nrm.y * w1), Vector3(p1.x - nrm.x * w1, y, p1.y - nrm.y * w1)]
			for tri in [[0, 2, 3], [0, 3, 1], [0, 3, 2], [0, 1, 3]]:
				for j in tri:
					st.add_vertex(q[j])
			# same strip, twice as wide and a hair lower: the black rim around the glow
			var o0 := w0 * 2.0 + 0.03
			var o1 := w1 * 2.0 + 0.03
			var oq := [Vector3(p0.x + nrm.x * o0, y - 0.01, p0.y + nrm.y * o0), Vector3(p0.x - nrm.x * o0, y - 0.01, p0.y - nrm.y * o0),
				Vector3(p1.x + nrm.x * o1, y - 0.01, p1.y + nrm.y * o1), Vector3(p1.x - nrm.x * o1, y - 0.01, p1.y - nrm.y * o1)]
			for tri in [[0, 2, 3], [0, 3, 1], [0, 3, 2], [0, 1, 3]]:
				for j in tri:
					ol.add_vertex(oq[j])
			p0 = p1
			w0 = w1
	var node := _node(Vector3(x, 0, z))
	_mi(ol.commit(), Vector3.ZERO, _mat(Color8(10, 8, 7), "skin"), node, false)
	_mi(st.commit(), Vector3.ZERO, _lava_mat(Color8(130, 26, 8), 1.0), node, false)
	node.scale = Vector3(0.05, 1, 0.05)
	var d := _add_thing("crack", node, x, z, 0)
	d["age"] = 0.0
	if quiet:
		d.age = 1.0
		node.scale = Vector3.ONE
	else:
		_burst(Vector3(x, 0.2, z), 6, DIRT)

# mudslide: mud pours down one canyon wall ahead, then a wave of it surges across the road.
# Get past before it reaches your side, or dodge to the other side. It settles into a mound
# you have to jump.
const MUD_WARN := 1.8
const MUD_SPEED := 4.8
const MUD_TOP := 26.0

# where the slope (or, in the flooded city, the building face) is at height h
func _mud_x(h: float) -> float:
	return _wall_x(h) if level == "quake" else WALL_X

func _spawn_mudslide() -> void:
	var side := -1.0 if randf() < 0.5 else 1.0
	var L := randf_range(8.0, 12.0)
	var run_speed := 11.0 + 7.0 * dist / LEVEL_LEN
	var zc := -dist - run_speed * 2.9 - randf_range(4.0, 8.0)
	var ms := _node(Vector3(0, 0, zc))
	var tp: Dictionary = TPAL[style]
	var mud: ShaderMaterial = _mat(Color8(108, 76, 50), "dirt", 0.6) if level == "quake" else _mat(tp.SEA2, "noise", 0.4)
	var wet: ShaderMaterial = _mat(Color8(78, 55, 38), "dirt", 0.6) if level == "quake" else _mat(tp.FOAM, "noise", 0.4)
	var quake := level == "quake"
	var lump := SphereMesh.new()
	lump.radius = 1.05
	lump.height = 1.8
	lump.radial_segments = 6
	lump.rings = 3
	# the scar: a dark wet streak that spreads down the slope during the warning, with lighter
	# torn edges. It hangs from a pivot at the top so it grows downhill.
	var top_h := MUD_TOP
	var top := Vector3(side * (_mud_x(top_h) - 0.6), top_h, 0)
	var foot := Vector3(side * (WALL_X - 0.3), 0.3, 0)
	var slope_len := top.distance_to(foot)
	var chute := Node3D.new()
	ms.add_child(chute)
	chute.position = top
	chute.rotation.z = -side * atan2(absf(top.x - foot.x), top.y - foot.y) if quake else 0.0
	_box(Vector3(1.2, slope_len, L * 0.8), Vector3(0, -slope_len * 0.5, 0), wet, chute)
	chute.scale.y = 0.01
	var edges: Array = []
	for e in [-1.0, 1.0]:
		var ed := Node3D.new()
		ms.add_child(ed)
		ed.position = top + Vector3(-side * 0.1, 0, e * L * 0.42)
		ed.rotation.z = chute.rotation.z
		_box(Vector3(1.0, slope_len, 0.5), Vector3(0, -slope_len * 0.5, 0), _mat(Color8(150, 112, 70), "dirt", 1.0) if quake else wet, ed)
		ed.scale.y = 0.01
		edges.append(ed)
	# mud pouring down the scar: lumps sliding from the top to the foot, over and over
	var pour: Array = []
	for i in (10 if quake else 0):
		var m := _mi(lump, Vector3.ZERO, wet if i % 2 else mud, ms)
		m.scale = Vector3(randf_range(0.7, 1.1), randf_range(0.5, 0.8), randf_range(0.8, 1.4))
		m.visible = false
		pour.append([m, randf(), randf_range(-L * 0.35, L * 0.35)])
	var body := _box(Vector3(1, 1.1, L), Vector3(side * WALL_X, 0.55, 0), mud, ms)
	body.scale.x = 0.01
	# boulders and torn-out trees tumbling down the scar ahead of the flow
	var tumble: Array = []
	for i in (7 if quake else 4):
		var tm: MeshInstance3D
		var tr := randf_range(0.45, 0.9)
		if quake and i % 3 == 2:
			tm = _mi(_taper(0.42, 0.15, randf_range(3.0, 5.0), 5), Vector3.ZERO, _mat(TRUNK, "bark", 1.5), ms)
		else:
			tm = _mi(_rock_mesh(tr), Vector3.ZERO, _mat(ROCK, "noise", 1.2) if quake else wet, ms)
		tm.visible = false
		tumble.append([tm, randf_range(0.15, MUD_WARN + 1.2), randf_range(-L * 0.4, L * 0.4), randf_range(MUD_TOP - 6.0, MUD_TOP), 0.0, randf_range(2.0, 5.0)])
	# dust cloud boiling over the front
	var puff := SphereMesh.new()
	puff.radius = 1.0
	puff.height = 1.8
	puff.radial_segments = 10
	puff.rings = 6
	var puff_m := _unshaded(Color(0.84, 0.72, 0.54, 0.65)) if quake else _unshaded(Color(0.93, 0.96, 0.97, 0.65))
	var cloud: Array = []
	for i in 14:
		var c := _mi(puff, Vector3.ZERO, puff_m, ms, false)
		c.visible = false
		cloud.append([c, randf_range(-L * 0.48, L * 0.48), randf_range(0.7, 1.5), randf_range(0.0, TAU), randf_range(1.2, 2.4)])
	# the front: a bank of big lumps that rides the leading edge
	var lumps: Array = []
	for i in 6:
		var m := _mi(lump, Vector3(side * WALL_X, 0.9, -L * 0.5 + (i + 0.5) * L / 6.0), wet if i % 2 else mud, ms)
		m.scale = Vector3.ONE * randf_range(0.8, 1.3)
		lumps.append(m)
	# lumpy surface and debris riding in the flow, spread across the covered width
	var ride: Array = []
	for i in 22:
		var m := _mi(lump, Vector3.ZERO, wet if i % 3 == 0 else mud, ms)
		m.scale = Vector3(randf_range(0.9, 1.6), randf_range(0.5, 0.9), randf_range(0.9, 1.6))
		ride.append([m, randf_range(0.1, 0.95), randf_range(-L * 0.45, L * 0.45), randf_range(0.7, 1.2)])
	for i in 4:
		var m: MeshInstance3D
		if i % 2 == 0:
			m = _mi(_cyl(0.18, randf_range(1.5, 2.6), 5), Vector3.ZERO, _mat(TRUNK, "bark", 1.5), ms)
			m.rotation = Vector3(randf_range(1.2, 1.9), randf() * TAU, 0)
		else:
			m = _mi(_rock_mesh(randf_range(0.35, 0.55)), Vector3.ZERO, _mat(ROCK, "noise", 1.2) if quake else wet, ms)
		ride.append([m, randf_range(0.15, 0.9), randf_range(-L * 0.4, L * 0.4), 1.0])
	# mud spraying off the front
	var spray := CPUParticles3D.new()
	spray.amount = 40
	spray.lifetime = 0.8
	spray.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	spray.emission_box_extents = Vector3(0.3, 0.3, L * 0.5)
	spray.direction = Vector3(-side, 1.2, 0)
	spray.spread = 35.0
	spray.initial_velocity_min = 2.0
	spray.initial_velocity_max = 5.0
	spray.gravity = Vector3(0, -14, 0)
	var sb := BoxMesh.new()
	sb.size = Vector3(0.16, 0.16, 0.16)
	sb.material = wet
	spray.mesh = sb
	spray.emitting = false
	ms.add_child(spray)
	var d := _add_thing("mudslide", ms, 0, zc, 0, L, 1.1)
	d["ride"] = ride
	d["spray"] = spray
	d["side"] = side
	d["front"] = side * WALL_X
	d["age"] = 0.0
	d["body"] = body
	d["chute"] = chute
	d["lumps"] = lumps
	d["edges"] = edges
	d["tumble"] = tumble
	d["cloud"] = cloud
	d["pour"] = pour
	d["go"] = false
	shake = max(shake, 0.7)
	_buzz(300)
	_burst(Vector3(side * (_mud_x(MUD_TOP) - 0.5), MUD_TOP, zc), 14, DIRT)
	a_hits.append([0.0, 2.5])

func _update_mudslide(d: Dictionary, dt: float, pz: float) -> void:
	d.age += dt
	var side: float = d.side
	var sc: float = clamp(d.age / MUD_WARN, 0.01, 1.0)
	d.chute.scale.y = sc
	for ed in d.edges:
		ed.scale.y = sc
	# mud sliding down the scar behind its growing tip, and pouring on while the flow runs
	for pr in d.pour:
		var pm: MeshInstance3D = pr[0]
		pr[1] = fmod(pr[1] + dt * 0.7, 1.0)
		var hh: float = MUD_TOP * (1.0 - pr[1])
		pm.visible = d.age > 0.3 and hh > MUD_TOP * (1.0 - sc) - 0.5 and d.age < MUD_WARN + 5.0
		pm.position = Vector3(side * (_mud_x(hh) - 0.9), hh + 0.4, pr[2])
		pm.rotation.z += dt * 5.0 * side
	if d.age > MUD_WARN:
		if not d.go:
			d.go = true
			d.spray.emitting = true
			shake = 1.0
			_buzz(400)
		d.front = clamp(d.front - side * MUD_SPEED * dt, -WALL_X, WALL_X)
	var front: float = d.front
	var width := absf(side * WALL_X - front)
	d.body.scale.x = max(width, 0.01)
	d.body.position.x = (side * WALL_X + front) * 0.5
	var wall_x := side * WALL_X
	# tumbling debris: drops down the scar, bounces at the foot, then rides the front
	for tb in d.tumble:
		var tm: MeshInstance3D = tb[0]
		if d.age < tb[1]:
			continue
		if not tm.visible:
			tm.visible = true
			tm.position = Vector3(side * (_mud_x(tb[3]) - 0.8), tb[3], tb[2])
		if tm.position.y > 0.7:
			tb[4] -= 22.0 * dt
			tm.position.y = max(0.7, tm.position.y + tb[4] * dt)
			# bounce and roll down the slope rather than dropping straight
			tm.position.x = side * (_mud_x(maxf(tm.position.y - 0.7, 0.0)) - 0.8)
			tm.rotation.x += dt * tb[5]
			tm.rotation.z += dt * tb[5] * 0.6 * side
			if tm.position.y <= 0.7:
				_burst(Vector3(tm.position.x, 0.5, d.z + tb[2]), 6, DIRT)
				a_hits.append([0.0, 1.2])
		elif d.go:
			tm.position.x = lerp(tm.position.x, front + side * 0.5, min(1.0, dt * 4.0))
			tm.rotation.z += dt * 3.0 * side
	for c in d.cloud:
		var cm: MeshInstance3D = c[0]
		cm.visible = d.go and width > 0.8
		if cm.visible:
			c[3] += dt * 1.6
			var r: float = c[2] * (0.9 + 0.15 * sin(c[3] * 2.0))
			cm.position = Vector3(front + side * (0.6 + 0.6 * sin(c[3])), c[2] + 1.1 + 0.4 * sin(c[3] * 1.3), c[1])
			cm.scale = Vector3.ONE * r
	for r in d.ride:
		var m: MeshInstance3D = r[0]
		m.position = Vector3(lerp(wall_x, front, r[1]), r[3] + sin(d.age * 3.0 + r[2]) * 0.06, r[2])
		m.visible = width > 0.6
		if r[3] >= 1.0:
			m.rotation.y += dt * 1.5
	d.spray.position = Vector3(front, 0.9, 0)
	if absf(front + side * WALL_X) < 0.05:
		d.spray.emitting = false
	for i in d.lumps.size():
		var m: MeshInstance3D = d.lumps[i]
		m.position.x = front + side * 0.3
		m.position.y = 0.9 + sin(d.age * 6.0 + i * 1.3) * 0.18
		m.rotation.z += dt * 4.0 * side
	if not d.done and abs(d.z - pz) < d.len * 0.5 and py < d.h:
		var covered := px + 0.3 > front if side > 0 else px - 0.3 < front
		if covered:
			d.done = true
			if level == "quake":
				_hit(1, "The mudslide swept you off your feet.")
				_burst(Vector3(px, 0.6, pz - 1.0), 18, Color8(90, 64, 44))
			else:
				_burst(Vector3(px, 0.6, pz - 1.0), 18, TPAL[style].FOAM)
				if brace:
					shake = 1.0
					a_hits.append([0.0, 2.0])
				else:
					_hit(1, "A wave broadsided the kayak.")
			px = clamp(front - side * 0.8, -LANE_LIMIT, LANE_LIMIT)
			vx = -side * 5.0

func _spawn_boulder() -> void:
	var x := px + randf_range(-3.0, 3.0)
	var z := -dist - randf_range(14, 24)
	var b := _mi(_rock_mesh(1.3), Vector3(x, 26, z), _mat(Color8(130, 122, 114), "noise", 1.0))
	b.rotation = Vector3(randf() * TAU, randf() * TAU, 0)
	var disc := CylinderMesh.new()
	disc.top_radius = 1.4
	disc.bottom_radius = 1.4
	disc.height = 0.02
	disc.radial_segments = 8
	var mk := _mi(disc, Vector3(x, 0.05, z), shadow_mat, null, false)
	mk.scale = Vector3(0.4, 1, 0.4)
	var d := _add_thing("boulder", b, x, z, 1.5)
	d["y"] = 26.0
	d["marker"] = mk

# ---------------------------------------------------------------- level flow
func _say(text: String) -> void:
	cap_label.text = text
	cap_t = 2.6

func _reset_run(keep_health: bool) -> void:
	dist = 0.0
	px = 0.0
	py = 0.0
	vy = 0.0
	vx = 0.0
	jumps = 0
	if not keep_health:
		health = max_hp()
	stamina = 1.0
	chase = 22.0
	invuln = 0.0
	hurt = 0.0
	next_z = -25.0
	next_tree_z = 0.0
	tree_i = 0
	boulder_t = 3.0
	bolt_t = 4.0
	mud_t = 6.0
	slab_t = 4.0
	boost = 0.0
	brace = false
	whirl_pull = 0.0
	ruptured = false
	climaxed = false
	tr_dur = 0.0
	tr_env = 0.0
	lean_dir = -1.0 if randf() < 0.5 else 1.0
	hb_t = 0.4
	run_time = 0.0
	ground_h = 0.0

# swap the world between the canyon and the flooded town
func _set_level(name: String) -> void:
	level = name
	# leaving the secret underworld, if we were in it
	under = false
	if under_lamp != null:
		under_lamp.visible = false
	deep = false
	deep_pending = false
	if deep_lamp != null:
		deep_lamp.visible = false
	if kraken != null:
		kraken.visible = false
	# and out of space / away from any open rip, and the black hole back where it belongs
	_return_teardown()
	_space_teardown()
	env.fog_sky_affect = 0.35
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_clear_things()
	var q := name == "quake"
	var sky := name == "sky"
	sky_root.visible = sky
	buddy.visible = false
	sky_wings.visible = sky
	canopy.visible = false
	clouds.visible = not sky
	cam.far = (9000.0 if sky else (140.0 if lite else 220.0))
	sky_mat.ground_bottom_color = Color8(214, 204, 184) if sky else Color8(124, 100, 72)
	sun.rotation_degrees = Vector3(-30, 20, 0) if sky else ((Vector3(-58, 30, 0) if style == "retro" else SUNRISE) if q else Vector3(-38, 25, 0))
	sun.light_color = Color(1.0, 0.95, 0.88) if sky else ((PAL[style].SUN if style == "retro" else Color(1.0, 0.84, 0.62)) if q else PAL[style].SUN)
	ground.visible = q
	road.visible = q
	for w in side_walls:
		w.visible = q
	sea.visible = q
	wall.visible = q
	water.visible = not q and not sky
	wave.visible = not q and not sky
	plane.visible = false
	water.scale = Vector3.ONE
	bow.visible = not q and not sky
	paddle.visible = not q and not sky
	var pal: Dictionary = PAL[style]
	var tp: Dictionary = TPAL[style]
	FOG = pal.FOG if q else tp.FOG
	SKY_TOP = pal.SKY_TOP if q else tp.SKY
	if sky:
		FOG = [Color8(214, 224, 236), Color8(210, 220, 234), Color8(206, 216, 232)]
		SKY_TOP = [Color8(64, 118, 196), Color8(80, 130, 202)]
		if style == "retro":
			# a hot, clear day: deep blue overhead, warm hazy horizon
			FOG = [Color8(206, 224, 240), Color8(206, 224, 240), Color8(206, 224, 240)]
			SKY_TOP = [Color8(48, 116, 214), Color8(48, 116, 214)]
		if style == "pastel":
			FOG = [Color8(196, 220, 206), Color8(196, 220, 206), Color8(196, 220, 206)]
			SKY_TOP = [Color8(112, 168, 162), Color8(112, 168, 162)]
	if style == "retro":
		# the skydive and the tsunami are bright midday; only the quake keeps the red dawn
		var sunny := true
		post_mat.set_shader_parameter("warm", Vector3(1.0, 1.0, 1.0) if sunny else Vector3(1.04, 0.97, 0.9))
		# warm fill light so shadowed sides don't turn mauve or murky
		env.ambient_light_sky_contribution = 0.35 if sunny else 1.0
		env.ambient_light_color = Color8(232, 216, 186)
		# only a light touch of distance darkening in daylight
		for m in mats.values():
			m.set_shader_parameter("dim_amt", 0.12 if sky else (0.22 if sunny else 0.5))
			m.set_shader_parameter("dim_range", 900.0 if sky else (140.0 if sunny else 70.0))
	if is_instance_valid(dust):
		dust.queue_free()
	_build_dust()
	# hands grip the paddle in the kayak, swing free on foot
	for i in hands.size():
		var a: Node3D = hands[i]
		var holder: Node3D = cam if q else paddle
		if a.get_parent() != holder:
			a.get_parent().remove_child(a)
			holder.add_child(a)
		a.visible = not sky
		if not q:
			var sgn := -1.0 if i == 0 else 1.0
			a.position = Vector3(sgn * 0.17, -0.01, 0.0)
			a.rotation_degrees = Vector3(70, 0, 0)
		else:
			a.rotation_degrees = Vector3.ZERO
	_fill_scenery()

# the end of the quake level: off the cliff into the sea
func _start_jump() -> void:
	state = "jump"
	jt = 0.0
	vx = 0.0
	px = lerp(px, 0.0, 0.5)
	_say("JUMP!")
	a_hits.append([0.0, 2.0])
	a_thumps.append([0.0, 1.0, 0.0])
	_buzz(120)

func _update_jump(dt: float) -> void:
	jt += dt
	dist += 7.0 * dt
	px = lerp(px, 0.0, min(1.0, dt * 2.0))
	py = 3.0 * jt - 3.3 * jt * jt
	stamina = min(1.0, stamina + dt * 0.3)
	if py + 1.7 <= -10.05:
		# splash
		flash = 1.0
		shake = 1.0
		a_hits.append([0.0, 5.0])
		a_thumps.append([0.0, 1.6, 0.0])
		_buzz(350)
		if tour >= 0:
			_begin_tsunami()
		else:
			_go_next()

func _begin_tsunami() -> void:
	retry_level = "tsunami"
	_reset_run(true)
	health = max(health, 1)
	next_tree_z = 40.0
	_set_level("tsunami")
	chase = 21.0
	state = "intro"
	jt = 0.0
	_say("TSUNAMI")

# sitting in the kayak, you turn and see the wave right behind you, then paddle for it
func _update_intro(dt: float) -> void:
	jt += dt
	dist += 2.5 * dt
	run_ph += dt * 1.5
	chase = max(14.0, chase - dt * 2.0)
	shake = 0.6
	if jt > 2.6 and jt - dt <= 2.6:
		_say("PADDLE!")
		a_hits.append([0.0, 2.5])
	if jt > 3.4:
		if tour >= 0:
			_tour_next()
			return
		state = "play"
		chase = 12.0

# ---------------------------------------------------------------- opening cinematic
func _hold_hands(holder: Node3D, pos_l: Vector3, pos_r: Vector3, rot: Vector3) -> void:
	for i in hands.size():
		var a: Node3D = hands[i]
		if a.get_parent() != holder:
			a.get_parent().remove_child(a)
			holder.add_child(a)
		a.position = pos_l if i == 0 else pos_r
		a.rotation_degrees = rot

func _begin_cine() -> void:
	state = "cine"
	jt = 0.0
	cine_quaked = false
	tree_hit = false
	hole_made = false
	said_run = false
	fall_tree = null
	car_node = null
	px = -0.34
	cine_eye = 1.25
	cine_yaw = 0.0
	cine_pitch = deg_to_rad(-2.0)
	cam.rotation = Vector3(cine_pitch, 0, 0)
	cockpit.visible = true
	_hold_hands(wheel, Vector3(-0.15, 0.1, 0.02), Vector3(0.15, 0.1, 0.02), Vector3(-60, 0, 0))

func _finish_cine() -> void:
	cockpit.visible = false
	_hold_hands(cam, Vector3(-0.11, -0.3, -0.5), Vector3(0.11, -0.3, -0.5), Vector3.ZERO)
	if is_instance_valid(car_node):
		car_node.queue_free()
	car_node = null
	if is_instance_valid(fall_tree):
		_add_thing("scenery", fall_tree, fall_tree.position.x, fall_tree.position.z, 0)
	fall_tree = null
	if tour >= 0:
		_tour_next()
		return
	cine_seen = true
	_save_progress()
	px = clamp(px, -LANE_LIMIT, LANE_LIMIT)
	if px > -2.0:
		px = -4.2
	vx = 0.0
	py = 0.0
	chase = 22.0
	next_z = -dist - 45.0
	state = "play"
	_buzz(60)

func _update_cine(dt: float) -> void:
	jt += dt
	var t := jt
	var tp: Dictionary = TPAL[style]
	# driving, then braking hard once the ground starts moving
	var spd: float = 16.0 if t < 4.0 else max(0.0, 16.0 - (t - 4.0) * 7.0)
	if t < 7.5:
		dist += spd * dt
		car_z = -dist
		px = -0.34 + (sin(t * 0.5) * 0.15 if t < 4.0 else sin(t * 9.0) * 0.12 * tr_env)
	wheel.rotation.y = sin(t * 0.7) * 0.15 + (sin(t * 25.0) * 0.25 * tr_env)
	_fill_scenery()
	shake = max(shake - dt * 2.0, 0.04 + tr_env * 1.1)
	if t >= 4.0 and not cine_quaked:
		cine_quaked = true
		ruptured = true
		_start_tremor(1.0, 1.0, 3.2)
		next_tr = 5.0
		_say("EARTHQUAKE")
	# a redwood beside the road comes down across the bonnet
	if t >= 5.0 and fall_tree == null:
		var stop_d: float = spd * spd / 14.0
		fall_tree = _node(Vector3(-7.6, 0, car_z - stop_d - 1.7))
		_redwood_parts(fall_tree, 24.0, false)
		a_hits.append([0.0, 1.5])
	if fall_tree != null and not tree_hit:
		var k: float = clamp((t - 5.0) / 1.0, 0.0, 1.0)
		fall_tree.rotation.z = -1.43 * k * k
		if k >= 1.0:
			tree_hit = true
			shake = 1.6
			flash = 0.35
			a_hits.append([0.0, 6.0])
			a_thumps.append([0.0, 1.8, 0.0])
			a_thumps.append([0.12, 1.2, 0.0])
			_buzz(400)
			_burst(Vector3(0.0, 1.2, car_z - 1.5), 16, SNAP_TIP)
			# the windscreen shatters into cracks
			var cr := _mi(_crack_mesh(), Vector3(0.1, 0.05, -0.86), _unshaded(Color(0.92, 0.96, 1.0, 0.75)), cockpit, false)
			cr.rotation.x = PI * 0.5
			cr.scale = Vector3(0.045, 1, 0.045)
	# out of the car, backing away and turning to look at it
	if t >= 7.5 and car_node == null:
		car_node = _node(Vector3(0, 0, car_z))
		_car_body(car_node, _mat(Color8(214, 58, 48), "metal", 1.0))
		cockpit.visible = false
		_hold_hands(cam, Vector3(-0.11, -0.3, -0.5), Vector3(0.11, -0.3, -0.5), Vector3.ZERO)
		a_hits.append([0.0, 2.0])
	if t >= 7.5:
		var u: float = clamp((t - 7.5) / 1.8, 0.0, 1.0)
		u = u * u * (3.0 - 2.0 * u)
		px = lerp(-0.34, -4.2, u)
		dist = -car_z - 2.6 * u
		cine_eye = lerp(1.25, 1.7, u)
		var dx: float = 0.0 - px
		var dz: float = car_z - (-dist)
		cine_yaw = lerp_angle(0.0, atan2(-dx, -dz), u)
		cine_pitch = lerp(deg_to_rad(-2.0), deg_to_rad(-16.0), u)
	# the road opens under the car and it drops nose first
	if t >= 9.6 and not hole_made:
		hole_made = true
		_add_fissure(0.0, car_z, 6.5, 7.5, true, true)
		_start_tremor(0.9, -1.0, 1.6)
		_burst(Vector3(0.0, 0.6, car_z), 20, DIRT)
		a_thumps.append([0.0, 1.5, 0.0])
	if hole_made and car_node != null:
		var v: float = clamp((t - 9.8) / 1.5, 0.0, 1.0)
		car_node.rotation.x = -1.0 * v
		car_node.rotation.z = 0.25 * v
		car_node.position.y = -9.0 * v * v
		if v >= 1.0 and car_node.visible:
			car_node.visible = false
			_burst(Vector3(0.0, 0.3, car_z), 14, DIRT)
			a_hits.append([0.0, 3.0])
	if t >= 11.0:
		var w: float = clamp((t - 11.0) / 0.8, 0.0, 1.0)
		cine_yaw = lerp_angle(cine_yaw, 0.0, w)
		cine_pitch = lerp(cine_pitch, deg_to_rad(-5.0), w)
	if t >= 11.2 and not said_run:
		said_run = true
		_say("RUN!")
		a_thumps.append([0.0, 1.6, 0.0])
		_buzz(150)
	if t >= 12.0:
		_finish_cine()

# the crack decal geometry, also used flat on the ground by _spawn_crack
func _crack_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	var y := 0.0
	for b in randi_range(5, 7):
		var ang := randf() * TAU
		var p0 := Vector2.ZERO
		var w0 := 0.08
		for k in 3:
			ang += randf_range(-0.6, 0.6)
			var p1 := p0 + Vector2(cos(ang), sin(ang) * 1.6) * randf_range(0.5, 1.5) * (1.0 - k * 0.2)
			var w1 := w0 * 0.6
			var nrm := (p1 - p0).orthogonal().normalized()
			var q := [Vector3(p0.x + nrm.x * w0, y, p0.y + nrm.y * w0), Vector3(p0.x - nrm.x * w0, y, p0.y - nrm.y * w0),
				Vector3(p1.x + nrm.x * w1, y, p1.y + nrm.y * w1), Vector3(p1.x - nrm.x * w1, y, p1.y - nrm.y * w1)]
			for tri in [[0, 2, 3], [0, 3, 1], [0, 3, 2], [0, 1, 3]]:
				for j in tri:
					st.add_vertex(q[j])
			p0 = p1
			w0 = w1
	return st.commit()

# ---------------------------------------------------------------- seaplane rescue
# a seaplane roars in low from behind, lands ahead and taxis to a stop; you paddle up behind it,
# the kayak is hoisted onto the deck, then full throttle, lift-off and a climb into the clouds
func _start_rescue() -> void:
	state = "rescue"
	music.cue("plane")
	jt = 0.0
	r_p0 = -dist
	r_dist0 = dist
	r_kayak = null
	r_crash = false
	invuln = 1e9
	next_z = -dist - 10000.0
	vx = 0.0
	brace = false
	boost = 0.0
	cine_eye = 1.0
	cine_pitch = deg_to_rad(-6.0)
	cine_yaw = 0.0
	cine_roll = 0.0
	out_of_kayak = false
	var keep: Array = []
	for d in things:
		if d.t in ["boat", "whirl", "log", "strike", "bolt", "mudslide", "medkit"]:
			if is_instance_valid(d.n):
				d.n.queue_free()
		else:
			keep.append(d)
	things = keep
	plane.visible = true
	plane.position = Vector3(5.0, 44.0, r_p0 + 60.0)
	_say("A PLANE!")
	a_thumps.append([0.0, 1.2, 0.0])
	_buzz(80)

func _finish_rescue() -> void:
	plane.visible = false
	out_of_kayak = false
	for a in hands:
		a.visible = true
	water.scale = Vector3.ONE
	flash = 0.0
	py = 0.0
	cine_roll = 0.0
	if tour >= 0:
		_tour_next()
		return
	_go_next()

func _begin_sky(keep_health: bool) -> void:
	retry_level = "sky"
	_reset_run(keep_health)
	health = max(health, 1)
	_set_level("sky")
	sky_wings.visible = false
	ly = 0.0
	vly = 0.0
	sky_wings.rotation = Vector3.ZERO
	cam.rotation = Vector3(deg_to_rad(-12.0), 0, 0)
	next_z = -60.0 - SKY_FWD * CRASH_CHASE
	meteor_t = 10.0 * DIFF_HAZ[difficulty]
	streak_t = 0.0
	shower_said = false
	if crash_on and crash_smoke != null and is_instance_valid(crash_smoke):
		crash_smoke.queue_free()
	crash_on = false
	cloud_z = -200.0
	_start_skyintro()
	_arm_rift()

# in the seaplane's hold, flying through the storm: lightning hits, alarms, the gate drops,
# you run for it and jump; you turn in the fall to see the plane trailing smoke, then spread
const SKY_PLANE_Y := SKY_ALT0 + 6.0
var alarm: OmniLight3D = null
func _start_skyintro() -> void:
	state = "skyintro"
	jt = 0.0
	dist = 0.0
	px = 0.0
	plane.visible = true
	if plane_fire != null:
		plane_fire.visible = false
	ramp.rotation.x = -PI * 0.5
	plane.rotation = Vector3.ZERO
	cam.rotation = Vector3(deg_to_rad(-6.0), PI, 0)
	cam.fov = 80.0
	if alarm == null:
		alarm = OmniLight3D.new()
		alarm.light_color = Color(1.0, 0.1, 0.05)
		alarm.omni_range = 6.0
		alarm.position = Vector3(0, 2.8, -1.0)
		plane.add_child(alarm)
	alarm.light_energy = 0.0
	_say("STORM")

func _plane_z(t: float) -> float:
	# the plane passes so that the end of its ramp is at z = 0 the moment you leap
	return -SKY_FWD * (t - 4.4) - 5.9

func _update_skyintro(dt: float) -> void:
	jt += dt
	var t := jt
	var tp: Dictionary = TPAL[style]
	plane.position = Vector3(0, SKY_PLANE_Y, _plane_z(t))
	prop.rotation.z += dt * 60.0
	shake = max(shake - dt * 2.0, 0.25)
	if t >= 1.3 and t - dt < 1.3:
		# the strike: white-out, thunder, sparks inside the hold
		flash = 1.6
		shake = 1.6
		a_hits.append([0.0, 6.0])
		a_thumps.append([0.0, 1.8, 0.0])
		_buzz(500)
		_burst(plane.position + Vector3(0, 3.0, -1.0), 30, Color8(255, 220, 120))
		_say("MAYDAY!")
	if t > 1.3:
		alarm.light_energy = 4.0 if fmod(t, 0.5) < 0.25 else 0.4
		plane.rotation.z = sin(t * 3.0) * 0.12 * min(1.0, (t - 1.3))
		plane.rotation.x = -0.05 * min(1.0, (t - 1.3))
		if fmod(t, 0.12) < dt:
			_burst(plane.position + Vector3(randf_range(-6, 6), 3.4, randf_range(-1, 1)), 4, Color8(40, 36, 36))
	if t >= 2.2 and t < 3.2:
		ramp.rotation.x = lerp(-PI * 0.5, RAMP_OPEN, _smooth((t - 2.2) / 1.0))
	elif t >= 3.2:
		ramp.rotation.x = RAMP_OPEN
	if t >= 3.4 and t - dt < 3.4:
		_say("JUMP!")
		a_thumps.append([0.0, 1.2, 0.0])
	if t >= 4.4 and t - dt < 4.4:
		a_hits.append([0.0, 3.0])
		_buzz(200)
	if t >= 6.0:
		alarm.light_energy = 0.0
		crash_on = true
		crash_t = 0.0
		crash_dived = false
		crash_boom_t = 1.4
		crash_warn = false
		crash_vel = Vector3(0, -4.0, -SKY_FWD)
		# aim for a spot on the right-hand mountainside, ahead and a little below where
		# you'll be, so you watch it go in
		# march a sight line from where you'll be at impact, angled right and a little down,
		# and use the first bit of mountainside it touches: guaranteed in view
		var T := 9.0
		var pd: float = dist + SKY_FWD * T
		var eye := Vector3(0, sky_path(pd), -pd)
		var ray := Vector3(0.27, -0.3, -1.0).normalized()
		crash_target = eye + ray * 1500.0
		for k in 400:
			var q: Vector3 = eye + ray * (60.0 + k * 8.0)
			if q.y < _valley_h(q.x, q.z):
				crash_target = Vector3(q.x, _valley_h(q.x, q.z), q.z)
				break
		crash_speed = plane.position.distance_to(crash_target) / T
		# aim a little into the slope so it always makes contact
		crash_target += (crash_target - plane.position).normalized() * 200.0
		# a thick black smoke trail you can follow all the way to the impact
		crash_smoke = CPUParticles3D.new()
		crash_smoke.amount = 50 if lite else 110
		crash_smoke.lifetime = 4.0
		crash_smoke.local_coords = false
		crash_smoke.gravity = Vector3(0, 2.0, 0)
		crash_smoke.initial_velocity_min = 0.0
		crash_smoke.initial_velocity_max = 2.0
		crash_smoke.scale_amount_min = 5.0
		crash_smoke.scale_amount_max = 11.0
		var csm := SphereMesh.new()
		csm.radius = 0.5
		csm.height = 1.0
		csm.radial_segments = 6
		csm.rings = 3
		csm.material = _unshaded(Color(0.12, 0.11, 0.11, 0.7))
		crash_smoke.mesh = csm
		world.add_child(crash_smoke)
		crash_smoke.position = plane.position
		var fallen := 0.5 * 9.0 * pow(6.0 - 4.4, 2.0)
		ly = clamp(SKY_PLANE_Y + 1.6 - fallen - sky_path(0.0), -10.0, 10.0)
		vly = -4.0
		cam.position = Vector3(0, sky_alt(), 0)
		sky_wings.visible = true
		buddy.position = Vector3(2.4, sky_alt() - 3.6, -7.5)
		state = "play"
		_say("IT'S GOING TO BLOW!")
		_buzz(80)

func _skyintro_cam(dt: float) -> void:
	var t := jt
	var p := plane.position
	var off := Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * 0.06 * shake
	for a in hands:
		a.visible = false
	if t < 3.4:
		# standing in the hold facing the rear gate
		cam.position = p + Vector3(0, 1.6, -1.6) + off
		cam.rotation = Vector3(deg_to_rad(-4.0), PI, plane.rotation.z)
	elif t < 4.4:
		# run for the open gate
		var u := _smooth((t - 3.4) / 1.0)
		cam.position = p + Vector3(0, 1.6 - 0.6 * u, lerp(-1.6, 5.9, u)) + off
		cam.rotation = Vector3(deg_to_rad(-4.0 - 26.0 * u), PI, plane.rotation.z * (1.0 - u))
	else:
		# out and falling, turning round to watch the burning plane fly on
		var f := t - 4.4
		cam.position = Vector3(0, SKY_PLANE_Y + 1.6 - 0.5 * 9.0 * f * f, 0) + off
		var turn := _smooth(f / 1.0)
		cam.rotation = Vector3(lerp(deg_to_rad(-30.0), deg_to_rad(-10.0), turn), lerp(PI, 0.0, turn), sin(f * 4.0) * 0.15 * (1.0 - turn))
	cam.fov = 80.0

func _smooth(u: float) -> float:
	u = clamp(u, 0.0, 1.0)
	return u * u * (3.0 - 2.0 * u)

func _update_rescue(dt: float) -> void:
	jt += dt
	var t := jt
	var tp: Dictionary = TPAL[style]
	_fill_scenery()
	_update_things(dt)
	shake = max(shake - dt * 2.0, 0.0)
	hurt = max(hurt - dt * 1.5, 0.0)
	var pp := Vector3.ZERO
	var pitch := 0.0
	cine_roll = 0.0
	if t < 4.0:
		# approach: over your head from behind, down onto the water ahead
		var e := _smooth(t / 4.0)
		pp = Vector3(5.0 * (1.0 - e), 0.4 + 44.0 * (1.0 - e) * (1.0 - e), r_p0 + 60.0 - 130.0 * e)
		pitch = -0.14 * (1.0 - e)
		cine_pitch = deg_to_rad(-6.0 + 34.0 * sin(PI * clamp(t / 3.2, 0.0, 1.0)))
		if t >= 1.3 and t - dt < 1.3:
			shake = 0.9
			a_hits.append([0.0, 5.0])
			_buzz(300)
		if t >= 3.9 and t - dt < 3.9:
			_burst(Vector3(0, 0.5, r_p0 - 68.0), 30, tp.FOAM)
			shake = 0.6
			a_hits.append([0.0, 3.5])
			a_thumps.append([0.0, 1.2, 0.0])
	elif t < 6.5:
		var e := 1.0 - pow(1.0 - (t - 4.0) / 2.5, 2.0)
		pp = Vector3(0, 0.4 + 0.08 * sin(t * 3.0), r_p0 - 70.0 - 15.0 * e)
	elif t < 10.5:
		pp = Vector3(0, 0.4 + 0.08 * sin(t * 3.0), r_p0 - 85.0)
	elif t < 13.0:
		var u := (t - 10.5) / 2.5
		pp = Vector3(0, 0.4 + 0.05 * sin(t * 9.0), r_p0 - 85.0 - 40.0 * u * u)
		shake = max(shake, 0.25)
	else:
		# climb out: steady speed forward, ever steeper climb
		var f := t - 13.0
		# once the camera leaves the plane it climbs steeply rather than racing off, so it stays in shot
		var fz: float = min(f, 1.8) * 32.0 + max(0.0, f - 1.8) * 13.0
		pp = Vector3(0, 0.4 + 2.6 * f * f, r_p0 - 125.0 - fz)
		pitch = 0.24 * min(1.0, f / 1.5)
		cine_roll = sin(f * 0.9) * 0.08 * min(1.0, f)
		water.scale.x = 1.0 + 5.0 * clamp(f / 2.0, 0.0, 1.0)
	plane.position = pp
	plane.rotation = Vector3(pitch, 0.0, cine_roll)
	prop.rotation.z += dt * (14.0 if t < 10.5 else 60.0)
	# the rear gate drops into the water once the plane has stopped, and swings shut in the climb
	var gate := -PI * 0.5
	if t >= 5.2 and t < 6.7:
		gate = lerp(-PI * 0.5, RAMP_OPEN, _smooth((t - 5.2) / 1.5))
		if t >= 6.6 and t - dt < 6.6:
			_burst(pp + Vector3(0, 0.3, 5.5), 10, tp.FOAM)
			a_hits.append([0.0, 2.0])
	elif t >= 6.7 and t < 15.5:
		gate = RAMP_OPEN
	elif t >= 15.5:
		gate = lerp(RAMP_OPEN, -PI * 0.5, _smooth((t - 15.5) / 1.5))
		if t >= 16.9 and t - dt < 16.9:
			a_hits.append([0.0, 2.5])
	ramp.rotation.x = gate
	# spray off the floats while it taxis and takes off
	if t > 10.5 and t < 15.0:
		r_spray_t -= dt
		if r_spray_t <= 0.0:
			r_spray_t = 0.18
			_burst(pp + Vector3(randf_range(-2.0, 2.0), 0.3, 3.5), 5, tp.FOAM)
	# the wave closes in while you climb aboard, and is almost on the ramp as the plane lifts off;
	# once the camera pulls out it keeps rolling on through the town
	var wf := _wave_front(t)
	# the empty kayak goes under as the wave rolls over it
	if r_kayak != null and is_instance_valid(r_kayak) and wf < r_kayak.position.z + 1.0:
		_burst(r_kayak.position + Vector3(0, 0.6, 0), 24, tp.FOAM)
		a_hits.append([0.0, 3.0])
		r_kayak.queue_free()
		r_kayak = null
	# closest moment: the crest breaks onto the end of the ramp just as the floats lift
	if not r_crash and t >= 12.9:
		r_crash = true
		_burst(pp + Vector3(0, 0.6, 7.6), 40, tp.FOAM)
		shake = 1.3
		a_hits.append([0.0, 6.0])
		a_thumps.append([0.0, 1.8, 0.0])
		_buzz(400)
	# spray streaming off the crest
	if fmod(t, 0.25) < dt:
		_burst(Vector3(randf_range(-6.0, 6.0), 7.5, wf + 2.0), 6, tp.FOAM)
	# you
	if t < 8.0:
		# paddle up to the end of the ramp
		dist = r_dist0 + 77.5 * _smooth(t / 8.0)
		px = lerp(px, 0.0, min(1.0, dt * 2.0))
		run_ph += dt * 9.0 * 0.45
		py = 0.0
	elif t < 8.6:
		# stand up in the kayak
		if not out_of_kayak:
			out_of_kayak = true
			var k := _node(Vector3(px, 0, -dist))
			_kayak_model(k, Vector3(0, 0.12, 0.3))
			r_kayak = k
			_hold_hands(cam, Vector3(-0.11, -0.3, -0.5), Vector3(0.11, -0.3, -0.5), Vector3.ZERO)
			_say("JUMP!")
			a_hits.append([0.0, 1.5])
		dist = -(pp.z + 7.5)
		cine_eye = lerp(1.0, 1.6, _smooth((t - 8.0) / 0.6))
		cine_pitch = deg_to_rad(4.0)
	elif t < 9.6:
		# leap from the kayak up into the hold
		var u := (t - 8.6) / 1.0
		var zoff: float = lerp(7.5, 1.6, _smooth(u))
		dist = -(pp.z + zoff)
		py = lerp(0.0, pp.y + 0.9, u) + 1.4 * sin(PI * u)
		cine_eye = 1.6
		cine_pitch = deg_to_rad(8.0 - 14.0 * u)
		if t >= 9.55 and t - dt < 9.55:
			shake = 0.7
			a_hits.append([0.0, 3.0])
			a_thumps.append([0.0, 1.0, 0.0])
			_buzz(150)
	elif t < 10.5:
		# on board: turn round and move up to the open gate, looking down the ramp at the wave
		var u2 := _smooth((t - 9.6) / 0.9)
		dist = -(pp.z + lerp(1.6, 3.1, u2))
		py = pp.y + 0.9
		cine_yaw = PI
		cine_pitch = deg_to_rad(-14.0)
		if t >= 10.4 and t - dt < 10.4:
			_say("FULL THROTTLE")
			a_thumps.append([0.0, 1.4, 0.0])
			_buzz(250)
	elif t < PULL_T:
		dist = -(pp.z + 3.1)
		py = pp.y + 0.9
		cine_pitch = -pitch + deg_to_rad(-14.0)
		if t >= 13.2 and t - dt < 13.2:
			_say("THAT WAS CLOSE")
		r_freeze = dist
	else:
		# the camera leaves the plane: the town stays where it is below, the plane climbs away
		dist = r_freeze
		if t >= 19.3 and t - dt < 19.3:
			_say("BUT THE STORM...")
	chase = wf - (-dist) + 1.4
	if t > 20.5:
		flash = max(flash, (t - 20.5) / 1.5)
	if t >= RESCUE_END:
		_finish_rescue()

# outside view for the end of the rescue: start just behind the plane's tail, then pull back and
# up over the flooded town, keeping both the climbing plane and the destruction below in frame
func _rescue_cam() -> void:
	if jt < PULL_T:
		return
	var k := _smooth((jt - PULL_T) / 5.0)
	var town := Vector3(0, 0, -r_freeze + 20.0)
	# ride along behind the tail, then drop back and below so the plane climbs away overhead
	# with the flooded, collapsing town spread out underneath
	# start riding behind the tail, then hang back above the drowned town while the plane
	# climbs away into the sky; the town and the wave stay in the bottom of the frame
	var start := plane.position + Vector3(3.0, 2.5, 12.0)
	var perch := Vector3(16.0, 26.0, -r_freeze + 45.0)
	cam.position = start.lerp(perch, k)
	cam.look_at(plane.position.lerp(town, 0.12 + 0.12 * k), Vector3.UP)
	cam.fov = lerp(80.0, 70.0, k)
	env.fog_density = lerp(env.fog_density, 0.002, k)
	for a in hands:
		a.visible = false
	bow.visible = false
	paddle.visible = false

# ---------------------------------------------------------------- wingsuit skydive
# You glide down a fixed path. Left/right steer, up/down move you above or below the path
# (down is a dive: faster but harder to hold). Birds, airliners and meteors cross the path.
var crash_on := false
var crash_t := 0.0
var crash_vel := Vector3.ZERO
var crash_target := Vector3.ZERO
var crash_speed := 100.0
var crash_smoke: CPUParticles3D = null

const CRASH_CHASE := 7.5      # seconds the burning plane stays right in front of you
var crash_dived := false
var crash_off := Vector3.ZERO
var crash_boom_t := 0.0
var crash_warn := false
var plane_fire: Node3D = null

# first the burning seaplane flies just ahead of you, engine exploding, throwing fireballs
# and flaming wreckage back at you; then it blows apart, rolls right and hits the mountain
func _update_crash(dt: float) -> void:
	crash_t += dt
	if crash_t < CRASH_CHASE:
		_crash_chase(dt)
		return
	if not crash_dived:
		crash_dived = true
		_crash_breakup()
	var want: Vector3 = (crash_target - plane.position).normalized() * crash_speed
	crash_vel = crash_vel.lerp(want, min(1.0, dt * 1.5))
	plane.position += crash_vel * dt
	crash_smoke.position = plane.position
	plane.rotation.z = lerp(plane.rotation.z, -0.75, min(1.0, dt * 1.2))
	plane.rotation.y = lerp(plane.rotation.y, -0.5, min(1.0, dt * 1.0))
	plane.rotation.x = lerp(plane.rotation.x, -0.45, min(1.0, dt * 0.8))
	prop.rotation.z += dt * 40.0
	if fmod(crash_t, 0.1) < dt:
		_burst(plane.position + Vector3(randf_range(-4, 4), 2.0, randf_range(-1, 1)), 4, Color8(40, 36, 36))
	var pp := plane.position
	if pp.y < _valley_h(pp.x, pp.z) + 3.0 or crash_t > CRASH_CHASE + 16.0:
		crash_on = false
		plane.visible = false
		_burst(pp, 50, Color8(255, 150, 40))
		_burst(pp + Vector3(0, 4, 0), 30, Color8(60, 52, 48))
		a_thumps.append([0.0, 1.6, 0.0])
		a_hits.append([0.0, 3.0])
		_buzz(150)
		# a fireball, then a column of black smoke left rising off the slope
		var fx := _node(pp)
		var fbm := SphereMesh.new()
		fbm.radial_segments = 12
		fbm.rings = 6
		var fb := _mi(fbm, Vector3.ZERO, _unshaded(Color(1.0, 0.5, 0.12, 0.92)), fx, false)
		_mi(fbm, Vector3.ZERO, _unshaded(Color(1.0, 0.9, 0.5)), fb, false).scale = Vector3.ONE * 0.6
		var sm := CPUParticles3D.new()
		sm.amount = 40 if lite else 80
		sm.lifetime = 8.0
		sm.local_coords = false
		sm.gravity = Vector3(3.0, 10.0, 0)
		sm.initial_velocity_min = 14.0
		sm.initial_velocity_max = 24.0
		sm.direction = Vector3.UP
		sm.spread = 20.0
		sm.scale_amount_min = 35.0
		sm.scale_amount_max = 70.0
		var smm := SphereMesh.new()
		smm.radius = 0.5
		smm.height = 1.0
		smm.radial_segments = 6
		smm.rings = 3
		smm.material = _unshaded(Color(0.1, 0.09, 0.09, 0.85))
		sm.mesh = smm
		fx.add_child(sm)
		var d := _add_thing("scrash", fx, pp.x, pp.z, 0, 0.0)
		d["age"] = 0.0
		d["fb"] = fb
		crash_smoke.emitting = false
		crash_smoke.reparent(fx)

func _crash_chase(dt: float) -> void:
	var k := crash_t
	var spd: float = SKY_FWD * DIFF_SPEED[difficulty]
	if plane_fire == null:
		plane_fire = Node3D.new()
		plane.add_child(plane_fire)
		plane_fire.position = Vector3(0, 2.2, -4.6)
		_mi(_soft_ball(Color(1.0, 0.45, 0.1)), Vector3.ZERO, null, plane_fire, false).scale = Vector3.ONE * 2.4
		_mi(_soft_ball(Color(1.0, 0.85, 0.35)), Vector3(0, 0.2, 0), null, plane_fire, false).scale = Vector3.ONE * 1.3
		for sgn in [-1.0, 1.0]:
			_mi(_soft_ball(Color(1.0, 0.5, 0.12)), Vector3(sgn * 3.8, 1.3, 3.6), null, plane_fire, false).scale = Vector3.ONE * 1.4
	plane_fire.visible = true
	plane_fire.scale = Vector3.ONE * (1.0 + 0.18 * sin(k * 23.0) + 0.1 * sin(k * 9.0))
	# hold station just ahead and a little below, weaving across your line
	# offsets are relative to you, so it keeps pace as the glide path drops away
	var base := Vector3(0, sky_alt(), -dist)
	var want := Vector3(6.5 * sin(k * 0.8 + 0.4), -7.0 + 2.0 * sin(k * 1.3), -32.0)
	if k <= dt * 1.5:
		crash_off = plane.position - base
		# a short, thin trail while it's right in front of you so you can still see past it
		crash_smoke.lifetime = 0.9
		crash_smoke.scale_amount_min = 1.5
		crash_smoke.scale_amount_max = 3.5
	crash_off = crash_off.lerp(want, minf(1.0, dt * 1.4))
	plane.position = base + crash_off
	plane.rotation = Vector3(-0.06, 0.0, -0.3 * cos(k * 0.8 + 0.4) + 0.08 * sin(k * 5.0))
	prop.rotation.z += dt * (30.0 if fmod(k, 0.7) < 0.5 else 4.0)
	crash_smoke.position = plane.position + Vector3(0, 2.2, -3.0)
	if fmod(k, 0.25) < dt:
		_burst(plane.position + Vector3(randf_range(-4, 4), 2.0, randf_range(-1, 1)), 3, Color8(40, 36, 36))
	# the engine coughs and sparks just before each blast: your cue to move
	crash_boom_t -= dt
	if crash_boom_t < 0.55 and not crash_warn:
		crash_warn = true
		_burst(plane.position + Vector3(0, 2.2, -4.6), 14, Color8(255, 230, 140))
		a_thumps.append([0.0, 0.6, 0.0])
	if crash_boom_t <= 0.0:
		crash_boom_t = randf_range(1.0, 1.5) * DIFF_HAZ[difficulty] * SKY_EASE[difficulty]
		crash_warn = false
		_sky_blast(plane.position + Vector3(randf_range(-2.0, 2.0), 1.5, 5.0), 5.0)
		var n_deb: int = 2 + (1 if difficulty >= 2 else 0)
		for i in n_deb:
			# only Hard aims a piece of wreckage straight at you
			_sky_debris(plane.position + Vector3(randf_range(-3, 3), 2.0, 3.0), i == 0 and difficulty >= 2, spd)
		_say(["DODGE!", "LOOK OUT!", "MOVE!"][randi() % 3])

func _crash_breakup() -> void:
	var spd: float = SKY_FWD * DIFF_SPEED[difficulty]
	crash_smoke.lifetime = 4.0
	crash_smoke.scale_amount_min = 5.0
	crash_smoke.scale_amount_max = 11.0
	flash = max(flash, 0.9)
	shake = 1.8
	_buzz(400)
	_sky_blast(plane.position + Vector3(0, 2.0, 2.0), 9.0)
	for i in (6 if lite else 9):
		_sky_debris(plane.position + Vector3(randf_range(-5, 5), randf_range(0, 4), randf_range(-2, 4)), i < 2, spd)
	_say("FOLLOW YOUR BUDDY")
	# what's left falls away below you, rolls right and dives for the mountainside
	crash_vel = Vector3(4.0, -14.0, -spd * 0.7)
	var T := 8.0
	var pd: float = dist + spd * T
	var eye := Vector3(0, sky_path(pd), -pd)
	var ray := Vector3(0.27, -0.3, -1.0).normalized()
	crash_target = eye + ray * 1500.0
	for k in 400:
		var q: Vector3 = eye + ray * (60.0 + k * 8.0)
		if q.y < _valley_h(q.x, q.z):
			crash_target = Vector3(q.x, _valley_h(q.x, q.z), q.z)
			break
	crash_speed = plane.position.distance_to(crash_target) / T
	crash_target += (crash_target - plane.position).normalized() * 200.0

# a ball of fire hanging in the air where the plane just was; flying into it hurts
func _sky_blast(pos: Vector3, r: float) -> void:
	var b := _node(pos)
	var outer := _mi(_soft_ball(Color(0.95, 0.32, 0.04, 0.9)), Vector3.ZERO, null, b, false)
	var inner := _mi(_soft_ball(Color(1.0, 0.75, 0.2)), Vector3.ZERO, null, b, false)
	b.scale = Vector3.ONE * 0.2
	_burst(pos, 24 if lite else 40, Color8(255, 150, 40))
	_burst(pos, 12, Color8(50, 44, 42))
	a_hits.append([0.0, 4.0])
	a_thumps.append([0.0, 1.4, 0.0])
	shake = max(shake, 0.9)
	flash = max(flash, 0.25)
	_buzz(120)
	var d := _add_thing("sblast", b, pos.x, pos.z, 0, 0.0)
	d["age"] = 0.0
	d["r"] = r
	d["inner"] = inner
	d["outer"] = outer

# a flaming chunk of wreckage flung back at you; the first one of each blast is aimed
func _sky_debris(start: Vector3, aimed: bool, spd: float) -> void:
	var T := randf_range(0.9, 1.2)
	var target := Vector3(px, sky_alt(), -dist - spd * T)
	if aimed:
		target += Vector3(randf_range(-1.5, 1.5), randf_range(-1.0, 1.0), 0)
	else:
		target += Vector3(randf_range(-12.0, 12.0), randf_range(-7.0, 7.0), 0)
	var m := _node(start)
	var sz := randf_range(0.7, 1.3)
	_box(Vector3(1.6, 0.18, 1.0) * sz, Vector3.ZERO, _mat(Color8(220, 214, 204), "metal", 1.0), m)
	_mi(_soft_ball(Color(1.0, 0.5, 0.12)), Vector3.ZERO, null, m, false).scale = Vector3.ONE * 1.5 * sz
	if not lite:
		var trail := CPUParticles3D.new()
		trail.amount = 24
		trail.lifetime = 0.6
		trail.local_coords = false
		trail.gravity = Vector3.ZERO
		trail.initial_velocity_min = 0.0
		trail.initial_velocity_max = 0.0
		trail.scale_amount_min = 1.0
		trail.scale_amount_max = 2.0
		var tm := SphereMesh.new()
		tm.radius = 0.5
		tm.height = 1.0
		tm.radial_segments = 6
		tm.rings = 3
		tm.material = _unshaded(Color(0.25, 0.2, 0.18, 0.6))
		trail.mesh = tm
		m.add_child(trail)
	var d := _add_thing("sdebris", m, start.x, start.z, 0, 0.0)
	d["vel"] = (target - start) / T
	d["spin"] = Vector3(randf_range(-6, 6), randf_range(-6, 6), randf_range(-6, 6))
	d["age"] = 0.0

func _update_sky(dt: float) -> void:
	if crash_on:
		_update_crash(dt)
	var p: float = clamp((SKY_ALT0 - sky_path(dist)) / (SKY_ALT0 - SKY_CHUTE), 0.0, 1.0)
	var dirx := _steer()
	var diry := 0.0
	if _h("d"):
		diry -= 1.0
	if inp_up():
		diry += 1.0
	if test_autorift and rift != null:
		# test flag --autorift: steer into the rip by itself
		dirx = clampf((rift_x - px) * 0.6, -1.0, 1.0)
		diry = clampf((rift_h - ly) * 0.6, -1.0, 1.0)
	vx += (dirx * 14.0 - vx) * min(1.0, dt * 3.0)
	px = clamp(px + vx * dt, -14.0, 14.0)
	vly += (diry * 9.0 - vly) * min(1.0, dt * 3.0)
	ly = clamp(ly + vly * dt, -10.0, 10.0)
	# don't let a slope come up through you (no ground out in space)
	var ground_y: float = _valley_h(px, -dist) + 8.0
	if not space and sky_alt() < ground_y:
		ly = ground_y - sky_path(dist)
		vly = max(vly, 0.0)
	var speed: float = SKY_FWD * DIFF_SPEED[difficulty] * (1.0 - 0.12 * clamp(vly / 9.0, 0.0, 1.0) + 0.15 * clamp(-vly / 9.0, 0.0, 1.0))
	dist += speed * dt
	run_ph += dt * 6.0
	invuln = max(invuln - dt, 0.0)
	hurt = max(hurt - dt * 1.5, 0.0)
	shake = max(shake - dt * 2.0, 0.12 + 0.2 * clamp(-vly / 9.0, 0.0, 1.0))
	stamina = min(1.0, stamina + dt * 0.1)
	# obstacles ahead, spaced by difficulty
	var pz := -dist
	while next_z > pz - 380.0:
		if space:
			_space_spawn(next_z, speed)
			next_z -= randf_range(40.0, 70.0) * DIFF_GAP[difficulty] * SKY_EASE[difficulty]
			continue
		var r := randf()
		if "--planes" in _args():
			_sky_plane(next_z, speed)
		elif r < 0.45:
			_sky_flock(next_z)
		elif r < 0.75:
			_sky_plane(next_z, speed)
		elif r < 0.85 and health < max_hp():
			_sky_kit(next_z)
		else:
			_sky_flock(next_z)
		next_z -= lerp(70.0, 40.0, p) * randf_range(0.7, 1.3) * DIFF_GAP[difficulty] * SKY_EASE[difficulty]
	if space:
		_update_sky_things(dt, pz)
		_update_space(dt)
		return
	# clouds to fly through
	while cloud_z > pz - 300.0:
		_sky_cloud(cloud_z)
		cloud_z -= randf_range(60.0, 140.0)
	# the meteor shower: fiery streaks across the whole sky, all the way down
	streak_t -= dt
	if streak_t <= 0.0:
		streak_t = randf_range(0.35, 0.9) * (1.6 if lite else 1.0)
		var sp := Vector3(px + randf_range(-700.0, 700.0), sky_alt() + randf_range(250.0, 600.0), pz - randf_range(300.0, 1200.0))
		var sd := Vector3(randf_range(-0.5, 0.5), -0.75, randf_range(-0.2, 0.35)).normalized()
		_sky_streak(sp, sd * randf_range(180.0, 260.0), randf_range(2.0, 3.2))
	# meteors once you're well into the descent
	meteor_t -= dt
	if meteor_t <= 0.0 and p > 0.3:
		_sky_meteor(speed)
		meteor_t = randf_range(3.5, 6.0) * (1.4 - 0.6 * p) * DIFF_HAZ[difficulty] * SKY_EASE[difficulty]
	_update_sky_things(dt, pz)
	volc_root.scale = Vector3.ONE * lerp(0.4, 1.0, pow(p, 1.5))
	_update_rift(dt, speed)
	if state == "play" and sky_path(dist) <= SKY_CHUTE:
		_start_chute()

func inp_up() -> bool:
	return _h("u")

# a thing's world height from its offset above the glide path at its own distance
func _sky_y(z: float, h: float) -> float:
	return sky_path(-z) + h

func _sky_flock(z: float) -> void:
	var x: float = clamp(px + randf_range(-9.0, 9.0), -13.0, 13.0)
	var h: float = clamp(ly + randf_range(-6.0, 6.0), -9.0, 9.0)
	var f := _node(Vector3(x, _sky_y(z, h), z))
	var body := _mat(Color8(52, 44, 40), "noise", 1.0)
	var birds: Array = []
	var n := randi_range(5, 8)
	for i in n:
		var row := int(ceil(i / 2.0))
		var sd := 1.0 if i % 2 else -1.0
		var off := Vector3(sd * row * 1.8, randf_range(-0.3, 0.3), row * 1.6)
		var b := Node3D.new()
		b.position = off
		f.add_child(b)
		_box(Vector3(0.25, 0.22, 0.9), Vector3.ZERO, body, b)
		var wings: Array = []
		for ws in [-1.0, 1.0]:
			var w := Node3D.new()
			w.position = Vector3(ws * 0.1, 0, 0)
			b.add_child(w)
			_box(Vector3(0.9, 0.05, 0.4), Vector3(ws * 0.45, 0, 0), body, w)
			wings.append([w, ws])
		birds.append([b, wings, randf() * TAU])
	var d := _add_thing("sflock", f, x, z, 0, 3.0)
	d["birds"] = birds
	d["h"] = h
	d["vx"] = randf_range(-3.0, 3.0)

# a stricken airliner diving out of the storm: it comes down at a steep angle from high above,
# trailing smoke and fire, and passes a few metres to one side of where you'll be
func _sky_plane(z: float, speed: float) -> void:
	var t_arrive := (pz_of(z)) / speed
	var side := -1.0 if randf() < 0.5 else 1.0
	var target_x: float = clamp(px + randf_range(5.0, 10.0) * side, -13.0, 13.0)
	var h: float = clamp(ly + randf_range(-3.0, 3.0), -9.0, 9.0)
	var target := Vector3(target_x, _sky_y(z, h), z)
	# each airliner cruises along until a meteor from the shower slams into it, then it
	# pitches over and falls. Some come from ahead, others overtake you from behind.
	var behind := randf() < 0.4
	var cruise := 1.4
	var t_dive: float = maxf(t_arrive - cruise, 2.5)
	var dirv := Vector3(-side * randf_range(0.35, 0.6), -1.0, randf_range(0.1, 0.35)).normalized()
	var v := randf_range(38.0, 48.0)
	if behind:
		dirv = Vector3(-side * randf_range(0.1, 0.3), -0.5, -1.0).normalized()
		v = randf_range(88.0, 100.0)
	var vel := dirv * v
	var hitp := target - vel * t_dive
	var lvel := Vector3(0, 0, -v) if behind else Vector3(-side * 45.0, 0, 0)
	var start := hitp - lvel * cruise
	var pl := _node(start)
	var body := Node3D.new()        # model is built nose toward +x; turn it so the nose is -z
	body.rotation.y = PI * 0.5
	pl.add_child(body)
	var white := _mat(Color8(240, 242, 246), "metal", 1.0)
	var blue := _mat(Color8(46, 98, 196), "metal", 1.0)
	var dark := _mat(Color8(44, 52, 66), "metal", 1.0)
	_box(Vector3(30.0, 3.4, 3.4), Vector3.ZERO, white, body)
	_box(Vector3(30.2, 0.8, 3.5), Vector3(0, -0.4, 0), blue, body)
	_along(_taper(1.7, 0.4, 3.5, 8), Vector3(15.0, 0, 0), Vector3(18.5, 0, 0), white, body)
	_box(Vector3(5.0, 0.5, 34.0), Vector3(1.0, -0.6, 0), white, body)
	_box(Vector3(3.0, 6.0, 0.5), Vector3(-13.0, 3.5, 0), blue, body)
	_box(Vector3(3.0, 0.4, 11.0), Vector3(-13.0, 0.8, 0), white, body)
	for zz in [-7.0, 7.0]:
		_mi(_cyl(1.0, 3.2, 8), Vector3(2.0, -1.8, zz), dark, body).rotation.z = PI * 0.5
	for i in 10:
		_box(Vector3(0.6, 0.6, 3.45), Vector3(-11.0 + i * 2.4, 0.6, 0), dark, body)
	# a burning engine and a long smoke trail
	var fire := _mi(_rock_mesh(1.6), Vector3(2.0, -1.8, 7.0), _mat(Color8(255, 120, 30), "noise", 0.3, 3.0), body, false)
	fire.visible = false
	var smoke := CPUParticles3D.new()
	smoke.emitting = false
	smoke.amount = 40 if lite else 90
	smoke.lifetime = 3.0
	smoke.local_coords = false
	smoke.gravity = Vector3.ZERO
	smoke.initial_velocity_min = 0.0
	smoke.initial_velocity_max = 2.0
	smoke.scale_amount_min = 3.0
	smoke.scale_amount_max = 7.0
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.radial_segments = 6
	sm.rings = 3
	sm.material = _unshaded(Color(0.16, 0.15, 0.15, 0.55))
	smoke.mesh = sm
	smoke.position = Vector3(0, 0, 0)
	body.add_child(smoke)
	smoke.position = Vector3(2.0, -1.8, 7.0)
	pl.look_at_from_position(hitp, hitp + vel, Vector3.UP)
	pl.rotate_object_local(Vector3.FORWARD, randf_range(-0.6, 0.6))
	var qdive := pl.quaternion
	pl.look_at_from_position(start, start + lvel, Vector3.UP)
	var d := _add_thing("splane", pl, start.x, z, 0, 18.0)
	d["vel"] = vel
	d["lvel"] = lvel
	d["qdive"] = qdive
	d["age"] = 0.0
	d["cruise"] = cruise
	d["struck"] = false
	d["behind"] = behind
	d["fire"] = fire
	d["smoke"] = smoke
	d["h"] = h
	# the meteor that will hit it, already on its way
	var mdir := Vector3(randf_range(-0.5, 0.5), 0.8, randf_range(-0.6, 0.2)).normalized()
	_sky_streak(hitp + mdir * 230.0 * cruise, -mdir * 230.0, cruise)
	a_hits.append([0.0, 1.0])

func pz_of(z: float) -> float:
	return absf(z - (-dist))

func _sky_kit(z: float) -> void:
	var x: float = clamp(px + randf_range(-6.0, 6.0), -12.0, 12.0)
	var h: float = clamp(ly + randf_range(-4.0, 4.0), -9.0, 9.0)
	var kit := _node(Vector3(x, _sky_y(z, h), z))
	_box(Vector3(1.1, 1.1, 1.1), Vector3.ZERO, _mat(Color8(240, 236, 226), "skin", 2.0, 0.5), kit)
	_box(Vector3(1.15, 0.28, 1.15), Vector3.ZERO, _mat(Color8(210, 44, 40), "skin", 2.0, 0.5), kit)
	_box(Vector3(0.28, 1.15, 1.15), Vector3.ZERO, _mat(Color8(210, 44, 40), "skin", 2.0, 0.5), kit)
	var d := _add_thing("skit", kit, x, z, 0, 1.0)
	d["h"] = h

func _sky_cloud(z: float) -> void:
	var x := randf_range(-60.0, 60.0)
	if randf() < 0.25:
		x = px + randf_range(-6.0, 6.0)
	var h := randf_range(-25.0, 20.0)
	var c := _node(Vector3(x, _sky_y(z, h), z))
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(1, 1, 1, 0.78)
	var puff := SphereMesh.new()
	puff.radius = 1.0
	puff.height = 2.0
	puff.radial_segments = 10
	puff.rings = 5
	var R := randf_range(5.0, 12.0)
	for k in randi_range(3, 6):
		var b := _mi(puff, Vector3(randf_range(-R, R), randf_range(-R * 0.3, R * 0.3), randf_range(-R, R) * 0.6), m, c, false)
		b.scale = Vector3.ONE * randf_range(R * 0.5, R)
	var d := _add_thing("scloud", c, x, z, R, R)
	d["h"] = h

var streak_t := 0.0
var shower_said := false

# a harmless shooting star from the meteor shower: a glowing head with a tapering tail
func _sky_streak(start: Vector3, vel: Vector3, life: float) -> void:
	var m := _node(start)
	var head := SphereMesh.new()
	head.radial_segments = 8
	head.rings = 4
	_mi(head, Vector3.ZERO, _unshaded(Color(1.0, 0.92, 0.7)), m, false).scale = Vector3.ONE * 4.0
	var tail := CylinderMesh.new()
	tail.bottom_radius = 2.2
	tail.top_radius = 0.1
	tail.height = 70.0
	tail.radial_segments = 6
	tail.rings = 1
	var tl := _mi(tail, Vector3(0, 0, 35.0), _unshaded(Color(1.0, 0.55, 0.15, 0.6)), m, false)
	tl.rotation.x = PI * 0.5
	m.look_at_from_position(start, start + vel, Vector3.UP if absf(vel.normalized().y) < 0.99 else Vector3.FORWARD)
	var d := _add_thing("sstreak", m, start.x, start.z, 0, 0.0)
	d["vel"] = vel
	d["age"] = 0.0
	d["life"] = life

func _sky_meteor(speed: float) -> void:
	# a burning rock streaking in from ahead and above toward where you'll be
	var T := 2.4
	# aimed near you, not at you: on easier settings it's more likely to miss if you keep going
	var aim: float = SKY_AIM[difficulty]
	var target := Vector3(clamp(px + randf_range(-aim, aim), -13.0, 13.0), 0, -dist - speed * T)
	target.y = _sky_y(target.z, clamp(ly + randf_range(-3.0, 3.0), -9.0, 9.0))
	var dirv := Vector3(randf_range(-0.4, 0.4), 0.55, -0.75).normalized()
	var v := 150.0
	var start := target + dirv * v * T
	var m := _node(start)
	_mi(_rock_mesh(1.6), Vector3.ZERO, _mat(Color8(60, 44, 40), "noise", 1.0), m)
	_mi(_rock_mesh(2.6), Vector3.ZERO, _unshaded(Color(1.0, 0.45, 0.1, 0.45)), m, false)
	var trail := CPUParticles3D.new()
	trail.amount = 30 if lite else 60
	trail.lifetime = 0.8
	trail.local_coords = false
	trail.gravity = Vector3.ZERO
	trail.initial_velocity_min = 0.0
	trail.initial_velocity_max = 0.0
	trail.scale_amount_min = 1.5
	trail.scale_amount_max = 3.0
	var tm := SphereMesh.new()
	tm.radius = 0.5
	tm.height = 1.0
	tm.radial_segments = 8    # one per trail particle: keep it cheap
	tm.rings = 4
	tm.material = _unshaded(Color(1.0, 0.55, 0.15, 0.55))
	trail.mesh = tm
	m.add_child(trail)
	var d := _add_thing("smeteor", m, start.x, start.z, 0, 0.0)
	d["vel"] = -dirv * v
	d["age"] = 0.0
	a_thumps.append([0.0, 0.8, 0.0])
	a_hits.append([0.0, 1.5])

func _sky_hit(why: String) -> void:
	if invuln > 0.0 or test_god:
		return
	_hit(1, why)
	invuln = SKY_INVULN[difficulty]
	vx += randf_range(-10.0, 10.0)
	vly += randf_range(-6.0, 6.0)

func _update_sky_things(dt: float, pz: float) -> void:
	var me := Vector3(px, sky_alt(), pz)
	var keep: Array = []
	for d in things:
		var n: Node3D = d.n
		if not is_instance_valid(n):
			continue
		var gone := false
		match d.t:
			"sflock":
				n.position.x += d.vx * dt
				for bd in d.birds:
					bd[2] += dt * 12.0
					for w in bd[1]:
						w[0].rotation.z = w[1] * sin(bd[2]) * 0.6
					if not d.done and absf(n.global_position.z + bd[0].position.z - pz) < 1.2:
						if (n.position + bd[0].position).distance_to(me) < 1.4:
							d.done = true
							_sky_hit("You flew into a flock of birds.")
				gone = n.position.z > pz + 20.0
			"splane":
				d.age += dt
				if d.age < d.cruise:
					n.position += d.lvel * dt
				else:
					if not d.struck:
						d.struck = true
						d.fire.visible = true
						d.smoke.emitting = true
						_burst(n.position, 24, Color8(255, 170, 60))
						_burst(n.position, 14, Color8(50, 44, 42))
						if n.position.distance_to(me) < 900.0:
							a_thumps.append([0.0, 1.3, 0.0])
						if not shower_said:
							shower_said = true
							_say("METEOR SHOWER!")
					n.position += d.vel * dt
					n.quaternion = n.quaternion.slerp(d.qdive, min(1.0, dt * 2.5))
				if not d.done:
					# in the plane's own frame: nose toward -z, wings along x, fin up y
					var rel: Vector3 = n.global_transform.affine_inverse() * me
					var in_body := absf(rel.x) < 1.6 and absf(rel.y) < 1.7 and absf(rel.z) < 14.5
					var in_wing := absf(rel.z + 1.0) < 2.4 and absf(rel.y + 0.6) < 0.6 and absf(rel.x) < 16.0
					var in_tail := absf(rel.z - 13.0) < 1.4 and rel.y > 0.0 and rel.y < 5.5 and absf(rel.x) < 0.6
					if in_body or in_wing or in_tail:
						d.done = true
						_sky_hit("A falling airliner clipped you.")
						shake = 1.4
				if n.position.distance_to(me) < 170.0 and not d.get("roar", false):
					_say("BEHIND YOU!" if d.behind and n.position.z > pz else "PLANE!")
					d["roar"] = true
					a_hits.append([0.0, 5.0])
					a_thumps.append([0.0, 1.0, 0.0])
					_buzz(200)
				if d.behind:
					gone = d.age > 4.0 and n.position.z > pz + 60.0
				else:
					gone = n.position.z > pz + 40.0
				gone = gone or n.position.y < _valley_h(n.position.x, n.position.z) - 20.0
			"scrash":
				d.age += dt
				var fb: MeshInstance3D = d.fb
				fb.scale = Vector3.ONE * (20.0 + 110.0 * minf(d.age, 1.0)) * (1.0 - clampf((d.age - 1.4) / 0.6, 0.0, 1.0))
				fb.visible = d.age < 2.0
				gone = d.age > 40.0
			"sstreak":
				d.age += dt
				n.position += d.vel * dt
				if d.age >= d.life:
					if d.life < 2.0:
						_burst(n.position, 10, Color8(255, 210, 120))
					gone = true
			"skit":
				n.rotation.y += dt * 2.0
				if n.position.distance_to(me) < 2.6:
					health = min(health + 1, max_hp())
					_buzz(40)
					a_thumps.append([0.0, 0.6, 0.0])
					gone = true
				gone = gone or n.position.z > pz + 10.0
			"scloud":
				if absf(n.position.z - pz) < d.len and Vector2(n.position.x - px, n.position.y - me.y).length() < d.hw:
					flash = max(flash, 0.5)
				gone = n.position.z > pz + 30.0
			"sblast":
				d.age += dt
				var r: float = d.r
				var g: float = r * (minf(d.age / 0.3, 1.0) if d.age < 0.9 else maxf(0.0, 1.0 - (d.age - 0.9) / 0.6))
				n.scale = Vector3.ONE * maxf(g, 0.05) * 2.0
				(d.inner as Node3D).scale = Vector3.ONE * (0.6 + 0.1 * sin(d.age * 30.0))
				if not d.done and d.age < 1.1 and n.position.distance_to(me) < g * 0.85:
					d.done = true
					_sky_hit("You flew into the fireball.")
					shake = 1.5
					flash = max(flash, 0.6)
				gone = d.age > 1.6
			"sdebris":
				d.age += dt
				n.position += d.vel * dt
				n.rotation += d.spin * dt
				if not d.done and n.position.distance_to(me) < 1.8:
					d.done = true
					_sky_hit("Flaming wreckage hit you.")
					shake = 1.4
					flash = max(flash, 0.4)
				gone = d.age > 3.0
			"smeteor":
				d.age += dt
				n.position += d.vel * dt
				n.rotation += Vector3(3.0, 2.0, 1.0) * dt
				if not d.done and n.position.distance_to(me) < 3.2:
					d.done = true
					_sky_hit("A meteor hit you.")
					shake = 1.5
					flash = max(flash, 0.4)
				gone = d.age > 4.0
			"srock", "sjunk":
				n.rotation += d.spin * dt
				n.position += d.drift * dt
				if not d.done and n.position.distance_to(me) < d.r + 0.7:
					d.done = true
					_sky_hit("An asteroid hit you." if d.t == "srock" else "Space junk hit you.")
					shake = 1.4
					_burst(n.position, 12, Color8(170, 160, 150))
				gone = n.position.z > pz + 25.0
			"sufo":
				d.age += dt
				n.position += d.vel * dt
				n.rotation.y += dt * 6.0
				if not d.done and n.position.distance_to(me) < 5.5:
					d.done = true
					_sky_hit("An alien ship rammed you.")
					shake = 1.5
					flash = max(flash, 0.4)
				if not d.get("roar", false) and n.position.distance_to(me) < 180.0:
					d["roar"] = true
					_say("UFO!")
					a_hits.append([0.0, 4.0])
					_buzz(150)
				gone = d.age > 9.0
		if gone:
			n.queue_free()
		else:
			keep.append(d)
	things = keep

func _sky_cam(dt: float) -> void:
	if bike_on:
		if state != "bikeend" and state != "carturn" and state != "doom" and state != "coast":
			_bike_cam(dt)
		return
	var tt := Time.get_ticks_msec() * 0.001
	var off := Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * 0.05 * shake
	if state == "chute":
		cam.position = Vector3(px, chute_alt + 1.7, -dist) + off
		# look up as the canopy bursts open, then down at the field coming up to meet you
		var look: float = deg_to_rad(40.0) if chute_t < 1.8 else (deg_to_rad(-30.0) if not landed else deg_to_rad(10.0 + 24.0 * clamp((landed_t - 3.2) / 4.0, 0.0, 1.0)))
		if landed and sky_end != "volcano":
			look = end_pitch
		cam.rotation = Vector3(lerp(cam.rotation.x, look, min(1.0, dt * 3.0)), lerp_angle(cam.rotation.y, end_yaw, min(1.0, dt * 1.6)), sin(tt * 1.2) * 0.04)
		canopy.visible = chute_t > 0.15 and landed_t < 0.6
		canopy.position = Vector3(px, chute_alt + 5.0, -dist - 1.0)
		var k: float = clamp((chute_t - 0.15) / 0.5, 0.0, 1.0)
		canopy.scale = Vector3(lerp(0.2, 1.0, k), lerp(0.2, 1.0, k), 1.0)
		sky_wings.visible = false
	else:
		var me := Vector3(px, sky_alt(), -dist)
		var dive: float = clamp(-vly / 9.0, 0.0, 1.0)
		var climb: float = clamp(vly / 9.0, 0.0, 1.0)
		sky_wings.visible = true
		sky_wings.position = me
		var pose: Node3D = sky_wings.get_node("pose")
		pose.rotation = Vector3(lerp(pose.rotation.x, -0.12 - 0.3 * dive + 0.1 * climb, min(1.0, dt * 5.0)), 0.0, lerp(pose.rotation.z, -vx * 0.04 + sin(tt * 2.3) * 0.03, min(1.0, dt * 5.0)))
		# just behind and above the right shoulder: the back of your helmet in the lower left
		var eye := me + Vector3(0.3, 0.5 - 0.06 * dive, 0.22)
		cam.position = eye + off
		cam.look_at(me + Vector3(0.25, -1.6 - 1.6 * dive, -10.0), Vector3.UP)
		cam.rotate_object_local(Vector3.BACK, -vx * 0.012 + sin(tt * 23.0) * 0.006 * shake)
		cam.fov = lerp(cam.fov, 78.0 + 8.0 * dive, min(1.0, dt * 4.0))
		# falling into the black hole: tidal forces stretch you out toward it (spaghettification),
		# your feet staying put by the camera while your head is drawn away, and the view widens
		var bk := bh_k()
		sky_wings.scale = Vector3(1.0 - 0.45 * bk, 1.0 - 0.25 * bk, 1.0 + 5.0 * bk * bk)
		sky_wings.position = me + Vector3(0.0, 0.0, -1.0 * 5.0 * bk * bk)
		if bk > 0.0:
			cam.fov = 78.0 + 50.0 * bk
			cam.rotate_object_local(Vector3.BACK, bk * bk * sin(tt * 3.0) * 0.25)
		sky_root.position = Vector3.ZERO
		_update_buddy(dt)
		return
	cam.fov = lerp(cam.fov, 88.0 + 8.0 * clamp(-vly / 9.0, 0.0, 1.0), min(1.0, dt * 4.0))
	sky_root.position = Vector3(0, 0, 0)
	_update_buddy(dt)

func _update_buddy(dt: float) -> void:
	# your buddy comes through the black hole with you, stretched out just the same
	buddy.visible = state == "play" or state == "bhfall"
	if buddy.visible:
		var tt2 := Time.get_ticks_msec() * 0.001
		var bk := bh_k()
		var target := Vector3(px * 0.7 + 1.6 + sin(tt2 * 0.5) * 1.5, sky_alt() - 3.6 + sin(tt2 * 0.7) * 0.6, -dist - 7.5 - 12.0 * bk)
		buddy.position = Vector3(lerp(buddy.position.x, lerpf(target.x, px, bk), min(1.0, dt * 2.5)), target.y, target.z)
		buddy.scale = Vector3(1.0 - 0.45 * bk, 1.0 - 0.25 * bk, 1.0 + 5.0 * bk * bk)
		var pose: Node3D = buddy.get_node("pose")
		pose.rotation = Vector3(-0.15 + sin(tt2 * 1.3) * 0.04, 0.0, -vx * 0.04 + sin(tt2 * 0.9) * 0.08 + bk * tt2 * 2.0)

# pull the chute: the canopy snaps open, you slow right down and drift onto a field
func _start_chute() -> void:
	state = "chute"
	landed = false
	landed_t = 0.0
	_reset_volcano()
	chute_t = 0.0
	chute_alt = sky_alt()
	_say("PULL!")
	shake = 1.2
	a_hits.append([0.0, 4.0])
	a_thumps.append([0.0, 1.3, 0.0])
	_buzz(300)
	_rift_remove()
	for d in things:
		if is_instance_valid(d.n):
			d.n.queue_free()
	things.clear()

func _reset_volcano() -> void:
	_bike_teardown()
	erupt_k = 0.0
	sky_end = "volcano"
	end_yaw = 0.0
	end_pitch = 0.0
	for n in end_nodes:
		if is_instance_valid(n):
			n.queue_free()
	end_nodes.clear()
	end_slides.clear()
	end_cracks.clear()
	end_wave = null
	end_meteor = null
	end_splash = null
	volc_fire.visible = false
	volc_summit.visible = true
	volc_summit.position = Vector3(0, 300.0, 0)
	volc_summit.rotation = Vector3.ZERO
	volc_root.scale = Vector3.ONE
	volc_summit.scale = Vector3.ONE
	volc_shock.visible = false
	for b in volc_bombs:
		if is_instance_valid(b[0]):
			b[0].queue_free()
	volc_bombs.clear()
	bomb_t = 0.0
	for sp in volc_steam:
		sp.visible = false

func _update_chute(dt: float) -> void:
	chute_t += dt
	var fall: float = lerp(25.0, 60.0, clamp(chute_t / 0.4, 0.0, 1.0)) if chute_t < 0.4 else 0.0
	if chute_t >= 0.4:
		fall = chute_alt / max(0.1, 6.5 - chute_t) if chute_alt > 0.5 else 0.0
	var gnd: float = max(0.0, _valley_h(px, -dist))
	if chute_t >= 0.4:
		fall = (chute_alt - gnd) / max(0.1, 6.5 - chute_t) if chute_alt > gnd + 0.5 else 0.0
	chute_alt = max(gnd, chute_alt - fall * dt)
	dist += lerp(SKY_FWD, 6.0, clamp(chute_t / 1.2, 0.0, 1.0)) * dt
	shake = max(shake - dt * 2.0, 0.0)
	if chute_t >= 0.6 and chute_t - dt < 0.6:
		_say("CHUTE OPEN")
	if chute_alt <= gnd + 0.5 and not d_landed():
		landed = true
		sky_end = _pick_sky_end()
		_say("TOUCHDOWN")
		a_hits.append([0.0, 2.5])
		_buzz(150)
	if landed:
		landed_t += dt
		var lt := landed_t
		if sky_end == "quake":
			_end_quake(dt, lt)
			return
		if sky_end == "tsunami":
			_end_tsunami(dt, lt)
			return
		_volcano_erupt(dt, lt)
		_update_bombs(dt)
		# the next level is the dirt bike: you spot it and climb on, no cut
		if not run_left.is_empty() and run_left[0] == "bike" and lt > 5.6:
			run_left.pop_front()
			_begin_bike(true)
			return
		if lt > 12.5:
			_go_next()


# the volcano's eruption, driven by time since you landed (it keeps going while you ride)
func _volcano_erupt(dt: float, lt: float) -> void:
	# rumbling, then steam starts venting from the summit
	if lt > 1.0:
		if not bike_on:
			shake = max(shake, 0.15 + 0.4 * clamp((lt - 1.0) / 2.2, 0.0, 1.0))
		for k in volc_steam.size():
			var sp: MeshInstance3D = volc_steam[k]
			sp.visible = true
			sp.scale = Vector3.ONE * (20.0 + k * 10.0) * (0.3 + 1.2 * clamp((lt - 1.0) / 2.2, 0.0, 1.0))
	if lt > 1.0 and lt - dt <= 1.0:
		_say("RUMBLING...")
		a_thumps.append([0.0, 1.0, 0.0])
	if lt > 3.2 and lt - dt <= 3.2:
		# the whole top of the mountain blows straight up into the sky
		volc_fire.visible = true
		for sp in volc_steam:
			sp.visible = false
		volc_shock.visible = true
		flash = 1.8
		shake = 2.4
		a_hits.append([0.0, 9.0])
		a_thumps.append([0.0, 2.2, 0.0])
		a_thumps.append([0.25, 2.0, 0.0])
		a_thumps.append([0.6, 1.6, 0.0])
		_buzz(1200)
		_say("ERUPTION!")
		for k in 10:
			_burst(Vector3(randf_range(-80, 80), 420.0, volc_z + randf_range(-80, 80)), 12, Color8(255, 140, 40))
		for k in (8 if lite else 14):
			_lava_bomb()
	if lt > 3.2:
		var te: float = lt - 3.2
		var e: float = clamp(te / 4.0, 0.0, 1.0)
		erupt_k = clamp(te / 2.0, 0.0, 1.0)
		# the summit is blown apart: gone inside the blast cloud in an instant
		volc_summit.visible = te < 0.08
		for bb in volc_burst:
			var bpm: MeshInstance3D = bb[0]
			var g: float = 1.0 - exp(-te * 1.6)
			bpm.position = Vector3(0, 390.0, 0) + bb[1] * bb[2] * g + Vector3(0, 60.0 * te, 0)
			bpm.scale = Vector3.ONE * bb[3] * (0.25 + 0.75 * g) * (1.0 + 0.04 * te)
		# shockwave ring sweeping out across the valley (it reaches you)
		var sw: float = clamp(te / 2.6, 0.0, 1.0)
		volc_shock.visible = sw < 1.0
		volc_shock.scale = Vector3(60.0 + 1100.0 * sw, 40.0, 60.0 + 1100.0 * sw)
		volc_shock.position.y = 30.0
		volc_shock_mat.albedo_color.a = 0.8 * (1.0 - sw)
		if te > 2.0 and te - dt <= 2.0:
			shake = 2.2
			a_thumps.append([0.0, 1.8, 0.0])
			_buzz(400)
		# lava fountains
		for k in volc_jets.size():
			var jm: MeshInstance3D = volc_jets[k]
			var hj: float = (40.0 + 25.0 * (k % 3)) * clamp((te - 1.5) / 1.0, 0.0, 1.0) * (0.7 + 0.3 * sin(lt * (5.0 + k)))
			jm.visible = hj > 1.0
			jm.scale = Vector3(1.0, maxf(hj, 0.01), 1.0)
			jm.position.y = 300.0 + hj * 0.5
		# the column punches up fast and a mushroom cap spreads at the top
		var top: float = 340.0 + 2100.0 * (1.0 - exp(-te * 0.6))
		for k in volc_ash.size():
			var pb: MeshInstance3D = volc_ash[k]
			var f: float = float(k) / (volc_ash.size() - 1)
			pb.scale = Vector3.ONE * (150.0 + 220.0 * f) * (0.2 + 0.8 * e)
			pb.position = Vector3(sin(lt * 0.7 + k) * 20.0, lerp(330.0, top, f), cos(lt * 0.6 + k) * 20.0)
		var capr: float = 120.0 + 650.0 * clamp((te - 0.8) / 5.0, 0.0, 1.0)
		for cp in volc_cap:
			var cm: MeshInstance3D = cp[0]
			cm.visible = te > 0.8
			cm.position = Vector3(cos(cp[1]) * capr * cp[2], top - 60.0 + 80.0 * sin(cp[1] * 3.0), sin(cp[1]) * capr * cp[2] * 0.8)
			cm.scale = Vector3.ONE * (160.0 + 120.0 * cp[2]) * clamp((te - 0.8) / 2.0, 0.2, 1.0)
		# the lateral blast cloud still rolls down the valley toward you
		for bl in volc_blast:
			var bm: MeshInstance3D = bl[0]
			var tb: float = max(0.0, te - 2.5 - bl[2])
			var reach: float = bl[3] * (1.0 - exp(-tb * 0.32))
			bm.position = Vector3(0, 0, 120.0) + bl[1] * reach + Vector3(0, lerp(300.0, 60.0, clamp(tb / 3.0, 0.0, 1.0)), 0)
			bm.scale = Vector3.ONE * bl[4] * (0.2 + 0.8 * clamp(tb / 2.5, 0.0, 1.0))
			bm.visible = tb > 0.0
		# flaming lava bombs lobbed out of the crater, some landing right around you
		bomb_t -= dt
		if bomb_t <= 0.0 and te < 8.0:
			bomb_t = randf_range(0.12, 0.3) * (1.8 if lite else 1.0)
			_lava_bomb()
		if not bike_on:
			shake = max(shake - dt * 0.8, 0.7)

# ---------------------------------------------------------------- secret level: through the rift
# Some skydives (RIFT_CHANCE), a rip in space-time tears open far ahead: a jagged white wound in
# the sky with blue light, rays and sparks spilling out, and an alien ship comes flying out of it.
# Whatever's on the other side pulls at you as you close in. Steer into it and you and your buddy
# white out into deep space: glide past a ringed planet, dodging asteroids, wrecked satellites
# and more alien ships, toward a black hole feeding on a supernova beside it - a stream of the
# star's glowing gas, and stray asteroids, spiralling in and stretched out as they go. At the end
# it takes you both: spaghettified down a tunnel of light, through the event horizon - and spat
# back out over Earth. It has its own ending card, then the run goes on to the next level.
# Runs on the skydive's rules (level stays "sky"); `space` swaps the world around you.
# Test flags: --rift (the rip always opens, early), --space (straight in), --spaceend (near the end)
const RIFT_CHANCE := 0.3
const RIFT_AHEAD := 1100.0     # how far ahead the rip tears open
const RIFT_HW := 7.0           # how close (sideways) you must be to fly through the rip
const RIFT_HH := 12.0          # and up/down
const BH_PULL := 520.0         # the pull through the rip reaches out this far
const BH_IN := 3.2             # seconds falling in before the event horizon swallows you
const SPACE_LEN := 2100.0      # how far you glide through space
const BH_GRAB_AT := SPACE_LEN - 450.0   # the black hole gets hold of you here

# the rip: a jagged vertical wound in the sky, white-hot at the edges with deep space and stars
# inside, a wide blue glow round it, rays bursting out and sparks flung around. `open` 0..1 tears
# it open. (The quad is 160 x 200 m: one unit across is 80 m, one unit up is 100 m.)
const RIFT_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled, depth_draw_never, blend_mix, shadows_disabled;
uniform float open = 0.0;
uniform float seed = 0.0;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
// straight-line in-betweens keep the edges jagged rather than smooth
float jag(float x) {
	float i = floor(x);
	return mix(hash(vec2(i, seed)), hash(vec2(i + 1.0, seed)), fract(x));
}
void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	p.y = -p.y;
	float L = 0.82 * sqrt(open);
	float yl = p.y / max(L, 0.001);
	float taper = sqrt(max(0.0, 1.0 - yl * yl));
	// the centre line zig-zags and the width jumps about along the length, flickering
	float c = 0.06 * (jag(p.y * 5.0 + TIME * 0.4) - 0.5) + 0.03 * (jag(p.y * 17.0 - TIME * 0.7) - 0.5);
	float w = open * taper * (0.05 + 0.05 * jag(p.y * 9.0 + 40.0 + TIME * 0.3) + 0.025 * jag(p.y * 31.0 + 7.0));
	float d = abs(p.x - c) - w;
	vec3 white = vec3(1.0);
	vec3 blue = vec3(0.22, 0.42, 1.0);
	vec3 col;
	float a;
	if (d < 0.0) {
		// inside: blinding white at the edges, deep space with stars further in
		float k = clamp(-d / max(w, 0.001), 0.0, 1.0);
		vec2 sp = floor(UV * 140.0);
		float star = step(0.97, hash(sp + seed)) * (0.6 + 0.4 * sin(TIME * 3.0 + hash(sp) * 20.0));
		vec3 deep = vec3(0.02, 0.03, 0.12) + vec3(star);
		col = mix(white, mix(blue * 0.5, deep, 0.8), smoothstep(0.12, 0.75, k));
		a = 1.0;
	} else {
		// outside: a wide blue glow, white-hot right at the edge
		a = (0.85 * exp(-d * 7.0) + 0.35 * exp(-d * 2.2)) * open;
		col = mix(blue, white, exp(-d * 30.0));
		// light rays bursting out of the tear
		vec2 q = vec2(p.x - c, p.y * 1.25);
		float r = length(q);
		float ang = atan(q.y, q.x);
		float ray = pow(jag(ang * 7.0 + seed * 3.0), 5.0) * 1.2 + pow(jag(ang * 19.0 + 3.0 + TIME * 0.2), 8.0) * 0.8;
		float rays = ray * exp(-r * 1.8) * open * smoothstep(0.0, 0.03, d);
		col = mix(col, mix(blue, white, 0.6), clamp(rays / max(a + rays, 0.001), 0.0, 1.0));
		a = max(a, rays);
		// sparks flung out around it
		vec2 sp = floor(UV * 90.0);
		float tw = 0.5 + 0.5 * sin(TIME * 5.0 + hash(sp) * 30.0);
		float spark = step(0.988, hash(sp + seed * 1.7)) * tw * exp(-r * 2.0) * open;
		col = mix(col, white, spark);
		a = max(a, spark);
	}
	a *= 1.0 - smoothstep(0.75, 1.0, max(abs(p.x), abs(p.y)));
	ALBEDO = col;
	ALPHA = clamp(a, 0.0, 1.0);
}
"""

# falling through: painted on the inside of a big sphere round the camera (so you and your buddy
# are still seen in front of it, stretched toward its middle). Light streaks rush down a swirling
# tunnel straight ahead, the accretion disc's glow shifts from red-orange to blue the deeper you
# go, and the black event horizon with its thin photon ring grows until it swallows the view.
const WARP_SHADER := """
shader_type spatial;
render_mode unshaded, cull_front, fog_disabled, depth_draw_never, blend_mix, shadows_disabled;
uniform float k = 0.0;
uniform float alpha = 0.0;
varying vec3 ldir;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
void vertex() {
	ldir = VERTEX;
}
void fragment() {
	// angle away from straight ahead (the camera's -z): 0 dead centre, 1 at 90 degrees
	vec3 d = normalize(ldir);
	float r = max(acos(clamp(-d.z, -1.0, 1.0)) / 1.5708, 0.001);
	float a = atan(d.y, d.x);
	float depth = 0.25 / max(r, 0.02) + TIME * (2.0 + 10.0 * k);
	float swirl = a + 1.5 * k / max(r, 0.08) + TIME * (0.5 + 3.0 * k);
	float sa = fract(swirl / 6.2831853) * 24.0;
	vec2 cell = vec2(floor(sa), floor(depth * 3.0));
	float f = fract(depth * 3.0);
	float streak = step(0.82 - 0.25 * k, hash(cell)) * smoothstep(0.0, 0.3, f) * (1.0 - f) * smoothstep(0.0, 0.3, fract(sa)) * (1.0 - fract(sa));
	float band = 0.5 + 0.5 * sin(swirl * 3.0 + depth * 2.0);
	vec3 hot = mix(vec3(0.5, 0.36, 1.0), vec3(0.62, 0.8, 1.0), k);
	vec3 col = hot * band * 0.8 * smoothstep(1.1, 0.1, r) + vec3(1.0, 0.95, 0.9) * streak * 1.4;
	float R = mix(0.04, 1.5, k * k * k);
	float horizon = smoothstep(R, R - 0.03, r);
	float ring = exp(-abs(r - R) * 70.0) * (1.0 - smoothstep(0.92, 1.0, k));
	col = mix(col, vec3(0.0), horizon) + vec3(0.8, 0.84, 1.0) * ring;
	ALBEDO = col;
	ALPHA = clamp(alpha, 0.0, 1.0);
}
"""
var rift_armed := false        # this skydive will have a rip
var rift_at := 0.0             # the distance at which it tears open
var rift: Node3D = null
var rift_mat: ShaderMaterial = null
var rift_z := 0.0
var rift_x := 0.0
var rift_h := 0.0
var rift_t := 0.0
var rift_closing := -1.0       # >= 0 once you've flown past it: it seals up
var rift_ufo := false          # the ship has come out
var space := false
var space_built := false
var space_won := false         # came home through the black hole (for the run's last card)
var space_said := 0
var space_root: Node3D = null  # fixed in space: the planet, the black hole and the supernova
var space_stars: Node3D = null # rides along with you: the starfield
var space_planet: Node3D = null
const BH_R := 300.0                  # the space black hole's shadow radius (m)
var space_bh: Node3D = null
var space_nova: Node3D = null        # the supernova it's feeding on, off to its right
var gas_stream: Array = []           # [node, t]: blobs of the star's gas on their way to the black hole
var gas_spawn_t := 0.0
var gas_mat: Material = null
var bh_spin: Array = []              # [node, turn speed]: the accretion disc rings
var nova_glow: Array = []            # [mesh, radius]: the glow round the pulsar's core
var nova_shell: Node3D = null        # the pulsar's spinning beams
var nova_flare: Node3D = null        # its flare spikes (kept facing you)
var gas_mesh: SphereMesh = null
var bh_debris: Array = []            # [node, angle, radius, start radius]: asteroids being swallowed
var bh_spawn_t := 0.0
var warp_mesh: MeshInstance3D = null # the tunnel you fall down (a sphere riding on the camera)
var warp_mat: ShaderMaterial = null

func _arm_rift() -> void:
	var args := _args()
	# test builds (debug exports, like the ones on GitHub) open it every skydive so it can be
	# checked; release builds keep it a rare, random event
	rift_armed = tour < 0 and ("--rift" in args or OS.is_debug_build() or randf() < RIFT_CHANCE)
	rift_at = 120.0 if "--rift" in args else randf_range(0.2, 0.5) * (SKY_ALT0 - SKY_CHUTE) / SKY_SLOPE
	space_won = false

func _open_rift() -> void:
	_rift_remove()
	rift_z = -dist - RIFT_AHEAD
	rift_x = randf_range(5.0, 10.0) * (-1.0 if randf() < 0.5 else 1.0)
	rift_h = randf_range(-4.0, 4.0)
	rift = _node(Vector3(rift_x, _sky_y(rift_z, rift_h), rift_z))
	var q := QuadMesh.new()
	q.size = Vector2(160.0, 200.0)
	var sh := Shader.new()
	sh.code = RIFT_SHADER
	rift_mat = ShaderMaterial.new()
	rift_mat.shader = sh
	rift_mat.set_shader_parameter("seed", randf() * 50.0)
	rift_mat.set_shader_parameter("open", 0.0)
	var mi := MeshInstance3D.new()
	mi.mesh = q
	mi.material_override = rift_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rift.add_child(mi)
	rift_t = 0.0
	rift_closing = -1.0
	rift_ufo = false
	a_thumps.append([0.0, 1.4, 0.0])
	a_hits.append([0.0, 3.0])
	_buzz(150)

func _rift_remove() -> void:
	if rift != null and is_instance_valid(rift):
		rift.queue_free()
	rift = null
	rift_mat = null

# the rip tears open far ahead and you choose: let it take you, or fight the pull of what's on
# the other side and glide on past, and it seals up behind you
func _update_rift(dt: float, speed: float) -> void:
	if rift == null:
		if rift_armed and dist >= rift_at:
			rift_armed = false
			_open_rift()
		return
	rift_t += dt
	var o := clampf(rift_t / 3.5, 0.0, 1.0)
	o = o * o * (3.0 - 2.0 * o) * (0.94 + 0.06 * sin(rift_t * 23.0))
	if rift_closing >= 0.0:
		rift_closing += dt
		o *= maxf(0.0, 1.0 - rift_closing / 0.8)
		if rift_closing > 0.8:
			_rift_remove()
			return
	rift_mat.set_shader_parameter("open", o)
	if rift_t > 0.8 and rift_t - dt <= 0.8:
		_say("A RIP IN SPACE-TIME!")
		cap_t = 3.0
	var ahead := pz_of(rift_z)
	# an alien ship comes flying out of it as you close in
	if not rift_ufo and rift_closing < 0.0 and ahead < 720.0:
		rift_ufo = true
		_spawn_ufo(rift.position, 3.0, speed)
	# its gravity: the closer you get, the harder it drags you toward its middle
	if rift_closing < 0.0 and ahead < BH_PULL and -dist > rift_z:
		var g := 1.0 - ahead / BH_PULL
		# (steering can still beat it if you fight it early; right at the edge it nearly wins)
		vx += signf(rift_x - px) * minf(absf(rift_x - px), 6.0) * 5.5 * g * g * dt
		vly += signf(rift_h - ly) * minf(absf(rift_h - ly), 6.0) * 4.0 * g * g * dt
		shake = maxf(shake, 0.25 + 0.5 * g * g)
		if g > 0.35 and g - dt * speed / BH_PULL <= 0.35:
			_say("IT'S PULLING YOU IN!")
			cap_t = 2.0
			_buzz(120)
	if rift_closing < 0.0 and -dist <= rift_z:
		if absf(px - rift_x) < RIFT_HW and absf(ly - rift_h) < RIFT_HH:
			_enter_rift()
		else:
			rift_closing = 0.0
			_say("THE RIFT CLOSED")

# a flying saucer: it comes from `start` and passes close beside where you'll be in T seconds
func _spawn_ufo(start: Vector3, T: float, speed: float) -> void:
	var arrive_z := -dist - speed * T
	var side := -1.0 if randf() < 0.5 else 1.0
	var target := Vector3(px + side * randf_range(8.0, 12.0), _sky_y(arrive_z, ly + randf_range(3.0, 6.0)), arrive_z)
	var n := _node(start)
	_build_ufo(n)
	n.rotation.z = -side * 0.3
	var d := _add_thing("sufo", n, start.x, start.z, 0, 0.0)
	d["vel"] = (target - start) / T
	d["age"] = 0.0

func _build_ufo(u: Node3D) -> void:
	var hull := _mat(Color8(156, 166, 182), "metal", 1.0)
	var belly := _mat(Color8(64, 70, 84), "metal", 1.0)
	_mi(_cyl(5.0, 0.8, 16), Vector3.ZERO, hull, u)
	_mi(_cyl(3.4, 0.6, 16), Vector3(0, -0.6, 0), belly, u)
	_mi(_ball(2.3, 12, true), Vector3(0, 0.4, 0), _mat(Color8(110, 240, 210), "skin", 1.0, 1.0), u)
	_mi(_cyl(2.2, 0.15, 12), Vector3(0, -0.95, 0), _mat(Color8(150, 255, 170), "skin", 1.0, 2.2), u, false)
	var lamp := _mat(Color8(255, 220, 120), "skin", 1.0, 2.0)
	for i in 10:
		var a := TAU * i / 10.0
		_mi(_ball(0.3, 6), Vector3(cos(a) * 5.05, 0.0, sin(a) * 5.05), lamp, u, false)

func _enter_rift() -> void:
	state = "riftfall"
	music.cue("rip")
	jt = 0.0
	space_built = false
	shake = 1.3
	flash = 1.0
	_say("INTO THE RIFT!")
	cap_t = 2.0
	a_hits.append([0.0, 5.0])
	a_thumps.append([0.0, 1.6, 0.0])
	_buzz(300)

# white-out through the rip, then deep space fades up around you (and your buddy)
func _update_riftfall(dt: float) -> void:
	jt += dt
	dist += SKY_FWD * dt
	shake = maxf(shake - dt, 0.3)
	if not space_built:
		black_rect.color = Color(1, 1, 1, clampf(jt / 0.5, 0.0, 1.0))
		if jt >= 0.6:
			_build_space()
		return
	black_rect.color = Color(1, 1, 1, clampf(1.0 - (jt - 0.9) / 0.9, 0.0, 1.0))
	if jt >= 1.8:
		black_rect.color = Color(0, 0, 0, 0)
		state = "play"
		_say("LOST IN SPACE")
		cap_t = 3.0

# the end of the glide: the black hole takes you and your buddy
func _start_bhfall() -> void:
	state = "bhfall"
	jt = 0.0
	shake = 1.0
	_say("PULLED IN!")
	cap_t = 1.6
	a_hits.append([0.0, 4.0])
	a_thumps.append([0.0, 1.6, 0.0])
	_buzz(300)
	for d in things:
		if is_instance_valid(d.n):
			d.n.queue_free()
	things.clear()
	if warp_mesh == null:
		var sm := SphereMesh.new()
		sm.radius = 150.0
		sm.height = 300.0
		sm.radial_segments = 48
		sm.rings = 24
		var wsh := Shader.new()
		wsh.code = WARP_SHADER
		warp_mat = ShaderMaterial.new()
		warp_mat.shader = wsh
		warp_mesh = MeshInstance3D.new()
		warp_mesh.mesh = sm
		warp_mesh.material_override = warp_mat
		warp_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cam.add_child(warp_mesh)
	warp_mat.set_shader_parameter("k", 0.0)
	warp_mat.set_shader_parameter("alpha", 0.0)
	warp_mesh.visible = true

# how far into the fall: 0 at the edge of the black hole, 1 at the event horizon
func bh_k() -> float:
	if state != "bhfall":
		return 0.0
	var k := clampf(jt / BH_IN, 0.0, 1.0)
	return k * k * (3.0 - 2.0 * k)

# falling into the black hole: you and your buddy are stretched out (spaghettified), the light
# swirls into a tunnel and speeds up, the event horizon swallows the view - and then the ending
# card, and on with the run
func _update_bhfall(dt: float) -> void:
	jt += dt
	var k := bh_k()
	space_stars.position = Vector3(px, sky_alt(), -dist)
	_animate_space_bh(dt)
	_update_gas_stream(dt)
	_update_bh_debris(dt)
	if jt < BH_IN + 0.5:
		dist += SKY_FWD * dt * (1.0 + 2.5 * k)
		shake = 0.4 + 1.2 * k
		warp_mat.set_shader_parameter("k", k)
		warp_mat.set_shader_parameter("alpha", clampf(jt / 0.35, 0.0, 1.0))
		# rumbling harder and faster the deeper you go
		if int(jt * (3.0 + 9.0 * k)) != int((jt - dt) * (3.0 + 9.0 * k)):
			a_thumps.append([0.0, 0.5 + 1.0 * k, 0.0])
			_buzz(int(30 + 90 * k))
		if jt > 1.2 and jt - dt <= 1.2:
			_say("SPAGHETTIFICATION!")
			cap_t = 1.6
		if jt > 2.5 and jt - dt <= 2.5:
			_say("THE EVENT HORIZON")
			cap_t = 1.0
		if jt >= BH_IN:
			black_rect.color = Color(0, 0, 0, 1)
			warp_mesh.visible = false
		return
	black_rect.color = Color(0, 0, 0, 1)
	if jt >= BH_IN + 1.0:
		_space_return()

# ---- back over Earth: the rip in space-time tears open again in the sky over the valley and
# spits you both out. It hangs there erupting (blasts of light, debris flung out, shockwaves)
# while you glide down, pull the chute and land - and then you find the dirt bike.
var ret_bh: Node3D = null       # the rip, open again over Earth
var ret_mat: ShaderMaterial = null
var ret_t := -1.0               # time since it spat you out (< 0: not happening)
var ret_shock: MeshInstance3D = null

func _space_return() -> void:
	space_won = true
	_space_teardown()
	state = "play"
	sky_root.visible = true
	canopy.visible = false
	# well above the chute height, so there's a long look at it on the way down
	dist = (SKY_ALT0 - (SKY_CHUTE + 200.0)) / SKY_SLOPE
	px = 0.0
	ly = 0.0
	vly = 0.0
	vx = 0.0
	next_z = -dist - 1e6           # no more birds or planes: just you, your buddy and the sky
	meteor_t = 1e6
	cloud_z = -dist - 60.0
	_clear_things()
	# the rip, far ahead over the volcano at the end of the valley: in view all the way down
	ret_bh = _node(Vector3(-260.0, 640.0, volc_z + 150.0))
	var q := QuadMesh.new()
	q.size = Vector2(160.0, 200.0)
	var sh := Shader.new()
	sh.code = RIFT_SHADER
	ret_mat = ShaderMaterial.new()
	ret_mat.shader = sh
	ret_mat.set_shader_parameter("seed", randf() * 50.0)
	ret_mat.set_shader_parameter("open", 0.0)
	var mi := MeshInstance3D.new()
	mi.mesh = q
	mi.material_override = ret_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ret_bh.add_child(mi)
	ret_bh.scale = Vector3.ONE * 4.0
	if ret_shock == null:
		var sm := SphereMesh.new()
		sm.radial_segments = 24
		sm.rings = 12
		ret_shock = MeshInstance3D.new()
		ret_shock.mesh = sm
		var m := _glow_mat(Color(0.6, 0.7, 1.0, 0.5))
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		ret_shock.material_override = m
		ret_shock.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if ret_shock.get_parent() != world:
		world.add_child(ret_shock)
	ret_shock.visible = false
	ret_t = 0.0
	black_rect.color = Color(1, 1, 1, 1)
	flash = 1.0
	shake = 1.5
	_say("SPAT BACK OUT OVER EARTH!")
	cap_t = 3.0
	a_hits.append([0.0, 6.0])
	a_thumps.append([0.0, 2.0, 0.0])
	_buzz(400)
	# the dirt bike comes next: you land and ride
	if run_left.has("bike"):
		run_left.erase("bike")
		run_left.push_front("bike")

# the eruption: the rip tears wide, then keeps blasting out light and debris in pulses
func _update_return(dt: float) -> void:
	if ret_t < 0.0 or ret_bh == null:
		return
	# well into the ride it's behind you for good: put it away
	if bike_on and bike_t > 30.0:
		_return_teardown()
		return
	ret_t += dt
	if ret_t < 1.0:
		black_rect.color = Color(1, 1, 1, 1.0 - ret_t)
	elif black_rect.color.a > 0.0 and state == "play":
		black_rect.color = Color(0, 0, 0, 0)
	var me := cam.global_position
	ret_bh.look_at(Vector3(me.x, ret_bh.position.y, me.z), Vector3.UP)
	var period := 2.2
	var ph := fmod(ret_t, period)
	var o := _smooth(clampf(ret_t / 1.2, 0.0, 1.0))
	# it gapes wider with every blast, then settles back
	ret_mat.set_shader_parameter("open", o * (0.88 + 0.12 * exp(-ph * 3.0)) * (0.97 + 0.03 * sin(ret_t * 23.0)))
	# a pulse every couple of seconds: a shockwave of light and a burst of glowing debris
	if ph < dt and ret_t > 0.3:
		_burst(ret_bh.global_position, 40 if not lite else 20, Color8(170, 190, 255))
		_burst(ret_bh.global_position, 24 if not lite else 12, Color8(255, 255, 255))
		flash = maxf(flash, 0.35)
		shake = maxf(shake, 0.6)
		a_thumps.append([0.0, 1.3, 0.0])
		_buzz(120)
		if int(ret_t / period) == 1:
			_say("THE RIFT IS ERUPTING!")
			cap_t = 2.5
	ret_shock.visible = ph < 1.4
	ret_shock.global_position = ret_bh.global_position
	ret_shock.scale = Vector3.ONE * (40.0 + 520.0 * ph)
	(ret_shock.material_override as StandardMaterial3D).albedo_color.a = 0.5 * maxf(0.0, 1.0 - ph / 1.4)

func _return_teardown() -> void:
	ret_t = -1.0
	if ret_shock != null:
		ret_shock.visible = false
	if ret_bh != null and is_instance_valid(ret_bh):
		ret_bh.queue_free()
	ret_bh = null
	ret_mat = null
func _build_space() -> void:
	_found("space")
	space_built = true
	space = true
	space_said = 0
	_clear_things()
	_rift_remove()
	_clear_bh_debris()
	bh_spawn_t = 0.0
	# finding the secret patches you up a little
	health = mini(health + 1, max_hp())
	dist = 0.0
	px = 0.0
	ly = 0.0
	vly = 0.0
	vx = 0.0
	next_z = -160.0
	sky_root.visible = false
	canopy.visible = false
	if space_root == null:
		_build_space_world()
	space_root.visible = true
	space_stars.visible = true
	buddy.position = Vector3(px + 1.6, sky_alt() - 3.6, -dist - 7.5)

func _build_space_world() -> void:
	# the starfield: points in two meshes (one draw call each), far beyond everything, riding along with you
	space_stars = Node3D.new()
	world.add_child(space_stars)
	for big in [false, true]:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_POINTS)
		var n: int = (300 if big else 1400) / (2 if lite else 1)
		for i in n:
			var v := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1))
			if v.length() < 0.05:
				continue
			var hue := randf_range(0.55, 0.7) if randf() < 0.7 else randf_range(0.05, 0.12)
			st.set_color(Color.from_hsv(hue, randf_range(0.0, 0.35), randf_range(0.55, 1.0)))
			st.add_vertex(v.normalized() * 7000.0)
		var sm := StandardMaterial3D.new()
		sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sm.vertex_color_use_as_albedo = true
		sm.use_point_size = true
		sm.point_size = 3.5 if big else 2.0
		sm.disable_fog = true
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		mi.material_override = sm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		space_stars.add_child(mi)
	space_root = Node3D.new()
	world.add_child(space_root)
	# a ringed gas giant off to the left, slowly sliding past as you glide
	space_planet = Node3D.new()
	space_planet.position = Vector3(-3600.0, -700.0, -5600.0)
	space_planet.rotation = Vector3(0.35, 0.0, 0.25)
	space_root.add_child(space_planet)
	var ps := SphereMesh.new()
	ps.radius = 1000.0
	ps.height = 2000.0
	ps.radial_segments = 40
	ps.rings = 20
	_mi(ps, Vector3.ZERO, _mat(Color8(206, 150, 104), "strata", 0.004), space_planet, false)
	var ring := TorusMesh.new()
	ring.inner_radius = 1350.0
	ring.outer_radius = 2100.0
	ring.rings = 64
	ring.ring_segments = 4
	var ring_m := _unshaded(Color(0.86, 0.74, 0.58, 0.45))
	ring_m.disable_fog = true
	_mi(ring, Vector3.ZERO, ring_m, space_planet, false).scale = Vector3(1.0, 0.02, 1.0)
	var ms := SphereMesh.new()
	ms.radius = 150.0
	ms.height = 300.0
	ms.radial_segments = 20
	ms.rings = 10
	_mi(ms, Vector3(2600.0, 600.0, -4800.0), _mat(Color8(170, 168, 160), "noise", 0.02), space_root, false)
	# the black hole at the end of the glide, straight ahead, getting bigger the closer you get.
	# Built from the same low-poly pieces as everything else (so each look styles it): a ball of
	# pure black, a tilted accretion disc of glowing rings turning at their own speeds with clumps
	# riding round, a thin bright photon ring hugging the edge, the far side's light bent round
	# behind it, and jets out of its poles. The whole thing turns to keep facing you.
	space_bh = Node3D.new()
	space_bh.position = Vector3(0.0, sky_path(SPACE_LEN) - 150.0, -(SPACE_LEN + 1400.0))
	space_root.add_child(space_bh)
	bh_spin = []
	var hole := SphereMesh.new()
	hole.radius = BH_R
	hole.height = BH_R * 2.0
	hole.radial_segments = 24
	hole.rings = 12
	var black := _unshaded(Color(0, 0, 0, 1))
	black.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	black.disable_fog = true
	_mi(hole, Vector3.ZERO, black, space_bh, false)
	var disc := Node3D.new()
	disc.rotation = Vector3(0.22, 0.0, 0.35)
	space_bh.add_child(disc)
	# [inner, outer (in black hole radii), colour, glow, turn speed]
	var bands := [[1.25, 1.65, Color8(232, 236, 255), 2.2, 0.55], [1.65, 2.25, Color8(150, 128, 255), 1.5, 0.32], [2.25, 3.1, Color8(84, 52, 176), 0.9, 0.18]]
	for b in bands:
		var band_node := Node3D.new()
		disc.add_child(band_node)
		var t := TorusMesh.new()
		t.inner_radius = BH_R * b[0]
		t.outer_radius = BH_R * b[1]
		t.rings = 40
		t.ring_segments = 4
		_mi(t, Vector3.ZERO, _mat(b[2], "noise", 0.01, b[3]), band_node, false).scale = Vector3(1.0, 0.05, 1.0)
		var clump := _mat((b[2] as Color).lightened(0.35), "noise", 0.05, b[3] + 0.6)
		var nc := 6 if lite else 10
		for i in nc:
			var a := TAU * i / nc + randf() * 0.4
			var rr := BH_R * randf_range(b[0], b[1])
			var ck := _mi(_rock_mesh(BH_R * randf_range(0.05, 0.1)), Vector3(cos(a) * rr, 0.0, sin(a) * rr), clump, band_node, false)
			ck.rotation.y = -a
			ck.scale = Vector3(1.0, 0.45, 2.6)
		bh_spin.append([band_node, b[4]])
	# jets blasting out of both poles
	var jet := _glow_mat(Color(0.7, 0.78, 1.0, 0.55))
	for sg in [-1.0, 1.0]:
		_along(_taper(BH_R * 0.14, BH_R * 0.02, 1.0, 6), Vector3(0.0, sg * BH_R * 0.9, 0.0), Vector3(0.0, sg * BH_R * 5.5, 0.0), jet, disc)
	# the far side of the disc, its light bent up over the top and down under the bottom
	var lens := TorusMesh.new()
	lens.inner_radius = BH_R * 1.04
	lens.outer_radius = BH_R * 1.6
	lens.rings = 40
	lens.ring_segments = 4
	var lm := _mi(lens, Vector3(0.0, 0.0, BH_R * 0.25), _mat(Color8(136, 116, 250), "noise", 0.01, 1.2), space_bh, false)
	lm.rotation.x = PI * 0.5
	lm.scale = Vector3(1.0, 0.04, 1.0)
	# the photon ring: a thin, blinding edge round the black
	var ph := TorusMesh.new()
	ph.inner_radius = BH_R * 0.99
	ph.outer_radius = BH_R * 1.06
	ph.rings = 48
	ph.ring_segments = 4
	var pr := _unshaded(Color(0.86, 0.9, 1.0, 1.0))
	pr.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	pr.disable_fog = true
	var pm := _mi(ph, Vector3.ZERO, pr, space_bh, false)
	pm.rotation.x = PI * 0.5
	pm.scale = Vector3(1.0, 0.04, 1.0)
	# the pulsar beside it, being fed on: a blinding blue-white core in a glowing halo, flare
	# spikes, and two long thin beams shooting out of its poles that sweep slowly round
	space_nova = Node3D.new()
	space_root.add_child(space_nova)
	var core := SphereMesh.new()
	core.radius = BH_R * 0.22
	core.height = BH_R * 0.44
	core.radial_segments = 16
	core.rings = 8
	var hot := _unshaded(Color(0.95, 0.98, 1.0, 1.0))
	hot.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	hot.disable_fog = true
	_mi(core, Vector3.ZERO, hot, space_nova, false)
	var halo := SphereMesh.new()
	halo.radial_segments = 14
	halo.rings = 7
	nova_glow = []
	for k in 3:
		var g := _mi(halo, Vector3.ZERO, _glow_mat([Color(0.7, 0.85, 1.0, 0.55), Color(0.4, 0.6, 1.0, 0.3), Color(0.3, 0.4, 1.0, 0.15)][k]), space_nova, false)
		nova_glow.append([g, BH_R * (0.35 + k * 0.35)])
	# flare spikes: a long horizontal streak and a shorter cross
	nova_flare = Node3D.new()
	space_nova.add_child(nova_flare)
	var flare := _glow_mat(Color(0.55, 0.7, 1.0, 0.45))
	_box(Vector3(BH_R * 4.0, BH_R * 0.025, BH_R * 0.025), Vector3.ZERO, flare, nova_flare)
	_box(Vector3(BH_R * 0.025, BH_R * 1.6, BH_R * 0.025), Vector3.ZERO, flare, nova_flare)
	var d1 := _box(Vector3(BH_R * 1.8, BH_R * 0.02, BH_R * 0.02), Vector3.ZERO, flare, nova_flare)
	d1.rotation.z = 0.6
	var d2 := _box(Vector3(BH_R * 1.8, BH_R * 0.02, BH_R * 0.02), Vector3.ZERO, flare, nova_flare)
	d2.rotation.z = -0.6
	# the beams, out of both magnetic poles; the axis is tilted and spins round, so they sweep
	nova_shell = Node3D.new()
	space_nova.add_child(nova_shell)
	var beam_axis := Node3D.new()
	beam_axis.rotation = Vector3(0.0, 0.0, 0.55)
	nova_shell.add_child(beam_axis)
	var beam := _glow_mat(Color(0.6, 0.78, 1.0, 0.7))
	var beam_soft := _glow_mat(Color(0.35, 0.5, 1.0, 0.25))
	for sg in [-1.0, 1.0]:
		_along(_taper(BH_R * 0.05, BH_R * 0.008, 1.0, 6), Vector3(0.0, sg * BH_R * 0.2, 0.0), Vector3(0.0, sg * BH_R * 14.0, 0.0), beam, beam_axis)
		_along(_taper(BH_R * 0.16, BH_R * 0.03, 1.0, 6), Vector3(0.0, sg * BH_R * 0.2, 0.0), Vector3(0.0, sg * BH_R * 8.0, 0.0), beam_soft, beam_axis)
		# bright knots running out along the beam
		for k in 3:
			var kn := _mi(_ball(BH_R * 0.04, 6), Vector3(0.0, sg * BH_R * (2.5 + k * 3.2), 0.0), hot, beam_axis, false)
			kn.scale = Vector3(1.0, 2.5, 1.0)
	# chunks of its glowing gas, for the stream into the black hole
	gas_mesh = _rock_mesh(BH_R * 0.045)
	gas_mat = _mat(Color8(150, 190, 255), "noise", 0.05, 1.8)

func _glow_mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = c
	m.disable_fog = true
	return m

# the black hole turns to keep facing you, its rings spin, and the supernova seethes
func _animate_space_bh(dt: float) -> void:
	var me := Vector3(px, sky_alt(), -dist)
	space_bh.look_at(me, Vector3.UP)
	for s in bh_spin:
		(s[0] as Node3D).rotation.y += s[1] * dt
	# the pulsar sits just behind the black hole, up and to its right as you see it, and stays
	# in view the whole way in (its offset and size follow your distance)
	var c := space_bh.global_position
	var d := maxf(me.distance_to(c), BH_R * 2.0)
	var fwd := (c - me) / d
	var right := fwd.cross(Vector3.UP).normalized()
	var up := right.cross(fwd)
	space_nova.global_position = c + right * d * 0.3 + up * maxf(d * 0.2, BH_R * 3.4) + fwd * BH_R * 3.0
	space_nova.scale = Vector3.ONE * clampf(2.2 * d / 2600.0, 0.9, 2.6)
	var tt := Time.get_ticks_msec() * 0.001
	nova_shell.rotation.y += dt * 0.6
	nova_flare.look_at(me, Vector3.UP)
	for i in nova_glow.size():
		(nova_glow[i][0] as Node3D).scale = Vector3.ONE * nova_glow[i][1] * (1.0 + 0.12 * maxf(0.0, sin(tt * 6.0)) + 0.04 * sin(tt * 2.1 + i))

# the black hole feeding: blobs of the supernova's gas are torn off its near side, arc across
# the gap, and join the spiral into the black hole (where _update_bh_debris stretches them out)
func _update_gas_stream(dt: float) -> void:
	var c := space_bh.global_position
	var me := Vector3(px, sky_alt(), -dist)
	var fwd := (me - c).normalized()
	var right := fwd.cross(Vector3.UP).normalized()
	var up := right.cross(fwd)
	var src := space_nova.global_position + (c - space_nova.global_position).normalized() * BH_R * 0.9
	var hand_a := 0.35
	var hand_r := BH_R * 2.0
	var dst := c + (right * cos(hand_a) + up * sin(hand_a)) * hand_r
	var ctrl := (src + dst) * 0.5 + up * BH_R * 0.9
	gas_spawn_t -= dt
	if gas_spawn_t <= 0.0:
		gas_spawn_t = 0.12 if lite else 0.06
		var n := MeshInstance3D.new()
		n.mesh = gas_mesh
		n.material_override = gas_mat
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		space_root.add_child(n)
		gas_stream.append([n, 0.0])
	var keep: Array = []
	for g in gas_stream:
		var n: Node3D = g[0]
		g[1] += dt / 2.5
		if g[1] >= 1.0:
			# into the spiral round the black hole
			bh_debris.append([n, hand_a, hand_r, hand_r])
			continue
		var t: float = g[1]
		var pos := src.lerp(ctrl, t).lerp(ctrl.lerp(dst, t), t)
		var ahead := src.lerp(ctrl, minf(t + 0.02, 1.0)).lerp(ctrl.lerp(dst, minf(t + 0.02, 1.0)), minf(t + 0.02, 1.0))
		n.position = pos
		if ahead.distance_to(pos) > 0.01:
			n.look_at(ahead, up)
		n.scale = Vector3(0.8, 0.8, 3.0 + 3.0 * t)
		keep.append(g)
	gas_stream = keep

func _space_teardown() -> void:
	var was := space
	space = false
	space_built = false
	if space_root != null:
		space_root.visible = false
		space_stars.visible = false
	_rift_remove()
	rift_armed = false
	if warp_mesh != null:
		warp_mesh.visible = false
	_clear_bh_debris()
	if was:
		black_rect.color = Color(0, 0, 0, 0)

# what's coming at you out here: asteroids, wrecked satellites, more saucers, the odd medkit
func _space_spawn(z: float, speed: float) -> void:
	if -z > BH_GRAB_AT - 100.0:
		return
	var r := randf()
	if r < 0.5:
		for k in randi_range(1, 3):
			_space_rock(z - k * randf_range(8.0, 16.0))
	elif r < 0.72:
		_space_junk(z)
	elif r < 0.86:
		var side := -1.0 if randf() < 0.5 else 1.0
		var T := randf_range(3.0, 4.0)
		var sz := -dist - speed * T - randf_range(300.0, 500.0)
		_spawn_ufo(Vector3(side * randf_range(60.0, 120.0), _sky_y(sz, randf_range(20.0, 60.0)), sz), T, speed)
	elif health < max_hp():
		_sky_kit(z)
	else:
		_space_rock(z)

func _space_rock(z: float) -> void:
	var x: float = clamp(px + randf_range(-10.0, 10.0), -13.0, 13.0)
	var h: float = clamp(ly + randf_range(-7.0, 7.0), -9.0, 9.0)
	var r := randf_range(1.4, 4.2)
	var a := _node(Vector3(x, _sky_y(z, h), z))
	var rk := _mi(_rock_mesh(r), Vector3.ZERO, _mat(Color8(118, 106, 98), "strata", 0.6), a)
	rk.scale = Vector3(randf_range(0.8, 1.3), randf_range(0.8, 1.3), randf_range(0.8, 1.3))
	a.rotation = Vector3(randf() * TAU, randf() * TAU, 0.0)
	var d := _add_thing("srock", a, x, z, r, r)
	d["r"] = r * 1.1
	d["spin"] = Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 0.8
	d["drift"] = Vector3(randf_range(-1.5, 1.5), randf_range(-0.8, 0.8), 0.0)

func _space_junk(z: float) -> void:
	var x: float = clamp(px + randf_range(-9.0, 9.0), -13.0, 13.0)
	var h: float = clamp(ly + randf_range(-6.0, 6.0), -9.0, 9.0)
	var s := _node(Vector3(x, _sky_y(z, h), z))
	_box(Vector3(1.6, 1.6, 2.0), Vector3.ZERO, _mat(Color8(214, 170, 70), "metal", 1.0), s)
	var panel := _mat(Color8(40, 64, 130), "windows", 2.0)
	for sg in [-1.0, 1.0]:
		_box(Vector3(4.2, 0.08, 1.5), Vector3(sg * 3.0, 0.0, 0.0), panel, s)
	_mi(_cyl(0.05, 1.6, 4), Vector3(0, 1.4, 0), _mat(Color8(200, 200, 210), "metal", 1.0), s)
	var d := _add_thing("sjunk", s, x, z, 3.0, 3.0)
	d["r"] = 2.6
	d["spin"] = Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 1.2
	d["drift"] = Vector3(randf_range(-2.0, 2.0), randf_range(-1.0, 1.0), 0.0)

# how strongly the black hole has hold of you (0 until near the end of the glide, 1 at the end)
func bh_grip() -> float:
	return clampf((dist - BH_GRAB_AT) / (SPACE_LEN - BH_GRAB_AT), 0.0, 1.0) if space else 0.0

func _update_space(dt: float) -> void:
	space_stars.position = Vector3(px, sky_alt(), -dist)
	space_planet.rotation.y += dt * 0.02
	if space_said == 0 and dist > 250.0:
		space_said = 1
		_say("A BLACK HOLE!")
		cap_t = 2.5
	elif space_said == 1 and dist > 900.0:
		space_said = 2
		_say("IT'S SWALLOWING EVERYTHING")
		cap_t = 2.5
	elif space_said == 2 and dist > BH_GRAB_AT:
		space_said = 3
		_say("IT'S PULLING YOU IN!")
		cap_t = 2.5
		a_thumps.append([0.0, 1.2, 0.0])
		_buzz(200)
	var g := bh_grip()
	if g > 0.0:
		shake = maxf(shake, 0.2 + 0.7 * g)
		if int(dist / 40.0) != int((dist - SKY_FWD * dt) / 40.0):
			a_thumps.append([0.0, 0.4 + 0.8 * g, 0.0])
	_animate_space_bh(dt)
	_update_gas_stream(dt)
	_update_bh_debris(dt)
	if dist >= SPACE_LEN:
		_start_bhfall()

# asteroids spiralling into the black hole: whirled round faster and faster as they fall in,
# stretched into long streaks toward it (spaghettified), and gone at the event horizon
func _update_bh_debris(dt: float) -> void:
	var c := space_bh.global_position
	var me := Vector3(px, sky_alt(), -dist)
	var fwd := (me - c).normalized()
	var right := fwd.cross(Vector3.UP).normalized()
	var up := right.cross(fwd)
	bh_spawn_t -= dt
	if bh_spawn_t <= 0.0:
		bh_spawn_t = randf_range(0.9, 1.5) * (1.8 if lite else 1.0)
		var n := Node3D.new()
		space_root.add_child(n)
		_mi(_rock_mesh(randf_range(12.0, 34.0)), Vector3.ZERO, _mat(Color8(150, 140, 205), "strata", 0.2, 0.5), n, false)
		var r0 := BH_R * randf_range(2.2, 2.9)
		bh_debris.append([n, randf() * TAU, r0, r0])
	var keep: Array = []
	for b in bh_debris:
		var n: Node3D = b[0]
		var s: float = clampf(1.0 - (b[2] - BH_R) / (b[3] - BH_R), 0.0, 1.0)
		b[1] += dt * (0.25 + 1.6 * s * s)
		b[2] -= dt * (BH_R * 0.15 + BH_R * 1.5 * s * s)
		if b[2] <= BH_R * 1.02:
			n.queue_free()
			continue
		n.position = c + (right * cos(b[1]) + up * sin(b[1])) * b[2]
		n.look_at(c, up)
		n.scale = Vector3(1.0 - 0.7 * s, 1.0 - 0.7 * s, 1.0 + 9.0 * s * s)
		keep.append(b)
	bh_debris = keep

func _clear_bh_debris() -> void:
	for b in bh_debris + gas_stream:
		if is_instance_valid(b[0]):
			b[0].queue_free()
	bh_debris.clear()
	gas_stream.clear()

func _space_atmosphere() -> void:
	var g := bh_grip()
	var fc := Color8(34, 18, 60).lerp(Color8(64, 52, 150), g * 0.7)
	env.fog_light_color = fc
	env.fog_density = 0.00006
	sky_mat.sky_horizon_color = fc
	sky_mat.ground_horizon_color = fc
	sky_mat.sky_top_color = Color8(3, 3, 12).lerp(Color(1, 1, 1), flash * 0.5)
	sky_mat.ground_bottom_color = Color8(4, 6, 18)
	sun.light_color = Color(1.0, 0.96, 0.9)
	sun.light_energy = sun_base() + flash * 1.5
	env.ambient_light_energy = amb_base() * 0.7 + flash * 0.9

# ---------------------------------------------------------------- volcano escape (dirt bike)
# you land at the foot of the erupting volcano, find a dirt bike and ride for your life back up
# a winding trail, away from the mountain. Seen over your shoulder, like the wingsuit glide.
# The trail runs toward +z from the landing site; t is the distance along it.
const BIKE_LEN := 1500.0
const CAR_LEN := 1500.0        # the drive out at the end, after the asteroid
const J_T := BIKE_LEN + CAR_LEN  # where the trail meets the main road: left for home, right for the main road
const HOME_OFF := -150.0         # your house, along the road to the left
var c_asked := false
var loop_n := 0                  # times round the loop this run (turning right): each one is harder
var diff_base := 0
var c_turn := 0                  # -1 home (left), +1 the main road (right)
var c_pick := 0                  # last choice since the question: -1 left, 1 right, 2 down (yield); 0 = nothing pressed, also yield
var ct_s := 0.0
var ct_v := 0.0
var ct_p0 := Vector3.ZERO
var home_k := 0.0
var ct_o := 0.0
var hs_seat := Vector3.ZERO
var hs_look := Vector3.ZERO
var hs_off := 0.0
var purple_k := 0.0
var hs_fx: Node3D = null         # rift, monster, black hole: built for the scene, freed after
var hs_rift: Node3D = null

# the sky opening: a black hole with a glowing accretion disc. The disc crosses in front of the
# shadow, and its far side is bent up over the top and down under the bottom by the gravity.
const BLACKHOLE_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled, depth_draw_never, blend_mix;
uniform vec4 sky : source_color = vec4(0.8, 0.2, 0.7, 1.0);

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
// fine concentric streaks that swirl round with time
float streaks(float r, float a) {
	float sw = a * 2.0 - TIME * 0.6 / max(r, 0.15);
	float n = noise(vec2(r * 38.0, sw)) * 0.6 + noise(vec2(r * 90.0, sw * 2.0)) * 0.4;
	return 0.5 + 0.7 * pow(n, 1.4) + 0.1 * sin(r * 220.0 + n * 6.0);
}
// glowing in the colours of the sky: deep shade -> the sky's own colour -> hot white-pink
vec3 fire(float k) {
	k = clamp(k, 0.0, 1.6);
	vec3 base = sky.rgb / max(max(sky.r, max(sky.g, sky.b)), 0.01);
	vec3 c = mix(base * 0.22, base * 0.9, smoothstep(0.0, 0.5, k));
	c = mix(c, mix(base, vec3(1.0), 0.45), smoothstep(0.5, 1.0, k));
	return mix(c, vec3(1.0, 0.94, 0.98), smoothstep(1.0, 1.6, k));
}
void fragment() {
	vec2 p = (UV - 0.5) * vec2(2.0, -2.0 * 1.9 / 3.2);
	float R = 0.2;
	float r = length(p);
	float a = atan(p.y, p.x);
	float inten = 0.0;
	// the disc seen almost edge-on: a thin flattened ring passing in front
	float e = length(vec2(p.x, p.y / 0.085));
	float band = smoothstep(0.26, 0.34, e) * (1.0 - smoothstep(0.55, 1.0, e));
	band *= 1.0 - smoothstep(0.0, 0.07, abs(p.y));
	inten = max(inten, band * streaks(e * 0.5, sign(p.y) * 0.5 + p.x));
	// the far side, lensed into a thick hump over the top
	if (p.y > 0.0) {
		float top = R + 0.03 + 0.5 * pow(clamp(p.y / r, 0.0, 1.0), 0.7);
		float hump = smoothstep(R + 0.01, R + 0.04, r) * (1.0 - smoothstep(top - 0.08, top, r));
		inten = max(inten, hump * streaks(r, a));
	}
	// and a thinner arc under the bottom
	if (p.y < -0.03) {
		float bot = R + 0.04 + 0.22 * pow(clamp(-p.y / r, 0.0, 1.0), 1.1);
		float arc = smoothstep(R + 0.01, R + 0.035, r) * (1.0 - smoothstep(bot - 0.05, bot, r));
		inten = max(inten, 0.85 * arc * streaks(r * 1.3, a));
	}
	// the thin photon ring right at the edge of the shadow
	inten = max(inten, 1.3 * (1.0 - smoothstep(0.0, 0.006, abs(r - R - 0.008))));
	// the side spinning toward you is brighter
	inten *= 1.0 + 0.45 * clamp(-p.x * 1.6, -0.6, 1.0);
	// the black shadow, with a dark halo around it
	float shadow = 1.0 - smoothstep(R - 0.004, R + 0.004, r);
	vec3 col = fire(inten) * smoothstep(0.02, 0.25, inten);
	float glow = smoothstep(0.9, 0.0, length(vec2(p.x * 0.7, p.y * 1.6))) * 0.35;
	float alpha = max(max(smoothstep(0.02, 0.3, inten), glow), 1.0 - smoothstep(R, R * 1.35, r));
	col += fire(0.3) * glow * (1.0 - smoothstep(0.02, 0.3, inten));
	col = mix(col, vec3(0.0), shadow * (1.0 - band));
	ALBEDO = col;
	ALPHA = clamp(alpha, 0.0, 1.0);
}
"""
var hs_mon: Node3D = null
var hs_hand: Node3D = null
var hs_arm: MeshInstance3D = null
var hs_shoulder: Node3D = null
var hs_tent: Array = []
var hs_bh: Node3D = null
var hs_grabbed := false
var hs_grab: Array = []          # the face tentacle that takes your family
var hs_me: Node3D = null         # you, small in the foreground with a flare
var hs_mist: CPUParticles3D = null
var hs_flare: OmniLight3D = null
var hs_house0 := Vector3.ZERO
var hs_gt: Array = []            # the tentacles that drag the house under
var j_house_pos := Vector3.ZERO
var hs_said := 0
var home_t := -1.0
var family: Array = []
var j_root: Node3D = null
var j_house: Node3D = null
var car_mode := false
var car_end := 0.0
var cnext := 0.0
var cmet_t := 0.0
var c_done := 0.0
var c_tip := 0.0
var car_lights: Array = []
var asteroid: Node3D = null
var ast_from := Vector3.ZERO
var ast_to := Vector3.ZERO
const BIKE_HW := 7.5           # how far you can steer off the trail's centre line
const CAR_HW := 11.0           # the car gets more of the flat road to swing across
const BIKE_TOP := 25.0         # top speed
const BIKE_HOP := 7.8
const BIKE_G := 22.0
var bike_on := false
var bike_world: Node3D = null
var bike: Node3D = null
var bike_wheels: Array = []
var bike_rider: Node3D = null
var bike_hide: Array = []       # your own head and body, hidden in first person
var bike_arms: Array = []
var bike_fp: Node3D = null      # the onboard view's cockpit: forks, clamp, dash, grips, your gloves
var bbuddy: Node3D = null       # your buddy on the other bike, leading the way
var bb_t := 0.0
var bb_lead := 14.0
var bb_bomb: Node3D = null      # the rock that gets your buddy at the very end
var bb_spot := Vector3.ZERO
var bb_off := 0.0
var bb_wheels: Array = []
var valley_parts: Array = []
var bthings: Array = []
var bt := 0.0                  # distance along the trail
var bpx := 0.0                 # sideways offset from the centre line, + is screen-right
var bvx := 0.0
var bpy := 0.0
var bvy := 0.0
var bspeed := 0.0
var b_air := false
var b_last_g := 0.0
var bike_t := 0.0              # time since you got on
var bike_from_land := false
var bnext := 0.0
var bstream_next := 0.0
var bkit_next := 0.0
var bike_offs: Array = []

# the terrain mesh's actual surface height (straight lines between its columns), so things on
# the steep slopes sit on the ground you see instead of under it
func _bike_mesh_h(off: float, t: float) -> float:
	for i in bike_offs.size() - 1:
		var a: float = bike_offs[i]
		var b: float = bike_offs[i + 1]
		if off >= a and off <= b:
			var f: float = (off - a) / maxf(b - a, 0.001)
			return lerpf(_bike_h(a, t), _bike_h(b, t), f)
	return _bike_h(off, t)
var bbomb_t := 3.0
var blava_t := 0.0             # the lava flow's front, along the trail
var blava: Node3D = null
var bike_done := 0.0
var bike_said_lava := false
var bcam_pos := Vector3.ZERO

func _bike_cx(t: float) -> float:
	if geode or bigfoot:
		return 0.0     # the cave and the forest lane run dead straight
	var k: float = clampf(t / 120.0, 0.0, 1.0)
	return (34.0 * sin(t * 0.004) + 12.0 * sin(t * 0.011 + 0.5) - 12.0 * sin(0.5)) * k

func _bike_trail(t: float) -> float:
	var k: float = clampf(t / 80.0, 0.0, 1.0)
	return (5.0 * sin(t * 0.013) + 2.5 * sin(t * 0.037 + 1.0) - 2.5 * sin(1.0) * 0.0) * k + 0.03 * maxf(t, 0.0)

func _bike_flat_w(t: float) -> float:
	# narrow trail through the hills; opens out into the plain around the volcano behind you
	return 14.0 + 260.0 * clampf(-t / 150.0, 0.0, 1.0) + 330.0 * clampf((t - (J_T - 160.0)) / 110.0, 0.0, 1.0)

func _bike_h(off: float, t: float) -> float:
	if geode:
		return GEO_Y   # flat cave floor
	if bigfoot:
		return BF_Y    # flat forest lane
	var d: float = absf(off)
	var w := _bike_flat_w(t)
	var rise: float = pow(maxf(0.0, d - w) / 90.0, 1.5) * 90.0
	var bumps: float = 4.0 * sin(t * 0.05 + off * 0.08) * clampf((d - w) / 30.0, 0.0, 1.0)
	return _bike_trail(maxf(t, 0.0)) + rise + bumps

# the ground under the wheels, including any dirt ramp you're on
func _bike_ground(off: float, t: float) -> float:
	var g := _bike_h(off, t)
	for d in bthings:
		if d.k == "ramp" and t > d.t0 and t < d.t0 + d.len and absf(off - d.off) < d.w * 0.5:
			g += d.hgt * (t - d.t0) / d.len
	return g

func _bike_pos(off: float, t: float, y: float) -> Vector3:
	# + offset is screen-right, which is world -x when you face +z
	return Vector3(_bike_cx(t) - off, y, LAND_Z + t)

func _build_bike_world() -> void:
	bike_world = Node3D.new()
	sky_root.add_child(bike_world)
	var offs: Array = []
	for o in [-420.0, -300.0, -210.0, -150.0, -105.0, -75.0, -52.0, -36.0, -26.0, -18.0, -14.0, -11.0, -8.0, -5.0, -2.5, 0.0]:
		offs.append(o)
	for i in range(offs.size() - 2, -1, -1):
		offs.append(-offs[i])
	bike_offs = offs
	var ts: Array = []
	var t := -1000.0
	while t < BIKE_LEN + CAR_LEN + 400.0:
		ts.append(t)
		t += 10.0 if t > -100.0 else 40.0
	var trail_c := Color8(150, 112, 74)
	var ash := Color8(96, 90, 86)
	var grass := [Color8(98, 146, 66), Color8(84, 132, 58), Color8(116, 152, 76)]
	var forest := Color8(52, 98, 50)
	var rock := Color8(118, 108, 100)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var vert := func(i: int, j: int) -> void:
		var o: float = offs[i]
		var tt: float = ts[j]
		var h := _bike_h(o, tt)
		var d: float = absf(o)
		var w := _bike_flat_w(tt)
		var n: float = vnoise.get_noise_2d(o * 2.0 + 300.0, tt * 2.0)
		var c: Color = grass[int(absf(n) * 9.0) % 3]
		if n > 0.2 and d > w + 10.0:
			c = forest
		if h - _bike_trail(maxf(tt, 0.0)) > 70.0 + 20.0 * n:
			c = rock
		if d < w + 4.0:
			c = ash
		if d < 6.0 and tt > -20.0 and tt < J_T:
			c = trail_c
		if tt < -60.0:
			c = Color8(96, 88, 82).lerp(c, 0.25)
		st.set_color(_pastelize(c))
		st.add_vertex(_bike_pos(o, tt, h))
	for j in ts.size() - 1:
		for i in offs.size() - 1:
			# facing +z with + offset toward -x: wind so the top faces up
			vert.call(i, j)
			vert.call(i + 1, j)
			vert.call(i + 1, j + 1)
			vert.call(i, j)
			vert.call(i + 1, j + 1)
			vert.call(i, j + 1)
	st.generate_normals()
	var tm := StandardMaterial3D.new()
	tm.vertex_color_use_as_albedo = true
	tm.vertex_color_is_srgb = true
	tm.roughness = 1.0
	tm.cull_mode = BaseMaterial3D.CULL_DISABLED
	if style == "ps1":
		tm.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	var terrain := MeshInstance3D.new()
	terrain.mesh = st.commit()
	terrain.material_override = tm
	bike_world.add_child(terrain)
	# pines along the hillsides
	var pine := CylinderMesh.new()
	pine.top_radius = 0.0
	pine.bottom_radius = 2.4
	pine.height = 10.0
	pine.radial_segments = 6
	pine.rings = 1
	var pm := StandardMaterial3D.new()
	pm.albedo_color = _pastelize(Color8(40, 84, 42))
	pm.roughness = 1.0
	pine.material = pm
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = pine
	var xf: Array = []
	var burnt: Array = []
	var flames: Array = []
	var cores: Array = []
	var want := 500 if lite else 1100
	var tries := 0
	while xf.size() < want and tries < want * 5:
		tries += 1
		var tt: float = randf_range(20.0, BIKE_LEN + CAR_LEN + 300.0)
		var o: float = randf_range(16.0, 200.0) * (-1.0 if randf() < 0.5 else 1.0)
		if absf(o) < _bike_flat_w(tt) + 8.0:
			continue
		if vnoise.get_noise_2d(o * 2.0 + 300.0, tt * 2.0) < -0.1 and randf() < 0.7:
			continue
		var sc: float = randf_range(0.7, 1.4)
		var hs: float = sc * randf_range(0.9, 1.3)
		var b := Basis.IDENTITY.scaled(Vector3(sc, hs, sc))
		var base := _bike_pos(o, tt, _bike_mesh_h(o, tt))
		if randf() < 0.22:
			# on fire: a scorched black tree wrapped in flames
			burnt.append(Transform3D(b, base + Vector3(0, 4.5 * hs, 0)))
			var fs: float = sc * randf_range(0.9, 1.3)
			flames.append(Transform3D(Basis.IDENTITY.scaled(Vector3(fs, hs * randf_range(0.9, 1.2), fs)), base + Vector3(0, 6.5 * hs, 0)))
			cores.append(Transform3D(Basis.IDENTITY.scaled(Vector3(fs * 0.55, hs * 0.7, fs * 0.55)), base + Vector3(0, 5.2 * hs, 0)))
		else:
			xf.append(Transform3D(b, base + Vector3(0, 4.5 * hs, 0)))
	mm.instance_count = xf.size()
	for i in xf.size():
		mm.set_instance_transform(i, xf[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	bike_world.add_child(mmi)
	var bpine := pine.duplicate() as CylinderMesh
	var bm := StandardMaterial3D.new()
	bm.albedo_color = Color8(30, 24, 22)
	bm.roughness = 1.0
	bpine.material = bm
	var flame := CylinderMesh.new()
	flame.top_radius = 0.0
	flame.bottom_radius = 2.6
	flame.height = 9.0
	flame.radial_segments = 6
	flame.rings = 1
	flame.material = _lava_mat(Color8(255, 100, 20), 2.2)
	var fcore := CylinderMesh.new()
	fcore.top_radius = 0.0
	fcore.bottom_radius = 2.2
	fcore.height = 8.0
	fcore.radial_segments = 6
	fcore.rings = 1
	fcore.material = _lava_mat(Color8(255, 210, 70), 2.6)
	for pair in [[bpine, burnt], [flame, flames], [fcore, cores]]:
		var m2 := MultiMesh.new()
		m2.transform_format = MultiMesh.TRANSFORM_3D
		m2.mesh = pair[0]
		var arr: Array = pair[1]
		m2.instance_count = arr.size()
		for i in arr.size():
			m2.set_instance_transform(i, arr[i])
		var mi2 := MultiMeshInstance3D.new()
		mi2.multimesh = m2
		bike_world.add_child(mi2)
	# the lava flow chasing you down the trail: a glowing sheet with a crusted, bubbling front
	blava = Node3D.new()
	bike_world.add_child(blava)
	_box(Vector3(90.0, 2.0, 400.0), Vector3(0, -0.4, -200.0), _lava_mat(Color8(255, 120, 24), 2.2), blava)
	for k in 9:
		var cr := _mi(_rock_mesh(randf_range(1.5, 3.0)), Vector3(randf_range(-30, 30), 0.6, randf_range(-60.0, -4.0)), _mat(Color8(40, 30, 28), "noise", 0.6), blava)
		cr.scale.y = 0.4
	for k in 7:
		var bl := _mi(_soft_ball(Color(1.0, 0.75, 0.2)), Vector3(-36.0 + k * 12.0, 0.6, 0.0), null, blava, false)
		bl.scale = Vector3(9.0, 3.0, 5.0)
	var smk := CPUParticles3D.new()
	smk.amount = 20 if lite else 40
	smk.lifetime = 3.0
	smk.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	smk.emission_box_extents = Vector3(40.0, 1.0, 4.0)
	smk.direction = Vector3.UP
	smk.spread = 15.0
	smk.initial_velocity_min = 4.0
	smk.initial_velocity_max = 8.0
	smk.gravity = Vector3(0, 1.0, 0)
	smk.scale_amount_min = 4.0
	smk.scale_amount_max = 9.0
	var sm2 := SphereMesh.new()
	sm2.radius = 0.5
	sm2.height = 1.0
	sm2.radial_segments = 6
	sm2.rings = 3
	sm2.material = _unshaded(Color(0.3, 0.27, 0.26, 0.6))
	smk.mesh = sm2
	blava.add_child(smk)
	if not lite:
		var gl := OmniLight3D.new()
		gl.light_color = Color(1.0, 0.45, 0.12)
		gl.light_energy = 3.0
		gl.omni_range = 40.0
		gl.position = Vector3(0, 6.0, 4.0)
		blava.add_child(gl)
	# the bike: a red dirt bike with knobbly wheels, nose toward +z, and you on it
	bike = Node3D.new()
	sky_root.add_child(bike)
	var red := _mat(Color8(214, 48, 36), "metal", 1.0)
	var dark := _mat(Color8(34, 34, 38), "metal", 1.0)
	var steel := _mat(Color8(170, 172, 178), "metal", 1.0)
	var tyre := _mat(Color8(26, 24, 24), "noise", 2.0)
	for zw in [-0.72, 0.72]:
		var wh := Node3D.new()
		wh.position = Vector3(0, 0.36, zw)
		bike.add_child(wh)
		var tc := _mi(_cyl(0.36, 0.2, 10), Vector3.ZERO, tyre, wh)
		tc.rotation.z = PI * 0.5
		for k in 3:
			var sp := _box(Vector3(0.06, 0.6, 0.05), Vector3.ZERO, steel, wh)
			sp.rotation.x = k * PI / 3.0
		bike_wheels.append(wh)
	_box(Vector3(0.18, 0.18, 1.1), Vector3(0, 0.62, 0.0), dark, bike)
	_box(Vector3(0.36, 0.34, 0.5), Vector3(0, 0.6, 0.0), steel, bike)
	_box(Vector3(0.4, 0.28, 0.6), Vector3(0, 0.86, 0.32), red, bike)
	_box(Vector3(0.3, 0.12, 0.7), Vector3(0, 0.98, -0.2), dark, bike)
	_box(Vector3(0.34, 0.08, 0.5), Vector3(0, 0.62, -0.75), red, bike)
	_box(Vector3(0.3, 0.08, 0.36), Vector3(0, 0.78, 0.82), red, bike)
	var fork := _box(Vector3(0.08, 0.7, 0.08), Vector3(0, 0.66, 0.66), steel, bike)
	fork.rotation.x = -0.35
	_box(Vector3(0.8, 0.05, 0.05), Vector3(0, 1.08, 0.56), dark, bike)
	_box(Vector3(0.24, 0.2, 0.06), Vector3(0, 0.98, 0.78), _mat(Color8(240, 236, 220), "skin", 1.0, 0.6), bike)
	_box(Vector3(0.1, 0.1, 0.5), Vector3(0.14, 0.42, -0.42), steel, bike)
	# the rider, leaning forward over the bars
	bike_rider = Node3D.new()
	bike.add_child(bike_rider)
	var suit := _mat(SLEEVE, "noise", 3.0)
	var glove := _mat(GLOVE, "noise", 6.0)
	var torso := _box(Vector3(0.44, 0.62, 0.26), Vector3(0, 1.36, -0.08), suit, bike_rider)
	torso.rotation.x = 0.55
	var helmet := _mi(_rock_mesh(0.2), Vector3(0, 1.74, 0.16), _mat(Color8(240, 200, 40), "metal", 1.0), bike_rider)
	helmet.scale = Vector3(1.0, 1.05, 1.15)
	var visor := _box(Vector3(0.28, 0.08, 0.06), Vector3(0, 1.72, 0.37), dark, bike_rider)
	bike_hide = [torso, helmet, visor]
	for sx in [-1.0, 1.0]:
		var arm := _box(Vector3(0.11, 0.11, 0.56), Vector3(sx * 0.27, 1.32, 0.3), suit, bike_rider)
		arm.rotation.x = 0.5
		var gl0 := _box(Vector3(0.13, 0.13, 0.13), Vector3(sx * 0.38, 1.1, 0.54), glove, bike_rider)
		bike_arms.append(arm)
		bike_arms.append(gl0)
		var thigh := _box(Vector3(0.15, 0.15, 0.5), Vector3(sx * 0.22, 1.0, 0.0), _mat(Color8(52, 58, 74), "noise", 3.0), bike_rider)
		thigh.rotation.x = 0.2
		bike_hide.append(thigh)
		var shin := _box(Vector3(0.14, 0.5, 0.14), Vector3(sx * 0.26, 0.66, 0.18), _mat(Color8(52, 58, 74), "noise", 3.0), bike_rider)
		shin.rotation.x = -0.25
		_box(Vector3(0.16, 0.12, 0.28), Vector3(sx * 0.27, 0.4, 0.24), dark, bike_rider)
	# your buddy: the same kind of bike, a blue one, with a white helmet
	bbuddy = bike.duplicate()
	sky_root.add_child(bbuddy)
	for c in bbuddy.get_children():
		if c is MeshInstance3D and (c as MeshInstance3D).material_override == red:
			(c as MeshInstance3D).material_override = _mat(Color8(40, 96, 210), "metal", 1.0)
	var brider: Node3D = bbuddy.get_child(bbuddy.get_child_count() - 1)
	for c in brider.get_children():
		if c is MeshInstance3D and (c as MeshInstance3D).material_override == suit:
			(c as MeshInstance3D).material_override = _mat(Color8(232, 120, 40), "noise", 3.0)
	(brider.get_child(1) as MeshInstance3D).material_override = _mat(Color8(240, 240, 236), "metal", 1.0)
	bb_wheels = [bbuddy.get_child(0), bbuddy.get_child(1)]
	# the cockpit as the onboard camera sees it (your bike only)
	bike_fp = Node3D.new()
	bike.add_child(bike_fp)
	var alu := _mat(Color8(176, 178, 186), "metal", 2.0)
	var black := _mat(Color8(22, 22, 26), "metal", 2.0)
	var gold := _mat(Color8(214, 168, 60), "metal", 2.0)
	for sx in [-1.0, 1.0]:
		var tube := _box(Vector3(0.075, 0.6, 0.075), Vector3(sx * 0.13, 0.9, 0.6), gold, bike_fp)
		tube.rotation.x = -0.35
		_box(Vector3(0.09, 0.06, 0.09), Vector3(sx * 0.13, 1.18, 0.5), alu, bike_fp)
		# bar ends: rubber grips, a lever reaching forward, your gloved hand wrapped round
		var grip := _mi(_cyl(0.04, 0.16, 8), Vector3(sx * 0.37, 1.13, 0.52), black, bike_fp)
		grip.rotation.z = PI * 0.5
		var lever := _box(Vector3(0.2, 0.025, 0.03), Vector3(sx * 0.33, 1.15, 0.6), alu, bike_fp)
		lever.rotation.y = sx * 0.25
		_box(Vector3(0.06, 0.05, 0.06), Vector3(sx * 0.24, 1.15, 0.53), black, bike_fp)
		var hand := _box(Vector3(0.12, 0.1, 0.13), Vector3(sx * 0.37, 1.15, 0.52), glove, bike_fp)
		hand.rotation.z = sx * 0.2
		var fore := _box(Vector3(0.1, 0.1, 0.5), Vector3(sx * 0.34, 1.27, 0.3), suit, bike_fp)
		fore.rotation.x = 0.46
		fore.rotation.y = -sx * 0.1
	_box(Vector3(0.82, 0.04, 0.045), Vector3(0, 1.13, 0.52), alu, bike_fp)
	_box(Vector3(0.38, 0.05, 0.17), Vector3(0, 1.21, 0.5), alu, bike_fp)
	_mi(_cyl(0.045, 0.04, 8), Vector3(0, 1.25, 0.5), black, bike_fp)
	for sx in [-0.07, 0.07]:
		_box(Vector3(0.06, 0.07, 0.07), Vector3(sx, 1.25, 0.53), black, bike_fp)
	# the little dash with its green screen, and the number plate beyond
	var dash := _box(Vector3(0.16, 0.08, 0.04), Vector3(0, 1.29, 0.6), black, bike_fp)
	dash.rotation.x = -0.6
	var lcd := _box(Vector3(0.12, 0.055, 0.01), Vector3(0, 1.3, 0.585), _mat(Color8(120, 220, 140), "skin", 1.0, 1.2), bike_fp)
	lcd.rotation.x = -0.6
	var plate := _box(Vector3(0.36, 0.3, 0.03), Vector3(0, 1.08, 0.82), _mat(Color8(240, 236, 220), "skin", 1.0, 0.3), bike_fp)
	plate.rotation.x = -0.3
	var num := _box(Vector3(0.05, 0.16, 0.01), Vector3(0, 1.09, 0.80), black, bike_fp)
	num.rotation.x = -0.3
	bike_fp.visible = false
	_build_junction()
	bike_world.visible = false
	bike.visible = false
	bbuddy.visible = false

func _bike_teardown() -> void:
	bike_on = false
	_geo_reset()
	_bf_reset()
	car_mode = false
	if asteroid != null and is_instance_valid(asteroid):
		asteroid.queue_free()
	asteroid = null
	if not car_lights.is_empty():
		_car_lights(false)
	if cockpit.visible:
		cockpit.visible = false
		_hold_hands(cam, Vector3(-0.11, -0.3, -0.5), Vector3(0.11, -0.3, -0.5), Vector3.ZERO)
	if bike_car != null and is_instance_valid(bike_car):
		bike_car.queue_free()
	bike_car = null
	if bike_rider != null:
		bike_rider.visible = true
	if bike_world != null:
		bike_world.visible = false
		bike.visible = false
		bbuddy.visible = false
	for p in valley_parts:
		if is_instance_valid(p):
			p.visible = true
	for d in bthings:
		if is_instance_valid(d.n):
			d.n.queue_free()
	bthings.clear()

# from_land: you've just touched down and the volcano is already going
func _begin_bike(from_land: bool) -> void:
	retry_level = "bike"
	if not from_land:
		_reset_run(state != "menu")
		health = max(health, 1)
		_set_level("sky")
		_reset_volcano()
		landed = true
		landed_t = 2.6
		px = 0.0
	if bike_world == null:
		_build_bike_world()
	bike_from_land = from_land
	_bike_setup(px)
	state = "bike"
	canopy.visible = false
	sky_wings.visible = false
	buddy.visible = false
	_say("THERE'S A DIRT BIKE!" if from_land else "ERUPTION! RIDE!")
	a_thumps.append([0.0, 0.8, 0.0])

func _bike_setup(start_x: float) -> void:
	bike_on = true
	for d in bthings:
		if is_instance_valid(d.n):
			d.n.queue_free()
	bthings.clear()
	for p in valley_parts:
		p.visible = false
	bike_world.visible = true
	bike.visible = true
	bbuddy.visible = true
	blava.visible = true
	car_mode = false
	bb_t = 14.0
	bb_lead = 14.0
	bb_off = 1.5
	for h in bike_hide:
		h.visible = false
	for a in bike_arms:
		a.visible = false
	bike_fp.visible = true
	bt = 0.0
	bpx = clampf(-start_x, -BIKE_HW, BIKE_HW)
	bvx = 0.0
	bpy = _bike_ground(bpx, 0.0)   # standing on the ground, not sunk into it
	bvy = 0.0
	bspeed = 0.0
	b_air = false
	b_last_g = 0.0
	bike_t = 0.0
	bnext = 70.0
	bstream_next = 40.0
	bkit_next = 140.0
	bbomb_t = 4.0 * DIFF_HAZ[difficulty]
	blava_t = -70.0
	bike_done = 0.0
	bike_said_lava = false
	bcam_pos = Vector3(start_x, 1.7, LAND_Z)
	_geo_reset()
	_arm_geode()
	_bike_place()

func _bike_place() -> void:
	var p := _bike_pos(bpx, bt, bpy)
	bike.position = p
	# face along the trail
	var ahead := _bike_pos(bpx, bt + 4.0, bpy)
	var yaw: float = atan2(ahead.x - p.x, ahead.z - p.z)
	# on the ground, tilt to the slope under the two wheels so neither sinks into it (even standing still)
	var slope := (_bike_ground(bpx, bt + 0.72) - _bike_ground(bpx, bt - 0.72)) / 1.44
	var pitch: float = -atan2(bvy, maxf(bspeed, 4.0)) if b_air else -atan2(slope, 1.0)
	bike.rotation = Vector3(clampf(pitch, -0.7, 0.7), yaw, clampf(bvx * 0.05, -0.45, 0.45))
	# keep the shared skydive variables pointing at you (lava bombs aim with them)
	px = p.x
	dist = -p.z
	chute_alt = p.y

func _update_bike(dt: float) -> void:
	bike_t += dt
	landed_t += dt
	_volcano_erupt(dt, landed_t)
	_update_bombs(dt)
	erupt_k = 0.0
	shake = maxf(shake - dt * 2.5, 0.0)
	invuln = max(invuln - dt, 0.0)
	hurt = max(hurt - dt * 1.5, 0.0)
	var going := bike_t > (3.6 if bike_from_land else 0.8)
	if bike_from_land and bike_t > 1.6 and bike_t - dt <= 1.6:
		_say("CLIMB ON!")
		cap_t = 1.6
		a_hits.append([0.0, 1.5])
	if bike_from_land and bike_t > 3.2 and bike_t - dt <= 3.2:
		a_thumps.append([0.0, 1.0, 0.0])
		_buzz(80)
	# steering and throttle (down brakes)
	var dir := _steer()
	if test_autorift and geo_mouth != null:
		dir = clampf((geo_side * GEO_OFF - bpx) * 0.8, -1.0, 1.0)
	if test_autorift and bf_gate != null:
		dir = clampf((bf_side * CAR_HW - bpx) * 0.8, -1.0, 1.0)
	var braking: bool = _h("d")
	var top: float = (28.0 if car_mode else BIKE_TOP) * DIFF_SPEED[difficulty] * (0.55 if braking else 1.0)
	if not going:
		top = 0.0
	if bike_done > 0.0 and not car_mode:
		top = 8.0
	if car_mode and c_done > 0.0:
		top = 12.0
	bspeed += (top - bspeed) * minf(1.0, dt * (1.4 if top > bspeed else 3.0))
	bvx += (dir * (19.0 if car_mode else 10.0) - bvx) * minf(1.0, dt * (7.5 if car_mode else (5.0 if not b_air else 1.5)))
	var hw: float = CAR_HW if car_mode else BIKE_HW
	bpx = clampf(bpx + bvx * dt, -hw, hw)
	if absf(bpx) >= hw:
		bvx = 0.0
	var t0 := bt
	bt += bspeed * dt
	# riding the ground, or flying off a crest or ramp
	var g := _bike_ground(bpx, bt)
	var g0 := _bike_ground(bpx, t0)
	var gv: float = (g - g0) / maxf(dt, 0.001)
	bvy -= BIKE_G * dt
	bpy += bvy * dt
	if bpy <= g:
		if b_air and bvy < -9.0:
			shake = max(shake, 0.6)
			a_thumps.append([0.0, 0.7, 0.0])
			_burst(_bike_pos(bpx, bt, g + 0.2), 8, Color8(150, 120, 90))
		bpy = g
		bvy = gv
		b_air = false
	else:
		b_air = bpy > g + 0.15
	b_last_g = (g - g0) / maxf(bt - t0, 0.01)
	_bike_place()
	for wh in bike_wheels:
		wh.rotation.x += bspeed * dt / 0.36
	bike_rider.position.y = 0.04 * sin(bike_t * 18.0) * (0.0 if b_air else bspeed / BIKE_TOP)
	if car_mode:
		_bf_fade_update(dt)
		if bigfoot:
			_bf_update(dt)
			_bike_things(dt)
			wheel.rotation.y = lerpf(wheel.rotation.y, -bvx * 0.09, 0.3)
			return
		_bf_gate_update(dt)
		_carrun_tail(dt)
		return
	_geo_fade_update(dt)
	if geode:
		_geo_update(dt)
		_bike_things(dt)
		_bike_buddy(dt)
		return
	_geo_mouth_update(dt)
	# the lava flow: always coming, a little slower than you at full speed
	var lava_v: float = BIKE_TOP * DIFF_SPEED[difficulty] * 0.86 * clampf((bike_t - 1.0) / 2.0, 0.0, 1.0)
	if bike_done > 0.0:
		lava_v = 0.0
	blava_t += lava_v * dt
	blava_t = maxf(blava_t, bt - 110.0)
	var lp := _bike_pos(0.0, blava_t, _bike_trail(maxf(blava_t, 0.0)) + 0.8)
	blava.position = lp
	var la := _bike_pos(0.0, blava_t + 5.0, 0.0)
	blava.rotation.y = atan2(la.x - lp.x, la.z - lp.z)
	var gap: float = bt - blava_t
	if gap < 30.0:
		shake = max(shake, 0.5 * (1.0 - gap / 30.0))
		hurt = max(hurt, 0.5 * (1.0 - gap / 30.0))
		if not bike_said_lava:
			bike_said_lava = true
			_say("THE LAVA'S RIGHT BEHIND YOU!")
	elif gap > 45.0:
		bike_said_lava = false
	if gap < 1.5 and bike_done <= 0.0:
		_end(false, "The lava flow caught you.")
		return
	_bike_spawn(dt)
	_bike_things(dt)
	_bike_buddy(dt)
	if bt >= BIKE_LEN and bike_done <= 0.0:
		_bike_end_start()

# ---- the ending: a last lava bomb throws you off the bike, you spot the red car from the
# valley, run to it, jump in and drive away. Safe at last.
var bike_car: Node3D = null
var be_t := 0.0
var be_eye0 := Vector3.ZERO      # your head when the bomb hits
var be_land := Vector3.ZERO      # where you end up on the ground
var be_bike0 := Vector3.ZERO
var be_bike1 := Vector3.ZERO
var be_kt := 0.0                 # the car's spot along the trail
var be_drive := 0.0              # how far you've driven
var be_said := 0

func _bike_end_start(quiet: bool = false) -> void:
	state = "bikeend"
	bike_done = 0.01
	invuln = 1e9
	be_t = 0.0
	be_said = 0
	if bb_bomb != null and is_instance_valid(bb_bomb):
		bb_bomb.queue_free()
	bb_bomb = null
	be_drive = 0.0
	be_eye0 = cam.position
	be_land = _bike_pos(bpx - 2.0, bt + 6.0, 0.0)
	be_land.y = _bike_h(bpx - 2.0, bt + 6.0) + 0.3
	be_bike0 = bike.position
	be_bike1 = _bike_pos(bpx - 6.0, bt + 10.0, _bike_h(bpx - 6.0, bt + 10.0) + 0.35)
	# clear the trail ahead
	for d in bthings:
		if is_instance_valid(d.n):
			d.n.queue_free()
		if d.has("mk") and is_instance_valid(d.mk):
			d.mk.queue_free()
	bthings.clear()
	# the blast, just off to your right
	if not quiet:
		var bp := _bike_pos(bpx + 3.0, bt + 3.0, _bike_h(bpx + 3.0, bt + 3.0))
		_burst(bp + Vector3(0, 1, 0), 50, Color8(255, 140, 40))
		_burst(bp + Vector3(0, 2, 0), 20, Color8(60, 52, 48))
		_sky_blast(bp + Vector3(0, 1.5, 0), 5.0)
		flash = 1.2
		shake = 2.0
		a_hits.append([0.0, 6.0])
		a_thumps.append([0.0, 1.8, 0.0])
		_buzz(600)
		_say("WHOA!")
	# the red car, parked at the side of the trail up ahead, keys in
	be_kt = bt + 28.0
	if bike_car != null and is_instance_valid(bike_car):
		bike_car.queue_free()
	bike_car = Node3D.new()
	bike_world.add_child(bike_car)
	_car_body(bike_car, _mat(Color8(214, 58, 48), "metal", 1.0))
	var cp := _bike_pos(-3.0, be_kt, _bike_h(-3.0, be_kt))
	var ca := _bike_pos(-3.0, be_kt + 4.0, 0.0)
	bike_car.position = cp
	bike_car.rotation.y = atan2(ca.x - cp.x, ca.z - cp.z) + 0.15

func _update_bike_end(dt: float) -> void:
	be_t += dt
	landed_t += dt
	_volcano_erupt(dt, landed_t)
	_update_bombs(dt)
	erupt_k = 0.0
	shake = maxf(shake - dt * 2.0, 0.0)
	var e := be_t
	_update_sky_things(dt, -dist)
	# your buddy makes for the car too, slowing as he gets near it...
	if bbuddy.visible:
		var stop_t: float = be_kt - 6.0
		var v: float = clampf((stop_t - bb_t) * 1.2, 0.0, 14.0)
		bb_t += v * dt
		bb_off = lerpf(bb_off, -1.0, minf(1.0, dt * 1.5))
		var bbp := _bike_pos(bb_off, bb_t, _bike_ground(bb_off, bb_t))
		bbuddy.position = bbp
		var bba := _bike_pos(bb_off, bb_t + 4.0, bbp.y)
		bbuddy.rotation = Vector3(0, atan2(bba.x - bbp.x, bba.z - bbp.z), 0)
		for wh in bb_wheels:
			wh.rotation.x += v * dt / 0.36
	# ...but a burning rock from the volcano is already coming down on him
	if e > 2.1 and bb_bomb == null and bbuddy.visible:
		bb_spot = _bike_pos(-1.0, be_kt - 6.0, _bike_h(-1.0, be_kt - 6.0))
		bb_bomb = Node3D.new()
		bike_world.add_child(bb_bomb)
		_mi(_rock_mesh(1.6), Vector3.ZERO, _lava_mat(Color8(255, 120, 30), 2.4), bb_bomb, false)
		_mi(_soft_ball(Color(1.0, 0.5, 0.15, 0.35)), Vector3.ZERO, null, bb_bomb, false).scale = Vector3.ONE * 5.0
		a_thumps.append([0.0, 0.8, 0.0])
	if bb_bomb != null and is_instance_valid(bb_bomb):
		var f: float = clampf((e - 2.1) / 1.5, 0.0, 1.0)
		var from := bb_spot + Vector3(30.0, 120.0, -160.0)
		bb_bomb.position = from.lerp(bb_spot, f) + Vector3(0, 40.0 * sin(PI * f) * 0.5, 0)
		bb_bomb.rotation += Vector3(3.0, 2.0, 1.0) * dt
		if f >= 1.0:
			bb_bomb.queue_free()
			bb_bomb = null
			bbuddy.visible = false
			_burst(bb_spot + Vector3(0, 1, 0), 60, Color8(255, 140, 40))
			_burst(bb_spot + Vector3(0, 2, 0), 24, Color8(60, 52, 48))
			_sky_blast(bb_spot + Vector3(0, 1.5, 0), 3.5)
			flash = 0.9
			shake = 1.8
			a_hits.append([0.0, 7.0])
			a_thumps.append([0.0, 2.0, 0.0])
			_buzz(500)
			_say("NO!")
			cap_t = 1.6
			var pool := Node3D.new()
			bike_world.add_child(pool)
			pool.position = bb_spot + Vector3(0, 0.08, 0)
			_mi(_cyl(1.0, 0.12, 12), Vector3.ZERO, _lava_mat(Color8(255, 150, 40), 2.0), pool, false).scale = Vector3(3.0, 1, 3.0)
			_mi(_rock_mesh(1.4), Vector3(0, 0.6, 0), _mat(Color8(40, 30, 28), "noise", 0.6), pool, false)
			var bd := _bike_add("rock", pool, be_kt - 6.0, -1.0)
			bd.done = true
	# the bike cartwheels off the trail and skids to a stop on its side
	var u: float = clampf(e / 1.1, 0.0, 1.0)
	bike.position = be_bike0.lerp(be_bike1, 1.0 - pow(1.0 - u, 2.0)) + Vector3(0, 2.0 * sin(PI * u), 0)
	bike.rotation = Vector3(bike.rotation.x, bike.rotation.y, lerpf(0.0, 1.5, u))
	bike.rotation.x = sin(u * PI) * 0.8
	for h in bike_hide:
		h.visible = true
	bike_fp.visible = false
	bike_rider.visible = false
	var door: Vector3 = bike_car.global_transform * Vector3(1.6, 0.0, 0.1)
	door.y = _bike_h(-3.0, be_kt) + 1.7
	var car_look: Vector3 = bike_car.global_transform * Vector3(0, 1.0, 0)
	var fwd := _bike_pos(0.0, bt + 20.0, _bike_h(0.0, bt + 20.0) + 1.0)
	if e < 1.0:
		# thrown through the air, tumbling
		var k := e / 1.0
		cam.position = be_eye0.lerp(be_land, k) + Vector3(0, 1.8 * sin(PI * k), 0)
		cam.look_at(fwd, Vector3.UP)
		cam.rotate_object_local(Vector3(1, 0, 0), -2.4 * k)
		cam.rotate_object_local(Vector3(0, 0, 1), 2.2 * k)
		if e > 0.9 and be_said == 0:
			be_said = 1
			shake = 1.4
			a_thumps.append([0.0, 1.4, 0.0])
			_burst(be_land, 10, Color8(150, 120, 90))
			_buzz(300)
	elif e < 2.0:
		# flat on your back, staring at the ash in the sky
		var k := (e - 1.0) / 1.0
		cam.position = be_land + Vector3(0, 0.05, 0)
		cam.look_at(be_land + (fwd - be_land).normalized() * 2.0 + Vector3(0, 8.0, 0), Vector3.UP)
		cam.rotate_object_local(Vector3(0, 0, 1), lerpf(0.9, 0.2, k))
	elif e < 3.0:
		# getting up, turning to see the car
		var k := _smooth((e - 2.0) / 1.0)
		cam.position = be_land + Vector3(0, lerpf(0.05, 1.4, k), 0)
		var up_look := be_land + (fwd - be_land).normalized() * 2.0 + Vector3(0, 8.0, 0)
		cam.look_at(up_look.lerp(car_look, k), Vector3.UP)
		if e > 2.2 and be_said == 1:
			be_said = 2
			_say("A CAR!")
			a_thumps.append([0.0, 0.6, 0.0])
	elif e < 6.0:
		# run for it (glancing at your buddy as the rock comes down)
		var k := _smooth((e - 3.0) / 3.0)
		var watch: float = clampf(1.0 - absf(e - 3.6) / 0.8, 0.0, 1.0)
		car_look = car_look.lerp(bb_spot + Vector3(0, 1.0, 0), watch)
		var start := be_land + Vector3(0, 1.4, 0)
		var pos := start.lerp(door, k)
		pos.y = maxf(pos.y, _bike_h(0.0, bt + 6.0 + (be_kt - bt - 6.0) * k) + 1.5)
		cam.position = pos + Vector3(0, absf(sin(e * 9.0)) * 0.1, 0)
		cam.look_at(car_look, Vector3.UP)
		cam.rotate_object_local(Vector3(0, 0, 1), sin(e * 9.0) * 0.03)
		if fmod(e, 0.35) < dt:
			a_thumps.append([0.0, 0.25, 0.0])
	elif e < 6.7:
		# in through the door and behind the wheel
		var k := _smooth((e - 6.0) / 0.7)
		var seat: Vector3 = bike_car.global_transform * Vector3(0.34, 1.25, -0.1)
		cam.position = door.lerp(seat, k)
		var ahead: Vector3 = bike_car.global_transform * Vector3(0.34, 1.0, 12.0)
		cam.look_at(car_look.lerp(ahead, k), Vector3.UP)
		if k > 0.6 and bike_car.visible:
			bike_car.visible = false
			cockpit.visible = true
			for a in hands:
				a.visible = true
			_hold_hands(wheel, Vector3(-0.15, 0.1, 0.02), Vector3(0.15, 0.1, 0.02), Vector3(-60, 0, 0))
			a_thumps.append([0.0, 0.8, 0.0])
			_car_lights(true)
			run_left.erase("car")
			retry_level = "car"
			_say("FINAL LEVEL: THE ROAD HOME")
			cap_t = 2.6
			flash = maxf(flash, 0.5)
	else:
		# floor it up the trail, away from the volcano
		var v: float = minf(30.0, (e - 6.7) * 10.0)
		be_drive += v * dt
		var ct: float = be_kt + be_drive
		var off: float = lerpf(-3.0, 0.0, clampf(be_drive / 25.0, 0.0, 1.0))
		var pos := _bike_pos(off, ct, _bike_h(off, ct) + 1.25)
		cam.position = pos + Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * 0.01 * v / 30.0
		var ahead := _bike_pos(off * 0.5, ct + 14.0, _bike_h(0.0, ct + 14.0) + 1.0)
		if asteroid != null and is_instance_valid(asteroid):
			# your eyes go up to it as it comes in
			ahead = ahead.lerp(pos + (asteroid.position - pos).normalized() * 14.0, 0.45 * clampf((e - 9.6) / 0.8, 0.0, 1.0))
		cam.look_at(ahead, Vector3.UP)
		wheel.rotation.y = sin(e * 1.3) * 0.15
		if e > 8.0 and be_said == 2:
			be_said = 3
			_say("SAFE AT LAST")
			cap_t = 2.0
		# ...a giant asteroid comes down out of the sky right in front of you
		if e > 9.6 and asteroid == null and be_said == 3:
			be_said = 4
			var it: float = ct + 380.0
			var io: float = 70.0 * (-1.0 if randf() < 0.5 else 1.0)
			ast_to = _bike_pos(io, it, _bike_mesh_h(io, it))
			ast_from = ast_to + Vector3(-60.0, 700.0, 0.0) + (_bike_pos(0.0, it + 1100.0, 0.0) - _bike_pos(0.0, it, 0.0))
			asteroid = Node3D.new()
			bike_world.add_child(asteroid)
			asteroid.position = ast_from
			_mi(_rock_mesh(28.0), Vector3.ZERO, _nofog(Color(0.3, 0.2, 0.16)), asteroid, false)
			_mi(_soft_ball(Color(1.0, 0.55, 0.15, 0.5)), Vector3.ZERO, _nofog(Color(1.0, 0.55, 0.15, 0.5)), asteroid, false).scale = Vector3.ONE * 80.0
			_mi(_soft_ball(Color(1.0, 0.9, 0.5, 0.7)), Vector3.ZERO, _nofog(Color(1.0, 0.9, 0.5, 0.7)), asteroid, false).scale = Vector3.ONE * 56.0
			var tail := _mi(_cone(40.0, 700.0, 10), Vector3.ZERO, _nofog(Color(1.0, 0.5, 0.12, 0.55)), asteroid, false)
			tail.set_meta("tail", true)
			a_hits.append([0.0, 4.0])
			a_thumps.append([0.0, 1.0, 0.0])
		if e > 10.0 and be_said == 4:
			be_said = 5
			_say("ASTEROID!")
			cap_t = 2.0
		if asteroid != null and is_instance_valid(asteroid):
			var f: float = clampf((e - 9.6) / 2.6, 0.0, 1.0)
			asteroid.position = ast_from.lerp(ast_to, f * f)
			var dirv: Vector3 = (ast_to - ast_from).normalized()
			for c in asteroid.get_children():
				if c.has_meta("tail"):
					# point the tail back up the way it came
					(c as Node3D).look_at_from_position(asteroid.position - dirv * 350.0, asteroid.position, Vector3.UP)
					(c as Node3D).rotate_object_local(Vector3(1, 0, 0), -PI * 0.5)
			shake = maxf(shake, 0.5 * f)
			if f >= 1.0:
				asteroid.queue_free()
				asteroid = null
				_car_boom(ast_to, 1.0)
				flash = 2.2
				shake = 2.8
				a_hits.append([0.0, 10.0])
				a_thumps.append([0.0, 2.4, 0.0])
				a_thumps.append([0.3, 2.0, 0.0])
				_buzz(1200)
		# a moment later you've got the wheel
		if e > 13.2 and be_said == 5:
			be_said = 6
			_start_carrun(ct, off, v)
			return
	cam.fov = lerp(cam.fov, 78.0, minf(1.0, dt * 2.0))
	if e > 30.0:
		cockpit.visible = false
		_hold_hands(cam, Vector3(-0.11, -0.3, -0.5), Vector3(0.11, -0.3, -0.5), Vector3.ZERO)
		for a in hands:
			a.visible = false
		bike_rider.visible = true
		for h in bike_hide:
			h.visible = false
		for a in bike_arms:
			a.visible = true
		if bike_car != null and is_instance_valid(bike_car):
			bike_car.queue_free()
		bike_car = null
		_bike_teardown()
		_go_next()

# ---- the drive out: you steer the car up the trail through the end of the world
func _begin_car() -> void:
	retry_level = "car"
	_reset_run(state != "menu")
	health = max(health, 1)
	_set_level("sky")
	_reset_volcano()
	landed = true
	landed_t = 20.0
	px = 0.0
	if bike_world == null:
		_build_bike_world()
	_bike_setup(0.0)
	bike_from_land = false
	bt = BIKE_LEN
	bike_t = 5.0
	blava_t = -1e6
	_bike_place()
	_bike_end_start(true)
	# skip the crash: you're already behind the wheel
	flash = 1.0
	shake = 0.0
	be_t = 6.7
	be_said = 2
	bike.visible = false
	bbuddy.visible = false
	bike_rider.visible = false
	bike_car.visible = false
	cockpit.visible = true
	for a in hands:
		a.visible = true
	_hold_hands(wheel, Vector3(-0.15, 0.1, 0.02), Vector3(0.15, 0.1, 0.02), Vector3(-60, 0, 0))
	_car_lights(true)
	for d in things:
		if is_instance_valid(d.n):
			d.n.queue_free()
	things.clear()
	_say("FINAL LEVEL: THE ROAD HOME")
	cap_t = 2.6

func _start_carrun(ct: float, off: float, v: float) -> void:
	state = "carrun"
	car_mode = true
	invuln = 0.0
	bt = ct
	bpx = off
	bvx = 0.0
	bspeed = v
	bpy = _bike_h(bpx, bt)
	bvy = 0.0
	b_air = false
	car_end = J_T - 28.0
	c_asked = false
	c_turn = 0
	c_pick = 0
	home_k = 0.0
	home_t = -1.0
	cnext = bt + 70.0
	cmet_t = 2.5
	c_done = 0.0
	bkit_next = bt + 220.0
	bike.visible = false
	bbuddy.visible = false
	blava.visible = false
	bike_from_land = false
	_say("DRIVE!")
	cap_t = 1.6
	c_tip = 2.0
	_bf_reset()
	_arm_bigfoot()
	_bike_place()

# a huge, non-damaging explosion: fireball, rising column, ring of dust
func _car_boom(pos: Vector3, size: float) -> void:
	var n := Node3D.new()
	bike_world.add_child(n)
	n.position = pos
	var fb := _mi(_soft_ball(Color(1.0, 0.5, 0.1, 0.9)), Vector3.ZERO, null, n, false)
	var core := _mi(_soft_ball(Color(1.0, 0.9, 0.5)), Vector3.ZERO, null, n, false)
	var col: Array = []
	for k in 6:
		col.append(_mi(_soft_ball(Color(0.24, 0.2, 0.19, 0.85)), Vector3.ZERO, null, n, false))
	var ring := _mi(_soft_ball(Color(0.6, 0.5, 0.42, 0.6)), Vector3.ZERO, null, n, false)
	_burst(pos + Vector3(0, 10, 0), 60, Color8(255, 140, 40))
	var d := _bike_add("boom", n, bt + 1e5, 0.0)
	d["fb"] = fb
	d["core"] = core
	d["col"] = col
	d["ring"] = ring
	d["size"] = size

func _car_spawn(dt: float) -> void:
	var p: float = clampf((bt - (car_end - CAR_LEN + 200.0)) / CAR_LEN, 0.0, 1.0)
	while cnext < bt + 200.0 and cnext < J_T - 230.0:
		var r := randf()
		if r < 0.42:
			_car_cloud(cnext)
		elif r < 0.56:
			# a slalom: one comes down on one side, the next on the other
			var sd := -1.0 if randf() < 0.5 else 1.0
			_car_cloud(cnext, sd)
			_car_cloud(cnext + randf_range(34.0, 42.0), -sd)
			cnext += 40.0
		elif r < 0.74:
			var side := -1.0 if randf() < 0.5 else 1.0
			_bike_crack(cnext, 6.5, side * (BIKE_HW - 2.5), true)
		elif r < 0.88:
			var side2 := -1.0 if randf() < 0.5 else 1.0
			_bike_crack(cnext, 6.0, side2 * (BIKE_HW - 2.5), false)
		else:
			_bike_rock(cnext)
			_bike_rock(cnext + randf_range(5.0, 10.0))
		cnext += lerp(75.0, 55.0, p) * randf_range(0.85, 1.2) * DIFF_GAP[difficulty]
	while bkit_next < bt + 160.0 and bkit_next < J_T - 230.0:
		_bike_kit(bkit_next)
		bkit_next += randf_range(140.0, 200.0) / DIFF_GAP[difficulty]
	# more of them coming down ahead of you
	cmet_t -= dt
	if cmet_t <= 0.0 and bt < J_T - 260.0:
		cmet_t = randf_range(1.8, 3.2) * DIFF_HAZ[difficulty]
		_bike_bomb(true)

# an asteroid: a red warning ring on one side of the road, then it comes screaming down out
# of the sky and leaves a burning crater you have to steer round (kept as kind "cloud")
func _car_cloud(t: float, force_side: float = 0.0) -> void:
	var side := -1.0 if randf() < 0.5 else 1.0
	if force_side != 0.0:
		side = force_side
	var cover: float = randf_range(0.38, 0.5) * 2.0 * CAR_HW
	var oc: float = side * CAR_HW - side * cover * 0.5
	var to := _bike_pos(oc, t, _bike_mesh_h(oc, t))
	var n := Node3D.new()
	bike_world.add_child(n)
	n.position = to
	var rad: float = cover * 0.5 + 1.0
	# the warning ring where it will land
	var warn := _mi(_cyl(1.0, 0.04, 24), Vector3(0, 0.2, 0), _nofog(Color(1.0, 0.15, 0.08, 0.35)), n, false)
	warn.scale = Vector3(rad, 1, rad * 0.9)
	# the rock itself, burning as it falls
	var rock := Node3D.new()
	bike_world.add_child(rock)
	var rr: float = cover * 0.32
	var body := _mi(_rock_mesh(rr), Vector3.ZERO, _lava_mat(Color8(120, 70, 50), 1.2), rock, false)
	body.scale = Vector3(1.0, 1.25, 0.9)
	_mi(_rock_mesh(rr * 1.05), Vector3(rr * 0.2, rr * 0.25, 0), _mat(Color8(60, 52, 50), "noise", 2.0), rock, false).scale = Vector3(0.8, 1.0, 0.85)
	_mi(_soft_ball(Color(1.0, 0.55, 0.15, 0.55)), Vector3.ZERO, _nofog(Color(1.0, 0.55, 0.2, 0.45)), rock, false).scale = Vector3.ONE * rr * 3.2
	_mi(_soft_ball(Color(1.0, 0.85, 0.5, 0.7)), Vector3.ZERO, _nofog(Color(1.0, 0.85, 0.5, 0.6)), rock, false).scale = Vector3.ONE * rr * 2.2
	if not lite:
		var tr := CPUParticles3D.new()
		tr.amount = 40
		tr.lifetime = 1.4
		tr.local_coords = false
		tr.gravity = Vector3(0, 3, 0)
		tr.initial_velocity_min = 0.0
		tr.initial_velocity_max = 2.0
		tr.scale_amount_min = rr * 1.5
		tr.scale_amount_max = rr * 3.0
		var tm := SphereMesh.new()
		tm.radius = 0.5
		tm.height = 1.0
		tm.radial_segments = 6
		tm.rings = 3
		tm.material = _unshaded(Color(0.32, 0.26, 0.24, 0.55))
		tr.mesh = tm
		rock.add_child(tr)
	var from := to + Vector3(side * -70.0, 300.0, 0.0) + (_bike_pos(0.0, t + 200.0, 0.0) - _bike_pos(0.0, t, 0.0))
	rock.position = from
	# the crater it leaves, hidden until it lands
	var crater := Node3D.new()
	n.add_child(crater)
	crater.visible = false
	_mi(_cyl(1.0, 0.1, 18), Vector3(0, 0.12, 0), _mat(Color8(30, 24, 22), "noise", 2.0), crater, false).scale = Vector3(rad, 1, rad * 0.9)
	_mi(_cyl(1.0, 0.12, 18), Vector3(0, 0.14, 0), _lava_mat(Color8(255, 110, 30), 2.2), crater, false).scale = Vector3(rad * 0.55, 1, rad * 0.5)
	for k in 12:
		var a: float = TAU * k / 12.0 + randf() * 0.3
		var lump := _mi(_rock_mesh(rad * randf_range(0.16, 0.24)), Vector3(cos(a) * rad, 0.3, sin(a) * rad * 0.9), _mat(Color8(54, 44, 40), "noise", 2.0), crater)
		lump.scale = Vector3(1.0, 0.6, 1.0)
	var core := _mi(_rock_mesh(rr * 0.8), Vector3(0, rr * 0.25, 0), _lava_mat(Color8(255, 120, 40), 2.0), crater, false)
	core.scale = Vector3(1.0, 0.7, 1.0)
	if not lite:
		var fire := CPUParticles3D.new()
		fire.amount = 36
		fire.lifetime = 1.2
		fire.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		fire.emission_sphere_radius = rad * 0.6
		fire.direction = Vector3.UP
		fire.spread = 12.0
		fire.gravity = Vector3(0, 4, 0)
		fire.initial_velocity_min = 2.0
		fire.initial_velocity_max = 5.0
		fire.scale_amount_min = 0.8
		fire.scale_amount_max = 2.2
		var fm := SphereMesh.new()
		fm.radius = 0.5
		fm.height = 1.0
		fm.radial_segments = 6
		fm.rings = 3
		fm.material = _nofog(Color(1.0, 0.5, 0.12, 0.7))
		fire.mesh = fm
		fire.position.y = 0.5
		crater.add_child(fire)
	var d := _bike_add("cloud", n, t, side)
	d["cover"] = cover
	d["roll"] = 0.0
	d["rock"] = rock
	d["from"] = from
	d["to"] = to
	d["warn"] = warn
	d["crater"] = crater

func _bike_cloud_update(d: Dictionary, dt: float) -> void:
	# it starts falling when you're close enough to see it come
	if bt > d.t0 - 170.0 and d.roll < 1.0:
		d.roll = minf(d.roll + dt / 2.6, 1.0)
		var rock: Node3D = d.rock
		var u: float = d.roll * d.roll
		rock.position = (d.from as Vector3).lerp(d.to, u)
		rock.rotation += Vector3(1.3, 0.7, 0.4) * dt
		if d.roll >= 1.0:
			rock.queue_free()
			(d.crater as Node3D).visible = true
			(d.warn as Node3D).visible = false
			var hit: Vector3 = d.to
			_burst(hit + Vector3(0, 2, 0), 50, Color8(255, 150, 50))
			_burst(hit + Vector3(0, 1, 0), 30, Color8(80, 66, 60))
			var near: float = absf(d.t0 - bt)
			flash = maxf(flash, clampf(1.0 - near / 140.0, 0.15, 0.7))
			shake = maxf(shake, clampf(1.6 - near / 90.0, 0.4, 1.4))
			a_hits.append([0.0, 5.0])
			a_thumps.append([0.0, 1.6, 0.0])
			_buzz(300)
	var warn: MeshInstance3D = d.warn
	if warn.visible:
		var pul: float = 0.25 + 0.25 * absf(sin(bike_t * (6.0 + 10.0 * d.roll)))
		(warn.material_override as StandardMaterial3D).albedo_color.a = pul

# your crashed car run is over: tidy up and move on
func _car_lights(on: bool) -> void:
	if car_lights.is_empty():
		for sx in [-0.55, 1.05]:
			var sp := SpotLight3D.new()
			sp.light_color = Color(1.0, 0.95, 0.82)
			sp.light_energy = 6.0
			sp.spot_range = 70.0
			sp.spot_angle = 26.0
			sp.spot_attenuation = 0.8
			sp.position = Vector3(sx, -0.6, -1.6)
			sp.rotation.x = -0.12
			cockpit.add_child(sp)
			car_lights.append(sp)
	for sp in car_lights:
		sp.visible = on

func _reset_home_scene() -> void:
	# the family goes back out front of the house
	if not family.is_empty():
		var house: Node3D = j_house
		var spots := [-0.72, 0.72, 0.0]
		for i in family.size():
			var f: Node3D = family[i][0]
			if house != null and f.get_parent() != house:
				f.get_parent().remove_child(f)
				house.add_child(f)
			f.position = Vector3(spots[i], 0, -11.5)
			f.rotation = Vector3.ZERO
	if j_house != null:
		j_house.position = j_house_pos
	hs_gt.clear()
	if hs_fx != null and is_instance_valid(hs_fx):
		hs_fx.queue_free()
	hs_fx = null
	hs_rift = null
	hs_mon = null
	rl_root = null
	rl_hole = null
	hs_hand = null
	hs_arm = null
	hs_shoulder = null
	hs_grab = []
	hs_me = null
	hs_flare = null
	hs_mist = null
	hs_bh = null
	hs_tent.clear()
	hs_grabbed = false

# the junction: the main road across the end of the trail, signs, and your house down the road
func _build_junction() -> void:
	j_root = Node3D.new()
	bike_world.add_child(j_root)
	var asphalt := _mat(Color8(64, 64, 70), "asphalt", 0.6)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	var o := -400.0
	while o < 400.0:
		var q := [_bike_pos(o, J_T - 4.5, _bike_h(o, J_T - 4.5) + 0.07), _bike_pos(o + 10.0, J_T - 4.5, _bike_h(o + 10.0, J_T - 4.5) + 0.07),
			_bike_pos(o, J_T + 4.5, _bike_h(o, J_T + 4.5) + 0.07), _bike_pos(o + 10.0, J_T + 4.5, _bike_h(o + 10.0, J_T + 4.5) + 0.07)]
		for tri in [[0, 2, 3], [0, 3, 1], [0, 3, 2], [0, 1, 3]]:
			for jj in tri:
				st.add_vertex(q[jj])
		o += 10.0
	_mi(st.commit(), Vector3.ZERO, asphalt, j_root, false)
	var yellow := _mat(Color8(240, 200, 60), "skin", 1.0, 0.3)
	o = -396.0
	while o < 396.0:
		_box(Vector3(3.0, 0.03, 0.2), _bike_pos(o, J_T, _bike_h(o, J_T) + 0.1), yellow, j_root)
		o += 7.0
	# the signs across the junction
	var post := _mat(Color8(150, 150, 156), "metal", 1.0)
	var green := _mat(Color8(30, 120, 64), "skin", 1.0, 0.9)
	for sg in [[-7.5, "< GO HOME"], [7.5, "CONTINUE >"]]:
		var sp := _bike_pos(sg[0], J_T + 7.0, _bike_h(sg[0], J_T + 7.0))
		_box(Vector3(0.18, 4.0, 0.18), sp + Vector3(0, 2.0, 0), post, j_root)
		_box(Vector3(6.6, 1.8, 0.12), sp + Vector3(0, 4.4, 0), _mat(Color8(240, 240, 236), "skin", 1.0, 0.6), j_root)
		_box(Vector3(6.3, 1.5, 0.14), sp + Vector3(0, 4.4, 0), green, j_root)
		var lb := Label3D.new()
		lb.text = sg[1]
		lb.font_size = 64
		lb.pixel_size = 0.012
		lb.outline_size = 8
		lb.outline_modulate = Color8(16, 70, 36)
		lb.modulate = Color(1, 1, 1)
		lb.position = sp + Vector3(0, 4.4, -0.1)
		lb.rotation.y = PI
		lb.no_depth_test = false
		j_root.add_child(lb)
	# straight ahead, a yield sign: do nothing and that's where you stay
	var ssp := _bike_pos(0.0, J_T + 9.0, _bike_h(0.0, J_T + 9.0))
	_box(Vector3(0.14, 3.0, 0.14), ssp + Vector3(0, 1.5, 0), post, j_root)
	# an upside-down triangle: red border, white middle
	var tri_r := PrismMesh.new()
	tri_r.size = Vector3(2.4, 2.1, 0.08)
	var yr := _mi(tri_r, ssp + Vector3(0, 3.6, -0.08), _mat(Color8(200, 30, 30), "skin", 1.0, 0.8), j_root, false)
	yr.rotation.z = PI
	var tri_w := PrismMesh.new()
	tri_w.size = Vector3(1.5, 1.3, 0.08)
	var yw := _mi(tri_w, ssp + Vector3(0, 3.75, -0.14), _mat(Color8(244, 244, 240), "skin", 1.0, 0.7), j_root, false)
	yw.rotation.z = PI
	var stl := Label3D.new()
	stl.text = "YIELD"
	stl.font_size = 40
	stl.pixel_size = 0.01
	stl.outline_size = 4
	stl.modulate = Color8(200, 30, 30)
	stl.outline_modulate = Color8(255, 255, 255)
	stl.position = ssp + Vector3(0, 4.05, -0.22)
	stl.rotation.y = PI
	j_root.add_child(stl)
	# home: a little house beside the road, warm light in the windows
	var hp := _bike_pos(HOME_OFF, J_T + 17.0, _bike_h(HOME_OFF, J_T + 17.0))
	var house := Node3D.new()
	j_root.add_child(house)
	house.position = hp
	j_house = house
	j_house_pos = hp
	# sit it down: sunk a little, on a low grassy mound that meets the ground all round
	hp.y -= 0.8
	house.position = hp
	j_house_pos = hp
	_build_cape_cod(house)
	var mound := _mi(_rock_mesh(1.0), Vector3(0, -4.4, 0.0), _mat(Color8(78, 130, 58), "needles", 0.5), house, false)
	mound.scale = Vector3(26.0, 6.0, 11.5)
	if not lite:
		# a warm light on your family, out by the gate
		var fl := OmniLight3D.new()
		fl.light_color = Color(1.0, 0.85, 0.6)
		fl.light_energy = 2.4
		fl.omni_range = 9.0
		fl.position = Vector3(0, 3.5, -13.5)
		house.add_child(fl)
	if not lite:
		var lamp := OmniLight3D.new()
		lamp.light_color = Color(1.0, 0.8, 0.5)
		lamp.light_energy = 2.0
		lamp.omni_range = 12.0
		lamp.position = Vector3(0, 3.0, -5.5)
		house.add_child(lamp)
	# your family, out front: two grown-ups and a kid
	family.clear()
	# dad, mum and your daughter
	# standing together in the open front gate
	var people := [[-0.72, 0, 1.0], [0.72, 1, 0.95], [0.0, 2, 0.62]]
	for pp in people:
		var made: Array = _make_person(house, Vector3(pp[0], 0, -11.5), pp[2], pp[1])
		family.append([made[0], made[1], randf() * TAU, pp[2], made[2]])

# a Cape Cod cottage: weathered grey shingles, a steep dark roof with a long shed dormer,
# a red brick chimney, white-trimmed six-over-six windows, a sunroom, shrubs and a white
# picket fence. The front faces -z.
func _build_cape_cod(house: Node3D) -> void:
	var H := 3.6                       # top of the ground-floor walls
	var W := 12.0                      # width (x)
	var D := 8.0                       # depth (z)
	var RISE := 3.6
	var shing := _mat(Color8(150, 144, 136), "planks", 2.2)
	var shing2 := _mat(Color8(136, 130, 124), "planks", 2.2)
	var roof := _mat(Color8(74, 70, 70), "planks", 3.0)
	var trim := _mat(Color8(246, 246, 242), "skin", 1.0)
	var glass := _mat(Color8(52, 62, 74), "metal", 1.0)
	var lit := _mat(Color8(255, 214, 140), "skin", 1.0, 0.9)
	var brick := _mat(Color8(150, 64, 46), "planks", 4.0)
	# foundation and walls
	_box(Vector3(W + 0.3, 0.5, D + 0.3), Vector3(0, 0.25, 0), _mat(Color8(120, 118, 114), "noise", 2.0), house)
	_box(Vector3(W, H - 0.5, D), Vector3(0, 0.5 + (H - 0.5) * 0.5, 0), shing, house)
	# gable ends: shingled triangles under the roof
	for sx in [-1.0, 1.0]:
		var gp := PrismMesh.new()
		gp.size = Vector3(D, RISE, 0.3)
		var g := _mi(gp, Vector3(sx * (W * 0.5 - 0.15), H + RISE * 0.5, 0), shing2, house)
		g.rotation.y = PI * 0.5
	# the roof: two slabs meeting at the ridge, with a white fascia along each eave
	var run: float = D * 0.5 + 0.55
	var ang: float = atan2(RISE + 0.2, run)
	var slen: float = sqrt(run * run + (RISE + 0.2) * (RISE + 0.2))
	for sg in [-1.0, 1.0]:
		var r := _box(Vector3(W + 0.9, 0.22, slen), Vector3(0, H + (RISE + 0.2) * 0.5 - 0.1, sg * run * 0.5), roof, house)
		r.rotation.x = sg * ang
		_box(Vector3(W + 0.9, 0.3, 0.14), Vector3(0, H - 0.2, sg * (run - 0.02)), trim, house)
	_box(Vector3(W + 0.9, 0.16, 0.36), Vector3(0, H + RISE + 0.08, 0), _mat(Color8(60, 58, 58), "noise", 2.0), house)
	# the long shed dormer across the front, with five windows
	var dz: float = -D * 0.5 + 1.3
	var dh: float = 2.3
	_box(Vector3(9.4, dh, 3.4), Vector3(0, H + 0.2 + dh * 0.5, dz + 1.7), shing, house)
	var dr := _box(Vector3(10.0, 0.2, 4.2), Vector3(0, H + 0.2 + dh + 0.25, dz + 1.75), roof, house)
	dr.rotation.x = -0.16
	_box(Vector3(10.0, 0.26, 0.12), Vector3(0, H + 0.2 + dh - 0.05, dz - 0.32), trim, house)
	for sx in [-1.0, 1.0]:
		_box(Vector3(0.16, dh, 0.16), Vector3(sx * 4.62, H + 0.2 + dh * 0.5, dz - 0.02), trim, house)
	for k in 5:
		_cape_window(house, Vector3(-3.6 + k * 1.8, H + 0.2 + dh * 0.5, dz - 0.04), 0.95, 1.25, trim, glass if k % 2 else lit)
	# ground floor: two windows either side of a white front door with pilasters
	for wx in [-4.3, -2.3, 2.3, 4.3]:
		_cape_window(house, Vector3(wx, 1.95, -D * 0.5 - 0.02), 1.15, 1.6, trim, lit if absf(wx) < 3.0 else glass)
	_box(Vector3(1.05, 2.3, 0.12), Vector3(0, 1.65, -D * 0.5 - 0.05), _mat(Color8(240, 240, 236), "planks", 1.0), house)
	_box(Vector3(0.75, 1.0, 0.06), Vector3(0, 2.05, -D * 0.5 - 0.12), glass, house)
	_box(Vector3(1.05, 0.34, 0.08), Vector3(0, 3.05, -D * 0.5 - 0.06), lit, house)
	for sx in [-1.0, 1.0]:
		_box(Vector3(0.22, 2.9, 0.2), Vector3(sx * 0.68, 1.95, -D * 0.5 - 0.1), trim, house)
		# a lantern beside the door
		_box(Vector3(0.14, 0.24, 0.14), Vector3(sx * 1.05, 2.3, -D * 0.5 - 0.15), _mat(Color8(255, 220, 150), "skin", 1.0, 1.4), house)
	_box(Vector3(1.8, 0.24, 0.3), Vector3(0, 3.45, -D * 0.5 - 0.12), trim, house)
	_box(Vector3(1.6, 0.25, 0.9), Vector3(0, 0.12, -D * 0.5 - 0.5), _mat(Color8(150, 146, 140), "noise", 2.0), house)
	# white corner boards
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(Vector3(0.2, H - 0.4, 0.2), Vector3(sx * W * 0.5, 0.4 + (H - 0.4) * 0.5, sz * D * 0.5), trim, house)
	# red brick chimney through the ridge
	_box(Vector3(1.3, 3.4, 1.0), Vector3(-3.0, H + RISE + 0.6, 0.6), brick, house)
	_box(Vector3(1.5, 0.22, 1.2), Vector3(-3.0, H + RISE + 2.35, 0.6), _mat(Color8(110, 100, 94), "noise", 2.0), house)
	# a glassed-in sunroom off the right end, and a low wing on the left
	var sun_x: float = W * 0.5 + 2.2
	_box(Vector3(4.4, 0.6, 5.0), Vector3(sun_x, 0.3, -0.6), trim, house)
	_box(Vector3(4.2, 2.3, 4.8), Vector3(sun_x, 1.75, -0.6), glass, house)
	for k in 4:
		_box(Vector3(0.14, 2.4, 0.14), Vector3(sun_x - 2.1 + k * 1.4, 1.75, -3.02), trim, house)
	_box(Vector3(4.6, 0.3, 5.2), Vector3(sun_x, 3.05, -0.6), trim, house)
	_box(Vector3(4.4, 0.2, 5.0), Vector3(sun_x, 3.25, -0.6), roof, house)
	var wing_x: float = -W * 0.5 - 2.0
	_box(Vector3(4.0, 3.0, 5.6), Vector3(wing_x, 1.5, 0.4), shing, house)
	for sg in [-1.0, 1.0]:
		var wr := _box(Vector3(4.5, 0.2, 3.5), Vector3(wing_x, 3.0 + 0.8, 0.4 + sg * 1.45), roof, house)
		wr.rotation.x = sg * 0.55
	_cape_window(house, Vector3(wing_x, 1.8, 0.4 - 2.82), 1.6, 1.5, trim, lit)
	# lawn, shrubs and hydrangeas
	var lawn := _mi(_cyl(1.0, 0.1, 24), Vector3(0, 0.06, -3.4), _mat(Color8(84, 150, 62), "needles", 0.5), house, false)
	lawn.scale = Vector3(16.0, 1, 8.2)
	var leaf := _mat(Color8(46, 96, 46), "needles", 0.6)
	for sx in [-1.0, 1.0]:
		var sh := _mi(_cone(0.55, 1.6, 10), Vector3(sx * 1.6, 0.8, -D * 0.5 - 0.6), leaf, house)
		sh.scale = Vector3(1, 1, 1)
	for k in (4 if lite else 7):
		var bx: float = -5.8 + k * 0.7 + randf_range(-0.2, 0.2)
		var bush := _mi(_rock_mesh(0.7), Vector3(bx, 0.55, -D * 0.5 - 0.9), _mat(Color8(60, 112, 52), "needles", 0.6), house)
		bush.scale = Vector3(1.0, 0.9, 0.9)
		var fc: Color = [Color8(226, 160, 196), Color8(170, 170, 226), Color8(236, 196, 214)][k % 3]
		for j in 3:
			_mi(_rock_mesh(0.22), Vector3(bx + randf_range(-0.45, 0.45), 0.9 + randf_range(0.0, 0.3), -D * 0.5 - 1.3 - randf() * 0.2), _mat(fc, "noise", 3.0), house, false)
	# white picket fence along the front, with a gap for the gate
	var fz: float = -11.2
	var picket := PrismMesh.new()
	picket.size = Vector3(0.11, 0.16, 0.05)
	var step: float = 0.42 if lite else 0.28
	var x0 := -10.0
	while x0 <= 10.0:
		if absf(x0) > 1.0:
			_box(Vector3(0.1, 0.9, 0.05), Vector3(x0, 0.5, fz), trim, house)
			_mi(picket, Vector3(x0, 1.03, fz), trim, house, false)
		x0 += step
	for sx in [-1.0, 1.0]:
		for ry in [0.35, 0.78]:
			_box(Vector3(9.0, 0.08, 0.06), Vector3(sx * 5.5, ry, fz + 0.05), trim, house)
		for px in [1.1, 5.5, 10.0]:
			_box(Vector3(0.18, 1.25, 0.18), Vector3(sx * px, 0.62, fz + 0.03), trim, house)
			_box(Vector3(0.26, 0.1, 0.26), Vector3(sx * px, 1.3, fz + 0.03), trim, house)

# a white-framed six-over-six window
func _cape_window(parent: Node3D, c: Vector3, w: float, h: float, trim: Material, pane: Material) -> void:
	_box(Vector3(w + 0.24, h + 0.24, 0.1), c, trim, parent)
	_box(Vector3(w, h, 0.06), c + Vector3(0, 0, -0.04), pane, parent)
	_box(Vector3(w + 0.36, 0.1, 0.18), c + Vector3(0, -h * 0.5 - 0.12, -0.05), trim, parent)
	_box(Vector3(w, 0.06, 0.04), c + Vector3(0, 0, -0.08), trim, parent)
	for k in [-1.0, 1.0]:
		_box(Vector3(0.04, h, 0.04), c + Vector3(k * w / 6.0, 0, -0.08), trim, parent)
		_box(Vector3(w, 0.035, 0.04), c + Vector3(0, k * h / 4.0, -0.08), trim, parent)

func _caps(r: float, h: float, segs: int = 10) -> CapsuleMesh:
	var cm := CapsuleMesh.new()
	cm.radius = r
	cm.height = h
	cm.radial_segments = segs
	cm.rings = 4
	return cm

func _ball(r: float, segs: int = 12, hemi: bool = false) -> SphereMesh:
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r if hemi else r * 2.0
	sm.is_hemisphere = hemi
	sm.radial_segments = segs
	sm.rings = 6
	return sm

# a person, built at adult size and scaled: shoes, legs, hips, torso, shoulders, two-part
# arms with hands, neck, a face and hair. They face -z. Returns [body, arm pivots, head].
func _make_person(parent: Node3D, pos: Vector3, sc: float, kind: int) -> Array:
	var f := Node3D.new()
	parent.add_child(f)
	f.position = pos
	f.scale = Vector3.ONE * sc
	# 0 dad: blue shirt, jeans, short brown hair. 1 mum: rose top, dark trousers, long auburn
	# hair. 2 daughter: yellow tee, denim shorts, white trainers, blonde ponytail.
	# 3 you: a dusty olive jacket, jeans, work boots, dark hair
	var shirt_c: Color = [Color8(66, 104, 178), Color8(196, 78, 106), Color8(236, 188, 62), Color8(84, 88, 62)][kind]
	var pants_c: Color = [Color8(52, 66, 104), Color8(46, 42, 54), Color8(70, 100, 150), Color8(48, 58, 84)][kind]
	var hair_c: Color = [Color8(58, 40, 28), Color8(122, 64, 36), Color8(196, 150, 80), Color8(36, 28, 24)][kind]
	var shoe_c: Color = [Color8(52, 38, 30), Color8(30, 28, 32), Color8(228, 228, 232), Color8(70, 50, 34)][kind]
	var skin_c: Color = SKIN.lerp(Color8(226, 172, 138), 0.35)
	var shirt := _mat(shirt_c, "noise", 3.0)
	var pants := _mat(pants_c, "noise", 3.0)
	var skin := _mat(skin_c, "skin", 2.0)
	var hair := _mat(hair_c, "noise", 4.0)
	var dark := _mat(Color8(24, 20, 22), "noise", 1.0)
	var slim: float = 0.92 if kind == 1 else 1.0
	for sx in [-1.0, 1.0]:
		var shoe := _mi(_ball(0.07, 10), Vector3(sx * 0.1, 0.045, -0.04), _mat(shoe_c, "noise", 2.0), f)
		shoe.scale = Vector3(0.85, 0.65, 1.7)
		if kind == 2:
			# bare legs under the shorts
			_mi(_caps(0.058, 0.62), Vector3(sx * 0.1, 0.36, 0), skin, f)
			_mi(_caps(0.082, 0.36), Vector3(sx * 0.1, 0.8, 0), pants, f)
		else:
			_mi(_caps(0.074 * slim, 0.9), Vector3(sx * 0.1, 0.5, 0), pants, f)
	if kind == 3:
		# the jacket's collar and a belt
		_mi(_cyl(0.075, 0.08, 10), Vector3(0, 1.53, 0), shirt, f)
		_box(Vector3(0.4, 0.06, 0.26), Vector3(0, 0.98, 0), _mat(Color8(40, 30, 24), "noise", 2.0), f)
	var hips := _mi(_ball(0.16, 12), Vector3(0, 0.94, 0), pants, f)
	hips.scale = Vector3(1.15 * slim, 0.72, 0.78)
	var torso := _mi(_caps(0.17, 0.64, 12), Vector3(0, 1.22, 0), shirt, f)
	torso.scale = Vector3(1.18 * slim, 1.0, 0.7)
	for sx in [-1.0, 1.0]:
		var sh := _mi(_ball(0.08, 10), Vector3(sx * 0.19 * slim, 1.45, 0), shirt, f)
		sh.scale = Vector3(1.1, 0.9, 1.0)
	_mi(_cyl(0.048, 0.14, 10), Vector3(0, 1.57, 0), skin, f)
	# the head is a touch bigger on the little one
	var head := Node3D.new()
	f.add_child(head)
	head.position = Vector3(0, 1.6, 0)
	if kind == 2:
		head.scale = Vector3.ONE * 1.22
	var skull := _mi(_ball(0.105, 14), Vector3(0, 0.12, 0), skin, head)
	skull.scale = Vector3(0.92, 1.18, 1.0)
	var jaw := _mi(_ball(0.08, 12), Vector3(0, 0.055, -0.02), skin, head)
	jaw.scale = Vector3(0.95, 0.9, 1.0)
	for sx in [-1.0, 1.0]:
		_mi(_ball(0.022, 8), Vector3(sx * 0.098, 0.115, 0.0), skin, head, false).scale = Vector3(0.5, 1.0, 0.8)
		_mi(_ball(0.017, 8), Vector3(sx * 0.036, 0.135, -0.09), _unshaded(Color8(245, 242, 236)), head, false).scale = Vector3(1.2, 0.8, 0.5)
		_mi(_ball(0.01, 6), Vector3(sx * 0.036, 0.135, -0.1), dark, head, false)
		var brow := _box(Vector3(0.042, 0.008, 0.012), Vector3(sx * 0.037, 0.165, -0.095), hair, head)
		brow.rotation.z = -sx * 0.12
	_mi(_ball(0.016, 8), Vector3(0, 0.105, -0.104), skin, head, false).scale = Vector3(0.9, 1.3, 1.0)
	_box(Vector3(0.036, 0.007, 0.008), Vector3(0, 0.068, -0.094), _mat(Color8(150, 62, 60), "noise", 1.0), head)
	# hair: a cap swept back off the forehead, and more for mum and the girl
	var cap := _mi(_ball(0.114, 14, true), Vector3(0, 0.135, 0.012), hair, head)
	cap.scale = Vector3(0.96, 1.05, 1.06)
	cap.rotation.x = 0.42
	if kind == 1:
		var long := _mi(_caps(0.1, 0.42, 12), Vector3(0, 0.02, 0.06), hair, head)
		long.scale = Vector3(1.12, 1.0, 0.55)
		for sx in [-1.0, 1.0]:
			_mi(_caps(0.034, 0.3, 8), Vector3(sx * 0.098, 0.03, -0.01), hair, head)
	elif kind == 2:
		_mi(_ball(0.03, 8), Vector3(0, 0.17, 0.11), hair, head)
		var tail := _mi(_caps(0.035, 0.22, 8), Vector3(0, 0.07, 0.135), hair, head)
		tail.rotation.x = 0.3
	# arms hang from shoulder pivots, so they can wave
	var arms: Array = []
	for sx in [-1.0, 1.0]:
		var pv := Node3D.new()
		f.add_child(pv)
		pv.position = Vector3(sx * 0.215 * slim, 1.45, 0)
		var sleeve_m: Material = shirt
		_mi(_caps(0.054, 0.34), Vector3(0, -0.16, 0), sleeve_m, pv)
		_mi(_caps(0.045, 0.32), Vector3(0, -0.44, -0.02), shirt if kind == 0 or kind == 3 else skin, pv)
		var hand := _mi(_ball(0.048, 10), Vector3(0, -0.62, -0.025), skin, pv)
		hand.scale = Vector3(0.75, 1.25, 0.6)
		pv.rotation.z = sx * 0.07
		arms.append(pv)
	return [f, arms, head]

# ------------------------------------------------ the right turn: the long drive to dawn
# you jerk the wheel right onto the ridge road; the camera pulls up and away until the car
# is two red taillights, and the sky is full of burning asteroids. A time-lapse down the
# coast: flashes and ash behind, night bleeding to indigo, grey, then a golden dawn over the
# ocean. Back in the seat, the coffee cup rattles... the road splits, a wall of debris
# swallows the sun, cut to black, and it all starts again.
var cup: Node3D = null
var co_t := 0.0
var co_root: Node3D = null
var co_cam0 := Vector3.ZERO
var co_o := 0.0
var co_v := 0.0
var co_z := 0.0
var co_car_bw: Node3D = null
var co_set: Node3D = null
var co_car: Node3D = null
var co_road: Node3D = null
var co_cliffs: Node3D = null
var co_follow: Node3D = null
var co_sky: Node3D = null
var co_streaks: Array = []
var co_smat: StandardMaterial3D = null
var co_booms: Array = []
var co_boom_t := 0.0
var co_sun: Node3D = null
var co_crack: Node3D = null
var co_crack_z := 0.0
var co_wall: Array = []
var co_said := 0
var co_inside := false
var co_cup0 := Vector3.ZERO
const CO_C := Vector3(20000.0, 0.0, 0.0)

func _start_coast(campos: Vector3, o: float) -> void:
	state = "coast"
	co_t = 0.0
	co_cam0 = campos
	co_o = o
	co_v = maxf(ct_v, 20.0)
	co_z = 0.0
	co_said = 0
	co_inside = false
	co_booms.clear()
	co_wall.clear()
	co_streaks.clear()
	co_boom_t = 0.6
	co_root = Node3D.new()
	bike_world.add_child(co_root)
	cam.far = maxf(cam.far, 7000.0)
	# the sky full of falling fire, carried along with the camera
	co_sky = Node3D.new()
	co_root.add_child(co_sky)
	co_smat = _nofog(Color(1.0, 0.62, 0.28, 0.85))
	var head_m := _nofog(Color(1.0, 0.95, 0.75, 0.95))
	for k in (70 if lite else 170):
		var st := Node3D.new()
		co_sky.add_child(st)
		var ln: float = randf_range(90.0, 320.0)
		var w: float = randf_range(3.0, 9.0)
		_mi(_box_mesh(Vector3(w, ln, w)), Vector3(0, ln * 0.5, 0), co_smat, st, false)
		_mi(_soft_ball(Color(1, 0.9, 0.7)), Vector3.ZERO, head_m, st, false).scale = Vector3.ONE * w * 3.0
		var v := Vector3(randf_range(0.25, 0.45), -1.0, randf_range(-0.1, 0.2)).normalized()
		st.basis = Basis(Quaternion(Vector3.UP, -v))
		st.position = Vector3(randf_range(-1800.0, 1800.0), randf_range(150.0, 1900.0), randf_range(-1800.0, 1800.0))
		co_streaks.append([st, v * randf_range(240.0, 420.0)])

func _box_mesh(sz: Vector3) -> BoxMesh:
	var bm := BoxMesh.new()
	bm.size = sz
	return bm

# red taillights and a glow behind them
func _taillights(car: Node3D) -> void:
	var red := _nofog(Color(1.0, 0.08, 0.05, 1.0))
	for lx in [-0.65, 0.65]:
		_mi(_box_mesh(Vector3(0.34, 0.16, 0.05)), Vector3(lx, 0.8, -2.12), red, car, false)
		_mi(_soft_ball(Color(1, 0.1, 0.05, 0.5)), Vector3(lx, 0.8, -2.3), _nofog(Color(1.0, 0.1, 0.05, 0.35)), car, false).scale = Vector3.ONE * 1.4
	var gl := OmniLight3D.new()
	gl.light_color = Color(1.0, 0.1, 0.05)
	gl.light_energy = 2.0
	gl.omni_range = 6.0
	gl.position = Vector3(0, 0.8, -3.0)
	car.add_child(gl)
	var hl := SpotLight3D.new()
	hl.light_color = Color(1.0, 0.95, 0.82)
	hl.light_energy = 5.0
	hl.spot_range = 60.0
	hl.spot_angle = 28.0
	hl.position = Vector3(0, 0.8, 2.3)
	hl.rotation.y = PI
	hl.rotation.x = -0.1
	car.add_child(hl)

func _multi(mesh: Mesh, m: Material, xf: Array, parent: Node3D) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xf.size()
	for i in xf.size():
		mm.set_instance_transform(i, xf[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = m
	parent.add_child(mi)

# the coast road: asphalt and white lines, a guardrail on the sea side, cliffs inland, the
# ocean, all following the car (snapped, so the lines and posts stand still under it)
func _build_coast() -> void:
	co_set = Node3D.new()
	co_root.add_child(co_set)
	co_set.position = CO_C
	co_follow = Node3D.new()
	co_set.add_child(co_follow)
	_box(Vector3(3000.0, 1.0, 6000.0), Vector3(1504.0, -0.55, 0), _mat(Color8(92, 104, 70), "needles", 0.05), co_follow)
	_box(Vector3(10.0, 0.8, 6000.0), Vector3(-9.0, -1.4, 0), _mat(Color8(74, 68, 62), "strata", 0.2), co_follow).rotation.z = 0.22
	_box(Vector3(5000.0, 0.4, 6000.0), Vector3(-2514.0, -3.0, 0), _mat(Color8(30, 70, 110), "water", 0.02, 0.05), co_follow)
	co_road = Node3D.new()
	co_set.add_child(co_road)
	_box(Vector3(9.0, 0.12, 2600.0), Vector3(0, 0.0, 600.0), _mat(Color8(54, 54, 60), "asphalt", 0.3), co_road)
	var dash: Array = []
	var posts: Array = []
	var zz := -600.0
	while zz < 1900.0:
		dash.append(Transform3D(Basis.IDENTITY, Vector3(0, 0.08, zz)))
		zz += 12.0
	zz = -600.0
	while zz < 1900.0:
		posts.append(Transform3D(Basis.IDENTITY, Vector3(-5.2, 0.45, zz)))
		zz += 4.0
	_multi(_box_mesh(Vector3(0.18, 0.04, 4.0)), _mat(Color8(240, 238, 228), "skin", 1.0, 0.3), dash, co_road)
	for ex in [-4.2, 4.2]:
		_box(Vector3(0.14, 0.03, 2600.0), Vector3(ex, 0.08, 600.0), _mat(Color8(240, 238, 228), "skin", 1.0, 0.3), co_road)
	_multi(_box_mesh(Vector3(0.14, 0.9, 0.14)), _mat(Color8(170, 172, 176), "metal", 1.0), posts, co_road)
	_box(Vector3(0.08, 0.3, 2600.0), Vector3(-5.2, 0.75, 600.0), _mat(Color8(196, 198, 204), "metal", 1.0), co_road)
	# cliffs inland: a 240 m tile of rock faces, repeated
	co_cliffs = Node3D.new()
	co_set.add_child(co_cliffs)
	var rockm := _mat(Color8(120, 100, 84), "strata", 0.15)
	var greenm := _mat(Color8(70, 100, 60), "needles", 0.2)
	var pat: Array = []
	for j in 8:
		pat.append([randf_range(16.0, 40.0), randf_range(12.0, 40.0), randf_range(20.0, 40.0), j * 30.0 + randf_range(-6.0, 6.0)])
	for tile in range(-3, 9):
		for pp in pat:
			var r := _mi(_rock_mesh(1.0), Vector3(14.0 + pp[0], pp[1] * 0.4, tile * 240.0 + pp[3]), rockm, co_cliffs)
			r.scale = Vector3(pp[0], pp[1], pp[2])
			_mi(_rock_mesh(1.0), Vector3(14.0 + pp[0] * 1.3, pp[1] * 1.05, tile * 240.0 + pp[3]), greenm, co_cliffs, false).scale = Vector3(pp[0] * 0.8, pp[1] * 0.25, pp[2] * 0.8)
	co_car = Node3D.new()
	co_set.add_child(co_car)
	_car_body(co_car, _mat(Color8(214, 58, 48), "metal", 1.0))
	_taillights(co_car)
	# the sun, still below the sea
	co_sun = Node3D.new()
	co_set.add_child(co_sun)
	_mi(_soft_ball(Color(1, 0.85, 0.5)), Vector3.ZERO, _nofog(Color(1.0, 0.86, 0.55, 1.0)), co_sun, false).scale = Vector3.ONE * 160.0
	_mi(_soft_ball(Color(1, 0.6, 0.3, 0.4)), Vector3.ZERO, _nofog(Color(1.0, 0.62, 0.3, 0.3)), co_sun, false).scale = Vector3.ONE * 420.0

func _coast_dawn() -> float:
	return _smooth(clampf((co_t - 4.5) / 8.5, 0.0, 1.0))

# night with a burning sky -> indigo -> pale grey -> golden dawn
func _coast_sky() -> void:
	var d := _coast_dawn()
	var tops := [Color(0.12, 0.04, 0.2), Color(0.12, 0.12, 0.34), Color(0.4, 0.43, 0.52), Color(0.42, 0.62, 0.86)]
	var hors := [Color(0.62, 0.28, 0.3), Color(0.34, 0.32, 0.52), Color(0.72, 0.7, 0.7), Color(1.0, 0.72, 0.42)]
	var f: float = d * 3.0
	var i: int = mini(int(f), 2)
	var u: float = f - float(i)
	var top: Color = (tops[i] as Color).lerp(tops[i + 1], u)
	var hor: Color = (hors[i] as Color).lerp(hors[i + 1], u)
	sky_mat.sky_top_color = top.lerp(Color(1, 1, 1), flash * 0.3)
	sky_mat.sky_horizon_color = hor
	sky_mat.ground_horizon_color = hor
	env.fog_light_color = hor
	env.fog_density = fog_base() + 0.0006 * (1.0 - d)
	sun.light_color = Color(0.55, 0.45, 0.75).lerp(Color(1.0, 0.8, 0.55), d)
	sun.light_energy = lerpf(0.35, sun_base() * 1.1, d) + flash * 1.2
	env.ambient_light_energy = lerpf(0.55, 1.0, d) + flash * 0.6
	if co_smat != null:
		co_smat.albedo_color.a = 0.85 * (1.0 - 0.95 * d)

func _update_coast(dt: float) -> void:
	co_t += dt
	var s := co_t
	shake = maxf(shake - dt * 1.2, 0.0)
	var up := Vector3.UP
	var cpos: Vector3
	var look: Vector3
	if s < 3.0:
		# break free: up and back from the car until it's two red lights in the dark valley
		co_v = lerpf(co_v, 34.0, minf(1.0, dt))
		co_o += co_v * dt
		var cp := _bike_pos(co_o, J_T, _bike_h(co_o, J_T))
		var dir: Vector3 = _bike_pos(co_o + 1.0, J_T, 0.0) - _bike_pos(co_o, J_T, 0.0)
		dir.y = 0.0
		dir = dir.normalized()
		if co_car_bw == null:
			cockpit.visible = false
			co_car_bw = Node3D.new()
			co_root.add_child(co_car_bw)
			_car_body(co_car_bw, _mat(Color8(214, 58, 48), "metal", 1.0))
			_taillights(co_car_bw)
		co_car_bw.position = cp
		co_car_bw.rotation = Vector3(0, atan2(dir.x, dir.z), 0)
		var k := _smooth(clampf(s / 2.6, 0.0, 1.0))
		cpos = co_cam0.lerp(cp - dir * 40.0 + up * 48.0, k)
		look = (cp + dir * 20.0).lerp(cpos + up * 90.0 + dir * 40.0, _smooth(clampf((s - 1.3) / 1.7, 0.0, 1.0)))
	else:
		if co_set == null:
			_build_coast()
			co_car_bw.visible = false
		# floor it: faster and faster down the coast, then ease off at dawn, then brake hard
		if s < 13.0:
			co_v = lerpf(co_v, 80.0, minf(1.0, dt * 0.5))
		elif s < 16.6:
			co_v = lerpf(co_v, 20.0, minf(1.0, dt * 1.2))
		else:
			co_v = maxf(0.0, co_v - dt * 9.0)
			if co_z + co_v * 1.2 > co_crack_z - 12.0:
				co_v = maxf(0.0, co_v - dt * 20.0)
		co_z += co_v * dt
		var car: Vector3 = CO_C + Vector3(0, 0, co_z)
		co_car.position = Vector3(0, 0, co_z)
		co_follow.position.z = co_z
		co_road.position.z = floor(co_z / 12.0) * 12.0
		co_cliffs.position.z = floor(co_z / 240.0) * 240.0
		var d := _coast_dawn()
		co_sun.position = Vector3(-1500.0, lerpf(-260.0, 160.0, d), co_z + 2800.0)
		var sdir: Vector3 = (car - co_sun.global_position).normalized()
		sun.look_at_from_position(Vector3.ZERO, sdir, Vector3.UP)
		# the camera: looking up at the burning sky, down onto the car, round in front so
		# you see the blasts behind, then high alongside toward the dawn
		var off_a := Vector3(-10.0, 42.0, -38.0)
		var look_a := Vector3(0, 0, 24.0)
		var off_b := Vector3(-14.0, 6.0, 34.0)
		var look_b := Vector3(0, 2.0, -50.0)
		var off_c := Vector3(-24.0, 13.0, -30.0)
		var look_c := Vector3(0, 0, 28.0)
		var k1 := _smooth(clampf((s - 4.6) / 1.8, 0.0, 1.0))
		var k2 := _smooth(clampf((s - 8.6) / 1.8, 0.0, 1.0))
		cpos = car + off_a.lerp(off_b, k1).lerp(off_c, k2)
		look = car + look_a.lerp(look_b, k1).lerp(look_c, k2)
		if s < 4.6:
			look = (cpos + up * 90.0 + Vector3(0, 0, 40.0)).lerp(look, _smooth(clampf((s - 3.0) / 1.6, 0.0, 1.0)))
		if s > 3.3 and co_said == 0:
			co_said = 1
			_say("FLOOR IT!")
			cap_t = 1.6
			a_thumps.append([0.0, 1.0, 0.0])
		# the first impacts, miles behind: flashes and rising plumes of ash
		co_boom_t -= dt
		if co_boom_t <= 0.0 and s < 12.0:
			co_boom_t = randf_range(0.35, 0.8) * (1.0 + (s - 3.0) / 4.0)
			_coast_boom(car + Vector3(randf_range(-150.0, 700.0), 0.0, -randf_range(500.0, 1400.0)))
		for b in co_booms:
			b[1] += dt
			var a: float = b[1]
			var fb: MeshInstance3D = b[2]
			fb.scale = Vector3.ONE * 70.0 * (1.0 - exp(-a * 5.0))
			(fb.material_override as StandardMaterial3D).albedo_color.a = maxf(0.0, 1.0 - a / 1.4)
			var pl: Array = b[3]
			for j in pl.size():
				var pm: MeshInstance3D = pl[j]
				pm.position = Vector3(sin(a + j) * 8.0, (30.0 + 40.0 * j) * (1.0 - exp(-a * 0.5)), 0)
				pm.scale = Vector3.ONE * (30.0 + 14.0 * j) * minf(1.0, a)
				(pm.material_override as StandardMaterial3D).albedo_color.a = 0.8 * maxf(0.0, 1.0 - a / 7.0)
		# dawn: back in the seat as the first rays break over the ocean
		if s >= 13.0:
			if not co_inside:
				co_inside = true
				co_car.visible = false
				cockpit.visible = true
				cup.visible = true
				co_cup0 = cup.position
				for hnd in hands:
					hnd.visible = true
				flash = 1.4
			cpos = car + Vector3(0, 1.3, 0.2)
			look = cpos + Vector3(-6.0, -1.2, 30.0)
			wheel.rotation.y = 0.04 * sin(s * 1.3)
			if s > 13.8 and co_said == 1:
				co_said = 2
				_say("SAFE... AT LAST.")
				cap_t = 2.2
			# the coffee cup starts to rattle
			if s > 15.6:
				var amp: float = 0.004 + 0.02 * clampf((s - 15.6) / 1.5, 0.0, 1.0)
				cup.position = co_cup0 + Vector3(randf_range(-1, 1), absf(randf_range(-1, 1)), randf_range(-1, 1)) * amp
				cup.rotation.z = randf_range(-1, 1) * amp * 6.0
				if fmod(s, 0.4) < dt:
					a_thumps.append([0.0, 0.4, 0.0])
					_buzz(40)
			# the groan from below: the road splits, dust off the cliffs, a wall of debris
			if s > 16.6:
				if co_crack == null:
					co_crack_z = co_z + 70.0
					_coast_quake()
					_say("")
				var q: float = clampf((s - 16.6) / 2.2, 0.0, 1.0)
				shake = maxf(shake, 0.4 + 1.4 * q)
				co_crack.scale = Vector3(1.0, 1.0, 0.1 + 5.0 * q)
				for w in co_wall:
					var wm: MeshInstance3D = w[0]
					wm.position.y = lerpf(-120.0, w[1], _smooth(q))
					wm.scale = Vector3.ONE * w[2] * (0.5 + 0.7 * q)
				if fmod(s, 0.3) < dt:
					a_thumps.append([0.0, 1.4, 0.0])
					_buzz(120)
					_burst(CO_C + Vector3(randf_range(18.0, 40.0), randf_range(4.0, 20.0), co_z + randf_range(30.0, 200.0)), 18, Color8(170, 150, 120))
				if s > 17.2 and co_said == 2:
					co_said = 3
					_say("NO... NOT AGAIN!")
					cap_t = 1.8
					a_hits.append([0.0, 5.0])
	# the sky of falling fire rides with the camera
	co_sky.global_position = cpos
	for st in co_streaks:
		var sn: Node3D = st[0]
		sn.position += (st[1] as Vector3) * dt
		if sn.position.y < 80.0:
			sn.position = Vector3(randf_range(-1800.0, 1800.0), randf_range(1600.0, 2000.0), randf_range(-1800.0, 1800.0))
	var off3 := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 0.05 * shake
	cam.position = cpos + off3
	cam.look_at(look, Vector3.UP if absf((look - cpos).normalized().y) < 0.97 else Vector3.FORWARD)
	cam.fov = lerp(cam.fov, 74.0, minf(1.0, dt * 2.0))
	# cut to black... and it all begins again
	if s > 19.2:
		black_rect.color = Color(0, 0, 0, clampf((s - 19.2) / 0.25, 0.0, 1.0))
	if s > 19.8:
		_bike_finish()
		black_rect.color = Color(0, 0, 0, 0)

func _coast_boom(p: Vector3) -> void:
	var n := Node3D.new()
	co_root.add_child(n)
	n.position = p
	var fb := _mi(_soft_ball(Color(1, 0.7, 0.3)), Vector3.ZERO, _nofog(Color(1.0, 0.75, 0.35, 1.0)), n, false)
	var pl: Array = []
	for j in 4:
		pl.append(_mi(_soft_ball(Color(0.3, 0.27, 0.27, 0.8)), Vector3.ZERO, _nofog(Color(0.32, 0.28, 0.28, 0.8)), n, false))
	co_booms.append([n, 0.0, fb, pl])
	if co_booms.size() > 14:
		var old: Array = co_booms.pop_front()
		(old[0] as Node3D).queue_free()
	flash = maxf(flash, 0.12)
	a_thumps.append([0.0, 0.5, 0.0])

func _coast_quake() -> void:
	co_crack = Node3D.new()
	co_set.add_child(co_crack)
	co_crack.position = Vector3(0, 0.05, co_crack_z)
	_box(Vector3(30.0, 0.3, 1.0), Vector3.ZERO, _mat(Color8(18, 14, 14), "noise", 1.0), co_crack)
	_box(Vector3(26.0, 0.32, 0.4), Vector3.ZERO, _lava_mat(Color8(255, 110, 30), 2.2), co_crack)
	for k in 8:
		var lump := _mi(_rock_mesh(randf_range(0.8, 1.6)), Vector3(randf_range(-12.0, 12.0), 0.3, randf_range(-0.6, 0.6)), _mat(Color8(54, 54, 60), "asphalt", 0.3), co_crack)
		lump.scale = Vector3(1.6, 0.5, 0.25)
	flash = maxf(flash, 0.4)
	a_hits.append([0.0, 6.0])
	a_thumps.append([0.0, 2.2, 0.0])
	_buzz(600)
	# the wall of debris rising ahead, swallowing the sun
	for k in (8 if lite else 14):
		var wm := _mi(_soft_ball(Color(0.45, 0.37, 0.3, 0.95)), Vector3(randf_range(-700.0, 300.0), -120.0, co_z + randf_range(380.0, 700.0)), _nofog(Color(0.42, 0.34, 0.28, 0.96) if k % 2 else Color(0.32, 0.27, 0.24, 0.96)), co_set, false)
		co_wall.append([wm, randf_range(40.0, 220.0), randf_range(150.0, 260.0)])

func _coast_cleanup() -> void:
	if co_root != null and is_instance_valid(co_root):
		co_root.queue_free()
	co_root = null
	co_set = null
	co_car = null
	co_car_bw = null
	co_road = null
	co_cliffs = null
	co_follow = null
	co_sky = null
	co_sun = null
	co_crack = null
	co_smat = null
	co_streaks.clear()
	co_booms.clear()
	co_wall.clear()
	if cup != null:
		cup.visible = false

# ------------------------------------------------ R'lyeh: the realm beyond the pit
# a white void, and floating in it his drowned city: cyclopean greenish-black monoliths
# leaning at wrong angles, broken ledges and archways built for titans, fragments drifting
# loose, a second city hanging upside down overhead, and at the heart a stepped citadel
# topped by a vast carved portal. And Cthulhu, whole at last, clinging to it with both
# hands, wings spread across the white. You fall toward it in slow motion, a speck.
var rl_root: Node3D = null
var rl_me: Node3D = null
var rl_eyes: Array = []
var rl_said := 0
const RL_C := Vector3(-20000.0, 0.0, 0.0)

func _void_sky() -> void:
	# the same psychedelic purple sky that opened over your house, shifting hue
	var ht: float = maxf(home_t, 0.0)
	var hue: float = fposmod(0.88 + 0.07 * sin(ht * 0.9) + 0.04 * sin(ht * 2.3), 1.0)
	env.background_mode = Environment.BG_SKY
	sky_mat.sky_top_color = Color.from_hsv(fposmod(hue - 0.1, 1.0), 0.9, 0.3).lerp(Color(1, 1, 1), flash * 0.4)
	sky_mat.sky_horizon_color = Color.from_hsv(fposmod(hue + 0.06, 1.0), 0.85, 0.95)
	sky_mat.ground_horizon_color = Color.from_hsv(hue, 0.78, 0.72)
	sky_mat.ground_bottom_color = Color.from_hsv(fposmod(hue - 0.05, 1.0), 0.8, 0.25)
	env.fog_enabled = true
	env.fog_light_color = Color.from_hsv(hue, 0.78, 0.72)
	env.fog_density = 0.00012
	env.ambient_light_energy = 0.6 + flash * 0.5
	sun.light_color = Color.from_hsv(fposmod(hue + 0.03, 1.0), 0.45, 1.0)
	sun.light_energy = 1.2 + flash
	if rl_hole != null:
		(rl_hole.material_override as ShaderMaterial).set_shader_parameter("sky", env.fog_light_color)
	sun.look_at_from_position(Vector3.ZERO, Vector3(0.45, -0.7, 0.55), Vector3.UP)

# a capsule from a to b
func _limb(a: Vector3, b: Vector3, r: float, m: Material, parent: Node3D) -> MeshInstance3D:
	var d: Vector3 = b - a
	var li := _mi(_caps(r, d.length() + 2.0 * r, 14), (a + b) * 0.5, m, parent)
	li.basis = Basis(Quaternion(Vector3.UP, d.normalized()))
	return li

# glowing glyphs and a strip of slime down one face of a block
func _carve(parent: Node3D, c: Vector3, w: float, h: float, glyph: Material, slime: Material) -> void:
	for k in (2 if lite else 4):
		var g := _box(Vector3(w * randf_range(0.2, 0.5), h * 0.012, 0.6), c + Vector3(randf_range(-w, w) * 0.25, h * randf_range(-0.35, 0.35), -0.4), glyph, parent)
		g.rotation.z = randf_range(-0.3, 0.3)
	_box(Vector3(w * 0.08, h * randf_range(0.3, 0.7), 0.5), c + Vector3(randf_range(-w, w) * 0.3, h * 0.1, -0.3), slime, parent)

func _build_rlyeh() -> void:
	rl_root = Node3D.new()
	hs_fx.add_child(rl_root)
	rl_root.position = RL_C
	rl_eyes.clear()
	var stone := _mat(Color8(28, 52, 40), "strata", 0.03)
	var stone2 := _mat(Color8(16, 30, 26), "strata", 0.04)
	var stone3 := _mat(Color8(40, 64, 50), "strata", 0.03)
	var wet := _mat(Color8(36, 70, 54), "water", 0.06, 0.08)
	var glyph := _mat(Color8(150, 255, 190), "skin", 1.0, 1.6)
	var slime := _mat(Color8(90, 140, 80), "water", 0.2, 0.25)
	var crust := _mat(Color8(150, 160, 140), "noise", 0.3)
	var mats := [stone, stone2, stone3, wet]
	# the floor: colossal flagstones with gaps between, uneven, scattered with rubble
	for gx in range(-4, 5):
		for gz in range(-4, 4):
			var fb := _box(Vector3(128.0, 40.0, 128.0), Vector3(gx * 140.0, randf_range(-12.0, 6.0) - 20.0, gz * 140.0), mats[(gx * 3 + gz) % 3 if (gx * 3 + gz) % 3 >= 0 else 0], rl_root)
			fb.rotation = Vector3(randf_range(-0.04, 0.04), randf_range(-0.03, 0.03), randf_range(-0.04, 0.04))
	for k in (30 if lite else 70):
		var rb := _mi(_rock_mesh(randf_range(5.0, 16.0)), Vector3(randf_range(-600.0, 600.0), 2.0, randf_range(-560.0, 420.0)), stone2 if k % 2 else stone3, rl_root, false)
		rb.rotation = Vector3(randf(), randf(), randf()) * 3.0
	# the underside: a forest of stalactites dripping into the void
	for k in (18 if lite else 40):
		var big: bool = k < 12
		var sp := _mi(_cone(randf_range(50.0, 110.0) if big else randf_range(12.0, 30.0), randf_range(260.0, 520.0) if big else randf_range(60.0, 180.0), 7), Vector3(randf_range(-580.0, 580.0), -150.0 if big else -60.0, randf_range(-540.0, 460.0)), stone2 if k % 3 else wet, rl_root)
		sp.rotation.x = PI
	# monoliths and obelisks: stacked, carved, leaning at angles that are wrong
	for k in (26 if lite else 44):
		var a: float = randf() * TAU
		var rr: float = randf_range(250.0, 600.0)
		var p := Vector3(cos(a) * rr, 0.0, sin(a) * rr * 0.85)
		if p.z > 260.0:
			continue
		_monolith(Vector3(p.x, 0, p.z), randf_range(24.0, 56.0), randf_range(100.0, 360.0), k, mats, glyph, slime, crust)
	# archways and step-like ledges built for titans
	for k in 4:
		var ax: float = -420.0 + k * 280.0
		var arch := Node3D.new()
		rl_root.add_child(arch)
		arch.position = Vector3(ax, 0, -380.0 + randf_range(-60.0, 60.0))
		arch.rotation = Vector3(0, randf_range(-0.4, 0.4), randf_range(-0.12, 0.12))
		for sx in [-1.0, 1.0]:
			_box(Vector3(44.0, 16.0, 44.0), Vector3(sx * 60.0, 8.0, 0), stone2, arch)
			for j in 4:
				var drum := _mi(_cyl(15.0 - j * 0.8, 50.0, 10), Vector3(sx * 60.0, 41.0 + j * 52.0, 0), stone if j % 2 else stone3, arch)
				drum.rotation.y = j * 0.3
			_box(Vector3(42.0, 14.0, 42.0), Vector3(sx * 60.0, 228.0, 0), stone2, arch)
		_box(Vector3(176.0, 30.0, 46.0), Vector3(0, 250.0, 0), stone, arch)
		_box(Vector3(150.0, 16.0, 50.0), Vector3(0, 272.0, 0), stone2, arch)
		_carve(arch, Vector3(0, 250.0, -23.0), 176.0, 30.0, glyph, slime)
	for k in 6:
		_box(Vector3(260.0 - k * 10.0, 40.0, 50.0), Vector3(0, 20.0 + k * 40.0, -260.0 + k * 40.0), stone if k % 2 else stone2, rl_root)
		_box(Vector3(264.0 - k * 10.0, 4.0, 6.0), Vector3(0, 40.0 + k * 40.0, -285.0 + k * 40.0), stone3, rl_root)
	# the citadel: a stepped pyramid with buttresses, and the vast carved portal on top
	for k in 6:
		var wd: float = 440.0 - k * 64.0
		var ty: float = 28.0 + k * 56.0
		var tier := Node3D.new()
		rl_root.add_child(tier)
		tier.position = Vector3(0, ty, 60.0)
		tier.rotation.y = 0.04 * k
		_box(Vector3(wd, 56.0, wd), Vector3.ZERO, stone if k % 2 == 0 else stone2, tier)
		_box(Vector3(wd + 8.0, 6.0, wd + 8.0), Vector3(0, 28.0, 0), stone3, tier)
		var nb: int = 7 - k
		for j in nb:
			var bx: float = -wd * 0.5 + wd * (j + 0.5) / nb
			_box(Vector3(14.0, 50.0, 10.0), Vector3(bx, -2.0, -wd * 0.5 - 4.0), stone3, tier)
		_carve(tier, Vector3(0, 0, -wd * 0.5), wd, 56.0, glyph, slime)
		if k == 5:
			for cx in [-1.0, 1.0]:
				for cz in [-1.0, 1.0]:
					var ob := _mi(_cone(14.0, 90.0, 4), Vector3(cx * (wd * 0.5 - 14.0), 73.0, cz * (wd * 0.5 - 14.0)), stone2, tier)
					ob.rotation.y = PI * 0.25
	var top_y: float = 6.0 * 56.0
	# the portal: three nested frames, columns, a heavy lintel
	for k in 3:
		_box(Vector3(170.0 - k * 22.0, 250.0 - k * 22.0, 30.0 + k * 6.0), Vector3(0, top_y + 125.0 - k * 11.0, -k * 6.0), stone2 if k % 2 == 0 else stone3, rl_root)
	_box(Vector3(92.0, 180.0, 10.0), Vector3(0, top_y + 96.0, -24.0), _mat(Color8(10, 16, 14), "strata", 0.05), rl_root)
	for sx in [-1.0, 1.0]:
		for j in 5:
			_mi(_cyl(9.0, 44.0, 10), Vector3(sx * 96.0, top_y + 24.0 + j * 46.0, -30.0), stone3 if j % 2 else stone, rl_root)
	_box(Vector3(220.0, 30.0, 50.0), Vector3(0, top_y + 262.0, -10.0), stone, rl_root)
	_mi(_cone(110.0, 60.0, 4), Vector3(0, top_y + 307.0, -10.0), stone2, rl_root).rotation.y = PI * 0.25
	var em := TorusMesh.new()
	em.inner_radius = 0.8
	em.outer_radius = 1.0
	em.rings = 32
	em.ring_segments = 6
	var emb := _mi(em, Vector3(0, top_y + 130.0, -30.0), glyph, rl_root, false)
	emb.rotation.x = PI * 0.5
	emb.scale = Vector3.ONE * 30.0
	_mi(_ball(14.0, 12), Vector3(0, top_y + 132.0, -30.0), glyph, rl_root, false)
	for k in 8:
		var ang: float = PI + (k - 3.5) * 0.24
		var tl := _box(Vector3(3.0, 54.0, 2.0), Vector3(cos(ang) * 30.0, top_y + 100.0 + sin(ang) * 6.0, -30.0), glyph, rl_root)
		tl.rotation.z = (k - 3.5) * 0.14
	# loose fragments drifting in the white, and a second city hanging upside down above
	for k in (16 if lite else 30):
		var fp := Vector3(randf_range(-1100.0, 1100.0), randf_range(-200.0, 900.0), randf_range(-1000.0, 900.0))
		var fr := Node3D.new()
		rl_root.add_child(fr)
		fr.position = fp
		fr.rotation = Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
		var fw: float = randf_range(20.0, 60.0)
		_box(Vector3(fw, fw * 1.6, fw * 0.8), Vector3.ZERO, mats[k % 4], fr)
		_box(Vector3(fw * 1.1, fw * 0.2, fw * 0.9), Vector3(0, fw * 0.8, 0), stone2, fr)
		if k % 3 == 0:
			_mi(_rock_mesh(fw * 0.5), Vector3(0, -fw * 0.8, 0), stone3, fr, false)
	if not lite:
		var above := Node3D.new()
		rl_root.add_child(above)
		above.position = Vector3(300.0, 1500.0, 500.0)
		above.rotation = Vector3(PI, 0.4, 0.15)
		for k in 22:
			var hh: float = randf_range(80.0, 300.0)
			var ww: float = randf_range(30.0, 60.0)
			var ap := Vector3(randf_range(-500.0, 500.0), 0, randf_range(-500.0, 500.0))
			_box(Vector3(ww, hh, ww), ap + Vector3(0, hh * 0.5, 0), stone2, above).rotation.y = randf() * TAU
			_mi(_cone(ww * 0.7, ww * 1.2, 4), ap + Vector3(0, hh + ww * 0.6, 0), stone, above)
		_box(Vector3(1100.0, 40.0, 1100.0), Vector3(0, -20.0, 0), stone, above)
	_build_great_one()
	# the black hole you fell through, hanging in the sky behind him
	var q := QuadMesh.new()
	q.size = Vector2(3.2, 1.9)
	var bhm := ShaderMaterial.new()
	var bsh := Shader.new()
	bsh.code = BLACKHOLE_SHADER
	bhm.shader = bsh
	rl_hole = _mi(q, Vector3(200.0, 1700.0, 3200.0), bhm, rl_root, false)
	rl_hole.scale = Vector3.ONE * 1500.0
	rl_hole.rotation.y = PI

# a monolith: plinth, a shaft in stacked blocks that don't quite line up, a carved band, and
# a pointed, slabbed or broken top; some are tapering four-sided obelisks
func _monolith(p: Vector3, w: float, h: float, k: int, mats: Array, glyph: Material, slime: Material, crust: Material) -> void:
	var mo := Node3D.new()
	rl_root.add_child(mo)
	mo.position = p
	mo.rotation = Vector3(randf_range(-0.32, 0.32), randf() * TAU, randf_range(-0.32, 0.32))
	var m0: Material = mats[k % 4]
	var m1: Material = mats[(k + 1) % 3]
	_box(Vector3(w * 1.5, h * 0.06, w * 1.5), Vector3(0, h * 0.03, 0), mats[1], mo)
	if k % 5 == 0:
		var ob := CylinderMesh.new()
		ob.top_radius = w * 0.3
		ob.bottom_radius = w * 0.62
		ob.height = h
		ob.radial_segments = 4
		ob.rings = 1
		_mi(ob, Vector3(0, h * 0.5, 0), m0, mo).rotation.y = PI * 0.25
		_mi(_cone(w * 0.32, w * 0.8, 4), Vector3(0, h + w * 0.4, 0), m1, mo).rotation.y = PI * 0.25
	else:
		var segs: int = 2 + k % 2
		var y := h * 0.06
		for j in segs:
			var sh: float = (h * 0.94) / segs
			var blk := _box(Vector3(w * (1.0 - j * 0.07), sh, w * 0.8 * (1.0 - j * 0.07)), Vector3(randf_range(-2.0, 2.0), y + sh * 0.5, 0), m0 if j % 2 == 0 else m1, mo)
			blk.rotation = Vector3(randf_range(-0.04, 0.04), randf_range(-0.12, 0.12), randf_range(-0.04, 0.04))
			_box(Vector3(w * 1.06 * (1.0 - j * 0.07), sh * 0.04, w * 0.86 * (1.0 - j * 0.07)), Vector3(0, y + sh, 0), mats[1], mo)
			y += sh
		match k % 3:
			0:
				_mi(_cone(w * 0.7, w * 1.1, 4), Vector3(0, y + w * 0.55, 0), m1, mo).rotation.y = PI * 0.25
			1:
				var sl := _box(Vector3(w * 1.3, w * 0.3, w * 1.0), Vector3(0, y + w * 0.15, 0), mats[1], mo)
				sl.rotation.z = 0.18
			_:
				for j in 3:
					_mi(_rock_mesh(w * 0.3), Vector3(randf_range(-w, w) * 0.3, y + w * 0.1, randf_range(-w, w) * 0.2), m0, mo, false)
	_carve(mo, Vector3(0, h * 0.5, -w * 0.41), w, h, glyph, slime)
	if k % 3 == 0:
		for j in 4:
			_mi(_ball(w * randf_range(0.05, 0.1), 8), Vector3(randf_range(-w, w) * 0.4, h * randf_range(0.05, 0.3), -w * 0.42), crust, mo, false)

# a curling, tapering tentacle in jointed segments, suckers along the inside
func _tentacle(parent: Node3D, p0: Vector3, d0: Vector3, length: float, r0: float, n: int, curl: Vector3, m: Material, suck: Material) -> void:
	var p: Vector3 = p0
	var d: Vector3 = d0.normalized()
	var seg: float = length / n
	for i in n:
		var r: float = lerpf(r0, r0 * 0.18, float(i) / n)
		var p2: Vector3 = p + d * seg
		_limb(p, p2, r, m, parent)
		if suck != null and not lite and i % 2 == 1:
			var inner: Vector3 = curl.normalized() if curl.length() > 0.01 else Vector3.BACK
			_mi(_ball(r * 0.4, 8), (p + p2) * 0.5 + inner * r * 0.85, suck, parent, false)
		d = (d + curl * (float(i + 1) / n)).normalized()
		p = p2
	_mi(_cone(r0 * 0.18, seg * 0.8, 6), p + d * seg * 0.3, m, parent).basis = Basis(Quaternion(Vector3.UP, d)) * Basis.from_scale(Vector3.ONE)

# a wing membrane: a fan of triangles from the root out to the bone tips, the trailing edge
# scalloped in between. Both sides drawn.
func _membrane(parent: Node3D, root: Vector3, tips: Array, m: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in tips.size() - 1:
		var a: Vector3 = tips[r]
		var b: Vector3 = tips[r + 1]
		var mid: Vector3 = root.lerp((a + b) * 0.5, 0.72)
		for tri in [[root, a, mid], [root, mid, b]]:
			var n: Vector3 = ((tri[1] as Vector3) - (tri[0] as Vector3)).cross((tri[2] as Vector3) - (tri[0] as Vector3)).normalized()
			for v in tri:
				st.set_normal(n)
				st.add_vertex(v)
			for v in [tri[0], tri[2], tri[1]]:
				st.set_normal(-n)
				st.add_vertex(v)
	_mi(st.commit(), Vector3.ZERO, m, parent, false)

# Cthulhu whole, hunched over his citadel: a bulbous wrinkled head, angry brows over
# burning eyes, a beard of long curling tentacles, sinewy arms and bony clawed hands, tattered
# wings. He leans in, lowers his head and reaches for you at the end.
var rl_body: Node3D = null
var rl_head: Node3D = null
var rl_arm: Node3D = null
var rl_tents: Array = []
var rl_snow: CPUParticles3D = null
var rl_hole: MeshInstance3D = null

func _build_great_one() -> void:
	rl_tents.clear()
	var g := Node3D.new()
	rl_root.add_child(g)
	g.position = Vector3(0, 0, 420.0)
	rl_body = g
	var skin := _mat(Color8(92, 110, 62), "strata", 0.03, 0.04)
	var hi := _mat(Color8(128, 142, 84), "strata", 0.04, 0.05)
	var crev := _mat(Color8(40, 52, 32), "strata", 0.05)
	var suck := _mat(Color8(176, 170, 128), "skin", 1.0, 0.15)
	var bone := _mat(Color8(214, 204, 168), "skin", 1.0, 0.05)
	var wingm := _mat(Color8(52, 62, 38), "noise", 0.02, 0.03)
	# a hunched, heavy body, ribbed belly, spines down the back
	var torso := _mi(_ball(1.0, 28), Vector3(0, 560.0, 0), skin, g)
	torso.scale = Vector3(280.0, 360.0, 220.0)
	var belly := _mi(_ball(1.0, 24), Vector3(0, 450.0, -120.0), hi, g)
	belly.scale = Vector3(200.0, 230.0, 130.0)
	for k in 7:
		var rib := _mi(_caps(18.0, 330.0 - k * 26.0, 14), Vector3(0, 600.0 - k * 46.0, -232.0 + k * 9.0), crev, g)
		rib.rotation.z = PI * 0.5
	for k in 10:
		var spk := _mi(_cone(24.0 - k, 120.0 - k * 6.0, 7), Vector3(0, 900.0 - k * 66.0, 200.0), crev, g)
		spk.rotation.x = 1.15
	for sx in [-1.0, 1.0]:
		var sh := _mi(_ball(1.0, 24), Vector3(sx * 250.0, 800.0, -10.0), hi, g)
		sh.scale = Vector3(150.0, 130.0, 140.0)
		var trap := _mi(_ball(1.0, 20), Vector3(sx * 140.0, 870.0, 30.0), skin, g)
		trap.scale = Vector3(130.0, 80.0, 110.0)
	# the head, on a pivot at the neck so it can lower to look at you
	var neck := Vector3(0, 860.0, -60.0)
	var hd := Node3D.new()
	g.add_child(hd)
	hd.position = neck
	rl_head = hd
	var dome := _mi(_ball(1.0, 32), Vector3(0, 190.0, 20.0), skin, hd)
	dome.scale = Vector3(170.0, 230.0, 190.0)
	# wrinkled, brain-like lobes lying on the cranium, a groove down the middle
	var dc := Vector3(0, 190.0, 20.0)
	var dr := Vector3(170.0, 230.0, 190.0)
	for k in (30 if lite else 56):
		var az: float = randf_range(-1.35, 1.35)
		var el: float = randf_range(0.15, 1.45)
		if absf(az) < 0.08:
			continue
		var dn := Vector3(sin(az) * cos(el), sin(el), -cos(az) * cos(el) * 0.6 + 0.4 * (1.0 - sin(el)))
		dn = dn.normalized()
		var sp: Vector3 = dc + Vector3(dn.x * dr.x, dn.y * dr.y, dn.z * dr.z) * 0.97
		var nrm := Vector3(dn.x / dr.x, dn.y / dr.y, dn.z / dr.z).normalized()
		var lobe := _mi(_ball(1.0, 14), sp, hi if k % 3 == 0 else skin, hd)
		var upv: Vector3 = Vector3.UP if absf(nrm.y) < 0.95 else Vector3.FORWARD
		lobe.basis = Basis.looking_at(nrm, upv) * Basis(Vector3(0, 0, 1), randf_range(-0.6, 0.6)) * Basis.from_scale(Vector3(randf_range(22.0, 38.0), randf_range(50.0, 90.0), 14.0))
	var groove := _mi(_caps(10.0, 360.0, 10), Vector3(0, 400.0, 30.0), crev, hd)
	groove.rotation.x = PI * 0.5 + 0.15
	# the face: cheeks, angry brows sloping down to the middle, burning eyes deep set
	for sx in [-1.0, 1.0]:
		var cheek := _mi(_ball(1.0, 20), Vector3(sx * 105.0, 110.0, -120.0), skin, hd)
		cheek.scale = Vector3(70.0, 80.0, 60.0)
		var brow := _mi(_caps(30.0, 170.0, 14), Vector3(sx * 70.0, 205.0, -165.0), crev, hd)
		brow.rotation = Vector3(0, sx * 0.25, PI * 0.5 + sx * 0.38)
		var sock := _mi(_ball(1.0, 16), Vector3(sx * 66.0, 170.0, -170.0), _mat(Color8(10, 12, 8), "noise", 1.0), hd, false)
		sock.scale = Vector3(40.0, 22.0, 18.0)
		var eye := _mi(_ball(1.0, 16), Vector3(sx * 66.0, 170.0, -184.0), _nofog(Color(1.0, 0.32, 0.08, 1.0)), hd, false)
		eye.scale = Vector3(22.0, 9.0, 6.0)
		eye.rotation.z = -sx * 0.3
		var core := _mi(_ball(1.0, 12), Vector3(sx * 66.0, 170.0, -189.0), _nofog(Color(1.0, 0.85, 0.4, 1.0)), hd, false)
		core.scale = Vector3(8.0, 5.0, 3.0)
		var glow := _mi(_soft_ball(Color(1, 0.3, 0.1, 0.5)), Vector3(sx * 66.0, 170.0, -196.0), _nofog(Color(1.0, 0.3, 0.08, 0.4)), hd, false)
		glow.scale = Vector3.ONE * 22.0
		var el := OmniLight3D.new()
		el.light_color = Color(1.0, 0.35, 0.1)
		el.light_energy = 3.0
		el.omni_range = 220.0
		el.position = Vector3(sx * 66.0, 170.0, -230.0)
		hd.add_child(el)
		rl_eyes.append([eye, glow, el])
	# the beard: many long thin tentacles hanging from the face, curling at the tips;
	# each on its own pivot so they sway
	for k in 17:
		var u: float = (k - 8.0) / 8.0
		var root := Vector3(u * 120.0, 110.0 - absf(u) * 30.0, -150.0 - (1.0 - absf(u)) * 30.0)
		var pv := Node3D.new()
		hd.add_child(pv)
		pv.position = root
		var ln: float = 620.0 - absf(u) * 260.0 + sin(k * 2.3) * 60.0
		var curl := Vector3(sin(k * 1.3) * 0.5, 0.15, -0.5 + cos(k * 2.1) * 0.4)
		_tentacle(pv, Vector3.ZERO, Vector3(u * 0.15, -1.0, -0.12), ln, 17.0 - absf(u) * 5.0, 11, curl, skin if k % 3 else hi, suck)
		rl_tents.append([pv, randf() * TAU])
	for k in 8:
		var u2: float = (k - 3.5) / 3.5
		var pv2 := Node3D.new()
		hd.add_child(pv2)
		pv2.position = Vector3(u2 * 90.0, 80.0, -185.0)
		_tentacle(pv2, Vector3.ZERO, Vector3(u2 * 0.3, -1.0, -0.3), 260.0, 9.0, 8, Vector3(-u2 * 0.6, 0.3, -0.5), hi, null)
		rl_tents.append([pv2, randf() * TAU])
	# arms: sinewy, bony knuckles, long fingers ending in hooked claws, webbing between
	for sx in [-1.0, 1.0]:
		var shp := Vector3(sx * 260.0, 790.0, -30.0)
		var arm := Node3D.new()
		g.add_child(arm)
		arm.position = shp
		if sx > 0.0:
			rl_arm = arm
		var elb := Vector3(sx * 190.0, -260.0, -270.0)
		var hand := Vector3(-sx * 70.0, -450.0, -400.0)
		_limb(Vector3.ZERO, elb, 62.0, skin, arm)
		var bic := _mi(_ball(1.0, 18), elb * 0.45 + Vector3(0, 10.0, -40.0), hi, arm)
		bic.scale = Vector3(68.0, 100.0, 68.0)
		_limb(elb, hand, 46.0, skin, arm)
		for j in 3:
			_limb(elb.lerp(hand, 0.2 + j * 0.25) + Vector3(sx * 30.0, 0, 0), elb.lerp(hand, 0.35 + j * 0.25) + Vector3(sx * 30.0, 0, 0), 14.0, crev, arm)
		_mi(_cone(18.0, 110.0, 6), elb + Vector3(sx * 30.0, 10.0, 40.0), crev, arm).rotation = Vector3(0.9, 0, -sx * 0.6)
		var palm := _mi(_ball(1.0, 18), hand, skin, arm)
		palm.scale = Vector3(90.0, 45.0, 100.0)
		var tips: Array = []
		for f in 4:
			var k0: Vector3 = hand + Vector3(-sx * (f - 1.5) * 40.0, -8.0, -80.0)
			var k1: Vector3 = k0 + Vector3(-sx * (f - 1.5) * 8.0, -6.0, -70.0)
			var k2: Vector3 = k1 + Vector3(0, -60.0, -26.0)
			var k3: Vector3 = k2 + Vector3(0, -44.0, 18.0)
			_limb(k0, k1, 14.0, skin, arm)
			_limb(k1, k2, 12.0, skin, arm)
			_limb(k2, k3, 10.0, hi, arm)
			for kn in [k0, k1, k2]:
				_mi(_ball(16.0, 10), kn, hi, arm)
			var claw := _mi(_cone(9.0, 80.0, 7), k3 + Vector3(0, -14.0, 24.0), bone, arm)
			claw.rotation.x = PI - 0.6
			tips.append(k1)
		_membrane(arm, hand + Vector3(0, -4.0, -40.0), tips, wingm)
		_limb(hand + Vector3(sx * 46.0, 0, -20.0), hand + Vector3(sx * 90.0, -40.0, -90.0), 13.0, skin, arm)
	# tattered wings
	for sx in [-1.0, 1.0]:
		var root2 := Vector3(sx * 160.0, 880.0, 140.0)
		var tips2: Array = [root2 + Vector3(sx * 70.0, -200.0, 60.0)]
		for r in 5:
			var ang: float = 0.15 + r * 0.3
			var jnt: Vector3 = root2 + Vector3(sx * cos(ang) * 420.0, sin(ang) * 420.0, 110.0)
			var tip: Vector3 = root2 + Vector3(sx * cos(ang + 0.12) * 980.0, sin(ang + 0.08) * 820.0 - 200.0, 200.0)
			_limb(root2, jnt, 22.0 - r * 2.0, crev, g)
			_limb(jnt, tip, 13.0 - r * 1.4, crev, g)
			_mi(_ball(24.0 - r * 2.0, 10), jnt, crev, g)
			var hook := _mi(_cone(11.0, 80.0, 6), tip, bone, g)
			hook.basis = Basis(Quaternion(Vector3.UP, (tip - jnt).normalized()))
			tips2.append(tip)
		_membrane(g, root2, tips2, wingm)
		# holes torn in the membrane
		for h in 4:
			var tp: Vector3 = (tips2[1 + h] as Vector3).lerp(root2, randf_range(0.35, 0.6))
			_mi(_ball(1.0, 8), tp + Vector3(0, 0, 4.0), _mat(Color8(10, 26, 24), "noise", 1.0), g, false).scale = Vector3(randf_range(20.0, 50.0), randf_range(14.0, 34.0), 4.0)
	# tentacles from beneath him, coiling round the citadel and spilling down
	for k in 8:
		var a0: float = -0.9 + k * 0.26
		var base := Vector3(sin(a0) * 200.0, 260.0, -120.0)
		_tentacle(g, base, Vector3(sin(a0) * 0.8, -0.4, -1.0), 520.0, 40.0, 10, Vector3(-sin(a0) * 0.5, -0.25, 0.3), skin if k % 2 else crev, suck)
	# lit from behind in sickly green so his whole outline glows out of the murk
	var rim := OmniLight3D.new()
	rim.light_color = Color(1.0, 0.45, 0.9)
	rim.light_energy = 6.0
	rim.omni_range = 2200.0
	rim.position = Vector3(-300.0, 1300.0, 900.0)
	g.add_child(rim)
	var fill := OmniLight3D.new()
	fill.light_color = Color(0.7, 0.9, 0.8)
	fill.light_energy = 1.6
	fill.omni_range = 2600.0
	fill.position = Vector3(200.0, 900.0, -1400.0)
	g.add_child(fill)

func _void_scene(dt: float, v: float) -> void:
	if rl_root == null:
		_build_rlyeh()
		rl_said = 0
		rl_me = _make_person(rl_root, Vector3.ZERO, 1.0, 3)[0]
		# drifting specks in the water
		rl_snow = CPUParticles3D.new()
		rl_snow.amount = 120 if lite else 300
		rl_snow.lifetime = 8.0
		rl_snow.preprocess = 8.0
		rl_snow.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		rl_snow.emission_box_extents = Vector3(60, 40, 60)
		rl_snow.direction = Vector3(0, -1, 0)
		rl_snow.spread = 40.0
		rl_snow.gravity = Vector3(0, -0.3, 0)
		rl_snow.initial_velocity_min = 0.2
		rl_snow.initial_velocity_max = 1.0
		rl_snow.scale_amount_min = 0.04
		rl_snow.scale_amount_max = 0.14
		var sq := QuadMesh.new()
		sq.size = Vector2(1, 1)
		var smt := _nofog(Color(0.8, 0.95, 0.85, 0.7))
		smt.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		sq.material = smt
		rl_snow.mesh = sq
		rl_snow.local_coords = false
		hs_fx.add_child(rl_snow)
		cam.far = maxf(cam.far, 8000.0)
		shake = 0.0
		flash = 0.0
	# out of the white
	if v < 1.4:
		black_rect.color = Color(1, 1, 1, 1.0 - v / 1.4)
	else:
		black_rect.color = Color(1, 1, 1, 0)
	# you fall in slow motion toward the city, turning over
	var me0 := Vector3(-120.0, 1150.0, -1100.0)
	var me_p: Vector3 = me0 + Vector3(4.0, -9.0, 14.0) * v
	rl_me.position = me_p
	rl_me.rotation = Vector3(0.6 + v * 0.18, 0.3 + v * 0.07, 0.4 + v * 0.11)
	var me_g: Vector3 = RL_C + me_p
	# the camera: close on you, then pulling slowly back and back until he fills the white
	var near := me_g + Vector3(2.5, 3.0, -7.0)
	var far := RL_C + Vector3(-700.0, 900.0, -2300.0)
	var k := _smooth(clampf((v - 2.5) / 6.5, 0.0, 1.0))
	var cpos: Vector3 = near.lerp(far, k)
	var look: Vector3 = me_g.lerp(RL_C + Vector3(0, 620.0, 200.0), _smooth(clampf((v - 1.5) / 6.0, 0.0, 1.0)))
	# then the push in: he leans over his city, lowers his head and reaches for you
	var pin := _smooth(clampf((v - 9.2) / 3.4, 0.0, 1.0))
	cpos = cpos.lerp(RL_C + Vector3(-160.0, 1020.0, -560.0), pin)
	look = look.lerp(RL_C + Vector3(0, 1030.0, 300.0), pin)
	rl_body.rotation.x = -0.12 * pin
	rl_head.rotation.x = 0.28 * pin
	rl_arm.rotation = Vector3(1.0, -0.2, -0.3) * _smooth(clampf((v - 10.0) / 2.4, 0.0, 1.0))
	for tt in rl_tents:
		var pv: Node3D = tt[0]
		pv.rotation = Vector3(0.12 * sin(v * 0.8 + tt[1]), 0, 0.1 * sin(v * 0.6 + tt[1] * 1.3))
	rl_snow.global_position = cam.global_position + (look - cam.global_position).normalized() * 40.0
	cam.position = cpos + Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * shake * 2.0
	cam.look_at(look, Vector3.UP)
	# vertigo: the angles won't hold still
	cam.rotate_object_local(Vector3(0, 0, 1), 0.12 * sin(v * 0.45) + 0.05 * sin(v * 1.3))
	cam.fov = lerp(cam.fov, 68.0, minf(1.0, dt))
	if v > 1.6 and rl_said == 0:
		rl_said = 1
		_say("WHERE... AM I?")
		cap_t = 2.4
	if v > 5.6 and rl_said == 1:
		rl_said = 2
		_say("THE SUNKEN CITY...")
		cap_t = 2.6
	if v > 9.0 and rl_said == 2:
		rl_said = 3
		_say("HE'S... AWAKE.")
		cap_t = 2.6
	# and then his eyes open... on you
	var eo: float = clampf((v - 11.6) / 0.8, 0.0, 1.0)
	for e in rl_eyes:
		(e[0] as Node3D).scale = Vector3(22.0 + 8.0 * eo, 5.0 + 9.0 * eo, 6.0)
		(e[1] as Node3D).scale = Vector3.ONE * (22.0 + 26.0 * eo)
		(e[2] as OmniLight3D).light_energy = 3.0 + 9.0 * eo
	if v > 11.6 and rl_said == 3:
		rl_said = 4
		_say("HE SEES ME.")
		cap_t = 2.2
		shake = 1.2
		a_hits.append([0.0, 8.0])
		a_thumps.append([0.0, 3.0, 0.0])
		_buzz(1200)
	shake = maxf(shake - dt * 0.4, 0.0)
	if v > 14.2:
		black_rect.color = Color(0, 0, 0, clampf((v - 14.2) / 0.8, 0.0, 1.0))
	if v > 15.4:
		_bike_cleanup()
		retry_level = "quake"
		_finish_run("TO BE CONTINUED...", "You jumped in after them.\nNow race to save your family.", true, {"key": "car"})
		black_rect.color = Color(0, 0, 0, 1)

# you didn't pick a way: the car stops, you get out, and the asteroid that ends the world
# comes down. The camera pulls out into space as the Earth blows apart.
var doom_t := 0.0
var doom_fwd := Vector3.FORWARD
var doom_car := Vector3.ZERO
var doom_roid: Node3D = null
var doom_blast: Node3D = null
var doom_space: Node3D = null
var doom_earth: Node3D = null
var doom_bits: Array = []
var doom_said := 0
const EARTH_R := 60.0

func _update_doom(dt: float) -> void:
	doom_t += dt
	var t := doom_t
	_volcano_erupt(dt, landed_t)
	erupt_k = 0.0
	shake = maxf(shake - dt * 1.5, 0.0)
	var up := Vector3.UP
	var right: Vector3 = doom_fwd.cross(up).normalized()
	if t < 0.05 and hs_fx == null:
		doom_said = 0
		hs_fx = Node3D.new()
		bike_world.add_child(hs_fx)
		cam.far = maxf(cam.far, 14000.0)
		_say("TAKING A SHORT REST.")
		cap_t = 2.2
	# the car brakes to a stop
	ct_v = maxf(0.0, ct_v - dt * 14.0)
	ct_s += ct_v * dt
	var tt: float = bt + ct_s
	var seat: Vector3 = _bike_pos(bpx, tt, _bike_h(bpx, tt) + 1.3)
	var cpos: Vector3 = seat
	var look: Vector3 = seat + doom_fwd * 14.0 + Vector3(0, -0.3, 0)
	doom_car = seat - Vector3(0, 1.3, 0)
	if ct_v <= 0.0 and doom_said == 0:
		doom_said = 1
		_say("...")
		cap_t = 1.4
	var me_pos: Vector3 = _bike_pos(bpx + 2.4, tt + 1.0, _bike_h(bpx + 2.4, tt + 1.0))
	var behind: Vector3 = me_pos - doom_fwd * 6.0 + right * 1.2 + Vector3(0, 2.4, 0)
	if t > 2.8:
		if cockpit.visible:
			# out of the car
			_car_lights(false)
			cockpit.visible = false
			for a in hands:
				a.visible = false
			if bike_car == null or not is_instance_valid(bike_car):
				bike_car = Node3D.new()
				bike_world.add_child(bike_car)
				_car_body(bike_car, _mat(Color8(214, 58, 48), "metal", 1.0))
			bike_car.visible = true
			bike_car.position = doom_car
			bike_car.rotation = Vector3(0, atan2(doom_fwd.x, doom_fwd.z), 0)
			_build_me()
			a_thumps.append([0.0, 0.5, 0.0])
		hs_me.visible = true
		var walk: float = _smooth(clampf((t - 2.8) / 1.4, 0.0, 1.0))
		var start: Vector3 = _bike_pos(bpx + 1.2, tt, _bike_h(bpx + 1.2, tt))
		hs_me.position = start.lerp(me_pos, walk)
		hs_me.rotation.y = atan2(-doom_fwd.x, -doom_fwd.z)
		cpos = behind + doom_fwd * 1.2 * (1.0 - _smooth(clampf((t - 2.8) / 2.0, 0.0, 1.0)))
		look = me_pos + Vector3(0, 1.4, 0) + doom_fwd * 20.0
	# the world-ender: a burning moon-sized rock coming down beyond the hills
	var impact: Vector3 = doom_car + doom_fwd * 2600.0
	if t > 4.4:
		var u: float = clampf((t - 4.4) / 6.0, 0.0, 1.0)
		if doom_roid == null:
			doom_roid = _make_doom_roid()
			hs_fx.add_child(doom_roid)
		if doom_said == 1:
			doom_said = 2
			_say("LOOK UP...")
			cap_t = 2.0
			a_thumps.append([0.0, 1.2, 0.0])
		var from: Vector3 = doom_car + doom_fwd * 7000.0 + Vector3(0, 4000.0, 0) + right * 900.0
		var rp: Vector3 = from.lerp(impact + Vector3(0, 300.0, 0), u * u)
		doom_roid.position = rp
		doom_roid.rotation += Vector3(0.05, 0.08, 0.02) * dt
		doom_roid.look_at(rp + (impact - from).normalized(), Vector3.UP)
		var tilt: float = clampf((t - 4.4) / 1.5, 0.0, 1.0)
		look = look.lerp(cpos + (rp - cpos).normalized() * 20.0, 0.42 * tilt)
		shake = maxf(shake, 0.6 * u * u)
		flash = maxf(flash, 0.25 * u * u)
		home_k = u
		if t > 7.0 and doom_said == 2:
			doom_said = 3
			_say("THIS IS THE END.")
			cap_t = 2.4
		if fmod(t, 0.5) < dt:
			a_thumps.append([0.0, 0.5 + u, 0.0])
			_buzz(int(60 + 200 * u))
	# impact: the sky turns to fire, then everything goes white
	if t > 10.4:
		if doom_blast == null:
			doom_roid.visible = false
			doom_blast = Node3D.new()
			hs_fx.add_child(doom_blast)
			doom_blast.position = impact
			_mi(_soft_ball(Color(1.0, 0.85, 0.5)), Vector3.ZERO, _nofog(Color(1.0, 0.9, 0.6, 1.0)), doom_blast, false)
			_mi(_soft_ball(Color(1.0, 0.45, 0.1, 0.7)), Vector3.ZERO, _nofog(Color(1.0, 0.45, 0.1, 0.7)), doom_blast, false).scale = Vector3.ONE * 1.5
			a_hits.append([0.0, 9.0])
			a_thumps.append([0.0, 3.0, 0.0])
			_buzz(1500)
			flash = 2.0
			shake = 2.5
		var g: float = 1.0 - exp(-(t - 10.4) * 2.2)
		doom_blast.scale = Vector3(1.0, 0.7, 1.0) * 2400.0 * g
		look = look.lerp(impact + Vector3(0, 800.0, 0), 0.4)
		black_rect.color = Color(1, 1, 1, clampf((t - 10.6) / 0.6, 0.0, 1.0))
	if t < 11.4:
		var off3 := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 0.06 * shake
		cam.position = cpos + off3
		cam.look_at(look, Vector3.UP)
		cam.fov = lerp(cam.fov, 74.0, minf(1.0, dt * 2.0))
		return
	# space: pull back from the impact until the whole Earth is in view... and then it goes
	_doom_space(dt, t - 11.4)

func _make_doom_roid() -> Node3D:
	var n := Node3D.new()
	var body := _mi(_rock_mesh(650.0), Vector3.ZERO, _nofog(Color8(70, 56, 52)), n, false)
	body.scale = Vector3(1.0, 1.15, 0.9)
	_mi(_rock_mesh(420.0), Vector3(320.0, 260.0, 100.0), _nofog(Color8(48, 40, 38)), n, false)
	_mi(_rock_mesh(300.0), Vector3(-380.0, -180.0, 60.0), _nofog(Color8(58, 48, 46)), n, false)
	# its leading face white-hot from the atmosphere, a halo of fire round it, and a long
	# burning trail behind
	var cap := _mi(_rock_mesh(560.0), Vector3(0, 0, -380.0), _nofog(Color(1.0, 0.82, 0.45, 0.9)), n, false)
	cap.scale = Vector3(1.0, 1.1, 0.45)
	_mi(_soft_ball(Color(1.0, 0.45, 0.15, 0.3)), Vector3(0, 0, -100.0), _nofog(Color(1.0, 0.45, 0.15, 0.28)), n, false).scale = Vector3.ONE * 1700.0
	for k in 5:
		var tr := _mi(_cone(1.0, 1.0, 12), Vector3(0, 0, 1300.0 + k * 1300.0), _nofog(Color(1.0, 0.5 - k * 0.07, 0.14, 0.5 - k * 0.08)), n, false)
		tr.rotation.x = -PI * 0.5
		tr.scale = Vector3(780.0 + k * 140.0, 1900.0, 780.0 + k * 140.0)
	return n

func _doom_space(dt: float, s: float) -> void:
	var E: Vector3 = Vector3(0, 30000.0, 0)
	var n0: Vector3 = Vector3(0.25, 0.35, -1.0).normalized()
	var P: Vector3 = E + n0 * EARTH_R
	if doom_space == null:
		env.fog_enabled = false
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(0.0, 0.0, 0.01)
		purple_k = 0.0
		home_k = 0.0
		shake = 0.0
		doom_space = Node3D.new()
		hs_fx.add_child(doom_space)
		_build_earth(E, n0)
		_say("")
	# the white fades and you're looking down at the blast spreading across the planet
	black_rect.color = Color(1, 1, 1, clampf(1.0 - s / 0.9, 0.0, 1.0))
	var pull: float = _smooth(clampf(s / 4.2, 0.0, 1.0))
	var dist: float = lerpf(18.0, 300.0, pull)
	var side: Vector3 = n0.cross(Vector3.UP).normalized()
	var cpos: Vector3 = E + (n0 * (EARTH_R + dist) + side * dist * 0.25 + Vector3.UP * dist * 0.12)
	var look: Vector3 = P.lerp(E, pull)
	# the blast: a fireball and a ring of fire racing out across the surface
	var fire: Node3D = doom_earth.get_node("fire")
	var ring: Node3D = doom_earth.get_node("ring")
	var gs: float = 1.0 - exp(-s * 0.7)
	fire.scale = Vector3.ONE * (3.0 + 16.0 * gs)
	ring.scale = Vector3.ONE * minf(EARTH_R * 0.98, 6.0 + 60.0 * gs)
	ring.position = n0 * (EARTH_R * sqrt(maxf(0.0, 1.0 - pow(ring.scale.x / EARTH_R, 2.0))) + 0.5)
	(doom_earth.get_node("cracks") as Node3D).visible = s > 3.6
	if doom_fires.size() < 4 and s > 0.8 + doom_fires.size() * 0.7:
		var fd: Vector3 = (n0 + Vector3(randf_range(-0.7, 0.7), randf_range(-0.6, 0.6), randf_range(-0.3, 0.3))).normalized()
		var nf := Node3D.new()
		doom_earth.add_child(nf)
		nf.position = fd * EARTH_R
		_mi(_soft_ball(Color(1.0, 0.5, 0.15)), Vector3.ZERO, _nofog(Color(1.0, 0.5, 0.15, 0.9)), nf, false)
		_mi(_soft_ball(Color(1.0, 0.9, 0.6)), Vector3.ZERO, _nofog(Color(1.0, 0.92, 0.65, 1.0)), nf, false).scale = Vector3.ONE * 0.5
		_mi(_soft_ball(Color(0.6, 0.1, 0.04, 0.4)), Vector3.ZERO, _nofog(Color(0.6, 0.12, 0.05, 0.4)), nf, false).scale = Vector3.ONE * 1.6
		doom_fires.append([nf, s])
		a_thumps.append([0.0, 1.0, 0.0])
	for df in doom_fires:
		(df[0] as Node3D).scale = Vector3.ONE * (1.5 + 5.0 * (1.0 - exp(-(s - float(df[1])) * 1.2)))
	if s > 3.6 and s - dt <= 3.6:
		_say("THE EARTH IS BREAKING APART")
		cap_t = 2.4
		a_hits.append([0.0, 6.0])
	if s > 3.6:
		shake = 0.3
		doom_earth.scale = Vector3.ONE * (1.0 + 0.012 * sin(s * 40.0))
	# then it goes: one white flash, a shockwave ring, and the pieces flying apart
	if s > 6.0:
		if doom_bits.is_empty():
			doom_earth.visible = false
			flash = 2.0
			shake = 1.5
			a_hits.append([0.0, 10.0])
			a_thumps.append([0.0, 3.0, 0.0])
			_buzz(1500)
			var core := _mi(_soft_ball(Color(1.0, 0.85, 0.5)), E, _nofog(Color(1.0, 0.9, 0.65, 1.0)), doom_space, false)
			var halo := _mi(_soft_ball(Color(1.0, 0.4, 0.1, 0.6)), E, _nofog(Color(1.0, 0.4, 0.12, 0.6)), doom_space, false)
			var tor := TorusMesh.new()
			tor.inner_radius = 0.9
			tor.outer_radius = 1.0
			tor.rings = 64
			tor.ring_segments = 6
			var wave := _mi(tor, E, _nofog(Color(1.0, 0.7, 0.4, 0.7)), doom_space, false)
			wave.rotation = Vector3(0.35, 0, 0.2)
			doom_bits.append([core, Vector3.ZERO, Vector3.ZERO, 0.0])
			doom_bits.append([halo, Vector3.ZERO, Vector3.ZERO, 0.0])
			doom_bits.append([wave, Vector3.ZERO, Vector3.ZERO, 0.0])
			var crust := _mat(Color8(80, 110, 70), "strata", 0.2, 0.1)
			var hot := _lava_mat(Color8(255, 110, 30), 2.4)
			for k in (24 if lite else 46):
				var dir := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).normalized()
				var pc := Node3D.new()
				doom_space.add_child(pc)
				pc.position = E + dir * EARTH_R * 0.6
				var sz: float = randf_range(5.0, 15.0)
				_mi(_rock_mesh(sz), Vector3.ZERO, crust if k % 3 else _mat(Color8(40, 80, 150), "water", 0.2, 0.1), pc, false)
				_mi(_rock_mesh(sz * 0.8), -dir * sz * 0.4, hot, pc, false)
				doom_bits.append([pc, dir * randf_range(30.0, 90.0), Vector3(randf(), randf(), randf()) * 1.5, sz])
		var a: float = s - 6.0
		(doom_bits[0][0] as Node3D).scale = Vector3.ONE * EARTH_R * 2.6 * (1.0 - exp(-a * 3.0)) * maxf(0.0, 1.0 - a / 3.5)
		(doom_bits[1][0] as Node3D).scale = Vector3.ONE * EARTH_R * 4.5 * (1.0 - exp(-a * 1.5))
		var hm: StandardMaterial3D = (doom_bits[1][0] as MeshInstance3D).material_override
		hm.albedo_color.a = 0.6 * maxf(0.0, 1.0 - a / 4.0)
		(doom_bits[2][0] as Node3D).scale = Vector3.ONE * EARTH_R * (1.0 + a * 3.2)
		var wm: StandardMaterial3D = (doom_bits[2][0] as MeshInstance3D).material_override
		wm.albedo_color.a = 0.7 * maxf(0.0, 1.0 - a / 4.0)
		for i in range(3, doom_bits.size()):
			var b: Array = doom_bits[i]
			var pn: Node3D = b[0]
			pn.position += (b[1] as Vector3) * dt
			pn.rotation += (b[2] as Vector3) * dt
		dist += a * 40.0
		cpos = E + (n0 * (EARTH_R + dist) + side * dist * 0.25 + Vector3.UP * dist * 0.12)
		look = E
		if a > 1.2 and doom_said < 9:
			doom_said = 9
			_say("GAME OVER")
			cap_t = 3.0
	var off3 := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 0.3 * shake
	cam.position = cpos + off3
	cam.look_at(look, Vector3.UP)
	cam.fov = lerp(cam.fov, 60.0, minf(1.0, dt * 2.0))
	# fade out, and back to the menu
	if s > 10.5:
		black_rect.color = Color(0, 0, 0, clampf((s - 10.5) / 0.8, 0.0, 1.0))
	if s > 11.5:
		_doom_cleanup()
		_bike_cleanup()
		retry_level = "quake"
		_finish_run("THE END", "You didn't choose.\nNo one survived.", true, {"key": "car"})
		black_rect.color = Color(0, 0, 0, 1)

func _doom_cleanup() -> void:
	env.fog_enabled = true
	env.background_mode = Environment.BG_SKY
	black_rect.color = Color(0, 0, 0, black_rect.color.a)
	doom_roid = null
	doom_blast = null
	doom_space = null
	doom_earth = null
	doom_bits.clear()

# the Earth from space: blue oceans, continents, clouds, ice caps, a thin blue atmosphere,
# a moon and the stars, with the impact on the side facing you
const EARTH_SPIN := 1.31
var doom_fires: Array = []

# rough outlines of the continents, (longitude, latitude)
const CONTINENTS := [
	[[-166, 68], [-140, 70], [-110, 72], [-90, 70], [-80, 63], [-62, 58], [-55, 50], [-66, 44], [-76, 35], [-81, 25], [-82, 30], [-90, 29], [-97, 26], [-97, 20], [-87, 21], [-83, 10], [-78, 8], [-90, 14], [-105, 20], [-112, 28], [-118, 34], [-124, 41], [-124, 48], [-133, 56], [-150, 60], [-165, 60]],
	[[-55, 60], [-45, 60], [-20, 70], [-20, 80], [-40, 83], [-65, 80], [-72, 76], [-55, 67]],
	[[-78, 8], [-60, 10], [-50, 0], [-35, -6], [-40, -22], [-48, -27], [-58, -38], [-65, -42], [-68, -55], [-74, -50], [-72, -35], [-71, -18], [-80, -5], [-80, 2]],
	[[-10, 36], [-8, 44], [0, 49], [5, 53], [10, 58], [5, 62], [15, 69], [30, 71], [60, 70], [80, 73], [110, 77], [140, 72], [180, 68], [180, 62], [160, 60], [142, 52], [135, 43], [128, 35], [122, 30], [120, 22], [108, 20], [105, 10], [100, 2], [98, 10], [92, 22], [80, 15], [77, 8], [72, 20], [66, 25], [57, 25], [50, 30], [48, 28], [55, 22], [52, 15], [44, 12], [35, 28], [34, 32], [36, 36], [28, 37], [26, 40], [20, 40], [15, 38], [12, 44], [8, 44], [3, 43], [-5, 36]],
	[[-17, 21], [-16, 12], [-8, 5], [5, 4], [9, 4], [12, -5], [13, -15], [17, -30], [20, -35], [28, -33], [33, -26], [40, -15], [40, -5], [51, 12], [43, 12], [37, 22], [32, 31], [20, 32], [10, 37], [-6, 36], [-10, 30]],
	[[114, -22], [122, -18], [130, -12], [137, -12], [142, -11], [146, -19], [153, -26], [150, -37], [141, -38], [131, -31], [116, -35], [114, -28]],
	[[-6, 50], [2, 51], [0, 58], [-6, 58]],
	[[44, -25], [50, -15], [49, -12], [43, -17]],
	[[95, 5], [105, -6], [115, -8], [118, 0], [110, 2], [100, 6]],
	[[130, 32], [141, 35], [142, 44], [138, 40], [131, 34]],
	[[166, -46], [174, -41], [178, -38], [172, -34], [168, -44]],
]

func _earth_image() -> Image:
	var W := 384
	var H := 192
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	var polys: Array = []
	for c in CONTINENTS:
		var pa := PackedVector2Array()
		var lo := Vector2(999, 999)
		var hi := Vector2(-999, -999)
		for pt in c:
			var v := Vector2(pt[0], pt[1])
			pa.append(v)
			lo = Vector2(minf(lo.x, v.x), minf(lo.y, v.y))
			hi = Vector2(maxf(hi.x, v.x), maxf(hi.y, v.y))
		polys.append([pa, Rect2(lo, hi - lo).grow(1.0)])
	var nz := FastNoiseLite.new()
	nz.seed = 7
	nz.frequency = 0.05
	nz.fractal_octaves = 4
	for y in H:
		var lat: float = 90.0 - (float(y) + 0.5) / H * 180.0
		for x in W:
			var lon: float = (float(x) + 0.5) / W * 360.0 - 180.0
			var p := Vector2(lon, lat)
			var land := lat < -66.0
			for pp in polys:
				if (pp[1] as Rect2).has_point(p) and Geometry2D.is_point_in_polygon(p, pp[0]):
					land = true
					break
			var n: float = nz.get_noise_2d(x, y)
			var c: Color
			if land:
				c = Color8(64, 150, 58).lerp(Color8(120, 176, 72), n * 0.5 + 0.5)
				# deserts: the Sahara, Arabia, the Australian outback, the American southwest
				var desert := (lat > 14.0 and lat < 33.0 and lon > -16.0 and lon < 58.0) or (lat > -32.0 and lat < -18.0 and lon > 118.0 and lon < 146.0) or (lat > 26.0 and lat < 38.0 and lon > -118.0 and lon < -100.0) or (lat > 36.0 and lat < 48.0 and lon > 55.0 and lon < 110.0)
				if desert:
					c = Color8(236, 206, 132).lerp(Color8(206, 166, 100), n * 0.5 + 0.5)
				if absf(lat) > 58.0:
					c = c.lerp(Color8(130, 128, 104), clampf((absf(lat) - 58.0) / 10.0, 0.0, 1.0))
				if absf(lat) > 68.0 or (lon > -60.0 and lon < -20.0 and lat > 62.0):
					c = Color8(236, 240, 246)
			else:
				c = Color8(26, 86, 186).lerp(Color8(48, 124, 214), n * 0.5 + 0.5)
				if absf(lat) > 76.0:
					c = Color8(226, 232, 242)
			img.set_pixel(x, y, c)
	return img

func _cloud_image() -> Image:
	var W := 384
	var H := 192
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	var nz := FastNoiseLite.new()
	nz.seed = 21
	nz.frequency = 0.03
	nz.fractal_octaves = 5
	for y in H:
		var lat: float = 90.0 - (float(y) + 0.5) / H * 180.0
		var band: float = 0.15 + 0.12 * cos(deg_to_rad(lat) * 6.0)
		for x in W:
			var n: float = nz.get_noise_2d(x * 1.6, y) * 0.5 + 0.5
			var a: float = clampf((n - 0.66 + band * 0.5) * 3.2, 0.0, 0.8)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	return img

func _build_earth(E: Vector3, n0: Vector3) -> void:
	doom_earth = Node3D.new()
	doom_space.add_child(doom_earth)
	doom_earth.position = E
	var light := DirectionalLight3D.new()
	light.light_color = Color(1.0, 0.97, 0.92)
	light.light_energy = 1.4
	doom_space.add_child(light)
	light.look_at_from_position(Vector3.ZERO, Vector3(-0.6, -0.3, 1.0), Vector3.UP)
	# the planet itself: a painted map of the real continents, and a cloud layer over it
	var globe := Node3D.new()
	doom_earth.add_child(globe)
	globe.rotation.y = EARTH_SPIN
	var sm := SphereMesh.new()
	sm.radius = EARTH_R
	sm.height = EARTH_R * 2.0
	sm.radial_segments = 64
	sm.rings = 32
	var em := StandardMaterial3D.new()
	var tex := ImageTexture.create_from_image(_earth_image())
	em.albedo_texture = tex
	em.roughness = 0.85
	em.emission_enabled = true
	em.emission_texture = tex
	em.emission_energy_multiplier = 0.22
	var gm := MeshInstance3D.new()
	gm.mesh = sm
	gm.material_override = em
	globe.add_child(gm)
	var cm := SphereMesh.new()
	cm.radius = EARTH_R * 1.012
	cm.height = EARTH_R * 2.024
	cm.radial_segments = 64
	cm.rings = 32
	var cmat := StandardMaterial3D.new()
	cmat.albedo_texture = ImageTexture.create_from_image(_cloud_image())
	cmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cmat.emission_enabled = true
	cmat.emission = Color(0.25, 0.25, 0.28)
	var cl := MeshInstance3D.new()
	cl.mesh = cm
	cl.material_override = cmat
	cl.name = "clouds"
	globe.add_child(cl)
	doom_fires.clear()
	var atm := _mi(_soft_ball(Color(0.4, 0.7, 1.0, 0.2)), Vector3.ZERO, _nofog(Color(0.45, 0.72, 1.0, 0.16)), doom_earth, false)
	atm.scale = Vector3.ONE * EARTH_R * 2.12
	# the impact on the side facing you
	var fire := _mi(_soft_ball(Color(1.0, 0.6, 0.2, 0.9)), n0 * EARTH_R, _nofog(Color(1.0, 0.55, 0.18, 0.85)), doom_earth, false)
	fire.name = "fire"
	_mi(_soft_ball(Color(1.0, 0.9, 0.6)), Vector3.ZERO, _nofog(Color(1.0, 0.92, 0.7, 0.95)), fire, false).scale = Vector3.ONE * 0.55
	_mi(_soft_ball(Color(0.7, 0.12, 0.04, 0.4)), Vector3.ZERO, _nofog(Color(0.7, 0.14, 0.05, 0.35)), fire, false).scale = Vector3.ONE * 1.5
	var tor := TorusMesh.new()
	tor.inner_radius = 0.92
	tor.outer_radius = 1.0
	tor.rings = 64
	tor.ring_segments = 6
	var ring := _mi(tor, n0 * EARTH_R, _nofog(Color(1.0, 0.55, 0.15, 0.85)), doom_earth, false)
	ring.name = "ring"
	ring.basis = Basis(Quaternion(Vector3.UP, n0))
	# the cracks glowing through the crust just before it blows
	var cracks := Node3D.new()
	cracks.name = "cracks"
	doom_earth.add_child(cracks)
	cracks.visible = false
	var hot := _nofog(Color(1.0, 0.5, 0.12, 0.95))
	for k in 18:
		var d := (n0 + Vector3(randf_range(-0.9, 0.9), randf_range(-0.9, 0.9), randf_range(-0.9, 0.9))).normalized()
		var cr := _mi(_cyl(1.0, 1.0, 4), d * (EARTH_R + 0.3), hot, cracks, false)
		cr.basis = Basis.looking_at(d) * Basis.from_euler(Vector3(0, 0, randf() * TAU)) * Basis.from_scale(Vector3(0.5, randf_range(10.0, 30.0), 0.5))
	# the moon, and the stars
	var moon := _mi(_rock_mesh(16.0), E + Vector3(-190.0, 60.0, 120.0), _mat(Color8(170, 168, 162), "noise", 0.3, 0.15), doom_space, false)
	moon.scale = Vector3(1.0, 1.33, 1.0)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var star := SphereMesh.new()
	star.radius = 1.0
	star.height = 2.0
	star.radial_segments = 4
	star.rings = 2
	star.material = _nofog(Color(1, 1, 1, 1))
	mm.mesh = star
	mm.instance_count = 500
	for i in 500:
		var d := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).normalized()
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * randf_range(1.0, 3.2)), E + d * 3000.0))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	doom_space.add_child(mmi)

# turning onto the main road: left takes you home, right takes you on... into the earthquake
func _update_carturn(dt: float) -> void:
	landed_t += dt
	_volcano_erupt(dt, landed_t)
	_update_bombs(dt)
	erupt_k = 0.0
	shake = maxf(shake - dt * 2.0, 0.0)
	var sgn: float = float(c_turn)
	var corner := _bike_pos(0.0, J_T, _bike_h(0.0, J_T) + 1.3)
	var exit_off: float = sgn * 26.0
	var p2 := _bike_pos(exit_off, J_T, _bike_h(exit_off, J_T) + 1.3)
	var lb: float = ct_p0.distance_to(corner) + corner.distance_to(p2) * 0.8
	var stop_s: float = lb + (absf(HOME_OFF) - 26.0 - 12.0)
	# slow for the corner, then away down the road; for home, roll to a stop at the house
	var want_v: float = 13.0 if ct_s < lb else 22.0
	if c_turn < 0:
		want_v = minf(want_v, maxf(0.0, (stop_s - ct_s) * 0.9))
	ct_v += (want_v - ct_v) * minf(1.0, dt * 1.8)
	ct_s += ct_v * dt
	var pos: Vector3
	var look: Vector3
	if c_turn > 0 and ct_s < 0.5 and ct_s + ct_v * dt >= 0.5:
		a_hits.append([0.0, 2.0])
		a_thumps.append([0.0, 0.8, 0.0])
		shake = maxf(shake, 0.4)
		_buzz(200)
	if ct_s < lb:
		var u: float = ct_s / lb
		pos = ct_p0 * (1.0 - u) * (1.0 - u) + corner * 2.0 * (1.0 - u) * u + p2 * u * u
		var tan: Vector3 = (corner - ct_p0) * 2.0 * (1.0 - u) + (p2 - corner) * 2.0 * u
		look = pos + tan.normalized() * 14.0
		wheel.rotation.y = -sgn * 1.6 * sin(PI * u)
	else:
		var o: float = exit_off + sgn * (ct_s - lb)
		ct_o = o
		pos = _bike_pos(o, J_T, _bike_h(o, J_T) + 1.3)
		var oa: float = o + sgn * 14.0
		look = _bike_pos(oa, J_T, _bike_h(oa, J_T) + 1.0)
		wheel.rotation.y = lerpf(wheel.rotation.y, 0.0, minf(1.0, dt * 3.0))
		var gone: float = ct_s - lb
		if c_turn > 0:
			# the main road out: the camera breaks free and the long drive to dawn begins
			if gone > 5.0:
				_start_coast(pos, o)
				return
		else:
			home_k = clampf(gone / 90.0, 0.0, 1.0)
			# your family, looking up as the car pulls in, then waving
			if gone > 50.0:
				var hp: Vector3 = (family[0][0] as Node3D).global_position
				look = look.lerp(hp + Vector3(0, 1.2, 0), clampf((gone - 50.0) / 50.0, 0.0, 0.8))
			if ct_v < 0.3 and home_t < 0.0:
				home_t = 0.0
				_say("HOME.")
				cap_t = 3.0
				a_thumps.append([0.0, 0.5, 0.0])
	if c_done > 0.0:
		c_done += dt
		if c_done > 2.8:
			shake = maxf(shake, 0.3 + 0.9 * clampf((c_done - 2.8) / 1.6, 0.0, 1.0))
			if fmod(c_done, 0.3) < dt:
				a_thumps.append([0.0, 0.9, 0.0])
				_buzz(80)
		if c_done > 3.4 and c_done - dt <= 3.4:
			_say("EARTHQUAKE!")
			cap_t = 1.6
			a_hits.append([0.0, 4.0])
		if c_done > 4.8:
			_bike_finish()
			return
	for fm in family:
		fm[2] += dt
		var arms: Array = fm[1]
		var fb: Node3D = fm[0]
		var hd: Node3D = fm[4]
		if not hs_grabbed and fb.get_parent() == j_house:
			# turn round to watch the car come in, and tip their heads to follow it
			var lp: Vector3 = j_house.to_local(cam.global_position) - fb.position
			var yaw: float = atan2(-lp.x, -lp.z)
			fb.rotation.y = lerp_angle(fb.rotation.y, clampf(yaw, -1.2, 1.2) * home_k, minf(1.0, dt * 2.0))
			hd.rotation.y = lerp_angle(hd.rotation.y, clampf(yaw - fb.rotation.y, -0.7, 0.7), minf(1.0, dt * 3.0))
			hd.rotation.x = 0.12 * sin(fm[2] * 0.7)
		elif hs_grabbed:
			# held up in the tentacle: arms flail, heads thrown back
			hd.rotation.x = lerpf(hd.rotation.x, 0.5, minf(1.0, dt * 2.0))
		fb.scale.y = fm[3] * (1.0 + 0.012 * sin(fm[2] * 2.4))
		var wave: float = clampf(home_k * 1.5 - 0.3, 0.0, 1.0)
		for k in arms.size():
			var sx: float = -1.0 if k == 0 else 1.0
			(arms[k] as Node3D).rotation.z = sx * wave * (2.4 + 0.5 * sin(fm[2] * 9.0 + k))
		if fm[3] < 0.8:
			(fm[0] as Node3D).position.y = absf(sin(fm[2] * 6.0)) * 0.3 * wave
	if home_t >= 0.0:
		if home_t == 0.0:
			hs_seat = cam.position
			hs_look = look
			hs_off = ct_o
		home_t += dt
		_home_scene(dt)
		return
	var off3 := Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * 0.04 * shake
	cam.position = pos + off3
	cam.look_at(look, Vector3.UP)
	# pulling up at home, the view closes in on your family
	cam.fov = lerp(cam.fov, lerpf(78.0, 50.0, home_k) if c_turn < 0 else 78.0, minf(1.0, dt * 2.0))

# home... and then the sky tears open. You climb out, the camera pulls back to your family,
# the sky turns to a psychedelic magenta-red, something unimaginably vast rises behind the
# house and takes your family, tentacles burst from the ground and drag the house under, and
# you run and jump into the vortex after them. To be continued.
const MON_BACK := 175.0           # how far behind the house its head comes up
func _home_scene(dt: float) -> void:
	var t := home_t
	# through the pit and into his realm
	if t > 18.2:
		_void_scene(dt, t - 18.2)
		return
	var hpos: Vector3 = j_house.global_position
	var carp := _bike_pos(hs_off, J_T, _bike_h(hs_off, J_T))
	var road_dir: Vector3 = (_bike_pos(hs_off + float(c_turn), J_T, 0.0) - _bike_pos(hs_off, J_T, 0.0)).normalized()
	if hs_fx == null:
		hs_said = 0
		hs_grabbed = false
		hs_house0 = hpos
		hs_fx = Node3D.new()
		bike_world.add_child(hs_fx)
	var to_house: Vector3 = (hs_house0 - carp)
	to_house.y = 0.0
	to_house = to_house.normalized()
	var look := hs_look
	var cpos := hs_seat
	var stand: Vector3 = carp + to_house * 2.0 + Vector3(0, 1.7, 0)
	var wide: Vector3 = carp - to_house * 16.0 - road_dir * 6.0 + Vector3(0, 6.0, 0)
	if t < 1.0:
		pass
	elif t < 1.8:
		# out of the car
		if cockpit.visible:
			_car_lights(false)
			cockpit.visible = false
			for a in hands:
				a.visible = false
			if bike_car == null or not is_instance_valid(bike_car):
				bike_car = Node3D.new()
				bike_world.add_child(bike_car)
				_car_body(bike_car, _mat(Color8(214, 58, 48), "metal", 1.0))
			bike_car.visible = true
			bike_car.position = carp
			bike_car.rotation = Vector3(0, atan2(road_dir.x, road_dir.z), 0)
			a_thumps.append([0.0, 0.5, 0.0])
		var k := _smooth((t - 1.0) / 0.8)
		cpos = hs_seat.lerp(stand, k)
		look = hs_look.lerp(hs_house0 + Vector3(0, 1.5, 0), k)
	else:
		# the camera pulls back and up: you, the car, the house, your family
		var k := _smooth(clampf((t - 1.8) / 2.6, 0.0, 1.0))
		cpos = stand.lerp(wide, k)
		look = hs_house0 + Vector3(0, 2.0, 0)
		if t > 2.2 and hs_said == 0:
			hs_said = 1
			_say("YOUR FAMILY IS SAFE.")
			cap_t = 2.0
	# the sky opens and everything turns to a psychedelic nightmare
	if t > 4.6:
		purple_k = clampf((t - 4.6) / 1.6, 0.0, 1.0)
		if hs_rift == null:
			hs_rift = Node3D.new()
			hs_fx.add_child(hs_rift)
			# it tears open in the bright glow of the sky, where the sun was
			var sdir: Vector3 = sun.global_transform.basis.z.normalized()
			if sdir.y < 0.25:
				sdir.y = 0.25
				sdir = sdir.normalized()
			# far behind his head, so it never cuts through it
			hs_rift.position = cam.global_position + sdir * 1500.0
			var q := QuadMesh.new()
			q.size = Vector2(3.2, 1.9)
			var bhm := ShaderMaterial.new()
			var bsh := Shader.new()
			bsh.code = BLACKHOLE_SHADER
			bhm.shader = bsh
			_mi(q, Vector3.ZERO, bhm, hs_rift, false)
			flash = 1.2
			a_hits.append([0.0, 6.0])
			a_thumps.append([0.0, 1.8, 0.0])
			_buzz(400)
		hs_rift.scale = Vector3.ONE * 815.0 * _smooth(clampf((t - 4.6) / 2.4, 0.0, 1.0))
		# always face the camera, with the disc kept level
		var to_cam: Vector3 = cam.global_position - hs_rift.global_position
		to_cam.y = 0.0
		hs_rift.rotation = Vector3(0, atan2(to_cam.x, to_cam.z), 0)
		var bhq: MeshInstance3D = hs_rift.get_child(0)
		(bhq.material_override as ShaderMaterial).set_shader_parameter("sky", env.fog_light_color)
		if fmod(t, 1.1) < dt:
			flash = maxf(flash, 0.4)
			a_thumps.append([0.0, 0.8, 0.0])
		if hs_said == 1 and t > 5.0:
			hs_said = 2
			_say("THE SKY IS OPENING!")
			cap_t = 2.0
		if t < 6.4:
			look = look.lerp(hs_rift.position, 0.3 * purple_k)
	# its head rises out of the ground behind the house: so vast it fills the sky
	var mbase: Vector3 = hs_house0 + to_house * MON_BACK
	if t > 6.2:
		if hs_mon == null:
			_build_monster(mbase, to_house)
		var rise: float = _smooth(clampf((t - 6.2) / 3.4, 0.0, 1.0))
		var sink: float = _smooth(clampf((t - 12.6) / 3.0, 0.0, 1.0))
		hs_mon.position = mbase + Vector3(0, -HEAD_H * 1.3 * (1.0 - rise) - HEAD_H * 1.4 * sink, 0)
		hs_mon.rotation.z = 0.02 * sin(t * 0.5)
		if t < 9.6 and fmod(t, 0.25) < dt:
			# earth and rock thrown off as it breaks the surface
			var a := randf() * TAU
			_burst(mbase + Vector3(cos(a), 0, sin(a)) * randf_range(60.0, 120.0) + Vector3(0, 3, 0), 16, Color8(110, 90, 80))
			shake = maxf(shake, 1.3)
			a_thumps.append([0.0, 1.2, 0.0])
		_update_face_tentacles(t)
		if hs_mist != null:
			hs_mist.emitting = t < 12.0
		# a low camera looking up: the head fills the screen and spills off both sides
		if t < 15.0:
			var mlook: Vector3 = mbase + Vector3(0, HEAD_LOOK * rise, 0)
			var w: float = clampf((t - 6.2) / 1.4, 0.0, 1.0) * (1.0 - clampf((t - 12.8) / 1.5, 0.0, 1.0))
			look = look.lerp(mlook, w)
			cpos = cpos.lerp(wide + Vector3(0, -3.5, 0), clampf((t - 6.2) / 1.2, 0.0, 1.0))
		if hs_said == 2 and t > 7.6:
			hs_said = 3
			_say("WHAT IS THAT?!")
			cap_t = 2.2
			a_hits.append([0.0, 6.0])
			a_thumps.append([0.0, 2.0, 0.0])
			_buzz(600)
		# one of its face tentacles snakes down, wraps up your family and lifts them away
		var fam_c: Vector3 = hs_house0 + (hs_house0 - mbase).normalized() * 11.5
		fam_c.y = hs_house0.y
		var root: Vector3 = hs_mon.global_transform * Vector3(0, HEAD_C - 40.0, -80.0)
		var rest: Vector3 = hs_mon.global_transform * Vector3(-20.0, 30.0, -150.0)
		var hp2: Vector3 = rest
		if t > 9.4 and t < 10.6:
			hp2 = rest.lerp(fam_c + Vector3(0, 2.0, 0), _smooth((t - 9.4) / 1.2))
		elif t >= 10.6:
			var up: Vector3 = hs_mon.global_transform * Vector3(-10.0, HEAD_C - 20.0, -110.0)
			hp2 = (fam_c + Vector3(0, 2.0, 0)).lerp(up, _smooth(clampf((t - 10.6) / 1.6, 0.0, 1.0)))
			if not hs_grabbed:
				hs_grabbed = true
				for fm in family:
					(fm[0] as Node3D).reparent(hs_hand)
				_say("NO! LET THEM GO!")
				cap_t = 2.4
				shake = 1.4
				a_hits.append([0.0, 4.0])
				_buzz(500)
		hs_hand.global_position = hp2
		_chain(hs_grab, root, root.lerp(hp2, 0.35) + Vector3(0, -30.0, 0), hp2 + Vector3(0, 30.0, 0), hp2, 1.0)
		if t > 9.2 and t < 11.0:
			look = look.lerp(hp2, 0.35)
	# tentacles burst out of the ground around the house and drag it under
	if t > 11.2:
		if hs_gt.is_empty():
			_build_ground_tentacles()
			flash = maxf(flash, 0.6)
			shake = 1.6
			a_hits.append([0.0, 7.0])
			a_thumps.append([0.0, 2.0, 0.0])
			_buzz(700)
			_say("THE HOUSE!")
			cap_t = 1.8
		var g: float = _smooth(clampf((t - 11.2) / 1.2, 0.0, 1.0))
		var down: float = 26.0 * _smooth(clampf((t - 12.6) / 2.2, 0.0, 1.0))
		_update_ground_tentacles(g, down, t)
		j_house.position.y = hs_house0.y - down
		if t > 12.6 and fmod(t, 0.2) < dt and down < 25.0:
			_burst(hs_house0 + Vector3(randf_range(-8, 8), 0.5, randf_range(-8, 8)), 10, Color8(120, 90, 80))
			shake = maxf(shake, 1.2)
		if t < 15.0:
			look = look.lerp(hs_house0 + Vector3(0, 3.0, 0), clampf((t - 11.2) / 0.8, 0.0, 1.0) * 0.8)
	# where the house was: a swirling, glowing pit
	if t > 13.2:
		if hs_bh == null:
			hs_bh = Node3D.new()
			hs_fx.add_child(hs_bh)
			hs_bh.position = hs_house0 + Vector3(0, 0.3, 0)
			var tor2 := TorusMesh.new()
			tor2.inner_radius = 0.82
			tor2.outer_radius = 1.0
			tor2.rings = 32
			tor2.ring_segments = 6
			for rr in [[1.0, Color(1.0, 0.3, 0.9, 0.95)], [0.78, Color(0.4, 0.95, 1.0, 0.9)], [0.58, Color(1.0, 0.25, 0.25, 0.9)], [0.4, Color(0.7, 0.2, 1.0, 0.9)]]:
				var ring := _mi(tor2, Vector3.ZERO, _nofog(rr[1]), hs_bh, false)
				ring.scale = Vector3(rr[0], 0.3, rr[0])
			_mi(_cyl(0.42, 0.05, 24), Vector3(0, 0.05, 0), _nofog(Color(0.0, 0.0, 0.0)), hs_bh, false)
		hs_bh.scale = Vector3(13.0, 13.0, 13.0) * _smooth(clampf((t - 13.2) / 1.4, 0.0, 1.0))
		var ri2 := 0
		for c in hs_bh.get_children():
			(c as Node3D).rotation.y += dt * (1.5 + ri2) * (1.0 if ri2 % 2 == 0 else -1.0)
			ri2 += 1
	# you run for it... and jump in after them
	if t > 15.0:
		var edge: Vector3 = hs_house0 - to_house * 13.0 + Vector3(0, 1.7, 0)
		if t < 15.6:
			var k := _smooth((t - 15.0) / 0.6)
			cpos = (wide + Vector3(0, -3.0, 0)).lerp(stand, k)
			look = look.lerp(hs_house0, k)
		elif t < 17.4:
			var k := (t - 15.6) / 1.8
			cpos = stand.lerp(edge, k) + Vector3(0, absf(sin(t * 10.0)) * 0.12, 0)
			look = hs_house0 + Vector3(0, -2.0, 0)
			if hs_said < 5:
				hs_said = 5
				_say("I'M COMING FOR YOU!")
				cap_t = 2.0
			if fmod(t, 0.3) < dt:
				a_thumps.append([0.0, 0.3, 0.0])
		else:
			# the leap: up, over the edge, and down into the swirl
			var k := clampf((t - 17.4) / 1.4, 0.0, 1.0)
			var air: Vector3 = edge.lerp(hs_house0 + Vector3(0, -6.0, 0), k)
			air.y += 4.0 * sin(PI * minf(k * 1.4, 1.0))
			cpos = air
			look = hs_house0 + Vector3(0, -40.0, 0) + (hs_house0 - edge).normalized() * 6.0
			if hs_said < 6:
				hs_said = 6
				a_hits.append([0.0, 5.0])
				_buzz(300)
	# you, small in the foreground, holding up a red flare against it
	if t > 1.8 and t < 15.0:
		if hs_me == null:
			_build_me()
		hs_me.visible = true
		hs_me.position = carp + to_house * 4.0
		hs_me.rotation.y = atan2(-to_house.x, -to_house.z)
		hs_flare.light_energy = 3.0 + 0.8 * sin(t * 23.0) + 0.5 * sin(t * 37.0)
	elif hs_me != null:
		hs_me.visible = false
	var off3 := Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * 0.04 * shake
	cam.position = cpos + off3
	cam.look_at(look, Vector3.UP if absf((look - cpos).normalized().y) < 0.97 else Vector3.FORWARD)
	if t > 6.0:
		cam.rotate_object_local(Vector3(0, 0, 1), 0.03 * sin(t * 0.8))
	if t > 17.4:
		cam.rotate_object_local(Vector3(0, 0, 1), pow(clampf((t - 17.4) / 1.4, 0.0, 1.0), 2.0) * 8.0)
		cam.fov = lerp(cam.fov, 118.0, minf(1.0, dt * 1.5))
	else:
		cam.fov = lerp(cam.fov, 74.0, minf(1.0, dt * 2.0))
	# cut to black
	# the pit swallows you in a blinding white
	if t > 17.7:
		black_rect.color = Color(1, 1, 1, clampf((t - 17.7) / 0.5, 0.0, 1.0))

# six tentacles bursting up out of the ground around the house and curling over the roof
func _build_ground_tentacles() -> void:
	var skin := _mat(Color8(70, 40, 80), "strata", 0.3, 0.25)
	var suck := _mat(Color8(220, 120, 170), "skin", 1.0, 0.6)
	for k in 6:
		var ang: float = TAU * float(k) / 6.0 + 0.3
		var base: Vector3 = hs_house0 + Vector3(cos(ang), 0, sin(ang)) * randf_range(10.0, 13.0)
		var segs: Array = []
		for i in 12:
			var r: float = lerpf(1.7, 0.3, float(i) / 11.0)
			var cyl := CylinderMesh.new()
			cyl.top_radius = r * 0.85
			cyl.bottom_radius = r
			cyl.height = 1.0
			cyl.radial_segments = 8
			var m := _mi(cyl, Vector3.ZERO, skin, hs_fx, false)
			m.visible = false
			if i % 2 == 1:
				_mi(_soft_ball(Color(1, 0.5, 0.7)), Vector3(0, 0, -r * 0.8), suck, m, false).scale = Vector3(r * 0.7, 0.3, r * 0.7)
			segs.append(m)
		hs_gt.append([base, segs, ang, randf() * TAU])

func _update_ground_tentacles(g: float, down: float, t: float) -> void:
	for tn in hs_gt:
		var base: Vector3 = tn[0] - Vector3(0, down, 0)
		var ang: float = tn[2]
		var out := Vector3(cos(ang), 0, sin(ang))
		var top: Vector3 = base + Vector3(0, 20.0, 0) + out * 4.0 + Vector3(sin(t * 1.3 + tn[3]), 0, cos(t * 1.1 + tn[3])) * 1.5
		var tip: Vector3 = hs_house0 - Vector3(0, down, 0) + Vector3(0, 7.0, 0) - out * 1.5
		var segs: Array = tn[1]
		var n := segs.size()
		var pts: Array = []
		for i in n + 1:
			var s: float = float(i) / n * g
			pts.append(base * (1.0 - s) * (1.0 - s) + top * 2.0 * (1.0 - s) * s + tip * s * s)
		for i in n:
			var m: MeshInstance3D = segs[i]
			var a: Vector3 = pts[i]
			var b: Vector3 = pts[i + 1]
			var ln: float = a.distance_to(b)
			m.visible = g > 0.02 and ln > 0.01
			if not m.visible:
				continue
			m.global_position = (a + b) * 0.5
			var d: Vector3 = (b - a).normalized()
			m.look_at(b, Vector3.UP if absf(d.y) < 0.95 else Vector3.FORWARD)
			m.rotate_object_local(Vector3(1, 0, 0), -PI * 0.5)
			m.scale = Vector3(1.0, ln * 1.08, 1.0)

# only its head ever comes out of the ground: a dark, rugged dome hundreds of feet tall with
# red slit eyes, and a curtain of face tentacles hanging down to the ground and curling
const HEAD_C := 92.0             # height of the head's centre above the ground
const HEAD_LOOK := 88.0          # where the low camera looks, so the head fills ~80% of the screen
const HEAD_H := 200.0
func _build_monster(pos: Vector3, fwd: Vector3) -> void:
	hs_mon = Node3D.new()
	hs_fx.add_child(hs_mon)
	hs_mon.position = pos + Vector3(0, -HEAD_H * 1.3, 0)
	# local -z faces you
	hs_mon.rotation.y = atan2(fwd.x, fwd.z)
	var skin := _mat(Color8(62, 80, 76), "strata", 0.015, 0.2)
	var dark := _mat(Color8(34, 44, 44), "strata", 0.02, 0.14)
	var head := _mi(_ball(1.0, 32), Vector3(0, HEAD_C, 0), skin, hs_mon, false)
	head.scale = Vector3(112.0, 108.0, 96.0)
	# lit from the front by the glow of the rift, so every fold and ridge reads
	for lp in [[Vector3(-140.0, 220.0, -260.0), Color(1.0, 0.35, 0.85), 2.5], [Vector3(160.0, 60.0, -220.0), Color(0.4, 0.7, 1.0), 1.4]]:
		var key := OmniLight3D.new()
		key.light_color = lp[1]
		key.light_energy = lp[2]
		key.omni_range = 520.0
		key.omni_attenuation = 0.4
		key.position = lp[0]
		hs_mon.add_child(key)
	# ridges and folds across the dome, heavy brows over the eyes
	for k in 7:
		var rg := _mi(_rock_mesh(1.0), Vector3(randf_range(-70, 70), HEAD_C + randf_range(20, 90), randf_range(-70, -20)), dark, hs_mon, false)
		rg.scale = Vector3(randf_range(18, 34), randf_range(8, 14), randf_range(14, 24))
	for sx in [-1.0, 1.0]:
		var brow := _box(Vector3(46.0, 10.0, 16.0), Vector3(sx * 34.0, HEAD_C + 36.0, -88.0), dark, hs_mon)
		brow.rotation.z = sx * 0.25
		var eye := _mi(_soft_ball(Color(1.0, 0.12, 0.04)), Vector3(sx * 34.0, HEAD_C + 24.0, -95.0), _nofog(Color(1.0, 0.12, 0.04)), hs_mon, false)
		eye.scale = Vector3(22.0, 5.0, 4.0)
		eye.rotation.z = sx * 0.22
		var core := _mi(_soft_ball(Color(1.0, 0.7, 0.4)), Vector3(sx * 34.0, HEAD_C + 24.0, -97.5), _nofog(Color(1.0, 0.75, 0.45)), hs_mon, false)
		core.scale = Vector3(9.0, 1.6, 1.5)
		core.rotation.z = sx * 0.22
		if not lite:
			var eg := OmniLight3D.new()
			eg.light_color = Color(1.0, 0.15, 0.08)
			eg.light_energy = 8.0
			eg.omni_range = 90.0
			eg.position = Vector3(sx * 34.0, HEAD_C + 20.0, -115.0)
			hs_mon.add_child(eg)
	# ---- detail, all of it sitting on the skin: bulges and folds, a crest of horns, deep
	# eye sockets with a red glow, and mist pouring off it as it rises
	var mid := _mat(Color8(74, 92, 86), "strata", 0.02, 0.2)
	var rx := 112.0
	var ry := 108.0
	var rz := 96.0
	var surf := func(a: float, e: float) -> Array:
		var p := Vector3(rx * sin(a) * cos(e), HEAD_C + ry * sin(e), -rz * cos(a) * cos(e))
		var n := Vector3((p.x) / (rx * rx), (p.y - HEAD_C) / (ry * ry), p.z / (rz * rz)).normalized()
		return [p, n]
	for k in (8 if lite else 16):
		# swellings set into the forehead, temples and cheeks, flattened against the skin
		var a: float = randf_range(-1.15, 1.15)
		var e: float = randf_range(0.05, 0.85)
		var sn: Array = surf.call(a, e)
		var sz: float = randf_range(14.0, 26.0)
		var lm := _mi(_rock_mesh(1.0), Vector3.ZERO, mid if k % 2 else dark, hs_mon, false)
		var up_v := Vector3.UP if absf((sn[1] as Vector3).y) < 0.95 else Vector3.FORWARD
		lm.transform = Transform3D(Basis.looking_at(sn[1], up_v) * Basis.from_scale(Vector3(sz, sz * 0.7, sz * 0.3)), (sn[0] as Vector3) - (sn[1] as Vector3) * sz * 0.08)
	var nh: int = 5 if lite else 9
	for k in nh:
		# a crest of horns rooted along the top of the dome, swept back
		var a: float = -0.9 + 1.8 * float(k) / float(nh - 1)
		var e: float = 1.0 - absf(a) * 0.35
		var sn: Array = surf.call(a, e)
		var dirv: Vector3 = ((sn[1] as Vector3) + Vector3(0, 0.2, 0.9)).normalized()
		var hl: float = (46.0 - absf(a) * 18.0) * randf_range(0.85, 1.1)
		var horn := _mi(_cone(6.0 - absf(a) * 1.5, hl, 7), Vector3.ZERO, dark, hs_mon, false)
		horn.transform = Transform3D(Basis(Quaternion(Vector3.UP, dirv)), (sn[0] as Vector3) + dirv * (hl * 0.5 - 4.0))
	for sx in [-1.0, 1.0]:
		# sunken sockets and a soft red glow around each eye
		var sock := _mi(_rock_mesh(1.0), Vector3(sx * 34.0, HEAD_C + 23.0, -88.0), _mat(Color8(14, 16, 18), "strata", 0.05), hs_mon, false)
		sock.scale = Vector3(26.0, 10.0, 6.0)
		var halo := _mi(_soft_ball(Color(1.0, 0.1, 0.05, 0.22)), Vector3(sx * 34.0, HEAD_C + 24.0, -99.0), _nofog(Color(1.0, 0.1, 0.04, 0.2)), hs_mon, false)
		halo.scale = Vector3(36.0, 12.0, 2.0)
		halo.rotation.z = sx * 0.22
	if not lite:
		var mist := CPUParticles3D.new()
		mist.amount = 40
		mist.lifetime = 4.0
		mist.local_coords = false
		mist.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		mist.emission_box_extents = Vector3(100.0, 30.0, 10.0)
		mist.position = Vector3(0, HEAD_C + 40.0, -70.0)
		mist.direction = Vector3.DOWN
		mist.spread = 15.0
		mist.initial_velocity_min = 10.0
		mist.initial_velocity_max = 20.0
		mist.gravity = Vector3(0, -14.0, 0)
		mist.scale_amount_min = 5.0
		mist.scale_amount_max = 10.0
		var mm2 := SphereMesh.new()
		mm2.radius = 0.5
		mm2.height = 1.0
		mm2.radial_segments = 6
		mm2.rings = 3
		mm2.material = _unshaded(Color(0.72, 0.72, 0.8, 0.22))
		mist.mesh = mm2
		hs_mon.add_child(mist)
		hs_mist = mist
	# the face tentacles: one evenly spaced row reaching down to the ground and curling at the
	# ends, with pale suckers, and a few short ones hanging higher up behind them
	hs_tent.clear()
	var tskin := _mat(Color8(64, 80, 76), "strata", 0.02, 0.2)
	var tskin2 := _mat(Color8(46, 58, 56), "strata", 0.02, 0.16)
	var nt: int = 7 if lite else 11
	for k in nt:
		var x: float = -70.0 + 140.0 * float(k) / float(nt - 1)
		var segs := _make_chain(16, 10.0 - absf(x) * 0.04, 2.2, tskin)
		hs_tent.append([segs, x, randf() * TAU, randf_range(0.8, 1.1), 1.0, _make_suckers(7)])
	for k in (3 if lite else 6):
		var x: float = -45.0 + 90.0 * float(k) / float(5 if not lite else 2) + 9.0
		var segs := _make_chain(12, 6.0, 1.4, tskin2)
		hs_tent.append([segs, x, randf() * TAU, randf_range(1.0, 1.4), 0.5, []])
	# the one that reaches for your family
	hs_hand = Node3D.new()
	hs_fx.add_child(hs_hand)
	hs_grab = _make_chain(18, 8.0, 2.0, tskin)

func _make_chain(n: int, r0: float, r1: float, m: Material) -> Array:
	var segs: Array = []
	for i in n:
		var r: float = lerpf(r0, r1, float(i) / float(n - 1))
		var cyl := CylinderMesh.new()
		cyl.top_radius = r * 0.88
		cyl.bottom_radius = r
		cyl.height = 1.0
		cyl.radial_segments = 8
		var mi := _mi(cyl, Vector3.ZERO, m, hs_fx, false)
		mi.visible = false
		segs.append(mi)
	return segs

# lay a chain of segments along a cubic curve
func _chain(segs: Array, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, upto: float) -> void:
	var n := segs.size()
	var pts: Array = []
	for i in n + 1:
		var u: float = float(i) / n * upto
		var a := 1.0 - u
		pts.append(p0 * a * a * a + p1 * 3.0 * a * a * u + p2 * 3.0 * a * u * u + p3 * u * u * u)
	for i in n:
		var m: MeshInstance3D = segs[i]
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var ln: float = a.distance_to(b)
		m.visible = ln > 0.01
		if not m.visible:
			continue
		m.global_position = (a + b) * 0.5
		var d: Vector3 = (b - a).normalized()
		m.look_at(b, Vector3.UP if absf(d.y) < 0.95 else Vector3.FORWARD)
		m.rotate_object_local(Vector3(1, 0, 0), -PI * 0.5)
		m.scale = Vector3(1.0, ln * 1.1, 1.0)

func _make_suckers(n: int) -> Array:
	var out: Array = []
	var sm := _mat(Color8(150, 140, 128), "skin", 1.0, 0.2)
	for i in n:
		var d := _mi(_cyl(1.0, 0.3, 10), Vector3.ZERO, sm, hs_fx, false)
		d.visible = false
		out.append(d)
	return out

# pale suckers along the underside of a tentacle, on every other segment, facing you
func _place_suckers(sk: Array, segs: Array) -> void:
	for i in sk.size():
		var si: int = 2 + i * 2
		var d: MeshInstance3D = sk[i]
		if si >= segs.size():
			d.visible = false
			continue
		var seg: MeshInstance3D = segs[si]
		d.visible = seg.visible
		if not seg.visible:
			continue
		var r: float = (seg.mesh as CylinderMesh).bottom_radius
		var to_cam: Vector3 = (cam.global_position - seg.global_position).normalized()
		d.global_position = seg.global_position + to_cam * r * 0.8
		d.look_at(seg.global_position + to_cam * (r + 5.0), Vector3.UP if absf(to_cam.y) < 0.95 else Vector3.FORWARD)
		d.rotate_object_local(Vector3(1, 0, 0), PI * 0.5)
		d.scale = Vector3(r * 0.42, 1.0, r * 0.42)

func _update_face_tentacles(t: float) -> void:
	var xf: Transform3D = hs_mon.global_transform
	for tn in hs_tent:
		var x: float = tn[1]
		var ph: float = tn[2] + t * 0.6 * tn[3]
		var reach0: float = tn[4]
		var root := xf * (Vector3(x * 0.8, HEAD_C - 30.0 - absf(x) * 0.25, -78.0 + absf(x) * 0.2) if reach0 >= 1.0 else Vector3(x * 0.8, HEAD_C - 12.0, -86.0))
		var c := xf * Vector3(x * 1.1 + sin(ph) * 6.0, HEAD_C - 70.0, -112.0 + cos(ph) * 5.0)
		var g := xf * Vector3(x * 1.5, 2.0, -128.0 - absf(sin(x)) * 20.0)
		var tip := xf * Vector3(x * 1.7 + signf(x + 0.01) * 14.0, 16.0 + 4.0 * sin(ph * 1.3), -150.0 + 6.0 * sin(ph))
		# keep the ground part on the ground even while the head is still rising
		g.y = maxf(g.y, hs_house0.y + 1.0)
		tip.y = maxf(tip.y, hs_house0.y + 6.0)
		var reach: float = tn[4]
		if reach < 1.0:
			# the shorter back row hangs and writhes in front of the face
			g = root.lerp(g, reach) + Vector3(sin(ph * 1.7) * 6.0, 0, 0)
			tip = root.lerp(tip, reach * 0.9) + Vector3(cos(ph * 1.4) * 8.0, 10.0, 0)
		_chain(tn[0], root, c, g, tip, 1.0)
		_place_suckers(tn[5], tn[0])

# you: a small figure in a dark jacket, one arm raised with a burning red flare
func _build_me() -> void:
	var made: Array = _make_person(hs_fx, Vector3.ZERO, 1.0, 3)
	hs_me = made[0]
	# right arm up, holding the flare high
	var up_arm: Node3D = made[1][1]
	up_arm.rotation.z = 2.75
	(made[1][0] as Node3D).rotation.z = -0.15
	_mi(_cyl(0.03, 0.3, 8), Vector3(0, -0.72, -0.02), _mat(Color8(200, 40, 30), "noise", 1.0), up_arm)
	var fl: Vector3 = Vector3(0.215 + sin(2.75) * 0.9, 1.45 - cos(2.75) * 0.9, -0.02)
	_mi(_soft_ball(Color(1.0, 0.15, 0.1)), fl, _nofog(Color(1.0, 0.2, 0.12)), hs_me, false).scale = Vector3.ONE * 0.3
	_mi(_soft_ball(Color(1.0, 0.3, 0.2, 0.4)), fl, _nofog(Color(1.0, 0.3, 0.2, 0.35)), hs_me, false).scale = Vector3.ONE * 1.0
	hs_flare = OmniLight3D.new()
	hs_flare.light_color = Color(1.0, 0.18, 0.1)
	hs_flare.light_energy = 3.0
	hs_flare.omni_range = 9.0
	hs_flare.position = fl + Vector3(0, 0.05, 0)
	hs_me.add_child(hs_flare)
	var sp := CPUParticles3D.new()
	sp.amount = 20
	sp.lifetime = 1.6
	sp.position = fl + Vector3(0, 0.1, 0)
	sp.direction = Vector3.UP
	sp.spread = 15.0
	sp.initial_velocity_min = 0.6
	sp.initial_velocity_max = 1.2
	sp.gravity = Vector3(0.3, 0.6, 0)
	sp.scale_amount_min = 0.15
	sp.scale_amount_max = 0.4
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.radial_segments = 6
	sm.rings = 3
	sm.material = _nofog(Color(0.8, 0.8, 0.8, 0.4))
	sp.mesh = sm
	hs_me.add_child(sp)

func _bike_finish() -> void:
	_bike_cleanup()
	_loop_to_quake()

func _bike_cleanup() -> void:
	_doom_cleanup()
	_coast_cleanup()
	home_k = 0.0
	purple_k = 0.0
	home_t = -1.0
	_reset_home_scene()
	_car_lights(false)
	cockpit.visible = false
	_hold_hands(cam, Vector3(-0.11, -0.3, -0.5), Vector3(0.11, -0.3, -0.5), Vector3.ZERO)
	for a in hands:
		a.visible = false
	bike_rider.visible = true
	for h in bike_hide:
		h.visible = false
	for a in bike_arms:
		a.visible = true
	if bike_car != null and is_instance_valid(bike_car):
		bike_car.queue_free()
	bike_car = null
	_bike_teardown()

# the volcano escape ends where the game began: the earthquake hits as you drive, a tree
# comes down on the car and it all starts over. Any levels still left in the run follow it.
func _loop_to_quake() -> void:
	loop_n += 1
	if loop_n == 1:
		diff_base = difficulty
	difficulty = mini(difficulty + 1, DIFF_SPEED.size() - 1)
	run_left.erase("quake")
	if run_left.is_empty():
		_plan_run("quake")
	flash = 1.4
	retry_level = "quake"
	_reset_run(true)
	health = max(health, 1)
	_set_level("quake")
	cam.rotation = Vector3.ZERO
	cam.fov = 80.0
	_begin_cine()
	_say("ROUND %d: HARDER" % (loop_n + 1))
	cap_t = 2.4

# your buddy rides a little way ahead, weaving round rocks and hopping logs and cracks
func _bike_buddy(dt: float) -> void:
	# how far ahead of you, eased; kept relative so it doesn't fall behind at speed
	bb_lead = lerpf(bb_lead, 9.0 + 3.0 * sin(bike_t * 0.4), minf(1.0, dt * 1.5))
	bb_t = bt + bb_lead
	var want_off: float = clampf(bpx + 3.2 * signf(sin(bike_t * 0.25) + 0.01), -BIKE_HW, BIKE_HW)
	var lift := 0.0
	for d in bthings:
		var dd: float = d.t0 - bb_t
		if d.k == "rock" and dd > -2.0 and dd < 14.0 and absf(d.off - want_off) < d.w * 0.5 + 1.6:
			want_off = d.off + (d.w * 0.5 + 2.2) * (1.0 if want_off >= d.off else -1.0)
		if d.k in ["log", "crack"] and absf(dd) < 7.0:
			lift = maxf(lift, 1.5 * (1.0 - pow(dd / 7.0, 2.0)))
	want_off = clampf(want_off, -BIKE_HW, BIKE_HW)
	var prev := bb_off
	bb_off = lerpf(bb_off, want_off, minf(1.0, dt * 2.2))
	var p := _bike_pos(bb_off, bb_t, _bike_ground(bb_off, bb_t) + lift)
	var a := _bike_pos(bb_off, bb_t + 4.0, p.y)
	bbuddy.position = p
	bbuddy.rotation = Vector3(-0.25 * lift, atan2(a.x - p.x, a.z - p.z), clampf((bb_off - prev) / maxf(dt, 0.001) * 0.06, -0.4, 0.4))
	for wh in bb_wheels:
		wh.rotation.x += maxf(bspeed, 8.0) * dt / 0.36


# ---------------------------------------------------------------- secret level: the geode
# Some volcano escapes (GEO_CHANCE; every time in test builds) the ground heaves beside the trail
# and a giant geode bursts up out of it, split open on the trail side: a ring of purple amethyst
# crystals round a dark hollow. Hug that edge of the trail as you pass and you ride straight in.
# Inside is a long cave lined with glowing amethyst, where rock monsters stomp across the trail,
# crystal clusters jut from the floor and crystals drop from the ceiling. You burst out near the
# end of the valley, right by the red car - and the car level.
# The cave runs on the bike's rules: `geode` swaps the trail for a straight, flat tunnel deep
# underground (GEO_Y), so all the riding, hopping, crashing and the camera work unchanged.
# Test flags: --geode (it opens almost at once), --ingeode (straight in)
const GEO_CHANCE := 0.3
const GEO_Y := -3000.0          # the cave floor, far below the valley
const GEO_LEN := 760.0          # how far you ride through it
const GEO_HW := BIKE_HW + 3.0   # the cave's half-width at the floor
const GEO_H := 11.0             # ceiling height
const GEO_BRIDGE := 1.45        # underside of the low rock bridges: you have to duck
var bike_duck := 0.0            # 0..1, crouched low over the bars (hold DOWN in the geode)
var geode := false              # riding inside it
var geo_armed := false          # this ride will have one
var geo_at := 0.0               # trail distance at which it bursts up
var geo_mouth: Node3D = null    # the geode on the surface
var geo_t0 := 0.0               # its spot along the trail
var geo_side := 1.0             # which side of the trail it leans to (+ = screen-right)
var geo_hit := false
const GEO_OFF := BIKE_HW + 2.0  # it stands at the trail's edge, half off it
const GEO_SCALE := 1.0
const GEO_IN := BIKE_HW - 2.2   # steer out past this toward it and you ride in
var geo_rise := -1.0            # time since it started to burst up (< 0: not yet)
var geo_world: Node3D = null    # the cave
var geo_lamp: OmniLight3D = null
var geo_fade := -1.0            # the fade in or out (>= 0 while fading)
var geo_fade_in := true
var geo_next := 0.0             # next hazard along the cave
var geo_said := 0
var geo_mats: Array = []        # [deep purple, lavender, quartz] crystal materials

func _arm_geode() -> void:
	var args := _args()
	geo_armed = tour_force == "geode" or (tour < 0 and ("--geode" in args or "--ingeode" in args or OS.is_debug_build() or randf() < GEO_CHANCE))
	geo_at = 60.0 if ("--geode" in args or "--ingeode" in args or tour_force == "geode") else randf_range(0.25, 0.45) * BIKE_LEN
	geo_rise = -1.0
	geo_hit = false
	if geo_mouth != null and is_instance_valid(geo_mouth):
		geo_mouth.queue_free()
	geo_mouth = null

func _geo_crystal_mats() -> Array:
	if geo_mats.is_empty():
		# 0 deep purple, 1 lavender, 2 quartz, 3 magenta (the rock monsters), 4 dark ruby
		geo_mats = [_mat(Color8(104, 52, 168), "noise", 1.0, 0.35), _mat(Color8(178, 140, 232), "noise", 1.0, 0.45), _mat(Color8(236, 232, 246), "noise", 1.0, 0.3),
			_mat(Color8(196, 70, 170), "noise", 1.0, 0.35), _mat(Color8(120, 24, 72), "noise", 1.0, 0.3)]
	return geo_mats

# a cluster of crystal points as one MultiMesh per colour: [points, along-axis dirs] -> one draw call each
func _geo_crystals(parent: Node3D, pts: Array) -> void:
	var mats := _geo_crystal_mats()
	var buckets := [[], [], [], [], []]
	for p in pts:
		buckets[p[2]].append(p)
	for k in 5:
		if buckets[k].is_empty():
			continue
		var cm := CylinderMesh.new()
		cm.top_radius = 0.0
		cm.bottom_radius = 0.5
		cm.height = 1.0
		cm.radial_segments = 6
		cm.rings = 1
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = cm
		mm.instance_count = buckets[k].size()
		for i in buckets[k].size():
			var b: Array = buckets[k][i]
			var at: Vector3 = b[0]
			var dir: Vector3 = (b[1] as Vector3).normalized()
			var size: float = b[3]
			# the cone points along +y: turn +y onto dir
			var axis := Vector3.UP.cross(dir)
			var basis := Basis()
			if axis.length() > 0.001:
				basis = Basis(axis.normalized(), Vector3.UP.angle_to(dir))
			elif dir.y < 0.0:
				basis = Basis(Vector3.RIGHT, PI)
			basis = basis.scaled(Vector3(size * 0.45, size * 1.6, size * 0.45))
			mm.set_instance_transform(i, Transform3D(basis, at + dir * size * 0.6))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = mats[k]
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mmi)

# ---- on the surface: the geode bursting up beside the trail
func _geo_mouth_spawn() -> void:
	# up ahead at the edge of the trail, its cut face turned toward you. Steer to that edge and
	# you ride into it; stay on the rest of the trail and you just ride past - it's your choice
	geo_t0 = bt + 150.0
	geo_side = 1.0 if randf() < 0.5 else -1.0
	var off := geo_side * GEO_OFF
	var g := _bike_h(off, geo_t0)
	geo_mouth = Node3D.new()
	bike_world.add_child(geo_mouth)
	geo_mouth.position = _bike_pos(off, geo_t0, g)
	var c := _bike_pos(off * 0.6, geo_t0 - 25.0, g)
	geo_mouth.look_at(Vector3(c.x, geo_mouth.position.y, c.z), Vector3.UP)
	_build_cathedral(geo_mouth)
	geo_mouth.scale = Vector3.ONE * GEO_SCALE
	geo_mouth.position.y = g - 14.0
	geo_rise = 0.0
	a_thumps.append([0.0, 1.6, 0.0])
	shake = maxf(shake, 1.0)
	_buzz(300)

# a "cathedral" geode standing on end: a tall pointed arch, cut flat on the side facing you (-z).
# From the edge in: a rough dark grey-green rind, a thin blue-grey agate band, a thick band of
# white quartz, then a deep purple hollow packed with amethyst points. The back is rough rock.
const CATH_H := 14.0             # height
const CATH_W := 6.2              # half-width at the base
const CATH_N := 28               # points round the outline
var cath_jit: Array = []

# a point on the outline (u: 0..1 round it, from the bottom left, up, over the top, down,
# and back along the bottom), shrunk toward the middle by s
func _cath_pt(u: float, s: float) -> Vector2:
	var cx := 0.0
	var cy := CATH_H * 0.42
	var p: Vector2
	if u < 0.8:
		# up the left side and down the right: a pointed arch, widest low down, leaning a little
		var side := -1.0 if u < 0.4 else 1.0
		var k := (u / 0.4) if u < 0.4 else ((0.8 - u) / 0.4)    # 0 at the bottom, 1 at the top
		var y := CATH_H * k
		var hw := CATH_W * pow(maxf(0.0, 1.0 - pow(k, 2.4)), 0.62) * (1.0 + 0.06 * sin(k * 7.0))
		p = Vector2(side * hw + 0.6 * k * k, y)
	else:
		var k2 := (u - 0.8) / 0.2
		p = Vector2(lerpf(CATH_W, -CATH_W, k2), 0.0)
	return Vector2(cx, cy) + (p - Vector2(cx, cy)) * s

# a flat band between two outlines (s_out, s_in), at depth z, facing you
func _cath_band(parent: Node3D, s_out: float, s_in: float, z: float, m: Material, rough: bool = false) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3(0, 0, -1))
	for i in CATH_N:
		var u0 := float(i) / CATH_N
		var u1 := float(i + 1) / CATH_N
		var j0: float = cath_jit[i] if rough else 0.0
		var j1: float = cath_jit[(i + 1) % CATH_N] if rough else 0.0
		var a := _cath_pt(u0, s_out + j0)
		var b := _cath_pt(u1, s_out + j1)
		var c := _cath_pt(u1, s_in)
		var d := _cath_pt(u0, s_in)
		for tri in [[a, b, c], [a, c, d]]:
			for q in [tri[0], tri[2], tri[1], tri[0], tri[1], tri[2]]:   # both sides
				st.add_vertex(Vector3(q.x, q.y, z))
	_mi(st.commit(), Vector3.ZERO, m, parent, false)

func _build_cathedral(gm: Node3D) -> void:
	cath_jit = []
	for i in CATH_N:
		cath_jit.append(randf_range(0.0, 0.05))
	var rind := _mat(Color8(70, 78, 72), "noise", 0.6)
	var rock := _mat(Color8(92, 96, 90), "strata", 0.4)
	var agate := _mat(Color8(150, 166, 184), "strata", 1.2)
	var quartz := _mat(Color8(238, 236, 240), "noise", 0.8, 0.15)
	var purple := _unshaded(Color(0.22, 0.07, 0.34, 1.0))
	purple.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	purple.cull_mode = BaseMaterial3D.CULL_DISABLED
	# the cut face, band by band
	_cath_band(gm, 1.0, 0.93, 0.0, rind, true)
	_cath_band(gm, 0.93, 0.88, -0.02, agate)
	_cath_band(gm, 0.88, 0.74, -0.04, quartz)
	_cath_band(gm, 0.74, 0.0, 0.7, purple)          # the hollow's back, set in
	# the hollow's walls, from the quartz band back to its floor
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in CATH_N:
		var a := _cath_pt(float(i) / CATH_N, 0.74)
		var b := _cath_pt(float(i + 1) / CATH_N, 0.74)
		var q := [Vector3(a.x, a.y, -0.04), Vector3(b.x, b.y, -0.04), Vector3(b.x, b.y, 0.7), Vector3(a.x, a.y, 0.7)]
		for idx in [0, 1, 2, 0, 2, 3, 0, 2, 1, 0, 3, 2]:
			st.add_vertex(q[idx])
	st.generate_normals()
	_mi(st.commit(), Vector3.ZERO, purple, gm, false)
	# the body: the outline swept back and narrowed into rough rock, closed at the back
	var bd := SurfaceTool.new()
	bd.begin(Mesh.PRIMITIVE_TRIANGLES)
	var D := 4.5
	for i in CATH_N:
		var a := _cath_pt(float(i) / CATH_N, 1.0 + cath_jit[i])
		var b := _cath_pt(float(i + 1) / CATH_N, 1.0 + cath_jit[(i + 1) % CATH_N])
		var a2 := _cath_pt(float(i) / CATH_N, 0.82)
		var b2 := _cath_pt(float(i + 1) / CATH_N, 0.82)
		var q := [Vector3(a.x, a.y, 0.0), Vector3(b.x, b.y, 0.0), Vector3(b2.x, b2.y, D), Vector3(a2.x, a2.y, D)]
		for idx in [0, 1, 2, 0, 2, 3, 0, 2, 1, 0, 3, 2]:
			bd.add_vertex(q[idx])
		var cc := _cath_pt(0.0, 0.0)
		for tri in [[Vector3(a2.x, a2.y, D), Vector3(b2.x, b2.y, D), Vector3(cc.x, cc.y, D)]]:
			for idx in [0, 1, 2, 0, 2, 1]:
				bd.add_vertex(tri[idx])
	bd.generate_normals()
	_mi(bd.commit(), Vector3.ZERO, rock, gm, false)
	# amethyst packed over the hollow's back and walls, pointing out at you, deep purple with
	# lighter tips; white quartz points crowding the inner edge of the white band
	var pts: Array = []
	var n := 110 if lite else 220
	for i in n:
		var u := randf()
		var s := sqrt(randf()) * 0.7
		var p := _cath_pt(u, s)
		var at := Vector3(p.x, p.y, 0.68 - 0.6 * (s / 0.7))
		var dir := Vector3(randf_range(-0.5, 0.5), randf_range(-0.5, 0.5), -1.0)
		pts.append([at, dir, 0 if randf() < 0.7 else 1, randf_range(0.35, 0.8)])
	for i in (30 if lite else 60):
		var u := randf()
		var p := _cath_pt(u, randf_range(0.72, 0.76))
		var mid := _cath_pt(u, 0.4)
		var dir := Vector3(mid.x - p.x, mid.y - p.y, -1.2)
		pts.append([Vector3(p.x, p.y, -0.02), dir, 2, randf_range(0.25, 0.5)])
	_geo_crystals(gm, pts)
	if not lite:
		var gl := OmniLight3D.new()
		gl.light_color = Color(0.72, 0.5, 1.0)
		gl.light_energy = 2.5
		gl.omni_range = 14.0
		gl.position = Vector3(0, CATH_H * 0.4, -3.0)
		gm.add_child(gl)

func _geo_mouth_update(dt: float) -> void:
	if geo_mouth == null:
		if geo_armed and bt >= geo_at:
			geo_armed = false
			_geo_mouth_spawn()
			if "--ingeode" in _args():
				_geo_enter()
		return
	if geo_rise >= 0.0:
		geo_rise += dt
		var k := _smooth(clampf(geo_rise / 2.2, 0.0, 1.0))
		var g := _bike_h(geo_side * GEO_OFF, geo_t0)
		geo_mouth.position.y = g - 0.3 - 13.7 * (1.0 - k)   # its base ends just below the ground
		if geo_rise < 2.2:
			shake = maxf(shake, 0.5)
			if fmod(geo_rise, 0.3) < dt:
				_burst(geo_mouth.position + Vector3(0, 1.0, 0), 14, Color8(150, 120, 90))
		if geo_rise > 0.6 and geo_rise - dt <= 0.6:
			_say("A GIANT GEODE!")
			cap_t = 2.5
		if geo_rise > 3.4 and geo_rise - dt <= 3.4 and bt < geo_t0 - 25.0:
			_say(("STEER RIGHT" if geo_side > 0.0 else "STEER LEFT") + " TO GO IN\nOR RIDE ON PAST")
			cap_t = 2.5
	# reaching it: hugging its edge of the trail takes you in; anywhere else you just ride on by
	if absf(bt - geo_t0) < 1.5 and geo_rise > 2.2 and geo_side * bpx > GEO_IN:
		_geo_enter()
		return
	if bt > geo_t0 + 60.0:
		geo_mouth.queue_free()
		geo_mouth = null

func _geo_enter() -> void:
	if geo_mouth != null and is_instance_valid(geo_mouth):
		geo_mouth.queue_free()
	geo_mouth = null
	geo_fade = 0.0
	geo_fade_in = true
	_say("INTO THE GEODE!")
	cap_t = 1.6
	a_thumps.append([0.0, 1.2, 0.0])
	_buzz(200)

# the fade: to black, swap worlds, fade up (in), or to white, swap back, fade down (out)
func _geo_fade_update(dt: float) -> void:
	if geo_fade < 0.0:
		return
	var was := geo_fade
	geo_fade += dt
	var col := Color(0, 0, 0) if geo_fade_in else Color(1, 1, 1)
	if geo_fade < 0.5:
		black_rect.color = Color(col.r, col.g, col.b, geo_fade / 0.5)
	else:
		if was < 0.5:
			if geo_fade_in:
				_geo_inside()
			else:
				_geo_outside()
		black_rect.color = Color(col.r, col.g, col.b, maxf(0.0, 1.0 - (geo_fade - 0.6) / 0.8))
	if geo_fade >= 1.4:
		black_rect.color = Color(0, 0, 0, 0)
		geo_fade = -1.0

func _geo_inside() -> void:
	_found("geode")
	geode = true
	geo_said = 0
	if geo_world == null:
		_build_geo_world()
	geo_world.visible = true
	for d in bthings:
		if is_instance_valid(d.n):
			d.n.queue_free()
		if d.has("mk") and is_instance_valid(d.mk):
			d.mk.queue_free()
	bthings.clear()
	bt = 0.0
	bpx = 0.0
	bvx = 0.0
	bpy = GEO_Y
	bvy = 0.0
	b_air = false
	bb_t = 9.0
	bb_off = 1.5
	blava.visible = false
	geo_next = 45.0
	# finding the secret patches you up a little
	health = mini(health + 1, max_hp())
	invuln = 1.5
	_bike_place()
	_say("INSIDE THE GEODE")
	cap_t = 2.5

func _geo_outside() -> void:
	geode = false
	if geo_world != null:
		geo_world.visible = false
	for d in bthings:
		if is_instance_valid(d.n):
			d.n.queue_free()
		if d.has("mk") and is_instance_valid(d.mk):
			d.mk.queue_free()
	bthings.clear()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	# out near the end of the valley: a short ride on to the red car
	bt = BIKE_LEN - 70.0
	bpx = 0.0
	bvx = 0.0
	bpy = _bike_ground(0.0, bt)
	bvy = 0.0
	bnext = BIKE_LEN
	bkit_next = BIKE_LEN
	blava_t = bt - 110.0
	blava.visible = true
	bb_t = bt + 9.0
	invuln = 1.5
	_bike_place()
	_say("OUT OF THE GEODE!")
	cap_t = 2.5

func _geo_reset() -> void:
	geode = false
	bike_duck = 0.0
	geo_armed = false
	geo_fade = -1.0
	if geo_world != null:
		geo_world.visible = false
	if geo_mouth != null and is_instance_valid(geo_mouth):
		geo_mouth.queue_free()
	geo_mouth = null
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY

# ---- the cave: a long tunnel of banded agate lined with amethyst, deep underground
func _build_geo_world() -> void:
	geo_world = Node3D.new()
	sky_root.add_child(geo_world)
	var L := GEO_LEN + 120.0
	var z0 := LAND_Z - 40.0
	var zc := z0 + L * 0.5
	var floor_m := _mat(Color8(58, 46, 70), "strata", 0.3)
	var agate := _mat(Color8(196, 188, 206), "strata", 0.25)
	var dark_band := _mat(Color8(120, 104, 140), "strata", 0.25)
	_box(Vector3(GEO_HW * 2.0 + 8.0, 1.0, L), Vector3(0, GEO_Y - 0.5, zc), floor_m, geo_world)
	for s in [-1.0, 1.0]:
		_box(Vector3(2.0, GEO_H + 4.0, L), Vector3(s * (GEO_HW + 3.0), GEO_Y + GEO_H * 0.5, zc), agate, geo_world)
		_box(Vector3(0.4, 1.2, L), Vector3(s * (GEO_HW + 1.9), GEO_Y + 3.0, zc), dark_band, geo_world)
	_box(Vector3(GEO_HW * 2.0 + 8.0, 2.0, L), Vector3(0, GEO_Y + GEO_H + 1.0, zc), agate, geo_world)
	# end walls, so there's no seeing out
	for zz in [z0, z0 + L]:
		_box(Vector3(GEO_HW * 2.0 + 8.0, GEO_H + 4.0, 2.0), Vector3(0, GEO_Y + GEO_H * 0.5, zz), agate, geo_world)
	# crystals all over the walls and ceiling, pointing in; thicker clumps every so often
	var pts: Array = []
	var step := 2.2 if lite else 1.4
	var z := z0 + 4.0
	while z < z0 + L - 4.0:
		for s in [-1.0, 1.0]:
			for j in 3:
				var y := GEO_Y + randf_range(0.5, GEO_H - 0.5)
				var at := Vector3(s * (GEO_HW + 1.9), y, z + randf_range(-0.7, 0.7))
				var dir := Vector3(-s, randf_range(-0.4, 0.4), randf_range(-0.3, 0.3))
				pts.append([at, dir, 0 if randf() < 0.5 else (1 if randf() < 0.75 else 2), randf_range(0.5, 1.3)])
		for j in 2:
			var at := Vector3(randf_range(-GEO_HW, GEO_HW), GEO_Y + GEO_H - 0.1, z + randf_range(-0.7, 0.7))
			pts.append([at, Vector3(randf_range(-0.3, 0.3), -1.0, randf_range(-0.3, 0.3)), 0 if randf() < 0.6 else 1, randf_range(0.4, 1.1)])
		z += step
	_geo_crystals(geo_world, pts)
	# a lamp that rides along with you (the crystals glow on their own on the lighter setting)
	if not lite:
		geo_lamp = OmniLight3D.new()
		geo_lamp.light_color = Color(0.85, 0.72, 1.0)
		geo_lamp.light_energy = 2.5
		geo_lamp.omni_range = 30.0
		geo_world.add_child(geo_lamp)
	geo_world.visible = false

# ---- what's in the cave
func _geo_spawn() -> void:
	while geo_next < bt + 140.0 and geo_next < GEO_LEN - 40.0:
		var r := randf()
		if health < max_hp() and randf() < 0.2:
			_bike_kit(geo_next)
		elif r < 0.22:
			_geo_golem(geo_next)
		elif r < 0.36:
			_geo_cluster(geo_next)
		elif r < 0.5:
			_geo_drop(geo_next)
		# the underworld's dangers, down here too
		elif r < 0.62:
			_geo_stalagmites(geo_next)
		elif r < 0.74:
			_geo_bridge(geo_next)
		elif r < 0.88:
			_geo_mole(geo_next)
		else:
			_geo_column(geo_next)
		geo_next += randf_range(26.0, 42.0) * DIFF_GAP[difficulty]

# a cluster of agate stalagmites across part of the trail: hop it
func _geo_stalagmites(t: float) -> void:
	var off := randf_range(-BIKE_HW + 1.5, BIKE_HW - 1.5)
	var n := Node3D.new()
	geo_world.add_child(n)
	n.position = _bike_pos(off, t, GEO_Y)
	var m := _mat(Color8(206, 196, 214), "strata", 0.8)
	_mi(_cone(0.8, 1.4, 6), Vector3(0, 0.7, 0), m, n)
	_mi(_cone(0.45, 0.9, 5), Vector3(0.7, 0.45, 0.2), m, n)
	_mi(_cone(0.4, 0.8, 5), Vector3(-0.7, 0.4, -0.2), m, n)
	_mi(_cone(0.35, 0.6, 5), Vector3(1.3, 0.3, 0.0), m, n)
	var d := _bike_add("rock", n, t, off)
	d.w = 3.0
	d.hgt = 0.9

# a low rock bridge right across the cave, fringed with crystal stalactites: hold DOWN to duck
# low over the bars and ride under it
func _geo_bridge(t: float) -> void:
	var n := Node3D.new()
	geo_world.add_child(n)
	n.position = _bike_pos(0.0, t, GEO_Y)
	var w := GEO_HW * 2.0 + 4.0
	_box(Vector3(w, 2.4, 1.6), Vector3(0, GEO_BRIDGE + 1.2, 0), _mat(Color8(150, 136, 160), "strata", 0.3), n)
	var pts: Array = []
	for i in int(w / 0.6):
		pts.append([Vector3(-w * 0.5 + 0.3 + i * 0.6, GEO_BRIDGE + 0.05, randf_range(-0.6, 0.6)), Vector3(randf_range(-0.2, 0.2), -1.0, 0.0), 0 if i % 2 else 1, randf_range(0.18, 0.3)])
	_geo_crystals(n, pts)
	var d := _bike_add("gbridge", n, t, 0.0)
	d["said"] = false

# one of the mole people steps out of the wall and shuffles across the trail as you come
func _geo_mole(t: float) -> void:
	var s := -1.0 if randf() < 0.5 else 1.0
	var m := _mole_person(_bike_pos(s * (BIKE_HW + 1.5), t, GEO_Y), 1.0, geo_world)
	var d := _bike_add("gmole", m, t, s * (BIKE_HW + 1.5))
	d["side"] = s
	d["go"] = false
	d["v"] = randf_range(3.5, 5.0) * (0.9 + 0.1 * difficulty)
	d["ph"] = 0.0

# a stone column from floor to ceiling, thick with crystals: steer round it
func _geo_column(t: float) -> void:
	var off := randf_range(-BIKE_HW + 1.5, BIKE_HW - 1.5)
	var n := Node3D.new()
	geo_world.add_child(n)
	n.position = _bike_pos(off, t, GEO_Y)
	_column(n, Vector3.ZERO, GEO_H, _mat(Color8(176, 164, 186), "strata", 0.5))
	var pts: Array = []
	for i in 10:
		var a := randf() * TAU
		pts.append([Vector3(cos(a) * 0.7, randf_range(1.0, GEO_H - 1.0), sin(a) * 0.7), Vector3(cos(a), randf_range(-0.3, 0.3), sin(a)), 0 if i % 2 else 1, randf_range(0.3, 0.55)])
	_geo_crystals(n, pts)
	var d := _bike_add("rock", n, t, off)
	d.w = 1.8
	d.hgt = 99.0

# a rock monster: a hulking golem of faceted magenta crystal - massive shoulders and forearms,
# a small head sunk between the shoulders with glowing red eyes, crystal spikes bristling from
# its back and shoulders - dragging a huge studded stone club. It stomps back and forth across
# the trail and swings the club as you come. Too tall to hop: steer round it.
func _geo_golem(t: float) -> void:
	var off := randf_range(-BIKE_HW + 1.5, BIKE_HW - 1.5)
	var n := Node3D.new()
	geo_world.add_child(n)
	n.position = _bike_pos(off, t, GEO_Y)
	var mats := _geo_crystal_mats()
	var cr: Material = mats[3]
	var cr_dark: Material = mats[4]
	var eye := _mat(Color8(255, 60, 40), "skin", 1.0, 3.5)
	var stone := _mat(Color8(52, 50, 54), "strata", 0.8)
	var iron := _mat(Color8(130, 132, 140), "metal", 1.0)
	var body := Node3D.new()
	n.add_child(body)
	# legs: short thick columns of crystal
	for s in [-1.0, 1.0]:
		_mi(_rock_mesh(0.55), Vector3(s * 0.55, 0.45, 0), cr_dark, body).scale = Vector3(1.0, 1.3, 1.0)
		_mi(_rock_mesh(0.5), Vector3(s * 0.55, 1.1, 0), cr, body)
	# hips, belly and the huge chest, faceted
	_mi(_rock_mesh(0.8), Vector3(0, 1.55, 0), cr_dark, body).scale = Vector3(1.3, 0.8, 1.0)
	_mi(_rock_mesh(1.1), Vector3(0, 2.45, 0), cr, body).scale = Vector3(1.4, 1.0, 1.0)
	# the head, low between the shoulders, glowing red eyes
	_mi(_rock_mesh(0.42), Vector3(0, 3.15, -0.45), cr, body).scale = Vector3(1.0, 0.9, 1.1)
	for s in [-1.0, 1.0]:
		_mi(_ball(0.08, 6), Vector3(s * 0.15, 3.18, -0.85), eye, body, false)
	# shoulders and arms: boulder shoulders, then massive forearms and fists
	var arms: Array = []
	for s in [-1.0, 1.0]:
		_mi(_rock_mesh(0.75), Vector3(s * 1.35, 3.0, 0), cr, body).scale = Vector3(1.1, 1.0, 1.0)
		var sh := Node3D.new()
		sh.position = Vector3(s * 1.55, 2.8, 0)
		body.add_child(sh)
		_mi(_rock_mesh(0.5), Vector3(0, -0.55, 0), cr_dark, sh)
		_mi(_rock_mesh(0.7), Vector3(0, -1.35, -0.1), cr, sh).scale = Vector3(1.0, 1.3, 1.0)
		_mi(_rock_mesh(0.55), Vector3(0, -2.05, -0.15), cr_dark, sh)
		arms.append(sh)
	# the club, in the right fist: a long dark stone head bound with iron studs
	var club := Node3D.new()
	club.position = Vector3(0, -2.1, -0.2)
	(arms[1] as Node3D).add_child(club)
	var haft := _mi(_cyl(0.12, 1.6, 6), Vector3(0, 0, -0.5), stone, club)
	haft.rotation.x = PI * 0.5
	var head := _box(Vector3(0.7, 0.7, 1.6), Vector3(0, 0, -1.9), stone, club)
	head.rotation.z = 0.2
	for k in 3:
		_box(Vector3(0.78, 0.12, 0.12), Vector3(0, 0, -1.3 - k * 0.55), iron, club)
		for sg in [-1.0, 1.0]:
			_mi(_cone(0.1, 0.25, 4), Vector3(sg * 0.42, 0.0, -1.5 - k * 0.55), iron, club).rotation.z = -sg * PI * 0.5
	# crystal spikes bristling from the shoulders, back and head
	var pts: Array = []
	for i in 16:
		var s := -1.0 if i % 2 == 0 else 1.0
		var at := Vector3(s * randf_range(0.6, 1.7), randf_range(2.6, 3.5), randf_range(-0.1, 0.6))
		pts.append([at, Vector3(s * randf_range(0.2, 0.8), 1.0, randf_range(0.0, 0.8)), 3 if i % 3 else 1, randf_range(0.3, 0.55)])
	for i in 4:
		pts.append([Vector3(randf_range(-0.25, 0.25), 3.4, -0.3), Vector3(randf_range(-0.3, 0.3), 1.0, 0.2), 3, randf_range(0.18, 0.3)])
	_geo_crystals(body, pts)
	var d := _bike_add("golem", n, t, off)
	d.w = 2.6
	d.hgt = 3.6
	d["vx"] = (2.2 + 0.8 * difficulty) * (1.0 if randf() < 0.5 else -1.0)
	d["body"] = body
	d["arms"] = arms
	d["roar"] = false

# a cluster of amethyst jutting up from the floor: hop it or go round
func _geo_cluster(t: float) -> void:
	var off := randf_range(-BIKE_HW + 1.5, BIKE_HW - 1.5)
	var n := Node3D.new()
	geo_world.add_child(n)
	n.position = _bike_pos(off, t, GEO_Y)
	var pts: Array = []
	for i in 9:
		pts.append([Vector3(randf_range(-0.7, 0.7), 0.0, randf_range(-0.5, 0.5)), Vector3(randf_range(-0.5, 0.5), 1.0, randf_range(-0.5, 0.5)), 0 if randf() < 0.5 else 1, randf_range(0.35, 0.6)])
	_geo_crystals(n, pts)
	var d := _bike_add("rock", n, t, off)
	d.w = 1.8
	d.hgt = 0.9

# a big crystal breaking off the ceiling as you come: a glowing mark shows where it'll land
func _geo_drop(t: float) -> void:
	var off := clampf(randf_range(-BIKE_HW + 1.0, BIKE_HW - 1.0), -BIKE_HW, BIKE_HW)
	var n := Node3D.new()
	geo_world.add_child(n)
	n.position = _bike_pos(off, t, GEO_Y + GEO_H - 0.5)
	_geo_crystals(n, [[Vector3.ZERO, Vector3.DOWN, 1, 1.3], [Vector3(0.4, 0, 0.2), Vector3(0.3, -1, 0), 0, 0.8], [Vector3(-0.4, 0, -0.2), Vector3(-0.3, -1, 0), 0, 0.8]])
	var mk := _mi(_cyl(1.3, 0.02, 12), _bike_pos(off, t, GEO_Y + 0.03), _glow_mat(Color(0.75, 0.5, 1.0, 0.0)), geo_world, false)
	var d := _bike_add("drop", n, t, off)
	d.w = 1.8
	d.hgt = 1.6
	d["mk"] = mk
	d["fall"] = false
	d["vy"] = 0.0

func _geo_things(dt: float, d: Dictionary) -> bool:
	var n: Node3D = d.n
	var rel_y: float = bpy - GEO_Y
	match d.k:
		"golem":
			d.age += dt
			d.off += d.vx * dt
			if absf(d.off) > BIKE_HW - 0.5:
				d.off = clampf(d.off, -BIKE_HW + 0.5, BIKE_HW - 0.5)
				d.vx = -d.vx
			n.position = _bike_pos(d.off, d.t0, GEO_Y)
			n.rotation.y = PI * 0.5 * signf(-d.vx)
			var step: float = sin(d.age * 6.0)
			(d.body as Node3D).position.y = 0.12 * absf(step)
			(d.arms[0] as Node3D).rotation.x = 0.6 * step
			# the club arm: dragged along, then raised and slammed down as you come close
			var near: float = clampf(1.0 - (d.t0 - bt) / 30.0, 0.0, 1.0)
			var swing: float = -0.3 * step if near <= 0.0 else lerpf(-0.3 * step, 1.9 * sin(d.age * 3.0) - 0.4, near)
			(d.arms[1] as Node3D).rotation.x = swing
			if near > 0.0 and sin(d.age * 3.0) < -0.95 and sin((d.age - dt) * 3.0) >= -0.95:
				_burst(n.position + Vector3(0, 0.3, 0), 10, Color8(190, 90, 170))
				a_thumps.append([0.0, 0.8, 0.0])
				shake = maxf(shake, 0.3)
			if not d.roar and absf(d.t0 - bt) < 40.0:
				d.roar = true
				_say(["ROCK MONSTER!", "LOOK OUT!", "IT'S COMING ACROSS!"][randi() % 3])
				cap_t = 1.4
				a_thumps.append([0.0, 1.0, 0.0])
			if fmod(d.age, 0.33) < dt and absf(d.t0 - bt) < 60.0:
				a_thumps.append([0.0, 0.35, 0.0])
			if not d.done and absf(bt - d.t0) < 1.2 and absf(bpx - d.off) < 1.5 and rel_y < d.hgt:
				d.done = true
				_bike_crash("A rock monster swatted you off the bike.")
		"drop":
			var mk: MeshInstance3D = d.mk
			var ahead: float = d.t0 - bt
			if not d.fall and ahead < 30.0:
				d.fall = true
				_burst(n.position, 10, Color8(200, 170, 240))
			(mk.material_override as StandardMaterial3D).albedo_color.a = 0.55 * clampf(1.0 - ahead / 60.0, 0.0, 1.0) * (0.7 + 0.3 * sin(bike_t * 12.0))
			if d.fall and n.position.y > GEO_Y + 0.4:
				d.vy -= 26.0 * dt
				n.position.y = maxf(GEO_Y + 0.4, n.position.y + d.vy * dt)
				if n.position.y <= GEO_Y + 0.4:
					_burst(n.position + Vector3(0, 0.3, 0), 18, Color8(210, 180, 250))
					a_thumps.append([0.0, 0.9, 0.0])
					shake = maxf(shake, 0.5)
					mk.visible = false
			var top: float = n.position.y - GEO_Y + 1.6
			if not d.done and absf(bt - d.t0) < 1.0 and absf(bpx - d.off) < 1.2 and rel_y < top and rel_y + 1.8 > n.position.y - GEO_Y - 1.6:
				d.done = true
				_bike_crash("A falling crystal knocked you off.")
		"gbridge":
			var ahead: float = d.t0 - bt
			if not d.said and ahead < 28.0:
				d.said = true
				_say("DUCK! (HOLD DOWN)")
				cap_t = 1.4
			if not d.done and absf(bt - d.t0) < 0.9 and (bike_duck < 0.6 or rel_y > 0.3):
				d.done = true
				_bike_crash("You hit a low rock bridge. Hold DOWN to duck under them.")
		"gmole":
			if not d.go and d.t0 - bt < 24.0:
				d.go = true
			if d.go:
				d.ph += dt
				d.off -= d.side * d.v * dt
				var mp := _bike_pos(d.off, d.t0, GEO_Y)
				mp.y += absf(sin(d.ph * 9.0)) * 0.08
				n.position = mp
				var fw := _bike_pos(d.off - d.side, d.t0, GEO_Y)
				n.look_at(Vector3(fw.x, n.position.y, fw.z), Vector3.UP)
				n.rotation.y += PI
			if not d.done and absf(bt - d.t0) < 0.9 and absf(bpx - d.off) < 0.9 and rel_y < 1.6:
				d.done = true
				_bike_crash("A mole person stepped into your path. Steer around them.")
		_:
			return false
	return true

func _geo_update(dt: float) -> void:
	# hold DOWN to crouch low over the bars (it also brakes a little)
	var ducking: bool = _h("d")
	bike_duck = move_toward(bike_duck, 1.0 if ducking else 0.0, dt * 6.0)
	if geo_lamp != null:
		geo_lamp.global_position = bike.global_position + Vector3(0, 4.0, 0)
	if geo_said == 0 and bt > 60.0:
		geo_said = 1
		_say("ROCK MONSTERS!")
		cap_t = 2.0
	_geo_spawn()
	if bt >= GEO_LEN and geo_fade < 0.0:
		geo_fade = 0.0
		geo_fade_in = false
		a_hits.append([0.0, 4.0])
		_buzz(200)

func _geo_atmosphere() -> void:
	var fc := Color8(40, 20, 64)
	env.fog_light_color = fc
	env.fog_density = 0.025
	sky_mat.sky_horizon_color = fc
	sky_mat.ground_horizon_color = fc
	sky_mat.sky_top_color = Color8(10, 4, 18).lerp(Color(1, 1, 1), flash * 0.4)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color8(150, 120, 200)
	env.ambient_light_energy = 0.9 + flash * 0.9
	sun.light_energy = 0.15


# ---------------------------------------------------------------- secret level: Bigfoot's realm
# Some drives (BF_CHANCE; every time in test builds), what looks like a safe way out of the
# fire opens at the side of the road: a gap between two great green redwoods, a calm sunlit
# lane beyond, no ash, no flames. Steer into it and you're in the old forest - Bigfoot's realm.
# He doesn't want you there: he charges across the road at you, hurls boulders onto it and
# throws down giant trees in your way. You burst back out onto the main road just before the
# junction, and the drive goes on.
# Runs on the car's rules: `bigfoot` swaps the road for a straight forest lane far away (BF_Y).
# Test flags: --bigfoot (it appears almost at once), --inbigfoot (straight in)
const BF_CHANCE := 0.3
const BF_Y := -6000.0
const BF_LEN := 900.0
var bigfoot := false
var bf_armed := false
var bf_at := 0.0
var bf_gate: Node3D = null
var bf_t0 := 0.0
var bf_side := 1.0
var bf_up := -1.0               # time since the gate appeared
var bf_world: Node3D = null
var bf_fade := -1.0
var bf_fade_in := true
var bf_next := 0.0
var bf_said := 0

func _arm_bigfoot() -> void:
	var args := _args()
	var test := "--bigfoot" in args or "--inbigfoot" in args or tour_force == "bigfoot"
	bf_armed = test or (tour < 0 and (OS.is_debug_build() or randf() < BF_CHANCE))
	bf_at = bt + (40.0 if test else randf_range(200.0, 500.0))
	bf_up = -1.0
	if bf_gate != null and is_instance_valid(bf_gate):
		bf_gate.queue_free()
	bf_gate = null

func _bf_reset() -> void:
	bigfoot = false
	bf_armed = false
	bf_fade = -1.0
	if bf_world != null:
		bf_world.visible = false
	if bf_gate != null and is_instance_valid(bf_gate):
		bf_gate.queue_free()
	bf_gate = null

# Bigfoot: a huge shaggy ape-man in long reddish-brown hair, a bare grey face with a heavy brow
# and a beard, long arms. Returns the root; meta "legs"/"arms" hold the swinging limbs.
func _bigfoot(parent: Node3D, sc: float, shade: int = 0, club: bool = false) -> Node3D:
	var bf := Node3D.new()
	parent.add_child(bf)
	bf.scale = Vector3.ONE * sc
	# Bigfoot himself is reddish-brown; his people are darker, greyer or more golden
	var shades := [[Color8(112, 70, 40), Color8(140, 92, 54)], [Color8(62, 44, 34), Color8(84, 62, 48)], [Color8(96, 90, 84), Color8(122, 116, 108)], [Color8(140, 104, 56), Color8(170, 132, 80)]]
	var sh0: Array = shades[shade % shades.size()]
	var fur := _mat(sh0[0], "needles", 3.0)
	var fur2 := _mat(sh0[1], "needles", 3.0)
	var face := _mat(Color8(96, 92, 90), "skin", 2.0)
	var eye := _mat(Color8(255, 210, 120), "skin", 1.0, 1.5)
	var legs: Array = []
	for s in [-1.0, 1.0]:
		var hip := Node3D.new()
		hip.position = Vector3(s * 0.28, 1.05, 0)
		bf.add_child(hip)
		_mi(_rock_mesh(0.3), Vector3(0, -0.3, 0), fur, hip).scale = Vector3(1.0, 1.4, 1.0)
		_mi(_rock_mesh(0.24), Vector3(0, -0.8, 0.02), fur2, hip).scale = Vector3(1.0, 1.4, 1.0)
		_box(Vector3(0.24, 0.1, 0.42), Vector3(0, -1.03, -0.1), face, hip)
		legs.append(hip)
	# the body: big shaggy torso, hairy chest, a pointed crown on the head
	_mi(_rock_mesh(0.55), Vector3(0, 1.55, 0), fur, bf).scale = Vector3(1.15, 1.3, 0.85)
	_mi(_rock_mesh(0.4), Vector3(0, 1.6, -0.25), fur2, bf).scale = Vector3(1.0, 1.2, 0.6)
	_mi(_rock_mesh(0.3), Vector3(0, 2.35, -0.05), fur, bf).scale = Vector3(1.0, 1.25, 1.0)
	_mi(_cone(0.18, 0.3, 5), Vector3(0, 2.68, 0.02), fur, bf)
	_mi(_rock_mesh(0.16), Vector3(0, 2.32, -0.3), face, bf).scale = Vector3(1.1, 1.0, 0.6)
	_mi(_rock_mesh(0.16), Vector3(0, 2.15, -0.28), fur2, bf).scale = Vector3(1.2, 0.9, 0.6)   # beard
	_box(Vector3(0.36, 0.06, 0.1), Vector3(0, 2.42, -0.36), fur, bf)                         # brow
	for s in [-1.0, 1.0]:
		_mi(_ball(0.035, 5), Vector3(s * 0.08, 2.37, -0.4), eye, bf, false)
	var arms: Array = []
	for s in [-1.0, 1.0]:
		var sh := Node3D.new()
		sh.position = Vector3(s * 0.62, 2.0, 0)
		bf.add_child(sh)
		_mi(_rock_mesh(0.2), Vector3(0, -0.35, 0), fur, sh).scale = Vector3(1.0, 1.8, 1.0)
		_mi(_rock_mesh(0.17), Vector3(0, -0.95, -0.05), fur2, sh).scale = Vector3(1.0, 1.8, 1.0)
		_mi(_rock_mesh(0.13), Vector3(0, -1.35, -0.08), face, sh)
		arms.append(sh)
	if club:
		# a heavy wooden club in the right hand, knotted and thicker at the end
		var wood := _mat(Color8(92, 62, 40), "bark", 2.0)
		var cl := Node3D.new()
		cl.position = Vector3(0, -1.35, -0.1)
		(arms[1] as Node3D).add_child(cl)
		var shaft := _mi(_taper(0.07, 0.17, 1.5, 6), Vector3(0, 0, -0.75), wood, cl)
		shaft.rotation.x = -PI * 0.5
		_mi(_rock_mesh(0.22), Vector3(0, 0, -1.45), wood, cl)
		_mi(_rock_mesh(0.12), Vector3(0.12, 0.08, -1.2), wood, cl)
	bf.set_meta("legs", legs)
	bf.set_meta("arms", arms)
	return bf

func _bf_animate(bf: Node3D, ph: float, k: float) -> void:
	var legs: Array = bf.get_meta("legs")
	var arms: Array = bf.get_meta("arms")
	var sw := sin(ph) * k
	(legs[0] as Node3D).rotation.x = 0.7 * sw
	(legs[1] as Node3D).rotation.x = -0.7 * sw
	(arms[0] as Node3D).rotation.x = -0.8 * sw
	(arms[1] as Node3D).rotation.x = 0.8 * sw

# ---- the gate: a calm green way out at the side of the burning road
func _bf_gate_spawn() -> void:
	bf_t0 = bt + 170.0
	bf_side = 1.0 if randf() < 0.5 else -1.0
	var off := bf_side * (CAR_HW + 4.0)
	var g := _bike_h(off, bf_t0)
	bf_gate = Node3D.new()
	bike_world.add_child(bf_gate)
	bf_gate.position = _bike_pos(off, bf_t0, g)
	var c := _bike_pos(0.0, bf_t0 - 30.0, g)
	bf_gate.look_at(Vector3(c.x, g, c.z), Vector3.UP)
	var bark := _mat(Color8(120, 62, 42), "bark", 0.8)
	var green := [_mat(Color8(52, 124, 60), "needles", 0.6), _mat(Color8(70, 146, 70), "needles", 0.6)]
	for s in [-1.0, 1.0]:
		_mi(_cyl(1.3, 34.0, 8), Vector3(s * 4.2, 17.0, 0), bark, bf_gate)
		for k in 4:
			_mi(_cone(4.5 - k * 0.8, 6.0, 7), Vector3(s * 4.2, 22.0 + k * 3.5, 0), green[k % 2], bf_gate, false)
	# a grassy lane running back between them, lit by a shaft of sun
	_box(Vector3(6.0, 0.1, 26.0), Vector3(0, 0.05, 12.0), _mat(Color8(98, 150, 72), "dirt", 0.4), bf_gate)
	_mi(_cyl(3.2, 30.0, 8), Vector3(0, 15.0, 4.0), _glow_mat(Color(1.0, 0.95, 0.7, 0.12)), bf_gate, false)
	for i in 8:
		_mi(_cone(0.6, 1.2, 5), Vector3(randf_range(-2.5, 2.5), 0.6, randf_range(2.0, 24.0)), green[i % 2], bf_gate, false)
	if not lite:
		var gl := OmniLight3D.new()
		gl.light_color = Color(1.0, 0.95, 0.75)
		gl.light_energy = 2.0
		gl.omni_range = 20.0
		gl.position = Vector3(0, 6.0, 2.0)
		bf_gate.add_child(gl)
	bf_up = 0.0

func _bf_gate_update(dt: float) -> void:
	if bf_gate == null:
		if bf_armed and bt >= bf_at:
			bf_armed = false
			_bf_gate_spawn()
			if "--inbigfoot" in _args():
				_bf_enter()
		return
	bf_up += dt
	if bf_up > 0.5 and bf_up - dt <= 0.5:
		_say("A WAY OUT OF THE FIRE?")
		cap_t = 2.5
	if bf_up > 3.2 and bf_up - dt <= 3.2 and bt < bf_t0 - 30.0:
		_say(("STEER RIGHT" if bf_side > 0.0 else "STEER LEFT") + " TO TAKE IT\nOR STAY ON THE ROAD")
		cap_t = 2.5
	if absf(bt - bf_t0) < 2.0 and bf_side * bpx > CAR_HW - 2.5:
		_bf_enter()
		return
	if bt > bf_t0 + 60.0:
		bf_gate.queue_free()
		bf_gate = null

func _bf_enter() -> void:
	if bf_gate != null and is_instance_valid(bf_gate):
		bf_gate.queue_free()
	bf_gate = null
	bf_fade = 0.0
	bf_fade_in = true
	a_hits.append([0.0, 2.0])

func _bf_fade_update(dt: float) -> void:
	if bf_fade < 0.0:
		return
	var was := bf_fade
	bf_fade += dt
	var col := Color(1, 1, 1) if bf_fade_in else Color(0, 0, 0)
	if bf_fade < 0.5:
		black_rect.color = Color(col.r, col.g, col.b, bf_fade / 0.5)
	else:
		if was < 0.5:
			if bf_fade_in:
				_bf_inside()
			else:
				_bf_outside()
		black_rect.color = Color(col.r, col.g, col.b, maxf(0.0, 1.0 - (bf_fade - 0.6) / 0.8))
	if bf_fade >= 1.4:
		black_rect.color = Color(0, 0, 0, 0)
		bf_fade = -1.0

func _bf_clear_things() -> void:
	for d in bthings:
		if is_instance_valid(d.n):
			d.n.queue_free()
		if d.has("mk") and is_instance_valid(d.mk):
			d.mk.queue_free()
		if d.has("rock") and is_instance_valid(d.rock):
			d.rock.queue_free()
	bthings.clear()

func _bf_inside() -> void:
	_found("bigfoot")
	bigfoot = true
	bf_said = 0
	if bf_world == null:
		_build_bf_world()
	bf_world.visible = true
	_bf_clear_things()
	bt = 0.0
	bpx = 0.0
	bvx = 0.0
	bpy = BF_Y
	bvy = 0.0
	bf_next = 60.0
	health = mini(health + 1, max_hp())
	invuln = 1.5
	_bike_place()
	_say("THE OLD FOREST...")
	cap_t = 2.5

func _bf_outside() -> void:
	bigfoot = false
	if bf_world != null:
		bf_world.visible = false
	_bf_clear_things()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	# back out on the main road, a little way before the junction
	bt = J_T - 460.0
	bpx = 0.0
	bvx = 0.0
	bpy = _bike_h(0.0, bt)
	bvy = 0.0
	cnext = bt + 80.0
	bkit_next = bt + 120.0
	invuln = 1.5
	_bike_place()
	_say("YOU ESCAPED BIGFOOT!")
	cap_t = 2.5
	a_thumps.append([0.0, 1.4, 0.0])

# ---- the realm: a straight dirt lane through giant redwoods, ferns and fog
func _build_bf_world() -> void:
	bf_world = Node3D.new()
	sky_root.add_child(bf_world)
	var L := BF_LEN + 200.0
	var z0 := LAND_Z - 60.0
	var zc := z0 + L * 0.5
	_box(Vector3(300.0, 1.0, L), Vector3(0, BF_Y - 0.5, zc), _mat(Color8(58, 74, 44), "dirt", 0.2), bf_world)
	_box(Vector3(CAR_HW * 2.0 + 2.0, 0.1, L), Vector3(0, BF_Y + 0.02, zc), _mat(Color8(112, 88, 62), "dirt", 0.3), bf_world)
	# the redwoods: trunks as one MultiMesh, crowns as another
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.7
	trunk.bottom_radius = 1.0
	trunk.height = 1.0
	trunk.radial_segments = 7
	trunk.rings = 1
	var crown := CylinderMesh.new()
	crown.top_radius = 0.0
	crown.bottom_radius = 1.0
	crown.height = 1.0
	crown.radial_segments = 7
	crown.rings = 1
	var fern := CylinderMesh.new()
	fern.top_radius = 0.0
	fern.bottom_radius = 1.0
	fern.height = 1.0
	fern.radial_segments = 5
	fern.rings = 1
	var tt: Array = []
	var ct: Array = []
	var ft: Array = []
	var z := z0
	while z < z0 + L:
		for s in [-1.0, 1.0]:
			for j in (2 if lite else 4):
				var x: float = s * (CAR_HW + 3.0 + j * randf_range(6.0, 10.0) + randf_range(0.0, 4.0))
				var r := randf_range(1.2, 2.6)
				var h := randf_range(45.0, 70.0)
				tt.append(Transform3D(Basis().scaled(Vector3(r, h, r)), Vector3(x, BF_Y + h * 0.5, z + randf_range(-3.0, 3.0))))
				ct.append(Transform3D(Basis().scaled(Vector3(r * 3.5, 16.0, r * 3.5)), Vector3(x, BF_Y + h - 4.0, z)))
			for j in (2 if lite else 4):
				var fx: float = s * (CAR_HW + randf_range(0.5, 12.0))
				var fs := randf_range(0.6, 1.4)
				ft.append(Transform3D(Basis().scaled(Vector3(fs * 1.4, fs, fs * 1.4)), Vector3(fx, BF_Y + fs * 0.5, z + randf_range(-4.0, 4.0))))
		z += randf_range(9.0, 13.0)
	var sets := [[trunk, tt, _mat(Color8(128, 64, 44), "bark", 0.5)], [crown, ct, _mat(Color8(40, 92, 52), "needles", 0.3)], [fern, ft, _mat(Color8(70, 132, 60), "needles", 1.0)]]
	for sset in sets:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = sset[0]
		mm.instance_count = (sset[1] as Array).size()
		for i in mm.instance_count:
			mm.set_instance_transform(i, sset[1][i])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = sset[2]
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bf_world.add_child(mmi)
	bf_world.visible = false

# ---- what Bigfoot throws at you
func _bf_spawn() -> void:
	while bf_next < bt + 220.0 and bf_next < BF_LEN - 60.0:
		var r := randf()
		if health < max_hp() and randf() < 0.15:
			_bike_kit(bf_next)
		elif r < 0.28:
			_bf_charge(bf_next)
		elif r < 0.5:
			_bf_throw(bf_next)
		elif r < 0.78:
			_bf_club(bf_next)
			# sometimes his people line both sides of the road
			if randf() < 0.4:
				_bf_club(bf_next + randf_range(14.0, 22.0))
		else:
			_bf_log(bf_next)
		bf_next += randf_range(55.0, 80.0) * DIFF_GAP[difficulty]

# he bursts out of the trees and charges across the road at you
func _bf_charge(t: float) -> void:
	var s := -1.0 if randf() < 0.5 else 1.0
	var root := Node3D.new()
	bf_world.add_child(root)
	var off := s * (CAR_HW + 5.0)
	root.position = _bike_pos(off, t, BF_Y)
	var b := _bigfoot(root, 1.6, randi() % 4, randf() < 0.6)
	var d := _bike_add("bfrun", root, t, off)
	d["side"] = s
	d["go"] = false
	d["v"] = 9.0 + 1.5 * difficulty
	d["ph"] = 0.0
	d["bf"] = b
	d["roar"] = false

# he stands at the roadside and heaves a boulder onto the road: a ring shows where it lands
func _bf_throw(t: float) -> void:
	var s := -1.0 if randf() < 0.5 else 1.0
	var root := Node3D.new()
	bf_world.add_child(root)
	var off := s * (CAR_HW + 3.5)
	root.position = _bike_pos(off, t + 15.0, BF_Y)
	var face := _bike_pos(0.0, t, BF_Y)
	root.look_at(Vector3(face.x, BF_Y, face.z), Vector3.UP)
	var b := _bigfoot(root, 1.6, randi() % 4)
	var to_off := randf_range(-CAR_HW + 2.0, CAR_HW - 2.0)
	var mk := _mi(_cyl(2.4, 0.04, 16), _bike_pos(to_off, t, BF_Y + 0.08), _nofog(Color(1.0, 0.2, 0.1, 0.0)), bf_world, false)
	var rock := Node3D.new()
	bf_world.add_child(rock)
	_mi(_rock_mesh(1.6), Vector3.ZERO, _mat(Color8(110, 104, 98), "noise", 1.0), rock)
	rock.visible = false
	var d := _bike_add("bfthrow", root, t, to_off)
	d["bf"] = b
	d["mk"] = mk
	d["rock"] = rock
	d["phase"] = 0
	d["ft"] = 0.0
	d["from"] = Vector3.ZERO

# one of his people waiting at the edge of the road, swinging a club out across it as you
# pass: keep to the far side
func _bf_club(t: float) -> void:
	var s := -1.0 if randf() < 0.5 else 1.0
	var root := Node3D.new()
	bf_world.add_child(root)
	var off := s * (CAR_HW + 0.5)
	root.position = _bike_pos(off, t, BF_Y)
	var face := _bike_pos(0.0, t, BF_Y)
	root.look_at(Vector3(face.x, BF_Y, face.z), Vector3.UP)
	var b := _bigfoot(root, 1.6, 1 + randi() % 3, true)
	var d := _bike_add("bfclub", root, t, off)
	d["side"] = s
	d["bf"] = b
	d["ph"] = randf() * TAU
	d["said"] = false

# a giant redwood he's pushed over, lying across most of the road: steer through the gap
func _bf_log(t: float) -> void:
	var s := -1.0 if randf() < 0.5 else 1.0
	var n := Node3D.new()
	bf_world.add_child(n)
	var reach := CAR_HW * 2.0 * randf_range(0.55, 0.7)
	var c_off := s * (CAR_HW - reach * 0.5)
	n.position = _bike_pos(c_off, t, BF_Y)
	var lg := _mi(_cyl(1.0, reach + 8.0, 8), Vector3(s * 4.0, 1.0, 0), _mat(Color8(128, 64, 44), "bark", 0.5), n)
	lg.rotation.z = PI * 0.5
	for k in 3:
		_mi(_cone(1.6, 3.0, 6), Vector3(-s * (reach * 0.5 - 0.5 - k * 1.5), 1.2, randf_range(-1.0, 1.0)), _mat(Color8(40, 92, 52), "needles", 0.5), n, false).rotation.z = s * PI * 0.5
	var d := _bike_add("rock", n, t, c_off)
	d.w = reach
	d.hgt = 99.0
	d["why"] = "You drove into a tree Bigfoot pushed across the road."

func _bf_things(dt: float, d: Dictionary) -> void:
	var n: Node3D = d.n
	match d.k:
		"bfclub":
			# the club swings in great arcs across the road; faster as you come
			var ahead: float = d.t0 - bt
			d.ph += dt * (2.5 if ahead > 40.0 else 4.5)
			var arms: Array = (d.bf as Node3D).get_meta("arms")
			(arms[1] as Node3D).rotation = Vector3(0.9 + 0.5 * sin(d.ph), 0.0, -1.2 * sin(d.ph))
			(arms[0] as Node3D).rotation.x = 0.3 * sin(d.ph * 0.5)
			if not d.said and ahead < 50.0:
				d.said = true
				_say(["CLUBS!", "HIS PEOPLE!", "KEEP AWAY FROM THE EDGE!"][randi() % 3])
				cap_t = 1.3
				a_thumps.append([0.0, 0.8, 0.0])
			if not d.done and absf(bt - d.t0) < 1.8 and d.side * bpx > CAR_HW - 5.0:
				d.done = true
				shake = 1.3
				_bike_crash("One of Bigfoot's people clubbed your car.")
		"bfrun":
			if not d.go and d.t0 - bt < 45.0:
				d.go = true
			if not d.roar and d.t0 - bt < 70.0:
				d.roar = true
				_say(["BIGFOOT!", "HE'S COMING FOR YOU!", "LOOK OUT!"][randi() % 3])
				cap_t = 1.5
				a_thumps.append([0.0, 1.4, 0.0])
				_buzz(200)
			if d.go:
				d.ph += dt * 9.0
				d.off -= d.side * d.v * dt
				n.position = _bike_pos(d.off, d.t0, BF_Y + absf(sin(d.ph)) * 0.15)
				var fw := _bike_pos(d.off - d.side, d.t0, BF_Y)
				n.look_at(Vector3(fw.x, n.position.y, fw.z), Vector3.UP)
				_bf_animate(d.bf, d.ph, 1.0)
				if fmod(d.ph, PI) < dt * 9.0 and absf(d.t0 - bt) < 60.0:
					a_thumps.append([0.0, 0.5, 0.0])
			if not d.done and absf(bt - d.t0) < 2.0 and absf(bpx - d.off) < 2.2:
				d.done = true
				shake = 1.5
				_bike_crash("Bigfoot slammed into your car.")
		"bfthrow":
			var mk: MeshInstance3D = d.mk
			var rock: Node3D = d.rock
			var ahead: float = d.t0 - bt
			(mk.material_override as StandardMaterial3D).albedo_color.a = 0.45 * clampf(1.0 - ahead / 90.0, 0.0, 1.0) if d.phase < 2 else 0.0
			if d.phase == 0:
				# winding up: arms raised over his head with the boulder
				_bf_animate(d.bf, 0.0, 0.0)
				var arms: Array = (d.bf as Node3D).get_meta("arms")
				for a in arms:
					(a as Node3D).rotation.x = lerpf(0.0, PI * 0.9, clampf(1.0 - (ahead - 55.0) / 20.0, 0.0, 1.0))
				if ahead < 55.0:
					d.phase = 1
					d.ft = 0.0
					d.from = n.global_position + Vector3(0, 6.0, 0)
					rock.visible = true
					_say("BOULDER!")
					cap_t = 1.2
			elif d.phase == 1:
				d.ft += dt
				var k: float = clampf(d.ft / 1.1, 0.0, 1.0)
				var to := _bike_pos(d.off, d.t0, BF_Y + 1.4)
				var p: Vector3 = (d.from as Vector3).lerp(to, k)
				p.y += sin(k * PI) * 8.0
				rock.global_position = p
				rock.rotation += Vector3(4.0, 3.0, 0.0) * dt
				var arms2: Array = (d.bf as Node3D).get_meta("arms")
				for a in arms2:
					(a as Node3D).rotation.x = lerpf(PI * 0.9, -0.6, minf(1.0, d.ft * 4.0))
				if k >= 1.0:
					d.phase = 2
					shake = maxf(shake, 0.8)
					a_thumps.append([0.0, 1.2, 0.0])
					_burst(to, 20, Color8(120, 100, 80))
					if absf(bt - d.t0) < 3.0 and absf(bpx - d.off) < 2.6:
						d.done = true
						_bike_crash("A boulder Bigfoot threw landed on your car.")
			elif not d.done and absf(bt - d.t0) < 2.0 and absf(bpx - d.off) < 2.4:
				d.done = true
				_bike_crash("You hit a boulder Bigfoot threw onto the road.")

func _bf_update(dt: float) -> void:
	if bf_said == 0 and bt > 40.0:
		bf_said = 1
		_say("SOMETHING'S IN THE TREES...")
		cap_t = 2.2
		a_thumps.append([0.0, 1.0, 0.0])
	elif bf_said == 1 and bt > 90.0:
		bf_said = 2
		_say("IT'S BIGFOOT - AND HE'S ANGRY!")
		cap_t = 2.5
	_bf_spawn()
	if bt >= BF_LEN and bf_fade < 0.0:
		bf_fade = 0.0
		bf_fade_in = false

func _bf_atmosphere() -> void:
	var fc := Color8(96, 118, 98)
	env.fog_light_color = fc
	env.fog_density = 0.02
	sky_mat.sky_horizon_color = fc
	sky_mat.ground_horizon_color = fc
	sky_mat.sky_top_color = Color8(60, 84, 70).lerp(Color(1, 1, 1), flash * 0.4)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color8(170, 190, 160)
	env.ambient_light_energy = 0.9 + flash * 0.9
	sun.light_color = Color(1.0, 0.95, 0.85)
	sun.light_energy = 0.8


# ---------------------------------------------------------------- the alternate ending: the rainbow bridge
# Find every secret in one run - the underworld, the deep, space, the geode and Bigfoot's
# realm - and the road home doesn't fork. It turns into the Bifrost, the burning rainbow bridge
# of the Norse myths: you drive up it, winding between towering black spires under a sky full of
# shooting stars and northern lights, to the gates of Asgard at the top. No choice: it always
# happens. Test flag: --rainbow (straight onto the bridge)
const SECRETS := ["under", "deep", "space", "geode", "bigfoot"]
const RB_Y := -12000.0
const RB_LEN := 560.0
const RB_V := 22.0
var found := {}                 # the secrets found this run
var rb_on := false              # the road is turning into the bridge
var rb_world: Node3D = null
var rb_t := 0.0
var rb_s := 0.0                 # how far up the bridge
var rb_streaks: Array = []      # [node, velocity, age]
var rb_streak_t := 0.0
var rb_fam: Array = []           # your family, huddled at the house
var rb_home: Node3D = null       # the house far out on its rock
var rb_tents: Array = []         # [segments, phase]: the tentacles hanging off its face
var rb_grab: Array = []          # [segments, suckers, phase]: the tentacles that take the house

func _found(k: String) -> void:
	found[k] = true

func found_all() -> bool:
	for k in SECRETS:
		if not found.has(k):
			return false
	return true

# the bridge's centre line: winding and climbing toward the gates
func _rb_p(s: float) -> Vector3:
	return Vector3(26.0 * sin(s * 0.007) + 8.0 * sin(s * 0.019), RB_Y + s * 0.2, -s)

func _build_rb_world() -> void:
	rb_world = Node3D.new()
	world.add_child(rb_world)
	# the bridge: seven bands of colour side by side, red on the left through violet on the right,
	# slightly glowing, with a dark rocky edge underneath
	var cols := [Color8(255, 40, 60), Color8(255, 140, 30), Color8(255, 230, 40), Color8(60, 220, 90), Color8(40, 200, 230), Color8(70, 100, 255), Color8(170, 70, 255)]
	var W := 16.0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var step := 4.0
	var s := -40.0
	while s < RB_LEN + 120.0:
		var a := _rb_p(s)
		var b := _rb_p(s + step)
		var ra := (_rb_p(s + 1.0) - a).normalized().cross(Vector3.UP).normalized()
		var rbv := (_rb_p(s + step + 1.0) - b).normalized().cross(Vector3.UP).normalized()
		for k in 7:
			var u0 := -W * 0.5 + W * k / 7.0
			var u1 := -W * 0.5 + W * (k + 1) / 7.0
			# the colours shimmer a little along the length
			var c: Color = (cols[k] as Color).lerp(Color(1, 1, 1), 0.12 * (0.5 + 0.5 * sin(s * 0.09 + k)))
			st.set_color(c)
			var q := [a + ra * u0, a + ra * u1, b + rbv * u1, b + rbv * u0]
			for idx in [0, 2, 1, 0, 3, 2]:
				st.add_vertex(q[idx])
		s += step
	var bm := StandardMaterial3D.new()
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.vertex_color_use_as_albedo = true
	bm.cull_mode = BaseMaterial3D.CULL_DISABLED
	bm.disable_fog = true
	var bridge := MeshInstance3D.new()
	bridge.mesh = st.commit()
	bridge.material_override = bm
	rb_world.add_child(bridge)
	# the black spires: a forest of tall jagged pillars rising from far below on both sides,
	# crowding in to a castle-like cluster round the gates at the top
	var spire := CylinderMesh.new()
	spire.top_radius = 0.0
	spire.bottom_radius = 1.0
	spire.height = 1.0
	spire.radial_segments = 6
	spire.rings = 1
	var xs: Array = []
	s = 0.0
	while s < RB_LEN * 0.65:
		var c := _rb_p(s)
		for sg in [-1.0, 1.0]:
			for j in (2 if lite else 3):
				var x: float = sg * randf_range(14.0, 60.0 + j * 30.0)
				var h := randf_range(60.0, 140.0)
				var r := randf_range(4.0, 11.0)
				xs.append(Transform3D(Basis().scaled(Vector3(r, h, r)), Vector3(c.x + x, c.y - 70.0 + h * 0.5 + randf_range(-10.0, 25.0), c.z + randf_range(-10.0, 10.0))))
		s += randf_range(18.0, 28.0)
	var top := _rb_p(RB_LEN + 40.0)
	for i in 0:   # (the spires stop short of the city)
		var a2 := randf() * TAU
		var d2 := randf_range(10.0, 40.0)
		var h2 := randf_range(50.0, 120.0)
		xs.append(Transform3D(Basis().scaled(Vector3(randf_range(3.0, 7.0), h2, randf_range(3.0, 7.0))), Vector3(top.x + cos(a2) * d2, top.y + h2 * 0.5 - 8.0, top.z - 20.0 + sin(a2) * d2 * 0.6)))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = spire
	mm.instance_count = xs.size()
	for i in xs.size():
		mm.set_instance_transform(i, xs[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = _mat(Color8(34, 36, 44), "strata", 0.05)
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rb_world.add_child(mmi)
	# Asgard at the end of the bridge: a golden city on a great floating disc of land, a waterfall
	# pouring off its rim into space, golden halls and domes, and one tall spire in the middle
	var city := Node3D.new()
	var edge := _rb_p(RB_LEN)
	var R := 260.0
	city.position = edge + Vector3(R + 160.0, -2.0, -R * 0.6)   # off to the right: the road runs out at the void
	city.name = "city"
	rb_world.add_child(city)
	_mi(_cyl(R, 6.0, 40), Vector3(0, -3.0, 0), _mat(Color8(196, 214, 232), "strata", 0.02, 0.3), city, false)
	var underside := _mi(_cone(R, R * 0.55, 20), Vector3(0, -6.0 - R * 0.275, 0), _mat(Color8(70, 60, 58), "strata", 0.02), city, false)
	underside.rotation.x = PI
	var falls := _mi(_cyl(R * 1.01, 40.0, 40), Vector3(0, -24.0, 0), _glow_mat(Color(0.75, 0.88, 1.0, 0.25)), city, false)
	falls.scale = Vector3(1.0, 1.0, 1.0)
	var gold := _mat(Color8(255, 204, 110), "metal", 0.3, 1.5)
	var gold2 := _mat(Color8(236, 176, 90), "metal", 0.3, 1.1)
	# the great spire
	_mi(_cyl(12.0, 200.0, 8), Vector3(0, 100.0, 0), gold, city, false)
	_mi(_cone(12.0, 90.0, 8), Vector3(0, 245.0, 0), gold, city, false)
	_mi(_ball(6.0, 8), Vector3(0, 292.0, 0), _mat(Color8(255, 240, 200), "skin", 1.0, 3.0), city, false)
	# halls, towers and domes spread round it, smaller toward the rim
	for i in (60 if lite else 120):
		var a := randf() * TAU
		var d := sqrt(randf()) * R * 0.8 + 20.0
		var p := Vector3(cos(a) * d, 0.0, sin(a) * d)
		var h := randf_range(25.0, 95.0) * (1.0 - d / R * 0.6)
		var w := randf_range(9.0, 22.0)
		var k := randi() % 3
		var m: Material = gold if i % 2 else gold2
		if k == 0:
			_mi(_cyl(w * 0.5, h, 6), p + Vector3(0, h * 0.5, 0), m, city, false)
			_mi(_cone(w * 0.55, h * 0.4, 6), p + Vector3(0, h + h * 0.2, 0), m, city, false)
		elif k == 1:
			_box(Vector3(w, h * 0.5, w * 0.7), p + Vector3(0, h * 0.25, 0), m, city)
			_mi(_ball(w * 0.45, 8, true), p + Vector3(0, h * 0.5, 0), m, city, false)
		else:
			_box(Vector3(w * 0.6, h, w * 0.6), p + Vector3(0, h * 0.5, 0), m, city)
	# a soft golden glow over the city
	_mi(_soft_ball(Color(1.0, 0.85, 0.55, 0.25)), Vector3(0, 40.0, 0), null, city, false).scale = Vector3(R * 1.1, 70.0, R * 1.1)
	# far beyond the end of the road, out over the void with no way across: what looks like your
	# house, alone on a small floating rock, warm light in the windows. Behind it hangs the black
	# hole - the one Cthulhu dragged your family into.
	var home := Node3D.new()
	var hp := _rb_p(RB_LEN) + Vector3(-460.0, 320.0, -1400.0)   # high above the city, off to the left
	home.position = hp
	home.name = "home"
	rb_home = home
	rb_world.add_child(home)
	var hl := _rb_p(RB_LEN)
	home.look_at(Vector3(hl.x, hp.y, hl.z), Vector3.UP)
	home.scale = Vector3.ONE * 4.0
	_build_cape_cod(home)
	# the rock it sits on: a grassy top and a jagged underside trailing off into nothing
	_mi(_cyl(16.0, 1.0, 16), Vector3(0, -0.5, 0), _mat(Color8(78, 130, 58), "needles", 0.5), home, false)
	var rk := _mi(_cone(16.0, 24.0, 9), Vector3(0, -13.0, 0), _mat(Color8(60, 54, 58), "strata", 0.1), home, false)
	rk.rotation.x = PI
	if not lite:
		var hlamp := OmniLight3D.new()
		hlamp.light_color = Color(1.0, 0.8, 0.5)
		hlamp.light_energy = 3.0
		hlamp.omni_range = 25.0
		hlamp.position = Vector3(0, 4.0, -8.0)
		home.add_child(hlamp)
	# your family, out in front of the house, huddled together and holding on to each other
	rb_fam = []
	var hug := [[0, 1.0, 0.0], [1, 0.95, 2.1], [2, 0.62, 4.2]]
	for hg in hug:
		var ang: float = hg[2]
		var made: Array = _make_person(home, Vector3(sin(ang) * 0.34, 0.0, -11.5 + cos(ang) * 0.34), hg[1], hg[0])   # out by the front gate, on the grass
		var body: Node3D = made[0]
		body.rotation.y = ang            # each facing the middle of the huddle
		var arms: Array = made[1]
		for i in arms.size():
			var sx := -1.0 if i == 0 else 1.0
			(arms[i] as Node3D).rotation = Vector3(1.2, 0.0, -sx * 0.7)   # wrapped round the others
		rb_fam.append(body)
	# Cthulhu: in the black hole's shadow behind the house, a vast face in the black hole's own
	# violets - a tall wrinkled cranium, heavy brow ridges over deep sockets with glowing slit
	# eyes, cheek folds, a thick mass of tentacles hanging from the face with pale suckers, and
	# great ragged wings spread wide behind it.
	var cf := Node3D.new()
	var cfp := hp + (hp - hl).normalized() * 640.0 + Vector3(0, 40.0, 0)
	cf.position = cfp
	rb_world.add_child(cf)
	cf.look_at(hl, Vector3.UP)
	cf.scale = Vector3.ONE * 3.2
	var cmats: Array = []
	# a shared wrinkled, pitted skin: a noise bump map wrapped over every part (box-projected so
	# it doesn't stretch), and a mottled colour map of blotches and veins
	var bump_noise := FastNoiseLite.new()
	bump_noise.noise_type = FastNoiseLite.TYPE_CELLULAR
	bump_noise.frequency = 0.045
	bump_noise.fractal_octaves = 3
	var bump := NoiseTexture2D.new()
	bump.width = 256
	bump.height = 256
	bump.seamless = true
	bump.as_normal_map = true
	bump.bump_strength = 14.0
	bump.noise = bump_noise
	var mott_noise := FastNoiseLite.new()
	mott_noise.frequency = 0.02
	mott_noise.fractal_octaves = 4
	var mott := NoiseTexture2D.new()
	mott.width = 256
	mott.height = 256
	mott.seamless = true
	mott.noise = mott_noise
	for c in [Color(0.2, 0.08, 0.28), Color(0.3, 0.12, 0.4), Color(0.08, 0.02, 0.12), Color(0.42, 0.2, 0.52)]:
		# rough, leathery skin - not glossy - with a faint inner glow so it never goes fully
		# black, and a cold violet rim light along every edge
		var m := StandardMaterial3D.new()
		m.albedo_color = c * 1.6
		m.albedo_texture = mott
		m.roughness = 0.92
		m.metallic_specular = 0.15
		m.normal_enabled = true
		m.normal_texture = bump
		m.normal_scale = 1.6
		m.uv1_triplanar = true
		m.uv1_scale = Vector3.ONE * 0.12
		m.emission_enabled = true
		m.emission = c * 0.45
		m.rim_enabled = true
		m.rim = 0.8
		m.rim_tint = 0.3
		m.disable_fog = true
		cmats.append(m)
	var skin: Material = cmats[0]
	var skin2: Material = cmats[1]
	var crev: Material = cmats[2]
	var hi: Material = cmats[3]
	# the cranium, tall and bulbous, swept back
	var dome := _mi(_ball(1.0, 20), Vector3(0, 16.0, 6.0), skin, cf, false)
	dome.scale = Vector3(21.0, 28.0, 20.0)
	# brain-like lobes and folds all over it, with dark grooves between
	for k in (36 if lite else 60):
		var az := randf_range(-1.3, 1.3)
		var el := randf_range(-0.2, 1.3)
		var dirv := Vector3(sin(az) * cos(el), sin(el), -cos(az) * cos(el) * 0.6 + 0.4)
		var at := Vector3(0, 16.0, 6.0) + Vector3(dirv.x * 20.0, dirv.y * 26.0, dirv.z * 18.0)
		var lb := _mi(_ball(1.0, 8), at, hi if k % 3 == 0 else skin2, cf, false)
		lb.scale = Vector3(randf_range(3.0, 6.0), randf_range(1.6, 3.0), randf_range(2.5, 4.0))
		lb.look_at_from_position(cf.to_global(at), cf.to_global(at + dirv), Vector3.UP if absf(dirv.y) < 0.95 else Vector3.RIGHT)
	for k in 7:
		var gr := _box(Vector3(0.6, 1.0, 1.0), Vector3(randf_range(-12.0, 12.0), randf_range(18.0, 36.0), -6.0 + randf_range(0.0, 3.0)), crev, cf)
		gr.scale = Vector3(1.0, randf_range(8.0, 14.0), 1.0)
		gr.rotation.z = randf_range(-0.5, 0.5)
	# the face: a heavy brow ridge, deep sockets, cheek folds
	var face := _mi(_ball(1.0, 14), Vector3(0, 4.0, -8.0), skin2, cf, false)
	face.scale = Vector3(17.0, 11.0, 9.0)
	for es in [-1.0, 1.0]:
		var brow := _mi(_ball(1.0, 10), Vector3(es * 7.5, 10.5, -14.5), hi, cf, false)
		brow.scale = Vector3(7.5, 2.6, 3.0)
		brow.rotation.z = -es * 0.35
		var sock := _mi(_ball(1.0, 10), Vector3(es * 7.0, 7.0, -14.8), crev, cf, false)
		sock.scale = Vector3(5.0, 3.0, 1.6)
		var cheek := _mi(_ball(1.0, 10), Vector3(es * 10.5, 1.5, -12.5), skin, cf, false)
		cheek.scale = Vector3(5.0, 6.0, 4.0)
		for f in 3:
			var fold := _mi(_ball(1.0, 8), Vector3(es * (6.0 + f * 2.0), 3.5 - f * 1.2, -15.5), crev, cf, false)
			fold.scale = Vector3(2.6, 0.5, 0.8)
			fold.rotation.z = es * 0.5
	var eye := _unshaded(Color(1.0, 0.85, 1.0, 1.0))   # white-hot at the core
	eye.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	eye.disable_fog = true
	var pupil := _unshaded(Color(0.02, 0.0, 0.04, 1.0))
	pupil.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	pupil.disable_fog = true
	for es in [-1.0, 1.0]:
		var e := _mi(_ball(1.0, 12), Vector3(es * 7.0, 7.0, -15.6), eye, cf, false)
		e.scale = Vector3(3.6, 1.5, 1.0)
		var pp := _mi(_ball(1.0, 8), Vector3(es * 7.0, 7.0, -16.4), pupil, cf, false)
		pp.scale = Vector3(0.45, 1.3, 0.3)
		_mi(_soft_ball(Color(0.9, 0.3, 1.0, 0.6)), Vector3(es * 7.0, 7.0, -16.8), null, cf, false).scale = Vector3(14.0, 8.0, 3.0)
	# the tentacle beard: two layers, thick and curling, pale suckers on the inner faces
	var suck := _unshaded(Color(0.55, 0.38, 0.62, 1.0))
	suck.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	suck.disable_fog = true
	rb_tents = []
	var tent_n := 9 if lite else 14
	for i in tent_n:
		var u := float(i) / (tent_n - 1)
		var root := Node3D.new()
		var front := i % 2 == 0
		root.position = Vector3(lerpf(-14.0, 14.0, u), -1.0 + absf(u - 0.5) * 4.0, (-13.5 if front else -10.5) + absf(u - 0.5) * 3.0)
		cf.add_child(root)
		# fanned out to the sides and forward, so they spill out round the house and the rock
		root.rotation = Vector3(-0.35, 0.0, (u - 0.5) * 2.4)
		var segs: Array = []
		var parent: Node3D = root
		var r := 2.4 if front else 2.0
		var nseg := 7 if lite else 10                         # long segments: long tentacles, few pieces
		for k in nseg:
			var sg := Node3D.new()
			parent.add_child(sg)
			sg.position = Vector3(0, -r * 3.6 if k > 0 else 0.0, 0)
			_mi(_cyl(r, r * 3.9, 7), Vector3(0, -r * 1.8, 0), skin if (i + k) % 2 else skin2, sg, false)
			if k % 2 == 1 and not lite:
				_mi(_ball(r * 0.4, 6), Vector3(0, -r * 1.8, -r * 0.85), suck, sg, false)
			segs.append(sg)
			parent = sg
			r *= 0.88
		rb_tents.append([segs, randf() * TAU])
	# lit from below by the black hole's glow: shapes catch the light, the rest falls to shadow
	var glow := OmniLight3D.new()
	glow.light_color = Color(0.85, 0.45, 1.0)
	glow.light_energy = 4.0
	glow.omni_range = 140.0
	glow.position = Vector3(0, -20.0, -45.0)
	cf.add_child(glow)
	# vast dragon-like wings behind the head: an arm bone rising to a wrist, three long spars
	# sweeping out and down from it, and a torn membrane stretched between - spread wide, so
	# they read as wings and not as hands
	for ws in [-1.0, 1.0]:
		var wing := Node3D.new()
		wing.position = Vector3(ws * 16.0, 18.0, 16.0)
		cf.add_child(wing)
		var wrist := Vector3(ws * 34.0, 30.0, 6.0)
		_along(_taper(2.4, 1.4, 1.0, 6), Vector3.ZERO, wrist, crev, wing)
		var tips := [Vector3(ws * 92.0, 22.0, 10.0), Vector3(ws * 84.0, -6.0, 12.0), Vector3(ws * 60.0, -22.0, 12.0)]
		for t in tips:
			_along(_taper(1.3, 0.2, 1.0, 5), wrist, t, crev, wing)
		# the membrane's outline, from the wrist round the spar tips and back in to the body,
		# each edge between spars torn into a ragged inward curve
		var outline: Array = [wrist]
		var prev: Vector3 = wrist
		for t in tips:
			if prev != wrist:
				var mid: Vector3 = prev.lerp(t, 0.5)
				var inward: Vector3 = mid.lerp(wrist, 0.3)
				outline.append(prev.lerp(inward, 0.55) + Vector3(0, randf_range(-3.0, 3.0), 0))
				outline.append(inward)
				outline.append(inward.lerp(t, 0.45) + Vector3(0, randf_range(-3.0, 3.0), 0))
			outline.append(t)
			prev = t
		outline.append(tips[2].lerp(Vector3(ws * 10.0, -12.0, 8.0), 0.5) + Vector3(0, 6.0, 0))
		outline.append(Vector3(ws * 8.0, -12.0, 6.0))
		var wst := SurfaceTool.new()
		wst.begin(Mesh.PRIMITIVE_TRIANGLES)
		for k in range(outline.size() - 1):
			for q in [Vector3.ZERO, outline[k], outline[k + 1], Vector3.ZERO, outline[k + 1], outline[k]]:
				wst.add_vertex(q)
		wst.generate_normals()
		_mi(wst.commit(), Vector3.ZERO, skin, wing, false)
	# the tentacles that will reach out for the house: hidden until then, each a chain of segments
	# laid along a curve every frame
	rb_grab = []
	var tseg := CylinderMesh.new()
	tseg.top_radius = 1.0
	tseg.bottom_radius = 1.0
	tseg.height = 1.0
	tseg.radial_segments = 7
	tseg.rings = 1
	for i in (5 if lite else 7):
		var segs: Array = []
		for j in 18:
			var sm := MeshInstance3D.new()
			sm.mesh = tseg
			sm.material_override = skin if (i + j) % 2 else skin2
			sm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			sm.visible = false
			rb_world.add_child(sm)
			segs.append(sm)
		var sk := []
		if not lite:
			for j in 9:
				var su := MeshInstance3D.new()
				su.mesh = _ball(1.0, 6)
				su.material_override = suck
				su.visible = false
				rb_world.add_child(su)
				sk.append(su)
		rb_grab.append([segs, sk, randf() * TAU])
	cf.name = "cthulhu"
	# the black hole, huge, right behind the house
	var bq := QuadMesh.new()
	bq.size = Vector2(3.2, 1.9)
	var bhm := ShaderMaterial.new()
	var bsh := Shader.new()
	bsh.code = BLACKHOLE_SHADER
	bhm.shader = bsh
	bhm.set_shader_parameter("sky", Color(0.75, 0.3, 0.9))
	var bh := MeshInstance3D.new()
	bh.mesh = bq
	bh.material_override = bhm
	bh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rb_world.add_child(bh)
	bh.position = hp + (hp - hl).normalized() * 700.0 + Vector3(0, 60.0, 0)
	bh.look_at(hl, Vector3.UP)
	bh.rotation.y += PI
	bh.scale = Vector3.ONE * 420.0
	bh.name = "hole"
	# a planet hanging in space off to one side
	_mi(_ball(160.0, 20), edge + Vector3(520.0, -260.0, -700.0), _mat(Color8(90, 96, 120), "strata", 0.01), rb_world, false)
	# a starfield all round, far away
	var sf := SurfaceTool.new()
	sf.begin(Mesh.PRIMITIVE_POINTS)
	for i in (700 if lite else 1600):
		var v := Vector3(randf_range(-1, 1), randf_range(-0.2, 1), randf_range(-1, 1))
		if v.length() < 0.05:
			continue
		sf.set_color(Color.from_hsv(randf_range(0.5, 0.9), randf_range(0.0, 0.4), randf_range(0.6, 1.0)))
		sf.add_vertex(v.normalized() * 6000.0)
	var smat := StandardMaterial3D.new()
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smat.vertex_color_use_as_albedo = true
	smat.use_point_size = true
	smat.point_size = 2.5
	smat.disable_fog = true
	var stars := MeshInstance3D.new()
	stars.mesh = sf.commit()
	stars.material_override = smat
	stars.name = "stars"
	rb_world.add_child(stars)
	# pink and teal clouds drifting far below the bridge
	for i in (10 if lite else 18):
		var cp := _rb_p(randf_range(0.0, RB_LEN))
		var cl := _mi(_soft_ball(Color(1.0, 0.6, 0.85, 0.5) if i % 2 else Color(0.4, 0.9, 0.95, 0.4)), cp + Vector3(randf_range(-160.0, 160.0), randf_range(-90.0, -50.0), randf_range(-40.0, 40.0)), null, rb_world, false)
		cl.scale = Vector3(randf_range(50.0, 90.0), randf_range(14.0, 22.0), randf_range(40.0, 70.0))
	rb_world.visible = false

func _start_rainbow() -> void:
	state = "rainbow"
	rb_t = 0.0
	rb_s = 0.0
	if rb_world == null:
		_build_rb_world()
	rb_world.visible = true
	# put the house back where it was, if a previous ending dragged it away
	var hm: Node3D = rb_home
	if hm.has_meta("p0"):
		hm.global_position = hm.get_meta("p0")
		hm.scale = hm.get_meta("s0")
		hm.rotation.z = 0.0
		hm.remove_meta("p0")
		hm.remove_meta("s0")
	if hm.has_meta("xf"):
		hm.transform = hm.get_meta("xf")
		hm.remove_meta("xf")
	var cth0: Node3D = rb_world.get_node("cthulhu")
	if cth0.has_meta("p0"):
		cth0.global_position = cth0.get_meta("p0")
		cth0.scale = cth0.get_meta("s0")
		cth0.remove_meta("p0")
		cth0.remove_meta("s0")
	rb_rl = false
	for tg in rb_grab:
		for sm in tg[0] + tg[1]:
			(sm as Node3D).visible = false
	sky_root.visible = false
	clouds.visible = false
	for d in bthings:
		if is_instance_valid(d.n):
			d.n.queue_free()
	bthings.clear()
	cam.far = 9000.0
	black_rect.color = Color(1, 1, 1, 1)
	flash = 1.0
	a_hits.append([0.0, 4.0])
	a_thumps.append([0.0, 1.4, 0.0])
	_buzz(300)

func _update_rainbow(dt: float) -> void:
	rb_t += dt
	rb_s = minf(rb_s + RB_V * dt * clampf(rb_t / 1.5, 0.3, 1.0), RB_LEN)
	if rb_t < 1.5:
		black_rect.color = Color(1, 1, 1, 1.0 - rb_t / 1.5)
	# you don't know where you are - only that something isn't right, and that you want to get home
	var say := [[0.8, "WHAT... WHERE AM I?", 2.5], [4.5, "THIS ISN'T THE ROAD HOME", 3.0], [9.0, "SOMETHING ISN'T RIGHT", 3.0], [14.0, "I JUST WANT TO GET HOME", 3.0], [18.5, "WAIT... IS THAT MY HOUSE?", 3.5], [22.5, "IT'S SO FAR... HOW DO I GET THERE?", 3.0], [26.0, "THAT BLACK HOLE... MY FAMILY...", 3.5]]
	for sy in say:
		if rb_t >= sy[0] and rb_t - dt < sy[0]:
			_say(sy[1])
			cap_t = sy[2]
	# the camera: in the driver's seat, gliding up the bridge
	var p := _rb_p(rb_s)
	var ahead := _rb_p(rb_s + 25.0)
	cam.position = p + Vector3(0, 1.3, 0)
	# toward the end, your eyes drift off the road to the house far out over the void
	var hk := _smooth(clampf((rb_s - (RB_LEN - 200.0)) / 160.0, 0.0, 1.0))
	var hpos: Vector3 = rb_home.global_position + Vector3(0, 10.0, 0)
	cam.look_at(ahead.lerp(cam.position + (hpos - cam.position).normalized() * 25.0, hk) + Vector3(0, 1.0 * (1.0 - hk), 0), Vector3.UP)
	cam.fov = lerpf(cam.fov, 82.0, minf(1.0, dt * 2.0))
	wheel.rotation.y = lerpf(wheel.rotation.y, -(_rb_p(rb_s + 8.0).x - p.x) * 0.05, 0.1)
	(rb_world.get_node("stars") as Node3D).position = cam.position
	# shooting stars streaking across the sky
	rb_streak_t -= dt
	if rb_streak_t <= 0.0:
		rb_streak_t = randf_range(0.15, 0.45)
		var sp := cam.position + Vector3(randf_range(-400.0, 400.0), randf_range(150.0, 400.0), -randf_range(200.0, 900.0))
		var vel := Vector3(randf_range(-0.6, 0.6), -0.8, randf_range(-0.2, 0.3)).normalized() * randf_range(220.0, 320.0)
		var m := Node3D.new()
		rb_world.add_child(m)
		m.position = sp
		var tail := _mi(_taper(1.6, 0.05, 60.0, 4), Vector3(0, 0, 30.0), _glow_mat(Color.from_hsv(randf_range(0.5, 0.95), 0.6, 1.0, 0.8)), m, false)
		tail.rotation.x = PI * 0.5
		m.look_at(sp + vel, Vector3.UP)
		rb_streaks.append([m, vel, 0.0])
	var keep: Array = []
	for sk in rb_streaks:
		sk[2] += dt
		(sk[0] as Node3D).position += sk[1] * dt
		if sk[2] > 2.0:
			(sk[0] as Node3D).queue_free()
		else:
			keep.append(sk)
	rb_streaks = keep
	# the tentacles on its face drift and curl; your family trembles
	var tt := Time.get_ticks_msec() * 0.001
	for tn in rb_tents:
		for k in (tn[0] as Array).size():
			var sg: Node3D = tn[0][k]
			# a wave running down each one: it curls and lashes, more toward the tip
			var amp := 0.22 + 0.025 * k
			sg.rotation = Vector3(amp * sin(tt * 2.2 - k * 0.55 + tn[1]), 0.0, amp * 1.2 * sin(tt * 1.7 - k * 0.5 + tn[1] * 1.3))
	for fb in rb_fam:
		(fb as Node3D).rotation.z = sin(tt * 40.0 + (fb as Node3D).position.z * 10.0) * 0.025   # trembling, on the spot
	# at the end of the road: the view closes in across the void on the house - your family
	# huddled out front, and behind them, in the black hole's shadow, a face
	if rb_s >= RB_LEN:
		var e := rb_t - (RB_LEN / RB_V + 1.0)
		var home: Node3D = rb_home
		# first the house with the black hole behind it, then in close on your family, then
		# pull back up to the face in the dark
		var fam_p: Vector3 = (rb_fam[0] as Node3D).global_position + Vector3(0, 3.5, 0) if not rb_fam.is_empty() else home.global_position
		var wide: Vector3 = home.global_position + Vector3(0, 70.0, 0)
		var z1 := _smooth(clampf((e - 0.5) / 3.0, 0.0, 1.0))
		var z2 := _smooth(clampf((e - 3.5) / 2.0, 0.0, 1.0)) * (1.0 - _smooth(clampf((e - 7.0) / 1.5, 0.0, 1.0)))
		var target: Vector3 = wide.lerp(fam_p, z2)
		cam.look_at(cam.position + (target - cam.position).normalized() * 25.0, Vector3.UP)
		cam.fov = lerpf(lerpf(82.0, 13.0, z1), 1.4, z2)
		var say2 := [[1.0, "MY FAMILY!", 2.5], [4.5, "THEY'RE SO SCARED...", 2.5], [8.0, "...WHAT IS THAT IN THE DARK?", 3.5]]
		for sy in say2:
			if e >= sy[0] and e - dt < sy[0]:
				_say(sy[1])
				cap_t = sy[2]
				if sy[0] == 8.0:
					a_thumps.append([0.0, 1.6, 0.0])
					_buzz(400)
		# then it moves: tentacles uncoil from its face, reach across the dark, wrap round the
		# house, and drag it - your family and all - back into the black hole
		var cth: Node3D = rb_world.get_node("cthulhu")
		var hole: Node3D = rb_world.get_node("hole")
		if not home.has_meta("p0"):
			home.set_meta("p0", home.global_position)
			home.set_meta("s0", home.scale)
		var hp0: Vector3 = home.get_meta("p0")
		var hs0: Vector3 = home.get_meta("s0")
		var g1 := _smooth(clampf((e - 11.0) / 2.4, 0.0, 1.0))      # reaching out
		var g2 := _smooth(clampf((e - 13.8) / 3.2, 0.0, 1.0))      # the pull
		var into: Vector3 = hole.global_position
		var hnow: Vector3 = hp0.lerp(into, g2 * g2)
		var hsz: float = home.scale.x
		var tt2 := Time.get_ticks_msec() * 0.001
		for i in rb_grab.size():
			var tg: Array = rb_grab[i]
			var u := float(i) / maxf(rb_grab.size() - 1, 1)
			var root: Vector3 = cth.to_global(Vector3(lerpf(-10.0, 10.0, u), -2.0, -14.0))
			# each one wraps a different part of the house: round the walls, over the roof
			var ang: float = TAU * u + tg[2]
			var wrap: Vector3 = hnow + Vector3(cos(ang) * 7.0 * hsz, (2.0 + 4.0 * fmod(u * 3.0, 1.0)) * hsz, sin(ang) * 5.0 * hsz)
			var side := (u - 0.5) * 2.0
			var ctrl: Vector3 = root.lerp(wrap, 0.5) + cth.global_transform.basis.x.normalized() * side * 160.0 + Vector3(sin(tt2 * 2.6 + tg[2]) * 70.0, -40.0 + 60.0 * sin(tt2 * 2.0 + i), cos(tt2 * 1.9 + tg[2]) * 40.0)
			var segs: Array = tg[0]
			var n_s := segs.size()
			for j in n_s:
				var t0 := float(j) / n_s * g1
				var t1 := float(j + 1) / n_s * g1
				var a0: Vector3 = root.lerp(ctrl, t0).lerp(ctrl.lerp(wrap, t0), t0)
				var a1: Vector3 = root.lerp(ctrl, t1).lerp(ctrl.lerp(wrap, t1), t1)
				# a ripple running along it (pinned at the face and at the house)
				a0 += Vector3(sin(t0 * 14.0 - tt2 * 7.0 + tg[2]), cos(t0 * 11.0 - tt2 * 6.0), 0) * 9.0 * sin(t0 / maxf(g1, 0.01) * PI)
				a1 += Vector3(sin(t1 * 14.0 - tt2 * 7.0 + tg[2]), cos(t1 * 11.0 - tt2 * 6.0), 0) * 9.0 * sin(t1 / maxf(g1, 0.01) * PI)
				var sm: MeshInstance3D = segs[j]
				sm.visible = g1 > 0.01
				if not sm.visible:
					continue
				var dv := a1 - a0
				var ln := maxf(dv.length(), 0.01)
				var y := dv / ln
				var x := y.cross(Vector3.UP if absf(y.y) < 0.95 else Vector3.RIGHT).normalized()
				var z := x.cross(y)
				var r: float = lerpf(9.0, 2.0, float(j) / n_s)
				sm.global_transform = Transform3D(Basis(x * r, y * ln * 1.15, z * r), (a0 + a1) * 0.5)
			var sk: Array = tg[1]
			for j in sk.size():
				var tj := (float(j) + 0.5) / sk.size() * g1
				var sp: Vector3 = root.lerp(ctrl, tj).lerp(ctrl.lerp(wrap, tj), tj)
				var su: MeshInstance3D = sk[j]
				su.visible = g1 > 0.05
				su.global_position = sp + Vector3(0, -lerpf(8.0, 2.0, float(j) / sk.size()), 0)
				su.scale = Vector3.ONE * lerpf(3.0, 1.0, float(j) / sk.size())
		# the house goes with it, stretched out toward the hole as it falls in
		# upright and whole, dragged straight back; it only shrinks away right at the end
		home.global_position = hp0.lerp(into, g2 * g2)
		home.scale = hs0 * maxf(1.0 - _smooth(clampf((g2 - 0.75) / 0.25, 0.0, 1.0)), 0.01)
		home.rotation.z = 0.0
		if e > 13.0 and e < 17.0:
			shake = maxf(shake, 0.4 + 0.6 * g2)
		var say3 := [[11.3, "NO!", 1.6], [13.6, "LET THEM GO!", 2.0], [16.2, "NOOOO!", 2.0]]
		for sy in say3:
			if e >= sy[0] and e - dt < sy[0]:
				_say(sy[1])
				cap_t = sy[2]
				a_thumps.append([0.0, 1.8, 0.0])
				_buzz(500)
		if e >= 16.9 and e - dt < 16.9:
			flash = 1.0
			a_hits.append([0.0, 6.0])
		# then the black hole takes him too: dragged in after them, shrinking into the dark
		if not cth.has_meta("p0"):
			cth.set_meta("p0", cth.global_position)
			cth.set_meta("s0", cth.scale)
		var c3 := _smooth(clampf((e - 17.4) / 3.0, 0.0, 1.0))
		cth.global_position = (cth.get_meta("p0") as Vector3).lerp(into, c3 * c3)
		cth.scale = (cth.get_meta("s0") as Vector3) * maxf(1.0 - c3, 0.01)
		if e >= 17.6 and e - dt < 17.6:
			_say("THE BLACK HOLE IS PULLING HIM IN TOO!")
			cap_t = 2.6
			a_thumps.append([0.0, 1.8, 0.0])
			_buzz(400)
		if e > 17.0 and e < 20.5:
			shake = maxf(shake, 0.5)
		# the camera follows the house in, then him
		if e > 10.5 and e < 21.2:
			var follow: Vector3 = (home.global_position + Vector3(0, 30.0, 0)) if e < 17.2 else cth.global_position
			cam.look_at(cam.position + (follow - cam.position).normalized() * 25.0, Vector3.UP)
			cam.fov = lerpf(cam.fov, 16.0 if e < 17.2 else 30.0, minf(1.0, dt * 1.5))
		# a white-out as he goes through...
		if e < 21.2:
			black_rect.color = Color(1, 1, 1, clampf((e - 20.2) / 1.0, 0.0, 1.0))
		# ...and out the other side: the sunken city
		if e >= 21.2:
			if not rb_rl:
				_rb_to_rlyeh()
			_rb_rlyeh_scene(dt, e - 21.2)
		if e > 38.5:
			_rainbow_end()

# the sunken city: R'lyeh, the same drowned city beyond the pit, built far away from the bridge
var rb_rl := false
func _rb_to_rlyeh() -> void:
	rb_rl = true
	rb_world.visible = false
	if hs_fx == null or not is_instance_valid(hs_fx):
		hs_fx = Node3D.new()
		world.add_child(hs_fx)
	if rl_root == null:
		_build_rlyeh()
	rl_root.visible = true
	cam.far = maxf(cam.far, 14000.0)
	# your house - your family - set down on a ledge at his feet
	var home: Node3D = rb_home
	if not home.has_meta("xf"):
		home.set_meta("xf", home.transform)
	home.reparent(rl_root, false)
	home.position = Vector3(-260.0, 240.0, -1050.0)
	home.rotation = Vector3(0.0, PI + 0.3, 0.0)
	home.scale = Vector3.ONE * 9.0
	var ledge := _mi(_box_mesh(Vector3(420.0, 60.0, 320.0)), Vector3(-260.0, 208.0, -1050.0), _mat(Color8(28, 52, 40), "strata", 0.03), rl_root)
	ledge.name = "rb_ledge"

func _rb_rlyeh_scene(dt: float, v: float) -> void:
	# out of the white
	black_rect.color = Color(1, 1, 1, clampf(1.0 - v / 1.4, 0.0, 1.0))
	# far across the drowned city to him, rising from it, then in on his face - and down at
	# what he brought back with him
	var far := RL_C + Vector3(-1200.0, 820.0, -3300.0)
	var near := RL_C + Vector3(-700.0, 980.0, -2100.0)
	var k := _smooth(clampf((v - 1.0) / 7.0, 0.0, 1.0))
	var cpos: Vector3 = far.lerp(near, k)
	var look: Vector3 = (RL_C + Vector3(0, 650.0, 300.0)).lerp(RL_C + Vector3(0, 1000.0, 250.0), k)
	var down := _smooth(clampf((v - 10.5) / 2.5, 0.0, 1.0))
	look = look.lerp(RL_C + Vector3(-260.0, 300.0, -1050.0), down)
	cpos = cpos.lerp(RL_C + Vector3(-560.0, 520.0, -1750.0), down)
	cam.position = cpos
	cam.look_at(look, Vector3.UP)
	cam.rotate_object_local(Vector3(0, 0, 1), 0.08 * sin(v * 0.45))
	cam.fov = lerpf(cam.fov, 68.0, minf(1.0, dt))
	rl_body.rotation.x = -0.12 * k
	rl_head.rotation.x = 0.28 * k
	for tt in rl_tents:
		var pv: Node3D = tt[0]
		pv.rotation = Vector3(0.12 * sin(v * 0.8 + tt[1]), 0, 0.1 * sin(v * 0.6 + tt[1] * 1.3))
	var eo: float = clampf((v - 7.5) / 0.8, 0.0, 1.0)
	for ey in rl_eyes:
		(ey[0] as Node3D).scale = Vector3(22.0 + 8.0 * eo, 5.0 + 9.0 * eo, 6.0)
		(ey[1] as Node3D).scale = Vector3.ONE * (22.0 + 26.0 * eo)
		(ey[2] as OmniLight3D).light_energy = 3.0 + 9.0 * eo
	var say := [[1.6, "THE SUNKEN CITY...", 2.6], [4.8, "HE'S BACK IN HIS CITY.", 2.6], [8.0, "HE'S AWAKE.", 2.4], [11.0, "...AND HE BROUGHT THEM WITH HIM.", 3.0]]
	for sy in say:
		if v >= sy[0] and v - dt < sy[0]:
			_say(sy[1])
			cap_t = sy[2]
			if sy[0] == 8.0:
				a_thumps.append([0.0, 1.8, 0.0])
				_buzz(400)
	# fade out, and then...
	if v > 14.0:
		black_rect.color = Color(0, 0, 0, clampf((v - 14.0) / 1.2, 0.0, 1.0))
	if v >= 15.6 and v - dt < 15.6:
		_say("TO BE CONTINUED...")
		cap_t = 4.5

# leaving the sunken city: put the house back on the bridge's rock and clear R'lyeh away
func _rb_rl_clear() -> void:
	if not rb_rl:
		return
	rb_rl = false
	var home: Node3D = rb_home
	if home != null and home.get_parent() != rb_world:
		home.reparent(rb_world, false)
	if hs_fx != null and is_instance_valid(hs_fx):
		hs_fx.queue_free()
	hs_fx = null
	rl_root = null
	rl_hole = null

func _rainbow_end() -> void:
	_rb_rl_clear()
	for sk in rb_streaks:
		if is_instance_valid(sk[0]):
			(sk[0] as Node3D).queue_free()
	rb_streaks.clear()
	rb_world.visible = false
	rb_on = false
	sky_root.visible = true
	_bike_teardown()
	black_rect.color = Color(0, 0, 0, 0)
	found = {}
	retry_level = "quake"
	if tour >= 0:
		_tour_next()
		return
	_finish_run("TO BE CONTINUED...", "You found every secret: the alternate ending.", true, {"key": "car"})

func _rainbow_atmosphere() -> void:
	if rb_rl:
		_void_sky()
		return
	var tt := Time.get_ticks_msec() * 0.001
	# northern lights: the horizon slowly shifting between teal, violet and magenta
	var aur := Color.from_hsv(fposmod(0.5 + 0.12 * sin(tt * 0.3), 1.0), 0.75, 0.75)
	env.fog_light_color = Color8(60, 40, 110)
	env.fog_density = 0.0004
	sky_mat.sky_top_color = Color8(14, 10, 48).lerp(Color(1, 1, 1), flash * 0.4)
	sky_mat.sky_horizon_color = aur.lerp(Color8(255, 90, 160), 0.35)
	sky_mat.ground_horizon_color = Color8(80, 40, 120)
	sky_mat.ground_bottom_color = Color8(20, 14, 40)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color8(180, 160, 230)
	env.ambient_light_energy = 0.9
	sun.light_color = Color(0.85, 0.8, 1.0)
	sun.light_energy = 0.6

# the rest of a frame in the car: hazards, the steering wheel, the finish
func _carrun_tail(dt: float) -> void:
	if c_tip > 0.0:
		c_tip -= dt
		if c_tip <= 0.0:
			_say("DODGE THE ASTEROIDS!")
			cap_t = 2.4
	_car_spawn(dt)
	_bike_things(dt)
	wheel.rotation.y = lerpf(wheel.rotation.y, -bvx * 0.09, 0.3)
	# the trail runs out at the main road: left for home, right for the main road out
	# every secret found this run: no fork in the road - it becomes the rainbow bridge
	if found_all() and bt > J_T - 170.0:
		music.cue("choice")
		_start_rainbow()
		return
	if bt > J_T - 170.0 and not c_asked:
		c_asked = true
		music.cue("junction")
		_say("LEFT: GO HOME  RIGHT: CONTINUE  PRESS DOWN TO TAKE A SHORT REST")
		cap_t = 4.0
		a_thumps.append([0.0, 0.6, 0.0])
		c_pick = 0
	# once asked, remember the last way you steered; where the car happens to sit on the
	# road doesn't count, so leaving the controls alone really is "do nothing"
	if c_asked and c_turn == 0:
		var args0: PackedStringArray = _args()
		if _h("l") or _steer() < -0.6 or "--goleft" in args0:
			c_pick = -1
		elif _h("r") or _steer() > 0.6 or "--goright" in args0:
			c_pick = 1
		elif _h("d"):
			c_pick = 2     # down: do nothing and yield
	if bt >= car_end and c_turn == 0:
		var args: PackedStringArray = _args()
		c_turn = c_pick if c_pick != 0 else 2
		music.cue("choice")
		if "--stay" in args:
			c_turn = 2
		if c_turn == 2:
			# you didn't choose: the car rolls to a stop at the end of the road
			state = "doom"
			doom_t = 0.0
			ct_s = 0.0
			ct_v = bspeed
			ct_p0 = _bike_pos(bpx, bt, _bike_h(bpx, bt) + 1.3)
			doom_fwd = _bike_pos(bpx, bt + 1.0, 0.0) - _bike_pos(bpx, bt, 0.0)
			doom_fwd.y = 0.0
			doom_fwd = doom_fwd.normalized()
			return
		state = "carturn"
		ct_s = 0.0
		ct_v = bspeed
		ct_p0 = _bike_pos(bpx, bt, _bike_h(bpx, bt) + 1.3)
		c_done = 0.0

func _bike_hop() -> void:
	if car_mode:
		return
	if b_air or bike_t < 0.8:
		return
	bvy = BIKE_HOP
	b_air = true
	a_thumps.append([0.0, 0.5, 0.0])

# obstacles ahead along the trail
func _bike_spawn(dt: float) -> void:
	var p: float = clampf(bt / BIKE_LEN, 0.0, 1.0)
	while bnext < bt + 160.0 and bnext < BIKE_LEN - 30.0:
		var r := randf()
		# a first-aid kit now and then when you're hurt
		if health < max_hp() and randf() < 0.35:
			_bike_kit(bnext)
			bnext += lerp(48.0, 30.0, p) * randf_range(0.75, 1.3) * DIFF_GAP[difficulty]
			continue
		if r < 0.3:
			_bike_rock(bnext)
		elif r < 0.5:
			_bike_crack(bnext)
		elif r < 0.68:
			_bike_log(bnext)
		elif r < 0.85:
			_bike_ramp(bnext)
		else:
			_bike_rock(bnext)
			_bike_rock(bnext + randf_range(6.0, 12.0))
		bnext += lerp(48.0, 30.0, p) * randf_range(0.75, 1.3) * DIFF_GAP[difficulty]
	# a first-aid kit every couple of hundred metres, hurt or not, placed between obstacles
	while bkit_next < bt + 160.0 and bkit_next < BIKE_LEN - 40.0:
		_bike_kit(bkit_next)
		bkit_next += randf_range(170.0, 240.0) / DIFF_GAP[difficulty] * (1.0 if difficulty < 2 else 1.25)
	# lava pouring down the mountainsides on both sides of the trail
	while bstream_next < bt + 260.0 and bstream_next < J_T - 300.0:
		_bike_stream(bstream_next)
		bstream_next += randf_range(45.0, 85.0) * (1.6 if lite else 1.0)
	# lava bombs arcing over your head from the volcano behind, landing on the trail ahead
	bbomb_t -= dt
	if bbomb_t <= 0.0 and bike_t > 2.5 and bike_done <= 0.0:
		bbomb_t = randf_range(2.0, 3.6) * DIFF_HAZ[difficulty] * lerp(1.2, 0.8, p)
		_bike_bomb()

func _bike_add(k: String, n: Node3D, t: float, off: float) -> Dictionary:
	var d := {"k": k, "n": n, "t0": t, "off": off, "done": false, "len": 0.0, "w": 0.0, "hgt": 0.0, "age": 0.0}
	bthings.append(d)
	return d

func _bike_rock(t: float) -> void:
	var off := randf_range(-BIKE_HW + 1.0, BIKE_HW - 1.0)
	var r := randf_range(0.6, 1.1)
	var n := Node3D.new()
	bike_world.add_child(n)
	n.position = _bike_pos(off, t, _bike_h(off, t))
	var m := _mi(_rock_mesh(r), Vector3(0, r * 0.5, 0), _mat(Color8(70, 62, 60), "noise", 1.0), n)
	m.rotation = Vector3(randf(), randf() * TAU, randf())
	var d := _bike_add("rock", n, t, off)
	d.w = r * 2.0
	d.hgt = r

func _bike_log(t: float) -> void:
	var n := Node3D.new()
	bike_world.add_child(n)
	n.position = _bike_pos(0.0, t, _bike_h(0.0, t))
	var a := _bike_pos(0.0, t + 3.0, 0.0)
	n.rotation.y = atan2(a.x - n.position.x, a.z - n.position.z)
	var lg := _mi(_cyl(0.42, 2.0 * BIKE_HW + 6.0, 7), Vector3(0, 0.42, 0), _mat(TRUNK, "bark", 1.5), n)
	lg.rotation.z = PI * 0.5
	# it's burning
	for k in 4:
		_mi(_soft_ball(Color(1.0, 0.55, 0.15)), Vector3(randf_range(-6, 6), 0.9, 0), null, n, false).scale = Vector3(0.9, 1.4, 0.9)
	var d := _bike_add("log", n, t, 0.0)
	d.len = 0.9
	d.hgt = 0.85

func _bike_crack(t: float, w: float = 2.0 * BIKE_HW + 8.0, center: float = 0.0, erupt: bool = false) -> void:
	var n := Node3D.new()
	bike_world.add_child(n)
	n.position = _bike_pos(center, t, _bike_h(center, t) + 0.04)
	var a := _bike_pos(center, t + 3.0, 0.0)
	n.rotation.y = atan2(a.x - n.position.x, a.z - n.position.z)
	# tilt with the trail's slope so it lies flat on the ground
	n.rotation.x = -atan2(_bike_h(0.0, t + 1.0) - _bike_h(0.0, t - 1.0), 2.0)
	var ln := randf_range(2.8, 3.8)
	# a jagged opening across the trail like the earthquake fissures: zig-zag lips that
	# wander and taper to points at both ends
	var segs := 22
	var us: Array = []
	var fs: Array = []
	var ns: Array = []
	var ph := randf() * TAU
	for i in segs + 1:
		var u: float = float(i) / segs
		var x: float = -w * 0.5 + w * u + (randf_range(-0.25, 0.25) if i > 0 and i < segs else 0.0)
		var e: float = minf(smoothstep(0.0, 0.18, u), smoothstep(0.0, 0.18, 1.0 - u))
		var half: float = ln * 0.5 * maxf(e, 0.05)
		var cz: float = (sin(u * TAU * 1.6 + ph) * 1.1 + randf_range(-0.3, 0.3)) * e
		var zig: float = (0.5 if i % 2 == 0 else -0.5) * e * randf_range(0.6, 1.2)
		us.append(x)
		fs.append(cz - half * randf_range(0.7, 1.25) + zig)
		ns.append(cz + half * randf_range(0.7, 1.25) + zig)
	# black lips, then molten rock: red edges, orange, a yellow-white core
	var bands := [[0.0, 0.17, Color8(10, 8, 7), 0.0], [0.17, 0.31, Color8(150, 24, 8), 1.2],
		[0.31, 0.43, Color8(232, 92, 16), 1.6], [0.43, 0.57, Color8(255, 214, 70), 2.2],
		[0.57, 0.69, Color8(232, 92, 16), 1.6], [0.69, 0.83, Color8(150, 24, 8), 1.2], [0.83, 1.0, Color8(10, 8, 7), 0.0]]
	for band in bands:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_normal(Vector3.UP)
		for i in segs:
			var q: Array = []
			for c in [i, i + 1]:
				var fv: float = fs[c]
				var nv: float = ns[c]
				q.append(Vector3(us[c], 0.0, lerpf(fv, nv, band[0])))
				q.append(Vector3(us[c], 0.0, lerpf(fv, nv, band[1])))
			for tri in [[0, 2, 3], [0, 3, 1], [0, 3, 2], [0, 1, 3]]:
				for jj in tri:
					st.add_vertex(q[jj])
		_mi(st.commit(), Vector3.ZERO, _lava_mat(band[2], band[3]) if band[3] > 0.0 else _mat(band[2], "skin"), n, false)
	# hairline cracks splitting off both lips, glowing red inside a black outline
	var core := SurfaceTool.new()
	core.begin(Mesh.PRIMITIVE_TRIANGLES)
	core.set_normal(Vector3.UP)
	var rim := SurfaceTool.new()
	rim.begin(Mesh.PRIMITIVE_TRIANGLES)
	rim.set_normal(Vector3.UP)
	for b in randi_range(9, 13):
		var c: int = randi_range(2, segs - 2)
		var side := -1.0 if randf() < 0.5 else 1.0
		var p0 := Vector2(us[c], fs[c] if side < 0.0 else ns[c])
		var ang: float = PI * 0.5 * side + randf_range(-0.9, 0.9)
		var w0 := 0.12
		for k in 4:
			ang += randf_range(-0.6, 0.6)
			var p1 := p0 + Vector2(cos(ang) * 1.4, sin(ang)) * randf_range(0.9, 1.8) * (1.0 - k * 0.18)
			var w1 := w0 * 0.6
			var nrm := (p1 - p0).orthogonal().normalized()
			for layer in [[rim, 2.2, 0.03, -0.005], [core, 1.0, 0.0, 0.005]]:
				var sw: float = layer[1]
				var add: float = layer[2]
				var y: float = layer[3]
				var a0 := w0 * sw + add
				var a1 := w1 * sw + add
				var q := [Vector3(p0.x + nrm.x * a0, y, p0.y + nrm.y * a0), Vector3(p0.x - nrm.x * a0, y, p0.y - nrm.y * a0),
					Vector3(p1.x + nrm.x * a1, y, p1.y + nrm.y * a1), Vector3(p1.x - nrm.x * a1, y, p1.y - nrm.y * a1)]
				var stl: SurfaceTool = layer[0]
				for tri in [[0, 2, 3], [0, 3, 1], [0, 3, 2], [0, 1, 3]]:
					for jj in tri:
						stl.add_vertex(q[jj])
			p0 = p1
			w0 = w1
	_mi(rim.commit(), Vector3.ZERO, _mat(Color8(10, 8, 7), "skin"), n, false)
	_mi(core.commit(), Vector3.ZERO, _lava_mat(Color8(130, 26, 8), 1.0), n, false)
	if not lite:
		var gl := OmniLight3D.new()
		gl.light_color = Color(1.0, 0.45, 0.12)
		gl.light_energy = 2.0
		gl.omni_range = 8.0
		gl.position = Vector3(0, 0.6, 0)
		n.add_child(gl)
	var d := _bike_add("crack", n, t, center)
	d.len = ln
	d.hgt = 0.3
	d.w = w
	# an active fissure: every few seconds it glows white-hot and blasts lava into the air
	d["erupt"] = erupt
	if erupt:
		var fnt := Node3D.new()
		n.add_child(fnt)
		var jets: Array = []
		for k in 4:
			var jx: float = -w * 0.35 + w * 0.7 * float(k) / 3.0
			var jet := _mi(_cone(0.9, 1.0, 6), Vector3(jx, 0.5, randf_range(-0.3, 0.3)), _lava_mat(Color8(255, 150, 40), 2.6), fnt, false)
			var jc := _mi(_cone(0.45, 1.0, 6), Vector3(jx, 0.5, 0), _lava_mat(Color8(255, 230, 120), 3.0), fnt, false)
			jets.append([jet, jc, randf_range(5.0, 9.0), jx])
		fnt.visible = false
		d["fnt"] = fnt
		d["jets"] = jets
		d["et"] = randf_range(0.5, 2.0)
		d["phase"] = 0

# a river of lava pouring down the mountainside toward the trail: it creeps downhill segment
# by segment with a bright, smoking front, crusted black at its edges
func _bike_stream(t: float) -> void:
	var side := -1.0 if randf() < 0.5 else 1.0
	# most of them reach the trail and spill across it, like the mudslides in the valley
	var road: bool = randf() < 0.6 and t > 120.0 and t < BIKE_LEN - 60.0
	var off0: float = side * randf_range(110.0, 170.0)
	var off1: float = side * (BIKE_HW + 4.0 if road else randf_range(17.0, 22.0))
	var t1: float = t + randf_range(-15.0, 25.0)
	var nseg := 16
	var pts: Array = []
	var ph := randf() * TAU
	for k in nseg + 1:
		var f := float(k) / nseg
		var o: float = lerpf(off0, off1, pow(f, 0.8))
		var tt: float = lerpf(t + randf_range(-10.0, 10.0) * 0.0, t1, f) + 7.0 * sin(f * 5.0 + ph) * (1.0 - f)
		pts.append(Vector2(o, tt))
	var n := Node3D.new()
	bike_world.add_child(n)
	var segs: Array = []
	var rim_m := _mat(Color8(18, 12, 10), "noise", 0.6)
	var core_m := _lava_mat(Color8(250, 110, 20), 2.4)
	var hot_m := _lava_mat(Color8(255, 220, 80), 3.0)
	for k in nseg:
		var a: Vector2 = pts[k]
		var b: Vector2 = pts[k + 1]
		var dirv: Vector2 = (b - a).normalized()
		var perp := Vector2(-dirv.y, dirv.x)
		var wa: float = lerpf(10.0, 4.5, float(k) / nseg)
		var wb: float = lerpf(10.0, 4.5, float(k + 1) / nseg)
		var seg := Node3D.new()
		n.add_child(seg)
		for layer in [[rim_m, 1.0, 0.25], [core_m, 0.62, 0.32], [hot_m, 0.22, 0.38]]:
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			st.set_normal(Vector3.UP)
			var q: Array = []
			for c in [[a, wa], [b, wb]]:
				var pp: Vector2 = c[0]
				var ww: float = c[1] * layer[1] * 0.5
				for sgn in [-1.0, 1.0]:
					var o2: float = pp.x + perp.x * ww * sgn
					var t2: float = pp.y + perp.y * ww * sgn
					q.append(_bike_pos(o2, t2, _bike_mesh_h(o2, t2) + layer[2] + 0.5))
			for tri in [[0, 2, 3], [0, 3, 1], [0, 3, 2], [0, 1, 3]]:
				for jj in tri:
					st.add_vertex(q[jj])
			_mi(st.commit(), Vector3.ZERO, layer[0], seg, false)
		seg.visible = false
		segs.append(seg)
	# the glowing, smoking front
	var front := Node3D.new()
	n.add_child(front)
	_mi(_soft_ball(Color(1.0, 0.7, 0.2)), Vector3.ZERO, null, front, false).scale = Vector3(7.0, 3.0, 7.0)
	if not lite:
		var smk := CPUParticles3D.new()
		smk.amount = 16
		smk.lifetime = 2.5
		smk.direction = Vector3.UP
		smk.spread = 20.0
		smk.initial_velocity_min = 3.0
		smk.initial_velocity_max = 6.0
		smk.gravity = Vector3(0, 1.0, 0)
		smk.scale_amount_min = 3.0
		smk.scale_amount_max = 6.0
		var sm2 := SphereMesh.new()
		sm2.radius = 0.5
		sm2.height = 1.0
		sm2.radial_segments = 6
		sm2.rings = 3
		sm2.material = _unshaded(Color(0.25, 0.22, 0.21, 0.55))
		smk.mesh = sm2
		front.add_child(smk)
	front.visible = false
	# the tongue that pushes out across the trail, built in the trail's frame at t1
	var tongue: Node3D = null
	var tlen := randf_range(4.0, 5.5)
	if road:
		var anchor := Node3D.new()
		n.add_child(anchor)
		anchor.position = _bike_pos(0.0, t1, _bike_h(0.0, t1) + 0.05)
		var aa := _bike_pos(0.0, t1 + 3.0, 0.0)
		anchor.rotation.y = atan2(aa.x - anchor.position.x, aa.z - anchor.position.z)
		tongue = Node3D.new()
		anchor.add_child(tongue)
		# local +x is world -offset, so the trail's edge on this side is at -off1
		tongue.position = Vector3(-off1, 0, 0)
		_box(Vector3(1.0, 0.4, tlen), Vector3(side * 0.5, 0.12, 0), rim_m, tongue)
		_box(Vector3(1.0, 0.46, tlen * 0.7), Vector3(side * 0.5, 0.16, 0), core_m, tongue)
		_box(Vector3(1.0, 0.5, tlen * 0.3), Vector3(side * 0.5, 0.18, 0), hot_m, tongue)
		tongue.scale.x = 0.01
		tongue.visible = false
	var d := _bike_add("stream", n, t, side * 20.0)
	d["segs"] = segs
	d["pts"] = pts
	d["front"] = front
	d["started"] = false
	d["road"] = road
	d["tongue"] = tongue
	d["t1"] = t1
	d["edge"] = off1
	d["side"] = side
	d["cross"] = 0.0
	d["len"] = tlen

# a first-aid kit hovering over the trail, spinning: ride through it for a heart back
func _bike_kit(t: float) -> void:
	for d in bthings:
		if d.k in ["rock", "log", "crack", "ramp"] and absf(d.t0 - t) < 6.0:
			t = d.t0 + 9.0
	var off := randf_range(-BIKE_HW + 1.5, BIKE_HW - 1.5)
	var n := Node3D.new()
	bike_world.add_child(n)
	n.position = _bike_pos(off, t, _bike_h(off, t) + 1.2)
	_box(Vector3(0.8, 0.8, 0.8), Vector3.ZERO, _mat(Color8(240, 236, 226), "skin", 2.0, 0.6), n)
	_box(Vector3(0.84, 0.2, 0.84), Vector3.ZERO, _mat(Color8(210, 44, 40), "skin", 2.0, 0.6), n)
	_box(Vector3(0.2, 0.84, 0.84), Vector3.ZERO, _mat(Color8(210, 44, 40), "skin", 2.0, 0.6), n)
	_mi(_soft_ball(Color(1.0, 1.0, 0.9, 0.25)), Vector3.ZERO, null, n, false).scale = Vector3.ONE * 1.6
	_bike_add("kit", n, t, off)

func _bike_ramp(t: float) -> void:
	var off := randf_range(-BIKE_HW + 2.5, BIKE_HW - 2.5)
	var ln := 7.0
	var hg := randf_range(1.4, 2.2)
	var w := 3.6
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# a wedge of packed dirt, built in the trail's frame so it follows any curve
	var pts := func(u: float, s: float, top: bool) -> Vector3:
		var tt: float = t + u * ln
		var y: float = _bike_h(off + s * w * 0.5, tt) + (hg * u if top else -0.2)
		return _bike_pos(off + s * w * 0.5, tt, y)
	var segs := 6
	for i in segs:
		var u0 := float(i) / segs
		var u1 := float(i + 1) / segs
		var q := [pts.call(u0, -1.0, true), pts.call(u0, 1.0, true), pts.call(u1, -1.0, true), pts.call(u1, 1.0, true)]
		for tri in [[0, 2, 3], [0, 3, 1], [0, 3, 2], [0, 1, 3]]:
			for j in tri:
				st.add_vertex(q[j])
		for s in [-1.0, 1.0]:
			var sq := [pts.call(u0, s, false), pts.call(u0, s, true), pts.call(u1, s, false), pts.call(u1, s, true)]
			for tri in [[0, 2, 3], [0, 3, 1], [0, 3, 2], [0, 1, 3]]:
				for j in tri:
					st.add_vertex(sq[j])
	var back := [pts.call(1.0, -1.0, false), pts.call(1.0, 1.0, false), pts.call(1.0, -1.0, true), pts.call(1.0, 1.0, true)]
	for tri in [[0, 2, 3], [0, 3, 1], [0, 3, 2], [0, 1, 3]]:
		for j in tri:
			st.add_vertex(back[j])
	st.generate_normals()
	var n := Node3D.new()
	bike_world.add_child(n)
	_mi(st.commit(), Vector3.ZERO, _mat(Color8(160, 120, 80), "dirt", 0.8), n, false)
	var d := _bike_add("ramp", n, t, off)
	d.len = ln
	d.w = w
	d.hgt = hg

func _bike_bomb(ahead_sky: bool = false) -> void:
	var T := randf_range(2.0, 2.6)
	var tt: float = bt + bspeed * T + randf_range(-6.0, 10.0)
	var off: float = clampf(bpx + randf_range(-4.0, 4.0), -BIKE_HW, BIKE_HW) if randf() < 0.6 else randf_range(-BIKE_HW, BIKE_HW)
	var to := _bike_pos(off, tt, _bike_h(off, tt))
	var from := to + Vector3(randf_range(-40.0, 40.0), 140.0, -260.0)
	if ahead_sky:
		# streaking down out of the sky in front of you
		from = to + Vector3(randf_range(-80.0, 80.0), 320.0, 0.0) + (_bike_pos(0.0, tt + 240.0, 0.0) - _bike_pos(0.0, tt, 0.0))
	var g := 30.0
	var n := Node3D.new()
	bike_world.add_child(n)
	n.position = from
	var r := randf_range(1.2, 1.9)
	_mi(_rock_mesh(r), Vector3.ZERO, _lava_mat(Color8(255, 120, 30), 2.4), n, false)
	_mi(_soft_ball(Color(1.0, 0.5, 0.15, 0.35)), Vector3.ZERO, null, n, false).scale = Vector3.ONE * r * 3.0
	if not lite:
		var tr := CPUParticles3D.new()
		tr.amount = 30
		tr.lifetime = 1.0
		tr.local_coords = false
		tr.gravity = Vector3(0, 2, 0)
		tr.initial_velocity_min = 0.0
		tr.initial_velocity_max = 1.0
		tr.scale_amount_min = r * 1.2
		tr.scale_amount_max = r * 2.2
		var tm := SphereMesh.new()
		tm.radius = 0.5
		tm.height = 1.0
		tm.radial_segments = 6
		tm.rings = 3
		tm.material = _unshaded(Color(0.3, 0.26, 0.24, 0.6))
		tr.mesh = tm
		n.add_child(tr)
	# its shadow on the trail, growing as it comes down
	var disc := CylinderMesh.new()
	disc.top_radius = 1.0
	disc.bottom_radius = 1.0
	disc.height = 0.02
	disc.radial_segments = 12
	var mk := MeshInstance3D.new()
	mk.mesh = disc
	mk.material_override = shadow_mat
	bike_world.add_child(mk)
	mk.position = to + Vector3(0, 0.12, 0)
	mk.scale = Vector3(0.3, 1, 0.3)
	var d := _bike_add("bomb", n, tt, off)
	d["vel"] = Vector3((to.x - from.x) / T, (to.y - from.y) / T + 0.5 * g * T, (to.z - from.z) / T)
	d["g"] = g
	d["to"] = to
	d["T"] = T
	d["mk"] = mk
	a_thumps.append([0.0, 0.6, 0.0])

func _bike_things(dt: float) -> void:
	var me := _bike_pos(bpx, bt, bpy)
	var keep: Array = []
	for d in bthings:
		var n: Node3D = d.n
		if not is_instance_valid(n):
			continue
		var gone := false
		var rel_y: float = bpy - _bike_h(bpx, bt)
		match d.k:
			"rock":
				if not d.done and absf(bt - d.t0) < d.w * 0.5 + 0.7 and absf(bpx - d.off) < d.w * 0.5 + 0.35 and rel_y < d.hgt:
					d.done = true
					_bike_crash("You hit a rock.")
			"log":
				if not d.done and absf(bt - d.t0) < 0.9 and rel_y < d.hgt:
					d.done = true
					_bike_crash("A burning tree blocked the trail.")
			"crack":
				var in_w: bool = absf(bpx - d.off) < d.w * 0.5 + 0.4
				if not d.done and absf(bt - d.t0) < d.len * 0.5 and rel_y < 0.25 and in_w:
					d.done = true
					if car_mode:
						# a hard jolt and a lost moment, but the car rides it out
						bspeed *= 0.6
						shake = maxf(shake, 0.9)
						a_thumps.append([0.0, 1.0, 0.0])
						_buzz(150)
						_burst(_bike_pos(bpx, bt, bpy + 0.5), 12, Color8(255, 140, 40))
					else:
						_bike_crash("Your wheel dropped into a lava crack.")
				if d.erupt:
					# idle -> warning glow and spatter -> eruption, over and over
					d.et -= dt
					var fnt: Node3D = d.fnt
					if d.et <= 0.0:
						d.phase = (d.phase + 1) % 3
						d.et = [randf_range(1.2, 2.4), 0.6, 1.1][d.phase]
						if d.phase == 1:
							_burst(n.global_position + Vector3(0, 0.5, 0), 12, Color8(255, 200, 80))
						if d.phase == 2:
							_burst(n.global_position + Vector3(0, 1.0, 0), 30, Color8(255, 140, 40))
							if absf(d.t0 - bt) < 90.0:
								a_thumps.append([0.0, 1.0, 0.0])
								shake = maxf(shake, 0.5)
					fnt.visible = d.phase == 2
					if d.phase == 2:
						for j in d.jets:
							var hh: float = j[2] * (0.75 + 0.25 * sin(bike_t * 14.0 + j[3]))
							(j[0] as Node3D).scale = Vector3(1.0, hh, 1.0)
							(j[0] as Node3D).position.y = hh * 0.5
							(j[1] as Node3D).scale = Vector3(1.0, hh * 0.8, 1.0)
							(j[1] as Node3D).position.y = hh * 0.4
						if absf(bt - d.t0) < d.len * 0.5 + 0.5 and absf(bpx - d.off) < d.w * 0.5 and invuln <= 0.0:
							_bike_crash("A lava fissure erupted right in front of you.")
			"cloud":
				_bike_cloud_update(d, dt)
				if not d.done and d.roll >= 1.0 and absf(bt - d.t0) < 5.5:
					var side: float = d.off
					var front: float = side * CAR_HW - side * d.cover
					var covered: bool = (bpx > front - 0.5) if side > 0.0 else (bpx < front + 0.5)
					if covered:
						d.done = true
						flash = maxf(flash, 0.2)
						hurt = 1.0
						_bike_crash("You drove into an asteroid crater.")
			"boom":
				d.age += dt
				var sz: float = d.size
				var g: float = 1.0 - exp(-d.age * 1.4)
				(d.fb as Node3D).scale = Vector3.ONE * sz * 180.0 * g * (1.0 - clampf((d.age - 2.5) / 2.0, 0.0, 1.0))
				(d.core as Node3D).scale = Vector3.ONE * sz * 110.0 * g * (1.0 - clampf((d.age - 1.5) / 1.5, 0.0, 1.0))
				(d.fb as Node3D).visible = d.age < 4.5
				(d.core as Node3D).visible = d.age < 3.0
				for k in d.col.size():
					var cm: MeshInstance3D = d.col[k]
					cm.position = Vector3(sin(d.age + k) * 10.0, sz * (60.0 + 260.0 * (1.0 - exp(-d.age * 0.5))) * float(k + 1) / d.col.size(), 0)
					cm.scale = Vector3.ONE * sz * (60.0 + 30.0 * k) * clampf(d.age / 1.5, 0.1, 1.0)
				var rr: float = sz * (40.0 + 500.0 * (1.0 - exp(-d.age * 0.8)))
				(d.ring as Node3D).scale = Vector3(rr * 2.0, sz * 30.0, rr * 2.0)
				(d.ring as Node3D).visible = d.age < 6.0
				gone = d.age > 14.0
			"golem", "drop", "gbridge", "gmole":
				_geo_things(dt, d)
			"bfrun", "bfthrow", "bfclub":
				_bf_things(dt, d)
			"kit":
				n.rotation.y += dt * 2.5
				n.position.y = _bike_h(d.off, d.t0) + 1.2 + 0.15 * sin(bike_t * 3.0)
				if absf(bt - d.t0) < 1.2 and absf(bpx - d.off) < 1.4:
					health = min(health + 1, max_hp())
					_buzz(40)
					a_thumps.append([0.0, 0.6, 0.0])
					_say("+1 HEART")
					cap_t = 1.2
					gone = true
			"stream":
				# starts pouring as you come into view of it, and keeps creeping down
				if not d.started and bt > d.t0 - 230.0:
					d.started = true
				if d.started:
					d.age += dt
					var segs: Array = d.segs
					var reach: float = d.age / 0.45
					for k in segs.size():
						(segs[k] as Node3D).visible = reach > float(k)
					var fr: Node3D = d.front
					var kk: int = mini(int(reach), segs.size())
					var pts: Array = d.pts
					var fp: Vector2 = pts[kk]
					if kk < segs.size():
						fp = (pts[kk] as Vector2).lerp(pts[kk + 1], reach - float(kk))
					fr.visible = true
					fr.position = _bike_pos(fp.x, fp.y, _bike_mesh_h(fp.x, fp.y) + 1.0)
					fr.scale = Vector3.ONE * (1.0 + 0.12 * sin(d.age * 6.0))
					# down at the trail: it surges out across it
					if d.road and reach >= float(segs.size()):
						var maxl: float = 2.0 * BIKE_HW + 8.0
						if d.cross <= 0.0:
							if absf(d.t1 - bt) < 160.0 and bike_done <= 0.0:
								_say("LAVA ON THE TRAIL!")
								a_thumps.append([0.0, 1.0, 0.0])
						d.cross = minf(d.cross + 5.5 * dt, maxl)
						var tg: Node3D = d.tongue
						tg.visible = true
						tg.scale.x = maxf(d.cross, 0.01)
						var fo: float = d.edge - d.side * d.cross
						fr.position = _bike_pos(fo, d.t1, _bike_h(fo, d.t1) + 0.6)
						# covered if you're between the edge it came from and its front
						var covered: bool = (bpx > fo - 0.3) if d.side > 0.0 else (bpx < fo + 0.3)
						if not d.done and absf(bt - d.t1) < d.len * 0.5 + 0.5 and covered and bpy - _bike_h(bpx, bt) < 0.3:
							d.done = true
							_bike_crash("Lava poured across the trail in front of you.")
				gone = d.t0 < bt - 80.0 and d.get("t1", 0.0) < bt - 40.0
			"bomb":
				d.age += dt
				var v: Vector3 = d.vel
				v.y -= d.g * dt
				d.vel = v
				n.position += v * dt
				n.rotation += Vector3(2.0, 1.3, 0.7) * dt
				var mk: MeshInstance3D = d.mk
				var f: float = clampf(d.age / d.T, 0.0, 1.0)
				mk.scale = Vector3(0.3 + 2.4 * f, 1, 0.3 + 2.4 * f)
				if d.age >= d.T:
					var to: Vector3 = d.to
					_burst(to + Vector3(0, 1, 0), 24 if lite else 40, Color8(255, 140, 40))
					_burst(to + Vector3(0, 2, 0), 12, Color8(60, 52, 48))
					var near: float = to.distance_to(me)
					shake = max(shake, clampf(1.4 - near / 40.0, 0.2, 1.4))
					a_hits.append([0.0, 3.0])
					a_thumps.append([0.0, 1.3, 0.0])
					_buzz(150)
					if near < 4.5:
						_bike_crash("A lava bomb landed on you.")
					mk.queue_free()
					n.queue_free()
					# it leaves a burning crater you have to steer around
					var pool := Node3D.new()
					bike_world.add_child(pool)
					pool.position = to + Vector3(0, 0.08, 0)
					var lm := _mi(_cyl(1.0, 0.12, 12), Vector3.ZERO, _lava_mat(Color8(255, 150, 40), 2.0), pool, false)
					lm.scale = Vector3(2.0, 1, 2.0)
					var rim := _mi(_cyl(1.0, 0.1, 12), Vector3(0, -0.03, 0), _mat(Color8(14, 10, 9), "skin"), pool, false)
					rim.scale = Vector3(2.6, 1, 2.6)
					var pd := _bike_add("rock", pool, d.t0, d.off)
					pd.w = 4.0
					pd.hgt = 0.4
					pd.done = near < 4.5
					continue
		if not gone and d.k != "bomb" and d.k != "stream" and d.k != "boom":
			gone = d.t0 < bt - 30.0
		if gone:
			n.queue_free()
			if d.has("mk") and is_instance_valid(d.mk):
				d.mk.queue_free()
			if d.has("rock") and is_instance_valid(d.rock):
				d.rock.queue_free()
		else:
			keep.append(d)
	bthings = keep

func _bike_crash(why: String) -> void:
	if invuln > 0.0 or test_god:
		return
	if car_mode:
		_hit(1, why)
		invuln = 2.0
		bspeed *= 0.5
		flash = max(flash, 0.3)
		return
	bspeed *= 0.35 if car_mode else 0.3
	bvy = 0.0 if car_mode else 3.0
	b_air = not car_mode
	flash = max(flash, 0.3)
	_burst(_bike_pos(bpx, bt, bpy + 0.6), 14, Color8(150, 120, 90))
	_hit(1, why)

func _bike_cam(dt: float) -> void:
	var off := Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * 0.04 * shake
	# your eyes, just behind the bars, leaning with the bike
	var head: Vector3 = bike.global_transform * (Vector3(0, 1.3, -0.2) if car_mode else Vector3(0, 1.62 - 0.5 * (bike_duck if geode else 0.0), 0.02 + 0.2 * (bike_duck if geode else 0.0)))
	var bob := Vector3(0, 0.03 * sin(bike_t * 17.0) * (0.0 if b_air else bspeed / BIKE_TOP), 0)
	var k: float = 1.0
	var walk := 0.0
	if bike_from_land:
		# you turn from the eruption, spot the bike, walk up to it and climb on
		k = _smooth(clampf((bike_t - 1.4) / 2.0, 0.0, 1.0))
		walk = _smooth(clampf((bike_t - 0.6) / 1.6, 0.0, 1.0))
	var p := bike.position
	# you first see it side-on from a few steps away (both wheels in view), then walk round to it
	var side_view: Vector3 = bike.global_transform * Vector3(-4.2, 1.5, 0.3)
	var eye := Vector3(p.x - 0.8, p.y + 1.7, p.z - 1.2).lerp(side_view, 1.0 - walk)
	if bike_from_land and walk < 1.0:
		eye.y += 0.06 * sin(bike_t * 9.0) * walk   # footsteps
	cam.position = eye.lerp(head + bob, k) + off
	var ahead: Vector3 = bike.global_transform * (Vector3(0, 0.2, 14.0) if car_mode else Vector3(0, -0.9, 14.0))
	var volc := Vector3(0, 300.0, volc_z)
	var look := volc
	if bike_from_land:
		# from the eruption, down to the bike as you walk up to it, then along the trail
		look = volc.lerp(p + Vector3(0, 0.7, 0), _smooth(clampf((bike_t - 0.2) / 0.8, 0.0, 1.0)))
	cam.look_at(look.lerp(ahead, k), Vector3.UP)
	cam.rotation.z += bike.rotation.z * (0.25 if car_mode else 0.8) * k
	cam.fov = lerp(cam.fov, 80.0 + 8.0 * clampf(bspeed / BIKE_TOP, 0.0, 1.0), minf(1.0, dt * 2.0))

var landed := false
var landed_t := 0.0

# ---------------------------------------------------------------- skydive endings
# the skydive can end three ways, each leading into a different level:
#   volcano  - the peak erupts (the last level, or the run's finale)
#   quake    - an earthquake rips through the valley as you land (leads into the earthquake level)
#   tsunami  - a meteor hits the ocean behind you and a wall of water pours down the valley (into the kayak)
var sky_end := "volcano"
var end_yaw := 0.0
var end_pitch := 0.0
var end_nodes: Array = []
var end_slides: Array = []
var end_cracks: Array = []
var end_wave: Node3D = null
var end_meteor: Node3D = null
var end_splash: MeshInstance3D = null
var end_splash_top: Node3D = null

func _pick_sky_end() -> String:
	if tour >= 0:
		return "volcano"
	var args := _args()
	for f in ["quake", "tsunami"]:
		if "--end" + f in args:
			run_left.erase(f)
			run_left.push_front(f)
			return f
	if not run_left.is_empty():
		var n: String = run_left[0]
		return n if n in ["quake", "tsunami"] else "volcano"
	if surprise:
		return ["volcano", "quake", "tsunami"].pick_random()
	return "volcano"

func _end_node(pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	sky_root.add_child(n)
	end_nodes.append(n)
	return n

func _soft_ball(c: Color) -> SphereMesh:
	var m := SphereMesh.new()
	m.radial_segments = 10
	m.rings = 6
	m.material = _unshaded(c)
	return m

func _end_quake(dt: float, lt: float) -> void:
	var pz := -dist
	if lt > 1.0 and lt - dt <= 1.0:
		_say("RUMBLING...")
		a_thumps.append([0.0, 1.0, 0.0])
	if lt < 2.4:
		shake = max(shake, 0.15 + 0.5 * clamp((lt - 1.0) / 1.4, 0.0, 1.0))
		end_pitch = deg_to_rad(4.0)
	if lt > 2.4 and lt - dt <= 2.4:
		_say("EARTHQUAKE!")
		shake = 2.2
		flash = 0.5
		a_hits.append([0.0, 5.0])
		a_thumps.append([0.0, 2.0, 0.0])
		a_thumps.append([0.4, 1.6, 0.0])
		_buzz(900)
		# landslides: dust pours down both valley walls
		var dust_c := Color(0.5, 0.44, 0.37, 0.9)
		for k in (8 if lite else 14):
			var sgn := -1.0 if k % 2 == 0 else 1.0
			var x := sgn * randf_range(420.0, 700.0)
			var z := pz - randf_range(300.0, 1300.0)
			var n := _end_node(Vector3(x, _valley_h(x, z), z))
			for j in 3:
				_mi(_soft_ball(dust_c.lightened(0.08 * j)), Vector3(randf_range(-0.6, 0.6), j * 0.5, randf_range(-0.6, 0.6)), null, n, false).scale = Vector3.ONE * (1.0 - 0.2 * j)
			n.scale = Vector3.ONE * 5.0
			end_slides.append([n, n.position, randf_range(0.0, 1.2), randf_range(45.0, 90.0)])
		# the ground splits open: one crack across the clearing ahead, one running past you
		var crack_m := _mat(Color8(10, 8, 7), "skin")
		var lava_core := _lava_mat(Color8(255, 170, 40), 2.2)
		var lava_edge := _lava_mat(Color8(200, 50, 12), 1.5)
		var c1 := _end_node(Vector3(0, 0.4, pz - 26.0))
		_jagged_crack(c1, crack_m, lava_edge, lava_core, 16)
		c1.rotation.y = PI * 0.5 + 0.15
		end_cracks.append([c1, 500.0, 9.0, 0.0])
		var c2 := _end_node(Vector3(9.0, 0.4, pz - 140.0))
		_jagged_crack(c2, crack_m, lava_edge, lava_core, 10)
		if not lite:
			for gx in [-30.0, 0.0, 30.0]:
				var gl := OmniLight3D.new()
				gl.light_color = Color(1.0, 0.45, 0.12)
				gl.light_energy = 3.0
				gl.omni_range = 24.0
				gl.position = Vector3(gx, 1.5, pz - 26.0 + gx * 0.15)
				sky_root.add_child(gl)
				end_nodes.append(gl)
		c2.rotation.y = 0.08
		end_cracks.append([c2, 240.0, 5.0, 0.6])
		for k in 12:
			_burst(Vector3(randf_range(-60, 60), 0.5, pz - 26.0 + randf_range(-3, 3)), 10, Color8(120, 100, 80))
	if lt > 2.4:
		var te: float = lt - 2.4
		shake = max(shake - dt * 0.6, 0.6)
		end_pitch = deg_to_rad(-14.0 if te < 2.6 else 12.0)
		if te > 2.0 and te - dt <= 2.0:
			shake = 2.0
			a_thumps.append([0.0, 1.8, 0.0])
			_buzz(400)
		for sl in end_slides:
			var n: Node3D = sl[0]
			var ts: float = max(0.0, te - sl[2])
			var g: float = 1.0 - exp(-ts * 0.6)
			var p0: Vector3 = sl[1]
			var x: float = lerp(p0.x, p0.x * 0.35, g)
			n.position = Vector3(x, _valley_h(x, p0.z) + sl[3] * 0.3, p0.z)
			n.scale = Vector3.ONE * (5.0 + sl[3] * clamp(ts / 2.5, 0.0, 1.0))
		for c in end_cracks:
			var n: Node3D = c[0]
			var k: float = clamp((te - c[3]) / 1.6, 0.0, 1.0)
			n.scale = Vector3(maxf(c[2] * k, 0.01), 1.0, maxf(c[1] * clamp(k * 3.0, 0.0, 1.0), 0.01))
		if lt > 7.2:
			_go_next()

# a crack built from short offset sections in a unit box (x = width, z = length) that the
# caller stretches open: rock walls with a lava edge and a bright molten core
func _jagged_crack(parent: Node3D, rock: Material, edge: Material, core: Material, n: int) -> void:
	var off := 0.0
	for k in n:
		off = clamp(off + randf_range(-0.45, 0.45), -0.7, 0.7)
		var z := -0.5 + (k + 0.5) / float(n)
		var L := 1.0 / n * 1.08
		var wk := randf_range(0.7, 1.3)
		_box(Vector3(wk, 0.4, L), Vector3(off, 0, z), rock, parent)
		_box(Vector3(wk * 0.75, 0.42, L * 0.99), Vector3(off, 0, z), edge, parent)
		_box(Vector3(wk * 0.35, 0.44, L * 0.98), Vector3(off, 0, z), core, parent)

func _end_tsunami(dt: float, lt: float) -> void:
	var pz := -dist
	var impact := Vector3(0, 0, pz + 2600.0)
	impact.y = _valley_h(0, impact.z)
	if end_meteor == null and lt > 0.6:
		end_meteor = _end_node(Vector3(-300, 1400, pz - 1400.0))
		_mi(_soft_ball(Color(1.0, 0.92, 0.7)), Vector3.ZERO, null, end_meteor, false).scale = Vector3.ONE * 60.0
		var tail := CylinderMesh.new()
		tail.bottom_radius = 34.0
		tail.top_radius = 2.0
		tail.height = 900.0
		tail.radial_segments = 8
		tail.rings = 1
		var tl := _mi(tail, Vector3(0, 0, 450.0), _unshaded(Color(1.0, 0.55, 0.15, 0.7)), end_meteor, false)
		tl.rotation.x = PI * 0.5
		_say("LOOK UP!")
		a_hits.append([0.0, 3.0])
		a_thumps.append([0.3, 1.2, 0.0])
	end_pitch = deg_to_rad(28.0 if lt < 1.6 else 6.0)
	if lt > 1.1:
		end_yaw = PI
	if end_meteor != null and lt > 2.6:
		end_meteor.visible = false
	if end_meteor != null and lt <= 2.6:
		var k: float = clamp((lt - 0.6) / 2.0, 0.0, 1.0)
		var a := Vector3(-300, 1400, pz - 1400.0)
		var pos := a.lerp(impact, k)
		end_meteor.look_at_from_position(pos, impact, Vector3.UP)
		end_meteor.visible = k < 1.0
	if lt > 2.6 and lt - dt <= 2.6:
		# the impact: a white column of water and steam on the horizon
		flash = 1.2
		_say("IT HIT THE OCEAN")
		a_thumps.append([0.8, 2.0, 0.0])
		_buzz(300)
		var sp := _end_node(impact)
		var col := CylinderMesh.new()
		col.top_radius = 0.6
		col.bottom_radius = 1.0
		col.height = 1.0
		col.radial_segments = 12
		col.rings = 1
		end_splash = _mi(col, Vector3.ZERO, _unshaded(Color(0.95, 0.97, 1.0, 0.9)), sp, false)
		end_splash_top = Node3D.new()
		sp.add_child(end_splash_top)
		for k in 7:
			_mi(_soft_ball(Color(0.96, 0.97, 1.0, 0.92)), Vector3(randf_range(-160, 160), randf_range(-60, 60), randf_range(-160, 160)), null, end_splash_top, false).scale = Vector3.ONE * randf_range(130.0, 230.0)
		for k in 6:
			_mi(_soft_ball(Color(0.92, 0.95, 0.98, 0.8)), Vector3(randf_range(-150, 150), 0, randf_range(-150, 150)), null, sp, false).scale = Vector3.ONE * randf_range(120.0, 220.0)
	if end_splash != null:
		var ts: float = lt - 2.6
		var hcol: float = 1400.0 * (1.0 - exp(-ts * 0.9))
		end_splash.scale = Vector3(180.0 + 60.0 * ts, maxf(hcol, 1.0), 180.0 + 60.0 * ts)
		end_splash.position.y = hcol * 0.5
		end_splash_top.position.y = hcol
		end_splash_top.scale = Vector3.ONE * (0.4 + 0.6 * clamp(ts / 3.0, 0.0, 1.0))
	if lt > 3.4 and end_wave == null:
		# the wave, pouring down the valley
		var tp: Dictionary = TPAL[style]
		end_wave = _end_node(impact)
		var body := _mat((tp.SEA2 as Color).darkened(0.1), "noise", 0.3)
		var foam := _mat(tp.FOAM)
		_box(Vector3(1700, 200, 120), Vector3(0, 100, 30), body, end_wave)
		var face := _box(Vector3(1700, 120, 8), Vector3(0, 70, -48), body, end_wave)
		face.rotation.x = deg_to_rad(-30.0)
		_box(Vector3(1700, 22, 46), Vector3(0, 206, -26), foam, end_wave)
		for k in (10 if lite else 18):
			var sb := _mi(_soft_ball(Color(0.95, 0.97, 1.0, 0.85)), Vector3(lerp(-800.0, 800.0, k / float(10 if lite else 18)), 220.0, -20.0), null, end_wave, false)
			sb.scale = Vector3.ONE * randf_range(40.0, 75.0)
	if end_wave != null:
		var tw: float = lt - 3.4
		var wz: float = impact.z - 2600.0 * clamp(tw / 6.6, 0.0, 1.0)
		var floor_h: float = _valley_h(0, wz)
		end_wave.position = Vector3(0, floor_h - 30.0, wz)
		end_wave.scale = Vector3(1.0, lerp(0.7, 1.25, clamp(tw / 6.0, 0.0, 1.0)), 1.0)
		var near: float = clamp(1.0 - (wz - pz) / 1200.0, 0.0, 1.0)
		shake = max(shake - dt, 0.2 + 1.6 * near)
		end_pitch = deg_to_rad(6.0 + 26.0 * near)
		if tw > 1.2 and tw - dt <= 1.2:
			_say("TSUNAMI!")
			a_hits.append([0.0, 4.0])
			_buzz(500)
		if tw > 6.4:
			_go_next()
var volc_z := 0.0
var volc_root: Node3D
var volc_summit: Node3D
var volc_blast: Array = []
var volc_fire: Node3D
var volc_steam: Array = []
var volc_flows: Array = []
var volc_ash: Array = []
var volc_jets: Array = []
var erupt_k := 0.0
var volc_cap: Array = []
var volc_burst: Array = []
var volc_shock: MeshInstance3D
var volc_shock_mat: StandardMaterial3D
var volc_bombs: Array = []
var bomb_t := 0.0

func _lava_bomb() -> void:
	var me := Vector3(px, 0.0, -dist)
	var from := Vector3(randf_range(-40, 40), 420.0, volc_z + randf_range(-40, 40))
	# most fall on the mountain and the valley between; about one in four comes down near you
	var k: float = randf_range(0.85, 1.08) if randf() < 0.25 else randf_range(0.15, 0.8)
	var to := from.lerp(me, k) + Vector3(randf_range(-160.0, 160.0) * (1.0 - k * 0.6), 0, randf_range(-40.0, 40.0))
	var off := Vector2(to.x - me.x, to.z - me.z)
	if off.length() < 45.0:
		off = (off.normalized() if off.length() > 0.1 else Vector2(1, 0)) * randf_range(45.0, 70.0)
		to = Vector3(me.x + off.x, 0.0, me.z + off.y)
	var T := randf_range(3.5, 5.0)
	var g := 40.0
	to.y = _bomb_ground(to)
	var vel := Vector3((to.x - from.x) / T, (to.y - from.y) / T + 0.5 * g * T, (to.z - from.z) / T)
	var b := Node3D.new()
	b.position = from
	sky_root.add_child(b)
	var r := randf_range(5.0, 11.0)
	_mi(_rock_mesh(r), Vector3.ZERO, _mat(Color8(255, 120, 30), "noise", 0.3, 3.0), b, false)
	_mi(_rock_mesh(r * 1.4), Vector3.ZERO, _unshaded(Color(1.0, 0.5, 0.15, 0.3)), b, false)
	var tr := CPUParticles3D.new()
	tr.amount = 20 if lite else 40
	tr.lifetime = 1.6
	tr.local_coords = false
	tr.gravity = Vector3(0, 3, 0)
	tr.initial_velocity_min = 0.0
	tr.initial_velocity_max = 1.0
	tr.scale_amount_min = r * 1.2
	tr.scale_amount_max = r * 2.4
	var tm := SphereMesh.new()
	tm.radius = 0.5
	tm.height = 1.0
	tm.radial_segments = 6
	tm.rings = 3
	tm.material = _unshaded(Color(0.16, 0.14, 0.14, 0.65))
	tr.mesh = tm
	b.add_child(tr)
	volc_bombs.append([b, vel, g, r])

func _bomb_ground(p: Vector3) -> float:
	var lx: float = p.x
	var lz: float = p.z - volc_z
	var r: float = Vector2(lx, lz).length()
	var hv: float = _peak_h(r, atan2(lz, lx)) if r < 900.0 else -1000.0
	if r < PEAK_CUT:
		hv = PEAK_RIM
	return maxf(maxf(0.0, _valley_h(p.x, p.z)), hv)

func _update_bombs(dt: float) -> void:
	var keep: Array = []
	for b in volc_bombs:
		var n: Node3D = b[0]
		if not is_instance_valid(n):
			continue
		var v: Vector3 = b[1]
		v.y -= b[2] * dt
		b[1] = v
		n.position += v * dt
		n.rotation += Vector3(2.0, 1.3, 0.7) * dt
		if v.y < 0.0 and n.position.y <= _bomb_ground(n.position):
			var near: float = n.position.distance_to(Vector3(px, chute_alt, -dist))
			_burst(n.position + Vector3(0, 2, 0), 18 if near < 200.0 else 8, Color8(255, 130, 40))
			_burst(n.position + Vector3(0, 3, 0), 10, Color8(60, 52, 48))
			if near < 220.0:
				shake = max(shake, 1.6 - near / 220.0)
				a_thumps.append([0.0, 1.4 - near / 300.0, 0.0])
				_buzz(120)
			# it keeps burning where it lands for a moment
			n.get_child(2).emitting = false
			get_tree().create_timer(1.6).timeout.connect(n.queue_free)
			continue
		keep.append(b)
	volc_bombs = keep
func d_landed() -> bool:
	return landed

# ---------------------------------------------------------------- run order
# after each level's ending the run moves on to the next level: the story order, or
# (Surprise me) a random one of the levels you haven't played yet this run
const LEVEL_ORDER := ["quake", "tsunami", "sky", "bike", "car"]
const LEVEL_SUBS := {"quake": "Valley collapse\nRun. Jump. Duck. Don't stop.", "tsunami": "Tsunami\nPaddle. Dodge. Don't look back.", "sky": "Wingsuit skydive\nGlide. Dodge. Pull the chute.", "bike": "Volcano escape\nRide. Hop. Outrun the lava.", "car": "Final level: the road home\nDrive. Dodge. Choose your way."}
var surprise := false
var order_btn: Button
var run_left: Array = []

func _plan_run(first: String) -> void:
	run_left = []
	if surprise:
		for l in LEVEL_ORDER:
			if l != first:
				run_left.append(l)
		run_left.shuffle()
	else:
		for i in range(LEVEL_ORDER.find(first) + 1, LEVEL_ORDER.size()):
			run_left.append(LEVEL_ORDER[i])
	# the dirt bike always comes straight after the skydive (you land and ride), and the
	# car straight after the bike (you climb in and drive)
	if run_left.has("bike") and (run_left.has("sky") or first == "sky"):
		run_left.erase("bike")
		run_left.insert(run_left.find("sky") + 1 if run_left.has("sky") else 0, "bike")
	if run_left.has("car") and (run_left.has("bike") or first == "bike"):
		run_left.erase("car")
		run_left.insert(run_left.find("bike") + 1 if run_left.has("bike") else 0, "car")

func _go_next() -> void:
	if run_left.is_empty():
		_end(true, "")
		return
	var nxt: String = run_left.pop_front()
	flash = 1.0
	canopy.visible = false
	plane.visible = false
	_reset_volcano()
	match nxt:
		"tsunami":
			cam.rotation = Vector3.ZERO
			cam.fov = 80.0
			_begin_tsunami()
		"sky":
			_begin_sky(true)
		"quake":
			_begin_quake()
		"bike":
			_begin_bike(false)
		"car":
			_begin_car()

func _begin_quake() -> void:
	retry_level = "quake"
	_reset_run(true)
	health = max(health, 1)
	_set_level("quake")
	cam.rotation = Vector3.ZERO
	cam.fov = 80.0
	state = "play"
	_say("EARTHQUAKE")
	shake = 1.0
	a_thumps.append([0.0, 1.4, 0.0])

# ---------------------------------------------------------------- menu preview
# the level picked in the menu plays in the background: a slow, hazard-free run through it
var preview_dirty := true
const PREVIEW_SKY_D := 1500.0

func _menu_preview() -> void:
	preview_dirty = false
	# leaving a bike/car preview: put the bike, cockpit and headlights away first
	if bike_on:
		_bike_teardown()
	_reset_run(false)
	invuln = 1e9
	next_z = -1e9
	if crash_on and crash_smoke != null and is_instance_valid(crash_smoke):
		crash_smoke.queue_free()
	crash_on = false
	_set_level("sky" if retry_level in ["bike", "car"] else retry_level)
	if retry_level in ["bike", "car"]:
		_reset_volcano()
		if bike_world == null:
			_build_bike_world()
		landed_t = 0.0
		_bike_setup(0.0)
		bt = 40.0
		bspeed = 12.0
		bike_t = 5.0
		bike_from_land = false
		blava_t = -1e6
		if retry_level == "car":
			# the drive home: in the driver's seat, headlights on, out on the road past the trail
			car_mode = true
			bt = BIKE_LEN + 80.0
			bspeed = 16.0
			bike.visible = false
			bbuddy.visible = false
			blava.visible = false
			bike_fp.visible = false
			bike_rider.visible = false
			cockpit.visible = true
			for a in hands:
				a.visible = true
			_hold_hands(wheel, Vector3(-0.15, 0.1, 0.02), Vector3(0.15, 0.1, 0.02), Vector3(-60, 0, 0))
			_car_lights(true)
		_bike_place()
		bcam_pos = _bike_pos(0.0, bt - 6.0, 3.0)
	elif level == "sky":
		_reset_volcano()
		dist = PREVIEW_SKY_D
		cloud_z = -dist + 40.0
		ly = 0.0
		vly = 0.0
		streak_t = 0.0
		cam.rotation = Vector3.ZERO
	elif level == "tsunami":
		next_tree_z = 40.0
		_fill_scenery()

func _update_menu_preview(dt: float) -> void:
	if preview_dirty:
		_menu_preview()
	var tt := Time.get_ticks_msec() * 0.001
	if bike_on:
		var bv: float = 16.0 if car_mode else 12.0
		bike_t += dt
		bt += bv * dt
		bpx = sin(tt * 0.4) * (2.5 if car_mode else 4.0)
		bvx = cos(tt * 0.4) * 1.6
		bpy = _bike_h(bpx, bt)
		_bike_place()
		bspeed = bv
		if not car_mode:
			_bike_buddy(dt)
		for wh in bike_wheels:
			wh.rotation.x += bv * dt / 0.36
		if bt > (J_T - 60.0 if car_mode else BIKE_LEN - 100.0):
			preview_dirty = true
		return
	if level == "sky":
		dist += SKY_FWD * 0.8 * dt
		px = sin(tt * 0.25) * 6.0
		vx = cos(tt * 0.25) * 1.5
		var pz := -dist
		while cloud_z > pz - 300.0:
			_sky_cloud(cloud_z)
			cloud_z -= randf_range(60.0, 140.0)
		streak_t -= dt
		if streak_t <= 0.0:
			streak_t = randf_range(0.5, 1.2)
			var sp := Vector3(px + randf_range(-700.0, 700.0), sky_alt() + randf_range(250.0, 600.0), pz - randf_range(300.0, 1200.0))
			var sd := Vector3(randf_range(-0.5, 0.5), -0.75, randf_range(-0.2, 0.35)).normalized()
			_sky_streak(sp, sd * randf_range(180.0, 260.0), randf_range(2.0, 3.2))
		_update_sky_things(dt, pz)
		var p: float = clamp((SKY_ALT0 - sky_path(dist)) / (SKY_ALT0 - SKY_CHUTE), 0.0, 1.0)
		volc_root.scale = Vector3.ONE * lerp(0.4, 1.0, pow(p, 1.5))
		if sky_path(dist) < SKY_CHUTE + 120.0:
			preview_dirty = true
		return
	var spd: float = 4.0 if level == "tsunami" else 3.0
	dist += spd * dt
	run_ph += dt * spd * (0.62 if level == "quake" else 1.2)
	_fill_scenery()
	_update_things(dt)
	shake = max(shake - dt * 2.0, 0.0)
	if dist > LEVEL_LEN * 0.4:
		preview_dirty = true

# ---------------------------------------------------------------- tour
func _start_tour() -> void:
	tour_prev_retry = retry_level
	tour = -1
	menu_box.visible = false
	_tour_next()

# a fixed set piece: empty level, camera on the centre line, optional slow dolly forward
func _tour_scene(title: String, lvl: String, start_dist: float, speed: float) -> void:
	_reset_run(false)
	dist = start_dist
	next_tree_z = -dist + (40.0 if lvl == "tsunami" else 0.0)
	next_z = -dist - 10000.0
	_set_level(lvl)
	px = 0.0
	invuln = 1e9
	state = "shot"
	tour_t = 0.0
	tour_speed = speed
	_say(title)

func _tour_next() -> void:
	tour += 1
	match tour:
		0:
			_reset_run(false)
			_set_level("quake")
			invuln = 1e9
			_begin_cine()
		1:
			_tour_scene("FALLEN REDWOODS", "quake", 0.0, 2.0)
			var lg := _node(Vector3(0, 0, -13.0))
			_fallen_redwood(lg, Vector3(9.4, 0.75, 0.0), Vector3(-13.0, 0.55, 0.8), 0.95)
			var bm := _node(Vector3(0, 0, -24.0))
			_fallen_redwood(bm, Vector3(-9.4, 1.1, 0.0), Vector3(9.8, 2.9, 0.5), 0.8, false)
			var rubble := _mi(_rock_mesh(1.2), Vector3(9.4, 0.6, 0), _mat(ROCK, "noise", 1.2), bm)
			rubble.scale = Vector3(1.4, 0.8, 1.6)
			_add_thing("scenery", lg, 0, -13.0, 0)
			_add_thing("scenery", bm, 0, -24.0, 0)
		2:
			_tour_scene("MUDSLIDE", "quake", 0.0, 0.0)
			_spawn_mudslide()
			things[things.size() - 1].n.position.z = -26.0
			things[things.size() - 1].z = -26.0
		3:
			_tour_scene("THE CLIFF", "quake", LEVEL_LEN - 36.0, 11.0)
		4:
			_tour_scene("LIGHTNING", "tsunami", 0.0, 0.0)
			_spawn_boat(-14.0)
			_spawn_whirl(-9.0)
		5:
			_tour_scene("THE RESCUE", "tsunami", LEVEL_LEN - 3.0, 9.0)
		# the rest of the game: each scene plays the real sequence with you unhurtable and the
		# steering done for you, and moves on by itself after a while (or on SKIP)
		6:
			_tour_clean()
			_begin_sky(false)
			_say("THE SKYDIVE")
		7:
			_tour_clean()
			_tour_sky_play()
			_open_rift()
			rift_z = -dist - 420.0
			rift.position = Vector3(rift_x, _sky_y(rift_z, rift_h), rift_z)
			test_autorift = true
			_say("SECRET: A RIP IN SPACE-TIME")
		8:
			_tour_clean()
			_tour_sky_play()
			_enter_rift()
			jt = 0.59
			_update_riftfall(0.02)
			dist = 300.0
			next_z = -dist - 60.0
			_say("SECRET: DEEP SPACE")
		9:
			_tour_clean()
			_tour_sky_play()
			_enter_rift()
			jt = 0.59
			_update_riftfall(0.02)
			state = "play"
			black_rect.color = Color(0, 0, 0, 0)
			dist = BH_GRAB_AT + 150.0
			next_z = -dist - 1e6
			_say("SECRET: THE BLACK HOLE")
		10:
			_tour_clean()
			_begin_bike(false)
			_say("VOLCANO ESCAPE")
		11:
			_tour_clean()
			tour_force = "geode"
			_begin_bike(false)
			test_autorift = true
			_say("SECRET: THE GEODE")
		12:
			_tour_clean()
			tour_force = "bigfoot"
			_begin_car()
			test_autorift = true
			_say("THE ROAD HOME")
		13:
			_tour_clean()
			_begin_car()
			for k in SECRETS:
				found[k] = true
			_start_rainbow()
		_:
			tour = -1
			_tour_clean()
			retry_level = tour_prev_retry
			_reset_run(false)
			_set_level("quake")
			_show_menu("JUST SURVIVE", "That's the tour.", "RUN")

# between tour scenes: put away whatever the last one left out
func _tour_clean() -> void:
	_rb_rl_clear()
	tour_clock = 0.0
	tour_force = ""
	test_autorift = _dev_ok() and "--autorift" in _args()
	test_god = tour >= 6 or ((_dev_ok() and "--god" in _args() or bool(Engine.get_meta("dev_god", false))))
	_rift_remove()
	_space_teardown()
	_return_teardown()
	_bike_teardown()
	if rb_world != null:
		rb_world.visible = false
		for sk in rb_streaks:
			if is_instance_valid(sk[0]):
				(sk[0] as Node3D).queue_free()
		rb_streaks.clear()
	found = {}
	black_rect.color = Color(0, 0, 0, 0)
	cam.fov = 80.0
	_plan_run("quake")

# straight into the skydive's glide, past the seaplane intro
func _tour_sky_play() -> void:
	_begin_sky(false)
	jt = 5.99
	_update_skyintro(0.02)
	crash_on = false
	plane.visible = false
	if crash_smoke != null and is_instance_valid(crash_smoke):
		crash_smoke.queue_free()
		crash_smoke = null
	state = "play"
	dist = 400.0
	next_z = -dist - 60.0
	cloud_z = -dist

# how long each of the later scenes runs before the tour moves on by itself
const TOUR_LEN := {6: 16.0, 7: 16.0, 8: 14.0, 9: 30.0, 10: 16.0, 11: 22.0, 12: 34.0, 13: 70.0}
var tour_clock := 0.0
var tour_force := ""            # "geode" / "bigfoot": make that secret appear right away

func _update_tour(dt: float) -> void:
	tour_t += dt
	if tour_speed > 0.0:
		dist += tour_speed * dt
		run_ph += dt * tour_speed * 0.62
	_fill_scenery()
	_update_things(dt)
	shake = max(shake - dt * 2.0, 0.0)
	if tour == 3 and dist >= LEVEL_LEN:
		_start_jump()
		return
	if tour == 5 and dist >= LEVEL_LEN:
		_start_rescue()
		return
	if tour == 4:
		for t0 in [0.6, 2.8]:
			if tour_t >= t0 and tour_t - dt < t0:
				_spawn_strike()
	var lens := {1: 7.0, 2: 7.5, 4: 5.5}
	if lens.has(tour) and tour_t > lens[tour]:
		_tour_next()

# ---------------------------------------------------------------- audio
func _build_audio() -> void:
	music = preload("res://music.gd").new()
	add_child(music)
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = SR
	gen.buffer_length = 0.12
	audio = AudioStreamPlayer.new()
	audio.stream = gen
	audio.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(audio)
	audio.play()
	playback = audio.get_stream_playback()
	# brown noise, its 120 Hz low-pass (rumble) and a 380-1500 Hz band-pass (breath),
	# generated once so the per-sample loop is table reads instead of filter chains
	tab_rum.resize(TAB_N)
	tab_breath.resize(TAB_N)
	tab_brown.resize(TAB_N)
	var k_rum := 1.0 - exp(-TAU * 120.0 / SR)
	var k_hi := 1.0 - exp(-TAU * 1100.0 / SR)
	var k_lo := 1.0 - exp(-TAU * 300.0 / SR)
	var br := 0.0
	var ru := 0.0
	var l1 := 0.0
	var l2 := 0.0
	for i in TAB_N:
		var w := randf() * 2.0 - 1.0
		br = (br + 0.02 * w) / 1.02
		ru += (br * 3.5 - ru) * k_rum
		l1 += (w - l1) * k_hi
		l2 += (w - l2) * k_lo
		tab_brown[i] = br
		tab_rum[i] = ru
		tab_breath[i] = l1 - l2

# the stage whose music should play: none in menus and the animation tour
func _music_stage() -> String:
	if not _in_run() or tour >= 0:
		return ""
	return cur_lvl if cur_lvl != "" else retry_level

# how far through the stage you are, 0..1: this (or how close the danger is) brings the stems in
func _music_progress() -> float:
	if retry_level == "car" and not car_mode:
		return 0.0     # still climbing into the car: progress reads as the end of the bike ride
	return _run_progress()

# targets follow danger (collapse close behind), exertion (low stamina) and tremors;
# the sample loop mixes brown-noise rumble, band-passed breathing, lub-dub heartbeat, steps
func _update_audio(dt: float) -> void:
	var playing := state == "play"
	var danger: float = 1.0 - clamp((chase - 2.0) / 18.0, 0.0, 1.0) if playing else 0.0
	if playing:
		run_time += dt
	var effort: float = clamp(run_time / 75.0, 0.0, 1.0)
	var exert: float = clamp(effort * 0.6 + (1.0 - stamina) * 0.3 + danger * 0.35 + tr_env * 0.1, 0.0, 1.0) if playing else 0.0
	var climax := 0.2 if climaxed and playing else 0.0
	var rum := 0.1
	if playing or state == "intro" or state == "jump":
		rum = (0.5 if level == "tsunami" else 0.2) + 0.6 * tr_env * tr_mag + 0.35 * danger + climax
		if level == "sky":
			rum = 0.45 + 0.3 * clamp(-vly / 8.0, 0.0, 1.0)
	elif state == "chute":
		rum = 0.4 * max(0.0, 1.0 - chute_t)
	elif state == "cine" or state == "shot":
		rum = (0.32 if state == "cine" and jt < 7.0 else 0.15) + 0.7 * tr_env * tr_mag
	elif state == "rescue":
		rum = 0.3 + (0.55 if jt > 10.5 else 0.25 * clamp(1.0 - absf(jt - 1.3), 0.0, 1.0))
	a_rum_gain = lerp(a_rum_gain, rum, min(1.0, dt * 6.0))
	a_breath_rate = 0.55 + 1.5 * exert
	a_breath_gain = lerp(a_breath_gain, (0.14 + 0.5 * exert) if playing else 0.0, min(1.0, dt * 4.0))
	if playing or (state == "cine" and jt > 6.0):
		hb_t -= dt
		if hb_t <= 0.0:
			var bpm: float = 66.0 + 84.0 * danger + 30.0 * (1.0 - stamina) + (20.0 if health == 1 else 0.0)
			hb_t = 60.0 / bpm
			var v: float = 0.6 + 0.6 * danger + (0.3 if health == 1 else 0.0)
			a_thumps.append([0.0, v, 0.0])
			a_thumps.append([-0.17, v * 0.65, 0.0])
			beat = 1.0
			if danger > 0.5 or health == 1:
				_buzz(35, 0.6)
	beat = max(0.0, beat - dt * 4.0)

	var n := playback.get_frames_available()
	if n <= 0:
		return
	var buf := PackedVector2Array()
	buf.resize(n)
	var dts := 1.0 / SR
	# breathing envelope changes slowly, so it is stepped once per chunk (~1/60 s)
	a_breath_ph += a_breath_rate * dts * n
	var sp := sin(a_breath_ph * TAU)
	var breath := pow(absf(sp), 2.6) * (1.0 if sp > 0.0 else 0.55) * a_breath_gain
	if level == "tsunami" and state != "menu":
		breath += 0.07   # rain hiss
	var rum_g := a_rum_gain * 3.0
	var hit_dec := exp(-30.0 / SR)
	for i in n:
		tab_i += 1
		if tab_i >= TAB_N:
			tab_i = 0
		var v := tab_rum[tab_i] * rum_g + tab_breath[tab_i] * breath
		# heartbeat thumps: pitch drops 115 -> 55 Hz, with a harmonic so phone speakers carry it
		for th in a_thumps:
			th[0] += dts
			var t: float = th[0]
			if t < 0.0:
				continue
			var f := 55.0 + 60.0 * exp(-t * 25.0)
			th[2] += f * dts
			var e := t / 0.015 if t < 0.015 else exp(-(t - 0.015) * 14.0)
			var ph: float = th[2] * TAU
			v += (sin(ph) + 0.4 * sin(ph * 2.0)) * e * th[1]
		# footsteps and impacts: short low noise bursts with a multiplicative decay
		for h in a_hits:
			h[0] += dts
			h[1] *= hit_dec
			v += tab_brown[tab_i] * 4.0 * h[1]
		v = v / (1.0 + absf(v)) * 0.9
		buf[i] = Vector2(v, v)
	playback.push_buffer(buf)
	a_thumps = a_thumps.filter(func(th): return th[0] < 0.4)
	a_hits = a_hits.filter(func(h): return h[0] < 0.25)

# ---------------------------------------------------------------- ui
# icons drawn in code: the browser build has no font with these symbols
func _heart_tex() -> ImageTexture:
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var fx := (x + 0.5) / n * 3.0 - 1.5
			var fy := 1.4 - (y + 0.5) / n * 3.0
			var q := fx * fx + fy * fy - 1.0
			var inside := q * q * q - fx * fx * fy * fy * fy <= 0.0
			img.set_pixel(x, y, Color(1, 1, 1, 1.0 if inside else 0.0))
	return ImageTexture.create_from_image(img)

# Fit ui_root to the part of the screen the controls can safely use, on any screen size or
# shape: phones with notches and rounded corners, foldables changing size mid-run, desktop and
# browser windows. Runs at start and whenever the window changes size.
func _layout_ui() -> void:
	if ui_root == null:
		return
	var vp := get_viewport()
	var safe := vp.get_visible_rect()     # canvas units (the stretched 1080x1920 design space)
	if OS.get_name() in ["iOS", "Android"]:
		# the OS reports the safe area in screen pixels; convert it to canvas units
		var sa := Rect2(DisplayServer.get_display_safe_area())
		sa.position -= Vector2(DisplayServer.window_get_position())
		var win := Rect2(Vector2.ZERO, Vector2(DisplayServer.window_get_size()))
		sa = sa.intersection(win)
		if sa.has_area():
			var to_canvas := vp.get_final_transform().affine_inverse()
			var s_rect := (to_canvas * sa).intersection(safe)
			if s_rect.has_area():
				safe = s_rect
	_fit_ui(safe)
	_fit_title()

# Place ui_root over `safe` (canvas units).
func _fit_ui(safe: Rect2) -> void:
	# shrink everything evenly when the safe area is smaller than the layout was designed for,
	# so no button ever ends up off screen or overlapping another
	var k := minf(1.0, minf(safe.size.x / UI_DESIGN.x, safe.size.y / UI_DESIGN.y))
	ui_root.position = safe.position
	ui_root.scale = Vector2(k, k)
	ui_root.size = safe.size / k
	if ov_root != null:
		var w := minf(ui_root.size.x, OV_MAX_W)
		ov_root.scale = ui_root.scale
		ov_root.size = Vector2(w, ui_root.size.y)
		ov_root.position = ui_root.position + Vector2((ui_root.size.x - w) * 0.5 * k, 0.0)

func _arrow_tex(dir: Vector2) -> ImageTexture:
	var n := 112
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var p := Vector2((x + 0.5) / n - 0.5, (y + 0.5) / n - 0.5)
			var along := p.dot(dir)          # toward the tip
			var across := absf(p.dot(Vector2(-dir.y, dir.x)))
			var inside := along <= 0.36 and along >= -0.3 and across <= (0.36 - along) * 0.55
			img.set_pixel(x, y, Color(1, 1, 1, 1.0 if inside else 0.0))
	return ImageTexture.create_from_image(img)

func _style(c: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(60)
	s.set_border_width_all(3)
	s.border_color = Color(1.0, 0.92, 0.78, 0.32)
	return s

func _btn(text: String, ax: float, ay: float, ox: float, oy: float, w: float, h: float) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", 56)
	b.add_theme_color_override("font_color", Color(1.0, 0.94, 0.84, 0.9))
	b.add_theme_color_override("font_pressed_color", Color(1.0, 0.94, 0.84, 1.0))
	b.add_theme_color_override("font_hover_color", Color(1.0, 0.94, 0.84, 0.9))
	b.add_theme_stylebox_override("normal", _style(Color(0.08, 0.055, 0.04, 0.34)))
	b.add_theme_stylebox_override("pressed", _style(Color(0.91, 0.47, 0.18, 0.5)))
	b.add_theme_stylebox_override("hover", _style(Color(0.08, 0.055, 0.04, 0.34)))
	b.anchor_left = ax
	b.anchor_right = ax
	b.anchor_top = ay
	b.anchor_bottom = ay
	b.offset_left = ox
	b.offset_top = oy
	b.offset_right = ox + w
	b.offset_bottom = oy + h
	b.focus_mode = Control.FOCUS_NONE
	return b

func _build_ui() -> void:
	var cl := CanvasLayer.new()
	add_child(cl)
	# full-screen effects (vignette, flashes, fades) cover the whole screen, edges included
	var full := Control.new()
	full.set_anchors_preset(Control.PRESET_FULL_RECT)
	full.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cl.add_child(full)
	ui_root = Control.new()
	ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	full.add_child(ui_root)
	var root := ui_root
	get_viewport().size_changed.connect(_layout_ui, CONNECT_DEFERRED)
	_layout_ui()

	# stamina vignette (the only "HUD")
	var vig := ColorRect.new()
	vig.set_anchors_preset(Control.PRESET_FULL_RECT)
	vig.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = """shader_type canvas_item;
uniform float amount = 0.0;
uniform float red = 0.0;
void fragment() {
	vec2 uv = UV - 0.5;
	float d = length(uv) * 1.5;
	float a = smoothstep(0.3, 1.0, d) * (0.3 + amount * 0.7);
	float r = smoothstep(0.42, 1.05, d) * red;
	COLOR = vec4(mix(vec3(0.05, 0.03, 0.015), vec3(0.8, 0.04, 0.02), r / (a + r + 0.0001)), clamp(a + r, 0.0, 0.8));
}"""
	vignette_mat = ShaderMaterial.new()
	vignette_mat.shader = sh
	vig.material = vignette_mat
	full.add_child(vig)
	flash_rect = ColorRect.new()
	flash_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flash_rect.color = Color(1, 1, 1, 0)
	full.add_child(flash_rect)
	black_rect = ColorRect.new()
	black_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	black_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	black_rect.color = Color(0, 0, 0, 0)
	full.add_child(black_rect)
	cap_label = Label.new()
	cap_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	cap_label.offset_top = -560
	# long captions wrap onto two lines instead of running off the screen
	cap_label.offset_left = 40
	cap_label.offset_right = -40
	cap_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cap_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cap_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_ts(cap_label, 92)
	cap_label.add_theme_color_override("font_color", Color8(246, 233, 210))
	cap_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	cap_label.add_theme_constant_override("shadow_offset_y", 4)
	cap_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cap_label.modulate.a = 0.0
	root.add_child(cap_label)

	hp_box = Control.new()
	hp_box.position = Vector2(30, 24)
	hp_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(hp_box)
	var heart := _heart_tex()
	for i in MAX_HEALTH:
		var glow := TextureRect.new()
		glow.texture = heart
		glow.size = Vector2(88, 88)
		glow.position = Vector2(i * 64 - 16, -16)
		glow.modulate = Color(1.0, 0.12, 0.05, 0.5)
		hp_box.add_child(glow)
		var h := TextureRect.new()
		h.texture = heart
		h.size = Vector2(56, 56)
		h.position = Vector2(i * 64, 0)
		h.modulate = Color(0.94, 0.35, 0.24)
		hp_box.add_child(h)
		hearts.append([glow, h])
	_build_progress(root)

	# FPS readout at the top centre (top-right is the SKIP button), for checking phone
	# performance in test builds
	if true:
		fps_label = Label.new()
		fps_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
		fps_label.offset_left = -200
		fps_label.offset_right = 200
		fps_label.offset_top = 150
		fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		fps_label.add_theme_font_size_override("font_size", 36)
		fps_label.add_theme_color_override("font_color", Color(0.6, 1.0, 0.6, 0.9))
		fps_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
		fps_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(fps_label)

	# movement buttons
	var bl := _btn("", 0, 1, 24, -280, 290, 250)
	var br := _btn("", 0, 1, 330, -280, 290, 250)
	var bu := _btn("", 1, 1, -424, -730, 400, 360)
	var bd := _btn("", 1, 1, -424, -360, 400, 330)
	var dirs := [Vector2(-1, 0), Vector2(1, 0), Vector2(0, -1), Vector2(0, 1)]
	for i in 4:
		var b: Button = [bl, br, bu, bd][i]
		b.icon = _arrow_tex(dirs[i])
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.add_theme_color_override("icon_normal_color", Color(1.0, 0.94, 0.84, 0.9))
		b.add_theme_color_override("icon_pressed_color", Color(1.0, 0.94, 0.84, 1.0))
		b.add_theme_color_override("icon_hover_color", Color(1.0, 0.94, 0.84, 0.9))
		_hud_style(b)
		root.add_child(b)
		move_btns.append(b)
	bl.button_down.connect(func(): held["l"] = true)
	bl.button_up.connect(func(): held["l"] = false)
	br.button_down.connect(func(): held["r"] = true)
	br.button_up.connect(func(): held["r"] = false)
	bd.button_down.connect(func(): held["d"] = true)
	bd.button_up.connect(func(): held["d"] = false)
	bu.button_down.connect(_jump)
	bu.button_down.connect(func(): held["u"] = true)
	bu.button_up.connect(func(): held["u"] = false)

	# look buttons: a small row just above jump, within reach of the same thumb
	# (placed by _layout_move_btns, which mirrors it for left-handed play)
	var lrow := HBoxContainer.new()
	lrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lrow.add_theme_constant_override("separation", 12)
	lrow.visible = false
	look_row = lrow
	root.add_child(look_row)
	# back to the main menu from anywhere in a run
	home_btn = _btn("II", 1, 0, -200, 40, 170, 80)
	home_btn.add_theme_font_size_override("font_size", 40)
	home_btn.visible = false
	home_btn.pressed.connect(_pause)
	root.add_child(home_btn)
	skip_btn = _btn("SKIP", 1, 0, -260, 40, 220, 100)
	skip_btn.add_theme_font_size_override("font_size", 36)
	skip_btn.visible = false
	skip_btn.pressed.connect(func():
		if state == "cine":
			_finish_cine()
		elif state == "rescue":
			_finish_rescue()
		elif state == "skyintro":
			jt = 5.99
		elif tour >= 0:
			_tour_next())
	root.add_child(skip_btn)
	var ll := _btn("", 0, 0, 0, 0, 0, 0)
	var lb := _btn("BEHIND", 0, 0, 0, 0, 0, 0)
	var lr := _btn("", 0, 0, 0, 0, 0, 0)
	ll.icon = _arrow_tex(Vector2(-1, 0))
	lr.icon = _arrow_tex(Vector2(1, 0))
	for b in [ll, lb, lr]:
		b.add_theme_font_size_override("font_size", 32)
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.expand_icon = b != lb
		b.custom_minimum_size = Vector2(110 if b != lb else 170, 110)
		b.add_theme_color_override("icon_normal_color", Color(1.0, 0.94, 0.84, 0.9))
		b.add_theme_color_override("icon_pressed_color", Color(1.0, 0.94, 0.84, 1.0))
		b.add_theme_color_override("icon_hover_color", Color(1.0, 0.94, 0.84, 0.9))
		_hud_style(b)
		look_row.add_child(b)
	look_side = [ll, lr]
	ll.button_down.connect(func(): look_dir = -1)
	ll.button_up.connect(func(): look_dir = 0)
	lb.button_down.connect(func(): look_dir = 2)
	lb.button_up.connect(func(): look_dir = 0)
	lr.button_down.connect(func(): look_dir = 1)
	lr.button_up.connect(func(): look_dir = 0)

	# menu
	menu_box = Control.new()
	menu_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	# reach past the safe area (and any scaling) to the real screen edges
	dim.offset_left = -4000
	dim.offset_top = -4000
	dim.offset_right = 4000
	dim.offset_bottom = 4000
	dim.color = Color(0.04, 0.027, 0.02, 0.3)
	menu_box.add_child(dim)
	title_label = Label.new()
	title_label.set_anchors_preset(Control.PRESET_HCENTER_WIDE)
	title_label.offset_top = -720
	title_label.offset_bottom = -500
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title_label.add_theme_font_size_override("font_size", 130)
	title_label.add_theme_color_override("font_color", Color8(246, 233, 210))
	title_label.add_theme_color_override("font_outline_color", Color8(20, 12, 6))
	title_label.add_theme_constant_override("outline_size", 22)
	menu_box.add_child(title_label)
	sub_label = Label.new()
	sub_label.set_anchors_preset(Control.PRESET_HCENTER_WIDE)
	sub_label.offset_top = -490
	sub_label.offset_bottom = -330
	sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_ts(sub_label, 48)
	sub_label.add_theme_color_override("font_color", Color8(240, 222, 196))
	sub_label.add_theme_color_override("font_outline_color", Color8(20, 12, 6))
	sub_label.add_theme_constant_override("outline_size", 14)
	menu_box.add_child(sub_label)
	play_btn = _btn("RUN", 0.5, 0.5, -260, 130, 520, 190)
	play_btn.add_theme_font_size_override("font_size", 80)
	var go := StyleBoxFlat.new()
	go.bg_color = Color8(232, 120, 46)
	go.set_corner_radius_all(14)
	play_btn.add_theme_stylebox_override("normal", go)
	play_btn.add_theme_stylebox_override("hover", go)
	play_btn.add_theme_stylebox_override("pressed", go)
	play_btn.add_theme_color_override("font_color", Color8(22, 12, 5))
	play_btn.add_theme_color_override("font_hover_color", Color8(22, 12, 5))
	play_btn.add_theme_color_override("font_pressed_color", Color8(22, 12, 5))
	play_btn.pressed.connect(_on_run)
	menu_box.add_child(play_btn)
	# level and difficulty pickers: < value >, tap the value to step forward too
	level_btn = _picker(menu_box, 360, func(d: int): _cycle_level(d))
	# your record on the level picked, just under it
	level_info = Label.new()
	level_info.anchor_left = 0.5
	level_info.anchor_right = 0.5
	level_info.anchor_top = 0.5
	level_info.anchor_bottom = 0.5
	level_info.offset_left = -300
	level_info.offset_right = 300
	level_info.offset_top = 478
	level_info.offset_bottom = 528
	level_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	level_info.add_theme_color_override("font_color", Color8(250, 190, 120))
	level_info.add_theme_color_override("font_outline_color", Color8(20, 12, 6))
	level_info.add_theme_constant_override("outline_size", 8)
	level_info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ts(level_info, 32)
	menu_box.add_child(level_info)
	diff_btn = _picker(menu_box, 548, func(d: int):
		difficulty = posmod(difficulty + d, DIFF_NAMES.size())
		_save_settings()
		_update_level_btn())
	# settings: a gear in the top-right corner, where players look for it
	settings_btn = _btn("", 1, 0, -150, 30, 120, 120)
	settings_btn.icon = _gear_tex()
	settings_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	settings_btn.add_theme_color_override("icon_normal_color", Color(1.0, 0.94, 0.84, 0.92))
	settings_btn.add_theme_color_override("icon_hover_color", Color(1.0, 0.94, 0.84, 1.0))
	settings_btn.add_theme_color_override("icon_pressed_color", Color(1.0, 0.94, 0.84, 1.0))
	settings_btn.add_theme_color_override("icon_focus_color", Color(1.0, 0.94, 0.84, 1.0))
	settings_btn.pressed.connect(func(): _open_settings("game"))
	menu_box.add_child(settings_btn)
	# records, the animations, the opening and the controls picker
	extras_btn = _btn("Extras", 0.5, 0.5, -200, 700, 400, 100)
	extras_btn.add_theme_font_size_override("font_size", 40)
	extras_btn.pressed.connect(func(): _open_ov(extras_box))
	menu_box.add_child(extras_btn)
	dev_btn = _btn("DEV", 0, 0, 30, 40, 150, 80)
	dev_btn.add_theme_font_size_override("font_size", 30)
	dev_btn.pressed.connect(_open_dev)
	menu_box.add_child(dev_btn)
	build_label = Label.new()
	build_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	build_label.offset_left = -200
	build_label.offset_right = 200
	build_label.offset_top = -90
	build_label.offset_bottom = -36
	build_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	build_label.add_theme_font_size_override("font_size", 28)
	build_label.add_theme_color_override("font_color", Color(1.0, 0.94, 0.84, 0.45))
	build_label.text = "build %d" % GAME_BUILD
	build_label.mouse_filter = Control.MOUSE_FILTER_STOP
	build_label.gui_input.connect(_on_build_tap)
	menu_box.add_child(build_label)
	# shown in the tour button's place when a newer build is out (Android app only)
	update_btn = _btn("Update available: download", 0.5, 0.5, -280, -880, 560, 100)
	update_btn.add_theme_font_size_override("font_size", 36)
	var upd := StyleBoxFlat.new()
	upd.bg_color = Color8(60, 170, 90)
	upd.set_corner_radius_all(14)
	update_btn.add_theme_stylebox_override("normal", upd)
	update_btn.add_theme_stylebox_override("hover", upd)
	update_btn.add_theme_stylebox_override("pressed", upd)
	update_btn.pressed.connect(func(): OS.shell_open(update_url))
	update_btn.visible = false
	menu_box.add_child(update_btn)
	_update_level_btn()
	root.add_child(menu_box)
	_check_update()

# ---------------------------------------------------------------- updates
# The Android app asks GitHub for the latest test build. Each build is published as a release
# tagged "build-N" with the APK attached; if N is newer than GAME_BUILD, the menu offers it.
# (The web version needs none of this: the page always serves the newest build.)
const GAME_BUILD := 25
const UPDATE_API := "https://api.github.com/repos/seank1230-ai/just-survive-play/releases/latest"
var update_btn: Button
var update_url := ""

func _check_update() -> void:
	# test builds on a PC: --checkupdate runs the check, --buildas=N pretends to be build N
	var args := _args()
	var mine := GAME_BUILD
	for a in args:
		if OS.is_debug_build() and a.begins_with("--buildas="):
			mine = int(a.get_slice("=", 1))
	if not OS.has_feature("android") and not (OS.is_debug_build() and "--checkupdate" in args):
		return
	var req := HTTPRequest.new()
	req.timeout = 10.0
	add_child(req)
	req.request_completed.connect(func(result: int, code: int, _hdrs: PackedStringArray, body: PackedByteArray):
		req.queue_free()
		if result != HTTPRequest.RESULT_SUCCESS or code != 200:
			return
		var j = JSON.parse_string(body.get_string_from_utf8())
		if typeof(j) != TYPE_DICTIONARY:
			return
		var tag := str(j.get("tag_name", ""))
		if not tag.begins_with("build-") or int(tag.substr(6)) <= mine:
			return
		for a in j.get("assets", []):
			if typeof(a) == TYPE_DICTIONARY and str(a.get("name", "")).ends_with(".apk"):
				update_url = str(a.get("browser_download_url", ""))
		if update_url != "":
			update_btn.text = "Update available (build %d): download" % int(tag.substr(6))
			update_btn.visible = true)
	req.request(UPDATE_API, PackedStringArray(["User-Agent: just-survive-game", "Accept: application/vnd.github+json"]))

var home_btn: Button

# quit the run and go back to the main menu, on the level you were playing
func _go_home() -> void:
	_unpause()
	if Engine.has_meta("dev_flags"):
		Engine.remove_meta("dev_flags")
	if menu_box.visible:
		return
	if tour >= 0:
		tour = -1
		_tour_clean()
		retry_level = tour_prev_retry
	elif bike_on:
		retry_level = "car" if car_mode else "bike"
	else:
		retry_level = level
	_bike_teardown()
	_space_teardown()
	_return_teardown()
	black_rect.color = Color(0, 0, 0, 0)
	flash = 0.0
	shake = 0.0
	cap_t = 0.0
	_reset_run(false)
	_show_menu("JUST SURVIVE", LEVEL_SUBS[retry_level], "RUN")

func _update_level_btn() -> void:
	level_btn.text = LEVEL_NAMES[retry_level]
	if level_info != null:
		level_info.text = _level_info_text(retry_level)
	diff_btn.text = "Difficulty: " + DIFF_NAMES[difficulty]
	dev_btn.visible = _dev_ok()
	if title_label.text == "JUST SURVIVE":
		sub_label.text = LEVEL_SUBS[retry_level]

func _show_menu(title: String, sub: String, btn: String) -> void:
	state = "menu"
	# back to your chosen difficulty after any harder loops
	if loop_n > 0:
		difficulty = diff_base
		loop_n = 0
	title_label.text = title
	sub_label.text = sub
	_fit_title()
	play_btn.text = btn
	_update_level_btn()
	menu_box.visible = true
	preview_dirty = true
	_focus_default.call_deferred()

# ---------------------------------------------------------------- game flow
func _start() -> void:
	start_frame = Engine.get_process_frames()
	music.restart()
	black_rect.color.a = 0.0
	run_clock = 0.0
	cur_lvl = ""
	tip_t = 0.0
	if S.motion == "tilt" and S.tilt_auto:
		_calibrate_tilt()
	found = {}       # a new run: no secrets found yet
	_reset_run(false)
	_plan_run(retry_level)
	if retry_level == "tsunami":
		next_tree_z = 40.0
	if retry_level == "car":
		menu_box.visible = false
		_begin_car()
		flash = 1.0
		_buzz(60)
		return
	if retry_level == "bike":
		menu_box.visible = false
		_begin_bike(false)
		flash = 1.0
		_buzz(60)
		return
	_bike_teardown()
	_set_level(retry_level)
	menu_box.visible = false
	if level == "sky":
		_begin_sky(false)
		flash = 1.0
	elif level == "tsunami":
		chase = 21.0
		state = "intro"
		jt = 0.0
		_say("TSUNAMI")
	elif not cine_seen:
		_begin_cine()
	else:
		state = "play"
	_buzz(60)

func _end(win: bool, why: String) -> void:
	_buzz(400)
	# what you were on and how far you got, read before anything is torn down
	var info := _run_info()
	if win:
		var how: String = {"quake": "You leapt off the cliff into the sea below.", "tsunami": "The seaplane carried you out of the flood.", "sky": "You landed at the foot of an erupting volcano."}[level]
		if retry_level == "bike":
			how = "You outran the volcano on a dirt bike."
		_bike_teardown()
		if level == "sky" and sky_end == "quake":
			how = "You touched down just as the earthquake hit."
		elif level == "sky" and sky_end == "tsunami":
			how = "A meteor hit the ocean and the wave came for you."
		if space_won:
			how = "You fell through a rip in space-time, and a black hole spat you back out over Earth."
			space_won = false
		retry_level = "quake"
		_finish_run("YOU SURVIVED", how + "\nYou made it through every level.", true, info)
	else:
		retry_level = (("car" if retry_level == "car" else "bike") if bike_on else level)
		_bike_teardown()
		_finish_run("YOU DIDN'T MAKE IT", why, false, info)

func _jump() -> void:
	if get_tree().paused:
		return
	if state == "bike":
		_bike_hop()
		return
	if state != "play":
		return
	if level == "tsunami":
		# paddle burst
		if boost <= 0.0 and stamina > 0.08:
			boost = 0.7
			stamina = max(0.0, stamina - 0.1)
			a_hits.append([0.0, 1.5])
		return
	if jumps >= 2 or stamina < 0.05:
		return
	vy = JUMP_V if jumps == 0 else JUMP_V * 0.9
	jumps += 1
	stamina = max(0.0, stamina - 0.12)

func _hit(dmg: int, why: String) -> void:
	if invuln > 0.0 or (level == "quake" and py < -1.0):
		return
	health -= dmg
	invuln = 1.0
	hurt = 1.0
	shake = 1.0
	chase -= 4.0
	a_thumps.append([0.0, 1.4, 0.0])
	a_hits.append([0.0, 3.0])
	_buzz(250)
	if health <= 0:
		_end(false, why)

# ---------------------------------------------------------------- swipes
# anywhere off the buttons: swipe left/right to steer, up to jump (climb in the sky,
# paddle burst in the kayak), down to duck/dive. Swipe and keep your finger there to hold it.
var move_btns: Array = []
var swipes := {}                 # touch index -> {"start": Vector2, "dir": ""}
var sw_hold := {"l": false, "r": false, "u": false, "d": false}
var sw_pulse := {"l": 0.0, "r": 0.0, "u": 0.0, "d": 0.0}

func _on_button(pos: Vector2) -> bool:
	if menu_box.visible or _overlay_open():
		return true
	for b in move_btns:
		if b.is_visible_in_tree() and b.get_global_rect().has_point(pos):
			return true
	for c in look_row.get_children():
		if c is Control and c.is_visible_in_tree() and c.get_global_rect().has_point(pos):
			return true
	if skip_btn.visible and skip_btn.get_global_rect().has_point(pos):
		return true
	if home_btn.visible and home_btn.get_global_rect().has_point(pos):
		return true
	return false

func _swipe_dir(d: Vector2) -> String:
	if d.length() < float(S.swipe_dist):
		return ""
	if absf(d.x) > absf(d.y):
		return "r" if d.x > 0.0 else "l"
	return "d" if d.y > 0.0 else "u"

func _swipe_set(idx: int, dir: String) -> void:
	var sw: Dictionary = swipes[idx]
	if sw.dir == dir:
		return
	sw.dir = dir
	if dir == "u":
		_jump()
	if dir != "":
		sw_pulse[dir] = 0.22 if dir != "d" else 0.5
	_swipe_refresh()

func _swipe_refresh() -> void:
	for k in sw_hold:
		sw_hold[k] = false
	for i in swipes:
		var dd: String = swipes[i].dir
		if dd != "":
			sw_hold[dd] = true

func _swipe_press(idx: int, pos: Vector2, down: bool) -> void:
	if down:
		if not _on_button(pos):
			swipes[idx] = {"start": pos, "dir": ""}
	elif swipes.has(idx):
		swipes.erase(idx)
		_swipe_refresh()

func _swipe_move(idx: int, pos: Vector2) -> void:
	if not swipes.has(idx):
		return
	var sw: Dictionary = swipes[idx]
	var dir := _swipe_dir(pos - sw.start)
	if dir != "":
		# re-anchor once a direction is picked, so you can swipe again without lifting
		if dir != sw.dir and sw.dir != "":
			sw.start = pos
		_swipe_set(idx, dir)

func _input(e: InputEvent) -> void:
	_note_input_kind(e)
	if not S.swipe or get_tree().paused:
		if swipes.size() > 0:
			swipes.clear()
			_swipe_refresh()
		return
	if e is InputEventScreenTouch:
		_swipe_press(e.index, e.position, e.pressed)
	elif e is InputEventScreenDrag:
		_swipe_move(e.index, e.position)
	elif e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and e.device != InputEvent.DEVICE_ID_EMULATION:
		_swipe_press(99, e.position, e.pressed)
	elif e is InputEventMouseMotion and e.device != InputEvent.DEVICE_ID_EMULATION and swipes.has(99):
		_swipe_move(99, e.position)

# ---------------------------------------------------------------- loop

func _process(dt: float) -> void:
	_update_tilt(dt)
	_update_overlays(dt)
	_update_orientation()
	if get_tree().paused:
		return
	if tour >= 6 and TOUR_LEN.has(tour) and not menu_box.visible:
		tour_clock += dt
		if tour_clock > TOUR_LEN[tour]:
			_tour_next()
	# test builds: --shot=SECONDS:FILE.png saves a screenshot (several allowed), for checking visuals
	if OS.is_debug_build() and not shots_done:
		for a in _args():
			if a.begins_with("--shot="):
				var spec := a.get_slice("=", 1)
				var at := float(spec.get_slice(":", 0))
				var t_now := Time.get_ticks_msec() * 0.001
				if t_now >= at and not shots_taken.has(spec):
					shots_taken[spec] = true
					get_viewport().get_texture().get_image().save_png(spec.substr(spec.find(":") + 1))
		shots_done = shots_taken.size() >= Array(_args()).filter(func(x): return x.begins_with("--shot=")).size()
	if fps_label and fps_label.visible:
		# FPS, the slowest frame in the last half second (catches stutters the average hides)
		# and draw calls (each one is a separate object the GPU draws: the usual phone bottleneck)
		fps_worst = maxf(fps_worst, dt)
		fps_t -= dt
		if fps_t <= 0.0:
			fps_t = 0.5
			var dc := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
			fps_label.text = "%d FPS  %d ms\n%d draws" % [Engine.get_frames_per_second(), int(fps_worst * 1000.0), dc]
			if perf_log:
				print("PERF fps=%d worst_ms=%d draws=%d objects=%d prims=%d nodes=%d proc_ms=%.1f" % [Engine.get_frames_per_second(), int(fps_worst * 1000.0), dc,
					int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)), int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
					int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)), Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0])
			fps_worst = 0.0
			if perf_log and not perf_dumped and Time.get_ticks_msec() > 8000:
				perf_dumped = true
				_perf_dump()
	var lp := Time.get_ticks_msec() * 0.001
	for lm in lava_mats:
		lm.set_shader_parameter("emit", float(lm.get_meta("glow")) * (0.85 + 0.15 * sin(lp * 2.6) + 0.06 * sin(lp * 7.3)))
	for k in sw_pulse:
		sw_pulse[k] = maxf(0.0, sw_pulse[k] - dt)
	if state == "play":
		_update_play(dt)
	elif state == "jump":
		_update_jump(dt)
	elif state == "underfall":
		_update_underfall(dt)
	elif state == "deepfall":
		_update_deepfall(dt)
	elif state == "rainbow":
		_update_rainbow(dt)
	elif state == "riftfall":
		_update_riftfall(dt)
	elif state == "bhfall":
		_update_bhfall(dt)
	elif state == "intro":
		_update_intro(dt)
	elif state == "cine":
		_update_cine(dt)
	elif state == "chute":
		_update_chute(dt)
	elif state == "bike" or state == "carrun":
		_update_bike(dt)
	elif state == "bikeend":
		_update_bike_end(dt)
	elif state == "carturn":
		_update_carturn(dt)
	elif state == "doom":
		_update_doom(dt)
	elif state == "coast":
		_update_coast(dt)
	elif state == "skyintro":
		_update_skyintro(dt)
	elif state == "sucked":
		_update_sucked(dt)
		_update_things(dt)
	elif state == "shot":
		_update_tour(dt)
	elif state == "rescue":
		_update_rescue(dt)
	elif state == "menu":
		_update_menu_preview(dt)
	skip_btn.visible = state in ["cine", "rescue", "skyintro"] or tour >= 0
	home_btn.visible = _in_run()
	# top-right corner, or just under SKIP while that's showing
	home_btn.offset_top = 160.0 if skip_btn.visible else 40.0
	home_btn.offset_bottom = home_btn.offset_top + 80.0
	flash *= exp(-dt * 6.0)
	flash_rect.color = Color(1, 1, 1, min(0.85, flash * 0.8))
	cap_t -= dt
	cap_label.modulate.a = clamp(cap_t / 0.5, 0.0, 1.0)
	_update_return(dt)
	_update_camera(dt)
	if state == "rescue":
		_rescue_cam()
	elif state == "sucked":
		_sucked_cam()
	_update_atmosphere()
	for i in hearts.size():
		hearts[i][0].visible = i < max_hp()
		hearts[i][1].visible = i < max_hp()
	hp_box.visible = state in ["play", "jump", "underfall", "deepfall", "riftfall", "intro", "rescue", "sucked", "chute", "skyintro", "bike", "bikeend", "carrun", "carturn", "doom"]
	for i in hearts.size():
		var full := i < health
		hearts[i][1].modulate = Color(0.94, 0.35, 0.24, 1.0 if full else 0.25)
		hearts[i][0].modulate = Color(1.0, 0.12, 0.05, (0.25 + 0.45 * beat) if full else 0.0)
	_update_audio(dt)
	var prog := _music_progress()
	music.update(dt, _music_stage(), maxf(_danger(), prog), prog)
	vignette_mat.set_shader_parameter("amount", clamp(pow(1.0 - stamina, 2.0) * 0.9, 0.0, 1.0))
	var low := 0.0
	if state == "play":
		low = 0.45 if health == 1 else (0.15 if health == 2 else 0.0)
	vignette_mat.set_shader_parameter("red", clamp(low * (0.55 + 0.45 * beat) + hurt * 0.7, 0.0, 1.0))
	_update_hud(dt)

# fog thickens and warms through the phases, and tints red-brown as the collapse closes in
# earthquake level: sunrise straight down the road, low and golden
const SUNRISE := Vector3(-20, 118, 0)

func _update_atmosphere() -> void:
	if state == "rainbow":
		_rainbow_atmosphere()
		return
	if under:
		_under_atmosphere()
		return
	if deep:
		_deep_atmosphere()
		return
	if space:
		_space_atmosphere()
		return
	var p: float = clamp(dist / LEVEL_LEN, 0.0, 1.0)
	var p1: float = clamp((p - 0.12) / 0.12, 0.0, 1.0)
	var p2: float = clamp((p - 0.62) / 0.12, 0.0, 1.0)
	if level == "sky":
		p1 = 0.0
		p2 = 0.0
	var danger: float = 0.0 if state != "play" else 1.0 - clamp((chase - 2.0) / 14.0, 0.0, 1.0)
	var fc: Color = (FOG[0] as Color).lerp(FOG[1], p1).lerp(FOG[2], p2).lerp(DANGER, danger * 0.3)
	if level == "sky":
		fc = fc.lerp(Color8(150, 130, 112), erupt_k * 0.75)
	env.fog_light_color = fc
	var thick: float = 0.6 if level == "quake" else 1.0
	env.fog_density = fog_base() + ((0.012 if style == "ps1" else 0.02) * p1 * thick + 0.012 * p2 * thick if level != "sky" else 0.0)
	sky_mat.sky_horizon_color = fc
	sky_mat.ground_horizon_color = fc
	sky_mat.sky_top_color = (SKY_TOP[0] as Color).lerp(SKY_TOP[1], p2 * 0.8 + p1 * 0.3).lerp(Color8(82, 72, 66), erupt_k * 0.85 if level == "sky" else 0.0).lerp(Color(1, 1, 1), flash * 0.5)
	sun.light_energy = sun_base() * (1.0 - 0.25 * p1 - 0.25 * p2) + flash * 1.5
	env.ambient_light_energy = amb_base() * (2.0 if level == "quake" else (1.6 if level != "quake" and style == "retro" else 1.0)) + flash * 0.9
	if bike_on:
		_bike_atmosphere()

# the volcano ride starts on a bright, beautiful day; the ash closes in the farther you go
# until it's the end of the world: a blood-red, black sky, dim red sun, the lava the brightest
# thing left
func _bike_atmosphere() -> void:
	if bigfoot:
		_bf_atmosphere()
		return
	if geode:
		_geo_atmosphere()
		return
	if rl_root != null:
		_void_sky()
		return
	if state == "coast":
		_coast_sky()
		return
	var dk: float = (0.82 if car_mode else 1.0) if state in ["bikeend", "carrun", "carturn", "doom"] else _smooth(clampf((bt / BIKE_LEN - 0.04) / 0.92, 0.0, 1.0))
	if state == "menu":
		dk = 0.0
	var fc: Color = (FOG[0] as Color).lerp(Color8(196, 120, 80), clampf(dk * 2.0, 0.0, 1.0) * 0.5).lerp(Color8(66, 28, 20), clampf(dk * 1.6 - 0.4, 0.0, 1.0))
	env.fog_light_color = fc
	env.fog_density = fog_base() + 0.0035 * dk * dk
	sky_mat.sky_horizon_color = fc.lerp(Color8(150, 46, 20), 0.35 * dk)
	sky_mat.ground_horizon_color = fc
	sky_mat.sky_top_color = (SKY_TOP[0] as Color).lerp(Color8(96, 70, 66), clampf(dk * 2.0, 0.0, 1.0) * 0.6).lerp(Color8(14, 8, 8), clampf(dk * 1.5 - 0.5, 0.0, 1.0)).lerp(Color(1, 1, 1), flash * 0.5)
	# heading home: the ash thins and a warm evening comes through
	dk *= 1.0 - 0.8 * home_k
	if purple_k > 0.0:
		var ht: float = maxf(home_t, 0.0)
		var hue: float = fposmod(0.88 + 0.07 * sin(ht * 0.9) + 0.04 * sin(ht * 2.3), 1.0)
		var pf: Color = Color.from_hsv(hue, 0.78, 0.72)
		env.fog_light_color = fc.lerp(pf, purple_k)
		env.fog_density = fog_base() + 0.0004 * purple_k
		sky_mat.sky_horizon_color = fc.lerp(Color.from_hsv(fposmod(hue + 0.06, 1.0), 0.85, 0.95), purple_k)
		sky_mat.ground_horizon_color = fc.lerp(pf, purple_k)
		sky_mat.sky_top_color = Color.from_hsv(fposmod(hue - 0.1, 1.0), 0.9, 0.3).lerp(Color(1, 1, 1), flash * 0.4)
		sun.light_color = Color.from_hsv(fposmod(hue + 0.03, 1.0), 0.55, 1.0)
		sun.light_energy = sun_base() * 0.75 + flash * 1.5
		env.ambient_light_energy = 0.7 + flash * 0.9
		return
	sun.light_color = Color(1.0, 0.95, 0.88).lerp(Color(1.0, 0.42, 0.22), dk).lerp(Color(1.0, 0.78, 0.55), home_k * 0.6)
	sun.light_energy = sun_base() * (1.0 - 0.72 * dk) + flash * 1.5
	env.ambient_light_energy *= 1.0 - 0.55 * dk
	if car_mode:
		env.ambient_light_energy += 0.25
		# the drive is lit by fire, not lost in the dark: an orange haze, a burning horizon
		# and a strong low sun, so everything stands out against the sky
		var cw: float = 1.0 - home_k
		var haze: Color = Color8(178, 82, 44)
		env.fog_light_color = env.fog_light_color.lerp(haze, cw)
		env.fog_density = lerpf(env.fog_density, fog_base() + 0.001, cw)
		sky_mat.sky_horizon_color = sky_mat.sky_horizon_color.lerp(Color8(236, 120, 52), cw)
		sky_mat.ground_horizon_color = sky_mat.ground_horizon_color.lerp(haze, cw)
		sky_mat.sky_top_color = sky_mat.sky_top_color.lerp(Color8(92, 36, 44), cw).lerp(Color(1, 1, 1), flash * 0.4)
		sun.light_color = sun.light_color.lerp(Color(1.0, 0.7, 0.45), cw)
		sun.light_energy = lerpf(sun.light_energy, sun_base() * 0.85 + flash * 1.5, cw)
		env.ambient_light_energy = lerpf(env.ambient_light_energy, amb_base() * 1.1 + 0.6, cw)

# sky light filling the shade
func amb_base() -> float:
	return {"cel": 0.45, "ps1": 1.3, "pastel": 0.8, "retro": 0.9}[style]

func fog_base() -> float:
	if level == "sky":
		return 0.0006 if style == "pastel" else (0.0004 if style == "retro" else 0.00022)
	if level == "tsunami":
		return {"cel": 0.01, "ps1": 0.018, "pastel": 0.02, "retro": 0.008}[style]
	return {"cel": 0.008, "ps1": 0.016, "pastel": 0.014, "retro": 0.007}[style]

func sun_base() -> float:
	if level == "sky":
		return 1.75 if style == "retro" else 1.3
	if level == "tsunami" and style == "retro":
		return 1.75
	return {"cel": 1.7, "ps1": 1.4, "pastel": 1.25, "retro": 1.5}[style]

func _update_play(dt: float) -> void:
	if level == "sky":
		_update_sky(dt)
		return
	var p: float = clamp(dist / LEVEL_LEN, 0.0, 1.0)
	# pacing: tease (<0.2), rupture (<0.7), climax
	var intensity: float = 0.25 if p < 0.2 else (0.6 if p < 0.7 else 1.0)
	var speed: float = (11.0 + 7.0 * p) * (0.7 + 0.3 * clamp(stamina * 3.0, 0.0, 1.0)) * DIFF_SPEED[difficulty]
	if level == "tsunami":
		boost = max(0.0, boost - dt)
		brace = _h("d")
		speed = (10.0 + 6.0 * p) * (0.7 + 0.3 * clamp(stamina * 3.0, 0.0, 1.0)) * (1.45 if boost > 0.0 else 1.0) * (0.72 if brace else 1.0) * (1.0 - 0.5 * whirl_pull) * DIFF_SPEED[difficulty]
	dist += speed * dt
	run_ph += dt * speed * (0.45 if level == "tsunami" else 0.62 * (1.0 if py <= ground_h + 0.01 else 0.2))

	# steering
	var dir := _steer()
	var drift := tr_dir * tr_mag * 4.7 * tr_env
	var lean: float = lean_dir * (1.0 + 1.0 * clamp((p - 0.7) / 0.3, 0.0, 1.0)) if climaxed else 0.0
	var grip := (6.0 if py <= ground_h + 0.01 else 2.5) * (1.0 - 0.5 * tr_env)
	if level == "tsunami":
		grip = 3.5
		drift = 0.0
		lean = 0.0
	vx += (dir * 9.0 + drift + lean - vx) * min(1.0, dt * grip)
	px += vx * dt
	if absf(px) > LANE_LIMIT:
		px = clamp(px, -LANE_LIMIT, LANE_LIMIT)
		vx = 0.0
	var ducking : bool = _h("d")
	duck_t = 0.3 if ducking and py <= ground_h + 0.01 else max(duck_t - dt, 0.0)

	# vertical (the kayak stays on the water)
	if level == "tsunami":
		py = 0.0
		vy = 0.0
	else:
		ground_h = _ground_at(-dist, px, py)
		vy -= GRAV * dt
		py += vy * dt
		if py <= ground_h:
			py = ground_h
			vy = 0.0
			jumps = 0
		# low cave ceiling
		var ceil_y := _cave_ceiling(-dist, py)
		if py > ceil_y:
			py = ceil_y
			vy = min(vy, 0.0)
	stamina = clamp(stamina + (0.08 if py <= ground_h + 0.01 else -0.01) * dt - 0.015 * dt * intensity - (0.1 * dt if boost > 0.0 else 0.0), 0.0, 1.0)

	invuln = max(invuln - dt, 0.0)
	hurt = max(hurt - dt * 1.5, 0.0)

	# wall closing in / recovering
	chase = min(chase + DIFF_CATCHUP[difficulty] * dt, 24.0)
	if chase <= 2.0:
		_end(false, ("The tunnel caved in behind you." if under else "The valley floor caved in behind you.") if level == "quake" else ("The kraken caught you." if deep else "The wave swallowed you."))
		return

	# the secret: ride a collapsing slab down into the cave and you fall through to the underworld
	if level == "quake" and not under:
		for cd in things:
			if cd.t == "cave" and cd.k >= 0.0 and _cave_s(cd, -dist, px) >= CAVE_LD and py < -CAVE_D + 1.0:
				_start_under()
				return
	if under:
		var uz := _under_zone(dist)
		if uz > under_said:
			under_said = uz
			_say(["", "THE CAVERNS", "THE UNDERGROUND LAKE", "DAYLIGHT! MAKE FOR THE CAVE MOUTH!"][uz])
			cap_t = 2.6

	if level == "quake":
		# tremors: the big rupture, then regular jolts, faster in the climax
		if not ruptured and p > 0.14:
			ruptured = true
			_start_tremor(1.0, -1.0 if randf() < 0.5 else 1.0, 2.4)
			next_tr = 4.2
		if not climaxed and p > 0.7:
			climaxed = true
			_start_tremor(1.0, lean_dir, 2.4)
		if ruptured and tr_dur == 0.0:
			next_tr -= dt
			if next_tr <= 0.0:
				_start_tremor(randf_range(0.55, 1.0), -1.0 if randf() < 0.5 else 1.0, randf_range(1.1, 1.7))
				next_tr = (randf_range(2.4, 3.6) if climaxed else randf_range(4.2, 6.5)) * DIFF_HAZ[difficulty]
		if tr_dur > 0.0:
			tr_t += dt
			if tr_t >= tr_dur:
				tr_dur = 0.0
		tr_env = sin(PI * tr_t / tr_dur) if tr_dur > 0.0 else 0.0

		# earthquake shake + haptics
		shake = max(shake - dt * 2.0, intensity * 0.5, tr_env * tr_mag * 1.2)
		buzz_t -= dt
		if buzz_t <= 0.0:
			buzz_t = 0.45 if intensity < 0.9 else 0.25
			_buzz(int(30 + 60 * intensity))

	else:
		# the kayak rocks; thunder and the side waves do the shaking
		tr_env = 0.0
		shake = max(shake - dt * 2.0, 0.08 + 0.1 * intensity)

	# spawning: patterns report their own length, then a random breather follows
	while next_z > -dist - 90.0 and (level != "quake" or next_z > -LEVEL_LEN + 25.0):
		var used := _spawn_row(next_z)
		next_z -= used + lerp(18.0, 9.0, p) * randf_range(0.6, 1.5) * DIFF_GAP[difficulty]
	_fill_scenery()
	# slabs peel off the canyon walls and crash down at their feet
	slab_t -= dt
	if level == "quake" and not under and slab_t <= 0.0 and p > 0.1:
		slab_t = randf_range(1.0, 2.4) / intensity * DIFF_HAZ[difficulty]
		var sd := -1.0 if randf() < 0.5 else 1.0
		var sh := randf_range(4.0, 9.0)
		var sz := -dist - randf_range(8.0, 30.0)
		var sy := randf_range(18.0, 34.0)
		var slab := _box(Vector3(0.9, sh, randf_range(3.0, 6.0)), Vector3(sd * (_wall_x(sy) - 0.8), sy, sz), _mat(PAL[style].ROCK, "strata", 0.3))
		slab.rotation.z = -sd * 0.5
		var ds := _add_thing("slab", slab, sd * WALL_X, sz, 0, 0.0, sh)
		ds["vy"] = 0.0
	boulder_t -= dt
	if level == "quake" and boulder_t <= 0.0 and p > 0.15:
		_spawn_boulder()
		boulder_t = randf_range(1.2, 2.8) / intensity * DIFF_HAZ[difficulty]
	bolt_t -= dt
	if level == "tsunami" and not deep and bolt_t <= 0.0:
		_spawn_strike()
		bolt_t = randf_range(2.5, 5.0) / (0.6 + intensity * 0.6) * DIFF_HAZ[difficulty]

	mud_t -= dt
	if mud_t <= 0.0 and not under and not deep and (p > 0.18 or level == "tsunami"):
		_spawn_mudslide()
		mud_t = (randf_range(7.0, 11.0) if level == "tsunami" else randf_range(10.0, 16.0)) / (0.5 + intensity * 0.6) * DIFF_HAZ[difficulty]

	_update_things(dt)
	if deep_pending:
		deep_pending = false
		_start_deep()
		return
	if deep:
		_update_deep_fx(dt)

	if dist >= LEVEL_LEN:
		if level == "quake":
			_start_jump()
		elif deep:
			_surface_from_deep()
		else:
			_start_rescue()

func _update_things(dt: float) -> void:
	var pz := -dist
	var keep: Array = []
	whirl_pull = 0.0
	for d in things:
		var n: Node3D = d.n
		if not is_instance_valid(n):
			continue
		if d.z - d.len > pz + (42.0 if d.t == "bld" else 30.0) and d.t != "boulder" and d.t != "slab":
			if d.t == "cave" and level == "quake":
				road.visible = true
				ground.visible = true
			n.queue_free()
			continue
		match d.t:
			"rock", "log", "car", "boat":
				if d.has("flames"):
					d.ft += dt
					for fl in d.flames:
						var m3: MeshInstance3D = fl[0]
						var fk: float = 0.7 + 0.3 * sin(d.ft * 11.0 + fl[2]) + 0.15 * sin(d.ft * 23.0 + fl[2] * 2.0)
						m3.scale = Vector3(0.8 + 0.3 * fk, fk, 0.8 + 0.3 * fk)
						m3.position = fl[1] + Vector3(sin(d.ft * 7.0 + fl[2]) * 0.08, m3.mesh.height * 0.5 * fk, 0)
					for sk in d.smoke:
						sk[1] = fmod(sk[1] + dt * 1.6, 5.4)
						var b2: MeshInstance3D = sk[0]
						b2.position = Vector3(sin(d.ft * 0.8 + sk[1]) * 0.4 + sk[1] * 0.15, 2.0 + sk[1], -sk[1] * 0.25)
						b2.scale = Vector3.ONE * (0.7 + sk[1] * 0.45)
					if d.glow != null:
						d.glow.light_energy = 1.6 + 0.8 * sin(d.ft * 13.0)
				# check in the obstacle's own frame so tilted cars/boats/logs don't hit from the
				# empty corners of a road-aligned box; fallen trunks follow their real slant
				var lx: float = px - d.x
				var lz: float = pz - d.z
				if d.has("ta"):
					lz = pz - _trunk_at(d, px)[0]
				else:
					var ry: float = n.rotation.y
					var dx0 := lx
					lx = dx0 * cos(ry) - lz * sin(ry)
					lz = dx0 * sin(ry) + lz * cos(ry)
				if not d.done and abs(lz) < d.len and abs(lx) < d.hw + 0.4 and py < d.h:
					d.done = true
					var why := "You hit a boulder at full speed."
					if d.t == "log":
						why = "You ran into a fallen redwood. Jump it." if level == "quake" else "You ran into a drifting log."
					elif d.t == "car":
						why = "You slammed into a wrecked car."
					elif d.t == "boat":
						why = "You rammed a drifting boat."
					if d.has("why"):
						why = d.why
					_hit(1, why)
					_burst(Vector3(px, 0.6, pz - 1.0), 14, Color8(96, 86, 78))
					if d.t == "rock" and not d.get("keep", false):
						n.visible = false
			"fissure":
				if abs(d.z - pz) < d.len * 0.5 and abs(d.x - px) < d.hw - 0.15 and py < 0.2:
					_hit(2 if difficulty >= 2 else 1, "The ground opened under you.")   # 2 hearts only on Hard
					py = 0.0
					dist += d.len * 0.5 + 1.0
			"mudslide":
				_update_mudslide(d, dt, pz)
			"ramp":
				_update_ramp(d, dt, pz)
			"cave":
				_update_cave(d, dt, pz)
			"topple":
				_update_topple(d, dt, pz)
				# the secret: paddle into the hole in a big one and you go down to the merpeople
				if d.get("hole", false) and d.k >= 1.0 and not d.done and abs(d.z - pz) < d.len + 0.6 and absf(px - d.hx) < 1.3:
					d.done = true
					deep_pending = true
				# once down, the building is a wall across its half of the channel
				if d.k >= 1.0 and not d.done and abs(d.z - pz) < d.len and px * d.side > -1.0:
					d.done = true
					_hit(1, "You paddled into a fallen building. Steer to the open side.")
					_burst(Vector3(px, 0.6, pz - 1.0), 14, Color8(150, 142, 136))
					vx = -d.side * 7.0
			"bld":
				if d.k < 0.0:
					if d.z > pz + chase + 1.0:
						d.k = 0.0
						shake = max(shake, 0.3)
						a_thumps.append([0.0, 0.9, 0.0])
				else:
					d.k = min(1.0, d.k + dt / 1.7)
					var kk: float = d.k * d.k
					n.rotation.z = d.tilt0 + d.side * 1.25 * kk
					n.position.y = -0.5 - d.h * 0.45 * max(0.0, d.k - 0.45) / 0.55
					if d.k > 0.3 and not d.done:
						d.done = true
						var top: Vector3 = n.position + Vector3(-d.side * d.h * 0.4, d.h * 0.8, 0)
						_burst(top, 14, Color8(150, 142, 136))
						_burst(Vector3(n.position.x - d.side * d.h * 0.5, 0.5, n.position.z), 18, TPAL[style].FOAM)
						shake = max(shake, 0.6)
						a_hits.append([0.0, 3.0])
						a_thumps.append([0.0, 1.4, 0.0])
			"whirl":
				d.spin.rotation.y += dt * 3.0
				var dx: float = px - d.x
				var dz: float = pz - d.z
				var dd: float = sqrt(dx * dx + dz * dz)
				if dd < d.hw:
					var pull: float = 1.0 - dd / d.hw
					whirl_pull = max(whirl_pull, pull)
					vx += (-dx / max(dd, 0.2)) * 11.0 * pull * dt
					if not d.done and dd < WHIRL_EYE and state == "play" and invuln < 1e8:
						d.done = true
						_start_sucked(d.x, d.z)
			"strike":
				d.y -= dt
				var g2: float = clamp(1.0 - d.y / 1.1, 0.0, 1.0)
				n.scale = Vector3(0.2 + 0.8 * g2, 1, 0.2 + 0.8 * g2)
				if d.y <= 0.0:
					_bolt(d.x, d.z)
					flash = 0.55
					shake = 1.2
					a_hits.append([0.0, 5.0])
					a_thumps.append([0.0, 1.6, 0.0])
					_buzz(220)
					_burst(Vector3(d.x, 0.4, d.z), 16, TPAL[style].FOAM)
					if Vector2(px - d.x, pz - d.z).length() < 1.7:   # inside the glowing warning ring
						_hit(1, "Lightning struck the water beside you.")
					n.queue_free()
					continue
			"bolt":
				d.age += dt
				d.geo.visible = d.age < 0.75 and (d.age < 0.12 or fmod(d.age, 0.17) < 0.12)
				var sp: float = clamp(d.age / 1.1, 0.0, 1.0)
				d.col.scale = Vector3(1.0 + sp * 0.5, max(0.01, sin(sp * PI)), 1.0 + sp * 0.5)
				d.ring.scale = Vector3(0.5 + sp * 4.0, 0.25, 0.5 + sp * 4.0)
				d.ring.visible = sp < 0.85
				if d.age > 1.1:
					n.queue_free()
					continue
			"slab":
				d.vy -= 9.0 * dt
				n.position.y += d.vy * dt
				# riding down the mountainside, tumbling as it goes
				n.position.x = signf(d.x) * (_wall_x(maxf(n.position.y - d.h * 0.4, 0.0)) - 0.8)
				n.rotation.x += dt * 2.0
				if n.position.y < d.h * 0.5:
					_burst(Vector3(d.x, 0.5, d.z), 12, DIRT)
					shake = max(shake, 0.25)
					a_hits.append([0.0, 1.6])
					n.queue_free()
					continue
			"crack":
				d.age += dt
				var g: float = min(1.0, d.age / 0.25)
				n.scale = Vector3(g, 1, g)
			"beam":
				# the trunk slants up across the road: only hit if it's actually at your head
				# here (ducking always slides under, as before)
				var tk := _trunk_at(d, px)
				var head_top := py + 1.85
				if not d.done and duck_t <= 0.0 and abs(tk[0] - pz) < tk[2] + 0.3 \
						and head_top > tk[1] - tk[2] and py < tk[1] + tk[2]:
					d.done = true
					_hit(1, "The leaning redwood caught your head. Slide under it.")
			"drip":
				if not d.done and duck_t <= 0.0 and abs(d.z - pz) < 0.9 and py < 3.0:
					d.done = true
					_hit(1, d.get("why", "A low rock shelf caught your head. Duck under them."))
			"mole":
				if d.k < 0.0:
					if d.z > pz - d.go_at:
						d.k = 0.0
				else:
					d.ph += dt
					n.position.x -= d.side * d.v * dt
					n.position.y = absf(sin(d.ph * 9.0)) * 0.08
					n.rotation.z = sin(d.ph * 9.0) * 0.08
				if not d.done and abs(d.z - pz) < 0.7 and abs(n.position.x - px) < 0.85 and py < 1.6:
					d.done = true
					_hit(1, d.get("why", "A mole person grabbed you. Steer around them."))
			"medkit":
				n.rotation.y += dt * 2.0
				n.position.y = 0.8 + sin(run_ph * 0.5) * 0.08
				if abs(d.z - pz) < 1.2 and abs(d.x - px) < 1.2 and py < 1.8:
					health = min(health + 1, max_hp())
					_buzz(40)
					n.queue_free()
					continue
			"boulder":
				d.y -= 30.0 * dt
				n.position.y = max(d.y, 1.0)
				n.rotation.x += dt * 3.0
				if is_instance_valid(d.marker):
					var k: float = clamp(1.0 - (d.y - 1.0) / 25.0, 0.0, 1.0)
					d.marker.scale = Vector3(0.4 + 0.8 * k, 1, 0.4 + 0.8 * k)
				if d.y <= 1.0:
					if not d.done and Vector2(d.x - px, d.z - pz).length() < 1.45 and py < 2.2:   # round, inside its shadow
						d.done = true
						_hit(1, "Debris came down on you.")
					shake = 1.0
					_burst(Vector3(d.x, 0.4, d.z), 22, Color8(96, 86, 78))
					if is_instance_valid(d.marker):
						d.marker.queue_free()
					n.queue_free()
					continue
		keep.append(d)
	things = keep

func _update_camera(dt: float) -> void:
	if state == "rainbow":
		return     # _update_rainbow flies the camera up the bridge
	if level == "sky" and state == "skyintro":
		_skyintro_cam(dt)
		return
	if level == "sky":
		_sky_cam(dt)
		return
	var pz := -dist
	var grounded := py <= ground_h + 0.01
	var kayak := level == "tsunami"
	var tt := Time.get_ticks_msec() * 0.001
	var eye_h: float = (1.0 - (0.3 if brace else 0.0)) if kayak else (1.7 - (0.7 if duck_t > 0.0 else 0.0))
	if state == "cine" or state == "rescue":
		eye_h = cine_eye
	var bob := 0.0
	if kayak:
		bob = sin(tt * 1.7) * 0.05 + sin(tt * 2.9) * 0.02
	elif state == "play" or (state == "shot" and tour_speed > 0.0):
		bob = sin(run_ph * 2.0) * 0.035 * (1.0 if grounded else 0.2)
	var off := Vector3.ZERO
	if state in ["play", "intro", "cine", "shot", "rescue"]:
		off = Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * (0.08 + 0.07 * tr_env) * shake
	cam.position = Vector3(px, py + eye_h + bob, pz) + off
	if state == "jump":
		cam.rotation.x = deg_to_rad(-5.0 - 42.0 * clamp(jt / 1.8, 0.0, 1.0))
	elif state == "cine" or state == "rescue":
		cam.rotation.x = lerp(cam.rotation.x, cine_pitch, min(1.0, dt * 6.0))
	elif state == "intro":
		var up: float = clamp((jt - 0.5) / 0.8, 0.0, 1.0) * clamp((2.9 - jt) / 0.5, 0.0, 1.0)
		cam.rotation.x = lerp(cam.rotation.x, deg_to_rad(-6.0 + 22.0 * up), min(1.0, dt * 5.0))
	elif kayak:
		cam.rotation.x = deg_to_rad(-6.0 + sin(tt * 1.3) * 1.5)
	else:
		cam.rotation.x = deg_to_rad(-5.0)
	# gyro look (phone only): integrate yaw rate, drift back to centre
	if S.motion == "look":
		var g := Input.get_gyroscope()
		gyro_yaw = lerp(gyro_yaw, 0.0, 0.6 * dt) + (-g.y) * dt * float(S.gyro_sens)
		gyro_yaw = clamp(gyro_yaw, -1.6, 1.6)
	else:
		gyro_yaw = 0.0
	var target := 0.0
	var l := look_dir
	if l == 0:
		l = _look_action()
	if l == 0 and abs(gyro_yaw) > deg_to_rad(28.0):
		l = -1 if gyro_yaw > 0 else 1
	if state == "intro" and jt > 0.3 and jt < 2.6:
		l = 2
	match l:
		-1: target = deg_to_rad(70)
		1: target = deg_to_rad(-70)
		2: target = deg_to_rad(180)
	if state == "cine" or state == "rescue":
		target = cine_yaw
	cam.rotation.y = lerp_angle(cam.rotation.y, target, clamp(dt * (6.0 if state in ["intro", "cine"] else 10.0), 0.0, 1.0))
	# a wider lens when you look back from the kayak, so the town coming down on both sides fits a phone screen
	var want_fov: float = 104.0 if (kayak and l == 2 and state != "rescue") else (100.0 if state == "rescue" and jt > 9.6 else 80.0)
	cam.fov = lerp(cam.fov, want_fov, min(1.0, dt * 5.0))
	var roll := 0.0
	if kayak:
		roll = -vx * 0.02 + sin(tt * 1.7) * 0.04 + whirl_pull * 0.35 * sin(tt * 9.0) + sin(tt * 29.0) * 0.012 * shake
		if state == "rescue":
			roll += cine_roll
	elif state == "play":
		roll = -vx * 0.006 + tr_dir * tr_mag * 0.16 * tr_env + sin(tt * 29.0) * 0.012 * shake
		if climaxed:
			roll += lean_dir * (0.05 + 0.04 * clamp((dist / LEVEL_LEN - 0.7) / 0.3, 0.0, 1.0))
	elif state == "jump":
		roll = sin(jt * 3.0) * 0.06
	elif state == "cine" or state == "shot":
		roll = sin(tt * 29.0) * 0.015 * shake + tr_dir * tr_mag * 0.1 * tr_env
	cam.rotation.z = lerp(cam.rotation.z, roll, min(1.0, dt * 10.0))

	if kayak:
		# paddle strokes alternate sides; the bow rolls with the boat
		var stroke := sin(run_ph * 0.5)
		paddle.rotation = Vector3(-0.1 - 0.12 * absf(cos(run_ph * 0.5)), stroke * 0.3, stroke * 0.65)
		paddle.position = Vector3(0, -0.25 - 0.05 * absf(stroke), -0.55)
		paddle.visible = abs(cam.rotation.y) < 0.9 and not out_of_kayak
		bow.rotation.z = -vx * 0.03 + sin(tt * 1.7) * 0.03
		bow.visible = abs(cam.rotation.y) < 0.9 and not out_of_kayak
	elif state == "cine" and cockpit.visible:
		pass
	else:
		# hands: pump while running, lift in the air, drop when ducking
		var air: float = 1.0 if (state == "jump" or not grounded) else 0.0
		for i in hands.size():
			var s := -1.0 if i == 0 else 1.0
			var a: Node3D = hands[i]
			var swing := sin(run_ph) * s * (0.03 if state == "play" else 0.008)
			a.position = Vector3(s * lerp(0.11, 0.08, air), lerp(-0.3, -0.22, air) + swing - (0.08 if duck_t > 0.0 else 0.0), -0.5)
			a.visible = abs(cam.rotation.y) < 0.6

	# the canyon stops following you near its end, so the road really ends at the cliff
	var gz: float = max(pz - 60.0, -LEVEL_LEN + 130.0)
	ground.position = Vector3(0, 0, gz)
	road.position = Vector3(0, 0.01, gz)
	for w in side_walls:
		# hop in whole repeats so the rugged shape stays put on screen
		w.position.z = ceilf(gz / WALL_P) * WALL_P
	water.position = Vector3(0, 0, pz - 60)
	wall.position = Vector3(0, 0, pz + chase)
	wave.position = Vector3(0, 0, pz + chase + 4.0)
	clouds.position = Vector3(0, 0, pz * 0.97)
	for pieces in smoke_cols:
		for k in pieces.size():
			var b3: MeshInstance3D = pieces[k][0]
			b3.position.x += (sin(tt * 0.5 + pieces[k][1]) * 0.6 + 0.3) * dt
			b3.scale.x = b3.scale.z * (1.0 + 0.08 * sin(tt * 0.7 + pieces[k][1]))

# ================================================================ settings, controls, pause, dev menu
# Settings are saved in user://style.cfg: the look, detail, difficulty and next-level order in
# [look] (as before), everything else in [settings]. All of it is built in code like the rest.
const SETTINGS_FILE := "user://style.cfg"
const SET_DEFAULTS := {
	"volume": 1.0,              # everything
	"music_volume": 1.0,        # the stage music (music.gd)
	"sfx_volume": 1.0,          # rumble, breathing, heartbeat
	"haptics": true,
	"haptic_strength": 1.0,
	"shake": 1.0,
	"flashes": 1.0,
	"show_fps": false,
	"text_size": 1.0,           # 1.0, 1.15 or 1.3
	"auto_pause": true,
	"resume_countdown": true,   # 3-2-1 before a run carries on after a pause
	"buttons": "auto",          # on-screen buttons: auto (touch screens), show, hide
	"button_opacity": 1.0,
	"fade_idle": true,          # the buttons fade back while you're not touching them
	"left_handed": false,       # steer on the right, jump/duck on the left
	"look_buttons": "behind",   # off, behind (one button above jump), all (adds look left/right)
	"swipe": true,
	"swipe_dist": 55.0,         # px a finger must travel before a swipe counts
	"motion": "off",            # off, tilt (steer by tilting), look (gyro look around)
	"tilt_sens": 1.0,
	"tilt_dead": 3.0,           # degrees of tilt ignored around centre
	"tilt_invert": false,
	"tilt_auto": true,          # recentre the tilt at the start of every run
	"tilt_zero": 0.0,           # calibrated neutral angle
	"gyro_sens": 1.0,
	"dev_unlocked": false,
	"rotation": "auto",         # auto (turns with the phone, locked during a run), portrait, landscape
}
const LEVEL_NAMES := {"quake": "Level: Valley collapse", "tsunami": "Level: Tsunami", "sky": "Level: Wingsuit skydive", "bike": "Level: Volcano escape", "car": "Level: The road home"}
const STYLE_ORDER := ["cel", "ps1", "pastel", "retro"]
const STYLE_NAMES := {"cel": "Cel shaded", "ps1": "PS1 / N64", "pastel": "Soft pastel", "retro": "90s retro"}
const ACT := {"l": "js_left", "r": "js_right", "u": "js_up", "d": "js_down"}
var S := SET_DEFAULTS.duplicate()
var fx_shake := 1.0
var fx_flash := 1.0
var settings_btn: Button
var dev_btn: Button
var build_label: Label
var touch_ui := DisplayServer.is_touchscreen_available() or OS.has_feature("mobile")
var pad_nav := false            # last input was a keyboard or gamepad: show focus, navigate menus
var start_frame := -1

# command-line test flags, plus any the dev menu set before reloading the scene
static func _args() -> PackedStringArray:
	var a := OS.get_cmdline_user_args()
	if Engine.has_meta("dev_flags"):
		a.append_array(PackedStringArray(Engine.get_meta("dev_flags")))
	return a

# test flags work in debug builds, from the dev menu, or once the dev menu is unlocked
static func _dev_ok() -> bool:
	return OS.is_debug_build() or Engine.has_meta("dev_flags") or bool(Engine.get_meta("dev_unlocked", false))

func _save_settings(extra: Dictionary = {}) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_FILE)
	cfg.set_value("look", "style", style)
	cfg.set_value("look", "lite", lite)
	cfg.set_value("look", "ultra", ultra)
	cfg.set_value("look", "difficulty", diff_base if loop_n > 0 else difficulty)
	cfg.set_value("look", "surprise", surprise)
	for k in extra:
		cfg.set_value("look", k, extra[k])
	for k in S:
		cfg.set_value("settings", k, S[k])
	cfg.save(SETTINGS_FILE)

func _apply_settings() -> void:
	fx_shake = float(S.shake)
	fx_flash = float(S.flashes)
	var v := float(S.volume)
	AudioServer.set_bus_mute(0, v <= 0.001)
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(v, 0.001)))
	music.volume = float(S.music_volume)
	audio.volume_db = linear_to_db(maxf(float(S.sfx_volume), 0.0001))
	Engine.set_meta("dev_unlocked", bool(S.dev_unlocked))
	if fps_label:
		fps_label.visible = bool(S.show_fps)
	_apply_text_size()
	_layout_move_btns()
	var a := float(S.button_opacity)
	for b in move_btns:
		b.modulate.a = a
	for c in look_row.get_children():
		c.modulate.a = a
	if dev_btn:
		dev_btn.visible = _dev_ok()

func _show_buttons() -> bool:
	match str(S.buttons):
		"show":
			return true
		"hide":
			return false
	return touch_ui    # auto: on touch screens, until a keyboard or gamepad takes over

# right-handed: steer bottom-left, jump/duck right. Left-handed mirrors it.
func _layout_move_btns() -> void:
	if move_btns.size() < 4:
		return
	var spec := [[0.0, 24.0, 290.0], [0.0, 330.0, 290.0], [1.0, -424.0, 400.0], [1.0, -424.0, 400.0]]
	var lh := bool(S.left_handed)
	for i in 4:
		var sp: Array = spec[(1 - i) if (lh and i < 2) else i]
		var ax: float = sp[0]
		var x: float = sp[1]
		if lh:
			ax = 1.0 - ax
			x = -(x + sp[2])
		var b: Button = move_btns[i]
		b.anchor_left = ax
		b.anchor_right = ax
		b.offset_left = x
		b.offset_right = x + sp[2]
	if look_row != null:
		var jb: Button = move_btns[2]
		look_row.anchor_left = jb.anchor_left
		look_row.anchor_right = jb.anchor_left
		look_row.anchor_top = 1.0
		look_row.anchor_bottom = 1.0
		look_row.offset_left = jb.offset_left
		look_row.offset_right = jb.offset_right
		look_row.offset_top = jb.offset_top - 136.0
		look_row.offset_bottom = jb.offset_top - 20.0
		# hug the outer edge, nearest the thumb's resting place
		(look_row as HBoxContainer).alignment = BoxContainer.ALIGNMENT_BEGIN if lh else BoxContainer.ALIGNMENT_END

# ---------------------------------------------------------------- input map (keyboard + gamepad)
func _setup_input() -> void:
	var defs := {
		"js_left": [["k", KEY_LEFT], ["k", KEY_A], ["j", JOY_BUTTON_DPAD_LEFT]],
		"js_right": [["k", KEY_RIGHT], ["k", KEY_D], ["j", JOY_BUTTON_DPAD_RIGHT]],
		"js_up": [["k", KEY_UP], ["k", KEY_W], ["k", KEY_SPACE], ["j", JOY_BUTTON_A], ["j", JOY_BUTTON_DPAD_UP], ["a", JOY_AXIS_LEFT_Y, -1.0]],
		"js_down": [["k", KEY_DOWN], ["k", KEY_S], ["k", KEY_CTRL], ["j", JOY_BUTTON_B], ["j", JOY_BUTTON_DPAD_DOWN], ["a", JOY_AXIS_LEFT_Y, 1.0]],
		"js_look_left": [["k", KEY_Q], ["j", JOY_BUTTON_LEFT_SHOULDER]],
		"js_look_right": [["k", KEY_E], ["j", JOY_BUTTON_RIGHT_SHOULDER]],
		"js_look_back": [["k", KEY_X], ["j", JOY_BUTTON_Y]],
		"js_pause": [["k", KEY_ESCAPE], ["k", KEY_P], ["j", JOY_BUTTON_START]],
		"js_dev": [["k", KEY_F1], ["k", KEY_QUOTELEFT], ["j", JOY_BUTTON_BACK]],
	}
	for act in defs:
		if InputMap.has_action(act):
			InputMap.erase_action(act)
		InputMap.add_action(act, 0.6)
		for d in defs[act]:
			var ev: InputEvent
			match d[0]:
				"k":
					ev = InputEventKey.new()
					ev.physical_keycode = d[1]
				"j":
					ev = InputEventJoypadButton.new()
					ev.button_index = d[1]
				"a":
					ev = InputEventJoypadMotion.new()
					ev.axis = d[1]
					ev.axis_value = d[2]
			ev.device = -1
			InputMap.action_add_event(act, ev)

func _h(k: String) -> bool:
	return held[k] or sw_hold[k] or sw_pulse[k] > 0.0 or Input.is_action_pressed(ACT[k])

# steering, -1..1: buttons/keys/swipes are full lock; otherwise the gamepad stick or the tilt
func _steer() -> float:
	var d := 0.0
	if _h("l"):
		d -= 1.0
	if _h("r"):
		d += 1.0
	if d != 0.0:
		return d
	var jx := 0.0
	for id in Input.get_connected_joypads():
		var v := Input.get_joy_axis(id, JOY_AXIS_LEFT_X)
		if absf(v) > absf(jx):
			jx = v
	if absf(jx) > 0.18:
		return signf(jx) * minf(1.0, (absf(jx) - 0.18) / 0.7)
	return tilt_v

func _look_action() -> int:
	if Input.is_action_pressed("js_look_back"):
		return 2
	if Input.is_action_pressed("js_look_left"):
		return -1
	if Input.is_action_pressed("js_look_right"):
		return 1
	return 0

func _note_input_kind(e: InputEvent) -> void:
	if e is InputEventKey or e is InputEventJoypadButton or (e is InputEventJoypadMotion and absf(e.axis_value) > 0.5):
		if not pad_nav:
			pad_nav = true
			focus_sb.border_color.a = 1.0
		touch_ui = false
		if get_viewport().gui_get_focus_owner() == null:
			_focus_default.call_deferred()
	elif (e is InputEventScreenTouch or e is InputEventMouseButton) and e.device != InputEvent.DEVICE_ID_EMULATION:
		if pad_nav:
			pad_nav = false
			focus_sb.border_color.a = 0.0
		if e is InputEventScreenTouch:
			touch_ui = true

func _unhandled_input(e: InputEvent) -> void:
	if e.is_echo():
		return
	if e.is_action_pressed("js_dev"):
		if dev_box.visible:
			_back_ov()
		elif _dev_ok():
			_open_dev()
		get_viewport().set_input_as_handled()
		return
	var pause_k := e.is_action_pressed("js_pause")
	if pause_k or e.is_action_pressed("ui_cancel"):
		var done := true
		if ov_stack.size() > 0:
			_back_ov()
		elif pause_k and _can_pause_now():
			_pause()
		else:
			done = false
		if done:
			get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_WINDOW_FOCUS_OUT]:
		if S.auto_pause and menu_box != null and _can_pause_now():
			_pause()

# ---------------------------------------------------------------- tilt steering
var tilt_v := 0.0               # -1..1 steering from tilt
var tilt_raw := 0.0             # degrees, right edge down is positive
var tilt_ok := false            # a motion sensor is reporting
var acc_lp := Vector3.ZERO

func _update_tilt(dt: float) -> void:
	var a := Input.get_gravity()
	if a.length_squared() < 0.01:
		a = Input.get_accelerometer()
	tilt_ok = a.length_squared() > 0.01
	if not tilt_ok:
		tilt_v = 0.0
		return
	acc_lp = a if acc_lp == Vector3.ZERO else acc_lp.lerp(a, 1.0 - exp(-dt * 12.0))
	# roll around the phone's long axis, the same whether it's held upright or tipped back
	tilt_raw = rad_to_deg(atan2(acc_lp.x, Vector2(acc_lp.y, acc_lp.z).length()))
	if S.motion != "tilt":
		tilt_v = 0.0
		return
	var ang := tilt_raw - float(S.tilt_zero)
	if S.tilt_invert:
		ang = -ang
	var dead := float(S.tilt_dead)
	var full := maxf(dead + 2.0, 22.0 / float(S.tilt_sens))
	tilt_v = signf(ang) * clampf((absf(ang) - dead) / (full - dead), 0.0, 1.0)

func _calibrate_tilt() -> void:
	if tilt_ok:
		S.tilt_zero = snappedf(tilt_raw, 0.1)

func _ask_motion_permission() -> void:
	# iOS Safari only sends motion events after the page asks
	if OS.has_feature("web"):
		JavaScriptBridge.eval("if (typeof DeviceMotionEvent !== 'undefined' && DeviceMotionEvent.requestPermission) { DeviceMotionEvent.requestPermission().catch(function(){}); }")

# ---------------------------------------------------------------- haptics
func _buzz(ms: int, amp: float = -1.0) -> void:
	if not S.haptics:
		return
	var k := float(S.haptic_strength)
	Input.vibrate_handheld(int(ms * (0.5 + 0.5 * k)), clampf((1.0 if amp < 0.0 else amp) * k, 0.05, 1.0))

# ---------------------------------------------------------------- pause
func _can_pause() -> bool:
	return menu_box != null and not menu_box.visible and state != "menu" and not get_tree().paused

func _pause() -> void:
	# pausing again during the 3-2-1 goes straight back to the pause screen
	if resume_t > 0.0 and get_tree().paused:
		resume_t = -1.0
		count_label.visible = false
		_open_ov(pause_box)
		_pause_refresh()
		return
	if not _can_pause():
		return
	get_tree().paused = true
	for k in held:
		held[k] = false
	swipes.clear()
	_swipe_refresh()
	look_dir = 0
	_pause_refresh()
	pause_restart.visible = tour < 0
	pause_dev.visible = _dev_ok()
	_open_ov(pause_box)

func _unpause() -> void:
	get_tree().paused = false
	resume_t = -1.0
	if count_label != null:
		count_label.visible = false
	# you've probably re-gripped the phone (or unfolded it): tilt starts from how you hold it now
	if S.motion == "tilt" and S.tilt_auto:
		_calibrate_tilt()
	for b in ov_stack:
		b.visible = false
	ov_stack.clear()

# ---------------------------------------------------------------- overlays
var ov_root: Control
var ov_stack: Array = []        # open overlays, top one last
var ov_hint: Label
var ov_hint_t := 0.0
var focus_sb: StyleBoxFlat
var pause_box: Control
var pause_sub: Label
var pause_restart: Button
var pause_dev: Button
var settings_box: Control
var set_tabs := {}              # tab name -> [tab button, content VBox]
var set_tab := "game"
var set_rows: Array = []        # [row, value button or label, value Callable, show Callable, live]
var dev_box: Control
var dev_rows: Control
var dev_input_label: Label
var dev_input := bool(Engine.get_meta("dev_input", false))
var dev_confirm_t := 0.0
var build_taps := 0
var build_tap_t := 0.0

func _overlay_open() -> bool:
	return ov_stack.size() > 0

func _open_ov(box: Control) -> void:
	for b in ov_stack:
		b.visible = false
	ov_stack.erase(box)
	ov_stack.append(box)
	box.visible = true
	_reset_confirms()
	_refresh_rows()
	_focus_first(box)

func _back_ov() -> void:
	if ov_stack.is_empty():
		return
	var top: Control = ov_stack.pop_back()
	top.visible = false
	if top == pause_box:
		_resume()
		return
	if top == end_box:
		menu_box.visible = true
	if top == ob_box and not onboarded:
		onboarded = true
		_save_progress()
	if ov_stack.size() > 0:
		var under: Control = ov_stack.back()
		under.visible = true
		_focus_first(under)
	else:
		_focus_default()

func _focus_default() -> void:
	if not pad_nav:
		return
	if ov_stack.size() > 0:
		_focus_first(ov_stack.back())
	elif menu_box.visible and play_btn.is_visible_in_tree():
		play_btn.grab_focus()

func _focus_first(n: Node) -> bool:
	if not pad_nav:
		return false
	for c in n.get_children():
		if c is Control and not c.visible:
			continue
		if c is Button and c.focus_mode != Control.FOCUS_NONE and not c.disabled:
			c.grab_focus()
			return true
		if _focus_first(c):
			return true
	return false

func _hint(text: String) -> void:
	ov_hint.text = text
	ov_hint_t = 2.2

func _sb(bg: Color, radius: int, border: Color = Color(0, 0, 0, 0), bw: int = 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.border_color = border
	s.set_border_width_all(bw)
	s.content_margin_left = 24
	s.content_margin_right = 24
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	return s

func _focusable(b: Button) -> void:
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_stylebox_override("focus", focus_sb)

# a big rounded overlay button
func _obtn(text: String, w: float = 0.0, h: float = 120.0, accent: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(w, h)
	b.add_theme_font_size_override("font_size", 44)
	var fg := Color8(22, 12, 5) if accent else Color(1.0, 0.94, 0.84)
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(k, fg)
	var bg := Color8(232, 120, 46) if accent else Color(0.16, 0.11, 0.08, 0.92)
	b.add_theme_stylebox_override("normal", _sb(bg, 28))
	b.add_theme_stylebox_override("hover", _sb(bg.lightened(0.06), 28))
	b.add_theme_stylebox_override("pressed", _sb(Color(0.91, 0.47, 0.18, 0.9) if not accent else bg.darkened(0.15), 28))
	b.add_theme_stylebox_override("disabled", _sb(Color(bg, 0.4), 28))
	b.mouse_filter = Control.MOUSE_FILTER_PASS
	_focusable(b)
	return b

# [box, scroll content VBox]: a full-screen dimmed panel with a title and a scrolling body
func _ov_panel(title: String, top: float) -> Array:
	var box := Control.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.visible = false
	ov_root.add_child(box)
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.offset_left = -4000
	dim.offset_top = -4000
	dim.offset_right = 4000
	dim.offset_bottom = 4000
	dim.color = Color(0.03, 0.02, 0.015, 0.9)
	box.add_child(dim)
	var t := Label.new()
	t.text = title
	t.set_anchors_preset(Control.PRESET_TOP_WIDE)
	t.offset_top = 70
	t.offset_bottom = 190
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_font_size_override("font_size", 84)
	t.add_theme_color_override("font_color", Color8(246, 233, 210))
	t.add_theme_color_override("font_outline_color", Color8(20, 12, 6))
	t.add_theme_constant_override("outline_size", 18)
	box.add_child(t)
	_fit_label(t, 84, 1000.0)
	var sc := ScrollContainer.new()
	sc.set_anchors_preset(Control.PRESET_FULL_RECT)
	sc.offset_left = 50
	sc.offset_right = -50
	sc.offset_top = top
	sc.offset_bottom = -230
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.follow_focus = true
	sc.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	var bar := sc.get_v_scroll_bar()
	bar.custom_minimum_size.x = 14
	bar.add_theme_stylebox_override("scroll", _sb(Color(1, 1, 1, 0.06), 7))
	bar.add_theme_stylebox_override("grabber", _sb(Color(1.0, 0.94, 0.84, 0.35), 7))
	bar.add_theme_stylebox_override("grabber_highlight", _sb(Color(1.0, 0.94, 0.84, 0.5), 7))
	bar.add_theme_stylebox_override("grabber_pressed", _sb(Color(1.0, 0.94, 0.84, 0.6), 7))
	box.add_child(sc)
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 14)
	sc.add_child(vb)
	return [box, vb]

func _ov_footer(box: Control) -> HBoxContainer:
	var hb := HBoxContainer.new()
	hb.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	hb.offset_left = 50
	hb.offset_right = -50
	hb.offset_top = -200
	hb.offset_bottom = -60
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 30)
	box.add_child(hb)
	return hb

func _header(parent: Control, text: String, show_fn: Callable = Callable()) -> void:
	var l := Label.new()
	l.text = text.to_upper()
	l.custom_minimum_size.y = 84
	l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_ts(l, 32)
	l.add_theme_color_override("font_color", Color8(240, 150, 80))
	parent.add_child(l)
	if show_fn.is_valid():
		set_rows.append([l, null, Callable(), show_fn, false])

func _note(parent: Control, text: String, show_fn: Callable = Callable(), value_fn: Callable = Callable()) -> void:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ts(l, 32)
	l.add_theme_color_override("font_color", Color(1.0, 0.94, 0.84, 0.62))
	parent.add_child(l)
	set_rows.append([l, l, value_fn, show_fn, value_fn.is_valid()])

# one setting: label on the left, < value > on the right. Tap the value (or press accept) to step
# forward, left/right on a keyboard or gamepad steps either way.
func _row(parent: Control, label: String, value_fn: Callable, step_fn: Callable, show_fn: Callable = Callable()) -> void:
	var row := PanelContainer.new()
	row.add_theme_stylebox_override("panel", _sb(Color(0.12, 0.085, 0.06, 0.7), 24))
	row.custom_minimum_size.y = 118
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	row.add_child(hb)
	var lab := Label.new()
	lab.text = label
	lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ts(lab, 38)
	lab.add_theme_color_override("font_color", Color(1.0, 0.94, 0.84))
	hb.add_child(lab)
	var step := func(d: int):
		step_fn.call(d)
		_settings_changed()
	var val := Button.new()
	for d in [-1, 1]:
		var a := Button.new()
		a.icon = _arrow_tex(Vector2(d, 0))
		a.expand_icon = true
		a.custom_minimum_size = Vector2(92, 92)
		a.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		a.focus_mode = Control.FOCUS_NONE
		a.mouse_filter = Control.MOUSE_FILTER_PASS
		a.add_theme_stylebox_override("normal", _sb(Color(1, 1, 1, 0.06), 46))
		a.add_theme_stylebox_override("hover", _sb(Color(1, 1, 1, 0.1), 46))
		a.add_theme_stylebox_override("pressed", _sb(Color(0.91, 0.47, 0.18, 0.7), 46))
		a.add_theme_color_override("icon_normal_color", Color(1.0, 0.94, 0.84, 0.85))
		a.add_theme_color_override("icon_pressed_color", Color(1, 1, 1))
		a.add_theme_color_override("icon_hover_color", Color(1.0, 0.94, 0.84))
		a.pressed.connect(func(): step.call(d))
		if d < 0:
			hb.add_child(a)
			hb.add_child(val)
		else:
			hb.add_child(a)
	val.custom_minimum_size = Vector2(300, 100)
	val.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	val.clip_text = true
	val.mouse_filter = Control.MOUSE_FILTER_PASS
	_ts(val, 38)
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		val.add_theme_color_override(k, Color8(250, 190, 120))
	var clear := StyleBoxEmpty.new()
	for k in ["normal", "hover", "pressed"]:
		val.add_theme_stylebox_override(k, clear)
	_focusable(val)
	val.pressed.connect(func(): step.call(1))
	val.gui_input.connect(func(e: InputEvent):
		if e.is_action_pressed("ui_left"):
			step.call(-1)
			val.accept_event()
		elif e.is_action_pressed("ui_right"):
			step.call(1)
			val.accept_event())
	parent.add_child(row)
	set_rows.append([row, val, value_fn, show_fn, false])

func _row_bool(parent: Control, label: String, key: String, show_fn: Callable = Callable()) -> void:
	_row(parent, label, func(): return "On" if S[key] else "Off", func(_d: int): S[key] = not S[key], show_fn)

func _row_choice(parent: Control, label: String, key: String, values: Array, names: Array, show_fn: Callable = Callable()) -> void:
	_row(parent, label, func(): return names[maxi(0, values.find(S[key]))],
		func(d: int): S[key] = values[posmod(maxi(0, values.find(S[key])) + d, values.size())], show_fn)

func _row_range(parent: Control, label: String, key: String, lo: float, hi: float, stp: float, fmt: Callable, show_fn: Callable = Callable()) -> void:
	_row(parent, label, func(): return fmt.call(float(S[key])),
		func(d: int): S[key] = clampf(snappedf(float(S[key]) + d * stp, stp), lo, hi), show_fn)

func _row_action(parent: Control, label: String, btn_text: String, fn: Callable, show_fn: Callable = Callable()) -> Button:
	var row := PanelContainer.new()
	row.add_theme_stylebox_override("panel", _sb(Color(0.12, 0.085, 0.06, 0.7), 24))
	row.custom_minimum_size.y = 118
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	var hb := HBoxContainer.new()
	row.add_child(hb)
	var lab := Label.new()
	lab.text = label
	lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ts(lab, 38)
	lab.add_theme_color_override("font_color", Color(1.0, 0.94, 0.84))
	hb.add_child(lab)
	var b := _obtn(btn_text, 330, 96)
	b.add_theme_font_size_override("font_size", 36)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if fn.is_valid():
		b.pressed.connect(fn)
	hb.add_child(b)
	parent.add_child(row)
	set_rows.append([row, null, Callable(), show_fn, false])
	return b

func _pct(v: float) -> String:
	return "%d%%" % int(round(v * 100.0))

func _settings_changed() -> void:
	_apply_settings()
	_save_settings()
	_refresh_rows()

func _refresh_rows() -> void:
	for r in set_rows:
		if r[3].is_valid():
			r[0].visible = r[3].call()
		if r[1] != null and r[2].is_valid() and not r[4]:
			r[1].text = str(r[2].call())
	for f in set_sync:
		f.call()

# ---------------------------------------------------------------- build the overlays
func _build_overlays() -> void:
	var cl := CanvasLayer.new()
	cl.layer = 5
	add_child(cl)
	var full := Control.new()
	full.set_anchors_preset(Control.PRESET_FULL_RECT)
	full.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cl.add_child(full)
	ov_root = Control.new()
	ov_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	full.add_child(ov_root)
	focus_sb = StyleBoxFlat.new()
	focus_sb.draw_center = false
	focus_sb.set_border_width_all(6)
	focus_sb.set_corner_radius_all(28)
	focus_sb.border_color = Color(1.0, 0.8, 0.45, 0.0)
	focus_sb.expand_margin_left = 4
	focus_sb.expand_margin_right = 4
	focus_sb.expand_margin_top = 4
	focus_sb.expand_margin_bottom = 4
	_layout_ui()
	# the main menu can be driven with a keyboard or gamepad too
	for b in [play_btn, level_btn, diff_btn, settings_btn, extras_btn, update_btn, dev_btn]:
		_focusable(b)
	_build_pause()
	_build_settings()
	_build_dev()
	_build_end()
	_build_extras()
	_build_onboard()
	count_label = Label.new()
	count_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	count_label.add_theme_font_size_override("font_size", 280)
	count_label.add_theme_color_override("font_color", Color8(246, 233, 210))
	count_label.add_theme_color_override("font_outline_color", Color8(20, 12, 6))
	count_label.add_theme_constant_override("outline_size", 32)
	count_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	count_label.visible = false
	ov_root.add_child(count_label)
	ov_hint = Label.new()
	ov_hint.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	ov_hint.offset_top = -330
	ov_hint.offset_bottom = -240
	ov_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ov_hint.add_theme_font_size_override("font_size", 40)
	ov_hint.add_theme_color_override("font_color", Color8(246, 233, 210))
	ov_hint.add_theme_color_override("font_outline_color", Color8(20, 12, 6))
	ov_hint.add_theme_constant_override("outline_size", 12)
	ov_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ov_root.add_child(ov_hint)
	dev_input_label = Label.new()
	dev_input_label.position = Vector2(30, 170)
	dev_input_label.add_theme_font_size_override("font_size", 28)
	dev_input_label.add_theme_color_override("font_color", Color(0.6, 1.0, 0.6))
	dev_input_label.add_theme_stylebox_override("normal", _sb(Color(0, 0, 0, 0.55), 12))
	dev_input_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dev_input_label.visible = false
	ov_root.add_child(dev_input_label)

func _build_pause() -> void:
	pause_box = Control.new()
	pause_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_box.visible = false
	ov_root.add_child(pause_box)
	_dim(pause_box, 0.55)
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_box.add_child(cc)
	var card := _card()
	cc.add_child(card)
	var vb := VBoxContainer.new()
	vb.custom_minimum_size.x = 700
	vb.add_theme_constant_override("separation", 24)
	card.add_child(vb)
	vb.add_child(_big_title("PAUSED", 84))
	pause_sub = _text("", 40, Color8(240, 222, 196), false)
	vb.add_child(pause_sub)
	# where you stand: hearts, how far along, your best
	var st := HBoxContainer.new()
	st.alignment = BoxContainer.ALIGNMENT_CENTER
	st.add_theme_constant_override("separation", 8)
	vb.add_child(st)
	var heart := _heart_tex()
	for i in MAX_HEALTH:
		var h := TextureRect.new()
		h.texture = heart
		h.custom_minimum_size = Vector2(46, 46)
		h.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		h.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		st.add_child(h)
		pause_hearts.append(h)
	pause_stat = _text("", 36, Color8(250, 190, 120), false)
	st.add_child(pause_stat)
	var gap := Control.new()
	gap.custom_minimum_size.y = 6
	vb.add_child(gap)
	var resume := _obtn("RESUME", 0, 150, true)
	resume.add_theme_font_size_override("font_size", 64)
	resume.pressed.connect(_resume)
	vb.add_child(resume)
	pause_restart = _obtn("Restart level")
	_confirm(pause_restart, "Restart level", "Tap again to restart", func():
		_go_home()
		_start())
	vb.add_child(pause_restart)
	var stb := _obtn("Settings")
	stb.pressed.connect(func(): _open_settings("controls"))
	vb.add_child(stb)
	pause_dev = _obtn("Developer")
	pause_dev.pressed.connect(_open_dev)
	vb.add_child(pause_dev)
	var quit := _obtn("Quit to menu")
	_confirm(quit, "Quit to menu", "Tap again to quit", _go_home)
	vb.add_child(quit)

func _open_settings(tab: String) -> void:
	_set_tab(tab)
	_open_ov(settings_box)

func _set_tab(tab: String) -> void:
	set_tab = tab
	for k in set_tabs:
		var on: bool = k == tab
		set_tabs[k][1].visible = on
		var b: Button = set_tabs[k][0]
		var bg := Color8(232, 120, 46) if on else Color(0.16, 0.11, 0.08, 0.92)
		b.add_theme_stylebox_override("normal", _sb(bg, 28))
		b.add_theme_stylebox_override("hover", _sb(bg.lightened(0.06), 28))
		for c in ["font_color", "font_hover_color", "font_focus_color"]:
			b.add_theme_color_override(c, Color8(22, 12, 5) if on else Color(1.0, 0.94, 0.84))
	_refresh_rows()

func _build_settings() -> void:
	var p := _ov_panel("SETTINGS", 340)
	settings_box = p[0]
	var body: VBoxContainer = p[1]
	var tabs := HBoxContainer.new()
	tabs.set_anchors_preset(Control.PRESET_TOP_WIDE)
	tabs.offset_left = 50
	tabs.offset_right = -50
	tabs.offset_top = 210
	tabs.offset_bottom = 310
	tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	tabs.add_theme_constant_override("separation", 20)
	settings_box.add_child(tabs)
	for t in [["game", "Game"], ["controls", "Controls"], ["display", "Display"]]:
		var b := _obtn(t[1], 300, 100)
		b.add_theme_font_size_override("font_size", 40)
		b.pressed.connect(func(): _set_tab(t[0]))
		tabs.add_child(b)
		var vb := VBoxContainer.new()
		vb.add_theme_constant_override("separation", 14)
		body.add_child(vb)
		set_tabs[t[0]] = [b, vb]
	var mobile := func(): return OS.has_feature("mobile")
	var g: VBoxContainer = set_tabs.game[1]
	_header(g, "Gameplay")
	_row(g, "Difficulty", func(): return DIFF_NAMES[diff_base if loop_n > 0 else difficulty], func(d: int):
		difficulty = posmod((diff_base if loop_n > 0 else difficulty) + d, DIFF_NAMES.size())
		diff_base = difficulty
		_update_level_btn())
	_row_seg(g, "Next level", ["In order", "Surprise me"], func(): return 1 if surprise else 0, func(i: int): surprise = i == 1)
	_row_switch(g, "Pause when the app is in the background", "auto_pause")
	_row_switch(g, "3-2-1 countdown when you resume", "resume_countdown")
	_header(g, "Sound & vibration")
	_row_slider(g, "Volume", "volume", 0.0, 1.0, 0.05, _pct)
	_row_slider(g, "Music volume", "music_volume", 0.0, 1.0, 0.05, _pct)
	_row_slider(g, "SFX volume", "sfx_volume", 0.0, 1.0, 0.05, _pct)
	_row_switch(g, "Vibration", "haptics")
	_row_slider(g, "Vibration strength", "haptic_strength", 0.25, 1.0, 0.05, _pct, func(): return S.haptics)
	_header(g, "Reset")
	var rb := _row_action(g, "Put every setting back to how it started", "Reset", Callable())
	_confirm(rb, "Reset", "Sure?", func():
		var keep := {"dev_unlocked": S.dev_unlocked, "tilt_zero": S.tilt_zero}
		S = SET_DEFAULTS.duplicate()
		S.merge(keep, true)
		_settings_changed()
		_hint("Settings reset"))

	var c: VBoxContainer = set_tabs.controls[1]
	_header(c, "On-screen buttons")
	_row_seg_key(c, "Buttons", "buttons", ["auto", "show", "hide"], ["Auto", "Show", "Hide"])
	_note(c, "Auto shows them on touch screens and hides them once you play with a keyboard or gamepad.", func(): return S.buttons == "auto")
	_row_seg_key(c, "Jump and duck on the", "left_handed", [false, true], ["Right", "Left"])
	_row_slider(c, "Button opacity", "button_opacity", 0.25, 1.0, 0.05, _pct)
	_row_switch(c, "Fade the buttons back while you're not touching them", "fade_idle")
	_row_seg_key(c, "Look buttons", "look_buttons", ["off", "behind", "all"], ["Off", "Behind", "All"])
	_note(c, "Behind sits just above jump. All adds look left and right beside it.", func(): return S.look_buttons != "off")
	_header(c, "Swipe")
	_row_switch(c, "Swipe controls", "swipe")
	_row_seg_key(c, "Swipe sensitivity", "swipe_dist", [90.0, 55.0, 32.0], ["Low", "Medium", "High"], func(): return S.swipe)
	_note(c, "Swipe anywhere off the buttons: left/right to steer, up to jump, down to duck. Keep your finger down to hold it.", func(): return S.swipe)
	_header(c, "Motion")
	_row_seg(c, "Motion controls", ["Off", "Tilt", "Look"], func(): return maxi(0, ["off", "tilt", "look"].find(S.motion)), func(i: int):
		S.motion = ["off", "tilt", "look"][i]
		if S.motion != "off":
			_ask_motion_permission()
		if S.motion == "tilt":
			_calibrate_tilt())
	_note(c, "Tilt the phone left and right to steer. Buttons and swipes still work and win over the tilt.", func(): return S.motion == "tilt")
	_note(c, "Turn the phone to look around; it drifts back to the road on its own.", func(): return S.motion == "look")
	_note(c, "", func(): return S.motion != "off", func():
		if not tilt_ok:
			return "No motion sensor is reporting on this device."
		if S.motion == "tilt":
			return "Tilt now %+.0f°   steering %+.2f" % [tilt_raw - float(S.tilt_zero), tilt_v]
		return "Motion sensor OK")
	_row_slider(c, "Tilt sensitivity", "tilt_sens", 0.5, 2.0, 0.05, func(v: float): return "%.2fx" % v, func(): return S.motion == "tilt")
	_row_slider(c, "Tilt dead zone", "tilt_dead", 0.0, 10.0, 1.0, func(v: float): return "%d°" % int(v), func(): return S.motion == "tilt")
	_row_switch(c, "Invert tilt", "tilt_invert", func(): return S.motion == "tilt")
	_row_switch(c, "Recentre at the start of each run", "tilt_auto", func(): return S.motion == "tilt")
	_row_action(c, "Hold the phone how you play, then", "Set centre", func():
		_calibrate_tilt()
		_settings_changed()
		_hint("Tilt centred" if tilt_ok else "No motion sensor found"), func(): return S.motion == "tilt")
	_row_slider(c, "Look sensitivity", "gyro_sens", 0.5, 2.0, 0.05, func(v: float): return "%.2fx" % v, func(): return S.motion == "look")
	_header(c, "Keyboard & gamepad")
	_note(c, "Steer: arrows, A/D or left stick\nJump: up, W, Space or (A)\nDuck: down, S, Ctrl or (B)\nLook: Q / E / X or LB / RB / (Y)\nPause: Esc, P or Start")
	_header(c, "Help")
	_row_action(c, "Pick buttons, swipe or tilt again", "Choose", func(): _open_onboard(Callable()))

	var dsp: VBoxContainer = set_tabs.display[1]
	_header(dsp, "Graphics")
	_row(dsp, "Look", func(): return STYLE_NAMES.get(style, "Cel shaded"), func(d: int):
		if not menu_box.visible:
			_hint("Change the look from the main menu")
			return
		Engine.set_meta("reopen_settings", "display")
		_save_and_reload("style", STYLE_ORDER[posmod(STYLE_ORDER.find(style) + d, STYLE_ORDER.size())]))
	_row_seg(dsp, "Detail", ["Light", "Full", "Ultra"], func(): return 0 if lite else (2 if ultra else 1), func(i: int):
		if i == (0 if lite else (2 if ultra else 1)):
			return
		if not menu_box.visible:
			_hint("Change the detail from the main menu")
			return
		lite = i == 0
		ultra = i == 2
		Engine.set_meta("reopen_settings", "display")
		_save_and_reload("lite", lite))
	_note(dsp, "Changing the look or detail reloads the game.", func(): return menu_box.visible)
	_header(dsp, "Text")
	_row_seg_key(dsp, "Text size", "text_size", [1.0, 1.15, 1.3], ["Default", "Large", "Larger"])
	_header(dsp, "Screen", mobile)
	_row_seg_key(dsp, "Screen rotation", "rotation", ["auto", "portrait", "landscape"], ["Auto", "Portrait", "Landscape"], mobile)
	_note(dsp, "Auto turns with the phone (and fills the big screen when a foldable is open), then stays put while you play.", func(): return OS.has_feature("mobile") and S.rotation == "auto")
	_header(dsp, "Comfort")
	_row_slider(dsp, "Screen shake", "shake", 0.0, 1.0, 0.05, _pct)
	_row_slider(dsp, "Flashes", "flashes", 0.25, 1.0, 0.05, _pct)
	_row_switch(dsp, "Show frame rate", "show_fps")

	var foot := _ov_footer(settings_box)
	var done := _obtn("Done", 500, 120, true)
	done.pressed.connect(_back_ov)
	foot.add_child(done)

# ---------------------------------------------------------------- dev menu
const DEV_WARPS := [
	["Valley: run", ["--autostart", "--nocine"]],
	["Valley: opening", ["--autostart"]],
	["Valley: cliff jump", ["--autostart", "--nocine", "--jump"]],
	["Valley: cave", ["--cave"]],
	["Underworld", ["--under"]],
	["Underworld: end", ["--underend"]],
	["Tsunami", ["--autostart", "--tsunami"]],
	["Tsunami: seaplane", ["--rescue"]],
	["The deep", ["--deep"]],
	["Skydive", ["--sky", "--autostart"]],
	["Skydive: rift", ["--sky", "--autostart", "--rift"]],
	["Skydive: chute", ["--skyend"]],
	["Sky end: quake", ["--skyend", "--endquake"]],
	["Sky end: tsunami", ["--skyend", "--endtsunami"]],
	["Space", ["--space"]],
	["Space: black hole", ["--spaceend"]],
	["Volcano bike", ["--bike", "--autostart"]],
	["Bike: geode", ["--bike", "--autostart", "--geode"]],
	["Bike: bigfoot", ["--bike", "--autostart", "--bigfoot"]],
	["Bike: ending", ["--bike", "--autostart", "--bikeend"]],
	["Road home (car)", ["--car", "--autostart"]],
	["Car: junction", ["--bike", "--autostart", "--carend"]],
	["Ending: home", ["--bike", "--autostart", "--carend", "--goleft"]],
	["Ending: coast", ["--bike", "--autostart", "--carend", "--goright"]],
	["Ending: doom", ["--bike", "--autostart", "--carend", "--stay"]],
	["Rainbow bridge", ["--rainbow"]],
	["Animation tour", ["--tour"]],
]

func _open_dev() -> void:
	if not _dev_ok():
		return
	_open_ov(dev_box)

func _dev_warp(flags: Array) -> void:
	Engine.set_meta("dev_flags", PackedStringArray(flags))
	get_tree().paused = false
	get_tree().reload_current_scene()

func _build_dev() -> void:
	var p := _ov_panel("DEVELOPER", 230)
	dev_box = p[0]
	var vb: VBoxContainer = p[1]
	_header(vb, "Tools")
	_row(vb, "God mode (no damage)", func(): return "On" if test_god else "Off", func(_d: int):
		test_god = not test_god
		Engine.set_meta("dev_god", test_god))
	_row_bool(vb, "Frame rate and draw calls", "show_fps")
	_row(vb, "Input readout", func(): return "On" if dev_input else "Off", func(_d: int):
		dev_input = not dev_input
		Engine.set_meta("dev_input", dev_input))
	_row(vb, "Game speed", func(): return "%sx" % str(Engine.time_scale), func(d: int):
		var sp := [0.25, 0.5, 1.0, 2.0, 4.0]
		var i := sp.find(Engine.time_scale)
		Engine.time_scale = sp[clampi((2 if i < 0 else i) + d, 0, sp.size() - 1)])
	var in_run := func(): return _in_run()
	_header(vb, "This run", in_run)
	var b1 := _row_action(vb, "Hearts", "Refill", func():
		health = max_hp()
		_hint("Hearts refilled"), in_run)
	b1.custom_minimum_size.x = 330
	_row_action(vb, "Take a hit", "Hit me", func():
		_unpause()
		invuln = 0.0
		var g := test_god
		test_god = false
		_hit(1, "The dev menu got you.")
		test_god = g, in_run)
	_row_action(vb, "End the run", "Die now", func():
		_unpause()
		_end(false, "The dev menu got you."), in_run)
	_header(vb, "Warp to (reloads the game)")
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	vb.add_child(grid)
	for w in DEV_WARPS:
		var b := _obtn(w[0], 0, 100)
		b.add_theme_font_size_override("font_size", 34)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func(): _dev_warp(w[1]))
		grid.add_child(b)
	_header(vb, "Saved data")
	_row_action(vb, "Reset all settings", "Reset", func():
		var keep := {"dev_unlocked": S.dev_unlocked}
		S = SET_DEFAULTS.duplicate()
		S.merge(keep, true)
		_settings_changed()
		_hint("Settings reset"))
	_row_action(vb, "Records, tips, the opening and the first-launch controls picker", "Clear", func():
		rec_best = {}
		rec_cleared = {}
		tips_seen = []
		onboarded = false
		cine_seen = false
		_save_progress()
		_update_level_btn()
		_hint("Progress cleared"))
	_row_action(vb, "Erase everything saved (look, difficulty, settings, records)", "Erase", func():
		var now := Time.get_ticks_msec() * 0.001
		if now - dev_confirm_t > 3.0:
			dev_confirm_t = now
			_hint("Tap Erase again to confirm")
			return
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_FILE))
		Engine.remove_meta("dev_unlocked")
		get_tree().paused = false
		get_tree().reload_current_scene())
	_row_action(vb, "Hide the developer menu again", "Lock", func():
		S.dev_unlocked = false
		_settings_changed()
		_update_level_btn()
		_back_ov(), func(): return S.dev_unlocked and not OS.is_debug_build())
	_header(vb, "About")
	_note(vb, "", Callable(), func():
		var vs := get_viewport().get_visible_rect().size
		return "Build %d (%s)\nGodot %s, %s renderer\n%s %s, screen %dx%d\nGamepads: %d   motion sensor: %s\nFlags: %s" % [
			GAME_BUILD, "debug" if OS.is_debug_build() else "release",
			Engine.get_version_info().string, RenderingServer.get_current_rendering_method(),
			OS.get_name(), OS.get_model_name(), int(vs.x), int(vs.y),
			Input.get_connected_joypads().size(), "yes" if tilt_ok else "no",
			" ".join(_args()) if _args().size() > 0 else "none"])
	var foot := _ov_footer(dev_box)
	var done := _obtn("Done", 500, 120, true)
	done.pressed.connect(_back_ov)
	foot.add_child(done)

func _on_build_tap(e: InputEvent) -> void:
	if not (e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT):
		return
	var now := Time.get_ticks_msec() * 0.001
	build_taps = build_taps + 1 if now - build_tap_t < 1.0 else 1
	build_tap_t = now
	if _dev_ok():
		if build_taps >= 3:
			build_taps = 0
			_open_dev()
	elif build_taps >= 7:
		S.dev_unlocked = true
		_settings_changed()
		_update_level_btn()
		_hint("Developer menu unlocked")
	elif build_taps >= 3:
		_hint("%d more taps" % (7 - build_taps))

# per frame, also while paused
func _update_overlays(dt: float) -> void:
	if ov_root == null:
		return
	ov_hint_t -= dt / maxf(Engine.time_scale, 0.01)
	ov_hint.modulate.a = clampf(ov_hint_t / 0.4, 0.0, 1.0)
	_update_countdown(dt)
	if ov_stack.size() > 0:
		for r in set_rows:
			if r[4] and r[0].is_visible_in_tree():
				r[1].text = str(r[2].call())
	if not get_tree().paused and Input.is_action_just_pressed("js_up") and Engine.get_process_frames() != start_frame and ov_stack.is_empty():
		_jump()
	dev_input_label.visible = dev_input
	if dev_input:
		var ks := ""
		for k in ["l", "r", "u", "d"]:
			ks += k.to_upper() if _h(k) else "-"
		var jy := 0.0
		for id in Input.get_connected_joypads():
			jy = Input.get_joy_axis(id, JOY_AXIS_LEFT_Y)
		dev_input_label.text = "held %s  steer %+.2f\nswipes %d  touch ui %s  pad nav %s\ntilt %+.1f° (zero %+.1f) -> %+.2f\ngyro %s\npads %d  stick y %+.2f  look %d\nstate %s  level %s  speed %sx" % [
			ks, _steer(), swipes.size(), str(touch_ui), str(pad_nav),
			tilt_raw, float(S.tilt_zero), tilt_v, str(Input.get_gyroscope().snappedf(0.01)),
			Input.get_connected_joypads().size(), jy, look_dir if look_dir != 0 else _look_action(),
			state, level, str(Engine.time_scale)]

# a menu picker: < value >. Tap the value to step forward; left/right on a keyboard or gamepad.
func _picker(parent: Control, y: float, step: Callable) -> Button:
	var mid := _btn("", 0.5, 0.5, -280, y, 560, 110)
	mid.add_theme_font_size_override("font_size", 36)
	mid.clip_text = true
	mid.pressed.connect(func(): step.call(1))
	mid.gui_input.connect(func(e: InputEvent):
		if e.is_action_pressed("ui_left"):
			step.call(-1)
			mid.accept_event()
		elif e.is_action_pressed("ui_right"):
			step.call(1)
			mid.accept_event())
	parent.add_child(mid)
	for d in [-1, 1]:
		var a := _btn("", 0.5, 0.5, -400.0 if d < 0 else 290.0, y, 110, 110)
		a.icon = _arrow_tex(Vector2(d, 0))
		a.expand_icon = true
		a.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		a.add_theme_color_override("icon_normal_color", Color(1.0, 0.94, 0.84, 0.9))
		a.add_theme_color_override("icon_pressed_color", Color(1.0, 0.94, 0.84, 1.0))
		a.add_theme_color_override("icon_hover_color", Color(1.0, 0.94, 0.84, 0.9))
		a.pressed.connect(func(): step.call(d))
		parent.add_child(a)
	return mid

func _cycle_level(d: int) -> void:
	retry_level = LEVEL_ORDER[posmod(LEVEL_ORDER.find(retry_level) + d, LEVEL_ORDER.size())]
	_update_level_btn()
	preview_dirty = true

# ---------------------------------------------------------------- screens: rotation, folding
# The game lays itself out for any shape: portrait on a phone or a foldable's outer screen,
# landscape on a foldable's inner screen or a tablet. In menus (and while paused) the screen turns
# with the phone; during a run it stays as it is, so tilting to steer can never flip it.
const OV_MAX_W := 1200.0        # overlay panels stay this wide (canvas units) on wide screens
var screen_shape := ""          # "portrait" / "landscape", from the window
var screen_size := Vector2.ZERO  # the window in real pixels: canvas units barely change when a foldable opens
var unlock_t := 0.0             # just after a fold, let the screen turn even mid-run
var orient_set := -1

func _screen_changed(vs: Vector2) -> void:
	var shape := "landscape" if vs.x > vs.y * 1.05 else "portrait"
	var px_size := Vector2(DisplayServer.window_get_size())
	var big := screen_size != Vector2.ZERO and (absf(px_size.x - screen_size.x) > screen_size.x * 0.12 or absf(px_size.y - screen_size.y) > screen_size.y * 0.12)
	var changed := screen_shape != "" and (shape != screen_shape or big)
	screen_shape = shape
	screen_size = px_size
	if not changed:
		return
	unlock_t = 1.0
	# the phone was folded, unfolded or turned: the safe area can settle a moment after the size,
	# so fit the UI again shortly, and give the player a breather if a run is on
	get_tree().create_timer(0.25).timeout.connect(_layout_ui)
	if OS.has_feature("mobile") and S.auto_pause and _can_pause_now():
		_pause()

func _update_orientation() -> void:
	unlock_t = maxf(0.0, unlock_t - get_process_delta_time())
	if not OS.has_feature("mobile"):
		return
	var o := DisplayServer.SCREEN_SENSOR
	match str(S.rotation):
		"portrait":
			o = DisplayServer.SCREEN_PORTRAIT
		"landscape":
			o = DisplayServer.SCREEN_SENSOR_LANDSCAPE
		_:
			if _in_run() and not get_tree().paused and unlock_t <= 0.0:
				o = DisplayServer.SCREEN_SENSOR_LANDSCAPE if screen_shape == "landscape" else DisplayServer.SCREEN_PORTRAIT
	if o != orient_set:
		orient_set = o
		DisplayServer.screen_set_orientation(o)

# ================================================================ run flow: progress, end card, onboarding
# Records (best % and cleared levels), whether you've seen the opening and the first-launch
# controls picker, and which one-time tips you've had, live in [progress] in the same file.
var rec_best := {}              # level key -> best % reached
var rec_cleared := {}           # level key -> true once finished
var onboarded := false          # the "how will you play?" screen has been seen
var tips_seen: Array = []       # one-time tips already shown: steer, jump, duck
var cur_lvl := ""               # the level being played (follows retry_level through a run)
var run_clock := 0.0             # seconds in this run, for the end card
var hud_a := 0.0                # movement buttons, faded in/out with whether you're in control
var hud_idle := 0.0             # seconds since you last touched an on-screen button
var look_side: Array = []       # the look left/right buttons (shown with look_buttons = all)
var prog_box: Control
var prog_fill: Panel
var prog_best: ColorRect
var tip_box: Control
var tip_label: Label
var tip_t := 0.0
var level_info: Label
var extras_btn: Button
var extras_box: Control
var end_box: Control
var end_title: Label
var end_why: Label
var end_area: Label
var end_bar: Control
var end_fill: Panel
var end_tick: ColorRect
var end_stats: Label
var end_badge: Label
var end_again: Button
var ob_box: Control
var ob_cards := {}
var ob_pick := "buttons"
var ob_then := Callable()
var pause_hearts: Array = []
var pause_stat: Label
var count_label: Label
var resume_t := -1.0
const RESUME_STEP := 0.6        # seconds per number of the 3-2-1
var set_sync: Array = []        # Callables that make a settings control match S
var confirm_btns: Array = []    # [button, label]: two-tap buttons, reset whenever a screen opens
var ts_nodes: Array = []        # [Control, base font size]: text that follows the text size setting
var sw_tex := {}
var knob_tex := {}

func _load_progress() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_FILE) != OK:
		return
	cine_seen = bool(cfg.get_value("progress", "cine_seen", false))
	onboarded = bool(cfg.get_value("progress", "onboarded", false))
	var b = cfg.get_value("progress", "best", {})
	rec_best = b if typeof(b) == TYPE_DICTIONARY else {}
	var c = cfg.get_value("progress", "cleared", {})
	rec_cleared = c if typeof(c) == TYPE_DICTIONARY else {}
	var t = cfg.get_value("progress", "tips", [])
	tips_seen = t if typeof(t) == TYPE_ARRAY else []

func _save_progress() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_FILE)
	cfg.set_value("progress", "cine_seen", cine_seen)
	cfg.set_value("progress", "onboarded", onboarded)
	cfg.set_value("progress", "best", rec_best)
	cfg.set_value("progress", "cleared", rec_cleared)
	cfg.set_value("progress", "tips", tips_seen)
	cfg.save(SETTINGS_FILE)

# records count only for real runs: not the tour, dev warps or god mode
func _records_on() -> bool:
	return tour < 0 and not Engine.has_meta("dev_flags") and not test_god

func _level_cleared(k: String) -> void:
	if not _records_on() or not LEVEL_ORDER.has(k):
		return
	rec_cleared[k] = true
	rec_best[k] = 100
	_save_progress()

func _level_title(k: String) -> String:
	return str(LEVEL_NAMES.get(k, "")).trim_prefix("Level: ")

func _record_text(k: String) -> String:
	if rec_cleared.get(k, false):
		return "Cleared"
	var b := int(rec_best.get(k, 0))
	return ("Best %d%%" % b) if b > 0 else "No record yet"

func _level_info_text(k: String) -> String:
	if rec_cleared.get(k, false):
		return "Cleared"
	var b := int(rec_best.get(k, 0))
	return ("Your best: %d%%" % b) if b > 0 else ""

func _in_run() -> bool:
	return menu_box != null and not menu_box.visible and state != "menu"

# you're actually steering: not a cutscene, the tour, a menu or a scripted moment
func _interactive() -> bool:
	return tour < 0 and _in_run() and state in ["play", "bike", "carrun"]

func _secret() -> bool:
	return space or under or deep

func _area_name() -> String:
	if space:
		return "Deep space"
	if under:
		return "The underworld"
	if deep:
		return "The deep"
	return _level_title(cur_lvl if cur_lvl != "" else retry_level)

# 0..1 along whatever you're on right now
func _run_progress() -> float:
	if bike_on:
		if car_mode:
			return clampf((bt - BIKE_LEN) / CAR_LEN, 0.0, 1.0)
		return clampf(bt / BIKE_LEN, 0.0, 1.0)
	if space:
		return clampf(dist / SPACE_LEN, 0.0, 1.0)
	if level == "sky":
		var alt: float = sky_alt() if state == "play" else chute_alt
		if state == "skyintro":
			alt = SKY_ALT0
		return clampf(1.0 - alt / SKY_ALT0, 0.0, 1.0)
	return clampf(dist / LEVEL_LEN, 0.0, 1.0)

func _progress_text() -> String:
	if level == "sky" and not space and not bike_on and state in ["play", "chute"]:
		return "ALT %d m" % int(maxf(0.0, sky_alt() if state == "play" else chute_alt))
	return "%d%%" % int(_run_progress() * 100.0)

func _run_info() -> Dictionary:
	return {"key": cur_lvl if cur_lvl != "" else retry_level, "prog": _run_progress(), "area": _area_name(), "eligible": not _secret()}

# the collapse (or wave) behind you: how close, 0 far .. 1 on your heels
func _danger() -> float:
	if state != "play" or bike_on or space or level == "sky":
		return 0.0
	return clampf(1.0 - (chase - 2.0) / 16.0, 0.0, 1.0)

func _fmt_time(t: float) -> String:
	var s := int(t)
	return "%d:%02d" % [s / 60, s % 60]

# ---------------------------------------------------------------- text helpers
func _ts(c: Control, base: int) -> void:
	ts_nodes.append([c, base])
	c.add_theme_font_size_override("font_size", int(base * float(S.text_size)))

func _apply_text_size() -> void:
	for t in ts_nodes:
		if is_instance_valid(t[0]):
			(t[0] as Control).add_theme_font_size_override("font_size", int(t[1] * float(S.text_size)))

# shrink a one-line label until it fits `avail` canvas units, starting from `base`
func _fit_label(l: Label, base: int, avail: float) -> void:
	var f := l.get_theme_font("font")
	var ol := l.get_theme_constant("outline_size")
	var fs := base
	while fs > 36 and f.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + ol * 2 > avail:
		fs -= 4
	l.add_theme_font_size_override("font_size", fs)

func _fit_title() -> void:
	if title_label != null and ui_root != null:
		_fit_label(title_label, 130, ui_root.size.x - 90.0)

func _flat(c: Color, radius: int, border: Color = Color(0, 0, 0, 0), bw: int = 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(radius)
	s.border_color = border
	s.set_border_width_all(bw)
	return s

func _card() -> PanelContainer:
	var card := PanelContainer.new()
	var sb := _sb(Color(0.07, 0.05, 0.035, 0.95), 40, Color(1.0, 0.92, 0.78, 0.16), 3)
	sb.content_margin_left = 54
	sb.content_margin_right = 54
	sb.content_margin_top = 44
	sb.content_margin_bottom = 54
	card.add_theme_stylebox_override("panel", sb)
	return card

func _dim(parent: Control, a: float) -> void:
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.offset_left = -4000
	dim.offset_top = -4000
	dim.offset_right = 4000
	dim.offset_bottom = 4000
	dim.color = Color(0.03, 0.02, 0.015, a)
	parent.add_child(dim)

func _big_title(text: String, size: int) -> Label:
	var t := Label.new()
	t.text = text
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_font_size_override("font_size", size)
	t.add_theme_color_override("font_color", Color8(246, 233, 210))
	t.add_theme_color_override("font_outline_color", Color8(20, 12, 6))
	t.add_theme_constant_override("outline_size", 18)
	return t

func _text(text: String, base: int, col: Color = Color(1.0, 0.94, 0.84), wrap: bool = true) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_color_override("font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ts(l, base)
	return l

# a button that needs a second tap within 3 s: for things you can't take back mid-run
func _confirm(b: Button, label: String, armed: String, fn: Callable) -> void:
	confirm_btns.append([b, label])
	b.pressed.connect(func():
		var now := Time.get_ticks_msec()
		if b.has_meta("armed") and now - int(b.get_meta("armed")) < 3000:
			b.remove_meta("armed")
			b.text = label
			fn.call()
			return
		b.set_meta("armed", now)
		b.text = armed
		get_tree().create_timer(3.0, true).timeout.connect(func():
			if b.has_meta("armed") and Time.get_ticks_msec() - int(b.get_meta("armed")) >= 2900:
				b.remove_meta("armed")
				b.text = label))

func _reset_confirms() -> void:
	for c in confirm_btns:
		var b: Button = c[0]
		if b.has_meta("armed"):
			b.remove_meta("armed")
		b.text = c[1]

func _close_all_ov() -> void:
	for b in ov_stack:
		b.visible = false
	ov_stack.clear()

# ---------------------------------------------------------------- HUD: progress bar, buttons, tips
func _build_progress(root: Control) -> void:
	prog_box = Control.new()
	prog_box.set_anchors_preset(Control.PRESET_TOP_WIDE)
	prog_box.offset_left = 34
	prog_box.offset_right = -250
	prog_box.offset_top = 110
	prog_box.offset_bottom = 128
	prog_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prog_box.visible = false
	root.add_child(prog_box)
	var track := Panel.new()
	track.set_anchors_preset(Control.PRESET_FULL_RECT)
	track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	track.add_theme_stylebox_override("panel", _flat(Color(0.05, 0.03, 0.02, 0.5), 9, Color(1.0, 0.92, 0.78, 0.4), 2))
	prog_box.add_child(track)
	prog_fill = Panel.new()
	prog_fill.anchor_bottom = 1.0
	prog_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prog_fill.add_theme_stylebox_override("panel", _flat(Color8(232, 120, 46), 9))
	prog_box.add_child(prog_fill)
	# your best so far on this level, as a tick on the bar
	prog_best = ColorRect.new()
	prog_best.color = Color(1.0, 0.94, 0.84, 0.9)
	prog_best.anchor_bottom = 1.0
	prog_best.offset_left = -2
	prog_best.offset_right = 2
	prog_best.offset_top = -7
	prog_best.offset_bottom = 7
	prog_best.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prog_box.add_child(prog_best)
	pct_label = Label.new()
	pct_label.anchor_left = 1.0
	pct_label.anchor_right = 1.0
	pct_label.offset_left = -320
	pct_label.offset_top = -66
	pct_label.offset_bottom = -8
	pct_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	pct_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	pct_label.add_theme_color_override("font_color", Color(1.0, 0.94, 0.84))
	pct_label.add_theme_color_override("font_outline_color", Color8(20, 12, 6))
	pct_label.add_theme_constant_override("outline_size", 10)
	pct_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ts(pct_label, 42)
	prog_box.add_child(pct_label)
	# one-time tips, in the top third where they don't cover the road ahead
	tip_box = CenterContainer.new()
	tip_box.set_anchors_preset(Control.PRESET_TOP_WIDE)
	tip_box.offset_top = 300
	tip_box.offset_bottom = 470
	tip_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tip_box.modulate.a = 0.0
	root.add_child(tip_box)
	var pc := PanelContainer.new()
	var tsb := _sb(Color(0.05, 0.03, 0.02, 0.74), 32)
	tsb.content_margin_left = 36
	tsb.content_margin_right = 36
	tsb.content_margin_top = 18
	tsb.content_margin_bottom = 20
	pc.add_theme_stylebox_override("panel", tsb)
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tip_box.add_child(pc)
	tip_label = _text("", 44)
	tip_label.custom_minimum_size.x = 820
	pc.add_child(tip_label)

# lighter on-screen buttons: an outline over a faint fill, so the road shows through
func _hud_style(b: Button) -> void:
	var n := _style(Color(0.06, 0.04, 0.03, 0.16))
	n.border_color = Color(1.0, 0.92, 0.78, 0.45)
	n.set_border_width_all(4)
	var pr := _style(Color(0.91, 0.47, 0.18, 0.45))
	pr.border_color = Color(1.0, 0.85, 0.6, 0.85)
	pr.set_border_width_all(4)
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", n)
	b.add_theme_stylebox_override("pressed", pr)
	b.button_down.connect(func(): hud_idle = 0.0)

func _update_hud(dt: float) -> void:
	# a fade left over from the moment a run ended never sits on top of a menu: it lifts
	if state == "menu" and black_rect.color.a > 0.0:
		black_rect.color.a = move_toward(black_rect.color.a, 0.0, dt * 1.6)
	# the menu shows the scene, not your arms (the bike and car previews keep their hands)
	if state == "menu" and not bike_on:
		for a in hands:
			a.visible = false
	var in_run := _in_run() and tour < 0
	if in_run:
		run_clock += dt
		# a level is cleared when the run moves on to the next one
		if cur_lvl == "":
			cur_lvl = retry_level
		elif retry_level != cur_lvl:
			_level_cleared(cur_lvl)
			cur_lvl = retry_level
	# movement buttons: shown only while you're in control, fading back when unused
	var want := _interactive() and _show_buttons()
	if want and hud_a <= 0.0:
		hud_idle = 0.0
	hud_a = move_toward(hud_a, 1.0 if want else 0.0, dt * 6.0)
	hud_idle += dt
	var k := 1.0
	if S.fade_idle and hud_idle > 4.0:
		k = lerpf(1.0, 0.3, clampf((hud_idle - 4.0) / 0.8, 0.0, 1.0))
	var a := float(S.button_opacity) * hud_a * k
	for b in move_btns:
		b.visible = hud_a > 0.0
		b.modulate.a = a
	var lm := str(S.look_buttons)
	look_row.visible = hud_a > 0.0 and lm != "off" and state == "play" and level != "sky"
	look_row.modulate.a = a
	for b in look_side:
		b.visible = lm == "all"
	# progress along the level, with your best as a tick; it reddens as the collapse closes in
	var bar := in_run and state in ["play", "bike", "carrun", "chute"]
	prog_box.visible = bar
	if bar:
		prog_fill.anchor_right = _run_progress()
		prog_fill.offset_right = 0.0
		var c := Color8(232, 120, 46)
		var near := _danger()
		if near > 0.0:
			c = c.lerp(Color8(214, 38, 28), near)
			if near > 0.6:
				c.a = 0.55 + 0.45 * absf(sin(run_clock * 7.0))
		(prog_fill.get_theme_stylebox("panel") as StyleBoxFlat).bg_color = c
		var best := int(rec_best.get(cur_lvl, 0)) if not _secret() else 0
		prog_best.visible = best > 0 and best < 100
		prog_best.anchor_left = best / 100.0
		prog_best.anchor_right = best / 100.0
		pct_label.text = _progress_text()
	_update_tips(dt)

func _update_tips(dt: float) -> void:
	if tip_t > 0.0:
		tip_t -= dt
		tip_box.modulate.a = clampf(minf(tip_t, 3.4 - tip_t) / 0.3, 0.0, 1.0)
		return
	tip_box.modulate.a = 0.0
	if not _interactive() or level != "quake" or under or bike_on or state != "play" or tips_seen.size() >= 3:
		return
	if not tips_seen.has("steer") and run_clock > 2.5:
		_tip("steer")
		return
	var pz := -dist
	for d in things:
		if d.done:
			continue
		var kind := ""
		if d.t in ["log", "fissure"]:
			kind = "jump"
		elif d.t in ["beam", "drip"]:
			kind = "duck"
		if kind == "" or tips_seen.has(kind):
			continue
		var ahead: float = pz - float(d.z)
		if ahead > 8.0 and ahead < 30.0 and absf(float(d.x) - px) < float(d.hw) + 1.5:
			_tip(kind)
			return

func _tip(kind: String) -> void:
	tips_seen.append(kind)
	_save_progress()
	tip_label.text = _tip_text(kind)
	tip_t = 3.4

func _tip_text(kind: String) -> String:
	var keys := not touch_ui
	var btns := _show_buttons()
	match kind:
		"steer":
			if keys:
				return "Steer with the arrow keys, A and D, or the left stick"
			if S.motion == "tilt":
				return "Tilt the phone to steer"
			return "Hold the left and right arrows to steer" if btns else "Swipe left or right to steer"
		"jump":
			if keys:
				return "Jump with Up, W, Space or (A)"
			return "Tap the up arrow to jump" if btns else "Swipe up to jump"
		"duck":
			if keys:
				return "Duck with Down, S or (B)"
			return "Hold the down arrow to duck" if btns else "Swipe down to duck"
	return ""

# ---------------------------------------------------------------- end of a run
func _finish_run(title: String, sub: String, won: bool, info: Dictionary) -> void:
	var key: String = info.get("key", retry_level)
	var eligible: bool = info.get("eligible", true) and not info.get("test", false)
	var pct := 100 if won else int(floorf(clampf(float(info.get("prog", 0.0)), 0.0, 1.0) * 100.0))
	var prev := int(rec_best.get(key, 0))
	var new_best := false
	if eligible and _records_on():
		if won:
			_level_cleared(key)
		elif pct > prev:
			rec_best[key] = pct
			new_best = prev > 0
			_save_progress()
	_space_teardown()
	_return_teardown()
	flash = 0.0
	shake = 0.0
	cap_t = 0.0
	tip_t = 0.0
	_show_menu("JUST SURVIVE", LEVEL_SUBS[retry_level], "RUN")
	if tour >= 0:
		return
	_show_end(title, sub, won, info, pct, prev, new_best)

func _build_end() -> void:
	end_box = Control.new()
	end_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	end_box.visible = false
	ov_root.add_child(end_box)
	_dim(end_box, 0.5)
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	end_box.add_child(cc)
	var card := _card()
	cc.add_child(card)
	var vb := VBoxContainer.new()
	vb.custom_minimum_size.x = 800
	vb.add_theme_constant_override("separation", 22)
	card.add_child(vb)
	end_title = _big_title("", 96)
	vb.add_child(end_title)
	end_why = _text("", 40, Color8(240, 222, 196))
	vb.add_child(end_why)
	var gap := Control.new()
	gap.custom_minimum_size.y = 8
	vb.add_child(gap)
	end_area = _text("", 32, Color8(240, 150, 80), false)
	vb.add_child(end_area)
	end_bar = Control.new()
	end_bar.custom_minimum_size = Vector2(0, 30)
	vb.add_child(end_bar)
	var track := Panel.new()
	track.set_anchors_preset(Control.PRESET_FULL_RECT)
	track.add_theme_stylebox_override("panel", _flat(Color(1, 1, 1, 0.12), 15))
	end_bar.add_child(track)
	end_fill = Panel.new()
	end_fill.anchor_bottom = 1.0
	end_fill.add_theme_stylebox_override("panel", _flat(Color8(232, 120, 46), 15))
	end_bar.add_child(end_fill)
	end_tick = ColorRect.new()
	end_tick.color = Color(1.0, 0.94, 0.84, 0.95)
	end_tick.anchor_bottom = 1.0
	end_tick.offset_left = -3
	end_tick.offset_right = 3
	end_tick.offset_top = -8
	end_tick.offset_bottom = 8
	end_bar.add_child(end_tick)
	end_stats = _text("", 38, Color(1.0, 0.94, 0.84), false)
	vb.add_child(end_stats)
	end_badge = _text("NEW BEST!", 46, Color8(250, 190, 120), false)
	vb.add_child(end_badge)
	var gap2 := Control.new()
	gap2.custom_minimum_size.y = 12
	vb.add_child(gap2)
	end_again = _obtn("TRY AGAIN", 0, 150, true)
	end_again.add_theme_font_size_override("font_size", 64)
	end_again.pressed.connect(func():
		_close_all_ov()
		_start())
	vb.add_child(end_again)
	var menu := _obtn("Menu", 0, 110)
	menu.pressed.connect(_back_ov)
	vb.add_child(menu)

func _show_end(title: String, sub: String, won: bool, info: Dictionary, pct: int, prev: int, new_best: bool) -> void:
	end_title.text = title
	_fit_label(end_title, 96, 790.0)
	end_why.text = sub
	end_why.visible = sub != ""
	var eligible: bool = info.get("eligible", true)
	var cleared := 0
	for k in LEVEL_ORDER:
		if rec_cleared.get(k, false):
			cleared += 1
	if won:
		end_area.text = "LEVELS CLEARED: %d OF %d" % [cleared, LEVEL_ORDER.size()]
		end_bar.visible = false
		end_stats.text = "Time %s" % _fmt_time(run_clock)
		end_again.text = "PLAY AGAIN"
	else:
		end_area.text = str(info.get("area", "")).to_upper() + ("  (SECRET)" if not eligible else "")
		end_bar.visible = true
		end_fill.anchor_right = pct / 100.0
		end_fill.offset_right = 0.0
		end_tick.visible = eligible and prev > pct
		end_tick.anchor_left = prev / 100.0
		end_tick.anchor_right = prev / 100.0
		var best := maxi(prev, pct)
		if eligible and best > 0:
			end_stats.text = "%d%%     Best %d%%     %s" % [pct, best, _fmt_time(run_clock)]
		else:
			end_stats.text = "%d%%     %s" % [pct, _fmt_time(run_clock)]
		end_again.text = "TRY AGAIN"
	end_badge.visible = new_best
	menu_box.visible = false
	_open_ov(end_box)

# ---------------------------------------------------------------- pause: countdown back in
func _can_pause_now() -> bool:
	return _can_pause() or (resume_t > 0.0 and get_tree().paused)

func _resume() -> void:
	_close_all_ov()
	if S.resume_countdown and _interactive():
		resume_t = RESUME_STEP * 3.0
		count_label.visible = true
	else:
		_unpause()

func _update_countdown(dt: float) -> void:
	if resume_t <= 0.0:
		return
	resume_t -= dt / maxf(Engine.time_scale, 0.01)
	if resume_t <= 0.0:
		_unpause()
		return
	var n := int(ceilf(resume_t / RESUME_STEP))
	var f := (resume_t - (n - 1) * RESUME_STEP) / RESUME_STEP     # 1 -> 0 through each number
	count_label.text = str(n)
	count_label.pivot_offset = count_label.size * 0.5
	var s := 0.75 + 0.45 * f
	count_label.scale = Vector2(s, s)
	count_label.modulate.a = clampf(f * 3.0, 0.0, 1.0)

func _pause_refresh() -> void:
	pause_sub.text = _area_name()
	for i in pause_hearts.size():
		var h: TextureRect = pause_hearts[i]
		h.visible = i < max_hp()
		h.modulate = Color(0.94, 0.35, 0.24, 1.0 if i < health else 0.25)
	var bits: Array = []
	if state in ["play", "bike", "carrun", "chute"]:
		bits.append(_progress_text())
		var best := int(rec_best.get(cur_lvl, 0))
		if best > 0 and not _secret():
			bits.append("best %d%%" % best)
	pause_stat.text = "     " + "  ·  ".join(bits) if bits.size() > 0 else ""

# ---------------------------------------------------------------- settings controls
func _row_base(parent: Control, label: String, show_fn: Callable) -> HBoxContainer:
	var row := PanelContainer.new()
	row.add_theme_stylebox_override("panel", _sb(Color(0.12, 0.085, 0.06, 0.7), 24))
	row.custom_minimum_size.y = 118
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 16)
	row.add_child(hb)
	var lab := Label.new()
	lab.text = label
	lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lab.add_theme_color_override("font_color", Color(1.0, 0.94, 0.84))
	_ts(lab, 38)
	hb.add_child(lab)
	parent.add_child(row)
	set_rows.append([row, null, Callable(), show_fn, false])
	return hb

func _switch_tex(on: bool) -> ImageTexture:
	if sw_tex.has(on):
		return sw_tex[on]
	var w := 132
	var h := 72
	var r := h * 0.5
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var track := Color8(232, 120, 46) if on else Color(1, 1, 1, 0.22)
	var kx := (w - r) if on else r
	for y in h:
		for x in w:
			var p := Vector2(x + 0.5, y + 0.5)
			var dt := p.distance_to(Vector2(clampf(p.x, r, w - r), r)) - r
			var at := clampf(0.5 - dt, 0.0, 1.0)
			var dk := p.distance_to(Vector2(kx, r)) - (r - 7.0)
			var ak := clampf(0.5 - dk, 0.0, 1.0)
			var c := Color(track.r, track.g, track.b, track.a * at)
			img.set_pixel(x, y, c.blend(Color(1.0, 0.965, 0.91, ak)))
	sw_tex[on] = ImageTexture.create_from_image(img)
	return sw_tex[on]

func _knob_tex(hl: bool) -> ImageTexture:
	if knob_tex.has(hl):
		return knob_tex[hl]
	var n := 60
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var r := n * 0.5
	for y in n:
		for x in n:
			var d := Vector2(x + 0.5 - r, y + 0.5 - r).length()
			var c := Color(1.0, 0.965, 0.91, clampf(r - 9.0 - d + 0.5, 0.0, 1.0))
			if hl:
				# a ring round the knob while it has focus
				var ring := clampf(1.0 - absf(d - (r - 4.0)) / 3.0, 0.0, 1.0)
				c = Color(0.91, 0.47, 0.18, ring).blend(c)
			img.set_pixel(x, y, c)
	knob_tex[hl] = ImageTexture.create_from_image(img)
	return knob_tex[hl]

func _row_switch(parent: Control, label: String, key: String, show_fn: Callable = Callable()) -> void:
	var hb := _row_base(parent, label, show_fn)
	var sw := Button.new()
	sw.custom_minimum_size = Vector2(150, 96)
	sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sw.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sw.mouse_filter = Control.MOUSE_FILTER_PASS
	var clear := StyleBoxEmpty.new()
	for k in ["normal", "hover", "pressed", "hover_pressed"]:
		sw.add_theme_stylebox_override(k, clear)
	for k in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color", "icon_hover_pressed_color"]:
		sw.add_theme_color_override(k, Color(1, 1, 1))
	_focusable(sw)
	sw.pressed.connect(func():
		S[key] = not bool(S[key])
		_settings_changed())
	hb.add_child(sw)
	set_sync.append(func(): sw.icon = _switch_tex(bool(S[key])))

func _row_slider(parent: Control, label: String, key: String, lo: float, hi: float, stp: float, fmt: Callable, show_fn: Callable = Callable()) -> void:
	var hb := _row_base(parent, label, show_fn)
	var sl := HSlider.new()
	sl.min_value = lo
	sl.max_value = hi
	sl.step = stp
	sl.custom_minimum_size = Vector2(340, 92)
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sl.scrollable = false
	sl.focus_mode = Control.FOCUS_ALL
	var track := _flat(Color(1, 1, 1, 0.16), 7)
	track.content_margin_top = 6
	track.content_margin_bottom = 6
	var fill := _flat(Color8(232, 120, 46), 7)
	fill.content_margin_top = 6
	fill.content_margin_bottom = 6
	sl.add_theme_stylebox_override("slider", track)
	sl.add_theme_stylebox_override("grabber_area", fill)
	sl.add_theme_stylebox_override("grabber_area_highlight", fill)
	sl.add_theme_icon_override("grabber", _knob_tex(false))
	sl.add_theme_icon_override("grabber_highlight", _knob_tex(true))
	sl.add_theme_icon_override("grabber_disabled", _knob_tex(false))
	hb.add_child(sl)
	var val := Label.new()
	val.custom_minimum_size.x = 120
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	val.add_theme_color_override("font_color", Color8(250, 190, 120))
	_ts(val, 36)
	hb.add_child(val)
	sl.value_changed.connect(func(v: float):
		S[key] = v
		_settings_changed())
	set_sync.append(func():
		sl.set_value_no_signal(float(S[key]))
		val.text = str(fmt.call(float(S[key]))))

# a segmented control: every choice visible, the current one filled in
func _row_seg(parent: Control, label: String, names: Array, get_i: Callable, set_i: Callable, show_fn: Callable = Callable()) -> void:
	var hb := _row_base(parent, label, show_fn)
	var seg := HBoxContainer.new()
	seg.add_theme_constant_override("separation", 6)
	seg.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(seg)
	var btns: Array = []
	var w := maxf(120.0, 480.0 / names.size())
	for i in names.size():
		var b := Button.new()
		b.text = names[i]
		b.custom_minimum_size = Vector2(w, 90)
		b.mouse_filter = Control.MOUSE_FILTER_PASS
		_ts(b, 32)
		_focusable(b)
		b.pressed.connect(func():
			set_i.call(i)
			_settings_changed())
		seg.add_child(b)
		btns.append(b)
	set_sync.append(func():
		var cur: int = get_i.call()
		for j in btns.size():
			var on: bool = j == cur
			var bg := Color8(232, 120, 46) if on else Color(1, 1, 1, 0.07)
			var b: Button = btns[j]
			b.add_theme_stylebox_override("normal", _sb(bg, 22))
			b.add_theme_stylebox_override("hover", _sb(bg.lightened(0.08), 22))
			b.add_theme_stylebox_override("pressed", _sb(bg.darkened(0.1), 22))
			for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
				b.add_theme_color_override(c, Color8(22, 12, 5) if on else Color(1.0, 0.94, 0.84)))

func _row_seg_key(parent: Control, label: String, key: String, values: Array, names: Array, show_fn: Callable = Callable()) -> void:
	_row_seg(parent, label, names, func(): return maxi(0, values.find(S[key])), func(i: int): S[key] = values[i], show_fn)

func _row_info(parent: Control, label: String, value_fn: Callable) -> void:
	var hb := _row_base(parent, label, Callable())
	var val := Label.new()
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	val.add_theme_color_override("font_color", Color8(250, 190, 120))
	_ts(val, 36)
	hb.add_child(val)
	set_rows.append([hb, val, value_fn, Callable(), false])

# ---------------------------------------------------------------- extras
func _build_extras() -> void:
	var p := _ov_panel("EXTRAS", 230)
	extras_box = p[0]
	var vb: VBoxContainer = p[1]
	_header(vb, "Your records")
	for k in LEVEL_ORDER:
		_row_info(vb, _level_title(k), func(): return _record_text(k))
	_header(vb, "Watch")
	tour_btn = _row_action(vb, "Every cutscene and secret, back to back", "Watch", func():
		_close_all_ov()
		_start_tour())
	_row_action(vb, "The opening scene, then play on", "Replay", func():
		_close_all_ov()
		cine_seen = false
		retry_level = "quake"
		_update_level_btn()
		_start())
	_header(vb, "Help")
	_row_action(vb, "Choose how you play: buttons, swipe or tilt", "Choose", func(): _open_onboard(Callable()))
	var foot := _ov_footer(extras_box)
	var done := _obtn("Done", 500, 120, true)
	done.pressed.connect(_back_ov)
	foot.add_child(done)

# ---------------------------------------------------------------- first launch: how will you play?
func _build_onboard() -> void:
	var p := _ov_panel("HOW WILL YOU PLAY?", 230)
	ob_box = p[0]
	var vb: VBoxContainer = p[1]
	vb.add_theme_constant_override("separation", 20)
	_note(vb, "Pick what suits you. You can change any of this later in Settings.")
	for s in [["buttons", "Buttons", "Arrows on screen: steer bottom-left, jump and duck on the right."],
			["swipe", "Swipe", "Swipe left or right to steer, up to jump, down to duck. Nothing on screen."],
			["tilt", "Tilt", "Tilt the phone to steer. Swipe up to jump and down to duck."]]:
		# the card grows with its text (the text size setting can make it wrap more): a
		# container holds the button (the card face, behind) and the words (in front)
		var holder := PanelContainer.new()
		holder.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		holder.mouse_filter = Control.MOUSE_FILTER_PASS
		vb.add_child(holder)
		var b := Button.new()
		b.mouse_filter = Control.MOUSE_FILTER_PASS
		_focusable(b)
		holder.add_child(b)
		var mc := MarginContainer.new()
		for side in ["left", "right"]:
			mc.add_theme_constant_override("margin_" + side, 40)
		for side in ["top", "bottom"]:
			mc.add_theme_constant_override("margin_" + side, 24)
		mc.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(mc)
		var inner := VBoxContainer.new()
		inner.alignment = BoxContainer.ALIGNMENT_CENTER
		inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mc.add_child(inner)
		var t := _text(s[1], 54, Color(1.0, 0.94, 0.84), false)
		t.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		inner.add_child(t)
		var d := _text(s[2], 34, Color(1.0, 0.94, 0.84, 0.72))
		d.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		inner.add_child(d)
		b.pressed.connect(func(): _ob_choose(s[0]))
		ob_cards[s[0]] = b
	# tilt only where there's a motion sensor to be had
	set_rows.append([(ob_cards.tilt as Control).get_parent(), null, Callable(), func(): return touch_ui and (OS.has_feature("mobile") or OS.has_feature("web")), false])
	set_sync.append(func():
		for k in ob_cards:
			var on: bool = k == ob_pick
			var sb := _sb(Color(0.24, 0.15, 0.08, 0.96) if on else Color(0.16, 0.11, 0.08, 0.92), 30,
				Color8(232, 120, 46) if on else Color(1.0, 0.92, 0.78, 0.15), 6 if on else 2)
			for st in ["normal", "hover", "pressed", "hover_pressed"]:
				(ob_cards[k] as Button).add_theme_stylebox_override(st, sb))
	_header(vb, "Comfort")
	_row_seg_key(vb, "Text size", "text_size", [1.0, 1.15, 1.3], ["Default", "Large", "Larger"])
	_row_seg(vb, "Screen shake and flashes", ["Full", "Reduced"], func(): return 1 if float(S.shake) < 0.5 else 0, func(i: int):
		S.shake = 0.25 if i == 1 else 1.0
		S.flashes = 0.25 if i == 1 else 1.0)
	var foot := _ov_footer(ob_box)
	var go := _obtn("Let's go", 560, 130, true)
	go.add_theme_font_size_override("font_size", 52)
	go.pressed.connect(func():
		var then := ob_then
		ob_then = Callable()
		_back_ov()
		if then.is_valid():
			then.call())
	foot.add_child(go)

func _open_onboard(then: Callable) -> void:
	ob_then = then
	if S.motion == "tilt":
		ob_pick = "tilt"
	elif S.buttons == "hide" and S.swipe:
		ob_pick = "swipe"
	else:
		ob_pick = "buttons"
	_open_ov(ob_box)

func _ob_choose(k: String) -> void:
	ob_pick = k
	match k:
		"buttons":
			S.buttons = "auto"
			if S.motion == "tilt":
				S.motion = "off"
		"swipe":
			S.buttons = "hide"
			S.swipe = true
			if S.motion == "tilt":
				S.motion = "off"
		"tilt":
			S.buttons = "hide"
			S.swipe = true
			S.motion = "tilt"
			_ask_motion_permission()
			_calibrate_tilt()
	_settings_changed()

# RUN on the main menu: the first time on a touch screen, ask how you'll play first
func _on_run() -> void:
	if not onboarded and touch_ui:
		_open_onboard(_start)
		return
	_start()

# ---------------------------------------------------------------- icons
func _gear_tex() -> ImageTexture:
	var n := 80
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var cov := 0.0
			for sy in 2:
				for sx in 2:
					var p := Vector2((x + 0.25 + sx * 0.5) / n - 0.5, (y + 0.25 + sy * 0.5) / n - 0.5)
					var r := p.length()
					var outer := 0.33 + (0.12 if cos(atan2(p.y, p.x) * 8.0) > 0.25 else 0.0)
					if r <= outer and r >= 0.14:
						cov += 0.25
			img.set_pixel(x, y, Color(1, 1, 1, cov))
	return ImageTexture.create_from_image(img)
