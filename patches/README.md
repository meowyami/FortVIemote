# Patches to upstream files

`vi_emotes-main-1.2.1.patch` is the unified diff from the pristine
`scripts/vi_emotes.luau` of VI Emotes v1.2.1 to the file shipped in the release zip. It is a
reference copy; `tools/build_addon.py` applies the same edits itself so the build can assert that
every anchor matches exactly once.

Nothing else from the upstream tree is modified: the pose plugin binary and the 421-emote catalog
are generated/added by the build, and all other original files are byte-identical.

## What the patch does

1. **Header comment** — documents wheel search (`A-Z` / `/`, `TAB` pin, `UP`/`DOWN`, `ENTER`,
   `ESC`, `SHIFT+R` reset, pad `A`/`X`) and the `FX` badge.
2. **UI attach (after `ui_sound`)** — requires `vi_emotes_ui` into `vx.UIX` and calls
   `vx.UIX.attach{...}` with getters for `pages`, `all_emotes`, `ui`, `settings`, `sync_on`,
   `current`, plus the `ui_sound` callback. No new top-level locals (the chunk is at Luau's
   200-local limit).
3. **`page_slots()`** — returns the slot count of `vx.UIX.page(ui.page)`, which resolves to
   search results while a query is active and to the wheel page otherwise.
4. **`change_page()`** — uses `vx.UIX.page_count()` so paging walks search result pages while a
   query is active.
5. **`open_wheel()`** — calls `vx.UIX.opened()` when the wheel opens and `vx.UIX.closed()` when it
   closes (clears search state; resets page/slot if a search was active).
6. **`wheel_input()`** — routes input through `vx.UIX.input()` first:
   - `"play", emote` → closes the wheel, cancels the hold release, sets `vx.walk_reset`, enqueues
     the play job;
   - `"close"` → closes the wheel and cancels the hold release;
   - while search is focused (`vx.UIX.is_typing()`), `,` `.` and `1-8`/`0` no longer trigger
     wheel paging/slot selection (they are characters in the search box);
   - reset moves from `R` / pad `X` to `SHIFT + R` / pad `X`, and is gated off while typing;
   - pad `B` cancel, pad `Y` sync, wheel scroll, `PAGE UP` / `PAGE DOWN`, pad page buttons, slot
     keys and right-stick aiming otherwise behave as before.
7. **Input tick**
   - `vx.UIX.tick(step)` advances the caret blink;
   - `vx.walk_reset` clears `walk_asked` (it cannot be touched inside `wheel_input` because it is
     declared later in the chunk);
   - releasing the wheel key plays the highlighted emote via `vx.UIX.selected(ui.page, ui.slot)`
     **before** closing the wheel, but only when the wheel is not pinned;
   - while the wheel is pinned and the wheel key is not held, `wheel_input()` keeps running every
     tick so search typing, `ENTER`, `ESC` and pad `A`/`B` work without holding the key.
8. **VISE custom menu** — adds the `vi_emotes_search` page with a help entry (wheel search
   instructions); the emote-page loop stops before the menu JSON exceeds 27,000 bytes and updates
   the help entry to “Search all 550 emotes in the wheel (type A-Z)”. VISE's hard limit is
   32 KiB; 16 pages (320 emotes) fit (~28.4 KB).
9. **HUD section** — removes the old fonts/HUD drawing helpers and `draw_wheel`, keeps the texture
   pre-warm list (now `wheel_base.png`, `wheel_sel_1..8.png`, the 14 FX sprites and all 550 emote
   icons, 2 per frame at alpha 0 when the wheel is closed), and forwards each HUD frame to
   `vx.UIX.draw_wheel(vw, vh)` (wheel open) or `vx.UIX.draw_hud(vw, vh)` (toast + status cards)
   through `vx.guarded`.

## Regenerating the diff

After changing the patch list in `tools/build_addon.py` and running the build:

```powershell
python -X utf8 -c "import difflib; a=open('vi-emotes/scripts/vi_emotes.luau',encoding='utf-8').read().splitlines(keepends=True); b=open('build/VI-Emotes-v1.2.1-Fortnite-550/scripts/vi_emotes.luau',encoding='utf-8').read().splitlines(keepends=True); open('patches/vi_emotes-main-1.2.1.patch','w',encoding='utf-8',newline='').writelines(difflib.unified_diff(a,b,'a/scripts/vi_emotes.luau','b/scripts/vi_emotes.luau'))"
```
