// TotK-style sky: physically based single-scattering atmosphere (Rayleigh + Mie, ray-marched) plus a
// toon-lit, domain-warped cloud layer. See documentation/totk_sky_clouds_spec.md.
// LIGHT0_DIRECTION points toward the sun in sky shaders.
shader_type sky;

// ---- Atmosphere ----
group_uniforms atmosphere;
uniform float sun_intensity : hint_range(0.0, 60.0) = 22.0;
uniform float exposure : hint_range(0.0, 4.0) = 1.0;
uniform vec3  rayleigh_beta = vec3(5.8e-6, 13.5e-6, 33.1e-6); // per metre, sea level
uniform float mie_beta = 21e-6;
uniform float mie_g : hint_range(0.0, 0.99) = 0.76;
uniform float rayleigh_scale_height = 8000.0;
uniform float mie_scale_height = 1200.0;
uniform float camera_height = 800.0;
uniform vec3  ground_albedo : source_color = vec3(0.16, 0.18, 0.14);
uniform float haze_amount : hint_range(0.0, 1.0) = 0.35;  // pulls the horizon toward horizon_tint
uniform vec3  horizon_tint : source_color = vec3(0.62, 0.70, 0.78);

// ---- Clouds ----
group_uniforms clouds;
uniform sampler2D cloud_density : repeat_enable, filter_linear_mipmap;
uniform sampler2D cloud_flow    : repeat_enable, filter_linear_mipmap;
uniform float coverage_bias : hint_range(0.0, 1.0) = 0.44;  // weather: higher = more cloud
uniform float cloud_scale = 0.07;
uniform float flow_strength = 0.66;
uniform float flow_amount = 0.2;
uniform vec2  wind = vec2(0.002, 0.0007);
uniform float horizon_bend = 1.8;
uniform float plane_offset = 0.12;
uniform float edge_width : hint_range(0.0, 1.0) = 0.05;
uniform float edge_gain = 6.0;
uniform vec3  cloud_body_tint : source_color = vec3(0.92, 0.94, 1.0);
uniform vec3  cloud_shadow_tint : source_color = vec3(0.68, 0.74, 0.9);
uniform float cloud_rim_strength = 1.6;
uniform float overcast : hint_range(0.0, 1.0) = 0.0;   // 0 = fair weather, 1 = grey overcast
uniform vec3  overcast_tint : source_color = vec3(0.50, 0.58, 0.45);

const float R_PLANET = 6360e3;
const float R_ATMO = 6420e3;

// Distance along ray to exit sphere of radius r (origin inside); returns vec2(near, far).
vec2 ray_sphere(vec3 ro, vec3 rd, float r) {
	float b = dot(ro, rd);
	float c = dot(ro, ro) - r * r;
	float h = b * b - c;
	if (h < 0.0) return vec2(-1.0);
	h = sqrt(h);
	return vec2(-b - h, -b + h);
}

float phase_rayleigh(float c) { return 3.0 / (16.0 * PI) * (1.0 + c * c); }
float phase_mie(float c, float g) {
	float g2 = g * g;
	return 3.0 / (8.0 * PI) * ((1.0 - g2) * (1.0 + c * c)) / ((2.0 + g2) * pow(1.0 + g2 - 2.0 * g * c, 1.5));
}

// Optical depth (extinction) from point to the atmosphere edge along dir. Returns vec3 per-channel extinction integral.
vec3 sun_extinction(vec3 pos, vec3 sun, int light_steps) {
	vec2 hit = ray_sphere(pos, sun, R_ATMO);
	float len = hit.y / float(light_steps);
	float od_r = 0.0, od_m = 0.0;
	for (int i = 0; i < light_steps; i++) {
		vec3 p = pos + sun * (float(i) + 0.5) * len;
		float h = max(length(p) - R_PLANET, 0.0);
		od_r += exp(-h / rayleigh_scale_height) * len;
		od_m += exp(-h / mie_scale_height) * len;
	}
	return rayleigh_beta * od_r + mie_beta * 1.1 * od_m;
}

