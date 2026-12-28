class_name HurtPoseBank
extends Resource
## Baked hurt-volume key poses (written by tools/hitbox/hurt_bake.gd, read by HurtProxy).
## Pure data: per track (archetype x HurtProxy.T_*) a run of poses, each pose
## HurtProxy.COUNT points (x, y, z) in the fighter's body frame at height scale 1
## (x = fighter's left, y = up, z = forward, origin = the fighter's simulation position).

## Poses, flattened: pose i, point k, axis c at (i * COUNT + k) * 3 + c.
@export var pts := PackedFloat32Array()
## Per track: first pose index, pose count (0 = not baked) and samples per unit of the
## track's time axis (seconds, or strike phases for strike tracks).
@export var offset := PackedInt32Array()
@export var count := PackedInt32Array()
@export var rate := PackedFloat32Array()
## Free text: when and from what the bank was baked.
@export var info := ""
## Per pose: how much of the fit to the opponent the strike has at that sample (strike tracks;
## 0 elsewhere): StrikeTrack.fit, x = limb, y = hips, z = feet, w = follow-through.
@export var fit := PackedVector4Array()
