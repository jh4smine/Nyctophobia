shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;
uniform float darkness_opacity : hint_range(0.0, 0.75) = 0.0;
uniform float vignette_intensity : hint_range(0.0, 0.7) = 0.0;
uniform float vignette_radius : hint_range(0.3, 1.0) = 0.58;
uniform float vignette_feather : hint_range(0.1, 0.8) = 0.42;
uniform float radial_blur_strength : hint_range(0.0, 0.4) = 0.0;
uniform float center_sharpness : hint_range(0.0, 0.5) = 0.18;
uniform float peripheral_blur_falloff : hint_range(0.5, 2.5) = 1.35;
uniform float blur_fade_intensity : hint_range(0.0, 1.0) = 0.0;
uniform vec2 focal_point = vec2(0.5, 0.5);

const int RADIAL_BLUR_TAPS = 14;


void fragment() {
	vec2 screen_uv = SCREEN_UV;
	vec3 scene_color = textureLod(screen_texture, screen_uv, 0.0).rgb;

	vec2 centered_uv = screen_uv - vec2(0.5);
	float aspect_ratio = SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	float radial_distance = length(vec2(centered_uv.x * aspect_ratio, centered_uv.y));

	vec2 focal_aspect_uv = vec2(focal_point.x * aspect_ratio, focal_point.y);
	vec2 pixel_aspect_uv = vec2(screen_uv.x * aspect_ratio, screen_uv.y);
	vec2 toward_focal_point = focal_aspect_uv - pixel_aspect_uv;
	vec2 farthest_corner_delta = max(
		focal_aspect_uv,
		vec2(aspect_ratio, 1.0) - focal_aspect_uv
	);
	float farthest_corner = length(farthest_corner_delta);
	float blur_radius = length(toward_focal_point);
	float normalized_radius = blur_radius / max(farthest_corner, 0.0001);
	float peripheral_region = smoothstep(center_sharpness, 1.0, normalized_radius);
	peripheral_region = pow(peripheral_region, peripheral_blur_falloff);

	if (radial_blur_strength > 0.00001 && blur_fade_intensity > 0.00001 && peripheral_region > 0.0001) {
		float sample_span = radial_blur_strength * peripheral_region;
		vec3 radial_blur = scene_color;
		float accumulated_weight = 1.0;
		for (int tap = 1; tap < RADIAL_BLUR_TAPS; tap++) {
			float fraction = float(tap) / float(RADIAL_BLUR_TAPS - 1);
			vec2 sample_aspect_uv = pixel_aspect_uv + toward_focal_point * sample_span * fraction;
			vec2 sample_uv = vec2(sample_aspect_uv.x / aspect_ratio, sample_aspect_uv.y);
			sample_uv = clamp(sample_uv, vec2(0.0), vec2(1.0));
			// Slightly favor samples farther toward the focal point to lengthen
			// the peripheral streaks while retaining the current pixel center.
			float sample_weight = mix(0.9, 1.15, fraction);
			radial_blur += textureLod(screen_texture, sample_uv, 0.0).rgb * sample_weight;
			accumulated_weight += sample_weight;
		}
		radial_blur /= accumulated_weight;
		scene_color = mix(scene_color, radial_blur, blur_fade_intensity * peripheral_region);
	}

	float edge_falloff = smoothstep(vignette_radius, vignette_radius + vignette_feather, radial_distance);
	float total_darkness = clamp(darkness_opacity + edge_falloff * vignette_intensity, 0.0, 0.85);

	COLOR = vec4(scene_color * (1.0 - total_darkness), 1.0);
}
