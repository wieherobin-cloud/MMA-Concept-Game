class_name CombatSystem
extends RefCounted
## Combat orchestration for a pair of fighters. One fixed step is step(dt, a, b, bounds, rounds),
## the same for the game, the tests and the tools:
##   pre_step(dt, a, b)   - commands, strike machines, stun timers, guard, stamina,
##                          writes a.modifiers / b.modifiers
##   movement + separation + cage constraint
##   post_step(dt, a, b)  - hit detection, damage, stun, knockback, events
##
## `a` / `b` are combatants (duck-typed): movement: FighterMovement, intent: MoveIntent (only
## for step()), attributes: Dictionary,
## health: HealthZones, modifiers: MoveModifiers, commands: CombatCommands,
## height_scale: float, combat: FighterCombatState.
##
## Damage on a clean hit:
##   base x level factor (0.9 for body-level punches) x fallback (0.6 when a head strike
##   misses the head but catches the torso) x attribute_modifier(punch_power|kick_power)
##   x defence_factor(zone) x power (attacker's stamina at the start of the strike) x counter
##   (1.25 if the defender was in a strike's startup; that strike is interrupted).
## Clean body hits drain defender stamina (damage x 0.8, StaminaSystem.drain). Blocked hits: see
## DefenseSystem.
## Only clean hits during startup interrupt the defender's strike; hits during active /
## recovery let it finish (the defender is in hitstun afterwards).
## Hitstun: no new strikes (commands are buffered), no guard, movement x 0.35.
## Blockstun: no new strikes, guard held, movement x 0.5. Both are shorter after a tired strike.
## Knockback: defender velocity += attacker forward x knockback x strength.
##
## Phase 3 (DamageSystem): hurt states, knockdowns, KO / TKO. A fighter on the ground is struck
## by FollowUpSystem (`follow`), not by the standing strikes. When the fight ends (fight_over), nobody can strike any more; the winner can
## still walk and celebrates.
##
## Phase 5 (GrappleSystem, `grapple`): clinch, takedowns, ground positions, ground strikes and
## the rear-naked choke (docs/phase5_grappling.md). In a grapple state the standing strike
## machine and (except in the clinch) the guard are off and the movement is frozen; the
## GrappleSystem places the fighters itself. A clean standing hit on a shooting fighter is a
## counter and stuffs the shot.
##
## Allocation-free in steady state: events come from a pool, scratch objects are reused.

const COUNTER_MUL := 1.25
const BODY_PUNCH_MUL := 0.9
## Head strike that misses the head but touches the torso.
const HEAD_FALLBACK_MUL := 0.6
const HITSTUN_MOVE_MUL := 0.35
const BLOCKSTUN_MOVE_MUL := 0.5
## Knockback speed (m/s) at strength 1; blocked hits use BLOCKED_KNOCKBACK_MUL of it.
const KNOCKBACK := 1.0
## Extra knockback of a clean strike thrown stepping in, per unit of momentum.
const MOMENTUM_KNOCKBACK := 0.6
## Stun factor of the 1st, 2nd ... clean hit within CHAIN_TIME s of the last one, so quick
## hits cannot lock a fighter: from the third on there is time to cover up. Not for heavy
## hits (HEAVY_DAMAGE) and rocked fighters: they feel the full stun.
const CHAIN_STUN: Array[float] = [1.0, 0.9, 0.65, 0.45, 0.3]
const CHAIN_TIME := 0.6
const HEAVY_DAMAGE := 9.0
## A strike thrown in the counter window hits harder and stuns longer than a plain counter.
const EVADE_COUNTER_MUL := 1.6
const EVADE_COUNTER_STUN := 1.4
const BLOCKED_KNOCKBACK_MUL := 0.4
## Head health lost per damage of a standing strike: the stun and the daze (rocked, knockdown)
## come from the full damage, the slow wear is lower, so stand-up fights last.
const HEAD_WEAR := 0.35
## Loss of lunge speed per repeat of the strike (StrikeSystem stale).
const LUNGE_STALE := 0.18
## Damage giving hit strength 1 for the animation.
const STRENGTH_REF := 20.0
## Lateral distance (m) of the strike origin giving hit_side +-1.
const SIDE_REF := 0.5

