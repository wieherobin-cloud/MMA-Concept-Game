class_name FollowUpSystem
extends RefCounted
## Striking a fighter who falls or lies on the mat, standing over him (docs/nachsetzen.md). Owned by
## CombatSystem as `combat.follow`. While the opponent is down a strike key starts a follow-up: the
## fighter steps to where he can reach the head (or body) from the way the other one lies, and bends
## down to it as far as it takes. Where that is comes from the HurtProxy, looked ahead to the impact.
##
## stance (FighterCombatState.fu_stance): &"over" beside or in front of him, &"astride" one foot on
## either side, coming from his feet when he lies on his back.
## The one on the mat can cover up (block) or, on his back, kick up (any kick key).
## Deterministic, no rolls.

var fight_over := false
## False from the bell until the next round.
var in_play := true
var winner := -1
var method: StringName = &""

var _c: Array = [null, null]
var _events: Array[CombatEvent] = []
var _pool: Array[CombatEvent] = []
var _proxy := HurtProxy.new()
var _w := PackedVector3Array()
var _next: Array[StringName] = [&"", &""]
var _next_body: Array[bool] = [false, false]
var _from: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]  # x, yaw, z
var _to: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _rest := PackedFloat64Array([0.0, 0.0])
var _series := PackedInt32Array([0, 0])
var _covered := PackedFloat64Array([0.0, 0.0])
var _up_cd := PackedFloat64Array([0.0, 0.0])
var _power := PackedFloat64Array([1.0, 1.0])
var _body: Array[bool] = [false, false]
## Where a downed fighter is: nothing pushes him about.
var _pin: Array[Vector2] = [Vector2.INF, Vector2.INF]
var cage_inradius := GrappleData.CAGE_INRADIUS


func _init() -> void:
	_w.resize(HurtProxy.COUNT)


func bind_events(events: Array[CombatEvent], pool: Array[CombatEvent]) -> void:
	_events = events
	_pool = pool


func reset() -> void:
	fight_over = false
	in_play = true
	winner = -1
	method = &""
	for i in 2:
		_next[i] = &""
		_rest[i] = 0.0
		_series[i] = 0
		_covered[i] = 0.0
		_up_cd[i] = 0.0
		_pin[i] = Vector2.INF


# ------------------------------------------------------------------------------
# Queries

## How a downed fighter lies (or will lie): &"back", &"side" (curled up) or &"knees" (on one knee or on
## all fours, face down); &"" = he is not down.
static func lie_of(s: FighterCombatState) -> StringName:
	if s.down_state == &"":
		return &""
	if s.fall_kind != &"front":
		return &"back"
	return &"side" if s.down_zone() == &"body" else &"knees"


## Can be struck on the mat right now.
static func open(s: FighterCombatState) -> bool:
	return not s.ko and (s.down_state == &"falling" or s.down_state == &"down" \
			or (s.down_state == &"getting_up" and s.down_timer < FollowUpData.GETUP_OPEN))


func locks(i: int) -> bool:
	return _c[i] != null and (_c[i].combat as FighterCombatState).fu_stance != &""


## Power of the strike fighter i starts now (his stamina).
func wind(i: int, s: FighterCombatState) -> void:
	_power[i] = StaminaSystem.curve(StaminaSystem.POWER, s.stamina)


## In the middle of a follow-up that has not landed yet.
func winding_up(i: int) -> bool:
	if _c[i] == null:
		return false
	var s: FighterCombatState = _c[i].combat
	return s.fu_strike != &"" and not s.fu_landed


## The fighter on the mat may hold his hands in front of his head.
static func can_cover(s: FighterCombatState) -> bool:
	return s.down_state == &"down" and not s.ko and s.down_timer >= FollowUpData.COVER_AFTER and s.fu_strike == &""


func apply_modifiers(i: int, m: MoveModifiers) -> void:
	if locks(i):
		m.speed_mul = 0.0
		m.can_rotate = false


# ------------------------------------------------------------------------------
# Steps

