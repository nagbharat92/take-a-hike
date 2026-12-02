extends Node2D

const Art = preload("res://scripts/pixel_art.gd")
const Scenery = preload("res://scripts/mountain_scenery.gd")
const SkyShader = preload("res://scripts/shaders/sky.gdshader")
const DistanceShader = preload("res://scripts/shaders/distance.gdshader")
var scenery_seed: int = -1
var shoulder_offset: float = 0
var time: float = 0
var veil: ColorRect
var shader_material: ShaderMaterial
var mountains: Array[Texture2D] = []
var sky_texture: Texture2D
var mountain_canvas: Node2D
var sky_material: ShaderMaterial
var range_canvases: Array[Node2D] = []
var range_materials: Array[ShaderMaterial] = []
var palette: Dictionary = {}
var range_draws: int = 0
var _range_rects: Array[Rect2] = []
var _range_size := Vector2.ZERO
@onready var camera = $"../../Camera2D"


func _ready() -> void:
	sky_texture = Art.sky()
	mountain_canvas = Node2D.new()
	mountain_canvas.show_behind_parent = true
	mountain_canvas.draw.connect(_draw_ranges)
	add_child(mountain_canvas)
	sky_material = ShaderMaterial.new()
	sky_material.shader = SkyShader
	mountain_canvas.material = sky_material
	for index in range(5):
		var canvas := Node2D.new()
		var mat := ShaderMaterial.new()
		mat.shader = DistanceShader
		canvas.material = mat
		canvas.draw.connect(_draw_range.bind(index, canvas))
		add_child(canvas)
		range_canvases.append(canvas)
		range_materials.append(mat)
	var shader := Shader.new()
	shader.code = """
shader_type canvas_item;
uniform float clock = 0.0;
uniform vec4 mist_color : source_color = vec4(0.7, 0.8, 0.8, 1.0);
uniform float density = 0.04;
void fragment() {
	vec2 uv = UV;
	float bank = exp(-pow((uv.y - 0.65 - sin(uv.x * 4.0 + clock * 0.025) * 0.04) * 6.0, 2.0));
	COLOR = vec4(mist_color.rgb, bank * density * 0.18);
}
"""
	shader_material = ShaderMaterial.new()
	shader_material.shader = shader
	# A separate layer places the restrained mist over the world, below the HUD.
	var layer := CanvasLayer.new()
	layer.layer = 1
	add_child(layer)
	veil = ColorRect.new()
	veil.size = Vector2(1280, 720)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	veil.material = shader_material
	layer.add_child(veil)


func apply_mood(value: Dictionary) -> void:
	palette = value
	for parameter in ["zenith", "horizon", "sky_light", "energy"]:
		sky_material.set_shader_parameter(parameter, palette[parameter])
	for index in range(5):
		var mat: ShaderMaterial = range_materials[index]
		var depth: float = [0.38, 0.58, 0.34, 0.18, 0.06][index]
		mat.set_shader_parameter("depth", depth)
		mat.set_shader_parameter("shade_color", palette.near.lerp(palette.shade, index * 0.12))
		mat.set_shader_parameter("light_color", palette.sky_light.lerp(palette.near, index * 0.15))
		mat.set_shader_parameter("haze_color", palette.far)
	shader_material.set_shader_parameter("mist_color", palette.far)
	shader_material.set_shader_parameter("density", palette.mist)


func regenerate(hike_id: int) -> void:
	if scenery_seed == hike_id:
		return
	scenery_seed = hike_id
	shoulder_offset = Scenery.recipe(hike_id).shoulder * 2
	mountains = Scenery.layers(hike_id)
	mountain_canvas.queue_redraw()
	for canvas in range_canvases:
		canvas.queue_redraw()


func _process(delta: float) -> void:
	if get_parent().get_parent().get("environment") == null:
		time += delta
	veil.size = get_viewport_rect().size
	shader_material.set_shader_parameter("clock", time)
	var rects: Array[Rect2] = []
	for layer in range(5):
		rects.append(_mountain_rect(layer))
	if rects != _range_rects or _range_size != get_viewport_rect().size:
		_range_rects = rects
		_range_size = get_viewport_rect().size
		mountain_canvas.queue_redraw()
		for canvas in range_canvases:
			canvas.queue_redraw()
	queue_redraw()


func _mountain_rect(layer: int) -> Rect2:
	var parallax: float = 0.018 + layer * 0.018
	var offset: float = clampf(740 + camera.position.x * parallax, 0, 1792)
	var elevation: float = clampf(-camera.position.y * (0.004 + layer * 0.003), -12, 46)
	return Rect2(-roundf(offset), -12 + roundf(elevation + (shoulder_offset if layer > 0 else 0)), 3072, 960)


func _draw_ranges() -> void:
	range_draws += 1
	var size: Vector2 = get_viewport_rect().size
	mountain_canvas.draw_set_transform(Vector2.ZERO, 0, size / Vector2(1280, 720))
	if sky_texture:
		mountain_canvas.draw_texture_rect(sky_texture, Rect2(0, 0, 1280, 720), false)


func _draw_range(index: int, canvas: Node2D) -> void:
	var size: Vector2 = get_viewport_rect().size
	canvas.draw_set_transform(Vector2.ZERO, 0, size / Vector2(1280, 720))
	if index < mountains.size():
		canvas.draw_texture_rect(mountains[index], _mountain_rect(index), false)


func _draw() -> void:
	if palette.is_empty():
		return
	var size: Vector2 = get_viewport_rect().size
	draw_set_transform(Vector2.ZERO, 0, size / Vector2(1280, 720))
	# Two distant birds follow a slow, looping arc; no borrowed animation frames.
	for index in range(2):
		var p := Vector2(fposmod(time * 8 + 230 + index * 38, 1500) - 100,
			190 + sin(time * 0.18 + index) * 18)
		var wing: float = sin(time * 2.0 + index) * 3
		draw_polyline(PackedVector2Array([
			p + Vector2(-5, -wing), p, p + Vector2(5, -wing)]), palette.shade, 1)
