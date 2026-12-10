shader_type spatial;
// Enemy Beyond world material: PS1-style vertex jitter + world-space
// triplanar pixel textures (nearest filtering), lit by Godot's normal lights.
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

// (2026-12-10, Ari: „všechno vypadá hrozně hezky a čistě, vyžehleně… nějaké random špíny na budovy“)
// EnvGrime: dirt of the years on walls, roofs and pavements - rising damp and splashed mud at the foot of
// outside walls, rain streaks running down from the wall tops and roofs, big weathered stains, moss on
// the tiles, oil and puddle marks on the ground; inside only a light grime. Outside or inside is told by
// the map of the highest solid thing over every half metre (the same as SnowCover's): if the spot just in
// front of a wall sees the sky, the wall is an outside wall. World-space noise (never repeats), snapped to
// the 16 px/m grain of the textures. 0 = as before (and on every material not listed in EnvGrime).
uniform float grime = 0.0;
uniform sampler2D grime_map : filter_nearest, repeat_disable;
uniform vec4 grime_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec3 grime_dark : source_color = vec3(0.58, 0.56, 0.5);    // what damp and soot multiply by
uniform vec3 grime_moss : source_color = vec3(0.6, 0.7, 0.45);     // what moss and algae multiply by
uniform vec3 grime_dust : source_color = vec3(0.7, 0.6, 0.45);     // the dust and dried mud laid over
uniform float grime_seed = 0.0;
uniform float grime_moss_k = 1.0;    // 0 in the desert
uniform float grime_dust_k = 0.3;    // more in the desert and the dry steppe

float grime_top(vec2 xz) {
	vec2 uv = (xz - grime_rect.xy) * grime_rect.zw;
	if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) {
		return -50.0;
	}
	return texture(grime_map, uv).r;
}

float grime_fbm(vec2 p) {
	return snow_noise(p) * 0.6 + snow_noise(p * 2.3 + 17.1) * 0.28 + snow_noise(p * 5.1 + 3.7) * 0.12;
}

