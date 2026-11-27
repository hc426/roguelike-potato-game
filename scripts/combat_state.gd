class_name CombatState
extends RefCounted
## Pure battle logic for the combat prototype: dice, techniques, fatigue, enemy AI.
## Deliberately UI-free and scene-tree-free, so the same class is driven by
## scripts/main.gd (the real game) and tests/sim.gd (headless balance sim).
##
## DESIGN DECISIONS baked in here (all reversible, see README):
##   - Dice are shared: playing a card does NOT consume dice. One roll can fuel
##     several cards; Fatigue is the counterweight to pair-spam.
##   - Fatigue counts cards played across the whole battle (cumulative), with
##     a full reset when you end a turn having played nothing ("rest").
##   - Hand is discarded at end of turn; you draw a fresh HAND_SIZE each turn.
##   - Block (player and enemy) resets at the start of the owner's turn.
##   - Burn ticks at the start of the enemy's turn and decays by BURN_DECAY.

signal battle_ended(victory: bool)

# --- Tuning knobs (placeholder balance; change freely) ---
const DICE_COUNT := 5
const REROLLS_PER_TURN := 2
const HAND_SIZE := 5
const RAPID_HAND_SIZE := 3  # rapid arts are a separate, smaller hand

const FATIGUE_L1_CARDS := 5   # cumulative cards played: damage dealt halved from the next card on
const FATIGUE_L2_CARDS := 8   # + damage taken increased
const FATIGUE_L3_CARDS := 12  # cannot play cards at all
const FATIGUE_L1_MULT := 0.5
const FATIGUE_L2_TAKEN_MULT := 1.5
const BURN_DECAY := 1

const Dice := preload("res://scripts/dice_eval.gd")

var rng := RandomNumberGenerator.new()
var tech_map: Dictionary = {}

# --- enemy state ---
var enemy_def: Dictionary = {}
var enemy_max_hp := 0
var enemy_hp := 0
var enemy_block := 0
var enemy_strength := 0
var enemy_burn := 0
var enemy_stunned := false
var intent: Dictionary = {}
var _last_move_index := -1

# --- player state ---
var player_max_hp := 50
var player_hp := 50
var player_block := 0
var player_strength := 0
var fatigue_cards := 0
var cards_played_this_turn := 0

# --- deck state (cards are referenced by technique id) ---
var deck_ids: Array = []
var draw_pile: Array = []
var discard_pile: Array = []
var hand: Array = []
var card_bonus: Dictionary = {}  # technique id -> bonus damage for the rest of the battle

# --- rapid arts (support cards: no dice requirement, cost fatigue) ---
# main.gd sets rapid_map + rapid_deck_ids before start_battle(); if left empty
# the whole rapid-arts system stays inert (the headless sim relies on this).
var rapid_map: Dictionary = {}
var rapid_deck_ids: Array = []
var rapid_draw: Array = []
var rapid_discard: Array = []
var rapid_exhaust_pile: Array = []
var rapid_hand: Array = []

# --- dice state ---
var faces: Array = []   # values 1..6
var locked: Array = []  # bools
var rerolls_left := 0

var turn_number := 0
var battle_over := false
var victory := false
var log_lines: Array = []


func _init(enemy_def_in: Dictionary, deck_ids_in: Array, player_cfg: Dictionary, rng_seed: int = -1, tech_map_in: Dictionary = {}) -> void:
	enemy_def = enemy_def_in
	deck_ids = deck_ids_in.duplicate()
	tech_map = tech_map_in
	player_max_hp = int(player_cfg.get("max_hp", 50))
	player_hp = int(player_cfg.get("hp", player_max_hp))
	enemy_max_hp = int(enemy_def.get("max_hp", 30))
	enemy_hp = enemy_max_hp
	if rng_seed >= 0:
		rng.seed = rng_seed
	else:
		rng.randomize()


func enemy_name() -> String:
	return str(enemy_def.get("name", "Enemy"))


func note(msg: String) -> void:
	log_lines.append(msg)


func get_recent_logs(n: int) -> String:
	var out := ""
	var start_i := maxi(0, log_lines.size() - n)
	for i in range(start_i, log_lines.size()):
		out += str(log_lines[i])
		if i < log_lines.size() - 1:
			out += "\n"
	return out


