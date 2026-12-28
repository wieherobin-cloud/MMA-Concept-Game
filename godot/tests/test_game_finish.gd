extends TestCase
## Game: finish text for every strike that can end a fight (standing and grapple strikes).


func test_finish_name_covers_standing_and_grapple_strikes() -> void:
	var e := CombatEvent.new()
	e.type = &"ko"
	for id: StringName in StrikeData.STRIKES:
		e.strike = id
		assert_eq(Game._finish_name(e), String(StrikeData.STRIKES[id].name), "standing %s" % id)
	for id: StringName in GrappleData.STRIKES:
		e.strike = id
		var text := Game._finish_name(e)
		assert_true(text != "" and text != "Knockout", "grapple strike %s has a finish text (%s)" % [id, text])
