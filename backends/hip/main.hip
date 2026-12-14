#include "../frame.hpp"
#include <hip/hip_runtime.h>
#include <stdexcept>
#include <vector>

// Shader math used by the shared scene.
__device__ float dot(float2 a, float2 b) { return a.x*b.x + a.y*b.y; }
__device__ float dot(float3 a, float3 b) { return a.x*b.x + a.y*b.y + a.z*b.z; }
__device__ float length(float2 v) { return sqrtf(dot(v, v)); }
__device__ float length(float3 v) { return sqrtf(dot(v, v)); }
__device__ float3 normalize(float3 v) { return v * rsqrtf(dot(v, v)); }
__device__ float3 reflect(float3 v, float3 n) { return v - 2.f * dot(v, n) * n; }
__device__ float2 floor(float2 v) { return float2(floorf(v.x), floorf(v.y)); }
__device__ float fract(float v) { return v - floorf(v); }
__device__ float2 fract(float2 v) { return v - floor(v); }
__device__ float clamp(float v, float lo, float hi) { return fminf(hi, fmaxf(lo, v)); }
__device__ unsigned char unorm(float v) { return clamp(v, 0, 1) * 255.f + 0.5f; }
template<class T>
__device__ T mix(T a, T b, float t) { return a + (b - a) * t; }
__device__ float smoothstep(float lo, float hi, float x) {
    float t = clamp((x - lo) / (hi - lo), 0, 1);
    return t * t * (3.f - 2.f * t);
}
__device__ float3 smoothstep(float3 lo, float3 hi, float3 v) {
    return float3(smoothstep(lo.x, hi.x, v.x), smoothstep(lo.y, hi.y, v.y),
                  smoothstep(lo.z, hi.z, v.z));
}
__device__ float3 cos(float3 v) { return float3(cosf(v.x), cosf(v.y), cosf(v.z)); }
__device__ float3 exp(float3 v) { return float3(expf(v.x), expf(v.y), expf(v.z)); }
__device__ float3 pow(float3 v, float3 e) {
    return float3(powf(v.x, e.x), powf(v.y, e.y), powf(v.z, e.z));
}

#define LAKESIDE_HIP
#include "../../shaders/lakeside.metal"

void check(hipError_t result) {
    if (result != hipSuccess) throw std::runtime_error(hipGetErrorString(result));
}

int main(int argc, const char* argv[]) try {
    Frame frame{};
    unsigned fps{}, count{};
    if (!parseArgs(argc, argv, frame, fps, count, false)) return 1;

    int device;
    hipDeviceProp_t props{};
    check(hipGetDevice(&device));
    check(hipGetDeviceProperties(&props, device));
    std::fprintf(stderr, "HIP GPU: %s (%s)\n", props.name, props.gcnArchName);

    const dim3 block(16, 16);
    const dim3 grid((frame.width + block.x - 1) / block.x, (frame.height + block.y - 1) / block.y);
    const size_t bytes = size_t(frame.width) * frame.height * sizeof(uchar4);
    std::vector<unsigned char> host(bytes);
    uchar4* pixels;
    check(hipMalloc(&pixels, bytes));
    for (unsigned index = 0; index < count; ++index) {
        frame.time = float(index) / float(fps);
        renderLake<<<grid, block>>>(pixels, frame);
        check(hipGetLastError());
        check(hipMemcpy(host.data(), pixels, bytes, hipMemcpyDeviceToHost));
        if (std::fwrite(host.data(), 1, bytes, stdout) != bytes) return 5;
    }
    check(hipFree(pixels));
    return std::fflush(stdout) == 0 ? 0 : 5;
} catch (const std::exception& error) {
    std::fprintf(stderr, "HIP: %s\n", error.what());
    return 2;
}