## Events of the current step (pooled objects, valid until the next pre_step()).
var events: Array[CombatEvent] = []
var _pool: Array[CombatEvent] = []
var _vol := HurtVolumes.new()
var _hit := HitDetection.new()
## The defender without its evade: would the strike have landed (EvadeSystem)?
var _vol_still := HurtVolumes.new()
var _down_at_start: Array[bool] = [false, false]
var _interrupt: Array[bool] = [false, false]
var _flip := false

## Phase 5 grappling (shares the event list and pool).
var grapple := GrappleSystem.new()
## Striking a fighter who falls or lies on the mat (shares them too).
var follow := FollowUpSystem.new()
## The one on the mat is in the way.
var mat := MatBody.new()

## Fight result. winner is 0 (a) or 1 (b); method &"ko", &"tko" or &"submission".
var fight_over := false
var winner := -1
var method: StringName = &""
## Seconds of fight time (stops when the fight ends and between the rounds).
var fight_time := 0.0
## False from the bell until the next round (FightManager).
var in_play := true


func _init() -> void:
	for i in 4:
		_pool.append(CombatEvent.new())
	_vol_still.ignore_evade = true
	grapple.bind_events(events, _pool)
	follow.bind_events(events, _pool)
	grapple.follow = follow


## One whole fight step. The order counts: combat before movement (strike state machines, stamina,
## guard, movement modifiers), then the movement, then the hits against the final positions.
## With `rounds` nobody takes commands between the rounds; the caller runs rounds.step() after
## it has read `events`.
func step(dt: float, a: Variant, b: Variant, bounds: OctagonBounds, rounds: FightManager = null) -> void:
	var ma: FighterMovement = a.movement
	var mb: FighterMovement = b.movement
	if rounds:
		rounds.pre_step(a, b)
	pre_step(dt, a, b)
	mat.steer(dt, a, b, not in_play)
	var look_a := mat.look_at(0, mb)
	if rounds:
		rounds.move(dt, a, b, mat)
	else:
		ma.step(dt, a.intent, look_a.x, look_a.y, a.modifiers)
		var look_b := mat.look_at(1, ma)
		mb.step(dt, b.intent, look_b.x, look_b.y, b.modifiers)
	mat.release(a, b)
	FighterMovement.keep_apart(ma, mb, bounds)
	mat.keep_off(0, _lies_before(0, a, b), a, b)
	mat.keep_off(1, _lies_before(1, b, a), b, a)
	bounds.constrain(ma)
	bounds.constrain(mb)
	post_step(dt, a, b)


## The other one is on the mat and fighter i is free to walk.
func _lies_before(i: int, me: Variant, opp: Variant) -> bool:
	return (DamageSystem.is_down(opp.combat) or grapple.finished(1 - i)) and not DamageSystem.is_down(me.combat) \
			and not grapple.locks_strikes(i) and not follow.locks(i)


func pre_step(dt: float, a: Variant, b: Variant) -> void:
	events.clear()
	if not fight_over and in_play:
		fight_time += dt
	_sync_grapple_result()
	_route_evade(a.commands, 1)
	_route_evade(b.commands, 0)
	grapple.pre_step(dt, a, b)
	follow.pre_step(dt, a, b, grapple.active())
	_pre_fighter(dt, a, 0)
	_pre_fighter(dt, b, 1)
	_lunge(a, b)
	_lunge(b, a)


