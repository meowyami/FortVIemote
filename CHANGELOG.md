# Changelog

## v0.3.5 hotfix 1 — 2026-12-22 (prerelease)

- **Fixed: the UI crashed on its first tick** (`lib/vi_emotes_ui.luau:746: attempt to index
  nil with 'open_t'`, then `vi_emotes.luau:5020 ... on_tick handler stopped`). The
  Fortnite wheel's state table `FW` was declared below `M.tick` / `M.opened` that used
  it, so it was nil at runtime. It is now forward-declared at the top of the module and
  filled in by the Fortnite wheel section (`fw_load_fonts` too).
- **Fixed:** the module now survives being ticked/drawn before `attach()` has run: every
  `deps.*` read is guarded and the draws return early instead of indexing nil.
- **Fixed:** `FW.on_open` / `FW.tick_anim` / `M.opened` / `M.closed` tolerate a nil ui.
- **Fixed:** the tick, input and HUD calls into the UI module are wrapped in `pcall`, so a
  UI error can no longer stop the whole on_tick handler; it logs once.
- Settings version stays 15.


## v0.3.5 — 2026-12-22 (prerelease, WIP)

- **New: the wheel is now the VI-Emotes 2.0.1 Fortnite wheel** (`wheel_style = "FORTNITE"`,
  the default): fn_wheel_base / fn_sel / fn_arc / fn_glow / fn_vignette art, HeadingNow
  86/76 + Burbank fonts, its Intro 0.25 s / Outro 0.05 s / slot 0.15 s / page 0.15 s
  timings, the page tab with L1/R1 (or L2/R2) pills, animated page dots, the emote name in
  the hub, a type tag (GROUP EMOTE / EXPERIMENTAL PROP / TRAVERSAL EMOTE / NEW EMOTE /
  LOOPING), the page counter and the two hint lines. The old GTA VI night wheel is kept as
  `wheel_style = "CLASSIC"` (VISE menu > VI Emotes > Wheel style).
- **New: group emotes** ported from the fork: partner fill / watch / release, the hand-touch
  IK probe, the fixed Jason/Lucia offsets, partner distance limits, group move and settle.
- **New: Conga Line** (C / RS + D-Pad Up, `conga_anywhere` on by default): a single-file
  trail of up to 50 guests with its own roles.
- **New: 28 emotes only the fork had** (bazooka, bearhug, bimbamboom, boneless, boop,
  businessupfront, cicada, feelit, fistbump, fusionhah, gogopowerrangers, highfive,
  hurtknee, illegal, imdiamond, infinitedab, itsdynamite, lastforever, laughitup,
  merehuso, nevercantell, renegade, rollie, sayso, shakeit, shakesplit, spenddat,
  toonystride) → **1,075 emotes, 135 wheel pages, 1,127 pose files**.
- **New:** the fork's newer pose plugin (`vi-emotes-pose.asi` 1.0.64) and its `.ini`.
- **New:** the locker works under the Fortnite wheel (L / pad Y); arrows move, LMB plays,
  F favourites, , . / LB RB / mouse 4-5 page it, ESC / pad B closes it.
- **New:** the fork's wheel sounds (open / nav / page / play / close) with ours as fallback.
- **Fixed:** the hitch pass: textures pre-warm one per frame (never while the wheel is
  open), the music listener early-outs, prop ticks ~30 Hz, `measure()` memoised, a fixed
  anim step, yields inside the long native loops.
- **Fixed:** reset and unload release the group and the conga line.
- **Settings version 15** (conga_key, conga_pad, conga_key_mod, conga_pad_mod,
  conga_anywhere, wheel_style; older settings migrate).
- **Known:** the wheel is driven by keys / D-Pad / right stick, not a mouse cursor (VISE
  exposes no cursor position); the conga combo cannot be rebound in the VISE menu yet;
  Grand Salute's firework burst is still not ported. Not played through in game yet.

## v0.3.4 — 2026-12-22 (release, hotfix 2 build)

- **Fixed: `require() module exceeds source size limit`** (vise.log, vi_emotes.luau:31). The
  1,047-entry emote table was one 285 KB file, over VISE's 256 KiB require() limit. Now
  split into `vi_emotes_rdr_1/2/3.luau` (73/92/119 KB); `vi_emotes_rdr.luau` joins them —
  same 1,047 entries in the same order.
- **Fixed: `visual effects module not loaded: require() rejected invalid or missing module`.**
  `vi_emotes_fx.luau` sat in `scripts/` as a top-level script, so the main script could not
  require it by name; it now lives in `scripts/lib/vi_emotes_fx.luau`.
- Also split the icon atlas (`vi_emotes_icons_1/2/3.luau`, ~40 KB each).
- Includes the hotfix-1 "Visual effects (FX)" toggle.

### v0.3.4 hotfix 1

- **New: visual effects can be switched off.** A "Visual effects (FX)" toggle in the VISE
  menu (VI Emotes) turns every effect sprite off; the effects module clears its state and
  stops drawing/probing, so it costs nothing while off. The state is sent to the module at
  startup and on each toggle (event `vi_emotes:pose` cmd `fx`), no reload needed.
- Settings version 14.

### v0.3.4 initial prerelease

- **Fixed: v0.3.3 did not load.** `vi_emotes.luau` had grown past Luau's per-chunk local
  limit (202 top-level locals) so the script failed to compile and nothing ran. The
  requires now live in one table (197 locals).
