class_name HealthZones
extends RefCounted
## Health per zone, 0..FighterAttributes.MAX_HEALTH. leg_l = lead (left) leg,
## leg_r = rear (right) leg.

var head: float = FighterAttributes.MAX_HEALTH
var body: float = FighterAttributes.MAX_HEALTH
var leg_l: float = FighterAttributes.MAX_HEALTH
var leg_r: float = FighterAttributes.MAX_HEALTH


func reset() -> void:
	head = FighterAttributes.MAX_HEALTH
	body = FighterAttributes.MAX_HEALTH
	leg_l = FighterAttributes.MAX_HEALTH
	leg_r = FighterAttributes.MAX_HEALTH
