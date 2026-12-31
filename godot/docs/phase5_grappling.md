# Phase 5 – Grappling contract

Clinch, takedowns, ground positions, ground strikes and the rear-naked choke (RNC). This
file is the shared contract for everyone working on Phase 5. The conventions in
`ARCHITECTURE.md` still hold:
- a pure, deterministic 60 Hz simulation in RefCounted classes;
- no per-step allocations;
- static typing.

Every tunable number lives in `scripts/combat/grapple_data.gd`. On the ground the two fighters
play a **position duel**: every change of position goes in a direction the other one can see,
block and answer (section 3).

## 1. Grapple states (pair level)

The pair is always in exactly one grapple state, `GrappleSystem.state`:

| state | meaning | roles |
| --- | --- | --- |
| `&""` | free: normal stand-up fighting (Phases 1–4) | – |
| `&"clinch"` | standing clinch, both upright, chests 0.6 m apart, facing each other | `control` (initiator) / `held` |
| `&"takedown"` | takedown in progress, `TAKEDOWN_TIME` 0.9 s, then a ground position | `top` = shooter / `bottom` |
| `&"guard"` | bottom on their back, top kneels between the legs | `top` / `bottom` |
| `&"half_guard"` | like guard, bottom traps one leg | `top` / `bottom` |
| `&"side_control"` | top lies across the bottom's chest, perpendicular | `top` / `bottom` |
| `&"mount"` | top sits on the bottom's belly | `top` / `bottom` |
| `&"back"` | back control, both seated, top behind with hooks in, same facing | `top` / `bottom` |
| `&"standup"` | both get up, `STANDUP_TIME` 0.8 s, then `&""` | the previous roles |

Position ladder for the top fighter: guard → half_guard → side_control → mount → back →
choke. Side control, mount and the closed guard have a submission of their own
([`aufgabegriffe.md`](aufgabegriffe.md)). An escape by the bottom fighter goes one rung down:
- mount → half_guard
- side_control → guard
- half_guard → guard
- back → guard (turns in)

From guard the bottom fighter can only get up or sweep.

`GrappleSystem.top` is the index (0 = a, 1 = b) of the top fighter on the ground, the shooter
in a takedown, and the `control` fighter in the clinch. In state `&""` it is -1.

## 2. Inputs

`CombatCommands` has an edge-triggered field `grapple: StringName` (`&""` = none) next to
`strike`, `block` and `body_level`. The controller writes it, and GrappleSystem consumes it
(sets it back to `&""`). Two more fields give the position duel its directions, both as seen on
the screen (`&"left"`, `&"right"`, `&"up"`, `&"down"`), so they mean the same for both fighters:
- `grapple_dir`: the side an `advance` or `escape` goes to (`&""` = a random side). Read together with `grapple`.
- `deny`: the direction held together with `block` to stop the opponent's transition (`&""` = just cover up).

A third one, `grapple_pace` (1.0), only lets the AI work slower on lower levels.

| command | P1 key | P2 key | standing (free) | clinch | ground top | ground bottom |
| --- | --- | --- | --- | --- | --- | --- |
| `&"clinch"` | E | Num / | tie up (clinch attempt) | break the clinch | stand up (disengage) | get up (guard only) |
| `&"takedown"` | F | Num * | shoot a takedown; while the opponent shoots: **sprawl** | trip takedown | – | sweep (guard, half guard) |
| `&"advance"` | G (+ A / D for the side) | Num - (+ ← / →) | follow up on a downed opponent (dive on top) | – | advance position; on the back: start the choke | escape one rung; from the guard: guillotine (+ right: triangle); while being choked: fight the hands (each press) |

On the pad the right stick does it: ← / → is a transition to that side (rolled on to the other
side = two in a row), ↑ gets up or stands up, ↓ sweeps. Blocking a direction is block (Space /
R2) plus W A S D / the right stick. The prompts at the bottom of the screen show the buttons of
the device that was used last (`PadInput.in_use`).

