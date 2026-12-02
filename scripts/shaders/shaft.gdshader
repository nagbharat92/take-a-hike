shader_type canvas_item;
render_mode unshaded;

uniform vec4 beam_color : source_color;
uniform float energy = 0.7;
uniform float clock = 0.0;

void fragment() {
	float edges = 1.0 - smoothstep(0.32, 1.0, abs(UV.x));
	float ends = sin(clamp(UV.y, 0.0, 1.0) * 3.14159265);
	float breath = 0.94 + sin(clock * 0.37) * 0.06;
	COLOR = vec4(beam_color.rgb, edges * ends * energy * breath * 0.14);
}
