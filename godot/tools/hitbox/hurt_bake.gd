extends SceneTree
## Bakes the HurtPoseBank (scripts/combat/data/hurt_poses.res) from the RENDERED skeleton:
##   Godot_v4.8-stable_win64_console.exe --headless --path . --script res://tools/hitbox/hurt_bake.gd
## Re-run after animation changes (tests/test_hurt_volumes.gd fails when the bank is stale).
##
## Every key pose is measured with HurtBodyRef (bone-attached points HurtProxy.REST_POINTS)
## in the body frame (Fighter node frame / height scale), idle motion off.
## - Standing tracks are driven directly through FighterVisual.update_visual with a
##   CombatAnimState: stance, guard, every strike at both levels (25 samples over the three
##   phases), the body hurt (time since onset, the same anim values the simulation produces),
##   the rocked mean pose, hit reaction deltas (zone x side, mean of the three reaction
##   variants, at strength 0.5 and normalised to strength 1) and the blocked reaction.
## - Down, grapple and standing-grapple tracks are recorded from the real simulation
##   (HurtScenarios fighters, presets / debug_enter / commands), binned with the SAME key the
##   proxy uses at run time (HurtProxy.select_track) at 30 samples per second.

const OUT := "res://scripts/combat/data/hurt_poses.res"
const ROCK_EVERY := 4  # steps between two samples of the rocked wobble
const DT := 1.0 / 60.0
const SUB := 1.0 / 240.0
const STRIKE_SAMPLES := 8  # per phase
const HIT_RATE := 40.0
const HIT_STRENGTH := 0.5
const REC_RATE := 30.0
## Body-shot stun length used for the stun track (DamageSystem: 0.4..0.6 s by damage).
## Stun length of the stun episode being baked (HurtProxy.STUN_LENS).
static var _stun_len := 0.5
const PAIRS: Array = [[&"striker", &"wrestler"], [&"wrestler", &"bjj"], [&"bjj", &"striker"]]

var ref := HurtBodyRef.new()
var _pts := PackedVector3Array()
## Per global track: Array of PackedVector3Array poses (direct) ...
var _direct := {}
## ... or recorded sums: track -> { idx -> [sum PackedVector3Array, n] }.
var _rec := {}


func _init() -> void:
	var t0 := Time.get_ticks_msec()
	for ai in HurtProxy.ARCH_IDS.size():
		_bake_direct(ai)
	for pair: Array in PAIRS:
		_bake_recorded(pair[0], pair[1])
	var bank := _assemble()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://scripts/combat/data"))
	bank.info = "baked %s from the rendered skeleton (tools/hitbox/hurt_bake.gd)" % Time.get_datetime_string_from_system()
	var err := ResourceSaver.save(bank, OUT, ResourceSaver.FLAG_COMPRESS)
	var missing := PackedStringArray()
	var na := 0
	for t in bank.count.size():
		if bank.count[t] == 0:
			var lt := t % HurtProxy.TRACKS
			if lt >= HurtProxy.T_HITS and lt < HurtProxy.T_BH_VAR:
				na += 1  # strike x zone the simulation never produces (generic zone reaction used)
				continue
			missing.append("%s:%d" % [HurtProxy.ARCH_IDS[t / HurtProxy.TRACKS], t % HurtProxy.TRACKS])
	print("hurt_bake: %d poses, %d tracks, saved %s (err %d) in %.1f s" % [bank.pts.size() / (HurtProxy.COUNT * 3),
		bank.count.size(), OUT, err, (Time.get_ticks_msec() - t0) / 1000.0])
	if not missing.is_empty():
		print("hurt_bake: HOLES, not baked (fall back to stance): ", ", ".join(missing))
	print("hurt_bake: %d strike x zone reaction slots not produced by the simulation (generic zone tracks)" % na)
	quit()


# -----------------------------------------------------------------------------
# Direct (FighterVisual + CombatAnimState)

