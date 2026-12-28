# MMA Concept Game

A browser-based 3D MMA fighting game: Three.js rendering, TypeScript gameplay,
HTML/CSS menus. It is built in the phases set out in the master specification.

## Running

```bash
npm install
npm run dev          # dev server at http://localhost:5173
npm run build        # type-check and production build into dist/
npm run preview      # serve the build at http://localhost:4173
npm test             # unit tests (vitest)
npm run build && npm run test:e2e       # headless software-WebGL Phase 1 test, writes test-results/
npm run build && npm run test:e2e:gpu   # same test on the real GPU in a visible Edge window, writes test-results/gpu/
npm run build && npm run test:e2e:phase2       # Phase 2 combat test (software WebGL)
npm run build && npm run test:e2e:phase2:gpu   # Phase 2 combat test on the real GPU
```

The e2e script uses Playwright, which is a dev dependency.
- The default `test:e2e` needs Playwright's headless shell (`npx playwright install chromium-headless-shell`). To use an installed browser instead, set `MMA_E2E_CHANNEL=msedge`.
- `test:e2e:gpu` uses Edge by default, with D3D11 ANGLE and vsync on. `MMA_E2E_CHANNEL` changes the browser, and `MMA_E2E_UNCAPPED=1` turns vsync off.
- `MMA_E2E_EXECUTABLE=/path/to/chrome` runs the software-WebGL tests with a specific Chromium binary (used in the cloud environment).

Add `?debug` to the URL to expose `window.__mma` (the `Game` instance) in a production build.

### Controls

