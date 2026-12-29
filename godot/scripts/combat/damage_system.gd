class_name DamageSystem
extends RefCounted
## Phase 3: what damage does to a fighter. Hurt states, knockdowns and the end of the fight.
## Pure static functions and constants, no allocations. State lives in FighterCombatState.
##
## Head: short-term "daze"
##   Each clean head hit adds daze = damage x clamp(damage / DAZE_REF, 0.5, 1.45), so heavy
##   shots count for much more than jabs. Counters add x DAZE_COUNTER_MUL. Hits of at least
##   DAZE_RESET_GAIN restart the recovery delay; after DAZE_DELAY s daze falls by
##   DAZE_DECAY/s x attribute_modifier(recovery).
##   Thresholds scale with the chin: attribute_modifier(head_defense) x (0.6 + 0.4 x head
##   health / 100) x (1 - 0.1 x knockdowns so far).
##   - daze >= ROCKED: rocked. Movement x ROCKED_MOVE_MUL, strikes ROCKED_SLOW slower.
##   - daze >= KNOCKDOWN on a clean head hit of >= DOWN_MIN_DAMAGE: knocked down backwards.
##   - Head health at 0 is not the end: he is rocked once, and from then on every hard clean
##     head hit knocks him out.
## Knockout: one hard, clean head hit (>= KO_MIN_DAMAGE after every modifier: a cross, hook,
##   uppercut, elbow or kick with some strength behind it; short punches in the clinch and on the
##   ground, hits through the guard and jabs do not get there, only a perfect counter jab out of
##   a slip does) whose power reaches what he can still take.
##   - ko_power: damage (the strike, power, momentum, tiredness of the attacker, counter bonus)
##     x how squarely it lands (KO_SPOT_MIN..MAX, HitDetection.head_flush) x KO_COUNTER_MUL on
##     a counter.
##   - ko_limit: KO_LIMIT x attribute_modifier(head_defense), less with lost head health (down to
##     KO_EMPTY at 0), missing stamina (KO_TIRED), daze from the hits before (KO_DAZED) and
##     every knockdown (KNOCKDOWN_CHIN_LOSS).
##   - BIG_SHOT of the limit is a knockdown. Daze at KO knocks out as well, on a hard hit.
##   The same for both corners, player or AI: nothing here knows who controls a fighter, and
##   nothing is rolled.
##   Light hits never knock out, but the referee stops a beating (&"tko"): STAND_TKO_HITS clean
##   head hits in a row on an empty head while he neither strikes, covers up, dodges nor grapples
##   (unanswered), none more than STAND_TKO_WINDOW s after the last.
## Body
##   Clean body hits that take body health below 50 or 25, or hit for >= BODY_HURT_DAMAGE
##   while below 50, double the fighter over for BODY_HURT_TIME s (not again within
##   BODY_HURT_COOLDOWN s after it ends, so body kicks cannot stun-lock). They cannot strike or
##   block, move x BODY_HURT_MOVE_MUL, and the strike in progress is lost.
##   Max stamina = 100 x (0.6 + 0.4 x body health / 100).
##   Body health reaching 0 knocks the fighter down (forwards). At 0, every further clean
##   body hit of >= REPEAT_DOWN_DAMAGE does it again.
##   Body-shot stun (any body health, standing strikes only): a clean body hit that caused
##   nothing above may stun ("wind knocked out"). Chance = STUN_CHANCE_KICK / _PUNCH
##   x clamp(damage / STUN_REF_DAMAGE, 0.3, 1.6) x STUN_COUNTER_MUL on a counter
##   / attribute_modifier(body_defense) x (1 + STUN_FATIGUE x missing stamina share), at most
##   STUN_CHANCE_MAX. The roll is a hash of the fight state (deterministic: same fight, same
##   rolls). Stunned for STUN_TIME_MIN..MAX s (by damage): cannot strike or block (the guard
##   sinks), move x STUN_MOVE_MUL, the strike in progress is lost. The lowest LIVER_SHARE of
##   the successful rolls on a liver shot (from the defender's right side, or a counter) are a
##   liver shot instead: a body hurt (doubled over) if its cooldown allows. Not again within
##   STUN_COOLDOWN s after the stun ends, nor while doubled over: no stun-lock.
## Legs
##   Movement x (0.7 + 0.3 x worse leg / 100); limp shows below 60. A leg reaching 0 health
##   gives way (knockdown, forwards); later clean hits on it knock down again, like the body.
## Knockdowns
##   Fall FALL_TIME s, lie down (head: DOWN_BASE + 0.08 s per daze point above the threshold,
##   at most DOWN_MAX; body/legs: DOWN_BODY), get up GETUP_TIME s. Until he is getting up he can
##   be struck on the way down and on the mat (FollowUpSystem); he can cover up or kick up. After a head knockdown they get up unsteady but
##   no longer rocked (daze GETUP_DAZE x the rocked threshold, recovering after
##   GETUP_DAZE_DELAY s).
##   For GETUP_GUARD s after getting up nothing knocks him down again (a head hit rocks him
##   instead); only a knockout still can. So no knockdown leads straight into the next one.
##   The third knockdown ends the fight (TKO). A head knockdown from an uppercut or a counter
##   falls forward (flash knockdown, see flash_kind), any other backwards; the times are the same.
## On the ground (Phase 5, on_clean_hit(..., grounded = true)): nobody falls over. A head
##   knockdown result becomes &"rocked"; a body knockdown becomes a body hurt. A KO stays a KO
##   (ko is set, but down_state stays &""). The referee stops a helpless fighter (&"tko"): daze
##   >= the knockdown threshold, or head hits with the head health at 0, and GROUND_TKO_HITS
##   clean hits of at least GROUND_TKO_DAMAGE while he does not cover up (ground_hurt), none more
##   than GROUND_TKO_WINDOW s after the last. Recovering or improving position (GrappleSystem)
##   starts the count again.
## The KO, BIG_SHOT, GETUP_GUARD, STAND_TKO and GROUND_TKO numbers are balance assumptions (the
##   specification has none), checked with tests/ko_report.gd: docs/ko_auswertung.md.