func _body(v: FighterVisual) -> PackedVector3Array:
	ref.measure(v, Transform3D.IDENTITY, _pts)
	var out := PackedVector3Array()
	out.resize(HurtProxy.COUNT)
	for i in HurtProxy.COUNT:
		out[i] = _pts[i] / v.height_scale
	return out


func _run(v: FighterVisual, a: CombatAnimState, seconds: float, dt := DT) -> void:
	var t := 0.0
	while t < seconds - 1e-9:
		var d := minf(dt, seconds - t)
		v.update_visual(d, 0.0, 0.0, a)
		t += d


static func _sub(a: PackedVector3Array, b: PackedVector3Array, k := 1.0) -> PackedVector3Array:
	var o := PackedVector3Array()
	o.resize(a.size())
	for i in a.size():
		o[i] = (a[i] - b[i]) * k
	return o


func _put(track: int, poses: Array, rate: float, fits: Array = []) -> void:
	_direct[track] = { poses = poses, rate = rate, fits = fits }


func _bake_direct(ai: int) -> void:
	var id := HurtProxy.ARCH_IDS[ai]
	var v := FighterVisual.new()
	root.add_child(v)
	v.setup(FighterAttributes.ARCHETYPES[id])
	v.animator.idle_enabled = false
	ref.setup(v)
	var base := ai * HurtProxy.TRACKS
	var a := CombatAnimState.new()
	_run(v, a, 1.5)
	var stance := _body(v)
	_put(base + HurtProxy.T_STANCE, [stance], 1.0)
	a.block = 1.0
	_run(v, a, 1.0)
	var guard := _body(v)
	_put(base + HurtProxy.T_BLOCK, [guard], 1.0)
	a.block = 0.0
	_run(v, a, 1.0)

	# Body hurt: the simulation's anim value over time (body_hurt counts down from
	# BODY_HURT_TIME; CombatAnimState.body_hurt = clamp(body_hurt / 0.3)).
	var bh: Array = []
	var n := int(HurtProxy.BODY_HURT_TRACK * REC_RATE) + 1
	var e := 0.0
	for k in n:
		var at := k / REC_RATE
		while e < at - 1e-9:
			var d := minf(SUB, at - e)
			e += d
			a.body_hurt = clampf(maxf(0.0, DamageSystem.BODY_HURT_TIME - e) / 0.3, 0.0, 1.0)
			v.update_visual(d, 0.0, 0.0, a)
		bh.append(_body(v))
	_put(base + HurtProxy.T_BODY_HURT, bh, REC_RATE)
	a.body_hurt = 0.0
	_run(v, a, 1.5)

	# Rocked: one round of the wobble, after one to settle.
	a.rocked = 1.0
	var rk: Array = []
	var steps := int(roundf(HurtProxy.ROCK_LOOP / DT))
	for f in 2 * steps + 1:
		a.rocked_time = f * DT
		v.update_visual(DT, 0.0, 0.0, a)
		if f >= steps and (f - steps) % ROCK_EVERY == 0:
			rk.append(_body(v))
	_put(base + HurtProxy.T_ROCKED, rk, 1.0 / (DT * ROCK_EVERY))
	a.rocked_time = -1.0
	a.rocked = 0.0
	_run(v, a, 1.5)
	# Walking: mean pose over the gait at WALK_REF m/s per direction, as a delta from the stance.
	for dirn in 4:
		var vf: float = [1.0, -1.0, 0.0, 0.0][dirn] * HurtProxy.WALK_REF
		var vr: float = [0.0, 0.0, -1.0, 1.0][dirn] * HurtProxy.WALK_REF
		for f in 60:
			v.update_visual(DT, vf, vr, a)
		var wacc := PackedVector3Array()
		wacc.resize(HurtProxy.COUNT)
		var wn := 180
		for f in wn:
			v.update_visual(DT, vf, vr, a)
			var b := _body(v)
			for i in HurtProxy.COUNT:
				wacc[i] += (b[i] - stance[i]) / wn
		_put(base + HurtProxy.T_WALK + dirn, [wacc], 1.0)
		_run(v, a, 1.5)
	a.rocked = 0.0
	_run(v, a, 1.5)

	# Strikes.
	for si in StrikeData.STRIKE_IDS.size():
		var sid := StrikeData.STRIKE_IDS[si]
		var def: Dictionary = StrikeData.STRIKES[sid]
		for lvl in 2:
			var poses: Array = []
			var fits: Array = []
			var keys: StrikePoses.Keys = v.library.strikes[sid]
			if lvl == 1 and keys.body != null:
				keys = keys.body
			a.strike = sid
			a.level = &"body" if lvl == 1 else &"head"
			a.strike_time_scale = 1.0
			var t := 0.0
			for k in 3 * STRIKE_SAMPLES + 1:
				var u := float(k) / STRIKE_SAMPLES
				var at := StrikeContact.time_at(def, 1.0, u)
				while t < at - 1e-9:
					var d := minf(SUB, at - t)
					t += d
					a.strike_time = t
					v.update_visual(d, 0.0, 0.0, a)
				poses.append(_body(v))
				fits.append(keys.track.fit_at(at))
			_put(base + HurtProxy.T_STRIKE + si * 2 + lvl, poses, float(STRIKE_SAMPLES), fits)
			a.strike = &""
			a.strike_time = 0.0
			_run(v, a, 1.0)

	# Hit reactions (deltas from the stance), mean of the three variants.
	for z in HurtProxy.HIT_ZONES.size():
		for sb in 3:
			var side := float(sb - 1)
			var tracks: Array = []
			for variant in 3:
				tracks.append(_hit_track(v, a, HurtProxy.HIT_ZONES[z], side, variant, false, stance))
			var mean: Array = []
			for k in (tracks[0] as Array).size():
				var m := PackedVector3Array()
				m.resize(HurtProxy.COUNT)
				for tv: Array in tracks:
					var q: PackedVector3Array = tv[k]
					for i in HurtProxy.COUNT:
						m[i] += q[i] / 3.0
				mean.append(m)
			_put(base + HurtProxy.T_HIT + z * 3 + sb, mean, HIT_RATE)
	a.block = 1.0
	_run(v, a, 1.0)
	_put(base + HurtProxy.T_HIT_BLOCKED, _hit_track(v, a, &"head", 0.0, 0, true, guard), HIT_RATE)
	a.block = 0.0
	# Strike-specific reactions (HitReactions): per strike x zone (head, body, legs, blocked),
	# with the hit detail the simulation gives that strike from a striker at 1 m.
	for si in StrikeData.STRIKE_IDS.size():
		var sid := StrikeData.STRIKE_IDS[si]
		for lvl in 2:
			for blk in 2:
				var hd := _sim_hit(sid, lvl == 1, id, blk == 1)
				if hd.is_empty():
					continue
				var zi: int = 3 if hd.blocked else HurtProxy.HIT_ZONES.find(hd.zone)
				var tr := base + HurtProxy.hits_track(si, zi, 0)
				if _direct.has(tr):
					continue
				hd.strength = HurtProxy.HITS_AT[si * 4 + zi] if HurtProxy.HITS_AT[si * 4 + zi] > 0.0 else hd.strength
				if hd.blocked:
					a.block = 1.0
					_run(v, a, 1.0)
				for hv in HurtProxy.HIT_VARS:
					_put(tr + hv, _hit_track2(v, a, hd, guard if hd.blocked else stance, hv), HIT_RATE)
				a.block = 0.0
				_run(v, a, 1.0)
	# Body hurt with its hit (HitReactions crossfades the hit into the doubled-over posture),
	# full poses over time since the hit: liver, hurt side right, hurt side left.
	var bk := _sim_hit(&"body_kick", false, id, false)
	if not bk.is_empty():
		var nb := int(HurtProxy.BODY_HURT_TRACK * REC_RATE) + 1
		for bv in 3 * HurtProxy.HURT_BY.size():
			var hd2 := bk.duplicate()
			hd2.zone = &"body"
			hd2.strike = HurtProxy.HURT_BY[bv / 3]
			hd2.side = -0.6 if bv % 3 < 2 else 0.6
			for hv in HurtProxy.HIT_VARS:
				_put(base + HurtProxy.T_BH_VAR + bv * HurtProxy.HIT_VARS + hv,
						_episode_mean(v, a, hd2, nb, REC_RATE, 1 if bv % 3 == 0 else 2, hv), REC_RATE)
		# Body-shot stun: stunned minus plain, same body hit.
		var ns := int(HurtProxy.STUN_TRACK * HIT_RATE) + 1
		for by in HurtProxy.HURT_BY.size():
			var hd3 := bk.duplicate()
			hd3.zone = &"body"
			hd3.strike = HurtProxy.HURT_BY[by]
			for hv in HurtProxy.HIT_VARS:
				var plain := _episode_mean(v, a, hd3, ns, HIT_RATE, 0, hv)
				for li in HurtProxy.STUN_LENS.size():
					_stun_len = HurtProxy.STUN_LENS[li]
					var with_st := _episode_mean(v, a, hd3, ns, HIT_RATE, 3, hv)
					var dl: Array = []
					for k in ns:
						dl.append(_sub(with_st[k], plain[k]))
					_put(base + HurtProxy.T_STUN + (by * 3 + li) * HurtProxy.HIT_VARS + hv, dl, HIT_RATE)
	v.free()


