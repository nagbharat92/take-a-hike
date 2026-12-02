extends "res://tests/lighting_moods.gd"

const Surfaces = preload("res://scripts/surface_lighting.gd")


func on_boundary(point: Vector2, polygon: PackedVector2Array) -> bool:
	for index in range(polygon.size()):
		if Geometry2D.get_closest_point_to_segment(point, polygon[index],
				polygon[(index + 1) % polygon.size()]).distance_squared_to(point) < 0.01:
			return true
	return false


func material_pixels(texture: Texture2D, actor: bool, expect_highlight: bool = true) -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(texture.get_size())
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var sprite := Sprite2D.new()
	sprite.centered = false
	sprite.texture = texture
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var material: ShaderMaterial = game.lighting.materials[2 if actor else 0].duplicate()
	sprite.material = material
	viewport.add_child(sprite)
	root.add_child(viewport)
	await process_frame
	await RenderingServer.frame_post_draw
	var image: Image = viewport.get_texture().get_image()
	var original: Image = texture.diffuse_texture.get_image() if texture is CanvasTexture else texture.get_image()
	for y in range(image.get_height()):
		for x in range(image.get_width()):
			check(image.get_pixel(x, y).a == original.get_pixel(x, y).a,
				"Surface shader preserves source alpha exactly")
	if actor:
		material.set_shader_parameter("edge_strength", 0.0)
		await process_frame
		await RenderingServer.frame_post_draw
		var unlit: Image = viewport.get_texture().get_image()
		var changed: int = 0
		var opaque: int = 0
		for y in range(image.get_height()):
			for x in range(image.get_width()):
				if original.get_pixel(x, y).a > 0:
					opaque += 1
				if image.get_pixel(x, y) != unlit.get_pixel(x, y):
					changed += 1
					check(float(y) / image.get_height() >= 0.38 and
						float(y) / image.get_height() <= 0.68,
						"Only shoulder/pack rows receive actor edge light")
		check(changed > 0 and changed < opaque / 4 if expect_highlight else changed == 0,
			"Only torso textures receive selective light, never a complete bright outline")
		print("ACTOR_LIGHT changed=%d opaque=%d" % [changed, opaque])
	elif texture is CanvasTexture:
		material.set_shader_parameter("stone_strength", 0.0)
		await process_frame
		await RenderingServer.frame_post_draw
		var unlit: Image = viewport.get_texture().get_image()
		var changed: int = 0
		for y in range(image.get_height()):
			for x in range(image.get_width()):
				if image.get_pixel(x, y) != unlit.get_pixel(x, y):
					changed += 1
					var a: Color = image.get_pixel(x, y)
					var b: Color = unlit.get_pixel(x, y)
					check(absf(a.get_luminance() - b.get_luminance()) < 0.06,
						"Stone diffuse response remains muted")
		check(changed > 0, "Normal descriptors actually affect rendered stone")
		print("STONE_LIGHT changed=%d" % changed)
	viewport.free()


func run() -> void:
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.set_process(false)
	var total: int = 0
	for seed_value in [0, 1, 2, 3, 4, 5, 8, 72, 170, 900]:
		var previous_meshes: Array = game.landscape.tree_meshes.duplicate()
		game.trail.generate(seed_value)
		game._begin_hike()
		game.player.set_physics_process(false)
		game.camera.set_physics_process(false)
		var route: PackedVector2Array = game.trail.points.duplicate()
		var grove: Array = game.landscape.trees.duplicate(true)
		var massif: PackedVector2Array = game.landscape.mountain.duplicate()
		for mood in range(3):
			game.lighting.apply_mood(mood)
			var surfaces = game.landscape.surface_lighting
			check(surfaces.patches.size() > 0, "Mature rooted canopy casts terrain shadows")
			for support in surfaces.patches:
				var polygon: PackedVector2Array = game.landscape.placement.surfaces[support].polygon
				for patch in surfaces.patches[support]:
					total += 1
					check(patch.root.distance_to(patch.center) < 40, "Shade remains near its actual tree root")
					for point in patch.polygon:
						check(Geometry2D.is_point_in_polygon(point, polygon) or on_boundary(point, polygon),
							"Every projected shade vertex lies on its own walkable support")
			var frozen: Array = [surfaces.patches.duplicate(true),
				game.lighting.materials[0].get_shader_parameter("light_direction")]
			var samples: Array = []
			var covered: float = 0
			var uncovered: float = 0
			var covered_n: int = 0
			var uncovered_n: int = 0
			for stretch in game.landscape.forest_stretches:
				var support: int = game.landscape.ledges[stretch.climb].support
				var shade: float = surfaces.shade_at(stretch.p, support)
				samples.append([stretch.p, support, shade])
				if stretch.rest:
					uncovered += shade
					uncovered_n += 1
				elif stretch.weight > 0.72:
					covered += shade
					covered_n += 1
			if covered_n > 0 and uncovered_n > 0:
				check(covered / covered_n > uncovered / uncovered_n,
					"Sampled dense grove paths have more canopy shade than open rests")
			game.camera.position += Vector2(137, -81)
			game.camera.manual_zoom(1)
			game.set_overview(true)
			game.camera.snap_to_target()
			game.set_overview(false)
			game.camera.snap_to_target()
			check(frozen == [surfaces.patches,
				game.lighting.materials[0].get_shader_parameter("light_direction")],
				"Camera pan, manual zoom and map toggles do not move world shade or light")
			for sample in samples:
				check(surfaces.shade_at(sample[0], sample[1]) == sample[2],
					"Sampled world coverage remains identical after camera changes")
			check(game.trail.points == route and game.landscape.trees == grove and game.landscape.mountain == massif,
				"Surface pass does not alter route, tree placement or support morphology")
			if mood == 2:
				game.lighting._draw_shafts()
				check(game.lighting.visible_shafts == 0, "Blue hour has no golden shafts")
			check(game.lighting.motes.size() <= 48, "One sparse shared airborne recipe")
		game._process(0)
		check("Left / Right" in game.hint.text, "Walking hint contains readable ASCII arrows")
		await process_frame
		await RenderingServer.frame_post_draw
		previous_meshes.clear()
		print("SURFACE_SEED ", seed_value)
	game.lighting.apply_mood(1)
	for mode in ["idle", "walk", "back", "front"]:
		await material_pixels(game.player.Library.hiker(0, mode), true)
	await material_pixels(game.player._legs, true, false)
	for texture in game.landscape.rock_textures:
		check(texture is CanvasTexture and texture.normal_texture != null, "Stone has an actual reusable normal descriptor")
		await material_pixels(texture, false)
	for variant in range(5):
		await material_pixels(game.landscape.pine_frames[variant][1], false)
		await material_pixels(game.landscape.seasonal.crowns[1][variant][1], false)
	check(Surfaces.crown_masks.size() == 5, "Five shared small crown masks, independent of hike count")
	for mask in Surfaces.crown_masks:
		check(mask.get_size() == Vector2(32, 24), "Shadow masks stay bounded and pixel sampled")
	print("SURFACES checks=%d patches=%d failures=%d" % [checks, total, failures])
	game.free()
	quit(1 if failures else 0)
