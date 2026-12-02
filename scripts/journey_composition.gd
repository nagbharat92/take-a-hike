extends RefCounted

enum Biome { WOODLAND, MEADOW, HIGHLANDS, LAKESIDE, SUMMIT }
const NAMES = ["Woodland", "Alpine meadow", "Rocky highlands", "Lakeside", "Snowy summit"]
const BEATS = ["shelter", "glimpse", "enclosure", "reveal", "exposed approach", "summit"]
var beats: Array[Dictionary] = []
var reservations: Array[Rect2] = []
var hero: String = ""
var giant: Dictionary = {}
var waterfall: Dictionary = {}
var vista: Dictionary = {}
var lake: Dictionary = {}
var start_y: float
var summit_y: float
var hike_seed: int


func elevation(point: Vector2) -> float:
	return clampf((start_y - point.y) / maxf(1, start_y - summit_y), 0, 1)


func biome(point: Vector2) -> int:
	if not lake.is_empty() and point.distance_to(lake.p) < 135:
		return Biome.LAKESIDE
	var height: float = elevation(point)
	if height < 0.35:
		return Biome.WOODLAND
	if height < 0.65:
		return Biome.MEADOW
	if height < 0.88:
		return Biome.HIGHLANDS
	return Biome.SUMMIT


func tree_density(point: Vector2) -> float:
	var height: float = elevation(point)
	if height >= 0.82:
		return 0.0
	for beat in beats:
		var distance: float = point.distance_to(beat.p)
		if beat.kind == "reveal" and distance < 78:
			return 0.0
	if height < 0.35:
		return 1.0
	var groves: float = 0.12 * sin(point.x * 0.017 + hike_seed % 17)
	var density: float = clampf(1.0 - smoothstep(0.35, 0.78, height) + groves, 0, 1)
	for beat in beats:
		var weight: float = 1 - smoothstep(50, 150, point.distance_to(beat.p))
		if beat.kind == "enclosure" and height < 0.60:
			density = maxf(density, weight * 0.9)
		elif beat.kind == "exposed approach":
			density *= 1 - weight * 0.8
	return density


func reserved(root: Vector2, height: float, width: float) -> bool:
	var frame := Rect2(root - Vector2(width, height), Vector2(width * 2, height))
	for index in range(reservations.size()):
		var opening: Rect2 = reservations[index]
		var probe: Rect2 = frame
		if index == 3 or (index == 1 and hero != "waterfall"):
			probe = Rect2(root - Vector2(12, 20), Vector2(24, 30))
		if probe.intersects(opening):
			return true
	return false


func build(landscape) -> void:
	var trail = landscape.trail
	hike_seed = trail.hike_seed
	start_y = trail.points[0].y
	summit_y = trail.points[-1].y
	hero = ["ancient tree", "waterfall", "mountain vista"][posmod(hike_seed, 3)]
	var reference: Dictionary = landscape.reference_recipe
	hero = reference.get("hero", hero)
	beats.clear()
	reservations.clear()
	var guide: PackedVector2Array = trail.points
	var lengths := PackedFloat32Array([0.0])
	for index in range(guide.size() - 1):
		lengths.append(lengths[-1] + guide[index].distance_to(guide[index + 1]))
	for index in range(BEATS.size()):
		var distance: float = lengths[-1] * [0.0, 0.19, 0.32, 0.52, 0.78, 1.0][index]
		var at: int = 0
		while at < guide.size() - 1 and lengths[at] < distance:
			at += 1
		beats.append({"kind": BEATS[index], "p": guide[at], "index": at})
	var clearing: Dictionary = landscape.clearings[0]
	var desired: float = 340.0 if hero == "ancient tree" else 250.0
	var best: float = -INF
	giant = {}
	for offset in [reference.get("giant_offset", 140.0), 180.0, 220.0]:
		var x: float = clearing.p.x + clearing.direction * offset
		var span: Vector2 = landscape.placement.span_at_x(clearing.support, x)
		var root := Vector2(x, span.x + 12).round()
		var gradient: float = landscape.placement.gradient_at(clearing.support, x, 28)
		if not landscape.placement.supported(clearing.support, root, Vector2(28, 2), 1, gradient):
			continue
		var clearance: float = landscape._tree_clearance(root, desired, -1, desired * 0.375)
		if clearance > best:
			best = clearance
			giant = {"p": root, "support": clearing.support, "height": minf(desired, clearance)}
		if clearance >= desired:
			break
	assert(not giant.is_empty(), "Ancient tree needs a real supported clearing site")
	var middle: int = maxi(0, landscape.ledges.size() / 2 - 1)
	var ledge: Dictionary = landscape.ledges[middle]
	var source: Vector2 = landscape._ledge_point(ledge, ledge.length * reference.get("waterfall_fraction", 0.57)).round()
	waterfall = {"p": source + Vector2(0, -5), "support": ledge.support,
		"drop": 114.0 if hero == "waterfall" else 76.0, "width": 18.0 if hero == "waterfall" else 10.0}
	var lake_at: Vector2 = landscape._ledge_point(ledge, ledge.length * reference.get("lake_fraction", 0.34)).round()
	lake = {"p": lake_at, "support": ledge.support, "length": 126.0}
	var upper: Dictionary = landscape.ledges[-1]
	vista = {"p": landscape._ledge_point(upper, upper.length * reference.get("vista_fraction", 0.70)).round(),
		"support": upper.support, "width": 190.0 if hero == "mountain vista" else 125.0}
	reservations.append(Rect2(giant.p - Vector2(110, giant.height + 5),
		Vector2(220, giant.height + 20)))
	reservations.append(Rect2(waterfall.p - Vector2(70, 100), Vector2(140, 250)))
	reservations.append(Rect2(vista.p - Vector2(vista.width * 0.5, 260), Vector2(vista.width, 280)))
	reservations.append(Rect2(lake.p - Vector2(80, 55), Vector2(160, 80)))


func snow_coverage(point: Vector2, season: int) -> float:
	var height: float = elevation(point)
	if season == 2:
		return lerpf(0.18, 0.94, smoothstep(0.12, 0.86, height))
	return smoothstep(0.86, 1.0, height) * 0.70
