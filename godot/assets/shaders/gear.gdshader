shader_type spatial;
// Shorts, gloves and wrist tape. ORM blue marks cloth (soft sheen) against leather.
render_mode cull_disabled, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_disable;

// The painted main colour of the shorts and glove straps (linear), and what it is shown as: the
// fighter's corner. Cut, stripes, lettering and emblems are painted in other colours and stay.
uniform vec3 paint_color = vec3(1.0, 0.0, 0.0);
uniform vec3 corner_color = vec3(1.0, 0.0, 0.0);
uniform float recolor = 0.0;
// Second outfit: light side panels, trim and gloves for dark ones, and the other way round.
uniform float second = 0.0;

const float WHITE = 0.72;

// How much of the main colour is in a texel (1 = all): its strongest channel above the others.
float paint_share(vec3 c) {
	vec3 main = step(max(paint_color.r, max(paint_color.g, paint_color.b)), paint_color);
	vec3 rest = 1.0 - main;
	vec3 o = c * rest;
	vec3 po = paint_color * rest;
	float own = dot(paint_color, main) - max(po.r, max(po.g, po.b));
	return max(0.0, dot(c, main) - max(o.r, max(o.g, o.b))) / own;
}

vec3 dress(vec3 c) {
	float share = paint_share(c);
	// A thin line painted brighter than the main colour is an accent and keeps its colour.
	float accent = smoothstep(1.3, 1.5, share);
	vec3 other = max(vec3(0.0), c - share * paint_color);
	// (The cloth's own shading makes the share vary a little below 1: that is still main colour.)
	vec3 turned = max(vec3(0.0), clamp(1.0 - share / 0.8, 0.0, 1.0) * WHITE - other);
	other = mix(other, turned, second);
	return mix(other + share * corner_color, c, accent);
}

void fragment() {
	vec3 col = texture(albedo_tex, UV).rgb;
	col = mix(col, dress(col), recolor);
	vec3 orm = texture(orm_tex, UV).rgb;
	float cloth = step(0.5, orm.b);
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	ALBEDO = FRONT_FACING ? col : col * 0.35;
	AO = FRONT_FACING ? orm.r : 0.5;
	AO_LIGHT_AFFECT = 0.35;
	ROUGHNESS = orm.g;
	SPECULAR = mix(0.5, 0.22, cloth);
	RIM = 0.22 * cloth;
	RIM_TINT = 0.75;
}
