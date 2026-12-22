# VI Emotes – Fortnite Add-On (1,075 Emotes)

> **v0.3.5 hotfix 1 (2026-12-22) — prerelease.** The build is `v0.3.5-hotfix1.zip`. It
> fixes the UI crash of the v0.3.5 prerelease (the wheel's state table was declared after
> the tick that used it). Not played through in game yet. Release notes:
> [`CHANGELOG.md`](CHANGELOG.md), [`RELEASE-v0.3.5-hotfix1.txt`](RELEASE-v0.3.5-hotfix1.txt).
> Download: [`v0.3.5-hotfix1`](https://github.com/meowyami/FortVIEmote/releases/tag/v0.3.5-hotfix1).
> Drop `plugins/` and `scripts/` into your GTA VI / VISE folder.

An modified version of **[VI Emotes v1.2.1](https://github.com/skicarver522/VI-Emotes)** (GTA VI, VISE) that
extends the emote wheel from 129 to **1,075 emotes** (129 original + 946 Fortnite), with the
**VI-Emotes 2.0.1 Fortnite wheel** as the default wheel, group emotes, a Conga Line, a locker
panel, favourites, instant search and source-timed visual effects.

### What's new in v0.3.5

- **The Fortnite wheel is the default** (`wheel_style = "FORTNITE"`): the fork's wheel art,
  fonts and timings. `wheel_style = "CLASSIC"` brings back the GTA VI night wheel.
- **Group emotes** and the **Conga Line** (C / RS + D-Pad Up).
- **28 more emotes** the fork had, 1,075 in total, 135 wheel pages.
- The fork's newer pose plugin (`vi-emotes-pose.asi` 1.0.64).
- The locker works under the Fortnite wheel too (L / pad Y).
- Settings version 15.

> Fan project, non-commercial. Fortnite is a trademark of Epic Games. See [Credits & licenses](#credits--licenses).

---

## Features

### 421 Fortnite emotes (550 total)

| | Count |
|---|---|
| Original VI Emotes v1.2.1 entries (unchanged) | 129 |
| Fortnite emotes appended after them | 421 |
| **Total wheel entries** (69 pages of 8) | **550** |
| Traversal emotes (marked `W`: hold `W` / left stick to walk) | 48 |
| One-shot performances (play once, then stop) | 3 — Hiccups, HULK SMASH!, Viking War Cry |
| Experimental (marked `EXP`) | 1 — Baller |
| With intro + loop music | 276 |
| Loop-only music | 145 |
| With visual effects (marked `FX`) | 115 (currently removed) | (currently removed)

Selection of the 421: 100 curated Fortnite classics / originals / hit-song emotes, 250 more hit-song
emotes and 71 iconic loop-only dances. Every emote ships its animation (`poses/<id>.vian`), icon
(`rdr/<id>/icon.png`) and audio (`rdr/<id>/loop.wav`, plus `intro.wav` where there is an intro).

The original 129 entries come first and are byte-for-byte unchanged; the Fortnite emotes start on
**page 17, slot 2** and run to **page 69, slot 6**.

### Redesigned wheel + HUD

New module `scripts/lib/vi_emotes_ui.luau` draws the whole overlay:

- Dark navy wheel with the cyan selection wedge, rounded icon tiles with slot pills and labels,
  and badges above each tile: `FX` (cyan), `W` (gold, traversal), `EXP` (orange, experimental).
- A hub in the middle showing the highlighted emote's label, type (`EMOTE`, `TRAVERSAL`, `DANCE`,
  `PROP`, or `FX …`), and the page / result counter.
- Top bar with the `VI EMOTES` brand, `N EMOTES / N WITH FX / N PAGES`, and status chips
  (`PAGE x/y`, `PINNED`, `SYNC ON`).
- Two rows of keycap hints at the bottom that adapt to what you are doing (browsing, typing,
  pinned).
- Rounded toast pill at the bottom centre; with **Show status HUD** enabled, compact cards in the
  lower-left show the active emote (with `MUSIC` / `WALKING` chips) and the NPC sync count.
- Bundled UI fonts: Barlow Condensed Bold (`font_title.ttf`), Barlow SemiBold (`font_label.ttf`),
  Barlow Medium (`font_small.ttf`) — SIL Open Font License 1.1.

### Instant emote search

Search covers **all 550 emotes** (original and Fortnite), not just the current page:

- While the wheel is open, just start typing a name (`A-Z`). Press `/` to focus an empty search box.
- `BACKSPACE` deletes. `TAB` pins the wheel open and switches between typing and navigating.
- `UP` / `DOWN` move through the results; `1-8` pick a result directly; `ENTER` plays it;
  `ESC` clears the query, or closes the wheel when the query is already empty.
- `SHIFT` gives capitals; digits, spaces, `'`, `,`, `.`, `-` and `/` can be typed.
- Matching ignores case, accents and apostrophes (`pele`, `clé` → `cle`, `cliche` and `cliché` all
  match) and multi-word queries match emotes that contain **every** word, in any order.
- Ranking: exact label > prefix > word start > substring > id match. Results show 8 per page
  (mouse wheel, `,` `.`, `PAGE UP` / `PAGE DOWN`, or pad `LB` / `RB`).
- When the wheel is **pinned** you no longer need to hold the wheel key: `ENTER` or pad `A` plays
  the highlighted emote, `ESC` or pad `B` closes the wheel.

### Visual effects (FX)

`scripts/vi_emotes_fx.luau` (with definitions in `scripts/lib/vi_emotes_fx_catalog.luau` and 14
procedural sprites in `scripts/vi_emotes/fx/`) draws HUD effects around your character for the
**115 emotes** that have them:

- ground rings (pulse / solid / rotating), orbiting, rising, falling, bursting and fountain
  particles, halos, light beams, lightning, fireworks (**Grand Salute**), and the **Timeless**
  golden clock face with roman numerals and moving hands;
- effects follow the emote's timeline: they start, stop and pause with it, keep running when the
  emote switches between the standing and walking clip, and are never spawned for synced NPCs;
- effects are **HUD-drawn only** — no spawned props or entities.

---

## Install

1. Close GTA VI and your runner.
2. Download the release archive **`VI-Emotes-v1.2.1-with-421-Fortnite-Emotes.zip`** from
   [Releases](../../releases).
3. Extract it into your VISE mod folder — the folder that already contains `plugins/` and
   `scripts/` from VI Emotes v1.2.1 — and overwrite when asked. No other files are needed and
   **no settings are reset** (same storage keys).
4. Start the game. The log should show `vi-emotes-pose 1.2.2`, `[VI Emotes] ready` and
   `[VI FX] ready`.

Requirements: GTA VI 1.0.2.1 (VODKA / larp-more-better) with VISE 0.7.0+.

---

## Controls

### Outside the wheel (unchanged)

| Input | Action |
|---|---|
| Hold wheel key (`B`) / hold pad `D-pad Left` | Open the emote wheel; release to play the highlighted emote |
| Tap wheel key | Stop the emote, or replay the last one (requires *Quick-tap emote*) |
| `Y` | NPC sync: nearby people dance your emote with you; press again to stop |
| `W` during a traversal emote | Walk while dancing |
| `A` `S` `D` `SPACE` | End the emote |

Keybinds are rebindable in the VISE menu (*Insert → Extensions & Custom Menus → VI Emotes*).

### In the wheel

| Input | Action |
|---|---|
| `1-8` | Pick a slot (release of the wheel key plays it) |
| `0` | Clear the slot selection |
| `A-Z` (unfocused) or `/` | Start / focus emote search; typing pins the wheel open |
| `A-Z`, `0-9`, `SPACE`, `'`, `,`, `.`, `-`, `/` (focused) | Append to the query (`SHIFT` = capitals; digits need no `SHIFT`) |
| `BACKSPACE` | Delete the last character |
| `TAB` | Pin the wheel open / toggle between typing and navigating |
| `UP` / `DOWN` | Move the selection |
| `ENTER` | Play the highlighted emote (closes the wheel) |
| `ESC` | Clear the search; close the wheel when nothing is typed |
| `SHIFT` + `R` | Reset / unstuck (when the wheel key is not `R`) |
| Mouse wheel, `,` `.`, `PAGE UP` / `PAGE DOWN` | Change page / result page (`,` `.` are ignored while typing) |
| Mouse (with vise-mnk mouse look) or right stick | Aim / select a slot |
| Pad `A` | Play the highlighted emote (while pinned) |
| Pad `B` (Circle) | Cancel / close |
| Pad `Y` (Triangle) | Toggle NPC sync |
| Pad `X` (Square) | Reset / unstuck |
| Pad `LB` / `RB` (paged with `LT` / `RT` if selected) | Change page / result page |

### VISE menu

The **VI Emotes** page keeps all original settings. A new page **VI Emotes: Search** explains
wheel search. VISE limits custom-menu bridge data to 32 KiB, so the static emote list shows the
first **16 wheel pages (320 emotes)**; all 550 emotes are in the wheel and reachable by search.

---

## Repository layout

```
addon/                          Overlay files added by this project (copy target over vi-emotes/)
  scripts/vi_emotes_fx.luau                 HUD visual-effects renderer
  scripts/lib/vi_emotes_ui.luau             redesigned wheel, search, HUD toast + cards
  scripts/lib/vi_emotes_fx_catalog.luau     effect definitions (115 emotes, keyed by id)
  scripts/vi_emotes/fx/p_*.png              14 procedural 64x64 RGBA sprites
  scripts/vi_emotes/ui/font_*.ttf           Barlow UI fonts + OFL-Barlow.txt
patches/
  vi_emotes-main-1.2.1.patch    Unified diff of scripts/vi_emotes.luau (v1.2.1 -> this add-on)
  README.md                     What the build changes in the main script and catalog
tools/
  build_addon.py                Full build + validation + zip pipeline
  selection.py                  The 421 selected Fortnite emote ids (100 + 250 + 71)
  make_fx_catalog.py            Regenerates vi_emotes_fx_catalog.luau
  make_textures.py              Regenerates the fx/p_*.png sprites
  check_assets.py               Verifies the fetched asset tree
  sim_menu.py                   Simulates the VISE menu bridge JSON size cap
  vian_headers.py               Inspects .vian animation headers
docs/
  BUILDING.md                   How to fetch upstream assets and build the release zip
  CREDITS.md                    Upstream projects, licenses and attribution
```

The large binary assets (421 `.vian` animations, 421 icon folders with `loop.wav` / `intro.wav`,
the 1.2.2 pose plugin) are **not** stored in this repository; they come from the upstream
[Cheesy VI-Emotes](https://github.com/CheesyPoofs346/VI-Emotes) release archives and are bundled
into the release zip by `tools/build_addon.py`.

The generated `scripts/vi_emotes.luau` and `scripts/lib/vi_emotes_rdr.luau` live in the release
zip; the former is reproduced exactly by applying `patches/vi_emotes-main-1.2.1.patch` to the
pristine v1.2.1 file, and the latter is the 129 original rows plus the 421 rows generated from
`tools/selection.py` and the Cheesy catalog.

---

## Build from source

See [docs/BUILDING.md](docs/BUILDING.md). Short version (run from the repository root):

```powershell
python -X utf8 tools\build_addon.py
```

The script copies the pristine v1.2.1 tree, applies the patches, file and catalog additions,
validates every asset (VIAN headers, quaternions, WAV format / loudness, PNG headers, catalog
integrity, diff allowlist, Luau compilation and unknown-global checks), and writes
`dist/VI-Emotes-v1.2.1-with-421-Fortnite-Emotes.zip`.

---

## Credits & licenses

- **VI Emotes v1.2.1** — skicarver522 and VI Emotes Contributors, MIT —
  <https://github.com/skicarver522/VI-Emotes>
- **Cheesy VI-Emotes** (Fortnite animations, recovered audio, icons, pose plugin 1.2.2, FX source
  data) — CheesyPoofs346 and VI Emotes contributors, MIT —
  <https://github.com/CheesyPoofs346/VI-Emotes>
- **Barlow** (Barlow Condensed Bold, Barlow SemiBold, Barlow Medium) — Jeremy Tribby, SIL Open Font
  License 1.1 (`addon/scripts/vi_emotes/ui/OFL-Barlow.txt`).
- This add-on's code (`vi_emotes_ui.luau`, `vi_emotes_fx.luau`, FX catalog, build tools) — MIT, see
  [LICENSE](LICENSE).

Fortnite is a trademark of Epic Games. This is a non-commercial fan mod, not affiliated with or
endorsed by Epic Games, Rockstar Games or the VISE project.












NOTE : this readme was written by AI I still made some changes to make it newer and with correct infos if u see any wrong infos that should be changed feel free to contact me on discord : meow.ami - or on tiktok : meowy.ami 

This repostiy does not contain any game files of the Game  Grand Theft Auto VI made by Rockstar Games
