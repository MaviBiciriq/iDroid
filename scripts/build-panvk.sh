#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Fetch the pinned Android/Bionic PanVK ICD release for Mali devices.
# This is a prebuilt release asset, not a source build. Its exact release and
# SHA-256 are fixed here so CI never silently follows a moving "latest" tag.
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/build/gpu/panvk"
RELEASE="panvk-kbase-v26.3.1"
ASSET="libvulkan_panfrost-android-aarch64.so"
URL="https://github.com/zenithblue-oss/panvk-kbase-android/releases/download/$RELEASE/$ASSET"
SHA256="62c2b3f98ca987d5ab50b6f01e2d2c1c5b3ee995fe93666aa5da9415f65c3348"
mkdir -p "$OUT"
TMP="$OUT/$ASSET.download"
trap 'rm -f "$TMP"' EXIT
curl --fail --location --retry 3 --retry-delay 2 "$URL" -o "$TMP"
ACTUAL="$(shasum -a 256 "$TMP" | awk '{print $1}')"
[ "$ACTUAL" = "$SHA256" ] || {
    echo "PanVK checksum mismatch: expected $SHA256, got $ACTUAL" >&2
    exit 1
}
NDK="${ANDROID_NDK:-$HOME/dev/env/android-sdk/ndk/29.0.14206865}"
NDK_BIN="$(echo "$NDK"/toolchains/llvm/prebuilt/*/bin)"
NM="$NDK_BIN/llvm-nm"
"$NM" -D "$TMP" | grep -q 'vk_icdGetInstanceProcAddr
"$NDK_BIN/llvm-readelf" -h "$TMP" | grep -q 'AArch64' || {
    echo "PanVK binary is not AArch64" >&2; exit 1;
}
if "$NDK_BIN/llvm-readelf" -d "$TMP" | grep -q 'libc.so.6'; then
    echo "PanVK binary is glibc, not Android/Bionic" >&2
    exit 1
fi
install -m 0644 "$TMP" "$OUT/libvulkan_panfrost.so"
echo "PanVK $RELEASE staged at $OUT/libvulkan_panfrost.so"
 || {
    echo "PanVK ICD entry point missing" >&2; exit 1;
}
"$NM" -D "$TMP" | grep -q 'vk_icdNegotiateLoaderICDInterfaceVersion
"$NDK_BIN/llvm-readelf" -h "$TMP" | grep -q 'AArch64' || {
    echo "PanVK binary is not AArch64" >&2; exit 1;
}
if "$NDK_BIN/llvm-readelf" -d "$TMP" | grep -q 'libc.so.6'; then
    echo "PanVK binary is glibc, not Android/Bionic" >&2
    exit 1
fi
install -m 0644 "$TMP" "$OUT/libvulkan_panfrost.so"
echo "PanVK $RELEASE staged at $OUT/libvulkan_panfrost.so"
 || {
    echo "PanVK loader negotiation entry point missing" >&2; exit 1;
}
"$NDK_BIN/llvm-readelf" -h "$TMP" | grep -q 'AArch64' || {
    echo "PanVK binary is not AArch64" >&2; exit 1;
}
if "$NDK_BIN/llvm-readelf" -d "$TMP" | grep -q 'libc.so.6'; then
    echo "PanVK binary is glibc, not Android/Bionic" >&2
    exit 1
fi
install -m 0644 "$TMP" "$OUT/libvulkan_panfrost.so"
echo "PanVK $RELEASE staged at $OUT/libvulkan_panfrost.so"
