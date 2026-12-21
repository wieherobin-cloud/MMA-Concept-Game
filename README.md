# MMA Concept Game

A 3D MMA fighting game, built in phases. The game is a native desktop application made with
**Godot 4.8** in [`godot/`](godot/). The original browser version (Three.js, TypeScript) in the
repository root is kept as a reference; new phases are built in Godot.

## Native game (Godot)

Needs Godot 4.8 (standard build, no .NET). Run these from the repository root; `godot` stands
for the path of the Godot executable (on Windows, use the `_console.exe` to see the output).

```bash
godot --headless --path godot --import                                    # once after cloning
godot --path godot                                                        # play
godot --headless --path godot --script res://tests/test_runner.gd         # unit tests
godot --headless --path godot -- --smoke                                  # plays the whole game through key events
godot --path godot -- --benchmark                                         # FPS per preset, writes godot/build/
```

The controls are the same as in the table below; F1 also shows or hides the help.

It covers Phases 1 to 3. Phases 1 and 2 use the same rules and numbers as the browser version:
- **Simulation:** fixed 60 Hz GDScript logic, independent of rendering, which interpolates between steps.
- **Fighters:** rigged CC0 character model with a skin shader, hair and open-finger gloves. Strikes, guard, footwork and hit reactions are procedural, and the fist or ankle meets the simulated hit path within 1 cm.
- **Arena:** cage with a near side that fades out in front of the fighters, two-tier stands, up to 10,000 instanced spectators who react to hard hits, LED boards, volumetric light.
- **Quality presets:** Low, Medium, High (default) and Ultra. The choice is saved.
- **Camera:** as in the browser version, but with a 35° field of view so the fighters are larger on screen.

**Phase 3 – damage, hurt states, knockdowns, KO** (Godot only; rules and numbers in
[`damage_system.gd`](godot/scripts/combat/damage_system.gd)):
- **Head:** clean head shots build up short-term "daze". Heavy shots count for much more than jabs, and counters for more again. Daze recovers 1.5 s after the last real shot. How much a fighter takes depends on their head defence, remaining head health and earlier knockdowns.
  - Rocked: slower strikes, slower movement, and a visible wobble.
  - Knockdown: the fighter falls backwards.
  - KO: one shot that pushes daze very high, or head health reaching 0.
- **Body:** a hurting body shot doubles the fighter over for 0.9 s, with no strikes and no guard. It cannot repeat within 2.5 s, so there is no stun-lock. Body damage lowers maximum stamina, and body health at 0 means a knockdown.
- **Legs:** leg damage slows movement and causes a visible limp. A leg at 0 gives way.
- **On the ground:** a fighter who is down can neither hit nor be hit; ground strikes come with Phase 5. They get up after 1.6–3.5 s, unsteady but no longer rocked.
- **End of the fight:** the third knockdown is a TKO. A KO or TKO ends the fight with slow motion, a result panel showing method, finishing strike and time, and the winner celebrating. R starts a rematch.
- **Animation:** procedural, on the same rig: wobble, doubled over, limp, falls backwards and forwards, lying, getting up, a limp KO fall and the celebration. No bone goes more than 1.3 cm below the mat (toe and thumb tips), and getting up ends exactly in the fighting stance.

Tests: 72 unit tests, and 23 checks in the `--smoke` run, which plays a knockdown, getting up, a KO and a rematch through key presses.
Without an opponent AI, the damage numbers are only checked against an opponent that does not fight back. In that check, a 1-2-hook-hook combination knocks the opponent down after 2.3 s, and repeated combinations end the fight in 10–20 s. Real balancing comes with the AI in Phase 4.

Measured with `--benchmark` while both fighters move and strike: 1920×1080, AMD Radeon RX 7700 XT, vsync off, 6 s per preset. No lower-end GPU has been measured yet.

| Preset | Average FPS | 1% low | p99 frame | Draw calls | Video memory |
| --- | --- | --- | --- | --- | --- |
| Low | 637 | 364 | 2.2 ms | 232 | 289 MB |
| Medium | 313 | 270 | 3.5 ms | 235 | 467 MB |
| High | 202 | 172 | 5.6 ms | 258 | 604 MB |
| Ultra | 115 | 105 | 9.1 ms | 260 | 1253 MB |

Conventions and module interfaces are in [`godot/ARCHITECTURE.md`](godot/ARCHITECTURE.md). All
third-party assets are CC0 and listed in [`godot/assets/CREDITS.md`](godot/assets/CREDITS.md).

Known limits: all fighters share one body shape, only height, colours and hair differ. There is
no opponent AI yet, and no exported `.exe`.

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

Phases 1 and 2 are done in both versions, Phase 3 only in the Godot version. The details below describe the browser version.

| Phase | Scope | Status |
| --- | --- | --- |
| 1 | Project setup, optimised arena, two fighter models, movement, camera, performance monitoring | **Done and tested** |
| 2 | Striking, hit detection, blocking, health, stamina | **Done and tested** |
| 3 | Damage, hurt states, knockdowns, knockouts | **Done and tested** (Godot only) |
| 4 | AI, three archetypes, difficulty levels | Next |
| 5 | Clinch, takedowns, ground positions, ground strikes, rear-naked choke | — |
| 6 | Menus, fighter select, settings, results, restart | — |
| 7 | Animation refinement, audio, polish, optimisation, balance | — |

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
