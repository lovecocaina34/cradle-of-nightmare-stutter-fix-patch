<p align="center">
<img width="460" height="215" alt="Cradle of Nightmare" src="https://github.com/user-attachments/assets/b1b5f1e6-f4be-472f-829c-5f59e550a814" />
</p>

# Cradle of Nightmare: Flowers to You — Smooth Patch

Unofficial **Windows performance and quality-of-life patch** for the Steam version of Cradle of Nightmare (RPG Maker VX Ace). Replaces the stock RGSS runtime with the open-source mkxp-z engine to improve frame pacing, reduce movement stutter and long-session lag, and fix window/fullscreen and audio compatibility issues.

**English and Simplified Chinese · Original Steam game required · Development preview**

## Download and install

**[Download the v2.3 preview patch](https://github.com/lovecocaina34/cradle-of-nightmare-stutter-fix-patch/releases/tag/v2.3-preview)**

1. Install the [original game on Steam](https://store.steampowered.com/app/3469850/Cradle_of_Nightmare_Flowers_to_you/). Tested with game v3.0.0. Allow about 5 GB of free disk space.
2. Download and extract `Cradle-Smooth-Patch-v2.3-preview.zip` (not the GitHub source-code ZIP).
3. Double-click `Install.cmd` and follow the prompts.
4. In Steam, open the game's **Properties > General > Launch Options**. Paste the launch option copied by Setup and enable Steam Overlay.
5. Press **Play** and select your language. A desktop shortcut is also available.

The tested mkxp-z runtime is included; no separate engine download or coding agent is required. Setup can install PowerShell 7 and optional FFmpeg with your approval. The original game remains unchanged. The default installation is a separate `SmoothPatch` folder inside the Steam game folder.

### Updating an existing patched installation

Close both games. **Back up your old patched `Save`, `Mods` and `SkillFavorites.txt`** before installing. Setup creates a new folder rather than overwriting a previous installation. Copy your backed-up files into the new patch folder and replace the Steam launch option with the new one. Keep your backup until you have confirmed your saves load. Old patched saves are not automatically migrated by Setup.

## Features

| Performance & compatibility | Quality of life |
| --- | --- |
| Smoother tile movement; conservative frame-pacing and long-session optimizations | F6 skill/spell favourites at the top of combat lists |
| Normal windowed/fullscreen play, without the stock resolution switch | Tab switches item and equipment sorting: default / recently acquired |
| Audio-file fixes and reduced first-play sound-effect delays | F8 game-only mute |
| Steam launch integration; English and Simplified Chinese | F7 save import/export; optional data-only outfit mod loader |
| Optional frame, memory and audio profiling for troubleshooting | Localized on-screen controls |

## Controls

| Shortcut | Action |
| --- | --- |
| Alt + Enter | Toggle fullscreen |
| F1 | Engine settings |
| F2 | FPS display |
| F6 | Toggle favourite on a highlighted skill or spell |
| F7 | Save Transfer (title screen only) |
| F8 | Mute / unmute game audio |
| F9 | Return to title |
| Tab | Switch sorting in Items and Equip menus |

Skill favourites are saved per character and shared between languages. Recent item sorting tracks actual new acquisitions after this update, follows each save, and leaves older items in their original order until acquired again. Neither feature changes item eligibility, cooldowns, stats or costs.

## Saves and mods

The two patched language editions share a separate `SmoothPatch/Save` directory. **Save before using F7.** On the patched title screen, use F7 to import original saves or export cleaned, vanilla-compatible copies back to the original game's save folder. Matching destination slots are backed up; unsupported mod data is refused. Steam Cloud can sync the original save path when enabled; the separate patched save folder is not automatically verified to sync.

For your own outfit mods, see [MODS.md](MODS.md). The loader is included, but no third-party game assets or mod packs are distributed.

To return to the original game, clear Steam Launch Options. Back up the separate patch data before deleting the patch or uninstalling the Steam game.

## Known limitations

- This is a development preview, not a fully tested replacement engine for every event and ending.
- Long-session performance improvements reduce known sources of accumulated lag, but do not guarantee that all slowdown is eliminated.
- Some audio differences may remain. If switching Windows audio output causes silence, restart the game.
- Steam overlay/achievements worked in an earlier single-language build; full verification with the bilingual launcher is pending.
- If Steam updates the original game, wait for compatibility verification rather than bypassing installer checks.

## Documentation

- [Technical documentation (READMEAI)](READMEAI.md) — architecture, installation details, troubleshooting, diagnostics and credits.
- [Changelog](CHANGELOG.md) — changes by release.
- [Mod loader guide](MODS.md) — create and install your own data-only cosmetic outfits.
- [Issues](https://github.com/lovecocaina34/cradle-of-nightmare-stutter-fix-patch/issues) — report bugs with the game version, patch version, and reproduction steps. Please do not share saves or game assets.
- [Runtime source and licenses](vendor/mkxp-z/CORRESPONDING-SOURCE.md) — GPLv3 mkxp-z and matching complete source; patch logic is GPL-2.0-only.

### Maintainer note

This is a community project built with AI coding assistance (Codex). I'm not a developer, and feedback is always welcome! The goal is to help other Cradle players enjoy smoother gameplay while preserving the original game.