func pre_step(dt: float, a: Variant, b: Variant, grappling: bool) -> void:
	_c[0] = a
	_c[1] = b
	for i in 2:
		var s: FighterCombatState = _c[i].combat
		var os: FighterCombatState = _c[1 - i].combat
		_up_cd[i] = maxf(0.0, _up_cd[i] - dt)
		s.prev_fu_time = s.fu_time
		if grappling:
			clear(i)
			_pin[i] = Vector2.INF
			continue
		if os.down_state == &"" or os.down_state == &"falling" and os.down_timer <= dt * 1.5 and s.fu_stance == &"":
			_series[i] = 0
			_covered[1 - i] = 0.0
		if s.fu_strike != &"" or s.fu_stance == &"off":
			s.fu_time += dt
		var cmd: CombatCommands = _c[i].commands
		if s.down_state != &"":
			_on_the_mat(i, dt, cmd, s)
		else:
			_standing(i, dt, cmd, s, os)
		var m: FighterMovement = _c[i].movement
		_pin[i] = Vector2(m.x, m.z) if s.down_state != &"" else Vector2.INF


func post_step(dt: float, a: Variant, b: Variant) -> void:
	for i in 2:
		if _pin[i] != Vector2.INF:
			var m: FighterMovement = _c[i].movement
			m.x = _pin[i].x
			m.z = _pin[i].y
	for i in 2:
		var s: FighterCombatState = _c[i].combat
		if s.fu_stance != &"":
			_place(i, s)
		if s.fu_strike == &"":
			continue
		if not s.fu_landed and s.fu_time >= s.fu_windup - 1e-9:
			s.fu_landed = true
			_impact(i)


## Ends everything fighter i does here (a dive, a hit, the end of the fight).
func clear(i: int) -> void:
	if _c[i] == null:
		return
	var s: FighterCombatState = _c[i].combat
	s.fu_strike = &""
	s.fu_stance = &""
	s.fu_time = 0.0
	s.prev_fu_time = 0.0
	s.fu_landed = false
	_next[i] = &""


## The bell (CombatSystem.stop_play): a strike that has not landed yet is broken off, nothing follows,
## and who stands over the other one gets off him.
func stop_play() -> void:
	in_play = false
	for i in 2:
		_next[i] = &""
		if not winding_up(i):
			continue
		var s: FighterCombatState = _c[i].combat
		if s.down_state != &"":
			clear(i)
		else:
			_leave(i, s, _c[1 - i].combat)


# ------------------------------------------------------------------------------
func _standing(i: int, dt: float, cmd: CombatCommands, s: FighterCombatState, os: FighterCombatState) -> void:
	if s.fu_stance == &"off":
		cmd.strike = &""
		if s.fu_time >= s.fu_len:
			clear(i)
		return
	if s.fu_stance != &"" and (s.hitstun > 0.0 or DamageSystem.incapacitated(s)):
		clear(i)
		return
	var target := open(os) and in_play and not fight_over
	var key := cmd.strike
	var low := cmd.body_level
	if key == &"" and s.fu_stance == &"" and target and s.queued != &"":
		# The combination goes on after the shot that dropped him.
		key = s.queued
		low = s.queued_body_level
	if s.fu_strike != &"":
		if key != &"":
			_next[i] = key
			_next_body[i] = low
			cmd.strike = &""
		var windup := s.fu_windup
		if not s.fu_landed and (os.down_state == &"" or os.ko):
			_leave(i, s, os)
			return
		if s.fu_time < windup + (s.fu_len - windup) * (FollowUpData.CHAIN if _next[i] != &"" and target else 1.0):
			return
		key = _next[i]
		low = _next_body[i]
		_next[i] = &""
		s.fu_strike = &""
		s.fu_time = 0.0
		s.prev_fu_time = 0.0
		_rest[i] = 0.0
	if target and key != &"" and _start(i, key, low):
		cmd.strike = &""
		s.queued = &""
		return
	if s.fu_stance != &"":
		cmd.strike = &""
		_rest[i] += dt
		if not target or _rest[i] >= FollowUpData.REST:
			_leave(i, s, os)


