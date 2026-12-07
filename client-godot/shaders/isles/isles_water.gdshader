shader_type spatial;
render_mode cull_back, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;

// Dual Gerstner swell with terrain-derived depth tint and shoreline contact.
// Preserve the existing opaque Mobile depth-write path: no alpha blend or scene-
// depth sampler. The admitted coastal heightfield remains the water-depth source.
uniform vec4 shallow_ocean_color : source_color = vec4(0.10, 0.78, 0.72, 1.0);
uniform vec4 deep_ocean_color : source_color = vec4(0.015, 0.14, 0.38, 1.0);
uniform vec4 foam_color : source_color = vec4(0.95, 0.98, 0.96, 1.0);
uniform float wave_speed : hint_range(0.1, 5.0, 0.05) = 1.25;
uniform float wave_amplitude : hint_range(0.0, 1.0, 0.01) = 0.4;
uniform float wave_frequency : hint_range(0.05, 0.6, 0.01) = 0.18;
uniform vec2 wave_direction_a = vec2(0.84, 0.54);
uniform vec2 wave_direction_b = vec2(-0.43, 0.90);
uniform float wave_steepness_a : hint_range(0.0, 1.0, 0.01) = 0.55;
uniform float wave_steepness_b : hint_range(0.0, 1.0, 0.01) = 0.40;
// Still-frame bow foam and stern trail. The moving ribbon in ShipWakeEffect
// remains the animated history; this term keeps a wake when the vessel is idle.
uniform vec2 vessel_xz = vec2(1.0, -5.8);
uniform vec2 vessel_forward = vec2(0.309, -0.951);
uniform float wake_strength : hint_range(0.0, 1.0) = 0.8;
uniform float swell_scale : hint_range(0.0, 1.5) = 1.0;
uniform float ripple_detail : hint_range(0.0, 1.0) = 0.9;
uniform float foam_amount : hint_range(0.0, 1.0) = 0.7;
// The capture harness sets this to the exact frame time. Ordinary gameplay
// continues to use Godot TIME when deterministic_capture is disabled.
uniform bool deterministic_capture = false;
uniform float capture_time_seconds = 0.0;


const float SEA_LEVEL = -0.35;
varying vec3 surface_world;
varying float swell_crest;

// Imported from the exact indexed PBR terrain mesh by PR #173's baker.
// Binds once at scene load. Unbound height data must never invent foam.
#include "res://shaders/coastal_shore_sampler.gdshaderinc"
uniform bool shoremap_bound = false;
uniform vec2 near_patch_half_extent = vec2(92.0, 70.0);

// Heightfield ring samples identify real nearby land; no periodic shoreline lattice.
const vec2 RING_DIRS[12] = vec2[12](
    vec2(1.0, 0.0), vec2(0.8660254, 0.5), vec2(0.5, 0.8660254), vec2(0.0, 1.0),
    vec2(-0.5, 0.8660254), vec2(-0.8660254, 0.5), vec2(-1.0, 0.0), vec2(-0.8660254, -0.5),
    vec2(-0.5, -0.8660254), vec2(0.0, -1.0), vec2(0.5, -0.8660254), vec2(0.8660254, -0.5)
);

float foam_hash(vec2 q) {
    return fract(sin(dot(q, vec2(127.1, 311.7))) * 43758.5453);
}

// Fraction of sampled ring points whose real heightfield is land.
float shore_land_fraction(vec2 p, float radius_m) {
    float land_fraction = 0.0;
    for (int i = 0; i < 12; i++) {
        vec2 sample_position = p + RING_DIRS[i] * radius_m;
        land_fraction += smoothstep(
            SEA_LEVEL - 0.08,
            SEA_LEVEL + 0.08,
            shore_terrain_height(sample_position)
        );
    }
    return land_fraction / 12.0;
}

