shader_type canvas_item;
render_mode unshaded;

uniform vec4 shade_color : source_color;
uniform vec4 light_color : source_color;
uniform vec4 haze_color : source_color;
uniform float depth = 0.5;

void fragment() {
	vec4 source = COLOR;
	float value = dot(source.rgb, vec3(0.299, 0.587, 0.114));
	vec3 painted = mix(shade_color.rgb, light_color.rgb, smoothstep(0.23, 0.82, value));
	painted = mix(painted, haze_color.rgb, depth);
	COLOR = vec4(painted, source.a);
}