- **Strike keys in a grapple state** are mapped by `GrappleData.map_strike(state, role, strike_id)`:
  - Clinch: knee to the body (kicks), elbow to the head (`&"elbow"`) or short punch to the head (other punches).
  - Ground top: `g_punch` (jab, cross, uppercut), `g_elbow` (hooks) or `g_body` (kicks, or any punch with `body_level`).
  - Guard bottom: `g_up_punch` (punches).
  - Otherwise nothing.
- **Block held** in a grapple state:
  - Ground, without a direction: cover up (bottom only). Head damage from ground strikes ×0.35, but the top's advance gets +0.1 chance.
  - Ground, with a direction (`deny`): block a transition that way (see the position duel). The hands are busy, so the head is open.
  - Choked fighter: hand fighting. Choke progress rate ×0.7.
  - Clinch: guard as usual. Clinch strikes are blocked (×0.3 damage).

## 3. Rules and starting numbers (GrappleData)

All chances are rolled with the GrappleSystem's seeded RandomNumberGenerator (`reset(seed)`).
`att(x)` means `attributes[x] / 100`. Clamp every chance to [0.05, 0.95].

**Clinch attempt** (`&"clinch"`, free):
- Requirements: centre distance ≤ `CLINCH_RANGE` 0.95 m, not striking, not in hitstun or blockstun, not incapacitated, opponent not down.
- Reach: `CLINCH_REACH_TIME` 0.25 s, then roll chance `0.6 + (att(wrestling) - opp.att(wrestling)) * 0.6`.
- Success: clinch, with the attacker as `control`.
- Failure: action `&"whiff"` for 0.25 s (`WHIFF_TIME`), no new actions during it.
- The guard mostly stays up during the reach (guard weight capped at `CLINCH_REACH_GUARD` 0.8, so a reach does not open the head).
- Cost: 4 stamina.

**Clinch break** (`&"clinch"` in the clinch, either fighter):
- 0.3 s, chance `0.55 + (att(wrestling) - opp.att(wrestling)) * 0.8`; held fighter −0.1.
- Success: separate to 1.0 m centre distance (state `&""`). Fighters keep facing each other.
- Failure: nothing. Cost: 5 stamina.
- Each fighter can try again after `BREAK_COOLDOWN` 1.0 s.
- `CLINCH_IDLE_TIME` 12 s without a clean hit, a turn or a new pin on the fence (`CLINCH_MAX_TIME` 30 s per grip at most): the referee separates them.
- Pushing, the fence and the turn (`&"advance"` in the clinch): [`clinch_kaefig.md`](clinch_kaefig.md).

**Takedown – shoot** (`&"takedown"`, free):
- Requirements: centre distance ≤ `SHOOT_RANGE` 1.5 m, otherwise as for the clinch.
- Action `&"shoot"` for `SHOOT_TIME` 0.4 s. The shooter lunges forward at up to 3 m/s, stopping at 0.55 m centre distance.
- **The shooter can be hit during the shoot.** A clean hit during the shoot stuffs it and counts as a counter (×1.25, the existing counter rule).
- **Sprawl:** if the defender presses `&"takedown"` while the shoot is running, they sprawl (action `&"sprawl"` 0.6 s) and the chance is multiplied by `SPRAWL_MUL` 0.3.
- At the end of the shoot, if the centre distance is ≤ 0.8 m, roll chance `0.35 + (att(wrestling) - opp.att(takedown_defense)) * 0.9`, with these modifiers:
  - +0.3 if the opponent is rocked or body-hurt;
  - +0.15 × (1 - opp stamina / max);
  - −0.15 × (1 - own stamina / max);
  - then × `StaminaSystem.BURST` of the own stamina (1 from 50 up, 0.9 at 25, 0.7 at 10, 0.4 at 0). Transitions on the ground use the same factor.
