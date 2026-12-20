# Building from source

`tools/build_addon.py` turns the pristine VI Emotes v1.2.1 tree plus the upstream Cheesy
VI-Emotes assets into the release archive
`dist/VI-Emotes-v1.2.1-with-421-Fortnite-Emotes.zip` (550 emotes, UI, search, FX).

Everything below is run from the **repository root**.

## 1. Prerequisites

- Windows, Python 3.10+ with `numpy` and `Pillow` (`pip install numpy pillow`).
- Optional but recommended: the Luau CLI binaries `luau-compile.exe` and `luau-analyze.exe`
  from <https://github.com/luau-lang/luau/releases>, placed in `tools/luau/`. When present the
  build compiles every shipped `.luau` file and checks for unexpected globals; when absent those
  two checks are skipped with a note.

## 2. Upstream inputs (git-ignored, not part of this repository)

Create these folders in the repository root:

| Folder | Source |
|---|---|
| `vi-emotes/` | Pristine **VI Emotes v1.2.1** tree (`plugins/` + `scripts/`), extract the v1.2.1 zip into this folder. Must stay untouched; the build copies it. |
| `Cheesy-VI-Emotes/` | `git clone https://github.com/CheesyPoofs346/VI-Emotes` — only `cheesy_catalog.json` is read. |
| `fetched/update14/` | Extract `https://github.com/CheesyPoofs346/VI-Emotes/releases/download/fortnite-props-1.4.0/VI-Emotes-Props-Update-1.4.0.zip` here (contains `plugins/vi-emotes-pose.asi` 1.2.2 and `scripts/vi_emotes/poses/*.vian`). |
| `fetched/full/` | Extract `https://github.com/CheesyPoofs346/VI-Emotes/releases/download/fortnite-full-1.2.0/VI-Emotes-ALL-Fortnite-Emotes-Full.zip` here (contains `scripts/vi_emotes/rdr/<id>/{icon.png,loop.wav,intro.wav}`). |

The 421 selected Fortnite emote ids are listed in `tools/selection.py`
(`BASE_PICKS` 100 + `INTRO_PICKS` 250 + `NOINTRO_PICKS` 71 = `WANTED` 421).

Quick sanity check of the inputs:

```powershell
python -X utf8 tools\check_assets.py
```

Expected: `total 421 move 48 intro 339 exp 1 new 421`, no missing `.vian`, `icon.png` or
`loop.wav`, 82 emote folders without `intro.wav`.

## 3. Build

```powershell
python -X utf8 tools\build_addon.py
```

The script then:

1. Copies `vi-emotes/` to `build/VI-Emotes-v1.2.1-Fortnite-550/` and overwrites
   `plugins/vi-emotes-pose.asi` with the 1.2.2 plugin (same `.ini`, asserted unchanged).
2. Copies each of the 421 Fortnite emotes: the `.vian` pose, `icon.png`, `loop.wav` and
   `intro.wav` where usable. Audio handling:
   - `loop.wav` silent (RMS < 0.001) while `intro.wav` exists → the upstream cue was one-shot;
     `loop.wav` is rebuilt from `intro.wav` with trailing silence trimmed (59 emotes) and the
     emote becomes loop-only;
   - `intro.wav` silent (RMS < 0.001) next to a good `loop.wav` → the placeholder intro is
     dropped (4 emotes), loop-only;
   - otherwise the upstream files are copied unmodified.
3. Copies the add-on overlay from `addon/` (FX module, FX catalog, UI module, 14 FX sprites,
   3 Barlow fonts, `OFL-Barlow.txt`).
4. Patches `scripts/vi_emotes.luau` in place (patches documented in `patches/README.md`; the
   resulting diff is `patches/vi_emotes-main-1.2.1.patch`).
5. Appends the 421 generated rows to `scripts/lib/vi_emotes_rdr.luau`; the 129 original rows are
   kept byte-for-byte. Non-ASCII label bytes are written as decimal escapes (`\195\169` …)
   because Luau has no `\uXXXX` escape. `loops` comes from the upstream catalog (3 emotes are
   one-shot).
6. Writes `README-FORTNITE-ADDON.txt` into the build tree.
7. Validates everything: catalog ids/labels/order, original bytes unchanged, every pose header
   and quaternion, every WAV format/length/non-silence, PNG signatures, diff allowlist
   (`plugins/vi-emotes-pose.asi`, `scripts/vi_emotes.luau`, `scripts/lib/vi_emotes_rdr.luau`
   only), exact added-file inventory, main script under VISE's 256 KiB limit, Luau compile and
   unknown-global checks.
