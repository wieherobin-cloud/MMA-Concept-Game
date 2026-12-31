class_name CombatCommands
extends RefCounted
## Per-step commands from a controller (player input now, AI later). The controller
## writes them before CombatSystem.pre_step(); the combat system consumes `strike`
## (sets it back to &"") and buffers it if the fighter is busy.

## Strike requested since the last step (key press edge), or &"" for none.
var strike: StringName = &""
## Held: punches that allow it go to the body instead of the head.
var body_level: bool = false
## Held: guard up.
var block: bool = false
## Phase 5: grapple button pressed since the last step (edge), &"" for none: &"clinch" (E),
## &"takedown" (F) or &"advance" (G). Its meaning depends on the grapple state
## (docs/phase5_grappling.md, section 2). GrappleSystem consumes it (sets it back to &"").
var grapple: StringName = &""
## Direction of a left / right transition on the ground (GrappleData.LEFT / RIGHT, as seen on
## the screen), read together with `grapple`. &"" = the GrappleSystem picks one.
var grapple_dir: StringName = &""
## Held on the ground together with `block`: blocks the opponent's transition in this
## direction (GrappleData.LEFT / RIGHT / UP / DOWN). &"" = none (the bottom covers up).
var deny: StringName = &""
## Held movement direction (world x, z; length 0..1): in the clinch the fighter pushes the pair
## that way (GrappleSystem, docs/clinch_kaefig.md). Not used anywhere else.
var push := Vector2.ZERO
## How explosively the fighter moves on the ground, 0.5..1 (players 1, the AI by its level):
## a transition takes 1 / pace as long.
var grapple_pace: float = 1.0
## Head movement pressed since the last step (edge), &"" for none: an EvadeSystem.KINDS id.
## CombatSystem consumes it.
var evade: StringName = &""
## What the same press means as a grapple command. Used instead of the evade while the pair is
## in a grapple state or the opponent shoots (block + stick down is then the sprawl).
var evade_grapple: StringName = &""
