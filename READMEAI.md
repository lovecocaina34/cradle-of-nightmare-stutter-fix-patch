# Cradle of Nightmare — mkxp-z Smooth Patch

An **unofficial Windows compatibility and performance patch** for *Cradle of Nightmare: Flowers to you* (English Steam version 3.0.0, App ID 3469850). It runs a locally owned copy of the game on the open-source mkxp-z runtime, rather than the original older RPG Maker VX Ace runtime.

This is a **beta** patch, not an official release. It does not contain the game, its scripts archive, images, audio, DLLs, executable, or mkxp-z. You must own and install the original game yourself, and **download and extract mkxp-z yourself**.

## What it fixes

- Reduced tile traversal stutter observed with the original runtime; the replacement build runs at approximately 60 FPS on the test PC.
- Conservative lighting and HUD update optimizations; off-screen sprite culling (experimental).
- Native fullscreen and window management, bicubic screen scaling, and bilinear bitmap scaling. Alt+Enter toggles fullscreen.
- Compatibility fixes for the language selector, obsolete fullscreen/F12 hooks, and zero-sized bitmaps.
- The missing party step-counter writer, which previously caused recurring script exceptions. The existing event scripts are left intact.
- Removes zero-reference animation entries only after the original animation bitmap has already been disposed (experimental).
- Built-in local 16-bit PCM conversion of the ten high-bit-depth WAV sound effects, enabled by default. No FFmpeg or other external audio tools are required, and no audio is downloaded or distributed.
- Preserves the game's original Steam API integration. Steam playtime and an actual achievement unlock have been observed on the test build; the overlay rendered when launched from Steam using the launch option below.

The installer validates the original SHA-256 and applies only six exact script edits. Additional Ruby compatibility hooks are separate files. The original Steam folder is never patched in place.

## Requirements

1. A legitimate Steam installation of the **English 3.0.0** game. Other releases, languages, and modified script archives are not supported. The original `Data/Scripts.rvdata2` must have SHA-256 `87f622f241e532b536387cadafd53cfcbb7085732b13b57db4627c0e2a13cf52`.
2. [PowerShell 7](https://github.com/PowerShell/PowerShell/releases) (`pwsh`) on Windows.
3. Download and extract the **Windows i686 (32-bit)** mkxp-z build yourself from the [official mkxp-z GitHub Actions](https://github.com/mkxp-z/mkxp-z/actions). The tested build is [mkxp-z.windows.cross.i686.dev-a8f9d9e](https://github.com/mkxp-z/mkxp-z/actions/runs/44971132051/artifacts/14737077062) from [workflow run 44971132051](https://github.com/mkxp-z/mkxp-z/actions/runs/44971132051); GitHub may require a free signed-in account to download an artifact. Extract the full artifact, including `mkxp-z.i686.exe`, `stdlib` and `scripts/preload`. Tested executable SHA-256: `233170c03b2c3b3e31b644ecfbe1a528e9a956bb6a82d283899d7e45fcd10695`. The 32-bit runtime is necessary for the original 32-bit Steam API. An explicit `-AllowUntestedRuntime` flag permits other i686 builds at your own risk if the artifact has expired.
4. At least 3 GB of free disk space for a separate copy of the game, and a Steam account that owns the game.

## Installation

Download `Install.ps1` from this repository and review it. Close any running copy of the game before installing. Open PowerShell 7 in the folder containing the script. Substitute your own actual Steam game folder and extracted mkxp-z folder. The destination **must not already exist** and must be separate from both sources.

First verify without writing game files:

```powershell
./Install.ps1 `
  -GameRoot 'C:\Program Files (x86)\Steam\steamapps\common\CRADLE OF NIGHTMARE' `
  -MkxpRoot 'C:\Downloads\mkxp-z-i686' `
  -VerifyOnly
```

If verification succeeds, install a separate copy:

```powershell
./Install.ps1 `
  -GameRoot 'C:\Program Files (x86)\Steam\steamapps\common\CRADLE OF NIGHTMARE' `
  -MkxpRoot 'C:\Downloads\mkxp-z-i686' `
  -Destination 'C:\Games\CradleSmooth'
```

Use `-FreshSaves` to start without copying the existing Steam installation's local Save folder. Otherwise the installer copies those saves into the separate directory; thereafter the two installations have **separate save files**. Steam Cloud may not synchronize the separate save directory. Back up saves manually when switching builds. No files in the installed Steam game or its original save folder are overwritten.

The installer automatically converts incompatible integer PCM WAV sound effects to 16-bit PCM, preserving channel count, sample rate and duration. This reduces bit depth and removes unneeded WAV metadata; no FFmpeg installation is necessary. Use `-SkipAudioFix` only if you knowingly want to leave those files unconverted.

The installer prints the appropriate Steam launch option. If you want the more conservative build without experimental sprite culling and animation cleanup, add `-DisableExperimentalFixes`. If installation fails, investigate the error and choose a fresh destination; the source game remains untouched.

## Steam overlay and achievements

1. In Steam, right-click **Cradle of Nightmare: Flowers to you** → **Properties** → **General**.
2. Ensure **Enable the Steam Overlay while in-game** is on.
3. Paste the launch option printed by the installer. For the example above:

```
"C:\Games\CradleSmooth\en_us\Game.exe" %command%
```

4. Press Steam's normal **Play** button. The optimized window should open and Steam should track the official game. Shift+Tab should bring up the overlay (the overlay renderer and in-game notification were verified on the test PC).

Launching the executable directly can initialize the graphics device before Steam attaches its overlay. Using the official Steam library entry is recommended. The original Steam API DLL is copied locally from your owned game; there is no patched Steam DLL, achievement unlocker or license bypass.

## Rollback / uninstall

Close the game, clear its Steam Launch Options field, and launch as usual to return to the original version. Back up any saves you want to keep from the separate copy, then remove that copy yourself using File Explorer. If you no longer want mkxp-z, remove your extracted runtime separately. The patch never changes the original Steam installation, and it does not install or uninstall the runtime for you.

## Known limitations

- This is an unofficial experimental port. Combat, exploration and Steam unlocks were observed, but not every map, event or ending has been tested. Off-screen sprite culling and animation cleanup should be treated as experimental; the latter has not yet been verified in a full gameplay session.
- Plugging in/unplugging a headset or switching the Windows default audio output while the game is running may leave audio silent until restart. This is a native audio-device handling issue and is **not fixed** here. Select the desired output before opening the game.
- The game uses its original 60 FPS timing; no forced higher frame rate, skipped event logic, or broad exception suppression was added.
- Steam updates that change the original script archive require a new version of this patch. Do not bypass the hash checks for game versions. No claims of universal performance improvement are made.

## Credits and license

- The game and all its content belong to its respective creators. This project is unaffiliated with them and Valve.
- [mkxp-z contributors](https://github.com/mkxp-z/mkxp-z) for the open-source runtime; users obtain it separately under its own license.
- [Grokitach's Cradle of Nightmare Android port](https://github.com/Grokitach/Cradle-Of-Nightmare-Flowers-to-You-Android-Launcher) for the lighting optimization investigation that inspired the local patch.
- The installer and original patch logic are licensed under GPL-2.0-only; this license does not apply to game files or to separately obtained dependencies.

Report reproducible bugs with the Steam game version, mkxp-z build, and a description of the relevant action. **Do not upload game assets, save files, or account data.**