func post_step(dt: float, a: Variant, b: Variant) -> void:
	# Both fighters are resolved against the state at the start of this step, so neither
	# corner wins a simultaneous exchange just by being resolved first: strikes that
	# connect in the same step both land (a trade), and counter interrupts are applied after.
	# Knockdowns and body hurts still act at once, so the order alternates every step.
	var sa: FighterCombatState = a.combat
	var sb: FighterCombatState = b.combat
	_down_at_start[0] = DamageSystem.is_down(sa)
	_down_at_start[1] = DamageSystem.is_down(sb)
	_interrupt[0] = false
	_interrupt[1] = false
	_flip = not _flip
	if not grapple.active():
		if _flip:
			_resolve(1, b, a)
			_resolve(0, a, b)
		else:
			_resolve(0, a, b)
			_resolve(1, b, a)
	if _interrupt[0]:
		StrikeSystem.interrupt_strike(sa)
	if _interrupt[1]:
		StrikeSystem.interrupt_strike(sb)
	follow.fight_over = fight_over
	follow.post_step(dt, a, b)
	if follow.fight_over and not fight_over:
		fight_over = true
		winner = follow.winner
		method = follow.method
	_sync_grapple_result()
	grapple.post_step(dt, a, b)
	if grapple.fight_over and not fight_over:
		fight_over = true
		winner = grapple.winner
		method = grapple.method


## `seed` seeds the GrappleSystem's rolls (the default keeps old call sites working).
func reset(a: Variant, b: Variant, seed: int = 0) -> void:
	events.clear()
	fight_over = false
	winner = -1
	_flip = false
	method = &""
	fight_time = 0.0
	in_play = true
	grapple.reset(seed)
	follow.reset()
	mat.reset()
	_reset_fighter(a)
	_reset_fighter(b)


## The bell: strikes that have not come out yet are broken off, one that is landing right now
## still counts. The same for strikes at a downed fighter (FollowUpSystem.stop_play). The grapple
## comes apart (GrappleSystem.stop_play).
func stop_play(sa: FighterCombatState, sb: FighterCombatState) -> void:
	in_play = false
	_stop_strike(sa)
	_stop_strike(sb)
	follow.stop_play()
	grapple.stop_play()


func resume_play() -> void:
	in_play = true
	follow.in_play = true
	grapple.in_play = true


func _stop_strike(s: FighterCombatState) -> void:
	s.queued = &""
	s.queued_evade = &""
	if s.strike != &"" and s.phase == &"startup":
		StrikeSystem.interrupt_strike(s)


func _sync_grapple_result() -> void:
	grapple.fight_over = fight_over
	grapple.winner = winner
	grapple.method = method
	follow.fight_over = fight_over
	follow.cage_inradius = grapple.cage_inradius


# ------------------------------------------------------------------------------
func _reset_fighter(c: Variant) -> void:
	var s: FighterCombatState = c.combat
	s.reset()
	var h: HealthZones = c.health
	h.reset()
	var m: MoveModifiers = c.modifiers
	m.reset()
	var cmd: CombatCommands = c.commands
	cmd.strike = &""
	cmd.grapple = &""
	cmd.grapple_dir = &""
	cmd.deny = &""
	cmd.push = Vector2.ZERO
	cmd.evade = &""
	cmd.evade_grapple = &""


## In a grapple state, or while the opponent shoots, the head-movement press is the grapple
## command on the same stick direction instead. On the ground block + stick blocks a direction
## (CombatCommands.deny) and starts nothing, except against a locked choke (hand fighting). In the
## clinch that goes for left / right.
func _route_evade(cmd: CombatCommands, opponent: int) -> void:
	if cmd.evade == &"" or not (grapple.active() or grapple.is_shooting(opponent)):
		return
	var blocks := cmd.block and not grapple.choke_active and (GrappleData.is_ground_state(grapple.state) \
			or (grapple.state == &"clinch" and cmd.evade_grapple == &"advance"))
	if cmd.grapple == &"" and not blocks:
		cmd.grapple = cmd.evade_grapple
	cmd.evade = &""
	cmd.evade_grapple = &""


