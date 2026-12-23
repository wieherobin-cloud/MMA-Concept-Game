extends FighterAnimator
## Test / loop harness only: FighterAnimator with the HitReactions hook applied, exactly as
## proposed for fighter_animator.gd (see the report of the hit-reaction task):
##   - _hit(): the HitReactions delta replaces _hit_reaction()'s variants (the UAL2 stagger and
##     the optional UAL1 recoil detail stay in the stack, as before);
##   - _damage(): the body-hurt block is dropped (HitReactions owns the doubled-over posture).
## `use(v)` swaps a FighterVisual's animator for one of these after FighterVisual.setup().

var reactions := HitReactions.new()
## Off: behaves exactly like FighterAnimator (before / after comparisons in one build).
var reactions_on := true


static func use(v: FighterVisual, on := true) -> void:
	var a: FighterAnimator = (load("res://scripts/animation/hit_reaction_preview.gd") as GDScript).new()
	a.idle_enabled = v.animator.idle_enabled
	a.clip_ko_enabled = v.animator.clip_ko_enabled
	a.clip_layer_enabled = v.animator.clip_layer_enabled
	a.clip_getup_enabled = v.animator.clip_getup_enabled
	a.clip_stagger_enabled = v.animator.clip_stagger_enabled
	a.setup(v.rig, v.library, v.height_scale, v.animator._time)
	a.set(&"reactions_on", on)
	v.animator = a


func setup(r: FighterRig, library: PoseLibrary, height_scale: float, time_seed: float) -> void:
	super.setup(r, library, height_scale, time_seed)
	reactions.setup(library)


func _hit(dt: float, p: FighterPose, cs: CombatAnimState) -> void:
	if not reactions_on:
		super._hit(dt, p, cs)
		return
	var d := _hit_d
	d.set_zero()
	d.add_scaled(reactions.evaluate(dt, cs, 1.0 - 0.7 * _strike_env), 1.0)
	if cs != null and cs.hit_zone != &"" and cs.hit_age >= 0.0:
		if cs.hit_age + 1e-4 < _hit_last_age and cs.hit_zone == &"head" and not cs.hit_blocked \
				and cs.hit_strength >= STAGGER_MIN:
			_stag_t = cs.hit_age
			_stag_side = cs.hit_side
			_stag_w_to = clampf((cs.hit_strength - 0.6) / 0.4, 0.0, 1.0)
			_stag_w = _stag_w_to
			_stag_a = 0.0
			_stag_a_to = 0.0
		_hit_last_age = cs.hit_age
	else:
		_hit_last_age = INF
	_stagger(dt, d, cs)
	_hit_prev.assign(d)
	p.add_scaled(d, 1.0)


func _damage(p: FighterPose, a: CombatAnimState) -> void:
	if not reactions_on:
		super._damage(p, a)
		return
	var keep := _body_s
	_body_s = Vector2.ZERO
	super._damage(p, a)
	_body_s = keep
