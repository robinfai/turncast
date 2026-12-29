#!/bin/sh
set -eu
app=build/macos/Build/Products/Release/Turncast.app
/usr/bin/codesign --force --sign - "$app/Contents/Frameworks/App.framework"
/usr/bin/codesign --force --sign - --entitlements macos/Runner/Release.entitlements "$app"
/usr/bin/codesign --verify --strict --deep --verbose=2 "$app"
