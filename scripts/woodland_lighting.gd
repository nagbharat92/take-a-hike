extends Node2D

const Palette = preload("res://scripts/lighting_palette.gd")
const WoodlandShader = preload("res://scripts/shaders/woodland.gdshader")
const ShaftShader = preload("res://scripts/shaders/shaft.gdshader")
const MAX_OPENINGS: int = 16
var mood: int = 0
var palette: Dictionary = {}
var openings: Array[Dictionary] = []
var shafts: Array[Dictionary] = []
var motes: Array[Dictionary] = []
var materials: Array[ShaderMaterial] = []
var distant_material: ShaderMaterial
var halo: Texture2D
var shaft_canvas: Node2D
var shaft_material: ShaderMaterial
var elapsed: float = 0
var visible_motes: int = 0
var visible_shafts: int = 0
var _seed: int = -1
@onready var game = get_parent()


func _ready() -> void:
	z_index = 4
	shaft_canvas = Node2D.new()
	shaft_canvas.show_behind_parent = true
	shaft_material = ShaderMaterial.new()
	shaft_material.shader = ShaftShader
	shaft_canvas.material = shaft_material
	shaft_canvas.draw.connect(_draw_shafts)
	add_child(shaft_canvas)
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1, 1, 1, 0.6))
	gradient.set_color(1, Color(1, 1, 1, 0))
	gradient.add_point(0.28, Color(1, 1, 1, 0.15))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.width = 32
	texture.height = 32
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1, 0.5)
	halo = texture
	for target in [game.landscape, game.get_node("Foreground"), game.player]:
		var mat := ShaderMaterial.new()
		mat.shader = WoodlandShader
		target.material = mat
		materials.append(mat)
	materials[1].set_shader_parameter("depth", -0.15)
	materials[2].set_shader_parameter("actor", 1.0)
	distant_material = ShaderMaterial.new()
	distant_material.shader = WoodlandShader
	distant_material.set_shader_parameter("depth", 0.28)


func rebuild(hike_id: int) -> void:
	if _seed != hike_id:
		_seed = hike_id
		elapsed = 0
		mood = Palette.for_seed(hike_id)
		_build_openings()
		_build_shafts()
		_build_motes(hike_id)
	apply_mood(mood)


func apply_mood(value: int) -> void:
	mood = clampi(value, 0, 2)
	palette = Palette.recipe(mood)
	shaft_material.set_shader_parameter("beam_color", palette.beam)
	shaft_material.set_shader_parameter("energy", 0.0 if mood == Palette.Mood.BLUE_HOUR else palette.energy * 0.65)
	game.landscape.surface_lighting.rebuild(game.landscape, mood)
	var packed := PackedVector4Array()
	for opening in openings:
		packed.append(Vector4(opening.p.x, opening.p.y - 72, opening.width, 180))
	while packed.size() < MAX_OPENINGS:
		packed.append(Vector4(0, 0, 1, 1))
	for mat in materials + [distant_material]:
		mat.set_shader_parameter("autumn", 1.0 if game.landscape.seasonal.season == 1 else 0.0)
		mat.set_shader_parameter("winter", 1.0 if game.landscape.seasonal.season == 2 else 0.0)
		mat.set_shader_parameter("shade_color", palette.shade)
		mat.set_shader_parameter("mid_color", palette.mid)
		mat.set_shader_parameter("light_color", palette.light)
		mat.set_shader_parameter("haze_color", palette.near)
		mat.set_shader_parameter("energy", palette.energy)
		mat.set_shader_parameter("light_direction", [
			Vector2(-0.42, -0.91), Vector2(-0.78, -0.63), Vector2(0.36, -0.93)][mood])
		mat.set_shader_parameter("edge_strength", [0.055, 0.10, 0.014][mood])
		mat.set_shader_parameter("opening_count", openings.size())
		mat.set_shader_parameter("openings", packed)
	distant_material.set_shader_parameter("haze_color", palette.far)
	var landscape = game.landscape
	for canvas in landscape.rock_canvases:
		canvas.use_parent_material = not canvas.get_meta("atmospheric_depth", false)
		if not canvas.use_parent_material:
			canvas.material = distant_material
		canvas.queue_redraw()
	if is_instance_valid(landscape.distant_canvas):
		landscape.distant_canvas.use_parent_material = false
		landscape.distant_canvas.material = distant_material
	landscape.queue_redraw()
	queue_redraw()


