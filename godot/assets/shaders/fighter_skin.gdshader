shader_type spatial;
// Fighter body: skin texture with an albedo tint, and the boxer-brief region (painted as a
// neutral, low-saturation grey into the body texture) recoloured to the fight shorts colour
// with a waistband trim. The rest-pose height of each vertex is baked into COLOR.r (y / 2)
// by FighterVisual so the waistband can be found regardless of the UV layout.
render_mode cull_back, depth_draw_opaque;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D rough_tex : hint_roughness_g, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 skin_tint : source_color = vec3(1.0);
uniform vec3 shorts_color : source_color = vec3(0.7, 0.05, 0.08);
uniform vec3 trim_color : source_color = vec3(0.95);
// Model-space height (m) of the top of the shorts and the waistband width.
uniform float waist_top = 1.0;
uniform float trim_width = 0.045;
uniform float skin_roughness = 0.55;
uniform float shorts_roughness = 0.78;
uniform float sss = 0.35;

varying float rest_y;

void vertex() {
	rest_y = COLOR.r * 2.0;
}

void fragment() {
	vec3 tex = texture(albedo_tex, UV).rgb;
	float mx = max(tex.r, max(tex.g, tex.b));
	float mn = min(tex.r, min(tex.g, tex.b));
	float sat = (mx - mn) / max(mx, 1e-3);
	// Shorts: low saturation and fairly bright grey. Skin, lips, eyes are saturated.
	float shorts = (1.0 - smoothstep(0.12, 0.2, sat)) * smoothstep(0.1, 0.2, mx)
			* step(rest_y, waist_top + 0.01) * step(0.55, rest_y);
	// Waistband: the top strip of the shorts.
	float trim = shorts * smoothstep(waist_top - trim_width - 0.006, waist_top - trim_width + 0.004, rest_y);
	float lum = dot(tex, vec3(0.299, 0.587, 0.114));
	float shade = clamp(lum / 0.8, 0.25, 1.05);
	vec3 shorts_rgb = mix(shorts_color, trim_color, trim) * shade;
	vec3 skin = tex * skin_tint;
	ALBEDO = mix(skin, shorts_rgb, shorts);
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	NORMAL_MAP_DEPTH = mix(1.0, 0.6, shorts);
	float r = texture(rough_tex, UV).g;
	ROUGHNESS = mix(clamp(r * 0.6 + skin_roughness * 0.4, 0.3, 0.9), shorts_roughness, shorts);
	SPECULAR = mix(0.45, 0.2, shorts);
	SSS_STRENGTH = sss * (1.0 - shorts);
	BACKLIGHT = vec3(0.0);
}
