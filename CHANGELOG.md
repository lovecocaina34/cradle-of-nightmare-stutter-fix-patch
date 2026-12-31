# Changelog

## v2.4-preview — 2026-12-31

- F1 control and settings hub; original mkxp-z settings retained. Title footer simplified to F1, F8 and Alt+Enter.
- Authorized, scoped Red Trial quest/outfit and removed secret rooms bundled by default; no historic Steam depot download needed. Permanent activation is optional, explicitly confirmed on the title screen and shared between languages.
- Installer validates the eight restoration files (about 127 KiB); no unrelated game data or audio assets are bundled.
- F7 refuses exports from restored rooms and their affected entrance maps; restored outfit and item references are sanitized for vanilla exports.

## v2.3-preview — 2026-12-31

### Added
- F6 skill favourites in skill, combat and attunement lists; a compact gold star marks favourites. Per-character preferences are shared between languages.
- Tab sorting in Items and Equip: default ordering or newest acquired first. Actual inventory gains are recorded per save; unequipping and storage withdrawals do not mark items as new.
- F7 title-screen-only save import/export with backups, validation and cosmetic-mod cleanup. Export strips patch-only item sorting metadata.
- Default installation into a separate SmoothPatch folder inside the original Steam game directory; normal-user permissions are preserved.
- Updated localized control footer.

### Performance and compatibility
- Long-session optimizations: reduce repeated evaluation of verified stock event scripts and zero-valued parameter formulas; retain original event behavior.
- Additional heap, frame-timing and native-memory diagnostics for investigation.
- Outfit loader compatibility refinements, including missing-mod and save cleanup.

### Validation
- Isolated native-engine tests passed in English and Simplified Chinese for skill favourites, all seven inventory categories, equipment sorting and save serialization/export.
- Existing saves were left unchanged during local deployment. Extended live-play, bilingual Steam integration and real audio-device switching remain areas for testing.

## v2.2-preview — 2026-12-29

- Bundled verified mkxp-z runtime with complete corresponding source available as a release asset.
- Bilingual language launcher, game-only F8 mute, fullscreen controls.
- Tile-stutter, animation/resource cleanup and allocation improvements.
- Local WAV and optional compressed sound-effect compatibility/latency repairs.
- Optional diagnostic logging and data-only experimental outfit loader.

See the [releases](https://github.com/lovecocaina34/cradle-of-nightmare-stutter-fix-patch/releases) for downloadable archives and version-specific notes.
