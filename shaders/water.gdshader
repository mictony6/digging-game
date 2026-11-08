shader_type spatial;
render_mode depth_draw_opaque, cull_back, diffuse_burley;

group_uniforms Colors;
uniform float roughness : hint_range(0.0, 1.0, 0.01)  = 0.2;
group_uniforms NormalMaps;
uniform sampler2D normalMapA : hint_normal, filter_linear_mipmap_anisotropic ;
uniform sampler2D normalMapB : hint_normal, filter_linear_mipmap_anisotropic;
uniform float normalMapAStrength = 0.5;
uniform float normalMapBStrength = 0.5;
// Fine ripples: normalMapA resampled at a higher tiling on top of A and B, so
// glints get small and crisp without a higher-res texture. Fragment-only --
// too small to be worth displacing the mesh for.
uniform float detailScale : hint_range(1.0, 16.0, 0.1) = 4.0;
uniform float detailStrength : hint_range(0.0, 1.0, 0.01) = 0.3;
uniform vec2 movementDirectionDetail = vec2(0.05, -0.15);
group_uniforms Movement;
uniform float uvScale = 1.0;
group_uniforms Swell;
// Large slow waves: the normal maps resampled at a tiny world-space tiling so
// their noise stretches into swells meters across. World space (not UV) keeps
// adjacent water tiles seamless and the height independent of node scale.
uniform float heightScale : hint_range(0.0, 2.0, 0.01) = 0.15; // meters
uniform float swellScale : hint_range(0.005, 0.5, 0.005) = 0.05; // texture tiles per meter
uniform float swellSpeed : hint_range(0.0, 2.0, 0.01) = 0.2;
uniform vec2 movementDirection = vec2(0.1, 0.1);
uniform vec2 movementDirectionA = vec2(0.1, 0.1);
uniform vec2 movementDirectionB = vec2(-0.1, 0.1);
uniform float movementStrength = 0.5;
group_uniforms Refraction;
uniform float refractionStrength : hint_range(0.0, 0.1, 0.001) = 0.02;
group_uniforms Reflection;
// Sampling the screen/depth textures forces this material into the
// transparent pass, which Godot's built-in SSR never touches. Reflections are
// instead raymarched here against the depth texture (see trace_ssr), with the
// ReflectionProbe/sky IBL as the fallback wherever the ray misses.
uniform float metallic : hint_range(0.0, 1.0, 0.01) = 0.0;
uniform bool ssr_enabled = true;
uniform int ssr_steps : hint_range(4, 64) = 24;
uniform float ssr_max_distance : hint_range(1.0, 100.0, 0.5) = 20.0;
// Max depth gap at the refined hit still counted as a hit -- rejects rays
// that slip behind foreground objects instead of reflecting them.
uniform float ssr_thickness : hint_range(0.01, 5.0, 0.01) = 0.5;
uniform float ssr_strength : hint_range(0.0, 1.0, 0.01) = 1.0;
uniform float ssr_edge_fade : hint_range(0.0, 0.5, 0.01) = 0.1;
// Screen-texture mip level for the reflection; scaled up with ray length so
// reflections soften the farther the reflected object is from the surface.
uniform float ssr_blur : hint_range(0.0, 6.0, 0.1) = 0.0;
// Full normal-map detail makes reflections noisy; blend toward the
// geometric normal for a calmer mirror.
uniform float ssr_normal_influence : hint_range(0.0, 1.0, 0.01) = 0.3;
group_uniforms Foam;
uniform sampler2D foamTexture : filter_linear_mipmap_anisotropic;
uniform vec4 foamColor : source_color = vec4(1.0);
uniform float foamDepth : hint_range(0.0, 5.0, 0.01) = 1.0;
uniform float foamStrength : hint_range(0.0, 1.0, 0.01) = 0.8;
uniform float foamScale : hint_range(0.01, 4.0, 0.01) = 0.3; // texture tiles per meter -- lower = bigger foam
// Width of the dissolve edge: the depth mask thresholds the foam texture
// rather than dimming it, so foam thins into specks instead of fading grey.
uniform float foamSoftness : hint_range(0.01, 1.0, 0.01) = 0.15;
uniform float foamDistortion : hint_range(0.0, 0.5, 0.01) = 0.1;
uniform float foamSpeed : hint_range(0.0, 2.0, 0.01) = 0.3;
// Lines that form out in the water and travel toward the shore.
uniform float foamBandCount : hint_range(0.0, 8.0, 0.1) = 2.0;
uniform float foamBandSpeed : hint_range(0.0, 4.0, 0.01) = 1.0;
group_uniforms Edge;
// Fades the whole surface out over this many meters (camera depth) where it
// meets geometry, hiding the hard intersection line. 0 disables.
uniform float edgeFadeDistance : hint_range(0.0, 1.0, 0.01) = 0.1;
group_uniforms WakeFoam;
// Collar around the player (set by WaterEffects from swim speed) and the
// trail behind them, which spreads and thins as it ages.
uniform float wakeFoamOrigin : hint_range(0.0, 1.0, 0.01) = 0.0;
uniform float wakeFoamStrength : hint_range(0.0, 1.0, 0.01) = 0.8;
uniform float wakeFoamFalloff : hint_range(0.5, 10.0, 0.1) = 3.0;
group_uniforms Absorption;
// Per-channel Beer-Lambert: white light that travels absorptionDistance
// meters through the water comes out as absorptionColor. Longer paths
// (deeper water, grazing views) darken and shift further toward it.
uniform vec4 absorptionColor : source_color = vec4(0.45, 0.75, 0.7, 1.0);
uniform float absorptionDistance : hint_range(0.1, 20.0, 0.1) = 2.0;
// Light scattered back out by the water itself. It fills in only as much as
// the absorption takes away, so shallow water stays clear.
uniform vec4 scatterColor : source_color = vec4(0.05, 0.12, 0.1, 1.0);
group_uniforms Ripples;
uniform vec2 ripple_origin = vec2(99999.0, 99999.0);
uniform float ripple_origin_scale : hint_range(0.0, 1.0, 0.01) = 1.0;
uniform vec2 ripple_trail_pos[12];
// Ages are initialized to sit past ripple_trail_lifetime by WaterEffects at
// _ready() so unpopulated slots fade to zero contribution instead of reading
// as an always-fresh ripple at (0,0) -- Godot doesn't support default values
// on uniform arrays.
uniform float ripple_trail_age[12];
uniform float ripple_trail_lifetime : hint_range(0.5, 5.0, 0.1) = 2.5;
uniform float ripple_speed : hint_range(0.5, 12.0, 0.1) = 4.0;
uniform float ripple_frequency : hint_range(1.0, 30.0, 0.5) = 9.0;
uniform float ripple_amplitude : hint_range(0.0, 0.15, 0.001) = 0.018;
uniform float ripple_trail_scale : hint_range(0.0, 1.0, 0.01) = 0.4;
uniform float ripple_falloff : hint_range(0.1, 5.0, 0.05) = 1.2;

