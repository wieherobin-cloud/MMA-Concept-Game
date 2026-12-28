class_name ClipLayer
extends RefCounted
## Hybrid clip layer (docs/ual1_hybrid_plan.md): Quaternius UAL1 clips as extra pose
## sources in goal space. The clips are sampled ONCE per clip onto a fighter skeleton
## (UalClipSampler), converted to FighterPose goals (UalHybridPoc.extract_goals) at 60 Hz
## and cached for all fighters (every fighter shares the model; model space is the same).
## Per frame only cached poses are interpolated: no bone sampling, no allocation, and the
## animator's layers, springs, IK and floor clamp work on the result unchanged.
##
## Uses:
## - KO fall: Death01 0.45..1.3 s retimed into DamageSystem.FALL_TIME (`ko_fall`).
## - Hit recoil: Hit_Head / Hit_Chest as an additive torso / neck delta (`hit_delta`).
## - Idle: the Idle clip's torso micro-motion as a low-weight additive (`idle_delta`).
## UAL2 (docs/ual2_clips.md, baked separately; `ready2`):
## - Get-up from the back: LayToIdle retimed into DamageSystem.GETUP_TIME (`getup`).
## - Heavy head hit / rocked onset: Idle_Shield_Break 0..0.6 s as an additive (`stagger_delta`).
## Strikes, guard and footwork stay procedural (neither library has fighting content).

const RATE := 60.0
const KO_CLIP := &"Death01"
## Part of Death01 that is used: end of the knee sag -> settled on the back.
const KO_FROM := 0.45
const KO_TO := 1.3
const HIT_HEAD := &"Hit_Head"
const HIT_CHEST := &"Hit_Chest"
const IDLE := &"Idle"
const GETUP_CLIP := &"LayToIdle"
const STAGGER_CLIP := &"Idle_Shield_Break"
## Used part of Idle_Shield_Break: impact, head thrown back, back towards neutral.
const STAGGER_TO := 0.6

## clip name -> Array of FighterPose (60 Hz goal poses); shared by all fighters.
static var _cache: Dictionary = {}
## clip name -> FighterPose reference used for additive deltas (neutral frame / mean).
static var _ref: Dictionary = {}
static var _failed := false
static var _failed2 := false
static var _baked2 := false

var ready := false
var ready2 := false
var _tmp := FighterPose.new()


## Bakes the clips (first fighter only; later calls reuse the cache). Returns false when the
## UAL1 library is not in the project.
func setup(rig: FighterRig) -> bool:
	ready = _bake(rig)
	ready2 = _bake2(rig)
	return ready


static func _bake(rig: FighterRig) -> bool:
	if _cache.has(KO_CLIP):
		return true
	if _failed:
		return false
	if not ResourceLoader.exists(UalClipSampler.SCENE_PATH):
		_failed = true
		return false
	var sk := rig.skeleton
	# Keep the skeleton's current pose (finger curls etc.) and restore it afterwards.
	var n := sk.get_bone_count()
	var saved_p := PackedVector3Array()
	var saved_r: Array[Quaternion] = []
	saved_p.resize(n)
	saved_r.resize(n)
	for b in n:
		saved_p[b] = sk.get_bone_pose_position(b)
		saved_r[b] = sk.get_bone_pose_rotation(b)
	var sampler := UalClipSampler.new()
	sampler.setup(sk)
	var poc := UalHybridPoc.new()
	poc.setup(rig)
	for clip: StringName in [KO_CLIP, HIT_HEAD, HIT_CHEST, IDLE]:
		var length := sampler.clip_length(clip)
		if length <= 0.0:
			_failed = true
			break
		var t0 := KO_FROM if clip == KO_CLIP else 0.0
		var t1 := KO_TO if clip == KO_CLIP else length
		var frames: Array[FighterPose] = []
		var count := int(ceil((t1 - t0) * RATE)) + 1
		for i in count:
			sampler.sample(clip, minf(t0 + i / RATE, t1))
			var p := FighterPose.new()
			poc.extract_goals(p)
			frames.append(p)
		_cache[clip] = frames
		var ref := FighterPose.new()
		if clip == IDLE:
			# Mean pose: the additive oscillates around zero.
			for p in frames:
				ref.add_scaled(p, 1.0 / frames.size())
		else:
			# Hit clips end neutral (they start at the peak recoil).
			ref.assign(frames[frames.size() - 1])
		_ref[clip] = ref
	for b in n:
		sk.set_bone_pose_position(b, saved_p[b])
		sk.set_bone_pose_rotation(b, saved_r[b])
	if _failed:
		for c: StringName in [KO_CLIP, HIT_HEAD, HIT_CHEST, IDLE]:
			_cache.erase(c)
			_ref.erase(c)
	return not _failed


