extends RefCounted

enum Mood { MORNING, GOLDEN_AFTERNOON, BLUE_HOUR }
const NAMES = ["Morning", "Golden afternoon", "Blue hour"]


static func for_seed(hike_id: int) -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = hike_id ^ 15485863
	return rng.randi_range(0, 2)


static func recipe(mood: int) -> Dictionary:
	var colors: Array = [
		["#203e48", "#648c83", "#e4e1b0", "#d5e4d5", "#739baf",
			"#eee8ca", "#bdd5ca", "#82aaa4", "#e9e6bb", "#b5d8cf"],
		["#173d48", "#437d69", "#edd09a", "#ecc98c", "#557e9a",
			"#f5dc9b", "#d1b88c", "#6d9993", "#ffe3a2", "#9ecab5"],
		["#202b4b", "#45677a", "#a0b8c3", "#62759b", "#253455",
			"#99acc7", "#708da8", "#3e607d", "#b4d5dd", "#b7e6b4"]]
	var row: Array = colors[clampi(mood, 0, 2)]
	return {"id": mood, "name": NAMES[mood],
		"shade": Color(row[0]), "mid": Color(row[1]), "light": Color(row[2]),
		"horizon": Color(row[3]), "zenith": Color(row[4]),
		"sky_light": Color(row[5]), "far": Color(row[6]), "near": Color(row[7]),
		"beam": Color(row[8]), "particle": Color(row[9]),
		"energy": [0.65, 1.0, 0.30][mood], "mist": [0.10, 0.035, 0.055][mood]}
