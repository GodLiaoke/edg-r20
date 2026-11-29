#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
driver_dir="$root/Tools/Hikari20"
source_dir="$driver_dir/probes"
sdk="$(xcrun --sdk iphoneos --show-sdk-path)"
probe_root="${1:-$root/Build/hikari20-probes}"
mkdir -p "$probe_root"

common=(-target arm64-apple-ios15.0 -isysroot "$sdk" -O2 -c)
"$driver_dir/clang" "${common[@]}" "$source_dir/probe.c" -o "$probe_root/probe-c.o"
"$driver_dir/clang" -x objective-c -fobjc-arc "${common[@]}" "$source_dir/probe.m" -o "$probe_root/probe-objc.o"
"$driver_dir/clang++" -x objective-c++ -std=c++20 -fobjc-arc "${common[@]}" "$source_dir/probe.mm" -o "$probe_root/probe-objcpp.o"

for object in "$probe_root/probe-c.o" "$probe_root/probe-objc.o" "$probe_root/probe-objcpp.o"; do
  if strings "$object" | grep -Fq 'HIKARI20_PROBE_SECRET'; then
    printf 'plaintext remained in %s\n' "$object" >&2
    exit 1
  fi
done

printf 'HIKARI20 PROBES PASS: C/Objective-C/Objective-C++ arm64 iOS; allobf+constenc; plaintext absent\n'
