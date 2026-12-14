#include <metal_stdlib>
using namespace metal;

struct Frame {
    uint width, height;
    float time;
    uint seed;
};

float hash(float2 p) {
    return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453);
}

float noise(float2 p) {
    float2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + float2(1, 0)), f.x),
               mix(hash(i + float2(0, 1)), hash(i + 1), f.x), f.y);
}

float fbm(float2 p) {
    float sum = 0.0, weight = 0.5;
    for (int i = 0; i < 5; ++i) {
        sum += weight * noise(p);
        p = float2(1.6 * p.x - 1.2 * p.y, 1.2 * p.x + 1.6 * p.y) + 13.4;
        weight *= 0.5;
    }
    return sum;
}

float3 landscape(float3 ray, float time, float seed, bool reflection) {
    float azimuth = atan2(ray.x, ray.z);
    float elevation = ray.y;
    float3 sun = normalize(float3(-0.38, 0.098, 1.0));
    float angle = length(ray - sun);
    float h = clamp(elevation * 2.6, 0.0, 1.0);
    float3 sky = mix(float3(0.92, 0.35, 0.16), float3(0.027, 0.075, 0.21), sqrt(h));
    sky += float3(1.0, 0.34, 0.08) * (0.6 * exp(-10.0 * angle) + (reflection ? 0.65 * exp(-29.0 * angle) : 3.0 * (1.0 - smoothstep(0.023, 0.026, angle))));
    float cloud = smoothstep(0.44, 0.69, fbm(float2(azimuth * 6.0 - time * 0.025, elevation * 29.0 + seed)));
    sky = mix(sky, mix(float3(0.19, 0.10, 0.18), float3(0.67, 0.24, 0.16), exp(-3.0 * angle)),
              cloud * smoothstep(0.04, 0.16, elevation) * 0.81);

    for (int layer = 0; layer < 3; ++layer) {
        float index = float(layer);
        float ridge = (0.16 - index * 0.051) * fbm(float2(azimuth * (4.0 + index * 2.0), seed + index * 41.0));
        ridge += 0.013 + 0.053 * (1.0 - index * 0.45) * exp(-8.0 * abs(azimuth - 0.41));
        float3 mountain = mix(float3(0.24, 0.12, 0.18), float3(0.021, 0.028, 0.043), index * 0.5);
        mountain *= 0.74 + 0.45 * fbm(float2(azimuth * 91.0, elevation * 28.0) + index);
        mountain = mix(mountain, float3(0.32, 0.16, 0.16), 0.34 * exp(-max(elevation, 0.0) * 44.0));
        sky = mix(sky, mountain, 1.0 - smoothstep(ridge - 0.002, ridge + 0.002, elevation));
    }
    float cell = floor(azimuth * 155.0);
    float light = hash(float2(cell, seed));
    float2 lamp = float2((fract(azimuth * 155.0) - 0.5) * 0.007,
                         elevation - 0.003 - 0.01 * light);
    sky += float3(1.0, 0.55, 0.16) * exp(-length(lamp) * 750.0) *
           smoothstep(0.66, 0.85, light) * smoothstep(-0.23, 0.2, azimuth);
    return sky;
}

