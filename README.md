# 夕暮れの湖畔

macOSのApple MetalとLinuxのAMD Vulkan・HIPに対応した12秒のプロシージャルCGです。夕暮れの山並み、湖面の反射、対岸の灯り、風化した木製桟橋をGPUで描き、波・風・鳥の環境音をPythonで合成しています。

![夕暮れの湖畔と木製桟橋](media/lakeside.png)

[完成動画をダウンロード](media/lakeside.mp4)（1920×1080、30fps、ステレオ音声）

## 環境の準備

### Linux（AMD Vulkan）

UbuntuでAMD GPUとMesaのRADVドライバーを使う場合は、次のコマンドでビルドと描画に必要なパッケージをシステムにインストールします。

```bash
sudo apt update
sudo apt install build-essential cmake libvulkan-dev mesa-vulkan-drivers glslc python3 ffmpeg
```

ビルドにはC++17対応のコンパイラーとCMake 3.20以上が必要です。CMakeはシステムのVulkan開発用ヘッダーとライブラリ、シェーダーコンパイラーの `glslc` を自動で検出します。`libshaderc1` は `glslc` の依存パッケージとしてインストールされます。

Ubuntu 26.04.1 LTS、AMD Radeon 8060S Graphics（RADV）、`libvulkan-dev` 1.4.341.0-1、`glslc` 2026.1-1でビルドと描画を確認しました。

### Linux（AMD HIP）

HIP版にはROCmのHIP開発環境（Clang、HIPランタイム、開発用ヘッダー）、CMake 3.21以上、Python 3、FFmpeg（libx264対応）が必要です。Vulkanや `glslc` は使用しません。AMD Radeon 8060S Graphics（`gfx1151`）とROCm 10.2で動作を確認しました。

HIP版だけをビルドする場合は、次のコマンドを実行します。GPUを自動検出できない環境では、1行目に対象GPUに合う指定（例：`-DCMAKE_HIP_ARCHITECTURES=gfx1151`）を追加してください。

```bash
cmake -S . -B build/hip -DLAKESIDE_HIP=ON -DCMAKE_BUILD_TYPE=Release
cmake --build build/hip
```

### macOS（Apple Metal）

XcodeのmacOS SDK、Homebrew LLVM、CMake 3.20以上、Python 3、FFmpeg（libx264対応）を用意してください。LLVMやSDKの場所が異なる環境では `LAKESIDE_LLVM_PREFIX` と `LAKESIDE_SDK` を指定できます。

## ビルドと描画

既定ではLinuxでVulkan、macOSでMetalをビルドします。

```bash
./scripts/preview.sh       # output/preview.mp4、640×360、15fps、3秒、音声なし
./scripts/preview.sh final # output/final.mp4、1920×1080、30fps、12秒、ステレオ音声
```

LinuxでHIPを使う場合は、次のように指定します。スクリプトが `build/hip` にビルドしてから描画するので、事前の手動ビルドは不要です。

```bash
LAKESIDE_BACKEND=hip ./scripts/preview.sh
LAKESIDE_BACKEND=hip ./scripts/preview.sh final
```

どのバックエンドでも出力先は共通です。同じモードで再実行すると前回の動画を上書きします。各動画の先頭フレームも同名のPNGとして保存します。シードの既定値は42で、`LAKESIDE_SEED` で変更できます。

3つのバックエンドでシーンの計算を共有しています。HIP版では描画カーネルを実行ファイルに組み込みます。Vulkan版では `shaders/lakeside.comp` から `shaders/lakeside.metal` を読み込み、glslcで `build/lakeside.spv` にコンパイルします。

## Vulkanの動作確認（Linux）

描画開始時のログで、使用中のデバイスを確認できます。AMD GPUを優先しますが、見つからない場合はほかのVulkanデバイスを使用します。動作確認した環境では次のように表示されます。

```text
Vulkan device: AMD Radeon 8060S Graphics (RADV STRIX_HALO)
```

Vulkan APIの使い方に問題がないか調べるには、検証レイヤーをインストールして、プレビューの実行時だけ有効にします。通常の描画ではこの手順を省略できます。

```bash
sudo apt install vulkan-validationlayers
VK_INSTANCE_LAYERS=VK_LAYER_KHRONOS_validation ./scripts/preview.sh
```