func _canopy_clear(point: Vector2, width: float) -> bool:
	for tree in game.landscape.trees + game.landscape.foreground_trees:
		if tree.height < 150:
			continue
		var frame: Rect2 = game.landscape.Library.tree_rect(tree.p, tree.height, tree.variant)
		# Probe the real imported alpha mask, not a rectangle around a sparse crown.
		for side in [-0.08, 0.0, 0.08]:
			var probe: Vector2 = point + Vector2(width * side - 66, -250)
			if not frame.has_point(probe):
				continue
			var mask: Image = game.landscape.Library.tree_masks[tree.variant]
			var uv: Vector2 = (probe - frame.position) / frame.size
			var pixel := Vector2i(uv * Vector2(mask.get_size() + Vector2i(4, 0))) - Vector2i(2, 0)
			if Rect2i(Vector2i.ZERO, mask.get_size()).has_point(pixel) and mask.get_pixelv(pixel).a > 0.1:
				return false
	return true


func _add_opening(point: Vector2, width: float) -> void:
	if openings.size() >= MAX_OPENINGS:
		return
	for opening in openings:
		if opening.p.distance_to(point) < 190:
			return
	if not _canopy_clear(point, width):
		return
	openings.append({"p": point, "width": width})


func _build_openings() -> void:
	openings.clear()
	for clearing in game.landscape.clearings:
		_add_opening(clearing.p + Vector2(-clearing.direction * 32, 0), 128)
	for climb in game.trail.climbs:
		if not climb.rest_points.is_empty():
			_add_opening((climb.rest_points[0] + climb.rest_points[1]) * 0.5, 142)
	for stretch in game.landscape.forest_stretches:
		if stretch.weight < 0.18 and not stretch.rest:
			_add_opening(stretch.p, 90)
	for stretch in game.landscape.forest_stretches:
		if stretch.weight < 0.72 and not stretch.rest:
			_add_opening(stretch.p, 72)


func _build_shafts() -> void:
	shafts.clear()
	var blockers: Array[Dictionary] = []
	var polygons: Array[PackedVector2Array] = game.landscape.stair_banks.duplicate()
	polygons.append(game.landscape.mountain)
	for ledge in game.landscape.ledges:
		polygons.append(ledge.cliff)
		polygons.append(ledge.surface)
	for clearing in game.landscape.clearings:
		polygons.append(clearing.surface)
		var face: PackedVector2Array = clearing.front.duplicate()
		for index in range(clearing.front.size() - 1, -1, -1):
			face.append(clearing.front[index] + Vector2(0, 130))
		polygons.append(face)
	for polygon in polygons:
		blockers.append({"polygon": polygon, "bounds": game.landscape._polygon_bounds(polygon)})
	for opening in openings:
		var p: Vector2 = opening.p
		var canopy_neighbor: bool = false
		for tree in game.landscape.trees:
			if tree.height > 200 and tree.p.distance_to(p) < 175:
				canopy_neighbor = true
				break
		if not canopy_neighbor:
			continue
		for stripe in range(2):
			var offset: float = (stripe - 0.5) * opening.width * 0.28
			var width: float = opening.width * (0.13 if stripe == 0 else 0.045)
			var foot := p + Vector2(offset, -10)
			var top := foot + Vector2(-66, -250)
			var shape := PackedVector2Array([top - Vector2(width * 0.22, 0),
				top + Vector2(width * 0.22, 0), foot + Vector2(width, 0),
				foot - Vector2(width, 0)])
			var pieces: Array[PackedVector2Array] = [shape]
			# Clip once at generation: light stops at ledge lips and stair stone,
			# including any neighboring shelf above this opening.
			var bounds: Rect2 = game.landscape._polygon_bounds(shape)
			for blocker in blockers:
				if pieces.is_empty():
					break
				if not bounds.intersects(blocker.bounds):
					continue
				var remaining: Array[PackedVector2Array] = []
				for piece in pieces:
					remaining.append_array(Geometry2D.clip_polygons(piece, blocker.polygon))
				pieces = remaining
			for piece in pieces:
				if piece.size() < 3:
					continue
				var uv := PackedVector2Array()
				for vertex in piece:
					var height: float = clampf((p.y - vertex.y) / 250.0, 0, 1)
					var center: float = lerpf(foot.x, top.x, height)
					var half: float = lerpf(width, width * 0.22, height)
					uv.append(Vector2((vertex.x - center) / half, height))
				shafts.append({"polygon": piece, "uv": uv, "p": p})


func _build_motes(hike_id: int) -> void:
	motes.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = hike_id ^ 32452843
	for opening in openings:
		for index in range(3):
			motes.append({"p": opening.p + Vector2(rng.randf_range(-75, 75),
				rng.randf_range(-145, -22)), "phase": rng.randf_range(0, TAU),
				"leaf": false, "speed": rng.randf_range(0.10, 0.24)})


