"""Build, validate and zip the VI-Emotes v1.2.1 + 421 Fortnite emotes (550 total) add-on.

Adds: 421 Fortnite emotes (100 base + 250 intro+loop + 71 loop-only), redesigned emote wheel
with instant search (scripts/lib/vi_emotes_ui.luau), HUD toast + status cards, and procedural
visual effects for the emotes that have them (scripts/lib/vi_emotes_fx.luau + fx catalog).

Run from the repository root (see docs/BUILDING.md):

    python -X utf8 tools\\build_addon.py

Inputs (git-ignored, prepared in the repository root, see docs/BUILDING.md):
    vi-emotes/          pristine VI Emotes v1.2.1 tree (plugins/ + scripts/)
    Cheesy-VI-Emotes/   clone of the Cheesy VI-Emotes repo (cheesy_catalog.json)
    fetched/update14/   VI-Emotes-Props-Update-1.4.0.zip extracted
    fetched/full/       VI-Emotes-ALL-Fortnite-Emotes-Full.zip extracted
    addon/              add-on overlay files committed to this repository
    tools/luau/         optional luau-compile.exe + luau-analyze.exe

Outputs:
    build/VI-Emotes-v1.2.1-Fortnite-550/                 staged release tree
    build_report.json                                    per-emote build report
    dist/VI-Emotes-v1.2.1-with-421-Fortnite-Emotes.zip   (or $env:ZIP_OUT)
"""
import hashlib, json, os, re, shutil, struct, subprocess, sys, time, wave, zipfile
import numpy as np

TOOLS = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, TOOLS)
from selection import WANTED, BASE_PICKS, INTRO_PICKS, NOINTRO_PICKS

BASE = os.path.dirname(TOOLS)
ORIG = os.path.join(BASE, 'vi-emotes')
BUILD = os.path.join(BASE, 'build', 'VI-Emotes-v1.2.1-Fortnite-550')
UPD = os.path.join(BASE, 'fetched', 'update14')
FULL = os.path.join(BASE, 'fetched', 'full')
ADDON_SRC = os.path.join(BASE, 'addon')
LUAU_COMPILE = os.path.join(TOOLS, 'luau', 'luau-compile.exe')
LUAU_ANALYZE = os.path.join(TOOLS, 'luau', 'luau-analyze.exe')
ZIP_OUT = os.environ.get('ZIP_OUT') or os.path.join(BASE, 'dist', 'VI-Emotes-v1.2.1-with-421-Fortnite-Emotes.zip')
CAT = {r['id']: r for r in json.load(open(os.path.join(BASE, 'Cheesy-VI-Emotes', 'cheesy_catalog.json'), encoding='utf-8'))}

assert len(WANTED) == 421 and len(set(WANTED)) == 421
assert len(BASE_PICKS) == 100 and len(INTRO_PICKS) == 250 and len(NOINTRO_PICKS) == 71

# ---------------------------------------------------------------- build tree
if os.path.exists(os.path.dirname(BUILD)):
    shutil.rmtree(os.path.dirname(BUILD))
os.makedirs(os.path.dirname(BUILD))
shutil.copytree(ORIG, BUILD)