## Hit detail of a real simulated hit (CombatSystem): striker attacker at 1 m, defender `did`
## (blocking or not). Empty if the strike did not connect.
func _sim_hit(sid: StringName, body: bool, did: StringName, block: bool) -> Dictionary:
	var sys := CombatSystem.new()
	var at := TestCombatant.new(&"striker")
	var df := TestCombatant.new(did)
	df.height_scale = float(FighterAttributes.ARCHETYPES[did].appearance.height)
	at.movement.reset(0.0, 0.0, 0.0)
	df.movement.reset(0.0, 1.0, PI)
	sys.reset(at, df)
	df.commands.block = block
	for i in 15:
		sys.pre_step(DT, at, df)
		sys.post_step(DT, at, df)
	at.commands.strike = sid
	at.commands.body_level = body
	for i in 60:
		sys.pre_step(DT, at, df)
		sys.post_step(DT, at, df)
		for e in sys.events:
			if e.attacker == 0 and (e.type == &"hit" or e.type == &"blocked"):
				var s := df.combat
				return { zone = s.last_hit_zone, strength = s.last_hit_strength, side = s.last_hit_side,
					blocked = s.last_hit_blocked, leg = s.last_hit_leg, hitstun = s.hitstun, strike = sid }
	return {}


## Strike-specific hit reaction delta track (pose - `rest`) per unit strength, ages 0..HIT2_END,
## HitReactions variant `variant` (the proxy picks it with HurtProxy.hit_var).
func _hit_track2(v: FighterVisual, a: CombatAnimState, hd: Dictionary, rest: PackedVector3Array,
		variant: int) -> Array:
	var st: float = maxf(0.05, hd.strength)
	var n := int(HurtProxy.HIT2_END * HIT_RATE) + 1
	var mean := _episode_mean(v, a, hd, n, HIT_RATE, 0, variant)
	var out: Array = []
	for pose: PackedVector3Array in mean:
		out.append(_sub(pose, rest, 1.0 / st))
	return out


