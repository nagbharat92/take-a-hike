extends RefCounted

const Art = preload("res://scripts/expedition_art.gd")
var snow: Array[Dictionary] = []
var snow_tracks: Array[PackedVector2Array] = []
var cover: Array[Dictionary] = []
var waters: Array[Dictionary] = []
var dressing: Array[Dictionary] = []
var weather_sites: Array[Dictionary] = []
var plan
var landscape
var season: int = 0
var giant_mesh: ArrayMesh
var giant_gradient: float = 0


func build(owner_landscape) -> void:
	landscape = owner_landscape
	plan = landscape.journey
	Art.prepare()
	giant_gradient = landscape.placement.gradient_at(plan.giant.support, plan.giant.p.x, 28)
	giant_mesh = Art.giant_mesh(plan.giant.p, plan.giant.height, giant_gradient)
	cover.clear()
	waters.clear()
	dressing.clear()
	weather_sites.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = plan.hike_seed ^ 49979687
	for support in range(landscape.placement.surfaces.size()):
		var surface: Dictionary = landscape.placement.surfaces[support]
		if surface.kind not in ["ribbon", "clearing"]:
			continue
		var previous := Vector2(INF, INF)
		for center in surface.route:
			if center.distance_to(previous) < 18:
				continue
			previous = center
			var span: Vector2 = landscape.placement.span_at_x(support, center.x)
			var root := Vector2(center.x, span.x + 3).round()
			if not landscape.placement.supported(support, root, Vector2(3, 1), 1,
					landscape.placement.gradient_at(support, root.x, 3)):
				continue
			var kind: int = plan.biome(root)
			cover.append({"p": root, "support": support, "kind": kind,
				"variant": rng.randi_range(0, 6), "phase": rng.randf_range(0, TAU)})
			weather_sites.append({"p": center.round(), "shelter": shelter_at(center),
				"phase": rng.randf(), "wetness": 0.0, "support": support})
	for stair in landscape.trail.stairs:
		for index in range(0, stair.steps.size(), 4):
			var p: Vector2 = stair.steps[index]
			weather_sites.append({"p": p, "shelter": shelter_at(p), "phase": rng.randf(),
				"wetness": 0.0, "support": -1})
	if weather_sites.size() > 512:
		var spread: Array[Dictionary] = []
		for index in range(512):
			spread.append(weather_sites[floori(index * weather_sites.size() / 512.0)])
		weather_sites = spread
	var lake_ledge: Dictionary = landscape.ledges.filter(func(l): return l.support == plan.lake.support)[0]
	var lake_surface: PackedVector2Array = lake_ledge.cliff
	var lake_center: Vector2 = plan.lake.p + Vector2(0, 48)
	var lake := PackedVector2Array()
	for index in range(24):
		var angle: float = index * TAU / 24
		lake.append((lake_center + Vector2(cos(angle) * 64, sin(angle) * 14)).round())
	for polygon in Geometry2D.intersect_polygons(lake, lake_surface):
		waters.append({"polygon": polygon, "p": lake_center, "kind": "lake"})
	var fall: Dictionary = plan.waterfall
	var bank: PackedVector2Array = landscape.placement.surfaces[fall.support].polygon
	var pool := PackedVector2Array([fall.p + Vector2(-33, -3), fall.p + Vector2(35, -3),
		fall.p + Vector2(28, 9), fall.p + Vector2(-27, 9)])
	for polygon in Geometry2D.intersect_polygons(pool, bank):
		waters.append({"polygon": polygon, "p": fall.p, "kind": "source"})
	for index in range(landscape.ledges.size()):
		var ledge: Dictionary = landscape.ledges[index]
		var root: Vector2 = landscape._ledge_point(ledge, ledge.length * 0.22).round()
		dressing.append({"p": root, "kind": ["remnant", "cave", "overlook"][index % 3],
			"support": ledge.support})
	var reveal: Vector2 = plan.beats[3].p
	var closest_ledge: Dictionary = landscape.ledges[0]
	var closest_point: Vector2 = closest_ledge.route[0]
	for candidate in landscape.ledges:
		var at: Vector2 = landscape._ledge_point(candidate, landscape._ledge_distance(candidate, reveal))
		if at.distance_to(reveal) < closest_point.distance_to(reveal):
			closest_point = at
			closest_ledge = candidate
	dressing.append({"p": closest_point, "kind": "clearing", "support": closest_ledge.support})
	apply_season(landscape.seasonal.season)


