-- VI Emotes UI: redesigned emote wheel, instant search over every emote, HUD toast and
-- optional status cards. Owned by vi_emotes.luau: the main script attaches its state tables
-- through M.attach(), feeds keyboard input through M.input() and calls draw_wheel / draw_hud
-- from its HUD callback.
--
-- Search: press A-Z or / in the wheel to start typing; TAB pins the wheel open and toggles
-- the search focus; UP / DOWN pick a result; ENTER plays it; ESC clears the query or closes
-- the wheel. Matching is diacritic- and apostrophe-folded with multi-term AND.
--
-- Audio & mouse: the VISE menu window drawn by M.draw_menu (vise.ui.on_menu) has a real
-- mouse-draggable emote volume slider (0.25..2.0, settings.music_volume; never game volume),
-- clickable page / emote / sync / reset / wheel buttons. Render callbacks only queue actions;
-- the main script tick drains M.take() and mutates settings / natives there. In the wheel,
-- VISE has no cursor-position API, so mouse buttons navigate: LMB play/pick, MMB next slot,
-- RMB close, MOUSE4/5 page; the mouse wheel pages (Shift+wheel cycles slots, Alt+wheel
-- changes the emote volume).

local UI_DIR = "vi_emotes/ui/"
local FONT_TITLE = UI_DIR .. "font_title.ttf"
local FONT_LABEL = UI_DIR .. "font_label.ttf"
local FONT_SMALL = UI_DIR .. "font_small.ttf"
local SLOTS = 8
local TWO_PI = math.pi * 2
local MAX_QUERY = 36
local BLINK_PERIOD = 1.1

-- Icon atlas (vi_emotes_icons.luau): every emote icon lives in five 2112px sheets, one 128px
-- tile per emote. Falls back to the per-emote icon.png when an id is not in the atlas.
local has_atlas, ATLAS = pcall(require, "vi_emotes_icons")
if not has_atlas or type(ATLAS) ~= "table" or type(ATLAS.icons) ~= "table" then
    ATLAS = nil
end
local function atlas_region(id: string)
    if not ATLAS then
        return nil
    end
    local r = ATLAS.icons[id]
    return if type(r) == "table" then r else nil
end

-- ---------------------------------------------------------------------------
-- Palette
-- ---------------------------------------------------------------------------

-- GTA VI night palette: sun-bleached coral and palm gold over wet asphalt, with ocean
-- teal for the effects badge. Everything is a little desaturated: saturated "AI blue" and
-- pure white is what makes a menu look like a template instead of a Rockstar screen.
local C_CORAL = { 0.94, 0.36, 0.31 }  -- sunset coral, the single accent
local C_GOLD = { 0.98, 0.80, 0.40 }   -- palm gold: traversal / highlights
local C_ORANGE = { 0.95, 0.47, 0.20 } -- prop orange
local C_WHITE = { 0.97, 0.95, 0.92 }  -- warm white, never 1,1,1
local C_TEXT = { 0.80, 0.82, 0.86 }
local C_MUTED = { 0.50, 0.54, 0.62 }
local C_PALM = { 0.98, 0.80, 0.40 }
local C_TEAL = { 0.34, 0.88, 0.92 }

local LETTERS = { "A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L", "M", "N", "O", "P", "Q", "R", "S", "T", "U", "V", "W", "X", "Y", "Z" }
local DIGITS = { "0", "1", "2", "3", "4", "5", "6", "7", "8", "9" }

-- ---------------------------------------------------------------------------
-- State
-- ---------------------------------------------------------------------------

local M = {}          -- public module table (declared early: helpers below call M.page)
local deps = nil
local query = ""
local focused = false -- the search box receives typed characters
local pinned = false  -- the wheel stays open after the wheel key is released
local blink = 0.0
local rpages = {}     -- search results, 8 per page
local results_n = 0

local corpus = nil
local corpus_ref = nil
local corpus_n = -1
local favs = {}        -- emote id -> true (persisted through M.take())
local locker_open = false -- the locker panel is open beside the wheel
local locker_page = 1  -- locker browse page (1-based)
local locker_slot = 1  -- locker highlighted slot (1..LOCKER_SLOTS)
local locker_mode = "page" -- "page" | "fav"
local LOCKER_SLOTS = 8

-- Animation clock for the wheel: seconds since the wheel opened, plus a per-frame value so
-- pulses and sweeps stay smooth without reading wall time. `anim` is 0 when the wheel is shut.
local anim = 0.0
-- seconds since the wheel opened, clamped to the intro length (0.18 s). Used for the
-- backdrop fade-in so the wheel eases onto the screen instead of popping.
local open_t = 0.0
local OPEN_IN = 0.18

-- The last status message the main script toasted (e.g. "NPC sync: 12 dancing with you").
-- Shown as a quiet line under the hub title so feedback is not lost while the wheel is open.
local last_note = ""
local last_note_t = 0.0

-- Actions queued by the render-thread callbacks (M.draw_menu / on_menu) and drained by the
-- main script tick through M.take(). Volume is coalesced to the latest value per tick.
local pending = {}
local pending_volume = nil
local menu_seen_vol = nil
local menu_vol_preview = nil
-- Fortnite wheel state, declared here so M.opened/M.tick (defined earlier) can reach it.
-- Filled in by the Fortnite wheel section further down.
local FW
local fw_load_fonts

local function ulog(msg)
    pcall(function()
        if type(vise) == "table" and type(vise.log) == "function" then
            vise.log("VI Emotes UI: " .. tostring(msg))
        end
    end)
end

local function get_ui()
    if not deps then
        return nil
    end
    local ok, u = pcall(deps.get_ui)
    if ok and type(u) == "table" then
        return u
    end
    return nil
end

local function sync_on()
    if not deps or not deps.get_sync then
        return false
    end
    local ok, v = pcall(deps.get_sync)
    return ok and v == true
end

local function get_settings()
    if not deps then
        return nil
    end
    local ok, s = pcall(deps.get_settings)
    if ok and type(s) == "table" then
        return s
    end
    return nil
end

local function sound(name)
    if deps and deps.sound then
        pcall(deps.sound, name)
    end
end

local function queue(action)
    if type(action) == "table" then
        table.insert(pending, action)
    end
end

local function queue_volume(value)
    if type(value) == "number" and value == value then
        pending_volume = math.floor(math.clamp(value, 0.25, 2.0) * 100 + 0.5) / 100
    end
end

local function adjust_volume(delta)
    local st = get_settings()
    local cur = pending_volume
    if cur == nil then
        cur = if st and type(st.music_volume) == "number" then st.music_volume else 1.0
    end
    queue_volume(cur + delta)
end

local function down(name)
    local ok, r = pcall(vise.input.is_down, name)
    return ok and r == true
end

local function pressed(name)
    local ok, r = pcall(vise.input.just_pressed, name)
    return ok and r == true
end

local function pad_hit(name)
    local ok, r = pcall(vise.input.pad_just_pressed, name)
    return ok and r == true
end

-- ---------------------------------------------------------------------------
-- Fonts (loaded lazily per kind + pixel size, cached; nil until ready)
-- ---------------------------------------------------------------------------

local FONT_PATHS = { title = FONT_TITLE, label = FONT_LABEL, small = FONT_SMALL }
local font_ids = {}
local font_ready = {}

local function font(kind, px)
    local q = math.floor(px + 0.5)
    if q < 8 then
        q = 8
    elseif q > 128 then
        q = 128
    end
    local by = font_ids[kind]
    if not by then
        by = {}
        font_ids[kind] = by
    end
    local fid = by[q]
    if fid == nil then
        local ok, id = pcall(vise.ui.load_font, FONT_PATHS[kind], q)
        if not ok or type(id) ~= "number" then
            -- keep the slot as "pending" so a font that is not ready yet is retried next
            -- frame instead of being marked dead for the rest of the session
            by[q] = false
            return nil
        end
        by[q] = id
        fid = id
    end
    if fid == false then
        -- retry the load (was nil last frame)
        local ok, id = pcall(vise.ui.load_font, FONT_PATHS[kind], q)
        if not ok or type(id) ~= "number" then
            return nil
        end
        by[q] = id
        fid = id
    end
    if font_ready[fid] then
        return fid
    end
    local ok, ready = pcall(vise.ui.push_font, fid)
    if ok and ready == true then
        pcall(vise.ui.pop_font)
        font_ready[fid] = true
        return fid
    end
    return nil
end

-- ---------------------------------------------------------------------------
-- Text helpers
-- ---------------------------------------------------------------------------

-- measure_text is a native call: the wheel measures every label, badge and hint every frame.
-- Memoise per (font id, string) so a steady wheel costs almost nothing.
local measure_cache = {}
local measure_cache_n = 0
local function measure(s, fid)
    local by_fid = measure_cache[fid]
    if not by_fid then
        by_fid = {}
        measure_cache[fid] = by_fid
    end
    local hit = by_fid[s]
    if hit then
        return hit[1], hit[2]
    end
    local ok, w, h = pcall(vise.ui.measure_text, s, fid)
    if not (ok and type(w) == "number" and type(h) == "number") then
        w, h = #s * 9.0, 16.0
    end
    if measure_cache_n > 4096 then
        table.clear(measure_cache)
        measure_cache_n = 0
        measure_cache[fid] = by_fid
    end
    by_fid[s] = { w, h }
    measure_cache_n += 1
    return w, h
end

local function fit(s, fid, max_w)
    if measure(s, fid) <= max_w then
        return s
    end
    local lo, hi = 0, #s
    while lo < hi do
        local mid = math.floor((lo + hi + 1) / 2)
        if measure(string.sub(s, 1, mid) .. "..", fid) <= max_w then
            lo = mid
        else
            hi = mid - 1
        end
    end
    -- never cut a UTF-8 sequence in half
    while lo > 0 do
        local nxt = string.byte(s, lo + 1)
        if nxt and nxt >= 128 and nxt < 192 then
            lo -= 1
        else
            break
        end
    end
    if lo <= 0 then
        return ""
    end
    return string.sub(s, 1, lo) .. ".."
end

