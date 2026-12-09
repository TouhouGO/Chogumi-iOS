#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
GO_DIR="$REPO_ROOT/Packages/ChogumiNetRoute/go"
HEADER_SRC="$GO_DIR/include/chogumi_ech.h"
OUT_XCFRAMEWORK="$REPO_ROOT/Packages/ChogumiNetRoute/Frameworks/ChogumiECHCore.xcframework"

MIN_IOS_VERSION="${CHOGUMI_MIN_IOS_VERSION:-26.0}"
MIN_MACOS_VERSION="${CHOGUMI_MIN_MACOS_VERSION:-26.0}"

if [[ ! -f "$HEADER_SRC" ]]; then
  echo "error: missing public C header at $HEADER_SRC" >&2
  exit 1
fi

STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/chogumi-ech-xcfw.XXXXXX")"
trap 'rm -rf "$STAGE_DIR"' EXIT

HEADERS_DIR="$STAGE_DIR/headers"
mkdir -p "$HEADERS_DIR"
cp "$HEADER_SRC" "$HEADERS_DIR/chogumi_ech.h"
cat > "$HEADERS_DIR/module.modulemap" <<'EOF'
module ChogumiECHCore {
    header "chogumi_ech.h"
    export *
}
EOF

build_slice() {
  local label="$1"
  local goos="$2"
  local goarch="$3"
  local sdk="$4"
  local target="$5"
  local out_a="$6"

  local sdk_path
  sdk_path="$(xcrun --sdk "$sdk" --show-sdk-path)"
  local cc_path
  cc_path="$(xcrun --sdk "$sdk" --find clang)"
  local cflags="-isysroot ${sdk_path} -target ${target}"

  mkdir -p "$(dirname "$out_a")"
  echo "==> Building ${label} (${goos}/${goarch}, ${sdk}, ${target})"
  (
    cd "$GO_DIR"
    CGO_ENABLED=1 \
    GOOS="$goos" \
    GOARCH="$goarch" \
    CC="$cc_path" \
    CGO_CFLAGS="$cflags" \
    CGO_LDFLAGS="$cflags" \
    go build \
      -buildmode=c-archive \
      -trimpath \
      -ldflags="-s -w" \
      -o "$out_a" \
      ./cabi
  )
  # Remove the cgo-generated header so it can never leak into the XCFramework.
  rm -f "${out_a%.a}.h"
}

IOS_ARM64_A="$STAGE_DIR/ios-arm64/libChogumiECHCore.a"
SIM_ARM64_A="$STAGE_DIR/ios-sim-arm64/libChogumiECHCore.a"
SIM_X86_64_A="$STAGE_DIR/ios-sim-x86_64/libChogumiECHCore.a"
SIM_FINAL_A="$STAGE_DIR/ios-simulator/libChogumiECHCore.a"
MACOS_ARM64_A="$STAGE_DIR/macos-arm64/libChogumiECHCore.a"

build_slice "ios-arm64" "ios" "arm64" "iphoneos" "arm64-apple-ios${MIN_IOS_VERSION}" "$IOS_ARM64_A"
build_slice "ios-arm64-simulator" "ios" "arm64" "iphonesimulator" "arm64-apple-ios${MIN_IOS_VERSION}-simulator" "$SIM_ARM64_A"

# Build x86_64 simulator slice if supported and lipo into universal simulator slice.
mkdir -p "$(dirname "$SIM_FINAL_A")"
if build_slice "ios-x86_64-simulator" "ios" "amd64" "iphonesimulator" "x86_64-apple-ios${MIN_IOS_VERSION}-simulator" "$SIM_X86_64_A"; then
  echo "==> Creating universal iOS Simulator archive (arm64 + x86_64)"
  lipo -create "$SIM_ARM64_A" "$SIM_X86_64_A" -output "$SIM_FINAL_A"
else
  echo "==> x86_64 simulator build unavailable; falling back to arm64-only simulator slice"
  cp "$SIM_ARM64_A" "$SIM_FINAL_A"
fi

build_slice "macos-arm64" "darwin" "arm64" "macosx" "arm64-apple-macos${MIN_MACOS_VERSION}" "$MACOS_ARM64_A"

echo "==> Packaging ChogumiECHCore.xcframework"
rm -rf "$OUT_XCFRAMEWORK"
mkdir -p "$(dirname "$OUT_XCFRAMEWORK")"

xcodebuild -create-xcframework \
  -library "$IOS_ARM64_A" -headers "$HEADERS_DIR" \
  -library "$SIM_FINAL_A" -headers "$HEADERS_DIR" \
  -library "$MACOS_ARM64_A" -headers "$HEADERS_DIR" \
  -output "$OUT_XCFRAMEWORK"

echo "==> Verifying XCFramework slices"
find "$OUT_XCFRAMEWORK" -maxdepth 4 | sort
for a in "$OUT_XCFRAMEWORK"/*/libChogumiECHCore.a; do
  echo "--- $a ---"
  lipo -info "$a"
  file "$a"
done

RAW_BYTES="$(stat -f%z "$OUT_XCFRAMEWORK/ios-arm64/libChogumiECHCore.a")"
GZIP_BYTES="$(gzip -c "$OUT_XCFRAMEWORK/ios-arm64/libChogumiECHCore.a" | wc -c | tr -d ' ')"
echo "==> ios-arm64 size: raw=${RAW_BYTES} bytes, gzip=${GZIP_BYTES} bytes"
echo "==> Done: $OUT_XCFRAMEWORK"
