extends SceneTree
## Headless balance sim. Run from the project root:
##   godot --headless --path . -s res://tests/sim.gd
##
## Plays two strategies through the whole 3-fight run many times:
##   pair_spam       - blind rerolls, plays every playable card until Fatigue locks it out
##   fatigue_managed - locks dice toward the best group, plays up to the L1 threshold,
##                     then takes a full rest turn (Fatigue reset)
## If pair_spam's win rate is anywhere near fatigue_managed's, the Fatigue
## numbers in combat_state.gd need tightening. That's the whole point.

const CombatScript := preload("res://scripts/combat_state.gd")
const Data := preload("res://scripts/data_loader.gd")

const RUNS := 300
const MAX_TURNS_PER_BATTLE := 60


func _initialize() -> void:
	print("=== IDES OF MARCH - combat balance sim ===")
	var tech: Dictionary = Data.techniques()
	var enemies: Dictionary = Data.enemies()
	var run: Dictionary = Data.load_json("res://data/run.json")
	var fights: Array = run.get("fights", [])
	var starter: Array = run.get("starting_deck", [])
	var max_hp := int(run.get("player", {}).get("max_hp", 50))
	var heal := int(run.get("player", {}).get("heal_between", 10))

	for strat in ["pair_spam", "fatigue_managed"]:
		var wins := 0
		var turn_sum := 0
		var death_counts := {}
		var battles := 0
		for b in RUNS:
			var rng_seed := 1000 + b
			var deck: Array = starter.duplicate()
			var hp := max_hp
			var death_at := -1
			var verbose := b == 0
			for f in fights.size():
				var combat = CombatScript.new(
					enemies[fights[f]], deck, {"max_hp": max_hp, "hp": hp}, rng_seed + f * 7919, tech
				)
				combat.start_battle()
				_play_battle(combat, strat)
				battles += 1
				turn_sum += combat.turn_number
				if verbose:
					print("--- %s, battle %d vs %s ---" % [strat, f, combat.enemy_name()])
					for line in combat.log_lines:
						print("   " + str(line))
					verbose = false
				if combat.battle_over and not combat.victory:
					death_at = f
					break
				hp = mini(combat.player_hp + heal, max_hp)
				_sim_reward(deck, tech, rng_seed + f * 31)
			if death_at < 0:
				wins += 1
			else:
				death_counts[death_at] = int(death_counts.get(death_at, 0)) + 1
		print("")
		print("Strategy: %s" % strat)
		print("  Runs: %d   Wins: %d (%.1f%%)" % [RUNS, wins, 100.0 * wins / RUNS])
		var death_txt := ""
		for f in fights.size():
			death_txt += "fight %d: %d   " % [f + 1, int(death_counts.get(f, 0))]
		print("  Deaths by fight: " + death_txt)
		print("  Avg turns per battle: %.2f" % (float(turn_sum) / maxi(battles, 1)))
	print("")
	quit(0)


# ---------------------------------------------------------------- strategy


func _play_battle(combat, strat: String) -> void:
	var guard := 0
	while not combat.battle_over and guard < MAX_TURNS_PER_BATTLE:
		guard += 1
		if strat == "pair_spam":
			combat.reroll_unlocked()
			combat.reroll_unlocked()
			var progressed := true
			while progressed:
				progressed = false
				for i in range(combat.hand.size()):
					if combat.can_play(i):
						combat.play_card(i)
						progressed = true
						break
			combat.end_player_turn()
		else:
			if combat.fatigue_cards >= 5:
				combat.end_player_turn()  # full rest: no cards played -> fatigue resets
				continue
			_lock_best_group(combat)
			combat.reroll_unlocked()
			_lock_best_group(combat)
			combat.reroll_unlocked()
			while combat.fatigue_cards < 5:
				var best := -1
				var best_score := -1.0
				for i in range(combat.hand.size()):
					if not combat.can_play(i):
						continue
					var s := _def_score(combat.tech_map[combat.hand[i]])
					if s > best_score:
						best_score = s
						best = i
				if best < 0:
					break
				combat.play_card(best)
			combat.end_player_turn()


func _lock_best_group(combat) -> void:
	var counts := {}
	for f in combat.faces:
		counts[f] = int(counts.get(f, 0)) + 1
	var best_face := -1
	var best_count := 0
	for face in counts.keys():
		if int(counts[face]) > best_count:
			best_count = int(counts[face])
			best_face = int(face)
	for i in combat.faces.size():
		combat.set_die_locked(i, combat.faces[i] == best_face and best_count >= 2)


func _def_score(def: Dictionary) -> float:
	var score := 0.0
	for e in def.get("effects", []):
		var kind := str(e.get("effect", ""))
		var amount := float(e.get("amount", 0))
		match kind:
			"damage":
				score += amount * float(e.get("times", 1))
				if bool(e.get("pierce", false)):
					score += 2.0
			"burn":
				score += amount * 0.8
			"block":
				score += amount * 0.5
			"heal":
				score += amount * 0.4
			"draw":
				score += 1.0
			"damage_up_self":
				score += amount * 2.0
			"stun":
				score += 8.0 * float(e.get("chance", 1.0))
	return score


# ---------------------------------------------------------------- reward pick


func _sim_reward(deck: Array, tech: Dictionary, seed_base: int) -> void:
	var pool: Array = []
	for id in tech.keys():
		pool.append(id)
	var choices: Array = []
	for r in 3:
		if pool.is_empty():
			break
		var pick := (seed_base + r * 7) % pool.size()
		choices.append(pool[pick])
		pool.remove_at(pick)
	var best := str(choices[0])
	var best_score := -1.0
	for id in choices:
		var s := _def_score(tech[id])
		if s > best_score:
			best_score = s
			best = id
	deck.append(best)