varying vec2 uvMovementA;
varying vec2 uvMovementB;
varying vec2 world_xz_pos;

uniform sampler2D depthTexture : hint_depth_texture, repeat_disable, filter_linear_mipmap_anisotropic;
// Unfiltered depth for the SSR trace: linear filtering blends foreground and
// background depths at silhouettes into a fake slope that rays hit, smearing
// object edges into the reflection.
uniform sampler2D ssrDepthTexture : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D screenTexture: hint_screen_texture,  repeat_disable, filter_linear_mipmap_anisotropic;


float fresnel(float amount, vec3 normal, vec3 view){
	return pow((1.0- clamp(dot(normalize(normal), normalize(view)), 0.0, 1.0)), amount);
}
vec3 blendNormalsWhiteout(vec3 n1, vec3 n2) {
    return normalize(vec3(n1.xy + n2.xy, n1.z * n2.z));
}

vec3 reorientNormals(vec3 n1, vec3 n2) {
    vec3 t = n1 + vec3(0.0, 0.0, 1.0);
    vec3 u = n2 * vec3(-1.0, -1.0, 1.0);
    return normalize(t * dot(t, u) / t.z - u);
}

float ripple_height(vec2 pos) {
	// Continuous ripple at current player position — always animated via TIME
	float dist0 = length(pos - ripple_origin);
	float falloff0 = exp(-dist0 * ripple_falloff);
	float live = sin(dist0 * ripple_frequency - TIME * ripple_speed) * ripple_amplitude * falloff0 * ripple_origin_scale;
	// Higher-frequency ripple on top breaks the single rounded sine into
	// sharper chop instead of one smooth bulging wave.
	live += sin(dist0 * ripple_frequency * 2.7 - TIME * ripple_speed * 1.6) * ripple_amplitude * 0.35 * falloff0 * ripple_origin_scale;

	// Trail wake — each point expands from where it was born, fades over lifetime
	float trail = 0.0;
	for (int i = 0; i < 12; i++) {
		float age = ripple_trail_age[i];
		float fade = 1.0 - smoothstep(0.5, 1.0, age / ripple_trail_lifetime);
		if (fade <= 0.0) continue;
		float dist = length(pos - ripple_trail_pos[i]);
		float falloff = exp(-dist * ripple_falloff);
		trail += sin(dist * ripple_frequency - age * ripple_speed) * ripple_amplitude * ripple_trail_scale * falloff * fade;
	}
	return live + trail;
}

