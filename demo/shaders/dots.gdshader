// One MultiMesh instance per agent. Positions come from two float textures written once per tick
// (previous and current tick); the vertex shader interpolates with the clock's alpha and stretches each
// dot into a short streak along its motion, so drawing 10,000+ agents costs no GDScript work per frame.
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D pos_now : filter_nearest;
uniform sampler2D pos_prev : filter_nearest;
uniform float alpha = 1.0;
uniform int tex_width = 256;
uniform vec4 ink : source_color = vec4(0.922, 0.914, 0.882, 1.0);
uniform float base_alpha = 0.5;
uniform float speed_gain = 0.22;
// Streak length in dot widths per unit moved in one tick.
uniform float streak = 1.6;
uniform float max_stretch = 6.0;
// Overall brightness; the view lowers it as the agent count grows.
uniform float dim = 1.0;

varying vec2 v_uv;
varying float v_shade;

void vertex() {
	ivec2 tc = ivec2(INSTANCE_ID % tex_width, INSTANCE_ID / tex_width);
	vec2 a = texelFetch(pos_prev, tc, 0).xy;
	vec2 b = texelFetch(pos_now, tc, 0).xy;
	vec2 d = b - a;
	float sp = length(d);
	// A jump (restore, respawn) is not motion: draw a plain dot.
	if (sp > 40.0) {
		a = b;
		d = vec2(0.0);
		sp = 0.0;
	}
	vec2 dir = sp > 1e-4 ? d / sp : vec2(1.0, 0.0);
	vec2 nrm = vec2(-dir.y, dir.x);
	float half_size = abs(VERTEX.x);
	float stretch = min(1.0 + sp * streak, max_stretch);
	// Quad corner -> streak corner: the head stays on the agent, the tail trails behind it.
	vec2 local = dir * (VERTEX.x * stretch - (stretch - 1.0) * half_size) + nrm * VERTEX.y;
	VERTEX = mix(a, b, alpha) + local;
	v_uv = UV;
	v_shade = clamp(base_alpha + sp * speed_gain, 0.0, 1.0) * dim;
}

void fragment() {
	// Round across the streak, brightest at the head, fading towards the tail.
	vec2 q = v_uv - vec2(0.5);
	float across = 1.0 - smoothstep(0.28, 0.5, abs(q.y));
	float along = smoothstep(0.0, 0.55, v_uv.x) * (1.0 - smoothstep(0.86, 1.0, v_uv.x));
	COLOR = vec4(ink.rgb, ink.a * v_shade * across * mix(0.35, 1.0, along));
}
