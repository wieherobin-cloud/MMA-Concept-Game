class_name MoveIntent
extends RefCounted
## Desired movement for one step: world-space direction (x, z), magnitude 0..1
## (longer vectors are normalised), and whether the fast-movement modifier is held.

var x: float = 0.0
var z: float = 0.0
var fast: bool = false


func set_to(nx: float, nz: float, is_fast: bool = false) -> MoveIntent:
	x = nx
	z = nz
	fast = is_fast
	return self
