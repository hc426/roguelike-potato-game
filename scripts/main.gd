extends Control
## Portrait battle UI following the intended design sketch (diceGameBattle-1.pdf),
## with the best parts of the roman_dice_battle reference project.
##
## IMPORTANT: everything below is tuned for a native 540x960 canvas
## (see project.godot), so 1 design pixel = 1 screen pixel at the default
## window size. The window is resizable; Godot's canvas_items stretch scales
## the whole UI up when enlarged. F11 toggles fullscreen.

const CombatScript := preload("res://scripts/combat_state.gd")
const Data := preload("res://scripts/data_loader.gd")
const DiceText := preload("res://scripts/dice_eval.gd")

# --- palette (from the reference project) ---
const BG := Color("#171b22")
const PANEL := Color("#22252b")
const DICE_PANEL := Color("#1d2027")
const TECH_PANEL := Color("#282a30")
const WOOD := Color("#493018")
const GOLD := Color("#d6a94d")
const IVORY := Color("#f1e6ca")
const RED := Color("#b9433e")
const GREEN := Color("#70b94c")
const DIM := Color("#8e8a80")
const DIE_COLOR := Color("#f0e5cc")
const PIP := Color("#292725")
const LOCK_TINT := Color("#d8b25f")

const PIP_LAYOUT := {
	1: [Vector2(0, 0)],
	2: [Vector2(-0.22, -0.22), Vector2(0.22, 0.22)],
	3: [Vector2(-0.22, -0.22), Vector2(0, 0), Vector2(0.22, 0.22)],
	4: [Vector2(-0.22, -0.22), Vector2(-0.22, 0.22), Vector2(0.22, -0.22), Vector2(0.22, 0.22)],
	5: [Vector2(-0.22, -0.22), Vector2(-0.22, 0.22), Vector2(0, 0), Vector2(0.22, -0.22), Vector2(0.22, 0.22)],
	6: [Vector2(-0.22, -0.25), Vector2(-0.22, 0.0), Vector2(-0.22, 0.25), Vector2(0.22, -0.25), Vector2(0.22, 0.0), Vector2(0.22, 0.25)],
}

var tech_map: Dictionary = {}
var rapid_map: Dictionary = {}
var enemy_map: Dictionary = {}
var run_cfg: Dictionary = {}
var fights: Array = []
var ui_rng := RandomNumberGenerator.new()

var combat = null
var run_deck: Array = []
var rapid_run_deck: Array = []
var fight_index := 0
var player_hp := 50

# --- UI refs ---
var hp_text: Label
var hp_bar: ProgressBar
var fatigue_label: Label
var fatigue_bar: ProgressBar
var enemy_intent: Label
var enemy_sprite: TextureRect
var enemy_name_label: Label
var enemy_hp_bar: ProgressBar
var enemy_status: Label
var tech_rail: VBoxContainer
var locked_row: HBoxContainer
var reroll_button: Button
var end_turn_button: Button
var reroll_counter_label: Label
var deck_counter: Button
var log_label: Label
var rapid_row: HBoxContainer
var overlay: Control = null
var dice_caption: Label

# --- 3D dice + drag state ---
var dice_viewport: SubViewport
var dice_area: Control
var dice_camera: Camera3D
var dice_nodes: Array = []
var die_meshes: Array = []
var die_rings: Array = []
var dragging_card: Control = null
var dragging_index := -1
var mini_face_cache: Dictionary = {}


func _ready() -> void:
	tech_map = Data.techniques()
	rapid_map = Data.rapid_arts()
	enemy_map = Data.enemies()
	run_cfg = Data.load_json("res://data/run.json")
	fights = run_cfg.get("fights", [])
	run_deck = (run_cfg.get("starting_deck", [])).duplicate()
	rapid_run_deck = (run_cfg.get("rapid_deck", [])).duplicate()
	player_hp = int(run_cfg.get("player", {}).get("max_hp", 50))
	ui_rng.randomize()
	_build_ui()
	_start_battle()
	_show_help()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo and k.keycode == KEY_F11:
			var w := get_window()
			if w.mode == Window.MODE_FULLSCREEN:
				w.mode = Window.MODE_WINDOWED
			else:
				w.mode = Window.MODE_FULLSCREEN


# ================================================================ UI CONSTRUCTION


