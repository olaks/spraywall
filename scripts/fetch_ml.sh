#!/usr/bin/env bash
set -euo pipefail

# Download what the hold model needs into the build, checking each file's
# SHA-256 (ADR 0003). Not committed: ~45 MB of model and ~25 MB of runtime.
#
#   flutter_app/assets/ml/  MobileSAM's encoder and decoder (bundled assets)
#   .cache/ml/              ONNX Runtime for the Linux build, from
#                           Microsoft's NuGet package, repacked the way the
#                           flutter_onnxruntime plugin's CMake expects
#   flutter_app/web/ort/    onnxruntime-web for the browser (its CPU,
#                           WebAssembly build), served next to the app
#
# Safe to run again: a file already there with the right hash is kept.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ASSETS="$ROOT/flutter_app/assets/ml"
CACHE="$ROOT/.cache/ml"
mkdir -p "$ASSETS" "$CACHE"

# fetch URL FILE SHA256
fetch() {
  local url=$1 file=$2 sha=$3
  if [[ -f "$file" ]] && echo "$sha  $file" | sha256sum -c --status; then
    return
  fi
  echo "Downloading $(basename "$file")..."
  curl -fsSL --retry 3 -o "$file.part" "$url"
  if ! echo "$sha  $file.part" | sha256sum -c --status; then
    echo "SHA-256 mismatch for $url" >&2
    rm -f "$file.part"
    exit 1
  fi
  mv "$file.part" "$file"
}

# MobileSAM (Apache-2.0), ONNX export by Acly (MIT), at a fixed revision.
HF="https://huggingface.co/Acly/MobileSAM/resolve/0d3b403339b4674a82493d5e97964dd78089ddc8"
fetch "$HF/mobile_sam_image_encoder.onnx" "$ASSETS/mobile_sam_encoder.onnx" \
  580f5fb648ea1062c0aabc26217aed56921985f03f0cbbd852bba81d760cc749
fetch "$HF/sam_mask_decoder_multi.onnx" "$ASSETS/mobile_sam_decoder.onnx" \
  8976b90a87ba50a6a72217a5ff994f7d25ce16f2229fcc1ed259e1294c622ffe

# ONNX Runtime for Linux x64, the version flutter_onnxruntime builds
# against. Microsoft's GitHub release archives 404; the same binaries are in
# its NuGet package. Repacked reproducibly, so linux/CMakeLists.txt can pin
# the archive's hash too.
ORT=1.28.0
NUPKG="$CACHE/microsoft.ml.onnxruntime.$ORT.nupkg"
fetch "https://api.nuget.org/v3-flatcontainer/microsoft.ml.onnxruntime/$ORT/microsoft.ml.onnxruntime.$ORT.nupkg" \
  "$NUPKG" 769d1d3ea8ab6cd69f737c9dd4d4462aa4ad0ccfa106eaf506efc40d7bead5db
TGZ="$CACHE/onnxruntime-linux-x64-$ORT.tgz"
if [[ ! -f "$TGZ" ]]; then
  echo "Repacking ONNX Runtime $ORT for Linux..."
  STAGE="$(mktemp -d)"
  trap 'rm -rf "$STAGE"' EXIT
  DIR="$STAGE/onnxruntime-linux-x64-$ORT"
  mkdir -p "$DIR/lib" "$DIR/include"
  unzip -q -j "$NUPKG" 'runtimes/linux-x64/native/*' -d "$DIR/lib"
  unzip -q -j "$NUPKG" 'build/native/include/*' -d "$DIR/include"
  # The library's SONAME is libonnxruntime.so.1: the real file goes by that
  # name, as in Microsoft's own archives, with the plain name a link to it.
  mv "$DIR/lib/libonnxruntime.so" "$DIR/lib/libonnxruntime.so.1"
  ln -s libonnxruntime.so.1 "$DIR/lib/libonnxruntime.so"
  tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner \
    -C "$STAGE" -cf - "onnxruntime-linux-x64-$ORT" | gzip -n > "$TGZ"
fi

# onnxruntime-web, which the plugin's web side calls as the global `ort`.
# Versioned apart from the native runtime (npm has no 1.28.0); any version
# runs the same model files. Self-hosted: the app talks to no other server,
# and the page's cross-origin isolation (coi-serviceworker.js) would refuse
# a CDN's scripts anyway unless it sent the right headers.
ORT_WEB=1.31.1
ORT_WEB_TGZ="$CACHE/onnxruntime-web-$ORT_WEB.tgz"
fetch "https://registry.npmjs.org/onnxruntime-web/-/onnxruntime-web-$ORT_WEB.tgz" \
  "$ORT_WEB_TGZ" bdccdb9fbb9ab537247c0c734e9b1d2b1b338b4f2a09faa58f0dc1cfa27c312c
WEB_ORT="$ROOT/flutter_app/web/ort"
mkdir -p "$WEB_ORT"
for f in ort.wasm.min.js ort-wasm-simd-threaded.mjs ort-wasm-simd-threaded.wasm; do
  tar -xzf "$ORT_WEB_TGZ" -O "package/dist/$f" > "$WEB_ORT/$f"
done

echo "ML files ready."
