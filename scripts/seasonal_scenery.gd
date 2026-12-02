extends RefCounted

enum Season { SUMMER, AUTUMN, WINTER }
const NAMES = ["Summer", "Autumn", "Winter"]
const Library = preload("res://scripts/asset_library.gd")
const ExpeditionArt = preload("res://scripts/expedition_art.gd")
static var crowns: Array = []
static var winter_crowns: Array = []
static var low_cover: Dictionary = {}
static var litter_textures: Array[Texture2D] = []
static var leaf_frames: Array[Texture2D] = []
var season: int = Season.SUMMER
var hike_seed: int = 0
var litter: Array[Dictionary] = []
var leaves: Array[Dictionary] = []
var visible_leaves: int = 0
var styles: Dictionary = {}


static func for_seed(seed_value: int) -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value ^ 122949829
	return rng.randi_range(0, 2)


static func style_at(point: Vector2, seed_value: int) -> int:
	# Coherent little groves, with individual green holdouts among ochre and rust.
	var cell: int = floori(point.x / 64.0) * 73856093 ^ floori(point.y / 72.0) * 19349663
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value ^ cell ^ 86028121
	var pick: float = rng.randf()
	return 0 if pick < 0.25 else (1 if pick < 0.66 else 2)


static func is_foliage(color: Color) -> bool:
	# Prepared green and bark ramps overlap in hue, but not green-minus-red.
	return color.g - color.r > 0.075 and color.g > color.r * 1.14 and color.g > color.b * 1.06


static func recolor(source: Image, style: int, dry: bool = false) -> Image:
	var image: Image = source.duplicate()
	image.convert(Image.FORMAT_RGBA8)
	var ramps: Array = [
		[Color("#243b32"), Color("#91945c")],
		[Color("#463c2d"), Color("#d5ae60")],
		[Color("#42332f"), Color("#ba7952")]]
	var ramp: Array = ramps[style]
	for y in range(image.get_height()):
		for x in range(image.get_width()):
			var color: Color = source.get_pixel(x, y)
			if color.a == 0 or not is_foliage(color):
				continue
			var value: float = color.r * 0.24 + color.g * 0.62 + color.b * 0.14
			var t: float = clampf((value - 0.12) / 0.43, 0, 1)
			var mapped: Color = ramp[0].lerp(ramp[1], t)
			if dry:
				mapped = mapped.lerp(color, 0.24)
			mapped.a = color.a
			image.set_pixel(x, y, mapped)
	return image