func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = BG
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var safe := MarginContainer.new()
	safe.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	safe.add_theme_constant_override("margin_left", 12)
	safe.add_theme_constant_override("margin_right", 12)
	safe.add_theme_constant_override("margin_top", 10)
	safe.add_theme_constant_override("margin_bottom", 10)
	add_child(safe)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	safe.add_child(root)

	# --- top bar: name / HP / settings ---
	var top := HBoxContainer.new()
	top.custom_minimum_size.y = 42
	top.add_theme_constant_override("separation", 8)
	root.add_child(top)
	var name_tag := _label("CAESAR", 15, GOLD)
	name_tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	top.add_child(name_tag)
	var hp_box := VBoxContainer.new()
	hp_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hp_box.add_theme_constant_override("separation", 2)
	top.add_child(hp_box)
	hp_text = _label("50 / 50 HP", 14)
	hp_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hp_box.add_child(hp_text)
	hp_bar = ProgressBar.new()
	hp_bar.custom_minimum_size.y = 10
	hp_bar.show_percentage = false
	hp_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_progress(hp_bar, RED, Color("#512c2c"))
	hp_box.add_child(hp_bar)
	var settings := _menu_button("☰", 40, 40, 15)
	settings.tooltip_text = "Settings"
	settings.pressed.connect(_show_settings)
	top.add_child(settings)

	# --- fatigue row ---
	var frow := HBoxContainer.new()
	frow.custom_minimum_size.y = 38
	frow.add_theme_constant_override("separation", 8)
	root.add_child(frow)
	var ftitle := _label("FATIGUE", 12, GOLD)
	ftitle.custom_minimum_size.x = 66
	ftitle.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	frow.add_child(ftitle)
	var fcol := VBoxContainer.new()
	fcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fcol.add_theme_constant_override("separation", 1)
	frow.add_child(fcol)
	fatigue_label = _label("", 11)
	fcol.add_child(fatigue_label)
	fatigue_bar = ProgressBar.new()
	fatigue_bar.custom_minimum_size.y = 9
	fatigue_bar.max_value = 12
	fatigue_bar.show_percentage = false
	_style_progress(fatigue_bar, GOLD, Color("#49402d"))
	fcol.add_child(fatigue_bar)

	# --- battlefield: enemy + dice (left), technique rail (right) ---
	var battle_row := HBoxContainer.new()
	battle_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	battle_row.add_theme_constant_override("separation", 8)
	root.add_child(battle_row)

	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 8)
	battle_row.add_child(left)

	var enemy_holder := PanelContainer.new()
	enemy_holder.custom_minimum_size.y = 200
	enemy_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	enemy_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	enemy_holder.add_theme_stylebox_override("panel", _panel_style(PANEL, 10, 8))
	left.add_child(enemy_holder)
	var ecol := VBoxContainer.new()
	ecol.add_theme_constant_override("separation", 3)
	enemy_holder.add_child(ecol)
	enemy_intent = _label("", 13, Color("#e6c27a"))
	enemy_intent.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ecol.add_child(enemy_intent)
	enemy_sprite = TextureRect.new()
	enemy_sprite.custom_minimum_size = Vector2(0, 110)
	enemy_sprite.size_flags_vertical = Control.SIZE_EXPAND_FILL
	enemy_sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	enemy_sprite.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	enemy_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	ecol.add_child(enemy_sprite)
	enemy_name_label = _label("", 12)
	enemy_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ecol.add_child(enemy_name_label)
	enemy_hp_bar = ProgressBar.new()
	enemy_hp_bar.custom_minimum_size.y = 10
	enemy_hp_bar.show_percentage = false
	_style_progress(enemy_hp_bar, RED, Color("#4b2929"))
	ecol.add_child(enemy_hp_bar)
	enemy_status = _label("", 10, DIM)
	enemy_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ecol.add_child(enemy_status)

	var dice_holder := PanelContainer.new()
	dice_holder.custom_minimum_size.y = 220
	dice_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dice_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dice_holder.add_theme_stylebox_override("panel", _panel_style(DICE_PANEL, 10, 6))
	left.add_child(dice_holder)
	var dcol := VBoxContainer.new()
	dice_holder.add_child(dcol)
	dice_caption = _label("tap a die to lock it", 10, DIM)
	dice_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dcol.add_child(dice_caption)
	dice_area = Control.new()
	dice_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dice_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dice_area.clip_contents = true
	dice_area.mouse_filter = Control.MOUSE_FILTER_STOP
	dice_area.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	dice_area.gui_input.connect(_on_dice_area_input)
	dcol.add_child(dice_area)
	dice_viewport = SubViewport.new()
	dice_viewport.transparent_bg = true
	dice_viewport.own_world_3d = true
	dice_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var sub := SubViewportContainer.new()
	sub.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sub.stretch = true
	sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sub.add_child(dice_viewport)
	dice_area.add_child(sub)

	# --- technique rail ---
	var rail_holder := PanelContainer.new()
	rail_holder.custom_minimum_size.x = 168
	rail_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rail_holder.add_theme_stylebox_override("panel", _panel_style(TECH_PANEL, 10, 6))
	battle_row.add_child(rail_holder)
	var rcol := VBoxContainer.new()
	rcol.add_theme_constant_override("separation", 4)
	rail_holder.add_child(rcol)
	var rtitle := _label("TECHNIQUES", 12, GOLD)
	rtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rcol.add_child(rtitle)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	rcol.add_child(scroll)
	tech_rail = VBoxContainer.new()
	tech_rail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tech_rail.add_theme_constant_override("separation", 6)
	scroll.add_child(tech_rail)

	# --- locked dice wooden strip + backpack (bottom-left per the sketch) ---
	var wood := PanelContainer.new()
	wood.custom_minimum_size.y = 46
	wood.add_theme_stylebox_override("panel", _panel_style(WOOD, 9, 5))
	root.add_child(wood)
	var wrow := HBoxContainer.new()
	wrow.add_theme_constant_override("separation", 8)
	wood.add_child(wrow)
	var backpack := _menu_button("♜", 34, 34, 14)
	backpack.tooltip_text = "Backpack"
	backpack.pressed.connect(_show_backpack)
	wrow.add_child(backpack)
	var wcol := VBoxContainer.new()
	wcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wcol.add_theme_constant_override("separation", 1)
	wrow.add_child(wcol)
	var wtitle := _label("LOCKED DICE", 10, Color("#e2c28b"))
	wtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	wcol.add_child(wtitle)
	locked_row = HBoxContainer.new()
	locked_row.alignment = BoxContainer.ALIGNMENT_CENTER
	locked_row.add_theme_constant_override("separation", 6)
	wcol.add_child(locked_row)

	# --- action row: deck / main button / rerolls ---
	var arow := HBoxContainer.new()
	arow.custom_minimum_size.y = 46
	arow.add_theme_constant_override("separation", 8)
	root.add_child(arow)
	deck_counter = _menu_button("8", 46, 46, 16)
	_style_counter(deck_counter, GREEN)
	deck_counter.tooltip_text = "Technique draw pile - tap to view piles"
	deck_counter.pressed.connect(_show_piles)
	arow.add_child(deck_counter)
	reroll_button = Button.new()
	reroll_button.custom_minimum_size = Vector2(0, 46)
	reroll_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reroll_button.add_theme_font_size_override("font_size", 16)
	reroll_button.add_theme_color_override("font_color", Color("#fff5df"))
	reroll_button.add_theme_stylebox_override("normal", _panel_style(Color("#986d2d"), 9, 6))
	reroll_button.add_theme_stylebox_override("hover", _panel_style(Color("#b0843e"), 9, 6))
	reroll_button.add_theme_stylebox_override("pressed", _panel_style(Color("#7a5522"), 9, 6))
	reroll_button.add_theme_stylebox_override("disabled", _panel_style(Color("#4a3a22"), 9, 6))
	reroll_button.tooltip_text = "Rerolls every unlocked die. Locked dice keep their faces."
	reroll_button.pressed.connect(_on_reroll_pressed)
	arow.add_child(reroll_button)
	end_turn_button = Button.new()
	end_turn_button.text = "END TURN"
	end_turn_button.custom_minimum_size = Vector2(0, 46)
	end_turn_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	end_turn_button.add_theme_font_size_override("font_size", 16)
	end_turn_button.add_theme_color_override("font_color", Color("#fff5df"))
	end_turn_button.add_theme_stylebox_override("normal", _panel_style(Color("#5a6f7c"), 9, 6))
	end_turn_button.add_theme_stylebox_override("hover", _panel_style(Color("#6d8493"), 9, 6))
	end_turn_button.add_theme_stylebox_override("pressed", _panel_style(Color("#495a66"), 9, 6))
	end_turn_button.add_theme_stylebox_override("disabled", _panel_style(Color("#39444b"), 9, 6))
	end_turn_button.tooltip_text = "Play cards, then end your turn. The enemy acts next."
	end_turn_button.pressed.connect(_on_end_turn_pressed)
	arow.add_child(end_turn_button)
	var reroll_box := PanelContainer.new()
	reroll_box.custom_minimum_size = Vector2(46, 46)
	reroll_box.add_theme_stylebox_override("panel", _panel_style(RED, 9, 3))
	reroll_box.tooltip_text = "Rerolls remaining this turn"
	reroll_counter_label = _label("2", 16, Color("#fff5df"))
	reroll_counter_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	reroll_counter_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	reroll_box.add_child(reroll_counter_label)
	arow.add_child(reroll_box)

	# --- battle log strip ---
	log_label = Label.new()
	log_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	log_label.add_theme_font_size_override("font_size", 10)
	log_label.add_theme_color_override("font_color", DIM)
	log_label.custom_minimum_size.y = 40
	log_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(log_label)

	# --- rapid arts hand ---
	var hhead := HBoxContainer.new()
	root.add_child(hhead)
	hhead.add_child(_label("RAPID ARTS", 12, GOLD))
	var hspacer := Control.new()
	hspacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hhead.add_child(hspacer)
	hhead.add_child(_label("drag a card up to play it", 10, DIM))
	rapid_row = HBoxContainer.new()
	rapid_row.alignment = BoxContainer.ALIGNMENT_CENTER
	rapid_row.add_theme_constant_override("separation", 10)
	rapid_row.custom_minimum_size.y = 136
	root.add_child(rapid_row)

	_build_dice_world()


