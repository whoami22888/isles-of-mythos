shader_type spatial;
render_mode unshaded, cull_front, depth_draw_opaque, shadows_disabled;

// Inverted-hull outline (next_pass) for characters, creatures and hero
// props: one consistent ink line ties the CC0 kits into a single style.
// Width scales with distance so far silhouettes do not thicken.
uniform vec4 outline_color : source_color = vec4(0.10, 0.07, 0.06, 1.0);
uniform float width = 0.018;

void vertex() {
	vec3 view_pos = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float scale = clamp(-view_pos.z * 0.15, 0.8, 3.0);
	vec3 n = normalize(NORMAL);
	VERTEX += n * width * scale / max(length((MODEL_MATRIX * vec4(1.0, 0.0, 0.0, 0.0)).xyz), 0.0001);
}

void fragment() {
	ALBEDO = outline_color.rgb;
}