# ---------------------------------------------------------------- battle flow


func start_battle() -> void:
	draw_pile = _shuffle(deck_ids.duplicate())
	discard_pile = []
	hand = []
	card_bonus = {}
	rapid_draw = _shuffle(rapid_deck_ids.duplicate())
	rapid_discard = []
	rapid_exhaust_pile = []
	rapid_hand = []
	fatigue_cards = 0
	turn_number = 0
	battle_over = false
	victory = false
	enemy_block = 0
	enemy_burn = 0
	enemy_stunned = false
	player_block = 0
	player_strength = 0
	intent = _pick_intent()
	var intro := str(enemy_def.get("intro", ""))
	if intro != "":
		note(intro)
	note("%s blocks your path. (%d HP)" % [enemy_name(), enemy_max_hp])
	start_player_turn()


func start_player_turn() -> void:
	turn_number += 1
	player_block = 0
	cards_played_this_turn = 0
	faces = []
	locked = []
	for i in DICE_COUNT:
		faces.append(rng.randi_range(1, 6))
		locked.append(false)
	rerolls_left = REROLLS_PER_TURN
	note("- Turn %d -" % turn_number)
	draw_to_hand()
	_fill_rapid_hand()


func end_player_turn() -> void:
	if battle_over:
		return
	# Fatigue reset rule: end a turn having played nothing -> full reset.
	if cards_played_this_turn == 0 and fatigue_cards > 0:
		fatigue_cards = 0
		note("You catch your breath. Fatigue resets to 0.")
	for id in hand:
		discard_pile.append(id)
	hand = []
	enemy_turn()
	if battle_over:
		return
	start_player_turn()


func enemy_turn() -> void:
	if battle_over:
		return
	# Burn ticks first and can finish the fight.
	if enemy_burn > 0:
		enemy_hp -= enemy_burn
		note("%s takes %d Burn damage." % [enemy_name(), enemy_burn])
		enemy_burn = maxi(0, enemy_burn - BURN_DECAY)
		if enemy_hp <= 0:
			enemy_hp = 0
			battle_over = true
			victory = true
			note("%s succumbs to the flames!" % enemy_name())
			battle_ended.emit(true)
			return
	# Enemy block wears off just before its own action.
	enemy_block = 0
	if enemy_stunned:
		enemy_stunned = false
		note("%s is stunned and cannot act." % enemy_name())
	else:
		_execute_intent()
		if battle_over:
			return
	intent = _pick_intent()


func _execute_intent() -> void:
	if intent.is_empty():
		return
	var move_name := str(intent.get("name", "Attack"))
	note("%s uses %s!" % [enemy_name(), move_name])
	var hits := int(intent.get("times", 1))
	var dmg := int(intent.get("damage", 0))
	if dmg > 0:
		for i in hits:
			if battle_over:
				return
			damage_player(dmg + enemy_strength)
	if intent.has("block"):
		var block_amt := int(intent["block"])
		enemy_block += block_amt
		note("%s braces. (+%d Block)" % [enemy_name(), block_amt])
	if intent.has("strength"):
		var str_amt := int(intent["strength"])
		enemy_strength += str_amt
		note("%s rallies. (+%d Strength)" % [enemy_name(), str_amt])
	if intent.has("heal"):
		var heal_amt := int(intent["heal"])
		enemy_hp = mini(enemy_hp + heal_amt, enemy_max_hp)
		note("%s recovers %d HP." % [enemy_name(), heal_amt])


func _pick_intent() -> Dictionary:
	var moves: Array = enemy_def.get("moves", [])
	if moves.is_empty():
		return {}
	var total := 0
	for i in moves.size():
		if i == _last_move_index and moves.size() > 1:
			continue
		total += int(moves[i].get("weight", 1))
	var roll := rng.randi_range(1, maxi(total, 1))
	var idx := 0
	for i in moves.size():
		if i == _last_move_index and moves.size() > 1:
			continue
		idx = i
		roll -= int(moves[i].get("weight", 1))
		if roll <= 0:
			break
	_last_move_index = idx
	return moves[idx]


# ---------------------------------------------------------------- dice


