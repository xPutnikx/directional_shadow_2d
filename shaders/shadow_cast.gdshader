shader_type canvas_item;

// Screen-space shadow caster — per-pixel ray march toward the sun.
//
// For each ground pixel, marches pixel-by-pixel toward the sun looking for
// occluders (walls, fences, furniture). If an occluder is close enough that
// its shadow would reach back to this pixel, the pixel is darkened.
//
// The height map (height_map) encodes object height as grayscale:
//   1.0 = full wall height, 0.5 = fence, 0.14 = chest, 0.0 = empty ground.
//
// max_shadow_extent_px is computed by GDScript from sun elevation:
//   max_shadow_extent = wall_height_px / tan(elevation)
// It's the shadow length (in pixels) that a full-height (1.0) object casts.
// Shorter objects cast proportionally shorter shadows: extent * height.

// Grayscale height map — R channel = normalized object height (0.0–1.0).
uniform sampler2D height_map : filter_nearest, repeat_disable;
// Unit vector pointing toward the sun. March direction for occluder search.
uniform vec2 sun_direction = vec2(1.0, 0.0);
// Max shadow length in pixels for a full-height (1.0) object. Set by GDScript.
uniform float max_shadow_extent_px = 100.0;
// Shadow tint and base opacity.
uniform vec4 shadow_color : source_color = vec4(0.0, 0.0, 0.0, 0.4);
// 0.0 = hard-edged shadows, 1.0 = full linear fade toward shadow tip.
uniform float shadow_softness : hint_range(0.0, 1.0) = 0.85;
// Current camera zoom — scales march distance so shadows stay consistent.
uniform float camera_zoom : hint_range(0.2, 3.0) = 1.0;

void fragment() {
    vec2 march_dir = normalize(sun_direction);
    // Convert a 1-pixel step into UV space (screen pixels → 0..1 range).
    vec2 pixel_to_uv = SCREEN_PIXEL_SIZE;
	// TODO: camera zoom and movements changes the artifacts position and size
    // Scale extent by zoom so shadow length matches on-screen pixel distances.
    float max_extent = max_shadow_extent_px * camera_zoom;
    // One step = one pixel, so step count = extent rounded up.
    int step_count = int(ceil(max_extent));

    // Track the strongest shadow intensity found from any occluder.
    float strongest_shadow = 0.0;
	float my_height = texture(height_map, SCREEN_UV).r;
	// March far-to-near: the farthest occluder is checked first because it's
	// closest to the sun. If it casts a shadow that reaches us, anything shorter
	// in front of it is already in its shadow and irrelevant.
	for (int i = step_count; i >= 1; i--) {
		float s = float(i);
		// Sample the height map s pixels toward the sun from this pixel.
		vec2 reaching_distance_uv = SCREEN_UV + march_dir * s * pixel_to_uv;
		float occluder_height = texture(height_map, reaching_distance_uv).r;
		if (occluder_height >= 0.05) {
			// How far can this occluder's shadow reach? Proportional to its height.
			// A full wall (1.0) reaches max_extent; a fence (0.5) reaches half that.
			float occluder_reach = occluder_height * max_extent;

			// Does the shadow reach back to our pixel? (i = distance to occluder)
			if (abs(s - occluder_reach) <= 4.0) {
				// Where are we within the shadow? 0.0 = at the occluder, 1.0 = at the tip.
				float tip_proximity = s / occluder_reach;
				// At softness=0: full intensity everywhere. At softness=1: linear fade to tip.
				float intensity = mix(1.0, 1.0 - tip_proximity, shadow_softness);
				strongest_shadow = max(strongest_shadow, intensity);
				break;
			}
		}
	}
	COLOR = vec4(shadow_color.rgb, shadow_color.a * strongest_shadow);
	
}