func shelter_at(point: Vector2) -> float:
	var shelter: float = 0
	var giant: Dictionary = plan.giant
	if landscape.seasonal.season != 2 and point.y >= giant.p.y - giant.height * 0.50 \
			and point.y < giant.p.y + 45 and absf(point.x - giant.p.x) < giant.height * 0.30:
		shelter = 0.80
	for tree in landscape.trees + landscape.foreground_trees:
		var frame: Rect2 = landscape.Library.tree_rect(tree.p, tree.height, tree.variant)
		if point.x < frame.position.x or point.x > frame.end.x or tree.p.y > point.y + 35:
			continue
		var mask: Image = landscape.Library.tree_masks[tree.variant]
		var x: int = clampi(int((point.x - frame.position.x) / frame.size.x * mask.get_width()), 0, mask.get_width() - 1)
		for y in range(0, int(mask.get_height() * 0.65), 5):
			if mask.get_pixel(x, y).a > 0.5:
				shelter = maxf(shelter, 0.78 if landscape.seasonal.season != 2 else 0.45)
	# An upper shelf shelters the lower one, independently of canopy density.
	for ledge in landscape.ledges:
		var span: Vector2 = landscape.placement.span_at_x(ledge.support, point.x)
		if span.x < point.y - 45 and span.x > point.y - 180:
			shelter = 1
	return shelter


func apply_season(value: int) -> void:
	season = value
	snow.clear()
	snow_tracks.clear()
	for item in cover:
		var coverage: float = plan.snow_coverage(item.p, value)
		var code: float = float(posmod(int(item.p.x) * 31 + int(item.p.y) * 17, 100)) / 100
		if code >= coverage or coverage > 0.45:
			continue
		var width: float = lerpf(5, 25, coverage)
		var shape := PackedVector2Array()
		var gradient: float = landscape.placement.gradient_at(item.support, item.p.x, width)
		for offset in [Vector2(-width, 0), Vector2(-width * 0.6, -2), Vector2(width * 0.7, -2),
				Vector2(width, 0), Vector2(width * 0.5, 4 + coverage * 6), Vector2(-width * 0.8, 3)]:
			shape.append((item.p + offset + Vector2(0, offset.x * gradient)).round())
		_append_snow(shape, item.support, item.p, coverage)
	# Deep snow covers terrain, not just locations suitable for plants.
	for support in range(landscape.placement.surfaces.size()):
		var surface: Dictionary = landscape.placement.surfaces[support]
		if surface.kind not in ["ribbon", "clearing"]:
			continue
		var bounds: Rect2 = surface.bounds
		for x in range(int(bounds.position.x) + 1, int(bounds.end.x), 16):
			var span: Vector2 = landscape.placement.span_at_x(support, x)
			if not is_finite(span.x):
				continue
			var p := Vector2(x, span.x + 2)
			var coverage: float = plan.snow_coverage(p, value)
			var code: float = float(posmod(floori(x / 48.0) * 31 + floori(p.y / 32.0) * 17, 100)) / 100
			if coverage > 0.86:
				code = 0
			if coverage <= 0.45 or code >= coverage:
				continue
			var shape := PackedVector2Array()
			for offset in [-9, 0, 9]:
				var at: float = clampf(x + offset, bounds.position.x + 0.1, bounds.end.x - 0.1)
				var edge: Vector2 = landscape.placement.span_at_x(support, at)
				shape.append(Vector2(at, edge.x + 0.5))
			for offset in [9, 0, -9]:
				var at: float = clampf(x + offset, bounds.position.x + 0.1, bounds.end.x - 0.1)
				var edge: Vector2 = landscape.placement.span_at_x(support, at)
				shape.append(Vector2(at, edge.y - 0.5))
			_append_snow(shape, support, p, coverage)
	var track := PackedVector2Array()
	for index in range(landscape.trail.points.size() - 1):
		var p: Vector2 = landscape.trail.points[index]
		if plan.snow_coverage(p, value) > 0.45 and landscape.trail.segment_kinds[index] == "walk":
			if track.is_empty():
				track.append(p)
			track.append(landscape.trail.points[index + 1])
		elif not track.is_empty():
			snow_tracks.append(track)
			track = PackedVector2Array()
	if not track.is_empty():
		snow_tracks.append(track)
	for site in weather_sites:
		site.shelter = shelter_at(site.p)


