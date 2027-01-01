# AVP Play

AVP Play is a Mac app that installs VR games **you already own** on your Apple Vision Pro.

It downloads your purchased Quest games from Meta with your own account, translates them on your Mac with the
[Klepton](https://github.com/shinyquagsire23/Klepton) toolchain, signs them with your own Apple developer
account and copies them to your headset. No game content is distributed with this project, and nothing is
downloaded that Meta does not confirm you have purchased.

**New here?** The [user guide in the wiki](https://github.com/myMartek/avp-play/wiki) explains setup and everyday
use step by step, in simple words – in English and German.

**Questions or want to chat?** Join the [AVP Play Discord](https://discord.gg/gF5zAC8g3e) – in English, with a German channel. Every new
release is posted there too.

**Like it?** AVP Play is free and stays free. If you enjoy playing your games on the Vision Pro, you can
[buy me a coffee](https://buymeacoffee.com/martek).

<table>
  <tr>
    <td width="50%"><img src="docs/images/app-games.jpg" alt="AVP Play on the Mac: the list of games with their labels and the Vision Pro at the bottom of the sidebar"></td>
    <td width="50%"><img src="docs/images/app-game-page.jpg" alt="AVP Play on the Mac: the page of Beat Saber with its version, files and the state on the Vision Pro"></td>
  </tr>
  <tr>
    <td align="center"><sub>The games on the Mac – the ones the project tested first</sub></td>
    <td align="center"><sub>A game's page: version, files, what is on the Vision Pro</sub></td>
  </tr>
  <tr>
    <td colspan="2"><img src="docs/images/vision-pro-beat-saber.jpg" alt="Beat Saber's start window on the Apple Vision Pro with Start, Settings, Measure room and the play-area choices"></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><sub>Beat Saber on the Apple Vision Pro: the start window before the game opens</sub></td>
  </tr>
</table>

> AVP Play is made by one person and tested on one Mac with one Vision Pro, plus what other players report.
> Expect rough edges, and please report what happens on your setup.

## How it works

1. **You pick a game you own.** AVP Play asks Meta (or Steam) whether your account owns it and downloads only
   what is confirmed – with your own sign-in, straight from the store.
2. **Your Mac translates it.** The Android build of the game is turned into a visionOS app by the
   [Klepton](#the-toolchain) toolchain, which comes with AVP Play.
3. **It is signed with your own Apple account** and copied to your Vision Pro – over Wi-Fi, or much faster over
   a USB cable on the Developer Strap.
4. **You play.** Every game opens with the same start window: *Start*, *Settings* for picture, play area and
   controls, and the room measured once for all games.

Every Quest game of the Meta Store is listed in the app with a label: **Verified** (tested by the project, with
a recipe in [`recipes/`](recipes)), **Community Verified** (players report it runs, or it runs with a fix a player
sent in), **Works Partly** (it runs, but not everything works yet – its note says what does and what does not),
**Untested** or **Incompatible**. An untested game you own can be tried – most need adjustments before
they run. Say with one click how it went, or let an AI coding assistant try to fix it and send the fix in for
review; that is how the list grows.

**A menu inside every game.** Hold *Create* and *Options* on the PS VR2 Sense controllers together for a second:
a menu opens over the game, which waits while it is open. It shows the performance panel, switches the picture while
you play – MetalFX, frame generation, every or every second frame, foveated rendering – and the play area's edge. In
Half-Life: Alyx it also quick-saves, quick-loads and jumps to any chapter, and with *Cheats* switched on in the game's settings it has the
game's own cheats – god mode, ammo, items, grenades, and enemies that ignore you or stand still. What you change there lasts until you close the game; the game's settings stay as they were.

Along the way the app keeps your saved games on your Mac, can keep the downloads on an external disk, shows
mixed-reality games in your own room, and updates itself from this repository's releases. The
[wiki](https://github.com/myMartek/avp-play/wiki) has the details.

**Remote control from the headset.** Switch on *Remote Control* in the sidebar, and the visionOS app
**AVP Play Remote** lets you browse your games, install and update them and follow the jobs while you wear the
Vision Pro – the Mac still does the work. The Mac shows itself on your Wi-Fi, you pair once with a six-digit
code, and everything between the two stays in your network, encrypted. AVP Play installs the app itself: the
*AVP Play Remote* tile under *Games* (or *Install* on the *Remote Control* page) builds the newest release of
[its source code](https://github.com/myMartek/avp-play-remote) with your Apple team and puts it on the Vision Pro. See
[Remote Control](https://github.com/myMartek/avp-play/wiki/Remote-Control) in the wiki.

**Installing without a Mac (experimental).** With a paid Apple Developer Program membership, AVP Play Remote can
also do the work itself: download a game from Meta, build it, sign it and install it on the Vision Pro while the
Mac is off. It is off until you switch on *Installing Games Without a Mac (Experimental)* on the *AVP Play Remote*
page and install the Remote again; AVP Play then builds this part into it and hands over the toolchain's runtime,
the game recipes and your Meta library. A game whose parts are built on the Mac (Minecraft) cannot be built on the
headset; it can be installed there once the Mac has built it and you have switched on handing over its parts on the
same page (about 600 MB, copied only with your yes). Not every game has been tried this way – installing from the Mac
stays the tested way. See [Remote Control](https://github.com/myMartek/avp-play/wiki/Remote-Control) in the wiki.

**In the menu bar.** An icon in the menu bar shows the running job with its progress, whether the Vision Pro and
AVP Play Remote are connected and, with a free Apple account, when the next game runs out. With *Keep running in the
menu bar when the window is closed* (Settings › Menu Bar) you can close the window: jobs keep going, AVP Play Remote
stays connected, and the Dock icon comes back when you open the window again. ⌘Q then also puts AVP Play back into
the menu bar; **Quit** in the menu bar quits it. Together with *Open at login* AVP Play starts as the menu bar icon
only, without its window.

## What you need

| | |
|---|---|
| Mac | Apple silicon, macOS 14 or later, [Xcode](https://apps.apple.com/app/xcode/id497799835) with its visionOS platform |
| Vision Pro | paired with Xcode, Developer Mode on, on the same Wi-Fi as the Mac |
| Apple account | an Apple developer team signed in to Xcode. A free account works with Apple's limits (a game opens for 7 days after it is installed, installing it again renews it; 3 apps at a time); the paid [Apple Developer Program](https://developer.apple.com/programs/) has none |
| Meta / Steam account | the account that owns the games – Meta for the Meta Store, Steam for games bought there |
| Controllers | what the game expects – mostly tracked controllers; an ordinary gamepad works together with your hands |
| Disk space | games are large, from a few hundred MB to over 70 GB, on the Mac and again on the headset |

## Install

1. Download `AVP-Play-<version>.dmg` from the [latest release](../../releases/latest), open it and drag
   **AVP Play** into Applications.
2. Open it. On the first start a setup assistant walks you through Xcode, your Apple Account, pairing the
   Vision Pro and your store accounts one step at a time; a small help bubble next to Xcode, the App Store and
   Device Hub points at each button to click (adapted from [Glovebox](https://github.com/glovebox-vr/glovebox)).
   The **Setup** page checks the same things later and opens the assistant again.
3. Pick a game under **Games** and click **Install**. The **Jobs** page shows each step; a job can be stopped
   and resumed at any time without losing what was downloaded.

## Your accounts and your data

- **Sign-ins go to the stores' own tools** – Meta's `ovr-platform-util` and Valve's SteamCMD, both downloaded
  from their makers' own servers with one click, and run only after their signatures check out. What you type goes to those tools and is not stored; Meta's token stays in the macOS keychain
  and is sent only to Meta. The one exception is yours to make: for installing without a Mac you can switch on
  *Also hand over the Meta sign-in*, and only then the token is copied to AVP Play Remote on your own headset,
  kept in that app's keychain and sent from there to Meta only. The same goes for your Apple team key, which goes
  to Apple only. Game pictures come from the stores' public pages, without your sign-in.
- **Only what you own.** Ownership is asked before anything is downloaded, add-ons only for confirmed purchases.
  Requests stop at the first unexpected answer; the app never probes what a store might hand out.
- **Your games stay yours.** Files, builds and saved games live on your Mac and your headset. Nothing is shared
  with this project.
- **The project's catalogue service** (`avpplay.martek.de`) knows the list of games and what players report. It
  gets what you search for, the games whose page you open, the reports you choose to send, and – a little
  telemetry out of curiosity – once a day that the app is in use and once per game that it was installed, with no
  identifier of you or your devices. All of it can be turned off in Settings. There is no account with this
  project.

## Build it yourself

```bash
git clone https://github.com/myMartek/avp-play.git
cd avp-play/core
swift test                      # the library's tests
tools/make-app.sh               # builds ../dist/AVP Play.app (ad-hoc signed, for this Mac only)
```

`make-app.sh` bundles the newest `dist/klepton-toolchain-*.tar.gz` (with its `.json`) – take both from a release.
`core/Sources/AVPPlayCore` is the library, `AVPPlayApp` the Mac app, `avpplay` a command-line tool with the same
functions. The recipe format is in [docs/recipes.md](docs/recipes.md); how to report a problem or contribute is in
[CONTRIBUTING.md](CONTRIBUTING.md).

## The toolchain

Games are translated by a fork of [Klepton](https://github.com/shinyquagsire23/Klepton) by Max Thomas (MIT),
extended for the games AVP Play runs. The fork lives at [myMartek/Klepton](https://github.com/myMartek/Klepton)
(branch `avp-play`, one tag `toolchain-N` per release); changes to the runtime are welcome there as pull
requests. The package that ships with the app holds the fork's complete source with prebuilt ANGLE and MoltenVK
and their licences – see [THIRD-PARTY.md](THIRD-PARTY.md).

## Support the project

AVP Play is made in spare time and costs nothing to use. If you would like to say thanks, you can support it here:

<a href="https://buymeacoffee.com/martek"><img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" alt="Buy me a coffee" height="45"></a>

Reports and fixes from the app help just as much – see *Community Verified* below.

## Community

<a href="https://discord.gg/gF5zAC8g3e"><img src="https://img.shields.io/badge/Discord-Join%20the%20server-5865F2?logo=discord&logoColor=white" alt="Join the AVP Play Discord" height="28"></a>

The [AVP Play Discord](https://discord.gg/gF5zAC8g3e) is the place for questions, for telling others which games work, and for news. It is
in English; German speakers have their own channel, **#deutsch**. New releases appear in **#releases** with their
notes. Bugs still belong in [GitHub issues](https://github.com/myMartek/avp-play/issues) – a report there does
not get lost in a chat.

## Thanks

- **Max Thomas** for [Klepton](https://github.com/shinyquagsire23/Klepton), the ground all of this stands on.
- **[rebelancap](https://github.com/rebelancap)**, who offered the fixes of their own Klepton fork
  ([issue 16](https://github.com/myMartek/avp-play/issues/16)): foveated rendering for Vulkan games, large Unreal
  libraries, the OpenGL path, haptics, sound, and some 160 calls of Meta's headset interface.
- **[Glovebox](https://github.com/glovebox-vr/glovebox)**, which brings Half-Life: Alyx to the Vision Pro and
  published all of it under the MIT licence: shaders prepared before the game starts, Steam Cloud saves, the fix
  for flashing eyes and more came from there – each named in the source where it lives.
- **[naldo29](https://github.com/naldo29)**, who ported the Beat Saber mods to the Vision Pro
  ([beat-saber-with-custom-song-support](https://github.com/naldo29/beat-saber-with-custom-song-support)), and the
  **Beat Saber modding community**, whose mods it runs – each named in [THIRD-PARTY.md](THIRD-PARTY.md#beat-saber-mods).
- **[zb1ackcat](https://github.com/zb1ackcat)** for running a large Beat Saber mod set (Chroma, Noodle and 47 more)
  on the headset and the toolchain fixes it needed ([issue 165](https://github.com/myMartek/avp-play/issues/165)).
- **[kavardev](https://github.com/kavardev)** for the Digital Crown work
  ([issue 110](https://github.com/myMartek/avp-play/issues/110)): a game that ends at once on a crown press,
  controllers that come back after a system interruption, and progressive immersion – a per-game switch that
  lets you turn the crown to draw the game into a portal over your room.
- **[gseddon](https://github.com/gseddon)** for
  [Skyrim VR on Apple Vision Pro](https://github.com/gseddon/Skyrim-VR-Vision-Pro): the Windows game itself runs on
  the headset there, its program translated on your Mac before the install. AVP Play builds Skyrim VR with that
  project (it fetches the source when you install the game) and only adds the way in: the files from your own
  Steam purchase, the mods, the languages, the install.
- **[rebelancap](https://github.com/rebelancap)** again, for
  [vivecraft-visionos](https://github.com/rebelancap/vivecraft-visionos): Minecraft: Java Edition with the VR mod
  [Vivecraft](https://github.com/Vivecraft/VivecraftMod) on the Vision Pro, the game compiled ahead of time for
  Apple's chips. AVP Play's Minecraft is based on that port: its parts are built on your own Mac, and the app
  around them with the Klepton toolchain – named in [THIRD-PARTY.md](THIRD-PARTY.md#minecraft-java-edition-with-vivecraft).
- **[LowRiderXR](https://github.com/LowRiderXR)** for
  [reVC for visionOS](https://github.com/LowRiderXR/revc-visionos-app): Grand Theft Auto: Vice City on the Vision
  Pro, through reVC, the re3 project's reverse-engineered engine (which has no licence, see
  [THIRD-PARTY.md](THIRD-PARTY.md#gta-vice-city-through-revc)). AVP Play builds the game with that project and only adds
  the way in: the files from your own Steam purchase, the start window and settings of its other games, the
  performance panel and MetalFX.
- **[Team Beef](https://github.com/Team-Beef-Studios)** (DrBeef, Baggyg, Bummser) for
  [JKXR](https://github.com/Team-Beef-Studios/JKXR), the open-source VR engine for Jedi Outcast and Jedi Academy, and
  the OpenJK team it builds on. AVP Play builds both games with
  [its port to the Vision Pro](https://github.com/myMartek/JKXR) and adds the way in: the files from your own Steam
  purchase, the start window, the performance panel and the install – see
  [THIRD-PARTY.md](THIRD-PARTY.md#jedi-outcast-and-jedi-academy-through-jkxr).
- **[illixion](https://github.com/illixion)** for
  [LambdaVision](https://github.com/illixion/halflife-visionos): Half-Life running natively on the Vision Pro, the
  Xash3D-FWGS engine drawn on Metal through ANGLE, with hand-tracked weapons and a settings window of its own. AVP Play
  builds Half-Life with that project and only adds the way in: the files from your own Steam purchase, the start
  window of its other games, the PS VR2 Sense controllers, and each eye drawn from its true pose – named in
  [THIRD-PARTY.md](THIRD-PARTY.md#half-life-through-lambdavision).
- **Everyone who sent in a fix or a report** – the *Community Verified* games are their work,
  Demeo x Dungeons & Dragons: Battlemarked most recently.
  [qualiaware](https://github.com/qualiaware) sent the patches that give The Thrill of the Fight 2 its sound and
  let Maestro start without its add-ons.

## Legal

AVP Play is an independent open-source project. It is **not affiliated with, endorsed by or supported by Apple,
Meta, or the publishers of any game**. Apple Vision Pro, Meta Quest and the names of the games are trademarks
of their respective owners.

It is meant for one thing: playing games you have bought, on a headset you own. It contains no game content and
does not remove or bypass purchase checks – it asks Meta what you own and installs only that. Whether using
your purchases this way is permitted by the terms of the stores and games involved is for you to check; you use
this software at your own risk. See [LICENSE](LICENSE) (MIT) for the terms of this project itself.