float3 weatheredDeck(float2 deck, float distance, float seed) {
    float across = deck.x - 1.25;
    float board = floor(deck.y / 0.24);
    float along = fract(deck.y / 0.24);
    float variation = hash(float2(board, seed));
    float detail = 1.0 - smoothstep(3.0, 10.0, distance);
    float width = 0.84 - 0.021 * variation;
    float edge = 1.0 - smoothstep(width - 0.026, width, abs(across));
    float seam = smoothstep(0.017, 0.062, along) *
                 (1.0 - smoothstep(0.951 + variation * 0.021, 0.987, along));

    float2 wood = float2(across, along);
    float grainOffset = noise(float2(across * 3.6, board + seed)) * 2.8;
    float grain = fbm(float2(across * 5.2 + variation * 78.0, along * 29.0 + grainOffset));
    float bleaching = fbm(float2(across * 2.2, deck.y * 3.7) + seed);
    float3 timber = mix(float3(0.095, 0.060, 0.038), float3(0.29, 0.25, 0.20),
                        smoothstep(0.20, 0.76, bleaching + (variation - 0.5) * 0.27));
    timber *= 0.83 + 0.40 * mix(0.48, grain, detail);

    float knotCenter = variation * 1.26 - 0.63;
    float2 knot = float2((wood.x - knotCenter) * 16.0,
                         (wood.y - 0.46 - 0.16 * variation) * 5.8);
    float knotRadius = length(knot);
    float rings = 0.5 + 0.5 * cos(knotRadius * 15.0 + grain * 2.8);
    timber *= 1.0 - detail * exp(-2.1 * knotRadius) * (0.38 + 0.46 * rings);

    float splitCenter = 0.22 + 0.57 * hash(float2(board + 19.0, seed));
    float splitBend = 0.027 * noise(float2(across * 9.0, board + seed));
    float split = 1.0 - smoothstep(0.009, 0.035, abs(along - splitCenter - splitBend));
    split *= smoothstep(0.04, 0.23, across * (variation < 0.5 ? -1.0 : 1.0) + 0.25);
    timber *= 1.0 - 0.67 * split * detail;

    float2 nail = float2((abs(across) - 0.69) * 70.0, (along - 0.53) * 16.0);
    float nailRadius = length(nail);
    timber = mix(timber, float3(0.072, 0.036, 0.023), 0.48 * exp(-0.52 * nailRadius) * detail);
    timber = mix(timber, float3(0.025, 0.024, 0.022),
                 (1.0 - smoothstep(0.39, 0.90, nailRadius)) * detail);

    return mix(float3(0.043, 0.031, 0.023), timber, edge * seam);
}

float3 shade(float3 origin, float3 ray, constant Frame& frame) {
    float seed = float(frame.seed % 65521) * 0.013;
    if (ray.y >= 0.0) return landscape(ray, frame.time, seed, false);

    float distance = -origin.y / ray.y;
    float2 p = origin.xz + distance * ray.xz;
    float3 wave = float3(0.017, 0.008, 0.0025);
    float3 phase = float3(dot(p, float2(1.7, 2.3)), dot(p, float2(-4.1, 3.3)),
                          dot(p, float2(7.3, 9.2))) + frame.time * float3(1.8, -2.4, 3.9);
    phase += float3(noise(p * 0.37 + seed), noise(p * 0.73 - seed),
                    noise(p * 1.3 + seed)) * float3(3.0, 4.0, 4.5);
    float3 slope = wave * cos(phase);
    slope *= 1.0 - smoothstep(float3(16, 9, 5), float3(48, 27, 16), float3(distance));
    float3 normal = normalize(float3(-dot(slope, float3(1.7, -4.1, 7.3)), 1,
                                     -dot(slope, float3(2.3, 3.3, 9.2))));
    normal = normalize(mix(normal, float3(0, 1, 0), smoothstep(19.0, 95.0, distance)));
    float3 reflected = reflect(ray, normal);
    reflected.y = abs(reflected.y);
    float fresnel = 0.02 + 0.98 * pow(1.0 - clamp(dot(-ray, normal), 0.0, 1.0), 5.0);
    float3 water = mix(float3(0.012, 0.034, 0.052), landscape(reflected, frame.time, seed, true), fresnel);
    water = mix(water, float3(0.20, 0.11, 0.13), 0.22 * smoothstep(50.0, 310.0, distance));

    float deckDistance = (0.38 - origin.y) / ray.y;
    float2 deck = origin.xz + deckDistance * ray.xz;
    if (abs(deck.x - 1.25) < 0.84 && deck.y > -3.0 && deck.y < 7.1) {
        return weatheredDeck(deck, deckDistance, seed);
    }
    return water;
}

kernel void renderLake(device uchar4* pixels [[buffer(0)]], constant Frame& frame [[buffer(1)]],
                       uint2 id [[thread_position_in_grid]]) {
    if (id.x >= frame.width || id.y >= frame.height) return;
    float2 uv = (float2(id) + 0.5 - 0.5 * float2(frame.width, frame.height)) / float(frame.height);
    float3 origin = float3(-0.26 + frame.time * 0.036, 1.19, -3.5 + frame.time * 0.095);
    float3 ray = normalize(float3(uv.x, -uv.y - 0.067, 1.02));
    float3 color = shade(origin, ray, frame);
    color *= 1.0 - 0.29 * dot(uv, uv);
    color = pow(1.0 - exp(-1.52 * color), float3(1.0 / 2.2));
    pixels[id.y * frame.width + id.x] = uchar4(uchar3(clamp(color, 0.0, 1.0) * 255.0 + 0.5), 255);
}