const DAZE_REF := 10.0
## Cap on the heavy-shot weighting (a clean head kick: rocked, a second one: knockdown).
const DAZE_MAX_WEIGHT := 1.45
const DAZE_COUNTER_MUL := 1.2
const DAZE_RESET_GAIN := 4.0
const DAZE_DELAY := 1.5
const DAZE_DECAY := 6.0
const ROCKED := 26.0
const KNOCKDOWN := 50.0
const KO := 78.0
const KNOCKDOWN_CHIN_LOSS := 0.1
## Least damage of the hit that knocks somebody down with the daze of the hits before.
const DOWN_MIN_DAMAGE := 6.0

## Least damage of a knockout (jab 4, cross 8, hooks 10 to 12, head kick 20 before modifiers).
const KO_MIN_DAMAGE := 7.0
## Power a fresh, alert fighter of average head defence (attribute modifier 1.0) takes.
const KO_LIMIT := 34.0
const KO_COUNTER_MUL := 1.1
const KO_SPOT_MIN := 0.8
const KO_SPOT_MAX := 1.2
## Share of the limit left with an empty head; lost with no stamina; lost when dazed up to the
## knockdown threshold.
const KO_EMPTY := 0.2
const KO_TIRED := 0.15
const KO_DAZED := 0.25
## Share of the limit at which one hard hit knocks down.
const BIG_SHOT := 0.75
const ROCKED_MOVE_MUL := 0.65
const ROCKED_SLOW := 0.25

const BODY_HURT_TIME := 0.9
const BODY_HURT_DAMAGE := 12.0
const BODY_HURT_MOVE_MUL := 0.4
const BODY_HURT_COOLDOWN := 2.5
const REPEAT_DOWN_DAMAGE := 6.0

