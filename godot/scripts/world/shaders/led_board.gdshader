// Fictional LED ribbon boards (barrier wall, apron skirt, upper-tier fascia). UV.x = metres
// along the board, UV.y = 0 bottom .. 1 top. Abstract scrolling graphics only: colour
// panels, chevrons and block "lettering" - no real names or logos.
shader_type spatial;
render_mode cull_back, specular_disabled;

uniform float time = 0.0;
uniform float brightness = 0.85;
uniform float scroll_speed = 0.6;
uniform float panel_length = 9.0;
uniform vec3 color_a : source_color = vec3(0.75, 0.06, 0.08);
uniform vec3 color_b : source_color = vec3(0.08, 0.16, 0.6);
uniform vec3 color_c : source_color = vec3(0.85, 0.85, 0.9);
uniform sampler2D text_atlas : hint_default_transparent, filter_linear_mipmap, repeat_disable;

float hash(float n) { return fract(sin(n * 12.9898) * 43758.5453); }

void fragment() {
	float x = UV.x + time * scroll_speed;
	float y = UV.y;
	float idx = floor(x / panel_length);
	float px = fract(x / panel_length);
	float h = hash(idx);
	vec3 base = (h < 0.33) ? color_a : ((h < 0.66) ? color_b : vec3(0.05, 0.05, 0.06));
	vec3 col = base * (0.45 + 0.25 * y);
	// Chevrons
	float chev = step(0.5, fract((px * panel_length) * 0.9 + abs(y - 0.5) * 0.9));
	col = mix(col, base * 0.75, chev * step(px, 0.25));
	// Real text from the baked atlas (Arena._bake_text_atlas): one of 6 rows per panel,
	// reads left-to-right from the viewer side (UVs of inward boards are mirrored).
	float tu = (px - 0.3) / 0.66;
	float tv = 1.0 - (y - 0.14) / 0.72;
	float tin = step(0.0, tu) * step(tu, 1.0) * step(0.0, tv) * step(tv, 1.0);
	float row = mod(idx, 6.0);
	float letter = tin * texture(text_atlas, vec2(clamp(tu, 0.0, 1.0), (row + clamp(tv, 0.03, 0.97)) * 0.125)).a;
	col = mix(col, color_c, letter);
	// Emblem on the left: octagon ring.
	vec2 e = vec2((px - 0.2) * panel_length / 0.9, (y - 0.5) * 1.0 / 0.9);
	vec2 ea = abs(e);
	float eo = max(max(ea.x, ea.y), (ea.x + ea.y) * 0.7071);
	col = mix(col, color_c, step(abs(eo - 0.32), 0.06) * step(0.33, h));
	// LED pixel grid.
	vec2 g = fract(vec2(UV.x * 90.0, y * 24.0));
	float px_mask = 0.82 + 0.18 * smoothstep(0.5, 0.2, length(g - 0.5));
	ALBEDO = vec3(0.0);
	ROUGHNESS = 1.0;
	EMISSION = col * brightness * px_mask;
}