## A strike key against the downed opponent. False when there is nothing to do with it.
func _start(i: int, key: StringName, low: bool) -> bool:
	var s: FighterCombatState = _c[i].combat
	var os: FighterCombatState = _c[1 - i].combat
	if s.hitstun > 0.0 or s.blockstun > 0.0 or s.off_balance > 0.0 or s.g_action != &"" or DamageSystem.incapacitated(s):
		return false
	if s.strike != &"" and not s.has_hit and s.phase != &"recovery":
		return false
	var lie := lie_of(os)
	var scale_t := StrikeSystem.strike_speed_factor(s.attributes.punch_speed) * StaminaSystem.curve(StaminaSystem.STRIKE_TIME, s.stamina)
	look(1 - i, 0.25 * scale_t, _w)
	var id := FollowUpData.map(key, lie, _head(_w).y)
	if id == &"" or id == &"fu_dive":
		return false  # (the dive is GrappleSystem's)
	var d: Dictionary = FollowUpData.MOVES[id]
	var kick: bool = d.kind == &"kick"
	if kick:
		scale_t *= StrikeSystem.strike_speed_factor(s.attributes.kick_speed) / StrikeSystem.strike_speed_factor(s.attributes.punch_speed)
	var windup := float(d.windup) * scale_t
	var zone: StringName = &"body" if low or kick else &"head"
	if key == &"leg_kick" and lie == &"back":
		zone = &"legs"
	# The further the way, the later it lands; where he is by then moves the spot again.
	var m: FighterMovement = _c[i].movement
	var spot := Vector3.ZERO
	var stance: StringName = &"over"
	for pass_i in 2:
		look(1 - i, windup, _w)
		stance = &"over"
		spot = _spot(i, lie, zone, kick)
		if spot.x == INF:
			return false
		if _astride:
			stance = &"astride"
		var way := Vector2(spot.x - m.x, spot.z - m.z).length()
		if way > FollowUpData.REACH:
			return false
		windup = clampf(maxf(windup, way / FollowUpData.SPEED), 0.0, FollowUpData.MAX_WINDUP)
	if s.fu_stance != &"" and Vector2(spot.x - m.x, spot.z - m.z).length() < 0.14:
		spot = Vector3(m.x, m.yaw, m.z)
		stance = s.fu_stance
	StrikeSystem.interrupt_strike(s)
	s.guard = 0.0
	s.fu_stance = stance
	s.fu_strike = id
	s.fu_time = 0.0
	s.prev_fu_time = 0.0
	s.fu_windup = windup
	s.fu_len = windup + float(d.recovery) * scale_t
	s.fu_side = (0 if StrikeSystem.strike_side(StrikeData.STRIKES[key]) == 0 else 1) if not kick else _leg(spot)
	s.fu_zone = zone
	s.fu_landed = false
	s.fu_seq += 1
	_from[i] = Vector3(m.x, m.yaw, m.z)
	_to[i] = spot
	s.fu_spot = spot
	_body[i] = zone == &"body"
	wind(i, s)
	StaminaSystem.spend(s, float(d.cost))
	s.regen_delay = StaminaSystem.regen_delay(s.stamina)
	_rest[i] = 0.0
	return true


var _astride := false


## Leg he kicks with from `spot`: the one towards the feet of the other one, so that it does not
## swing across his head.
func _leg(spot: Vector3) -> int:
	var axis := _head(_w) - (_w[HurtProxy.P_HIP_L] + _w[HurtProxy.P_HIP_R]) * 0.5
	return 0 if axis.x * cos(spot.y) - axis.z * sin(spot.y) < -0.1 else 1


## The other one stands where the legs of i, who lies on his back, can reach him.
func _before_his_feet(i: int) -> bool:
	look(i, 0.0, _w)
	var m: FighterMovement = _c[1 - i].movement
	var hips := (_w[HurtProxy.P_HIP_L] + _w[HurtProxy.P_HIP_R]) * 0.5
	var axis := hips - _head(_w)
	var way := Vector2(m.x - hips.x, m.z - hips.z)
	return way.length() <= FollowUpData.UPKICK_RANGE and way.dot(Vector2(axis.x, axis.z).normalized()) > 0.3 * way.length()


static func _head(w: PackedVector3Array) -> Vector3:
	return (w[HurtProxy.P_HEAD_A] + w[HurtProxy.P_HEAD_B]) * 0.5


static func target_point(w: PackedVector3Array, zone: StringName) -> Vector3:
	if zone == &"head":
		return _head(w)
	if zone == &"legs":
		return (w[HurtProxy.P_HIP_L] + w[HurtProxy.P_KNEE_L] + w[HurtProxy.P_HIP_R] + w[HurtProxy.P_KNEE_R]) * 0.25
	return (w[HurtProxy.P_ABD_B] * 2.0 + w[HurtProxy.P_CHEST_L] + w[HurtProxy.P_CHEST_R]) * 0.25


