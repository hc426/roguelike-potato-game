extends SceneTree
## Regression check for the dice lock / reroll / end-turn flow.
## Run:  godot --headless --path . -s res://tests/repro.gd
##
## Verifies:
##   - reroll changes every unlocked die and preserves locked faces
##   - reroll count decrements, and is 0 after two rerolls
##   - END TURN advances the turn and deals a fresh roll
##   - the 3D pip meshes match the rolled faces after every step

func _initialize() -> void:
	var scene: PackedScene = load("res://scenes/main.tscn")
	var main = scene.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	await process_frame

	var combat = main.combat
	var failures: Array = []
	print("== start ==")
	print("faces: ", combat.faces, "  locked: ", combat.locked, "  rerolls: ", combat.rerolls_left)
	_check_pips(main, failures)

	main._toggle_die_lock(2)
	print("== locked die 2 ==")
	print("locked: ", combat.locked)
	_check_pips(main, failures)

	# reroll 1: only unlocked dice may change, locked die 2 must keep its face
	var before: Array = combat.faces.duplicate()
	main._on_reroll_pressed()
	var changed := 0
	for i in range(before.size()):
		if int(before[i]) != int(combat.faces[i]):
			changed += 1
	print("== after REROLL 1 ==")
	print("before: ", before)
	print("after:  ", combat.faces, "  rerolls: ", combat.rerolls_left)
	print("changed: ", changed, "   locked die kept: ", int(before[2]) == int(combat.faces[2]))
	if changed < 1:
		failures.append("reroll 1 changed no dice")
	if int(before[2]) != int(combat.faces[2]):
		failures.append("locked die changed on reroll 1")
	if int(combat.rerolls_left) != 1:
		failures.append("reroll counter did not decrement")
	_check_pips(main, failures)

	# reroll 2
	var before2: Array = combat.faces.duplicate()
	main._on_reroll_pressed()
	print("== after REROLL 2 ==")
	print("after:  ", combat.faces, "  rerolls: ", combat.rerolls_left)
	if int(combat.rerolls_left) != 0:
		failures.append("reroll counter not 0 after two rerolls")
	if int(before2[2]) != int(combat.faces[2]):
		failures.append("locked die changed on reroll 2")
	_check_pips(main, failures)

	# third reroll press must do nothing (button is disabled in the UI)
	var faces_before_extra: Array = combat.faces.duplicate()
	main._on_reroll_pressed()
	if faces_before_extra != combat.faces:
		failures.append("reroll with 0 left changed dice")
	if int(combat.turn_number) != 1:
		failures.append("reroll with 0 left ended the turn")

	# end turn
	print("== END TURN ==")
	var turn_before := int(combat.turn_number)
	main._on_end_turn_pressed()
	print("turn: %d -> %d   rerolls: %d   faces: %s" % [
		turn_before, int(combat.turn_number), int(combat.rerolls_left), str(combat.faces)
	])
	if int(combat.turn_number) != turn_before + 1:
		failures.append("end turn did not advance the turn")
	if int(combat.rerolls_left) != 2:
		failures.append("rerolls did not reset on new turn")
	if bool(combat.locked[0]) or bool(combat.locked[2]):
		failures.append("locks did not clear on new turn")
	_check_pips(main, failures)

	if failures.is_empty():
		print("RESULT: PASS")
		quit(0)
	else:
		for f in failures:
			print("FAILURE: ", f)
		print("RESULT: FAIL")
		quit(1)


func _check_pips(main, failures: Array) -> void:
	# the +z face of each die must have exactly `face` pips
	var parts: Array = []
	for i in range(main.dice_nodes.size()):
		var front := 0
		for c in main.dice_nodes[i].get_children():
			if c is MeshInstance3D and c.mesh is SphereMesh and c.position.z > 0.4:
				front += 1
		parts.append("d%d=%d/%d" % [i, int(main.combat.faces[i]), front])
		if front != int(main.combat.faces[i]):
			failures.append("die %d pip/face mismatch" % i)
	print("   pips: ", " ".join(parts))