# ================================================================ 3D DICE FIELD


func _build_dice_world() -> void:
	var world := Node3D.new()
	dice_viewport.add_child(world)
	dice_camera = Camera3D.new()
	dice_camera.position = Vector3(0, 0, 7.4)
	dice_camera.current = true
	dice_camera.fov = 42
	world.add_child(dice_camera)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-35, -25, 0)
	light.light_energy = 1.5
	world.add_child(light)
	var fill := OmniLight3D.new()
	fill.position = Vector3(3, 2, 4)
	fill.light_energy = 0.7
	world.add_child(fill)
	for i in CombatScript.DICE_COUNT:
		var die := _make_3d_die()
		die.position = Vector3((i - 2) * 1.4, randf_range(-0.12, 0.12), 0)
		world.add_child(die)
		dice_nodes.append(die)
		# gold halo ring, shown only while the die is locked (fixed position,
		# so it does not tumble with the die)
		var ring := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 0.72
		torus.outer_radius = 0.88
		ring.mesh = torus
		var ring_mat := StandardMaterial3D.new()
		ring_mat.albedo_color = GOLD
		ring_mat.emission_enabled = true
		ring_mat.emission = GOLD
		ring_mat.emission_energy_multiplier = 1.1
		ring.material_override = ring_mat
		ring.position = Vector3(die.position.x, die.position.y, -0.52)
		ring.visible = false
		world.add_child(ring)
		die_rings.append(ring)


func _make_3d_die() -> Node3D:
	var root := Node3D.new()
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(1, 1, 1)
	mesh.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = DIE_COLOR
	mat.roughness = 0.35
	mat.metallic = 0.05
	mesh.material_override = mat
	root.add_child(mesh)
	die_meshes.append(mesh)
	return root


func _replace_die_pips(die: Node3D, face: int) -> void:
	for child in die.get_children():
		if child is MeshInstance3D and child.mesh is SphereMesh:
			child.free()
	# the +z face shows the rolled value; the other five get plausible faces
	var faces := [
		{"normal": Vector3(0, 0, 1), "right": Vector3(1, 0, 0), "up": Vector3(0, 1, 0), "value": face},
		{"normal": Vector3(0, 0, -1), "right": Vector3(-1, 0, 0), "up": Vector3(0, 1, 0), "value": 7 - face},
		{"normal": Vector3(1, 0, 0), "right": Vector3(0, 0, -1), "up": Vector3(0, 1, 0), "value": ((face + 1) % 6) + 1},
		{"normal": Vector3(-1, 0, 0), "right": Vector3(0, 0, 1), "up": Vector3(0, 1, 0), "value": ((face + 3) % 6) + 1},
		{"normal": Vector3(0, 1, 0), "right": Vector3(1, 0, 0), "up": Vector3(0, 0, -1), "value": ((face + 2) % 6) + 1},
		{"normal": Vector3(0, -1, 0), "right": Vector3(1, 0, 0), "up": Vector3(0, 0, 1), "value": ((face + 4) % 6) + 1},
	]
	for f in faces:
		for p in PIP_LAYOUT[int(f.value)]:
			var pip := MeshInstance3D.new()
			var sphere := SphereMesh.new()
			sphere.radius = 0.07
			sphere.height = 0.14
			pip.mesh = sphere
			var pm := StandardMaterial3D.new()
			pm.albedo_color = PIP
			pm.roughness = 0.5
			pip.material_override = pm
			pip.position = f.normal * 0.505 + f.right * p.x + f.up * p.y
			die.add_child(pip)