## Where fighter i has to stand to reach the target of _w: (x, yaw, z). Sets _astride.
func _spot(i: int, lie: StringName, zone: StringName, kick: bool) -> Vector3:
	_astride = false
	var m: FighterMovement = _c[i].movement
	var t := target_point(_w, zone)
	var hips := (_w[HurtProxy.P_HIP_L] + _w[HurtProxy.P_HIP_R]) * 0.5
	var head := _head(_w)
	var me := Vector2(m.x, m.z)
	var tp := Vector2(t.x, t.z)
	var axis := Vector2(head.x - hips.x, head.z - hips.z)
	var flat := axis.length() > 0.2 and head.y < 0.75
	var u := me - tp
	u = u.normalized() if u.length() > 0.02 else Vector2(-sin(m.yaw), -cos(m.yaw))
	var off := lerpf(FollowUpData.OFF_LOW, FollowUpData.OFF_HIGH, clampf((t.y - 0.3) / 0.9, 0.0, 1.0))
	if kick:
		off = FollowUpData.OFF_KICK
	if flat:
		axis = axis.normalized()
		var along := u.dot(-axis)
		if zone == &"head" and lie == &"back" and not kick and along > FollowUpData.ASTRIDE_COS:
			_astride = true
			u = -axis
			off = FollowUpData.ASTRIDE_BACK
		elif zone != &"legs":
			# Beside him, not on top of him: off the line of his trunk (a body kick comes from the side).
			var side := Vector2(axis.y, -axis.x)
			var sg := 1.0 if u.dot(side) >= 0.0 else -1.0
			# To the head from beyond it is fine, to the ribs from there would go across the head.
			var a := clampf(along, -1.0 if zone == &"head" else -0.35, 0.3 if zone == &"head" else 0.45)
			if absf(a - along) > 1e-4:
				u = (-axis * a + side * sg * sqrt(1.0 - a * a)).normalized()
	var at := tp + u * off
	at = _inside(at)
	if at.distance_to(tp) > off + 0.2:
		return Vector3(INF, 0.0, 0.0)
	return Vector3(at.x, atan2(tp.x - at.x, tp.y - at.y), at.y)


func _inside(p: Vector2, margin := 0.3) -> Vector2:
	var limit := cage_inradius - margin
	for n in 2:
		for k in 8:
			var d := Vector2(sin(k * PI / 4.0), cos(k * PI / 4.0))
			var over := p.dot(d) - limit
			if over > 0.0:
				p -= d * over
	return p


## Straightens up and, when he stands over the other one, gets off him. `push`: kicked back that far.
func _leave(i: int, s: FighterCombatState, os: FighterCombatState, push := Vector2.ZERO) -> void:
	var m: FighterMovement = _c[i].movement
	var om: FighterMovement = _c[1 - i].movement
	var me := Vector2(m.x, m.z)
	var o := Vector2(om.x, om.z)
	var to := me
	if not os.ko:
		var u := me - o
		if s.fu_stance == &"astride":
			var side := Vector2(cos(m.yaw), -sin(m.yaw))
			u = side * (1.0 if u.dot(side) >= 0.0 else -1.0) - Vector2(sin(m.yaw), cos(m.yaw)) * 0.3
		elif u.length() < 0.05:
			u = -Vector2(sin(m.yaw), cos(m.yaw))
		if s.fu_stance == &"astride" or u.length() < FollowUpData.CLEAR:
			to = _inside(o + u.normalized() * FollowUpData.CLEAR, 0.4)
	elif s.fu_stance == &"astride":
		var side := Vector2(cos(m.yaw), -sin(m.yaw))
		to = _inside(me + side * 0.7, 0.4)
	if push != Vector2.ZERO:
		to = _inside(me + push, 0.4)
	elif not in_play and winding_up(i) and step_way(s.fu_time, s.fu_windup, false) < 0.95:
		# The bell on his way in: he does not step over the other one first, but back.
		to = Vector2(_from[i].x, _from[i].z)
	var look_at := o - to
	s.fu_strike = &""
	s.fu_stance = &"off"
	s.fu_time = 0.0
	s.prev_fu_time = 0.0
	s.fu_landed = false
	s.fu_len = clampf(to.distance_to(me) / 2.6, 0.28, 0.5)
	s.fu_seq += 1
	_next[i] = &""
	_from[i] = Vector3(m.x, m.yaw, m.z)
	_to[i] = Vector3(to.x, atan2(look_at.x, look_at.y) if look_at.length() > 0.1 else m.yaw, to.y)
	s.fu_spot = _to[i]


