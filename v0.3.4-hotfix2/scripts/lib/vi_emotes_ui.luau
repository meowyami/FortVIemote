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

local C_CORAL = { 1.0, 0.42, 0.36 }   -- GTA VI sun-bleached coral (primary accent)
local C_GOLD = { 1.0, 0.84, 0.42 }    -- palm gold (traversal / highlights)
local C_ORANGE = { 1.0, 0.52, 0.2 }   -- prop orange
local C_WHITE = { 1.0, 1.0, 1.0 }
local C_TEXT = { 0.88, 0.91, 0.98 }
local C_MUTED = { 0.62, 0.68, 0.80 }
local C_INK = { 0.04, 0.055, 0.10 }

-- GTA VI palette: sun-bleached coral, palm gold, ocean teal and sand on ink
local C_PALM = { 1.0, 0.84, 0.42 }
local C_TEAL = { 0.35, 0.92, 1.0 }
local C_SAND = { 0.96, 0.92, 0.84 }
local C_NIGHT = { 0.055, 0.07, 0.11 }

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

-- Actions queued by the render-thread callbacks (M.draw_menu / on_menu) and drained by the
-- main script tick through M.take(). Volume is coalesced to the latest value per tick.
local pending = {}
local pending_volume = nil
local menu_seen_vol = nil
local menu_vol_preview = nil

local function get_ui()
    return deps.get_ui()
end

local function get_settings()
    return deps.get_settings()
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
            by[q] = false
            return nil
        end
        by[q] = id
        fid = id
    end
    if fid == false then
        return nil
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

local function measure(s, fid)
    local ok, w, h = pcall(vise.ui.measure_text, s, fid)
    if ok and type(w) == "number" and type(h) == "number" then
        return w, h
    end
    return #s * 9.0, 16.0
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
    local list = deps.get_all()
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

local function all_emotes()
    if deps and deps.get_all then
        return deps.get_all() or {}
    end
    return {}
end

