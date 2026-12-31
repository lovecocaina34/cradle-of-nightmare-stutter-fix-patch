# Runtime hooks

These Ruby modules are loaded by the installer after the game's native scripts unless noted otherwise. They are kept separate from the original game archive; they do not contain game assets or saves.

| Area | Files |
| --- | --- |
| Runtime compatibility | `cradle_diagnostic.rb` (preload), `cradle_performance.rb`, `cradle_language_picker.rb`, `cradle_steam_probe.rb` |
| Performance | `cradle_animation_cleanup.rb`, `cradle_resource_cleanup.rb`, `cradle_allocation_cleanup.rb`, `cradle_event_fastpath.rb` |
| Optional profiling | `cradle_runtime_diagnostics.rb`, `cradle_profiler.rb`, `cradle_audio_profiler.rb`, `cradle_heap_study.rb` |
| Player controls and UI | `cradle_mute.rb`, `cradle_skill_favorites.rb`, `cradle_item_sort.rb`, `cradle_title_controls.rb` |
| Save/mod compatibility | `cradle_mod_loader.rb`, `cradle_save_transfer.rb` |

See [READMEAI.md](../READMEAI.md) for design details and troubleshooting. The generic outfit loader's manifest format is in [MODS.md](../MODS.md). Installer load order is defined in [Install.ps1](../Install.ps1); do not rename hooks independently.