func _process(delta: float) -> void:
	if game.get("environment") == null:
		elapsed += delta
	shaft_material.set_shader_parameter("clock", elapsed)
	shaft_canvas.queue_redraw()
	queue_redraw()


func apply_cycle(value: Dictionary, day: float, night: float, clouds: float) -> void:
	palette = value
	var direction := Vector2(cos(day * TAU) * 0.75, -0.85).normalized()
	for mat in materials + [distant_material]:
		for parameter in ["shade_color", "mid_color", "light_color"]:
			mat.set_shader_parameter(parameter, palette[parameter.trim_suffix("_color")])
		mat.set_shader_parameter("haze_color", palette.far if mat == distant_material else palette.near)
		mat.set_shader_parameter("energy", palette.energy * (1 - clouds * 0.22))
		mat.set_shader_parameter("light_direction", direction)
		mat.set_shader_parameter("edge_strength", lerpf(0.06, 0.02, night))
		mat.set_shader_parameter("autumn", 1.0 if game.landscape.seasonal.season == 1 else 0.0)
		mat.set_shader_parameter("winter", 1.0 if game.landscape.seasonal.season == 2 else 0.0)
	game.landscape.surface_lighting.cycle_strength = lerpf(1.0, 0.55, night) * (1 - clouds * 0.32)
	shaft_material.set_shader_parameter("beam_color", palette.beam)
	shaft_material.set_shader_parameter("energy", palette.energy * (1 - night) * (1 - clouds) * 0.65)


func _draw_shafts() -> void:
	if palette.is_empty():
		return
	var camera: Camera2D = game.camera
	var size: Vector2 = get_viewport_rect().size / camera.zoom
	var view := Rect2(camera.get_screen_center_position() - size * 0.5, size).grow(30)
	visible_shafts = 0
	# Overview retains the palette, but not enlarged specks or a forest of beams.
	if camera.overview_enabled or mood == Palette.Mood.BLUE_HOUR:
		return
	var anchors: Array[Vector2] = []
	for opening in openings:
		if view.has_point(opening.p):
			anchors.append(opening.p)
	anchors.sort_custom(func(a: Vector2, b: Vector2):
		return a.distance_squared_to(view.get_center()) < b.distance_squared_to(view.get_center()))
	if anchors.size() > 2:
		anchors.resize(2)
	for shaft in shafts:
		if shaft.p not in anchors:
			continue
		shaft_canvas.draw_polygon(shaft.polygon, PackedColorArray([Color.WHITE]), shaft.uv)
		visible_shafts += 1


func _draw() -> void:
	visible_motes = 0
	game.landscape.seasonal.visible_leaves = 0
	if palette.is_empty() or game.camera.overview_enabled:
		return
	var camera: Camera2D = game.camera
	var size: Vector2 = get_viewport_rect().size / camera.zoom
	var view := Rect2(camera.get_screen_center_position() - size * 0.5, size).grow(30)
	game.landscape.seasonal.draw_leaves(self, view, elapsed, mood == Palette.Mood.BLUE_HOUR)
	var mote_budget: int = 14 - game.landscape.seasonal.visible_leaves
	if game.landscape.seasonal.season == 1:
		mote_budget = mini(mote_budget, 10)
	for mote in motes:
		var world = game.get("environment")
		if world != null:
			if game.landscape.seasonal.season == 2 or world.precipitation > 0.3:
				continue
			if game.landscape.journey.biome(mote.p) not in [0, 3]:
				continue
		if game.landscape.seasonal.season == 1 and mote.leaf:
			continue
		if visible_motes >= mote_budget:
			break
		var phase: float = elapsed * mote.speed + mote.phase
		var p: Vector2 = (mote.p + Vector2(sin(phase) * 18, cos(phase * 0.7) * 12)).round()
		if not view.has_point(p):
			continue
		var strength: float = smoothstep(-0.5, 0.9, sin(phase * 1.7))
		var color: Color = palette.particle
		color.a = strength * (0.72 if mood == Palette.Mood.BLUE_HOUR else 0.52)
		if mood == Palette.Mood.BLUE_HOUR and not mote.leaf:
			draw_texture_rect(halo, Rect2(p - Vector2(4, 4), Vector2(8, 8)),
				false, Color(palette.particle, strength * 0.12))
		draw_rect(Rect2(p, Vector2(3, 1) if mote.leaf else Vector2(1, 1)), color)
		visible_motes += 1
