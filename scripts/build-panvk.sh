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
if [ "$ACTUAL" != "$SHA256" ]; then
    echo "PanVK checksum mismatch: expected $SHA256, got $ACTUAL" >&2
    exit 1
fi

NDK="${ANDROID_NDK:-$HOME/dev/env/android-sdk/ndk/29.0.14206865}"
NDK_BIN="$(echo "$NDK"/toolchains/llvm/prebuilt/*/bin)"
NM="$NDK_BIN/llvm-nm"
READELF="$NDK_BIN/llvm-readelf"

if ! "$NM" -D "$TMP" | grep -Fq "vk_icdGetInstanceProcAddr"; then
    echo "PanVK ICD entry point missing" >&2
    exit 1
fi
if ! "$NM" -D "$TMP" | grep -Fq "vk_icdNegotiateLoaderICDInterfaceVersion"; then
    echo "PanVK loader negotiation entry point missing" >&2
    exit 1
fi
if ! "$NM" -D "$TMP" | grep -Fq "vk_icdGetPhysicalDeviceProcAddr"; then
    echo "PanVK physical-device dispatch entry point missing" >&2
    exit 1
fi
if ! "$READELF" -h "$TMP" | grep -Fq "AArch64"; then
    echo "PanVK binary is not AArch64" >&2
    exit 1
fi
if "$READELF" -d "$TMP" | grep -Fq "libc.so.6"; then
    echo "PanVK binary is glibc, not Android/Bionic" >&2
    exit 1
fi

install -m 0644 "$TMP" "$OUT/libvulkan_panfrost.so"
echo "PanVK $RELEASE staged at $OUT/libvulkan_panfrost.so"
