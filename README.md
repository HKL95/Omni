<p align="center"><img src="screenshots/AppIcon1024.png" width="140" alt="Omni icon"></p>
<h1 align="center">Omni</h1>
<p align="center">The console-style home for your iPhone and iPad games.<br>Built on <a href="https://github.com/LiveContainer/LiveContainer">LiveContainer</a>, with SideStore included.</p>
<p align="center"><b>1.0.3.8</b> · <a href="docs/USER-GUIDE.md">User guide</a> · <a href="docs/BUILDING.md">Building</a> · <a href="CHANGELOG.md">What's new</a> · <a href="docs/README.md">All documentation</a></p>
<p align="center"><a href="https://buymeacoffee.com/ninnx"><img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" height="48" alt="Buy Me a Coffee"></a></p>

**Omni turns an iPhone or iPad into a game console for the games you sideload.** It runs them without installing each one (it is built on LiveContainer), and adds what a plain app container doesn't have: a console-style home, controllers you can reshape, keyboard and mouse play, mods, and saves that follow you between devices.

## What makes Omni different

These are the things we built that you won't usually find together, and most not at all, in an iPhone app launcher.

<p align="center"><img src="screenshots/highlights.jpg" width="900" alt="Illustration: co-op from a second iPhone, one floating controller, skipping NX2Apple landing screens, keyboard and mouse on iPad, a performance badge and game music"></p>

### 🕹️ A controller you shape, and that plays for you
- Move, resize and reshape every button; give partners such as L1 and R1 one look or two; use your own pictures, even per D-pad arrow.
- **Macro buttons** record what you actually play, sticks included, and repeat it, with the screen dimmed if you like.
- **Floating controller** over several games at once, and a **second iPhone as player two** over Wi-Fi.

<p align="center"><img src="screenshots/controllers.jpg" width="900" alt="Illustration: one controller layout and key set for all games, an optional one per game, used by the floating controller"></p>

### ⌨️ Keyboard and mouse that already know the game
- Known series from 2000 on get a layout for their kind: shooter, souls-like, racing, strategy and more.
- WASD walks, the mouse looks around, **Control** gives you the pointer back. Every key can be changed.

### 🧩 Mods, with a safety check
- Browse GameBanana inside Omni: pictures and description first, a progress bar, and a look at what is inside before anything is added.
- Switch mods and cheat codes on and off, see the room they take, and undo any of them. Made for NX2Apple games; other games can have files swapped.

### 🪟 Several games at once
- Windows you can move, resize and split, a bar to switch between them, and only the game in front is heard.

### 🎮 Your library, your way
- **Fourteen interfaces**, one you build yourself, plus animated themes.
- A **play journal**: status, stars and notes for each game, and the **Journey** view by when you last played.
- **Per Game Settings**: every game's switches in one table.
- Music from each game's own theme as you browse.

### ☁️ One folder for all your devices
- Game saves are shared between iPhone, iPad and Mac; each keeps its own layouts and settings.

## A closer look

<p align="center"><img src="screenshots/interfaces.jpg" width="900" alt="Illustration of several of Omni's interfaces"></p>
<p align="center"><img src="screenshots/features.jpg" width="900" alt="Illustration of game music search, the in-game controller, the iCloud Drive backup folders and the external display"></p>
<p align="center"><img src="screenshots/windows-1-4.jpg" width="900" alt="Illustration of playing in windows"></p>
<p align="center"><sub>Illustrations drawn for this page with made-up games. They are not screenshots, and details differ in the app.</sub></p>

## Also included

| | |
| --- | --- |
| Apps | Add and delete IPAs in Omni, web games, iPhone shortcuts, sources, tweaks, data folders, app lock |
| Performance | JIT, Game Mode (iOS 18), frame generation up to 4× for Metal games, higher memory limit, detailed memory overlay |
| Screen | TV or monitor output at its own shape |
| Keeping it running | SideStore included, or Omni refreshes itself (beta); updates offered in the app |
| Safety net | Save history and full backup to iCloud Drive, storage view |
| Languages | English, Chinese (Simplified and Traditional), Japanese, Korean, Malay, Arabic, German, Spanish, French |
| Price | Free and open source. No Omni account, no ads |

Every feature, step by step, is in the [user guide](docs/USER-GUIDE.md).

Omni was previously called **Strata**. It is a modified version of [huzaifahshahid71-ops/Strata](https://github.com/huzaifahshahid71-ops/Strata) 4.0.

## Install

You need an iPhone or iPad on iOS 15 or later and a way to sign the app, such as SideStore. Some features need a newer iOS: keeping games open needs iOS 16 or later.

1. Open the [latest release](../../releases/latest).
2. Under **Assets**, download **Omni+SideStore.ipa**.
3. Install the IPA with SideStore. When updating by hand, install over the current app and **keep the app extensions**. SideStore asks about them; “Use Main Profile” is LiveContainer’s advice.

Later versions are offered when you open Omni, or from Settings › About › **Check now**. A window shows what is new and who installs it; nothing starts until you tap **Update now**.

> [!IMPORTANT]
> Never delete the old app to update. Deleting it deletes your games and their saves.

For a build newer than the release, see [Building](docs/BUILDING.md).

## Good to know

- Omni isn't an App Store app. With a free Apple ID it has to be refreshed every 7 days, which the included SideStore can do.
- Music from Apple and Deezer is a 30-second preview and needs no account. An Apple Music subscription is optional, and only for playlists on iOS Home.
- iOS sets some limits that Omni can't lift: Game Mode covers all of Omni, not one app in it; iOS may ask before Omni opens another app; and extensions of apps inside Omni, such as widgets and keyboards, can't be used.
- **Apple ID sign-in** error -20970 is fixed in the 1.4 beta, after Apple changed its servers on 25 December.
- Some games need JIT, and iOS decides how much memory each game gets. Omni can request more, not guarantee it.
- iOS may keep the controller's Home button for itself. There is a button combination as a backup.
- You will still see the names Strata and LiveContainer in the source code, the Files app and some settings. They are kept on purpose, because renaming them would lose your existing games and settings. See [Building](docs/BUILDING.md#names-that-stay).

## Credits and licence

Omni stands on the work of [huzaifahshahid71-ops](https://github.com/huzaifahshahid71-ops) (Strata; Cover Flow, Wheel, Theater, on-device pairing and several fixes come from [Strata 5.0](https://github.com/huzaifahshahid71-ops/Strata/releases/tag/v5.0.0)), [LiveContainer](https://github.com/LiveContainer/LiveContainer), [SideStore](https://github.com/SideStore/SideStore), [StikJIT](https://github.com/StikDebug/StikJIT), [LiveExec32](https://github.com/LiveContainer/LiveExec32), [MetalFG](https://github.com/dnullptr/MetalFG) and [StosSign](https://github.com/stossy11/StosSign). Details are in the [third-party notices](THIRD_PARTY_NOTICES.md).

Omni is licensed under the [GNU AGPL v3](LICENSE), like LiveContainer and Strata. Omni is not affiliated with Apple, Deezer, the Internet Archive, Openverse, Sony, Microsoft, Valve or Nintendo.
