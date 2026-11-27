class_name DataLoader
extends RefCounted
## Static helpers that load the JSON files under res://data/.


static func load_json(path: String) -> Variant:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("DataLoader: cannot open " + path)
		return null
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if parsed == null:
		push_error("DataLoader: JSON parse failed for " + path)
	return parsed


static func techniques() -> Dictionary:
	var out := {}
	var data: Variant = load_json("res://data/techniques.json")
	if data is Dictionary:
		for t in data.get("techniques", []):
			out[str(t.get("id", ""))] = t
	return out


static func enemies() -> Dictionary:
	var out := {}
	var data: Variant = load_json("res://data/enemies.json")
	if data is Dictionary:
		for e in data.get("enemies", []):
			out[str(e.get("id", ""))] = e
	return out


static func rapid_arts() -> Dictionary:
	var out := {}
	var data: Variant = load_json("res://data/rapid_arts.json")
	if data is Dictionary:
		for r in data.get("rapid_arts", []):
			out[str(r.get("id", ""))] = r
	return out
