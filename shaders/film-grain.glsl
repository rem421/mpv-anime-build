// Lightweight Post-Upscale Filmic Grain (Anime & Live Action)
// Runs on OUTPUT hook (after FSRCNNX / NNEDI3 / Anime4K / adaptive-sharpen, before uosc backdrop blur).
// - Resolution-normalized ~1080p grain scale with variance-normalized bilinear interpolation (zero moire on 1440p/4K)
// - Monochrome (achromatic) grain with smooth luminance rolloff (pure blacks & letterbox bars stay untouched)
// - 0% GPU cost when film_grain_strength == 0

//!PARAM film_grain_strength
//!TYPE float
//!MINIMUM 0.0
//!MAXIMUM 0.20
0.032

//!HOOK OUTPUT
//!BIND HOOKED
//!WHEN film_grain_strength 0 >
//!DESC Filmic Grain (Post-Upscale)

// Artifact-free hash (no sin() banding across GPU vendors)
float hash13(vec3 p3) {
    p3  = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

// Triangular-PDF noise in [-0.5, 0.5] (more Gaussian/filmic than flat uniform)
float tri_noise(vec2 p, float s1, float s2) {
    return 0.5 * (hash13(vec3(p, s1)) + hash13(vec3(p, s2)) - 1.0);
}

vec4 hook() {
    vec4 col = HOOKED_texOff(vec2(0.0));

    // Rec.709 luminance
    float luma = dot(col.rgb, vec3(0.2126, 0.7152, 0.0722));

    // Keep pure black (OLED blacks, letterbox/pillarbox bars) completely clean
    if (luma <= 0.003) {
        return col;
    }

    // Per-frame temporal seeds (wrapped to stay in high-precision float range)
    float f_idx = mod(float(frame), 1024.0);
    float s1 = f_idx * 1.37 + random * 17.13;
    float s2 = s1 + 59.71;

    // Normalize grain size to ~1080p scale so 1440p/4K looks organic rather than harsh 1px digital sand
    float scale = max(1.0, HOOKED_size.y / 1080.0);

    // Sub-pixel per-frame jitter breaks any fixed screen-door lattice
    vec2 jitter = vec2(
        fract(f_idx * 0.61803398875 + random),
        fract(f_idx * 0.38196601125 + random * 1.7320508)
    );

    vec2 gp = (HOOKED_pos * HOOKED_size) / scale + jitter;
    vec2 i = floor(gp);
    vec2 f = fract(gp);
    f = f * f * (3.0 - 2.0 * f);

    float n00 = tri_noise(i,                 s1, s2);
    float n10 = tri_noise(i + vec2(1.0, 0.0), s1, s2);
    float n01 = tri_noise(i + vec2(0.0, 1.0), s1, s2);
    float n11 = tri_noise(i + vec2(1.0, 1.0), s1, s2);

    float n = mix(mix(n00, n10, f.x), mix(n01, n11, f.x), f.y);

    // Exact variance normalization across bilinear weights -> zero moire at any display resolution
    float wx = (1.0 - f.x) * (1.0 - f.x) + f.x * f.x;
    float wy = (1.0 - f.y) * (1.0 - f.y) + f.y * f.y;
    n *= inversesqrt(max(wx * wy, 0.0625));

    // Filmic luminance response: protects deep blacks & bright whites, gently favors shadows/midtones
    float lc = clamp(luma, 0.0, 1.0);
    float shadow_fade    = smoothstep(0.003, 0.055, lc);
    float highlight_fade = smoothstep(1.0, 0.85, lc);
    float tone_bias      = mix(1.15, 0.75, lc);
    float weight         = shadow_fade * highlight_fade * tone_bias;

    float delta = n * film_grain_strength * weight;
    col.rgb = max(col.rgb + vec3(delta), vec3(0.0));
    return col;
}