## Mean over HitReactions' three variants of `n` poses (at `rate`) of a hit episode with the
## hit detail `hd`. `extra`: 0 plain hit, 1 + liver body hurt, 2 body hurt, 3 body-shot stun.
## Simulation-side fields follow the simulation: hit memory HIT_MEMORY, hitstun counting down,
## body_hurt = clamp(remaining / 0.3), stun = clamp(remaining / 0.12), stun_time = elapsed.
func _episode_mean(v: FighterVisual, a: CombatAnimState, hd: Dictionary, n: int, rate: float,
		extra: int, variant := -1) -> Array:
	var mean: Array = []
	for k in n:
		var z := PackedVector3Array()
		z.resize(HurtProxy.COUNT)
		mean.append(z)
	var vars: Array = [0, 1, 2] if variant < 0 else [variant]
	var wv := 1.0 / vars.size()
	for vi: int in vars:
		# HitReactions: variant = posmod(hit_seq + int(str * 7) + (side < 0), 3).
		var st0 := clampf(maxf(0.05, float(hd.strength)), 0.0, 1.0)
		a.hit_seq = posmod(vi - int(st0 * 7.0) - (1 if float(hd.side) < 0.0 else 0), 3)
		a.hit_zone = hd.zone
		a.hit_strength = maxf(0.05, float(hd.strength))
		a.hit_side = hd.side
		a.hit_blocked = hd.blocked
		a.hit_strike = hd.strike
		a.hit_counter = false
		a.hit_leg = hd.leg
		a.hit_liver = extra == 1
		var hs0: float = hd.hitstun
		var age := 0.0
		a.hit_age = 0.0
		a.hitstun = hs0
		_episode_fields(a, extra, 0.0, hs0)
		for k in n:
			var at := k / rate
			while age < at - 1e-9:
				var d := minf(SUB, at - age)
				age += d
				_episode_fields(a, extra, age, hs0)
				v.update_visual(d, 0.0, 0.0, a)
			if k == 0:
				v.update_visual(1e-4, 0.0, 0.0, a)
			var p := _body(v)
			var m: PackedVector3Array = mean[k]
			for i in HurtProxy.COUNT:
				m[i] += p[i] * wv
			mean[k] = m
		_episode_fields(a, -1, 0.0, 0.0)
		_run(v, a, 1.5)
	return mean


