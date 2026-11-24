shader_type canvas_item;
render_mode unshaded;

group_uniforms Color_Grade;
uniform float brightness : hint_range(-0.10, 0.10, 0.005) = -0.025;
uniform float contrast : hint_range(0.75, 1.35, 0.01) = 1.10;
uniform float saturation : hint_range(0.0, 1.25, 0.01) = 0.80;
uniform float shadow_tint_strength : hint_range(0.0, 0.25, 0.005) = 0.08;
uniform vec4 shadow_tint_color : source_color = vec4(0.38, 0.50, 0.68, 1.0);
uniform float shadow_luminance_start : hint_range(0.0, 0.5, 0.01) = 0.12;
uniform float shadow_luminance_end : hint_range(0.05, 0.8, 0.01) = 0.42;

group_uniforms Highlight_Compression;
uniform float highlight_threshold : hint_range(0.3, 0.9, 0.01) = 0.52;
uniform float highlight_compression : hint_range(0.0, 1.0, 0.01) = 0.55;
uniform float highlight_rolloff : hint_range(0.5, 8.0, 0.1) = 3.0;

group_uniforms Vignette;
uniform float vignette_strength : hint_range(0.0, 0.5, 0.01) = 0.28;
uniform float vignette_start : hint_range(0.2, 1.5, 0.01) = 0.78;
uniform float vignette_end : hint_range(0.6, 2.2, 0.01) = 1.75;
uniform float left_edge_vignette_scale : hint_range(0.0, 1.0, 0.01) = 0.35;

const vec3 LUMINANCE_WEIGHTS = vec3(0.2126, 0.7152, 0.0722);


vec3 linear_to_srgb(vec3 linear_color) {
	vec3 safe_color = max(linear_color, vec3(0.0));
	vec3 low_range = safe_color * 12.92;
	vec3 high_range = 1.055 * pow(safe_color, vec3(1.0 / 2.4)) - vec3(0.055);
	return mix(high_range, low_range, step(safe_color, vec3(0.0031308)));
}


vec3 srgb_to_linear(vec3 srgb_color) {
	vec3 safe_color = max(srgb_color, vec3(0.0));
	vec3 low_range = safe_color / 12.92;
	vec3 high_range = pow((safe_color + vec3(0.055)) / 1.055, vec3(2.4));
	return mix(high_range, low_range, step(safe_color, vec3(0.04045)));
}


void fragment() {
	vec4 background_pixel = COLOR;
	vec3 graded = linear_to_srgb(background_pixel.rgb);

	float original_luminance = dot(graded, LUMINANCE_WEIGHTS);
	graded = mix(vec3(original_luminance), graded, saturation);
	graded = (graded - vec3(0.18)) * contrast + vec3(0.18) + vec3(brightness);
	graded = max(graded, vec3(0.0));

	float shadow_luminance = dot(graded, LUMINANCE_WEIGHTS);
	float shadow_mask = 1.0 - smoothstep(shadow_luminance_start, shadow_luminance_end, shadow_luminance);
	vec3 tint_srgb = linear_to_srgb(shadow_tint_color.rgb);
	float tint_luminance = max(dot(tint_srgb, LUMINANCE_WEIGHTS), 0.0001);
	vec3 tint_weights = tint_srgb / tint_luminance;
	vec3 tinted_shadows = shadow_luminance * tint_weights;
	graded = mix(graded, tinted_shadows, shadow_mask * shadow_tint_strength);

	float highlight_luminance = dot(graded, LUMINANCE_WEIGHTS);
	float highlight_excess = max(highlight_luminance - highlight_threshold, 0.0);
	float rolled_luminance = highlight_threshold + highlight_excess / (1.0 + highlight_excess * highlight_rolloff);
	float compressed_luminance = mix(highlight_luminance, rolled_luminance, highlight_compression);
	graded *= compressed_luminance / max(highlight_luminance, 0.0001);

	vec2 screen_centered = SCREEN_UV * 2.0 - vec2(1.0);
	screen_centered.x *= SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	float vignette_mask = smoothstep(vignette_start, vignette_end, length(screen_centered));
	float left_edge_protection = mix(left_edge_vignette_scale, 1.0, smoothstep(0.0, 0.52, SCREEN_UV.x));
	float vignette_amount = vignette_mask * vignette_strength * left_edge_protection;
	graded *= 1.0 - vignette_amount;

	COLOR = vec4(srgb_to_linear(graded), background_pixel.a);