- Success: state `&"takedown"` (shooter = top), then `&"half_guard"` if the shooter's wrestling − the defender's ground_control ≥ `HALF_GUARD_MARGIN` 10, otherwise `&"guard"`. The defender takes `SLAM_DAMAGE` 4 body and loses 8 stamina.
- Failure (roll failed, out of range or sprawled): the shooter gets action `&"stuffed"` for `STUFFED_TIME` 0.7 s (cannot strike, block or move) and loses 10 extra stamina.
- Cost: 12 stamina.

**Takedown – trip from the clinch** (`&"takedown"` in the clinch, either fighter):
- Action `&"trip"` for 0.35 s. The opponent can sprawl in that window (press `&"takedown"`).
- Roll as for the shoot, +0.25 for the `control` fighter (`TRIP_CONTROL_BONUS`; with the shoot base at 0.35, a controlled trip keeps its old odds), no range check.
- Success: `&"takedown"`, then the same landing rule as the shoot.
- Failure: 0.5 s `&"stuffed"`. Cost: 10 stamina.

**Takedown – leg attack at the fence** (`&"takedown"` while pressing him against it):
- Action `&"legs"` for `LEGS_TIME` 1.15 s, a transition with a direction like the turn: the opponent blocks it with the same direction. Meanwhile he can only block or strike.
- Roll as for the shoot, +0.3 (`LEGS_BONUS`), with the modifiers of a transition. Cost: 12 stamina.
- Success: `&"takedown"` for `LEGS_FALL_TIME` 1.0 s (`g_legs` = side), down along the fence. Details: [`clinch_kaefig.md`](clinch_kaefig.md).

**Follow up on a downed opponent** (`&"advance"`, free):
- Requirements: the opponent is in Phase 3 `down_state == &"down"` and not KO, and the centre distance is ≤ 2.0 m.
- Effect: directly into `&"side_control"` (attacker on top) after a 0.5 s `&"takedown"` state. The downed fighter's `down_state` is cleared (they are now in the grapple and no longer count as down).

**Ground – the position duel** (each action is a timed action; no other action can start while one runs).

*Transitions.* Four actions change the position. Each one goes in a direction, takes about a second
and can be stopped on the way:

| action | who | direction | base time | chance if it is not blocked |
| --- | --- | --- | --- | --- |
| `&"advance"` | top | left / right | `ADVANCE_TIME` 1.0 s | `0.72 + (top skill - bottom skill) * 0.5 + 0.1 if the bottom covers up - 0.1 from guard`; mount → back (taking the back) also `+ (att(submission_attack) - 0.5) * 1.0` |
| `&"escape"` | bottom | left / right | `ESCAPE_TIME` 1.0 s | `0.62 + (bottom skill - top skill) * 0.5 - POSITION_HOLD[state]` with hold: half_guard 0, side_control 0.05, mount 0.15, back 0.2 + 0.15 × top's att(submission_attack); never below `ESCAPE_MIN` 0.3 |
| `&"sweep"` | bottom, guard or half guard | down | `SWEEP_TIME` 1.0 s | `0.5 + (bottom skill - top skill) * 0.5 + 0.1 from guard`; not within `SWEEP_COOLDOWN` 2 s after a successful sweep (either fighter) |
| `&"getup"` | bottom, guard only | up | `GETUP_TIME` 1.1 s | `0.6 + (att(takedown_defense) - opp.att(ground_control)) * 0.5 - (opp.att(submission_attack) - 0.5) * 0.3` (getting up under a submission specialist risks the back) |

Top skill = att(ground_control). Bottom skill = the mean of att(ground_control) and
att(submission_attack), so a BJJ fighter is dangerous off his back.

*Length.* Base time × `(1.5 - 0.6 × skill)` × up to 1.25 when tired, divided by `grapple_pace` (a
get-up uses takedown_defense as the skill). A counter takes ×0.7, a follow-up ×0.85.

