extends Node2D

const Palette = preload("res://scripts/lighting_palette.gd")
const DAY_SECONDS: float = 1200.0
var elapsed: float = 0
var start_day: float = 0
var day: float = 0
var night: float = 0
var weather: String = "clear"
var precipitation: float = 0
var cloud_cover: float = 0
var wind: float = 0
var visible_particles: int = 0
var palette: Dictionary = {}
var _lighting_bucket: int = -1
var _last_lighting_update: float = -1
@onready var game = get_parent()


func reset() -> void:
	elapsed = 0
	start_day = [0.28, 0.67, 0.80][Palette.for_seed(game.trail.hike_seed)]
	_lighting_bucket = -1
	_last_lighting_update = -1
	for site in game.landscape.expedition.weather_sites:
		site.wetness = 0
	update_world(0, true)


func _process(delta: float) -> void:
	if not game.is_processing() or game.paused or game.overview or game.state != game.State.HIKE:
		return
	update_world(delta)


func weather_at(seconds: float) -> Dictionary:
	var segment: int = floori(seconds / 150)
	var rng := RandomNumberGenerator.new()
	rng.seed = game.trail.hike_seed ^ (segment * 104729) ^ 67867967
	var kind: int = rng.randi_range(0, 4)
	var phase: float = fmod(seconds, 150)
	var envelope: float = smoothstep(5, 30, phase) * (1 - smoothstep(115, 148, phase))
	var amount: float = [0.0, 0.0, 0.24, 0.62, 0.85][kind] * envelope
	var name_value: String = "clear" if kind == 0 else ("cloudy" if kind == 1 else ("drizzle" if kind == 2 else "rain"))
	if game.landscape.seasonal.season == 2 and kind >= 2:
		name_value = "snow"
	return {"name": name_value, "rain": amount,
		"cloud": lerpf(0.12, 0.82 if kind >= 2 else 0.45, envelope)}


func sample_palette(fraction: float) -> Dictionary:
	var times: Array[float] = [0.0, 0.21, 0.28, 0.57, 0.67, 0.80, 1.0]
	var recipes: Array = [_night_recipe(), _night_recipe(), Palette.recipe(0),
		Palette.recipe(0), Palette.recipe(1), Palette.recipe(2), _night_recipe()]
	var index: int = 0
	while index < times.size() - 2 and fraction > times[index + 1]:
		index += 1
	var weight: float = smoothstep(times[index], times[index + 1], fraction)
	var first: Dictionary = recipes[index]
	var second: Dictionary = recipes[index + 1]
	var value: Dictionary = first.duplicate()
	for key in ["shade", "mid", "light", "horizon", "zenith", "sky_light", "far", "near", "beam", "particle"]:
		value[key] = first[key].lerp(second[key], weight)
	for key in ["energy", "mist"]:
		value[key] = lerpf(first[key], second[key], weight)
	return value


func _night_recipe() -> Dictionary:
	var value: Dictionary = Palette.recipe(2)
	value.zenith = Color("#101d35")
	value.horizon = Color("#344962")
	value.shade = Color("#1f3048")
	value.mid = Color("#526d7c")
	value.light = Color("#a4c0c8")
	value.sky_light = Color("#b8cdd0")
	value.near = Color("#435d70")
	value.far = Color("#536d83")
	value.energy = 0.16
	return value


func update_world(delta: float, force: bool = false) -> void:
	elapsed += delta
	day = fposmod(start_day + elapsed / DAY_SECONDS, 1)
	night = (1 - smoothstep(0.20, 0.29, day)) if day < 0.5 else smoothstep(0.74, 0.90, day)
	var conditions: Dictionary = weather_at(elapsed)
	weather = conditions.name
	precipitation = conditions.rain
	cloud_cover = conditions.cloud
	wind = sin(elapsed * 0.22) * 0.32 + sin(elapsed * 0.61) * 0.18
	game.landscape.wind_clock = elapsed
	game.player.elapsed = elapsed
	game.backdrop.time = elapsed
	game.lighting.elapsed = elapsed
	game.landscape.wildlife.update(elapsed, game.player.position)
	for site in game.landscape.expedition.weather_sites:
		var target: float = precipitation * (1 - site.shelter)
		var rate: float = 0.045 if target > site.wetness else 0.007 * (1.25 - site.shelter)
		site.wetness = move_toward(site.wetness, target if weather != "snow" else 0.0, delta * rate)
	if force or elapsed - _last_lighting_update >= 0.5:
		_last_lighting_update = elapsed
		palette = sample_palette(day)
		var bucket: int = 2 if day < 0.24 or day >= 0.77 else (1 if day > 0.61 else 0)
		if bucket != _lighting_bucket:
			_lighting_bucket = bucket
			game.lighting.apply_mood(bucket)
		game.lighting.apply_cycle(palette, day, night, cloud_cover)
		game.backdrop.apply_mood(palette)
		game.backdrop.sky_material.set_shader_parameter("world_clock", elapsed)
		game.backdrop.sky_material.set_shader_parameter("day_fraction", day)
		game.backdrop.sky_material.set_shader_parameter("night_amount", night)
		game.backdrop.sky_material.set_shader_parameter("cloud_cover", cloud_cover)
	queue_redraw()


