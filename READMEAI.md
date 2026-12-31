# Technical documentation - Cradle of Nightmare Smooth Patch

Unofficial Windows compatibility/performance patch for *Cradle of Nightmare: Flowers to you*, Steam App ID 3469850 (original English and Simplified Chinese Steam v3.0.0). The patch reconstructs changes from your own installed files. It includes the unmodified, separately licensed mkxp-z runtime and a small, authorized restoration bundle containing only the removed content. No full game database, audio assets, saves, or Steam DLLs are distributed.

## Contents

- [Setup and runtime](#quick-setup)
- [Features and fixes](#what-it-fixes)
- [Advanced installation](#advanced-installation)
- [Optional restored content](#optional-restored-content)
- [Outfit mods](#experimental-outfit-mods-development-preview)
- [Save transfer](#save-transfer-f7)
- [Steam and troubleshooting](#steam-integration-and-troubleshooting)
- [Uninstall](#uninstall)
- [Credits and license](#credits-and-license)

See [CHANGELOG.md](CHANGELOG.md) for version history.

## Quick setup

See [README.md](README.md). The installer validates both original script archives and the tested 32-bit engine. It installs a separate copy in `<Steam game folder>\SmoothPatch` by default; a timestamped subfolder protects any previous installation. Interactive Setup can choose a different parent folder. It reserves a new directory and verifies normal-user write access before copying. If Windows denies creation under Steam, an optional UAC helper creates only the new SmoothPatch child and grants the requesting user Modify access on that child only (not the Steam game directory). The rest of Setup and the game run as the original user. Existing original Steam saves are copied once. Both localized editions in the patch share the same separate `Save` directory; back up important saves before switching languages or moving them between installations. Steam Cloud tracks the original `Save` path; the separate patched save directory is not verified to synchronize. Use the F7 Save Transfer menu to explicitly export cleaned copies to the original folder for Steam Auto-Cloud; keep local backups of the modded originals. Do not rely on cloud restore for a modded save. Copy `Save`, `Mods`, and `RestoredContent` somewhere outside the game folder before uninstalling or deleting the patched game.

PowerShell 7 is required internally. Setup requires at least 4 GiB of free disk space (5 GB recommended). The launcher runs the reviewed local installer using a process-only execution-policy override; it does not change Windows policy. Install.cmd offers to install it with Windows Package Manager if needed. FFmpeg is needed only for the 48 compressed sound-effect optimizations; the installer offers to install it or allows those optimizations to be skipped. The ten incompatible high-bit-depth WAV files are normalized to 16-bit PCM with built-in code and do not require FFmpeg. No audio is downloaded.

### Tested runtime

- [Official mkxp-z GitHub Actions workflow](https://github.com/mkxp-z/mkxp-z/actions/runs/44971132051), [tested Windows i686 artifact](https://github.com/mkxp-z/mkxp-z/actions/runs/44971132051/artifacts/14737077062), build `mkxp-z.windows.cross.i686.dev-a8f9d9e`.
- The tested archive is bundled and extracted automatically into a temporary directory. Setup checks the original archive digest and executable digest. No separate runtime download or GitHub sign-in is required.
- Tested executable SHA-256: `233170c03b2c3b3e31b644ecfbe1a528e9a956bb6a82d283899d7e45fcd10695`.
- Advanced users may override the bundled build with `-MkxpRoot`. Other 32-bit builds are untested: use the advanced `-AllowUntestedRuntime` switch only if willing to test compatibility. Do not bypass original game version verification. The original Steam API is 32-bit.

## What it fixes

- Tile-traversal stutter and conservative lighting/HUD optimizations.
- Native window and fullscreen resizing with smooth scaling; Alt+Enter toggles fullscreen. The localized title footer lists F1 Controls & Settings, F8 mute, and Alt+Enter fullscreen. F1 lists the remaining shortcuts and includes the original mkxp-z settings as an option. The old graphic is covered only in its shortcut-text region by a disposable overlay.
- F8 toggles only the patched game's Windows audio sessions, preserving playback position and the original volume settings. The hook ignores shared/non-game sessions and displays a mute status indicator. Development tests verified the input and state logic with simulated audio sessions; real output-device verification is still pending.
- Compatibility fixes for zero-sized bitmaps, legacy fullscreen/key hooks, and language selection.
- F6 toggles the highlighted skill/spell as a local, per-character favourite in skill lists (including combat and attunement). Gold star badges mark favourites. Native skill filtering and cooldown processing still run first; a stable partition moves existing favourites ahead of other abilities without changing costs, eligibility, or equipment. Preferences are stored separately from game saves in `SkillFavorites.txt`, shared by both languages. Back up this file when reinstalling if desired.
- Tab toggles native Default / Recently acquired sorting in the Items and Equip scenes. Only actual increases in party inventory update a per-item monotonic acquisition sequence, keyed separately by item/weapon/armor ID. Unequipping and storage withdrawals do not count as acquisition; inventory caps and native category/equipment filters are unchanged. Unknown acquisition ages keep their original relative order below tracked items. Primitive history and mode are stored in the game save; F7 vanilla export removes these fields and inactive mod armor IDs are purged by the mod loader.
- Missing step-counter writer (recurring script exceptions); disposed animation-reference cleanup, resource lifecycle cleanup and allocation reduction.
- Long-session preview: skip recompiling exact zero-valued parameter formulas and reuse compiled instances of a small fingerprint-verified set of stock achievement/recipe event programs. The original programs still execute every time, with current game state, and all non-whitelisted scripts retain the original interpreter. An isolated save benchmark with mocked Steam calls showed a substantial reduction in retained Ruby VM call-cache objects; extended live-play validation is pending.
- Local 16-bit PCM conversion of incompatible WAV effects without external tools.
- Optional local decode of 48 problematic OGG/MP3 effects per language into 16-bit PCM WAV. In a test on the development PC, median first-load time dropped from 51.47 ms to 0.44 ms; all 48 fit the 16.67 ms frame budget. Benchmarks measure engine call time, not audible latency. Sample rate and channels are preserved; files grow by roughly 6.6 MiB per edition.
- Opt-in diagnostics for frame timing, heap/resources and audio calls. These are disabled by default so the production patch does not collect routine logs. Enable with `-EnableDiagnostics`; optional offline audio metadata uses ffprobe if available.

## Optional restored content

The historical Red Trial quest, Fairy Scale Powder, and two removed rooms are included in the patch as a small, authorized restoration bundle (about 127 KiB). There is no historical-depot download requirement. From the title screen, press F1 and select **Enable restored content** to make a permanent opt-in for both languages. Until confirmed, the original game behavior is unchanged.

The installer checks every bundled resource against its SHA-256 checksum. Activation validates the existing game's database IDs, old map IDs, quest switches, event slots and changed tiles. See [RESTORED-CONTENT.md](RESTORED-CONTENT.md) for details and [the asset notice](restored-content/ASSET-NOTICE.md) for credits and scope.

## Advanced installation

If you prefer command-line installation, start PowerShell 7 in the extracted patch folder:

```powershell
./Install.ps1 -GameRoot 'C:\Program Files (x86)\Steam\steamapps\common\CRADLE OF NIGHTMARE' -VerifyOnly
./Install.ps1 -GameRoot 'C:\Program Files (x86)\Steam\steamapps\common\CRADLE OF NIGHTMARE' -Destination 'C:\Games\CradleSmooth'
```

- `-GameRoot` is optional if Steam is detected.
- `-MkxpRoot` is an optional advanced override; the bundled runtime is the default.
- `-Destination` must be a new folder: either the direct `SmoothPatch` child of the original game (or a timestamped `SmoothPatch-yyyyMMdd-HHmmss` child), or a separate folder that does not overlap the game, runtime or patch download. Default: `<Steam game folder>\SmoothPatch`.
- `-SkipLatencyFix` skips the optional FFmpeg-dependent compressed-audio optimization only.
- `-SkipAudioFix` skips all audio conversions (not recommended).
- `-FfmpegPath` sets the location of a separately installed ffmpeg.exe.
- `-FreshSaves` creates an empty Save folder.
- `-DisableExperimentalFixes` disables experimental sprite culling, animation/resource cleanup and allocation hooks while retaining the step writer.
- `-EnableDiagnostics` enables optional profiling at startup.
- `-EnableLightDiagnostics` records frame intervals, cache/heap counters and event-fastpath metrics locally without expensive full-heap enumeration, detailed audio tracing or forced garbage collection. It writes a per-launch log in each edition's `diagnostics` folder. Remove `cradle-profile-lite.txt` to disable it.
- `-NoShortcut` skips desktop shortcut creation (useful for test installs).

The original English archive SHA-256 is `87f622f241e532b536387cadafd53cfcbb7085732b13b57db4627c0e2a13cf52`. The Simplified Chinese archive SHA-256 is `d29567a9f72663bae37dd58838f8a059b9199f368efbb66fb81d96668f18b777`. All edits are validated per script. No original game files are modified; partial installs remain in a staging folder if setup fails.

## Experimental outfit mods (development preview)

The optional data-only outfit loader registers cosmetic Outerwear items from the
shared `Mods` directory. See [MODS.md](MODS.md) for the format and save
compatibility precautions. No commercial game assets are bundled with the
generic loader. Dialogue overrides are explicit, per-language, and limited to
recognized player messages; option text and event branching are unchanged.

## Save transfer (F7)

Only the title screen supports the modal F7 menu; no map events or battle actions advance while it is open. Only saved slots on disk are transferred. Close the original game first. The original location is read from the local install manifest; only `Save001.rvdata2` through `Save064.rvdata2` are eligible. Both language editions share the same saves. The menu requires confirmation, validates every source record before publishing any destination, backs up replaced files under `SaveTransferBackups`, preserves unmatched slots, and attempts rollback on a failure. It refuses unknown mod references and oversized/unsupported saves (32 MiB per file, 128 MiB changed batch). Use trusted local saves only.

Export strips the data-only loader's reserved outfit IDs (10000–10999) from inventory, new-item records, equipment and other `Game_BaseItem` references; strips loader and item-sort metadata, restores known custom graphic aliases, and neutralizes preview imagery of affected saves. It retains the three-record save format, native progress, stats and story state, untouched source saves, and native preview/header data for unaffected saves. It does not support arbitrary external Ruby mods or custom save formats. No mod files are copied. Import copies original files after validation rather than changing original saves. Back up the transfer backup folder independently before deleting the patch. Exported files go to the original Steam Cloud directory; actual upload requires Steam Cloud enabled and normal Steam launch/exit, and live upload still requires verification.
## Steam integration and troubleshooting

Use the launch option printed after install (also saved as `Steam Launch Option.txt`). The launcher selects a language before starting mkxp-z, preserves Steam's environment, and stays alive until the game exits. The original Steam API DLL is copied from the owned game; no achievement unlocker, license bypass or patched Steam DLL is included.

The earlier single-language build demonstrated Steam playtime, an actual achievement unlock and overlay rendering. Full Steam overlay/achievement and cross-language save compatibility with this bilingual launcher need live verification. If the overlay does not attach via the language launcher, try the direct launch option `"FULL_PATH\en_us\Game.exe" %command%` or the corresponding `zh_cn` executable. Launch from Steam and ensure Steam Overlay is enabled.

- If switching your Windows audio output (for example, plugging in a headset) causes silence, restart the game. Native audio device switching is not fixed.
- This is an experimental compatibility port. Not every event or ending is tested.
- The game's original 60 FPS timing is respected. No forced higher frame rate or broad exception suppression.
- If Steam updates the script archive, wait for a compatible patch. Do not force installation.
- For bugs, report the game/runtime versions, action that reproduces the issue, and relevant diagnostic logs (redact personal paths). Do not share game assets or saves.

## Uninstall

Close the game, clear Steam Launch Options, and use Steam Play to return to the original. Back up the patch's separate `Save` and `Mods` folders outside the game before uninstalling the Steam game or deleting the patched installation. Cloud syncing of the patch saves is not verified. Steam may leave untracked patch files behind; delete the remaining patch folder manually if desired. Clear stale launch options/shortcuts after deleting the patch. The temporary runtime extraction is cleaned up automatically.

## Credits and license

- Original game and content belong to their respective creators; this unofficial project is unaffiliated with them and Valve.
- [mkxp-z contributors](https://github.com/mkxp-z/mkxp-z) for the unmodified open-source runtime, bundled under its own GPL version 3 license.
- [Grokitach's Cradle of Nightmare Android port](https://github.com/Grokitach/Cradle-Of-Nightmare-Flowers-to-You-Android-Launcher) for the lighting optimization investigation that inspired the local patch.
- Installer and original patch logic: GPL-2.0-only. This does not license the original game files or the separately licensed runtime and dependencies.


### Runtime source and redistribution

The bundled Windows i686 runtime is an unmodified official mkxp-z build (exact commit a8f9d9ee331034b7778d0f6c3a5603de8b87388f). The same release must also provide the matching complete upstream source distribution **mkxp-z.source-with-dependencies.dev-a8f9d9e.tar.zst** at no additional charge. Players do not need to download source to install. The binary and source digests were checked against the official workflow artifacts, and the pinned dependency sources/patches were checked against upstream build recipes. See [corresponding source](vendor/mkxp-z/CORRESPONDING-SOURCE.md), [third-party notices](vendor/mkxp-z/THIRD-PARTY-NOTICES.md), the engine LICENSE.txt and THIRD-PARTY-NOTICES.zip. Installer code is separate from the engine executable.
