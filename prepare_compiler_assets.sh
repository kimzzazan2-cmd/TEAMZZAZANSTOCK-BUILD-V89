#!/usr/bin/env bash
set -euo pipefail
# Run at the Android Gradle project root before assembling an APK.
project_root="${1:-.}"
compile_sdk="${2:-36}"
sdk_root="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
if [[ -z "$sdk_root" ]]; then echo '[FAIL] Set ANDROID_HOME or ANDROID_SDK_ROOT' >&2; exit 2; fi
source_jar="$sdk_root/platforms/android-$compile_sdk/android.jar"
if [[ ! -s "$source_jar" ]]; then echo "[FAIL] Android platform jar missing: $source_jar" >&2; exit 2; fi
asset_dir="$project_root/app/src/main/assets/compiler"
mkdir -p "$asset_dir"
cp -- "$source_jar" "$asset_dir/android.jar"
echo "[OK] Bundled compile-only Android stubs: $asset_dir/android.jar"
