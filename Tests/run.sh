#!/bin/sh
# Builds and runs every check on a Mac with Xcode. Usage: sh Tests/run.sh
cd "$(dirname "$0")/.." || exit 1
out=$(mktemp -d); running=0
trap 'rm -rf "$out"' EXIT
V=LiveContainerSwiftUI/Views

run() { # name, then the command that builds it to "$out/name"
  name=$1; shift
  if "$@" -o "$out/$name" >"$out/$name.log" 2>&1 && "$out/$name" >>"$out/$name.log" 2>&1
  then echo "PASS  $name"
  else touch "$out/failed"; printf 'FAIL  %s\n%s\n' "$name" "$(tail -20 "$out/$name.log")"
  fi
}
check() { # up to four at a time
  run "$@" &
  running=$((running + 1))
  if [ $running -eq 4 ]; then wait; running=0; fi
}

check quick-settings   swiftc $V/StrataQuickLayout.swift Tests/quick-settings-tests/main.swift
check home-widgets     swiftc $V/LiveBoardHomeLayout.swift Tests/home-widget-tests/main.swift
check launcher         swiftc $V/StrataLauncherSort.swift $V/StrataTrackScore.swift $V/StrataLaunchLink.swift Tests/launcher-tests/main.swift
check folder-merge     swiftc $V/LiveBoardHomeLayout.swift Tests/folder-merge-tests/main.swift
check playtime         swiftc $V/StrataPlaytimeLog.swift $V/StrataPlayMessage.swift Tests/playtime-tests/main.swift
check saves            swiftc $V/StrataSaveStore.swift Tests/save-tests/main.swift
check music            swiftc $V/StrataGameArchive.swift $V/StrataMusicMatch.swift $V/StrataMusicSources.swift $V/StrataTrackScore.swift $V/StrataMusicHighlight.swift Tests/music-tests/main.swift
check backup           swiftc $V/LiveBoardArtworkFiles.swift $V/StrataSaveStore.swift $V/StrataBackupStore.swift Tests/backup-tests/main.swift
check pad              swiftc $V/StrataPadLayout.swift $V/StrataPadPackage.swift Tests/pad-tests/main.swift
check pad-link         swiftc $V/StrataPadLinkWire.swift Tests/pad-link-tests/main.swift
check pad-fit          clang -I LiveContainer Tests/pad-fit-tests/main.c
check shared-pad       clang -I LiveContainer Tests/shared-pad-tests/main.c
check own              swiftc $V/StrataOwnInterface.swift Tests/own-tests/main.swift
check tunnel           swiftc $V/StrataTunnel.swift Tests/tunnel-tests/main.swift
check wireguard        swiftc $V/StrataWireGuard.swift Tests/wireguard-tests/main.swift
check interface-order  swiftc $V/StrataInterfaceOrder.swift Tests/interface-order-tests/main.swift
check release          swiftc $V/StrataRelease.swift Tests/release-tests/main.swift
check storage          swiftc LiveContainerSwiftUI/Models/StrataGameStorage.swift LiveContainerSwiftUI/Models/StrataStorageIndex.swift $V/StrataSaveStore.swift Tests/storage-tests/main.swift
check layout           swiftc $V/LiveBoardConsoleLayout.swift Tests/layout-tests/main.swift
check tools-layout     swiftc $V/StrataToolsLayout.swift Tests/tools-layout-tests/main.swift
check crop             swiftc $V/StrataCrop.swift Tests/crop-tests/main.swift
check artwork-files    swiftc $V/LiveBoardArtworkFiles.swift Tests/artwork-files-tests/main.swift
check controls-request swiftc $V/StrataControlsRequest.swift Tests/controls-request-tests/main.swift
check controller       swiftc -parse-as-library $V/LiveBoardControllerInput.swift Tests/controller-tests/Check.swift
check refresh-policy   swiftc $V/StrataRefreshPolicy.swift Tests/refresh-policy-tests/main.swift
check automation       swiftc SideStoreSupport/StrataAutomationPolicy.swift Tests/automation-policy-tests/main.swift
check memory-policy    swiftc $V/StrataMemoryRequestPolicy.swift Tests/memory-policy-tests/main.swift
check runtime          swiftc $V/StrataRuntimeSelection.swift Tests/runtime-tests/main.swift
check runtime-path     clang -fobjc-arc -framework Foundation -I LiveContainer Tests/runtime-tests/path-main.m
check pairing          swiftc $V/StrataPairingRecord.swift Tests/jit-tests/main.swift
check jit-handoff      swiftc $V/StrataJITHandoff.swift Tests/jit-handoff-tests/main.swift
check jit-policy       swiftc $V/StrataJITScriptPolicy.swift Tests/jit-script-policy-tests/main.swift
check jit-script       swiftc -framework JavaScriptCore ShareExtension/StrataJITScriptSafety.swift Tests/jit-script-tests/main.swift
check guest-gate       clang -fobjc-arc -fblocks -framework Foundation -I LiveProcess -I MultitaskSupport LiveProcess/StrataJITGuestGate.m Tests/guest-gate-tests/main.m
check process-memory   clang -fobjc-arc -framework Foundation -framework Security -include Tests/process-memory-tests/mac-shim.h LiveContainer/StrataProcessMemory.m Tests/process-memory-tests/main.m
check ago              swiftc $V/StrataAgo.swift Tests/ago-tests/main.swift
check play-places      swiftc $V/StrataPlayPlaces.swift Tests/play-places-tests/main.swift
check name-layout      swiftc $V/StrataNameLayout.swift Tests/name-layout-tests/main.swift
check name-field       swiftc $V/StrataNameField.swift Tests/name-field-tests/main.swift
check launch-path      swiftc $V/StrataLaunchPath.swift Tests/launch-path-tests/main.swift
check framegen         clang++ -std=c++17 -fobjc-arc -Wno-deprecated-declarations -I Tests/framegen-tests/stub -framework Foundation -framework Metal -framework QuartzCore -framework CoreGraphics Vendor/MetalFG/Source/MetalFGWarper.mm Tests/framegen-tests/main.mm
check turn             swiftc $V/StrataTurn.swift Tests/turn-tests/main.swift
check language         swiftc $V/StrataLanguage.swift Tests/language-tests/main.swift
check phone-apps       swiftc LiveContainerSwiftUI/Models/StrataPhoneAppPolicy.swift Tests/phone-app-tests/main.swift
check name-ink         swiftc $V/StrataInkShader.swift Tests/name-ink-tests/main.swift
check nx-landing       swiftc $V/StrataNXLandingLogic.swift Tests/nx-landing-tests/main.swift
check mods             swiftc $V/StrataModLogic.swift $V/StrataModScan.swift Tests/mod-tests/main.swift
check mod-web          swiftc $V/StrataModLogic.swift $V/StrataModWebLogic.swift $V/StrataModSources.swift Tests/mod-web-tests/main.swift
check gyro             swiftc $V/StrataGyro.swift Tests/gyro-tests/main.swift
check save-share       swiftc $V/StrataSaveStore.swift $V/StrataSaveShare.swift Tests/save-share-tests/main.swift
check keyboard-map     swiftc $V/StrataKeyboardMap.swift Tests/keyboard-map-tests/main.swift
check controller-order swiftc $V/StrataControllerOrder.swift Tests/controller-order-tests/main.swift
wait
[ ! -e "$out/failed" ]