func _append_snow(shape: PackedVector2Array, support: int, p: Vector2, coverage: float) -> void:
	var ground: PackedVector2Array = landscape.placement.surfaces[support].polygon
	for polygon in Geometry2D.intersect_polygons(shape, ground):
		for index in range(polygon.size()):
			if Geometry2D.is_point_in_polygon(polygon[index], ground):
				continue
			var closest: Vector2 = ground[0]
			var distance: float = INF
			for edge in range(ground.size()):
				var candidate: Vector2 = Geometry2D.get_closest_point_to_segment(polygon[index],
					ground[edge], ground[(edge + 1) % ground.size()])
				if candidate.distance_squared_to(polygon[index]) < distance:
					distance = candidate.distance_squared_to(polygon[index])
					closest = candidate
			polygon[index] = closest
		if Geometry2D.triangulate_polygon(polygon).is_empty():
			continue
		snow.append({"polygon": polygon, "support": support, "p": p, "depth": coverage})


func draw_ground(canvas: Node2D, view: Rect2, clock: float) -> void:
	for water in waters:
		if view.grow(90).has_point(water.p):
			if water.kind == "lake":
				draw_basin(canvas, water.p)
			draw_water(canvas, water, clock)
			if water.kind == "lake":
				var p: Vector2 = plan.lake.p
				canvas.draw_line(p + Vector2(0, -6), p + Vector2(0, 37), Color("#487887"), 6)
				canvas.draw_line(p + Vector2(1, -5), p + Vector2(1, 38), Color("#a1bbb9"), 2)
				for offset in [-63, 62]:
					landscape._rock(water.p + Vector2(offset, 0), 9)
	for item in cover:
		if not view.grow(30).has_point(item.p):
			continue
		var p: Vector2 = item.p
		var gust: float = landscape.wind_at(p)
		match item.kind:
			0, 3:
				if item.variant % 3 == 0:
					canvas.draw_rect(Rect2(p, Vector2(6, 2)), Color("#58705a"))
			1:
				for x in [-4, 0, 4]:
					var tip: Vector2 = p + Vector2(x + roundf(gust * 2), -7 - item.variant % 4)
					canvas.draw_line(p + Vector2(x, 0), tip, Color("#798557"), 1)
					if season != 2 and item.variant < 4:
						canvas.draw_rect(Rect2(tip - Vector2(1, 1), Vector2(3, 2)),
							[Color("#c6ba8e"), Color("#a29cb1"), Color("#c3aa66"), Color("#c4c9ad")][item.variant])
			2, 4:
				canvas.draw_colored_polygon(PackedVector2Array([p + Vector2(-7, 1),
					p + Vector2(-4, -3), p + Vector2(5, -4), p + Vector2(8, 0)]), Color("#89958a"))
				canvas.draw_line(p + Vector2(-4, -3), p + Vector2(5, -4), Color("#b3b8a4"), 1)
	for patch in snow:
		if view.grow(40).has_point(patch.p):
			var uv := PackedVector2Array()
			var colors := PackedColorArray()
			var surface_bounds: Rect2 = landscape.placement.surfaces[patch.support].bounds
			for vertex in patch.polygon:
				uv.append(vertex / Vector2(64, 32))
				var coverage: float = plan.snow_coverage(vertex, season)
				var opacity: float = lerpf(0.42, 1.0, smoothstep(0.35, 0.86, coverage))
				var edge_distance: float = minf(vertex.x - surface_bounds.position.x,
					surface_bounds.end.x - vertex.x)
				opacity *= smoothstep(0, 36, edge_distance)
				colors.append(Color(1, 1, 1, opacity))
			canvas.draw_polygon(patch.polygon, colors, uv, Art.snow_texture)
			for index in range(patch.polygon.size() - 1):
				if patch.polygon[index].y <= patch.p.y + 1 and patch.polygon[index + 1].y <= patch.p.y + 1:
					var edge_color := Color("#e0e8df")
					edge_color.a = colors[index].a * 0.75
					canvas.draw_line(patch.polygon[index], patch.polygon[index + 1], edge_color, 1)
	for track in snow_tracks:
		if view.intersects(landscape._polygon_bounds(track).grow(3)):
			canvas.draw_polyline(track, Color("#8fa9b1"), 3)
	for water in waters:
		if water.kind == "lake" and view.grow(90).has_point(water.p):
			draw_bridge(canvas, plan.lake.p)