local function fav_list()
    local out = {}
    for _, e in ipairs(all_emotes()) do
        if is_fav(e) then
            out[#out + 1] = e
        end
    end
    return out
end

local function locker_source()
    if locker_mode == "fav" then
        return fav_list()
    end
    return all_emotes()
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
    query = ""
    focused = false
    pinned = false
    blink = 0.0
    rpages = {}
    results_n = 0
    locker_open = false
    locker_page = 1
    locker_slot = 1
    locker_mode = "page"
    local u = get_ui()
    local pages_ = deps.get_pages()
    local pc = if pages_ then #pages_ else 0
    if type(u.page) ~= "number" or u.page < 1 or u.page > math.max(1, pc) then
        u.page = 1
    end
end

function M.closed()
    if #query > 0 then
        local u = get_ui()
        u.page = 1
        u.slot = nil
    end
    query = ""
    focused = false
    pinned = false
    rpages = {}
    results_n = 0
    locker_open = false
end

function M.tick(step)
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
    local pages_ = deps.get_pages()
    local pg = if pages_ then pages_[n] else nil
    return if pg then pg.emotes else nil
end

function M.page_count(): number
    if not deps then
        return 0
    end
    if #query > 0 then
        return #rpages
    end
    local pages_ = deps.get_pages()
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

    -- Locker panel input (right side): while open, the left stick / MMB move its cursor,
    -- LMB plays the highlighted locker emote and F (pad X) favourites it.
    if locker_open then
        -- Locker panel: LMB plays the highlighted locker emote, F (pad X) favourites it.
        -- Everything else (paging, slot moves) falls through to the wheel's own controls.
        if pressed("LMB") then
            local e = locker_emote()
            if e then
                return "play", e
            end
        end
        if pressed("F") or pad_hit("X") then
            local e = locker_emote()
            if e then
                toggle_fav(e)
            end
            return
        end
    end

    if st.wheel_key ~= "MOUSE4" and pressed("MOUSE4") then
        queue({ kind = "page", delta = -1 })
    end
    if st.wheel_key ~= "MOUSE5" and pressed("MOUSE5") then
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

local function chip_right(xr, y, label, col, fnt, k)
    local tw, th = measure(label, fnt)
    local pw, ph = tw + 22 * k, th + 10 * k
    local x = xr - pw
    vise.ui.draw_rect(x, y, pw, ph, col[1], col[2], col[3], 0.14, ph * 0.5)
    vise.ui.draw_rect_outline(x, y, pw, ph, col[1], col[2], col[3], 0.72, ph * 0.5, 1.2 * k)
    vise.ui.draw_text(x + 11 * k, y + (ph - th) * 0.5, label, col[1], col[2], col[3], 0.98, fnt)
    return x - 8 * k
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

local function draw_hub_text(cx, cy, k, title_lines, title_col, meta_text, meta_col, page_text)
    local ft = font("title", 26 * k)
    local fm = font("label", 14 * k)
    local fp = font("small", 14 * k)
    local n = #title_lines
    local lh = select(2, measure("Ag", ft)) * 1.0
    local mh = select(2, measure("Ag", fm))
    local ph = select(2, measure("Ag", fp))
    local gap1, gap2 = 7 * k, 3 * k
    local total = n * lh + gap1 + mh + gap2 + ph
    local y = cy - total * 0.5
    for i = 1, n do
        local line = title_lines[i]
        local lw = measure(line, ft)
        vise.ui.draw_text(cx - lw * 0.5 + 1.5 * k, y + 1.5 * k, line, 0, 0, 0, 0.7, ft)
        vise.ui.draw_text(cx - lw * 0.5, y, line, title_col[1], title_col[2], title_col[3], 1, ft)
        y += lh
    end
    y += gap1
    if meta_text and meta_text ~= "" then
        local mw = measure(meta_text, fm)
        vise.ui.draw_text(cx - mw * 0.5 + 1.0 * k, y + 1.0 * k, meta_text, 0, 0, 0, 0.6, fm)
        vise.ui.draw_text(cx - mw * 0.5, y, meta_text, meta_col[1], meta_col[2], meta_col[3], 0.98, fm)
    end
    y += mh + gap2
    if page_text and page_text ~= "" then
        local pw = measure(page_text, fp)
        vise.ui.draw_text(cx - pw * 0.5, y, page_text, C_MUTED[1], C_MUTED[2], C_MUTED[3], 0.95, fp)
    end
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
-- Locker panel (Fortnite-locker style, right of the wheel)
-- Shows every emote in the mod in a 2-column grid with icon, label and the
-- same EXP / W / FAV badges the wheel uses. LMB plays, F (pad X) favourites.
-- ---------------------------------------------------------------------------

local function draw_locker(vw, vh, k)
    local panel_w = math.min(vw * 0.40, 760 * k)
    local panel_h = math.min(vh * 0.72, 860 * k)
    local px = vw - panel_w - 34 * k
    local py = (vh - panel_h) * 0.5
    local list, lpage = locker_list()
    local total = #locker_source()
    local pages_n = locker_pages_n()
    local cols, rows = 2, 4
    local gap = 12 * k
    local head_h = 92 * k
    local foot_h = 48 * k
    local cell_w = (panel_w - 44 * k - gap * (cols - 1)) / cols
    local cell_h = (panel_h - head_h - foot_h - 36 * k - gap * (rows - 1)) / rows

    -- panel body + GTA VI sun-band header
    vise.ui.draw_rect(px, py, panel_w, panel_h, 0.045, 0.05, 0.085, 0.94, 20 * k)
    vise.ui.draw_rect_outline(px, py, panel_w, panel_h, C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.55, 20 * k, 1.6 * k)
    vise.ui.draw_rect(px, py, panel_w, head_h, 0.14, 0.07, 0.09, 0.92, 20 * k)
    vise.ui.draw_rect(px, py + head_h - 10 * k, panel_w, 10 * k, 0.14, 0.07, 0.09, 0.0, 0)
    vise.ui.draw_rect(px + 20 * k, py + 18 * k, 5 * k, 30 * k, C_CORAL[1], C_CORAL[2], C_CORAL[3], 1.0, 2.5 * k)
    local f_title = font("title", 30 * k)
    vise.ui.draw_text(px + 36 * k, py + 16 * k, "LOCKER", 1, 1, 1, 0.98, f_title)
    local f_small = font("small", 14 * k)
    local f_chip = font("label", 12 * k)
    vise.ui.draw_text(px + 36 * k, py + 54 * k, `{total} EMOTES  /  PAGE {lpage} / {pages_n}`, 0.86, 0.80, 0.76, 0.92, f_small)

    -- page chips
    local chip = if locker_mode == "fav" then "FAVOURITES" else "ALL EMOTES"
    local cw, chh = measure(chip, f_chip)
    vise.ui.draw_rect(px + panel_w - 30 * k - (cw + 20 * k), py + 30 * k, cw + 20 * k, chh + 10 * k, 0.06, 0.06, 0.10, 0.95, (chh + 10 * k) * 0.5)
    vise.ui.draw_rect_outline(px + panel_w - 30 * k - (cw + 20 * k), py + 30 * k, cw + 20 * k, chh + 10 * k, C_PALM[1], C_PALM[2], C_PALM[3], 0.80, (chh + 10 * k) * 0.5, 1.0 * k)
    vise.ui.draw_text(px + panel_w - 30 * k - (cw + 10 * k), py + 30 * k + 5 * k, chip, C_PALM[1], C_PALM[2], C_PALM[3], 0.98, f_chip)

    -- grid
    local f_name = font("label", 14 * k)
    local f_badge = font("label", 10 * k)
    for i = 1, LOCKER_SLOTS do
        local emote = list[i]
        local col = (i - 1) % cols
        local row = math.floor((i - 1) / cols)
        local cx0 = px + 22 * k + col * (cell_w + gap)
        local cy0 = py + head_h + 14 * k + row * (cell_h + gap)
        local sel = locker_slot == i and emote ~= nil
        vise.ui.draw_rect(cx0, cy0, cell_w, cell_h, 0.06, 0.07, 0.115, 0.92, 12 * k)
        if sel then
            vise.ui.draw_rect_outline(cx0, cy0, cell_w, cell_h, C_PALM[1], C_PALM[2], C_PALM[3], 0.95, 12 * k, 2.2 * k)
        else
            vise.ui.draw_rect_outline(cx0, cy0, cell_w, cell_h, 1, 1, 1, 0.09, 12 * k, 1.0 * k)
        end
        if emote then
            local isz = math.min(cell_h - 44 * k, 64 * k)
            local ix = cx0 + (cell_w - isz) * 0.5
            local iy = cy0 + 8 * k
            local drawn = draw_emote_icon(emote, ix + isz * 0.5, iy + isz * 0.5, isz, 0.95)
            if not drawn then
                local ch = string.upper(string.sub(tostring(emote.label or "?"), 1, 1))
                local fi = font("title", isz * 0.55)
                local tw, th = measure(ch, fi)
                vise.ui.draw_text(cx0 + (cell_w - tw) * 0.5, iy + (isz - th) * 0.5, ch, 0.92, 0.96, 1.0, 0.95, fi)
            end
            local label = fit(string.upper(tostring(emote.label or "")), f_name, cell_w - 20 * k)
            local lw, lh = measure(label, f_name)
            vise.ui.draw_text(cx0 + (cell_w - lw) * 0.5, cy0 + cell_h - lh - 10 * k, label, 0.92, 0.94, 0.98, 0.96, f_name)
            if is_fav(emote) then
                local bw, bh = measure("FAV", f_badge)
                vise.ui.draw_rect(cx0 + 8 * k, cy0 + 8 * k, bw + 12 * k, bh + 6 * k, C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.95, (bh + 6 * k) * 0.5)
                vise.ui.draw_text(cx0 + 14 * k, cy0 + 11 * k, "FAV", 0.10, 0.03, 0.03, 1, f_badge)
            end
            local num = tostring(i)
            local nw, nh = measure(num, f_badge)
            vise.ui.draw_text(cx0 + cell_w - nw - 8 * k, cy0 + 8 * k, num, 0.70, 0.74, 0.84, 0.80, f_badge)
        end
    end

    -- footer hints
    local fy = py + panel_h - foot_h + 12 * k
    local f_hint = font("small", 14 * k)
    vise.ui.draw_text(px + 24 * k, fy, "LMB PLAY  /  F FAVOURITE  /  MOUSE4-5 PAGE  /  Y CLOSE LOCKER", 0.74, 0.78, 0.88, 0.92, f_hint)
end

-- ---------------------------------------------------------------------------
-- Wheel drawing
-- ---------------------------------------------------------------------------

function M.draw_wheel(vw, vh)
    if not deps then
        return
    end
    local u = get_ui()
    local st = get_settings()
    local pages_ = deps.get_pages() or {}
    local all = deps.get_all() or {}
    local k = math.min(vh / 1080.0, vw / 1500.0)
    local size = math.min(vw * 0.56, vh * 0.58)
    local cx, cy = vw * 0.30, vh * 0.50
    local x0, y0 = cx - size * 0.5, cy - size * 0.5
    local searching = #query > 0
    local list = M.page(u.page)
    local count = if list then #list else 0
    local pages_n = #pages_
    local rcount = M.page_count()
    local on_pages = if #all > 0 then #all else pages_n

    -- GTA VI night backdrop: ink wash, coral horizon and a palm-gold halo behind the wheel
    vise.ui.draw_rect(0, 0, vw, vh, 0.03, 0.035, 0.06, 0.74)
    vise.ui.draw_rect(0, vh * 0.58, vw, vh * 0.42, 0.16, 0.08, 0.10, 0.30)
    vise.ui.draw_rect(0, vh * 0.78, vw, vh * 0.22, 0.26, 0.11, 0.10, 0.26)
    local gs = size * 1.56
    vise.ui.draw_image(UI_DIR .. "glow.png", cx - gs * 0.5, cy - gs * 0.5, gs, gs, C_PALM[1], C_PALM[2], C_PALM[3], 0.30)
    -- extra halo behind the locker so the panel reads as a separate deck when it is open
    if locker_open then
        local ls = math.min(vw * 0.40, 760 * k) * 1.25
        vise.ui.draw_image(UI_DIR .. "glow.png", vw - ls * 0.86, vh * 0.5 - ls * 0.5, ls, ls, C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.14)
    end
    vise.ui.draw_rect(cx - size * 0.51, cy - size * 0.51, size * 1.02, size * 1.02, 0.045, 0.05, 0.085, 0.92, size * 0.51)
    local drew_base = vise.ui.draw_image(UI_DIR .. "wheel_base.png", x0, y0, size, size, 1, 1, 1, 0.96)
    if not drew_base then
        vise.ui.draw_rect(x0, y0, size, size, 0.05, 0.065, 0.12, 0.94, size * 0.5)
    end
    if u.slot and u.slot >= 1 and u.slot <= SLOTS then
        vise.ui.draw_image(UI_DIR .. `wheel_sel_{u.slot}.png`, x0, y0, size, size, 1, 1, 1, 0.92)
    end

    -- ------------------------------------------------------------- wedges
    local ring = size * 0.336
    local tile = size * 0.118
    local f_tile = font("label", 19 * k)
    local f_slot = font("label", 12 * k)
    local f_badge = font("label", 11 * k)
    local max_lw = size * 0.205
    for i = 1, SLOTS do
        local emote = if list then list[i] else nil
        if emote then
            local ang = (i - 1) * TWO_PI / SLOTS
            local tx = cx + math.sin(ang) * ring
            local ty = cy - math.cos(ang) * ring
            local sel = u.slot == i
            local ts = if sel then tile * 1.10 else tile
            local hs = ts * 0.5

            if sel then
                local gl = ts * 2.3
                vise.ui.draw_image(UI_DIR .. "glow.png", tx - gl * 0.5, ty - gl * 0.5, gl, gl, C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.38)
            end
            vise.ui.draw_rect(tx - hs, ty - hs, ts, ts, 0.055, 0.07, 0.125, 0.90, ts * 0.26)
            if sel then
                vise.ui.draw_rect_outline(tx - hs, ty - hs, ts, ts, C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.95, ts * 0.26, 2.2 * k)
            else
                vise.ui.draw_rect_outline(tx - hs, ty - hs, ts, ts, 1, 1, 1, 0.10, ts * 0.26, 1.0 * k)
            end

            local icon_s = ts * 0.74
            local alpha = if sel then 1.0 else 0.84
            local drawn = draw_emote_icon(emote, tx, ty, icon_s, alpha)
            if not drawn then
                local ch = string.upper(string.sub(tostring(emote.label or "?"), 1, 1))
                local fi = font("title", ts * 0.44)
                local tw, th = measure(ch, fi)
                vise.ui.draw_text(tx - tw * 0.5, ty - th * 0.5, ch, 0.92, 0.96, 1.0, alpha, fi)
            end

            -- slot number pill, top-left corner of the tile
            local sn = tostring(i)
            local sw, sh = measure(sn, f_slot)
            local pw, ph = sw + 12 * k, sh + 5 * k
            local px, py = tx - hs - 4 * k, ty - hs - 4 * k
            vise.ui.draw_rect(px, py, pw, ph, 0.02, 0.028, 0.055, 0.96, ph * 0.5)
            vise.ui.draw_rect_outline(px, py, pw, ph, C_CORAL[1], C_CORAL[2], C_CORAL[3], if sel then 0.9 else 0.35, ph * 0.5, 1.2 * k)
            vise.ui.draw_text(px + 6 * k, py + (ph - sh) * 0.5, sn, 0.92, 0.96, 1.0, 1, f_slot)

            -- badges above the tile, right-aligned: EXP (orange), W (gold), FAV (coral)
            local badges = {}
            if is_fav(emote) then
                badges[#badges + 1] = { "FAV", C_CORAL, { 0.10, 0.03, 0.03 } }
            end
            if emote.fx then
                badges[#badges + 1] = { "FX", C_TEAL, { 0.02, 0.06, 0.08 } }
            end
            if emote.is_experimental then
                badges[#badges + 1] = { "EXP", C_ORANGE, { 0.07, 0.04, 0.02 } }
            end
            if emote.walk then
                badges[#badges + 1] = { "W", C_GOLD, { 0.08, 0.06, 0.02 } }
            end
            if #badges > 0 then
                local bx = tx + hs
                local first_h = 0
                for _, b in ipairs(badges) do
                    local bw, bh = measure(b[1], f_badge)
                    local bw2, bh2 = bw + 10 * k, bh + 4 * k
                    if first_h == 0 then
                        first_h = bh2
                    end
                    bx -= bw2
                    local by = ty - hs - first_h - 4 * k
                    vise.ui.draw_rect(bx, by, bw2, bh2, b[2][1], b[2][2], b[2][3], 0.96, bh2 * 0.5)
                    vise.ui.draw_text(bx + 5 * k, by + (bh2 - bh) * 0.5, b[1], b[3][1], b[3][2], b[3][3], 1, f_badge)
                    bx -= 4 * k
                end
            end

            -- label under the tile
            local label = string.upper(tostring(emote.label or ""))
            local shown = fit(label, f_tile, max_lw)
            local lw, lh = measure(shown, f_tile)
            local lx = tx - lw * 0.5
            local ly = ty + hs + 6 * k
            vise.ui.draw_text(lx + 1.5 * k, ly + 1.5 * k, shown, 0, 0, 0, 0.7, f_tile)
            if sel then
                vise.ui.draw_text(lx, ly, shown, 0.72, 0.97, 1.0, 1, f_tile)
                vise.ui.draw_rect(tx - lw * 0.16, ly + lh + 2 * k, lw * 0.32, 2 * k, C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.9, k)
            else
                vise.ui.draw_text(lx, ly, shown, 0.86, 0.90, 0.98, 0.90, f_tile)
            end
        end
    end

    -- ------------------------------------------------------------- hub
    local hr = size * 0.170
    vise.ui.draw_rect(cx - hr, cy - hr, hr * 2, hr * 2, 0.018, 0.025, 0.05, 0.55, hr)
    vise.ui.draw_rect_outline(cx - hr, cy - hr, hr * 2, hr * 2, C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.22, hr, 1.5 * k)
    local hub_w = hr * 1.72
    local sel_emote = if list and u.slot then list[u.slot] else nil

    if searching and results_n == 0 then
        draw_hub_text(cx, cy, k, { "NO MATCHES" }, { 1.0, 0.62, 0.45 }, "NOTHING FOUND", { 1.0, 0.62, 0.45 }, "BACKSPACE = EDIT")
    elseif sel_emote then
        local ft = font("title", 26 * k)
        local lines = wrap(string.upper(tostring(sel_emote.label or "")), ft, hub_w, 3)
        local meta_text, meta_col = meta_for(sel_emote)
        local page_text
        if searching then
            local abs_i = (u.page - 1) * SLOTS + u.slot
            page_text = `{abs_i} / {results_n} RESULTS`
        else
            page_text = `PAGE {u.page} / {pages_n}`
        end
        draw_hub_text(cx, cy, k, lines, C_WHITE, meta_text, meta_col, page_text)
    elseif searching then
        local suffix = if results_n == 1 then "" else "S"
        draw_hub_text(cx, cy, k, { `{results_n} RESULT{suffix}` }, C_WHITE, "SEARCH RESULTS", C_CORAL, `PAGE {u.page} / {rcount}  -  PICK A SLOT`)
    else
        local pg = pages_[u.page]
        local title = if pg and pg.title then string.upper(tostring(pg.title)) else "VI EMOTES"
        draw_hub_text(cx, cy, k, { fit(title, font("title", 26 * k), hub_w) }, C_WHITE, "PICK A SLOT", C_MUTED, `PAGE {u.page} / {pages_n}`)
    end

    -- ------------------------------------------------------------- top bar
    local pad = 44 * k
    vise.ui.draw_rect(pad, 28 * k, 4 * k, 38 * k, C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.95, 2 * k)
    local f_brand = font("title", 31 * k)
    vise.ui.draw_text(pad + 15 * k + 1.5 * k, 23 * k + 1.5 * k, "VI EMOTES", 0, 0, 0, 0.6, f_brand)
    vise.ui.draw_text(pad + 15 * k, 23 * k, "VI EMOTES", 1, 1, 1, 0.98, f_brand)
    local f_sub = font("small", 15 * k)
    local fav_n = #fav_list()
    local subtitle = `{on_pages} EMOTES  /  {pages_n} PAGES  /  {fav_n} FAVOURITES`
    vise.ui.draw_text(pad + 15 * k, 63 * k, subtitle, 0.65, 0.72, 0.86, 0.92, f_sub)

    local f_chip = font("label", 13 * k)
    local xr = vw - pad
    local page_chip = if searching then `SEARCH  {u.page}/{rcount}` else `PAGE  {u.page}/{pages_n}`
    xr = chip_right(xr, 32 * k, page_chip, C_WHITE, f_chip, k)
    if pinned then
        xr = chip_right(xr, 32 * k, "PINNED", C_GOLD, f_chip, k)
    end
    if deps.get_sync() then
        xr = chip_right(xr, 32 * k, "SYNC ON", C_CORAL, f_chip, k)
    end
    xr = chip_right(xr, 32 * k, if locker_open then "LOCKER ON" else "LOCKER  Y", C_PALM, f_chip, k)

    -- ------------------------------------------------------------- search bar
    local sw = math.min(vw * (if locker_open then 0.40 else 0.46), 760 * k)
    local sh = 52 * k
    local sy = 104 * k
    local sx = cx - sw * 0.5
    vise.ui.draw_rect(sx, sy, sw, sh, 0.04, 0.055, 0.105, 0.90, sh * 0.5)
    local border_col = if focused then C_CORAL elseif searching then { 0.55, 0.8, 1.0 } else C_WHITE
    local border_a = if focused then 0.95 elseif searching then 0.55 else 0.16
    local border_th = if focused then 2.2 * k else 1.2 * k
    vise.ui.draw_rect_outline(sx, sy, sw, sh, border_col[1], border_col[2], border_col[3], border_a, sh * 0.5, border_th)

    -- magnifier icon
    local mgx, mgy = sx + 30 * k, sy + sh * 0.5 - 1.0 * k
    vise.ui.draw_rect_outline(mgx - 8 * k, mgy - 8 * k, 16 * k, 16 * k, C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.85, 8 * k, 2.1 * k)
    vise.ui.draw_line(mgx + 6 * k, mgy + 6 * k, mgx + 13 * k, mgy + 13 * k, C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.85, 2.4 * k)

    local tx = sx + 54 * k
    local max_tw = sw - 54 * k - 150 * k
    local f_query = font("label", 22 * k)
    local f_ph = font("small", 18 * k)
    local mid_y = sy + sh * 0.5
    local caret_on = blink < 0.55
    if query == "" then
        if focused and caret_on then
            local chh = sh * 0.42
            vise.ui.draw_rect(tx, mid_y - chh * 0.5, 2.2 * k, chh, C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.95, k)
        end
        local ph_text = if focused then "TYPE TO SEARCH EMOTES..." else "SEARCH EMOTES...  (PRESS A-Z OR /)"
        local _, phh = measure(ph_text, f_ph)
        local phx = tx + (if focused then 10 * k else 0)
        vise.ui.draw_text(phx, mid_y - phh * 0.5, ph_text, 0.62, 0.68, 0.82, 0.62, f_ph)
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
        vise.ui.draw_text(tx, mid_y - qh * 0.5, shown, 0.97, 0.98, 1.0, 1, f_query)
        if focused and caret_on then
            local chh = sh * 0.46
            vise.ui.draw_rect(tx + qw + 3 * k, mid_y - chh * 0.5, 2.2 * k, chh, C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.95, k)
        end
    end
    local f_res = font("small", 15 * k)
    local rt = nil
    local rc = C_CORAL
    local ra = 0.95
    if searching then
        local suffix = if results_n == 1 then "" else "S"
        rt = `{results_n} RESULT{suffix}`
    elseif not focused then
        rt = `{on_pages} EMOTES`
        rc = C_MUTED
        ra = 0.55
    end
    if rt then
        local rw, rh = measure(rt, f_res)
        vise.ui.draw_text(sx + sw - 24 * k - rw, mid_y - rh * 0.5, rt, rc[1], rc[2], rc[3], ra, f_res)
    end

    -- emote volume meter under the search bar (settings.music_volume, 25%..200%)
    local vol = if st and type(st.music_volume) == "number" then math.clamp(st.music_volume, 0.25, 2.0) else 1.0
    local mv_w = math.min(300 * k, sw)
    local mv_h = 24 * k
    local mv_x = cx - mv_w * 0.5
    local mv_y = sy + sh + 10 * k
    vise.ui.draw_rect(mv_x, mv_y, mv_w, mv_h, 0.03, 0.045, 0.085, 0.90, mv_h * 0.5)
    local fill_w = math.max(0, (mv_w - 4 * k) * math.clamp((vol - 0.25) / 1.75, 0, 1))
    if fill_w > 0 then
        vise.ui.draw_rect(mv_x + 2 * k, mv_y + 2 * k, fill_w, mv_h - 4 * k,
            C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.26, (mv_h - 4 * k) * 0.5)
    end
    vise.ui.draw_rect_outline(mv_x, mv_y, mv_w, mv_h, C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.36, mv_h * 0.5, 1.0 * k)
    local f_vol = font("label", 12 * k)
    local vt = `EMOTE VOL  {math.floor(vol * 100 + 0.5)}%`
    local vtw, vth = measure(vt, f_vol)
    vise.ui.draw_text(cx - vtw * 0.5, mv_y + (mv_h - vth) * 0.5, vt, 0.92, 0.96, 1.0, 0.96, f_vol)

    -- ------------------------------------------------------------- hint rows
    local f_key = font("label", 13 * k)
    local f_hint = font("small", 15 * k)
    local gap_in, gap_out = 7 * k, 20 * k
    local function draw_row(groups, yc)
        local widths = {}
        local total_w = 0
        for gi, g in ipairs(groups) do
            local kw, kh = measure(g[1], f_key)
            local lw, lh = measure(g[2], f_hint)
            local kp_w, kp_h = kw + 16 * k, kh + 8 * k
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
            vise.ui.draw_rect(x, y + 2 * k, wd[1], kp_h, 0.02, 0.03, 0.06, 0.95, 6 * k)
            vise.ui.draw_rect(x, y, wd[1], kp_h, 0.14, 0.17, 0.25, 0.96, 6 * k)
            vise.ui.draw_rect_outline(x, y, wd[1], kp_h, 0.48, 0.55, 0.72, 0.55, 6 * k, 1.0 * k)
            vise.ui.draw_text(x + 8 * k, y + (kp_h - wd[5]) * 0.5, g[1], kcol[1], kcol[2], kcol[3], 0.98, f_key)
            vise.ui.draw_text(x + wd[1] + gap_in, yc - wd[4] * 0.5, g[2], 0.80, 0.85, 0.95, 0.92, f_hint)
            x += wd[1] + gap_in + wd[3] + gap_out
        end
    end

    local pad_lr = if st.pad_page_mode == "BUMPERS" then "LB/RB" else "LT/RT"
    local sync_key = string.upper(tostring(st.sync_key or "Y"))
    local row1
    if focused then
        row1 = {
            { "A-Z 0-9", "TYPE", C_CORAL },
            { "UP/DOWN", "PICK RESULT" },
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
            { pad_lr, "PAGE RESULTS" },
            { "STICK", "SELECT" },
        }
    else
        row2 = {
            { "STICK", "SELECT" },
            { pad_lr, "PAGE" },
            { "PAD A", if pinned then "PLAY" else "PLAY (PINNED)", C_GOLD },
            { "PAD B", "CANCEL" },
            { sync_key, "SYNC" },
            { "PAD X", "RESET" },
        }
    end
    local row3
    if focused then
        row3 = {
            { "RMB", "CLOSE" },
            { "MOUSE4/5", "PAGE RESULTS" },
            { "TAB", "FINISH TYPING" },
        }
    else
        row3 = {
            { "LMB", "PLAY", C_GOLD },
            { "RMB", "BACK SLOT" },
            { "F", "FAVOURITE", C_CORAL },
            { "Y", "LOCKER", C_PALM },
            { "MMB", "NEXT SLOT" },
            { "MOUSE4/5", "PAGE" },
            { "WHEEL", "PAGE" },
            { "SHIFT+WHEEL", "SLOT" },
            { "ALT+WHEEL", "VOLUME" },
        }
    end
    draw_row(row1, vh - 82 * k)
    draw_row(row2, vh - 52 * k)
    draw_row(row3, vh - 22 * k)

    if locker_open then
        draw_locker(vw, vh, k)
    end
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
    if u.wheel_open then
        return
    end
    local k = math.min(vh / 1080.0, vw / 1500.0)

    if u.toast_t > 0 and type(u.toast) == "string" and u.toast ~= "" then
        local a = math.clamp(u.toast_t / 0.35, 0.0, 1.0)
        local ft = font("label", 22 * k)
        local tw, th = measure(u.toast, ft)
        local pw, ph = tw + 52 * k, th + 20 * k
        local px = vw * 0.5 - pw * 0.5
        local cy = vh * 0.855
        local py = cy - ph * 0.5
        vise.ui.draw_rect(px + 2 * k, py + 3 * k, pw, ph, 0, 0, 0, 0.35 * a, ph * 0.5)
        vise.ui.draw_rect(px, py, pw, ph, 0.028, 0.04, 0.085, 0.88 * a, ph * 0.5)
        vise.ui.draw_rect_outline(px, py, pw, ph, C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.30 * a, ph * 0.5, 1.2 * k)
        vise.ui.draw_rect(px + 14 * k, py + 6 * k, 4 * k, ph - 12 * k, C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.95 * a, 2 * k)
        vise.ui.draw_text(px + 30 * k, py + (ph - th) * 0.5, u.toast, 0.97, 0.98, 1.0, a, ft)
    end

    if not st.show_hud then
        return
    end

    local f_title = font("title", 22 * k)
    local f_small = font("small", 14 * k)
    local f_chip = font("label", 12 * k)
    local x = 40 * k
    local next_bottom = vh - 44 * k

    local function card(y_bottom, accent, title_text, chips, sub_text)
        local tw, th = measure(title_text, f_title)
        local chip_sz = {}
        local chips_w = 0
        for ci, c in ipairs(chips) do
            local cw, chh = measure(c[1], f_chip)
            chip_sz[ci] = { cw + 16 * k, chh + 6 * k, cw, chh }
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
        local cw_total = inner_w + 44 * k
        local ch_total = th + 20 * k
        if sub_text and sub_text ~= "" then
            ch_total += sub_h + 5 * k
        end
        local yy = y_bottom - ch_total
        vise.ui.draw_rect(x, yy, cw_total, ch_total, 0.025, 0.035, 0.08, 0.86, 10 * k)
        vise.ui.draw_rect_outline(x, yy, cw_total, ch_total, 1, 1, 1, 0.08, 10 * k, 1.0 * k)
        vise.ui.draw_rect(x, yy + 8 * k, 4 * k, ch_total - 16 * k, accent[1], accent[2], accent[3], 0.98, 2 * k)
        vise.ui.draw_text(x + 20 * k, yy + 10 * k, title_text, 0.97, 0.98, 1.0, 1, f_title)
        local cxp = x + 20 * k + tw + 14 * k
        local cy_card = yy + 10 * k
        for ci, c in ipairs(chips) do
            local sz = chip_sz[ci]
            local cyy = cy_card + (th - sz[2]) * 0.5
            local cc = c[2]
            vise.ui.draw_rect(cxp, cyy, sz[1], sz[2], cc[1], cc[2], cc[3], 0.18, sz[2] * 0.5)
            vise.ui.draw_rect_outline(cxp, cyy, sz[1], sz[2], cc[1], cc[2], cc[3], 0.75, sz[2] * 0.5, 1.0 * k)
            vise.ui.draw_text(cxp + 8 * k, cyy + (sz[2] - sz[4]) * 0.5, c[1], cc[1], cc[2], cc[3], 0.98, f_chip)
            cxp += sz[1] + 6 * k
        end
        if sub_text and sub_text ~= "" then
            vise.ui.draw_text(x + 20 * k, cy_card + th + 5 * k, sub_text, 0.72, 0.78, 0.9, 0.92, f_small)
        end
        return yy - 8 * k
    end

    if type(u.sync_count) == "number" and u.sync_count > 0 then
        local hint = if deps.get_sync() then `  ({st.sync_key} to stop)` else ""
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
    local sync_on = deps.get_sync() == true
    local sync_key = string.upper(tostring(st.sync_key or "Y"))

    pcall(ui_.push_color, "title_bg", 0.05, 0.08, 0.16, 0.96)
    pcall(ui_.push_color, "border", C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.55)
    pcall(ui_.push_color, "button", 0.10, 0.15, 0.26, 0.95)
    pcall(ui_.push_color, "button_hover", 0.16, 0.28, 0.42, 0.98)
    pcall(ui_.push_color, "text", 0.92, 0.95, 1.0, 1.0)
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
        local pages_ = deps.get_pages()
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
        ui_.text(if sync_on then "NPC sync: ON" else "NPC sync: OFF")
        ui_.text("In the wheel: LMB play/select | RMB close | MMB next slot")
        ui_.text("MOUSE4/5 page | Wheel page | Shift+Wheel slot | Alt+Wheel volume")
        ui_.text("Keyboard in wheel: arrows select, MINUS/EQUALS volume +/-5%")
    end, { x = 42, y = 42, w = 440, h = 570, bg = { 0.035, 0.045, 0.085, 0.94 } })
    pcall(ui_.pop_color, 5)
end

return M