## Strikes that carry the body forward (StrikeData lunge): keeps the forward speed up until
## the strike is over or the target is close enough.
func _lunge(c: Variant, opp: Variant) -> void:
	var s: FighterCombatState = c.combat
	if s.strike == &"" or s.phase == &"recovery" or s.has_hit:
		return
	# A tired or predictable leap is shorter.
	var v: float = float(s.def.get("lunge", 0.0)) * (1.0 - LUNGE_STALE * s.stale) \
			* StaminaSystem.curve(StaminaSystem.BURST, s.stamina)
	if v <= 0.0 or s.elapsed < StrikeData.LUNGE_FROM * float(s.def.startup) * s.time_scale:
		return
	var mv: FighterMovement = c.movement
	if Vector2(opp.movement.x - mv.x, opp.movement.z - mv.z).length() < float(s.def.to.z) - 0.05:
		return
	var add := v - mv.local_forward_speed()
	if add > 0.0:
		mv.vx += sin(mv.yaw) * add
		mv.vz += cos(mv.yaw) * add


func _pre_fighter(dt: float, c: Variant, index: int) -> void:
	var s: FighterCombatState = c.combat
	var cmd: CombatCommands = c.commands
	var mv: FighterMovement = c.movement
	var h: HealthZones = c.health
	DamageSystem.step(s, dt, h)
	var out := DamageSystem.incapacitated(s) or fight_over or grapple.locks_strikes(index) or follow.locks(index)
	if out:
		# No strikes: drop the key press and the buffer.
		cmd.strike = &""
		s.queued = &""
	s.forward_speed = mv.local_forward_speed()
	EvadeSystem.step(s, dt, cmd, fight_over or grapple.locks_strikes(index) or follow.locks(index))
	StrikeSystem.step_strike_machine(s, dt, cmd)
	if DamageSystem.is_down(s):
		mv.vx = 0.0
		mv.vz = 0.0

	var striking := s.strike != &""
	s.prev_guard = s.guard
	var guard_held := ((cmd.block and not striking and s.evade == &"" and s.hitstun <= 0.0 \
			and s.off_balance <= 0.0) or s.blockstun > 0.0) \
			and not DamageSystem.incapacitated(s)
	var g_guard := grapple.guard_override(index, cmd.block)
	if g_guard >= 0:
		# Covering up / hand fighting on the ground also works while doubled over.
		guard_held = g_guard == 1 and not s.ko and s.down_state == &""
	if follow.locks(index):
		guard_held = false
	elif FollowUpSystem.can_cover(s):
		guard_held = cmd.block  # on the mat: hands in front of the head
	s.guard = minf(DefenseSystem.step_guard(s.guard, guard_held, dt), minf(grapple.guard_cap(index),
			StaminaSystem.curve(DefenseSystem.GUARD_CAP, s.stamina)))

	# Regen delay counts from the END of a strike.
	if striking:
		s.regen_delay = StaminaSystem.regen_delay(s.stamina)
	StaminaSystem.step_stamina(s, dt, s.attributes.recovery, s.guard, striking,
			mv.speed() > StaminaSystem.FAST_MOVE_SPEED)

	# Movement modifiers.
	var spd := 1.0
	var rotate := true
	if striking:
		spd = StrikeSystem.strike_move_mul(s)
		if s.elapsed >= float(s.def.startup) * s.time_scale:
			rotate = false
	if s.hitstun > 0.0:
		spd = minf(spd, HITSTUN_MOVE_MUL)
	elif s.blockstun > 0.0:
		spd = minf(spd, BLOCKSTUN_MOVE_MUL)
	if s.evade != &"" and not striking:
		spd = minf(spd, EvadeSystem.MOVE_MUL)
	spd *= 1.0 - (1.0 - DefenseSystem.GUARD_MOVE_MUL) * s.guard
	spd *= StaminaSystem.curve(StaminaSystem.MOVE, s.stamina)
	spd *= DamageSystem.move_factor(s, h)
	if DamageSystem.is_down(s):
		rotate = false
	var m: MoveModifiers = c.modifiers
	m.speed_mul = spd
	m.accel_mul = StaminaSystem.curve(StaminaSystem.ACCEL, s.stamina)
	m.sprint = StaminaSystem.curve(StaminaSystem.SPRINT, s.stamina)
	m.can_rotate = rotate
	grapple.apply_modifiers(index, m)
	follow.apply_modifiers(index, m)


