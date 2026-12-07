shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_disabled, depth_draw_opaque;

// Grass clumps for MultiMesh: tapered blade cards (alpha from UV, no
// texture), colour from root to tip, wind sway weighted by height, distance
// fade (alpha scissor dither) so far grass costs nothing visible.
uniform vec4 root_color : source_color = vec4(0.10, 0.26, 0.07, 1.0);
uniform vec4 tip_color : source_color = vec4(0.44, 0.64, 0.22, 1.0);
uniform float wind_strength = 0.12;
uniform float wind_speed = 1.6;
uniform vec2 wind_dir = vec2(0.8, 0.6);
uniform float fade_start = 18.0;
uniform float fade_end = 30.0;

varying float tip;
varying float tint;

void vertex() {
	tip = 1.0 - UV.y;
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float phase = dot(world.xz, wind_dir) * 0.35 + TIME * wind_speed + INSTANCE_CUSTOM.r * 6.28;
	float gust = sin(phase) * 0.7 + sin(phase * 2.3 + 1.1) * 0.3;
	vec3 bend = vec3(wind_dir.x, 0.0, wind_dir.y) * gust * wind_strength * tip * tip;
	VERTEX += (inverse(MODEL_MATRIX) * vec4(bend, 0.0)).xyz;
	tint = INSTANCE_CUSTOM.g;
}

void fragment() {
	// UV.y = 1 at the root, 0 at the tip: full width at the ground, tapering to a point.
	float width = UV.y;
	float edge = abs(UV.x - 0.5) * 2.0;
	float blade = step(edge, pow(width, 0.75));
	float dist = length(VERTEX);
	float fade = 1.0 - smoothstep(fade_start, fade_end, dist);
	// Ordered dither for the fade so it stays opaque (cheap on Mobile).
	vec2 cell = mod(floor(FRAGCOORD.xy), 4.0);
	float dither = (mod(cell.x + cell.y * 2.0, 4.0) + 0.5) / 4.0;
	if (blade < 0.5 || fade < dither) {
		discard;
	}
	vec3 c = mix(root_color.rgb, tip_color.rgb, tip);
	ALBEDO = c * mix(0.85, 1.12, tint);
	BACKLIGHT = vec3(0.12, 0.16, 0.05) * tip;
	ROUGHNESS = 0.9;
	AO = mix(0.55, 1.0, tip);
	AO_LIGHT_AFFECT = 0.6;
}
