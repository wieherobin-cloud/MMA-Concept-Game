class_name HurtVolumes
extends RefCounted
## World-space hurt volumes of one fighter, shaped like the body (shapes and radii: see
## HitDetection). update_combatant() places them from the fighter's simulation state through
## the kinematic proxy (HurtProxy: baked key poses of the rendered body, looked up from sim
## state only), so they follow the archetype stance, strikes, guard, hit reactions, body
## hurt, rocked, knockdowns and every grapple position.
##
## Volumes (point pairs in `p`, HurtProxy.P_* indices):
##   head capsule  P_HEAD_A - P_HEAD_B     neck capsule  P_NECK_A - P_NECK_B
##   chest capsule P_CHEST_L - P_CHEST_R   abdomen       P_ABD_A - P_ABD_B
##   thighs P_HIP_* - P_KNEE_*, shins P_KNEE_* - P_ANKLE_*
##   upper arms P_SH_* - P_EL_*, forearms P_EL_* - P_FIST_* (+ glove sphere at P_FIST_*)
## `scale` = the fighter's height scale (radii scale with it: the model is scaled uniformly).
##
## The legacy fields (head, torso_*, leg_*) are kept for older readers: head centre, the
## trunk axis (abdomen bottom -> chest centre) and the leg axes (ankle -> hip).
## update() (position only) places the archetype-less default stance (striker).

var p := PackedVector3Array()
var scale := 1.0
## Fighter root (movement position, y 0): where the legacy volumes were centred.
var origin := Vector3.ZERO
## True when the old fixed geometry is in `p` (HitDetection then uses the old radii).
var legacy_shape := false
var head: Vector3
var torso_a: Vector3
var torso_b: Vector3
var leg_l_a: Vector3
var leg_l_b: Vector3
var leg_r_a: Vector3
var leg_r_b: Vector3

## Tools: true = the old fixed volumes everywhere (A/B comparisons, tools/hitbox).
static var legacy := false

## World shift of the head / trunk by an evade (EvadeSystem). Strikes aim at where the body was
## (HitDetection.aim_offset), so head movement makes them miss.
var evade_head := Vector3.ZERO
var evade_trunk := Vector3.ZERO
## Place the volumes as if the fighter did not evade (would the strike have landed?).
var ignore_evade := false

var _proxy := HurtProxy.new()


func _init() -> void:
	p.resize(HurtProxy.COUNT)


## Places the volumes for combatant `c` (movement, combat, attributes, height_scale) from its
## simulation state. `opp` (optional) is the other fighter (takedown variant, visual contact
## stop of a landing strike).
func update_combatant(c: Variant, opp: Variant = null) -> void:
	origin = Vector3(c.movement.x, 0.0, c.movement.z)
	evade_head = Vector3.ZERO
	evade_trunk = Vector3.ZERO
	var m: FighterMovement = c.movement
	if legacy or not _proxy.evaluate(c, opp):
		update_legacy(m.x, m.z, m.yaw, c.height_scale)
		return
	scale = c.height_scale
	legacy_shape = false
	var s: FighterCombatState = c.combat
	if s.evade != &"" and not ignore_evade:
		var shift := _proxy.apply_evade(s.evade, EvadeSystem.weight(s.evade_time))
		evade_head = Basis(Vector3.UP, m.yaw) * shift * scale
		evade_trunk = evade_head * (EvadeSystem.CHEST_SHARE + EvadeSystem.HIP_SHARE) * 0.5
	_proxy.to_world(m.x, m.z, m.yaw, scale, p)
	_sync_legacy_fields()


## Default stance at a position (no fighter state): the striker's guard stance.
func update(x: float, z: float, yaw: float, height_scale: float) -> void:
	origin = Vector3(x, 0.0, z)
	evade_head = Vector3.ZERO
	evade_trunk = Vector3.ZERO
	if legacy:
		update_legacy(x, z, yaw, height_scale)
		return
	var b := HurtProxy.bank()
	if b.count.is_empty():
		update_legacy(x, z, yaw, height_scale)
		return
	_proxy._sample(b, HurtProxy.T_STANCE, 0.0, _proxy.body)
	legacy_shape = false
	scale = height_scale
	_proxy.to_world(x, z, yaw, height_scale, p)
	_sync_legacy_fields()