func set_die_locked(i: int, is_locked: bool) -> void:
	if i >= 0 and i < locked.size():
		locked[i] = is_locked


func reroll_unlocked() -> bool:
	if battle_over:
		return false
	if rerolls_left <= 0:
		note("No rerolls left this turn.")
		return false
	rerolls_left -= 1
	for i in faces.size():
		if not locked[i]:
			faces[i] = rng.randi_range(1, 6)
	return true


# ---------------------------------------------------------------- cards


func draw_to_hand() -> void:
	while hand.size() < HAND_SIZE:
		if draw_pile.is_empty():
			if discard_pile.is_empty():
				return
			draw_pile = _shuffle(discard_pile)
			discard_pile = []
		hand.append(draw_pile.pop_front())


func draw_cards(n: int) -> void:
	for i in n:
		if draw_pile.is_empty():
			if discard_pile.is_empty():
				note("Nothing left to draw.")
				return
			draw_pile = _shuffle(discard_pile)
			discard_pile = []
		hand.append(draw_pile.pop_front())


func fatigue_level() -> int:
	if fatigue_cards >= FATIGUE_L3_CARDS:
		return 3
	if fatigue_cards >= FATIGUE_L2_CARDS:
		return 2
	if fatigue_cards >= FATIGUE_L1_CARDS:
		return 1
	return 0


func fatigue_text() -> String:
	var lvl := fatigue_level()
	var t := "Fatigue: %d cards played this battle" % fatigue_cards
	match lvl:
		1:
			t += "   [L1: damage dealt halved]"
		2:
			t += "   [L2: damage dealt halved, damage taken +50%]"
		3:
			t += "   [L3: cannot play cards. End turn and rest!]"
		_:
			if fatigue_cards > 0:
				t += "   (rest: end a turn with no cards played)"
	return t


func can_play(hand_index: int) -> bool:
	if battle_over or hand_index < 0 or hand_index >= hand.size():
		return false
	if fatigue_level() >= 3:
		return false
	var card_id := str(hand[hand_index])
	var def: Dictionary = tech_map.get(card_id, {})
	return Dice.satisfies(def.get("req", {}), faces)


func play_card(hand_index: int) -> bool:
	if battle_over or hand_index < 0 or hand_index >= hand.size():
		return false
	var card_id := str(hand[hand_index])
	var def: Dictionary = tech_map.get(card_id, {})
	if not Dice.satisfies(def.get("req", {}), faces):
		return false
	if fatigue_level() >= 3:
		note("Too exhausted to act. (Fatigue Level 3)")
		return false

	note("Played %s." % str(def.get("name", card_id)))
	var bonus := int(card_bonus.get(card_id, 0))
	for e in def.get("effects", []):
		if battle_over:
			break
		_apply_effect(e, card_id, bonus)

	hand.remove_at(hand_index)
	discard_pile.append(card_id)
	cards_played_this_turn += 1
	var fatigue_before := fatigue_cards
	fatigue_cards += 1
	_after_fatigue_gain(fatigue_before)
	return true


func _after_fatigue_gain(before: int) -> void:
	if before < FATIGUE_L1_CARDS and fatigue_cards >= FATIGUE_L1_CARDS:
		note("Fatigue Level 1: your blows lose their edge. (-50% damage dealt)")
	if before < FATIGUE_L2_CARDS and fatigue_cards >= FATIGUE_L2_CARDS:
		note("Fatigue Level 2: you stagger. (+50% damage taken)")
	if before < FATIGUE_L3_CARDS and fatigue_cards >= FATIGUE_L3_CARDS:
		note("Fatigue Level 3: you can barely lift a finger. (cannot play cards)")


func _fill_rapid_hand() -> void:
	if rapid_map.is_empty():
		return
	while rapid_hand.size() < RAPID_HAND_SIZE:
		if rapid_draw.is_empty():
			if rapid_discard.is_empty():
				return
			rapid_draw = _shuffle(rapid_discard)
			rapid_discard = []
		rapid_hand.append(rapid_draw.pop_front())


func can_play_rapid(hand_index: int) -> bool:
	if battle_over or hand_index < 0 or hand_index >= rapid_hand.size():
		return false
	if fatigue_level() >= 3:
		return false
	return true


