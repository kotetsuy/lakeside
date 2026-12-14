# 夕暮れの湖畔

Apple Metalで描画する12秒のプロシージャルCGです。夕暮れの山並み、湖面の反射、対岸の灯り、風化した木製桟橋をMSLで描き、波・風・鳥の環境音をPythonで合成しています。

![夕暮れの湖畔と木製桟橋](media/lakeside.png)

[完成動画をダウンロード](media/lakeside.mp4)（1920×1080、30fps、ステレオ音声）

## ビルドと描画

macOS、XcodeのmacOS SDK、Homebrew LLVM、CMake、Python 3、FFmpeg（libx264使用）を用意してください。

```zsh
./scripts/preview.sh       # output/preview.mp4、640×360、3秒
./scripts/preview.sh final # output/final.mp4、1920×1080、12秒
```

LLVMやSDKの場所が異なる環境では `LAKESIDE_LLVM_PREFIX` と `LAKESIDE_SDK` を指定できます。シードの既定値は42で、`LAKESIDE_SEED` で変更できます。