static func prepare() -> void:
	if not crowns.is_empty():
		return
	Library.prepare()
	for style in range(3):
		var variants: Array = []
		for frames in Library.tree_frames:
			var winds: Array[Texture2D] = []
			for texture in frames:
				winds.append(ImageTexture.create_from_image(recolor(texture.get_image(), style)))
			variants.append(winds)
		crowns.append(variants)
	for variant in range(Library.tree_frames.size()):
		var frames: Array[Texture2D] = []
		for source_texture in Library.tree_frames[variant]:
			var image: Image = source_texture.get_image().duplicate()
			var source: Image = image.duplicate()
			var bare: bool = variant in [1, 4]
			for y in range(image.get_height()):
				for x in range(image.get_width()):
					var pixel: Color = source.get_pixel(x, y)
					if y >= image.get_height() - 4 or pixel.a == 0 or not is_foliage(pixel):
						continue
					if bare:
						image.set_pixel(x, y, Color.TRANSPARENT)
					else:
						var above: Color = source.get_pixel(x, maxi(0, y - 3))
						if above.a < 0.2 or above.get_luminance() < pixel.get_luminance() - 0.08:
							image.set_pixel(x, y, Color("#d0dedc") if y % 3 != 0 else Color("#9eb9c4"))
						else:
							image.set_pixel(x, y, pixel.lerp(Color("#3f6863"), 0.28))
			if bare:
				var center := Vector2i(image.get_width() / 2, int(image.get_height() * 0.66))
				for side in [-1, 1]:
					for branch in range(5):
						var tip := Vector2i(center.x + side * (12 + branch * 3),
							int(image.get_height() * 0.24) + branch * 9)
						ExpeditionArt.line(image, center, tip, Color("#637166"), 1)
						ExpeditionArt.line(image, tip, tip + Vector2i(side * 4, -6), Color("#637166"))
						if branch % 2 == 0:
							ExpeditionArt.line(image, tip + Vector2i(-2, -1), tip + Vector2i(4, -1), Color("#d0dedc"))
			frames.append(ImageTexture.create_from_image(image))
		winter_crowns.append(frames)
	var colors: Array[Color] = [Color("#b18a46"), Color("#99613f"), Color("#77784a")]
	for style in range(3):
		var image := Image.create(12, 5, false, Image.FORMAT_RGBA8)
		for offset in [Vector2i(0, 1), Vector2i(4, 0), Vector2i(8, 1)]:
			image.set_pixelv(offset + Vector2i(1, 2), Color("#394538"))
			for point in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(2, 1)]:
				image.set_pixelv(offset + point, colors[style])
			image.set_pixelv(offset + Vector2i(2, 0), colors[style].lightened(0.13))
			image.set_pixelv(offset + Vector2i(3, 2), Color("#746246"))
		litter_textures.append(ImageTexture.create_from_image(image))
	var leaf := Image.create(5, 5, false, Image.FORMAT_RGBA8)
	for point in [Vector2i(2, 0), Vector2i(1, 1), Vector2i(2, 1), Vector2i(3, 1),
			Vector2i(1, 2), Vector2i(2, 2), Vector2i(2, 3)]:
		leaf.set_pixelv(point, Color("#c19a5b"))
	leaf.set_pixel(2, 2, Color("#8c603c"))
	leaf.set_pixel(3, 4, Color("#72563c"))
	for turn in range(4):
		leaf_frames.append(ImageTexture.create_from_image(leaf))
		leaf = leaf.duplicate()
		leaf.rotate_90(CLOCKWISE)


func tree_texture(point: Vector2, variant: int, wind: int) -> Texture2D:
	if season == Season.SUMMER:
		return Library.tree_frames[variant][wind]
	if season == Season.WINTER:
		return winter_crowns[variant][wind]
	return crowns[styles.get(point, 0)][variant][wind]


func cover_frames(kind: String, summer: Array) -> Array:
	if season == Season.SUMMER:
		return summer
	var key: String = kind + ("-winter" if season == Season.WINTER else "")
	if not low_cover.has(key):
		var variants: Array = []
		for variant in range(summer.size()):
			var frames: Array[Texture2D] = []
			for texture in summer[variant]:
				var image: Image = recolor(texture.get_image(), variant % 3, true)
				if season == Season.WINTER:
					for y in range(image.get_height()):
						for x in range(image.get_width()):
							var color: Color = image.get_pixel(x, y)
							if color.a > 0:
								var mapped: Color = color.lerp(Color("#9eafb0"), 0.55)
								mapped.a = color.a
								image.set_pixel(x, y, mapped)
				frames.append(ImageTexture.create_from_image(image))
			variants.append(frames)
		low_cover[key] = variants
	return low_cover[key]