float wake_foam(vec2 pos) {
	float f = exp(-length(pos - ripple_origin) * wakeFoamFalloff) * wakeFoamOrigin;
	for (int i = 0; i < 12; i++) {
		float age = ripple_trail_age[i];
		float fade = 1.0 - smoothstep(0.0, 1.0, age / ripple_trail_lifetime);
		if (fade <= 0.0) continue;
		float dist = length(pos - ripple_trail_pos[i]);
		f = max(f, exp(-dist * wakeFoamFalloff / (1.0 + age)) * fade);
	}
	return f * wakeFoamStrength;
}

// Cubic B-spline sample built from 4 bilinear taps. Stretched this far, plain
// bilinear is piecewise linear -- each texel becomes a flat ramp with a crease
// at its edges, which reads as stepping in both height and normals. The
// B-spline is smooth across texel edges (slightly softer than the source).
vec4 texture_bicubic(sampler2D tex, vec2 uv) {
	vec2 size = vec2(textureSize(tex, 0));
	vec2 p = uv * size - 0.5;
	vec2 f = fract(p);
	p -= f;
	vec2 f2 = f * f;
	vec2 f3 = f2 * f;
	vec2 w0 = (1.0 - 3.0 * f + 3.0 * f2 - f3) / 6.0;
	vec2 w1 = (4.0 - 6.0 * f2 + 3.0 * f3) / 6.0;
	vec2 w2 = (1.0 + 3.0 * f + 3.0 * f2 - 3.0 * f3) / 6.0;
	vec2 w3 = f3 / 6.0;
	vec2 g0 = w0 + w1;
	vec2 g1 = w2 + w3;
	// Offsets that let one bilinear tap stand in for two weighted texels.
	vec2 c0 = (p - 0.5 + w1 / g0) / size;
	vec2 c1 = (p + 1.5 + w3 / g1) / size;
	return g0.y * (g0.x * textureLod(tex, vec2(c0.x, c0.y), 0.0) + g1.x * textureLod(tex, vec2(c1.x, c0.y), 0.0))
		+ g1.y * (g0.x * textureLod(tex, vec2(c0.x, c1.y), 0.0) + g1.x * textureLod(tex, vec2(c1.x, c1.y), 0.0));
}

