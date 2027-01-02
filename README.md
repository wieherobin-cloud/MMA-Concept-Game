# MMA Concept Game

A 3D MMA fighting game, built in phases. The game is a native desktop application made with
**Godot 4.8** in [`godot/`](godot/). The original browser version (Three.js, TypeScript) in the
repository root is kept as a reference; new phases are built in Godot.

## Native game (Godot)

Needs Godot 4.8 (standard build, no .NET). Run these from the repository root; `godot` stands
for the path of the Godot executable (on Windows, use the `_console.exe` to see the output).

```bash
godot --headless --path godot --import                                    # once after cloning
godot --path godot                                                        # play (starts on the title menu)
godot --path godot -- --nomenu                                            # play, straight into a fight without menus
godot --headless --path godot --script res://tests/test_runner.gd         # unit tests
godot --headless --path godot -- --smoke                                  # plays the whole game through key events
godot --path godot -- --benchmark                                         # FPS per preset, writes godot/build/
godot --path godot -- --demo                                              # AI vs AI (also F2 / Share in the game)
godot --path godot -- --round-seconds=20                                  # short rounds, to see breaks and the decision quickly (--rounds=5: five of them)
godot --path godot -- --nomenu --hitboxes                                 # shows the hurt volumes (F4 toggles them in the game)
godot --path godot -- --nomenu --no-body-collision                        # raw animation without the body collision correction
godot --headless --path godot --script res://tests/ai_league.gd -- fights=N   # AI-vs-AI balance report (N fights per pairing)
godot --headless --path godot --script res://tests/ko_report.gd -- fights=N   # what ends the fights (KO, TKO, submission), and by which strike
godot --headless --path godot --script res://tests/rounds_report.gd -- rounds=5  # stamina, damage and judges round by round
godot --headless --path godot --script res://tests/stamina_report.gd -- fights=N   # what an empty tank costs: hammering against pacing, AI against AI
godot --headless --path godot --script res://scripts/audio/render_audio.gd    # writes every synthesized sound to godot/build/audio/*.wav
```

On Windows the binary is `Godot_v4.8-stable_win64_console.exe`; run from inside `godot/`, use
`--path .` instead of `--path godot`. `--smoke`, `--benchmark` and `--demo` skip the menus, like
`--nomenu`.

GitHub runs the unit tests, the `--smoke` run and the browser version's tests by itself for every
pull request and every change of `main` ([`tests.yml`](.github/workflows/tests.yml)).

The game starts on the title screen over an AI-vs-AI demo fight (see Phase 6 below). In a fight,
F1 (or the touchpad) shows or hides the help, and F2 (or Share) switches AI vs AI on or off. The
in-fight settings bar still chooses your fighter, the opponent and the AI difficulty. "Arrows /
numpad control opponent" switches the AI off so the opponent can be driven by hand (keyboard or
a second pad).

### Controls (Godot)

Keyboard keys are bound by physical position (`InputSetup`), so they are the same on QWERTY,
QWERTZ and AZERTY.

| Action | Player (red) | Opponent (blue, debug / Player 2) |
| --- | --- | --- |
| Move (relative to the screen) | W A S D | Arrow keys |
| Fast movement | hold Shift | hold Right Ctrl |
| Jab / cross | J / K | Numpad 1 / 2 |
| Lead hook / rear hook | U / I | Numpad 4 / 5 |
| Uppercut | O | Numpad 6 |
| Leg kick / body kick / head kick | N / M / L | Numpad 7 / 8 / 9 |
| Elbow / superman punch | H / P | hold Right Ctrl + Numpad 1 / 2 |
| Front kick / spinning kick | B / , | hold Right Ctrl + Numpad 7 / 8 |
| Block | hold Space | hold Numpad 0 |
| Punches to the body | hold Q | hold Numpad . |
| Head movement (alone: slip; towards the opponent: duck; away: lean back) | C (+ direction) | Numpad + (+ direction) |
| Clinch (tie up / break / stand up / get up) | E | Numpad / |
| Takedown (shoot / sprawl / trip / sweep) | F | Numpad * |
| Advance (position, escape, choke, fight the hands, dive on a downed opponent); on the ground with a direction: to that side | G (+ A / D) | Numpad - (+ ← / →) |
| Block a change of position on the ground (block alone: cover up) | hold Space + W A S D in its direction | hold Numpad 0 + arrow key |

