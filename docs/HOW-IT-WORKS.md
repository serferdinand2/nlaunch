# How it works

Notes for developers: what breaks on Apple silicon, why, and what each tool here does about it.

## Overview

| Layer | What's used |
|---|---|
| CPU | Rosetta 2 translates x86 code. Wine's "new WoW64" mode runs the 32-bit game inside a 64-bit process. |
| Windows | Wine Stable 11.0_1 (Gcenx), with a patched `wow64cpu.dll` |
| Graphics | Direct3D 9 → DXVK 3.2.1 gplasync → Vulkan → `vkshim` → KosmicKrisp → Metal |
| Game | Steam build 1037481 (app 200110), DirectX 9, 32-bit, plus the Community Mod |

## 1. Rosetta and 32-bit JIT code: `wow64cpu-patch`

**Symptom:** 32-bit .NET programs crash under Wine on Apple silicon ([Wine bug 58197](https://bugs.winehq.org/show_bug.cgi?id=58197)). Nosgoth loads .NET code at startup through `PhosphorousLauncherLoader.dll`, so it crashes too.

**Cause:** Wine switches from 32-bit to 64-bit code with a far jump. If 32-bit code has rewritten code that already ran, as any JIT does, Rosetta can run the target of the next far jump in 32-bit mode. The 64-bit instructions are then decoded wrongly and the program crashes in `syscall_32to64`. The return jump can fail the same way.

**Fix:** each jump now lands on a small stub that checks which mode it's really in, using bytes that mean different things in each mode:

```
31 d2        xor edx,edx
42 85 d2     64-bit: test edx,edx            -> zero flag set
             32-bit: inc edx; test edx,edx   -> zero flag clear
```

In the wrong mode, the stub repeats the switch. In the right one, it continues to the original code. `patch_guard.py` covers 32→64-bit and `patch_guard2.py` the way back. `patch.sh` applies both, and only to the exact DLL they were written for.

**Reproducing it:** `smctest.exe same 20000` rewrites and runs a small function, then makes a system call, 20,000 times. Unpatched, it crashes or hangs. Patched, it prints `ok same 20000`. It doesn't need .NET or the game, so it may be useful for a proper fix in Wine.

## 2. Starting the game without the .NET launcher: `nlaunch`

`nlaunch` is a small 32-bit Go program that does what the mod's launcher does when you press **Launch**:

1. Calls `SteamAPI_Init` and `GetAuthSessionTicket` in the game's `steam_api.dll`.
2. Starts `nosgoth.exe -useallavailablecores -nosurvey -steam -eims=<ticket in hex>`.

It also does one thing that isn't obvious. At startup, the game opens the pipe `\\.\pipe\<its process ID>cout` and uses it as its standard output. The launcher is expected to create that pipe. Without it, the game's standard output becomes an invalid handle. Real .NET ignores that, but Wine Mono's `System.Console` throws an exception and the game closes.

So `nlaunch` starts the game suspended, creates the pipe, resumes the game and copies the output to `logs/game.log`.

## 3. Mod updates: `update_mod.py`

This follows the launcher's rules, using the manifest at `https://api.nosgoth.rip/manifest`:

- A missing file is downloaded.
- A mandatory file with a different SHA-256 is replaced, and the original is saved once in `mod/originals`.
- Other files are left alone, which is why changes to `BCMPMod.ini` survive.

The manifest must come over HTTPS, redirects included. Every download is checked against its SHA-256, and a file without a valid one is refused. Requests use the launcher's user agent, `NosgothLauncher`.

## 4. Graphics: DXVK, `vkshim` and KosmicKrisp

Wine's own Direct3D 9 goes through OpenGL and was limited by a single busy thread: a median of 31 FPS in training, against 63 with DXVK at the same settings.

KosmicKrisp is a plain Vulkan driver, while Wine expects to load MoltenVK. `vkshim` is built as `libMoltenVK.dylib` and fills the gaps:

- **Entry points:** it exports `vkGetInstanceProcAddr`, `vkGetDeviceProcAddr` and `vkCreateMetalSurfaceEXT`, which Wine looks up by name.
- **Vulkan version:** Wine creates a Vulkan 1.0 instance but calls newer functions through it. KosmicKrisp returns nothing for those, and Wine then crashes while holding its display lock. The shim always asks for Vulkan 1.3.
- **Wireframe:** DXVK won't start without `fillModeNonSolid`, which KosmicKrisp doesn't have. The shim reports it as supported, and removes it again when the device is created. A game that really draws wireframes would look wrong; Nosgoth hasn't shown a problem.
- **Logging:** FPS, graphics memory, and every pause over 0.3 seconds with the number of pipelines compiled in it.

### Why the gplasync build

KosmicKrisp doesn't keep compiled pipelines between runs, and each one takes about 0.2 seconds. With regular DXVK, a first match on a new map had 88 pauses, 125 seconds in total, 110 of them spent compiling. The gplasync build compiles in the background, so a new effect can appear a moment late instead of freezing the game. The first match with it, on a different map, had 22 pauses and 31 seconds, mostly while loading.

In our tests this only helped in a window. Exclusive fullscreen still froze.

### Why a borderless window

Wine can't change the Mac's resolution, so fullscreen at any other size puts the mouse in the wrong place. `set_display.py` uses the game's borderless mode at the screen's full size, and has the game draw 1080 lines and scale them up.

## 5. Steam's sign-in window: `swhwrap`

Steam's built-in browser draws a black window under Wine here. `swhwrap` takes the place of `steamwebhelper.exe` and starts the original with `--disable-gpu`. It's a Go port of the wrapper from [steam-on-m1-wine](https://github.com/notpop/steam-on-m1-wine). `steam.sh` puts it back if Steam restores its own file.

## Measurements

M1 Pro, 16 GB, macOS 27.2.1, 2560×1440 borderless drawn at 75%, gplasync build:

| Session | Average FPS per map | Memory peak |
|---|---|---|
| Online, 74 minutes, five maps | 40–49 | 6.8 GB |
| Local maps, 79 minutes, four maps | 33–42 | 6.7 GB |

In the online session the game used about 2.8 CPU cores on average. The main menu runs at 5–8 FPS because its background blur rebuilds its geometry with x87 floating-point code every frame, which is slow under Rosetta. We found no setting that turns it off.

## For the mod team

Three things on the mod's side would make Macs, and probably Linux, much easier to support:

1. **The frame limiter hook (`TickLimitMode`)** crashes the game at startup under Wine, so everyone has to set it to `0` by hand. Skipping it under Wine would fix that. Wine can be detected by looking for `wine_get_version` in `ntdll.dll`.
2. **A launcher option without .NET.** [`nlaunch`](../tools/nlaunch/main.go) shows that little is needed: a Steam ticket, the command line and the `cout` pipe.
3. **The installer** (Inno Setup 6.1.2) crashed in our setup. That was with a different Wine version, before the patch above, so it may work now. `update_mod.py` gets by without it.
