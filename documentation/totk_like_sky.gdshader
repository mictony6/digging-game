// Sketch of a TotK-style sky + cloud layer for Godot 4. Untested: written from a reading of the game's shaders
// (see totk_sky_clouds_spec.md), with an analytic gradient standing in for the game's atmosphere table and your own
// noise textures standing in for its three cloud textures.
shader_type sky;
render_mode use_half_res_pass;

uniform sampler2D cloud_density : repeat_enable, filter_linear_mipmap;
uniform sampler2D cloud_flow    : repeat_enable, filter_linear_mipmap;

uniform vec3  zenith_color  = vec3(0.10, 0.20, 0.45);
uniform vec3  horizon_color = vec3(0.383, 0.443, 0.205);
uniform float haze_power    = 0.93;
uniform float exposure      = 1.0;

uniform float coverage_bias = 0.49;   // weather: higher = more cloud
uniform float flow_strength = 0.66;
uniform vec2  scroll        = vec2(0.0);
uniform vec3  cloud_body    = vec3(0.30, 0.34, 0.30);
uniform vec3  cloud_light   = vec3(0.13, 0.17, 0.11);
uniform vec3  cloud_rim     = vec3(1.09, 1.18, 0.54);

void sky() {
	vec3 dir = normalize(EYEDIR);
	float up = clamp(dir.y, 0.0, 1.0);

	// Sky gradient (stands in for the LUT lookup keyed on sun angle and elevation).
	float mu = dot(dir, normalize(-LIGHT0_DIRECTION)) * 0.5 + 0.5;
	vec3 sky_col = mix(horizon_color, zenith_color, pow(up, 0.5));
	sky_col += LIGHT0_COLOR * pow(mu, 16.0) * 0.15;       // glow around the sun

	// Haze toward the horizon, as in the game's sky shader.
	float haze = 1.0 - pow(up, haze_power);
	vec3 col = mix(sky_col, horizon_color, haze * 0.6);

	// Cloud plane with the game's horizon bend: r^16 push toward the edge.
	if (dir.y > 0.0) {
		vec2 d = dir.xz / (dir.y + 0.12);
		float r2 = dot(d, d) / 4.0;
		vec2 p = d + d * pow(r2, 8.0) * 1.8 / 2.0;

		// Domain warp from the streak texture, sampled at two scales with swapped axes.
		vec2 f1 = texture(cloud_flow, p * 8.0 * 0.1 + scroll).rg;
		vec2 f2 = texture(cloud_flow, p.yx * 4.0 * 0.1 + scroll * 0.7).rg;
		vec2 warp = (f1 + f2) * 0.5 * flow_strength * 0.1;

		// Two density samples, a second one with a different warp: their difference is the toon shading.
		float dens_a = texture(cloud_density, (p + warp) * 0.1 + scroll).r;
		float dens_b = texture(cloud_density, (p + warp * 1.6 + vec2(0.03, 0.0)) * 0.1 + scroll).r;

		float edge_fade = clamp((0.95 - sqrt(r2)) / 0.15, 0.0, 1.0);
		float a = clamp(dens_a + coverage_bias - 0.5, 0.0, 1.0) * edge_fade;
		float edge = clamp((dens_a - dens_b + 0.08) * 9.0, 0.0, 1.0);

		vec3 body = mix(cloud_body, cloud_light, edge);
		body += cloud_rim * 0.02 * pow(mu, 24.0) * edge;     // golden rim near the sun
		body = mix(body, horizon_color, haze * 0.5);          // melt into the horizon
		col = mix(col, body, a);
	}
	COLOR = col * exposure;
}
