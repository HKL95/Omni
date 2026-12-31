# Building Omni

## With GitHub

Every push to the `main` branch that changes the app builds it, which takes about 30 minutes. A newer push cancels an older build. Changes to documentation alone don't start one.

To build without a change, open [the Build Omni workflow](../../../actions/workflows/build.yml), choose **Run workflow** and pick `main`.

A finished build has three downloads:

| File | Contents |
| --- | --- |
| `Omni+SideStore.ipa` | Omni with SideStore. The usual choice |
| `Omni.ipa` | Omni alone |
| `archive.xcarchive.tar` | The Xcode archive, for looking into crashes |

## Releases

When a build finishes and the version in [RELEASE.json](../RELEASE.json) has no release yet, GitHub publishes one as `v<version>` with both IPAs and that version's part of the changelog. To release again, raise the version there, in `StrataVersion` and in the changelog. Versions have four numbers: each release raises the last one (1.0.0.0, 1.0.0.1 … 1.0.0.10 and on). The third number changes only when the owner asks for it. With `"channel": "Beta"` in both, it becomes the pre-release `v<version>-beta`, which only people with **Beta updates** on are offered.

The IPAs are unsigned. SideStore signs them when you install.

## On a Mac

You need Xcode 26 or later.

```sh
git clone --recurse-submodules https://github.com/HKL95/Omni.git
cd Omni
python3 Scripts/fetch-bundled-dependencies.py
xcodebuild archive -archivePath archive -project LiveContainer.xcodeproj -scheme LiveContainer \
  -sdk iphoneos -arch arm64 -configuration Release
```

To package the IPAs the same way GitHub does:

```sh
scheme=LiveContainer archive_path=archive sh .github/build_github.sh
```

This installs `ldid` with Homebrew, uses `wget`, and downloads SideStore. It leaves `LiveContainer.ipa` and `LiveContainer+SideStore.ipa`, which GitHub then renames.

## What the scripts do

- `Scripts/fetch-bundled-dependencies.py` downloads two pinned files from a Strata release and checks them.
- `.github/build_framegen.sh` builds the frame generation library from `FrameGeneration/` and `Vendor/MetalFG/`.
- `.github/stamp_sdk.py` marks Omni's own binaries as built for SDK 27.2, as Strata 4.0 was. iOS uses this to decide how apps get an external display.
- `.github/build_github.sh` packages the IPAs and adds SideStore.

## Where things are

| Folder | Contents |
| --- | --- |
| `LiveContainerSwiftUI/Views` | Omni's interfaces, settings and Game Design |
| `MultitaskSupport` | Showing games in their own process |
| `LiveContainer`, `LiveProcess`, `TweakLoader` | Code that runs inside games |
| `ShareExtension` | The JIT helper |
| `SideStoreSupport` | SideStore and the Shortcuts actions |
| `Vendor` | Other projects' code |
| `Tests` | [Automated checks](../Tests/README.md) |

Changes to the code that runs inside games can break them. Keep it as it is in Strata 4.0 unless a feature can't work any other way. At the moment only `LiveContainer/StrataGuestControls`, which returns to Omni and counts playtime, and the app's name and `omni` link in `LiveContainer/Info.plist` differ.

## Names that stay

The app is called Omni, but these keep their old names so that updating keeps your games, saves and settings:

- the bundle identifier, app groups and URL schemes
- folder names, and saved settings that start with `Strata` or `LiveBoard`
- the Xcode project, scheme and `LiveContainer.app`
- source files and types that start with `Strata`

The version shown in the app is `StrataVersion` in `LiveContainerSwiftUI/Views/StrataSettingsApp.swift`. Keep it in step with [RELEASE.json](../RELEASE.json) and [the changelog](../CHANGELOG.md).
