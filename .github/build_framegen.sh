#!/bin/sh
# Builds the frame generation library into the app. Usage: build_framegen.sh LiveContainer.app
set -e
xcrun -sdk iphoneos clang++ -dynamiclib -arch arm64 -miphoneos-version-min=15.0 -std=c++17 -fobjc-arc -O3 -fvisibility=hidden \
  -Wno-deprecated-declarations -Wno-unguarded-availability-new -install_name @rpath/StrataFrameGen.dylib \
  -framework Foundation -framework UIKit -framework Metal -framework QuartzCore -framework CoreGraphics \
  FrameGeneration/StrataFrameGen.mm Vendor/MetalFG/Source/MetalFGWarper.mm Vendor/MetalFG/Source/TouchTracker.mm \
  -o "$1/Frameworks/StrataFrameGen.dylib"
nm -gU "$1/Frameworks/StrataFrameGen.dylib" | grep -q _StrataFrameGenStart
mkdir -p "$1/ThirdPartyLicenses"
cp Vendor/MetalFG/LICENSE "$1/ThirdPartyLicenses/MetalFG.txt"
echo "[framegen] built $(stat -f %z "$1/Frameworks/StrataFrameGen.dylib") bytes"