void vertex() {
    float ocean_time = deterministic_capture ? capture_time_seconds : TIME;
    vec2 xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;

    // Two broad Gerstner components provide geometric swell on the bounded
    // near field. The shorter component follows deep-water dispersion so the
    // two wave trains do not drift at unrelated phase speeds.
    vec2 direction_a = length(wave_direction_a) > 0.001
        ? normalize(wave_direction_a) : vec2(1.0, 0.0);
    vec2 direction_b = length(wave_direction_b) > 0.001
        ? normalize(wave_direction_b) : vec2(0.0, 1.0);
    float wave_k_a = max(wave_frequency, 0.05);
    float wave_k_b = wave_k_a * 1.55;
    float safe_wave_speed = max(wave_speed, 0.0);
    float wave_phase_a = dot(xz, direction_a) * wave_k_a - ocean_time * safe_wave_speed;
    float wave_phase_b = dot(xz, direction_b) * wave_k_b
        - ocean_time * safe_wave_speed * sqrt(wave_k_b / wave_k_a);
    float amplitude = max(wave_amplitude, 0.0);
    float amplitude_a = amplitude * 0.65;
    float amplitude_b = amplitude * 0.35;
    float horizontal_a = amplitude_a * clamp(wave_steepness_a, 0.0, 1.0);
    float horizontal_b = amplitude_b * clamp(wave_steepness_b, 0.0, 1.0);
    float sin_a = sin(wave_phase_a);
    float cos_a = cos(wave_phase_a);
    float sin_b = sin(wave_phase_b);
    float cos_b = cos(wave_phase_b);
    vec2 horizontal_displacement = direction_a * horizontal_a * cos_a
        + direction_b * horizontal_b * cos_b;
    float vertical_displacement = amplitude_a * sin_a + amplitude_b * sin_b;

    // Retain the existing low-amplitude three-scale swell as fine movement;
    // the new Gerstner pair supplies the larger, physically coherent motion.
    float a = dot(xz, vec2(0.84, 0.54)) * 0.55 - ocean_time * 0.90;
    float b = dot(xz, vec2(-0.43, 0.90)) * 1.16 - ocean_time * 1.35;
    float c = dot(xz, vec2(0.95, -0.31)) * 2.25 - ocean_time * 1.90;
    float displacement = (sin(a) * 0.090 + sin(b) * 0.044 + sin(c) * 0.015) * swell_scale;
    float dx = (cos(a) * 0.090 * 0.55 * 0.84
              + cos(b) * 0.044 * 1.16 * -0.43
              + cos(c) * 0.015 * 2.25 * 0.95) * swell_scale;
    float dz = (cos(a) * 0.090 * 0.55 * 0.54
              + cos(b) * 0.044 * 1.16 * 0.90
              + cos(c) * 0.015 * 2.25 * -0.31) * swell_scale;

    // One contiguous ocean mesh; fade geometric swells outside near camera
    // distances without changing material colour or draw surface.
    // Distant water retains its animated per-pixel normal detail.
    float fade_x = 1.0 - smoothstep(near_patch_half_extent.x - 18.0,
        near_patch_half_extent.x - 1.0, abs(xz.x));
    float fade_z = 1.0 - smoothstep(near_patch_half_extent.y - 18.0,
        near_patch_half_extent.y - 1.0, abs(xz.y));
    float envelope = fade_x * fade_z;

    // Analytic Gerstner tangents plus the retained vertical-swell derivatives.
    // Wave phases and tangents are evaluated in world X/Z. Transform displacement
    // and normals back to local space so scene transforms remain valid.
    vec3 tangent_x = vec3(1.0, dx * envelope, 0.0);
    vec3 tangent_z = vec3(0.0, dz * envelope, 1.0);
    tangent_x += vec3(
        -horizontal_a * wave_k_a * direction_a.x * direction_a.x * sin_a,
        amplitude_a * wave_k_a * direction_a.x * cos_a,
        -horizontal_a * wave_k_a * direction_a.x * direction_a.y * sin_a
    ) * envelope;
    tangent_z += vec3(
        -horizontal_a * wave_k_a * direction_a.x * direction_a.y * sin_a,
        amplitude_a * wave_k_a * direction_a.y * cos_a,
        -horizontal_a * wave_k_a * direction_a.y * direction_a.y * sin_a
    ) * envelope;
    tangent_x += vec3(
        -horizontal_b * wave_k_b * direction_b.x * direction_b.x * sin_b,
        amplitude_b * wave_k_b * direction_b.x * cos_b,
        -horizontal_b * wave_k_b * direction_b.x * direction_b.y * sin_b
    ) * envelope;
    tangent_z += vec3(
        -horizontal_b * wave_k_b * direction_b.x * direction_b.y * sin_b,
        amplitude_b * wave_k_b * direction_b.y * cos_b,
        -horizontal_b * wave_k_b * direction_b.y * direction_b.y * sin_b
    ) * envelope;

    // Keep the far ocean at SEA_LEVEL: the mesh is positioned 0.18m below it.
    // Fading the base offset created a visible rectangular height shelf at the
    // near-patch boundary. Fade only the animated displacement.
    vec3 world_base_offset = vec3(0.0, 0.18, 0.0);
    vec3 world_wave_offset = vec3(
        horizontal_displacement.x,
        displacement + vertical_displacement,
        horizontal_displacement.y
    );
    VERTEX += transpose(MODEL_NORMAL_MATRIX)
        * (world_base_offset + world_wave_offset * envelope);
    vec3 world_normal = normalize(cross(tangent_z, tangent_x));
    NORMAL = normalize(transpose(mat3(MODEL_MATRIX)) * world_normal);
    surface_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    swell_crest = (displacement + vertical_displacement) * envelope;
}

