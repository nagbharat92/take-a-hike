extends RefCounted

const Art = preload("res://scripts/expedition_art.gd")
var birds: Array[Dictionary] = []
var butterflies: Array[Dictionary] = []
var deer: Array[Dictionary] = []
var landscape
var visible_count: int = 0


func build(owner_landscape) -> void:
	landscape = owner_landscape
	Art.prepare()
	birds.clear()
	butterflies.clear()
	deer.clear()
	var trees: Array = landscape.trees.filter(func(t): return t.height > 200)
	for index in range(mini(4, trees.size())):
		var tree: Dictionary = trees[int(index * trees.size() / mini(4, trees.size()))]
		var mask: Image = landscape.Library.tree_masks[tree.variant]
		var pixel := Vector2i(mask.get_width() / 2, int(mask.get_height() * 0.4))
		var best: float = INF
		for y in range(int(mask.get_height() * 0.25), int(mask.get_height() * 0.65)):
			for x in range(mask.get_width()):
				var color: Color = mask.get_pixel(x, y)
				if color.a < 0.5:
					continue
				var score: float = Vector2(x - mask.get_width() * 0.6, y - mask.get_height() * 0.4).length()
				score += mask.get_pixel(x, y - 1).a * 20
				if score < best:
					best = score
					pixel = Vector2i(x, y)
		var frame: Rect2 = landscape.Library.tree_rect(tree.p, tree.height, tree.variant)
		var p: Vector2 = frame.position + (Vector2(pixel) + Vector2(2.5, 0)) * frame.size / Vector2(mask.get_size() + Vector2i(4, 0))
		birds.append({"p": p, "root": tree.p, "pixel": pixel, "variant": tree.variant,
			"state": "perch", "since": -1.0, "phase": float(index)})
	var flowers: Array = landscape.expedition.cover.filter(func(c): return c.kind == 1 and c.variant < 4)
	for index in range(mini(5, flowers.size() / 2)):
		butterflies.append({"a": flowers[index * 2].p + Vector2(0, -10),
			"b": flowers[index * 2 + 1].p + Vector2(0, -10), "phase": index * 2.37})
	var clearing: Dictionary = landscape.clearings[0]
	for offset in [-140, -110, -80]:
		var x: float = clearing.p.x + offset
		var span: Vector2 = landscape.placement.span_at_x(clearing.support, x)
		var root := Vector2(x, span.x + 7).round()
		var gradient: float = landscape.placement.gradient_at(clearing.support, x, 14)
		if not landscape.placement.supported(clearing.support, root, Vector2(14, 2), 1, gradient) \
				or not landscape._boot_clear(root, 2):
			continue
		var retreat: PackedVector2Array = PackedVector2Array([root])
		for step in range(1, 7):
			var target_x: float = x - step * 5
			var target_span: Vector2 = landscape.placement.span_at_x(clearing.support, target_x)
			var target := Vector2(target_x, target_span.x + 7).round()
			if landscape.placement.supported(clearing.support, target, Vector2(14, 2), 1,
					landscape.placement.gradient_at(clearing.support, target_x, 14)):
				retreat.append(target)
		deer.append({"p": root, "path": retreat, "support": clearing.support,
			"state": "graze", "since": -1.0})
		break


func update(clock: float, player: Vector2) -> void:
	for bird in birds:
		if bird.since < 0 and player.distance_to(bird.root) < 120:
			bird.since = clock
		bird.state = "perch" if bird.since < 0 else ("takeoff" if clock - bird.since < 3 else "away")
	for animal in deer:
		if animal.since < 0 and player.distance_to(animal.p) < 130:
			animal.since = clock
		if animal.since >= 0:
			var elapsed: float = clock - animal.since
			animal.state = "alert" if elapsed < 2.5 else ("cover" if elapsed < 8 else "hidden")


func draw_on(canvas: Node2D, view: Rect2, clock: float, season: int, night: float, rain: float) -> void:
	visible_count = 0
	for bird in birds:
		if bird.state == "away" or night > 0.75 or (season == 2 and bird.variant in [1, 4]):
			continue
		var p: Vector2 = bird.p
		var pose: int = int(clock * 0.5 + bird.phase) % 2
		if bird.state == "takeoff":
			var elapsed: float = clock - bird.since
			p += Vector2(elapsed * 38, -elapsed * 26)
			pose = 1 + int(clock * 10) % 3
		if view.grow(25).has_point(p):
			canvas.draw_texture_rect(Art.animals.bird[pose], Rect2(p - Vector2(13, 16), Vector2(26, 21)), false)
			visible_count += 1
	if season != 2 and rain < 0.3 and night < 0.35:
		for butterfly in butterflies:
			var t: float = fposmod(clock + butterfly.phase, 16)
			var flight: float = smoothstep(0, 5, fmod(t, 8))
			var p: Vector2 = butterfly.a.lerp(butterfly.b, flight) if t < 8 else butterfly.b.lerp(butterfly.a, flight)
			var flying: bool = fmod(t, 8) < 5
			if flying:
				p += Vector2(sin(t * 2.1) * 3, -sin(fmod(t, 8) / 5 * PI) * 13)
			if view.grow(20).has_point(p):
				canvas.draw_texture_rect(Art.animals.butterfly[int(clock * 7) % 4 if flying else 1],
					Rect2(p.round() - Vector2(12, 11), Vector2(24, 19)), false)
				visible_count += 1
	for animal in deer:
		if animal.state == "hidden" or rain > 0.8:
			continue
		var p: Vector2 = animal.p
		var pose: int = 0 if int(clock / 4) % 3 < 2 else 1
		if animal.state == "alert":
			pose = 1
		elif animal.state == "cover":
			var path: PackedVector2Array = animal.path
			var progress: float = clampf((clock - animal.since - 2.5) / 4.5, 0, 1) * (path.size() - 1)
			var first: int = mini(path.size() - 1, int(progress))
			p = path[first].lerp(path[mini(first + 1, path.size() - 1)], fmod(progress, 1))
			pose = 2 + int(clock * 5) % 2
		if view.grow(35).has_point(p):
			var opacity: float = 1 - smoothstep(5, 8, clock - animal.since) if animal.since >= 0 else 1.0
			landscape._contact_shadow(p, 13, 1, 0.10 * opacity, animal.support)
			canvas.draw_texture_rect(Art.animals.deer[pose], Rect2(p - Vector2(20, 29), Vector2(40, 32)),
				false, Color(1, 1, 1, opacity))
			visible_count += 1
