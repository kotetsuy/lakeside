#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

#include <charconv>
#include <cstdio>
#include <cstring>

struct Frame {
    unsigned width, height;
    float time;
    unsigned seed;
};

bool parse(const char* text, unsigned& value) {
    const auto end = text + std::strlen(text);
    const auto result = std::from_chars(text, end, value);
    return result.ec == std::errc{} && result.ptr == end;
}

int main(int argc, const char* argv[]) {
    Frame frame{};
    unsigned fps{}, count{};
    if (argc != 7 || !parse(argv[2], frame.width) || !parse(argv[3], frame.height) ||
        !parse(argv[4], fps) || !parse(argv[5], count) || !parse(argv[6], frame.seed) ||
        !frame.width || !frame.height || frame.width > 4096 || frame.height > 4096 ||
        !fps || !count) {
        std::fputs("usage: lakeside shader.metal width height fps frames seed\n", stderr);
        return 1;
    }

    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (!device) {
            std::fputs("No Metal device available\n", stderr);
            return 2;
        }
        std::fprintf(stderr, "Metal GPU: %s\n", device.name.UTF8String);
        NSError* error = nil;
        NSString* source = [NSString stringWithContentsOfFile:@(argv[1])
                                                      encoding:NSUTF8StringEncoding error:&error];
        id<MTLLibrary> library = source ? [device newLibraryWithSource:source options:nil error:&error] : nil;
        if (!library) {
            std::fprintf(stderr, "%s\n", error.localizedDescription.UTF8String);
            return 3;
        }
        id<MTLFunction> function = [library newFunctionWithName:@"renderLake"];
        if (!function) {
            std::fputs("Missing renderLake kernel\n", stderr);
            return 3;
        }
        id<MTLComputePipelineState> pipeline = [device newComputePipelineStateWithFunction:function error:&error];
        if (!pipeline) {
            std::fprintf(stderr, "%s\n", error.localizedDescription.UTF8String);
            return 3;
        }
        id<MTLCommandQueue> queue = [device newCommandQueue];
        const size_t bytes = size_t(frame.width) * frame.height * 4;
        id<MTLBuffer> pixels = [device newBufferWithLength:bytes options:MTLResourceStorageModeShared];
        if (!queue || !pixels) {
            std::fputs("Failed to allocate Metal rendering resources\n", stderr);
            return 4;
        }

        const NSUInteger lanes = pipeline.threadExecutionWidth;
        const MTLSize group = MTLSizeMake(lanes, pipeline.maxTotalThreadsPerThreadgroup / lanes, 1);
        for (unsigned index = 0; index < count; ++index) {
            @autoreleasepool {
                frame.time = float(index) / float(fps);
                id<MTLCommandBuffer> command = [queue commandBuffer];
                id<MTLComputeCommandEncoder> encoder = [command computeCommandEncoder];
                if (!encoder) {
                    std::fputs("Failed to create Metal compute encoder\n", stderr);
                    return 4;
                }
                [encoder setComputePipelineState:pipeline];
                [encoder setBuffer:pixels offset:0 atIndex:0];
                [encoder setBytes:&frame length:sizeof(frame) atIndex:1];
                [encoder dispatchThreads:MTLSizeMake(frame.width, frame.height, 1) threadsPerThreadgroup:group];
                [encoder endEncoding];
                [command commit];
                [command waitUntilCompleted];
                if (command.status != MTLCommandBufferStatusCompleted) {
                    std::fprintf(stderr, "Frame %u: %s\n", index, command.error.localizedDescription.UTF8String);
                    return 4;
                }
                if (std::fwrite(pixels.contents, 1, bytes, stdout) != bytes) return 5;
            }
        }
    }
    return std::fflush(stdout) == 0 ? 0 : 5;
}
