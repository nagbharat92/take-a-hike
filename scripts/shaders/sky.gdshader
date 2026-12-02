shader_type canvas_item;
render_mode unshaded;

uniform vec4 zenith : source_color;
uniform vec4 horizon : source_color;
uniform vec4 sky_light : source_color;
uniform float energy = 0.7;
uniform float world_clock = 0.0;
uniform float day_fraction = 0.28;
uniform float night_amount = 0.0;
uniform float cloud_cover = 0.12;

void fragment() {
	vec2 uv = UV;
	vec3 sky = mix(zenith.rgb, horizon.rgb, smoothstep(0.0, 0.85, uv.y));
	float aura = exp(-length((uv - vec2(0.68, 0.20)) * vec2(2.7, 3.4)) * 3.0);
	sky = mix(sky, sky_light.rgb, aura * (0.26 + energy * 0.25));
	vec2 pixel = floor(uv * vec2(640.0, 360.0)) / vec2(640.0, 360.0);
	float cloud = sin(pixel.x * 8.0 - world_clock * 0.018 + sin(pixel.y * 15.0) * 1.8);
	cloud *= smoothstep(0.06, 0.2, uv.y) * (1.0 - smoothstep(0.28, 0.48, uv.y));
	sky = mix(sky, mix(sky_light.rgb, horizon.rgb, 0.55), max(cloud, 0.0) * (0.045 + cloud_cover * 0.24));
	float angle = (day_fraction - 0.25) * 6.283185;
	vec2 sun = vec2(0.5 + cos(angle) * 0.34, 0.49 - sin(angle) * 0.36);
	vec2 moon = vec2(0.5 - cos(angle) * 0.34, 0.49 + sin(angle) * 0.36);
	float sun_disc = 1.0 - step(0.013, length((pixel - sun) * vec2(1.0, 0.5625)));
	float moon_disc = 1.0 - step(0.010, length((pixel - moon) * vec2(1.0, 0.5625)));
	sky = mix(sky, sky_light.rgb, sun_disc * (1.0 - night_amount) * (1.0 - cloud_cover * 0.7));
	sky = mix(sky, vec3(0.78, 0.85, 0.83), moon_disc * night_amount * (1.0 - cloud_cover * 0.6));
	vec2 star_cell = floor(pixel * vec2(160.0, 90.0));
	float hash = fract(sin(dot(star_cell, vec2(127.1, 311.7))) * 43758.5453);
	float star = step(0.995, hash) * step(fract(pixel.x * 160.0), 0.20)
		* step(fract(pixel.y * 90.0), 0.22) * (1.0 - smoothstep(0.05, 0.45, uv.y));
	sky += vec3(star * night_amount * (1.0 - cloud_cover) * 0.55);
	COLOR = vec4(sky, 1.0);
}