func _animate_die_roll(i: int) -> void:
	if combat == null or i >= dice_nodes.size():
		return
	var die: Node3D = dice_nodes[i]
	_replace_die_pips(die, int(combat.faces[i]))
	var spin := Vector3(TAU * 2.2, TAU * 2.6, TAU * 1.9)
	var settle := Vector3(randf_range(-0.10, 0.10), randf_range(-0.10, 0.10), randf_range(-0.10, 0.10))
	var tween := create_tween()
	tween.tween_property(die, "rotation", spin, 0.42).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_property(die, "rotation", settle, 0.30).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _animate_all_dice() -> void:
	for i in range(dice_nodes.size()):
		_animate_die_roll(i)


func _animate_unlocked_dice() -> void:
	if combat == null:
		return
	for i in range(dice_nodes.size()):
		if i < combat.locked.size() and not bool(combat.locked[i]):
			_animate_die_roll(i)


func _animate_dice_changes(before: Array) -> void:
	# For effects that MAY reroll dice (e.g. a rapid art). If anything changed,
	# animate every unlocked die - including ones that landed on the same face,
	# since they were physically rerolled.
	if combat == null:
		return
	for i in range(before.size()):
		if int(before[i]) != int(combat.faces[i]):
			_animate_unlocked_dice()
			return


func _set_die_tint(i: int) -> void:
	if i >= die_meshes.size() or combat == null:
		return
	var mesh: MeshInstance3D = die_meshes[i]
	var mat: StandardMaterial3D = mesh.material_override
	var locked := bool(combat.locked[i])
	if locked:
		mat.albedo_color = LOCK_TINT
		mat.emission_enabled = true
		mat.emission = Color("#b97f1e")
		mat.emission_energy_multiplier = 0.6
	else:
		mat.albedo_color = DIE_COLOR
		mat.emission_enabled = false
	if i < die_rings.size():
		var ring: MeshInstance3D = die_rings[i]
		ring.visible = locked


func _on_dice_area_input(event: InputEvent) -> void:
	var pressed := false
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		pressed = mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT
	elif event is InputEventScreenTouch:
		pressed = (event as InputEventScreenTouch).pressed
	if not pressed:
		return
	var idx := _die_at_x(dice_area.get_local_mouse_position().x)
	if idx >= 0:
		_toggle_die_lock(idx)


func _die_at_x(local_x: float) -> int:
	# Map a click x onto the nearest die by projecting each die to screen space.
	# Deterministic 2D hit-testing - no 3D physics picking required.
	if dice_camera == null or dice_nodes.is_empty():
		return -1
	var width := maxf(dice_area.size.x, 1.0)
	var fx := local_x / width
	var best := -1
	var best_dist := 999.0
	for i in range(dice_nodes.size()):
		var die: Node3D = dice_nodes[i]
		var screen_pos: Vector2 = dice_camera.unproject_position(die.global_position)
		var dfx := screen_pos.x / float(maxi(dice_viewport.size.x, 1))
		var d := absf(dfx - fx)
		if d < best_dist:
			best_dist = d
			best = i
	return best


func _toggle_die_lock(index: int) -> void:
	if combat == null or combat.battle_over:
		return
	if index < 0 or index >= combat.locked.size():
		return
	combat.set_die_locked(index, not bool(combat.locked[index]))
	_refresh()


# ================================================================ REFRESH


func _refresh() -> void:
	if combat == null:
		return
	hp_text.text = "%d / %d HP" % [int(combat.player_hp), int(combat.player_max_hp)]
	hp_bar.max_value = int(combat.player_max_hp)
	hp_bar.value = int(combat.player_hp)

	var lvl := int(combat.fatigue_level())
	var ftext := "Fatigue L%d  •  %d cards played" % [lvl, int(combat.fatigue_cards)]
	match lvl:
		0:
			ftext += "  (next at %d)" % int(CombatScript.FATIGUE_L1_CARDS)
			fatigue_label.add_theme_color_override("font_color", IVORY)
		1:
			ftext += "  (next at %d)" % int(CombatScript.FATIGUE_L2_CARDS)
			fatigue_label.add_theme_color_override("font_color", GOLD)
		2:
			ftext += "  (next at %d)" % int(CombatScript.FATIGUE_L3_CARDS)
			fatigue_label.add_theme_color_override("font_color", Color("#e08a4a"))
		_:
			ftext += "  - rest to reset!"
			fatigue_label.add_theme_color_override("font_color", RED)
	fatigue_label.text = ftext
	fatigue_bar.value = mini(int(combat.fatigue_cards), 12)

	enemy_intent.text = _intent_text()
	enemy_name_label.text = combat.enemy_name()
	enemy_hp_bar.max_value = int(combat.enemy_max_hp)
	enemy_hp_bar.value = maxi(int(combat.enemy_hp), 0)
	var st: Array = []
	if int(combat.enemy_strength) > 0:
		st.append("STR +%d" % int(combat.enemy_strength))
	if int(combat.enemy_burn) > 0:
		st.append("BURN %d" % int(combat.enemy_burn))
	if bool(combat.enemy_stunned):
		st.append("STUNNED")
	if int(combat.enemy_block) > 0:
		st.append("BLOCK %d" % int(combat.enemy_block))
	enemy_status.text = "  •  ".join(st)

	deck_counter.text = str(int(combat.draw_pile.size()))
	reroll_counter_label.text = str(int(combat.rerolls_left))
	reroll_button.text = "REROLL  (%d)" % int(combat.rerolls_left)
	reroll_button.disabled = bool(combat.battle_over) or int(combat.rerolls_left) <= 0
	end_turn_button.disabled = bool(combat.battle_over)

	var locked_vals: Array = []
	for i in range(combat.locked.size()):
		if bool(combat.locked[i]):
			locked_vals.append(str(int(combat.faces[i])))
	if locked_vals.is_empty():
		dice_caption.text = "tap a die to lock it"
	else:
		dice_caption.text = "LOCKED: " + " ".join(locked_vals) + "   (tap again to unlock)"

	for i in range(dice_nodes.size()):
		_set_die_tint(i)

	_rebuild_locked_row()
	_rebuild_tech_rail()
	_rebuild_rapid_row()
	log_label.text = combat.get_recent_logs(3)


