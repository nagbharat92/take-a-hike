extends "res://tests/lighting_web_fixture.gd"


func _ready() -> void:
	await super._ready()
	game.environment.set_process(false)
	game.landscape.reference_recipe = JSON.parse_string(FileAccess.get_file_as_string(
		"res://tests/fixtures/expedition_reference.json"))
	game.trail.generate(8)
	game._begin_hike()
	game.environment.set_process(false)
	set_scene("giant")
	set_day(0.28)
	publish()


func set_day(value: float, seconds: float = 0) -> void:
	game.environment.elapsed = seconds
	game.environment.start_day = fposmod(value - seconds / game.environment.DAY_SECONDS, 1)
	game.environment.update_world(0, true)
	game.backdrop._process(0)
	game.lighting._process(0)


func set_scene(value: String) -> void:
	if value not in ["giant", "lake", "waterfall", "meadow", "vista"]:
		super.set_scene(value)
		return
	scene_label = value
	game.state = game.State.HIKE
	game.paused = false
	game.set_overview(false)
	var plan = game.landscape.journey
	var point: Vector2 = game.trail.points[int(game.trail.points.size() * 0.55)] if value == "meadow" else plan[value].p
	var index: int = 0
	for candidate in range(game.trail.points.size() - 1):
		if game.trail.points[candidate].distance_squared_to(point) < game.trail.points[index].distance_squared_to(point):
			index = candidate
	game.player._segment = index
	game.player._distance = 0
	game.player.advance(0, 0)
	game.camera.snap_to_target()
	game.player.set_physics_process(false)
	game.camera.set_physics_process(false)


func command(arguments: Array) -> void:
	var request: Dictionary = JSON.parse_string(str(arguments[0]))
	match request.get("action", ""):
		"day":
			set_day(float(request.value))
		"weather":
			var seconds: float = 0
			for slot in range(12):
				if game.environment.weather_at(slot * 150 + 70).rain > 0.3:
					seconds = slot * 150 + 70
					break
			set_day(0.67, seconds)
			game.environment.update_world(20, true)
		"clock_live":
			game.environment.set_process(bool(request.value))
		_:
			super.command(arguments)
	publish()


func publish() -> void:
	super.publish()
	if not OS.has_feature("web"):
		return
	var environment = game.environment
	if environment == null:
		return
	var extra := {"day": environment.day, "clock": environment.elapsed,
		"night": environment.night, "weather": environment.weather,
		"precipitation": environment.precipitation,
		"weather_particles": environment.visible_particles,
		"hero": game.landscape.journey.hero,
		"snow": game.landscape.expedition.snow.size(),
		"wildlife": game.landscape.wildlife.visible_count}
	JavaScriptBridge.eval("Object.assign(window.lightingReviewStats, %s)" % JSON.stringify(extra))
