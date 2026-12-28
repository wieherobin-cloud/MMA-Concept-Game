shader_type spatial;
// Hair and beards. COLOR.b selects the kind: 0 = fur shell (strands cut out by cell noise around
// the root position in UV / UV2.x), 0.5 = strand card, 1 = twisted rope. COLOR.r = height in the shell.
render_mode cull_disabled, depth_draw_opaque, alpha_to_coverage;

uniform vec3 hair_color : source_color = vec3(0.1, 0.07, 0.05);
uniform float gloss : hint_range(0.0, 1.0) = 0.35;

varying vec3 strand;
varying flat float kind;
varying float unit;
varying float shine_v;

float h31(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

vec3 h33(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx);
}

void vertex() {
	strand = normalize((MODELVIEW_MATRIX * vec4(TANGENT, 0.0)).xyz);
	kind = COLOR.b;
}

void fragment() {
	float t = COLOR.r;
	float tone = 1.0;
	float root = 1.0;
	float shine = 1.0;
	if (kind < 0.25) {
		vec3 q = vec3(UV, UV2.x) / UV2.y;
		// Strands never get thinner than about a pixel and a half: further away they join into tufts.
		float px = length(fwidth(q));
		float lod = max(0.0, ceil(log2(px * 1.15)));
		// ... and the coat closes and evens out.
		float far = smoothstep(0.35, 2.2, px);
		q *= exp2(-lod);
		px *= exp2(-lod);
		vec3 c = floor(q - 0.5);
		float best = 9.0;
		float id = 0.0;
		for (int i = 0; i < 8; i++) {
			vec3 o = c + vec3(float(i & 1), float((i >> 1) & 1), float((i >> 2) & 1));
			vec3 d = o + 0.15 + 0.7 * h33(o) - q;
			float l = dot(d, d);
			if (l < best) {
				best = l;
				id = h31(o + 7.0);
			}
		}
		float grow = (0.45 + 0.55 * sqrt(id)) * smoothstep(0.02, 0.45, COLOR.g + (id - 0.5) * 0.45);
		float u = clamp(t / max(grow, 0.01), 0.0, 1.0);
		float rad = mix(mix(0.86, 0.26, u * u), 1.0, far * (1.0 - 0.6 * u));
		ALPHA = clamp((rad - sqrt(best)) / max(px, 0.05) + 0.5, 0.0, 1.0) * step(t, grow);
		tone = mix(0.68 + 0.64 * h31(floor(q) + 3.0), 1.0, far * 0.8);
		root = mix(mix(0.30, 1.0, t * t * 0.4 + t * 0.6), 0.75, far * 0.6);
		shine = 1.0 - 0.75 * far;
	} else if (kind < 0.75) {
		float n = 7.0;
		float x = UV.x * n + UV2.x * 31.0;
		float k = floor(x);
		float r1 = h31(vec3(k, floor(UV2.x * 977.0), 3.0));
		float r2 = h31(vec3(k, floor(UV2.x * 977.0), 9.0));
		float f = abs(fract(x) - 0.5) * 2.0;
		float tip = 0.62 + 0.38 * r1;
		float w = 0.92 * (1.0 - smoothstep(0.35 * tip, tip, UV.y));
		float edge = smoothstep(0.0, 0.10, UV.x) * smoothstep(1.0, 0.90, UV.x);
		float px = max(fwidth(x) * 2.0, 0.08);
		ALPHA = clamp((w * mix(0.55, 1.0, edge) - f) / px + 0.5, 0.0, 1.0) * step(UV.y, tip);
		tone = 0.70 + 0.60 * r2;
		root = mix(0.30, 1.0, smoothstep(0.0, 0.75, UV.y));
	} else {
		ALPHA = 1.0;
		tone = 0.55 + 0.75 * COLOR.a;
		root = mix(0.35, 1.0, smoothstep(0.0, 0.5, UV.y));
	}
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ALPHA_ANTIALIASING_EDGE = 0.35;
	unit = root;
	shine_v = shine;
	ALBEDO = hair_color * tone * mix(0.55, 1.0, root);
	AO = root;
	AO_LIGHT_AFFECT = 0.5;
	ROUGHNESS = 0.55;
	SPECULAR = 0.25;
}

void light() {
	vec3 d = normalize(strand);
	float wrap = clamp(dot(NORMAL, LIGHT) * 0.7 + 0.3, 0.0, 1.0);
	DIFFUSE_LIGHT += wrap * ATTENUATION * LIGHT_COLOR / PI;
	float th = dot(d, normalize(LIGHT + VIEW));
	float s = sqrt(max(0.0, 1.0 - th * th));
	SPECULAR_LIGHT += gloss * (kind > 0.75 ? 0.35 : 1.0) * (0.10 * pow(s, 90.0) + 0.045 * pow(s, 14.0)) * wrap * unit * shine_v * ATTENUATION * LIGHT_COLOR;
}
