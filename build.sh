#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p .build/cache Ada.app/Contents/MacOS
cmake -S Vendor/MediaRemoteAdapter -B .build/remote -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0
cmake --build .build/remote --target MediaRemoteAdapter --parallel 4
mkdir -p Ada.app/Contents/{Resources,Frameworks}
# Build all macOS icon sizes from the same PNG used in the README.
mkdir -p .build/Ada.iconset
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" Assets/Ada.png --out ".build/Ada.iconset/icon_${size}x${size}.png" >/dev/null
    sips -z "$((size * 2))" "$((size * 2))" Assets/Ada.png --out ".build/Ada.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns .build/Ada.iconset -o Ada.app/Contents/Resources/Ada.icns
ditto .build/remote/MediaRemoteAdapter.framework Ada.app/Contents/Frameworks/MediaRemoteAdapter.framework
cp Vendor/MediaRemoteAdapter/bin/mediaremote-adapter.pl Ada.app/Contents/Resources/
cp Vendor/MediaRemoteAdapter/LICENSE Ada.app/Contents/Resources/MediaRemoteAdapter-LICENSE
export SWIFT_MODULECACHE_PATH="$PWD/.build/cache"
swiftc -module-cache-path .build/cache -swift-version 6 -O -target arm64-apple-macos14.0 -parse-as-library Sources/*.swift -o .build/Ada
cp Info.plist Ada.app/Contents/
mv .build/Ada Ada.app/Contents/MacOS/Ada
identity="-"
if [[ -f .build/signing-identity ]]; then
    identity="$(cat .build/signing-identity)"
fi
identity="${ADA_SIGN_IDENTITY:-$identity}"
swiftc -module-cache-path .build/cache -swift-version 6 -O Sources/Approval.swift Sources/ApprovalChannel.swift Hooks/Notify.swift -o .build/AdaNotify
if [[ "$identity" != "-" ]]; then
    codesign --force --sign "$identity" --identifier az.panah.AdaNotify .build/AdaNotify
    codesign --force --sign "$identity" Ada.app/Contents/Frameworks/MediaRemoteAdapter.framework
fi
codesign --force --sign "$identity" Ada.app
codesign --verify --strict Ada.app
swiftc -module-cache-path .build/cache -swift-version 6 Sources/Model.swift Tests/Checks.swift -o .build/checks
.build/checks
swiftc -module-cache-path .build/cache -swift-version 6 Sources/VideoID.swift Tests/VideoIDChecks.swift -o .build/idchecks
.build/idchecks
swiftc -module-cache-path .build/cache -swift-version 6 Sources/Model.swift Sources/ClipStore.swift Sources/Approval.swift Tests/HistoryChecks.swift -o .build/historychecks
.build/historychecks
swiftc -module-cache-path .build/cache -swift-version 6 Sources/Approval.swift Tests/ApprovalChecks.swift -o .build/approvalchecks
.build/approvalchecks
