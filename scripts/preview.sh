#!/bin/zsh
set -euo pipefail
cd -- "${0:A:h}/.."

mode=${1:-preview}
case "$mode" in
  preview) width=640 height=360 fps=15 seconds=3 ;;
  final)   width=1920 height=1080 fps=30 seconds=12 ;;
  *) print -u2 'Usage: ./scripts/preview.sh [preview|final]'; exit 1 ;;
esac
frames=$((fps * seconds))
seed=${LAKESIDE_SEED:-42}
llvm_prefix=${LAKESIDE_LLVM_PREFIX:-/opt/homebrew/opt/llvm}
sdk=${LAKESIDE_SDK:-/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk}
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_SYSROOT="$sdk" \
  -DCMAKE_CXX_COMPILER="$llvm_prefix/bin/clang++" -DCMAKE_OBJCXX_COMPILER="$llvm_prefix/bin/clang++" >&2
cmake --build build >&2

mkdir -p output
temporary=$(mktemp -d "output/.${mode}.XXXXXX")
trap 'rm -rf -- "$temporary"' EXIT

audio_options=(-an)
if [[ $mode == final ]]; then
  python3 audio/generate.py "$temporary/ambience.wav" --seconds "$seconds" --seed "$seed"
  audio_options=(-i "$temporary/ambience.wav" -map 0:v:0 -map 1:a:0 -c:a aac -b:a 192k)
fi

build/lakeside shaders/lakeside.metal "$width" "$height" "$fps" "$frames" "$seed" |
  ffmpeg -hide_banner -loglevel error -f rawvideo -pix_fmt rgba -s "${width}x${height}" -r "$fps" -i - \
    "${audio_options[@]}" -vf 'format=yuv420p' -c:v libx264 -crf 18 -movflags +faststart "$temporary/$mode.mp4"
ffmpeg -hide_banner -loglevel error -i "$temporary/$mode.mp4" -frames:v 1 "$temporary/$mode.png"
ffprobe -v error -show_entries stream=codec_name,width,height,r_frame_rate,nb_frames,duration,channels,sample_rate \
  -of default=noprint_wrappers=1 "$temporary/$mode.mp4"
mv -f -- "$temporary/$mode.png" "output/$mode.png"
mv -f -- "$temporary/$mode.mp4" "output/$mode.mp4"
