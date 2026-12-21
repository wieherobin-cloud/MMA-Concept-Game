// Octagon canvas mat: procedural, resolution-independent markings (border band, lines,
// corner marks, centre emblem + "MMA" wordmark, fictional sponsor-style panels) over a
// tiled CC0 fabric normal/roughness set, plus procedural wear and scuffs.
// Mesh UV = world XZ in metres (centre 0,0).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D fabric_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D fabric_rough : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D fabric_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float inradius = 4.6;
uniform float weave_tile = 0.3;    // metres per fabric texture tile
uniform float normal_strength = 0.55;
uniform vec3 canvas_color : source_color = vec3(0.70, 0.69, 0.665);
uniform vec3 band_color : source_color = vec3(0.035, 0.035, 0.04);
uniform vec3 ink_red : source_color = vec3(0.62, 0.05, 0.06);
uniform vec3 ink_blue : source_color = vec3(0.06, 0.2, 0.62);
uniform vec3 ink_dark : source_color = vec3(0.10, 0.10, 0.11);
// Text atlas baked by Arena (fictional names); rows 6-7 hold 4 mat cells of 512x128 px.
uniform sampler2D text_atlas : hint_default_transparent, filter_linear_mipmap_anisotropic, repeat_disable;

// Octagon "radius" with flat sides facing the axes (matches OctagonBounds).
float oct_dist(vec2 p) {
	vec2 a = abs(p);
	float d = max(a.x, a.y);
	return max(d, (a.x + a.y) * 0.70710678);
}

float seg_dist(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	return length(pa - ba * h);
}

float box_dist(vec2 p, vec2 half_size, float radius) {
	vec2 q = abs(p) - half_size + radius;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
}

// Anti-aliased fill for a signed distance (negative inside).
float fill(float d, float aa) {
	return 1.0 - smoothstep(-aa, aa, d);
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), u.x),
		mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += vnoise(p) * a;
		p = p * 2.03 + vec2(17.1, 9.2);
		a *= 0.5;
	}
	return v;
}

// "MMA" wordmark built from line segments. q: letter space (x right, y up), height 1.
float wordmark(vec2 q) {
	float d = 1e3;
	float w = 0.42;
	// M
	vec2 o = vec2(-1.05, 0.0);
	d = min(d, seg_dist(q, o + vec2(-w, -0.5), o + vec2(-w, 0.5)));
	d = min(d, seg_dist(q, o + vec2(-w, 0.5), o + vec2(0.0, -0.05)));
	d = min(d, seg_dist(q, o + vec2(0.0, -0.05), o + vec2(w, 0.5)));
	d = min(d, seg_dist(q, o + vec2(w, 0.5), o + vec2(w, -0.5)));
	// M
	o = vec2(0.0, 0.0);
	d = min(d, seg_dist(q, o + vec2(-w, -0.5), o + vec2(-w, 0.5)));
	d = min(d, seg_dist(q, o + vec2(-w, 0.5), o + vec2(0.0, -0.05)));
	d = min(d, seg_dist(q, o + vec2(0.0, -0.05), o + vec2(w, 0.5)));
	d = min(d, seg_dist(q, o + vec2(w, 0.5), o + vec2(w, -0.5)));
	// A
	o = vec2(1.05, 0.0);
	d = min(d, seg_dist(q, o + vec2(-w, -0.5), o + vec2(0.0, 0.5)));
	d = min(d, seg_dist(q, o + vec2(0.0, 0.5), o + vec2(w, -0.5)));
	d = min(d, seg_dist(q, o + vec2(-w * 0.55, -0.15), o + vec2(w * 0.55, -0.15)));
	return d;
}

// Abstract "lettering" for the fictional sponsor panels: blocks of varying width.
float fake_letters(vec2 q, float seed) {
	// q in panel space, x in [-1,1], y in [-1,1]
	float cell = floor((q.x + 1.0) * 7.0);
	float fx = fract((q.x + 1.0) * 7.0);
	float h = hash12(vec2(cell, seed));
	float wid = 0.55 + 0.35 * h;
	float tall = (h > 0.82) ? 0.35 : 0.75;
	float inside = step(abs(fx - 0.5), wid * 0.5) * step(abs(q.y), tall) * step(abs(q.x), 0.92);
	return inside;
}

