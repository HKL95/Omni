# Third-party notices

- Strata: https://github.com/huzaifahshahid71-ops/Strata — version 4.0 (3221d76). Omni is a modified version of it. "Strata" in the notes below is that project.
- LiveContainer: https://github.com/LiveContainer/LiveContainer — AGPL-3.0; source base bdc07ed9d0fce19f79db78a4a1015d67d4312597. The upstream license is retained; the source base is identified above.
- SideStore: https://github.com/SideStore/SideStore — see its upstream license and source. The combined release preserves the original bundled SideStore executable and extensions.
- StikJIT: https://github.com/StikDebug/StikJIT — MPL-2.0; vendored from 32287268fa5824f9edce4cb359f5833ce0cf7b00. License and integration documentation are in Vendor/StikJIT. Modified Swift sources are in ShareExtension/StikJIT.
- idevice: the FFI static library and headers are distributed by the pinned StikJIT upstream; source project https://github.com/jkcoxson/idevice. Retain its upstream license and dependency notices when rebuilding or redistributing.
- LiveExec32: https://github.com/LiveContainer/LiveExec32 — Apache-2.0; c94c040018bab39aaceee71786c5b452f3e9f5b6. Bundled IPA provenance and license are under Resources/BundledRuntime. Corresponding source archive accompanies the release.
- fishhook, litehook and OpenSSL: retained Git submodules; their own licenses apply.
- Console navigation audio is synthesized locally; no PlayStation or Steam sound recordings are included.
- Fonts for the home name (Anton, Limelight, Monoton, Cinzel Decorative, Abril Fatface, Alex Brush, Pacifico, Sedgwick Ave Display, UnifrakturCook, Audiowide, Bebas Neue): https://github.com/google/fonts — SIL Open Font License 1.1, unmodified. Copyright lines and licence are in LiveContainerSwiftUI/Fonts/Fonts-OFL.txt and inside the app.
- Omni icon: artwork provided by the project owner. Apple Music artwork remains copyright Apple Inc.

No claim of endorsement or ownership of upstream trademarks is made. See each component's source for its complete dependency notices.

StosSign (https://github.com/stossy11/StosSign), f8075577623707bd7899a884f31f2c4674af18d4, supplies Apple authentication/capability APIs. Vendor/StosSign/UPSTREAM.txt describes local privacy/cancellation patches. The Strata maintainer confirmed on 2026-10-29 that developer permission for redistribution had been obtained. Upstream has no standalone license file at this commit; no general upstream license or blanket reuse grant is asserted here. Original authorship notices are retained. Dependency licenses are collected under Vendor/DependencyNotices and versions in Xcode Package.resolved. GetMoreRam was inspected as a reference; its app code was not copied.


## MetalFG (guest frame generation)

Upstream: https://github.com/dnullptr/MetalFG
Pinned revision: c6e5f49cb4eb1a466eca1c66e3bf200ebbdab9e9, with parts of v3.0.0 (see UPSTREAM.txt). MIT license, retained at Vendor/MetalFG/LICENSE. Strata adapts the warper and touch tracker; it does not load upstream jailbreak injection, synchronizer or UI. Port changes are documented in Vendor/MetalFG/UPSTREAM.txt and FrameGeneration/.

## Strata 5.0

Adapted from https://github.com/huzaifahshahid71-ops/Strata (5.0, by huzaifahshahid71-ops, AGPL-3.0, the same licence as Omni): the Cover Flow, Wheel and Theater interfaces (in StrataGalleryInterfaces.swift), on-device pairing (StrataPairingHost, StrataPairing.swift), the Recently deleted cleanup (StrataTrash.swift), finding external data folders again, per-copy Home Screen arrangement, the iOS 27 launch fix, and leaving media apps' audio sessions alone.

## ryC0

Strata 4.0's app switcher was adapted from ryC0 (https://github.com/Sami-Wali/ryC0, AGPL-3.0). Omni 1.0 replaced the switcher, so none of that code remains, only its earlier versions in this repository's history.

## WireGuard

Omni can be the other end of a tunnel in the WireGuard app on the same iPhone. LiveContainerSwiftUI/Views/StrataWireGuard.swift was written from the protocol's description (https://www.wireguard.com/protocol/); no WireGuard code is included. The key pair is the public one of em_proxy and SideStore (https://github.com/jkcoxson/em_proxy), so the tunnel is not a secret and only reaches the iPhone itself. WireGuard is a registered trademark of Jason A. Donenfeld.

## Strata 5

Omni's own refresh (Apple sign-in, new profiles, signing and installing: `StrataAppleAccount.swift`, `StrataNativeRefresh.swift`, `StrataPreparedRefresh.swift`, `StrataOnDeviceAnisette.swift`, `StrataAnisetteSettings.swift`, `StrataSelfRefresh.m/.h`, the SteamGridDB client in `StrataSteamGridDB.swift`, the certificate helpers in `LCUtils.m` and `ZSign/zsign.mm`, and changes under `Vendor/StosSign`) is taken from Strata 5.0.3, https://github.com/huzaifahshahid71-ops/Strata, licensed under the GNU Affero General Public License v3.0, the same licence as Omni.

`Vendor/AppleDevice` comes with it: apple-auth (MIT, `LICENSE-apple-auth.txt`) and parts of Mbed TLS 3.6.2 (Apache-2.0 or GPL-2.0-or-later, `LICENSE-mbedtls.txt`).

## LiveContainer fixes in 1.0.2.1

Upstream LiveContainer commits af722e7, 96cde7e, 5c4900e, 213be7e, 8db9124, 861446e and part of 89cc569 (AGPL-3.0, https://github.com/LiveContainer/LiveContainer).
