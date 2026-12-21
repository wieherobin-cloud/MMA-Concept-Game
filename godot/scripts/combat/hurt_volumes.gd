class_name HurtVolumes
extends RefCounted
## World-space hurt volumes of one fighter; call update() before testing.
## Shapes and sizes: see HitDetection.

var head: Vector3
var torso_a: Vector3
var torso_b: Vector3
var leg_l_a: Vector3
var leg_l_b: Vector3
var leg_r_a: Vector3
var leg_r_b: Vector3


func update(x: float, z: float, yaw: float, height_scale: float) -> void:
	head = HitDetection.local_to_world(x, z, yaw, 0.0, HitDetection.HEAD_Y, HitDetection.HEAD_Z, height_scale)
	torso_a = HitDetection.local_to_world(x, z, yaw, 0.0, HitDetection.TORSO_Y0, 0.0, height_scale)
	torso_b = HitDetection.local_to_world(x, z, yaw, 0.0, HitDetection.TORSO_Y1, 0.0, height_scale)
	leg_l_a = HitDetection.local_to_world(x, z, yaw, HitDetection.LEG_X, HitDetection.LEG_Y0, HitDetection.LEG_Z, height_scale)
	leg_l_b = HitDetection.local_to_world(x, z, yaw, HitDetection.LEG_X, HitDetection.LEG_Y1, HitDetection.LEG_Z, height_scale)
	leg_r_a = HitDetection.local_to_world(x, z, yaw, -HitDetection.LEG_X, HitDetection.LEG_Y0, -HitDetection.LEG_Z, height_scale)
	leg_r_b = HitDetection.local_to_world(x, z, yaw, -HitDetection.LEG_X, HitDetection.LEG_Y1, -HitDetection.LEG_Z, height_scale)
