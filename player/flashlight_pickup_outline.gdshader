shader_type spatial;
render_mode cull_front, unshaded, depth_draw_opaque;

uniform vec3 outline_color : source_color = vec3(1.0);
uniform float outline_thickness : hint_range(0.002, 0.02, 0.001) = 0.008;

void vertex() {
	VERTEX += NORMAL * outline_thickness;
}

void fragment() {
	ALBEDO = outline_color;
}
