class_name OctagonBounds
extends RefCounted
## Regular octagon boundary with flat edges whose outward normals point at k x 45 deg
## (k = 0..7, angle measured like yaw: normal = (sin a, cos a)).

const PRESS_TURN := 2.5

var inradius: float
var _nx := PackedFloat64Array()
var _nz := PackedFloat64Array()


func _init(p_inradius: float = 4.6) -> void:
	inradius = p_inradius
	_nx.resize(8)
	_nz.resize(8)
	for i in 8:
		var a := float(i) * PI / 4.0
		_nx[i] = sin(a)
		_nz[i] = cos(a)


func circumradius() -> float:
	return inradius / cos(PI / 8.0)


## Clamp a body circle of `radius` inside the octagon and kill outward velocity.
func constrain(m: FighterMovement, radius: float = FighterMovement.BODY_RADIUS) -> void:
	var limit := inradius - radius
	for i in 8:
		var nx := _nx[i]
		var nz := _nz[i]
		var d := m.x * nx + m.z * nz
		if d > limit:
			m.x -= nx * (d - limit)
			m.z -= nz * (d - limit)
			var vn := m.vx * nx + m.vz * nz
			if vn > 0.0:
				m.vx -= nx * vn
				m.vz -= nz * vn


## Outward normal of the fence panel to press an opponent at (px, pz) against when facing
## (fx, fz): near, and as straight ahead as possible (half a turn counts like PRESS_TURN m).
func press_direction(px: float, pz: float, fx: float, fz: float) -> Vector2:
	var best := INF
	var out := Vector2.ZERO
	for i in 8:
		var c := inradius - (px * _nx[i] + pz * _nz[i]) + PRESS_TURN * 0.5 * (1.0 - (fx * _nx[i] + fz * _nz[i]))
		if c < best:
			best = c
			out = Vector2(_nx[i], _nz[i])
	return out


## Distance from a point to the nearest fence edge (positive inside).
func distance_to_fence(px: float, pz: float) -> float:
	var min_d := INF
	for i in 8:
		var d := inradius - (px * _nx[i] + pz * _nz[i])
		if d < min_d:
			min_d = d
	return min_d
