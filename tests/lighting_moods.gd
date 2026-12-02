extends SceneTree

var game
var failures: int = 0
var checks: int = 0
var review: bool = false
var baseline: bool = false
var profile: bool = false
var regeneration_profile: bool = false


func _initialize() -> void:
	review = "--render-review" in OS.get_cmdline_user_args()
	baseline = "--lighting-baseline" in OS.get_cmdline_user_args()
	profile = "--profile-frames" in OS.get_cmdline_user_args()
	regeneration_profile = "--profile-regeneration" in OS.get_cmdline_user_args()
	call_deferred("run")


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)


func place(index: int, fraction: float = 0.5) -> void:
	game.player._segment = index
	game.player._distance = game.trail.points[index].distance_to(
		game.trail.points[index + 1]) * fraction
	game.player.advance(0, 0)
	game.camera.snap_to_target()
	game._process(0)


func capture(label: String) -> void:
	if not review:
		return
	for tick in range(3):
		await process_frame
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	check(image.save_png("res://builds/lighting-review/%s.png" % label) == OK, "Saved " + label)


func run() -> void:
	root.size = Vector2i(1280, 720)
	DirAccess.make_dir_recursive_absolute("res://builds/lighting-review")
	game = load("res://scenes/main.tscn").instantiate()
	if baseline:
		var recovery: String = OS.get_environment("LIGHTING_BASELINE_DIR")
		if recovery.is_empty():
			push_error("Set LIGHTING_BASELINE_DIR to the verified pre-lighting recovery directory")
			quit(1)
			return
		recovery = recovery.trim_suffix("/") + "/"
		game.set_script(load(recovery + "scripts/hike_session.gd"))
		game.get_node("Landscape").set_script(load(recovery + "scripts/landscape.gd"))
		game.get_node("Backdrop/Atmosphere").set_script(load(recovery + "scripts/atmosphere.gd"))
	root.add_child(game)
	await process_frame
	game.set_process(false)
	game.trail.generate(8)
	game._begin_hike()
	game.set_overview(false)
	game.camera.set_physics_process(false)
	game.player.set_physics_process(false)
	if regeneration_profile:
		var samples: Array[float] = []
		for seed_value in [0, 1, 2, 8, 3, 4, 0, 1, 2, 8, 3, 4]:
			# Direct fixture rebuilds bypass the normal deferred input frame.
			var previous_meshes: Array = game.landscape.tree_meshes.duplicate()
			var start: int = Time.get_ticks_usec()
			game.trail.generate(seed_value)
			game._begin_hike()
			samples.append((Time.get_ticks_usec() - start) / 1000.0)
			print("REGEN baseline=%s seed=%d mood=%d total_ms=%.3f" % [
				baseline, seed_value, -1 if baseline else game.lighting.mood, samples[-1]])
			game.camera.set_physics_process(false)
			game.player.set_physics_process(false)
			await create_timer(0.05).timeout
			previous_meshes.clear()
		samples.sort()
		print("REGEN baseline=%s n=12 median_ms=%.3f p95_ms=%.3f" % [
			baseline, (samples[5] + samples[6]) * 0.5, samples[-1]])
		game.free()
		quit()
		return
	var route: PackedVector2Array = game.trail.points.duplicate()
	var grove: Array = game.landscape.trees.duplicate(true)
	var textures: Array = game.landscape.pine_frames.duplicate()
	var modes: Array = [-1] if baseline else [0, 1, 2]
	for mood in modes:
		game.state = game.State.HIKE
		game._sync_controls()
		if not baseline:
			game.lighting.apply_mood(mood)
			game.backdrop.apply_mood(game.lighting.palette)
			check(game.trail.points == route, "Palette leaves route unchanged")
			check(game.landscape.trees == grove, "Palette leaves grove placement unchanged")
			check(game.landscape.pine_frames == textures, "Palette reuses imported texture cache")
			check(game.get_node("HUD").get_child(0).material == null, "HUD is not graded")
			print("MOOD %d openings=%d shafts=%d motes=%d" % [mood, game.lighting.openings.size(),
				game.lighting.shafts.size(), game.lighting.motes.size()])
		var prefix: String = "before" if baseline else ["morning", "golden", "blue"][mood]
		place(0, 0)
		await capture(prefix + "-trailhead")
		place(game.trail.climbs[0].first_point + 14)
		await capture(prefix + "-forest")
		place(game.trail.climbs[game.trail.climbs.size() / 2].first_point + 24)
		await capture(prefix + "-midtrail")
		place(game.trail.stairs[0].first + 30)
		await capture(prefix + "-stairs")
		for climb in game.trail.climbs:
			if not climb.rest_points.is_empty():
				var nearest: int = climb.first_point
				for index in range(climb.first_point, climb.last_point):
					if game.trail.points[index].distance_squared_to(climb.rest_points[0]) < game.trail.points[nearest].distance_squared_to(climb.rest_points[0]):
						nearest = index
				place(nearest + 2)
				await capture(prefix + "-rest")
				break
		place(game.trail.points.size() - 2, 1)
		await capture(prefix + "-summit")
		game.set_overview(true)
		for tick in range(70):
			game.camera._physics_process(0.016)
		await capture(prefix + "-overview")
		game.toggle_credits()
		await capture(prefix + "-credits")
		game.toggle_credits()
		game.set_overview(false)
		game.camera.set_physics_process(false)
		game.player.set_physics_process(false)
	if profile:
		for scene in ["forest", "stairs", "summit"]:
			place(14 if scene == "forest" else (
				game.trail.stairs[0].first + 30 if scene == "stairs" else game.trail.points.size() - 2))
			if not baseline:
				game.lighting.apply_mood(["forest", "stairs", "summit"].find(scene))
				game.backdrop.apply_mood(game.lighting.palette)
			await create_timer(3.0).timeout
			var samples: Array[float] = []
			var start: int = Time.get_ticks_usec()
			var previous: int = start
			while Time.get_ticks_usec() - start < 20000000:
				await process_frame
				var now: int = Time.get_ticks_usec()
				samples.append((now - previous) / 1000.0)
				previous = now
			samples.sort()
			print("FRAMES baseline=%s scene=%s n=%d median_ms=%.3f p95_ms=%.3f max_ms=%.3f" % [
				baseline, scene, samples.size(), samples[samples.size() / 2],
				samples[ceili(samples.size() * 0.95) - 1], samples[-1]])
	if not baseline:
		var Palette = load("res://scripts/lighting_palette.gd")
		var seen: Dictionary = {}
		for seed_value in [0, 1, 2, 3, 4, 5, 8, 72, 170, 900, 1017, 4294967295]:
			game.trail.generate(seed_value)
			game._begin_hike()
			game.camera.set_physics_process(false)
			game.player.set_physics_process(false)
			var selected: int = game.lighting.mood
			seen[selected] = true
			check(selected == Palette.for_seed(seed_value), "Independent mood RNG repeats")
			var stable_route: PackedVector2Array = game.trail.points.duplicate()
			var stable_grove: Array = game.landscape.trees.duplicate(true)
			var opening_recipe: Array = game.lighting.openings.duplicate(true)
			game.set_overview(true)
			game.camera.snap_to_target()
			game.replay_hike()
			check(game.lighting.mood == selected, "Replay keeps the same fixed mood")
			check(game.lighting.openings == opening_recipe, "Replay keeps the same cached lighting geometry")
			check(game.trail.points == stable_route and game.landscape.trees == stable_grove,
				"Replay preserves route and Scatter2D decoration")
			var camera_position: Vector2 = game.camera.position
			var camera_zoom: Vector2 = game.camera.zoom
			for tick in range(30):
				game.camera._physics_process(0.016)
			check(game.camera.position == camera_position and game.camera.zoom == camera_zoom,
				"Replay overview has no camera drift")
			check(game.lighting.openings.size() <= 16 and game.lighting.motes.size() <= 80,
				"Lighting recipes have fixed budgets")
			check(game.lighting.halo.get_width() == 32, "One reusable small halo texture")
			for opening in game.lighting.openings:
				check(game.lighting._canopy_clear(opening.p, opening.width),
					"Every light opening probes the imported crown alpha")
			for shaft in game.lighting.shafts:
				var overlap_area: float = 0
				for overlap in Geometry2D.intersect_polygons(shaft.polygon, game.landscape.mountain):
					for index in range(overlap.size()):
						overlap_area += overlap[index].cross(overlap[(index + 1) % overlap.size()]) * 0.5
				check(absf(overlap_area) < 0.1,
					"No shaft paints solid mountain (overlap %.6f square world units)" % overlap_area)
		check(seen.size() == 3, "Sampled seeds include all three fixed moods")
	print("LIGHTING checks=%d failures=%d" % [checks, failures])
	game.free()
	quit(1 if failures else 0)
