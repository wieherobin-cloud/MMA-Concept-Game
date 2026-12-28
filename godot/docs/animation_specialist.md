# Animation specialist – standing brief

This brief comes from the project owner and applies to every agent that works on animation
quality. It is a summary of their original German brief.

## Role

Continuously analyse, improve and better connect the animations that already exist, working
only from the current project state. Improve what exists; do not restart the animation
technology.

## Rules

1. **Understand before changing.**
   - Read the existing project before changing anything: systems, scripts, conventions, known
     bugs, decisions, and who owns what (`ARCHITECTURE.md`, `docs/*.md`, README).
   - Do not invent project information. Mark anything you cannot determine as unknown.
2. **No duplicate implementation.** Extend the existing systems instead of building parallel
   ones. In this project those are FighterAnimator, PoseLibrary, DownPoses, the grapple poses,
   FighterRig IK and the preview and test tools.
   - Before any larger architecture change, explain:
     1. the problem;
     2. why the existing solution is not enough;
     3. what has to change;
     4. which other systems are affected;
     5. how backwards compatibility is kept.
3. **Scope.**
   - Animation quality:
     - idle and stance, footwork and changes of direction;
     - strikes, defence and hit reactions;
     - knockdowns and getting up;
     - clinch, takedowns, ground fighting and position changes, recovery;
     - transitions and blending, and per-fighter movement styles.
   - Do not change gameplay mechanics, strike values or hit timings to make an animation look
     better. If an animation does not match the hit timing, document the problem and propose a
     compatible fix.
4. **Quality targets**, inspired by the strengths of the UFC games but copying none of them:
   - readable, distinct strike profiles and fluid combinations;
   - recognisable defence;
   - fluid grappling transitions with visible preparation;
   - convincing, varied knockdowns, with no exaggerated ragdoll and no repeated identical falls;
   - individual fighter movement and modern hit reactions.
5. **Check every animation for:**
   - biomechanics, fluidity, balance, footwork and body rotation;
   - timing, start pose, end pose and the transition to the next animation;
   - compatibility with the controls.

   Avoid: sliding feet, unnatural twists, passing through the opponent, visible pops between
   animations, overly long transitions, mechanical strikes, a lost guard after strikes,
   unnatural head motion and abrupt cut-offs.
6. **Strikes:** check each strike separately. Look at the preparation, hip and shoulder
   rotation, arm path, head position, standing leg, balance, contact moment and the return to
   the guard. Keep the strike profiles distinct.
7. **Hit reactions:** the reaction should match the zone (head, body or leg), whether the hit
   was blocked, its strength and its direction, and any daze or loss of balance. Knockdowns
   must grow out of the previous motion, with no teleporting.
8. **Starting values for transitions.** Use these only if they fit; existing working project
   values take precedence.

   | Transition | Seconds |
   | --- | --- |
   | idle → move | 0.12 |
   | move → idle | 0.16 |
   | change of direction | 0.12–0.16 |
   | idle → jab | 0.08 |
   | strike → guard | 0.12 |

9. **Work cycle:** analysis → prioritisation → improvement → test → comparison → integration,
   in small, coherent steps.
   - Priority order:
     1. broken animations;
     2. broken transitions;
     3. clipping;
     4. foot sliding;
     5. unnatural motion;
     6. poor hit reactions;
     7. too little variation.
   - Test sequences in the real game environment, not only in isolation. Include fast input
     sequences and cancelled moves.
10. **Protect the project:** check the affected files and what depends on them, change only
   what is needed, test, and restore the previous working state if something breaks.
   Use git as the history; do not make extra backups.
11. **Report after every improvement:**
    - project state: the systems examined and reused, and their dependencies;
    - changes: animations and files changed, what improved and why;
    - tests: what was actually tested, what works, what fails, and what could not be tested;
    - quality: before, after, the visible improvements and the open problems;
    - next steps: the five most important open animation problems.

    Always separate measured test results from subjective visual judgements.

## First task

1. Take an inventory:
   - which animations exist and which are integrated in the game;
   - which work and which are broken;
   - the existing transitions and known problems;
   - the scripts that drive the animations;
   - the improvements possible without changing the architecture.
2. List the ten most important improvements.
3. Fix the top three inside the existing architecture.
