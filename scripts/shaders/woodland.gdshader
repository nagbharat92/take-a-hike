shader_type canvas_item;
render_mode unshaded;

uniform vec4 shade_color : source_color;
uniform vec4 mid_color : source_color;
uniform vec4 light_color : source_color;
uniform vec4 haze_color : source_color;
uniform float energy = 0.7;
uniform float depth = 0.0;
uniform float actor = 0.0;
uniform float autumn = 0.0;
uniform float winter = 0.0;
uniform vec2 light_direction = vec2(-0.7, -0.7);
uniform float edge_strength = 0.06;
uniform float stone_strength = 1.0;
uniform int opening_count = 0;
uniform vec4 openings[16];
varying vec2 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	vec4 source = COLOR;
	// Dry ground appears in irregular patches, never as a full-screen warm tint.
	float green = step(source.r * 1.14, source.g) * step(source.b * 1.06, source.g)
		* step(0.075, source.g - source.r);
	float patch = smoothstep(-0.3, 0.6, sin(world_position.x * 0.037
		+ sin(world_position.y * 0.071) * 1.7));
	source.rgb = mix(source.rgb, source.rgb * vec3(1.17, 0.96, 0.88),
		autumn * (1.0 - actor) * green * patch * 0.55);
	float value = dot(source.rgb, vec3(0.299, 0.587, 0.114));
	float pool = 0.0;
	for (int i = 0; i < 16; i++) {
		if (i >= opening_count) { break; }
		vec2 at = (world_position - openings[i].xy) / openings[i].zw;
		pool = max(pool, max(0.0, 1.0 - dot(at, at)));
	}
	// Shade is projected from real crowns onto support geometry, not a world sine.
	float lit = clamp(pool * energy, 0.0, 1.0);
	vec3 ramp = mix(shade_color.rgb, mid_color.rgb, smoothstep(0.07, 0.49, value));
	ramp = mix(ramp, light_color.rgb, smoothstep(0.28, 0.72, value) * (0.22 + lit * 0.78));
	vec3 chroma = source.rgb - vec3(value);
	vec3 painted = ramp + chroma * 0.48;
	float warm_leaf = smoothstep(1.16, 1.45, source.r / max(source.g, 0.001));
	painted += chroma * autumn * (1.0 - actor) * warm_leaf * 0.40;
	vec3 leaf_light = source.rgb * mix(vec3(0.72, 0.80, 0.92),
		vec3(1.10, 1.04, 0.90), lit * 0.5 + energy * 0.25);
	painted = mix(painted, leaf_light, autumn * (1.0 - actor) * warm_leaf * 0.55);
	painted += light_color.rgb * lit * smoothstep(0.22, 0.72, value) * 0.12;
	painted = mix(painted, haze_color.rgb, max(depth, 0.0));
	painted *= 1.0 + min(depth, 0.0);
	vec3 skin_and_cloth = source.rgb * mix(vec3(0.66, 0.77, 0.94),
		vec3(1.10, 1.03, 0.86), lit * 0.65 + energy * 0.25);
	painted = mix(painted, skin_and_cloth, actor * 0.84);
	// One source texel toward the world light, including mirrored walking sprites.
	vec2 along = dFdx(UV) * light_direction.x + dFdy(UV) * light_direction.y;
	vec2 toward = along / max(length(along / TEXTURE_PIXEL_SIZE), 0.00001);
	vec2 neighbor_uv = UV + toward;
	vec4 neighbor = texture(TEXTURE, clamp(neighbor_uv, vec2(0.0), vec2(1.0)));
	float boundary = 1.0 - neighbor.a;
	float leaf = max(green, autumn * warm_leaf) * (1.0 - actor);
	// Shoulders and pack only: not the face, cap, legs or a continuous bright outline.
	float torso = step(0.02, TEXTURE_PIXEL_SIZE.x) * step(0.015, TEXTURE_PIXEL_SIZE.y);
	float shoulder = actor * torso * step(0.40, UV.y) * step(UV.y, 0.66);
	float focal = step(0.63, fract(floor(world_position.x / 5.0) * 0.618
		+ floor(world_position.y / 4.0) * 0.381));
	float edge = boundary * max(leaf * focal, shoulder)
		* smoothstep(0.17, 0.48, value) * edge_strength * (0.45 + lit * 0.55);
	vec3 normal = texture(NORMAL_TEXTURE, UV).rgb * 2.0 - 1.0;
	float mapped_stone = (1.0 - step(0.01, SPECULAR_SHININESS.r))
		* step(0.08, length(normal.xy)) * (1.0 - actor);
	float plane_light = dot(normalize(normal), normalize(vec3(light_direction, 0.85)));
	float stone_amount = mapped_stone;
	// Diffuse plane response only. No specular term and no polished dirt or foliage.
	painted *= 1.0 + stone_amount * (plane_light - 0.52) * energy * stone_strength * 0.13;
	painted += light_color.rgb * edge;
	float snow = step(0.025, source.b - source.r) * step(0.58, value) * (1.0 - actor);
	vec3 snow_light = source.rgb * mix(vec3(0.62, 0.74, 0.87), vec3(0.97, 1.0, 0.94), energy * 0.6 + lit * 0.3);
	painted = mix(painted, snow_light, snow * (0.80 + winter * 0.12));
	COLOR = vec4(clamp(painted, vec3(0.0), vec3(1.0)), source.a);
}