## The way to the spot, there by the time the strike comes down.
func _place(i: int, s: FighterCombatState) -> void:
	var m: FighterMovement = _c[i].movement
	m.vx = 0.0
	m.vz = 0.0
	if s.fu_stance != &"off" and s.fu_strike == &"":
		m.x = _to[i].x
		m.z = _to[i].z
		m.yaw = _to[i].y
		return
	var u := step_way(s.fu_time, s.fu_len if s.fu_stance == &"off" else s.fu_windup, s.fu_stance == &"off")
	m.x = lerpf(_from[i].x, _to[i].x, u)
	m.z = lerpf(_from[i].z, _to[i].z, u)
	m.yaw = FighterMovement.wrap_angle(_from[i].y + FighterMovement.wrap_angle(_to[i].y - _from[i].y) * u)


## Share of the way made at time t of a step of `length` (a strike: planted a little before it lands).
static func step_way(t: float, length: float, off: bool) -> float:
	var v := clampf(t / maxf(length * (1.0 if off else 0.85), 1e-3), 0.0, 1.0)
	return v * v * (3.0 - 2.0 * v)


# ------------------------------------------------------------------------------
## The body of downed fighter j in `ahead` s, in the world.
func look(j: int, ahead: float, out: PackedVector3Array) -> void:
	var c: Variant = _c[j]
	var s: FighterCombatState = c.combat
	var since := s.down_timer + ahead
	if s.down_state == &"down":
		since += DamageSystem.FALL_TIME
	elif s.down_state != &"falling":
		since = HurtProxy.MAT_LEN
	var m: FighterMovement = c.movement
	if _proxy.on_the_mat(c, since):
		_proxy.to_world(m.x, m.z, m.yaw, c.height_scale, out)


# ------------------------------------------------------------------------------
## The one on the mat: covers up, kicks up.
func _on_the_mat(i: int, dt: float, cmd: CombatCommands, s: FighterCombatState) -> void:
	if s.fu_stance != &"":
		clear(i)
	if s.guard > 0.5 and s.down_state == &"down" and not s.ko and _covered[i] < FollowUpData.COVER_MAX:
		var add := dt * FollowUpData.COVER_SLOW
		s.down_duration += add
		_covered[i] += add
	if s.fu_strike != &"":
		if s.fu_time >= s.fu_len or s.ko or s.down_state != &"down":
			clear(i)
		return
	var key := cmd.strike
	if key == &"" or s.ko or fight_over or s.down_state != &"down" or lie_of(s) != &"back" or _up_cd[i] > 0.0 \
			or s.down_timer < FollowUpData.UPKICK_AFTER or StrikeData.STRIKES[key].kind != &"kick" \
			or (_c[1 - i].combat as FighterCombatState).fu_stance == &"astride":
		return
	var d: Dictionary = FollowUpData.MOVES[&"fu_upkick"]
	s.fu_strike = &"fu_upkick"
	s.fu_time = 0.0
	s.prev_fu_time = 0.0
	s.fu_windup = d.windup
	s.fu_len = float(d.windup) + float(d.recovery)
	s.down_duration = maxf(s.down_duration, s.down_timer + s.fu_len + dt)
	s.fu_landed = false
	s.fu_side = 1
	s.fu_seq += 1
	_up_cd[i] = FollowUpData.UPKICK_COOLDOWN
	wind(i, s)
	StaminaSystem.spend(s, float(d.cost))