func _draw() -> void:
	visible_particles = 0
	if game.overview or game.landscape.expedition == null:
		return
	var camera: Camera2D = game.camera
	var size: Vector2 = get_viewport_rect().size / camera.zoom
	var view := Rect2(camera.get_screen_center_position() - size * 0.5, size)
	var sites: Array = game.landscape.expedition.weather_sites
	if precipitation > 0.03:
		var count: int = 0
		for site in sites:
			if not view.grow(120).has_point(site.p) or site.shelter > 0.95:
				continue
			if count >= 56:
				break
			count += 1
			var height: float = minf(170, maxf(20, site.p.y - view.position.y))
			var phase: float = fposmod(elapsed * (0.17 if weather == "snow" else 0.9) + site.phase, 1)
			var p: Vector2 = site.p - Vector2((1 - phase) * (12 + wind * 8), (1 - phase) * height)
			if site.shelter > 0.5 and site.phase > 0.22:
				continue
			if weather == "snow":
				p.x += sin(elapsed + site.phase * TAU) * 5
				draw_rect(Rect2(p.round(), Vector2(2, 2)), Color(0.79, 0.87, 0.87, precipitation * 0.65))
			else:
				draw_line(p.round(), (p + Vector2(2, 8)).round(), Color(0.67, 0.79, 0.82, precipitation * 0.45), 1)
				if phase > 0.90:
					draw_polyline(PackedVector2Array([site.p + Vector2(-3, -1), site.p + Vector2(0, -3),
						site.p + Vector2(4, -1)]), Color(0.67, 0.79, 0.82, precipitation * 0.5), 1)
			visible_particles += 1
	_draw_local(view)


func _draw_local(view: Rect2) -> void:
	var plan = game.landscape.journey
	var fall: Dictionary = plan.waterfall
	var basin: Vector2 = fall.p + Vector2(7, fall.drop + 19)
	if view.grow(45).has_point(basin):
		for index in range(8):
			var phase: float = fposmod(elapsed * 0.21 + index * 0.137, 1)
			var p: Vector2 = basin + Vector2(sin(index * 2.3 + phase) * (8 + phase * 24), -phase * 22)
			draw_rect(Rect2(p.round(), Vector2(5 + index % 3, 2)),
				Color(0.69, 0.81, 0.79, (1 - phase) * 0.15))
			visible_particles += 1
	var budget: int = 0
	for item in game.landscape.expedition.cover:
		if not view.has_point(item.p) or budget >= 12:
			continue
		var phase: float = elapsed * 0.16 + item.phase
		var p: Vector2 = item.p + Vector2(sin(phase) * 11, -12 - fposmod(phase * 7, 34))
		if night > 0.25 and item.kind in [0, 3] and game.landscape.seasonal.season != 2 and precipitation < 0.3:
			var glow: float = maxf(0, sin(phase * 3)) * night
			draw_rect(Rect2(p.round(), Vector2(1, 1)), Color(0.80, 0.87, 0.55, glow * 0.8))
			budget += 1
		elif item.kind == 1 and night < 0.25 and game.landscape.seasonal.season == 0 and precipitation < 0.1:
			draw_rect(Rect2(p.round(), Vector2(1, 1)), Color(0.83, 0.80, 0.59, 0.30))
			budget += 1
		elif item.kind == 3 and precipitation > 0.1:
			draw_rect(Rect2(item.p + Vector2(sin(phase) * 12, -6), Vector2(20, 3)),
				Color(0.62, 0.75, 0.74, precipitation * 0.10))
			budget += 1
	visible_particles += budget