float swell_height(vec2 world_xz) {
	vec2 uv = world_xz * swellScale;
	float t = TIME * swellSpeed * movementStrength;
	// X-tilt of a normal map is a smooth signed field -- good enough as height.
	// B at a different tiling so the two layers never line up and repeat.
	float a = texture_bicubic(normalMapA, uv + movementDirectionA * t).x * 2.0 - 1.0;
	float b = texture_bicubic(normalMapB, uv * 0.7 + movementDirectionB * t).x * 2.0 - 1.0;
	return (a + b) * 0.5 * heightScale;
}

vec2 view_to_uv(vec3 p, mat4 proj) {
	vec4 clip = proj * vec4(p, 1.0);
	return clip.xy / clip.w * 0.5 + 0.5;
}

float scene_view_z(vec2 uv, mat4 inv_proj) {
	float d = textureLod(ssrDepthTexture, uv, 0.0).r;
	vec4 v = inv_proj * vec4(uv * 2.0 - 1.0, d, 1.0);
	return v.z / v.w;
}

// View-space linear march + binary refinement. Returns (color, confidence).
vec4 trace_ssr(vec3 origin, vec3 dir, mat4 proj, mat4 inv_proj, float jitter) {
	float step_len = ssr_max_distance / float(ssr_steps);
	float t_prev = 0.0;
	float t = step_len * jitter;
	for (int i = 0; i < ssr_steps; i++) {
		t += step_len;
		vec3 p = origin + dir * t;
		if (p.z > -0.05) break; // ray went behind the camera
		vec2 uv = view_to_uv(p, proj);
		if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) break;

		// View space looks down -Z: positive delta means the ray is behind the scene.
		if (scene_view_z(uv, inv_proj) - p.z > 0.0) {
			float lo = t_prev;
			float hi = t;
			for (int j = 0; j < 5; j++) {
				float mid = (lo + hi) * 0.5;
				vec3 pm = origin + dir * mid;
				if (scene_view_z(view_to_uv(pm, proj), inv_proj) - pm.z > 0.0) hi = mid;
				else lo = mid;
			}
			vec3 hit = origin + dir * hi;
			vec2 hit_uv = view_to_uv(hit, proj);
			if (scene_view_z(hit_uv, inv_proj) - hit.z > ssr_thickness) {
				t_prev = t;
				continue;
			}
			vec2 edge = smoothstep(vec2(0.0), vec2(ssr_edge_fade), hit_uv)
				* smoothstep(vec2(0.0), vec2(ssr_edge_fade), 1.0 - hit_uv);
			float fade = edge.x * edge.y * (1.0 - smoothstep(0.6, 1.0, hi / ssr_max_distance));
			float lod = ssr_blur * mix(0.3, 1.0, clamp(hi / ssr_max_distance * 3.0, 0.0, 1.0));
			if (lod <= 0.0) return vec4(textureLod(screenTexture, hit_uv, 0.0).rgb, fade);
			// Four taps half a texel apart at the chosen mip smooth out the
			// blockiness of sampling a single low mip.
			vec2 texel = exp2(lod) * 0.5 / vec2(textureSize(screenTexture, 0));
			vec3 col = textureLod(screenTexture, hit_uv + vec2( texel.x,  texel.y), lod).rgb
				+ textureLod(screenTexture, hit_uv + vec2(-texel.x,  texel.y), lod).rgb
				+ textureLod(screenTexture, hit_uv + vec2( texel.x, -texel.y), lod).rgb
				+ textureLod(screenTexture, hit_uv + vec2(-texel.x, -texel.y), lod).rgb;
			return vec4(col * 0.25, fade);
		}
		t_prev = t;
	}
	return vec4(0.0);
}

