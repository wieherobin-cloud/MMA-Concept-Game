class_name CombatAnimState
extends RefCounted
## What the animation layer needs each RENDER frame. Filled by
## FighterCombatState.get_anim_state(out, alpha) without allocation; values are
## interpolated between the last two simulation steps with `alpha`.

## Strike being performed, or &"" for none.
var strike: StringName = &""
## &"head" or &"body".
var level: StringName = &"head"
## Seconds since the strike started (interpolated). Phase boundaries come from
## StrikeData.STRIKES[strike] x strike_time_scale.
var strike_time: float = 0.0
## Effective duration multiplier applied to the strike's timings (fatigue makes strikes slower, > 1).
var strike_time_scale: float = 1.0
## Whether the current strike has landed: 0 not (yet), 1 clean, 2 on the guard; and the share of
## the active phase after which it did (-1 = not yet), so the glove arrives in that very step.
var strike_landed: int = 0
var strike_share: float = -1.0
## Guard weight 0..1 (ramps up/down in the simulation).
var block: float = 0.0
## Head movement (EvadeSystem.KINDS) or &"", and seconds since it started (interpolated).
var evade: StringName = &""
var evade_time: float = 0.0
## Momentum of the current strike: > 0 stepping in, < 0 backing up (StrikeSystem).
var momentum: float = 0.0
## Last hit received: zone (&"head"/&"body"/&"legs") or &"" if none recent.
var hit_zone: StringName = &""
## Seconds since that hit (interpolated).
var hit_age: float = 0.0
## 0..1 strength of that hit (damage relative to a heavy strike).
var hit_strength: float = 0.0
## Which side the hit came from in the DEFENDER's local frame: +1 from their left,
## -1 from their right, 0 straight.
var hit_side: float = 0.0
## True if that hit was blocked.
var hit_blocked: bool = false
## Strike id of that hit (&"" unknown), whether it was a counter, the leg it hit (0 lead /
## 1 rear, -1 not a leg hit) and whether it was a liver shot (HitReactions).
var hit_strike: StringName = &""
var hit_counter: bool = false
var hit_leg: int = -1
var hit_liver: bool = false
## Clean hits taken so far (FighterCombatState.last_hit_seq): the hit-reaction variant.
var hit_seq: int = 0
## Seconds of hitstun left (not interpolated).
var hitstun: float = 0.0
## 0..1 body-shot stun (DamageSystem: cannot strike or block, slowed) and seconds since it
## began.
var stun: float = 0.0
var stun_time: float = 0.0

# --- Phase 3: damage states (see DamageSystem) ---------------------------------
## 0..1 wobble intensity while rocked (heavy short-term head trauma). Fades out as the
## fighter recovers.
var rocked: float = 0.0
## Clock of the wobble (s), -1 = none given: it runs on by itself.
var rocked_time: float = -1.0
## 0..1 doubled over after a hurting body shot.
var body_hurt: float = 0.0
## 0..1 limp from leg damage; `limp_leg` is the worse leg (0 = left/lead, 1 = right/rear).
var limp: float = 0.0
var limp_leg: int = 0
## &"" standing, &"falling" (DamageSystem.FALL_TIME s), &"down" (lying, open-ended),
## &"getting_up" (DamageSystem.GETUP_TIME s). After a KO the fighter stays &"down".
var down_state: StringName = &""
## Seconds since the current down_state started (interpolated).
var down_time: float = 0.0
## Knocked out: limp on the ground, never gets up.
var ko: bool = false
## &"back" (head knockdown / KO: falls backwards) or &"front" (body or leg knockdown:
## collapses forwards onto knees and hands, then to the side).
var fall_kind: StringName = &"back"
## -1..1 lateral component of the fall in the fighter's local frame (+ = fighter's left).
var fall_side: float = 0.0
## Zone of the hit that put him down.
var down_zone: StringName = &""
## Striking a downed fighter (FighterCombatState.fu_*; the time is interpolated).
var fu_stance: StringName = &""
var fu_strike: StringName = &""
var fu_time: float = 0.0
var fu_windup: float = 0.0
var fu_len: float = 0.0
var fu_side: int = 0
var fu_zone: StringName = &"head"
var fu_seq: int = 0
var fu_spot: Vector3 = Vector3.ZERO
## 0..1 winner's celebration after the fight ended (arms up).
var celebrate: float = 0.0
## 1 once this fighter has lost the fight (loser pose; render only).
var lost: float = 0.0
## 1 while the fight is not on for him (after the bell, in the corner, after the last bell and once
## he has lost): stands and walks at ease (EasePose; render only).
var at_ease: float = 0.0