vec3 grime_on(vec3 c) {
	if (grime <= 0.0) {
		return c;
	}
	vec3 q = floor(w_pos * 16.0) / 16.0 + 1.0 / 32.0;
	float sd = grime_seed * 13.7;
	float grain = snow_hash(q + sd);
	float dark = 0.0;      // damp, soot, streaks
	float moss = 0.0;
	float dust = 0.0;
	if (abs(w_nrm.y) < 0.55) {
		// a wall (or the side of anything)
		vec2 hn = normalize(w_nrm.xz + vec2(1e-4));
		float o1 = grime_top(q.xz + hn * 0.8);
		float o2 = grime_top(q.xz + hn * 1.35);
		float ground = min(o1, o2);
		float s = dot(q.xz, vec2(-hn.y, hn.x));            // along the wall
		float blot = grime_fbm(vec2(s * 0.3 + sd, q.y * 0.45));
		if (ground < q.y - 0.02 && ground > -40.0) {
			float h = q.y - ground;                        // over the ground outside
			float wtop = max(grime_top(q.xz - hn * 0.12), grime_top(q.xz - hn * 0.35));
			float below = wtop - q.y;                      // under the wall top / the eaves
			// rising damp and splashed mud: a ragged band at the foot
			float bh = 0.22 + 0.5 * grime_fbm(vec2(s * 0.55 + sd, 1.3));
			float edge = (snow_noise(vec2(s * 5.0, q.y * 6.0) + sd) - 0.5) * 0.16;
			float damp = 1.0 - smoothstep(bh - 0.1, bh + 0.06, h + edge);
			float splash = (1.0 - smoothstep(0.08, 0.32, h)) * step(0.45, grain);
			// rain streaks from the top: narrow runs, some long, some short
			float col = floor(s * 16.0);
			float run = snow_hash(vec3(col, 3.0, sd));
			float lane = smoothstep(0.3, 0.62, snow_noise(vec2(s * 1.7 + sd, 0.5)))
				* step(0.28, snow_noise(vec2(s * 7.0 + sd, 9.0)));
			float len = 0.4 + 2.6 * run * run;
			float streak = lane * (1.0 - smoothstep(0.0, len, below)) * step(0.0, below) * (0.55 + 0.45 * snow_noise(vec2(col * 0.37, q.y * 3.0)));
			// the run-off stain under the roof and big weathered patches
			float eave = (1.0 - smoothstep(0.1, 1.2, below)) * step(0.0, below) * smoothstep(0.35, 0.7, blot);
			float patch = smoothstep(0.5, 0.8, blot);
			float soil = (1.0 - smoothstep(0.0, 1.8, h)) * 0.35;      // the whole foot a bit darker
			dark = max(max(damp * 0.95, splash * 0.8), max(streak * 0.85, max(eave * 0.65, max(patch * 0.5, soil))));
			moss = damp * smoothstep(0.45, 0.7, grime_fbm(vec2(s * 1.3 + sd, q.y * 2.0))) * grime_moss_k;
			dust = (1.0 - smoothstep(0.05, 0.75 + 0.5 * blot, h)) * grime_dust_k;
		} else {
			// inside: a light grime, darker low on the walls
			float low = 1.0 - smoothstep(0.0, 0.9, fract(q.y / 3.0) * 3.0);
			dark = max(smoothstep(0.6, 0.85, blot) * 0.35, low * smoothstep(0.4, 0.75, grime_fbm(vec2(s * 0.9 + sd, 4.0))) * 0.3);
		}
	} else if (w_nrm.y > 0.0) {
		// what faces up: pavements, yards, flat and pitched roofs
		float top = grime_top(q.xz);
		float n1 = grime_fbm(q.xz * 0.35 + sd);
		float n2 = snow_noise(q.xz * 2.4 + sd * 1.3);
		if (q.y > top - 0.3) {
			float patch = smoothstep(0.55, 0.8, n1) * (0.55 + 0.45 * n2);
			float spot = step(0.86, snow_noise(q.xz * 1.1 + 40.0 + sd)) * step(0.3, n2);    // oil, old puddles
			dark = max(patch * 0.75, spot * 0.7);
			float slope = 1.0 - smoothstep(0.75, 0.98, w_nrm.y);                        // roofs: moss and lichen
			moss = slope * smoothstep(0.45, 0.7, grime_fbm(q.xz * 0.9 + q.y + sd)) * step(0.3, grain) * grime_moss_k;
			dust = smoothstep(0.5, 0.75, grime_fbm(q.xz * 0.6 - sd)) * grime_dust_k * 0.8;
		} else {
			dark = smoothstep(0.62, 0.85, n1) * 0.3;     // a floor under a roof: worn, a little dirty
		}
	}
	// pixel steps like the textures: dithered and cut to a few levels
	dark = clamp(dark + (grain - 0.5) * 0.22, 0.0, 1.0);
	dark = floor(dark * 4.0 + 0.5) / 4.0;
	moss = floor(clamp(moss + (grain - 0.5) * 0.3, 0.0, 1.0) * 3.0 + 0.5) / 3.0;
	dust = floor(clamp(dust + (grain - 0.5) * 0.2, 0.0, 1.0) * 3.0 + 0.5) / 3.0;
	float k = clamp(grime, 0.0, 1.5);
	c = mix(c, c * grime_dark, clamp(dark * k, 0.0, 1.0));
	c = mix(c, c * grime_moss, clamp(moss * k, 0.0, 1.0));
	c = mix(c, grime_dust * (0.8 + 0.4 * dot(c, vec3(0.33))), clamp(dust * k * 0.6, 0.0, 1.0));
	return c;
}

void fragment() {
	vec3 c = albedo.rgb;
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
	c = grime_on(c);
	c = snow_on(c);
	ALBEDO = c;
	ROUGHNESS = 1.0;
	EMISSION = emission_color * emission_energy;
}