const STUN_TIME_MIN := 0.4
const STUN_TIME_MAX := 0.6
const STUN_MOVE_MUL := 0.5
const STUN_COOLDOWN := 3.0
const STUN_CHANCE_KICK := 0.3
const STUN_CHANCE_PUNCH := 0.08
const STUN_COUNTER_MUL := 2.0
const STUN_REF_DAMAGE := 12.0
const STUN_FATIGUE := 0.6
const STUN_CHANCE_MAX := 0.7
## Below this damage a body hit never stuns.
const STUN_MIN_DAMAGE := 3.0
const LIVER_SHARE := 0.35
## hit_side below this (from the defender's right): the liver side.
const LIVER_SIDE := -0.2
## Off: no body-shot stun (A/B balance runs).
static var stun_enabled := true

const LIMP_START := 60.0
const LEG_MOVE_MIN := 0.7

const FALL_TIME := 0.6
const GETUP_TIME := 1.1
const DOWN_BASE := 1.6
const DOWN_MAX := 3.5
const DOWN_BODY := 1.8
const MAX_KNOCKDOWNS := 3
## After getting up, daze waits this long before it starts to recover.
const GETUP_DAZE_DELAY := 1.0
const GETUP_DAZE := 0.85
## No new knockdown for this long (s) after getting up.
const GETUP_GUARD := 2.5
## The winner starts celebrating this long after the fight ends, over CELEBRATE_RAMP s.
const CELEBRATE_DELAY := 1.2
const CELEBRATE_RAMP := 0.8
## Clean head hits in a row on an empty head without any answer, on the feet: TKO, however light
## they are. The count runs out after STAND_TKO_WINDOW s without one.
const STAND_TKO_HITS := 8
const STAND_TKO_WINDOW := 3.0
## Clean hits in a row on a helpless grounded fighter: TKO. Weaker hits do not count, and the
## count runs out after GROUND_TKO_WINDOW s without one.
const GROUND_TKO_HITS := 3
const GROUND_TKO_DAMAGE := 4.0
const GROUND_TKO_WINDOW := 3.0


## Chin multiplier for the daze thresholds.
static func chin(s: FighterCombatState, head_health: float) -> float:
	var c := FighterAttributes.attribute_modifier(float(s.attributes.head_defense))
	c *= 0.6 + 0.4 * head_health / FighterAttributes.MAX_HEALTH
	c *= maxf(0.4, 1.0 - KNOCKDOWN_CHIN_LOSS * s.knockdowns)
	return c


static func daze_gain(damage: float, counter: bool) -> float:
	var g := damage * clampf(damage / DAZE_REF, 0.5, DAZE_MAX_WEIGHT)
	return g * DAZE_COUNTER_MUL if counter else g


## How hard a clean head hit works on the chin. `flush` 0..1: how squarely it lands.
static func ko_power(damage: float, counter: bool, flush: float) -> float:
	var p := damage * lerpf(KO_SPOT_MIN, KO_SPOT_MAX, flush)
	return p * KO_COUNTER_MUL if counter else p


## The power that knocks this fighter out right now.
static func ko_limit(s: FighterCombatState, head_health: float) -> float:
	var l := KO_LIMIT * FighterAttributes.attribute_modifier(float(s.attributes.head_defense))
	l *= KO_EMPTY + (1.0 - KO_EMPTY) * head_health / FighterAttributes.MAX_HEALTH
	l *= 1.0 - KO_TIRED * (1.0 - clampf(s.stamina / StaminaSystem.MAX, 0.0, 1.0))
	l *= 1.0 - KO_DAZED * clampf(s.daze / (KNOCKDOWN * chin(s, head_health)), 0.0, 1.0)
	return l * maxf(0.4, 1.0 - KNOCKDOWN_CHIN_LOSS * s.knockdowns)


static func is_rocked(s: FighterCombatState, head_health: float) -> bool:
	return s.down_state == &"" and s.daze >= ROCKED * chin(s, head_health)


## 0..1 rocked intensity for the animation (fades in below the threshold, full above it).
static func rocked_level(s: FighterCombatState, head_health: float) -> float:
	if s.down_state != &"":
		return 0.0
	var t := ROCKED * chin(s, head_health)
	return clampf((s.daze - 0.75 * t) / (0.5 * t), 0.0, 1.0)


static func is_down(s: FighterCombatState) -> bool:
	return s.down_state != &""


