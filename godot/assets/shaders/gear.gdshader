shader_type spatial;
// Shorts, gloves and wrist tape. ORM blue marks cloth (soft sheen) against leather.
render_mode cull_disabled, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_disable;

void fragment() {
	vec3 col = texture(albedo_tex, UV).rgb;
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
