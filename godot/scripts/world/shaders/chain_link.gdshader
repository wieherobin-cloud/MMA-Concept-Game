// Analytic chain-link fence (black vinyl-coated steel). UV = metres along the panel (u)
// and height (v). Wires are computed per pixel: crisp up close, and their sub-pixel
// coverage turns into the correct grey haze far away (no moire, no alpha mip fading).
// Alpha-blended (cheap, single layer); a separate alpha-scissor copy casts the shadows.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform float cell = 0.05;          // distance between parallel wires (m)
uniform float wire_radius = 0.0022; // m
uniform vec3 wire_color : source_color = vec3(0.025, 0.025, 0.028);
uniform float near_fade_start = 1.2; // camera distance where the fence starts to fade
uniform float near_fade_end = 3.2;
uniform float near_min_alpha = 0.35;

#include "res://scripts/world/shaders/occlusion_fade.gdshaderinc"

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// Signed distance to the nearest wire of one family, in metres, and its pixel footprint.
vec2 wire(float coord) {
	float s = coord / cell;
	float d = (fract(s + 0.5) - 0.5) * cell;
	return vec2(d, fwidth(coord));
}

void fragment() {
	vec2 uv = UV;
	float k = 0.70710678;
	vec2 a = wire((uv.x + uv.y) * k);
	vec2 b = wire((uv.x - uv.y) * k);
#ifdef SHADOW_CASTER
	float r = wire_radius * 2.5;
#else
	float r = wire_radius;
#endif

	// Analytic coverage across the wire for each family.
	float ca = clamp((r - abs(a.x)) / max(a.y, 1e-5) + 0.5, 0.0, 1.0);
	float cb = clamp((r - abs(b.x)) / max(b.y, 1e-5) + 0.5, 0.0, 1.0);
	// When the cell gets close to a pixel, converge to the average coverage.
	float avg = 2.0 * r / cell;
	float fa = smoothstep(cell * 0.15, cell * 0.5, a.y);
	float fb = smoothstep(cell * 0.15, cell * 0.5, b.y);
	ca = mix(ca, avg, fa);
	cb = mix(cb, avg, fb);
	float cov = 1.0 - (1.0 - ca) * (1.0 - cb);

	// Round wire normal of the dominant family (tangent space).
	vec2 dom = (ca >= cb) ? a : b;
	float off = clamp(dom.x / r, -1.0, 1.0);
	vec2 dir = (ca >= cb) ? vec2(k, k) : vec2(k, -k);
	// across-wire direction is perpendicular to the wire's own direction
	vec2 across = vec2(dir.x, dir.y);
	float nz = sqrt(max(1.0 - off * off, 0.0));
	vec3 n_ts = normalize(vec3(across * off, nz));
	n_ts = mix(n_ts, vec3(0.0, 0.0, 1.0), max(fa, fb));
	NORMAL_MAP = n_ts * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 1.0;

	ALBEDO = wire_color;
	METALLIC = 0.35;
	ROUGHNESS = 0.38;
	SPECULAR = 0.5;

	float cam_d = distance(world_pos, CAMERA_POSITION_WORLD);
	float near_fade = mix(near_min_alpha, 1.0, smoothstep(near_fade_start, near_fade_end, cam_d));
#ifdef SHADOW_CASTER
		ALPHA = cov;
		ALPHA_SCISSOR_THRESHOLD = 0.5;
#else
		float occ = occlusion_fade(world_pos, CAMERA_POSITION_WORLD);
		ALPHA = cov * near_fade * mix(1.0, 0.12, occ);
#endif
}