void vertex() {
	uvMovementA = movementDirectionA * TIME * movementStrength;
	uvMovementB = movementDirectionB * TIME * movementStrength;
	world_xz_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;

	// Swell height and its normal (finite differences), both in world units.
	float e = 0.5;
	float h = swell_height(world_xz_pos);
	float hx = swell_height(world_xz_pos + vec2(e, 0.0));
	float hz = swell_height(world_xz_pos + vec2(0.0, e));
	vec3 world_normal = normalize(vec3(h - hx, e, h - hz));
	// Back to model space. Assumes uniform scale s: inverse(M) = transpose(M) / s^2,
	// and normals go world->model along transpose(M).
	mat3 m = mat3(MODEL_MATRIX);
	float s2 = dot(m[1], m[1]);
	VERTEX += transpose(m) * vec3(0.0, h, 0.0) / s2;
	NORMAL = normalize(transpose(m) * world_normal);
	// Player ripples stay fragment-only (normals in fragment()): their sub-meter
	// wavelength would need a far denser mesh than is worth it to displace.
}
void fragment() {
	vec2 uv = UV * uvScale;
	float basic_fresnel = fresnel(3.0, NORMAL, VIEW);
	vec3 normalA = texture(normalMapA, uv + uvMovementA).rgb * 2.0 - 1.0;
	vec3 normalB = texture(normalMapB, uv + uvMovementB).rgb * 2.0 - 1.0;

	normalA.xy *= normalMapAStrength ;
    normalB.xy *= normalMapBStrength;
	vec3 blended = reorientNormals(normalA, normalB);

	vec2 detailUV = uv * detailScale + movementDirectionDetail * TIME * movementStrength * detailScale;
	vec3 normalDetail = texture(normalMapA, detailUV).rgb * 2.0 - 1.0;
	normalDetail.xy *= detailStrength;
	blended = reorientNormals(blended, normalDetail);

	// Ripple normal via finite differences
	float eps = 0.06;
	float h0 = ripple_height(world_xz_pos);
	float dhdx = (ripple_height(world_xz_pos + vec2(eps, 0.0)) - h0) / eps;
	float dhdz = (ripple_height(world_xz_pos + vec2(0.0, eps)) - h0) / eps;
	vec3 ripple_norm = normalize(vec3(-dhdx, -dhdz, 1.0));
	blended = reorientNormals(blended, ripple_norm);

	// Refracted UV
	vec2 refractedUV = SCREEN_UV + blended.xy * refractionStrength;

	// Check if refracted sample is behind water surface
	float refractedDepth = textureLod(depthTexture, refractedUV, 0.0).r;
	float waterSurfaceDepth = FRAGCOORD.z;

	// Only use refraction if sample is behind water
	vec2 finalUV = refractedDepth < waterSurfaceDepth ? refractedUV : SCREEN_UV;

	float depth = textureLod(depthTexture, finalUV, 0.0).r;
	vec3 screen = textureLod(screenTexture, finalUV, 0.0).rgb;

	//depth
	vec3 ndc = vec3(finalUV * 2.0 - 1.0, depth);
	float vertexY = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).y;

	// Distance light travels through the water from the scene behind to the
	// surface, along the view ray.
	vec4 scene_view = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	float path = length(scene_view.xyz / scene_view.w - VERTEX);
	vec3 transmittance = pow(max(absorptionColor.rgb, vec3(1e-4)), vec3(path / absorptionDistance));

	// Foam. Mask from the unrefracted depth so the shore line doesn't wobble
	// with the refraction offset.
	float rawDepth = textureLod(depthTexture, SCREEN_UV, 0.0).r;
	vec4 rawWorld = INV_VIEW_MATRIX * INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, rawDepth, 1.0);
	float waterDepth = max(vertexY - rawWorld.y / rawWorld.w, 0.0);
	float shore = 1.0 - clamp(waterDepth / foamDepth, 0.0, 1.0);
	float bands = sin((1.0 - shore) * foamBandCount * TAU + TIME * foamBandSpeed) * 0.5 + 0.5;
	float foamMask = max(shore * shore, shore * bands * 0.6);
	foamMask = max(foamMask, wake_foam(world_xz_pos));

	// Two world-space layers (seamless across tiles), advected by the surface
	// normals so the foam rides the ripples instead of sliding like a decal.
	vec2 foamUV = world_xz_pos * foamScale + blended.xy * foamDistortion;
	float ft = TIME * foamSpeed;
	vec2 foamDir2 = vec2(-movementDirection.y, movementDirection.x) * 0.8;
	float foamTex = texture(foamTexture, foamUV + movementDirection * ft).r
		* texture(foamTexture, foamUV * 1.7 + foamDir2 * ft).r;
	foamTex = sqrt(foamTex); // the product of two layers runs dark

	float foam = smoothstep(1.0 - foamMask, 1.0 - foamMask + foamSoftness, foamTex) * foamStrength;

	// Soft intersection: camera-depth gap between the surface and the geometry
	// directly behind it (unrefracted, so the edge doesn't shimmer).
	vec4 rawView = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, rawDepth, 1.0);
	float contactGap = VERTEX.z - rawView.z / rawView.w;
	float edgeAlpha = edgeFadeDistance > 0.0 ? smoothstep(0.0, edgeFadeDistance, contactGap) : 1.0;

	// Light entering from below loses what the surface reflects (Schlick, F0
	// of water ~0.02); the reflected part comes from SSR/IBL instead.
	float surface_fresnel = 0.02 + 0.98 * pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 5.0);
	vec3 transmitted = screen * transmittance * (1.0 - surface_fresnel);

	// Screen-space reflections
	vec4 ssr = vec4(0.0);
	float reflectAmount = 0.0;
	if (ssr_enabled) {
		vec3 detailNormal = normalize(TANGENT * blended.x + BINORMAL * blended.y + NORMAL * blended.z);
		vec3 ssrNormal = normalize(mix(NORMAL, detailNormal, ssr_normal_influence));
		vec3 reflDir = reflect(normalize(VERTEX), ssrNormal);
		// Downward rays would just reflect the lakebed through the surface.
		if ((INV_VIEW_MATRIX * vec4(reflDir, 0.0)).y > 0.0) {
			float jitter = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
			ssr = trace_ssr(VERTEX, reflDir, PROJECTION_MATRIX, INV_PROJECTION_MATRIX, jitter);
		}
		float schlick = 0.02 + 0.98 * pow(1.0 - clamp(dot(ssrNormal, VIEW), 0.0, 1.0), 5.0);
		reflectAmount = ssr.a * schlick * ssr_strength * (1.0 - foam);
	}

	// Only the scattered water color (and foam) is lit as a surface; the
	// transmitted screen sample is already lit (including by lights under the
	// water), so it goes in as emission -- as albedo it would be lit a second
	// time by the surface's own lighting and go black wherever the surface is
	// shadowed.
	float keep = (1.0 - foam) * (1.0 - reflectAmount);
	ALBEDO = mix(scatterColor.rgb * (1.0 - transmittance), foamColor.rgb, foam) * (1.0 - reflectAmount);
	// The SSR sample is likewise already lit. Where SSR hits, the probe/sky
	// specular is faded out so the two reflections don't stack; where it
	// misses, IBL reflection takes over.
	EMISSION = transmitted * keep + ssr.rgb * reflectAmount;
	SPECULAR = 0.5 * (1.0 - ssr.a * ssr_strength);
	ROUGHNESS = mix(roughness * (1.0 - basic_fresnel), 1.0, foam);
	NORMAL_MAP = blended * 0.5 + 0.5;
	METALLIC = mix(metallic, 0.0, foam);
	ALPHA = edgeAlpha;
}
