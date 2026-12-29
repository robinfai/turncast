#!/bin/bash
# Run from the Flutter project root after "flutter pub get".
set -euo pipefail
app="${1:?Expected the path to a built Turncast.app}"
sdk="${DART_SDK:-$(dirname "$(command -v flutter)")/cache/dart-sdk}"
tools="$sdk/bin"
[[ "$(uname -m)" == arm64 && -d "$app/Contents/Frameworks" ]]
out="$app/Contents"
mkdir -p "$out/Helpers" build/helper
"$tools/dartaotruntime" "$tools/snapshots/gen_kernel_aot.dart.snapshot" \
  --aot --platform="$sdk/lib/_internal/vm_platform_product.dill" \
  --packages=.dart_tool/package_config.json -Ddart.vm.product=true \
  -o build/helper/hook.dill bin/hook.dart
"$tools/utils/gen_snapshot" --snapshot_kind=app-aot-macho-dylib \
  --macho="$out/Frameworks/TurncastHook.dylib" --strip build/helper/hook.dill
install -m 755 "$tools/dartaotruntime" "$out/Helpers/turncast-runtime"
install -m 644 "$sdk/LICENSE" "$out/Resources/Dart-LICENSE.txt"
xcrun clang -arch arm64 -mmacosx-version-min=14.0 -Os -Wall -Wextra -Werror \
  tool/hook_launcher.c -o "$out/Helpers/turncast-hook"
