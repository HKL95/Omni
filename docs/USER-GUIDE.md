# Omni user guide

For Omni 1.0.3.8. To install or update, follow the steps in the [README](../README.md#install).md#install).

## Add games

- **A game file (IPA):** open Settings › Add & Delete Apps and add it there.
- **A web game:** open the Layout menu, choose **Add game**, then type its name and address. It plays full screen inside Omni.
- **A game already on the iPhone:** choose **Add game › Choose iPhone games**. This adds a shortcut; the game still opens normally in iOS. iOS doesn't always let one app open another directly, so some need a link or an Apple Shortcut.

## Choose an interface

Open the Layout menu and pick **Choose Interface**.

| Interface | What it looks like |
| --- | --- |
| iOS Home | An app grid with pages, folders, widgets and a dock |
| Cinematic | A carousel over full-screen artwork |
| Big Picture | A library of covers |
| Switchboard | One row of large square tiles |
| Shelf | A full-screen grid of portrait covers |
| Arcade | A full-screen grid of rounded icons with category tabs |
| Cover Flow (beta) | Posters turning in 3D; swipe through them |
| Wheel (beta) | Icons on a turning wheel; swipe up and down |
| Theater (beta) | A row of posters for each category |
| Orbit | The chosen game in the middle, the others circling it |
| Card Deck | A hand of cards, flicked through |
| Bookshelf | Spines on shelves; the chosen one shows its cover |
| Cartridge | Pick a cartridge and it sits in the console |
| Journey | Your games by when you last played them |
| My Interface | What you build yourself |

Cover Flow and Theater use a game's portrait background as its poster, or its icon.

Pick one picture for portrait and one for landscape, or let Omni stay in portrait. Settings › Interface has the rest: sort games by last opened, name, favorites, date added or size, and lock the rotation. **Arrange** in Choose Interface sorts them by dragging and decides which ones are offered.

Hold an interface for its menu: move or hide a built-in one; edit, rename, duplicate, share, move or remove one of yours.

### My Interface

Pick Showcase, Handheld, Library or Calm under **Create your own** in Choose Interface, or **New** in Settings › Interface. The editor shows the screen smaller, with the tools beside it:

- Drag a part to move it, or its blue corner to resize it. Yellow lines show when it lines up with another.
- Tap a part for what it can do. Tap beside the parts to add another one.
- **Portrait** and **Landscape** on top switch sides; you don't have to turn the iPhone.
- **Save** keeps it, **Cancel** leaves everything as it was.

A new one is only saved. Omni then asks where to use it: portrait, landscape, both or not yet. Each can have a different one.

To edit the one on screen, hold an empty spot, or open Layout › Customize › **Edit this interface**. Settings › **Interface** lists all of yours, up to 12, to edit, rename, duplicate, share or remove. **Share** sends a small file with the layout and its texts, not your games or pictures. Open such a file with Omni, or use **Import**.

## iOS Home

Hold an empty spot to arrange. Tap apps to select several, then **Move here**, put them in a folder or remove them; dragging one brings the others along. The **Edit** menu then has Add Widget, Add Apps, Edit Pages and Customize.

- Drag an app to move it, onto another to make a folder, or down to the dock.
- Folders fit in the dock too.
- **Customize › Wallpaper:** add your own, hold one to remove it, or **Shuffle** all, the portrait or the landscape ones each time Omni opens.
- Swipe right on the first page for the left page. It holds the same widgets as the other pages, and scrolls.
- **Omni**, **Today** and **Game Hub** each combine several things in one widget. Omni shows the version, refresh time left, memory and storage.
- **Switch** is one of Omni's switches in 1×1; **Control Panel** holds up to 24 of them. Hold one to choose.

## The game menu

Hold a game, or tap **...**:

- **Launch**, or **Resume** if the game is still open.
- **Performance:** switches for Game Mode, Frame Generation, JIT, extra memory and the Metal HUD. See [Performance](#performance).
- **Game Config:** its icon, backgrounds, covers, look, music, in-game controller and links.
- **Favorite** and **Category:** the same in every interface.
- **Open Game Folder:** its files in the Files app.
- **App Settings:** language, data folders and more.
- **Close Game:** only shown while the game is open.

On iOS Home the menu also has **Edit Home Screen** and adding or removing the icon. Drag icons to move them.

## Game Config

Every picture is set once and used in all interfaces. Choose one from Photos or Files, paste a link, or search online with Bing, Google or DuckDuckGo. GIFs and videos work too. You can crop before saving. Turn on **Shuffle** for the landscape or portrait picture to keep several and see another at each visit. Online pictures belong to their owners and are saved only on your iPhone.

## Game music

Select a game and its music fades in after a moment, starting at the best part of the track. iOS Home is quiet until you choose music for it, and holding an icon plays that game's.

Omni looks for the theme in the game's own files, also inside romfs.img. A game without music Omni can read gets a preview of its soundtrack from Apple or Deezer, or freely licensed music from Openverse. They receive only the game's name. No account or subscription is needed. What Omni found is remembered and reused. Turn that off with Customize › Sound › Game music › **Search online**. Music repeats while the game is selected and stops as soon as you move on. Come back from Settings and the same song goes on where it was.

With an Apple Music subscription, iOS Home can play a mix of your games' songs or one of your playlists: Customize › Sound › Game music › **Plays**. These use your iPhone's own player and volume, and stay quiet while **Sync with silent mode** is on. Games' own music never needs a subscription.

In Game Config › **Music**, type your own words under **Online** to search Apple, Deezer, Internet Archive and Openverse. Tap a track to hear it and **+** to add it to the game's list; then only that list plays, one after another or shuffled, each song blending into the next. Every track shows its artist and source, and its icon opens its page. Apple and Deezer give 30-second previews, the others whole tracks. The bin is for a track you never want to hear; **Restore** brings it back. You can also choose a file, paste a link or turn it off. Shuffle, delay, how much of a track plays and what follows are in Customize › Sound › **Game music**; its volume is on the Sound page. Music from another app is never interrupted.

## Customize

These pages are at the top of **Settings**; Customize in the Layout menu opens the same ones.

- **Arrange on screen** and **Sizes & layout:** move and resize what you see.
- **Background:** the effect, colours and movement for all games or just one. **Smart background** chooses for you. **Home name** is your own text in the background (see [Home name](#home-name)).
- **Icons:** Flat, Soft 3D, Glossy, Crystal, Brushed metal, Matte or Thick block.
- **Buttons:** which round buttons an interface shows, and their order, for all interfaces or one. An interface shows 5 at most, Cinematic and Big Picture 4.
- **Interface:** the order of games and rotation.
- **Sound:** **All sounds** is the main switch; off, Omni is silent. **Sync with silent mode** makes it quiet whenever your iPhone is. Below them are game music, navigation sounds and a volume for each. Games opened in windows follow **All sounds** and **Sync with silent mode** too; with the second one off they play even in silent mode. Other games keep their own sound behaviour.

## Return to Omni from a game

Settings › **Return to Omni** has every choice.

| Way | Standard | Other choices |
| --- | --- | --- |
| Touch | Three-finger tap | Three-finger double tap, four-finger tap, off |
| Controller | Home button | Off |
| Controller, held for a second | Menu + Options | L1 + R1 + Menu, off |

- With **Keep games open** on, the game waits behind Omni and continues where you left it.
- **Pause games you leave** (off at first) stops a game while it waits, so the one you play runs faster. Music or a download in the paused game stops too.
- Games that run inside Omni itself, such as those using HostJIT, Helper Process Support or Classic Mode, **close** when you return and lose unsaved progress. Omni asks you to do it twice first.
- iOS may use the Home button for something else. Change that in iPhone Settings › General › Game Controller, or hold the button combination.
- A new touch gesture applies the next time a game opens.

## Multitask Mode

Needs iOS 16.1 or later.

Settings › **Multitask Mode** › Open games: **Full screen** or **In a window**. For one game, use its App Settings. Each game remembers the size and place of its window. Games with extra memory on always fill the screen.

**The handle** is the small pill at the edge of a game that fills the screen. Drag it to another edge, or tap it. It moves aside for the in-game controller:

| Button | What it does |
| --- | --- |
| Guide | A web page over the game. The magnifier finds a walkthrough, videos, a map or tips for this game |
| Notes | Your own notes for this game |
| Corner | The game keeps running in a corner while you use Omni. Tap it to return, or throw it off the side to put it away |
| Window | A smaller window with a bar |
| Split | Shares the screen with another open game, also one that was put away |
| Next game | Straight to another open game |
| Omni | Puts the game away; it stays open. Its icon with a green dot, beside the buttons on the home page, brings it back |
| Close | Closes the game |

Corner, Window and Split are for games opened with **In a window**, or when games stay open behind Omni; a game with built-in JIT has the others. Drag the guide by its top, resize it by its corner, and use the half circle to see through it.

A small window has a thin bar. Its **…** button opens a small menu of symbols: half the screen, share the screen, shrink to a corner, picture in picture, and the icons of your other open games. With another game open, the arrows beside it bring the next game to the front.

Only the game in front is heard (its window has a teal edge); touch another window to move the sound there. Games that are put away are quiet, and Omni's music returns when all are.

Drag the bar to move the window and either lower corner to resize it; the game takes its new size when you let go. When you turn the iPhone, the window stays on the same spot of the screen at the same size, and the game inside turns (1.3 beta). Drag it to a side for half the screen (the bottom in portrait) or to the top for full size, or double-tap the bar.

**Floating controller** (1.3 beta): turn it on in Settings › Multitask Mode. While a game is open in a window, a drop floats at the edge; drag it anywhere. Tap it to show the controller.

| Tap | What it does |
| --- | --- |
| The drop | Shows or hides the controller. While it shows, the games' own in-game controllers are hidden |
| A game window | That game now gets the controller |
| A game icon in the bar | That game comes to the front |
| Drag the bar | Moves it |
| The sliders button in the bar | Opens the controller editor |

It plays only games that support game controllers. It sends controller buttons, not keyboard keys, and hides while a real controller is connected. A game that looks for a controller only when it starts finds it if the drop's controller is already showing then.

## Controller

With the **floating controller** on, a game that runs inside Omni (Extra memory) draws it itself: tap the drop at the top to show or hide it. Such a game can’t open in a window.

**Three controllers, one editor.** Settings › Controller › **Controllers** shows the **Floating** controller and the **In-game** one side by side. A game whose controller you switch on (Game Config › **Controller**) starts as the In-game one and follows it until you change it; from then on it is the game’s own, and the floating controller uses it in that game. All three have the same settings page and editor. **Copy this to…** and **Keep both the same** match the first two.

| Button | In the console-style interfaces |
| --- | --- |
| D-pad or left stick | Move |
| A | Open |
| B | Back, or choose an interface |
| X | Game menu |
| Y | Favorite |
| L1 / R1 | Previous or next category |
| Menu | Layout menu |

## Updates

When you open Omni it looks at its [releases](https://github.com/HKL95/Omni/releases), at most once an hour, and shows when there is a new one. Settings › About has **Check now**, a switch to turn this off, and **Beta updates**, which offers test versions too.

The window shows what is new, and picks the app file and the installer for you; you can change both. Nothing starts until you tap **Update now**. With **BariStore**, choose Omni's own App ID there, or a second, empty Omni appears:

- **Version:** the one you have, **Omni + SideStore** or **Omni**.
- **Install with:** the built-in SideStore, the SideStore or AltStore app, or BariStore. If Omni can't tell, it asks. It remembers your answer. **Download the file** is for any other way.
- **When asked about app extensions:** what to choose when SideStore asks, so that it matches the Omni you have. SideStore always asks this itself, and Omni can't answer for you.

Tap **Install**. Omni switches the VPN on by itself. SideStore asks once more and installs over the old one.

## Launch links

`omni://launch?bundleId=com.example.game` opens a game, for example from a Shortcut on the iPhone's Home Screen. Add `&jit=true` to start it with JIT. To copy a game's link, hold it in **Manage Apps** and choose Add to Home Screen › **Copy omni:// Link**.

If **Keep games open** is off and a game is running, return to Omni before using a link.

## In-game controller

Game Config › **Controller** puts a controller on the screen of that one game. Omni looks at which buttons the game uses and arranges them. In a game in a window, **•••** opens the same editor; hold it to put the controller away. A game that runs inside Omni is arranged from Omni.

- **Edit & try** opens it at full size. Drag a button, or tap it for its size, its exact place, **Mirror**, and **Icon & job**. **Try** lets you press the buttons. Buttons that overlap are marked orange.
- **Landscape and portrait** are separate: places, style, opacity, colours and D-pad shape. Pick one at the top of the page, or turn the iPhone in the editor. **To portrait** / **To landscape** copies one to the other.
- **Style:** PlayStation, Xbox or Switch. It asks before it replaces your arrangement, for both ways or only the one shown.
- **My presets:** save under a name, use, share as a `.omnipad` file with its pictures, or import one. ★ is what new games start with. Presets are included in backups.
- **Community presets:** look through shared controllers and tap **Get**. To share one, Omni copies it and opens a new file on GitHub to paste it into; it needs a GitHub account and appears once accepted.
- **Each button:** show or hide it, give it an icon, letters or your own picture, another job, a second button, turbo, or staying down until the next tap.
- **Macro:** up to 12 steps, each a set of buttons and directions and how long they are held. One press plays them.
- **Feel:** a stick that starts under your thumb, its speed and dead zone, D-pad diagonals, vibration and turbo speed.

A game that is still open takes over the changes when you return to it. Turning the controller on, or **Game shows these too**, needs the game to be reopened.

Its buttons follow the size of the game's window. It steps aside while a real controller is connected.

It works in games that support controllers. Touch buttons a game draws itself can't be moved, but many games hide them once a controller is there.

## Backup & Saves

Settings › Profile › **Backup & Saves** › **Choose main folder**: pick or make one folder in iCloud Drive. Omni makes two folders in it:

| Folder | Holds |
| --- | --- |
| Games | A folder for each game: Saves with history, Pictures, Icon, Music, Controller, and its own Music.json and Pictures.json |
| Omni UI | Omni itself: Omni Backup.json, Wallpapers, Widget Photos, Playtime, Settings and sounds |

An earlier **Saves** folder is moved into **Games** by itself.

**Games in the backup** shows what each game takes. Tick games that aren't installed any more to remove them, with or without their saves.

Omni itself is backed up each time you leave it. **On a new iPhone**, install Omni and your games, choose the same folder and tap **Restore it here**, then restore the saves. Games (IPA files), JIT pairing and signing are not in the backup. Two iPhones never overwrite each other's backup without asking.

### Game saves

Pick **LiveContainer Sync** as the main folder to continue with the backups of the Scriptable save manager. Omni moves them into **Games**, where the script no longer finds them.

- Back up each game once. After that, Omni backs it up when you leave the game and the save changed.
- **Sync now** backs up what is newer here and gets what is newer in iCloud. If a save changed in both places, Omni asks you to choose.
- Tap a backup to restore it. The current save goes to iCloud as a safety copy first, and every file is checked before anything is replaced.
- Close a game before you back up or restore it.
- Only `Documents/Save` and `Data/Documents/Save` are covered, or the paths in a game's own script backup. Games that save elsewhere show **No save**.
- Omni keeps the newest 10 automatic and 10 safety copies per game. Backups you made yourself stay until you delete them.

**Keep only the latest save** deletes older ones after the latest was read back, checked and uploaded. The save replaced by a restore stays for a day.

## Storage

Settings › **Storage** opens each game's page: romfs.img, shaders, pipelines, save, caches and the largest files. **Clear shader cache** removes only files the game makes again. **Delete romfs.img** frees the most, but the game needs the file again to run.

Files you delete in the Files app from Omni's folder still take space. They show under **Recently deleted**, where **Delete for good** removes them.

## Game Mods

Settings › **Game Mods**, or a game’s menu › **Mods**. Open the game once first, and close it before adding.

1. Download a mod (a .zip, .7z, folder or cheat .txt).
2. **Add a mod**, pick it, and check what Omni found.
3. Switch it on and play.

Before anything is added, Omni **scans** the unpacked files and shows the result: programs hidden inside, risky file types, paths that point elsewhere, archives within, and unreasonable size. A blocked result can’t be added. These are Omni’s own checks, not an antivirus.

| Game | What works |
| --- | --- |
| Made by NX2Apple | Game-file mods (graphics, data) and data cheat codes. The game must be built with an NX2Apple that reads mods; Omni checks. |
| Any other | Swapping files whose names match the game’s. Originals are kept. |

Code patches (exefs, .ips, .pchtxt) and code-writing cheats can’t run on iPhone. A mod made for another game is left out.

## Share

Settings › **Share** sends a **controller**, **interface**, **game save** or **cheat file** through AirDrop or chat. To receive: tap the file, Share, choose **Omni** (or **Share › Or pick a file**). A save replaces yours only after you confirm, and the old one is kept. A save can hold account details, so send it only to people you trust. Controllers and interfaces can also be shared with everyone under **Community**.

## Cool, Balanced, Sharp

For NX2Apple games: the game’s menu › **Performance** › **Environment Setup**.

| Card | For | Sets, where the game has it |
| --- | --- | --- |
| **Cool** | Less heat and battery | 30 fps, smaller render scale, handheld, no HDR |
| **Balanced** | Every day | Frame generation (30 drawn, 60 shown) where offered, slightly smaller render scale, handheld |
| **Sharp** | Picture | Docked, MetalFX upscaling, full render scale. Runs warmer |

## Themes

Settings › **Theme** holds Animated themes, Background, Icons, Buttons, Home Name and Customize Homepage.

**Animated themes:** twelve scenes with their own accent colour, behind every interface. **While a theme is on, game art is not shown**: choose No theme, or raise **Game picture**. Under **Make it yours**: speed, amount, darkness, the game’s picture showing through, button colour, another theme sideways, or a new theme every day. A theme stands in for the background while it is on; choose **No theme** to get yours back. With Reduce Motion it holds still.

## Shaping the controller

Controller › **Edit & try**. The screen turns to the layout you are editing; the rotate button switches.

- Tap a button: its shape, width, height, and nudges are on the panel; **Look & job** has colour, see-through, picture, stick style and macros.
- **ABXY one** and **L1+L2 one** decide what moves together. **Stack** and **Row** arrange the shoulders.
- A picture is fitted to the button’s shape before it is used. On a stick it can cover the middle or the whole.

## Add and delete apps

Settings › My games › **Add & Delete Apps**: add an IPA from Files or a link, or delete an app. **LiveContainer** opens the original LiveContainer screen for containers, signing and other per-app options.

## Profile

At the top of Settings: **Apple ID & signing**, **Signing identity**, **Game Artwork** (your SteamGridDB key), **Backup & Saves** and **Playtime**.

## Play journal

Game › **Game Config** › Library: status, stars and a note for each game. Sort by **Highest rated**, or choose the **Journey** interface to see games by when you last played them.

## Per Game Settings

Settings › My games › **Per Game Settings** shows every game in a table. Swipe sideways for more columns and tap a cell to change it. **Game Artwork** is under Profile; **Sources**, **Tweaks** and **App Extensions** are under Advanced.

## Several devices

Choose the same main folder on each. Saves in **Games** are shared; each device's settings, pictures and layouts are in **Devices**. **Copy settings from another device** is in Backup & Saves. With both "Back up saves after playing" and "Get newer saves from my other devices" on, you are asked only when a save changed on both.

## Macro buttons

Controller › **Edit & try** › **Tools** › **Macro button** adds one. In the game: tap an empty one to record, tap again to stop, tap to play, hold to record anew. Controller › **Macro buttons** sets repeat, pause, screen dimming, and saves recordings for reuse. Some online games forbid repeated automatic input.

## Keyboard and mouse

A game Omni knows by name (series from 2000 on) gets a layout for its kind. Game › **Controller** › **Keys and mouse**: choose the kind, change keys, set what the mouse buttons press, and whether moving it aims. Not every game is known; choose the kind yourself. Turn **Smart layouts** off on the keys page of all games. A game running by itself takes changes after you reopen it.

## Home name

Theme › **Home name**. Type a name, then choose a design: **Signature**, **Horizon**, **Gallery**, **Monogram** or **Aura**. Set its place, colour, size and strength; **Gentle movement** off makes it a still picture.

## Memory overlay

Memory & Signing › **Memory overlay**: each Omni process with its use, its limit and its peak. Turn on **Show what uses it** for the breakdown (updates every three seconds). Reopen a game that was already running.

## Gyro aim

Controller › **Feel** › **Gyro aim**: Off, While L2 is held, or Always. Tilting the iPhone then moves the right stick. Reopen the game after changing it.

## Mods from the web

A game’s menu › **Mods** › **Get mods online**. Omni finds the game on GameBanana, or paste a mod’s link. Only files that passed GameBanana’s virus scan are offered, and their checksum is checked. A scan can’t promise a mod is harmless or works on iPhone, and you see what Omni found before anything is added. Other https links ask first, as they aren’t scanned.

**Cheats:** on an NX2Apple game, **Find cheats online** adds the codes for your exact version from [switch-cheats-db](https://github.com/HamletDuFromage/switch-cheats-db), all switched off. Back up your save first; a wrong code can crash a game or spoil a save.

**Sources:** Mods › **Sources**. Switch GameBanana or the cheat database off, or add your own: a GitHub repository, a `.json` mod list, or cheat files at a link containing `{TITLE_ID}`. Swipe to remove yours. Yours aren’t virus-scanned, so Omni asks before each download.

```json
{"mods": [{"name": "60 FPS textures", "url": "https://example.org/mod.zip", "game": "0100000000010000", "md5": "", "note": "v2"}]}
```

## Game Artwork

Settings › **Profile** › **Game Artwork**: paste your free [SteamGridDB key](https://www.steamgriddb.com/profile/preferences/api), then **Get missing artwork**. Your own pictures are never replaced. Omni sends your games’ names to SteamGridDB.

## Play with Friends

One page, two ways, each shown as pictures: **One game** (their phone is your second controller; only you need the game) and **Each their own** (both have the game and use its multiplayer).

### One game, two phones

Another iPhone with Omni plays as **player 2**. Your games stay on the game phone; the other phone only needs Omni. Both need 1.0.0.0 or later, close together with Wi-Fi switched on. They do not have to be on the same network.

**Pair once**
1. Game phone: Settings › **Play with Friends** › One game › **Allow controllers**. Read the four digits.
2. Other phone: the same page › **Or be the controller**, tap the game phone, type the digits, tap **Pair**.

**One tap in a game.** The two-people button in the floating controller, or **Co-op** in the handle, turns it on or off. Once paired, nothing needs switching: Omni listens while a game is open.

**The controller screen** opens when pairing works. Its top line shows the link: looking, connecting, *Connected. Open a game on the game phone*, or *You are player 2*. **Exit** closes it. To open it again, tap **Play** beside the game phone. If Omni is closed while it is open, it opens again at the next start.

Keep Omni open on the game phone. A Classic Mode game runs inside Omni and ends the connection; a game with Extra memory asks first. Five wrong codes block new connections for five minutes.

## Controllers (beta)

Settings › Controller › **Controllers** shows who plays as tiles. A tile’s icon lights up when you press it. Give a controller **Player 1 to 4**; keyboard and mouse, and a co-op phone, can be Player 1 or 2. Reopen the game afterwards. A game that picks players by who presses first ignores the numbers. **Show on screen** is **Automatic** (it appears when a co-op controller joins and no other controller is there), **Always** or **Never**. A controller’s own buttons are changed in iOS Settings › General › Game Controller.

## Keyboard & Mouse (beta)

Settings › Controller › **Controllers** › **Keys for all games**: choose a button at the top, then tap keys on the drawn keyboard, or press them on yours. Each key shows what it presses, and a button can have several. One game can have its own: Game Config › **Controller** › **Keyboard keys**.

## NX2Apple games (beta)

Games made by NX2Apple (nxnative) show a landing screen before each start. In Settings › **NX2Apple Games**, choose a game and its settings, then turn **Show the landing screen** off. Omni writes the settings into the game’s `Documents/env.txt` before it starts, so the game starts at once. Turn the switch on again to bring the landing screen back; Omni keeps the old file. Only games with a `dm/launcher.json` are listed.

## Playtime

Playtime also shows the battery each game used, and a rate per hour after half an hour off the charger. iOS reports the battery in 5% steps, so treat it as a rough figure.

Omni counts how long each game is on screen. See it in Settings › Profile › **Playtime**, beside the game's name, in the Playtime widget, or sort games by **Most played**. Swipe a game to reset it. Games opened outside Omni, such as iPhone apps, can't be counted.

## Play with Friends: each their own

Open Settings › **Play Together** on two iPhones (it can also be a button), choose a game you both have and tap **Invite**. When the other person joins, it opens on both. Then start local multiplayer inside the game.

- The game needs its own local multiplayer. Omni can't add it.
- iOS may stop a game inside Omni from finding the other iPhone by itself. If the game can join by address, copy it from this page. The iPhones must then be on the same Wi-Fi or hotspot.
- Only your chosen name, this iPhone's local address and the names of your visible games are shared, and only while the page is open.

## Quick Settings

Tap **Edit** beside Quick Settings to add, remove, drag and resize tiles. Tap a tile for its size, colour and style. A tile can be a switch, an action such as Refresh Now, live information, or open a page. Switches can be as small as 1×1 and light up when on. Pages also show a fact, such as the time since the last backup; bigger tiles show more.

## External display

Connect a TV or monitor, by cable or AirPlay. Omni moves. It goes to the TV or monitor at the right shape, and the iPhone becomes a black touchpad. If Omni is showing on the iPhone instead, the Layout menu has **Show on external display**.

It works by cable and with AirPlay: open Control Center on the iPhone, tap Screen Mirroring and choose the TV.

**Games**: with a controller connected, the game in front fills the TV at its shape instead of a mirrored iPhone with black bars, and the iPhone goes black. **Show on iPhone** brings it back. iOS gives a TV no touches, so without a real controller the iPhone is mirrored as usual. Games only for portrait, and games that run inside Omni itself, are always mirrored.

## JIT

Some games need JIT, which iOS only allows while a debugger is attached.

1. Enable Developer Mode in iPhone Settings.
2. Set up a VPN app, see [VPN](#vpn).
3. In Omni, open Settings › **JIT**. On iOS 27, tap **Pair this iPhone** and follow the steps (beta). Or import your pairing file (or use SideStore's, in one tap). Then tap **Test connection**.
4. In the game's menu, open **Performance** and turn on **JIT**. From then on Launch uses JIT, and Omni switches the VPN on first if it is off.

## Performance

Hold a game and choose **Performance**, or see all games in Settings › **Game performance**. Changes count from the next time the game opens. Icons among the game's facts show what is on.

- **Memory & Signing** asks Apple to allow more memory for Omni. Reinstall afterwards; a refresh may not be enough. Omni tells you once if the permission is missing. iOS decides how much a game really gets.
- **Extra memory** (Helper Process Support) is for emulators that borrow memory from helper processes. Such a game runs inside Omni itself, always full screen, and closes when you return.
- **Game Mode** (iOS 18 or later): iOS turns it on by itself while Omni or a game in it is on screen. Turn it off in Control Center. It covers the whole of Omni, not one app in it.
- **One game without Game Mode**: install a second copy of Omni with **Allow Game Mode** off, in Settings › Advanced, and make the app shared. Its Game Mode switch then works, and with it off the game opens in the copy. Not for games with JIT.
- **Metal HUD** is Apple's own display of frame rate and memory, for Metal games.
- **Frame Generation** shows up to 4× the frames of a compatible Metal game, never more than the screen can show. Turn it on for the game; its options appear below the switches. If a game flickers or can't use it, turn it off for that game.

## Refresh

### Omni by itself (beta)

No other app needed, in both `Omni.ipa` and `Omni+SideStore.ipa`.

1. Settings › Refresh › **Apple Account**: sign in with the Apple ID that installed Omni.
2. On the same page, **Pair this iPhone** (iOS 27), or import a pairing file under JIT.
3. Install and connect a [VPN app](#vpn).
4. Back on Refresh, tap **Refresh Now**.

- Normally only the signature is renewed: a few seconds, nothing reinstalled.
- If your certificate changed, a tap signs Omni again and it closes. Open it again.
- Your password goes only to Apple and isn't stored. Too many failed sign-ins can lock an Apple ID.
- WireGuard finishes a refresh on Wi-Fi only; LocalDevVPN also on mobile data.
- Apple changes what it accepts from time to time, which can stop sign-in until Omni is updated.
- The **Daily Shortcut** still uses SideStore.

### With SideStore or BariStore

With a free Apple ID the app must be refreshed within 7 days. The status pill shows the days left. Open Settings › **Refresh**:

- **Refresh and update with**: Automatic, SideStore or [BariStore](https://github.com/barismd/BariStore). Set BariStore up in the a-Shell app first. If it is already open there, tap Refresh all in it.
- **Refresh Now** switches the VPN on and refreshes. With SideStore it needs Omni + SideStore, signed in, or opens the SideStore app.
- **Auto Refresh** does the same when you open Omni with the chosen number of days left, or fewer.
- **In the background** also tries while Omni is closed. iOS decides when, or whether, that happens, and the VPN has to be on already.
- A daily Shortcut can do it at a fixed time; the page explains how.

## VPN

JIT, refresh and installing need a VPN app, because a free Apple ID may not sign a built-in one. Choose yours in Settings › Refresh:

- **LocalDevVPN:** Omni switches it on by itself. It opens for about a second.
- **WireGuard** (free in the App Store): the page makes a tunnel file. Share it to WireGuard once and switch it on. Omni answers at the other end; nothing leaves your iPhone. On iOS 26.4 or later it needs a new kind of pairing file.
- **Another app:** make a Shortcut named "Omni VPN" that connects it.

iOS allows one VPN at a time, so this one replaces any other that is on.

## Language

Settings › **Language**: English, Simplified or Traditional Chinese, Japanese, Korean, Malay, Arabic, German, Spanish, French, or the same as the iPhone. In Arabic, Settings and the game pages read right to left; a few rare technical messages stay in English. Omni starts in English. Settings closes and the home page appears in the new language. Games keep their own language, set in App Settings. Windows that belong to iOS, such as sharing and permissions, stay in the iPhone's language.

## iPhone apps

Apps installed on the iPhone can be added in Settings › **iPhone Apps**. Popular ones, such as YouTube, Spotify, Discord and Steam, open through their web address, which iOS doesn't ask about. For others iOS may ask "Open in…?" first; Omni can't turn that off. A Shortcut with **Open App** is the way for apps that don't open at all.

Widgets, keyboards and share buttons of apps inside Omni can't be used, because iOS accepts them only from an installed app. To send a link or file to an app in Omni, use the share sheet and choose Omni.

## If something goes wrong

- **Omni won't open:** it has probably expired. Refresh or install it again over the old one. Don't delete it.
- **A game closed while you were away:** iOS closes large games when memory is short. Turn on **Keep running app alive** in Settings › Return to Omni, which uses more battery.
- **A game misbehaves when kept open:** turn off **Keep games open**. It will then close when you return to Omni.
- **No sound from Omni:** check that Customize › Sound › **All sounds** is on, and your iPhone's silent mode if **Sync with silent mode** is on.
- **An installed iPhone game won't open:** iOS refused it. Use the Shortcut option in Settings › **iPhone Apps**.