| Key | Action |
| --- | --- |
| W A S D | Move, relative to the screen |
| Shift | Fast movement |
| J / K | Jab / cross |
| hold Q + J / K | Lead hook / rear hook |
| hold E + J / K | Lead uppercut / rear uppercut |
| hold X + punch | Punch to the body |
| N | Front kick (lead leg, body) |
| M / hold Q + M / hold E + M | Low kick / body kick / head kick (rear leg) |
| V / B | Knee / elbow |
| Space (hold) | High guard |
| C (hold) | Body guard |
| F | Dodge: with a sideways movement key it slips left or right; otherwise it pulls back. Pressing guard or dodge early in a strike's startup feints it. |
| Arrow keys | Move the opponent (debug only, until the AI arrives in Phase 4) |
| Opponent menu | Test opponent behaviour: idle, holds high guard, holds body guard, throws jabs, dodges strikes |
| R | Reset positions, health and stamina |
| F3 or ` | Show or hide the performance panel |

With the side-on camera, "sideways" for your fighter is W or S on screen.

## Phase status

| Phase | Scope | Status |
| --- | --- | --- |
| 1 | Project setup, optimised arena, two fighter models, movement, camera, performance monitoring | **Done and tested** |
| 2 | Striking, hit detection, blocking, health, stamina | **Done and tested** (software WebGL; real-GPU run pending) |
| 3 | Damage, hurt states, knockdowns, knockouts | Next |
| 4 | AI, three archetypes, difficulty levels | — |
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

### What Phase 2 contains

The combat rules live in `src/combat/` and do not depend on Three.js, so the whole combat loop is unit-tested headlessly. `Fighter` and `Game` only connect them to the model, input and HUD.

- **Strikes** (`StrikeSystem.ts`):
  - All 12 strikes from the spec table, with the spec's damage, stamina cost, startup and recovery, plus an 80–140 ms active window.
  - Speed attributes and low stamina scale the timing.
  - 150 ms input buffer, combos of up to 4 strikes, and a 350 ms combo window. A follow-up can cancel the last 60% of recovery.
  - Feints: guard or dodge during the first half of startup cancels the strike and refunds half its stamina.
  - Whiffed heavy strikes (rear hook, rear uppercut, body kick, head kick) get 35% longer recovery and cannot be cancelled.
  - Spam penalty: the same strike repeated within 2 s does 10% less damage per repeat, down to 70%.
  - Committed strikes freeze facing, so nothing homes in on the opponent. Each strike carries a short forward step during startup.
- **Hit detection** (`HitDetection.ts`):
  - The defender has a head sphere, a torso capsule and two leg capsules.
  - During the active window only, the striking limb is a capsule from shoulder or hip to the tip. Hooks and roundhouse kicks sweep sideways; uppercuts and knees rise.
  - A strike connects only within the limb's real reach, and each strike can hit once.
- **Damage** (`DamageSystem.ts`):
  - Base × attribute × range × defense × stamina × contact, with every factor clamped and the result capped at 1.6 × base.
  - Range: 1.0 at optimal range, 0.75 when jammed, 0.65 when overextended, 0 with no contact.
  - Contact: counter ×1.25, whiff punish ×1.1, post-dodge counter ×1.15, and the spam penalty.
  - Separate head, body, left-leg and right-leg pools of 100 each.
- **Defense** (`DefenseSystem.ts`):
  - High guard takes 65% off head damage and 20% off body damage. Body guard takes 60% off body damage. Neither protects the legs, and neither works from behind.
  - Guards take 80 ms to rise, so a last-instant block is weaker. Each blocked hit costs 3 stamina and causes 100 ms of block stun.
  - Dodges are not invincibility frames. They move the head (0.28 m slip, 0.3 m pull) and the body out of the strike's path, so a well-timed slip makes a cross miss while a mistimed one gets hit.
  - A dodge costs 5 stamina and has a 350 ms cooldown. A strike that misses during a dodge opens a 450 ms counter window: the next strike's startup is 15% faster and it deals 15% more damage.
  - Dodge directions are counted per fighter, for the Phase 4 AI to learn from.
- **Stamina** (`StaminaSystem.ts`):
  - Regeneration: 8/s standing, 5/s moving, 1/s while striking. Fast movement drains 3/s.
  - Regeneration pauses for 500 ms after any action costing 7 or more.
  - Low stamina slows strikes and acceleration. Damage drops to 0.85× below 50 and 0.7× below 25. Control is never removed.
  - Blocking at under 25 stamina costs only 1.5 per hit, so a fighter cannot be exhausted into a lock.
- **Reactions:** clean hits cause 100–350 ms of hit stun, which never stacks. A hit of 3 damage or more interrupts a strike still in startup.
- **Animation** (`src/animation/CombatPoses.ts`): key poses for every strike (kicks and uppercuts with a chamber), both guards, dodges and hit reactions. They are driven by the simulation's phase timing, interpolated to render time, so a limb is extended exactly during the hit window.
- **HUD and effects:**
  - Per-region health bars and a stamina bar, plus an event line ("Cross blocked · head −3.5", "COUNTER", "Evaded … — counter!").
  - Pooled impact flashes: 8 sprites, nothing allocated during a fight.
- **Test opponent** (`src/ai/DummyController.ts`): scripted behaviours for testing until the tactical AI arrives in Phase 4. It reacts only to strikes it has already seen start.

Phase 2 test results:
- **Unit tests:** 51 pass (`npm test`). They cover every strike's range and target region, the damage formula, guard percentages, dodge timing, the cooldown, interrupts, the whiff penalty, the input buffer, the combo limit, the spam penalty, no homing, and the stamina rules.
- **Browser test:** 29 of 29 checks pass with real key presses (`test:e2e:phase2`, software WebGL), in two consecutive runs. It also measured 16 draw calls, 30,560 triangles, no geometry growth, and a JS heap of 7.3 → 7.8 MB over 20 s of exchanges.
- **Phase 1 regression test:** still 22 of 22.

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

## Architecture

```
src/
  main.ts                    entry point
  core/Game.ts               composition root: renderer, scene, systems, loop
  core/GameLoop.ts           fixed 1/60 s simulation with interpolated rendering
  core/InputManager.ts       keyboard state (one listener per event type)
  core/QualitySettings.ts    Low / Medium / High presets
  core/PlayerController.ts   keyboard → combat commands
  combat/                    StrikeSystem, HitDetection, DamageSystem, DefenseSystem,
                             StaminaSystem, Combatant, CombatSystem (pure, unit-tested)
  ai/DummyController.ts      scripted test opponent (until Phase 4)
  animation/CombatPoses.ts   strike, guard, dodge and reaction key poses
  world/ImpactEffects.ts     pooled impact flashes
  fighter/Fighter.ts         fighter = simulation state + visual model
  fighter/FighterAttributes.ts  archetype data and attribute modifiers
  fighter/FighterMovement.ts movement, facing, fighter separation, octagon bounds
  fighter/FighterModel.ts    procedural skinned rig (one draw call per fighter)
  animation/AnimationController.ts  layered procedural animation
  world/Arena.ts             cage, mat, stands, instanced crowd
  world/CameraController.ts  broadcast camera
  ui/PerformanceMonitor.ts   performance overlay
  ui/UIManager.ts            HUD and settings overlay
```

The remaining modules from the specification (GrapplingSystem, KnockdownSystem, AIController, FightManager, AudioManager) arrive with the phases that need them.

### Decisions and limitations

- **No GLB character assets exist in the repository.** As a stand-in, the fighters are procedural primitive rigs skinned to a named skeleton. A GLB with the same bone names, or a retargeting map, can replace them later; gameplay code would not change.
- **Rapier is not used yet.** Fighter-to-fighter and cage collision are analytic: circles and octagon half-planes. That is cheaper and fully deterministic, and nothing in Phase 1 needs a physics engine. Hit detection in Phase 2 will use simple capsule and sphere tests as the specification asks. Rapier will be added only if a later feature needs it.
- **The attribute totals from the specification differ:** striker 1059, wrestler 1176, BJJ 1150. That is within 11%, which counts as "broadly comparable", but it should be revisited during balance testing in Phase 7.
