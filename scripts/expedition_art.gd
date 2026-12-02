extends RefCounted

static var giants: Array[Texture2D] = []
static var animals: Dictionary = {}
static var giant_shadow_images: Array[Image] = []
static var giant_shadow_masks: Array[Texture2D] = []
static var snow_texture: Texture2D


static func giant_mesh(root: Vector2, height: float, gradient: float) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var uv := PackedVector2Array()
	var indices := PackedInt32Array()
	var columns: Array[int] = [0, 54, 72, 90, 144]
	var rows: Array[int] = [0, 170, 183, 192]
	var scale_value: float = height / 192.0
	for y in rows:
		for x in columns:
			var p: Vector2 = root + (Vector2(x, y) - Vector2(72, 190)) * scale_value
			p.y += (p.x - root.x) * gradient * clampf(float(y - 178) / 12, 0, 1)
			vertices.append(Vector3(p.x, p.y, 0))
			uv.append(Vector2(x / 144.0, y / 192.0))
	for row in range(rows.size() - 1):
		for column in range(columns.size() - 1):
			var at: int = row * columns.size() + column
			indices.append_array(PackedInt32Array([at, at + 1, at + columns.size(),
				at + 1, at + columns.size() + 1, at + columns.size()]))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func line(image: Image, a: Vector2i, b: Vector2i, color: Color, width: int = 1) -> void:
	var length: int = maxi(absi(b.x - a.x), absi(b.y - a.y))
	for step in range(length + 1):
		var p := Vector2i(Vector2(a).lerp(Vector2(b), float(step) / maxi(1, length)).round())
		for y in range(width):
			for x in range(width):
				if Rect2i(Vector2i.ZERO, image.get_size()).has_point(p + Vector2i(x, y)):
					image.set_pixelv(p + Vector2i(x, y), color)


static func ellipse(image: Image, center: Vector2i, radius: Vector2i, color: Color) -> void:
	for y in range(maxi(0, center.y - radius.y), mini(image.get_height(), center.y + radius.y + 1)):
		for x in range(maxi(0, center.x - radius.x), mini(image.get_width(), center.x + radius.x + 1)):
			var at := Vector2(x - center.x, y - center.y) / Vector2(radius)
			if at.length_squared() < 1:
				image.set_pixel(x, y, color)


