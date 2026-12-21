// Instanced crowd (MultiMesh). Zero CPU cost per spectator: idle sway, cheering (arms up,
// bouncing), standing vs seated, skin/hair/pants variation and the odd phone light are
// all derived from per-instance data.
//  INSTANCE COLOR  = shirt colour
//  INSTANCE_CUSTOM = (phase 0..1, excitement 0..1, skin 0..1, flags: 1 standing + 2 phone)
//  UV2.x = part (0 torso, 1 arm, 2 head, 3 legs), UV2.y = 0 at shoulder .. 1 at hand,
//          for the head 0 = face .. 1 = hair
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_lambert, specular_disabled;

uniform float time = 0.0;
uniform float hype = 0.25; // global crowd excitement (0 calm .. 1 roaring)

varying flat float v_part;
varying float v_t;
varying flat vec4 v_custom;
varying flat vec3 v_shirt;
varying flat float v_phone;

const float SHOULDER_Y = 1.02;
const float SHOULDER_X = 0.235;

vec3 rot_x(vec3 p, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec3(p.x, p.y * c - p.z * s, p.y * s + p.z * c);
}

vec3 rot_z(vec3 p, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec3(p.x * c - p.y * s, p.x * s + p.y * c, p.z);
}

void vertex() {
	vec4 cd = INSTANCE_CUSTOM;
	float phase = cd.x * 6.2831853;
	float flags = cd.w;
	float standing = mod(flags, 2.0);
	float phone = step(1.5, flags);
	float excite = clamp(cd.y + hype - 0.25, 0.0, 1.0);
	float cheer = step(0.6, excite);
	float part = UV2.x;
	vec3 v = VERTEX;

	// Arms: idle in the lap, cheering ones pump overhead, phone holders hold one arm up.
	if (part > 0.5 && part < 1.5) {
		float side = sign(v.x);
		vec3 pivot = vec3(side * SHOULDER_X, SHOULDER_Y, 0.0);
		float pump = 0.5 + 0.5 * sin(time * (5.0 + cd.x * 3.0) + phase);
		float raise = cheer * (2.3 + 0.5 * pump);
		float phone_arm = phone * step(0.0, side) * 2.2;
		float a = max(raise, phone_arm);
		vec3 lp = v - pivot;
		lp = rot_x(lp, -a);
		lp = rot_z(lp, side * a * 0.12);
		v = lp + pivot;
	}
	// Standing: lift the upper body, stretch the legs.
	if (standing > 0.5) {
		if (part < 2.5 || v.y > 0.3) {
			v.y += 0.38;
			v.z -= 0.08;
		}
	}
	// Idle sway + bounce for excited fans (whole body except feet).
	float above = smoothstep(0.1, 0.6, VERTEX.y);
	float bounce = max(0.0, sin(time * (4.5 + cd.x * 2.0) + phase)) * 0.09 * cheer;
	float sway = sin(time * 0.7 + phase) * 0.03 * (0.3 + excite);
	v.y += bounce * above;
	v.x += sway * above * VERTEX.y;
	VERTEX = v;

	v_part = part;
	v_t = UV2.y;
	v_custom = cd;
	v_shirt = COLOR.rgb;
	v_phone = phone * step(0.0, VERTEX.x);
}

void fragment() {
	vec4 cd = v_custom;
	float skin_t = cd.z;
	vec3 skin = mix(vec3(0.68, 0.48, 0.36), vec3(0.18, 0.11, 0.07), skin_t * skin_t);
	vec3 hair = mix(vec3(0.03, 0.025, 0.02), vec3(0.35, 0.25, 0.14), step(0.8, fract(cd.x * 13.7)));
	vec3 pants = mix(vec3(0.03, 0.035, 0.05), vec3(0.12, 0.13, 0.17), fract(cd.x * 7.31));
	vec3 col = v_shirt;
	float emission = 0.0;
	if (v_part > 2.5) {
		col = pants;
	} else if (v_part > 1.5) {
		col = mix(skin, hair, step(0.55, v_t));
	} else if (v_part > 0.5) {
		// sleeve then forearm skin then hand
		col = mix(v_shirt, skin, step(0.45 - 0.25 * step(0.5, fract(cd.x * 5.3)), v_t));
		// Phone screen glow at the raised hand.
		emission = step(0.5, v_phone) * step(0.92, v_t);
	}
	ALBEDO = col;
	ROUGHNESS = 0.9;
	EMISSION = vec3(0.75, 0.85, 1.0) * emission * 1.5;
}
