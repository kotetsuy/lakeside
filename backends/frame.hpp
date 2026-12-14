#pragma once

#include <charconv>
#include <cstdio>
#include <cstring>

struct Frame {
    unsigned width, height;
    float time;
    unsigned seed;
};

inline bool parse(const char* text, unsigned& value) {
    const auto end = text + std::strlen(text);
    const auto result = std::from_chars(text, end, value);
    return result.ec == std::errc{} && result.ptr == end;
}

inline bool parseArgs(int argc, const char* argv[], Frame& frame, unsigned& fps, unsigned& count,
                      bool externalShader = true) {
    const int first = externalShader ? 2 : 1;
    if (argc != first + 5 || !parse(argv[first], frame.width) || !parse(argv[first + 1], frame.height) ||
        !parse(argv[first + 2], fps) || !parse(argv[first + 3], count) || !parse(argv[first + 4], frame.seed) ||
        !frame.width || !frame.height || frame.width > 4096 || frame.height > 4096 ||
        !fps || !count) {
        std::fprintf(stderr, "usage: lakeside %swidth height fps frames seed\n", externalShader ? "shader " : "");
        return false;
    }
    return true;
}