func _impact(i: int) -> void:
	var j := 1 - i
	var s: FighterCombatState = _c[i].combat
	var os: FighterCombatState = _c[j].combat
	var m: FighterMovement = _c[i].movement
	var om: FighterMovement = _c[j].movement
	if fight_over:
		return
	if s.fu_strike == &"fu_upkick":
		if os.down_state != &"" or not _before_his_feet(i):
			return
		land(i, &"fu_upkick", &"body", Vector3(om.x, 0.95, om.z), 1.0)
		if os.down_state == &"":
			os.hitstun = maxf(os.hitstun, FollowUpData.UPKICK_STUN)
			var way := Vector2(om.x - m.x, om.z - m.z)
			way = way.normalized() if way.length() > 0.05 else Vector2(sin(m.yaw), cos(m.yaw))
			_leave(j, os, s, way * FollowUpData.UPKICK_PUSH)
		return
	if os.down_state == &"" or os.ko:
		return
	look(j, 0.0, _w)
	var t := target_point(_w, s.fu_zone)
	var off := Vector2(t.x - m.x, t.z - m.z).length()
	var kick: bool = FollowUpData.MOVES[s.fu_strike].kind == &"kick"
	var reach := (FollowUpData.OFF_KICK if kick else FollowUpData.OFF_HIGH) + FollowUpData.MISS
	if off > reach:
		return
	var mul := maxf(FollowUpData.SERIES_MIN, 1.0 - FollowUpData.SERIES_LOSS * _series[i])
	if os.down_state == &"falling":
		mul *= FollowUpData.CATCH_MUL
	if land(i, s.fu_strike, s.fu_zone, t, mul):
		_series[i] += 1


## Follow-up `id` of fighter i lands on the other one. Returns whether it was a clean hit.
func land(i: int, id: StringName, zone: StringName, at: Vector3, mul: float) -> bool:
	var j := 1 - i
	var me: Variant = _c[i]
	var opp: Variant = _c[j]
	var s: FighterCombatState = me.combat
	var ds: FighterCombatState = opp.combat
	var d: Dictionary = FollowUpData.MOVES[id]
	var attr: float = me.attributes.kick_power if d.kind == &"kick" else me.attributes.punch_power
	var full := float(d.damage) * mul * FighterAttributes.attribute_modifier(attr) \
			* DefenseSystem.defence_factor(opp.attributes, zone) * _power[i]
	var damage := full
	var blocked := zone == &"head" and ds.guard >= GrappleData.COVER_THRESHOLD
	if blocked:
		damage *= FollowUpData.COVER_MUL
	var h: HealthZones = opp.health
	var body_before := h.body
	var leg := -1
	var tired := 0.0
	if zone == &"head":
		h.head = maxf(0.0, h.head - damage * CombatSystem.HEAD_WEAR)
	elif zone == &"body":
		h.body = maxf(0.0, h.body - damage)
		tired = damage * StaminaSystem.BODY_HIT_DRAIN
	else:
		leg = 0 if h.leg_l < h.leg_r else 1
		if leg == 0:
			h.leg_l = maxf(0.0, h.leg_l - damage)
		else:
			h.leg_r = maxf(0.0, h.leg_r - damage)
	StaminaSystem.drain(ds, tired, full)
	var am: FighterMovement = me.movement
	var dm: FighterMovement = opp.movement
	ds.last_hit_zone = zone
	ds.last_hit_age = 0.0
	ds.prev_last_hit_age = 0.0
	ds.last_hit_strength = minf(1.0, damage / CombatSystem.STRENGTH_REF)
	ds.last_hit_side = clampf(((am.x - at.x) * cos(dm.yaw) - (am.z - at.z) * sin(dm.yaw)) / CombatSystem.SIDE_REF, -1.0, 1.0)
	ds.last_hit_blocked = blocked
	ds.set_hit_detail(&"", false, leg)
	if not blocked:
		ds.last_hit_seq += 1
	var e := _event()
	e.type = &"blocked" if blocked else &"hit"
	e.attacker = i
	e.strike = id
	e.zone = zone
	e.damage = damage
	e.stamina_damage = tired
	e.counter = false
	e.position = at
	_events.append(e)
	var kind := ds.fall_kind
	var grounded := ds.down_state != &"" or ds.g_state != &""
	var result := DamageSystem.on_clean_hit(ds, h, zone, leg, damage, false, body_before, grounded)
	if ds.down_state != &"":
		ds.fall_kind = kind
	if result != &"":
		var e2 := _event()
		e2.copy_from(e)
		e2.type = result
		_events.append(e2)
		if result == &"ko" or result == &"tko":
			fight_over = true
			winner = i
			method = result
			s.won = true
			s.celebrate_timer = 0.0
			ds.lost = true
	return not blocked


func _event() -> CombatEvent:
	var n := _events.size()
	if n >= _pool.size():
		_pool.append(CombatEvent.new())
	return _pool[n]
