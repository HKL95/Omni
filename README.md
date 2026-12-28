<p align="center"><img src="screenshots/AppIcon1024.png" width="140" alt="Omni icon"></p>
<h1 align="center">Omni</h1>
<p align="center">A launcher for your iPhone games, with six interfaces, controller support and TV output.<br>Built on <a href="https://github.com/LiveContainer/LiveContainer">LiveContainer</a>, with SideStore included.</p>
<p align="center"><b>1.1 (r06)</b> · <a href="docs/USER-GUIDE.md">User guide</a> · <a href="docs/BUILDING.md">Building</a> · <a href="CHANGELOG.md">What's new</a> · <a href="docs/README.md">All documentation</a></p>

Omni was previously called **Strata**. It is a modified version of [huzaifahshahid71-ops/Strata](https://github.com/huzaifahshahid71-ops/Strata) 4.0.

## What it does

- **Six interfaces:** iOS Home, Cinematic, Big Picture, Switchboard, Shelf and Arcade. You can use one in portrait and another in landscape.
- **One design per game:** its icon, backgrounds, covers, music and links are set once in Game Design and used everywhere. Pictures can be GIFs or videos, and you can search for them online.
- **Your look:** live backgrounds, 3D icon styles, a home name that appears in the background, widgets and folders.
- **Game music:** select a game and its theme plays from the best part, with songs blending into each other. Search Apple, Deezer, Internet Archive and Openverse to build each game's own list, or use your own file.
- **Sound your way:** one switch for all sounds, another to follow silent mode, and separate volumes for music and navigation.
- **Game Saves** backed up to iCloud Drive after playing, with history and conflict checks.
- **Full backup** to the same iCloud folder, to move to a new iPhone: one folder per game with its saves, pictures, music and controller, and one for Omni itself.
- **On-screen controller** per game, arranged automatically, with Xbox, PlayStation or Nintendo buttons, or your own pictures.
- **Playtime** for every game, and **Play Together** to open a game on two nearby iPhones.
- **Controller support** in the interfaces, menus and settings.
- **External display:** Omni fills a TV or monitor at its own shape, and one background fits both it and your iPhone. Your games are left as they are.
- **Return to Omni** from a game with a finger tap or the controller. Most games stay open behind it.
- **Updates from inside Omni:** it checks once a day and asks first. Beta updates are optional.
- **More than sideloaded apps:** add web games and shortcuts to games already installed on the iPhone.

The [user guide](docs/USER-GUIDE.md) covers each of these.

## Install

You need an iPhone or iPad on iOS 15 or later and a way to sign the app, such as SideStore. Some features need a newer iOS: keeping games open needs iOS 16 or later.

1. Open the [latest release](../../releases/latest).
2. Under **Assets**, download **Omni+SideStore.ipa**.
3. Install the IPA with SideStore. When updating by hand, install over the current app and **keep the app extensions**.

Later versions can be installed from Settings › About › **Check now**.

> [!IMPORTANT]
> Never delete the old app to update. Deleting it deletes your games and their saves.

For a build newer than the release, see [Building](docs/BUILDING.md).

## Good to know

- Omni isn't an App Store app. With a free Apple ID it has to be refreshed every 7 days, which the included SideStore can do.
- Music from Apple and Deezer is a 30-second preview and needs no account. An Apple Music subscription is optional, and only for playlists on iOS Home.
- Some games need JIT, and iOS decides how much memory each game gets. Omni can request more, not guarantee it.
- iOS may keep the controller's Home button for itself. There is a button combination as a backup.
- You will still see the names Strata and LiveContainer in the source code, the Files app and some settings. They are kept on purpose, because renaming them would lose your existing games and settings. See [Building](docs/BUILDING.md#names-that-stay).

## Credits and licence

Omni stands on the work of [huzaifahshahid71-ops](https://github.com/huzaifahshahid71-ops) (Strata), [LiveContainer](https://github.com/LiveContainer/LiveContainer), [SideStore](https://github.com/SideStore/SideStore), [StikJIT](https://github.com/StikDebug/StikJIT), [LiveExec32](https://github.com/LiveContainer/LiveExec32), [MetalFG](https://github.com/dnullptr/MetalFG) and [StosSign](https://github.com/stossy11/StosSign). Details are in the [third-party notices](THIRD_PARTY_NOTICES.md).

Omni is licensed under the [GNU AGPL v3](LICENSE), like LiveContainer and Strata. Omni is not affiliated with Apple, Deezer, the Internet Archive, Openverse, Sony, Microsoft, Valve or Nintendo.
