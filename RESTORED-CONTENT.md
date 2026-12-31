# Optional restored content

Open **F1 — Controls & Settings** on the title screen. The original mkxp-z settings are under **Engine settings**.

The **Enable restored content** option restores Red Trial, its original Fairy Scale Powder / sheep quest, and the removed Dream of ■■■. The confirmation defaults to Cancel. Once enabled, the feature stays enabled for this installation (both languages and all patched saves). No toggle-off is provided.

## Installation

**No older Steam depot download is needed.** The patch bundles the authorized historical data and sprite (about 127 KiB). The regular installer verifies and provisions them automatically. Activation remains optional and disabled by default.

The bundle contains only the two deleted rooms, two restored items, two map metadata records, four quest events, and the Red Trial walking sprite. It does not contain game audio, a complete original database, or other existing game assets. All other resources come from the Steam game already installed by the player.

For existing compatible patched installations, close the game, update the patch hooks/configuration, then provision the bundle with PowerShell 7:

```powershell
./Provision-RestoredContent.ps1 -PatchRoot "PATH_TO_PATCH"
```

Activation checks the original game slots, switch names, map event IDs, and expected wall tiles before committing the flag. Neither the original installation nor saves are overwritten.

## Save transfer and backups

Keep the `RestoredContent` directory when backing up or migrating the patched installation; the `enabled` file preserves the opt-in. Do not delete the source files after opting in.

Before using F7 Export, leave the restored maps **and their two connected entrance maps**, then resave. Export removes restored outfit/item references and restores the stock player sprite. A save inside one of the affected maps is refused instead of risking an invalid vanilla save.

## Credit and assets

See [ASSET-NOTICE.md](restored-content/ASSET-NOTICE.md) for the scope and provenance of bundled assets. Restoration approach and quest documentation: [Yeongwonhan-Jeolmang / Cradle of Nightmare: Restored Content](https://github.com/Yeongwonhan-Jeolmang/cradle-of-nightmare-restored-content) (MIT). The patch does not replace the game's Scripts.rvdata2 with the other mod's archive.