func _intent_text() -> String:
	if combat == null or combat.intent.is_empty():
		return ""
	var t := "Next: " + str(combat.intent.get("name", "?"))
	var parts: Array = []
	var dmg := int(combat.intent.get("damage", 0))
	if dmg > 0:
		var shown := dmg + int(combat.enemy_strength)
		var times := int(combat.intent.get("times", 1))
		if times > 1:
			parts.append("%d x %d dmg" % [shown, times])
		else:
			parts.append("%d dmg" % shown)
	if combat.intent.has("block"):
		parts.append("%d block" % int(combat.intent["block"]))
	if combat.intent.has("strength"):
		parts.append("+%d str" % int(combat.intent["strength"]))
	if combat.intent.has("heal"):
		parts.append("heal %d" % int(combat.intent["heal"]))
	if parts.is_empty():
		parts.append("...")
	return t + " (" + ", ".join(parts) + ")"


func _rebuild_locked_row() -> void:
	for c in locked_row.get_children():
		c.hide()
		c.queue_free()
	if combat == null:
		return
	for i in range(combat.locked.size()):
		if bool(combat.locked[i]):
			var idx := int(i)
			var chip := _menu_button("%d  unlock" % int(combat.faces[i]), 84, 28, 11)
			chip.pressed.connect(func(): _toggle_die_lock(idx))
			locked_row.add_child(chip)
	if locked_row.get_child_count() == 0:
		locked_row.add_child(_label("tap dice to lock them", 10, Color("#e2c28b")))


func _rebuild_tech_rail() -> void:
	for c in tech_rail.get_children():
		c.hide()
		c.queue_free()
	if combat == null:
		return
	for i in range(combat.hand.size()):
		var idx := int(i)
		var card_id := str(combat.hand[i])
		var def: Dictionary = tech_map.get(card_id, {})
		var playable := bool(combat.can_play(idx))
		var slot := PanelContainer.new()
		slot.custom_minimum_size = Vector2(0, 96)
		slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slot.mouse_filter = Control.MOUSE_FILTER_STOP
		if playable:
			slot.add_theme_stylebox_override("panel", _panel_style(Color("#5a503d"), 7, 5))
		else:
			slot.add_theme_stylebox_override("panel", _panel_style(Color("#3a3630"), 7, 5))
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 2)
		slot.add_child(col)
		var nlabel := _label(str(def.get("name", card_id)), 11, Color("#fff0b9") if playable else DIM)
		nlabel.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		nlabel.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(nlabel)
		var req_row := HBoxContainer.new()
		req_row.alignment = BoxContainer.ALIGNMENT_CENTER
		req_row.add_theme_constant_override("separation", 3)
		col.add_child(req_row)
		_fill_req_faces(req_row, def.get("req", {}))
		var effect_txt := str(def.get("text", ""))
		if int(combat.card_bonus.get(card_id, 0)) > 0:
			effect_txt += " (+%d this battle)" % int(combat.card_bonus[card_id])
		var etext := _label(effect_txt, 9, IVORY if playable else DIM)
		etext.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(etext)
		var flabel := _label("+1 fatigue", 8, DIM)
		flabel.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(flabel)
		slot.gui_input.connect(func(event: InputEvent): _on_tech_input(event, idx))
		tech_rail.add_child(slot)
	if tech_rail.get_child_count() == 0:
		tech_rail.add_child(_label("no techniques in hand", 10, DIM))


func _fill_req_faces(parent: Control, req: Dictionary) -> void:
	var kind := str(req.get("kind", ""))
	var letter_faces: Array = []
	var number_faces: Array = []
	match kind:
		"pair":
			letter_faces = ["A", "A"]
		"two_pair":
			letter_faces = ["A", "A", "B", "B"]
		"triple":
			letter_faces = ["A", "A", "A"]
		"quad":
			letter_faces = ["A", "A", "A", "A"]
		"quint":
			letter_faces = ["A", "A", "A", "A", "A"]
		"full_house":
			letter_faces = ["A", "A", "A", "B", "B"]
		"short_straight":
			number_faces = [1, 2, 3, 4]
		"long_straight":
			number_faces = [2, 3, 4, 5, 6]
		"count":
			for i in int(req.get("n", 2)):
				number_faces.append(int(req.get("face", 6)))
		"single":
			letter_faces = ["?"]
		_:
			parent.add_child(_label(DiceText.req_text(req), 9, DIM))
			return
	for v in number_faces:
		var t := TextureRect.new()
		t.texture = _mini_face_tex(int(v))
		t.custom_minimum_size = Vector2(16, 16)
		t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		t.stretch_mode = TextureRect.STRETCH_SCALE
		parent.add_child(t)
	for letter in letter_faces:
		var holder := PanelContainer.new()
		holder.custom_minimum_size = Vector2(16, 16)
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_theme_stylebox_override("panel", _panel_style(GOLD, 3, 0))
		var l := _label(str(letter), 10, Color("#3a2d14"))
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		holder.add_child(l)
		parent.add_child(holder)