## Clip pose at clip-relative time t (seconds from the start of the cached range).
func _at(clip: StringName, t: float, out: FighterPose, loop := false) -> void:
	var frames: Array = _cache[clip]
	var last := frames.size() - 1
	var f := t * RATE
	if loop:
		f = fposmod(f, float(last))
	f = clampf(f, 0.0, float(last))
	var i := mini(int(f), last - 1)
	out.lerp_poses(frames[i], frames[i + 1], f - i)


# --- KO fall ------------------------------------------------------------------------

## KO fall pose at fall progress u (0..1; 1 = lying, held while down) blended in from the
## standing pose over the first 0.15 s (`t` = time since the fall started). The clip stays
## in the identity root frame for the whole KO (it ends settled on the back, on the mat),
## so there is no hand-over to a differently rooted pose: no elbow / knee flips.
func ko_fall(u: float, t: float, standing: FighterPose, out: FighterPose) -> void:
	_at(KO_CLIP, clampf(u, 0.0, 1.0) * (KO_TO - KO_FROM), _tmp)
	out.lerp_poses(standing, _tmp, _smooth(t / 0.15))


# --- Hit recoil -----------------------------------------------------------------------

## Adds the clip's recoil (clip minus its neutral last frame) on the torso / neck channels,
## scaled by `w`; `side` < 0 mirrors it. Both clips start at the peak: the caller ramps in.
func hit_delta(head: bool, age: float, side: float, w: float, d: FighterPose) -> void:
	var clip := HIT_HEAD if head else HIT_CHEST
	_at(clip, age, _tmp)
	var ref: FighterPose = _ref[clip]
	var m := -1.0 if side < 0.0 else 1.0
	_add_torso(d, _tmp, ref, w, m)


# --- Idle -----------------------------------------------------------------------------

## Adds the Idle clip's torso micro-motion (around its mean) at weight `w`.
func idle_delta(t: float, w: float, d: FighterPose) -> void:
	_at(IDLE, t, _tmp, true)
	_add_torso(d, _tmp, _ref[IDLE], w, 1.0)


## Torso channels of (p - ref) into the additive channels; `m` = -1 mirrors left / right.
static func _add_torso(d: FighterPose, p: FighterPose, ref: FighterPose, w: float, m: float) -> void:
	var hp: Vector3 = p.v[FighterPose.HIP_POS] - ref.v[FighterPose.HIP_POS]
	var hr: Vector3 = p.v[FighterPose.HIP_ROT] - ref.v[FighterPose.HIP_ROT]
	var sr: Vector3 = p.v[FighterPose.SPINE_ROT] - ref.v[FighterPose.SPINE_ROT]
	var nr: Vector3 = p.v[FighterPose.NECK_ROT] - ref.v[FighterPose.NECK_ROT]
	# Mirror: x of positions, y / z of rotations.
	hp.x *= m
	hr = Vector3(hr.x, hr.y * m, hr.z * m)
	sr = Vector3(sr.x, sr.y * m, sr.z * m)
	nr = Vector3(nr.x, nr.y * m, nr.z * m)
	d.v[FighterPose.ADD_HIP_POS] += hp * w
	d.v[FighterPose.ADD_HIP_ROT] += _wrap(hr) * w
	d.v[FighterPose.ADD_SPINE_ROT] += _wrap(sr) * w
	d.v[FighterPose.NECK_ROT] += _wrap(nr) * w