## Cannot strike or block (on the ground, doubled over, stunned, or the fight is over).
static func incapacitated(s: FighterCombatState) -> bool:
	return s.down_state != &"" or s.body_hurt > 0.0 or s.stun > 0.0


static func max_stamina(body_health: float) -> float:
	return StaminaSystem.MAX * (0.6 + 0.4 * body_health / FighterAttributes.MAX_HEALTH)


static func leg_move_factor(h: HealthZones) -> float:
	var worse := minf(h.leg_l, h.leg_r)
	return LEG_MOVE_MIN + (1.0 - LEG_MOVE_MIN) * worse / FighterAttributes.MAX_HEALTH


static func limp_level(h: HealthZones) -> float:
	return clampf((LIMP_START - minf(h.leg_l, h.leg_r)) / LIMP_START, 0.0, 1.0)


## Movement multiplier from damage states (not counting stuns, guard and fatigue).
static func move_factor(s: FighterCombatState, h: HealthZones) -> float:
	if s.down_state != &"":
		return 0.0
	var f := leg_move_factor(h)
	if s.body_hurt > 0.0:
		f *= BODY_HURT_MOVE_MUL
	elif s.stun > 0.0:
		f *= STUN_MOVE_MUL
	elif is_rocked(s, h.head):
		f *= ROCKED_MOVE_MUL
	return f


## Strike duration multiplier while rocked.
static func strike_time_factor(s: FighterCombatState, head_health: float) -> float:
	return 1.0 + ROCKED_SLOW if is_rocked(s, head_health) else 1.0


## Advance timers by one fixed step: daze recovery, body hurt, the knockdown sequence and the
## winner's celebration. Returns true in the step the fighter is back on their feet.
static func step(s: FighterCombatState, dt: float, h: HealthZones) -> bool:
	s.prev_down_timer = s.down_timer
	s.max_stamina = max_stamina(h.body)
	if s.stamina > s.max_stamina:
		s.stamina = s.max_stamina
	if s.body_hurt > 0.0:
		s.body_hurt = maxf(0.0, s.body_hurt - dt)
	elif s.body_hurt_cooldown > 0.0:
		s.body_hurt_cooldown = maxf(0.0, s.body_hurt_cooldown - dt)
	if s.stun > 0.0:
		s.stun = maxf(0.0, s.stun - dt)
	elif s.stun_cooldown > 0.0:
		s.stun_cooldown = maxf(0.0, s.stun_cooldown - dt)
	if s.won:
		s.celebrate_timer += dt
	s.getup_guard = maxf(0.0, s.getup_guard - dt)
	if s.ground_hurt > 0 and not s.ko:
		s.ground_hurt_left -= dt
		if s.ground_hurt_left <= 0.0:
			s.ground_hurt = 0
	if s.unanswered > 0 and not s.ko:
		s.unanswered_left -= dt
		# He strikes, covers up, dodges or grapples: he is still in the fight.
		if s.unanswered_left <= 0.0 or s.strike != &"" or s.evade != &"" or s.g_action != &"" or s.g_state != &"" \
				or s.guard >= DefenseSystem.BLOCK_THRESHOLD or s.down_state != &"":
			s.unanswered = 0
	if h.head > 0.0:
		s.head_out = false
	s.rocked = is_rocked(s, h.head)
	var wobbled := s.rocked_anim > 0.0
	s.rocked_anim = rocked_level(s, h.head)
	s.prev_rocked_time = s.rocked_time
	if s.rocked_anim > 0.0 and wobbled:
		s.rocked_time += dt
	elif s.rocked_anim > 0.0:
		# Starts with a stumble, not always the same one.
		s.rocked_time = 0.0
		s.prev_rocked_time = 0.0
		s.rocked_from = posmod(s.last_hit_seq, 4) * HurtProxy.ROCK_LOOP / 4.0
	s.limp_anim = limp_level(h)
	s.limp_leg = 0 if h.leg_l <= h.leg_r else 1
	if s.daze_delay > 0.0:
		s.daze_delay = maxf(0.0, s.daze_delay - dt)
	elif s.down_state == &"" and s.daze > 0.0:
		var rate := DAZE_DECAY * FighterAttributes.attribute_modifier(float(s.attributes.recovery))
		s.daze = maxf(0.0, s.daze - rate * dt)

	if s.down_state == &"":
		return false
	s.down_timer += dt
	if s.down_state == &"falling":
		if s.down_timer >= FALL_TIME:
			_enter(s, &"down")
	elif s.down_state == &"down":
		if not s.ko and s.down_timer >= s.down_duration:
			_enter(s, &"getting_up")
			# Up again still hurt, but no longer rocked.
			s.daze = minf(s.daze, ROCKED * chin(s, h.head) * GETUP_DAZE)
	elif s.down_state == &"getting_up":
		if s.down_timer >= GETUP_TIME:
			s.down_state = &""
			s.down_timer = 0.0
			s.prev_down_timer = 0.0
			s.daze_delay = GETUP_DAZE_DELAY
			s.getup_guard = GETUP_GUARD
			return true
	return false


