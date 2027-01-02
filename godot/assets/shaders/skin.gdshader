shader_type spatial;
// Skin of the own fighters: painted sheets (albedo, normal, occlusion / roughness) plus a
// tiling pore detail for close-ups and sweat, and the marks of the fight (FightMarks).
render_mode cull_back, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_disable;
// RG = pore normal, B = pore depth (tiles)
uniform sampler2D detail_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec2 detail_scale = vec2(26.0);
uniform float detail_depth = 0.32;
uniform float sweat : hint_range(0.0, 1.0) = 0.35;
uniform float sss = 0.22;

// Regions of the marks, one per channel: 1 in the middle, 0 at the edge (tools/marks/bake_marks.gd).
uniform sampler2D marks_a_tex : hint_default_transparent, filter_linear_mipmap, repeat_disable;
uniform sampler2D marks_b_tex : hint_default_transparent, filter_linear_mipmap, repeat_disable;
// Redness and bruise per region; `marked` is off while there is nothing to draw.
uniform bool marked = false;
uniform vec4 red_a = vec4(0.0);
uniform vec4 red_b = vec4(0.0);
uniform vec4 bruise_a = vec4(0.0);
uniform vec4 bruise_b = vec4(0.0);
// Height of the swelling per region (1 = full), and how far a full bruise swells it (m);
// `swells` is on once there is one.
uniform sampler2D swell_a_tex : hint_default_transparent, filter_linear, repeat_disable;
uniform sampler2D swell_b_tex : hint_default_transparent, filter_linear, repeat_disable;
uniform bool swells = false;
uniform vec4 swell_a = vec4(0.0);
uniform vec4 swell_b = vec4(0.0);

// How much of a region shows at `amount`: it grows from the middle outwards, without a hard edge.
float cover(vec4 region, vec4 amount) {
	vec4 c = smoothstep(0.75 * (1.0 - amount), 0.75 * (1.0 - amount) + 0.65, region) * amount;
	return 1.0 - (1.0 - c.x) * (1.0 - c.y) * (1.0 - c.z) * (1.0 - c.w);
}

// A small sheet read without visible texels (cubic B-spline): its slope shapes the light.
vec4 soft(sampler2D sheet, vec2 uv) {
	vec2 size = vec2(textureSize(sheet, 0));
	vec2 at = uv * size - 0.5;
	vec2 f = fract(at);
	at -= f;
	vec2 w0 = (1.0 - f) * (1.0 - f) * (1.0 - f) / 6.0;
	vec2 w1 = 2.0 / 3.0 - 0.5 * f * f * (2.0 - f);
	vec2 w3 = f * f * f / 6.0;
	vec2 g = w0 + w1;
	vec2 lo = (at - 0.5 + w1 / g) / size;
	vec2 hi = (at + 1.5 + w3 / (1.0 - g)) / size;
	return mix(mix(textureLod(sheet, hi, 0.0), textureLod(sheet, vec2(lo.x, hi.y), 0.0), g.x),
			mix(textureLod(sheet, vec2(hi.x, lo.y), 0.0), textureLod(sheet, lo, 0.0), g.x), g.y);
}

// Height of the swelling (m). Regions next to each other grow together instead of adding up.
float swollen(vec2 uv) {
	vec4 a = soft(swell_a_tex, uv) * bruise_a * swell_a;
	vec4 b = soft(swell_b_tex, uv) * bruise_b * swell_b;
	return sqrt(dot(a, a) + dot(b, b));
}

void vertex() {
	if (swells) {
		VERTEX += NORMAL * swollen(UV);
	}
}

void fragment() {
	vec4 a = texture(albedo_tex, UV);
	vec3 orm = texture(orm_tex, UV).rgb;
	vec4 det = texture(detail_tex, UV * detail_scale);
	float near = 1.0 - smoothstep(1.2, 4.5, -VERTEX.z);
	vec3 n = texture(normal_tex, UV).rgb;
	n.xy += (det.rg - 0.5) * detail_depth * near;
	vec3 col = a.rgb * mix(1.0, mix(0.90, 1.04, det.b), near);
	NORMAL_MAP = n;
	// Large patches, as wide as high on both sheets.
	vec2 at = UV * vec2(detail_scale.x / detail_scale.y, 1.0);
	float patches = texture(detail_tex, at * 3.1).b * 0.5 + texture(detail_tex, at * 7.7 + 0.31).b * 0.5;
	float wet = sweat * smoothstep(0.35, 0.75, patches + 0.18);
	float r = clamp(orm.g - wet * 0.17, 0.24, 0.95);
	if (marked) {
		vec4 ma = texture(marks_a_tex, UV);
		vec4 mb = texture(marks_b_tex, UV);
		// Blood under the skin is never even.
		float uneven = mix(0.70, 1.0, smoothstep(0.30, 0.75, patches));
		float red = cover(ma, red_a) + cover(mb, red_b);
		float blue = cover(ma, bruise_a) + cover(mb, bruise_b);
		col *= mix(vec3(1.0), vec3(1.00, 0.40, 0.38), min(red, 1.0) * uneven);
		col *= mix(vec3(1.0), vec3(0.50, 0.48, 0.68), min(blue, 1.0) * uneven);
		if (swells) {
			// The light falls on the swelling as on a bump (its slope from the neighbouring pixels).
			float h = swollen(UV);
			vec3 sx = dFdx(VERTEX);
			vec3 sy = dFdy(VERTEX);
			vec3 r1 = cross(sy, NORMAL);
			vec3 r2 = cross(NORMAL, sx);
			float d = dot(sx, r1);
			NORMAL = normalize(abs(d) * NORMAL - sign(d) * (dFdx(h) * r1 + dFdy(h) * r2));
		}
	}
	ALBEDO = col;
	AO = orm.r;
	AO_LIGHT_AFFECT = 0.35;
	ROUGHNESS = r;
	SPECULAR = 0.42;
	SSS_STRENGTH = sss;
}
