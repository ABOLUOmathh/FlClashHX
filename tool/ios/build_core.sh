#!/usr/bin/env bash
# Builds libconcord_ios.a for iPhone and wraps it with ios/Shared/concord_ios.h as
# <output-dir>/ConcordIos.xcframework, which the app and the tunnel extension both link.
set -euo pipefail

if [ $# -ne 1 ]; then
  echo "usage: $0 <output-dir>" >&2
  exit 2
fi

root=$(cd "$(dirname "$0")/../.." && pwd)
mkdir -p "$1"
out=$(cd "$1" && pwd)
target=aarch64-apple-ios
deployment=16.0

workflow="$root/.github/workflows/build.yaml"
ca_bundle=$(sed -n 's/^ *CA_BUNDLE: *//p' "$workflow")
ca_sha256=$(sed -n 's/^ *CA_BUNDLE_SHA256: *//p' "$workflow")
if [ -z "$ca_bundle" ] || [ -z "$ca_sha256" ]; then
  echo "CA_BUNDLE or CA_BUNDLE_SHA256 is missing from $workflow" >&2
  exit 1
fi

bundle="$root/concord/assets/ca-certificates.crt"
if ! echo "$ca_sha256  $bundle" | shasum -a 256 -c - >/dev/null 2>&1; then
  curl -fsSL --retry 3 -o "$bundle" "https://curl.se/ca/$ca_bundle"
  echo "$ca_sha256  $bundle" | shasum -a 256 -c -
fi
count=$(grep -c 'BEGIN CERTIFICATE' "$bundle" || true)
if [ "$count" -lt 100 ]; then
  echo "$bundle holds $count certificates, fewer than 100" >&2
  exit 1
fi

# With Go on PATH the tsnet build script would try to link a Tailscale library built for the host.
PATH=$(echo "$PATH" | tr ':' '\n' | grep -vi '/go' | paste -sd: -)
export PATH
export IPHONEOS_DEPLOYMENT_TARGET=$deployment
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
export BINDGEN_EXTRA_CLANG_ARGS_aarch64_apple_ios="--target=arm64-apple-ios$deployment -isysroot $sdk"

(cd "$root/concord" && cargo build --release --locked --target "$target" -p concord-ios --features script)
library="$root/concord/target/$target/release/libconcord_ios.a"

headers=$(mktemp -d)
trap 'rm -rf "$headers"' EXIT
cp "$root/ios/Shared/concord_ios.h" "$headers/"

rm -rf "$out/ConcordIos.xcframework"
xcodebuild -create-xcframework -library "$library" -headers "$headers" \
  -output "$out/ConcordIos.xcframework"
ls -lh "$library"