func _rebuild_rapid_row() -> void:
	dragging_card = null
	dragging_index = -1
	for c in rapid_row.get_children():
		c.hide()
		c.queue_free()
	if combat == null:
		return
	for i in range(combat.rapid_hand.size()):
		var idx := int(i)
		var card_id := str(combat.rapid_hand[i])
		var def: Dictionary = rapid_map.get(card_id, {})
		var playable := bool(combat.can_play_rapid(idx))
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(112, 132)
		card.mouse_filter = Control.MOUSE_FILTER_STOP
		var accent := Color("#54718c")
		if bool(def.get("exhaust", false)):
			accent = Color("#8f493b")
		if playable:
			card.add_theme_stylebox_override("panel", _panel_style(accent, 8, 6))
		else:
			card.add_theme_stylebox_override("panel", _panel_style(Color("#3a3630"), 8, 6))
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 2)
		card.add_child(col)
		var cost := _label("✦ %d" % int(def.get("cost", 1)), 9, Color("#fff0b9") if playable else DIM)
		cost.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		col.add_child(cost)
		var t := _label(str(def.get("name", card_id)), 11, Color.WHITE if playable else DIM)
		t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		t.size_flags_vertical = Control.SIZE_EXPAND_FILL
		t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(t)
		var d := _label(str(def.get("text", "")), 9, IVORY if playable else DIM)
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(d)
		if bool(def.get("exhaust", false)):
			var ex := _label("EXHAUST", 8, Color("#e8a79d"))
			ex.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			col.add_child(ex)
		card.gui_input.connect(func(event: InputEvent): _on_rapid_input(event, card, idx))
		rapid_row.add_child(card)
	if rapid_row.get_child_count() == 0:
		rapid_row.add_child(_label("no rapid arts in hand", 10, DIM))


# ================================================================ INPUT


func _on_reroll_pressed() -> void:
	if combat == null or combat.battle_over:
		return
	if int(combat.rerolls_left) <= 0:
		return
	var before: Array = combat.faces.duplicate()
	combat.reroll_unlocked()
	var changed := 0
	for i in range(before.size()):
		if int(before[i]) != int(combat.faces[i]):
			changed += 1
	if changed > 0:
		combat.note("Rerolled %d unlocked dice." % changed)
	else:
		combat.note("Every die was locked - nothing to reroll.")
	_animate_unlocked_dice()
	_refresh()


func _on_end_turn_pressed() -> void:
	_end_turn()


func _end_turn() -> void:
	if combat == null or combat.battle_over:
		return
	combat.end_player_turn()
	if not bool(combat.battle_over):
		# A new turn re-rolls all five dice, so animate all five - not just the
		# ones whose face value happened to change.
		_animate_all_dice()
	_refresh()


func _on_tech_input(event: InputEvent, idx: int) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed:
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_play_tech(idx)
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			_show_tech_details(idx)
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_play_tech(idx)


func _play_tech(idx: int) -> void:
	if combat == null or combat.battle_over:
		return
	if not bool(combat.can_play(idx)):
		return
	var before: Array = combat.faces.duplicate()
	if combat.play_card(idx):
		_animate_dice_changes(before)
		_refresh()


func _on_rapid_input(event: InputEvent, card: Control, index: int) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				dragging_card = card
				dragging_index = index
				card.z_index = 50
			elif dragging_card == card:
				_finish_drag()
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			dragging_card = card
			dragging_index = index
			card.z_index = 50
		elif dragging_card == card:
			_finish_drag()
	elif event is InputEventMouseMotion and dragging_card == card:
		card.global_position = get_global_mouse_position() - card.size * 0.5


func _finish_drag() -> void:
	var card := dragging_card
	var index := dragging_index
	dragging_card = null
	dragging_index = -1
	if card == null or not is_instance_valid(card):
		return
	card.z_index = 0
	var play_y := rapid_row.get_global_rect().position.y - 24.0
	if combat != null and not bool(combat.battle_over) and get_global_mouse_position().y < play_y:
		var before: Array = combat.faces.duplicate()
		if bool(combat.can_play_rapid(index)) and bool(combat.play_rapid(index)):
			_animate_dice_changes(before)
			_refresh()
			return
	card.position = Vector2.ZERO
	rapid_row.queue_sort()
	_refresh()


# ================================================================ SPRITES + MINI DICE FACES