static func _episode_fields(a: CombatAnimState, extra: int, age: float, hs0: float) -> void:
	if extra < 0:
		a.hit_zone = &""
		a.hit_age = 0.0
		a.hit_strength = 0.0
		a.hit_blocked = false
		a.hit_strike = &""
		a.hit_leg = -1
		a.hit_liver = false
		a.hitstun = 0.0
		a.body_hurt = 0.0
		a.stun = 0.0
		a.stun_time = 0.0
		return
	a.hit_age = age
	if age >= FighterCombatState.HIT_MEMORY:
		a.hit_zone = &""
	a.hitstun = maxf(0.0, hs0 - age)
	a.body_hurt = clampf(maxf(0.0, DamageSystem.BODY_HURT_TIME - age) / 0.3, 0.0, 1.0) if extra == 1 or extra == 2 else 0.0
	var stun_rem := maxf(0.0, _stun_len - age) if extra == 3 else 0.0
	a.stun = clampf(stun_rem / 0.12, 0.0, 1.0)
	a.stun_time = _stun_len - stun_rem if stun_rem > 0.0 else 0.0


## Hit reaction delta track (pose - `rest`) per unit strength, ages 0..HIT_END.
func _hit_track(v: FighterVisual, a: CombatAnimState, zone: StringName, side: float, variant: int,
		blocked: bool, rest: PackedVector3Array) -> Array:
	var an := v.animator
	# FighterAnimator: variant = (hit_count + int(strength * 7) + (1 if side < 0 else 0)) % 3.
	var off := int(HIT_STRENGTH * 7.0) + (1 if side < 0.0 else 0)
	if "_hit_count" in an:  # legacy animator variants (HitReactions has none)
		an.set("_hit_count", posmod(variant - off, 3))
	var out: Array = []
	a.hit_zone = zone
	a.hit_strength = HIT_STRENGTH
	a.hit_side = side
	a.hit_blocked = blocked
	var age := 0.0
	a.hit_age = 0.0
	var n := int(HurtProxy.HIT_END * HIT_RATE) + 1
	for k in n:
		var at := k / HIT_RATE
		while age < at - 1e-9:
			var d := minf(SUB, at - age)
			age += d
			a.hit_age = age
			v.update_visual(d, 0.0, 0.0, a)
		if k == 0:
			a.hit_age = 0.0
			v.update_visual(1e-4, 0.0, 0.0, a)
		out.append(_sub(_body(v), rest, 1.0 / HIT_STRENGTH))
	a.hit_zone = &""
	a.hit_age = 0.0
	a.hit_strength = 0.0
	a.hit_blocked = false
	_run(v, a, 1.2)
	return out