- **Fixed:** two labels were Lua decimal escapes (mojibake) — now proper UTF-8.
- **Fixed:** 24 missing walk clips added; `officechariot` and `musicboxmannequin` have no
  walk clip upstream and are now non-walking (156 walking emotes).
- **New: source-timed visual effects** (`vi_emotes_fx.luau`, `vi_emotes_fx_catalog.luau`,
  `vi_emotes_fx_clock.luau`, `scripts/vi_emotes/fx/*.png`): Advanced Math's ±×÷= glyph
  sprites and the Grand Salute root flash, timed from the emote's own baked timeline.
  `FX` badge in the wheel and locker for emotes that have effects.

## v0.3.3 — 2026-12-22

### Added

- **477 more Fortnite emotes**: 570 → **1,047 emotes** in total (918 `fn_*`), 131 wheel pages.
  Sources: the `VI-Emotes-Props-Update-1.4.0` catalog (`vi_emotes_rdr_part2/part3`) plus the
  audio/icon/pose set from `VI-Emotes-ALL-Fortnite-Emotes-Full` (1.2.0).
- **Full icon atlas**: `scripts/lib/vi_emotes_icons.luau` + `scripts/vi_emotes/ui/emote_icons_1..5.png`
  (1,276 tiles). The wheel and the locker now draw every emote from the atlas (clipped 128px
  tiles), falling back to the per-emote `icon.png` when an id is not in it.
- **Page titles**: the hub shows a shelf name per page (`EMOTE WHEEL`, `DANCE FLOOR`,
  `PARTY TRICKS`, `GOOFY MOVES`, `FORTNITE CLASSICS` …) instead of a bare `EMOTES`.
- **Greatest-hits first page**: the wheel opens on a curated mix (Floss, Default Dance, Orange
  Justice, Get Griddy, Electro Swing, Take The L, Miku Miku, Doot Doot); the rest keeps the
  original catalog order (stable sort, no page loses its relative order).
- **24 missing walking clips** for the new traversal emotes were pulled from the full
  collection; the two emotes with no walk clip at all (`officechariot`,
  `musicboxmannequin`) are now played in place instead of asking for a clip that does not exist.

### Changed

- `SETTINGS_VERSION` 12: `favourites` is validated on load.
- `scripts/lib/vi_emotes_ui.luau`: shared `draw_emote_icon()` (atlas → icon.png → initial),
  atlas module loaded through `pcall`, extra glow behind the locker when it is open.
- `scripts/vi_emotes.luau`: `RDR_SORTED` (greatest-hits head + stable tail) and `PAGE_TITLES`
  in `build_pages()`.
- `scripts/lib/vi_emotes_rdr.luau`: 1,047 entries, header note updated, `officechariot` and
  `musicboxmannequin` switched to `move = false`.

## v0.3.1 — 2026-12-22

### Fixed

- **R3 / right-stick click no longer opens the emote wheel.** `RS` / `R3` is the aim-stick click,
  so it is now removed from the rebind list, ignored by the pad reader (`pad_down` returns
  `false` for `RS` / `R3` / `RIGHT_STICK`) and dropped from an old saved binding on load
  (`SETTINGS_VERSION` 10 → 11). The control hash `0x7F8D09B8` is also blocked while the wheel is
  open.
- **Loop flags:** `dootdoot`, `defaultdance`, `sadtrombone` and `crashsvictory` are loops again
  (their `.vian` clips already had `loops = 1`, the catalog said one-shot, so they stopped after
  one pass).
- **Traversal emotes looping back:** switching between an emote and its walk clip restarts the
  clip at frame 0. The current loop phase is now tracked and passed with the play message
  (`phase`), so toggling walk no longer jumps the animation back.
- **GTA controls while the wheel is open:** the block list now also covers the stick controls
  (`0x8FFFAF27`, `0x7380E7A8`, `0x4D8FB4C1`, `0xA6B769E9`) and both stick clicks
  (`0x7F8D09B8`, `0xDB096B85`).

### Added

- **Locker panel** beside the wheel (right of the screen): every emote in the mod in a 2 × 4 grid
  with icon, label and `FAV` badge. Toggle with `Y` (pad `Y`) or the `LOCKER` chip; `LMB` plays
  the highlighted emote, `F` (pad `X`) favourites it, `MOUSE4/5`, `LB/RB` and the mouse wheel
  page it. The wheel moved to the left of the screen to make room.
- **Favourites:** `F` (pad `X`) in the wheel or the locker, shown as a coral `FAV` badge on the
  tile and as the emote's type in the hub. Saved in `settings.favourites`.
- **GTA VI palette:** the cyan accent is replaced by sun-bleached coral, palm gold and ink, with
  a warm horizon band behind the wheel.

### Changed

- `SETTINGS_VERSION` 11; `favourites` is a new saved setting (list of emote ids).
- `scripts/lib/vi_emotes_ui.luau`: locker + favourites API (`M.favourite`, `M.fav_ids`,
  `M.locker_is_open`, `M.toggle_locker`, `M.locker_scroll`), `draw_locker`, LMB = play the
  highlighted slot, RMB = previous slot, `F`/`X` favourite, `Y` locker.
- `scripts/vi_emotes.luau`: persists favourites on the `fav` action, closes the locker when an
  emote is played, forwards wheel notches to the locker.

### Removed (unused files only)

- 18 unused wheel textures (`vi_emotes/rdr/wheel_bg*.png`, `wheel_sel0..7*.png`).
- 26 unused `*_move.vian` poses that no catalog entry references.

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