func _enemy_texture(index: int) -> Texture2D:
	# Small procedural pixel-art Roman soldier, generated at runtime.
	var img := Image.create(96, 128, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var skin := Color("#d6a078")
	var armor_colors: Array = [Color("#9a3431"), Color("#5a6f7c"), Color("#9a7b36")]
	var armor: Color = armor_colors[index % 3]
	var dark := Color("#332b2a")
	_rect(img, Rect2i(29, 9, 38, 34), Color("#c7b9a1"))
	_rect(img, Rect2i(35, 15, 26, 24), skin)
	_rect(img, Rect2i(31, 4, 34, 8), GOLD)
	_rect(img, Rect2i(25, 33, 46, 42), armor)
	_rect(img, Rect2i(18, 40, 18, 47), dark)
	_rect(img, Rect2i(60, 40, 18, 47), dark)
	_rect(img, Rect2i(33, 75, 13, 38), dark)
	_rect(img, Rect2i(51, 75, 13, 38), dark)
	_rect(img, Rect2i(13, 42, 12, 7), GOLD)
	_rect(img, Rect2i(71, 42, 12, 7), GOLD)
	_rect(img, Rect2i(46, 47, 4, 26), Color("#d9c9a5"))
	_rect(img, Rect2i(28, 113, 20, 7), Color("#5a4537"))
	_rect(img, Rect2i(48, 113, 20, 7), Color("#5a4537"))
	return ImageTexture.create_from_image(img)


func _rect(img: Image, r: Rect2i, c: Color) -> void:
	img.fill_rect(r, c)


func _mini_face_tex(value: int) -> Texture2D:
	if mini_face_cache.has(value):
		return mini_face_cache[value]
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	img.fill(DIE_COLOR)
	var tl := Vector2i(4, 4)
	var tr := Vector2i(11, 4)
	var c := Vector2i(8, 8)
	var bl := Vector2i(4, 11)
	var br := Vector2i(11, 11)
	var ml := Vector2i(4, 8)
	var mr := Vector2i(11, 8)
	var positions: Array = []
	match value:
		1:
			positions = [c]
		2:
			positions = [tl, br]
		3:
			positions = [tl, c, br]
		4:
			positions = [tl, tr, bl, br]
		5:
			positions = [tl, tr, c, bl, br]
		_:
			positions = [tl, tr, ml, mr, bl, br]
	for p in positions:
		img.fill_rect(Rect2i(int(p.x) - 1, int(p.y) - 1, 3, 3), PIP)
	var tex := ImageTexture.create_from_image(img)
	mini_face_cache[value] = tex
	return tex


# ================================================================ HELPERS


func _label(text: String, font_size: int, color: Color = IVORY) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	return l


func _menu_button(text_value: String, w: float, h: float, font: int) -> Button:
	var b := Button.new()
	b.text = text_value
	b.custom_minimum_size = Vector2(w, h)
	b.add_theme_font_size_override("font_size", font)
	b.add_theme_color_override("font_color", IVORY)
	b.add_theme_stylebox_override("normal", _panel_style(Color("#3a3d43"), 7, 3))
	b.add_theme_stylebox_override("hover", _panel_style(Color("#4a4d55"), 7, 3))
	b.add_theme_stylebox_override("pressed", _panel_style(Color("#2a2d33"), 7, 3))
	b.add_theme_stylebox_override("disabled", _panel_style(Color("#26282d"), 7, 3))
	b.add_theme_color_override("font_disabled_color", DIM)
	return b


func _style_counter(b: Button, color: Color) -> void:
	b.add_theme_stylebox_override("normal", _panel_style(color, 9, 3))
	b.add_theme_stylebox_override("hover", _panel_style(color.lightened(0.15), 9, 3))
	b.add_theme_stylebox_override("pressed", _panel_style(color.darkened(0.2), 9, 3))
	b.add_theme_stylebox_override("disabled", _panel_style(color.darkened(0.4), 9, 3))


func _panel_style(color: Color, radius: int, margin: int = 10) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_left = radius
	sb.corner_radius_bottom_right = radius
	sb.content_margin_left = margin
	sb.content_margin_right = margin
	sb.content_margin_top = margin
	sb.content_margin_bottom = margin
	return sb


func _style_progress(bar: ProgressBar, fill: Color, track: Color) -> void:
	var bg := StyleBoxFlat.new()
	bg.bg_color = track
	bg.corner_radius_top_left = 5
	bg.corner_radius_top_right = 5
	bg.corner_radius_bottom_left = 5
	bg.corner_radius_bottom_right = 5
	var fg := StyleBoxFlat.new()
	fg.bg_color = fill
	fg.corner_radius_top_left = 5
	fg.corner_radius_top_right = 5
	fg.corner_radius_bottom_left = 5
	fg.corner_radius_bottom_right = 5
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fg)


# ================================================================ RUN FLOW


func _start_battle() -> void:
	var fight_id := str(fights[fight_index])
	var player_cfg := {
		"max_hp": int(run_cfg.get("player", {}).get("max_hp", 50)),
		"hp": player_hp,
	}
	combat = CombatScript.new(enemy_map[fight_id], run_deck, player_cfg, -1, tech_map)
	combat.rapid_map = rapid_map
	combat.rapid_deck_ids = rapid_run_deck.duplicate()
	combat.battle_ended.connect(_on_battle_end)
	combat.start_battle()
	enemy_sprite.texture = _enemy_texture(fight_index)
	for i in range(dice_nodes.size()):
		_animate_die_roll(i)
	_refresh()


func _on_battle_end(won: bool) -> void:
	_refresh()
	if not won:
		await get_tree().create_timer(0.8).timeout
		_show_defeat()
		return
	player_hp = int(combat.player_hp)
	var max_hp := int(run_cfg.get("player", {}).get("max_hp", 50))
	player_hp = mini(player_hp + int(run_cfg.get("player", {}).get("heal_between", 10)), max_hp)
	await get_tree().create_timer(0.8).timeout
	if fight_index + 1 >= fights.size():
		_show_run_victory()
	else:
		_show_reward()


func _pick_reward(id: String) -> void:
	if id != "":
		run_deck.append(id)
	_clear_overlay()
	fight_index += 1
	_start_battle()


func _restart_run() -> void:
	_clear_overlay()
	run_deck = (run_cfg.get("starting_deck", [])).duplicate()
	fight_index = 0
	player_hp = int(run_cfg.get("player", {}).get("max_hp", 50))
	_start_battle()


func _roll_rewards(n: int) -> Array:
	var ids: Array = []
	for k in tech_map:
		ids.append(k)
	var out: Array = []
	for i in n:
		if ids.is_empty():
			break
		var pick := ui_rng.randi_range(0, ids.size() - 1)
		out.append(tech_map[ids[pick]])
		ids.remove_at(pick)
	return out


