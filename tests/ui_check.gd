extends SceneTree
## Headless UI sanity check:
##  1. builds scenes/main.tscn and verifies the layout has real sizes
##  2. verifies the die click hit-test resolves every die correctly
## Run:  godot --headless --path . -s res://tests/ui_check.gd

func _initialize() -> void:
	var scene: PackedScene = load("res://scenes/main.tscn")
	if scene == null:
		print("FAIL: could not load main scene")
		quit(1)
		return
	var main = scene.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	await process_frame

	var area: Control = main.dice_area
	print("window: ", root.size, "   root control: ", main.size)
	print("dice_area size: ", area.size)
	print("dice_viewport size: ", main.dice_viewport.size)
	if area.size.x <= 0.0 or main.dice_viewport.size.x <= 0:
		print("FAIL: layout/viewport has no size (cannot map clicks)")
		quit(1)
		return

	var ok := true
	for i in range(main.dice_nodes.size()):
		var screen_pos: Vector2 = main.dice_camera.unproject_position(main.dice_nodes[i].global_position)
		var fx := screen_pos.x / float(main.dice_viewport.size.x)
		var local_x := fx * area.size.x
		var idx: int = main._die_at_x(local_x)
		var status := "OK" if idx == i else "MISMATCH"
		print("die %d  projected_x=%.1f  resolved=%d  %s" % [i, local_x, idx, status])
		if idx != i:
			ok = false

	print("RESULT: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
