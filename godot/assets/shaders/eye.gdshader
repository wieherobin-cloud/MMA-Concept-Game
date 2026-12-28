shader_type spatial;
// Eyeball: UV is an angular map around the straight-ahead axis (radius 1 = 1.75 rad).
render_mode cull_back, depth_draw_opaque;

uniform vec3 iris_color : source_color = vec3(0.25, 0.14, 0.06);
// Gaze in radians: x to the fighter's left, y up.
uniform vec2 gaze = vec2(0.0);
// How far the lids are shut: the eyeball draws back behind them, so that it never shows through.
uniform float shut : hint_range(0.0, 1.0) = 0.0;
uniform float redness : hint_range(0.0, 1.0) = 0.25;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	// The corners lie under the lids: they stay clear of the skin around the opening.
	float side = abs((UV.x - 0.5) * 2.0 * 1.75);
	VERTEX -= NORMAL * (0.0014 * smoothstep(0.45, 0.85, side) + 0.0016 * shut);
}

void fragment() {
	vec2 a = (UV - 0.5) * 2.0 * 1.75;
	a.y = -a.y;
	vec2 d = a - gaze;
	float r = length(d);
	float ang = atan(d.y, d.x);
	const float IRIS = 0.50;
	const float PUPIL = 0.17;
	float veins = smoothstep(0.90, 1.0, 1.0 - abs(noise(vec2(ang * 14.0, r * 6.0)) - 0.5) * 2.0) * smoothstep(0.60, 1.4, r) * 0.5;
	vec3 white = mix(vec3(0.72, 0.68, 0.64), vec3(0.62, 0.30, 0.26), clamp(veins * redness * 1.6 + redness * 0.25 * smoothstep(0.8, 1.5, r), 0.0, 1.0));
	float fib = noise(vec2(ang * 22.0, r * 7.0)) * 0.6 + noise(vec2(ang * 55.0, r * 4.0)) * 0.4;
	float ring = smoothstep(IRIS - 0.10, IRIS, r);
	vec3 iris = iris_color * (0.55 + 1.05 * fib) * mix(1.5, 0.75, smoothstep(PUPIL, IRIS, r));
	iris = mix(iris, iris_color * 0.18, ring);
	iris = mix(vec3(0.004), iris, smoothstep(PUPIL - 0.02, PUPIL + 0.03, r));
	vec3 col = mix(iris, white, smoothstep(IRIS - 0.015, IRIS + 0.035, r));
	// The lids keep light away from the upper half and the corners.
	float shade = mix(0.42, 1.0, smoothstep(0.62, 0.05, a.y)) * mix(0.55, 1.0, smoothstep(1.15, 0.45, abs(a.x)));
	ALBEDO = col * shade;
	ROUGHNESS = 0.07;
	SPECULAR = 0.55 * shade;
	SSS_STRENGTH = 0.0;
}