# ================================================================ OVERLAYS


func _show_overlay(title: String, body: String, buttons: Array) -> void:
	_clear_overlay()
	overlay = Control.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(overlay)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(430, 0)
	center.add_child(panel)
	panel.add_theme_stylebox_override("panel", _panel_style(Color("#29251f"), 12, 16))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	var title_l := _label(title, 17, GOLD)
	title_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(title_l)
	var body_l := _label(body, 12)
	body_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body_l.custom_minimum_size = Vector2(390, 0)
	v.add_child(body_l)
	for entry in buttons:
		var btn := Button.new()
		btn.text = str(entry.get("text", "?"))
		btn.custom_minimum_size = Vector2(0, 40)
		btn.add_theme_font_size_override("font_size", 13)
		btn.add_theme_color_override("font_color", Color("#fff5df"))
		btn.add_theme_stylebox_override("normal", _panel_style(Color("#986d2d"), 8, 6))
		btn.add_theme_stylebox_override("hover", _panel_style(Color("#b0843e"), 8, 6))
		btn.add_theme_stylebox_override("pressed", _panel_style(Color("#7a5522"), 8, 6))
		btn.pressed.connect(entry.get("cb", Callable()))
		v.add_child(btn)


func _clear_overlay() -> void:
	if overlay != null:
		overlay.queue_free()
		overlay = null


func _show_help() -> void:
	var body := "Each turn 5 dice roll themselves. Tap dice to lock them; REROLL rerolls every unlocked die (2 per turn) - locked dice keep their faces.\n\nTap a Technique whose requirement your dice satisfy. Dice are shared: one good roll can fuel several cards. Right-click a technique for details.\n\nDrag a Rapid Art up from the hand to play it. Rapid arts need no dice but add fatigue; some Exhaust for the rest of the battle.\n\nEvery card adds Fatigue: at 5 cards played your damage halves, at 8 you take +50% damage, at 12 you cannot act. End a turn with no cards played to fully reset Fatigue.\n\nResize the window (or press F11) to zoom the whole interface - it scales cleanly.\n\nHP persists between fights."
	_show_overlay("CAESAR'S FATE - combat prototype", body, [
		{"text": "Fortune favours the bold", "cb": _clear_overlay},
	])


func _show_defeat() -> void:
	_show_overlay("SIC SEMPER TYRANNIS", "Your ambition ends on cold marble. (Fell at fight %d of %d)" % [fight_index + 1, fights.size()], [
		{"text": "Try again", "cb": _restart_run},
	])


func _show_run_victory() -> void:
	var body := "Cassius lies broken. The crown gleams at your feet - do you dare take it?\n\nRun complete. Final HP %d/%d. Deck size %d." % [
		player_hp, int(run_cfg.get("player", {}).get("max_hp", 50)), run_deck.size()
	]
	_show_overlay("VENI. VIDI. VICI.", body, [
		{"text": "New run", "cb": _restart_run},
	])


func _show_reward() -> void:
	var options := _roll_rewards(3)
	var buttons: Array = []
	for def in options:
		var def_id := str(def.get("id", ""))
		var btn_text := "%s  [%s]\n%s" % [
			str(def.get("name", "?")), DiceText.req_text(def.get("req", {})), str(def.get("text", ""))
		]
		buttons.append({"text": btn_text, "cb": func(): _pick_reward(def_id)})
	buttons.append({"text": "Take nothing. Pride suffices.", "cb": func(): _pick_reward("")})
	_show_overlay("SPOILS OF BATTLE", "Choose a Technique to add to your deck.", buttons)


func _show_settings() -> void:
	_show_overlay("SETTINGS", "Battle paused.\n\nWindow: resize it, or press F11 for fullscreen. The interface scales with the window.", [
		{"text": "How to play", "cb": _show_help},
		{"text": "Restart run", "cb": _restart_run},
		{"text": "Close", "cb": _clear_overlay},
	])


func _show_backpack() -> void:
	var exhausted := 0
	if combat != null:
		exhausted = int(combat.rapid_exhaust_pile.size())
	var body := "Consumables and artifacts will live here once shops exist.\n\nFor now you carry only your ambition.\n\nRapid arts exhausted this battle: %d" % exhausted
	_show_overlay("BACKPACK", body, [
		{"text": "Close", "cb": _clear_overlay},
	])


func _show_piles() -> void:
	if combat == null:
		return
	var draw_names: Array = []
	for id in combat.draw_pile:
		draw_names.append(str(tech_map.get(str(id), {}).get("name", id)))
	var discard_names: Array = []
	for id in combat.discard_pile:
		discard_names.append(str(tech_map.get(str(id), {}).get("name", id)))
	var draw_txt := "-" if draw_names.is_empty() else ", ".join(draw_names)
	var discard_txt := "-" if discard_names.is_empty() else ", ".join(discard_names)
	var body := "Draw pile (%d):\n%s\n\nDiscard pile (%d):\n%s" % [
		draw_names.size(), draw_txt, discard_names.size(), discard_txt
	]
	_show_overlay("CARD PILES", body, [
		{"text": "Close", "cb": _clear_overlay},
	])


func _show_tech_details(idx: int) -> void:
	if combat == null or idx < 0 or idx >= combat.hand.size():
		return
	var card_id := str(combat.hand[idx])
	var def: Dictionary = tech_map.get(card_id, {})
	var body := "%s\n\nRequirement: %s\n\n%s\n\nAdds 1 fatigue per play. Dice are shared and never consumed." % [
		str(def.get("name", card_id)), DiceText.req_text(def.get("req", {})), str(def.get("text", ""))
	]
	_show_overlay("TECHNIQUE", body, [
		{"text": "Close", "cb": _clear_overlay},
	])