func draw_water(canvas: Node2D, water: Dictionary, clock: float) -> void:
	var frozen: bool = season == 2 and water.kind == "lake"
	canvas.draw_colored_polygon(water.polygon, Color("#a0bec5") if frozen else Color("#315e69"))
	for edge in range(water.polygon.size()):
		var a: Vector2 = water.polygon[edge]
		var b: Vector2 = water.polygon[(edge + 1) % water.polygon.size()]
		if edge % 3 != 1:
			canvas.draw_line(a, a.lerp(b, 0.72), Color("#718e86"), 1)
	var bounds: Rect2 = landscape._polygon_bounds(water.polygon)
	for index in range(12):
		var p := Vector2(bounds.position.x + fposmod(index * 17.0 + (0 if frozen else clock * 3), maxf(1, bounds.size.x)),
			bounds.position.y + 2 + index % 4 * 3).round()
		var q: Vector2 = p + Vector2(5 + index % 4, 0)
		if Geometry2D.is_point_in_polygon(p, water.polygon) and Geometry2D.is_point_in_polygon(q, water.polygon):
			canvas.draw_line(p, q, Color("#c5d7d1") if frozen else Color("#739d9d"), 1)
	if frozen:
		var p: Vector2 = water.p
		canvas.draw_polyline(PackedVector2Array([p + Vector2(-12, -2), p + Vector2(-3, 1),
			p + Vector2(5, -2), p + Vector2(11, 2)]), Color("#708f9d"), 1)


func draw_basin(canvas: Node2D, p: Vector2) -> void:
	var lip := PackedVector2Array([p + Vector2(-76, -7), p + Vector2(-54, -19),
		p + Vector2(-32, -23), p + Vector2(13, -20), p + Vector2(40, -23),
		p + Vector2(69, -11), p + Vector2(76, 1), p + Vector2(68, 15),
		p + Vector2(39, 23), p + Vector2(12, 19), p + Vector2(-39, 24),
		p + Vector2(-60, 17), p + Vector2(-73, 9)])
	var face := PackedVector2Array([lip[7], lip[8], lip[9], lip[10], lip[11], lip[12],
		p + Vector2(-64, 39), p + Vector2(-28, 46), p + Vector2(40, 42), p + Vector2(68, 32)])
	landscape._textured_cliff(face, Color("#91a49a"))
	canvas.draw_colored_polygon(lip, Color("#5f7568"))
	for offset in [-59, -38, 33, 61]:
		landscape._rock(p + Vector2(offset, -15 if absi(offset) < 50 else -3), 5 + absi(offset) % 5)
	for offset in [-51, -28, 22, 57]:
		canvas.draw_line(p + Vector2(offset, -18), p + Vector2(offset + 7, -17), Color("#81947d"), 1)


