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
    // Quantize fractional seed coordinates, then mix entirely in uint32.
    // Small differences between GPU sine implementations otherwise change the scene.
    uint x = uint(int(floor(p.x*256.0f)));
    uint y = uint(int(floor(p.y*256.0f)));
    uint h = x*0x9e3779b1u + y*0x85ebca77u + 0x165667b1u;
    h = (h ^ (h >> 16u))*0x7feb352du;
    h = (h ^ (h >> 15u))*0x846ca68bu;
    return float((h ^ (h >> 16u)) >> 8u)*(1.0f/16777216.0f);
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

// Distances in the landscape are angular. The same skyline is sampled by
// primary and reflected rays, with a wider filter for the water.
SCENE_FN float sq(float x) { return x * x; }
SCENE_FN float bell(float x) { return exp(-x*x); }
SCENE_FN float cover(float d, float aa) { return 1.0f - smoothstep(-aa, aa, d); }

SCENE_FN float pines(float x, float seed) {
    float cell = floor(x);
    float h = hash(float2(cell, seed));
    float u = abs(fract(x) - 0.5f + 0.2f * (h - 0.5f));
    return (0.4f + 0.6f*h) * max(0.0f, 1.0f - 2.3f*u);
}

SCENE_FN float3 landscape(float3 ray, float time, float seed, bool reflection) {
    float x = atan2(ray.x, ray.z), y = ray.y;
    float aa = reflection ? 0.003f : 0.00065f;
    float sunX = -0.335f, sunY = 0.112f - time * 0.00055f;
    float r = length(float2(x - sunX, y - sunY));
    float halo = exp(-3.7f*r);
    float3 gold = float3(1.0f, 0.38f, 0.082f);
    float3 sky = mix(float3(1.22f, 0.43f, 0.195f), float3(0.22f, 0.12f, 0.26f),
                     smoothstep(0.015f, 0.31f, y));
    sky = mix(sky, float3(0.012f, 0.064f, 0.145f), smoothstep(0.19f, 0.45f, y));
    sky += gold * (1.47f*halo + 3.2f*exp(-26.0f*r));

    // Perspective stretches the undersides of the clouds near the horizon.
    float2 q = float2(x * 3.7f - time*0.019f, 4.0f/(y + 0.24f) + seed);
    float wisps = fbm(q*float2(2.5f, 3.8f));
    float cloud = fbm(q + 0.43f*wisps) + 0.16f*wisps;
    float mask = smoothstep(0.47f, 0.65f, cloud) * smoothstep(0.05f, 0.21f, y);
    float3 lit = float3(1.5f, 0.34f, 0.135f) * (0.47f + 1.8f*halo);
    float3 shadow = float3(0.091f, 0.058f, 0.138f) + gold*halo*0.8f;
    sky = mix(sky, mix(lit, shadow, smoothstep(0.52f, 0.76f, cloud + 0.19f*y)), mask);
    sky += gold * (0.43f + 2.5f*halo) * bell((cloud-0.521f)*30.0f) * mask;
    sky += float3(8.0f, 5.3f, 2.4f)*cover(r-0.026f, aa) * (1.0f-0.64f*mask);

    if (y < 0.34f) {
        for (int layer=0; layer<4; ++layer) {
            float k = float(layer);
            float2 s = float2(x*(4.7f+2.2f*k), 23.7f*k + seed);
            float relief = fbm(s) + 0.16f*fbm(s*6.2f);
            float rise = 0.91f*bell((x-0.34f+0.065f*k)*4.3f)
                       + 0.64f*bell((x+0.71f-0.035f*k)*6.9f);
            float ridge = (0.008f + 0.125f*relief + 0.143f*rise)*(1.0f-0.237f*k);
            if (layer == 3) ridge *= 0.55f;
            float haze = exp(-10.0f*y);
            float3 rock = mix(float3(0.19f, 0.074f, 0.122f), float3(0.004f, 0.016f, 0.03f), k/3.0f);
            if (layer < 2 && y < ridge + aa) {
                float crag = fbm(float2(x*42.0f,y*38.0f));
                float folds = fbm(float2(76.0f*x + 47.0f*y+2.0f*crag, y*21.0f + seed + k));
                rock *= 0.55f + folds*0.6f+0.24f*crag;
                rock += lit * 0.28f * smoothstep(0.46f, 0.78f, folds)
                       * smoothstep(0.12f, 0.23f, y) * exp(-22.0f*abs(ridge-y));
            }
            if (layer >= 2) {
                float trees = max(pines(x*275.0f, seed+k), 0.8f*pines(x*391.0f, seed-k));
                ridge += trees * (layer == 2 ? 0.009f : 0.014f);
                float canopy = fbm(float2(91.0f*x, 54.0f*y+seed));
                rock *= 0.55f + 0.65f*canopy + 0.34f*trees*exp(-180.0f*abs(ridge-y));
                rock += float3(0.043f,0.029f,0.048f)*canopy*canopy;
            }
            rock += float3(0.8f, 0.32f, 0.19f) * (0.18f+halo) * (0.66f-0.19f*k) * (0.25f+haze);
            sky = mix(sky, rock, cover(y-ridge, aa));
        }
        // Scattered lakeside cottages with gabled roofs and pairs of windows.
        float haze = fbm(float2(x*8.0f+time*0.009f, y*116.0f));
        sky = mix(sky, float3(0.49f,0.238f,0.163f), 0.41f*haze*exp(-83.0f*y));
        float cell = floor(x*33.0f);
        float v = hash(float2(cell, seed+19.2f));
        if (v > 0.53f && y < 0.045f && (x > -0.15f || x < -0.47f)) {
            float jitter = hash(float2(cell,seed+7.73f));
            float u = abs(fract(x*33.0f)-0.26f-jitter*0.48f)*0.0303f;
            float h = y - 0.003f - 0.013f*jitter;
            float roof = max(u-0.006f, abs(h-0.004f+u*0.62f)-0.0012f);
            float house = min(roof, max(u-0.0048f, abs(h)-0.0028f));
            sky = mix(sky, float3(0.016f,0.010f,0.022f), cover(house,aa));
            float glow = length(float2(u-0.0024f*v, h+0.0005f));
            sky += gold*(0.12f+v*v)*(cover(glow-0.00085f,aa) + 0.17f*exp(-380.0f*glow));
        }
    }
    return sky;
}

