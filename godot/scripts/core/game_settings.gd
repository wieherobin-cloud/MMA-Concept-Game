extends Node
## Autoload "GameSettings": graphics quality presets, applied to the root viewport and the
## RenderingServer, persisted in user://settings.cfg.
##
## NOTE: no `class_name` on purpose. A class_name equal to the autoload name is a parse
## error in Godot 4 ("Class 'GameSettings' hides an autoload singleton"). Access it as the
## autoload: `GameSettings.set_quality(GameSettings.Quality.HIGH)`, `GameSettings.preset()`.
##
## Viewport/RenderingServer-level settings (AA, scaling, shadow atlases, effect quality,
## LOD) are applied here. Scene-level settings (which effects are on in the Environment,
## crowd size, light shadows) are read from preset() by Arena / ArenaEnvironment
## `apply_quality(preset)`, which Game calls from its quality_changed handler.

signal quality_changed(q: int)

enum Quality { LOW, MEDIUM, HIGH, ULTRA }

const QUALITY_NAMES: PackedStringArray = ["Low", "Medium", "High", "Ultra"]
const SETTINGS_PATH := "user://settings.cfg"

## Preset table. Keys:
##  msaa: Viewport.MSAA_*; screen_aa: Viewport.SCREEN_SPACE_AA_*; taa: bool
##  scaling_mode: Viewport.SCALING_3D_MODE_*; scaling_scale: float; fsr_sharpness: float
##  shadow_atlas: positional shadow atlas size; directional_shadow: directional atlas size
##  soft_shadow: RenderingServer.SHADOW_QUALITY_*; key_shadow: bool (overhead key light)
##  fill_shadow: bool (second shadow-casting light); fence_shadow: bool
##  ssao / ssil / sdfgi / ssr / volumetric_fog / glow: bool; *_quality: RS enum values
##  fog_volume: [size, depth]; crowd_count: int; lod_threshold: float (mesh_lod_threshold px)
##  anisotropic: Viewport.ANISOTROPY_*; crowd_lights: int (dim stand lights)
const PRESETS: Array[Dictionary] = [
	{  # LOW: FSR 1 upscaled from 77 %, FXAA, cheapest effects; still the same look.
		"name": "Low",
		"msaa": Viewport.MSAA_DISABLED, "screen_aa": Viewport.SCREEN_SPACE_AA_FXAA, "taa": false,
		"scaling_mode": Viewport.SCALING_3D_MODE_FSR, "scaling_scale": 0.77, "fsr_sharpness": 0.35,
		"shadow_atlas": 2048, "directional_shadow": 2048,
		"soft_shadow": RenderingServer.SHADOW_QUALITY_SOFT_LOW,
		"key_shadow": true, "fill_shadow": false, "fence_shadow": false,
		"ssao": false, "ssao_quality": RenderingServer.ENV_SSAO_QUALITY_VERY_LOW,
		"ssil": false, "ssil_quality": RenderingServer.ENV_SSIL_QUALITY_VERY_LOW,
		"sdfgi": false, "ssr": false,
		"volumetric_fog": false, "fog_volume": [64, 32],
		"glow": true,
		"crowd_count": 2000, "crowd_lights": 2, "lod_threshold": 4.0,
		"anisotropic": Viewport.ANISOTROPY_2X,
	},
	{  # MEDIUM: native, MSAA 2x, SSAO, thin volumetric haze.
		"name": "Medium",
		"msaa": Viewport.MSAA_2X, "screen_aa": Viewport.SCREEN_SPACE_AA_DISABLED, "taa": false,
		"scaling_mode": Viewport.SCALING_3D_MODE_BILINEAR, "scaling_scale": 1.0, "fsr_sharpness": 0.2,
		"shadow_atlas": 4096, "directional_shadow": 2048,
		"soft_shadow": RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM,
		"key_shadow": true, "fill_shadow": false, "fence_shadow": true,
		"ssao": true, "ssao_quality": RenderingServer.ENV_SSAO_QUALITY_LOW,
		"ssil": false, "ssil_quality": RenderingServer.ENV_SSIL_QUALITY_LOW,
		"sdfgi": false, "ssr": false,
		"volumetric_fog": true, "fog_volume": [64, 48],
		"glow": true,
		"crowd_count": 4000, "crowd_lights": 4, "lod_threshold": 2.0,
		"anisotropic": Viewport.ANISOTROPY_4X,
	},
	{  # HIGH (default): MSAA 2x + TAA, SSAO + SSIL, filtered volumetric fog.
		"name": "High",
		"msaa": Viewport.MSAA_2X, "screen_aa": Viewport.SCREEN_SPACE_AA_DISABLED, "taa": true,
		"scaling_mode": Viewport.SCALING_3D_MODE_BILINEAR, "scaling_scale": 1.0, "fsr_sharpness": 0.2,
		"shadow_atlas": 4096, "directional_shadow": 4096,
		"soft_shadow": RenderingServer.SHADOW_QUALITY_SOFT_HIGH,
		"key_shadow": true, "fill_shadow": true, "fence_shadow": true,
		"ssao": true, "ssao_quality": RenderingServer.ENV_SSAO_QUALITY_MEDIUM,
		"ssil": true, "ssil_quality": RenderingServer.ENV_SSIL_QUALITY_LOW,
		"sdfgi": false, "ssr": false,
		"volumetric_fog": true, "fog_volume": [96, 64],
		"glow": true,
		"crowd_count": 7000, "crowd_lights": 8, "lod_threshold": 1.0,
		"anisotropic": Viewport.ANISOTROPY_8X,
	},
	{  # ULTRA: MSAA 4x + TAA, SDFGI bounce light, SSR, dense fog volume, full crowd.
		"name": "Ultra",
		"msaa": Viewport.MSAA_4X, "screen_aa": Viewport.SCREEN_SPACE_AA_DISABLED, "taa": true,
		"scaling_mode": Viewport.SCALING_3D_MODE_BILINEAR, "scaling_scale": 1.0, "fsr_sharpness": 0.2,
		"shadow_atlas": 8192, "directional_shadow": 4096,
		"soft_shadow": RenderingServer.SHADOW_QUALITY_SOFT_ULTRA,
		"key_shadow": true, "fill_shadow": true, "fence_shadow": true,
		"ssao": true, "ssao_quality": RenderingServer.ENV_SSAO_QUALITY_HIGH,
		"ssil": true, "ssil_quality": RenderingServer.ENV_SSIL_QUALITY_MEDIUM,
		"sdfgi": true, "ssr": true,
		"volumetric_fog": true, "fog_volume": [128, 96],
		"glow": true,
		"crowd_count": 11000, "crowd_lights": 8, "lod_threshold": 0.5,
		"anisotropic": Viewport.ANISOTROPY_16X,
	},
]