# --- Phase 5: grappling (see docs/phase5_grappling.md, sections 1, 4 and 5) ---------
## GrappleSystem state, the same for both fighters: &"" (free), &"clinch", &"takedown",
## &"guard", &"half_guard", &"side_control", &"mount", &"back", &"standup".
var grapple: StringName = &""
## &"top" / &"bottom" (ground, takedown, standup), &"control" / &"held" (clinch), &"" when free.
var grapple_role: StringName = &""
## Seconds since this grapple state began (interpolated).
var grapple_time: float = 0.0
## Previous grapple state and this fighter's role in it (a sweep swaps roles). Blend from it.
var grapple_prev: StringName = &""
var grapple_prev_role: StringName = &""
## This fighter's current timed action (contract section 5), or &"".
var grapple_action: StringName = &""
## Seconds since that action started (interpolated) and its total length.
var grapple_action_time: float = 0.0
var grapple_action_len: float = 0.0
## Outcome of a position action. It is only known at the action's end; false until then.
var grapple_action_ok: bool = false
## Direction of the running transition (GrappleData.LEFT, ...) and the one he blocks, &"" none.
var grapple_dir: StringName = &""
var grapple_deny: StringName = &""
## Clinch: &"pressing" / &"pinned" at the fence, what is left of the swing round after a turn off it
## (1..0, + to the left) and how hard he pushes forward (-1..1).
var clinch_cage: StringName = &""
var clinch_swing: float = 0.0
var clinch_push: float = 0.0
## During &"takedown": the state it lands in (&"guard", &"half_guard", &"side_control"), else &"".
var grapple_landing: StringName = &""
## The dive comes with a punch.
var grapple_punch := false
## Takedown after a leg attack at the fence: side the legs are pulled to (attacker's left 1, right -1), or 0.
var grapple_legs := 0
## Length (s) of the &"standup" state; 0 = GrapplePoses.STANDUP_TIME.
var standup_len: float = 0.0
## 0..1 rear-naked choke progress (both fighters see it), 0 when there is no choke.
var choke: float = 0.0
## The bottom fighter tapped (fight over by submission).
var tapped: bool = false
## The submission that is on or being reached for (GrappleData id), and whether this fighter applies it.
var sub: StringName = &""
var sub_mine: bool = false
## 0..1 how hurt the bottom fighter of a ground state is (render only: cover-up amount for
## DownPoses.cover). Max of the rocked wobble and the referee's ground_hurt count towards
## DamageSystem.GROUND_TKO_HITS; 1 once stopped (ko). 0 when not on the bottom.
var ground_hurt: float = 0.0

# --- Opponent (render side, for visual contact; filled by Fighter.render_update) -----
## True when the opp_* fields below are set (false in previews and tests without an opponent).
var opp_valid: bool = false
## Opponent position in THIS fighter's local sim frame (x = left, z = forward, metres, y = 0),
## interpolated like the fighter itself.
var opp_pos: Vector3 = Vector3.ZERO
## Opponent yaw relative to this fighter (PI = facing each other).
var opp_yaw: float = 0.0
## Opponent height scale (hurt volume heights scale with it).
var opp_height: float = 1.0
## Opponent guard weight 0..1 (gloves in front of the face).
var opp_guard: float = 0.0
## 0..1 how far the opponent's head is off the line (EvadeSystem.weight): a head strike then
## goes past instead of stopping where the head was.
var opp_evade: float = 0.0
## The opponent's body as it was drawn last (HurtProxy.P_* points in his own frame, height
## scale 1; FighterRig.body_points). Empty: his stance / guard is assumed (previews, tests).
var opp_body := PackedVector3Array()
## The same while he is down or on the ground (his root transform included), empty otherwise.
var opp_down := PackedVector3Array()
## Opponent's current grapple action (time interpolated, length, outcome), so this fighter
## can react to it (e.g. the shooter flattened by a sprawl, the top lifted by a bridge).
var opp_grapple_action: StringName = &""
var opp_grapple_action_time: float = 0.0
var opp_grapple_action_len: float = 0.0
var opp_grapple_action_ok: bool = false
var opp_grapple_dir: StringName = &""
var opp_clinch_push: float = 0.0

# --- Cage (render side, filled by Fighter.render_update) -----------------------------
## This fighter's interpolated world position (x, z) and yaw, and the cage's inradius
## (0 = no cage, e.g. previews / tests): a lying body is kept inside the fence visually.
var self_pos: Vector3 = Vector3.ZERO
var self_yaw: float = 0.0
var cage_inradius: float = 0.0
