#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .vendor .models
revision=48f628a84833905ee4a0658ee6d4a5c915ce1997
sourceDir=.vendor/whisper.cpp
if [[ ! -d "$sourceDir/.git" ]]; then
  git clone --depth=1 --branch v1.8.7 https://github.com/ggml-org/whisper.cpp.git "$sourceDir"
fi
[[ "$(git -C "$sourceDir" rev-parse HEAD)" == "$revision" ]] || { echo 'Unexpected whisper.cpp revision'; exit 1; }
cmake -S "$sourceDir" -B .vendor/build -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 \
  -DBUILD_SHARED_LIBS=OFF -DWHISPER_BUILD_EXAMPLES=OFF -DWHISPER_BUILD_TESTS=OFF \
  -DGGML_OPENMP=OFF -DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON -DGGML_NATIVE=OFF \
  -DGGML_BLAS=ON -DGGML_CCACHE=OFF -DCMAKE_INSTALL_PREFIX="$PWD/.vendor/local"
cmake --build .vendor/build --target install --parallel 4
if [[ ! -f .models/base.en.bin ]]; then
  curl -fL --retry 3 https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.en.bin -o .models/base.en.bin.part
  mv .models/base.en.bin.part .models/base.en.bin
fi
echo 'a03779c86df3323075f5e796cb2ce5029f00ec8869eee3fdfb897afe36c6d002  .models/base.en.bin' | shasum -a 256 -c -
if [[ ! -f .models/silero.bin ]]; then
  curl -fL --retry 3 https://huggingface.co/ggml-org/whisper-vad/resolve/main/ggml-silero-v6.2.0.bin -o .models/silero.bin.part
  mv .models/silero.bin.part .models/silero.bin
fi
echo '2aa269b785eeb53a82983a20501ddf7c1d9c48e33ab63a41391ac6c9f7fb6987  .models/silero.bin' | shasum -a 256 -c -
