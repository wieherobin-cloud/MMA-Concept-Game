// Shared "near cage occludes the fight" fade (port of the prototype's screen-door fade).
// Arena.update_visual() sets occ_focus / occ_half_width from the broadcast camera each frame.
// Returns 0 (keep) .. 1 (fully faded) for a fragment at world position w seen from cam.
uniform vec3 occ_focus = vec3(0.0, 1.0, 0.0);  // fight centre at chest height
uniform float occ_half_width = 2.2;           // horizontal half extent of the fight (m)
uniform float occ_half_height = 1.5;          // vertical half extent of the fight (m)
uniform float occ_enabled = 1.0;

float occlusion_fade(vec3 w, vec3 cam) {
	vec3 to_f = occ_focus - cam;
	float df = length(to_f);
	vec3 dir = to_f / max(df, 1e-4);
	vec3 to_w = w - cam;
	float along = dot(to_w, dir);
	if (along <= 0.05) {
		return 0.0;
	}
	// Only geometry clearly in front of the fight.
	float in_front = 1.0 - smoothstep(df - 1.9, df - 0.9, along);
	// Offset from the view ray, projected to the fight's depth.
	vec3 lat = (to_w - dir * along) * (df / along);
	vec3 right = normalize(cross(dir, vec3(0.0, 1.0, 0.0)));
	float lh = dot(lat, right);
	float lv = length(lat - right * lh);
	float e = length(vec2(lh / occ_half_width, lv / occ_half_height));
	return occ_enabled * in_front * (1.0 - smoothstep(1.0, 1.45, e));
}

// 4x4 ordered dither threshold in (0, 1).
float bayer4(vec2 frag) {
	ivec2 p = ivec2(mod(frag, 4.0));
	int i = p.x + p.y * 4;
	int m[16] = int[16](0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5);
	return (float(m[i]) + 0.5) / 16.0;
}
