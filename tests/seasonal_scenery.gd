extends "res://tests/lighting_moods.gd"

const Seasons = preload("res://scripts/seasonal_scenery.gd")


func capture(label: String) -> void:
	if not review:
		return
	for tick in range(3):
		await process_frame
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(
		"res://builds/season-review/%s.png" % label) == OK, "Saved " + label)


func place_forest() -> void:
	var candidate: Dictionary = {}
	for stretch in game.landscape.forest_stretches:
		if stretch.climb == 0 and not stretch.rest and stretch.weight > candidate.get("weight", 0):
			candidate = stretch
	var nearest: int = 0
	for index in range(game.trail.climbs[0].last_point):
		if game.trail.points[index].distance_squared_to(candidate.p) < game.trail.points[nearest].distance_squared_to(candidate.p):
			nearest = index
	place(nearest)


func run() -> void:
	root.size = Vector2i(1280, 720)
	DirAccess.make_dir_recursive_absolute("res://builds/season-review")
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.set_process(false)
	game.trail.generate(8)
	game._begin_hike()
	game.set_overview(false)
	game.camera.set_physics_process(false)
	game.player.set_physics_process(false)
	var route: PackedVector2Array = game.trail.points.duplicate()
	var grove: Array = game.landscape.trees.duplicate(true)
	var mesh: Array = game.landscape.tree_meshes.duplicate()
	var mountain: PackedVector2Array = game.landscape.mountain.duplicate()
	var ground: Array = game.landscape.ledges.duplicate(true)
	var near: Array = game.landscape.foreground_trees.duplicate(true)
	var combinations: Dictionary = {}
	var counts := [0, 0, 0]
	var moods := [0, 0, 0]
	for seed_value in range(300):
		var season: int = Seasons.for_seed(seed_value)
		var mood: int = game.lighting.Palette.for_seed(seed_value)
		counts[season] += 1
		moods[mood] += 1
		var key := "%d-%d" % [season, mood]
		combinations[key] = combinations.get(key, 0) + 1
		check(season == Seasons.for_seed(seed_value), "Season selector repeats")
	check(combinations.size() == 9, "300 seeds exercise all nine independent combinations")
	check(counts[0] >= 70 and counts[1] >= 70 and counts[2] >= 70, "All three seasons retain substantial representation")
	var max_deviation: float = 0
	for season in range(3):
		for mood in range(3):
			var expected: float = float(counts[season] * moods[mood]) / 300
			max_deviation = maxf(max_deviation, absf(combinations["%d-%d" % [season, mood]] - expected) / expected)
	check(max_deviation < 0.45, "Season and mood sample has no strong coupling")
	print("SEASON_SAMPLE n=300 seasons=%s moods=%s combinations=%s max_relative_deviation=%.3f" %
		[counts, moods, combinations, max_deviation])
	Seasons.prepare()
	check(Seasons.crowns.size() == 3 and Seasons.litter_textures.size() == 3
		and Seasons.leaf_frames.size() == 4, "Bounded shared style and leaf caches")
	var ramp := Image.create(4, 1, false, Image.FORMAT_RGBA8)
	for x in range(4):
		ramp.set_pixel(x, 0, Color(0.12 + x * 0.12, 0.18 + x * 0.15, 0.1 + x * 0.09))
	for style in range(3):
		var mapped: Image = Seasons.recolor(ramp, style)
		var previous: float = -1
		for x in range(4):
			var color: Color = mapped.get_pixel(x, 0)
			var value: float = color.r * 0.299 + color.g * 0.587 + color.b * 0.114
			check(value > previous, "Autumn palette preserves source value ordering")
			previous = value
	for style in range(3):
		for variant in range(5):
			for wind in range(3):
				var original: Image = game.landscape.pine_frames[variant][wind].get_image()
				var autumn: Image = Seasons.crowns[style][variant][wind].get_image()
				check(original.get_size() == autumn.get_size(), "Crown dimensions retained")
				for y in range(original.get_height()):
					for x in range(original.get_width()):
						var a: Color = original.get_pixel(x, y)
						var b: Color = autumn.get_pixel(x, y)
						check(a.a == b.a, "All alpha and root pixels retained")
						if not Seasons.is_foliage(a):
							check(a == b, "Bark and non-foliage pixels unchanged")
	for season in range(2):
		game.landscape.apply_season(season)
		var art = game.landscape.seasonal
		check(game.trail.points == route and game.landscape.mountain == mountain,
			"Season leaves route and massif geometry unchanged")
		check(game.landscape.trees == grove and game.landscape.foreground_trees == near
			and game.landscape.tree_meshes == mesh and game.landscape.ledges == ground,
			"Season leaves Scatter2D, surface textures, meshes and roots unchanged")
		if season == 0:
			check(art.litter.is_empty() and art.leaves.is_empty(), "Summer retains original presentation")
			check(art.tree_texture(Vector2.ZERO, 0, 0) == game.landscape.pine_frames[0][0],
				"Summer reuses exact existing crown resource")
		else:
			check(art.litter.size() > 15 and art.litter.size() <= 384, "Bounded visible original litter art")
			check(art.leaves.size() > 0 and art.leaves.size() <= 36, "Sparse canopy leaf recipe")
			for leaf in art.leaves:
				for progress in [0.0, 0.25, 0.5, 0.75, 1.0]:
					var point: Vector2 = leaf.p + Vector2(sin(progress * TAU) * 9, progress * leaf.travel)
					for ledge in game.landscape.ledges:
						check(not Geometry2D.is_point_in_polygon(point, ledge.cliff)
							and not Geometry2D.is_point_in_polygon(point, ledge.surface),
							"Falling leaves stay outside shelves and cliff faces")
					for bank in game.landscape.stair_banks:
						check(not Geometry2D.is_point_in_polygon(point, bank), "Falling leaves avoid stair rock")
			var styles: Dictionary = {}
			for tree in grove:
				styles[Seasons.style_at(tree.p, 8)] = true
			check(styles.size() == 3, "Same grove contains green, ochre and rust crowns")
			for cluster in art.litter:
				check(game.landscape.placement.supported(cluster.support, cluster.p, cluster.half, 0.5, cluster.gradient),
					"Complete leaf cluster is supported by an actual surface")
				check(game.landscape.placement.tree_footprint_clear(cluster.support, cluster.p, cluster.half, 0.5, cluster.gradient),
					"Leaf clusters keep walking corridor clear")
				check(game.landscape._stairs_clear(cluster.p, 10), "Leaf clusters avoid stair stone")
			var stable_litter: Array = art.litter.duplicate(true)
			var stable_leaves: Array = art.leaves.duplicate(true)
			game.landscape.apply_season(season)
			check(art.litter == stable_litter and art.leaves == stable_leaves, "Season art rebuild repeats")
		for mood in range(3):
			game.lighting.apply_mood(mood)
			game.backdrop.apply_mood(game.lighting.palette)
			check(game.lighting.materials[0].get_shader_parameter("autumn") == float(season),
				"Actual ShaderMaterial has seasonal uniform")
			check(game.lighting.materials[2].get_shader_parameter("actor") == 1.0,
				"Character remains on protected actor palette")
			check(game.get_node("HUD").get_child(0).material == null, "No seasonal UI tint")
			var prefix := "%s-%s" % [["summer", "autumn"][season], ["morning", "golden", "blue"][mood]]
			game.state = game.State.HIKE
			game._sync_controls()
			place(0, 0)
			await capture(prefix + "-trailhead")
			place_forest()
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
			check(art.visible_leaves + game.lighting.visible_motes <= 22, "Shared visible particle budget")
			place(game.trail.points.size() - 2, 1)
			await capture(prefix + "-summit")
			game.set_overview(true)
			for tick in range(70):
				game.camera._physics_process(0.016)
			await capture(prefix + "-overview")
			game.set_overview(false)
			game.camera.set_physics_process(false)
			game.player.set_physics_process(false)
			print("SEASON_RENDER %s litter=%d leaf_recipes=%d" % [prefix, art.litter.size(), art.leaves.size()])
	for seed_value in [0, 1, 2, 8, 72, 170, 900]:
		game.trail.generate(seed_value)
		game._begin_hike()
		var selected: int = game.landscape.seasonal.season
		var stable: Array = game.landscape.seasonal.litter.duplicate(true)
		check(selected == Seasons.for_seed(seed_value), "Actual generated season uses independent selector")
		check(game.landscape.seasonal.styles.size() <= game.landscape.trees.size()
			+ game.landscape.foreground_trees.size() + game.landscape.distant_trees.size(),
			"Style lookups are replaced per hike, not accumulated")
		game.replay_hike()
		check(game.landscape.seasonal.season == selected and game.landscape.seasonal.litter == stable,
			"Replay preserves season and exact art recipe")
		game.player.set_physics_process(false)
		game.camera.set_physics_process(false)
	check(Seasons.low_cover.size() == 4, "Low-cover cache is exactly two kinds times autumn/winter, not hike IDs")
	check(not _has_audio(game), "Season pass remains silent")
	print("SEASONS checks=%d failures=%d" % [checks, failures])
	game.free()
	quit(1 if failures else 0)


func _has_audio(node: Node) -> bool:
	if node is AudioStreamPlayer or node is AudioStreamPlayer2D or node is AudioStreamPlayer3D:
		return true
	for child in node.get_children():
		if _has_audio(child):
			return true
	return false
