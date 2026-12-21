class_name ClosestPair
extends RefCounted
## Closest points between two primitives: `a` on the first, `b` on the second.
## Reused as an out-parameter by HitDetection (no per-call allocation).

var a: Vector3 = Vector3.ZERO
var b: Vector3 = Vector3.ZERO