*Blocking.* The other fighter stops a transition by holding block **and the same direction**
(`deny`):
- It counts from `DENY_FROM` 0.25 s after the start (the transition visibly begins first) until `DENY_UNTIL` 72 % of its length, once the direction has been held for `DENY_HOLD` 0.1 s.
- Holding a direction costs 3 stamina per second and needs at least 3 stamina. It is not possible during an own action, off balance or while a choke is on.
- The blocked fighter loses 4 stamina and is off balance (no action, no block, no cover) for 0.5 s. Event `&"denied"`.
- **Timed block:** the direction was taken up after the transition had started. It costs nothing, the blocked fighter is off balance for 0.75 s, and the blocker's own next transition within `COUNTER_WINDOW` 0.9 s is a **counter**: free, ×0.7 length, +0.2 chance. A block that was already held when the transition began costs the blocker 2 stamina and gives no counter.

*The roll.* At 72 % of the length an unblocked transition is decided with the chance above, plus
0.15 if the opponent is blocking a wrong direction, 0.1 if he is throwing a strike and 0.2 for a
counter. If it works, the position changes at the end of the action:
- **Advance:** next rung. In `&"back"`, advance starts the choke instead of moving up a rung (see below).
- **Sweep:** roles swap. From guard the new top lands in `&"half_guard"`, from half guard in `&"guard"`. Both fighters then have a 2 s sweep cooldown.
- **Get-up:** state `&"standup"`, then free, with both fighters at 1.0 m facing each other.

If it does not, the opponent held it by strength: event `&"held"`, off balance for 0.45 s.

*Follow-ups.* A press during the own transition is kept and starts at once when that one goes
through (×0.85 length, 2 extra stamina). A press during an own strike or while off balance is
kept for 0.25 s.

*Cost.* 8 stamina for the actor (a counter is free), 1 for the other fighter, who keeps
recovering.

*Leaving.* `&"standup"`: the top fighter lets go and stands up, 0.5 s, always works.

**Ground strikes:** timed, no hit spheres. Each lands at `impact` and hits automatically unless:
- the attacker is interrupted;
- the defender started a successful position change;
- the defender covers up (ground bottom: head ×0.35) or blocks (clinch: ×0.3).

| id | who | windup | recovery | zone | damage | notes |
| --- | --- | --- | --- | --- | --- | --- |
| `g_punch` | top | 0.18 | 0.25 | head | 5.5 | |
| `g_elbow` | top | 0.30 | 0.35 | head | 8 | not from guard |
| `g_body` | top | 0.2 | 0.25 | body | 5 | |
| `g_up_punch` | bottom, guard | 0.2 | 0.3 | head | 3 | |
| `knee` | clinch | 0.25 | 0.3 | body | 5 | |
| `short_punch` | clinch | 0.15 | 0.25 | head | 4.5 | |
| `c_elbow` | clinch | 0.26 | 0.34 | head | 6 | |

