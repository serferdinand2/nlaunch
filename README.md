# Nosgoth on Apple silicon Macs

Play **Nosgoth** with the **[Nosgoth Community Mod](https://creftan.com/downloads/)** on an M-series Mac, online matches included. It uses Wine, Metal graphics and a few small fixes. No virtual machine, no CrossOver, no Windows license.

> **Status:** works and is played regularly on an M1 Pro with macOS 27.2.1. It's a set of scripts and a step-by-step guide, not a one-click installer.

**[→ Installation guide](docs/GUIDE.md)** · **[→ How it works](docs/HOW-IT-WORKS.md)**

## What you get

- **Online play:** community servers, private matches and bot matches all work.
- **Good speed:** 40–49 FPS on average per map in a 74-minute online session on an M1 Pro, in Quality mode on a 2560×1440 screen.
- **Mod updates:** checked and installed every time you start the game.
- **A normal Mac app:** double-click Nosgoth in Applications. Steam and Wine start by themselves and shut down when you quit.

## Why it needs more than Wine

Nosgoth is a 32-bit DirectX 9 game from 2015 that loads .NET code when it starts. On Apple silicon, that runs into four problems, and this repository has a fix for each one:

| Problem | Fix |
|---|---|
| 32-bit .NET programs crash under Rosetta ([Wine bug 58197](https://bugs.winehq.org/show_bug.cgi?id=58197)) | [`wow64cpu-patch`](tools/wow64cpu-patch), a small patch for Wine 11 |
| The mod's launcher doesn't run, and the game crashes without one | [`nlaunch`](tools/nlaunch), a launcher without .NET |
| Wine's own DirectX 9 runs at half the speed | DXVK on KosmicKrisp, connected by [`vkshim`](tools/vkshim) |
| Steam's sign-in window stays black | [`swhwrap`](tools/swhwrap), a wrapper for Steam's browser |

```mermaid
flowchart TB
    subgraph P[Starting the game]
        direction LR
        S[Windows Steam] -->|login ticket| N[nlaunch] --> G[Nosgoth + mod]
        U[update_mod.py] -->|mod files| G
    end
    subgraph V[Drawing it]
        direction LR
        D[DXVK] -->|Vulkan| K[vkshim + KosmicKrisp] --> M[Metal]
    end
    P -->|DirectX 9| V
```

## What you need

- A Mac with Apple silicon and **macOS 26 or newer** (KosmicKrisp needs it)
- 16 GB of memory recommended: the game has used up to 6.8 GB
- About 12 GB of free space
- **Nosgoth in your own Steam library.** It's no longer in the store, so this only works if you already have it.
- [Go](https://go.dev/dl/) and Apple's command line tools, to build the helper programs

## Quick look

The [guide](docs/GUIDE.md) has every step. Once it's set up, this starts the game:

```bash
~/Games/Nosgoth/play.sh
```

Or make a Nosgoth app in your Applications folder, once, and start it from there:

```bash
~/Games/Nosgoth/tools/app/build.sh
```

## Known limits

- **The main menu is slow (5–8 FPS).** Its background blur is very heavy under Rosetta. Matches aren't affected.
- **Short freezes still happen,** mostly while a map loads or the first time something appears.
- **Use the borderless window, not exclusive fullscreen.** `play.sh` sets this up for you.
- **Only Wine Stable 11.0_1 is supported.** The patch checks for that exact file and leaves any other version alone.
- **Tested on one Mac so far.** If you try another model, please open an issue and say how it went.

## What's in this repository

| Path | What it does |
|---|---|
| `play.sh` | Starts Steam, updates the mod and starts the game |
| `steam.sh`, `repair-steam.sh` | Start Windows Steam, or restore its original browser |
| `tools/nlaunch` | The launcher: gets the Steam login ticket and starts the game |
| `tools/wow64cpu-patch` | The Wine patch, and `tools/smctest` to check it |
| `tools/vkshim` | Connects Wine and DXVK to KosmicKrisp |
| `tools/swhwrap` | Makes Steam's sign-in window visible |
| `tools/update_mod.py` | Downloads and checks the mod's files |
| `tools/set_display.py` | Sets the borderless window to your screen's size |
| `tools/watch_game.sh` | Records performance, and closes Steam and Wine after the game |
| `tools/share_log.py` | Makes a log without personal details, for bug reports |
| `tools/app` | Builds the Nosgoth app |

There are no game files, mod files or ready-made programs here. You download those from their original sources and build the rest yourself.

## Credits

- The **Nosgoth Community Mod** team, for keeping the game alive
- [Wine](https://www.winehq.org/) and [Gcenx's macOS builds](https://github.com/Gcenx/macOS_Wine_builds)
- [DXVK](https://github.com/doitsujin/dxvk) and [Sikarugir's gplasync build](https://github.com/Sikarugir-App/dxvk)
- [KosmicKrisp](https://docs.mesa3d.org/drivers/kosmickrisp.html), part of Mesa, in [Sikarugir's build](https://github.com/Sikarugir-App/mesa-kosmickrisp)
- [steam-on-m1-wine](https://github.com/notpop/steam-on-m1-wine) by notpop, which `swhwrap` is based on ([MIT license](tools/swhwrap/LICENSE))

This is an unofficial fan project. It isn't connected to Square Enix, Psyonix, Valve or the mod team. Nosgoth and its artwork belong to their owners.