// Single-scattering radiance for a view direction. `trans_out` = view transmittance (for ground blending).
vec3 atmosphere(vec3 dir, vec3 sun, vec3 sun_rgb, int view_steps, int light_steps, out vec3 trans_out) {
	vec3 ro = vec3(0.0, R_PLANET + camera_height, 0.0);
	vec2 hit = ray_sphere(ro, dir, R_ATMO);
	float t_max = hit.y;
	vec2 g = ray_sphere(ro, dir, R_PLANET);
	if (g.x > 0.0) t_max = min(t_max, g.x);

	float seg = t_max / float(view_steps);
	float cos_t = dot(dir, sun);
	float pr = phase_rayleigh(cos_t);
	float pm = phase_mie(cos_t, mie_g);

	vec3 sum_r = vec3(0.0), sum_m = vec3(0.0);
	float od_r = 0.0, od_m = 0.0;
	for (int i = 0; i < view_steps; i++) {
		vec3 p = ro + dir * (float(i) + 0.5) * seg;
		float h = max(length(p) - R_PLANET, 0.0);
		float dr = exp(-h / rayleigh_scale_height) * seg;
		float dm = exp(-h / mie_scale_height) * seg;
		od_r += dr; od_m += dm;
		vec3 tau = rayleigh_beta * od_r + mie_beta * 1.1 * od_m + sun_extinction(p, sun, light_steps);
		// Skip light that is blocked by the planet.
		float shadow = ray_sphere(p, sun, R_PLANET).x > 0.0 ? 0.0 : 1.0;
		vec3 att = exp(-tau) * shadow;
		sum_r += dr * att;
		sum_m += dm * att;
	}
	trans_out = exp(-(rayleigh_beta * od_r + mie_beta * 1.1 * od_m));
	return sun_rgb * (sum_r * rayleigh_beta * pr + sum_m * mie_beta * pm);
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	vec3 sun = normalize(LIGHT0_DIRECTION);
	vec3 sun_rgb = LIGHT0_COLOR * sun_intensity;
	float mu = dot(dir, sun) * 0.5 + 0.5;

	// Atmosphere. Below the horizon we reuse the horizon colour and darken toward the ground.
	vec3 view_dir = normalize(vec3(dir.x, max(dir.y, 0.0005), dir.z));
	vec3 trans;
	vec3 sky_col = atmosphere(view_dir, sun, sun_rgb, 10, 4, trans);

	// Sun's colour as seen from the ground, used to tint clouds and the ground.
	vec3 sun_t = exp(-sun_extinction(vec3(0.0, R_PLANET + camera_height, 0.0), sun, 4));
	float up = clamp(dir.y, 0.0, 1.0);

	// Horizon haze (the game's yellow-green horizon band, here a tunable tint scaled by sun light).
	float haze = (1.0 - pow(up, 0.5)) * haze_amount;
	vec3 haze_col = horizon_tint * dot(sky_col, vec3(0.333)) * 1.2;
	sky_col = mix(sky_col, haze_col, haze);

	// Sun disc.
	float sun_cos = dot(dir, sun);
	float disc = smoothstep(0.99985, 0.99995, sun_cos);
	if (dir.y > 0.0) sky_col += sun_rgb * sun_t * disc * 4.0 * (1.0 - overcast);

	sky_col = mix(sky_col, overcast_tint * dot(sky_col, vec3(0.333)) * 0.75, overcast * 0.85);
	vec3 col = sky_col;

	if (dir.y > 0.0) {
		// Perspective cloud plane: big flat layer that recedes into horizontal bands at the horizon.
		vec2 p = dir.xz / (dir.y + plane_offset);
		vec2 sc = wind * TIME;

		// Gentle domain warp only: the reference has long calm bands, not swirls.
		vec2 f1 = texture(cloud_flow, p * cloud_scale * 2.0 + sc).rg;
		vec2 f2 = texture(cloud_flow, p.yx * cloud_scale + sc * 0.7).rg;
		vec2 warp = (f1 + f2 - 1.0) * 0.5 * flow_strength * flow_amount;

		vec2 uv_a = (p + warp) * cloud_scale + sc;
		vec2 uv_b = (p + warp * 1.8) * cloud_scale + sc + vec2(0.006, 0.010);
		float dens_a = texture(cloud_density, uv_a).r;
		float dens_b = texture(cloud_density, uv_b).r;

		// Coverage: broken (thresholded) for fair weather, nearly full and soft for overcast.
		float broken = smoothstep(0.0, 1.0, clamp((dens_a + coverage_bias - 0.88) * 4.0, 0.0, 1.0));
		float soft = clamp(0.85 + (dens_a - 0.5) * 0.9, 0.0, 1.0);
		float fade = smoothstep(0.02, 0.25, dir.y);
		float coverage = mix(broken, soft, overcast) * fade;

		// Toon self-shadow from the two-layer difference, kept low-contrast.
		float edge = smoothstep(0.15, 0.85, clamp((dens_a - dens_b + edge_width) * edge_gain, 0.0, 1.0));
		float thick = smoothstep(0.35, 0.7, dens_a);   // thick cloud is darker/greyer when overcast

		vec3 ambient = atmosphere(vec3(0.0, 1.0, 0.0), sun, sun_rgb, 4, 3, trans) * 0.9;
		vec3 lit = (sun_t * sun_rgb * max(sun.y, 0.0) * 0.09 + ambient * 0.8) * cloud_body_tint;
		vec3 shade = (ambient * 1.0 + sun_t * sun_rgb * 0.03) * cloud_shadow_tint;
		vec3 body = mix(lit, shade, edge);
		// Overcast: cloud tone is a dim green-grey, modulated by thickness.
		float lum = dot(body, vec3(0.333));
		vec3 grey = overcast_tint * lum * mix(1.1, 0.55, thick) * 0.9;
		body = mix(body, grey, overcast);

		float rim = pow(mu, 20.0) * (1.0 - coverage * 0.5) * clamp(1.0 - edge, 0.0, 1.0) * smoothstep(0.0, 0.5, coverage);
		body += sun_t * sun_rgb * rim * cloud_rim_strength * 0.05 * (1.0 - overcast);

		// Aerial perspective: clouds melt into the horizon haze.
		float melt = 1.0 - smoothstep(0.02, 0.5, dir.y);
		body = mix(body, sky_col, melt * 0.8);
		col = mix(sky_col, body, coverage);
	} else {
		// Ground below the horizon: simple lit albedo fading into the horizon colour.
		vec3 ambient = atmosphere(vec3(0.0, 1.0, 0.0), sun, sun_rgb, 4, 3, trans) * 0.5;
		vec3 gcol = ground_albedo * (ambient + sun_t * sun_rgb * max(sun.y, 0.0) * 0.3);
		col = mix(sky_col, gcol, smoothstep(0.0, 0.12, -dir.y));
	}

	COLOR = col * exposure;
}