func _resolve(attacker_index: int, att: Variant, dfd: Variant) -> void:
	var s: FighterCombatState = att.combat
	if s.strike == &"" or s.has_hit:
		return
	var ds: FighterCombatState = dfd.combat
	if _down_at_start[0] or _down_at_start[1] or DamageSystem.is_down(ds):
		return  # (FollowUpSystem has the strikes at a fighter on the mat)
	var def := s.def
	var ts := s.time_scale
	var startup: float = def.startup
	var active: float = def.active
	var t0 := startup * ts
	var t1 := (startup + active) * ts
	# Did this step's time interval [prev_elapsed, elapsed] overlap the active window?
	if s.elapsed < t0 or s.prev_elapsed > t1:
		return
	var pa := (maxf(s.prev_elapsed, t0) - t0) / (t1 - t0)
	var pb := (minf(s.elapsed, t1) - t0) / (t1 - t0)
	var body := s.level == &"body"
	var am: FighterMovement = att.movement
	var att_height: float = att.height_scale
	var gap := Vector2(dfd.movement.x - am.x, dfd.movement.z - am.z).length()
	var p0 := StrikeSystem.strike_sphere_position(def, body, pa, am, att_height, gap)
	var p1 := StrikeSystem.strike_sphere_position(def, body, pb, am, att_height, gap)

	var def_zone: StringName = def.zone
	var target: StringName
	if def_zone == &"legs":
		target = &"legs"
	elif body or def_zone == &"body":
		target = &"body"
	else:
		target = &"head"
	var dm: FighterMovement = dfd.movement
	# Body-shaped hurt volumes placed from the defender's simulation state (HurtProxy).
	_vol.update_combatant(dfd, att)
	# Raised gloves / forearms count for the strike's zone when the block rules would apply.
	var evading := EvadeSystem.is_evading(ds)
	var guard_arms := target != &"legs" and not evading and not grapple.is_shooting(1 - attacker_index) \
			and DefenseSystem.is_blocked(ds.guard, ds.strike != &"", &"head" if target == &"head" else &"body",
			dm.x, dm.z, dm.yaw, am.x, am.z)
	var part := _hit.test_strike(_vol, target, p0, p1, def.hit_radius, guard_arms, Vector3(am.x, 0.0, am.z),
			HitDetection.arm_root(def, am, att_height))
	var impact := _hit.impact
	if target == &"head" and evading and part != HitDetection.PART_HEAD:
		# Slipped: the glove goes past the head, brushing a shoulder is not a hit.
		_track_dodge(attacker_index, s, dfd, att, p0, p1, def, am, att_height, t1)
		return
	if target == &"head" and part != HitDetection.PART_HEAD:
		# Torso touched by a head strike: remember it, but give the head the rest of the
		# active phase (straight punches rise towards the head and graze the chest first).
		if part == HitDetection.PART_TORSO and not s.fallback_pending:
			s.fallback_pending = true
			s.fallback_pos = impact
		if not s.fallback_pending or s.elapsed < t1:
			return
		part = HitDetection.PART_TORSO
		impact = s.fallback_pos
	if part == HitDetection.PART_NONE:
		return
	s.has_hit = true
	s.contact_share = clampf((s.elapsed - t0) / (t1 - t0), StrikeContact.SHARE_MIN, StrikeContact.SHARE_MAX)

	var zone: StringName
	if part == HitDetection.PART_HEAD:
		zone = &"head"
	elif part == HitDetection.PART_TORSO:
		zone = &"body"
	else:
		zone = &"legs"
	var defender_striking := ds.strike != &""
	# A shooting defender cannot block; a clean hit stuffs the shot and counts as a counter.
	var shooting := grapple.is_shooting(1 - attacker_index)
	var blocked := not shooting and not evading \
			and DefenseSystem.is_blocked(ds.guard, defender_striking, zone, dm.x, dm.z, dm.yaw, am.x, am.z)
	s.hit_guard = blocked
	var counter := not blocked and ((defender_striking and ds.phase == &"startup") or shooting \
			or evading or s.evade_counter)

	var is_punch: bool = def.kind == &"punch"
	var level_mul := BODY_PUNCH_MUL if is_punch and body else 1.0
	var fallback_mul := HEAD_FALLBACK_MUL if target == &"head" and part == HitDetection.PART_TORSO else 1.0
	var att_attrs: Dictionary = att.attributes
	var power: float = att_attrs.punch_power if is_punch else att_attrs.kick_power
	var base_damage: float = def.damage
	var damage := base_damage * level_mul * fallback_mul * FighterAttributes.attribute_modifier(power) \
			* DefenseSystem.defence_factor(dfd.attributes, zone) * s.power \
			* StrikeSystem.momentum_damage_factor(s.momentum) * StrikeSystem.stale_damage_factor(s.stale) \
			* StrikeSystem.rhythm_damage_factor(s)
	var full_damage := damage
	var stamina_damage := 0.0
	if blocked:
		damage *= StaminaSystem.curve(DefenseSystem.CHIP, ds.stamina)
		stamina_damage = full_damage * DefenseSystem.BLOCK_STAMINA_MUL
		ds.blockstun = maxf(ds.blockstun, float(def.blockstun) * s.power)
		if StaminaSystem.is_hard(full_damage):
			ds.regen_delay = maxf(ds.regen_delay, StaminaSystem.REGEN_DELAY)
	else:
		if counter:
			damage *= EVADE_COUNTER_MUL if s.evade_counter else COUNTER_MUL
			_interrupt[1 - attacker_index] = true
		if zone == &"body":
			stamina_damage = damage * StaminaSystem.BODY_HIT_DRAIN
		var recent := ds.last_hit_age < CHAIN_TIME and not ds.last_hit_blocked and ds.last_hit_zone != &""
		ds.stun_chain = mini(ds.stun_chain + 1, CHAIN_STUN.size() - 1) if recent else 0
		var full_stun := ds.rocked or damage >= HEAVY_DAMAGE
		var stun := float(def.hitstun) * (1.0 if full_stun else CHAIN_STUN[ds.stun_chain]) * StrikeSystem.stale_stun_factor(s.stale)
		if s.evade_counter:
			stun = float(def.hitstun) * EVADE_COUNTER_STUN
		ds.hitstun = maxf(ds.hitstun, stun * s.power)
		if evading and zone != &"legs":
			# Caught: the evade ends here (the pose eases out, FighterAnimator._evade).
			EvadeSystem.clear(ds)
			ds.evade_cooldown = EvadeSystem.cooldown(ds.stamina)

	# Health / stamina.
	var h: HealthZones = dfd.health
	var body_before := h.body
	var leg := -1
	if zone == &"head":
		h.head = maxf(0.0, h.head - damage * HEAD_WEAR)
	elif zone == &"body":
		h.body = maxf(0.0, h.body - damage)
	elif part == HitDetection.PART_LEG_L:
		h.leg_l = maxf(0.0, h.leg_l - damage)
		leg = 0
	else:
		h.leg_r = maxf(0.0, h.leg_r - damage)
		leg = 1
	StaminaSystem.drain(ds, stamina_damage, full_damage if blocked else damage)

	# Animation info: side from the strike origin in the defender's frame (+ = defender's left).
	var from: Vector3 = def.from
	var origin := HitDetection.local_to_world(am.x, am.z, am.yaw, from.x, 0.0, from.z, 1.0)
	var lateral := (origin.x - dm.x) * cos(dm.yaw) - (origin.z - dm.z) * sin(dm.yaw)
	var side := lateral / SIDE_REF
	var strength := minf(1.0, (full_damage * 0.5 if blocked else damage) / STRENGTH_REF)
	ds.last_hit_zone = zone
	ds.last_hit_age = 0.0
	ds.prev_last_hit_age = 0.0
	ds.last_hit_strength = strength
	ds.last_hit_side = clampf(side, -1.0, 1.0)
	ds.last_hit_blocked = blocked
	ds.set_hit_detail(def.id, counter, leg)
	if not blocked:
		ds.last_hit_seq += 1
		if zone == &"head":
			ds.last_hit_flush = _hit.head_flush(_vol, StrikeSystem.strike_sphere_position(def, body, 0.0, am, att_height, gap),
					StrikeSystem.strike_sphere_position(def, body, 1.0, am, att_height, gap), def.hit_radius, Vector3(am.x, 0.0, am.z))

	# Knockback along the attacker's facing.
	var kb := KNOCKBACK * (BLOCKED_KNOCKBACK_MUL if blocked else 1.0) * maxf(0.3, strength) * float(def.get("knockback", 1.0)) \
			* (1.0 + MOMENTUM_KNOCKBACK * maxf(s.momentum, 0.0))
	dm.vx += sin(am.yaw) * kb
	dm.vz += cos(am.yaw) * kb

	# Event.
	var idx := events.size()
	if idx >= _pool.size():
		_pool.append(CombatEvent.new())
	var e := _pool[idx]
	e.type = &"blocked" if blocked else &"hit"
	e.attacker = attacker_index
	e.strike = def.id
	e.zone = zone
	e.damage = damage
	e.stamina_damage = stamina_damage
	e.counter = counter
	e.position = impact
	events.append(e)
	if shooting and not blocked:
		grapple.on_clean_standing_hit(1 - attacker_index)

	# Phase 3: hurt states, knockdowns, the end of the fight.
	if blocked or fight_over:
		return
	var result := DamageSystem.on_clean_hit(ds, h, zone, leg, damage, counter, body_before, false, def.id, ds.last_hit_flush)
	if result == &"":
		return
	if DamageSystem.is_down(ds):
		ds.fall_side = ds.last_hit_side
		dm.vx = 0.0
		dm.vz = 0.0
	if result == &"ko" or result == &"tko":
		fight_over = true
		winner = attacker_index
		method = result
		s.won = true
		s.celebrate_timer = 0.0
		ds.lost = true
	var e2 := _next_event()
	e2.copy_from(e)
	e2.type = result
	events.append(e2)