func draw_bridge(canvas: Node2D, center: Vector2) -> void:
	# A skin over the unchanged route, not another traversable surface.
	var ledge: Dictionary = landscape.ledges.filter(func(l): return l.support == plan.lake.support)[0]
	for offset in range(-21, 22, 7):
		var p: Vector2 = landscape._ledge_point(ledge, landscape._ledge_distance(ledge, center) + offset)
		canvas.draw_line(p + Vector2(0, -6), p + Vector2(0, 10), Color("#665d49"), 6)
		canvas.draw_line(p + Vector2(-2, -5), p + Vector2(-2, 9), Color("#b1a57b"), 1)
		canvas.draw_rect(Rect2(p + Vector2(-1, -3), Vector2(1, 1)), Color("#354c4b"))
	for offset in [-28, 28]:
		var p: Vector2 = landscape._ledge_point(ledge, landscape._ledge_distance(ledge, center) + offset)
		canvas.draw_line(p + Vector2(0, 10), p + Vector2(0, 22), Color("#5b624d"), 3)
	var a: Vector2 = landscape._ledge_point(ledge, landscape._ledge_distance(ledge, center) - 25)
	var b: Vector2 = landscape._ledge_point(ledge, landscape._ledge_distance(ledge, center) + 25)
	canvas.draw_line(a + Vector2(0, -6), b + Vector2(0, -6), Color("#b4a47b"), 2)
	canvas.draw_line(a + Vector2(0, 10), b + Vector2(0, 10), Color("#4d584c"), 3)


func draw_features(canvas: Node2D, view: Rect2, clock: float) -> void:
	var giant: Dictionary = plan.giant
	var height: float = giant.height
	var frame := Rect2(giant.p - Vector2(height * 0.375, height * 190.0 / 192.0), Vector2(height * 0.75, height))
	if view.intersects(frame):
		landscape._contact_shadow(giant.p, 14, 2, 0.18, giant.support)
		canvas.draw_mesh(giant_mesh, Art.giants[season])
	var fall: Dictionary = plan.waterfall
	if view.grow(150).has_point(fall.p):
		draw_waterfall(canvas, fall, clock)
	for group in dressing:
		if not view.grow(100).has_point(group.p):
			continue
		var p: Vector2 = group.p + Vector2(0, 18)
		if group.kind == "cave":
			# Closed, shallow recess in the cliff below the walking surface.
			p += Vector2(0, 37)
			canvas.draw_colored_polygon(PackedVector2Array([p + Vector2(-27, 25), p + Vector2(-24, -6),
				p + Vector2(-9, -20), p + Vector2(16, -19), p + Vector2(29, 2), p + Vector2(30, 25)]), Color("#718075"))
			canvas.draw_colored_polygon(PackedVector2Array([p + Vector2(-17, 22), p + Vector2(-15, -2),
				p + Vector2(-4, -11), p + Vector2(12, -7), p + Vector2(18, 22)]), Color("#223d43"))
			canvas.draw_line(p + Vector2(-18, 22), p + Vector2(19, 22), Color("#8e9680"), 3)
		elif group.kind == "remnant":
			for index in range(5):
				canvas.draw_rect(Rect2(p + Vector2(index * 9 - 23, -9 - (index % 3) * 5), Vector2(8, 8)), Color("#8b9380"))
				canvas.draw_rect(Rect2(p + Vector2(index * 9 - 24, -2), Vector2(10, 3)), Color("#526d52"))
		elif group.kind == "clearing":
			canvas.draw_line(p + Vector2(-27, -18), p + Vector2(18, -22), Color("#45574b"), 8)
			canvas.draw_line(p + Vector2(-26, -21), p + Vector2(17, -25), Color("#a3956d"), 2)
			canvas.draw_line(p + Vector2(-10, -19), p + Vector2(12, -21), Color("#6f8054"), 3)
			landscape._rock(p + Vector2(33, -7), 11)
		else:
			for offset in [-28, 28]:
				canvas.draw_line(p + Vector2(offset, -1), p + Vector2(offset, -17), Color("#7d8266"), 3)
			canvas.draw_line(p + Vector2(-28, -14), p + Vector2(28, -14), Color("#a3a386"), 2)
	var vista: Dictionary = plan.vista
	if view.grow(110).has_point(vista.p):
		# Low cairns frame the existing five-layer mountain, never an opaque backdrop.
		for side in [-1, 1]:
			var p: Vector2 = vista.p + Vector2(side * vista.width * 0.5, 11)
			landscape._rock(p, 14)
			landscape._rock(p + Vector2(1, -8), 9)


