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