void fragment() {
	vec2 p = UV;                      // world xz (metres)
	vec2 tp = vec2(p.x, -p.y);        // text space as seen from the +Z broadcast side
	float aa = max(fwidth(p.x), fwidth(p.y)) * 0.75 + 1e-4;
	float od = oct_dist(p);

	vec3 col = canvas_color;
	float ink = 0.0;                  // printed areas are a bit smoother

	// Subtle large-scale dye variation from the fabric photo.
	float macro = dot(texture(fabric_albedo, p / 1.9).rgb, vec3(0.333));
	col *= 0.93 + 0.14 * macro;

	// --- Border band (dark) just inside the fence, and everything outside the fence line.
	float band_in = inradius - 0.62;
	float band = smoothstep(band_in - aa, band_in + aa, od);
	// Thin white pinstripe inside the band edge + red accent line.
	float stripe = fill(abs(od - (band_in - 0.08)) - 0.018, aa);
	float red_line = fill(abs(od - (band_in + 0.12)) - 0.012, aa) * band;

	// --- Corner marks at two opposite posts (red: -X side, blue: +X side).
	float ang = atan(p.x, p.y);       // 0 = +Z, matches post angles (i + 0.5) * PI / 4
	float post_r = inradius / 0.92388;
	vec2 red_post = post_r * vec2(sin(5.5 * PI / 4.0), cos(5.5 * PI / 4.0));
	vec2 blue_post = post_r * vec2(sin(1.5 * PI / 4.0), cos(1.5 * PI / 4.0));
	float in_cage = fill(od - inradius, aa);
	float red_mark = fill(length(p - red_post) - 0.8, aa) * band * in_cage;
	float blue_mark = fill(length(p - blue_post) - 0.8, aa) * band * in_cage;

	// --- Centre emblem: double ring, octagon outline, wordmark.
	float r = length(p);
	float ring = fill(abs(r - 1.55) - 0.045, aa) + fill(abs(r - 1.42) - 0.012, aa);
	float oct_line = fill(abs(oct_dist(p) - 1.25) - 0.02, aa);
	float word = fill(wordmark(tp / 0.62) * 0.62 - 0.055, aa);
	// Underline bar under the wordmark.
	float bar = fill(box_dist(tp - vec2(0.0, -0.47), vec2(0.95, 0.035), 0.02), aa);
	float emblem_fill = fill(r - 1.42, aa) * 0.18;  // faint tint disc inside the ring

	// --- Four fictional sponsor-style panels on the diagonals.
	float panel = 0.0;
	float panel_txt = 0.0;
	float panel_red = 0.0;
	for (int k = 0; k < 4; k++) {
		float a = (float(k) * 0.5 + 0.25) * PI;
		vec2 c = 2.75 * vec2(sin(a), cos(a));
		vec2 t = vec2(cos(a), -sin(a));   // tangent
		vec2 n = vec2(sin(a), cos(a));
		vec2 lp = vec2(dot(p - c, t), dot(p - c, n));
		// keep text upright for the +Z side viewer
		if (n.y < 0.0) { lp = -lp; }
		float bd = box_dist(lp, vec2(0.85, 0.27), 0.06);
		float pf = fill(bd, aa);
		panel += pf;
		panel_red += fill(box_dist(lp - vec2(-0.62, 0.0), vec2(0.15, 0.2), 0.03), aa) * pf;
		vec2 tuv = vec2((lp.x + 0.42) / 1.22, 0.5 + lp.y / 0.32);
		float tin = step(0.0, tuv.x) * step(tuv.x, 1.0) * step(0.0, tuv.y) * step(tuv.y, 1.0);
		tuv = clamp(tuv, vec2(0.0, 0.02), vec2(1.0, 0.98));
		panel_txt += texture(text_atlas, vec2((float(k) + tuv.x) * 0.25, (6.0 + tuv.y) * 0.125)).a * tin * pf;
	}

	// Compose (painter's order).
	col = mix(col, mix(col, ink_red, 0.35), emblem_fill);
	col = mix(col, ink_dark * 1.4, clamp(panel, 0.0, 1.0) * 0.92);
	col = mix(col, ink_red, clamp(panel_red, 0.0, 1.0));
	col = mix(col, vec3(0.75), clamp(panel_txt, 0.0, 1.0) * (1.0 - clamp(panel_red, 0.0, 1.0)));
	col = mix(col, ink_red, clamp(ring, 0.0, 1.0));
	col = mix(col, ink_dark, oct_line * 0.85);
	col = mix(col, ink_dark, clamp(word + bar, 0.0, 1.0));
	col = mix(col, band_color, band);
	col = mix(col, vec3(0.85), stripe * (1.0 - band));
	col = mix(col, ink_red, red_line);
	col = mix(col, ink_red * 1.1, red_mark);
	col = mix(col, ink_blue * 1.1, blue_mark);
	ink = clamp(panel + ring + oct_line + word + bar + red_mark + blue_mark + band * 0.5, 0.0, 1.0);

	// --- Wear: scuffs and grime, strongest in the centre and on the canvas (not the band).
	float wear_mask = (1.0 - smoothstep(1.0, 4.2, r)) * 0.7 + 0.3;
	float scuff = smoothstep(0.55, 0.85, fbm(p * 1.7)) * wear_mask;
	float fine = smoothstep(0.6, 0.95, fbm(p * 9.0 + 3.0));
	float grime = fbm(p * 0.6 + 11.0);
	vec3 dirt = vec3(0.58, 0.55, 0.50);
	col = mix(col, col * dirt, (scuff * 0.45 + fine * 0.18) * (1.0 - band * 0.8));
	col *= 0.95 + 0.08 * grime;
	// Faint shoe streaks.
	float streak = smoothstep(0.75, 0.95, vnoise(vec2(dot(p, vec2(0.8, 0.6)) * 14.0, dot(p, vec2(-0.6, 0.8)) * 1.2)));
	col *= 1.0 - streak * 0.06 * wear_mask;

	ALBEDO = col;
	vec2 wuv = p / weave_tile;
	float rough_tex = texture(fabric_rough, wuv).r;
	ROUGHNESS = clamp(mix(0.72, 0.95, rough_tex) - ink * 0.18 - scuff * 0.08, 0.3, 1.0);
	SPECULAR = 0.35;
	METALLIC = 0.0;
	NORMAL_MAP = texture(fabric_normal, wuv).rgb;
	NORMAL_MAP_DEPTH = normal_strength * (1.0 - ink * 0.6);
}