static func _enter(s: FighterCombatState, state: StringName) -> void:
	s.down_state = state
	s.down_timer = 0.0
	s.prev_down_timer = 0.0


## Apply the consequences of a clean (unblocked) hit after health has been reduced.
## `leg` is 0 (left) / 1 (right) for leg hits, else -1. Returns the resulting event:
## &"" (nothing new), &"rocked", &"body_hurt", &"stunned", &"knockdown", &"ko" or &"tko".
## On a knockdown, s.fall_kind is set; the caller sets fall_side and stops the fighter.
## `grounded`: the defender lies on the ground in a grapple state (see the header).
## `strike`: the standing strike id (StrikeData) that landed; &"" (grapple strikes, slams)
## never rolls the body-shot stun. `flush` 0..1: how squarely a head strike landed
## (HitDetection.head_flush; grapple strikes: average).
static func on_clean_hit(s: FighterCombatState, h: HealthZones, zone: StringName, leg: int,
		damage: float, counter: bool, body_before: float, grounded: bool = false,
		strike: StringName = &"", flush: float = 0.5) -> StringName:
	if zone == &"head":
		var was_rocked := is_rocked(s, h.head)
		var hard := damage >= KO_MIN_DAMAGE
		# Against what he could take before this hit's own daze.
		var share := ko_power(damage, counter, flush) / ko_limit(s, h.head) if hard else 0.0
		var gain := daze_gain(damage, counter)
		s.daze += gain
		if gain >= DAZE_RESET_GAIN:
			s.daze_delay = DAZE_DELAY
		var c := chin(s, h.head)
		if hard and (share >= 1.0 or h.head <= 0.0 or s.daze >= KO * c):
			# Doubled over (body hurt) or stunned when the head shot lands: he folds forward and
			# falls face down. Visual only (fall_kind drives the animation / hurt volumes).
			var face_down := s.body_hurt > 0.0 or s.stun > 0.0
			return _knock_out(s, &"front" if face_down else &"back", &"ko", grounded)
		if h.head <= 0.0 and not s.head_out:
			s.head_out = true
			s.daze = maxf(s.daze, ROCKED * c)
			s.daze_delay = DAZE_DELAY
		if grounded:
			if _referee_counts(s, damage, h.head <= 0.0 or s.daze >= KNOCKDOWN * c):
				if s.ground_hurt >= GROUND_TKO_HITS:
					return _knock_out(s, &"back", &"tko", true)
				if s.ground_hurt == 1:
					return &"rocked"
			return &"rocked" if not was_rocked and is_rocked(s, h.head) else &""
		if h.head <= 0.0:
			s.unanswered += 1
			s.unanswered_left = STAND_TKO_WINDOW
			if s.unanswered >= STAND_TKO_HITS:
				return _knock_out(s, &"back", &"tko")
		if share >= BIG_SHOT or (s.daze >= KNOCKDOWN * c and damage >= DOWN_MIN_DAMAGE):
			if s.getup_guard <= 0.0:
				var down_for := clampf(DOWN_BASE + 0.08 * (s.daze - KNOCKDOWN * c), DOWN_BASE, DOWN_MAX)
				return _knock_down(s, flash_kind(strike, counter), down_for, c, true)
			s.daze = maxf(s.daze, ROCKED * c)
		if not was_rocked and is_rocked(s, h.head):
			return &"rocked"
		return &""
	if zone == &"body":
		if grounded:
			# Body shots count while he is dazed; an empty head alone is not enough for that.
			var dazed := s.daze >= KNOCKDOWN * chin(s, h.head)
			if (dazed or h.head > 0.0) and _referee_counts(s, damage, dazed) and s.ground_hurt >= GROUND_TKO_HITS:
				return _knock_out(s, &"back", &"tko", true)
		if h.body <= 0.0 and grounded and (body_before > 0.0 or damage >= REPEAT_DOWN_DAMAGE):
			# Nobody falls over on the ground: doubled up instead of a body knockdown.
			if s.body_hurt_cooldown > 0.0 or s.body_hurt > 0.0:
				return &""
			_double_up(s)
			return &"body_hurt"
		if h.body <= 0.0 and s.getup_guard <= 0.0 and (body_before > 0.0 or damage >= REPEAT_DOWN_DAMAGE):
			return _knock_down(s, &"front", DOWN_BODY, 1.0)
		var crossed := (body_before >= 50.0 and h.body < 50.0) or (body_before >= 25.0 and h.body < 25.0)
		if (crossed or (h.body < 50.0 and damage >= BODY_HURT_DAMAGE)) and s.body_hurt_cooldown <= 0.0:
			_double_up(s)
			StrikeSystem.interrupt_strike(s)
			s.queued = &""
			return &"body_hurt"
		if not grounded and strike != &"":
			return roll_body_stun(s, h, strike, damage, counter)
		return &""
	# Legs.
	if grounded:
		return &""
	var leg_health := h.leg_l if leg == 0 else h.leg_r
	if leg_health <= 0.0 and s.getup_guard <= 0.0:
		var first := not (s.leg_out_l if leg == 0 else s.leg_out_r)
		if first or damage >= REPEAT_DOWN_DAMAGE * 0.8:
			if leg == 0:
				s.leg_out_l = true
			else:
				s.leg_out_r = true
			return _knock_down(s, &"front", DOWN_BODY, 1.0)
	return &""