# -----------------------------------------------------------------------------
# Recorded from the simulation

func _record(sc: HurtScenarios, settled_only := false) -> void:
	for i in 2:
		var f: Fighter = sc.red if i == 0 else sc.blue
		var o: Fighter = sc.blue if i == 0 else sc.red
		var s := f.combat
		var sel := HurtProxy.select_track(s, o.combat)
		var tr := int(sel.x)
		if tr >= HurtProxy.T_ACTION and tr < HurtProxy.T_ACTION + HurtProxy.FREE_ACTIONS.size():
			# Shooter flattened by a sprawl: the static flattened key (T_FLAT) near the
			# peak of the reaction, never into the shoot / stuffed tracks.
			var fw := HurtProxy.flatten_w(s, o.combat)
			if fw > 0.0:
				if fw < 0.97:
					continue
				tr = HurtProxy.T_FLAT
		if tr < 0:
			continue
		var static_track := (tr >= HurtProxy.T_HOLD and tr < HurtProxy.T_TAKEDOWN) \
				or (tr >= HurtProxy.T_LIE and tr < HurtProxy.T_GETUP) or tr == HurtProxy.T_FLAT \
				or tr >= HurtProxy.T_FACE_KO + 2
		var idx := 0
		if static_track:
			if tr < HurtProxy.T_TAKEDOWN and tr >= HurtProxy.T_HOLD:
				# Settled hold only: no transition, no action of either fighter.
				if s.g_time < 0.6 or s.g_action != &"" or o.combat.g_action != &"":
					continue
		else:
			var f_idx := sel.y * REC_RATE
			idx = int(round(f_idx))
			if absf(f_idx - idx) > 0.26:
				continue
		var g := HurtProxy.arch_index(f.attributes) * HurtProxy.TRACKS + tr
		ref.measure(f.visual, Transform3D.IDENTITY, _pts)
		if not _rec.has(g):
			_rec[g] = {}
		var bins: Dictionary = _rec[g]
		if not bins.has(idx):
			var z := PackedVector3Array()
			z.resize(HurtProxy.COUNT)
			bins[idx] = [z, 0]
		var bin: Array = bins[idx]
		var sum: PackedVector3Array = bin[0]
		for k in HurtProxy.COUNT:
			sum[k] += _pts[k] / f.height_scale
		bin[0] = sum
		bin[1] = int(bin[1]) + 1


func _case(red_id: StringName, blue_id: StringName, seconds: float, setup: Callable, each: Callable) -> void:
	var sc := HurtScenarios.new()
	sc.start(root, red_id, blue_id, &"bake", false)
	ref.setup(sc.red.visual)
	setup.call(sc)
	var steps := int(seconds / DT)
	for k in steps:
		each.call(sc, k * DT)
		sc.step()
		_record(sc)
	sc.finish()


## Knockdowns of blue from the start of the fall until he lies still (HurtProxy.T_MAT).
func _bake_mat(red_id: StringName, blue_id: StringName) -> void:
	for k in HurtProxy.MATS:
		var sc := HurtScenarios.new()
		sc.start(root, red_id, blue_id, &"bake", false)
		ref.setup(sc.blue.visual)
		var s := sc.blue.combat
		s.fall_kind = &"back" if k < 3 else &"front"
		s.last_hit_zone = &"head" if k < 3 or k == 5 else (&"body" if k < 5 else &"legs")
		s.last_down_zone = s.last_hit_zone
		s.fall_side = float(k - 1) if k < 3 else (1.0 if k == 3 else (-1.0 if k == 4 else 0.0))
		if k == 6:
			sc.blue.health.leg_l = 0.0
		elif k == 7:
			sc.blue.health.leg_r = 0.0
		s.knockdowns = 1
		s.down_state = &"falling"
		s.down_duration = 5.0
		var poses: Array = []
		var n := int(HurtProxy.MAT_LEN * REC_RATE) + 1
		for i in n * 2:
			if i % 2 == 0:
				ref.measure(sc.blue.visual, Transform3D.IDENTITY, _pts)
				var p := PackedVector3Array()
				for q in HurtProxy.COUNT:
					p.append(_pts[q] / sc.blue.height_scale)
				poses.append(p)
			sc.step()
		_put(HurtProxy.arch_index(sc.blue.attributes) * HurtProxy.TRACKS + HurtProxy.T_MAT + k, poses, REC_RATE)
		sc.finish()


