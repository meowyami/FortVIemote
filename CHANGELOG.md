# Changelog

## 1.0.0 — 2026-12-20

First public release of the VI Emotes Fortnite Add-On (for VI Emotes v1.2.1, VISE 0.7.0+).

### Added

- **421 Fortnite emotes** appended to the original 129 (550 wheel entries, 69 pages of 8):
  - 100 curated classics / originals / hit-song emotes,
  - 250 more hit-song / music emotes,
  - 71 iconic loop-only dances.
  - 48 traversal emotes (walk with `W` / left stick while dancing),
  - 115 emotes with visual effects,
  - 1 experimental emote (Baller), 3 one-shot performances (Hiccups, HULK SMASH!, Viking War Cry).
- **Redesigned emote wheel and HUD** (`scripts/lib/vi_emotes_ui.luau`): navy wheel with cyan
  selection wedge, rounded icon tiles with slot pills and labels, `FX` / `W` / `EXP` badges, info
  hub, status chips, keycap hint rows, bottom toast pill, optional lower-left status cards.
  Bundled Barlow UI fonts (OFL 1.1).
- **Emote search** over all 550 emotes: type `A-Z` or `/` in the wheel, `TAB` to pin the wheel
  and toggle typing, `UP`/`DOWN` or `1-8` to pick a result, `ENTER` to play, `ESC` to clear or
  close; case-, accent- and apostrophe-insensitive matching with multi-word AND and relevance
  ranking (exact > prefix > word start > substring > id).
- **Visual effects (FX)** for 115 emotes (`scripts/vi_emotes_fx.luau` +
  `scripts/lib/vi_emotes_fx_catalog.luau`, 14 procedural sprites in `scripts/vi_emotes/fx/`):
  ground rings, orbiting / rising / falling / bursting / fountain particles, halos, light beams,
  lightning, fireworks (Grand Salute) and the golden Timeless clock face with roman numerals and
  moving hands. Effects follow emote play / stop / pause, keep their timeline on walk toggles,
  and are not spawned for synced NPCs.
- **VISE menu**: new `VI Emotes: Search` page; the static emote list is capped at 16 pages
  (320 emotes) so the menu bridge JSON stays inside VISE's 32 KiB limit.

### Changed

- `plugins/vi-emotes-pose.asi` updated 1.0.23 → 1.2.2 (same VISE protocol and `.ini`): required
  for the new Fortnite poses, adds gapless music-loop trimming and holds the pause sync.
- `scripts/vi_emotes.luau`: `move_pose` support for traversal emotes, gapless `fn_*` music loops,
  walking toggle reuses the imported clip, UI module hook-up (`vx.UIX`), search-aware wheel input,
  pinned wheel handling, HUD pre-warm of new art and FX sprites, menu bridge search page and cap.
- `scripts/lib/vi_emotes_rdr.luau`: 421 Fortnite entries appended; the 129 original rows are
  byte-for-byte unchanged.
- Audio fixes for imported Fortnite emotes: 59 upstream emotes had a silent `loop.wav` with a
  one-shot music cue in `intro.wav` — `loop.wav` was rebuilt from the cue (trailing silence
  trimmed) and plays loop-only; 4 more shipped a silent placeholder `intro.wav` next to a good
  `loop.wav`, and are treated as loop-only. Final split: 276 intro+loop, 145 loop-only.

### Compatibility

- Settings storage and keybinds are unchanged (no reset on upgrade from VI Emotes v1.2.1).
- Original 129 poses, icons, audio and the original `vi_emotes_list.luau` are untouched.
- `scripts/vi_emotes.luau` stays under VISE's 256 KiB source limit (115,804 bytes) and adds no
  new top-level locals (Luau's 200-local main-chunk limit).
