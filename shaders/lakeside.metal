#ifdef LAKESIDE_HIP
#define SCENE_FN __device__
#define FRAME_PARAM Frame
#else
#define SCENE_FN
#ifndef LAKESIDE_VULKAN
#include <metal_stdlib>
using namespace metal;

struct Frame {
    uint width, height;
    float time;
    uint seed;
};

#define FRAME_PARAM constant Frame&
#endif
#endif

SCENE_FN float hash(float2 p) {
    return fract(sin(dot(p, float2(127.1f, 311.7f))) * 43758.5453f);
}

SCENE_FN float noise(float2 p) {
    float2 i = floor(p), f = fract(p);
    f = f * f * (3.0f - 2.0f * f);
    return mix(mix(hash(i), hash(i + float2(1, 0)), f.x),
               mix(hash(i + float2(0, 1)), hash(i + 1), f.x), f.y);
}

SCENE_FN float fbm(float2 p) {
    float sum = 0.0f, weight = 0.5f;
    for (int i = 0; i < 5; ++i) {
        sum += weight * noise(p);
        p = float2(1.6f * p.x - 1.2f * p.y, 1.2f * p.x + 1.6f * p.y) + 13.4f;
        weight *= 0.5f;
    }
    return sum;
}

SCENE_FN float3 landscape(float3 ray, float time, float seed, bool reflection) {
    float azimuth = atan2(ray.x, ray.z);
    float elevation = ray.y;
    float3 sun = normalize(float3(-0.38f, 0.098f, 1.0f));
    float angle = length(ray - sun);
    float h = clamp(elevation * 2.6f, 0.0f, 1.0f);
    float3 sky = mix(float3(0.92f, 0.35f, 0.16f), float3(0.027f, 0.075f, 0.21f), sqrt(h));
    sky += float3(1.0f, 0.34f, 0.08f) * (0.6f * exp(-10.0f * angle) + (reflection ? 0.65f * exp(-29.0f * angle) : 3.0f * (1.0f - smoothstep(0.023f, 0.026f, angle))));
    float cloud = smoothstep(0.44f, 0.69f, fbm(float2(azimuth * 6.0f - time * 0.025f, elevation * 29.0f + seed)));
    sky = mix(sky, mix(float3(0.19f, 0.10f, 0.18f), float3(0.67f, 0.24f, 0.16f), exp(-3.0f * angle)),
              cloud * smoothstep(0.04f, 0.16f, elevation) * 0.81f);

    for (int layer = 0; layer < 3; ++layer) {
        float index = float(layer);
        float ridge = (0.16f - index * 0.051f) * fbm(float2(azimuth * (4.0f + index * 2.0f), seed + index * 41.0f));
        ridge += 0.013f + 0.053f * (1.0f - index * 0.45f) * exp(-8.0f * abs(azimuth - 0.41f));
        float3 mountain = mix(float3(0.24f, 0.12f, 0.18f), float3(0.021f, 0.028f, 0.043f), index * 0.5f);
        mountain *= 0.74f + 0.45f * fbm(float2(azimuth * 91.0f, elevation * 28.0f) + index);
        mountain = mix(mountain, float3(0.32f, 0.16f, 0.16f), 0.34f * exp(-max(elevation, 0.0f) * 44.0f));
        sky = mix(sky, mountain, 1.0f - smoothstep(ridge - 0.002f, ridge + 0.002f, elevation));
    }
    float cell = floor(azimuth * 155.0f);
    float light = hash(float2(cell, seed));
    float2 lamp = float2((fract(azimuth * 155.0f) - 0.5f) * 0.007f,
                         elevation - 0.003f - 0.01f * light);
    sky += float3(1.0f, 0.55f, 0.16f) * exp(-length(lamp) * 750.0f) *
           smoothstep(0.66f, 0.85f, light) * smoothstep(-0.23f, 0.2f, azimuth);
    return sky;
}

SCENE_FN float3 weatheredDeck(float2 deck, float distance, float seed) {
    float across = deck.x - 1.25f;
    float board = floor(deck.y / 0.24f);
    float along = fract(deck.y / 0.24f);
    float variation = hash(float2(board, seed));
    float detail = 1.0f - smoothstep(3.0f, 10.0f, distance);
    float width = 0.84f - 0.021f * variation;
    float edge = 1.0f - smoothstep(width - 0.026f, width, abs(across));
    float seam = smoothstep(0.017f, 0.062f, along) *
                 (1.0f - smoothstep(0.951f + variation * 0.021f, 0.987f, along));

    float2 wood = float2(across, along);
    float grainOffset = noise(float2(across * 3.6f, board + seed)) * 2.8f;
    float grain = fbm(float2(across * 5.2f + variation * 78.0f, along * 29.0f + grainOffset));
    float bleaching = fbm(float2(across * 2.2f, deck.y * 3.7f) + seed);
    float3 timber = mix(float3(0.095f, 0.060f, 0.038f), float3(0.29f, 0.25f, 0.20f),
                        smoothstep(0.20f, 0.76f, bleaching + (variation - 0.5f) * 0.27f));
    timber *= 0.83f + 0.40f * mix(0.48f, grain, detail);

    float knotCenter = variation * 1.26f - 0.63f;
    float2 knot = float2((wood.x - knotCenter) * 16.0f,
                         (wood.y - 0.46f - 0.16f * variation) * 5.8f);
    float knotRadius = length(knot);
    float rings = 0.5f + 0.5f * cos(knotRadius * 15.0f + grain * 2.8f);
    timber *= 1.0f - detail * exp(-2.1f * knotRadius) * (0.38f + 0.46f * rings);

    float splitCenter = 0.22f + 0.57f * hash(float2(board + 19.0f, seed));
    float splitBend = 0.027f * noise(float2(across * 9.0f, board + seed));
    float split = 1.0f - smoothstep(0.009f, 0.035f, abs(along - splitCenter - splitBend));
    split *= smoothstep(0.04f, 0.23f, across * (variation < 0.5f ? -1.0f : 1.0f) + 0.25f);
    timber *= 1.0f - 0.67f * split * detail;

    float2 nail = float2((abs(across) - 0.69f) * 70.0f, (along - 0.53f) * 16.0f);
    float nailRadius = length(nail);
    timber = mix(timber, float3(0.072f, 0.036f, 0.023f), 0.48f * exp(-0.52f * nailRadius) * detail);
    timber = mix(timber, float3(0.025f, 0.024f, 0.022f),
                 (1.0f - smoothstep(0.39f, 0.90f, nailRadius)) * detail);

    return mix(float3(0.043f, 0.031f, 0.023f), timber, edge * seam);
}