// A small flock crossing the bright band above the ridge.
SCENE_FN float flock(float2 p, float t) {
    float ink = 0.0f;
    for (int i=0; i<5; ++i) {
        float k = float(i);
        float2 d = p - float2(-0.16f + 0.024f*t - k*0.031f,
                              0.193f + 0.008f*k + 0.016f*sin(k*4.5f) + 0.006f*sin(1.4f*t+k));
        float u = abs(d.x)* (76.0f + 8.0f*k);
        float wing = 0.004f*sin(3.14f*u) + u*0.0045f*sin(4.5f*t + k*1.73f);
        ink = max(ink, cover(abs(d.y-wing)-0.0014f*(1.0f-u), 0.00085f)*cover(u-0.91f,0.1f));
    }
    return ink;
}

SCENE_FN float3 boards(float2 p, float distance, float seed) {
    float x = p.x-1.47f;
    float b = floor(p.y*4.0f);
    float u = fract(p.y*4.0f);
    float v = hash(float2(b, seed));
    float detail = 1.0f-smoothstep(3.0f, 10.0f, distance);
    float2 delta = float2(x-1.38f*(v-0.5f), (u-0.25f-0.5f*v)*0.37f);
    float knot = length(delta*float2(8.0f,18.0f));
    float grain = u + 0.15f*noise(float2(x*2.0f,b))
                  + 0.095f*delta.y/(0.011f+dot(delta,delta)*5.0f);
    float fine = fbm(float2(x*4.0f,grain*43.0f+b*47.0f));
    float streak = fbm(float2(x*1.6f+v, grain*9.0f+b*13.0f));
    float3 color = mix(float3(0.036f,0.018f,0.016f),float3(0.28f,0.15f,0.091f),
                       smoothstep(0.16f,0.91f,streak+0.35f*(v-0.5f)));
    float wear = fbm(p*float2(2.0f,4.0f)+seed);
    color = mix(color,float3(0.18f,0.153f,0.15f),smoothstep(0.4f,0.82f,wear)*0.86f);
    color *= 1.0f + (fine-0.5f)*(0.42f+0.79f*detail);
    color *= 1.0f - 0.85f*bell(1.8f*knot) - 0.37f*exp(-knot)*sq(sin(13.0f*knot+fine));
    float split = abs(grain - 0.28f - 0.51f*v - 0.025f*fine);
    color *= 1.0f - 0.87f*cover(split-0.009f,0.01f)*smoothstep(0.1f,0.6f,x*(v>0.5f?1.0f:-1.0f));
    float nail = length(float2(abs(x)-0.70f, (abs(u-0.5f)-0.265f)*0.25f));
    color *= 1.0f - 0.85f*cover(nail-0.009f,0.005f);
    color += float3(0.18f,0.14f,0.12f)*bell((nail-0.008f)*410.0f)*detail;
    float edge = min(0.82f-abs(x)-0.015f*v, min(u,1.0f-u)*0.25f);
    color *= 0.072f + 0.928f*smoothstep(0.0035f,0.014f,edge+0.003f*(fine-0.5f));
    color += float3(0.22f,0.09f,0.032f)*bell((edge-0.013f)*245.0f)*smoothstep(0.7f,1.0f,u);
    float2 lamp = p - float2(0.60f,-0.65f);
    float2 post = float2(abs(x)-0.87f,fract((p.y+0.65f)/2.5f+0.5f)*2.5f-1.25f);
    float shade = smoothstep(0.08f,0.34f,length(post));
    float shadow = bell((post.x+post.y*0.36f)*7.0f)*smoothstep(0.0f,0.2f,-post.y);
    return color * (0.53f+0.47f*shade) * (1.0f-0.53f*shadow)
         * (float3(0.68f,0.61f,0.72f) + float3(2.1f,0.72f,0.16f)/(0.42f+dot(lamp,lamp)));
}

