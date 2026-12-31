// Black padded vinyl for posts, rails and pads, with world-space triplanar leather detail
// (CC0 Poly Haven fabric_leather_02) and the near-cage screen-door fade so the near side of
// the cage never hides the fight. Shadows come from separate shadow-only copies that use
// a plain material, so the fade never punches holes into shadows.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://scripts/world/shaders/occlusion_fade.gdshaderinc"

uniform sampler2D leather_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D leather_rough : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 base_color : source_color = vec3(0.022, 0.022, 0.025);
uniform float tile = 0.6;            // metres per texture tile
uniform float normal_strength = 0.35;
uniform float min_keep = 0.0;         // fraction of pixels kept when fully faded

varying vec3 w_pos;
varying vec3 w_nrm;

void vertex() {
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	w_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float fade = occlusion_fade(w_pos, CAMERA_POSITION_WORLD);
	if (fade > 0.001 && bayer4(FRAGCOORD.xy) > mix(1.0, min_keep, fade)) {
		discard;
	}
	vec3 n = normalize(w_nrm);
	vec3 b = pow(abs(n), vec3(4.0));
	b /= (b.x + b.y + b.z);
	vec3 p = w_pos / tile;
	float r = texture(leather_rough, p.zy).r * b.x + texture(leather_rough, p.xz).r * b.y + texture(leather_rough, p.xy).r * b.z;
	vec2 tx = texture(leather_normal, p.zy).xy * 2.0 - 1.0;
	vec2 ty = texture(leather_normal, p.xz).xy * 2.0 - 1.0;
	vec2 tz = texture(leather_normal, p.xy).xy * 2.0 - 1.0;
	vec3 pert = b.x * vec3(0.0, tx.y, tx.x) + b.y * vec3(ty.x, 0.0, ty.y) + b.z * vec3(tz.x, tz.y, 0.0);
	vec3 nw = normalize(n + pert * normal_strength);
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
	ALBEDO = base_color;
	ROUGHNESS = mix(0.32, 0.6, r);
	SPECULAR = 0.5;
	CLEARCOAT = 0.35;
	CLEARCOAT_ROUGHNESS = 0.3;
}