func _bake_recorded(red_id: StringName, blue_id: StringName) -> void:
	# Falls, lying and get-ups (blue): back / front x side, KO falls (kind 1 back, 3 face down).
	for kind in 4:
		for sb in 3:
			var side := float(sb - 1)
			if kind == 3 and sb == 1:
				continue  # face-down KO: two side bins
			_case(red_id, blue_id, 5.2 if kind == 0 or kind == 2 else 3.0, func(sc: HurtScenarios) -> void:
				var s := sc.blue.combat
				s.down_state = &"falling"
				s.down_timer = 0.0
				s.prev_down_timer = 0.0
				s.down_duration = DamageSystem.DOWN_BASE
				s.fall_kind = &"front" if kind >= 2 else &"back"
				s.fall_side = side
				s.ko = kind == 1 or kind == 3
				s.knockdowns = 1,
				func(_sc: HurtScenarios, _t: float) -> void: pass)
	_bake_mat(red_id, blue_id)
	# Grapple holds, both fighters on top / in control.
	for st: StringName in HurtProxy.HOLD_STATES:
		for top in 2:
			_case(red_id, blue_id, 2.2, func(sc: HurtScenarios) -> void:
				sc.combat.grapple.debug_enter(st, top, sc.red, sc.blue),
				func(_sc: HurtScenarios, _t: float) -> void: pass)
	# Shoot -> double-leg takedown -> guard (red on top).
	_case(red_id, blue_id, 2.6, func(sc: HurtScenarios) -> void:
		sc.combat.grapple.force_roll = 0.0,
		func(sc: HurtScenarios, t: float) -> void:
			if absf(t - 0.2) < 0.5 * DT:
				sc.red.commands.grapple = &"takedown")
	# Shoot sprawled and stuffed.
	_case(red_id, blue_id, 2.0, func(sc: HurtScenarios) -> void:
		sc.combat.grapple.force_roll = 0.99,
		func(sc: HurtScenarios, t: float) -> void:
			if absf(t - 0.2) < 0.5 * DT:
				sc.red.commands.grapple = &"takedown"
			if absf(t - 0.25) < 0.5 * DT:
				sc.blue.commands.grapple = &"takedown")
	# Clinch reach (success) and whiff (failure).
	for fr: float in [0.0, 0.99]:
		_case(red_id, blue_id, 1.2, func(sc: HurtScenarios) -> void:
			sc.combat.grapple.force_roll = fr
			sc.red.movement.reset(-0.42, 0.0, PI / 2.0)
			sc.blue.movement.reset(0.42, 0.0, -PI / 2.0),
			func(sc: HurtScenarios, t: float) -> void:
				if absf(t - 0.2) < 0.5 * DT:
					sc.red.commands.grapple = &"clinch")
	# Trip from the clinch.
	_case(red_id, blue_id, 2.4, func(sc: HurtScenarios) -> void:
		sc.combat.grapple.force_roll = 0.0
		sc.combat.grapple.debug_enter(&"clinch", 0, sc.red, sc.blue),
		func(sc: HurtScenarios, t: float) -> void:
			if absf(t - 0.7) < 0.5 * DT:
				sc.red.commands.grapple = &"takedown")
	# Dive onto a downed fighter.
	_case(red_id, blue_id, 2.4, func(sc: HurtScenarios) -> void:
		sc.combat.grapple.force_roll = 0.0
		var s := sc.blue.combat
		s.down_state = &"down"
		s.down_timer = 0.0
		s.down_duration = 5.0
		s.fall_kind = &"back",
		func(sc: HurtScenarios, t: float) -> void:
			if absf(t - 0.4) < 0.5 * DT:
				sc.red.commands.grapple = &"advance")
	# Stand-up from the guard (top disengages).
	_case(red_id, blue_id, 3.0, func(sc: HurtScenarios) -> void:
		sc.combat.grapple.force_roll = 0.0
		sc.combat.grapple.debug_enter(&"guard", 0, sc.red, sc.blue),
		func(sc: HurtScenarios, t: float) -> void:
			if absf(t - 0.8) < 0.5 * DT:
				sc.red.commands.grapple = &"clinch")


