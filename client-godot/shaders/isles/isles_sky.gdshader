shader_type sky;
render_mode use_debanding;

// Stylised tropical sky: gradient, soft sun halo, drifting cumulus from a
// seamless noise (two octaves, lit side brighter), warm horizon haze.
uniform vec4 top_color : source_color = vec4(0.20, 0.50, 0.92, 1.0);
uniform vec4 horizon_color : source_color = vec4(0.78, 0.89, 0.96, 1.0);
uniform vec4 haze_color : source_color = vec4(0.98, 0.90, 0.78, 1.0);
uniform vec4 below_color : source_color = vec4(0.55, 0.72, 0.86, 1.0);
uniform vec4 cloud_color : source_color = vec4(1.0, 0.99, 0.97, 1.0);
uniform vec4 cloud_shade : source_color = vec4(0.70, 0.76, 0.86, 1.0);
uniform sampler2D cloud_noise : filter_linear_mipmap, repeat_enable;
uniform float cloud_cover : hint_range(0.0, 1.0) = 0.48;
uniform float cloud_speed = 0.004;

void sky() {
	vec3 d = EYEDIR;
	float y = d.y;
	vec3 col = mix(horizon_color.rgb, top_color.rgb, smoothstep(0.0, 0.55, y));
	vec3 sun_dir = LIGHT0_ENABLED ? LIGHT0_DIRECTION : vec3(0.0, 0.6, -0.8);
	float sun_dot = max(dot(d, sun_dir), 0.0);
	// Warm haze near the horizon on the sun side.
	col = mix(col, haze_color.rgb, (1.0 - smoothstep(0.0, 0.18, abs(y))) * (0.35 + 0.45 * pow(sun_dot, 3.0)));
	if (y > 0.0) {
		vec2 uv = d.xz / (y + 0.12) * 0.22 + vec2(TIME * cloud_speed, TIME * cloud_speed * 0.4);
		float n = texture(cloud_noise, uv).r * 0.65 + texture(cloud_noise, uv * 2.7 + 0.3).r * 0.35;
		float c = smoothstep(1.0 - cloud_cover, 1.0 - cloud_cover + 0.16, n);
		float lit = texture(cloud_noise, uv - sun_dir.xz * 0.03).r;
		vec3 cc = mix(cloud_shade.rgb, cloud_color.rgb, clamp(0.55 + (n - lit) * 4.0, 0.0, 1.0));
		col = mix(col, cc, c * smoothstep(0.02, 0.16, y) * 0.92);
	} else {
		col = mix(horizon_color.rgb, below_color.rgb, smoothstep(0.0, -0.2, y));
	}
	// Sun disc and halo.
	col += vec3(1.0, 0.92, 0.75) * (pow(sun_dot, 900.0) * 6.0 + pow(sun_dot, 24.0) * 0.25);
	COLOR = col;
}