- **Damage formula:** damage × `attribute_modifier(punch_power)` × `defence_factor(zone)` × `StaminaSystem.POWER` of the own stamina × `POSITION_STRIKE_MUL[state]`. The position multipliers are guard 0.5, half_guard 0.65, side_control 0.8, mount 1.05, back 0.75, clinch 1.0. In guard and half guard, strikes by the top are also × `min(1, 1.2 - 0.5 × bottom att(submission_defense))` (`GUARD_DEF_BASE`, `GUARD_DEF_MUL`: a good guard smothers ground and pound; BJJ 0.725, wrestler 0.775, striker 0.96).
- **Stamina cost:** 3 per strike for the attacker.
- **Repeated strikes in the clinch:** like on the feet, the same strike again and again gets weaker and costs more from the third time on (`StrikeSystem.stale_damage_factor`, `STALE_COST`). Another strike in between makes it fresh. Not on the ground.
- **Defender stamina:** body hits drain it as before.
- **Hit events:** a hit gives the same `&"hit"` / `&"blocked"` CombatEvent as standing strikes, with `strike` = the ground strike id. It sets the defender's `last_hit_*` fields, so the hit reaction animation plays.
- **DamageSystem:** clean hits go through `DamageSystem.on_clean_hit` with a `grounded` flag. While grounded, a knockdown result is turned into `&"rocked"` (nobody falls over on the ground). A KO stays a KO, but it needs a hard hit (`KO_MIN_DAMAGE`): in practice an elbow from mount, or in the clinch the elbow of a striker or wrestler who presses his man against the fence. Punches, up-punches and everything that lands on the cover are too light for it.
- **Referee stoppage on the ground:** a hit counts toward `ground_hurt` if it does at least `GROUND_TKO_DAMAGE` (4), the defender does not cover up, and he is helpless: daze ≥ the knockdown threshold, or (head hits) head health at 0. At 3 such hits, none more than 3 s after the last and without the bottom improving position, the referee stops the fight: `&"tko"`.

**Submissions** (`GrappleData.SUBS`, first one per position, and `MORE_SUBS` by direction; rules, numbers and measurements in [`aufgabegriffe.md`](aufgabegriffe.md)): `&"takedown"` by top in `&"back"` (rear-naked choke), `&"side_control"` (americana) and `&"mount"` (arm triangle), `&"advance"` by the bottom in `&"guard"` (guillotine). `choker()` is the index of the fighter who applies it, `sub` its id. All run like the rear-naked choke below, with their own chance, speed and length of the reach.

**Rear-naked choke** (`&"advance"` or `&"takedown"` by top in `&"back"`):
1. **Sink in:** action `&"choke_sink"` for `0.6 × (1.3 - 0.5 × att(submission_attack))` s (BJJ 0.49 s, wrestler 0.59 s). Roll `0.5 + (att(submission_attack) - opp.att(submission_defense)) * 0.8 + (att(submission_attack) - 0.5) * 0.4`, −0.2 if the bottom held block during the sink.
2. **Failure:** nothing happens. Choke cooldown 3 s.
3. **Success:** the choke is locked (`choke_active`, `choke` = 0.22).
   - `choke` rises by `0.18 × (0.5 + att(submission_attack) × 0.6) × (1.3 - 0.6 × opp stamina / max)` per second, ×0.7 while the bottom holds block, × `StaminaSystem.GRIP` of the top's stamina (0.95 at 25, 0.5 at 0).
   - Each bottom `&"advance"` press (hand fighting) lowers it by `0.042 × (0.4 + att(submission_defense))` × `StaminaSystem.GRIP` of the bottom's stamina and costs the bottom 2.8 stamina.
   - The top loses 2 stamina per second while choking.
   - `choke ≥ 1` → **tap**: `fight_over`, `method = &"submission"`, winner = top.
   - `choke ≤ 0`, or the top's stamina reaches 0 → the choke is broken. Stay in `&"back"`, choke cooldown 4 s, top −10 stamina.

**Points decisions (AIDuel.points_winner):** without a finish, the score is `2 × (head + body) + legs` plus `CONTROL_POINTS` 0.5 per second on top on the ground, weighted by position (guard 0.5, half_guard 0.75, side_control / mount / back 1.0).

**AI ground stamina floor (AIStyles `ground_floor`):** Easy 0, Normal 25, Hard 35 stamina that the AI never spends on top actions, sweeps or up-punches, so it can still fight the hands of a choke. Escapes and get-ups only respect the style's reserve.

**Referee stand-up:** after `STALL_TIME` 15 s on the ground with no landed strike and no position change, both fighters are stood up (state `&"standup"`).

**While in any grapple state** (not `&""`):
- normal strikes (StrikeSystem) and the guard machine are off for both fighters, except the clinch, where the guard still works;
- the movement modifiers are speed 0 and no rotation;
- GrappleSystem writes `movement.x / z / yaw` itself (see Layout).