var quality: int = Quality.HIGH


func _ready() -> void:
	quality = _load_quality()
	_apply_viewport(PRESETS[quality])


## Current preset dictionary (do not modify).
func preset() -> Dictionary:
	return PRESETS[quality]


static func preset_for(q: int) -> Dictionary:
	return PRESETS[clampi(q, 0, PRESETS.size() - 1)]


func quality_name(q: int = -1) -> String:
	return QUALITY_NAMES[quality if q < 0 else clampi(q, 0, 3)]


## Apply a quality level: viewport/RenderingServer settings, persist, emit quality_changed.
func set_quality(q: int, persist: bool = true) -> void:
	quality = clampi(q, Quality.LOW, Quality.ULTRA)
	_apply_viewport(PRESETS[quality])
	if persist:
		_save_quality()
	quality_changed.emit(quality)


func _apply_viewport(p: Dictionary) -> void:
	var vp := get_viewport()
	if vp == null:
		return
	vp.msaa_3d = p.msaa
	vp.screen_space_aa = p.screen_aa
	vp.use_taa = p.taa
	vp.scaling_3d_mode = p.scaling_mode
	vp.scaling_3d_scale = p.scaling_scale
	vp.fsr_sharpness = p.fsr_sharpness
	vp.mesh_lod_threshold = p.lod_threshold
	vp.anisotropic_filtering_level = p.anisotropic
	vp.positional_shadow_atlas_size = p.shadow_atlas
	vp.positional_shadow_atlas_16_bits = true
	# Few shadowed lights: give quadrant 0 one full-size slot for the overhead key light.
	vp.set_positional_shadow_atlas_quadrant_subdiv(0, Viewport.SHADOW_ATLAS_QUADRANT_SUBDIV_1)
	vp.set_positional_shadow_atlas_quadrant_subdiv(1, Viewport.SHADOW_ATLAS_QUADRANT_SUBDIV_1)
	vp.set_positional_shadow_atlas_quadrant_subdiv(2, Viewport.SHADOW_ATLAS_QUADRANT_SUBDIV_4)
	vp.set_positional_shadow_atlas_quadrant_subdiv(3, Viewport.SHADOW_ATLAS_QUADRANT_SUBDIV_16)
	RenderingServer.directional_shadow_atlas_set_size(p.directional_shadow, true)
	RenderingServer.positional_soft_shadow_filter_set_quality(p.soft_shadow)
	RenderingServer.directional_soft_shadow_filter_set_quality(p.soft_shadow)
	var q: int = p.ssao_quality
	RenderingServer.environment_set_ssao_quality(q, q <= RenderingServer.ENV_SSAO_QUALITY_LOW, 0.5, 2, 50.0, 300.0)
	var qi: int = p.ssil_quality
	RenderingServer.environment_set_ssil_quality(qi, qi <= RenderingServer.ENV_SSIL_QUALITY_MEDIUM, 0.5, 4, 50.0, 300.0)
	var fv: Array = p.fog_volume
	RenderingServer.environment_set_volumetric_fog_volume_size(fv[0], fv[1])
	RenderingServer.environment_set_volumetric_fog_filter_active(quality >= Quality.HIGH)
	RenderingServer.environment_set_sdfgi_ray_count(
		RenderingServer.ENV_SDFGI_RAY_COUNT_32 if quality >= Quality.ULTRA else RenderingServer.ENV_SDFGI_RAY_COUNT_16)
	RenderingServer.environment_set_sdfgi_frames_to_converge(RenderingServer.ENV_SDFGI_CONVERGE_IN_15_FRAMES)
	RenderingServer.environment_glow_set_use_bicubic_upscale(quality >= Quality.HIGH)


func _load_quality() -> int:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return Quality.HIGH
	return clampi(int(cfg.get_value("graphics", "quality", Quality.HIGH)), Quality.LOW, Quality.ULTRA)


func _save_quality() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)  # keep other sections written by other systems
	cfg.set_value("graphics", "quality", quality)
	cfg.save(SETTINGS_PATH)
