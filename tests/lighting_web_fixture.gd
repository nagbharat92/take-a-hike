extends Node

var game
var callback: JavaScriptObject
var samples: Array[float] = []
var recording: bool = false
var record_start: int = 0
var last_frame: int = 0
var scene_label: String = "trailhead"
var regeneration_samples: Array[float] = []
var surface_probe_result: Dictionary = {}


func _ready() -> void:
	game = load("res://scenes/main.tscn").instantiate()
	add_child(game)
	await get_tree().process_frame
	if OS.has_feature("web"):
		callback = JavaScriptBridge.create_callback(command)
		JavaScriptBridge.get_interface("window").lightingReviewCommand = callback
		var query: String = JavaScriptBridge.eval("window.location.search")
		var options: Dictionary = {}
		for entry in query.trim_prefix("?").split("&"):
			var pair := entry.split("=")
			if pair.size() == 2:
				options[pair[0]] = pair[1]
		game.trail.generate(int(options.get("seed", "8")))
		game._begin_hike()
		if options.has("season"):
			game.landscape.apply_season(int(options.season))
		set_mood(int(options.get("mood", "0")))
		set_scene(options.get("scene", "trailhead"))
	publish()


func set_mood(value: int) -> void:
	game.lighting.apply_mood(value)
	game.backdrop.apply_mood(game.lighting.palette)


func set_scene(value: String) -> void:
	scene_label = value
	game.state = game.State.HIKE
	game.paused = false
	game.set_overview(value == "overview")
	var index: int = 0
	var fraction: float = 0
	if value == "forest":
		index = game.trail.climbs[0].first_point + 14
		fraction = 0.5
		var candidate: Dictionary = {}
		for stretch in game.landscape.forest_stretches:
			if stretch.climb == 0 and not stretch.rest and stretch.weight > candidate.get("weight", 0):
				candidate = stretch
		for at in range(game.trail.climbs[0].last_point):
			if game.trail.points[at].distance_squared_to(candidate.p) < game.trail.points[index].distance_squared_to(candidate.p):
				index = at
	elif value == "midtrail":
		index = game.trail.climbs[game.trail.climbs.size() / 2].first_point + 24
		fraction = 0.5
	elif value == "stairs":
		index = game.trail.stairs[0].first + 30
		fraction = 0.5
	elif value == "summit":
		index = game.trail.points.size() - 2
		fraction = 1
	elif value == "rest":
		for climb in game.trail.climbs:
			if climb.rest_points.is_empty():
				continue
			index = climb.first_point
			for candidate in range(climb.first_point, climb.last_point):
				if game.trail.points[candidate].distance_squared_to(climb.rest_points[0]) < game.trail.points[index].distance_squared_to(climb.rest_points[0]):
					index = candidate
			index += 2
			fraction = 0.5
			break
	game.player._segment = index
	game.player._distance = game.trail.points[index].distance_to(game.trail.points[index + 1]) * fraction
	game.player.advance(0, 0)
	game.camera.snap_to_target()
	game._process(0)
	game.player.set_physics_process(false)
	game.camera.set_physics_process(false)


func command(arguments: Array) -> void:
	var request: Dictionary = JSON.parse_string(str(arguments[0]))
	match request.get("action", ""):
		"season":
			game.landscape.apply_season(int(request.value))
			set_mood(game.lighting.mood)
		"mood":
			set_mood(int(request.value))
		"scene":
			set_scene(str(request.value))
		"record":
			samples.clear()
			record_start = Time.get_ticks_usec()
			last_frame = record_start
			recording = true
		"stop":
			recording = false
		"replay":
			game.replay_hike()
			game.camera.set_physics_process(false)
			game.player.set_physics_process(false)
		"seed":
			var start: int = Time.get_ticks_usec()
			game.trail.generate(int(request.value))
			game._begin_hike()
			regeneration_samples.append((Time.get_ticks_usec() - start) / 1000.0)
			game.camera.set_physics_process(false)
			game.player.set_physics_process(false)
		"live":
			game.set_overview(false)
			game.player.set_physics_process(true)
			game.camera.set_physics_process(true)
		"stats":
			pass
		"surface_probe":
			surface_probe()
	publish()


func _process(_delta: float) -> void:
	if recording:
		var now: int = Time.get_ticks_usec()
		samples.append((now - last_frame) / 1000.0)
		last_frame = now


func publish() -> void:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(var_to_bytes(game.trail.points))
	var frames: Array[float] = samples.duplicate()
	frames.sort()
	var surface_context := HashingContext.new()
	surface_context.start(HashingContext.HASH_SHA256)
	surface_context.update(var_to_bytes(game.landscape.surface_lighting.patches))
	var shade_samples: Array = []
	for stretch in game.landscape.forest_stretches:
		if shade_samples.size() >= 12:
			break
		shade_samples.append(game.landscape.surface_lighting.shade_at(stretch.p,
			game.landscape.ledges[stretch.climb].support))
	var stats := {"seed": game.trail.hike_seed, "mood": game.lighting.mood,
		"season": game.landscape.seasonal.season,
		"litter": game.landscape.seasonal.litter.size(),
		"leaves": game.landscape.seasonal.visible_leaves,
		"route": context.finish().hex_encode(), "scene": scene_label,
		"overview": game.overview, "paused": game.paused,
		"camera": [game.camera.position.x, game.camera.position.y],
		"zoom": game.camera.zoom.x, "player": [game.player.position.x, game.player.position.y],
		"openings": game.lighting.openings.size(), "shafts": game.lighting.visible_shafts,
		"motes": game.lighting.visible_motes, "frame_n": frames.size(),
		"frame_median_ms": frames[frames.size() / 2] if not frames.is_empty() else 0,
		"frame_p95_ms": frames[ceili(frames.size() * 0.95) - 1] if not frames.is_empty() else 0,
		"regeneration_ms": regeneration_samples,
		"surface_recipe": surface_context.finish().hex_encode(),
		"surface_samples": shade_samples, "surface_probe": surface_probe_result,
		"renderer": RenderingServer.get_current_rendering_method(),
		"adapter": RenderingServer.get_video_adapter_name()}
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.lightingReviewStats = %s;" % JSON.stringify(stats))


func surface_probe() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(48, 60)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var sprite := Sprite2D.new()
	sprite.centered = false
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	viewport.add_child(sprite)
	add_child(viewport)
	var mismatches: int = 0
	var changed: Array[int] = []
	for actor in [true, false]:
		var texture: Texture2D = game.player.Library.hiker(0, "idle") if actor else game.landscape.rock_textures[0]
		sprite.texture = texture
		var original: Image = texture.get_image() if actor else texture.diffuse_texture.get_image()
		var material: ShaderMaterial = game.lighting.materials[2 if actor else 0].duplicate()
		sprite.material = material
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var lit: Image = viewport.get_texture().get_image()
		material.set_shader_parameter("edge_strength", 0.0)
		material.set_shader_parameter("stone_strength", 0.0)
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var unlit: Image = viewport.get_texture().get_image()
		var changes: int = 0
		for y in range(original.get_height()):
			for x in range(original.get_width()):
				if lit.get_pixel(x, y).a != original.get_pixel(x, y).a:
					mismatches += 1
				if lit.get_pixel(x, y) != unlit.get_pixel(x, y):
					changes += 1
		changed.append(changes)
	viewport.queue_free()
	surface_probe_result = {"alpha_mismatches": mismatches,
		"actor_changed": changed[0], "stone_changed": changed[1]}
	publish()