uniform sampler2D ripple_noise : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D foam_noise : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec4 lagoon_color : source_color = vec4(0.42, 0.95, 0.86, 1.0);
uniform vec4 mid_color : source_color = vec4(0.05, 0.56, 0.70, 1.0);
uniform vec4 sky_reflect_color : source_color = vec4(0.70, 0.86, 0.95, 1.0);
uniform vec3 sun_dir_world = vec3(-0.55, 0.62, -0.55);
uniform bool high_quality = true;

// Isles stylised water (survival island). Toon depth bands from the baked
// coast heightfield, moving shoreline foam lines, flowing noise ripples that
// fade with distance (no periodic sine lattice), sun glints and a sky
// fresnel. Opaque, like the shared ocean, to keep early depth on Mobile.
void fragment() {
	float t = deterministic_capture ? capture_time_seconds : TIME;
	vec2 p = surface_world.xz;
	float coverage = shore_terrain_coverage(p) * float(shoremap_bound);
	float floor_y = shore_terrain_height(p);
	float depth_m = mix(9.0, max(SEA_LEVEL - floor_y, 0.0), coverage);
	float dist = length(surface_world - CAMERA_POSITION_WORLD);
	float near = 1.0 - smoothstep(25.0, 110.0, dist);

	// Flowing ripples: two scrolling samples of a seamless noise.
	vec2 r_uv1 = p * 0.045 + vec2(t * 0.012, t * 0.007);
	vec2 r_uv2 = p * 0.11 + vec2(-t * 0.018, t * 0.015);
	float r1 = texture(ripple_noise, r_uv1).r;
	float r2 = texture(ripple_noise, r_uv2).r;
	vec2 slope2 = vec2(r1 - 0.5, r2 - 0.5);
	float detail = high_quality ? near : near * 0.5;
	NORMAL_MAP = normalize(vec3(slope2 * 0.55 * ripple_detail * detail, 1.0)) * 0.5 + 0.5;

	// Toon depth bands, softened.
	float d = depth_m + (r1 - 0.5) * 0.35;
	vec3 col = mix(lagoon_color.rgb, shallow_ocean_color.rgb, smoothstep(0.25, 1.4, d));
	col = mix(col, mid_color.rgb, smoothstep(1.8, 3.6, d));
	col = mix(col, deep_ocean_color.rgb, smoothstep(4.5, 9.0, d));

	// Shoreline: solid contact foam plus two lines that roll in.
	float contact = coverage * (1.0 - smoothstep(0.03, 0.22, depth_m));
	float fn = texture(foam_noise, p * 0.32 + vec2(t * 0.02, 0.0)).r;
	float wave_line = 0.0;
	if (coverage > 0.0 && depth_m < 1.6) {
		float phase = fract(depth_m * 0.9 - t * 0.22);
		float line = smoothstep(0.0, 0.06, phase) * (1.0 - smoothstep(0.08, 0.2, phase));
		wave_line = line * (1.0 - smoothstep(0.6, 1.5, depth_m)) * smoothstep(0.35, 0.6, fn);
	}
	float foam = clamp(contact * smoothstep(0.2, 0.55, fn + 0.25) + wave_line * 0.85, 0.0, 1.0) * foam_amount;

	// Ship wake (kept from the shared ocean so the wreck/sailing scenes match).
	vec2 fwd = length(vessel_forward) > 0.001 ? normalize(vessel_forward) : vec2(0.0, -1.0);
	vec2 side = vec2(-fwd.y, fwd.x);
	vec2 rel = p - vessel_xz;
	float along = dot(rel, -fwd);
	float across = abs(dot(rel, side));
	float wake = smoothstep(0.6, 2.2, along) * (1.0 - smoothstep(9.0, 28.0, along))
		* (1.0 - smoothstep((1.15 + along * 0.16) * 0.28, 1.15 + along * 0.16, across))
		* smoothstep(0.45, 0.7, fn) * wake_strength * 0.6;
	foam = clamp(foam + wake, 0.0, 1.0);

	// Sky fresnel and sun glints.
	vec3 n_world = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 v_world = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	float fres = pow(1.0 - clamp(dot(n_world, v_world), 0.0, 1.0), 3.0);
	col = mix(col, sky_reflect_color.rgb, fres * 0.45);
	vec3 h = normalize(normalize(sun_dir_world) + v_world);
	float glint = pow(clamp(dot(n_world, h), 0.0, 1.0), 420.0) * step(0.62, r2) * (high_quality ? 1.0 : 0.0);

	ALBEDO = mix(col, foam_color.rgb, foam);
	EMISSION = vec3(1.0, 0.95, 0.85) * glint * 2.5 * near;
	ROUGHNESS = mix(0.32, 0.9, foam);
	METALLIC = 0.0;
	SPECULAR = mix(0.45, 0.05, foam);
}