8. Zips `build/VI-Emotes-v1.2.1-Fortnite-550/` to
   `dist/VI-Emotes-v1.2.1-with-421-Fortnite-Emotes.zip` (Zip64, deflate) and re-opens it with
   `testzip()` plus required-entry checks.

Set `ZIP_OUT` to write the archive somewhere else:

```powershell
$env:ZIP_OUT = 'D:\releases\VI-Emotes-v1.2.1-with-421-Fortnite-Emotes.zip'
python -X utf8 tools\build_addon.py
```

The expected result is roughly 1.15 GB and 2057 zip entries.

## 4. Regenerating the FX catalog / sprites (optional)

The generated files are committed under `addon/`, so this is only needed after editing them:

```powershell
python -X utf8 tools\make_fx_catalog.py   # -> addon/scripts/lib/vi_emotes_fx_catalog.luau
python -X utf8 tools\make_textures.py     # -> addon/scripts/vi_emotes/fx/p_*.png
```

`make_fx_catalog.py` reads `Cheesy-VI-Emotes/cheesy_catalog.json`, `fetched/update14/.../poses`
(for intro/loop timings) and `tools/selection.py`, and writes the definitions keyed by emote id
(115 emotes: rings, particles, halos, beams, lightning, fireworks and the Timeless clock).

## 5. Verification helpers

| Script | Purpose |
|---|---|
| `tools/check_assets.py` | Checks the 421 selected emote asset files and counts. |
| `tools/vian_headers.py` | Prints `.vian` header combinations (version, fps, loops, flags). |
| `tools/sim_menu.py` | Replays the menu-bridge JSON serialization to confirm the 32 KiB VISE limit: 16 emote pages (320 emotes) plus the search page fit in ~28.4 KB. |

## 6. Publishing a GitHub release

1. Commit the repository (`.gitignore` already excludes upstream trees, `build/`, `dist/` and
   `tools/luau/`).
2. Create a release tag, e.g. `v1.0.0`.
3. Attach `dist/VI-Emotes-v1.2.1-with-421-Fortnite-Emotes.zip` (1.15 GB, under GitHub's 2 GiB
   asset limit) to the release. Do not commit it to git.
4. Optionally attach `README-FORTNITE-ADDON.txt` or link to the release notes in
   `CHANGELOG.md`.

## 7. Implementation notes

- **Main-chunk local limit**: Luau allows 200 locals in a function and the main chunk of
  `vi_emotes.luau` is already at that limit. This add-on therefore adds **no** top-level locals:
  it stores the UI module in `vx.UIX` (the existing `vx` table) and only adds fields to it.
  The old HUD helpers (`fonts`, `with_font`, `text_centered`, `wrap2`, `draw_wheel`) were removed
  from the main chunk, so the file also gets smaller (120,015 → 115,804 bytes).
- **`walk_asked` ordering**: `wheel_input()` is defined before `walk_asked`, so it cannot assign
  that local. Playing an emote from the wheel sets `vx.walk_reset = true`; the input tick clears
  `walk_asked` on the next frame.
- **VISE menu bridge limit**: VISE caps custom-menu data at 32 KiB. The build adds menu pages
  until `#(bridge:to_json()) > 27000`, then stops and updates the search tip to say all emotes
  are reachable in the wheel. 16 pages (320 emotes) fit (~28.4 KB).
- **Search storage**: `vi_emotes_ui.luau` builds a folded index (`fold()` strips case,
  apostrophes and diacritics) whenever the emote list changes; the `extra_pages` toggle triggers a
  rebuild. Results are ranked exact > prefix > word start > substring > id, 8 per page.
- **FX events**: `vi_emotes_fx.luau` listens to `vi_emotes:pose` (`play` / `stop` / `pause`) and
  `vi_emotes:pose_status` (`paused`), ignoring guest events with `msg.sync == "1"` and keeping
  the timeline on `keep_phase == "1"` for the same clip. World points are projected with
  `GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD` and drawn from the HUD callback.
- **Manifest order**: the 129 original rows occupy wheel indices 1–129 (pages 1–17; page 17
  slot 1 is the last original). Fortnite emotes start at index 130 = page 17, slot 2.