**When the fight ends** (KO, TKO or submission), the grapple state stays as it is: the loser stays where they are and the winner keeps their pose (a choke is held 0.7 s after the tap, then let go). After 1.5 s the winner stands up via `&"standup"`, which takes `POST_FIGHT_STANDUP_TIME` 1.3 s here (from the back he lets go of the neck first), ends 1.0 m from the loser and celebrates. The loser stays down. The Phase 3 `ko` flag is set for a KO, but not for a submission.

## 4. Layout (where GrappleSystem puts the fighters)

**Anchor.** When a grapple state begins, the anchor (x, z) is the midpoint of the two fighters. Its yaw is the facing of the fighter who ends up on the bottom, or of the `held` fighter in the clinch. The anchor is clamped so it stays at least `ANCHOR_FENCE_MARGIN` 1.1 m inside the cage inradius. `GrappleSystem.cage_inradius` defaults to 4.6.

**Positions are relative to the bottom fighter.**
- Bottom fighter: in every ground state, the hips sit on the anchor and `yaw` = anchor yaw.
- Lying states: `yaw` is the direction from the hips towards the feet. The head is about 0.75 m behind the hips, in the −forward direction.
- Back control: the bottom sits upright on the mat, legs forward, facing `yaw`.
- Top fighter: hip position = anchor + `fwd` × forward + `lat` × left, facing anchor yaw + `yaw_off`.
  - forward = `(sin yaw, 0, cos yaw)`; left = the fighter's local +X = `(cos yaw, 0, -sin yaw)`.

| state | top fwd | top lat | top yaw_off | top body | bottom body |
| --- | --- | --- | --- | --- | --- |
| clinch | 0.6 (opponent) | 0 | PI | standing, close | standing, close |
| takedown | 0.35 | 0 | PI | driving forward onto knees | falling backwards |
| guard | 0.5 | 0 | PI | kneeling upright between the legs, hands on chest/head | on back, legs wrapped around top's waist |
| half_guard | 0.35 | 0.1 | PI | kneeling low, chest down | on back, on one hip, legs around one of top's legs |
| side_control | -0.3 | 0.45 | -PI/2 | chest on bottom's chest, knees by bottom's hips, perpendicular | flat on back, arms framing |
| mount | -0.05 | 0 | PI | sitting on belly, knees on mat either side | flat on back |
| back | -0.3 | 0 | 0 | seated behind, legs hooked in front, arms around neck when choking | seated upright, leaning back into top |
| standup | as previous | | | rising | rising |

In the clinch, the `held` fighter is at the anchor facing anchor yaw, and the `control` fighter is 0.6 m in front, facing them.

**Moving between layouts.** GrappleSystem keeps its own current pose per fighter. Each step it moves that pose toward the target with an exponential approach (`LAYOUT_RATE` 10/s for position and yaw), then writes `movement.x/z/yaw` and sets `vx = vz = 0`. It writes absolute values, so the separation and cage constraint that Game runs before `post_step` have no effect.

The visual root still sits at `movement (x, z)` and turns with `yaw`. For ground states, that root is the **hips** of the lying or seated body, not the feet.

## 5. Animation contract (CombatAnimState additions)

```gdscript
var grapple: StringName = &""          # GrappleSystem.state (same for both fighters)
var grapple_role: StringName = &""     # &"top" / &"bottom" (ground, takedown, standup), &"control" / &"held" (clinch), &"" free
var grapple_time: float = 0.0          # s since this grapple state began
var grapple_prev: StringName = &""     # previous grapple state (blend from it over ~0.3 s)
var grapple_prev_role: StringName = &""  # this fighter's role in grapple_prev (a sweep swaps roles)
var grapple_action: StringName = &""   # this fighter's current timed action, see below
var grapple_action_time: float = 0.0   # s since that action started
var grapple_action_len: float = 0.0    # total duration of that action (s)
var grapple_action_ok: bool = false    # outcome of a position action, known only at its end (false until then)
var standup_len: float = 0.0           # length of the &"standup" state (0 = STANDUP_TIME)
var choke: float = 0.0                 # 0..1 RNC progress (both fighters see it), 0 if none
var tapped: bool = false               # the bottom fighter tapped (fight over by submission)
```

