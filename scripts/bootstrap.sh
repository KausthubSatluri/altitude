#!/bin/sh
# Builds/fetches native deps into ./vendor (gitignored): whisper.cpp (static, Metal) and sherpa-onnx (Kokoro TTS).
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
V="$ROOT/vendor"; SRC="${VENDOR_SRC:-$HOME/Projects/vendor}"
mkdir -p "$V/whisper/lib" "$V/whisper/include" "$V/sherpa" "$SRC"

if [ ! -f "$V/whisper/lib/libwhisper.a" ]; then
  [ -d "$SRC/whisper.cpp" ] || git clone -q --depth 1 --branch v1.9.6 https://github.com/ggml-org/whisper.cpp "$SRC/whisper.cpp"
  cd "$SRC/whisper.cpp"
  [ -f build-static/src/libwhisper.a ] || {
    cmake -B build-static -DBUILD_SHARED_LIBS=OFF -DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON -DGGML_NATIVE=OFF \
      -DGGML_CPU_ARM_ARCH=armv8.2-a+dotprod+fp16 -DWHISPER_BUILD_EXAMPLES=OFF -DWHISPER_BUILD_TESTS=OFF \
      -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0
    cmake --build build-static -j 8
  }
  # Intel slice too (AVX2 baseline: every Intel Mac that runs macOS 14), merged into universal static libs.
  [ -f build-static-x86/src/libwhisper.a ] || {
    cmake -B build-static-x86 -DCMAKE_OSX_ARCHITECTURES=x86_64 -DBUILD_SHARED_LIBS=OFF -DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON \
      -DGGML_NATIVE=OFF -DGGML_AVX=ON -DGGML_AVX2=ON -DGGML_FMA=ON -DGGML_F16C=ON -DWHISPER_BUILD_EXAMPLES=OFF -DWHISPER_BUILD_TESTS=OFF \
      -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0
    cmake --build build-static-x86 -j 8
  }
  for a in $(find build-static -name "*.a" ! -name "libparakeet.a"); do
    n=$(basename "$a"); lipo -create "$a" "$(find build-static-x86 -name "$n" | head -1)" -output "$V/whisper/lib/$n"
  done
  cp include/whisper.h ggml/include/*.h "$V/whisper/include/"
fi

if [ ! -f "$V/sherpa/lib/libsherpa-onnx-c-api.dylib" ]; then
  SV=v1.13.7; N="sherpa-onnx-$SV-osx-universal2-shared"
  [ -d "$SRC/$N" ] || { curl -fsSL "https://github.com/k2-fsa/sherpa-onnx/releases/download/$SV/$N.tar.bz2" | tar -xj -C "$SRC"; }
  mkdir -p "$V/sherpa/lib" "$V/sherpa/include"
  cp "$SRC/$N/lib/libsherpa-onnx-c-api.dylib" "$SRC/$N/lib/libonnxruntime.dylib" "$V/sherpa/lib/"
  cp "$SRC/$N/include/sherpa-onnx/c-api/c-api.h" "$V/sherpa/include/"
  # sherpa's bundled onnxruntime needs macOS 15.5; Microsoft's arm64 build of the same version needs only 14.0.
  OV=1.28.1; O="$SRC/ort/onnxruntime-osx-arm64-$OV"
  [ -d "$O" ] || { mkdir -p "$SRC/ort"; curl -fsSL "https://github.com/microsoft/onnxruntime/releases/download/v$OV/onnxruntime-osx-arm64-$OV.tgz" | tar -xz -C "$SRC/ort"; }
  T=$(mktemp -d); cp "$O/lib/libonnxruntime.$OV.dylib" "$T/arm.dylib"; install_name_tool -id @rpath/libonnxruntime.dylib "$T/arm.dylib"
  lipo -thin x86_64 "$SRC/$N/lib/libonnxruntime.dylib" -output "$T/x86.dylib"
  lipo -create "$T/arm.dylib" "$T/x86.dylib" -output "$V/sherpa/lib/libonnxruntime.dylib"; rm -rf "$T"
  codesign -f -s - "$V/sherpa/lib/libonnxruntime.dylib"
fi
echo "vendor ready: $V"
