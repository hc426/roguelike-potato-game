class_name DiceEval
extends RefCounted
## Pure dice-pattern helpers. No game state lives here.
## Requirement kinds understood by satisfies():
##   pair, two_pair, triple, quad, quint, full_house,
##   short_straight (any 4 consecutive), long_straight (5 consecutive),
##   count (a specific face, n times: {"kind": "count", "face": 6, "n": 2})


static func value_counts(faces: Array) -> Dictionary:
	var counts := {}
	for f in faces:
		counts[f] = int(counts.get(f, 0)) + 1
	return counts


static func best_group(faces: Array) -> int:
	var best := 0
	for c in value_counts(faces).values():
		best = maxi(best, int(c))
	return best


static func distinct_pair_count(faces: Array) -> int:
	var n := 0
	for c in value_counts(faces).values():
		if int(c) >= 2:
			n += 1
	return n


static func has_full_house(faces: Array) -> bool:
	var found_triple := false
	var found_pair := false
	for c in value_counts(faces).values():
		var count := int(c)
		if count >= 3:
			if found_triple:
				# A second triple fills the "pair" slot (e.g. 3+3+1).
				found_pair = true
			else:
				found_triple = true
		elif count >= 2:
			found_pair = true
	return found_triple and found_pair


static func has_straight(faces: Array, length: int) -> bool:
	var present := {}
	for f in faces:
		present[f] = true
	for start in range(1, 7 - length + 1):
		var ok := true
		for v in range(start, start + length):
			if not present.has(v):
				ok = false
				break
		if ok:
			return true
	return false


static func satisfies(req: Dictionary, faces: Array) -> bool:
	match str(req.get("kind", "")):
		"single":
			return true
		"pair":
			return best_group(faces) >= 2
		"two_pair":
			return distinct_pair_count(faces) >= 2
		"triple":
			return best_group(faces) >= 3
		"quad":
			return best_group(faces) >= 4
		"quint":
			return best_group(faces) >= 5
		"full_house":
			return has_full_house(faces)
		"short_straight":
			return has_straight(faces, 4)
		"long_straight":
			return has_straight(faces, 5)
		"count":
			var face := int(req.get("face", 6))
			var need := int(req.get("n", 2))
			return int(value_counts(faces).get(face, 0)) >= need
		_:
			push_error("DiceEval: unknown requirement kind: " + str(req))
			return false


static func req_text(req: Dictionary) -> String:
	match str(req.get("kind", "")):
		"single":
			return "Any roll"
		"pair":
			return "Pair"
		"two_pair":
			return "Two Pair"
		"triple":
			return "Three of a Kind"
		"quad":
			return "Four of a Kind"
		"quint":
			return "Five of a Kind"
		"full_house":
			return "Full House"
		"short_straight":
			return "Short Straight"
		"long_straight":
			return "Long Straight"
		"count":
			return "%d x %d" % [int(req.get("n", 2)), int(req.get("face", 6))]
		_:
			return "?"