func _sync_legacy_fields() -> void:
	head = (p[HurtProxy.P_HEAD_A] + p[HurtProxy.P_HEAD_B]) * 0.5
	torso_a = p[HurtProxy.P_ABD_A]
	torso_b = (p[HurtProxy.P_CHEST_L] + p[HurtProxy.P_CHEST_R]) * 0.5
	leg_l_a = p[HurtProxy.P_ANKLE_L]
	leg_l_b = p[HurtProxy.P_HIP_L]
	leg_r_a = p[HurtProxy.P_ANKLE_R]
	leg_r_b = p[HurtProxy.P_HIP_R]


## The old fixed volumes (before the body-shaped proxy): head sphere, one vertical torso
## capsule and two straight leg capsules at fixed local offsets. `p` gets the same geometry
## (head / neck at the sphere, chest / abdomen on the torso axis, legs straight, arms at the
## chin), so HitDetection reproduces the old hit tests exactly with LEGACY radii.
func update_legacy(x: float, z: float, yaw: float, height_scale: float) -> void:
	origin = Vector3(x, 0.0, z)
	scale = height_scale
	legacy_shape = true
	head = HitDetection.local_to_world(x, z, yaw, 0.0, HitDetection.HEAD_Y, HitDetection.HEAD_Z, height_scale)
	torso_a = HitDetection.local_to_world(x, z, yaw, 0.0, HitDetection.TORSO_Y0, 0.0, height_scale)
	torso_b = HitDetection.local_to_world(x, z, yaw, 0.0, HitDetection.TORSO_Y1, 0.0, height_scale)
	leg_l_a = HitDetection.local_to_world(x, z, yaw, HitDetection.LEG_X, HitDetection.LEG_Y0, HitDetection.LEG_Z, height_scale)
	leg_l_b = HitDetection.local_to_world(x, z, yaw, HitDetection.LEG_X, HitDetection.LEG_Y1, HitDetection.LEG_Z, height_scale)
	leg_r_a = HitDetection.local_to_world(x, z, yaw, -HitDetection.LEG_X, HitDetection.LEG_Y0, -HitDetection.LEG_Z, height_scale)
	leg_r_b = HitDetection.local_to_world(x, z, yaw, -HitDetection.LEG_X, HitDetection.LEG_Y1, -HitDetection.LEG_Z, height_scale)
	p[HurtProxy.P_HEAD_A] = head
	p[HurtProxy.P_HEAD_B] = head
	p[HurtProxy.P_NECK_A] = head
	p[HurtProxy.P_NECK_B] = head
	p[HurtProxy.P_CHEST_L] = torso_a
	p[HurtProxy.P_CHEST_R] = torso_b
	p[HurtProxy.P_ABD_A] = torso_a
	p[HurtProxy.P_ABD_B] = torso_b
	p[HurtProxy.P_HIP_L] = leg_l_b
	p[HurtProxy.P_KNEE_L] = (leg_l_a + leg_l_b) * 0.5
	p[HurtProxy.P_ANKLE_L] = leg_l_a
	p[HurtProxy.P_HIP_R] = leg_r_b
	p[HurtProxy.P_KNEE_R] = (leg_r_a + leg_r_b) * 0.5
	p[HurtProxy.P_ANKLE_R] = leg_r_a
	for s in 2:
		var sx := 0.18 if s == 0 else -0.18
		var sh := HitDetection.local_to_world(x, z, yaw, sx, 1.45, 0.0, height_scale)
		var fist := HitDetection.local_to_world(x, z, yaw, sx * 0.5, 1.6, 0.16, height_scale)
		p[HurtProxy.P_SH_L + s * 3] = sh
		p[HurtProxy.P_EL_L + s * 3] = sh.lerp(fist, 0.5) + Vector3(0.0, -0.15 * height_scale, 0.0)
		p[HurtProxy.P_FIST_L + s * 3] = fist