// Return the nearest cylinder intersection, including the exposed end grain.
// A negative red channel indicates a miss.
SCENE_FN float3 pilings(float3 eye, float3 ray, float limit, float seed, bool reflected) {
    float2 dir = float2(ray.x,ray.z);
    float a = dot(dir,dir);
    for (int i=0; i<8; ++i) {
        float side = float(i%2);
        float2 center = float2(0.60f+1.74f*side, -0.65f+2.5f*float(i/2));
        float2 d = float2(eye.x,eye.z)-center;
        float b = -dot(d,dir);
        float radius = 0.115f;
        float det = b*b-a*(dot(d,d)-radius*radius);
        if (det < 0.0f) continue;
        float h = i==0 ? 0.86f : 0.85f+0.095f*sin(float(i)*5.2f);
        float entry = (b-sqrt(det))/a, exitT = (b+sqrt(det))/a;
        float t = max(entry, (h-eye.y)/ray.y);
        if (ray.y > 0.0f) t = entry;
        if (t<0.0f || t>exitT || t>limit) continue;
        float y = eye.y+t*ray.y;
        if (y<0.0f || y>h+0.0001f) continue;
        if (reflected) return float3(0.021f,0.014f,0.023f);
        float2 n = (d+t*dir)/radius;
        float theta = atan2(n.y,n.x);
        float bark = fbm(float2(theta*5.0f, y*5.0f+seed+i));
        float groove = theta+0.09f*bark+0.017f*sin(14.0f*y+theta*5.0f);
        float grain = fbm(float2(groove*17.0f, y*3.0f+seed));
        float rim = max(0.0f, dot(n,float2(-0.43f,0.9f)));
        float3 c = mix(float3(0.022f,0.012f,0.015f),float3(0.17f,0.090f,0.055f),grain*grain*1.6f);
        c *= 0.32f+0.61f*abs(n.x);
        float fiber = fbm(float2(groove*64.0f, y*11.0f));
        c *= (0.49f+0.90f*fiber)*(0.46f+1.02f*bark);
        c *= 1.0f-0.66f*cover(abs(sin(groove*13.0f))-0.041f,0.039f)*smoothstep(0.37f,0.64f,bark);
        c *= 1.0f-0.65f*bell((y-h+0.25f)*37.0f);
        if (t>entry) {
            float ring = length(n)+grain*0.07f;
            c = float3(0.26f,0.135f,0.075f)*(0.68f+0.22f*sin(ring*51.0f)+grain*0.42f);
        } else if (y>h-0.25f && y<h-0.115f) {
            float wrap = fract((y-h+0.25f)/0.03375f);
            float twist = sin(theta*57.0f+wrap*4.6f);
            c = float3(0.28f,0.155f,0.087f)*(0.26f+0.74f*sin(wrap*3.14159f))
                *(0.72f+0.17f*twist+0.18f*n.x);
        }
        c += float3(0.89f,0.32f,0.058f)*rim*rim*(0.54f+0.79f*fiber);
        c += float3(0.21f,0.11f,0.047f)*bell((y-h+0.006f)*167.0f)*grain;
        if (i==0) c *= float3(1,1,1)+float3(3.2f,0.97f,0.12f)*exp(-6.0f*abs(h-y));
        return c*smoothstep(-0.24f,0.32f,y);
    }
    return float3(-1,0,0);
}

