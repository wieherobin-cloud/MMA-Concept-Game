class_name GrappleHints
extends RefCounted
## Which grapple buttons help the player right now (shown by Hud.set_hint), and the early sprawl:
## a sprawl pressed while the opponent still announces its shoot counts when the shoot starts.

## Sprawl pressed during the announcement, waiting for the shoot.
var _sprawl := false


func reset() -> void:
	_sprawl = false


## Call before CombatSystem.pre_step. `telling`: the opponent announces a shoot (AIController).
func step(cmd: CombatCommands, opp: FighterCombatState, telling: bool) -> void:
	if telling:
		if cmd.grapple == &"takedown":
			_sprawl = true
			cmd.grapple = &""
	elif _sprawl:
		if opp.g_action == &"shoot":
			cmd.grapple = &"takedown"
			_sprawl = false
		elif not opp.g_state.is_empty() or opp.hitstun > 0.0 or opp.g_action != &"":
			_sprawl = false
		elif _wait > SPRAWL_WAIT:
			_sprawl = false
	_wait = _wait + 1 if _sprawl and not telling else 0


## Hint for the direction to block (GrappleData.LEFT ...).
const BLOCK := {
	&"left": &"block_left", &"right": &"block_right", &"up": &"block_up", &"down": &"block_down",
}

## Steps an early sprawl waits for the shoot after the announcement.
const SPRAWL_WAIT := 6
var _wait := 0


## Hint id for fighter `s` against `os` (&"" = none); the texts are Hud.HINTS.
static func hint(s: FighterCombatState, os: FighterCombatState, telling: bool) -> StringName:
	if s.ko or os.ko:
		return &""
	if telling or os.g_action == &"shoot" or os.g_action == &"trip":
		if s.g_action == &"sprawl":
			return &"neck" if s.g_state == &"" else &""  # in the clinch he already does what it takes
		return &"sprawl"
	match s.g_state:
		&"":
			if os.g_action == &"stuffed" and (s.g_action == &"" or s.g_action == &"sprawl"):
				return &"neck"
			return &"dive" if os.down_state == &"down" else &""
		&"clinch":
			if os.g_open and s.g_dir == &"" and s.g_recover <= 0.0:
				return BLOCK[os.g_dir]
			if s.g_action == &"legs" or os.g_action == &"legs":
				return &""
			if s.g_cage != &"":
				return &"cage_pinned" if s.g_cage == &"pinned" else &"cage_press"
			return &"clinch" if s.g_role == &"control" else &"clinch_held"
		&"takedown", &"standup":
			return &""
	if s.g_choke <= 0.0 and os.g_choke <= 0.0:
		# The position duel: his move can still be blocked, or he is off balance after a block.
		if os.g_open and s.g_dir == &"" and s.g_recover <= 0.0:
			return BLOCK[os.g_dir]
		if os.g_action == &"choke_sink" and s.g_recover <= 0.0:
			return &"sub_block"  # he reaches for it: holding block makes it harder
		if s.g_counter > 0.0 and s.g_dir == &"" and not (s.g_role == &"top" and s.g_state == &"back"):
			return &"counter_guard" if s.g_role != &"top" and s.g_state == &"guard" else &"counter"
	if s.g_choke > 0.0:
		return &"" if s.g_action == &"choking" else &"choke"
	if s.g_role == &"top":
		if s.g_state == &"back":
			return &"top_choke"
		if s.g_state == &"mount":
			return &"top_mount"
		return &"top_sub" if not GrappleData.sub_of(s.g_state, &"top").is_empty() else &"top"
	if s.g_state == &"guard":
		return &"guard"
	return &"half_guard" if s.g_state == &"half_guard" else &"escape"
