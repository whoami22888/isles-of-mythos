shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Isles survival terrain: one palette (sand / wet sand / lush and dry grass /
// rock) with CC0 Poly Haven textures used only for luminance detail and
// normals, so photo textures sit inside the stylised look instead of
// fighting it. World-space UVs (the coast mesh UVs stretch on cliffs);
// rock uses biplanar projection on steep faces.
uniform sampler2D sand_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_nor : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_nor : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_nor : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 sand_color : source_color = vec4(0.94, 0.82, 0.58, 1.0);
uniform vec4 wet_sand_color : source_color = vec4(0.70, 0.58, 0.40, 1.0);
uniform vec4 grass_color : source_color = vec4(0.21, 0.37, 0.12, 1.0);
uniform vec4 grass_dry_color : source_color = vec4(0.45, 0.47, 0.21, 1.0);
uniform vec4 rock_color : source_color = vec4(0.56, 0.50, 0.44, 1.0);
uniform float sea_level = -0.35;
uniform float tex_scale = 0.22;
uniform float detail_strength : hint_range(0.0, 1.0) = 0.55;
uniform float normal_strength : hint_range(0.0, 2.0) = 0.9;
uniform bool high_quality = true;
// Trodden-earth patches (world xz, radius) around camps.
uniform vec3 dirt_spots[4];
uniform vec4 dirt_color : source_color = vec4(0.52, 0.40, 0.26, 1.0);

varying vec3 world_pos;
varying vec3 world_nrm;

float lum(vec3 c) { return dot(c, vec3(0.3, 0.59, 0.11)); }

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 uv = world_pos.xz * tex_scale;
	float slope = 1.0 - clamp(world_nrm.y, 0.0, 1.0);
	float h = world_pos.y - sea_level;
	// Large-scale breakup from a very low-frequency sample of the grass map.
	float macro = lum(texture(grass_tex, world_pos.xz * 0.013).rgb) * 3.2;
	float sand_w = (1.0 - smoothstep(0.45, 1.35 + macro * 0.7, h)) * (1.0 - smoothstep(0.28, 0.52, slope));
	float rock_w = smoothstep(0.38, 0.62, slope + (macro - 0.8) * 0.12) * (1.0 - sand_w * 0.7);
	float grass_w = clamp(1.0 - sand_w - rock_w, 0.0, 1.0);
	float wet = 1.0 - smoothstep(0.02, 0.42, h);

	vec3 sand_s = texture(sand_tex, uv).rgb;
	vec3 grass_s = texture(grass_tex, uv * 1.3).rgb;
	vec2 rock_uv = abs(world_nrm.x) > abs(world_nrm.z) ? world_pos.zy : world_pos.xy;
	vec3 rock_s = texture(rock_tex, mix(uv, rock_uv * tex_scale, step(0.45, slope))).rgb;
	// Luminance relative to each texture's mean -> detail multiplier.
	float d_sand = mix(1.0, lum(sand_s) / 0.45, detail_strength);
	float d_grass = mix(1.0, lum(grass_s) / 0.24, detail_strength * 1.1);
	float d_rock = mix(1.0, lum(rock_s) / 0.30, detail_strength);

	vec3 sand = mix(sand_color.rgb, wet_sand_color.rgb, wet) * d_sand;
	vec3 grass = mix(grass_color.rgb, grass_dry_color.rgb, smoothstep(0.5, 1.2, macro)) * d_grass;
	// Mid-scale mottling (clumps and patches a few metres across) so slopes are not one flat tone.
	float mottle = lum(texture(grass_tex, world_pos.xz * 0.07 + vec2(0.37, 0.11)).rgb) / 0.24;
	grass *= clamp(mix(0.78, 1.14, mottle - 0.4), 0.72, 1.18);
	// Grass darkens slightly toward the sand edge (soil), never a hard seam.
	grass *= mix(0.86, 1.0, smoothstep(0.6, 1.8, h));
	vec3 rock = rock_color.rgb * d_rock;
	float dirt = 0.0;
	for (int i = 0; i < 4; i++) {
		if (dirt_spots[i].z > 0.0) {
			float r = length(world_pos.xz - dirt_spots[i].xy) / dirt_spots[i].z;
			dirt = max(dirt, 1.0 - smoothstep(0.45 + (macro - 0.8) * 0.2, 1.0, r));
		}
	}
	vec3 earth = dirt_color.rgb * d_sand * mix(0.9, 1.05, lum(grass_s) / 0.24);
	grass = mix(grass, earth, dirt);
	vec3 albedo = sand * sand_w + grass * grass_w + rock * rock_w;
	ALBEDO = clamp(albedo, 0.0, 1.0);
	ROUGHNESS = sand_w * mix(0.92, 0.42, wet) + grass_w * 0.86 + rock_w * 0.78;
	SPECULAR = mix(0.22, 0.5, wet * sand_w);
	if (high_quality) {
		vec3 n = texture(sand_nor, uv).rgb * sand_w
			+ texture(grass_nor, uv * 1.3).rgb * grass_w
			+ texture(rock_nor, mix(uv, rock_uv * tex_scale, step(0.45, slope))).rgb * rock_w;
		NORMAL_MAP = n;
		NORMAL_MAP_DEPTH = normal_strength;
	}
}