// Radial profile of a hurricane lantern on the first piling.
SCENE_FN float3 lantern(float3 eye, float3 ray, float3 background, float time) {
    float2 d = float2(0.60f-eye.x,-0.65f-eye.z);
    float2 dir = float2(ray.x,ray.z);
    float t = dot(d,dir)/dot(dir,dir);
    float u = length(d-t*dir);
    float y = eye.y+t*ray.y-0.86f;
    float flicker = 1.0f + 0.044f*sin(12.1f*time)+0.03f*sin(17.9f*time);
    float r = length(float2(u,y-0.187f));
    float3 amber = float3(1.0f,0.304f,0.046f)*flicker;
    float3 c = background;
    if (u<0.15f && y<0.53f && y>-0.05f) {
        // Account for the elevated viewpoint on circular lips and the base.
        float depth = sqrt(max(0.0f,0.105f*0.105f-u*u));
        float localY = y - depth*ray.y;
        float handle = abs(length(float2(u,y-0.304f))-0.116f)-0.004f;
        float cage = abs(u-0.103f+1.55f*sq(y-0.188f))-0.009f;
        float3 brass = float3(0.021f,0.011f,0.014f)+amber*0.14f*bell((u-0.079f)*98.0f);
        if ((handle<0.0f && y>0.293f) || (cage<0.0f && y>0.04f && y<0.308f)) c = brass;
        float jar = 0.078f-1.35f*sq(y-0.155f);
        if (u<jar && localY>0.064f && localY<0.292f) {
            float flame = bell((u+0.004f*sin(19.0f*time))*61.0f)*bell((y-0.162f)*24.0f);
            c = amber*(0.72f+2.8f*bell(r*16.0f)+1.9f*bell((u-jar+0.006f)*270.0f));
            c += float3(11.0f,8.1f,4.9f)*flame;
            c *= 1.0f-0.91f*cover(abs(u-abs(y-0.177f)*0.66f)-0.002f,0.0015f);
        }
        float width = localY<0.075f ? 0.105f-0.32f*localY : 0.113f-0.86f*(localY-0.285f);
        if (y>0.337f) width=0.042f;
        if (abs(y-0.363f)<0.008f) width=0.055f;
        if (u<width && ((localY>=0.0f && localY<0.075f) || (localY>0.283f && y<0.373f))) {
            float v = localY;
            if (y>0.337f) v = y - ray.y*sqrt(max(0.0f,width*width-u*u));
            c = brass + amber*0.116f*bell((u-width*0.65f)*96.0f)+amber*0.37f*bell((v-0.013f)*260.0f);
            if (v>0.345f && v<0.362f && cos(335.0f*u)>0.16f) c=amber*0.54f;
            c += amber*(0.3f*bell((v-0.062f)*190.0f)+0.4f*bell((v-0.305f)*230.0f));
        }
    }
    return c+amber*(0.41f*exp(-9.4f*r)+0.057f*exp(-3.6f*r));
}