func play_rapid(hand_index: int) -> bool:
	if not can_play_rapid(hand_index):
		return false
	var card_id := str(rapid_hand[hand_index])
	var def: Dictionary = rapid_map.get(card_id, {})
	var cost := int(def.get("cost", 1))
	note("Rapid Art: %s. (+%d fatigue)" % [str(def.get("name", card_id)), cost])
	for e in def.get("effects", []):
		if battle_over:
			break
		_apply_effect(e, card_id, 0)
	rapid_hand.remove_at(hand_index)
	if bool(def.get("exhaust", false)):
		rapid_exhaust_pile.append(card_id)
		note("%s is Exhausted for the rest of the battle." % str(def.get("name", card_id)))
	else:
		rapid_discard.append(card_id)
	cards_played_this_turn += 1
	var fatigue_before := fatigue_cards
	fatigue_cards += cost
	_after_fatigue_gain(fatigue_before)
	return true


func _apply_effect(e: Dictionary, card_id: String, bonus_dmg: int) -> void:
	var kind := str(e.get("effect", ""))
	var amount := int(e.get("amount", 0))
	match kind:
		"damage":
			var times := int(e.get("times", 1))
			var pierce := bool(e.get("pierce", false))
			for i in times:
				if battle_over:
					return
				deal_damage_to_enemy(amount + bonus_dmg, pierce)
		"block":
			player_block += amount
			note("Gained %d Block." % amount)
		"heal":
			player_hp = mini(player_hp + amount, player_max_hp)
			note("Healed %d HP." % amount)
		"draw":
			draw_cards(amount)
			note("Drew %d card(s)." % amount)
		"strength":
			player_strength += amount
			note("Gained %d Strength." % amount)
		"burn":
			enemy_burn += amount
			note("Applied %d Burn to %s." % [amount, enemy_name()])
		"stun":
			var chance := float(e.get("chance", 1.0))
			if rng.randf() <= chance:
				enemy_stunned = true
				note("%s is Stunned!" % enemy_name())
			else:
				note("%s shakes off the blow." % enemy_name())
		"free_reroll":
			var rolled_any := false
			for i in faces.size():
				if not locked[i]:
					faces[i] = rng.randi_range(1, 6)
					rolled_any = true
			if rolled_any:
				note("Divine favor: your unlocked dice reroll freely.")
		"damage_up_self":
			card_bonus[card_id] = bonus_dmg + amount
			note("%s grows stronger this battle. (+%d damage)" % [str(tech_map.get(card_id, {}).get("name", card_id)), amount])
		_:
			push_error("CombatState: unknown effect kind: " + kind)


# ---------------------------------------------------------------- damage


func deal_damage_to_enemy(base: int, pierce: bool = false) -> void:
	if battle_over or enemy_hp <= 0:
		return
	var dmg := base + player_strength
	if fatigue_level() >= 1:
		dmg = int(dmg * FATIGUE_L1_MULT)
	if not pierce and enemy_block > 0:
		var absorbed := mini(enemy_block, dmg)
		enemy_block -= absorbed
		dmg -= absorbed
		if dmg <= 0:
			note("%s shrugs off the blow." % enemy_name())
			return
	enemy_hp -= dmg
	note("Hit %s for %d damage." % [enemy_name(), dmg])
	if enemy_hp <= 0:
		enemy_hp = 0
		battle_over = true
		victory = true
		note("%s falls!" % enemy_name())
		battle_ended.emit(true)


func damage_player(base: int) -> void:
	if battle_over:
		return
	var dmg := base
	if fatigue_level() >= 2:
		dmg = int(dmg * FATIGUE_L2_TAKEN_MULT)
	if player_block > 0:
		var absorbed := mini(player_block, dmg)
		player_block -= absorbed
		dmg -= absorbed
		if dmg <= 0:
			note("Blocked %s's attack." % enemy_name())
			return
	player_hp -= dmg
	note("%s hits you for %d damage." % [enemy_name(), dmg])
	if player_hp <= 0:
		player_hp = 0
		battle_over = true
		victory = false
		note("You fall. Sic semper tyrannis.")
		battle_ended.emit(false)


# ---------------------------------------------------------------- internal


func _shuffle(arr: Array) -> Array:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
	return arr