local function wrap(s, fid, max_w, max_lines)
    local lines = {}
    local cur = ""
    for wd in string.gmatch(s, "%S+") do
        local piece = wd
        if measure(piece, fid) > max_w then
            piece = fit(piece, fid, max_w)
        end
        local cand = if cur == "" then piece else cur .. " " .. piece
        if cur == "" or measure(cand, fid) <= max_w then
            cur = cand
        else
            table.insert(lines, cur)
            cur = piece
        end
    end
    if cur ~= "" then
        table.insert(lines, cur)
    end
    if #lines == 0 then
        lines[1] = ""
    end
    if #lines > max_lines then
        local kept = {}
        for i = 1, max_lines do
            kept[i] = lines[i]
        end
        local rest = table.concat(lines, " ", max_lines, #lines)
        kept[max_lines] = fit(lines[max_lines] .. " " .. rest, fid, max_w)
        return kept
    end
    return lines
end

-- ---------------------------------------------------------------------------
-- Search index: fold accents / curly quotes / punctuation to ASCII words
-- ---------------------------------------------------------------------------

local FOLD2 = {
    ["\194\160"] = " ",
    -- Latin-1 lowercase
    ["\195\160"] = "a", ["\195\161"] = "a", ["\195\162"] = "a", ["\195\163"] = "a", ["\195\164"] = "a", ["\195\165"] = "a",
    ["\195\166"] = "ae", ["\195\167"] = "c",
    ["\195\168"] = "e", ["\195\169"] = "e", ["\195\170"] = "e", ["\195\171"] = "e",
    ["\195\172"] = "i", ["\195\173"] = "i", ["\195\174"] = "i", ["\195\175"] = "i",
    ["\195\177"] = "n",
    ["\195\178"] = "o", ["\195\179"] = "o", ["\195\180"] = "o", ["\195\181"] = "o", ["\195\182"] = "o", ["\195\184"] = "o",
    ["\195\185"] = "u", ["\195\186"] = "u", ["\195\187"] = "u", ["\195\188"] = "u",
    ["\195\189"] = "y", ["\195\191"] = "y", ["\195\159"] = "ss",
    -- Latin-1 uppercase
    ["\195\128"] = "a", ["\195\129"] = "a", ["\195\130"] = "a", ["\195\131"] = "a", ["\195\132"] = "a", ["\195\133"] = "a",
    ["\195\134"] = "ae", ["\195\135"] = "c",
    ["\195\136"] = "e", ["\195\137"] = "e", ["\195\138"] = "e", ["\195\139"] = "e",
    ["\195\140"] = "i", ["\195\141"] = "i", ["\195\142"] = "i", ["\195\143"] = "i",
    ["\195\145"] = "n",
    ["\195\146"] = "o", ["\195\147"] = "o", ["\195\148"] = "o", ["\195\149"] = "o", ["\195\150"] = "o", ["\195\152"] = "o",
    ["\195\153"] = "u", ["\195\154"] = "u", ["\195\155"] = "u", ["\195\156"] = "u",
    ["\195\157"] = "y",
    ["\197\147"] = "oe", ["\197\146"] = "oe",
}

local FOLD3 = {
    ["\226\128\152"] = "", ["\226\128\153"] = "", ["\226\128\154"] = "", ["\226\128\155"] = "",
    ["\226\128\156"] = "", ["\226\128\157"] = "",
    ["\226\128\147"] = " ", ["\226\128\148"] = " ", ["\226\128\145"] = "-",
}

local function fold(s)
    local out = {}
    local gap = false
    local i, n = 1, #s
    while i <= n do
        local b = string.byte(s, i)
        local piece = nil
        if b < 128 then
            i += 1
            if b >= 65 and b <= 90 then
                b += 32
            end
            if (b >= 97 and b <= 122) or (b >= 48 and b <= 57) then
                piece = string.char(b)
            elseif b ~= 39 then
                gap = true
            end
        else
            local f3 = FOLD3[string.sub(s, i, i + 2)]
            if f3 ~= nil then
                i += 3
                if f3 == "" then
                    piece = false
                elseif f3 == " " then
                    gap = true
                else
                    piece = f3
                end
            else
                local f2 = FOLD2[string.sub(s, i, i + 1)]
                if f2 ~= nil then
                    i += 2
                    if f2 == " " then
                        gap = true
                    else
                        piece = f2
                    end
                else
                    i += 1
                    gap = true
                end
            end
        end
        if piece then
            if gap and #out > 0 then
                out[#out + 1] = " "
            end
            gap = false
            out[#out + 1] = piece
        end
    end
    return table.concat(out)
end

local function ensure_corpus()
    local list = if deps and deps.get_all then deps.get_all() else nil
    if type(list) ~= "table" then
        list = {}
    end
    if corpus_ref == list and corpus_n == #list then
        return corpus
    end
    corpus_ref = list
    corpus_n = #list
    corpus = {}
    for i, e in ipairs(list) do
        local label = tostring(e.label or "")
        local nl = fold(label)
        local words = {}
        for wd in string.gmatch(nl, "%S+") do
            words[#words + 1] = wd
        end
        corpus[i] = {
            e = e,
            nl = nl,
            ni = fold(tostring(e.id or "")),
            words = words,
            ll = #label,
            alpha = string.lower(label),
            idx = i,
        }
    end
    return corpus
end

local function word_start(entry, term)
    local lt = #term
    for _, wd in ipairs(entry.words) do
        if string.sub(wd, 1, lt) == term then
            return true
        end
    end
    return false
end

local function score_single(entry, q)
    local b = 48.0 / (#entry.nl + 6)
    if entry.nl == q then
        return 1000
    end
    if string.sub(entry.nl, 1, #q) == q then
        return 820 + b
    end
    if word_start(entry, q) then
        return 680 + b
    end
    if string.find(entry.nl, q, 1, true) then
        return 520 + b
    end
    if string.find(entry.ni, q, 1, true) then
        return 280 + b
    end
    return nil
end

local function score_multi(entry, nq, terms)
    for _, t in ipairs(terms) do
        if not (string.find(entry.nl, t, 1, true) or string.find(entry.ni, t, 1, true)) then
            return nil
        end
    end
    local b = 48.0 / (#entry.nl + 6)
    if entry.nl == nq then
        return 740 + b
    end
    if string.sub(entry.nl, 1, #nq) == nq then
        return 680 + b
    end
    if string.find(entry.nl, nq, 1, true) then
        return 600 + b
    end
    for _, t in ipairs(terms) do
        if not word_start(entry, t) then
            return 180 + b
        end
    end
    return 430 + b
end

local function rebuild()
    rpages = {}
    results_n = 0
    local nq = fold(query)
    if nq == "" then
        return
    end
    local terms = {}
    for t in string.gmatch(nq, "%S+") do
        terms[#terms + 1] = t
    end
    if #terms == 0 then
        return
    end
    local list = ensure_corpus()
    local single = #terms == 1
    local t1 = terms[1]
    local hits = {}
    for i = 1, #list do
        local entry = list[i]
        local sc = if single then score_single(entry, t1) else score_multi(entry, nq, terms)
        if sc then
            hits[#hits + 1] = { e = entry.e, score = sc, entry = entry }
        end
    end
    table.sort(hits, function(a, b)
        if a.score ~= b.score then
            return a.score > b.score
        end
        if a.entry.ll ~= b.entry.ll then
            return a.entry.ll < b.entry.ll
        end
        if a.entry.alpha ~= b.entry.alpha then
            return a.entry.alpha < b.entry.alpha
        end
        return a.entry.idx < b.entry.idx
    end)
    results_n = #hits
    for i = 1, results_n do
        local p = math.floor((i - 1) / SLOTS) + 1
        local page = rpages[p]
        if not page then
            page = {}
            rpages[p] = page
        end
        page[#page + 1] = hits[i].e
    end
end

local function set_query(q)
    query = q
    local u = get_ui()
    rebuild()
    u.page = 1
    if #query == 0 then
        u.slot = nil
    else
        local first = rpages[1]
        u.slot = if first and #first > 0 then 1 else nil
    end
    sound("nav")
end

local function move_slot(delta)
    local u = get_ui()
    local list = M.page(u.page)
    local count = if list then #list else 0
    if count <= 0 then
        u.slot = nil
        return
    end
    local cur = u.slot
    local nxt
    if cur == nil or cur < 1 or cur > count then
        nxt = if delta > 0 then 1 else count
    else
        nxt = (cur - 1 + delta) % count + 1
    end
    if nxt ~= u.slot then
        u.slot = nxt
        sound("nav")
    end
end

-- ---------------------------------------------------------------------------
-- Favourites + locker helpers
-- ---------------------------------------------------------------------------

local function emote_id(emote)
    if type(emote) ~= "table" then
        return nil
    end
    local id = emote.id or emote.pose or emote.label
    if id == nil then
        return nil
    end
    return tostring(id)
end

local function is_fav(emote)
    local id = emote_id(emote)
    return id ~= nil and favs[id] == true
end

local all_emotes, fav_list -- defined below
local function locker_source()
    if locker_mode == "fav" then
        return fav_list()
    end
    return all_emotes()
end

-- Keep the locker cursor inside the current list (pages shrink/grow when favourites change
-- or the filter switches between ALL and FAVOURITES).
local function locker_clamp()
    local n = #locker_source()
    local pages_n = math.max(1, math.ceil(n / LOCKER_SLOTS))
    if locker_page > pages_n then
        locker_page = pages_n
    end
    if locker_page < 1 then
        locker_page = 1
    end
    local start_i = (locker_page - 1) * LOCKER_SLOTS + 1
    local last_i = math.min(start_i + LOCKER_SLOTS - 1, n)
    if locker_slot < 1 then
        locker_slot = 1
    end
    if locker_slot > (last_i - start_i + 1) then
        locker_slot = math.max(1, last_i - start_i + 1)
    end
end

local function toggle_fav(emote)
    local id = emote_id(emote)
    if not id then
        return
    end
    if favs[id] then
        favs[id] = nil
    else
        favs[id] = true
    end
    sound("nav")
    locker_clamp()
    queue({ kind = "fav", id = id, on = favs[id] == true })
end

function all_emotes()
    if deps and deps.get_all then
        return deps.get_all() or {}
    end
    return {}
end

function fav_list()
    local out = {}
    for _, e in ipairs(all_emotes()) do
        if is_fav(e) then
            out[#out + 1] = e
        end
    end
    return out
end

local function locker_pages_n()
    local n = #locker_source()
    return math.max(1, math.ceil(n / LOCKER_SLOTS))
end

local function locker_list()
    local src = locker_source()
    local p = math.clamp(locker_page, 1, math.max(1, math.ceil(#src / LOCKER_SLOTS)))
    local out = {}
    for i = 1, LOCKER_SLOTS do
        local e = src[(p - 1) * LOCKER_SLOTS + i]
        if e then
            out[i] = e
        end
    end
    return out, p
end

local function locker_emote()
    local list = locker_list()
    return list[locker_slot]
end

-- ---------------------------------------------------------------------------
-- Public API
-- ---------------------------------------------------------------------------

function M.attach(d)
    deps = d
    query = ""
    focused = false
    pinned = false
    blink = 0.0
    rpages = {}
    results_n = 0
    corpus = nil
    corpus_ref = nil
    corpus_n = -1
    pending = {}
    pending_volume = nil
    menu_seen_vol = nil
    menu_vol_preview = nil
    locker_open = false
    locker_page = 1
    locker_slot = 1
    locker_mode = "page"
    favs = {}
    local st = d and d.get_settings and d.get_settings()
    if type(st) == "table" and type(st.favourites) == "table" then
        for _, id in ipairs(st.favourites) do
            if type(id) == "string" and id ~= "" then
                favs[id] = true
            end
        end
    end
    -- The F4 / Insert menu window: real mouse cursor, slider and clickable buttons.
    if type(vise) == "table" and type(vise.ui) == "table" and vise.ui.on_menu then
        pcall(vise.ui.on_menu, M.draw_menu)
    end
end

function M.opened()
    FW.on_open(true)
    fw_load_fonts()
    query = ""
    focused = false
    pinned = false
    blink = 0.0
    anim = 0.0
    open_t = 0.0
    rpages = {}
    results_n = 0
    locker_open = false
    locker_page = 1
    locker_slot = 1
    locker_mode = "page"
    local u = get_ui()
    local pages_ = if deps and deps.get_pages then deps.get_pages() else nil
    local pc = if pages_ then #pages_ else 0
    if u and (type(u.page) ~= "number" or u.page < 1 or u.page > math.max(1, pc)) then
        u.page = 1
    end
end

function M.closed()
    anim = 0.0
    open_t = 0.0
    -- FW.open_t is left alone: the Fortnite wheel fades out over 50 ms
    if #query > 0 then
        local u = get_ui()
        if u then
            u.page = 1
            u.slot = nil
        end
    end
    query = ""
    focused = false
    pinned = false
    rpages = {}
    results_n = 0
    locker_open = false
end

-- Called from the main script's toast(): remember the last message and how long ago it was.
function M.note(text)
    last_note = tostring(text or "")
    last_note_t = 2.5
end

function M.tick(step)
    -- advance the wheel animation clock (the caller already normalises `step`)
    local u = get_ui()
    if FW.open_t > 0.0 or (u and u.wheel_open) then
        FW.tick_anim(step)
    end
    anim = (anim + (tonumber(step) or 0.0)) % 3600.0
    open_t = math.min(OPEN_IN, open_t + (tonumber(step) or 0.0))
    if last_note_t > 0 then
        last_note_t -= (tonumber(step) or 0.0)
    end
    if not deps then
        return
    end
    local dt = if type(step) == "number" and step > 0 then step else 0
    blink += dt
    if blink >= BLINK_PERIOD then
        blink -= BLINK_PERIOD * math.floor(blink / BLINK_PERIOD)
    end
end

function M.is_typing(): boolean
    return focused
end

function M.is_pinned(): boolean
    return pinned
end

function M.fw_open(): boolean
    return FW.open_t > 0.005
end

-- the Fortnite wheel animates a slot change (UpdateSegment 0.15 s) when the selection moves
function M.fw_slot_changed()
    FW.seg_t = 0.0
end

-- the main script's change_page() tells the Fortnite animation clock the page moved
function M.page_moved(delta)
    FW.on_page(tonumber(delta) or 1)
end

function M.pin()
    pinned = true
end

function M.is_searching(): boolean
    return #query > 0
end

-- Queued render-thread actions (menu clicks) drained by the main script tick.
function M.take()
    local out = nil
    if #pending > 0 then
        out = {}
        for i = 1, #pending do
            out[i] = pending[i]
        end
        pending = {}
    end
    if pending_volume ~= nil then
        if out == nil then
            out = {}
        end
        out[#out + 1] = { kind = "volume", value = pending_volume }
        pending_volume = nil
    end
    return out
end

function M.step_slot(delta: number)
    if type(delta) ~= "number" or delta == 0 then
        return
    end
    move_slot(delta)
end

function M.page(n)
    if not deps or type(n) ~= "number" then
        return nil
    end
    if #query > 0 then
        return rpages[n]
    end
    local pages_ = (if deps.get_pages then deps.get_pages() else nil) or {}
    local pg = pages_[n]
    return if pg then pg.emotes else nil
end

function M.page_count(): number
    if not deps then
        return 0
    end
    if #query > 0 then
        return #rpages
    end
    local pages_ = if deps.get_pages then deps.get_pages() else nil
    return if pages_ then #pages_ else 0
end

function M.selected(page: number, slot: number?)
    if not slot or slot < 1 then
        return nil
    end
    local list = M.page(page)
    return if list then list[slot] else nil
end

function M.favourite(emote)
    if not emote then
        return false
    end
    return is_fav(emote)
end

function M.fav_ids()
    local out = {}
    for _, e in ipairs(fav_list()) do
        local id = emote_id(e)
        if id then
            out[#out + 1] = id
        end
    end
    return out
end

-- move the locker cursor by delta slots, wrapping inside the current locker page
local function locker_move(delta)
    local list = locker_list()
    local n = #list
    if n <= 0 then
        return
    end
    local nxt = locker_slot + delta
    if nxt < 1 then
        nxt = n
    elseif nxt > n then
        nxt = 1
    end
    if nxt ~= locker_slot then
        locker_slot = nxt
        sound("nav")
    end
end

function M.locker_is_open(): boolean
    return locker_open
end

-- Called from the pose plugin's wheel event (mouse notches), so the locker can page with
-- the mouse wheel exactly like the wheel does.
function M.locker_scroll(delta: number)
    if not locker_open or type(delta) ~= "number" or delta == 0 then
        return
    end
    if delta < 0 then
        locker_page = math.min(locker_pages_n(), locker_page + 1)
    else
        locker_page = math.max(1, locker_page - 1)
    end
    locker_slot = 1
    locker_clamp()
    sound("nav")
end

function M.toggle_locker()
    locker_open = not locker_open
    locker_page = 1
    locker_slot = 1
    locker_mode = "page"
    sound("nav")
end

function M.input()
    if not deps then
        return nil
    end
    local u = get_ui()
    local st = get_settings()
    if not u.wheel_open then
        return nil
    end
    local shift = down("SHIFT") or down("LSHIFT") or down("RSHIFT")

    -- Locker panel input (right side): while open, the arrows / L-stick move its cursor,
    -- LMB plays the highlighted locker emote, F (pad X) favourites it and L / pad Y toggles it.
    if locker_open then
        if pressed("LMB") then
            local e = locker_emote()
            if e then
                return "play", e
            end
        end
        if pressed("MOUSE4") then
            M.locker_scroll(-1)
            return nil
        elseif pressed("MOUSE5") then
            M.locker_scroll(1)
            return nil
        end
        if pressed("F") or pad_hit("X") then
            local e = locker_emote()
            if e then
                toggle_fav(e)
            end
            return nil
        end
        if pressed("UP") or pressed("LEFT") then
            locker_move(-1)
            return nil
        elseif pressed("DOWN") or pressed("RIGHT") then
            locker_move(1)
            return nil
        elseif pressed("ESC") or pad_hit("B") then
            locker_open = false
            sound("nav")
            return nil
        elseif pad_hit("Y") or (st.wheel_key ~= "L" and pressed("L")) then
            locker_open = false
            sound("nav")
            return nil
        end
        -- page the locker with the page keys while it is open (the wheel keeps its own page)
        if pressed("COMMA") or pressed("PAGEUP") or pad_hit("LB") then
            M.locker_scroll(-1)
            return nil
        elseif pressed("PERIOD") or pressed("PAGEDOWN") or pad_hit("RB") then
            M.locker_scroll(1)
            return nil
        end
    end

    if st.wheel_key ~= "MOUSE4" and pressed("MOUSE4") then
        FW.on_page(-1)
        queue({ kind = "page", delta = -1 })
    end
    if st.wheel_key ~= "MOUSE5" and pressed("MOUSE5") then
        FW.on_page(1)
        queue({ kind = "page", delta = 1 })
    end

    -- TAB toggles typing focus; focusing pins the wheel open
    if pressed("TAB") then
        if focused then
            focused = false
        else
            focused = true
            pinned = true
        end
        sound("nav")
        return nil
    end

    if not focused then
        -- Mouse navigation: LMB plays the highlighted emote (or highlights slot 1),
        -- MMB cycles the slots (Shift+MMB backwards). MMB as wheel key is ignored.
        if pressed("LMB") then
            local list = M.page(u.page)
            if list and #list > 0 then
                local cur = u.slot
                if cur and cur >= 1 and cur <= #list then
                    return "play", list[cur]
                end
                u.slot = 1
                sound("nav")
            end
            return nil
        end
        -- RMB cycles slots backwards (RMB closes only when nothing is selected)
        if pressed("RMB") then
            local list = M.page(u.page)
            if list and #list > 0 then
                move_slot(-1)
                return nil
            end
            return "close"
        end
        if st.wheel_key ~= "MMB" and pressed("MMB") then
            if locker_open then
                locker_slot = (locker_slot % LOCKER_SLOTS) + 1
                locker_clamp()
                sound("nav")
            else
                move_slot(if shift then -1 else 1)
            end
            return nil
        end
        if pressed("UP") or pressed("LEFT") then
            move_slot(-1)
            return nil
        elseif pressed("DOWN") or pressed("RIGHT") then
            move_slot(1)
            return nil
        elseif st.wheel_key ~= "MINUS" and pressed("MINUS") then
            adjust_volume(-0.05)
            return nil
        elseif st.wheel_key ~= "EQUALS" and pressed("EQUALS") then
            adjust_volume(0.05)
            return nil
        end
        if st.wheel_key ~= "F" and pressed("F") then
            local emote = M.selected(u.page, u.slot)
            if emote then
                toggle_fav(emote)
            end
            return nil
        end
        if st.pad_button ~= "X" and pad_hit("X") then
            local emote = M.selected(u.page, u.slot)
            if emote then
                toggle_fav(emote)
            end
            return nil
        end
        if st.pad_button ~= "Y" and pad_hit("Y") then
            locker_open = not locker_open
            sound("nav")
            return nil
        end
        if st.wheel_key ~= "L" and pressed("L") then
            locker_open = not locker_open
            sound("nav")
            return nil
        end
        if pinned then
            if st.pad_button ~= "A" and pad_hit("A") then
                local emote = M.selected(u.page, u.slot)
                if emote then
                    return "play", emote
                end
                return nil
            end
            if st.pad_button ~= "B" and pad_hit("B") then
                return "close"
            end
        end
        if pressed("ENTER") then
            local emote = M.selected(u.page, u.slot)
            if emote then
                return "play", emote
            end
            return "close"
        end
        if pressed("ESC") then
            return "close"
        end
        for _, key in ipairs(LETTERS) do
            if pressed(key) then
                focused = true
                pinned = true
                local ch = if shift then key else string.lower(key)
                if #query < MAX_QUERY then
                    set_query(query .. ch)
                else
                    sound("nav")
                end
                return nil
            end
        end
        if pressed("SLASH") then
            focused = true
            pinned = true
            sound("nav")
        end
        return nil
    end

    -- focused: text editing and result selection
    if pressed("F") and st.wheel_key ~= "F" then
        local emote = M.selected(u.page, u.slot)
        if emote then
            toggle_fav(emote)
        end
        return nil
    end
    if st.pad_button ~= "X" and pad_hit("X") then
        local emote = M.selected(u.page, u.slot)
        if emote then
            toggle_fav(emote)
        end
        return nil
    end
    if st.pad_button ~= "A" and pad_hit("A") then
        local emote = M.selected(u.page, u.slot)
        if emote then
            return "play", emote
        end
        return nil
    end
    if pressed("ESC") then
        if #query > 0 then
            set_query("")
        else
            return "close"
        end
        return nil
    end
    if pressed("ENTER") then
        local emote = M.selected(u.page, u.slot)
        if emote then
            return "play", emote
        end
        return nil
    end
    if pressed("BACKSPACE") or pressed("BACK") then
        if #query > 0 then
            set_query(string.sub(query, 1, #query - 1))
        end
        return nil
    end
    if pressed("UP") then
        move_slot(-1)
        return nil
    end
    if pressed("DOWN") then
        move_slot(1)
        return nil
    end

    local ch = nil
    for _, key in ipairs(LETTERS) do
        if pressed(key) then
            ch = if shift then key else string.lower(key)
            break
        end
    end
    if not ch and not shift then
        for _, key in ipairs(DIGITS) do
            if pressed(key) then
                ch = key
                break
            end
        end
    end
    if not ch and pressed("SPACE") then
        if #query > 0 and string.sub(query, -1) ~= " " then
            ch = " "
        end
    end
    if not ch then
        if pressed("MINUS") then
            ch = "-"
        elseif pressed("APOSTROPHE") then
            ch = "'"
        elseif pressed("COMMA") then
            ch = ","
        elseif pressed("PERIOD") then
            ch = "."
        elseif pressed("SLASH") then
            ch = "/"
        end
    end
    if ch and #query < MAX_QUERY then
        set_query(query .. ch)
    end
    return nil
end

-- ---------------------------------------------------------------------------
-- Wheel drawing helpers
-- ---------------------------------------------------------------------------

-- A right-aligned "chip": one hairline outline, a dot for state, no filled pill. Chips sit
-- in a row on the top right and read as a status strip, not as buttons.
local function chip_right(xr, y, label, col, fnt, k, dot)
    local tw, th = measure(label, fnt)
    local dot_w = if dot then 14 * k else 0
    local pw, ph = tw + 24 * k + dot_w, th + 12 * k
    local x = xr - pw
    local h = ph * 0.5
    vise.ui.draw_rect(x, y, pw, ph, 0.045, 0.05, 0.062, 0.72, h)
    vise.ui.draw_rect_outline(x, y, pw, ph, col[1], col[2], col[3], 0.26, h, 1.0 * k)
    local tx = x + 12 * k
    if dot then
        local d = 5.0 * k
        vise.ui.draw_rect(tx, y + ph * 0.5 - d * 0.5, d, d, col[1], col[2], col[3], 0.95, d * 0.5)
        tx += dot_w
    end
    vise.ui.draw_text(tx, y + (ph - th) * 0.5, label, col[1], col[2], col[3], 0.92, fnt)
    return x - 6 * k
end

-- Draws one emote icon (atlas tile when available, else the per-emote icon.png, else the
-- first letter). Returns true when a picture was drawn.
local function draw_emote_icon(emote, cx, cy, size, alpha)
    local region = atlas_region(tostring(emote.id or ""))
    if region and vise.ui.push_clip_rect and vise.ui.pop_clip_rect then
        local scale = size / (ATLAS.tile or 128)
        local x = cx - size * 0.5
        local y = cy - size * 0.5
        vise.ui.push_clip_rect(x, y, size, size)
        local okd, drawn = pcall(vise.ui.draw_image, region[1], x - region[2] * scale, y - region[3] * scale,
            region[4] * scale, region[5] * scale, 1, 1, 1, alpha)
        vise.ui.pop_clip_rect()
        if okd and drawn == true then
            return true
        end
    end
    if emote.icon then
        local okd, r = pcall(vise.ui.draw_image, emote.icon, cx - size * 0.5, cy - size * 0.5, size, size, 1, 1, 1, alpha)
        return okd and r == true
    end
    return false
end

-- ---------------------------------------------------------------------------
-- Wheel drawing helpers
-- ---------------------------------------------------------------------------

-- A hairline that fades out at both ends: the only "rule" the screen uses, so nothing is
-- ever a hard box edge. (Three stacked rects, cheap and reads as a soft line.)
local function hairline(x, y, w, col, alpha, k)
    local seg = w / 3
    vise.ui.draw_rect(x, y, seg, 1.0 * k, col[1], col[2], col[3], alpha * 0.25, 0)
    vise.ui.draw_rect(x + seg, y, seg, 1.0 * k, col[1], col[2], col[3], alpha, 0)
    vise.ui.draw_rect(x + seg * 2, y, seg, 1.0 * k, col[1], col[2], col[3], alpha * 0.25, 0)
end

-- Filled gradient strip (vertical), falling back to a flat rect when the overlay cannot.
local function vgrad(x, y, w, h, c0, a0, c1, a1, k)
    local ok = vise.ui.draw_rect_gradient and vise.ui.draw_rect_gradient(x, y, w, h,
        c0[1], c0[2], c0[3], a0, c1[1], c1[2], c1[3], a1, 1)
    if not ok then
        vise.ui.draw_rect(x, y, w, h, c0[1], c0[2], c0[3], (a0 + a1) * 0.5, 0)
    end
end

local function meta_for(emote)
    local word
    if is_fav(emote) then
        return "FAVOURITE", C_CORAL
    end
    if emote.kind == "scenario" then
        word = "DANCE"
    elseif emote.is_experimental then
        word = "PROP"
    elseif emote.walk then
        word = "TRAVERSAL"
    else
        word = "EMOTE"
    end
    if emote.is_experimental then
        return word, C_ORANGE
    end
    if emote.walk then
        return word, C_GOLD
    end
    return word, C_MUTED
end

-- Hub text: title lines, a coral meta kicker and the page counter, centred in the disc.
local function draw_hub_text(cx, cy, k, title_lines, title_col, meta_text, meta_col, page_text)
    local ft = font("title", 24 * k)
    local fm = font("label", 13 * k)
    local fp = font("small", 13 * k)
    local n = #title_lines
    local lh = select(2, measure("Ag", ft)) * 1.0
    local mh = select(2, measure("Ag", fm))
    local ph = select(2, measure("Ag", fp))
    local gap1, gap2 = 8 * k, 4 * k
    local total = n * lh + gap1 + mh + gap2 + ph
    local y = cy - total * 0.5
    for i = 1, n do
        local line = title_lines[i]
        local lw = measure(line, ft)
        vise.ui.draw_text(cx - lw * 0.5 + 1.5 * k, y + 1.5 * k, line, 0, 0, 0, 0.65, ft)
        vise.ui.draw_text(cx - lw * 0.5, y, line, title_col[1], title_col[2], title_col[3], 1, ft)
        y += lh
    end
    y += gap1
    if meta_text and meta_text ~= "" then
        local mw = measure(meta_text, fm)
        local lx = cx - (mw + 10 * k) * 0.5
        vise.ui.draw_rect(lx, y + mh * 0.5 - 0.5 * k, 7 * k, 1.0 * k, meta_col[1], meta_col[2], meta_col[3], 0.9, 0)
        vise.ui.draw_text(lx + 10 * k, y, meta_text, meta_col[1], meta_col[2], meta_col[3], 0.86, fm)
    end
    y += mh + gap2
    if page_text and page_text ~= "" then
        local pw = measure(page_text, fp)
        vise.ui.draw_text(cx - pw * 0.5, y, page_text, C_MUTED[1], C_MUTED[2], C_MUTED[3], 0.95, fp)
    end
end

-- ---------------------------------------------------------------------------
-- Wheel drawing
-- ---------------------------------------------------------------------------

local draw_locker -- defined below; draw_wheel calls it when the locker panel is open

function M.draw_wheel(vw, vh)
    if not deps then
        return
    end
    local u = get_ui()
    local st = get_settings()
    if not u or not st then
        return
    end
    if st.wheel_style ~= "CLASSIC" then
        local okf, err = pcall(M.draw_wheel_fn, vw, vh)
        if okf then
            return
        end
        ulog("Fortnite wheel failed, using the classic wheel: " .. tostring(err))
    end
    local pages_ = (if deps.get_pages then deps.get_pages() else nil) or {}
    local all = all_emotes()
    local k = math.min(vh / 1080.0, vw / 1500.0)
    local size = math.min(vw * 0.56, vh * 0.58)
    local cx, cy = vw * 0.30, vh * 0.50
    local x0, y0 = cx - size * 0.5, cy - size * 0.5
    local searching = #query > 0
    local list = M.page(u.page)
    local pages_n = #pages_
    local rcount = M.page_count()
    local on_pages = if #all > 0 then #all else pages_n

    -- ------------------------------------------------------------ backdrop
    -- Night sky: ink at the top, a warm horizon band low down, then a soft vignette so the
    -- wheel sits in the picture instead of on a flat black card. Everything fades in over
    -- the first 0.18 s (ease-out) so the wheel eases onto the screen.
    local intro = math.clamp(open_t / OPEN_IN, 0.0, 1.0)
    intro = 1 - (1 - intro) * (1 - intro)
    vise.ui.draw_rect(0, 0, vw, vh, 0.020, 0.022, 0.030, 0.80 * intro)
    vgrad(0, vh * 0.50, vw, vh * 0.50, { 0.055, 0.030, 0.038 }, 0.0, { 0.085, 0.038, 0.034 }, 0.55 * intro, k)
    -- a warm horizon line, fading at the edges
    hairline(vw * 0.04, vh * 0.795, vw * 0.92, C_CORAL, 0.18 * intro, k)

    local gs = size * 1.62
    vise.ui.draw_image(UI_DIR .. "glow.png", cx - gs * 0.5, cy - gs * 0.5, gs, gs, C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.16 * intro)
    if locker_open then
        local ls = math.min(vw * 0.40, 760 * k) * 1.30
        vise.ui.draw_image(UI_DIR .. "glow.png", vw - ls * 0.90, vh * 0.5 - ls * 0.5, ls, ls, C_PALM[1], C_PALM[2], C_PALM[3], 0.10)
    end

    -- the disc: a hairline ring under the wheel art, then the art itself
    local rr = size * 0.492
    vise.ui.draw_rect_outline(cx - rr, cy - rr, rr * 2, rr * 2, C_WHITE[1], C_WHITE[2], C_WHITE[3], 0.06, rr, 1.0 * k)
    -- the disc art is drawn through the palette: tinting the old blue wheel art warm makes
    -- it belong to the same night sky as everything else on screen.
    local drew_base = vise.ui.draw_image(UI_DIR .. "wheel_base.png", x0, y0, size, size, 1.0, 0.92, 0.88, 0.95)
    if not drew_base then
        vise.ui.draw_rect(x0, y0, size, size, 0.035, 0.040, 0.052, 0.92, size * 0.5)
    end
    if u.slot and u.slot >= 1 and u.slot <= SLOTS then
        vise.ui.draw_image(UI_DIR .. `wheel_sel_{u.slot}.png`, x0, y0, size, size, 1.0, 0.90, 0.86, 0.92)
    end

    -- ------------------------------------------------------------ wedges
    local ring = size * 0.338
    local tile = size * 0.112
    local f_tile = font("label", 18 * k)
    local f_slot = font("label", 11 * k)
    local f_badge = font("label", 10 * k)
    local max_lw = size * 0.200
    for i = 1, SLOTS do
        local emote = if list then list[i] else nil
        if emote then
            local ang = (i - 1) * TWO_PI / SLOTS
            local tx = cx + math.sin(ang) * ring
            local ty = cy - math.cos(ang) * ring
            local sel = u.slot == i
            local ts = if sel then tile * 1.12 else tile
            local hs = ts * 0.5

            if sel then
                -- the selected wedge gets a soft coral bloom behind it, breathing slowly:
                -- the one bit of motion on the wheel, so it reads as alive, not animated
                local gl = ts * (2.55 + math.sin(anim * 2.2) * 0.14)
                local ga = 0.30 + math.sin(anim * 2.2) * 0.06
                vise.ui.draw_image(UI_DIR .. "glow.png", tx - gl * 0.5, ty - gl * 0.5, gl, gl, C_CORAL[1], C_CORAL[2], C_CORAL[3], ga)
            end
            -- tile: dark plate, hairline, icon. Unselected tiles stay quiet (alpha 0.08 edge)
            vise.ui.draw_rect(tx - hs, ty - hs, ts, ts, 0.032, 0.037, 0.050, 0.92, ts * 0.22)
            if sel then
                vise.ui.draw_rect_outline(tx - hs, ty - hs, ts, ts, C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.95, ts * 0.22, 1.8 * k)
            else
                vise.ui.draw_rect_outline(tx - hs, ty - hs, ts, ts, C_WHITE[1], C_WHITE[2], C_WHITE[3], 0.08, ts * 0.22, 1.0 * k)
            end

            local icon_s = ts * 0.72
            local alpha = if sel then 1.0 else 0.86
            local drawn = draw_emote_icon(emote, tx, ty, icon_s, alpha)
            if not drawn then
                local ch = string.upper(string.sub(tostring(emote.label or "?"), 1, 1))
                local fi = font("title", ts * 0.42)
                local tw, th = measure(ch, fi)
                vise.ui.draw_text(tx - tw * 0.5, ty - th * 0.5, ch, 0.90, 0.86, 0.80, alpha, fi)
            end

            -- slot number: a bare numeral in the corner, no pill
            local sn = tostring(i)
            local sw, sh = measure(sn, f_slot)
            local sx_, sy_ = tx - hs + 4 * k, ty - hs + 3 * k
            if sel then
                vise.ui.draw_rect(sx_ - 3 * k, sy_ - 2 * k, sw + 6 * k, sh + 4 * k, C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.92, 3 * k)
                vise.ui.draw_text(sx_, sy_, sn, 0.06, 0.03, 0.03, 1, f_slot)
            else
                vise.ui.draw_text(sx_ + 1 * k, sy_ + 1 * k, sn, 0, 0, 0, 0.65, f_slot)
                vise.ui.draw_text(sx_, sy_, sn, 0.78, 0.80, 0.84, 0.85, f_slot)
            end

            -- badges: two at most, top-right of the tile, in the order FAV / FX / W
            local badges = {}
            if is_fav(emote) then
                badges[#badges + 1] = { "FAV", C_CORAL }
            end
            if emote.fx then
                badges[#badges + 1] = { "FX", C_TEAL }
            end
            if emote.is_experimental then
                badges[#badges + 1] = { "EXP", C_ORANGE }
            end
            if emote.walk then
                badges[#badges + 1] = { "W", C_GOLD }
            end
            if #badges > 2 then
                badges = { badges[1], badges[2] }
            end
            if #badges > 0 then
                local bx = tx + hs - 3 * k
                for _, b in ipairs(badges) do
                    local bw, bh = measure(b[1], f_badge)
                    local bw2, bh2 = bw + 8 * k, bh + 4 * k
                    bx -= bw2
                    local by = ty - hs - bh2 - 2 * k
                    vise.ui.draw_rect(bx, by, bw2, bh2, 0.020, 0.024, 0.032, 0.94, 2 * k)
                    vise.ui.draw_rect_outline(bx, by, bw2, bh2, b[2][1], b[2][2], b[2][3], 0.55, 2 * k, 0.8 * k)
                    vise.ui.draw_text(bx + 4 * k, by + (bh2 - bh) * 0.5, b[1], b[2][1], b[2][2], b[2][3], 0.95, f_badge)
                    bx -= 3 * k
                end
            end

            -- label under the tile: selected = warm white + coral tick, else muted
            local label = string.upper(tostring(emote.label or ""))
            local shown = fit(label, f_tile, max_lw)
            local lw, lh = measure(shown, f_tile)
            local lx = tx - lw * 0.5
            local ly = ty + hs + 7 * k
            vise.ui.draw_text(lx + 1.2 * k, ly + 1.2 * k, shown, 0, 0, 0, 0.65, f_tile)
            if sel then
                vise.ui.draw_text(lx, ly, shown, C_WHITE[1], C_WHITE[2], C_WHITE[3], 1, f_tile)
                vise.ui.draw_rect(tx - lw * 0.14, ly + lh + 3 * k, lw * 0.28, 1.4 * k, C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.95, 0)
            else
                vise.ui.draw_text(lx, ly, shown, 0.62, 0.66, 0.74, 0.92, f_tile)
            end
        end
    end

    -- ------------------------------------------------------------ hub
    local hr = size * 0.174
    vise.ui.draw_rect(cx - hr, cy - hr, hr * 2, hr * 2, 0.018, 0.021, 0.030, 0.60, hr)
    vise.ui.draw_rect_outline(cx - hr, cy - hr, hr * 2, hr * 2, C_WHITE[1], C_WHITE[2], C_WHITE[3], 0.10, hr, 1.0 * k)
    local hub_w = hr * 1.78
    local sel_emote = if list and u.slot then list[u.slot] else nil

    if searching and results_n == 0 then
        draw_hub_text(cx, cy, k, { "NO MATCHES" }, { 0.86, 0.52, 0.42 }, "NOTHING FOUND", { 0.86, 0.52, 0.42 }, "BACKSPACE = EDIT")
    elseif sel_emote then
        local ft = font("title", 24 * k)
        local lines = wrap(string.upper(tostring(sel_emote.label or "")), ft, hub_w, 3)
        local meta_text, meta_col = meta_for(sel_emote)
        local page_text
        if searching then
            local abs_i = (u.page - 1) * SLOTS + u.slot
            page_text = `{abs_i} / {results_n} RESULTS`
        else
            page_text = `{u.page} / {pages_n}`
        end
        draw_hub_text(cx, cy, k, lines, C_WHITE, meta_text, meta_col, page_text)
    elseif searching then
        local suffix = if results_n == 1 then "" else "S"
        draw_hub_text(cx, cy, k, { `{results_n} RESULT{suffix}` }, C_WHITE, "SEARCH RESULTS", C_CORAL, `{u.page} / {rcount}`)
    else
        local pg = pages_[u.page]
        local title = if pg and pg.title then string.upper(tostring(pg.title)) else "VI EMOTES"
        draw_hub_text(cx, cy, k, { fit(title, font("title", 24 * k), hub_w) }, C_WHITE, "PICK A SLOT", C_MUTED, `{u.page} / {pages_n}`)
    end

    -- a quiet one-line note under the hub when the main script toasted something
    if last_note ~= "" and last_note_t > 0 then
        local a = math.clamp(last_note_t / 0.4, 0.0, 1.0)
        local f_note = font("small", 13 * k)
        local nt = fit(string.upper(last_note), f_note, size * 0.56)
        local nw = measure(nt, f_note)
        local ny = cy + hr + 12 * k
        vise.ui.draw_text(cx - nw * 0.5, ny, nt, C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.82 * a, f_note)
    end

    -- ------------------------------------------------------------ top bar
    -- left: wordmark with a coral tick, no subtitle clutter
    local pad = 46 * k
    vise.ui.draw_rect(pad, 30 * k, 3.0 * k, 30 * k, C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.95, 1.5 * k)
    local f_brand = font("title", 28 * k)
    vise.ui.draw_text(pad + 14 * k + 1.5 * k, 26 * k + 1.5 * k, "VI EMOTES", 0, 0, 0, 0.55, f_brand)
    vise.ui.draw_text(pad + 14 * k, 26 * k, "VI EMOTES", C_WHITE[1], C_WHITE[2], C_WHITE[3], 0.98, f_brand)
    local f_sub = font("small", 13 * k)
    local fav_n = #fav_list()
    vise.ui.draw_text(pad + 14 * k, 61 * k, `{on_pages} EMOTES   /   {fav_n} FAVOURITES`, 0.56, 0.60, 0.68, 0.95, f_sub)

    -- right: status chips, one row, only what is actually true
    local f_chip = font("label", 11 * k)
    local xr = vw - pad
    local page_chip = if searching then `SEARCH  {u.page}/{rcount}` else `{u.page} / {pages_n}`
    xr = chip_right(xr, 30 * k, page_chip, C_TEXT, f_chip, k, false)
    if pinned then
        xr = chip_right(xr, 30 * k, "PINNED", C_GOLD, f_chip, k, true)
    end
    if sync_on() then
        xr = chip_right(xr, 30 * k, "SYNC", C_CORAL, f_chip, k, true)
    end
    xr = chip_right(xr, 30 * k, if locker_open then "LOCKER" else "LOCKER  Y", if locker_open then C_PALM else C_MUTED, f_chip, k, locker_open)

    -- ------------------------------------------------------------ search bar
    local sw = math.min(vw * (if locker_open then 0.40 else 0.44), 720 * k)
    local sh = 46 * k
    local sy = 106 * k
    local sx = cx - sw * 0.5
    -- a flat dark strip with a single bottom rule; no pill, no box outline
    vise.ui.draw_rect(sx, sy, sw, sh, 0.028, 0.032, 0.042, 0.86, 6 * k)
    local rule_a = if focused then 0.95 elseif searching then 0.55 else 0.14
    local rule_col = if focused then C_CORAL else C_WHITE
    vise.ui.draw_rect(sx + 8 * k, sy + sh - 1.5 * k, sw - 16 * k, 1.5 * k, rule_col[1], rule_col[2], rule_col[3], rule_a, 0)
    if focused then
        local gl = 2.2 * k
        vise.ui.draw_rect(sx + sw * 0.5 - sw * 0.18, sy + sh - gl, sw * 0.36, gl, C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.22, gl)
    end

    -- magnifier: one ring and one tick, drawn with lines (no filled shapes)
    local mgx, mgy = sx + 26 * k, sy + sh * 0.5 - 1.0 * k
    local mr = 6.2 * k
    local mcol = if focused then C_CORAL else C_MUTED
    vise.ui.draw_rect_outline(mgx - mr, mgy - mr, mr * 2, mr * 2, mcol[1], mcol[2], mcol[3], 0.85, mr, 1.6 * k)
    vise.ui.draw_line(mgx + mr * 0.7, mgy + mr * 0.7, mgx + mr * 1.7, mgy + mr * 1.7, mcol[1], mcol[2], mcol[3], 0.85, 1.8 * k)

    local tx = sx + 46 * k
    local max_tw = sw - 46 * k - 132 * k
    local f_query = font("label", 20 * k)
    local f_ph = font("small", 15 * k)
    local mid_y = sy + sh * 0.5
    local caret_on = blink < 0.55
    if query == "" then
        if focused and caret_on then
            local chh = sh * 0.42
            vise.ui.draw_rect(tx, mid_y - chh * 0.5, 1.8 * k, chh, C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.95, 0)
        end
        local ph_text = if focused then "TYPE TO SEARCH" else "SEARCH EMOTES   A-Z or /"
        local _, phh = measure(ph_text, f_ph)
        local phx = tx + (if focused then 9 * k else 0)
        vise.ui.draw_text(phx, mid_y - phh * 0.5, ph_text, 0.44, 0.48, 0.56, 0.9, f_ph)
    else
        local shown = query
        local qw = measure(shown, f_query)
        if qw > max_tw then
            local lo, hi = 1, #shown
            while lo < hi do
                local mid = math.floor((lo + hi) / 2)
                if measure(string.sub(shown, mid), f_query) <= max_tw - measure("..", f_query) then
                    hi = mid
                else
                    lo = mid + 1
                end
            end
            shown = ".." .. string.sub(shown, math.max(1, lo - 1))
            qw = measure(shown, f_query)
        end
        local _, qh = measure(shown, f_query)
        vise.ui.draw_text(tx, mid_y - qh * 0.5, shown, C_WHITE[1], C_WHITE[2], C_WHITE[3], 1, f_query)
        if focused and caret_on then
            local chh = sh * 0.46
            vise.ui.draw_rect(tx + qw + 3 * k, mid_y - chh * 0.5, 1.8 * k, chh, C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.95, 0)
        end
    end
    local f_res = font("small", 13 * k)
    local rt = nil
    local rc = C_CORAL
    local ra = 0.95
    if searching then
        local suffix = if results_n == 1 then "" else "S"
        rt = `{results_n} RESULT{suffix}`
    elseif not focused then
        rt = `{on_pages} EMOTES`
        rc = C_MUTED
        ra = 0.6
    end
    if rt then
        local rw, rh = measure(rt, f_res)
        vise.ui.draw_text(sx + sw - 18 * k - rw, mid_y - rh * 0.5, rt, rc[1], rc[2], rc[3], ra, f_res)
    end

    -- emote volume: a hairline meter, 3 px tall, with the value inline instead of a label box
    local vol = if st and type(st.music_volume) == "number" then math.clamp(st.music_volume, 0.25, 2.0) else 1.0
    local mv_w = math.min(220 * k, sw * 0.42)
    local mv_h = 2.0 * k
    local mv_x = sx + 46 * k
    local mv_y = sy + sh + 9 * k
    vise.ui.draw_rect(mv_x, mv_y, mv_w, mv_h, C_WHITE[1], C_WHITE[2], C_WHITE[3], 0.10, mv_h * 0.5)
    local fill_w = math.max(0, mv_w * math.clamp((vol - 0.25) / 1.75, 0, 1))
    if fill_w > 0 then
        vise.ui.draw_rect(mv_x, mv_y, fill_w, mv_h, C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.80, mv_h * 0.5)
    end
    local f_vol = font("label", 10 * k)
    local vt = `VOL {math.floor(vol * 100 + 0.5)}`
    local _, vth = measure(vt, f_vol)
    vise.ui.draw_text(mv_x + mv_w + 8 * k, mv_y - (vth - mv_h) * 0.5, vt, 0.50, 0.54, 0.62, 0.9, f_vol)

    -- ------------------------------------------------------------ hint strip
    -- One centred strip of key caps at the bottom: the full list, but quiet.
    local f_key = font("label", 11 * k)
    local f_hint = font("small", 13 * k)
    local gap_in, gap_out = 5 * k, 16 * k
    local function draw_row(groups, yc, dim)
        local widths = {}
        local total_w = 0
        for gi, g in ipairs(groups) do
            local kw, kh = measure(g[1], f_key)
            local lw, lh = measure(g[2], f_hint)
            local kp_w, kp_h = kw + 14 * k, kh + 6 * k
            widths[gi] = { kp_w, kp_h, lw, lh, kh }
            total_w += kp_w + gap_in + lw
            if gi < #groups then
                total_w += gap_out
            end
        end
        local x = cx - total_w * 0.5
        for gi, g in ipairs(groups) do
            local wd = widths[gi]
            local kcol = g[3] or C_TEXT
            local kp_h = wd[2]
            local y = yc - kp_h * 0.5
            local a = if dim then 0.55 else 1.0
            vise.ui.draw_rect(x, y, wd[1], kp_h, 0.075, 0.085, 0.105, 0.88 * a, 4 * k)
            vise.ui.draw_rect_outline(x, y, wd[1], kp_h, 0.62, 0.66, 0.74, 0.22 * a, 4 * k, 1.0 * k)
            vise.ui.draw_text(x + 7 * k, y + (kp_h - wd[5]) * 0.5, g[1], kcol[1], kcol[2], kcol[3], 0.92 * a, f_key)
            vise.ui.draw_text(x + wd[1] + gap_in, yc - wd[4] * 0.5, g[2], 0.62, 0.66, 0.74, 0.85 * a, f_hint)
            x += wd[1] + gap_in + wd[3] + gap_out
        end
    end

    local pad_lr = if st.pad_page_mode == "BUMPERS" then "LB/RB" else "LT/RT"
    local row1
    if focused then
        row1 = {
            { "A-Z", "TYPE", C_CORAL },
            { "UP/DOWN", "PICK" },
            { "ENTER", "PLAY", C_GOLD },
            { "TAB", "NAVIGATE" },
            { "ESC", if #query > 0 then "CLEAR" else "CLOSE" },
        }
    elseif pinned then
        row1 = {
            { "A-Z", "SEARCH", C_CORAL },
            { "1-8", "SELECT" },
            { "ENTER", "PLAY", C_GOLD },
            { "TAB", "TYPE" },
            { "ESC", "CLOSE" },
        }
    else
        row1 = {
            { "A-Z /", "SEARCH", C_CORAL },
            { "1-8", "SELECT" },
            { "UP/DOWN", "MOVE" },
            { ", .", "PAGE" },
            { "SHIFT+R", "RESET" },
        }
    end
    local row2
    if focused then
        row2 = {
            { "PAD A", "PLAY", C_GOLD },
            { "PAD B", "CLOSE" },
            { pad_lr, "PAGE" },
        }
    else
        row2 = {
            { "LMB", "PLAY", C_GOLD },
            { "RMB", "BACK" },
            { "F", "FAVOURITE", C_CORAL },
            { "Y", "LOCKER", C_PALM },
            { "MMB", "NEXT" },
            { "MOUSE4/5", "PAGE" },
            { "WHEEL", "PAGE" },
            { "SHIFT+WHEEL", "SLOT" },
            { "ALT+WHEEL", "VOLUME" },
        }
    end
    draw_row(row1, vh - 52 * k, false)
    draw_row(row2, vh - 26 * k, true)

    if locker_open then
        draw_locker(vw, vh, k)
    end
end

-- ---------------------------------------------------------------------------
-- Locker panel (right of the wheel)
-- ---------------------------------------------------------------------------

function draw_locker(vw, vh, k)
    local panel_w = math.min(vw * 0.38, 720 * k)
    local panel_h = math.min(vh * 0.70, 840 * k)
    local px = vw - panel_w - 40 * k
    local py = (vh - panel_h) * 0.5
    local list, lpage = locker_list()
    local total = #locker_source()
    local pages_n = locker_pages_n()
    local cols, rows = 2, 4
    local gap = 10 * k
    local head_h = 84 * k
    local foot_h = 40 * k
    local cell_w = (panel_w - 36 * k - gap * (cols - 1)) / cols
    local cell_h = (panel_h - head_h - foot_h - 28 * k - gap * (rows - 1)) / rows

    -- body: a flat dark plate with one hairline, no coloured header block
    vise.ui.draw_rect(px, py, panel_w, panel_h, 0.026, 0.030, 0.040, 0.94, 10 * k)
    vise.ui.draw_rect_outline(px, py, panel_w, panel_h, C_WHITE[1], C_WHITE[2], C_WHITE[3], 0.10, 10 * k, 1.0 * k)
    -- header rule with a coral tick on the left
    vise.ui.draw_rect(px + 18 * k, py + 20 * k, 3 * k, 26 * k, C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.95, 1.5 * k)
    local f_title = font("title", 26 * k)
    vise.ui.draw_text(px + 30 * k, py + 17 * k, "LOCKER", C_WHITE[1], C_WHITE[2], C_WHITE[3], 0.98, f_title)
    local f_small = font("small", 13 * k)
    vise.ui.draw_text(px + 30 * k, py + 50 * k, `{total} EMOTES   /   {lpage} of {pages_n}`, 0.50, 0.54, 0.62, 0.95, f_small)
    local f_chip = font("label", 11 * k)
    local chip = if locker_mode == "fav" then "FAVOURITES" else "ALL EMOTES"
    local cw, chh = measure(chip, f_chip)
    vise.ui.draw_rect(px + panel_w - 24 * k - (cw + 18 * k), py + 26 * k, cw + 18 * k, chh + 8 * k, 0.045, 0.05, 0.062, 0.8, (chh + 8 * k) * 0.5)
    vise.ui.draw_rect_outline(px + panel_w - 24 * k - (cw + 18 * k), py + 26 * k, cw + 18 * k, chh + 8 * k, C_PALM[1], C_PALM[2], C_PALM[3], 0.45, (chh + 8 * k) * 0.5, 1.0 * k)
    vise.ui.draw_text(px + panel_w - 24 * k - (cw + 9 * k), py + 26 * k + 4 * k, chip, C_PALM[1], C_PALM[2], C_PALM[3], 0.95, f_chip)
    hairline(px + 18 * k, py + head_h - 8 * k, panel_w - 36 * k, C_WHITE, 0.10, k)

    local f_name = font("label", 12 * k)
    local f_badge = font("label", 9 * k)
    for i = 1, LOCKER_SLOTS do
        local emote = list[i]
        local col = (i - 1) % cols
        local row = math.floor((i - 1) / cols)
        local cx0 = px + 18 * k + col * (cell_w + gap)
        local cy0 = py + head_h + 10 * k + row * (cell_h + gap)
        local sel = locker_slot == i and emote ~= nil
        vise.ui.draw_rect(cx0, cy0, cell_w, cell_h, 0.034, 0.039, 0.052, 0.92, 8 * k)
        if sel then
            vise.ui.draw_rect_outline(cx0, cy0, cell_w, cell_h, C_PALM[1], C_PALM[2], C_PALM[3], 0.85, 8 * k, 1.6 * k)
        else
            vise.ui.draw_rect_outline(cx0, cy0, cell_w, cell_h, C_WHITE[1], C_WHITE[2], C_WHITE[3], 0.07, 8 * k, 1.0 * k)
        end
        if emote then
            local isz = math.min(cell_h - 40 * k, 58 * k)
            local ix = cx0 + (cell_w - isz) * 0.5
            local iy = cy0 + 6 * k
            local drawn = draw_emote_icon(emote, ix + isz * 0.5, iy + isz * 0.5, isz, 0.95)
            if not drawn then
                local ch = string.upper(string.sub(tostring(emote.label or "?"), 1, 1))
                local fi = font("title", isz * 0.52)
                local tw, th = measure(ch, fi)
                vise.ui.draw_text(cx0 + (cell_w - tw) * 0.5, iy + (isz - th) * 0.5, ch, 0.90, 0.86, 0.80, 0.95, fi)
            end
            local label = fit(string.upper(tostring(emote.label or "")), f_name, cell_w - 16 * k)
            local lw, lh = measure(label, f_name)
            vise.ui.draw_text(cx0 + (cell_w - lw) * 0.5, cy0 + cell_h - lh - 8 * k, label, if sel then 0.96 else 0.72, if sel then 0.92 else 0.75, if sel then 0.84 else 0.82, 0.96, f_name)
            if is_fav(emote) then
                local bw, bh = measure("FAV", f_badge)
                vise.ui.draw_rect(cx0 + 6 * k, cy0 + 6 * k, bw + 8 * k, bh + 4 * k, 0.020, 0.024, 0.032, 0.9, 2 * k)
                vise.ui.draw_rect_outline(cx0 + 6 * k, cy0 + 6 * k, bw + 8 * k, bh + 4 * k, C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.55, 2 * k, 0.8 * k)
                vise.ui.draw_text(cx0 + 10 * k, cy0 + 8 * k, "FAV", C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.95, f_badge)
            end
            local num = tostring(i)
            local nw = measure(num, f_badge)
            vise.ui.draw_text(cx0 + cell_w - nw - 6 * k, cy0 + 7 * k, num, 0.52, 0.56, 0.64, 0.85, f_badge)
        end
    end

    -- footer hints, one quiet line
    local fy = py + panel_h - foot_h + 10 * k
    local f_hint = font("small", 12 * k)
    vise.ui.draw_text(px + 20 * k, fy, "LMB PLAY   /   F FAVOURITE   /   MOUSE4-5 PAGE   /   Y CLOSE", 0.52, 0.56, 0.64, 0.92, f_hint)
end

-- ---------------------------------------------------------------------------
-- In-game HUD: toast pill and optional status cards
-- ---------------------------------------------------------------------------

function M.draw_hud(vw, vh)
    if not deps then
        return
    end
    local u = get_ui()
    local st = get_settings()
    if not u or not st then
        return
    end
    if u.wheel_open then
        return
    end
    if FW.open_t > 0.005 then
        -- the Fortnite wheel is fading out; its own frame is the whole screen
        return
    end
    local k = math.min(vh / 1080.0, vw / 1500.0)

    -- ---------------------------------------------------------------- toast
    -- A single line with a coral tick, no pill and no box: the message reads like a
    -- Rockstar hint that slides in, not like a notification bubble.
    if u.toast_t > 0 and type(u.toast) == "string" and u.toast ~= "" then
        local a = math.clamp(u.toast_t / 0.35, 0.0, 1.0)
        local ft = font("label", 20 * k)
        local tw, th = measure(u.toast, ft)
        local pad_x = 18 * k
        local pw = tw + 30 * k
        local ph = th + 14 * k
        local px = vw * 0.5 - pw * 0.5
        local cy = vh * 0.855
        local py = cy - ph * 0.5
        vise.ui.draw_rect(px, py, pw, ph, 0.022, 0.026, 0.036, 0.72 * a, 4 * k)
        vise.ui.draw_rect(px, py, 2.5 * k, ph, C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.95 * a, 1.0 * k)
        hairline(px, py + ph - 0.5 * k, pw, C_WHITE, 0.10 * a, k)
        vise.ui.draw_text(px + pad_x + 1.2 * k, py + (ph - th) * 0.5 + 1.2 * k, u.toast, 0, 0, 0, 0.55 * a, ft)
        vise.ui.draw_text(px + pad_x, py + (ph - th) * 0.5, u.toast, C_WHITE[1], C_WHITE[2], C_WHITE[3], a, ft)
    end

    if not st.show_hud then
        return
    end

    local f_title = font("title", 20 * k)
    local f_small = font("small", 13 * k)
    local f_chip = font("label", 11 * k)
    local x = 40 * k
    local next_bottom = vh - 44 * k

    -- One quiet line per status: accent tick, title, small chip, optional sub-line.
    local function card(y_bottom, accent, title_text, chips, sub_text)
        local tw, th = measure(title_text, f_title)
        local chip_sz = {}
        local chips_w = 0
        for ci, c in ipairs(chips) do
            local cw, chh = measure(c[1], f_chip)
            chip_sz[ci] = { cw + 14 * k, chh + 6 * k, cw, chh }
            chips_w += chip_sz[ci][1] + 6 * k
        end
        local sub_w, sub_h = 0, 0
        if sub_text and sub_text ~= "" then
            sub_w, sub_h = measure(sub_text, f_small)
        end
        local inner_w = tw
        if chips_w > 0 then
            inner_w = math.max(inner_w, tw + 14 * k + chips_w - 6 * k)
        end
        if sub_w > inner_w then
            inner_w = sub_w
        end
        local cw_total = inner_w + 34 * k
        local ch_total = th + 14 * k
        if sub_text and sub_text ~= "" then
            ch_total += sub_h + 4 * k
        end
        local yy = y_bottom - ch_total
        vise.ui.draw_rect(x, yy, cw_total, ch_total, 0.022, 0.026, 0.036, 0.62, 4 * k)
        vise.ui.draw_rect(x, yy, 2.5 * k, ch_total, accent[1], accent[2], accent[3], 0.95, 1.0 * k)
        hairline(x, yy + ch_total - 0.5 * k, cw_total, C_WHITE, 0.08, k)
        vise.ui.draw_text(x + 16 * k + 1.2 * k, yy + 8 * k + 1.2 * k, title_text, 0, 0, 0, 0.55, f_title)
        vise.ui.draw_text(x + 16 * k, yy + 8 * k, title_text, C_WHITE[1], C_WHITE[2], C_WHITE[3], 1, f_title)
        local cxp = x + 16 * k + tw + 14 * k
        local cy_card = yy + 8 * k
        for ci, c in ipairs(chips) do
            local sz = chip_sz[ci]
            local cyy = cy_card + (th - sz[2]) * 0.5
            local cc = c[2]
            vise.ui.draw_rect(cxp, cyy, sz[1], sz[2], 0.045, 0.05, 0.062, 0.85, sz[2] * 0.5)
            vise.ui.draw_rect_outline(cxp, cyy, sz[1], sz[2], cc[1], cc[2], cc[3], 0.55, sz[2] * 0.5, 1.0 * k)
            vise.ui.draw_text(cxp + 7 * k, cyy + (sz[2] - sz[4]) * 0.5, c[1], cc[1], cc[2], cc[3], 0.95, f_chip)
            cxp += sz[1] + 6 * k
        end
        if sub_text and sub_text ~= "" then
            vise.ui.draw_text(x + 16 * k, cy_card + th + 4 * k, sub_text, 0.56, 0.60, 0.68, 0.95, f_small)
        end
        return yy - 8 * k
    end

    if type(u.sync_count) == "number" and u.sync_count > 0 then
        local hint = if sync_on() then `  ({st.sync_key} to stop)` else ""
        next_bottom = card(next_bottom, C_GOLD, `NPC SYNC  {u.sync_count} DANCING`, {}, `Nearby NPCs dance with you{hint}`)
    end
    if type(u.playing) == "string" and u.playing ~= "" then
        local chips = {}
        if u.music_on then
            chips[#chips + 1] = { "MUSIC", C_CORAL }
        end
        if u.walking then
            chips[#chips + 1] = { "WALKING", C_GOLD }
        end
        card(next_bottom, C_CORAL, string.upper(u.playing), chips, nil)
    end
end

-- ---------------------------------------------------------------------------
-- VISE menu window (vise.ui.on_menu): real mouse cursor, slider + buttons.
-- Runs on the render thread: only reads state and queues actions for M.take().
-- ---------------------------------------------------------------------------

local function clip_text(s, max_bytes)
    if #s <= max_bytes then
        return s
    end
    local cut = max_bytes - 2
    while cut > 0 do
        local b = string.byte(s, cut + 1)
        if b and b >= 128 and b < 192 then
            cut -= 1
        else
            break
        end
    end
    return string.sub(s, 1, cut) .. ".."
end

function M.draw_menu()
    if not deps then
        return
    end
    local st = get_settings()
    local u = get_ui()
    local ui_ = if type(vise) == "table" then vise.ui else nil
    if not st or not u or not ui_ or not ui_.window then
        return
    end
    local real_vol = if type(st.music_volume) == "number" then math.clamp(st.music_volume, 0.25, 2.0) else 1.0
    if menu_seen_vol ~= real_vol then
        menu_seen_vol = real_vol
        menu_vol_preview = nil
    end
    local shown = pending_volume
    if shown == nil then
        shown = menu_vol_preview
    end
    if shown == nil then
        shown = real_vol
    end
    local pages_n = M.page_count()
    local page = u.page or 1
    if pages_n > 0 then
        page = ((page - 1) % pages_n) + 1
    end
    local win_open = u.wheel_open == true
    local sync_is_on = sync_on()
    local sync_key = string.upper(tostring(st.sync_key or "Y"))

    -- the VISE window follows the same night palette as the wheel: ink plate, coral edge,
    -- warm white text, muted button fills. No template blues.
    pcall(ui_.push_color, "title_bg", 0.045, 0.050, 0.066, 0.97)
    pcall(ui_.push_color, "border", C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.42)
    pcall(ui_.push_color, "button", 0.075, 0.085, 0.105, 0.95)
    pcall(ui_.push_color, "button_hover", 0.135, 0.145, 0.170, 0.98)
    pcall(ui_.push_color, "text", C_WHITE[1], C_WHITE[2], C_WHITE[3], 1.0)
    pcall(ui_.window, "VI Emotes", function()
        ui_.text("Emote music volume (only emote audio; never game volume)")
        local nv = ui_.slider_float("Emote volume", shown, 0.25, 2.0)
        local nv_num = tonumber(nv)
        if nv_num and nv_num == nv_num and math.abs(nv_num - shown) > 0.0005 then
            local clamped = math.clamp(nv_num, 0.25, 2.0)
            menu_vol_preview = clamped
            queue_volume(clamped)
        end
        local cur = pending_volume
        if cur == nil then
            cur = menu_vol_preview
        end
        if cur == nil then
            cur = real_vol
        end
        ui_.text(string.format("Volume: %d%%   (25%% - 200%%, saved automatically)", math.floor(cur * 100 + 0.5)))
        if ui_.button("-5%") then
            adjust_volume(-0.05)
        end
        ui_.same_line()
        if ui_.button("+5%") then
            adjust_volume(0.05)
        end
        ui_.same_line()
        if ui_.button("100%") then
            queue_volume(1.0)
        end
        ui_.separator()
        if ui_.button("< Prev page") then
            queue({ kind = "page", delta = -1 })
        end
        ui_.same_line()
        if ui_.button("Next page >") then
            queue({ kind = "page", delta = 1 })
        end
        ui_.same_line()
        if ui_.button(if win_open then "Close wheel" else "Open wheel") then
            queue({ kind = if win_open then "close_wheel" else "open_wheel" })
        end
        local list = M.page(page)
        local count = if list then #list else 0
        local pages_ = if deps.get_pages then deps.get_pages() else nil
        local pg = if pages_ then pages_[page] else nil
        local pg_title = if pg and pg.title then tostring(pg.title) else ""
        ui_.text(string.format("%s  -  Page %d / %d  -  %d emotes", pg_title, page, math.max(1, pages_n), count))
        local last_i = math.min(SLOTS, count)
        for i = 1, last_i do
            local emote = list[i]
            local label = string.format("%d. %s", i, clip_text(tostring(emote.label or "?"), 20))
            if emote.is_experimental then
                label = label .. " [EXP]"
            elseif emote.walk then
                label = label .. " [W]"
            end
            if ui_.button(label) then
                queue({ kind = "play", emote = emote })
            end
            if i % 2 == 1 and i < last_i then
                ui_.same_line()
            end
        end
        if count == 0 then
            ui_.text("No emotes on this page.")
        end
        ui_.separator()
        if ui_.button("NPC Sync (" .. sync_key .. ")") then
            queue({ kind = "sync" })
        end
        ui_.same_line()
        if ui_.button("Reset / Unstuck") then
            queue({ kind = "reset" })
        end
        ui_.text(if sync_is_on then "NPC sync: ON" else "NPC sync: OFF")
        ui_.text("In the wheel: LMB play/select | RMB close | MMB next slot")
        ui_.text("MOUSE4/5 page | Wheel page | Shift+Wheel slot | Alt+Wheel volume")
        ui_.text("Keyboard in wheel: arrows select, MINUS/EQUALS volume +/-5%")
    end, { x = 42, y = 42, w = 440, h = 570, bg = { 0.035, 0.045, 0.085, 0.94 } })
    pcall(ui_.pop_color, 5)
end


-- ---------------------------------------------------------------------------
-- Fortnite wheel (ported from VI-Emotes 2.0.1)
-- Exact MI_UI_EmoteWheel_Slots geometry, HeadingNow + Burbank fonts and the
-- Fortnite WidgetAnimation curves: Intro 0.25 s, Outro 0.05 s, UpdateSegment
-- 0.15 s, EntryActive 0.15 s, TabNext/TabLast 0.15 s.
-- ---------------------------------------------------------------------------

FW = {
    dir = UI_DIR .. "fn/",
    fonts = {},
    open_t = 0.0,
    seg_t = 1.0,
    page_t = 1.0,
    page_dir = 1,
    last_slot = nil,
    slot_a = { 0, 0, 0, 0, 0, 0, 0, 0 },
    dot_k = {},
}

fw_load_fonts = function()
    if FW.fonts_done or (FW.font_tries or 0) >= 4 then
        return
    end
    FW.font_tries = (FW.font_tries or 0) + 1
    pcall(function()
        local fd = FW.dir .. "fonts/"
        FW.fonts.title = vise.ui.load_font(fd .. "HeadingNow_86BoldItalic.otf", 38)
        FW.fonts.title_sm = vise.ui.load_font(fd .. "HeadingNow_86BoldItalic.otf", 28)
        FW.fonts.tab = vise.ui.load_font(fd .. "HeadingNow_76BoldItalic.otf", 22)
        FW.fonts.sub = vise.ui.load_font(fd .. "HeadingNow_76BoldItalic.otf", 17)
        FW.fonts.badge = vise.ui.load_font(fd .. "BurbankBigCondensed-Black.ttf", 15)
        FW.fonts.key = vise.ui.load_font(fd .. "burbanksmall-bold.ttf", 14)
        FW.fonts.hint = vise.ui.load_font(fd .. "burbanksmall-bold.ttf", 15)
        FW.fonts.tag = vise.ui.load_font(fd .. "BurbankBigCondensed-Black.ttf", 23)
    end)
    if FW.fonts.title ~= nil then
        FW.fonts_done = true
    end
end

local function fw_ease_out(t)
    local u = 1.0 - math.clamp(t, 0.0, 1.0)
    return 1.0 - u * u * u
end

local function fw_ease_out_back(t)
    local x = math.clamp(t, 0.0, 1.0)
    local c1 = 1.45
    local c3 = c1 + 1.0
    local u = x - 1.0
    return 1.0 + c3 * u * u * u + c1 * u * u
end

local function fw_with_font(f, fn)
    local pushed = false
    if f then
        local ok, r = pcall(vise.ui.push_font, f)
        pushed = ok and r == true
    end
    local okf, err = pcall(fn)
    if pushed then
        pcall(vise.ui.pop_font)
    end
    if not okf then
        -- a font or layout failure must never break the wheel frame
        ulog("fortnite wheel draw: " .. tostring(err))
    end
end

local function fw_measure(s)
    local ok, w, h = pcall(vise.ui.measure_text, s)
    if not (ok and type(w) == "number" and type(h) == "number") then
        return #s * 9.0, 16.0
    end
    return w, h
end

local function fw_text_centered(x, y, s, r, g, b, a)
    local w, h = fw_measure(s)
    vise.ui.draw_text(x - w / 2 + 1.5, y - h / 2 + 1.5, s, 0, 0, 0, a * 0.7)
    vise.ui.draw_text(x - w / 2, y - h / 2, s, r, g, b, a)
end

local function fw_wrap2(s, max_w)
    local w = fw_measure(s)
    if w <= max_w then
        return { s }
    end
    local words = string.split(s, " ")
    local best = { s }
    for cut = 1, #words - 1 do
        local a = table.concat(words, " ", 1, cut)
        local b = table.concat(words, " ", cut + 1)
        local wa = fw_measure(a)
        local wb = fw_measure(b)
        if wa <= max_w and wb <= max_w then
            return { a, b }
        end
        best = { a, b }
    end
    return best
end

local function fw_pill(x, y, label, bg_r, bg_g, bg_b, bg_a, fg_r, fg_g, fg_b, fg_a, pad_x, pad_y, rnd, outline_a)
    local tw, th = fw_measure(label)
    local pw, ph = tw + pad_x * 2, th + pad_y * 2
    vise.ui.draw_rect(x - pw / 2, y - ph / 2, pw, ph, bg_r, bg_g, bg_b, bg_a, rnd)
    if outline_a and outline_a > 0.01 then
        vise.ui.draw_rect_outline(x - pw / 2, y - ph / 2, pw, ph, 1, 1, 1, outline_a, rnd, 1.2)
    end
    vise.ui.draw_text(x - tw / 2, y - th / 2, label, fg_r, fg_g, fg_b, fg_a)
    return pw, ph
end

function FW.on_open(is_open)
    if is_open then
        FW.open_t = 0.0
        local u = get_ui()
        local slot = if u then u.slot else nil
        FW.last_slot = slot
        FW.seg_t = 0.0
        FW.page_t = 1.0
        for i = 1, SLOTS do
            FW.slot_a[i] = if slot == i then 1.0 else 0.0
        end
    end
end

function FW.on_page(delta)
    FW.page_t = 0.0
    FW.page_dir = if delta >= 0 then 1 else -1
    FW.seg_t = 0.0
end

function FW.tick_anim(step)
    local dt = math.clamp(tonumber(step) or (1 / 60), 0.0, 0.05)
    if dt <= 0.0 then
        dt = 1.0 / 60.0
    end
    local u = get_ui()
    local wheel_open = u and u.wheel_open == true
    if wheel_open then
        FW.open_t = math.min(1.0, FW.open_t + dt / 0.25)   -- Intro: 0.250s
    else
        FW.open_t = math.max(0.0, FW.open_t - dt / 0.05)   -- Outro: 0.050s
    end
    local slot = if u then u.slot else nil
    if slot ~= FW.last_slot then
        FW.last_slot = slot
        FW.seg_t = 0.0
    else
        FW.seg_t = math.min(1.0, FW.seg_t + dt / 0.15)
    end
    FW.page_t = math.min(1.0, FW.page_t + dt / 0.15)
    for i = 1, SLOTS do
        local target = if slot == i then 1.0 else 0.0
        local cur = FW.slot_a[i]
        if cur < target then
            FW.slot_a[i] = math.min(target, cur + dt / 0.15)
        elseif cur > target then
            FW.slot_a[i] = math.max(target, cur - dt / 0.12)
        end
    end
    return FW.open_t
end

function M.draw_wheel_fn(vw, vh)
    local u = get_ui()
    local st = get_settings() or {}
    if not u or not deps then
        return
    end
    local pages_ = (if deps.get_pages then deps.get_pages() else nil) or {}
    local n_pages = #pages_
    local list_for = function(p)
        local pg = pages_[p]
        return if pg then pg.emotes else nil
    end
    local open_a = FW.open_t
    if open_a <= 0.005 then
        return
    end
    local ease_open = fw_ease_out_back(open_a)
    local alpha_all = math.clamp(fw_ease_out(open_a), 0.0, 1.0)
    local seg_e = fw_ease_out(FW.seg_t)
    local sub_op = 0.20 + 0.80 * seg_e
    local page_e = fw_ease_out(FW.page_t)
    local slide_x = (1.0 - page_e) * 30.0 * FW.page_dir
    local page_a = alpha_all * (0.15 + 0.85 * page_e)

    local base_size = math.min(vw, vh) * 0.68
    local size = base_size * (0.86 + 0.14 * ease_open)
    local sc = size / 1024
    local cx, cy = vw / 2, vh / 2
    local x0, y0 = cx - size / 2, cy - size / 2
    local page = list_for(u.page)
    local fn_dir = FW.dir

    vise.ui.draw_rect(0, 0, vw, vh, 0.02, 0.03, 0.06, 0.34 * alpha_all)
    vise.ui.draw_image(fn_dir .. "fn_vignette.png", cx - size * 0.72, cy - size * 0.72, size * 1.44, size * 1.44, 1, 1, 1, 0.88 * alpha_all)

    if not vise.ui.draw_image(fn_dir .. "fn_wheel_base.png", x0, y0, size, size, 1, 1, 1, alpha_all) then
        vise.ui.draw_rect(x0, y0, size, size, 0.05, 0.06, 0.09, 0.82 * alpha_all, size / 2)
    end

    if u.slot then
        local idx = u.slot - 1
        vise.ui.draw_image(fn_dir .. `fn_sel_{idx}.png`, x0, y0, size, size, 1, 1, 1, alpha_all * (0.45 + 0.55 * sub_op))
        vise.ui.draw_image(fn_dir .. `fn_arc_{idx}.png`, x0, y0, size, size, 1, 1, 1, alpha_all * sub_op)
    end

    local ring_r = 0.708 * (size * 0.5)
    local key_r = 0.825 * (size * 0.5)
    local key_ang_off = 0.24
    local icon_base = 156 * sc
    if page then
        for i = 1, SLOTS do
            local emote = page[i]
            local a = (i - 1) * (2 * math.pi / SLOTS)
            local sa_dir = math.sin(a)
            local ca_dir = math.cos(a)
            local ix = cx + sa_dir * ring_r + slide_x
            local iy = cy - ca_dir * ring_r
            if emote then
                local ea = FW.slot_a[i]
                local icon_s = icon_base * (0.94 + 0.15 * ea)
                local ia = page_a * (0.68 + 0.32 * ea)
                if ea > 0.02 then
                    local gr, gg, gb = 1.0, 1.0, 1.0
                    if emote.group then
                        gr, gg, gb = 0.25, 0.78, 1.0
                    elseif emote.is_experimental then
                        gr, gg, gb = 1.0, 0.52, 0.15
                    elseif emote.walk then
                        gr, gg, gb = 0.28, 0.95, 0.62
                    elseif emote.is_new then
                        gr, gg, gb = 1.0, 0.86, 0.20
                    end
                    local gs = icon_s * 1.42
                    vise.ui.draw_image(fn_dir .. "fn_glow.png", ix - gs / 2, iy - gs / 2, gs, gs, gr, gg, gb, 0.28 * ea * page_a)
                end
                local drawn = emote.icon ~= nil and vise.ui.draw_image(emote.icon, ix - icon_s / 2, iy - icon_s / 2, icon_s, icon_s, 1, 1, 1, ia)
                if not drawn then
                    fw_with_font(FW.fonts.sub or FW.fonts.hint, function()
                        local lines = fw_wrap2(string.upper(emote.label), 150 * sc)
                        local _, lh = fw_measure("A")
                        for k, line in ipairs(lines) do
                            fw_text_centered(ix, iy + (k - (#lines + 1) / 2) * lh * 1.05, line, 1, 1, 1, ia)
                        end
                    end)
                end
                if emote.is_experimental then
                    fw_with_font(FW.fonts.badge or FW.fonts.hint, function()
                        fw_pill(ix, iy - icon_s * 0.50, "EXP", 1.0, 0.46, 0.12, page_a * 0.96, 0.05, 0.06, 0.10, page_a, 8 * sc, 2.5 * sc, 5 * sc)
                    end)
                elseif emote.is_new then
                    fw_with_font(FW.fonts.badge or FW.fonts.hint, function()
                        fw_pill(ix, iy - icon_s * 0.50, "NEW", 1.0, 0.84, 0.12, page_a * 0.96, 0.05, 0.06, 0.10, page_a, 8 * sc, 2.5 * sc, 5 * sc)
                    end)
                end
                if emote.group then
                    fw_with_font(FW.fonts.badge or FW.fonts.hint, function()
                        fw_pill(ix, iy + icon_s * 0.50, `{#emote.group + 1}P`, 0.10, 0.62, 1.0, page_a * 0.94, 1, 1, 1, page_a, 8 * sc, 2 * sc, 5 * sc)
                    end)
                elseif emote.walk then
                    fw_with_font(FW.fonts.badge or FW.fonts.hint, function()
                        fw_pill(ix, iy + icon_s * 0.50, "WALK", 0.12, 0.82, 0.48, page_a * 0.92, 0.04, 0.08, 0.06, page_a, 7 * sc, 2 * sc, 5 * sc)
                    end)
                end
            end
            if emote then
                local ka = a + key_ang_off
                local kx = cx + math.sin(ka) * key_r + slide_x * 0.35
                local ky = cy - math.cos(ka) * key_r
                local sel = u.slot == i
                fw_with_font(FW.fonts.key or FW.fonts.hint, function()
                    fw_pill(kx, ky, tostring(i),
                        if sel then 1.0 else 0.05, if sel then 1.0 else 0.06, if sel then 1.0 else 0.10,
                        alpha_all * (if sel then 0.96 else 0.62),
                        if sel then 0.05 else 0.88, if sel then 0.06 else 0.90, if sel then 0.10 else 0.96,
                        alpha_all, 6 * sc, 2 * sc, 5 * sc, if sel then 0.0 else 0.16 * alpha_all)
                end)
            end
        end
    end

    local page_pad = if st.pad_page_mode == "BUMPERS" then "L1/R1" else "L2/R2"
    local top_y = cy - base_size * 0.535
    local tab_title = if pages_[u.page] then (pages_[u.page].title or "EMOTES") else "EMOTES"
    fw_with_font(FW.fonts.tab or FW.fonts.sub or FW.fonts.hint, function()
        local tw, th = fw_measure(tab_title)
        local bw = math.max(210 * sc, tw + 74 * sc)
        local bh = th + 18 * sc
        vise.ui.draw_rect(cx - bw / 2, top_y - bh / 2, bw, bh, 0.05, 0.07, 0.12, 0.80 * alpha_all, bh * 0.5)
        vise.ui.draw_rect_outline(cx - bw / 2, top_y - bh / 2, bw, bh, 1, 1, 1, 0.22 * alpha_all, bh * 0.5, 1.2)
        fw_text_centered(cx + slide_x * 0.5, top_y, tab_title, 1, 1, 1, page_a)
        local lbtn = if st.pad_page_mode == "BUMPERS" then "L1" else "L2"
        local rbtn = if st.pad_page_mode == "BUMPERS" then "R1" else "R2"
        fw_with_font(FW.fonts.key or FW.fonts.hint, function()
            fw_pill(cx - bw / 2 - 26 * sc, top_y, lbtn, 0.06, 0.08, 0.14, 0.80 * alpha_all, 0.90, 0.93, 1.0, alpha_all, 8 * sc, 4 * sc, 6 * sc, 0.20 * alpha_all)
            fw_pill(cx + bw / 2 + 26 * sc, top_y, rbtn, 0.06, 0.08, 0.14, 0.80 * alpha_all, 0.90, 0.93, 1.0, alpha_all, 8 * sc, 4 * sc, 6 * sc, 0.20 * alpha_all)
        end)
    end)

    if n_pages > 1 then
        local dot_y = top_y + 30 * sc
        local max_dots = math.min(n_pages, 20)
        local active_w = 20 * sc
        local idle_w = 6 * sc
        local dh = 5.5 * sc
        local dot_gap = 7 * sc
        local dk = FW.dot_k
        local ease_k = 1.0 - math.exp(-(1 / 60) / 0.05)
        local total_w = (max_dots - 1) * dot_gap
        for d = 1, max_dots do
            local k = dk[d] or (if d == u.page then 1.0 else 0.0)
            k += ((if d == u.page then 1.0 else 0.0) - k) * ease_k
            dk[d] = k
            local e = k * k * (3.0 - 2.0 * k)
            total_w += idle_w + (active_w - idle_w) * e
        end
        local cur_x = cx - total_w * 0.5
        for d = 1, max_dots do
            local e = dk[d] * dk[d] * (3.0 - 2.0 * dk[d])
            local dw = idle_w + (active_w - idle_w) * e
            local hh = dh * (1.0 + 0.12 * e)
            vise.ui.draw_rect(cur_x, dot_y - hh / 2, dw, hh, 0.72 + 0.28 * e, 0.78 + 0.22 * e, 0.90 + 0.10 * e,
                alpha_all * (0.36 + 0.60 * e), hh * 0.5)
            cur_x += dw + dot_gap
        end
    end

    local sel_emote = if page and u.slot then page[u.slot] else nil
    local name = if sel_emote then string.upper(sel_emote.label) else "SELECT EMOTE"
    local title_font = if #name > 16 then (FW.fonts.title_sm or FW.fonts.title) else FW.fonts.title
    local title_bottom = cy
    fw_with_font(title_font, function()
        local lines = fw_wrap2(name, 340 * sc)
        local _, lh = fw_measure("A")
        local base_y = cy - 16 * sc - (#lines - 1) * lh * 0.45
        for k, line in ipairs(lines) do
            fw_text_centered(cx, base_y + (k - 1) * lh * 0.98, line, 1, 1, 1, alpha_all * (if sel_emote then 1.0 else 0.55))
        end
        title_bottom = base_y + (#lines - 1) * lh * 0.98 + lh * 0.5
    end)

    local page_y = cy + 72 * sc
    if sel_emote then
        fw_with_font(FW.fonts.tag or FW.fonts.badge or FW.fonts.hint, function()
            local px, py, rnd = 18 * sc, 6.5 * sc, 11 * sc
            local _, th = fw_measure("A")
            local ph = th + py * 2
            local tag_y = math.max(cy + 40 * sc, title_bottom + 7 * sc + ph / 2)
            page_y = math.max(cy + 84 * sc, tag_y + ph / 2 + 18 * sc)
            if sel_emote.group then
                fw_pill(cx, tag_y, `GROUP EMOTE  |  {#sel_emote.group + 1} PLAYERS`,
                    0.08, 0.56, 0.96, 0.92 * alpha_all, 1, 1, 1, alpha_all, px, py, rnd)
            elseif sel_emote.is_experimental then
                fw_pill(cx, tag_y, "EXPERIMENTAL PROP",
                    0.98, 0.44, 0.12, 0.92 * alpha_all, 0.05, 0.05, 0.08, alpha_all, px, py, rnd)
            elseif sel_emote.walk then
                fw_pill(cx, tag_y, "TRAVERSAL EMOTE",
                    0.12, 0.80, 0.48, 0.92 * alpha_all, 0.04, 0.08, 0.06, alpha_all, px, py, rnd)
            elseif sel_emote.is_new then
                fw_pill(cx, tag_y, "NEW EMOTE",
                    1.0, 0.84, 0.12, 0.94 * alpha_all, 0.05, 0.06, 0.10, alpha_all, px, py, rnd)
            elseif sel_emote.loop then
                fw_pill(cx, tag_y, "LOOPING",
                    1.0, 1.0, 1.0, 0.16 * alpha_all, 0.92, 0.95, 1.0, 0.92 * alpha_all, px * 0.92, py * 0.9, rnd, 0.18 * alpha_all)
            end
        end)
    end
    fw_with_font(FW.fonts.sub or FW.fonts.hint, function()
        fw_text_centered(cx, page_y, `{u.page} / {n_pages}`, 0.78, 0.84, 0.96, 0.90 * alpha_all)
    end)

    local sync_txt = if sync_on() then "NPC SYNC: ON" else "NPC SYNC"
    local bar_y = cy + base_size * 0.545
    local pad_lr = if st.pad_page_mode == "BUMPERS" then "LB/RB" else "LT/RT"
    local fw_pinned = pinned
    local fw_focused = focused
    fw_with_font(FW.fonts.hint or FW.fonts.sub, function()
        local l1, l2, l3 = "SELECT", "PAGE", "CANCEL"
        if fw_focused then
            l1, l2, l3 = "PICK", "NAVIGATE", "CLEAR"
        elseif fw_pinned then
            l1, l2, l3 = "SELECT", "PAGE", "CLOSE"
        end
        local line1 = `ARROWS / D-PAD  {l1}    |    ENTER / PAD A  PLAY    |    {pad_lr} / , .  {l2}    |    ESC / PAD B  {l3}    |    F  FAVOURITE    |    L / PAD Y  LOCKER`
        fw_pill(cx, bar_y, line1, 0.04, 0.06, 0.11, 0.76 * alpha_all, 0.90, 0.93, 0.99, alpha_all, 16 * sc, 6 * sc, 10 * sc, 0.15 * alpha_all)
        local line2 = `{sync_txt} ({st.sync_key or "Y"} / TRIANGLE)    |    CONGA LINE (C / RS + D-PAD UP)    |    RESET (R / SQUARE)`
        fw_pill(cx, bar_y + 34 * sc, line2,
            0.04, 0.06, 0.11, 0.78 * alpha_all,
            0.98, 0.88, 0.54, alpha_all, 16 * sc, 5 * sc, 10 * sc, 0.12 * alpha_all)
    end)
end


return M