## A head strike that misses an evading defender. If it would have landed on the same body
## standing still it was dodged: at the end of its active phase the defender gets the counter
## window and an &"evaded" event (attacker = the fighter who evaded).
func _track_dodge(attacker_index: int, s: FighterCombatState, dfd: Variant, att: Variant, p0: Vector3,
		p1: Vector3, def: Dictionary, am: FighterMovement, att_height: float, t1: float) -> void:
	if not s.dodged:
		_vol_still.update_combatant(dfd, att)
		s.dodged = _hit.test_strike(_vol_still, &"head", p0, p1, def.hit_radius, false,
				Vector3(am.x, 0.0, am.z), HitDetection.arm_root(def, am, att_height)) == HitDetection.PART_HEAD
	if not s.dodged or s.elapsed < t1 - 1e-9:
		return
	s.dodged = false
	var ds: FighterCombatState = dfd.combat
	ds.counter_window = EvadeSystem.COUNTER_WINDOW
	ds.evade_cooldown = 0.0
	ds.evade_hit = true
	ds.stamina = minf(StaminaSystem.MAX, ds.stamina + EvadeSystem.STAMINA_COST)
	s.off_balance = StrikeData.strike_duration(def, s.time_scale) - s.elapsed + EvadeSystem.OFF_BALANCE
	var e := _next_event()
	e.type = &"evaded"
	e.attacker = 1 - attacker_index
	e.strike = def.id
	e.zone = &"head"
	e.damage = 0.0
	e.stamina_damage = 0.0
	e.counter = false
	e.position = _vol.head
	events.append(e)


func _next_event() -> CombatEvent:
	var idx := events.size()
	if idx >= _pool.size():
		_pool.append(CombatEvent.new())
	return _pool[idx]