| Key | Global action |
| --- | --- |
| Esc | Pause menu (when the menus are on) |
| R | Reset / rematch |
| Enter | Start the next round (in the break) |
| F1 | Help overlay |
| F2 | AI vs AI on / off |
| F3 or ` | Performance panel |

**PS4 / DualShock 4 pad** ([`pad_input.gd`](godot/scripts/core/pad_input.gd)). Pad 1 drives red,
pad 2 drives blue when blue is set to manual. The pad adds to the keyboard: the stick wins when
it is pushed, buttons are combined with the keys.

| Action | Pad |
| --- | --- |
| Move / fast movement | left stick / hold R1 |
| Jab / cross | □ / △ |
| Leg kick / body kick | ✕ / ○ |
| Lead hook / rear hook / uppercut / head kick | hold L1 + □ / △ / ✕ / ○ |
| Elbow / superman punch / front kick / spinning kick | hold R1 + □ / △ / ✕ / ○ |
| Block | hold R2 |
| Punches to the body | hold L2 |
| Clinch | flick the right stick up |
| Takedown / sprawl | flick the right stick down |
| Advance / escape to that side, fight the hands (grappling) | flick the right stick left or right; rolled on to the other side: two in a row |
| On the ground: get up or stand up / sweep | flick the right stick up / down |
| On the ground: block a change of position (R2 alone: cover up) | hold R2 + right stick in its direction |
| Head movement, standing (towards the opponent: duck; away: lean back) | flick the right stick left or right |
| Head movement in any direction, slips included | hold R2 + flick the right stick |
| Pause menu (rematch when the menus are off) | Options |
| Start the next round (in the break) | ✕ |
| AI vs AI on / off | Share |
| Help overlay | Touchpad click |

A flick fires once when the right stick passes 70 % and re-arms below 40 %. Hits and slams
rumble the pad of the fighter who is hit (and lightly the hitter's). In the menus the D-pad or
left stick moves, ✕ confirms and ○ goes back.

It covers Phases 1 to 6, plus parts of Phase 7 (audio, camera, animation). Phases 1 and 2 use the same rules and numbers as the browser version:
- **Simulation:** fixed 60 Hz GDScript logic, independent of rendering, which interpolates between steps.
- **Fighters:** rigged CC0 character model with a skin shader, hair and open-finger gloves. Strikes, guard, footwork and hit reactions are procedural, and the fist or ankle meets the simulated hit path within 1 cm.
- **Arena:** cage with a near side that fades out in front of the fighters, two-tier stands, up to 10,000 instanced spectators who react to hard hits, LED boards, volumetric light.
- **Quality presets:** Low, Medium, High (default) and Ultra. The choice is saved.
- **Camera:** as in the browser version, but closer: standing fighters fill a good half of the picture height, and the near cage fades out in front of them.
- **Corner colours:** the red corner always wears red shorts, the blue corner blue ones; cut, stripes and lettering stay each fighter's own. When both corners pick the same fighter, the blue one gets a second outfit, another hair colour and the name "Blue Viper" ("Blue Anvil", "Blue Octopus").

**Phase 3 – damage, hurt states, knockdowns, KO** (Godot only; rules and numbers in
[`damage_system.gd`](godot/scripts/combat/damage_system.gd)):
- **Head:** clean head shots build up short-term "daze". Heavy shots count for much more than jabs, and counters for more again. Daze recovers 1.5 s after the last real shot. How much a fighter takes depends on their head defence, remaining head health and earlier knockdowns.
  - Rocked: slower strikes, slower movement, and a visible wobble.
  - Knockdown: the fighter falls backwards.
  - KO: one hard, clean shot (at least 7 damage: a cross, hook, uppercut, elbow or kick). It needs enough force for what the opponent can still take. Force, how squarely it lands and a counter add to it; lost head health, low stamina, daze and earlier knockdowns lower what he can take. Jabs, short ground punches and hits on the guard do not knock out.
  - Head health at 0 is not the end by itself: the fighter is rocked once, and the next hard clean shot finishes him.
- **Body:** a hurting body shot doubles the fighter over for 0.9 s, with no strikes and no guard. It cannot repeat within 2.5 s, so there is no stun-lock. A clean body hit that does not double the fighter over can still knock the wind out of them: a short stun of 0.4–0.6 s with no strikes, no guard and half movement speed. Kicks, counters, heavy hits, low body defence and fatigue make it more likely. Some liver shots double the fighter over instead. The roll is deterministic, and there is no new stun for 3 s afterwards. Body damage lowers maximum stamina, and body health at 0 means a knockdown.
- **Legs:** leg damage slows movement and causes a visible limp. A leg at 0 gives way.
- **On the ground:** the strike keys go on against a fighter who falls or lies there: the attacker steps in, bends down as far as the way he lies asks for (astride him on his back, over the head of one on hands and knees) and throws straights, hooks, hammerfists, a dropping elbow or kicks to the ribs. The superman punch key dives in with a punch, G dives on top without one. The one on the mat covers up with block or, on his back, kicks up. Standing strikes still never hit him, and no kick goes to the head of a downed fighter. Details: [`nachsetzen.md`](godot/docs/nachsetzen.md). They get up after 1.6–3.5 s, unsteady but no longer rocked, and cannot be knocked down again for 2.5 s.
- **Marks:** the skin shows where a fighter was hit: redness that fades, and after repeated hits bruises and a swollen face. Blocked strikes redden the forearms, and both sweat more as the fight goes on. Only a display, it changes nothing in the fight. No blood.
- **End of the fight:** the third knockdown is a TKO. The referee also stops a fighter who no longer defends himself: 8 clean head shots in a row with head health at 0 and without any answer, or 3 solid ones on the ground while dazed or at 0 and not covering up. A KO or TKO ends the fight with slow motion, a result panel showing method, finishing strike and time, and the winner celebrating. R starts a rematch.
- **Animation:** procedural, on the same rig: wobble, doubled over, limp, falls backwards and forwards, lying, getting up, a limp KO fall and the celebration. No bone goes more than 1.3 cm below the mat (toe and thumb tips), and getting up ends exactly in the fighting stance.

**Stamina** (rules and numbers in [`stamina_system.gd`](godot/scripts/combat/stamina_system.gd), the same for the player and the AI): under 50 there is a little less power; under 25 strikes, feet and recovery get slower, combinations stop flowing and the guard sinks; under 10 strikes, leaps, takedowns and chokes are clearly weaker and the sprint fades. Every action still works at 0. Light strikes (under 7 damage) cannot push the opponent below 25. Measurements: [`docs/ausdauer_auswertung.md`](godot/docs/ausdauer_auswertung.md) (German).

How fights end is measured by `tests/ko_report.gd`; the numbers and the balance assumptions are in [`docs/ko_auswertung.md`](godot/docs/ko_auswertung.md) (German).

Tests: 72 unit tests, and 23 checks in the `--smoke` run, which plays a knockdown, getting up, a KO and a rematch through key presses. The knockout rules have 21 more in `tests/test_knockout.gd`.
Without an opponent AI, the damage numbers are only checked against an opponent that does not fight back. In that check, a 1-2-hook-hook combination knocks the opponent down after 2.3 s, and repeated combinations end the fight in 10–20 s. Real balancing comes with the AI in Phase 4.

**Phase 4 – AI opponent** ([`ai_controller.gd`](godot/scripts/ai/ai_controller.gd), data in [`ai_styles.gd`](godot/scripts/ai/ai_styles.gd)):
- **Same input as a player:** the AI writes the same commands as a player's keys (movement, strikes, guard), so it follows every combat rule.
- **Perception:** it sees what the opponent does late (0.45 / 0.26 / 0.16 s on Easy / Normal / Hard) and misjudges distance by up to 22 / 12 / 4 cm.
- **Attack:** it keeps its distance, steps in and throws combinations weighted by its style, then steps back out. It goes for the finish when the opponent is rocked or doubled over.
- **Situation and memory** ([`ai_mind.gd`](godot/scripts/ai/ai_mind.gd), measured in [`ki_ideen.md`](godot/docs/ki_ideen.md)): it favours combinations that fit the moment (fence, guard, hurt leg or body, tiredness, lead), throws more of what landed, avoids repeating itself and expects strikes the opponent keeps using. The memory fades and lasts over the round breaks.
- **Defence:** it blocks strikes it sees coming or steps out of them, and steps out of leg kicks, which cannot be blocked. It counters blocked or missed strikes, backs off and covers up when hurt, keeps a stamina reserve and steers away from the fence.
- **Styles:**
  - Striker: outside at 1.8 m, circles, jab-cross combinations, leg and head kicks.
  - Wrestler: walks the opponent down behind a high guard, with hooks and uppercuts.
  - BJJ: patient at 1.5 m, jabs, leg kicks and body kicks.
- **Difficulty:** Easy, Normal and Hard also differ in block and counter chance, how often it attacks, combination length and how readily it goes for the finish.
- **Beginner friendly Easy:** no takedown in the first 12 s, every shoot is announced about a second ahead, and the opponent lets go again after about 7 s on the ground. Normal waits 5 s before its first takedown.
- **Hints:** in a grapple, and when a takedown is coming, the useful buttons are shown at the bottom of the screen, for the device you used last (keyboard or pad).
- **Determinism:** all randomness comes from a seeded generator, so the same seed gives the same fight.

AI-vs-AI results (`tests/ai_league.gd`, 30 fights per pairing, at most 180 s, a fight without a finish goes to the fighter with more health left):
- **Difficulty** (averaged over both corners; striker / wrestler / BJJ): Hard beats Normal in 72 / 92 / 55 % of fights, Normal beats Easy in 85 / 85 / 48 %, and Hard beats Easy in 95 / 97 / 72 %. The BJJ levels are still too close together.
- **Pace:** striker against wrestler takes about 105 s and almost always ends inside the limit. BJJ fights take about 125–165 s, and many go to points.
- **Fairness:** over 100 fights of identical fighters, red won 47 % and 54 %, so neither corner has an advantage.
- **Archetypes:** in pure stand-up the striker wins clearly (about 95 % against wrestler and BJJ), and BJJ beats the wrestler. The wrestler's and BJJ fighter's strengths are wrestling and grappling, which came with Phase 5; the matchups have to be measured and balanced again.

Phase 4 also fixed a combat rule that favoured the red corner. When both fighters' strikes connected in the same step, red was resolved first and could cut off blue's strike. Now both land (a trade), and the resolve order alternates every step for knockdowns.

Tests: 81 unit tests, and 28 checks in the `--smoke` run (choosing fighter and difficulty, the AI attacking, AI vs AI).

**Phase 5 – grappling** (contract and every rule in [`docs/phase5_grappling.md`](godot/docs/phase5_grappling.md), numbers in [`grapple_data.gd`](godot/scripts/combat/grapple_data.gd), logic in [`grapple_system.gd`](godot/scripts/combat/grapple_system.gd)):
- **Three buttons:** clinch (E / right stick up), takedown (F / right stick down) and advance (G / right stick left or right). What they do depends on the situation, see the controls table.
- **Clinch:** tie up from close range, knees to the body, elbows and short punches to the head, break free, or trip the opponent to the ground. Hold a direction to push the opponent to the fence and pin him there: harder strikes for the one who presses, and the takedown button drops to a knee and pulls both legs away (the pinned fighter blocks the shown direction or hits down). The pinned fighter turns out with G (right stick left / right). The referee separates an idle clinch after 12 s. Details: [`clinch_kaefig.md`](godot/docs/clinch_kaefig.md).
- **Takedowns:** shoot from up to 1.5 m. The shooter can be hit during the shoot (a counter), and the defender can sprawl. The chance depends on wrestling against takedown defence, hurt state and stamina. A failed shot leaves the shooter stuffed and tired. G on a knocked-down opponent dives on top into side control, from behind one on hands and knees onto his back; the superman punch key dives with a punch.
- **Ground positions:** a ladder for the top fighter, guard → half guard → side control → mount → back, and on the back the rear-naked choke. The bottom fighter escapes one rung down, sweeps from guard or half guard (roles swap), or gets up from guard. The top fighter can stand up and leave.
- **Position duel:** every change of position takes about a second and goes in a direction both can see: passes and escapes left or right, sweeps down, get-ups up. The other fighter blocks it by holding block and the same direction. Caught in time (after the move began), the block throws the mover off balance and opens a short counter window: the blocker's own move is then free, faster and harder to hold. Blocking the wrong side or striking at that moment makes it easier for the mover. An unblocked move is decided by skill, a press during the own move follows up at once, and tired fighters are slower.
- **Ground strikes:** ground and pound, elbows and body shots from the top, up-punches from guard. Damage depends on the position (guard ×0.5 up to mount ×1.05). The bottom fighter can cover up, but not while he blocks a direction. Nobody is knocked down on the ground; three clean, solid shots on a dazed fighter who does not cover up end in a TKO stoppage, and a hard elbow from mount can knock out a worn fighter.
- **Submissions:** rear-naked choke from the back, americana from side control, arm triangle from mount (all F / right stick down) and the guillotine from the bottom of the closed guard (G / right stick left), armbar from mount (F + D), triangle from the bottom of the guard (G + D / right stick right), ankle lock from the top of the guard (F) and the standing guillotine against a shot (G). Details: [`aufgabegriffe.md`](godot/docs/aufgabegriffe.md). The hold must first sink in, then a meter fills. The defender slows it by holding block and fights the hands by pressing advance; the hold breaks when the meter empties or the attacker runs out of stamina. A full meter is a tap (method "submission").
- **Referee:** after 15 s on the ground without a landed strike or position change, both fighters are stood up.
- **AI:** writes the same grapple commands as a player ([`ai_controller.gd`](godot/scripts/ai/ai_controller.gd), per-style tables in [`ai_styles.gd`](godot/scripts/ai/ai_styles.gd)). The wrestler shoots often and likes mount and ground and pound; the BJJ fighter clinches, trips and climbs to the back for the choke; the striker sprawls, breaks the clinch and gets up fast. Sprawl chance, blocking a change of position (12 / 45 / 80 %), follow-ups, choke defence (3 / 5 / 7 presses per second) and speed depend on the difficulty.
- **HUD and camera:** a position label under the VS badge ("MOUNT · RED ON TOP"), a choke meter, arrows for every change of position with a shield where it is being blocked and a gold ring for an open counter, and camera shots per grapple state (see Phase 7).
- **After a finish on the ground** the winner holds the choke for a moment after the tap, lets go, stands up beside the loser and celebrates; the loser stays down.

The AI-vs-AI numbers in the Phase 4 section were measured before grappling existed; the
archetype matchups need a new `ai_league.gd` run.

**Phase 6 – menus** ([`scripts/ui/menu/`](godot/scripts/ui/menu/)):
- **Title** over a live AI-vs-AI demo: Fight, AI vs AI, Settings, Controls, Quit.
- **Fighter select:** a fighter per corner with an attribute chart, the blue corner's control (AI Easy, Normal or Hard, or Player 2) and the rounds (3 or 5 of them, 3 or 5 minutes each, remembered).
- **Settings:** graphics quality (saved by `GameSettings`), window mode, vsync and master volume (saved in `user://menu_settings.cfg`).
- **Controls:** keyboard for both players, the PS4 pad and the global keys.
- **Pause** (Esc / Options during a fight): resume, rematch, fighter select, settings, controls, main menu. The fight is paused while it is open.
- **Results** a few seconds after the finish: winner, method, finishing move, round and time (after a decision the three judges' scores), and per-fighter stats (thrown, landed, blocked, takedowns, knockdowns, submission attempts, control time), then rematch or main menu.
- Every screen works with mouse, keyboard or pad alone. `scenes/menu_preview.tscn` shows each screen over the arena (`-- --screen=<name>`, or `-- --shots` to save them to `godot/build/screens/`).

**Rounds, clock and judges** (rules in [`fight_manager.gd`](godot/scripts/combat/fight_manager.gd) and [`scorecard.gd`](godot/scripts/combat/scorecard.gd)):
- **Fight:** three rounds of three minutes with a minute's break. The round length can be set to five minutes in the fighter select. Round and clock stand between the two health plates, and the clock turns red for the last ten seconds.
- **Bell:** it ends whatever is running without a cut. A strike that is landing still counts, one that has not come out yet is broken off (also at a fighter on the mat), a choke is let go, the fighters come apart or get up, and a fighter who is down gets up in peace ("Saved by the bell"). Then both take their hands down and stroll off to their corners; after the last bell they stand and wait for the verdict, hands on their hips.
- **Break:** a panel shows the round's score, what each fighter did in it, and the condition of both. Half of the missing stamina comes back (more or less, depending on recovery); daze wears off, damage and knockdowns stay. Enter or ✕ starts the next round early, with the same recovery.
- **Judges:** three of them score every round 10-9 by effective striking (the damage of clean hits, not their number), effective grappling (takedowns, but not following a downed opponent to the mat, better positions, reversals, time on top while working), knockdowns and submission attempts. A one-sided round with real damage is 10-8. The judges weigh striking and grappling a little differently, so close fights can end in a split decision or a draw.
- **End of the fight:** KO, TKO, submission, or after the last round the decision. Five rounds instead of three can be chosen in the fighter select, too.
- **AI against AI** (108 fights over three rounds): on Easy about a third goes to the judges. On Normal and Hard every fight ended before, most of them in round 1; the pace of the damage is part of the open balance work. Over five rounds see [`fuenf_runden.md`](godot/docs/fuenf_runden.md) (German).
- `tools/qa/qa_rounds.tscn` takes pictures of all of it (`--fixed-fps 60 ... -- --qa=flow`, options in the file).
- **Pace of the damage, newer than the numbers above:** the head wears down more slowly now. About a quarter of the AI fights over three rounds go to the judges on Normal and Hard, 60 % on Easy. Numbers: [`kampfdauer.md`](godot/docs/kampfdauer.md) (German).

Tests: [`test_rounds.gd`](godot/tests/test_rounds.gd) (clock, bell, break, a whole fight to the decision), [`test_scorecard.gd`](godot/tests/test_scorecard.gd) (judges), [`test_hud_rounds.gd`](godot/tests/test_hud_rounds.gd) (display) and [`test_at_ease.gd`](godot/tests/test_at_ease.gd) (the walk to the corner and the stand after the last bell).

**Phase 7 – in progress:**
- **Audio** ([`scripts/audio/`](godot/scripts/audio/)): every sound is synthesized in code at startup, on a background thread, with a fixed seed: layered punch and kick impacts, whooshes on misses, falls and slams, grappling foley, breaths, the ring bell and a crowd (calm and hyped beds crossfaded by excitement, plus roars and "ooh"s). Impacts play in 3D from a fixed voice pool. Buses: Master (compressor and limiter), SFX (light reverb) and Crowd. Synthesized grunts are off by default. `render_audio.gd` writes every sound and a 17 s demo mix to `godot/build/audio/`. No sample files are shipped; possible CC0 sources are listed (not downloaded) in [`assets/audio/CC0_SOURCES.md`](godot/assets/audio/CC0_SOURCES.md).
- **Camera** ([`camera_controller.gd`](godot/scripts/world/camera_controller.gd)): every shot parameter is a critically damped spring, so there are no cuts. Grappling has its own shots (tighter clinch, low 3/4 shot from the bottom fighter's head side on the ground, front 3/4 shot for back control and the choke). A finish (KO, TKO, submission) gets a slow push-in and orbit that runs in real time through the slow motion; after a submission the shot opens up again as the winner gets to his feet. The movement controls' screen basis is frozen while the fighters are on the ground and during the finish, then blends back, so stick and WASD directions never flip. The camera never enters the fence.
- **Animation** (layer stack in [`godot/ARCHITECTURE.md`](godot/ARCHITECTURE.md), under Characters):
  - **Grappling:** clinch, takedowns, ground positions, ground strikes and the choke are procedural key poses on the same rig ([`grapple_poses.gd`](godot/scripts/animation/grapple_poses.gd)). The clinch at the fence, the turn off it, the fight for the grip and the elbow are in [`clinch_poses.gd`](godot/scripts/animation/clinch_poses.gd): the hands hold the partner's body as it was drawn last, so they stay on him while both move. A takedown ends in the ground position the simulation chose. The partner reacts to the other fighter's action: a sprawl flattens the shooter, and bridges or hip bumps lift the top fighter. Ground strikes wind up and drive from the trunk and stop on the drawn body of the opponent.
  - **Footwork:** MMA step-drag with real steps, 4 per second at a slow walk up to 8 at a run and 0.4–0.8 m long. The foot on the side of travel steps first, heel off the mat behind him and toes up before it lands, and the other closes the stance after it. Hips, shoulders and guard ride over the steps, he leans into a start and stops with one or two steps. Planted feet do not slide, whatever moves the body (walking, being pushed, a broken clinch), and in punches they turn on the ball of the foot. A takedown shot is one deep step with the rear foot trailing. [`test_footwork.gd`](godot/tests/test_footwork.gd) measures all of it.
  - **Hit reactions** ([`hit_reactions.gd`](godot/scripts/animation/hit_reactions.gd)) are strike-specific:
    - straight shots snap the head back, hooks turn it away, uppercuts lift the chin;
    - body shots fold the fighter, with delayed pain on body kicks and liver shots;
    - leg kicks buckle the knee or sweep the foot;
    - blocked shots drive the arms back;
    - a doubled-over posture for body hurt and a sunk posture for the body-shot stun.
  - **KO falls:** the limbs and head follow the fall on springs, with lag, a bounce on the mat, then rest. The result is the same at any frame rate.
- **Body collision** ([`body_collision.gd`](godot/scripts/animation/body_collision.gd), render only):
  - Each fighter is a set of 17 capsules fitted to the character mesh.
  - Every frame it removes gloves and elbows inside the own head or torso, legs through each other, and parts of one fighter inside the other.
  - In the clinch, on the ground and in the choke the heads no longer pass through each other.
  - Corrections are rate-limited and guarded against elbow flips, so nothing pops.
  - Switch it off with `--no-body-collision` to compare.
- **Hit volumes:** the damage volumes follow the drawn body through key poses baked from the animation ([`hurt_proxy.gd`](godot/scripts/combat/hurt_proxy.gd), bank in `scripts/combat/data/hurt_poses.res`). They are read from simulation state only, so fights stay deterministic. Re-bake with `tools/hitbox/hurt_bake.gd` after animation changes. F4 or `--hitboxes` shows them.
- **Animation and QA tools:**
  - [`anim_loops.gd`](godot/scripts/animation/anim_loops.gd) films scripted fights through the real simulation for before/after comparisons, with frames and contact sheets in `godot/build/loops/`:
    `res://scenes/character_preview.tscn -- --loops --seq=<footwork|combo|kicks|hits|knockdown|ko|grapple|legs|bodydown|react_head|react_body|react_misc|facedown|sidecurl> [--cam=side]`
    `--cam=side` is a low camera from the other side, for reviewing falls.
  - `tools/qa/qa_fight.tscn -- --demo` films a whole AI fight (broadcast shots, side-on close-up bursts and a state log) into `godot/build/qa/fight/`.
  - `tools/body/bc_dbg.gd` dumps the worst body contacts of a grapple layout, technique or strike.
  - `tools/hitbox/hurt_close_range.gd` tabulates punch outcomes at 0.6–1.0 m.
  - `tools/perf/perf_bench.gd -- --only=layers` measures the cost per frame of the sim, hit volumes, animation, hit reactions and body collision.
  - The working rules for animation work are in [`docs/animation_specialist.md`](godot/docs/animation_specialist.md).
- **Motion clips:** the CC0 Quaternius "Universal Animation Library 1" is in `assets/animations/ual1/` (inventory in [`docs/ual1_clips.md`](godot/docs/ual1_clips.md)).
  - [`ual_clip_sampler.gd`](godot/scripts/animation/ual_clip_sampler.gd) plays its clips on the fighter skeleton.
  - `scenes/clip_viewer.tscn` shows a clip next to the current procedural animation.
  - The plan for mixing clips with the procedural layers is in [`docs/ual1_hybrid_plan.md`](godot/docs/ual1_hybrid_plan.md).
  - The game uses one clip: Death01 as the backward KO fall. The other clip layers (hit detail, UAL2 get-up and stagger) are off.

Tests: the unit tests cover grappling, the grapple AI, the pad mapping, the camera, audio, the menus and the clip sampler as well, and the `--smoke` run adds takedown, advancing to the back, the choke and submission, and the clinch.

Measured with `--benchmark` (from Phase 4 on, two Normal AIs fighting, so the camera moves more than in earlier measurements): 1920×1080, AMD Radeon RX 7700 XT, vsync off, 6 s per preset. No lower-end GPU has been measured yet.

| Preset | Average FPS | 1% low | p99 frame | Draw calls | Video memory |
| --- | --- | --- | --- | --- | --- |
| Low | 597 | 263 | 3.3 ms | 244 | 288 MB |
| Medium | 326 | 201 | 4.5 ms | 247 | 466 MB |
| High | 201 | 136 | 6.7 ms | 272 | 602 MB |
| Ultra | 115 | 78 | 12.0 ms | 268 | 1251 MB |

Conventions and module interfaces are in [`godot/ARCHITECTURE.md`](godot/ARCHITECTURE.md). All
third-party assets are CC0 and listed in [`godot/assets/CREDITS.md`](godot/assets/CREDITS.md).

Known limits: all fighters share one body shape, only height, colours and hair differ. There is no
exported `.exe` yet.

## Browser version (reference)

```bash
npm install
npm run dev          # dev server at http://localhost:5173
npm run build        # type-check and production build into dist/
npm run preview      # serve the build at http://localhost:4173
npm test             # unit tests (vitest)
npm run build && npm run test:e2e       # headless software-WebGL Phase 1 + 2 tests, write test-results/
npm run build && npm run test:e2e:gpu   # same tests on the real GPU in a visible Edge window, write test-results/gpu*/
```

The e2e script uses Playwright, which is a dev dependency.
- The default `test:e2e` needs Playwright's headless shell (`npx playwright install chromium-headless-shell`). To use an installed browser instead, set `MMA_E2E_CHANNEL=msedge`.
- `test:e2e:gpu` uses Edge by default, with D3D11 ANGLE and vsync on. `MMA_E2E_CHANNEL` changes the browser, and `MMA_E2E_UNCAPPED=1` turns vsync off.

Add `?debug` to the URL to expose `window.__mma` (the `Game` instance) in a production build.

### Controls

| Key | Action |
| --- | --- |
| W A S D | Move, relative to the screen |
| Shift | Fast movement |
| J / K | Jab / cross |
| U / I | Lead hook / rear hook |
| O | Uppercut |
| N / M / L | Leg kick / body kick / head kick (rear leg) |
| Hold Q | Punches go to the body (jab, cross, hooks) |
| Hold Space | Block |
| Arrow keys | Move the opponent (debug only, until the AI arrives in Phase 4) |
| Numpad 1 2 4 5 6 / 7 8 9 / 0 / . | Opponent punches / kicks / block / body level (debug) |
| R | Reset the fight (positions, health, stamina) |
| F3 or ` | Show or hide the performance panel |

The settings bar has an "Opponent auto-block" checkbox for testing blocks.

## Phase status

Phases 1 and 2 are done in both versions, Phases 3 to 6 only in the Godot version, and Phase 7 is in progress there. The details below describe the browser version.

| Phase | Scope | Status |
| --- | --- | --- |
| 1 | Project setup, optimised arena, two fighter models, movement, camera, performance monitoring | **Done and tested** |
| 2 | Striking, hit detection, blocking, health, stamina | **Done and tested** |
| 3 | Damage, hurt states, knockdowns, knockouts | **Done and tested** (Godot only) |
| 4 | AI, three archetypes, difficulty levels | **Done and tested** (Godot only) |
| 5 | Clinch, takedowns, ground positions, ground strikes, rear-naked choke | **Done**, with unit and smoke tests (Godot only) |
| 6 | Menus, fighter select, settings, results, restart | **Done**, with unit and smoke tests (Godot only) |
| 7 | Animation refinement, audio, polish, optimisation, balance | In progress (Godot only): audio, camera and animation work; balance not redone yet |

### What Phase 1 contains

- **Fixed-timestep loop** (`src/core/GameLoop.ts`). The simulation runs at exactly 1/60 s per step. Rendering runs every display frame and interpolates between steps. Long frames are capped at 0.25 s and at 6 steps, so the loop cannot fall into a "spiral of death".
- **Movement** (`src/fighter/FighterMovement.ts`):
  - Top speeds: 2.0 m/s forward, 1.7 m/s backward, 1.8 m/s lateral, 3.2 m/s fast.
  - Acceleration is 8 m/s² and deceleration is 10 m/s².
  - Each fighter turns to face the opponent at up to 360°/s. Rotation can be frozen while an attack is committed (`canRotate`).
  - Hooks for leg-damage and stamina speed modifiers (`speedMul`, `accelMul`).
  - Body circles keep the fighters from overlapping, and an octagon boundary keeps them inside the cage.
- **Fighters** (`src/fighter/FighterModel.ts`, `src/animation/AnimationController.ts`):
  - Each fighter is a procedural low-poly rig: one merged `SkinnedMesh` with 17 bones, about 5k triangles and 1 draw call.
  - Animation is procedural and layered: stance, stride cycle and idle motion, with exponential blending so poses never snap.
  - Each archetype has its own stance: the striker bounces upright, the wrestler is crouched with low hands, and the BJJ fighter is square and mid-crouch.
- **Archetype data** (`src/fighter/FighterAttributes.ts`): all three archetypes with the specified attributes and preferred ranges.
- **Arena** (`src/world/Arena.ts`):
  - Octagon mat drawn on a canvas texture.
  - Chain-link fence using alpha-tested textures. Fence panels near the camera fade with a screen-door dither, so the fence does not hide the fight and needs no transparency sorting.
  - Instanced posts, rails, pads and lighting truss.
  - An instanced crowd of 24 triangles per spectator, animated in the vertex shader at zero CPU cost.
- **Camera** (`src/world/CameraController.ts`):
  - Broadcast profile view at 3.5 m height, 7 m base distance and 45° FOV.
  - The distance adjusts to fighter separation.
  - The orbit is damped and limited to 1.4 rad/s.
  - When the fight is near the fence, the camera moves to the inside of the cage, so it never looks through the fence.
- **Quality presets** (`src/core/QualitySettings.ts`): Low, Medium and High. They change antialiasing, pixel ratio, shadow resolution and softness (512, 1024 or 2048), crowd density (450, 900 or 1250) and whether the fill light is on. Gameplay and animation are the same on every preset.
- **Performance panel** (`src/ui/PerformanceMonitor.ts`):
  - Shows FPS, average FPS, the lowest 1-second FPS, frame ms, p99 frame ms, CPU ms, animation and camera ms, draw calls, triangles, GPU geometries and textures, and JS heap.
  - It updates the DOM 4 times a second and allocates nothing per frame.

### Measured budgets (Phase 1, from the automated test)

| Preset | Draw calls | Triangles | Lights | Shadow map |
| --- | --- | --- | --- | --- |
| Low | 16 | 30,560 | 2 | 512 |
| Medium | 16 | 41,360 | 2 | 1024 |
| High | 16 | 49,760 | 3 | 2048 |

The limits are 120 draw calls, 200k triangles, 3 dynamic lights and 1 shadow-casting light.

Other measurements:
- Animation and camera update: about 0.1 ms per frame.
- JS heap: stable at about 7 MB over 20 s of continuous movement.
- GPU geometry count: unchanged after repeated quality switches, so there is no leak.

**Frame rate on a real GPU** (`npm run test:e2e:gpu`): 1920×1080, AMD Radeon RX 7700 XT, D3D11, 144 Hz display, vsync on. FPS is counted over each preset's 3.4 s movement window.

| Preset | FPS | Worst frame | Frames > 20 ms | CPU ms per frame |
| --- | --- | --- | --- | --- |
| Low | 144.0 | 7.1 ms | 0 | 0.31 |
| Medium | 144.0 | 7.1 ms | 0 | 0.40 |
| High | 144.0 | 7.1 ms | 0 | 0.40 |

- Every preset runs at the display refresh rate.
- With vsync off, a frame takes about 0.3 ms, so this class of GPU has a very large margin over the 60 FPS target.
- No lower-end GPU has been measured yet.

The default `test:e2e` renders WebGL in software (SwiftShader on the CPU). Its 4–7 FPS at 1080p does not show real hardware performance.

### What Phase 2 contains

- **Strikes** (`src/combat/StrikeData.ts`): jab, cross, lead hook, rear hook, uppercut, leg kick, body kick and head kick.
  - Each strike has startup, active and recovery phases, a hit path, damage, stamina cost, hitstun and blockstun, and a movement penalty.
  - Jab, cross and both hooks can go to the body (hold Q).
- **Strike state machine** (`src/combat/StrikeSystem.ts`, `FighterCombatState.ts`):
  - A one-slot input buffer of 0.3 s, so a combo key pressed during recovery starts the next strike in the strike's cancel window.
  - Timings scale with the punch or kick speed attribute and with fatigue.
  - Facing is frozen from the active phase on.
- **Hit detection** (`src/combat/HitDetection.ts`):
  - Swept sphere tests of the strike path against the defender's hurt volumes: a head sphere, a torso capsule and two leg capsules.
  - Built from simulation state only, so the result is deterministic and independent of the frame rate.
  - Each strike hits at most once.
  - A head strike that only touches the torso counts as a body hit at 60% damage.
- **Damage**: base damage × the power attribute × the defender's zone defence × attacker fatigue.
  - Counter hits (landed during the opponent's startup) do ×1.25 and interrupt that strike.
  - Health is tracked per zone: head, body, left leg, right leg. It stops at 0; knockdowns and knockouts are Phase 3.
- **Blocking** (`src/combat/DefenseSystem.ts`):
  - Hold to raise the guard; it ramps up in about 0.08 s.
  - It blocks head and body strikes from the front (±75°), and only while not striking.
  - A blocked strike does 15% chip damage and costs the defender stamina.
  - Leg kicks go through the guard.
- **Stamina** (`src/combat/StaminaSystem.ts`):
  - Strikes cost stamina, scaled by the stamina attribute.
  - Body hits and blocked hits drain the defender's stamina.
  - Regeneration starts 0.6 s after the last action, scales with the recovery attribute, and is slower with the guard up.
  - Below 25 stamina, strikes get up to 25% slower and 25% weaker, and movement up to 20% slower.
- **Animation** (`src/animation/StrikePoses.ts`, `PoseSolver.ts`):
  - Key poses for every strike are solved once per rig with a small IK solver, then played back on a time curve that is in step with the simulation.
  - At full extension the fist or foot is within 5 cm of the simulation's hit path (unit-tested for all strikes and archetypes).
  - Also included: a high-guard block layer and hit reactions by zone and side.
- **HUD** (`src/ui/CombatHud.ts`):
  - Health bars per zone, each with a trailing damage segment, plus a stamina bar and a guard indicator.
  - A pooled popup shows each hit or block.
  - The DOM is written only when a value changes.

Measured with `npm run test:e2e:gpu` at 1920×1080 on the RX 7700 XT while both fighters strike continuously:
- 143–144 FPS on Low, Medium and High.
- 16 draw calls.
- Animation and camera take 0.03–0.05 ms per frame.
- The JS heap is stable and the HUD DOM does not grow.

## Architecture

```
src/
  main.ts                    entry point
  core/Game.ts               composition root: renderer, scene, systems, loop
  core/GameLoop.ts           fixed 1/60 s simulation with interpolated rendering
  core/InputManager.ts       keyboard state (one listener per event type)
  core/QualitySettings.ts    Low / Medium / High presets
  fighter/Fighter.ts         fighter = simulation state + visual model
  fighter/FighterAttributes.ts  archetype data and attribute modifiers
  fighter/FighterMovement.ts movement, facing, fighter separation, octagon bounds
  fighter/FighterModel.ts    procedural skinned rig (one draw call per fighter)
  animation/AnimationController.ts  layered procedural animation (stance, locomotion, strikes, guard, hit reactions)
  animation/StrikePoses.ts   strike / guard key poses, solved once per rig
  animation/PoseSolver.ts    forward kinematics and IK on the pose channel buffer
  combat/CombatTypes.ts      shared combat contract (commands, animation state, events)
  combat/StrikeData.ts       strike table and key bindings
  combat/CombatSystem.ts     per-step combat: preStep (before movement) and postStep (hits)
  combat/FighterCombatState.ts  per-fighter strike, guard, stun and stamina state
  combat/StrikeSystem.ts     strike state machine, buffering, timing
  combat/HitDetection.ts     hurt volumes and swept sphere/capsule tests
  combat/DefenseSystem.ts    guard and block rules
  combat/StaminaSystem.ts    stamina cost, regeneration, fatigue
  world/Arena.ts             cage, mat, stands, instanced crowd
  world/CameraController.ts  broadcast camera
  ui/PerformanceMonitor.ts   performance overlay
  ui/UIManager.ts            HUD and settings overlay
  ui/CombatHud.ts            health / stamina bars and hit popups
```

The remaining modules from the specification (DamageSystem, GrapplingSystem, KnockdownSystem, AIController, FightManager, AudioManager) arrive with the phases that need them.

### Decisions and limitations

- **No GLB character assets exist in the repository.** As a stand-in, the fighters are procedural primitive rigs skinned to a named skeleton. A GLB with the same bone names, or a retargeting map, can replace them later; gameplay code would not change.
- **Rapier is not used yet.** Fighter-to-fighter and cage collision are analytic: circles and octagon half-planes. That is cheaper and fully deterministic, and nothing in Phase 1 needs a physics engine. Hit detection (Phase 2) uses simple capsule and sphere tests as the specification asks. Rapier will be added only if a later feature needs it.
- **The master specification was not available for Phase 2.** It is not in the repository. Phase 2 follows the scope in the table above, the archetype data and the Phase 1 decisions. The following are initial tuning choices, to be checked against the specification and in balance testing: the strike list, the key bindings, all timing and damage numbers, the block rules (±75°, 15% chip, leg kicks not blockable) and the stamina model.
- **Strike reach:** hits land up to about 1.3 m centre to centre (kicks up to about 1.4 m). At the striker's preferred range of 1.8 m every strike misses until the fighter steps in.
- **The attribute totals from the specification differ:** striker 1059, wrestler 1176, BJJ 1150. That is within 11%, which counts as "broadly comparable", but it should be revisited during balance testing in Phase 7.