SCENE_FN float3 shade(float3 origin, float3 ray, FRAME_PARAM frame) {
    float seed = float(frame.seed % 65521) * 0.013f;
    if (ray.y >= 0.0f) return landscape(ray, frame.time, seed, false);

    float distance = -origin.y / ray.y;
    float2 p = float2(origin.x, origin.z) + distance * float2(ray.x, ray.z);
    float3 wave = float3(0.017f, 0.008f, 0.0025f);
    float3 phase = float3(dot(p, float2(1.7f, 2.3f)), dot(p, float2(-4.1f, 3.3f)),
                          dot(p, float2(7.3f, 9.2f))) + frame.time * float3(1.8f, -2.4f, 3.9f);
    phase += float3(noise(p * 0.37f + seed), noise(p * 0.73f - seed),
                    noise(p * 1.3f + seed)) * float3(3.0f, 4.0f, 4.5f);
    float3 slope = wave * cos(phase);
    slope *= 1.0f - smoothstep(float3(16, 9, 5), float3(48, 27, 16), float3(distance, distance, distance));
    float3 normal = normalize(float3(-dot(slope, float3(1.7f, -4.1f, 7.3f)), 1,
                                     -dot(slope, float3(2.3f, 3.3f, 9.2f))));
    normal = normalize(mix(normal, float3(0, 1, 0), smoothstep(19.0f, 95.0f, distance)));
    float3 reflected = reflect(ray, normal);
    reflected.y = abs(reflected.y);
    float fresnel = 0.02f + 0.98f * pow(1.0f - clamp(dot(-ray, normal), 0.0f, 1.0f), 5.0f);
    float3 water = mix(float3(0.012f, 0.034f, 0.052f), landscape(reflected, frame.time, seed, true), fresnel);
    water = mix(water, float3(0.20f, 0.11f, 0.13f), 0.22f * smoothstep(50.0f, 310.0f, distance));

    float deckDistance = (0.38f - origin.y) / ray.y;
    float2 deck = float2(origin.x, origin.z) + deckDistance * float2(ray.x, ray.z);
    if (abs(deck.x - 1.25f) < 0.84f && deck.y > -3.0f && deck.y < 7.1f) {
        return weatheredDeck(deck, deckDistance, seed);
    }
    return water;
}

#ifdef LAKESIDE_VULKAN
void main() {
    uvec2 id = gl_GlobalInvocationID.xy;
#elif defined(LAKESIDE_HIP)
__global__ void renderLake(uchar4* pixels, Frame frame) {
    uint2 id(blockIdx.x * blockDim.x + threadIdx.x, blockIdx.y * blockDim.y + threadIdx.y);
#else
kernel void renderLake(device uchar4* pixels [[buffer(0)]], constant Frame& frame [[buffer(1)]],
                       uint2 id [[thread_position_in_grid]]) {
#endif
    if (id.x >= frame.width || id.y >= frame.height) return;
    float2 uv = (float2(id.x, id.y) + 0.5f - 0.5f * float2(frame.width, frame.height)) / float(frame.height);
    float3 origin = float3(-0.26f + frame.time * 0.036f, 1.19f, -3.5f + frame.time * 0.095f);
    float3 ray = normalize(float3(uv.x, -uv.y - 0.067f, 1.02f));
    float3 color = shade(origin, ray, frame);
    color *= 1.0f - 0.29f * dot(uv, uv);
    color = pow(1.0f - exp(-1.52f * color), float3(1.0f, 1.0f, 1.0f) / 2.2f);
#ifdef LAKESIDE_VULKAN
    pixels[id.y * frame.width + id.x] = packUnorm4x8(vec4(color, 1.0f));
#elif defined(LAKESIDE_HIP)
    pixels[id.y * frame.width + id.x] = uchar4(unorm(color.x), unorm(color.y), unorm(color.z), 255);
#else
    pixels[id.y * frame.width + id.x] = uchar4(uchar3(clamp(color, 0.0f, 1.0f) * 255.0f + 0.5f), 255);
#endif
}