func draw_waterfall(canvas: Node2D, fall: Dictionary, clock: float) -> void:
	var p: Vector2 = fall.p + Vector2(0, 19)
	var end: Vector2 = p + Vector2(7, fall.drop)
	var width: float = fall.width
	canvas.draw_line(fall.p, p, Color("#749ca0"), 5)
	var recess := PackedVector2Array([p + Vector2(-width - 9, 3),
		p + Vector2(width + 8, 6), p.lerp(end, 0.38) + Vector2(width + 13, 0),
		end + Vector2(width + 19, 11), end + Vector2(-width - 18, 14),
		p.lerp(end, 0.64) + Vector2(-width - 11, 0)])
	landscape._textured_cliff(recess, Color("#526f68"))
	for side in [-1, 1]:
		for index in range(5):
			var at: Vector2 = p.lerp(end, index / 4.0)
			landscape._rock(at + Vector2(side * (width + 8 + index % 2 * 4), 3), 5 + index % 3)
	for band in range(5):
		var path := PackedVector2Array()
		var offset: float = (band - 2) * width * 0.20
		for index in range(9):
			var t: float = index / 8.0
			var at: Vector2 = p.lerp(end, t)
			at.x += offset * (0.75 + t * 0.35) + roundf(sin(index * 2.1 + band) * 1.5)
			path.append(at.round())
		canvas.draw_polyline(path, [Color("#497e89"), Color("#78a3ac"),
			Color("#a7c5c5"), Color("#88b2b9"), Color("#5c929f")][band],
			maxf(2, width * 0.24))
	for index in range(13):
		var t: float = fposmod(clock * 0.62 + index * 0.137, 1)
		var at: Vector2 = p.lerp(end, t) + Vector2((index % 3 - 1) * width * 0.22, 0)
		canvas.draw_line(at.round(), (at + Vector2(0, 3 + index % 4)).round(), Color("#cfddd4"), 1)
	var basin := PackedVector2Array([end + Vector2(-29, -1), end + Vector2(-40, 7),
		end + Vector2(-27, 15), end + Vector2(-10, 18), end + Vector2(17, 15),
		end + Vector2(34, 16), end + Vector2(43, 6), end + Vector2(25, -1)])
	canvas.draw_colored_polygon(basin, Color("#304e58"))
	for index in range(5):
		var ripple: float = fposmod(clock * 0.34 + index * 0.2, 1)
		var radius: float = 5 + ripple * 27
		var foam := Color("#b5ceca")
		foam.a = (1 - ripple) * 0.65
		canvas.draw_line((end + Vector2(-radius, 6 + ripple * 6)).round(),
			(end + Vector2(radius * 0.7, 6 + ripple * 6)).round(), foam, 1)
	for offset in [-34, -23, 29, 39]:
		landscape._rock(end + Vector2(offset, 12 + absi(offset) % 4), 5)


func draw_wetness(canvas: Node2D, view: Rect2) -> void:
	for site in weather_sites:
		if site.wetness > 0.03 and view.has_point(site.p):
			var p: Vector2 = site.p + Vector2(0, 3)
			canvas.draw_line(p + Vector2(-4, 0), p + Vector2(6, 0),
				Color(0.22, 0.40, 0.44, site.wetness * 0.50), 2)
			if site.shelter < 0.5:
				canvas.draw_line(p, p + Vector2(4, 0), Color(0.64, 0.75, 0.73, site.wetness * 0.33), 1)
