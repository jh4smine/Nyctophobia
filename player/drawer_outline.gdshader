shader_type spatial;
render_mode cull_front, unshaded, depth_draw_opaque;

uniform float outline_thickness = 0.003;

void vertex() {
	VERTEX += NORMAL * outline_thickness;
}

void fragment() {
	ALBEDO = vec3(1.0);
}
