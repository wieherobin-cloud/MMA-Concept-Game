shader_type spatial;
// Skin of the own fighters: painted sheets (albedo, normal, occlusion / roughness) plus a
// tiling pore detail for close-ups and sweat.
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

void fragment() {
	vec4 a = texture(albedo_tex, UV);
	vec3 orm = texture(orm_tex, UV).rgb;
	vec4 det = texture(detail_tex, UV * detail_scale);
	float near = 1.0 - smoothstep(1.2, 4.5, -VERTEX.z);
	vec3 n = texture(normal_tex, UV).rgb;
	n.xy += (det.rg - 0.5) * detail_depth * near;
	vec3 col = a.rgb * mix(1.0, mix(0.90, 1.04, det.b), near);
	NORMAL_MAP = n;
	float wet = sweat * smoothstep(0.35, 0.75, texture(detail_tex, UV * 3.1).b * 0.5 + texture(detail_tex, UV * 7.7 + 0.31).b * 0.5 + 0.18);
	float r = clamp(orm.g - wet * 0.17, 0.24, 0.95);
	ALBEDO = col;
	AO = orm.r;
	AO_LIGHT_AFFECT = 0.35;
	ROUGHNESS = r;
	SPECULAR = 0.42;
	SSS_STRENGTH = sss;
}