## Chance (0..STUN_CHANCE_MAX) that a clean standing body hit stuns (see the header).
static func stun_chance(s: FighterCombatState, strike: StringName, damage: float, counter: bool) -> float:
	if damage < STUN_MIN_DAMAGE or not StrikeData.STRIKES.has(strike):
		return 0.0
	var kick: bool = StrikeData.STRIKES[strike].kind == &"kick"
	var p := (STUN_CHANCE_KICK if kick else STUN_CHANCE_PUNCH) * clampf(damage / STUN_REF_DAMAGE, 0.3, 1.6)
	if counter:
		p *= STUN_COUNTER_MUL
	p /= FighterAttributes.attribute_modifier(float(s.attributes.body_defense))
	var missing := 1.0 - clampf(s.stamina / maxf(1.0, s.max_stamina), 0.0, 1.0)
	p *= 1.0 + STUN_FATIGUE * missing
	return minf(p, STUN_CHANCE_MAX)


## Deterministic 0..1 roll from the fight state (no RNG object, no allocation).
static func stun_roll(s: FighterCombatState, h: HealthZones, damage: float) -> float:
	var x := int(damage * 1000.0) * 73856093
	x ^= int(h.body * 1000.0) * 19349663
	x ^= int(s.stamina * 1000.0) * 83492791
	x ^= (s.stun_rolls + 1) * 2654435761
	s.stun_rolls += 1
	return float(hash(x) & 0xFFFF) / 65536.0


## Doubled over from the hit just recorded in last_hit_*.
static func _double_up(s: FighterCombatState) -> void:
	s.body_hurt = BODY_HURT_TIME
	s.body_hurt_cooldown = BODY_HURT_COOLDOWN
	s.body_hurt_side = HurtProxy.hurt_side(s)
	s.body_hurt_var = HurtProxy.hit_var(s)
	s.body_hurt_by = HurtProxy.hurt_by(s)


