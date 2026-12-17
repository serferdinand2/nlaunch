# Installation guide

This sets up Nosgoth with the Community Mod on an Apple silicon Mac. Run the steps in order, in Terminal. Everything goes in `~/Games/Nosgoth`; the scripts expect that exact folder.

**What has been tested:** building, patching, the graphics files, the mod updater and the app (steps 2–4, 7 and 9) were tried again in a clean folder, with the large downloads already on disk. Steps 5, 6 and 8 need a Steam account, so they're written down from the one Mac where this setup is in use. If a step doesn't match what you see, please open an issue.

1. [Prepare your Mac](#1-prepare-your-mac)
2. [Get the scripts and Wine](#2-get-the-scripts-and-wine)
3. [Patch Wine](#3-patch-wine)
4. [Add the graphics files](#4-add-the-graphics-files)
5. [Install Steam and sign in](#5-install-steam-and-sign-in)
6. [Install Nosgoth](#6-install-nosgoth)
7. [Install the mod](#7-install-the-mod)
8. [Play](#8-play)
9. [Make the app (optional)](#9-make-the-app-optional)

Then: [options](#options) · [troubleshooting](#troubleshooting) · [reporting a problem](#reporting-a-problem) · [uninstalling](#uninstalling)

## 1. Prepare your Mac

You need macOS 26 or newer. Install Rosetta and Apple's command line tools:

```bash
softwareupdate --install-rosetta --agree-to-license
xcode-select --install
```

Then install [Go](https://go.dev/dl/) (1.22 or newer) and check that it works:

```bash
go version
```

## 2. Get the scripts and Wine

```bash
git clone https://github.com/serferdinand2/nlaunch.git ~/Games/Nosgoth
cd ~/Games/Nosgoth
mkdir -p downloads wine-stable
curl -fL -o downloads/wine-stable-11.0_1.tar.xz \
  https://github.com/Gcenx/macOS_Wine_builds/releases/download/11.0_1/wine-stable-11.0_1-macos-x64.tar.xz
echo "b50dc50ec7f41d58b115a6b685d4d1315ba3c797bd3aa0f49213f2703cb82388  downloads/wine-stable-11.0_1.tar.xz" | shasum -a 256 -c
tar -xJf downloads/wine-stable-11.0_1.tar.xz -C wine-stable
```

The checksum line must end in `OK`. This copy of Wine stays in this folder and doesn't affect any other Wine on your Mac.

Build the helper programs:

```bash
./tools/build.sh
```

## 3. Patch Wine

Patch Wine **before** you create its Windows folder, so that the folder gets the patched file:

```bash
./tools/wow64cpu-patch/patch.sh
source ./env.sh
wineboot -i && wineserver -w
```

If Wine asks to install Mono or Gecko, you can cancel it: this build already includes them.

Check the patch:

```bash
wine tools/smctest/smctest.exe same 20000
```

The last line should be `ok same 20000`. Without the patch, this test crashes or hangs.

## 4. Add the graphics files

```bash
curl -fL -o downloads/dxvk-v3.2.1-gplasync.tar.gz \
  https://github.com/Sikarugir-App/dxvk/releases/download/v3.2.1/dxvk-v3.2.1-gplasync.tar.gz
curl -fL -o downloads/kosmickrisp-x86_64.zip \
  https://github.com/Sikarugir-App/mesa-kosmickrisp/releases/download/20261128_1/kosmickrisp-x86_64.zip
shasum -a 256 -c <<'EOF'
a1725e14764eb28b7ed2429cad4c72104b0a55bd0e41e4eefc5c28fe4f3747e8  downloads/dxvk-v3.2.1-gplasync.tar.gz
9b9243d2ddbb1ad33604123cf83ea0470efd2febbfa0c3ee2c8157f9d2a6ba72  downloads/kosmickrisp-x86_64.zip
EOF
mkdir -p dxvk/async kosmickrisp
tar -xzf downloads/dxvk-v3.2.1-gplasync.tar.gz -C downloads
cp downloads/dxvk-v3.2.1-gplasync/x32/d3d9.dll dxvk/async/
unzip -o downloads/kosmickrisp-x86_64.zip libvulkan_kosmickrisp.dylib -d kosmickrisp
```

`kosmickrisp/` should now hold two files: `libvulkan_kosmickrisp.dylib`, and `libMoltenVK.dylib`, which `build.sh` made. The second isn't the real MoltenVK; it's the `vkshim` from this repository under the name that Wine looks for.

## 5. Install Steam and sign in

This is the Windows version of Steam. It runs separately from Steam for Mac.

```bash
source ./env.sh
curl -fL -o downloads/SteamSetup.exe https://cdn.cloudflare.steamstatic.com/client/installer/SteamSetup.exe
wine downloads/SteamSetup.exe /S
wine 'C:\Program Files (x86)\Steam\steam.exe' &
```

The last command makes Steam update itself (about 340 MB). It may crash or show a black window at the end, which is expected. When nothing more happens, stop it and start it again through the script, which puts the browser wrapper in place:

```bash
wineserver -k
./steam.sh &
```

Now the sign-in window should show up properly. Sign in with your password or the QR code, and leave **Remember me** ticked.

After you sign in, Steam's main window stays black. That's fine: the game only needs Steam running in the background.

Close Steam before the next step:

```bash
source ./env.sh && wineserver -k
```

## 6. Install Nosgoth

Steam's window is black, so you can't click **Install**. Use one of these instead.

### Option A: copy it from a Windows PC

The tested setup was made from a copied game folder. From the PC's `Steam\steamapps` folder, copy both of these to `~/Games/Nosgoth/prefix/drive_c/Program Files (x86)/Steam/steamapps/`:

- the folder `common\Nosgoth`
- the file `appmanifest_200110.acf` (we wrote this one by hand, but the PC's own should do the same)

Then let Steam check the files:

```bash
./steam.sh -silent &
sleep 60
source ./env.sh && wine 'C:\Program Files (x86)\Steam\steam.exe' steam://validate/200110
```

### Option B: let Steam download it

This small file tells Steam that Nosgoth needs an update, so it downloads the game (6.9 GB installed) by itself. We saw that download start, but didn't let it finish because we used option A.

```bash
SA="prefix/drive_c/Program Files (x86)/Steam/steamapps"
mkdir -p "$SA/common"
cat > "$SA/appmanifest_200110.acf" <<'EOF'
"AppState"
{
	"appid"		"200110"
	"Universe"		"1"
	"name"		"Nosgoth"
	"StateFlags"		"1026"
	"installdir"		"Nosgoth"
	"LastUpdated"		"0"
	"SizeOnDisk"		"0"
	"buildid"		"0"
	"BytesToDownload"		"0"
	"BytesDownloaded"		"0"
	"AutoUpdateBehavior"		"0"
	"AllowOtherDownloadsWhileRunning"		"0"
	"ScheduledAutoUpdate"		"0"
	"UserConfig"
	{
	}
	"InstalledDepots"
	{
	}
}
EOF
./steam.sh -silent &
```

### For both: check that it's done

```bash
grep 200110 "prefix/drive_c/Program Files (x86)/Steam/logs/content_log.txt" | tail -3
grep StateFlags "prefix/drive_c/Program Files (x86)/Steam/steamapps/appmanifest_200110.acf"
```

`StateFlags` is `4` when the game is fully installed.

## 7. Install the mod

You don't need the mod's Windows installer. `update_mod.py` gets the same files from the mod's own server and checks each one:

```bash
GAME="prefix/drive_c/Program Files (x86)/Steam/steamapps/common/Nosgoth"
printf '200110' > "$GAME/steam_appid.txt"
python3 tools/update_mod.py "$GAME"
```

It should end with `Verification complete. Ready to play.`

Then turn off the mod's frame limiter, which crashes the game at startup under Wine:

```bash
printf '\nTickLimitMode=0\n' >> "$GAME/Binaries/Win32/mods/BCMPMod.ini"
```

You only do this once. Mod updates leave your `BCMPMod.ini` alone.

## 8. Play

```bash
./play.sh
```

The first start takes longest. macOS may ask for access to your Documents folder, where the game keeps its settings: click **Allow**. The microphone is only for voice chat.

**Once you reach the menu the first time, quit and start the game again.** The game creates its settings file on the first start, and `play.sh` can only set up the borderless window after that. Without it, the mouse may not line up.

When you quit, Steam and Wine close by themselves after a few seconds.

## 9. Make the app (optional)

```bash
./tools/app/build.sh
```

This puts **Nosgoth** in Applications, with the icon from your own copy of the game. It shows progress while everything starts, and tells you if something goes wrong.

---

## Options

Put these in front of `./play.sh`, for example `KEEP_STEAM=1 ./play.sh`:

| Option | What it does |
|---|---|
| `KEEP_STEAM=1` | Leaves Steam running after you quit |
| `KEEP_DISPLAY=1` | Doesn't touch the game's display settings |
| `SHARE_LOGS=1` | Records more details and makes a log you can share. The game runs slower. |
| `PROFILE=1` | Takes CPU profiles, which makes the game stutter |
| `DXVK_HUD=` | Hides the FPS counter |
| `DXVK=0` | Uses Wine's own graphics: about half the speed, but good for comparing |

Anything after `./play.sh` goes to the game, for example `./play.sh -nosound`.

After each session, `logs/perf-summary.txt` shows the average FPS per map, plus CPU, memory and graphics load.

## Troubleshooting

| What you see | What to do |
|---|---|
| `SteamAPI_Init failed` in `nlaunch.log`, or the game never opens | Steam isn't signed in. Run `./steam.sh &`, sign in and try again. |
| Steam's sign-in window is black | Run `./repair-steam.sh`, then `./steam.sh &`. |
| The game closes right after starting | Check that `TickLimitMode=0` is in `BCMPMod.ini` (step 7) and that the test in step 3 passes. |
| `No adapters found` in `logs/game.log` | Both files must be in `kosmickrisp/` (step 4). Start the game with `play.sh`, not through `nohup` or `env`, because macOS then drops the library path. |
| The mouse is offset, or the window is off center | Quit and start again with `play.sh`, without `KEEP_DISPLAY=1`. |
| It worked before, and broke after you replaced Wine | The patch is gone. Repeat step 3, starting with `patch.sh`. |
| `Mod update failed` | The mod's server may be down. The details are in `logs/update.log`. |
| A private match says it can't connect | Try again a bit later, since you may get a different server. The server may need a restart on their side. |

`nlaunch.log` is in the game's folder. The rest are in `~/Games/Nosgoth/logs`.

## Reporting a problem

**Don't post files from `logs/` or the game's own logs.** They can contain your SteamID and login ticket. Make a cleaned log instead:

```bash
SHARE_LOGS=1 ./play.sh
```

Repeat the problem, then quit. The log appears in `share/`, without SteamIDs, names, tickets and local addresses. Have a quick look through it before you send it.

## Uninstalling

Move `~/Games/Nosgoth` and `/Applications/Nosgoth.app` to the Trash. The game's settings are in `~/Documents/My Games/Nosgoth`.