SCENE_FN float3 lake(float3 eye, float3 ray, float time, float seed) {
    float distance = -eye.y/ray.y;
    float3 hit = eye+distance*ray;
    float2 p = float2(hit.x,hit.z);
    float2 slope = float2(0,0);
    // Crossed wave trains. Fade the shortest wavelengths first as the
    // projected footprint of a pixel grows towards the horizon.
    float freq = 2.8f;
    float2 dir = float2(0.42f,0.91f);
    float warp = noise(p*0.68f+seed);
    for (int i=0; i<9; ++i) {
        float phase = dot(p,dir)*freq + time*sqrt(9.81f*freq) + 5.1f*warp;
        float attenuation = 1.0f-smoothstep(1200.0f,7200.0f,distance*distance*freq);
        slope += dir*(0.022f*attenuation*cos(phase)/ (1.0f+0.12f*float(i)));
        dir = float2(0.78f*dir.x-0.63f*dir.y,0.63f*dir.x+0.78f*dir.y);
        freq *= 1.63f;
    }
    slope += float2(0.018f,0.068f)*(noise(p*float2(2.2f,15.0f)+float2(time,0.8f*time))-0.5f)
             * (1.0f-smoothstep(4.0f,26.0f,distance));
    float3 n = normalize(float3(slope.x,1,slope.y));
    float3 bounce = reflect(ray,n);
    bounce.y = abs(bounce.y);
    float3 mirror = landscape(bounce,time,seed,true);
    float glint = atan2(bounce.x,bounce.z)+0.335f;
    float glitter = bell(glint/(0.028f+0.10f*abs(ray.y))) * bell((bounce.y-0.108f)*6.8f);
    mirror += float3(4.6f,1.51f,0.26f)*glitter*smoothstep(-0.016f,0.031f,slope.y);
    float2 lamp = float2(p.x-0.60f,p.y+0.65f);
    float3 post = pilings(hit,bounce,30.0f,seed,true);
    if (post.x>=0.0f) mirror = post;
    if (bounce.y>0.001f) {
        float3 under = hit+bounce*(0.38f/bounce.y);
        if (abs(under.x-1.47f)<0.82f && under.z<7.0f && under.z>-3.0f)
            mirror *= 0.12f;
    }
    float fresnel = 0.095f+0.84f*pow(1.0f-clamp(dot(-ray,n),0.0f,1.0f),4.0f);
    float3 water = mix(float3(0.005f,0.028f,0.047f),mirror,fresnel);
    if (p.y<7.2f) {
        float2 offset = float2(abs(p.x-1.47f)-0.87f,fract((p.y+0.65f)/2.5f+0.5f)*2.5f-1.25f);
        float ring = length(offset)+0.19f*slope.y;
        water *= 0.28f+0.72f*smoothstep(0.112f,0.26f,ring);
        water += float3(0.12f,0.061f,0.034f)*bell((ring-0.129f)*150.0f)*(0.6f+0.4f*sin(p.x*47.0f+time*2.1f));
    }
    water += float3(0.12f,0.039f,0.006f)*exp(-1.9f*length(lamp));
    return water;
}

SCENE_FN float3 shade(float3 eye, float3 ray, FRAME_PARAM frame) {
    float seed = float(frame.seed % 65521)*0.013f;
    if (ray.y>=0.0f) {
        float3 sky = landscape(ray,frame.time,seed,false);
        return sky*(1.0f-0.95f*flock(float2(atan2(ray.x,ray.z),ray.y),frame.time));
    }
    float t = (0.38f-eye.y)/ray.y;
    float2 deck = float2(eye.x,eye.z)+t*float2(ray.x,ray.z);
    bool onDeck = abs(deck.x-1.47f)<0.82f && deck.y>=-3.0f && deck.y<7.0f;
    // Front face of the long supporting beam below the planks.
    float sideT = (0.65f-eye.x)/max(0.0001f,ray.x);
    float sideY = eye.y+sideT*ray.y;
    float sideZ = eye.z+sideT*ray.z;
    bool beam = !onDeck && sideZ<7.0f && sideZ>-3.0f && sideY>0.22f && sideY<0.38f;
    float3 c = pilings(eye,ray,onDeck?t:(beam?sideT:100.0f),seed,false);
    if (c.x<0.0f) {
        if (onDeck) c = boards(deck,t,seed);
        else if (beam) {
            float grain = fbm(float2(sideZ*4.0f, sideY*82.0f));
            c = float3(0.048f,0.022f,0.018f)*(0.45f+grain);
            if (sideY>0.33f) c *= 1.9f*smoothstep(0.0f,0.04f,fract(sideZ*4.0f));
        }
        else c = lake(eye,ray,frame.time,seed);
    }
    return lantern(eye,ray,c,frame.time);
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
    float3 origin = float3(-0.29f + frame.time * 0.027f, 1.43f, -4.1f + frame.time * 0.077f);
    // Rotated four-sample grid suppresses shimmer on the water and thin silhouettes.
    float3 color = float3(0,0,0);
    float2 offset = float2(0.125f,0.375f)/float(frame.height);
    for (int sampleIndex=0; sampleIndex<4; ++sampleIndex) {
        float2 p = uv + offset;
        float3 ray = normalize(float3(p.x, -p.y - 0.052f, 1.02f));
        color += shade(origin, ray, frame)*0.25f;
        offset = float2(-offset.y,offset.x);
    }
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
