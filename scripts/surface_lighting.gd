extends RefCounted

const Library = preload("res://scripts/asset_library.gd")
const ExpeditionArt = preload("res://scripts/expedition_art.gd")
static var crown_masks: Array[Texture2D] = []
static var crown_images: Array[Image] = []
var patches: Dictionary = {}
var mood: int = 0
var build_ms: float = 0
var cycle_strength: float = 1.0


static func prepare() -> void:
	if not crown_masks.is_empty():
		return
	for source in Library.tree_masks:
		var image := Image.create(32, 24, false, Image.FORMAT_RGBA8)
		for y in range(24):
			for x in range(32):
				var pixel: Color = source.get_pixel(mini(source.get_width() - 1,
					int((x + 0.5) * source.get_width() / 32.0)),
					mini(source.get_height() - 1, int((y + 0.5) * source.get_height() * 0.78 / 24.0)))
				if pixel.g - pixel.r < 0.075:
					continue
				# Crown alpha supplies the silhouette; small missing leaf groups admit light.
				var code: int = (x / 2) * 73856093 ^ (y / 2) * 19349663
				var group: int = posmod(code ^ (code >> 13), 13)
				var coverage: float = 0 if group < 4 else (0.38 if group < 8 else 0.72)
				image.set_pixel(x, y, Color(0.035, 0.08, 0.09, pixel.a * coverage))
		crown_masks.append(ImageTexture.create_from_image(image))
		crown_images.append(image)


static func stone_texture(diffuse: Texture2D) -> CanvasTexture:
	var source: Image = diffuse.get_image()
	var normals := Image.create(source.get_width(), source.get_height(), false, Image.FORMAT_RGBA8)
	for y in range(source.get_height()):
		for x in range(source.get_width()):
			var color: Color = source.get_pixel(x, y)
			# Authored value planes, not a smooth sphere or a noisy height derivative.
			var value: float = color.get_luminance()
			var normal := Vector3(-0.38, -0.46, 0.80) if value > 0.46 else (
				Vector3(0.48, -0.12, 0.87) if value > 0.32 else Vector3(0.12, 0.40, 0.91))
			if color.g - color.r > 0.09:
				normal = Vector3(0, 0, 1)
			normal = normal.normalized()
			normals.set_pixel(x, y, Color(normal.x * 0.5 + 0.5,
				normal.y * 0.5 + 0.5, normal.z * 0.5 + 0.5, 1))
	var texture := CanvasTexture.new()
	texture.diffuse_texture = diffuse
	texture.normal_texture = ImageTexture.create_from_image(normals)
	texture.specular_color = Color.BLACK
	return texture


func rebuild(landscape, value: int) -> void:
	var start: int = Time.get_ticks_usec()
	prepare()
	mood = value
	cycle_strength = 1.0
	patches.clear()
	var shift: float = [19.0, 29.0, -9.0][mood]
	for tree in landscape.trees + landscape.foreground_trees:
		if tree.layer != 0 or tree.height < 150:
			continue
		var support: int = tree.support
		var surface: Dictionary = landscape.placement.surfaces[support]
		if surface.kind not in ["ribbon", "clearing"]:
			continue
		var width: float = tree.height * 0.43
		var height: float = 46
		var center: Vector2 = tree.p + Vector2(shift, 7 + shift * tree.root_gradient)
		var shape := PackedVector2Array()
		for uv in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]:
			var offset: Vector2 = (uv - Vector2(0.5, 0.5)) * Vector2(width, height)
			shape.append((center + offset + Vector2(0, offset.x * tree.root_gradient)).round())
		for polygon in Geometry2D.intersect_polygons(shape, surface.polygon):
			var uv := PackedVector2Array()
			for point in polygon:
				var offset: Vector2 = point - center
				uv.append(Vector2(offset.x / width + 0.5,
					(offset.y - offset.x * tree.root_gradient) / height + 0.5))
			if not patches.has(support):
				patches[support] = []
			patches[support].append({"polygon": polygon, "uv": uv,
				"variant": tree.variant, "root": tree.p, "center": center,
				"width": width, "height": height, "gradient": tree.root_gradient})
	if landscape.journey.giant.size() > 0:
		ExpeditionArt.prepare()
		var giant: Dictionary = landscape.journey.giant
		var support: int = giant.support
		var width: float = giant.height * 0.50
		var height: float = 46
		var gradient: float = landscape.placement.gradient_at(support, giant.p.x, 12)
		var center: Vector2 = giant.p + Vector2(shift, 7 + shift * gradient)
		var shape := PackedVector2Array()
		for at in [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)]:
			var offset: Vector2 = at * Vector2(width, height)
			shape.append(center + offset + Vector2(0, offset.x * gradient))
		for polygon in Geometry2D.intersect_polygons(shape, landscape.placement.surfaces[support].polygon):
			var uv := PackedVector2Array()
			for point in polygon:
				var offset: Vector2 = point - center
				uv.append(Vector2(offset.x / width + 0.5, (offset.y - offset.x * gradient) / height + 0.5))
			if not patches.has(support):
				patches[support] = []
			patches[support].append({"polygon": polygon, "uv": uv, "variant": 0,
				"root": giant.p, "center": center, "width": width, "height": height, "gradient": gradient,
				"giant_season": landscape.seasonal.season})
	build_ms = (Time.get_ticks_usec() - start) / 1000.0


func draw_on(canvas: Node2D, support: int) -> void:
	var alpha: float = [0.15, 0.21, 0.065][mood] * cycle_strength
	for patch in patches.get(support, []):
		var mask: Texture2D = ExpeditionArt.giant_shadow_masks[patch.giant_season] if patch.has("giant_season") else crown_masks[patch.variant]
		canvas.draw_polygon(patch.polygon, PackedColorArray([Color(1, 1, 1, alpha)]),
			patch.uv, mask)


func shade_at(point: Vector2, support: int) -> float:
	var transmission: float = 1
	for patch in patches.get(support, []):
		if not Geometry2D.is_point_in_polygon(point, patch.polygon):
			continue
		var offset: Vector2 = point - patch.center
		var uv := Vector2(offset.x / patch.width + 0.5,
			(offset.y - offset.x * patch.gradient) / patch.height + 0.5)
		var pixel := Vector2i(uv * Vector2(32, 24)).clamp(Vector2i.ZERO, Vector2i(31, 23))
		var image: Image = ExpeditionArt.giant_shadow_images[patch.giant_season] if patch.has("giant_season") else crown_images[patch.variant]
		transmission *= 1 - image.get_pixelv(pixel).a * [0.15, 0.21, 0.065][mood] * cycle_strength
	return 1 - transmission