`grapple_action` values:
- Standing: `&"clinch_reach"`, `&"whiff"`, `&"shoot"`, `&"sprawl"`, `&"stuffed"`, `&"break"`, `&"trip"`, `&"legs"`, `&"dive"`.
- Ground: `&"advance"`, `&"escape"`, `&"sweep"`, `&"getup"`, `&"standup"`, `&"choke_sink"`, `&"choking"` (top, while the choke is locked), `&"hand_fight"` (bottom, while choked; restarts on every press).
- Strikes: `&"g_punch"`, `&"g_elbow"`, `&"g_body"`, `&"g_up_punch"`, `&"knee"`, `&"short_punch"`, `&"c_elbow"`. The strike lands at `GrappleData.STRIKES[id].windup`.

A shoot is drawn as one deep step of the lead foot that lands where the shot ends, with the rear
foot trailing (`FighterAnimator`, see ARCHITECTURE.md). A blocked or held transition simply ends:
the pose swings back into the position it started from. Known limit: every technique is animated
to one side only, whichever side the arrow shows.

Ground strikes (`GrapplePoses`) are built from the body, not only from the arm: a wind-up that
coils trunk and shoulder, then a drive that puts the glove, elbow or knee on the surface of the
partner's body as it is drawn (`_strike_at`, `_elbow_on`), for every position.
`tests/test_anim_grapple_look.gd` measures 51 strike variants at the impact, and that a resting
head lies on the mat.

The existing fields keep working:
- the hit reaction (`hit_zone`, `hit_age`, …) also fires for ground strikes;
- `block` is the cover-up weight on the ground;
- `rocked` and `ko` work as before.

`down_state` is `&""` in every grapple state.

## 6. Events (CombatEvent.type additions)

`attacker` is the fighter who acted. `strike` carries extra info:

| type | strike field |
| --- | --- |
| `&"clinch"` | `&""` |
| `&"clinch_break"` | `&""` (referee break: attacker = -1) |
| `&"takedown"` | the landing state |
| `&"sprawl"` | `&""` (attacker = shooter) |
| `&"stuffed"` | `&""` |
| `&"denied"` | the blocked transition (attacker = the blocker; `counter` = timed block) |
| `&"held"` | the transition that failed, or `&"submission"` for a missed reach (attacker = the fighter who held it) |
| `&"position"` | the new state (advance or escape) |
| `&"sweep"` | the new state |
| `&"standup"` | `&""` (referee: attacker = -1) |
| `&"choke"` | the submission: `&"rnc"`, `&"americana"`, `&"arm_triangle"`, `&"guillotine"`, `&"armbar"`, `&"triangle"`, `&"ankle_lock"` (locked) |
| `&"neck"` | `&"guillotine"`: the shooter's head is caught, both go down (attacker = the one who was shot at) |
| `&"choke_escape"` | the submission (attacker = the defender who escaped) |
| `&"submission"` | the submission (fight over) |

Strikes give `&"hit"` and `&"blocked"` as before, then `&"rocked"`, `&"ko"` or `&"tko"`.

## 7. APIs