# -----------------------------------------------------------------------------

func _assemble() -> HurtPoseBank:
	var bank := HurtPoseBank.new()
	var total := HurtProxy.ARCH_IDS.size() * HurtProxy.TRACKS
	bank.offset.resize(total)
	bank.count.resize(total)
	bank.rate.resize(total)
	var flat := PackedFloat32Array()
	var poses := 0
	for t in total:
		var list: Array = []
		var fits: Array = []
		var rate := 1.0
		if _direct.has(t):
			list = _direct[t].poses
			fits = _direct[t].fits
			rate = _direct[t].rate
		elif _rec.has(t):
			var bins: Dictionary = _rec[t]
			var keys := bins.keys()
			keys.sort()
			var last: int = keys[keys.size() - 1]
			rate = REC_RATE
			var prev := PackedVector3Array()
			for k in last + 1:
				if bins.has(k):
					var bin: Array = bins[k]
					var mean := PackedVector3Array()
					mean.resize(HurtProxy.COUNT)
					for i in HurtProxy.COUNT:
						mean[i] = (bin[0] as PackedVector3Array)[i] / float(bin[1])
					prev = mean
					list.append(mean)
				else:
					list.append(prev)  # gap: hold (filled forward)
			# Gaps at the start: take the first real sample.
			var first: int = keys[0]
			for k in first:
				list[k] = list[first]
		for i in list.size():
			bank.fit.append(fits[i] if i < fits.size() else Vector4.ZERO)
		bank.offset[t] = poses
		bank.count[t] = list.size()
		bank.rate[t] = rate
		for pose: PackedVector3Array in list:
			for i in HurtProxy.COUNT:
				flat.append(snappedf(pose[i].x, 0.0001))
				flat.append(snappedf(pose[i].y, 0.0001))
				flat.append(snappedf(pose[i].z, 0.0001))
		poses += list.size()
	bank.pts = flat
	# States the scenarios never reach share the data of the nearest baked track (no stance
	# fallback holes): the front fall / lie / get-up have no middle side bin (front falls use
	# bins 0 / 2), a KO never gets up (the back get-up), the dive is a shoot onto the mat.
	for ai in HurtProxy.ARCH_IDS.size():
		var base := ai * HurtProxy.TRACKS
		for pr: Vector2i in ALIASES:
			var t := base + pr.x
			var src := base + pr.y
			if bank.count[t] == 0 and bank.count[src] > 0:
				bank.offset[t] = bank.offset[src]
				bank.count[t] = bank.count[src]
				bank.rate[t] = bank.rate[src]
	return bank


## Track -> source track for states without their own recording (see _assemble).
const ALIASES: Array[Vector2i] = [
	Vector2i(HurtProxy.T_FALL + 7, HurtProxy.T_FALL + 6), Vector2i(HurtProxy.T_LIE + 7, HurtProxy.T_LIE + 6),
	Vector2i(HurtProxy.T_GETUP + 7, HurtProxy.T_GETUP + 6),
	Vector2i(HurtProxy.T_GETUP + 3, HurtProxy.T_GETUP + 0), Vector2i(HurtProxy.T_GETUP + 4, HurtProxy.T_GETUP + 1),
	Vector2i(HurtProxy.T_GETUP + 5, HurtProxy.T_GETUP + 2),
	Vector2i(HurtProxy.T_ACTION + 5, HurtProxy.T_ACTION + 2),
]