static func prepare() -> void:
	if not giants.is_empty():
		return
	var snow := Image.create(64, 32, false, Image.FORMAT_RGBA8)
	snow.fill(Color("#b9cccf"))
	for y in range(0, 32, 3):
		for x in range(0, 64, 5):
			var code: int = posmod(x * 31 + y * 17, 23)
			if code < 6:
				line(snow, Vector2i(x, y), Vector2i(mini(63, x + 2 + code % 3), y),
					Color("#d5e1de") if code < 3 else Color("#9db6c0"))
	snow_texture = ImageTexture.create_from_image(snow)
	for season in range(3):
		var image := Image.create(144, 192, false, Image.FORMAT_RGBA8)
		var bark := Color("#435047")
		for branch in [[Vector2i(67, 181), Vector2i(75, 84), 15],
				[Vector2i(69, 127), Vector2i(37, 68), 8],
				[Vector2i(76, 111), Vector2i(110, 54), 7],
				[Vector2i(73, 92), Vector2i(65, 31), 6],
				[Vector2i(39, 77), Vector2i(17, 55), 4],
				[Vector2i(105, 68), Vector2i(128, 52), 3]]:
			line(image, branch[0], branch[1], Color("#283e3d"), branch[2] + 2)
			line(image, branch[0], branch[1], bark, branch[2])
			line(image, branch[0] + Vector2i(2, 0), branch[1] + Vector2i(2, 0), Color("#81795a"), 2)
		for x in [57, 66, 78, 85]:
			line(image, Vector2i(72, 169), Vector2i(x, 188), bark, 3)
		ellipse(image, Vector2i(73, 144), Vector2i(5, 9), Color("#223639"))
		var rng := RandomNumberGenerator.new()
		rng.seed = 78319
		for cluster in range(54):
			var p := Vector2i(rng.randi_range(12, 130), rng.randi_range(18, 85))
			if absf(p.x - 71) / 1.4 + absf(p.y - 46) > 65:
				continue
			if season == 2:
				line(image, Vector2i(73, 91), p, Color("#647268"), 1)
				if cluster % 3 == 0:
					line(image, p, p + Vector2i(7, 0), Color("#d0dedb"))
				continue
			var colors: Array = [Color("#2c4d43"), Color("#47684b"), Color("#718454"), Color("#a6a76e")]
			if season == 1:
				colors = [Color("#493f36"), Color("#7b6140"), Color("#af8447"), Color("#c9a665")]
			ellipse(image, p, Vector2i(rng.randi_range(10, 19), rng.randi_range(6, 12)), colors[cluster % 3])
			ellipse(image, p + Vector2i(-2, -3), Vector2i(8, 3), colors[mini(3, cluster % 3 + 1)])
		for y in range(116, 179, 5):
			line(image, Vector2i(68, y), Vector2i(71, y + 3), Color("#63765a"), 2)
		giants.append(ImageTexture.create_from_image(image))
		var mask: Image = image.get_region(Rect2i(0, 0, 144, 106))
		mask.resize(32, 24, Image.INTERPOLATE_NEAREST)
		for y in range(24):
			for x in range(32):
				var alpha: float = mask.get_pixel(x, y).a
				mask.set_pixel(x, y, Color(0.035, 0.08, 0.09,
					alpha * (0.30 if (x + y * 7) % 5 == 0 else 0.65)))
		giant_shadow_images.append(mask)
		giant_shadow_masks.append(ImageTexture.create_from_image(mask))
	for kind in ["bird", "butterfly", "deer"]:
		var frames: Array[Texture2D] = []
		for pose in range(4):
			var image := Image.create(40, 32, false, Image.FORMAT_RGBA8)
			if kind == "bird":
				ellipse(image, Vector2i(20, 20), Vector2i(5, 3), Color("#53666a"))
				ellipse(image, Vector2i(24, 17), Vector2i(3, 3), Color("#9e9f83"))
				line(image, Vector2i(27, 17), Vector2i(29, 18), Color("#c1ad74"))
				line(image, Vector2i(18, 20), Vector2i(12, 18 - pose * 3), Color("#354b52"), 2)
				line(image, Vector2i(20, 22), Vector2i(20, 25), Color("#827454"))
				image.set_pixel(25, 16, Color("#1f333d"))
			elif kind == "butterfly":
				var radius: int = 2 + pose % 3
				ellipse(image, Vector2i(18, 17), Vector2i(radius, 3), Color("#c6ac74"))
				ellipse(image, Vector2i(23, 17), Vector2i(radius, 3), Color("#af835a"))
				line(image, Vector2i(20, 15), Vector2i(20, 20), Color("#354844"))
			else:
				ellipse(image, Vector2i(19, 17), Vector2i(11, 5), Color("#8b7d62"))
				ellipse(image, Vector2i(23, 15), Vector2i(7, 3), Color("#a89a78"))
				for x in [12, 15, 24, 27]:
					line(image, Vector2i(x, 18), Vector2i(x + (pose % 2 if x % 2 else 0), 29), Color("#5e6153"), 2)
				var head := Vector2i(31, 21 if pose == 0 else 7)
				line(image, Vector2i(26, 15), head, Color("#8b7d62"), 4)
				ellipse(image, head, Vector2i(5, 3), Color("#a89a78"))
				line(image, head + Vector2i(-2, -1), head + Vector2i(-4, -6), Color("#a89a78"), 2)
				line(image, head, head + Vector2i(1, -6), Color("#a89a78"), 2)
				image.set_pixelv(head + Vector2i(2, -1), Color("#253e40"))
				line(image, Vector2i(8, 16), Vector2i(6, 12), Color("#ccc5a1"), 2)
			frames.append(ImageTexture.create_from_image(image))
		animals[kind] = frames
