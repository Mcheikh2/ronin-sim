// The density field the agents steer by (SwarmSim.density: agents per grid cell, already smoothed by
// the simulation), drawn as a quiet grey fill with contour lines. One float texel per cell; a cubic
// B-spline over 4 x 4 texels makes the field smooth enough (C2) for clean contours.
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D density_tex : filter_nearest, repeat_disable;
uniform vec2 grid_size = vec2(75.0, 53.0);
// Density drawn at full fill; the view sets it from the mean agents per cell.
uniform float ref_count = 14.0;
uniform float levels = 5.0;
uniform float amount = 1.0;
uniform vec4 ground : source_color = vec4(0.071, 0.071, 0.067, 1.0);
uniform vec4 fill_high : source_color = vec4(0.204, 0.2, 0.184, 1.0);
uniform vec4 line : source_color = vec4(0.369, 0.361, 0.333, 1.0);

float cell(ivec2 c) {
	c = clamp(c, ivec2(0), ivec2(grid_size) - ivec2(1));
	return texelFetch(density_tex, c, 0).r;
}

vec4 bspline(float t) {
	float t2 = t * t;
	float t3 = t2 * t;
	return vec4(
		(1.0 - t) * (1.0 - t) * (1.0 - t),
		3.0 * t3 - 6.0 * t2 + 4.0,
		-3.0 * t3 + 3.0 * t2 + 3.0 * t + 1.0,
		t3) / 6.0;
}

float row(ivec2 c, vec4 w) {
	return w.x * cell(c + ivec2(-1, 0)) + w.y * cell(c) + w.z * cell(c + ivec2(1, 0)) + w.w * cell(c + ivec2(2, 0));
}

float density(vec2 uv) {
	vec2 g = uv * grid_size - 0.5;
	vec2 i = floor(g);
	vec2 f = g - i;
	ivec2 c = ivec2(i);
	vec4 wx = bspline(f.x);
	vec4 wy = bspline(f.y);
	return wy.x * row(c + ivec2(0, -1), wx) + wy.y * row(c, wx) + wy.z * row(c + ivec2(0, 1), wx) + wy.w * row(c + ivec2(0, 2), wx);
}

void fragment() {
	float d = max(density(UV), 0.0);
	// Fill saturates at ref_count; contour levels keep going, so dense peaks read as summits, not plateaus.
	float lv = log(1.0 + d) / log(1.0 + ref_count);
	float v = clamp(lv, 0.0, 1.0);
	vec3 col = mix(ground.rgb, fill_high.rgb, v * amount);
	float x = lv * levels;
	float w = max(fwidth(x), 1e-4);
	float dist = abs(fract(x + 0.5) - 0.5);
	float l = 1.0 - smoothstep(0.0, w * 1.2, dist);
	col = mix(col, line.rgb, l * step(0.5, x) * amount);
	COLOR = vec4(col, 1.0);
}
