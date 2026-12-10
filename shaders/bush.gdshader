shader_type spatial;
// (2026-12-10, Ari: „zničitelnost křoví - průstřely skrze křoví a po chvilce shoří na rovinu")
// world.gdshader for a bush that was hit (scripts/wreck.gd gives the bush its own copy only then):
// the shot tunnels (segments hole_a -> hole_b, radius in hole_a.w, hole_b.w > 0.5 = burnt edge by
// plasma / laser) are cut out of the leaves with a ragged edge, the leaves round a hole are torn
// darker; burn 0..1 chars the bush, lets the leaves drop out and leaves glowing embers.
// Everything else exactly as world.gdshader (jitter, wind, wet).
render_mode diffuse_lambert, specular_disabled;

uniform sampler2D tex : source_color, filter_nearest_mipmap, repeat_enable;
uniform bool use_tex = true;
uniform vec4 albedo : source_color = vec4(1.0);
uniform float uv_scale = 0.5;
uniform vec3 emission_color : source_color = vec3(0.0);
uniform float emission_energy = 0.0;
uniform float jitter = 1.0;          // 0 = off
uniform vec2 snap_res = vec2(320.0, 180.0);
uniform float wind = 0.0;            // >0: top of the mesh sways (trees, wheat)
global uniform float wind_strength;  // set by the mission (storm = stronger)
uniform float storm = 0.0;           // (2026-12-09) GfxFx: a storm leans and flutters what sways (0 = as before)
uniform vec2 wind_dir = vec2(1.0, 0.0);
uniform float wet = 0.0;             // (2026-11-17) after rain: the ground facing the sky darkens (WeatherFx)
uniform vec4 hole_a[10];
uniform vec4 hole_b[10];
uniform int hole_n = 0;
uniform float burn = 0.0;

// (2026-12-09) snow on what faces the sky and is under open sky (SnowCover): the map of the highest
// solid thing over each half metre says if the sky sees this spot; only the topmost surface gets it
uniform float snow = 0.0;
uniform sampler2D snow_map : filter_linear, repeat_disable;
uniform vec4 snow_rect = vec4(0.0, 0.0, 1.0, 1.0);

varying vec3 w_pos;
varying vec3 w_nrm;

// (2026-12-09) the gun and hands in the eyes' view: squeezed towards the camera, drawn in front
// of a wall they poke into (player.Z_CLIP, only on their own copies of the material)
uniform float z_clip = 1.0;

void vertex() {
	Z_CLIP_SCALE = z_clip;
	if (wind > 0.0) {
		vec3 o = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		float h = max(VERTEX.y, 0.0);
		float ph = TIME * 1.3 + o.x * 0.35 + o.z * 0.27;
		float gust = 0.6 + 0.4 * sin(TIME * 0.37 + o.x * 0.05);
		float s = wind * h * gust * max(wind_strength, 0.3);
		VERTEX.x += (sin(ph) + 0.35 * sin(ph * 2.7 + VERTEX.z)) * s;
		VERTEX.z += cos(ph * 0.8 + 1.3) * s * 0.6;
		if (storm > 0.0) {
			// the whole crown leans with the wind and the leaves flutter fast
			vec3 lean = vec3(wind_dir.x, 0.0, wind_dir.y) * (0.55 + 0.45 * gust);
			lean += vec3(sin(TIME * 9.0 + o.x * 3.1 + VERTEX.y * 4.0), 0.0, cos(TIME * 8.3 + o.z * 2.7)) * 0.18;
			vec3 lw = (inverse(MODEL_MATRIX) * vec4(lean, 0.0)).xyz;
			VERTEX += lw * wind * h * storm * 0.9;
		}
	}
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	w_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec4 clip = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
	if (jitter > 0.0 && clip.w > 0.0) {
		vec2 ndc = clip.xy / clip.w;
		vec2 res = snap_res / jitter;
		ndc = floor(ndc * res + 0.5) / res;
		clip.xy = ndc * clip.w;
	}
	POSITION = clip;
}