static func _wrap(e: Vector3) -> Vector3:
	return Vector3(wrapf(e.x, -PI, PI), wrapf(e.y, -PI, PI), wrapf(e.z, -PI, PI))


static func _smooth(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


# --- UAL2 -----------------------------------------------------------------------------

static func _bake2(rig: FighterRig) -> bool:
	if _baked2:
		return true
	if _failed2:
		return false
	if not ResourceLoader.exists(UalClipSampler.UAL2_SCENE_PATH):
		_failed2 = true
		return false
	var sk := rig.skeleton
	var n := sk.get_bone_count()
	var saved_p := PackedVector3Array()
	var saved_r: Array[Quaternion] = []
	saved_p.resize(n)
	saved_r.resize(n)
	for b in n:
		saved_p[b] = sk.get_bone_pose_position(b)
		saved_r[b] = sk.get_bone_pose_rotation(b)
	var sampler := UalClipSampler.new(UalClipSampler.UAL2_SCENE_PATH)
	sampler.setup(sk)
	var poc := UalHybridPoc.new()
	poc.setup(rig)
	for clip: StringName in [GETUP_CLIP, STAGGER_CLIP]:
		var length := sampler.clip_length(clip)
		if length <= 0.0:
			_failed2 = true
			break
		var t1 := STAGGER_TO if clip == STAGGER_CLIP else length
		var frames: Array[FighterPose] = []
		var count := int(ceil(t1 * RATE)) + 1
		for i in count:
			sampler.sample(clip, minf(i / RATE, t1))
			var p := FighterPose.new()
			poc.extract_goals(p)
			frames.append(p)
		_cache[clip] = frames
		# Both start neutral (lying / standing): additive deltas are relative to frame 0.
		var ref := FighterPose.new()
		ref.assign(frames[0])
		_ref[clip] = ref
	for b in n:
		sk.set_bone_pose_position(b, saved_p[b])
		sk.set_bone_pose_rotation(b, saved_r[b])
	if _failed2:
		_cache.erase(GETUP_CLIP)
		_cache.erase(STAGGER_CLIP)
		return false
	_baked2 = true
	return true


## LayToIdle length (s).
func getup_length() -> float:
	return (_cache[GETUP_CLIP] as Array).size() / RATE


## Get-up clip pose at clip time t (identity root, lying on the mat at t = 0).
func getup(t: float, out: FighterPose) -> void:
	_at(GETUP_CLIP, t, out)


## Idle_Shield_Break (clip minus its neutral first frame) at clip time t: torso / neck at
## weight `w`, arms (clavicles, fists, elbow poles, wrists) at `arms`; side < 0 mirrors.
func stagger_delta(t: float, side: float, w: float, arms: float, d: FighterPose) -> void:
	_at(STAGGER_CLIP, t, _tmp)
	var ref: FighterPose = _ref[STAGGER_CLIP]
	var m := -1.0 if side < 0.0 else 1.0
	_add_torso(d, _tmp, ref, w, m)
	if arms <= 0.0:
		return
	for s in 2:
		# Mirrored: the left channels take the right side of the clip.
		var src := s if m > 0.0 else 1 - s
		for base: int in [FighterPose.CLAV_L, FighterPose.HAND_L, FighterPose.ELBOW_L, FighterPose.WRIST_L]:
			var dv: Vector3 = _tmp.v[base + src] - ref.v[base + src]
			if m < 0.0:
				if base == FighterPose.HAND_L or base == FighterPose.ELBOW_L:
					dv.x = -dv.x
				elif base == FighterPose.WRIST_L:
					dv = Vector3(dv.x, -dv.y, -dv.z)
			d.v[base + s] += dv * arms
