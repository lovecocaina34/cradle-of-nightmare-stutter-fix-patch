# Experimental outfit mods

This loader is data-only: it never executes Ruby supplied by a mod. Mods are
optional, local, and separate from the original game. Both language editions
use the same `Mods` folder, beside `CradleLanguageLauncher.exe`. On a default new install, use Steam > Manage > Browse local files, then open `SmoothPatch/Mods`. Back up both the patch's `Mods` and `Save` folders before uninstalling the original Steam game.

## Installing and removing an outfit

1. Close the game. Copy an outfit's folder into `Mods`, for example
   `Mods/my-outfit/manifest.json`.
2. Start the patched game, load a save, and equip the new item in **Outerwear**.
   Each newly installed outfit is granted once per save. There are no stat changes.
3. To remove it, close the game and move its folder outside `Mods`. The loader
   removes unavailable outfit IDs from inventories and equipment when loading
   the save. Keep the loader installed when loading modded saves.
   Back up your saves before testing experimental mods. F7 Save Transfer exports cleaned copies to the original game, removing the supported loader's custom IDs/graphics/metadata and modded previews. Original-compatible export is for this data-only mod format, not arbitrary external Ruby mods.

## Format v1

The directory name/key must be lowercase ASCII (letters, digits, underscores,
hyphens), start with a letter, and match `key`. Choose a unique permanent
`armor_id` from 10000–10999; do not reuse someone else's ID.

```json
{
  "schema": 1,
  "key": "my-outfit",
  "armor_id": 10002,
  "enabled": true,
  "name": {"en_us": "My Outfit", "zh_cn": "My Outfit"},
  "description": {"en_us": "Cosmetic outerwear.", "zh_cn": "Cosmetic outerwear."},
  "face_index": 0,
  "actor_names": {"1": "Custom Hero", "7": "Custom Companion"},
  "class_names": {"1": "Custom Class", "7": "Custom Companion Class"},
  "companion_face": true,
  "custom_icon": true,
  "silent_protagonist": false,
  "herb_flasks": false,
  "ashen_ballroom_theme": false,
  "action_sprites": false,
  "standing_player_actions": false
}
```

Provide these PNGs next to the manifest:

- `walking.png`: one VX Ace character (3 columns × 4 rows; 16–128 pixels per frame
  in either dimension). Grimm uses 96 × 128; a native-height Cradle sheet uses 96 × 208.
- `face.png`: 384 × 192 (8 faces, each 96 × 96; choose index 0–7).
- `status.png`: 667 × 487 (transparent canvas matching the game's status overlay).
- Optional `companion-face.png`: 384 × 192, with the companion portrait in cell 0.
  Enable `companion_face` to replace actor 7's normal portrait while equipped.
- Optional `icon.png`: 24 × 24; enable `custom_icon` to use it for the outfit item.
- Optional `actor_names` and `class_names` maps: actor IDs `1` and `7` only.
  Names are presented while equipped, but the loader preserves native actor-name
  event conditions and real class data, levels and skills.
- Optional `silent_protagonist`: when true, recognized protagonist-face message
  text becomes a single ellipsis per message, preserving pause/delay/auto-advance
  controls and choices. NPC and unidentified/faceless text are unchanged.
- Optional `herb_flasks`: when true, the two native Cordyceps Flasks display as
  Herb Flask and Herb Flask M, with cosmetic replacement icons from `flask-hp.png`
  and `flask-mp.png` (24 × 24 each). The original item IDs, inventory, recovery,
  upgrades, refill rules and combat restrictions remain intact.
- Optional `ashen_ballroom_theme`: when true, supply `ballroom-theme.mp3` (maximum
  32 MiB). The loader substitutes the file only for the native Ashen Ballroom
  music in map IDs 20, 133 and 157, keeping native volume, pitch, battle music,
  fades/stops and other audio. Equipping or removing the outfit when the native
  ballroom track is playing switches arrangements; the new arrangement starts
  from the beginning. Missing or unreadable audio falls back to stock music.
- Optional `action_sprites`: when true, provide the single-character action
  sheets named `action-<kind>.png` (3 columns × 4 rows, like `walking.png`).
  The supported kinds are `rest_rise`, `rest_sit`, `rest_back`, `rest_effect`,
  `rest_front`, `rest_park`, `rest_companion`, `idle_front`, `fall_down`,
  `fall_left`, `fall_right`, `fall_up`, `injury`, `death` and `death_dark`.
  Only known player routes are remapped; original movement, direction, frame
  timing, event logic, and intentional non-player transformations stay intact.
- Optional `standing_player_actions`: when true, use the existing walking
  sprite for normal movement and its unchanged center frames for other Yue
  Qing player poses (including Flowerbed rest). No extra PNGs are needed. This
  overrides the custom action-pose option for the player; leave `action_sprites`
  false if no action PNGs are supplied. Native scripted transformations into
  other characters, monsters, or effects are preserved.
- Optional `dialogue.en_us.json` and `dialogue.zh_cn.json`: literal original
  message line to literal replacement line maps. Example: `{"Original line.":"New line."}`.
  Only messages with a recognized player face are eligible. Choice text and
  event branching are not modified. Unmatched lines remain original; faceless
  dialogue is deliberately left alone until speaker identification is verified.

Only actor 1's walking/status and optional verified player actions, and actor 7's
optional companion portrait, are changed. Temporary non-player map graphics are
left intact.
The loader does not include any third-party game artwork or dialogue.
Use assets you have permission to use; do not redistribute commercial game
assets without appropriate rights.