```gdscript
class_name GrappleData      # const tables + static func map_strike(state, role, strike_id) -> StringName
class_name GrappleSystem extends RefCounted   # owned by CombatSystem as `combat.grapple`
#   state, top, anchor_x, anchor_z, anchor_yaw, state_time, prev_state, choke, choke_active
#   cage_inradius := 4.6
#   reset(seed: int) ; pre_step(dt, a, b) (called from CombatSystem.pre_step before the strike machines)
#   post_step(dt, a, b) (called from CombatSystem.post_step: resolves actions, writes layout)
#   active() -> bool  (state != &"")   ; role_of(i: int) -> StringName ; on_ground() -> bool
#   action_of(i) -> StringName ; action_time_of(i) -> float ; action_len_of(i) -> float
#   position duel: dir_of(i) / deny_of(i) -> StringName, counter_of(i) / recover_of(i) -> s left,
#   static transition_time(id, attributes, stamina) (at full pace), *_chance(...) for every transition
#   tests and tools: debug_enter(state, top, a, b), force_roll (fixed roll), last_chance
#   the same values per fighter for AI and HUD: FighterCombatState.g_dir, g_open (it can be blocked
#   now), g_deny, g_counter, g_recover
CombatSystem.reset(a, b, seed := 0)   # also resets grapple with that seed
CombatSystem.method: &"ko" / &"tko" / &"submission"
DamageSystem.on_clean_hit(..., grounded := false)
FighterCombatState.get_anim_state(out, alpha) — fills the Phase 5 fields. The grapple values are
#   pair-level, so CombatSystem.post_step copies them into per-fighter fields of FighterCombatState
#   (g_state, g_role, g_time, ... with prev_ copies for interpolation)
```

**HUD** (`Hud`):
- `update_grapple(state: StringName, top_corner: StringName, choke: float, sub_name := "Choke", by_top := true)` is called every frame.
  - `top_corner` is `&"red"` or `&"blue"`, or `&""` when free.
  - It shows a position label under the VS badge, e.g. "MOUNT · RED ON TOP" or "CLINCH", and a choke meter while choke > 0.
- `update_ground_duel(...)` feeds `GroundDuelView` (`scripts/ui/ground_duel_view.gd`): an arrow per running transition that fills up along its lane, a shield where a direction is being blocked, a gold ring while a counter is open. `GrappleHints` writes the matching prompts (`block_*`, `counter`, `counter_guard`).
- `show_combat_event` handles the new strike ids and event types: the hit labels use short names (G&P, ELBOW, KNEE, …).
- The help lists the E / F / G keys.

`FightBanner.show_result` accepts method `&"submission"` and shows "SUBMISSION" with the name of the hold (`GrappleData.sub_name`).

**AI** (`AIController`): it writes `commands.grapple` like a player. Section 8 describes its behaviour.

## 8. AI behaviour per style

- **Wrestler.** Shoots often from 1.2–1.5 m, mainly behind a jab or after being hit. On top: advances when it can, and mixes g_punch and g_elbow ground and pound. Prefers mount. It also takes the back and chokes, but is a weaker finisher than BJJ.
- **BJJ.** Clinches and trips, or shoots less often. Pulls for the ground. Climbs the ladder to the back and chokes. On the bottom: sweeps from guard often.
- **Striker.** Sprawls on a seen shoot (chance by level) and breaks the clinch fast. Gets up or escapes at once when on the bottom. Never shoots, except as a follow-up on a downed opponent at Hard.
- **All styles.**
  - Position duel (`AIStyles.LEVELS`, Easy / Normal / Hard): blocks a transition it sees with chance 0.12 / 0.35 / 0.5 (scaled per style, ×0.6 when hurt), takes the wrong direction in 0.25 / 0.15 / 0.05 of the cases, presses a follow-up with 0 / 0.15 / 0.5 and works at a pace of 0.65 / 0.9 / 1.0. `ground_iq` decides how often it uses a counter window, goes when the opponent is off balance and picks the side that is not blocked.
  - Choke defence presses: Easy 3, Normal 5, Hard 7 per second. Holds block while choked.
  - Covers up on the bottom when hurt.
  - Uses `&"advance"` on a downed opponent when the style likes the ground.
  - Sprawl reaction uses the same perception delay as blocking.