float _h(vec3 p) {
	return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

float snow_hash(vec3 p) {
	return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

float snow_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = snow_hash(vec3(i, 0.0));
	float b = snow_hash(vec3(i + vec2(1.0, 0.0), 0.0));
	float cc = snow_hash(vec3(i + vec2(0.0, 1.0), 0.0));
	float d = snow_hash(vec3(i + vec2(1.0, 1.0), 0.0));
	return mix(mix(a, b, f.x), mix(cc, d, f.x), f.y);
}

vec3 snow_on(vec3 c) {
	if (snow <= 0.0) {
		return c;
	}
	vec2 uv = (w_pos.xz - snow_rect.xy) * snow_rect.zw;
	if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) {
		return c;
	}
	float top = texture(snow_map, uv).r;
	// only the topmost surface: nothing under a roof, and not people or guns above the ground
	if (w_pos.y < top - 0.35 || w_pos.y > top + 0.22) {
		return c;      // a roof (or a tree's trunk) over it: no snow under there
	}
	// patchy where it is steep, full where it is flat; a pixel grain like the ground's snow
	float n = snow_noise(w_pos.xz * 3.1 + w_pos.y * 1.7) * 0.6 + snow_noise(w_pos.xz * 9.0) * 0.4;
	float up = smoothstep(0.38 + n * 0.3, 0.62 + n * 0.25, w_nrm.y);
	float grain = snow_hash(floor(w_pos * 16.0));
	vec3 sc = vec3(0.84, 0.87, 0.92) * (0.92 + 0.08 * grain);
	return mix(c, sc, clamp(up * snow, 0.0, 1.0));
}

void fragment() {
	vec3 c = albedo.rgb;
	float rag = _h(floor(w_pos * 14.0));
	float torn = 0.0;      // torn leaves round a hole (0..1, fades out over a ragged rim)
	float charred = 0.0;   // the same, singed (laser / plasma)
	for (int k = 0; k < hole_n; k++) {
		vec3 a = hole_a[k].xyz;
		vec3 ab = hole_b[k].xyz - a;
		float t = clamp(dot(w_pos - a, ab) / max(dot(ab, ab), 0.0001), 0.0, 1.0);
		float d = length(w_pos - (a + ab * t));
		float r = hole_a[k].w;
		if (d < r * (0.7 + 0.6 * rag)) {
			discard;
		}
		// (RC test 10. 12.: the dark rim ended in an exact circle - like a sticker)
		float rim = r * (1.15 + 0.8 * _h(floor(w_pos * 6.0) + 0.71));
		float f = (1.0 - smoothstep(r * 0.75, rim, d)) * (0.7 + 0.3 * rag);
		if (hole_b[k].w > 0.5) {
			charred = max(charred, f);
		} else {
			torn = max(torn, f);
		}
	}
	if (burn > 0.0 && _h(floor(w_pos * 9.0) + 0.37) < burn * 0.9 - 0.04) {
		discard;          // the leaves burn away
	}
	if (use_tex) {
		vec3 b = abs(w_nrm);
		b = pow(b, vec3(4.0));
		b /= (b.x + b.y + b.z);
		vec3 p = w_pos * uv_scale;
		vec3 tx = texture(tex, p.zy).rgb;
		vec3 ty = texture(tex, p.xz).rgb;
		vec3 tz = texture(tex, p.xy).rgb;
		c *= tx * b.x + ty * b.y + tz * b.z;
	}
	if (wet > 0.0) {
		c *= mix(1.0, 0.55, clamp(wet, 0.0, 1.0) * smoothstep(0.6, 0.95, w_nrm.y));
	}
	c = snow_on(c);
	c *= 1.0 - 0.38 * torn;
	c = mix(c, vec3(0.05, 0.04, 0.03), 0.85 * charred);
	vec3 glow = vec3(0.0);
	if (burn > 0.0) {
		c = mix(c, vec3(0.045, 0.035, 0.025), smoothstep(0.0, 0.55, burn));
		float e = _h(floor(w_pos * 22.0) + floor(TIME * 3.0) * 0.13);
		glow = vec3(1.0, 0.32, 0.05) * step(0.94, e) * smoothstep(0.05, 0.3, burn) * (1.0 - smoothstep(0.75, 1.0, burn)) * 2.5;
	}
	ALBEDO = c;
	ROUGHNESS = 1.0;
	EMISSION = emission_color * emission_energy + glow;
}