func rebuild(landscape, value: int) -> void:
	season = clampi(value, Season.SUMMER, Season.WINTER)
	hike_seed = landscape.trail.hike_seed
	litter.clear()
	leaves.clear()
	styles.clear()
	if season == Season.SUMMER:
		return
	prepare()
	if season == Season.WINTER:
		return
	for tree in landscape.trees + landscape.foreground_trees + landscape.distant_trees:
		styles[tree.p] = style_at(tree.p, hike_seed)
	var rng := RandomNumberGenerator.new()
	rng.seed = hike_seed ^ 104395303
	for support in range(landscape.placement.surfaces.size()):
		var surface: Dictionary = landscape.placement.surfaces[support]
		if surface.kind not in ["ribbon", "clearing"]:
			continue
		var previous := Vector2(INF, INF)
		for p in surface.route:
			if p.distance_to(previous) < 38:
				continue
			previous = p
			var span: Vector2 = landscape.placement.span_at_x(support, p.x)
			var lane: Vector2 = landscape.placement.walking_span(support, p.x)
			for side in range(2):
				var low: float = span.x + 3 if side == 0 else lane.y + 3
				var high: float = lane.x - 3 if side == 0 else span.y - 3
				if high < low or rng.randf() > 0.78:
					continue
				var root := Vector2(p.x, rng.randf_range(low, high)).round()
				var half := Vector2(6, 2.5)
				var gradient: float = landscape.placement.gradient_at(support, root.x, half.x)
				if not landscape.placement.supported(support, root, half, 0.5, gradient):
					continue
				if not landscape.placement.tree_footprint_clear(support, root, half, 0.5, gradient):
					continue
				if not landscape._stairs_clear(root, 10):
					continue
				var neighbor: bool = surface.kind == "clearing"
				for tree in landscape.trees:
					if tree.p.distance_squared_to(root) < 350 * 350:
						neighbor = true
						break
				if neighbor and litter.size() < 384:
					litter.append({"p": root, "half": half, "support": support,
						"style": rng.randi_range(0, 2), "gradient": gradient})
	var blockers: Array[Dictionary] = []
	for ledge in landscape.ledges:
		for polygon in [ledge.cliff, ledge.surface]:
			blockers.append({"polygon": polygon, "bounds": landscape._polygon_bounds(polygon)})
	for polygon in landscape.stair_banks:
		blockers.append({"polygon": polygon, "bounds": landscape._polygon_bounds(polygon)})
	for tree in landscape.trees:
		if tree.height < 230:
			continue
		if styles[tree.p] == 0:
			continue
		var frame: Rect2 = Library.tree_rect(tree.p, tree.height, tree.variant)
		var mask: Image = Library.tree_masks[tree.variant]
		var uv := Vector2(rng.randf_range(0.28, 0.72), rng.randf_range(0.28, 0.55))
		var pixel := Vector2i(uv * Vector2(mask.get_size()))
		var crown_pixel: Color = mask.get_pixelv(pixel)
		if crown_pixel.a < 0.5 or not is_foliage(crown_pixel):
			continue
		var start: Vector2 = frame.position + (Vector2(pixel) + Vector2(2, 0)) * frame.size / Vector2(mask.get_size() + Vector2i(4, 0))
		var travel: float = minf(85, tree.p.y - start.y - 40)
		if travel < 35:
			continue
		var clear: bool = true
		for distance in range(0, ceili(travel) + 1, 10):
			for side in [-12, 0, 12]:
				var probe: Vector2 = start + Vector2(side, distance)
				for blocker in blockers:
					if blocker.bounds.has_point(probe) and Geometry2D.is_point_in_polygon(probe, blocker.polygon):
						clear = false
		if clear:
			leaves.append({"p": start, "travel": travel, "phase": rng.randf(),
				"speed": rng.randf_range(0.035, 0.06)})
	if leaves.size() > 36:
		var spread: Array[Dictionary] = []
		for index in range(36):
			spread.append(leaves[floori(index * leaves.size() / 36.0)])
		leaves = spread


func draw_litter(canvas: Node2D, view: Rect2) -> void:
	for cluster in litter:
		if view.has_point(cluster.p):
			canvas.draw_set_transform_matrix(Transform2D(
				Vector2(1, cluster.gradient), Vector2(0, 1), cluster.p))
			canvas.draw_texture(litter_textures[cluster.style], -cluster.half)
	canvas.draw_set_transform_matrix(Transform2D.IDENTITY)


func draw_leaves(canvas: Node2D, view: Rect2, elapsed: float, blue: bool) -> void:
	visible_leaves = 0
	for leaf in leaves:
		var phase: float = fposmod(elapsed * leaf.speed + leaf.phase, 1)
		var point: Vector2 = (leaf.p + Vector2(sin(phase * TAU) * 9, phase * leaf.travel)).round()
		if not view.has_point(point):
			continue
		var opacity: float = smoothstep(0, 0.12, phase) * (1 - smoothstep(0.82, 1, phase))
		var tint := Color("#9c8e80") if blue else Color.WHITE
		tint.a = opacity * 0.8
		canvas.draw_texture(leaf_frames[int(phase * 12) % 4], point, tint)
		visible_leaves += 1
		if visible_leaves >= (2 if blue else 4):
			break
