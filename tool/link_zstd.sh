#!/bin/sh
set -eu
prefix="/opt/homebrew/opt/zstd"
if [ ! -f "$prefix/lib/libzstd.1.dylib" ]; then prefix="/usr/local/opt/zstd"; fi
if [ -f "$prefix/lib/libzstd.1.dylib" ]; then
  framework="$TARGET_BUILD_DIR/$FRAMEWORKS_FOLDER_PATH"
  resources="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"
  mkdir -p "$framework" "$resources"
  /usr/bin/install -m 755 "$prefix/lib/libzstd.1.dylib" "$framework/libzstd.1.dylib"
  cp "$prefix/LICENSE" "$resources/Zstd-LICENSE.txt"
  /usr/bin/codesign --force --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" "$framework/libzstd.1.dylib"
fi