## Body-shot stun or liver shot after a clean standing body hit that caused nothing else.
## Returns &"stunned", &"body_hurt" (liver shot) or &"".
static func roll_body_stun(s: FighterCombatState, h: HealthZones, strike: StringName, damage: float,
		counter: bool) -> StringName:
	if not stun_enabled or s.down_state != &"" or s.stun > 0.0 or s.stun_cooldown > 0.0 or s.body_hurt > 0.0:
		return &""
	var p := stun_chance(s, strike, damage, counter)
	if p <= 0.0:
		return &""
	var r := stun_roll(s, h, damage)
	if r >= p:
		return &""
	StrikeSystem.interrupt_strike(s)
	s.queued = &""
	s.stun_cooldown = STUN_COOLDOWN
	var liver_side := s.last_hit_side < LIVER_SIDE or counter
	if liver_side and r < p * LIVER_SHARE and s.body_hurt_cooldown <= 0.0:
		s.last_hit_liver = true
		_double_up(s)
		return &"body_hurt"
	s.stun_len = lerpf(STUN_TIME_MIN, STUN_TIME_MAX, clampf((damage - 6.0) / 8.0, 0.0, 1.0))
	s.stun = s.stun_len
	return &"stunned"


## `c` is the chin before this knockdown.
static func _knock_down(s: FighterCombatState, kind: StringName, down_for: float, c: float,
		head: bool = false) -> StringName:
	s.knockdowns += 1
	if s.knockdowns >= MAX_KNOCKDOWNS:
		# The stoppage knockdown always falls backwards (a front fall + ko is the face-down KO).
		return _knock_out(s, &"back" if head else kind, &"tko")
	_fall(s, kind)
	s.down_duration = down_for
	# Dazed as long as he lies there: an opponent who dives on him finds him helpless.
	s.daze = maxf(s.daze, KNOCKDOWN * c) if head else 0.0
	return &"knockdown"


## Fall direction of a head knockdown (visual only: same down time, same getup). An uppercut,
## or a counter straight (jab / cross: walking onto the shot while attacking), folds the knees
## and drops him forward onto a knee and a glove (flash knockdown, DownPoses V_FLASH). Hooks,
## kicks and everything else fall backwards.
static func flash_kind(strike: StringName, counter: bool) -> StringName:
	if strike == &"uppercut" or (counter and (strike == &"jab" or strike == &"cross")):
		return &"front"
	return &"back"


## The referee's count on the ground (ground_hurt), the caller stops the fight at
## GROUND_TKO_HITS. Weak hits and hits on a fighter who covers up do not count; once he is no
## longer helpless it starts again. True if this hit counted.
static func _referee_counts(s: FighterCombatState, damage: float, helpless: bool) -> bool:
	if not helpless:
		s.ground_hurt = 0
		return false
	if damage < GROUND_TKO_DAMAGE or s.guard >= GrappleData.COVER_THRESHOLD:
		return false
	s.ground_hurt += 1
	s.ground_hurt_left = GROUND_TKO_WINDOW
	return true


static func _knock_out(s: FighterCombatState, kind: StringName, method: StringName,
		grounded: bool = false) -> StringName:
	if grounded:
		# Already on the ground (grapple state): no fall, down_state stays &"".
		s.fall_kind = kind
		s.body_hurt = 0.0
		s.stun = 0.0
		StrikeSystem.interrupt_strike(s)
		s.queued = &""
		s.hitstun = 0.0
		s.blockstun = 0.0
		s.guard = 0.0
	else:
		_fall(s, kind)
	s.ko = true
	s.down_duration = INF
	return method


static func _fall(s: FighterCombatState, kind: StringName) -> void:
	s.fall_kind = kind
	s.body_hurt = 0.0
	s.stun = 0.0
	_enter(s, &"falling")
	s.last_down_zone = s.last_hit_zone
	StrikeSystem.interrupt_strike(s)
	s.queued = &""
	s.hitstun = 0.0
	s.blockstun = 0.0
	s.guard = 0.0
