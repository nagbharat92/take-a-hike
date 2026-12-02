extends SceneTree

var game
var checks: int = 0
var failures: int = 0
var review: bool = false
var directory: String = "res://builds/expedition-review"
var report: Dictionary = {}
var frame_profiles: Array = []


func _initialize() -> void:
	review = "--render-review" in OS.get_cmdline_user_args()
	call_deferred("run")


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		if failures < 15:
			push_error(message)


func place(point: Vector2) -> void:
	var nearest: int = 0
	for index in range(game.trail.points.size() - 1):
		if game.trail.points[index].distance_squared_to(point) < game.trail.points[nearest].distance_squared_to(point):
			nearest = index
	game.player._segment = nearest
	game.player._distance = 0
	game.player.advance(0, 0)
	game.camera.snap_to_target()


func capture(label: String) -> void:
	if not review:
		return
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(directory + "/native-" + label + ".png") == OK,
		"Saved native " + label)


func set_time(day: float, seconds: float = 0) -> void:
	game.environment.elapsed = seconds
	game.environment.start_day = fposmod(day - seconds / game.environment.DAY_SECONDS, 1)
	game.environment.update_world(0, true)
	game.backdrop._process(0)
	game.lighting._process(0)
	game.landscape.queue_redraw()


func run() -> void:
	root.size = Vector2i(1280, 720)
	DirAccess.make_dir_recursive_absolute(directory)
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.set_process(false)
	game.environment.set_process(false)
	game.player.set_physics_process(false)
	game.camera.set_physics_process(false)
	root.gui_disable_input = true
	var heroes: Dictionary = {}
	var biomes: Dictionary = {}
	for seed_value in [0, 1, 2, 8, 72]:
		game.trail.generate(seed_value)
		game._begin_hike()
		game.player.set_physics_process(false)
		game.camera.set_physics_process(false)
		var land = game.landscape
		var plan = land.journey
		heroes[plan.hero] = true
		var route: PackedVector2Array = game.trail.points.duplicate()
		var clock = game.environment
		var first: PackedByteArray = var_to_bytes([plan.beats, plan.giant, plan.waterfall, plan.lake, plan.vista])
		plan.build(land)
		check(first == var_to_bytes([plan.beats, plan.giant, plan.waterfall, plan.lake, plan.vista]),
			"Journey composition is deterministic before scatter")
		check(plan.beats.size() == 6 and plan.reservations.size() == 4, "Six ordered beats and four genuine sightline reservations")
		check(land.placement.supported(plan.giant.support, plan.giant.p, Vector2(28, 2), 1,
			land.expedition.giant_gradient), "The ancient tree's projected root footprint has real ground")
		check(plan.giant.height >= 180 and land._tree_clearance(plan.giant.p, plan.giant.height,
			-1, plan.giant.height * 0.375) >= plan.giant.height, "The unique tree stays below elevated traverses")
		for tree in land.trees:
			check(not plan.reserved(tree.p, tree.height, land.Library.tree_rect(tree.p, tree.height, tree.variant).size.x * 0.5),
				"Scatter respects reserved hero and reveal silhouettes")
		check(plan.tree_density(route[0]) > plan.tree_density(route[-1]) + 0.65, "A real forest-to-treeline density gradient")
		for item in land.expedition.cover:
			biomes[item.kind] = true
			check(land.placement.supported(item.support, item.p, Vector2(3, 1), 1,
				land.placement.gradient_at(item.support, item.p.x, 3)), "Every biome root is grounded")
		check(land.expedition.waters.size() >= 2, "Connected source pool and lakeside water exist")
		for water in land.expedition.waters:
			check(Geometry2D.triangulate_polygon(water.polygon).size() > 0, "Water is finite triangulable geometry")
		for season in range(3):
			land.apply_season(season)
			var previous_snow: int = land.expedition.snow.size()
			for patch in land.expedition.snow:
				for vertex in patch.polygon:
					var polygon: PackedVector2Array = land.placement.surfaces[patch.support].polygon
					var near_boundary: bool = false
					var closest: float = INF
					for edge in range(polygon.size()):
						var distance: float = Geometry2D.get_closest_point_to_segment(vertex, polygon[edge], polygon[(edge + 1) % polygon.size()]).distance_to(vertex)
						closest = minf(closest, distance)
						if distance < 0.12:
							near_boundary = true
							break
					check(near_boundary or Geometry2D.is_point_in_polygon(vertex, polygon),
						"Snow remains clipped to real top faces seed=%d p=%s support=%d distance=%.4f" % [seed_value, vertex, patch.support, closest])
			if season == 2:
				check(previous_snow > 15 and land.seasonal.leaves.is_empty(), "Winter has genuine snow coverage and no autumn leaves")
				check(land.seasonal.winter_crowns.size() == 5, "Five cached snow/bare seasonal silhouettes")
				var clearing: Dictionary = land.clearings[-1]
				var bounds: Rect2 = land._polygon_bounds(clearing.surface)
				var samples: int = 0
				var covered: int = 0
				for x in range(int(bounds.position.x), int(bounds.end.x), 8):
					for y in range(int(bounds.position.y), int(bounds.end.y), 8):
						var p := Vector2(x, y)
						if not Geometry2D.is_point_in_polygon(p, clearing.surface):
							continue
						samples += 1
						for patch in land.expedition.snow:
							if patch.support == clearing.support and Geometry2D.is_point_in_polygon(p, patch.polygon):
								covered += 1
								break
				check(float(covered) / maxi(1, samples) > 0.65, "Winter summit has deep coverage, not a few white specks: seed=%d covered=%d/%d" % [seed_value, covered, samples])
				var original: Image = land.Library.tree_frames[1][1].get_image()
				var bare: Image = land.seasonal.winter_crowns[1][1].get_image()
				var removed: int = 0
				for y in range(original.get_height()):
					for x in range(original.get_width()):
						if original.get_pixel(x, y).a > 0 and bare.get_pixel(x, y).a == 0:
							removed += 1
						if y >= original.get_height() - 3:
							check(original.get_pixel(x, y) == bare.get_pixel(x, y), "Winter retains every root pixel")
				check(removed > 30, "Deciduous winter silhouettes actually lose foliage: removed=%d" % removed)
			check(route == game.trail.points, "All seasons preserve exact traversable route")
		var weather: Dictionary = clock.weather_at(47)
		check(weather == clock.weather_at(47), "Seeded weather is repeatable")
		land.apply_season(0)
		var rain_time: float = -1
		for slot in range(12):
			if clock.weather_at(slot * 150 + 70).rain > 0.3:
				rain_time = slot * 150 + 70
				break
		check(rain_time >= 0, "Bounded deterministic weather schedule contains precipitation")
		clock.elapsed = rain_time
		clock.update_world(20, true)
		var wet: float = 0
		for site in land.expedition.weather_sites:
			check(site.wetness <= clock.precipitation * (1 - site.shelter) + 0.001, "Canopies and upper shelves shelter wetness")
			wet += site.wetness
		check(wet > 0, "Rain wets exposed terrain")
		var drying_site: Dictionary = land.expedition.weather_sites.filter(func(s): return s.wetness > 0.05)[0]
		var wet_before: float = drying_site.wetness
		for slot in range(12):
			if clock.weather_at(slot * 150 + 70).rain == 0:
				clock.elapsed = slot * 150 + 70
				break
		clock.update_world(10, true)
		check(drying_site.wetness < wet_before and drying_site.wetness > 0, "Wetness dries gradually rather than switching off")
		if not land.wildlife.birds.is_empty():
			var bird: Dictionary = land.wildlife.birds[0]
			check(land.Library.tree_masks[bird.variant].get_pixelv(bird.pixel).a > 0.5,
				"Bird perch uses an actual opaque canopy pixel")
			var index: int = 0
			for candidate in range(game.trail.points.size()):
				if game.trail.points[candidate].distance_squared_to(bird.root) < game.trail.points[index].distance_squared_to(bird.root):
					index = candidate
			land.wildlife.update(0, game.trail.points[index])
			check(bird.state == "takeoff", "A nearby hiker triggers quiet bird takeoff")
			land.wildlife.update(4, game.trail.points[index])
			check(bird.state == "away", "Takeoff leads to departure, not perpetual flapping")
		for animal in land.wildlife.deer:
			for p in animal.path:
				check(land.placement.supported(animal.support, p, Vector2(14, 2), 1,
					land.placement.gradient_at(animal.support, p.x, 14)), "Deer retreat remains grounded")
			var nearest: Vector2 = game.trail.points[0]
			for p in game.trail.points:
				if p.distance_to(animal.p) < nearest.distance_to(animal.p):
					nearest = p
			land.wildlife.update(0, nearest)
			check(animal.state == "alert", "Deer can actually notice a hiker on the real route")
		var morning: Dictionary = clock.sample_palette(0.28)
		var night: Dictionary = clock.sample_palette(0.96)
		check(morning.zenith != night.zenith and night.mid.get_luminance() > 0.10, "Night changes the lighting ramp while preserving route readability")
		game.replay_hike()
		check(clock.elapsed == 0 and game.trail.points == route, "Replay restores deterministic clock and exact route")
		check(clock.start_day == [0.28, 0.67, 0.80][clock.Palette.for_seed(seed_value)],
			"Replay restores original seeded time even after crossing a dynamic mood")
		check(game.player.WALK_SPEED == 180 and game.trail.GENERATOR_VERSION == 8, "Movement speed and generator unchanged")
		game.set_process(true)
		game.paused = true
		var time_before: float = clock.elapsed
		clock._process(1)
		check(clock.elapsed == time_before, "Pause freezes synchronized effects and clock")
		game.paused = false
		game.set_overview(true)
		game.camera.snap_to_target()
		var camera_before: Vector2 = game.camera.position
		clock._process(1)
		game.camera._physics_process(1)
		check(clock.elapsed == time_before and game.camera.position == camera_before, "Overview remains completely static")
		game.set_overview(false)
		game.set_process(false)
		game.player.set_physics_process(false)
		game.camera.set_physics_process(false)
		if review:
			await capture("seed-%d-generated" % seed_value)
		await process_frame
	check(heroes.size() == 3, "Three genuinely different focal recipes exercised")
	check(biomes.size() == 5, "All five form/coverage biomes exercised")
	var reference: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/expedition_reference.json"))
	game.landscape.reference_recipe = reference
	game.trail.generate(int(reference.seed))
	game._begin_hike()
	game.player.set_physics_process(false)
	game.camera.set_physics_process(false)
	var land = game.landscape
	check(land.wildlife.deer.size() == 1, "Authored reference includes one route-reachable deer")
	var locations: Dictionary = {"giant": land.journey.giant.p, "lake": land.journey.lake.p,
		"waterfall": land.journey.waterfall.p, "meadow": game.trail.points[int(game.trail.points.size() * 0.55)],
		"vista": land.journey.vista.p, "summit": game.trail.points[-1]}
	for season in range(3):
		land.apply_season(season)
		for time in [0.28, 0.67, 0.96]:
			set_time(time)
			for location in locations:
				place(locations[location])
				await capture("s%d-t%.2f-%s" % [season, time, location])
			game.set_overview(true)
			game.camera.snap_to_target()
			await capture("s%d-t%.2f-overview" % [season, time])
			game.set_overview(false)
			game.player.set_physics_process(false)
			game.camera.set_physics_process(false)
	for season in [0, 2]:
		land.apply_season(season)
		var wet_time: float = 0
		for slot in range(12):
			if game.environment.weather_at(slot * 150 + 70).rain > 0.3:
				wet_time = slot * 150 + 70
				break
		set_time(0.67, wet_time)
		game.environment.update_world(20, true)
		place(land.journey.lake.p)
		await capture("weather-s%d" % season)
	land.apply_season(0)
	set_time(0.67, 9)
	place(game.trail.points[0])
	await capture("hiker-look")
	var steepest: int = 0
	var grade: float = 0
	for index in range(game.trail.points.size() - 1):
		if game.trail.segment_kinds[index] != "walk":
			continue
		var tangent: Vector2 = game.trail.points[index + 1] - game.trail.points[index]
		if absf(tangent.y / tangent.x) > grade:
			grade = absf(tangent.y / tangent.x)
			steepest = index
	game.player._segment = steepest
	game.player._distance = 0
	game.player.advance(0, 0)
	var forward: float = signf(game.trail.points[steepest + 1].x - game.trail.points[steepest].x)
	game.player.advance(forward, 0.08)
	game.camera.snap_to_target()
	await capture("hiker-uphill")
	game.player.advance(-forward, 0.08)
	game.camera.snap_to_target()
	await capture("hiker-downhill")
	for animal in land.wildlife.deer:
		place(animal.p)
		animal.since = -1.0
		animal.state = "graze"
		game.environment.update_world(0, true)
		await capture("wildlife-alert")
		game.environment.update_world(4, true)
		await capture("wildlife-cover")
	if "--profile" in OS.get_cmdline_user_args():
		game.set_process(true)
		game.environment.set_process(true)
		for condition in ["woodland", "water", "summit"]:
			game.landscape.apply_season(0)
			set_time(0.67)
			place(land.journey.giant.p if condition == "woodland" else
				(land.journey.lake.p if condition == "water" else game.trail.points[-1]))
			for tick in range(20):
				await process_frame
			var frames: Array[float] = []
			var previous: int = Time.get_ticks_usec()
			for tick in range(180):
				await process_frame
				var now: int = Time.get_ticks_usec()
				frames.append((now - previous) / 1000.0)
				previous = now
			frames.sort()
			var total: float = 0
			for frame in frames:
				total += frame
			var profile := {"condition": condition, "n": frames.size(), "mean_ms": total / frames.size(),
				"median_ms": (frames[89] + frames[90]) * 0.5, "p95_ms": frames[170]}
			frame_profiles.append(profile)
			print("FRAME_PROFILE ", profile)
		game.environment.set_process(false)
		game.set_process(false)
	report = {"checks": checks, "failures": failures, "heroes": heroes.keys(), "biomes": biomes.keys(),
		"renderer": RenderingServer.get_current_rendering_method(), "reference": reference,
		"trees": land.trees.size(), "snow_patches": land.expedition.snow.size(),
		"birds": land.wildlife.birds.size(), "butterflies": land.wildlife.butterflies.size(),
		"deer": land.wildlife.deer.size(), "frame_profiles": frame_profiles}
	FileAccess.open(directory + "/native-results.json", FileAccess.WRITE).store_string(JSON.stringify(report, "\t"))
	print("EXPEDITION checks=%d failures=%d heroes=%s biomes=%s wildlife=%s" %
		[checks, failures, heroes.keys(), biomes.keys(), [report.birds, report.butterflies, report.deer]])
	game.queue_free()
	await process_frame
	quit(1 if failures else 0)
