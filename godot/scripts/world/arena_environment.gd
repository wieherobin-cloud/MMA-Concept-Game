class_name ArenaEnvironment
extends WorldEnvironment
## Broadcast look for a dark arena: AgX tonemap, exposure tuned for strong overhead key
## lights, SSAO/SSIL contact shading, glow on the lights, thin volumetric haze so the
## spot beams read, and a dimmed CC0 HDRI (Poly Haven "Circus Arena") for ambient light
## and reflections. Quality-dependent parts are toggled in apply_quality(preset).

const HDRI_PATH := "res://assets/hdri/circus_arena_1k.hdr"

var env: Environment


func _init() -> void:
	name = "ArenaEnvironment"
	env = Environment.new()
	environment = env
	_build()


func _build() -> void:
	# Background / ambient: dim HDRI of an arena interior.
	var sky_mat := PanoramaSkyMaterial.new()
	var hdri := load(HDRI_PATH) as Texture2D
	if hdri:
		sky_mat.panorama = hdri
		sky_mat.energy_multiplier = 0.12
		var sky := Sky.new()
		sky.sky_material = sky_mat
		sky.radiance_size = Sky.RADIANCE_SIZE_128
		sky.process_mode = Sky.PROCESS_MODE_QUALITY
		env.sky = sky
		env.background_mode = Environment.BG_SKY
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
		env.ambient_light_sky_contribution = 1.0
		env.ambient_light_energy = 0.55
	else:
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(0.02, 0.02, 0.03)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.12, 0.12, 0.16)
		env.ambient_light_energy = 0.4
	env.background_energy_multiplier = 0.25

	# Tonemap: AgX keeps the hot spots on the white canvas from clipping to flat white.
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0
	env.tonemap_white = 12.0
	env.tonemap_agx_contrast = 1.25

	# Glow / bloom on light housings, LED strips, phone lights.
	env.glow_enabled = true
	env.glow_normalized = false
	env.glow_intensity = 0.4
	env.glow_strength = 1.0
	env.glow_bloom = 0.02
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.glow_hdr_threshold = 2.2
	env.glow_hdr_scale = 2.0
	for i in 7:
		env.set_glow_level(i, 0.0)
	env.set_glow_level(1, 0.6)
	env.set_glow_level(2, 0.8)
	env.set_glow_level(3, 0.7)
	env.set_glow_level(4, 0.4)
	env.set_glow_level(5, 0.25)

	# Screen-space AO / indirect light (enabled per preset).
	env.ssao_radius = 1.2
	env.ssao_intensity = 2.2
	env.ssao_power = 1.6
	env.ssao_detail = 0.6
	env.ssao_light_affect = 0.15
	env.ssao_ao_channel_affect = 0.2
	env.ssil_radius = 4.0
	env.ssil_intensity = 0.9
	env.ssil_sharpness = 0.9

	# SDFGI (ULTRA only): arena interior is small; 4 cascades from 0.4 m.
	env.sdfgi_use_occlusion = true
	env.sdfgi_cascades = 4
	env.sdfgi_min_cell_size = 0.25
	env.sdfgi_y_scale = Environment.SDFGI_Y_SCALE_75_PERCENT
	env.sdfgi_energy = 0.9
	env.sdfgi_bounce_feedback = 0.4

	env.ssr_max_steps = 48
	env.ssr_fade_in = 0.15
	env.ssr_fade_out = 2.0
	env.ssr_depth_tolerance = 0.25

	# Thin haze: only the spot beams light it, the dark hall stays dark.
	env.volumetric_fog_density = 0.0045
	env.volumetric_fog_albedo = Color(0.9, 0.9, 0.95)
	env.volumetric_fog_emission = Color(0.0, 0.0, 0.0)
	env.volumetric_fog_anisotropy = 0.55
	env.volumetric_fog_length = 48.0
	env.volumetric_fog_detail_spread = 2.0
	env.volumetric_fog_ambient_inject = 0.0
	env.volumetric_fog_sky_affect = 0.0
	env.volumetric_fog_temporal_reprojection_enabled = true
	env.volumetric_fog_temporal_reprojection_amount = 0.85

	# Slight broadcast grade.
	env.adjustment_enabled = true
	env.adjustment_brightness = 1.0
	env.adjustment_contrast = 1.06
	env.adjustment_saturation = 1.08


func apply_quality(p: Dictionary) -> void:
	env.ssao_enabled = p.get("ssao", false)
	env.ssil_enabled = p.get("ssil", false)
	env.sdfgi_enabled = p.get("sdfgi", false)
	env.ssr_enabled = p.get("ssr", false)
	env.glow_enabled = p.get("glow", true)
	env.volumetric_fog_enabled = p.get("volumetric_fog", false)
	# Without SDFGI the ambient term does the bounce light's job.
	env.ambient_light_energy = 0.35 if env.sdfgi_enabled else 0.55