def sha256(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for chunk in iter(lambda: f.read(1 << 20), b''):
            h.update(chunk)
    return h.hexdigest()

# plugin 1.2.2 (protocol-compatible with the v1.2.1 script, understands new VIAN flags + gapless)
shutil.copy2(os.path.join(UPD, 'plugins', 'vi-emotes-pose.asi'), os.path.join(BUILD, 'plugins', 'vi-emotes-pose.asi'))
assert sha256(os.path.join(BUILD, 'plugins', 'vi-emotes-pose.asi')) == sha256(os.path.join(UPD, 'plugins', 'vi-emotes-pose.asi'))
assert sha256(os.path.join(BUILD, 'plugins', 'vi-emotes-pose.ini')) == sha256(os.path.join(UPD, 'plugins', 'vi-emotes-pose.ini'))

def read_vian_header(path):
    b = open(path, 'rb').read(68)
    assert b[:4] == b'VIAN'
    return struct.unpack_from('<IfIIIII', b, 4)

def trim_trailing_silence(raw, rate=24000):
    x = np.frombuffer(raw, dtype='<i2')
    if len(x) == 0:
        return raw
    peak = int(np.abs(x.astype(np.int32)).max())
    thr = max(1, min(16, peak // 1024))
    idx = np.nonzero(np.abs(x.astype(np.int32)) > thr)[0]
    if len(idx) == 0:
        return raw
    last = int(idx[-1]) + 1
    minimum = rate // 100
    guard = rate // 500
    if len(x) - last >= minimum:
        keep = min(len(x), last + guard)
        return x[:keep].astype('<i2').tobytes()
    return raw

rows = []
rebuilt = []
silent_intro = []
for i, eid in enumerate(WANTED):
    ci = CAT[eid]
    src_v = os.path.join(UPD, 'scripts', 'vi_emotes', 'poses', eid + '.vian')
    dst_v = os.path.join(BUILD, 'scripts', 'vi_emotes', 'poses', eid + '.vian')
    shutil.copy2(src_v, dst_v)
    version, fps, frames, bones, loops, start, flags = read_vian_header(dst_v)
    intro_s = start / 30.0
    loop_s = (frames - start) / 30.0
    loops_b = bool(ci.get('loops', True))
    assert version == 3 and fps == 30 and loops == (1 if loops_b else 0) and flags in (3, 7), eid
    assert 0 <= start < frames
    src_dir = os.path.join(FULL, 'scripts', 'vi_emotes', 'rdr', eid)
    dst_dir = os.path.join(BUILD, 'scripts', 'vi_emotes', 'rdr', eid)
    os.makedirs(dst_dir, exist_ok=True)
    shutil.copy2(os.path.join(src_dir, 'icon.png'), os.path.join(dst_dir, 'icon.png'))
    # inspect fetched loop.wav
    lw = os.path.join(src_dir, 'loop.wav')
    with wave.open(lw, 'rb') as w:
        lraw = w.readframes(w.getnframes())
    la = np.frombuffer(lraw, dtype='<i2').astype(np.float32) / 32768.0
    lrms = float(np.sqrt(np.mean(la * la)))
    has_intro = os.path.isfile(os.path.join(src_dir, 'intro.wav'))
    intro_eff = has_intro
    if has_intro and lrms >= 0.001:
        # some upstream emotes ship a silent placeholder intro.wav next to a good loop.wav:
        # treat those as loop-only instead of copying a silent intro track
        with wave.open(os.path.join(src_dir, 'intro.wav'), 'rb') as w:
            iraw0 = w.readframes(w.getnframes())
        ia = np.frombuffer(iraw0, dtype='<i2').astype(np.float32) / 32768.0
        if len(ia) == 0 or float(np.sqrt(np.mean(ia * ia))) < 0.001:
            has_intro = False
            intro_eff = False
            silent_intro.append(eid)
    if has_intro and lrms < 0.001:
        # Upstream one-shot music cue: full audio is in intro.wav, loop.wav is pure silence.
        # Rebuild loop.wav from the cue (trailing silence trimmed) and play it as the looping track.
        with wave.open(os.path.join(src_dir, 'intro.wav'), 'rb') as w:
            params = w.getparams()
            iraw = w.readframes(w.getnframes())
        assert (params.nchannels, params.sampwidth, params.framerate, params.comptype) == (1, 2, 24000, 'NONE')
        trimmed = trim_trailing_silence(iraw)
        assert len(trimmed) >= 24000
        with wave.open(os.path.join(dst_dir, 'loop.wav'), 'wb') as w:
            w.setnchannels(1); w.setsampwidth(2); w.setframerate(24000)
            w.writeframes(trimmed)
        intro_eff = False
        rebuilt.append({'id': eid, 'label': ci['label'], 'cue_s': round(len(trimmed) / 48000.0, 3),
                        'loop_s': round(loop_s, 3), 'move': bool(ci['move'])})
    else:
        shutil.copy2(lw, os.path.join(dst_dir, 'loop.wav'))
        assert lrms >= 0.001, eid
        if has_intro:
            shutil.copy2(os.path.join(src_dir, 'intro.wav'), os.path.join(dst_dir, 'intro.wav'))
    move = bool(ci['move'])
    speed = float(ci['move_speed']) if move else 0.0
    rows.append({
        'id': eid, 'label': ci['label'], 'intro_s': intro_s, 'loop_s': loop_s, 'loops': loops_b,
        'move': move, 'move_speed': speed, 'forward_only': not move, 'move_pose': eid if move else None,
        'intro_wav': intro_eff, 'loop_wav': True, 'exp': bool(ci.get('exp')),
    })

# ---------------------------------------------------------------- add-on source files
# FX sprite names referenced by the generated FX catalog (+ p_glow used by the UI backdrop)
fx_cat_src = open(os.path.join(ADDON_SRC, 'scripts', 'lib', 'vi_emotes_fx_catalog.luau'), encoding='utf-8').read()
fx_names = sorted(set(re.findall(r'"(p_[a-z0-9_]+)"', fx_cat_src)))
assert 'p_glow' in fx_names and 'p_dot' in fx_names and 'p_star' in fx_names, fx_names
assert 'p_flame' not in fx_names, 'p_flame should be unused'
print('FX SPRITES', fx_names)

ADDON_FILES = [
    'scripts/vi_emotes.luau',
    'scripts/lib/vi_emotes_fx.luau',
    'scripts/lib/vi_emotes_fx_catalog.luau',
    'scripts/lib/vi_emotes_fx_clock.luau',
    'scripts/lib/vi_emotes_icons.luau',
    'scripts/lib/vi_emotes_icons_1.luau',
    'scripts/lib/vi_emotes_icons_2.luau',
    'scripts/lib/vi_emotes_icons_3.luau',
    'scripts/lib/vi_emotes_list.luau',
    'scripts/lib/vi_emotes_rdr.luau',
    'scripts/lib/vi_emotes_rdr_1.luau',
    'scripts/lib/vi_emotes_rdr_2.luau',
    'scripts/lib/vi_emotes_rdr_3.luau',
    'scripts/lib/vi_emotes_ui.luau',
    'scripts/vi_emotes/ui/font_title.ttf',
    'scripts/vi_emotes/ui/font_label.ttf',
    'scripts/vi_emotes/ui/font_small.ttf',
    'scripts/vi_emotes/ui/OFL-Barlow.txt',
] + [f'scripts/vi_emotes/fx/{n}.png' for n in fx_names]
for rel in ADDON_FILES:
    srcp = os.path.join(ADDON_SRC, rel)
    dstp = os.path.join(BUILD, rel)
    assert os.path.isfile(srcp), srcp
    assert not os.path.exists(dstp), ('addon file would overwrite original', rel)
    os.makedirs(os.path.dirname(dstp), exist_ok=True)
    shutil.copy2(srcp, dstp)

# ---------------------------------------------------------------- patch main script
sp = os.path.join(BUILD, 'scripts', 'vi_emotes.luau')
src = open(sp, encoding='utf-8', newline='').read()
crlf = '\r\n' in src
nl = '\r\n' if crlf else '\n'

def n(s):
    return s.replace('\n', nl)

def apply_patch(name, old, new):
    global src
    o, w = n(old), n(new)
    c = src.count(o)
    assert c == 1, ('patch anchor count', name, c)
    src = src.replace(o, w)

def replace_between(name, start_marker, end_marker, new_mid):
    global src
    s, e = n(start_marker), n(end_marker)
    assert src.count(s) == 1, ('between start count', name, src.count(s))
    assert src.count(e) == 1, ('between end count', name, src.count(e))
    i = src.index(s)
    j = src.index(e)
    assert j > i, ('between order', name)
    src = src[:i] + n(new_mid) + src[j:]

# 1. header comment
apply_patch('header', r'''--   B (hold)            open the wheel, release B to play the highlighted emote
--   B (tap)             stop the emote, or play the last one again
--   In the wheel        1-8 pick a slot, 0 clears it (release = nothing happens),
--                       MOUSE WHEEL, COMMA / PERIOD or PAGE UP / PAGE DOWN change page,
--                       the mouse (with vise-mnk mouse look) or the right stick aims
--   Controller          hold D-pad LEFT to open the wheel, right stick aims,
--                       LB / RB (L1 / R1) change page, B (Circle) cancels, Y (Triangle) toggles NPC sync,
--                       release D-pad LEFT to play; tap D-pad LEFT stops / repeats last emote
--   Y                   NPC sync: people nearby dance your emote with you; Y again stops them
--   W during a walking emote (marked "W" in the wheel) walks while you dance;
--   any other move (A, S, D, SPACE) ends the emote.
''', r'''--   B (hold)            open the wheel, release B to play the highlighted emote
--   B (tap)             stop the emote, or play the last one again
--   In the wheel        1-8 pick a slot, 0 clears it (release = nothing happens),
--                       A-Z or / starts emote search (type a name), BACKSPACE deletes,
--                       TAB pins the wheel open and toggles typing, UP / DOWN move the
--                       selection, ENTER plays, ESC clears the search or closes the wheel,
--                       MOUSE WHEEL, COMMA / PERIOD or PAGE UP / PAGE DOWN change page,
--                       the mouse (with vise-mnk mouse look) or the right stick aims
--   Controller          hold D-pad LEFT to open the wheel, right stick aims,
--                       LB / RB (L1 / R1) change page, B (Circle) cancels, A plays while pinned,
--                       Y (Triangle) toggles NPC sync, X (Square) resets / unstucks,
--                       release D-pad LEFT to play; tap D-pad LEFT stops / repeats last emote
--   Y                   NPC sync: people nearby dance your emote with you; Y again stops them
--   SHIFT + R           reset / unstuck while the wheel is open (when the wheel key is not R)
--   W during a walking emote (marked "W" in the wheel) walks while you dance;
--   any other move (A, S, D, SPACE) ends the emote.
--   FX                  emotes with visual effects (marked "FX") draw them on the HUD:
--                       rings, particles, beams, lightning, fireworks (e.g. Timeless' clock).
''')

# 2. attach the UI module right after ui_sound()
apply_patch('attach', r'''        ui_sound_cache[name] = ui_path
        pcall(vise.audio.play, ui_path)
    end
end

-- ---------------------------------------------------------------------------
-- Natives (script tick only)
-- ---------------------------------------------------------------------------
''', r'''        ui_sound_cache[name] = ui_path
        pcall(vise.audio.play, ui_path)
    end
end

-- Redesigned wheel, search, HUD toast and status cards (scripts/lib/vi_emotes_ui.luau).
-- Only two fields are added to vx: the main chunk is at Luau's 200-local limit.
vx.UIX = require("vi_emotes_ui")
vx.UIX.attach({
    get_pages = function()
        return pages
    end,
    get_all = function()
        return all_emotes
    end,
    get_ui = function()
        return ui
    end,
    get_settings = function()
        return settings
    end,
    get_sync = function()
        return sync_on
    end,
    get_current = function()
        return current
    end,
    sound = ui_sound,
})

-- ---------------------------------------------------------------------------
-- Natives (script tick only)
-- ---------------------------------------------------------------------------
''')

# 3. page_slots / change_page follow the UI module (search results override the wheel pages)
apply_patch('page_slots', r'''local function page_slots(): number
    local page = pages[ui.page]
    return if page then #page.emotes else 0
end
''', r'''local function page_slots(): number
    local page = vx.UIX.page(ui.page)
    return if page then #page else 0
end
''')

apply_patch('change_page', r'''local function change_page(delta: number)
    if #pages == 0 then
        return
    end
    ui.page = ((ui.page - 1 + delta) % #pages) + 1
    ui_sound("nav")
    if ui.slot and ui.slot > page_slots() then
        ui.slot = nil
    end
end
''', r'''local function change_page(delta: number)
    local count = vx.UIX.page_count()
    if count == 0 then
        return
    end
    ui.page = ((ui.page - 1 + delta) % count) + 1
    ui_sound("nav")
    if ui.slot and ui.slot > page_slots() then
        ui.slot = nil
    end
end
''')

# 4. open_wheel notifies the UI module
apply_patch('open_wheel_open', r'''    if open then
        -- settle pad buttons so anything already held when opening does not trigger at once
''', r'''    if open then
        vx.UIX.opened()
        -- settle pad buttons so anything already held when opening does not trigger at once
''')

apply_patch('open_wheel_close', r'''    else
        block_grace_t = 0.20
    end
    pcall(vise.events.emit, "vi_emotes:pose", { cmd = "wheel", open = if open then "1" else "0" })
''', r'''    else
        vx.UIX.closed()
        block_grace_t = 0.20
    end
    pcall(vise.events.emit, "vi_emotes:pose", { cmd = "wheel", open = if open then "1" else "0" })
''')

# 5. wheel_input: search typing + UI actions first, then the original wheel logic
replace_between('wheel_input', 'local function wheel_input()\n',
    '-- "forward" (W, or the left stick) and "other" moves (A, S, D, SPACE)\n', r'''local function wheel_input()
    poll_pad_edges()
    if settings.pad_button ~= "B" and pad_pressed("B") then
        open_wheel(false)
        wheel_cancelled = true
        return
    end
    if settings.pad_button ~= "Y" and pad_pressed("Y") then
        enqueue({ kind = "sync" })
    end
    local action, chosen = vx.UIX.input()
    if action == "play" and chosen then
        open_wheel(false)
        wheel_cancelled = true
        vx.walk_reset = true
        enqueue({ kind = "play", emote = chosen })
        return
    elseif action == "close" then
        open_wheel(false)
        wheel_cancelled = true
        return
    end
    local typing = vx.UIX.is_typing()
    local shift = key_down("SHIFT") or key_down("LSHIFT") or key_down("RSHIFT")
    local reset_kb = settings.wheel_key ~= "R" and shift and key_pressed("R") and not typing
    local reset_pad = settings.pad_button ~= "X" and pad_pressed("X")
    if reset_kb or reset_pad then
        open_wheel(false)
        wheel_cancelled = true
        pose_stop(nil)
        music_stop()
        jobs = {}
        enqueue({ kind = "reset" })
        return
    end
    if wheel_scroll ~= 0 then
        -- Fortnite convention: scroll down (negative delta) = next page (+1), scroll up = previous (-1)
        change_page(-wheel_scroll)
        wheel_scroll = 0
    end
    local pad_prev_btn = if settings.pad_page_mode == "BUMPERS" then "LB" else "LT"
    local pad_next_btn = if settings.pad_page_mode == "BUMPERS" then "RB" else "RT"
    if (not typing and key_pressed("COMMA")) or key_pressed("PAGEUP") or (settings.pad_button ~= pad_prev_btn and pad_pressed(pad_prev_btn)) then
        change_page(-1)
    end
    if (not typing and key_pressed("PERIOD")) or key_pressed("PAGEDOWN") or (settings.pad_button ~= pad_next_btn and pad_pressed(pad_next_btn)) then
        change_page(1)
    end
    local n = page_slots()
    if not typing then
        for i = 1, math.min(n, SLOTS) do
            if key_pressed(tostring(i)) then
                select_slot(i)
            end
        end
        if key_pressed("0") then
            select_slot(nil)
        end
    end
    local rx, ry = pad_axis("RX"), pad_axis("RY")
    if rx * rx + ry * ry > 0.36 and n > 0 then
        local a = math.atan2(rx, ry) -- 0 at the top, clockwise
        if a < 0 then
            a += 2 * math.pi
        end
        local slot = math.floor((a + math.pi / SLOTS) / (2 * math.pi / SLOTS)) % SLOTS + 1
        if slot <= n then
            select_slot(slot)
        end
    end
    block_wheel_controls()
end

''')

# 6. input tick: UI clock, deferred walk flag, pinned wheel, search-aware release
apply_patch('tick_top', r'''vise.on_tick(function(dt: number)
    local step = if dt > 0 and dt < 0.5 then dt else 1 / 60

    if ui.toast_t > 0 then
        ui.toast_t -= step
    end
''', r'''vise.on_tick(function(dt: number)
    local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
    vx.UIX.tick(step)
    if vx.walk_reset then
        vx.walk_reset = false
        walk_asked = false
    end

    if ui.toast_t > 0 then
        ui.toast_t -= step
    end
''')

apply_patch('tick_release', r'''        elseif hold_down then
            hold_down = false
            if ui.wheel_open then
                open_wheel(false)
                local page = pages[ui.page]
                local emote = if page and ui.slot then page.emotes[ui.slot] else nil
                if emote then
                    walk_asked = false
                    enqueue({ kind = "play", emote = emote })
                end
            elseif not wheel_cancelled and hold_t < HOLD_OPEN_S and settings.quick_tap then
                if current then
                    enqueue({ kind = "stop", everyone = false })
                elseif last_emote then
                    walk_asked = false
                    enqueue({ kind = "play", emote = last_emote })
                end
            end
        end
    end
''', r'''        elseif hold_down then
            hold_down = false
            if ui.wheel_open and not vx.UIX.is_pinned() then
                local emote = vx.UIX.selected(ui.page, ui.slot)
                open_wheel(false)
                if emote then
                    walk_asked = false
                    enqueue({ kind = "play", emote = emote })
                end
            elseif not ui.wheel_open and not wheel_cancelled and hold_t < HOLD_OPEN_S and settings.quick_tap then
                if current then
                    enqueue({ kind = "stop", everyone = false })
                elseif last_emote then
                    walk_asked = false
                    enqueue({ kind = "play", emote = last_emote })
                end
            end
        end
        if ui.wheel_open and vx.UIX.is_pinned() and not down then
            wheel_input()
        end
    end
''')

# 7. VISE custom menu: search page + bridge size cap (VISE limit is 32 KiB)
apply_patch('menu_search', r'''        -- the emotes, 20 to a page
        local per = 20
        for p = 1, math.ceil(#rdr_emotes / per) do
            local first, last = (p - 1) * per + 1, math.min(p * per, #rdr_emotes)
            local page = bridge:add_menu(`vi_emotes_rdr_{p}`, `VI Emotes: {first}-{last}`, "")
''', r'''        local search_page = bridge:add_menu("vi_emotes_search", "VI Emotes: Search", "")
        search_page:add_action("tip", "Search the wheel: type A-Z", "Open the emote wheel and type a name to search every emote (TAB pins the wheel open, UP/DOWN or 1-8 pick a result, ENTER plays, ESC clears). Listed below: the first wheel pages that fit VISE's 32 KiB custom-menu limit.", function() end)
        -- the emotes, 20 to a page (capped so the bridge JSON stays inside VISE's 32 KiB limit)
        local per = 20
        for p = 1, math.ceil(#rdr_emotes / per) do
            if #(bridge:to_json()) > 27000 then
                search_page:set_label("tip", `Search all {#rdr_emotes} emotes in the wheel (type A-Z)`)
                break
            end
            local first, last = (p - 1) * per + 1, math.min(p * per, #rdr_emotes)
            local page = bridge:add_menu(`vi_emotes_rdr_{p}`, `VI Emotes: {first}-{last}`, "")
''')

# 8. HUD section: the wheel / search / toast / cards are drawn by vi_emotes_ui.luau
replace_between('hud', 'local fonts = {}\n',
    '-- ---------------------------------------------------------------------------\n-- Cleanup on reload / removal\n', r'''-- The wheel, the search overlay, the HUD toast and the status cards are drawn by
-- scripts/lib/vi_emotes_ui.luau (vx.UIX); this section pre-warms textures and forwards frames.

-- Pre-warm wheel background, selection wedges, FX sprites and emote icons in the background
-- (2 per HUD frame at alpha 0) so opening the wheel or searching never decodes PNGs synchronously
-- on the render thread.
local prewarm_list: { string } = {}
local prewarm_idx = 1
;(function() -- own frame: keeps these temporaries out of the main chunk's 200 registers
    local seen_tex: { [string]: boolean } = {}
    local function push_tex(p: string?)
        if type(p) == "string" and p ~= "" and not seen_tex[p] then
            seen_tex[p] = true
            table.insert(prewarm_list, p)
        end
    end
    push_tex(UI_DIR .. "wheel_base.png")
    for i = 1, SLOTS do
        push_tex(UI_DIR .. `wheel_sel_{i}.png`)
    end
    for _, name in ipairs({ "p_bill", "p_bubble", "p_confetti", "p_diamond", "p_dot", "p_drop", "p_glow", "p_heart", "p_moon", "p_note", "p_petal", "p_snow", "p_star", "p_star5" }) do
        push_tex("vi_emotes/fx/" .. name .. ".png")
    end
    for _, e in ipairs(rdr_emotes) do
        push_tex(e.icon)
    end
end)()

vise.ui.on_hud(function()
    local ok, vw, vh = pcall(vise.ui.viewport_size)
    if not ok or not vw or vw <= 0 or vh <= 0 then
        return
    end
    if not ui.wheel_open and prewarm_idx <= #prewarm_list then
        local last = math.min(#prewarm_list, prewarm_idx + 1)
        for i = prewarm_idx, last do
            pcall(vise.ui.draw_image, prewarm_list[i], 0, 0, 1, 1, 1, 1, 1, 0)
        end
        prewarm_idx = last + 1
    end
    if ui.wheel_open then
        vx.guarded("wheel_ui", vx.UIX.draw_wheel, vw, vh)
    else
        vx.guarded("hud_ui", vx.UIX.draw_hud, vw, vh)
    end
end)

''')

# sanity: the removed helpers must be gone, the new hooks present
for gone in ('local fonts = {}', 'local function with_font(', 'local function text_centered(', 'local function wrap2(', 'local function draw_wheel('):
    assert n(gone) not in src, ('old HUD helper still present', gone)
for want in ('vx.UIX = require("vi_emotes_ui")', 'vx.UIX.draw_wheel', 'vx.UIX.draw_hud', 'vx.UIX.is_pinned()', 'vx.UIX.selected(ui.page, ui.slot)', 'vi_emotes_search'):
    assert want in src, ('patched main script missing', want)
open(sp, 'w', encoding='utf-8', newline='').write(src)
print('MAIN SCRIPT patched:', os.path.getsize(sp), 'bytes, crlf', crlf)

# ---------------------------------------------------------------- patch catalog
cp = os.path.join(BUILD, 'scripts', 'lib', 'vi_emotes_rdr.luau')
orig_cat = open(cp, encoding='utf-8', newline='').read()
cnl = '\r\n' if '\r\n' in orig_cat else '\n'
base = orig_cat.rstrip()
assert base.endswith('}')
if base.endswith('\r'):
    base = base[:-1]

def lua_str(s):
    """Lua string literal: UTF-8 bytes outside printable ASCII become \\ddd decimal escapes
    (Luau has no \\uXXXX escapes; decimal byte escapes keep the exact UTF-8 text)."""
    out = ['"']
    for b in s.encode('utf-8'):
        if b == 0x22:
            out.append('\\"')
        elif b == 0x5c:
            out.append('\\\\')
        elif 32 <= b <= 126:
            out.append(chr(b))
        else:
            out.append('\\%03d' % b)
    out.append('"')
    return ''.join(out)

def lua_unquote(s):
    out = bytearray()
    i = 0
    while i < len(s):
        c = s[i]
        if c == '\\':
            nxt = s[i + 1]
            if nxt.isdigit():
                j = i + 1
                while j < len(s) and j < i + 4 and s[j].isdigit():
                    j += 1
                out.append(int(s[i + 1:j]))
                i = j
            else:
                out.extend({'n': b'\n', 't': b'\t', 'r': b'\r'}.get(nxt, nxt.encode('latin-1')))
                i += 2
        else:
            out.extend(c.encode('utf-8'))
            i += 1
    return out.decode('utf-8')

lua_rows = []
for r in rows:
    row = (f'    {{ id = "{r["id"]}", label = {lua_str(r["label"])}, '
           f'intro_s = {r["intro_s"]:.3f}, loop_s = {r["loop_s"]:.3f}, loops = {str(r["loops"]).lower()}, '
           f'move = {str(r["move"]).lower()}, move_speed = {r["move_speed"]:.3f}, '
           f'forward_only = {str(r["forward_only"]).lower()}, '
           + (f'move_pose = "{r["move_pose"]}", ' if r['move_pose'] else '')
           + f'intro_wav = {str(r["intro_wav"]).lower()}, loop_wav = true, is_new = true }},')
    lua_rows.append(row)
N_NEW = len(rows)
added_comment = f'    -- Added Fortnite emotes ({N_NEW} imported animations with their music and icons).'
new_cat = base[:-1] + (added_comment.replace('\n', '') + cnl) + (cnl.join(lua_rows)) + cnl + '}' + cnl

# update header comment
first_nl = new_cat.index('\n')
if cnl == '\r\n':
    first_line_end = new_cat.index('\r\n') + 2
else:
    first_line_end = first_nl + 1
header_note = f'-- Fortnite add-on: the original 129 entries are unchanged; {N_NEW} Fortnite emotes are appended at the end.{cnl}'
new_cat = new_cat[:first_line_end] + header_note + new_cat[first_line_end:]
open(cp, 'w', encoding='utf-8', newline='').write(new_cat)

# ---------------------------------------------------------------- README
stats = {
    'orig': 129,
    'total': 129 + N_NEW,
    'new': N_NEW,
    'intro': sum(1 for r in rows if r['intro_wav']),
    'loop_only': sum(1 for r in rows if not r['intro_wav']),
    'traversal': sum(1 for r in rows if r['move']),
    'stationary': sum(1 for r in rows if not r['move']),
    'rebuilt': len(rebuilt),
    'fx': len(fx_names) and len(re.findall(r'^\["[a-z0-9_]+"\]\s*=\s*\{', fx_cat_src, re.M)),
    'exp': sum(1 for r in rows if r['exp']),
    'oneshot': sum(1 for r in rows if not r['loops']),
    'silent_intro': len(silent_intro),
    'pages': (129 + N_NEW + 7) // 8,
}
assert stats['fx'] == 115, stats['fx']
assert stats['total'] == 550 and stats['traversal'] == 48 and stats['oneshot'] == 3, stats
assert stats['intro'] + stats['rebuilt'] + stats['silent_intro'] == 339, stats
assert stats['intro'] + stats['loop_only'] == 421, stats

lines = []
lines.append('VI EMOTES v1.2.1 + 421 FORTNITE EMOTES  (550 TOTAL)')
lines.append('==========================================================')
lines.append('')
lines.append('This package is the original VI Emotes v1.2.1 mod (129 emotes) extended with')
lines.append('421 Fortnite emotes, each with its animation, music/audio and icon. It also')
lines.append('adds a redesigned emote wheel with instant search over every emote, a cleaner')
lines.append('HUD, and visual effects (FX) for every emote that has them (e.g. Timeless).')
lines.append('')
lines.append(f'Total wheel entries: {stats["total"]} ({stats["pages"]} pages of 8). The original 129 entries are')
lines.append('first and unchanged; the 421 Fortnite emotes are appended directly after them')
lines.append('(from page 17, slot 2, to page 69, slot 6).')
lines.append('')
lines.append('INSTALL')
lines.append('  1. Close GTA VI / your runner.')
lines.append('  2. Extract this zip into your VISE mod folder (the folder that already')
lines.append('     contains "plugins" and "scripts" from VI Emotes v1.2.1) and overwrite')
lines.append('     when asked. No other files are needed and no settings are reset.')
lines.append('  3. Restart the game. The pose plugin logs "vi-emotes-pose 1.2.2"; the new')
lines.append('     script logs "[VI Emotes] ready" and "[VI FX] ready".')
lines.append('  Requirements: GTA VI 1.0.2.1 on VODKA / larp-more-better with VISE 0.7.0+.')
lines.append('')
lines.append('NEW: REDESIGNED WHEEL + EMOTE SEARCH')
lines.append('  - New wheel look (scripts/lib/vi_emotes_ui.luau): dark navy wheel with the cyan')
lines.append('    selection wedge, rounded icon tiles with slot pills and labels, badges (FX,')
lines.append('    W = traversal, EXP = experimental), a hub that shows the highlighted emote,')
lines.append('    its type/effects and the page, status chips (PINNED, SYNC ON) and keycap')
lines.append('    hint rows. Bundled UI fonts: Barlow Condensed Bold / SemiBold / Medium.')
lines.append('  - New HUD: rounded toast pill in the lower centre, optional status cards in')
lines.append('    the lower left when "Show status HUD" is on (active emote with MUSIC /')
lines.append('    WALKING chips, NPC sync card with the count).')
lines.append('  - Search: while the wheel is open, just start typing a name (A-Z). Press /')
lines.append('    to focus an empty search box. Backspace deletes. TAB pins the wheel open')
lines.append('    and switches between typing and navigating. UP / DOWN move through the')
lines.append('    results, 1-8 select a result directly, ENTER plays it, ESC clears the search')
lines.append('    or closes the wheel. Shift gives capitals; digits, spaces, apostrophes,')
lines.append('    commas, periods, hyphens and slashes can be typed. Matching ignores case,')
lines.append('    accents and apostrophes (so "pele", "cliche" and "pelé" all match) and')
lines.append('    multi-word queries match emotes containing every word, in any order.')
lines.append('    Results are ranked exact > prefix > word start > substring > id; 8 results')
lines.append('    per page (mouse wheel / COMMA / PERIOD / PAGE UP / PAGE DOWN / LB / RB).')
lines.append('    Search covers all 550 emotes, original and Fortnite alike.')
lines.append('  - Pinned wheel: TAB (or typing) pins the wheel open; when pinned the wheel')
lines.append('    key no longer has to be held: ENTER or pad A plays the highlighted emote,')
lines.append('    ESC or pad B closes it.')
lines.append('')
lines.append('NEW: VISUAL EFFECTS (FX)')
lines.append(f'  - {stats["fx"]} of the new Fortnite emotes have visual effects; they are marked "FX" on the')
lines.append('    wheel and listed with their type in the hub. Effects are drawn on the HUD in')
lines.append('    world space around your character (no props, effects only): ground rings,')
lines.append('    orbiting / rising / falling / bursting particles and fountains, light beams,')
lines.append('    lightning and fireworks, plus the golden Timeless clock face with roman')
lines.append('    numerals and moving hands. Effects start, stop and pause with the emote,')
lines.append('    keep their timeline when you switch between the standing and walking clip,')
lines.append('    and are not spawned for synced NPCs.')
lines.append('  - FX code: scripts/lib/vi_emotes_fx.luau + scripts/lib/vi_emotes_fx_catalog.luau;')
lines.append(f'    sprites: scripts/vi_emotes/fx/p_*.png ({len(fx_names)} 64x64 RGBA textures).')
lines.append('')
lines.append('CONTROLS IN THE WHEEL')
lines.append('  Keyboard / mouse    1-8 pick a slot, 0 clears it, A-Z or / start search, BACKSPACE')
lines.append('                      deletes, TAB toggles typing / pins the wheel, UP / DOWN move the')
lines.append('                      selection, ENTER plays, ESC clears the search or closes,')
lines.append('                      SHIFT + R reset / unstuck, SHIFT + letter = capital letter,')
lines.append('                      mouse wheel / COMMA / PERIOD / PAGE UP / PAGE DOWN change page,')
lines.append('                      mouse (with vise-mnk mouse look) or right stick aims')
lines.append('  Controller          hold D-pad LEFT to open, right stick aims / selects, LB / RB')
lines.append('                      (L1 / R1) change page, A plays (while pinned), B (Circle) cancels,')
lines.append('                      Y (Triangle) toggles NPC sync, X (Square) resets / unstucks,')
lines.append('                      release D-pad LEFT to play; tap D-pad LEFT stops / repeats')
lines.append('  Outside the wheel  unchanged: hold/tap the wheel key, Y = NPC sync,')
lines.append('                      W during traversal emotes walks, A/S/D/SPACE cancels.')
lines.append('')
lines.append('VISE MENU')
lines.append('  "VI Emotes" keeps all original settings (same storage, nothing is reset).')
lines.append('  New page "VI Emotes: Search" explains wheel search. VISE caps custom-menu')
lines.append('  bridge data at 32 KiB, so the static emote list shows the first 16 wheel')
lines.append('  pages (320 emotes); all 550 emotes are in the wheel and reachable by search.')
lines.append('')
lines.append('WHAT CHANGED VS. THE ORIGINAL VI-EMOTES-v1.2.1.ZIP')
lines.append('  - plugins/vi-emotes-pose.asi updated 1.0.23 -> 1.2.2 (same VISE event protocol,')
lines.append('    same .ini). Required for the new Fortnite poses (anatomical-frame and')
lines.append('    bind-delta flags); adds gapless music-loop trimming and holds the pause sync.')
lines.append('  - scripts/vi_emotes.luau:')
lines.append('      * rdr catalog entries accept an optional "move_pose" clip name;')
lines.append('      * the walk toggle plays "current.move_pose" when present (imported')
lines.append('        traversal emotes reuse their own .vian while walking);')
lines.append('      * imported "fn_*" emotes request gapless looping in music_play;')
lines.append('      * hooks the new UI module (vx.UIX) for wheel, search, toast and HUD cards;')
lines.append('      * wheel input routes keys through the UI while search is focused and keeps')
lines.append('        the wheel open while pinned; release still plays the highlighted emote;')
lines.append('      * HUD pre-warms the new wheel art, FX sprites and all emote icons;')
lines.append('      * menu bridge adds the "VI Emotes: Search" page and stops adding emote')
lines.append('        pages before the 32 KiB bridge limit is reached.')
lines.append('  - scripts/lib/vi_emotes_rdr.luau: the 129 original entries are byte-for-byte')
lines.append(f'    unchanged; {N_NEW} Fortnite entries are appended.')
lines.append('  - NEW scripts/lib/vi_emotes_ui.luau      redesigned wheel, search, HUD toast/cards')
lines.append('  - NEW scripts/lib/vi_emotes_fx.luau      HUD visual effects renderer')
lines.append('  - NEW scripts/lib/vi_emotes_fx_catalog.luau  effect definitions for 115 emotes')
lines.append(f'  - NEW scripts/vi_emotes/fx/p_*.png       {len(fx_names)} particle/effect sprites')
lines.append('  - NEW scripts/vi_emotes/ui/font_title.ttf, font_label.ttf, font_small.ttf,')
lines.append('    OFL-Barlow.txt (Barlow fonts, SIL Open Font License 1.1)')
lines.append(f'  - scripts/vi_emotes/poses/: {N_NEW} new .vian animations (66 bones, 30 fps, VIAN v3).')
lines.append(f'  - scripts/vi_emotes/rdr/: {N_NEW} new folders with loop.wav, icon.png, plus')
lines.append('    intro.wav where the emote has an intro.')
lines.append('  - Everything else from v1.2.1 (settings, keybinds, original poses, sounds,')
lines.append('    music and icons) is untouched.')
lines.append('')
lines.append('NEW EMOTES')
lines.append(f'  {stats["new"]} total: {stats["stationary"]} stationary + {stats["traversal"]} traversal (marked W: hold W /')
lines.append('  left stick while dancing to walk with the movement clip).')
lines.append('  Selection: 100 curated Fortnite classics, originals and hit-song emotes;')
lines.append('  250 more hit-song / music emotes; 71 iconic loop-only dances.')
lines.append(f'  {stats["intro"]} have an intro + loop music track; {stats["loop_only"]} use a looping track only.')
lines.append(f'  1 emote is experimental (marked EXP): Baller.')
lines.append(f'  {stats["oneshot"]} are one-shot performances that play once and stop (Hiccups, HULK SMASH!,')
lines.append('  Viking War Cry); all other emotes loop until you cancel.')
lines.append(f'  {stats["fx"]} emotes have visual effects (marked FX), including Timeless (golden clock).')
lines.append('')
lines.append(f'  Note on audio: {stats["rebuilt"]} of the imported emotes had a silent loop.wav in the')
lines.append('  upstream archive because the recovered music cue was one-shot. For those,')
lines.append('  loop.wav was rebuilt from that recovered cue (trailing silence trimmed) so the')
lines.append('  music repeats with the dance instead of going silent.')
lines.append(f'  {stats["silent_intro"]} more shipped a silent placeholder intro.wav next to a good loop.wav;')
lines.append('  the silent intro was dropped and they play loop-only. All other WAV files are')
lines.append('  unmodified upstream mono 24 kHz 16-bit PCM.')
lines.append('')
lines.append('CREDITS')
lines.append('  Original VI Emotes v1.2.1: skicarver522 / VI Emotes Contributors (MIT).')
lines.append('  Fortnite animations, recovered audio, icons, FX definitions and pose plugin')
lines.append('  1.2.2: CheesyPoofs346 / VI-Emotes (MIT). Fortnite is a trademark of Epic Games;')
lines.append('  this is a non-commercial fan mod.')
lines.append('  UI fonts: Barlow (Barlow Condensed Bold, SemiBold, Medium) by Jeremy Tribby,')
lines.append('  SIL Open Font License 1.1 - see scripts/vi_emotes/ui/OFL-Barlow.txt.')
lines.append('')
open(os.path.join(BUILD, 'README-FORTNITE-ADDON.txt'), 'w', encoding='utf-8', newline='\r\n').write('\n'.join(lines))

json.dump({'rows': rows, 'rebuilt': rebuilt, 'stats': stats}, open(os.path.join(BASE, 'build_report.json'), 'w', encoding='utf-8'), indent=1)

# ---------------------------------------------------------------- validate
print('BUILD', BUILD)
print('STATS', stats)
print('REBUILT LOOPS', len(rebuilt), [r['id'] for r in rebuilt])

errors = []
# 1. catalog checks
txt = open(cp, encoding='utf-8').read()
ids = re.findall(r'\bid\s*=\s*"([^"]+)"', txt)
labels = [lua_unquote(x) for x in re.findall(r'\blabel\s*=\s*"((?:\\.|[^"\\])*)"', txt)]
if len(ids) != 550: errors.append(f'catalog ids {len(ids)} != 550')
if len(set(ids)) != len(ids): errors.append('duplicate catalog ids')
norm = lambda s: re.sub(r'[^a-z0-9]+', ' ', s.lower()).strip()
if len({norm(x) for x in labels}) != len(labels): errors.append('duplicate normalized labels')
if ids[:129] != re.findall(r'\bid\s*=\s*"([^"]+)"', orig_cat): errors.append('original 129 ids changed')
if ids[129:] != WANTED: errors.append('appended ids != WANTED')
if labels[129:] != [CAT[e]['label'] for e in WANTED]: errors.append('appended labels mismatch cheesy catalog')
# original rows unchanged: new file = orig line 0, inserted note, then orig lines 1..(end-1) byte-identical, then '}' + new rows
ol = orig_cat.splitlines(); nl_ = txt.splitlines()
if not (nl_[0] == ol[0] and nl_[1] == header_note.strip() and nl_[2:len(ol)] == ol[1:-1] and nl_[-1].strip() == '}' and len(nl_) == len(ol) + 2 + N_NEW):
    errors.append(f'original catalog text changed (lines {len(nl_)} vs expected {len(ol) + 2 + N_NEW})')
if nl_[len(ol)].strip() != added_comment.strip(): errors.append('added-comment line mismatch: ' + repr(nl_[len(ol)][:80]))
# every catalog row's referenced files exist (all 550)
for m in re.finditer(r'\{ id = "([^"]+)".*?\},', txt):
    rowtxt = m.group(0); rid = m.group(1)
    if rid in [r['id'] for r in rows]:
        continue  # checked thoroughly below
    if not os.path.isfile(os.path.join(BUILD, 'scripts', 'vi_emotes', 'poses', rid + '.vian')):
        errors.append(f'original {rid} pose missing')
    if not os.path.isfile(os.path.join(BUILD, 'scripts', 'vi_emotes', 'rdr', rid, 'icon.png')):
        errors.append(f'original {rid} icon missing')
    if 'loop_wav = true' in rowtxt and not os.path.isfile(os.path.join(BUILD, 'scripts', 'vi_emotes', 'rdr', rid, 'loop.wav')):
        errors.append(f'original {rid} loop.wav missing')
    if 'intro_wav = true' in rowtxt and not os.path.isfile(os.path.join(BUILD, 'scripts', 'vi_emotes', 'rdr', rid, 'intro.wav')):
        errors.append(f'original {rid} intro.wav missing')
# 2. files + formats for the 421 new emotes
for r in rows:
    eid = r['id']
    pose = os.path.join(BUILD, 'scripts', 'vi_emotes', 'poses', eid + '.vian')
    if not os.path.isfile(pose): errors.append(f'{eid} missing pose'); continue
    b = open(pose, 'rb').read()
    version, fps, frames, bones, loops, start, flags = struct.unpack_from('<IfIIIII', b, 4)
    if b[:4] != b'VIAN' or version != 3 or fps != 30 or not (0 < bones < 256) or not (0 <= start < frames) or flags not in (3, 7) or loops != (1 if r['loops'] else 0):
        errors.append(f'{eid} bad vian header')
    offset = 68 + bones * 32; stride = 3 + bones * 4
    if len(b) != offset + frames * stride * 4: errors.append(f'{eid} vian size'); continue
    a = np.frombuffer(b, dtype='<f4', offset=offset).reshape(frames, stride)
    if not np.isfinite(a).all(): errors.append(f'{eid} non-finite pose')
    q = a[:, 3:].reshape(frames, bones, 4)
    if float(np.max(np.abs(np.linalg.norm(q, axis=-1) - 1))) >= 1e-4: errors.append(f'{eid} quat norms')
    if r['move']:
        mp = os.path.join(BUILD, 'scripts', 'vi_emotes', 'poses', r['move_pose'] + '.vian')
        if not os.path.isfile(mp): errors.append(f'{eid} missing move pose')
    folder = os.path.join(BUILD, 'scripts', 'vi_emotes', 'rdr', eid)
    for name in ['icon.png', 'loop.wav'] + (['intro.wav'] if r['intro_wav'] else []):
        p = os.path.join(folder, name)
        if not os.path.isfile(p): errors.append(f'{eid} missing {name}')
    if os.path.isfile(os.path.join(folder, 'intro.wav')) != r['intro_wav']:
        errors.append(f'{eid} intro.wav presence mismatch')
    for name in ['loop.wav', 'intro.wav']:
        p = os.path.join(folder, name)
        if not os.path.isfile(p): continue
        with wave.open(p, 'rb') as w:
            if (w.getnchannels(), w.getsampwidth(), w.getframerate(), w.getcomptype()) != (1, 2, 24000, 'NONE') or w.getnframes() <= 0:
                errors.append(f'{eid} {name} bad format'); continue
            raw = w.readframes(w.getnframes())
        x = np.frombuffer(raw, dtype='<i2').astype(np.float32) / 32768.0
        rms = float(np.sqrt(np.mean(x * x)))
        if rms < 0.001: errors.append(f'{eid} {name} silent rms={rms:.5f}')
        if len(raw) != w.getnframes() * 2: errors.append(f'{eid} {name} length')
    ic = open(os.path.join(folder, 'icon.png'), 'rb').read()
    if ic[:8] != b'\x89PNG\r\n\x1a\n' or ic[12:16] != b'IHDR': errors.append(f'{eid} bad icon png')
# 3. original tree diff
changed = []
added = []
for root, dirs, files in os.walk(BUILD):
    rel_root = os.path.relpath(root, BUILD)
    for f in files:
        rel = os.path.normpath(os.path.join(rel_root, f))
        bp = os.path.join(root, f)
        op = os.path.join(ORIG, rel)
        if not os.path.exists(op):
            added.append(rel)
        elif sha256(bp) != sha256(op):
            changed.append(rel)
if sorted(changed) != sorted(['plugins\\vi-emotes-pose.asi', 'scripts\\vi_emotes.luau', 'scripts\\lib\\vi_emotes_rdr.luau']):
    errors.append('unexpected changed files: ' + repr(changed))
added_fn = [a for a in added if a.startswith('scripts\\vi_emotes\\')]
non_fn_added = sorted(a for a in added if not a.startswith('scripts\\vi_emotes\\'))
expect_fn = N_NEW * 3 + stats['intro'] + len(fx_names) + 4  # poses + icons + loop.wav + intro.wav + fx sprites + 3 fonts + OFL
if len(added_fn) != expect_fn:
    errors.append(f'added asset count {len(added_fn)} expected {expect_fn}')
expect_non_fn = sorted(['README-FORTNITE-ADDON.txt'] + [r.replace('/', '\\') for r in ADDON_FILES if r.endswith('.luau')])
if non_fn_added != expect_non_fn:
    errors.append('unexpected added non-asset files: ' + repr(non_fn_added))
print('CHANGED', changed)
print('ADDED', len(added), '(asset files', len(added_fn), '+', non_fn_added, ')')

# 4. Luau syntax + global checks on the final files
def compile_ok(rel):
    path = os.path.join(BUILD, rel)
    r = subprocess.run([LUAU_COMPILE, path], capture_output=True, text=True)
    return r.returncode == 0, (r.stderr or r.stdout or '').strip()

def unknown_globals(rel):
    path = os.path.join(BUILD, rel)
    r = subprocess.run([LUAU_ANALYZE, path], capture_output=True, text=True)
    out = (r.stdout or '') + (r.stderr or '')
    return sorted(set(re.findall(r"Unknown global '([^']+)'", out)))

HAVE_LUAU = os.path.isfile(LUAU_COMPILE) and os.path.isfile(LUAU_ANALYZE)
if not HAVE_LUAU:
    print('NOTE: tools/luau/luau-compile.exe and luau-analyze.exe not found - skipping Luau compile/global checks')
for rel in (['scripts/vi_emotes.luau', 'scripts/lib/vi_emotes_rdr.luau', 'scripts/lib/vi_emotes_ui.luau',
             'scripts/lib/vi_emotes_fx_catalog.luau', 'scripts/lib/vi_emotes_fx.luau'] if HAVE_LUAU else []):
    ok, msg = compile_ok(rel)
    if not ok: errors.append(f'luau-compile failed: {rel}: {msg[:300]}')
    gl = unknown_globals(rel)
    allowed = ['vise'] if rel in ('scripts/vi_emotes.luau', 'scripts/lib/vi_emotes_fx.luau', 'scripts/lib/vi_emotes_ui.luau') else []
    if gl != allowed: errors.append(f'unexpected globals in {rel}: {gl}')
main_size = os.path.getsize(sp)
if main_size > 256 * 1024: errors.append(f'main script {main_size} exceeds VISE 256 KiB source limit')
print('MAIN SCRIPT', main_size, 'bytes (limit 262144)')
ui_size = os.path.getsize(os.path.join(BUILD, 'scripts', 'lib', 'vi_emotes_ui.luau'))
print('UI MODULE', ui_size, 'bytes; FX', os.path.getsize(os.path.join(BUILD, 'scripts', 'lib', 'vi_emotes_fx.luau')),
      'bytes; FX catalog', os.path.getsize(os.path.join(BUILD, 'scripts', 'lib', 'vi_emotes_fx_catalog.luau')), 'bytes')

if errors:
    print('VALIDATION ERRORS:', len(errors))
    for e in errors[:40]:
        print('  ', e)
    sys.exit(1)
print(f'VALIDATION OK: {stats["total"]} catalog entries, 129 original unchanged, {N_NEW} new emotes valid, {stats["fx"]} with FX')

# ---------------------------------------------------------------- zip
os.makedirs(os.path.dirname(os.path.abspath(ZIP_OUT)), exist_ok=True)
if os.path.exists(ZIP_OUT):
    os.remove(ZIP_OUT)
t0 = time.time()
files = []
for root, dirs, fs in os.walk(BUILD):
    for f in fs:
        p = os.path.join(root, f)
        arc = os.path.relpath(p, BUILD).replace('\\', '/')
        files.append((p, arc))
files.sort(key=lambda x: x[1])
with zipfile.ZipFile(ZIP_OUT, 'w', zipfile.ZIP_DEFLATED, compresslevel=6, allowZip64=True) as z:
    for p, arc in files:
        z.write(p, arc)
print('ZIP', ZIP_OUT, os.path.getsize(ZIP_OUT), 'bytes in', round(time.time() - t0, 1), 's; entries', len(files))
with zipfile.ZipFile(ZIP_OUT) as z:
    bad = z.testzip()
    names = set(z.namelist())
    if bad: print('ZIP TEST FAILED', bad); sys.exit(1)
    for req in ['plugins/vi-emotes-pose.asi', 'plugins/vi-emotes-pose.ini',
                'scripts/vi_emotes.luau', 'scripts/lib/vi_emotes_rdr.luau', 'scripts/lib/vi_emotes_ui.luau',
                'scripts/lib/vi_emotes_fx.luau', 'scripts/lib/vi_emotes_fx_catalog.luau',
                'scripts/vi_emotes/ui/font_title.ttf', 'scripts/vi_emotes/ui/OFL-Barlow.txt',
                'scripts/vi_emotes/fx/p_glow.png', 'README-FORTNITE-ADDON.txt',
                f'scripts/vi_emotes/poses/{WANTED[0]}.vian', f'scripts/vi_emotes/poses/{WANTED[-1]}.vian',
                f'scripts/vi_emotes/rdr/{WANTED[-1]}/loop.wav', f'scripts/vi_emotes/rdr/{WANTED[-1]}/icon.png']:
        if req not in names: print('MISSING IN ZIP', req); sys.exit(1)
    print('ZIP TEST OK: entries in zip', len(names), 'zip sha256', sha256(ZIP_OUT))
print('DONE')
