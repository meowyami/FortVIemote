-- VI Emotes UI: redesigned emote wheel, instant search over every emote, HUD toast and
-- optional status cards. Owned by vi_emotes.luau: the main script attaches its state tables
-- through M.attach(), feeds keyboard input through M.input() and calls draw_wheel / draw_hud
-- from its HUD callback.
--
-- Search: tap ALT in the wheel to start typing; ALT pins the wheel open and toggles
-- the search focus; UP / DOWN pick a result; ENTER plays it; ESC clears the query or closes
-- the wheel. Matching is diacritic- and apostrophe-folded with multi-term AND.
--
-- Audio & mouse: the VISE menu window drawn by M.draw_menu (vise.ui.on_menu) has a real
-- mouse-draggable emote volume slider (0..2.0, settings.music_volume; never game volume),
-- clickable page / emote / sync / reset / wheel buttons. Render callbacks only queue actions;
-- the main script tick drains M.take() and mutates settings / natives there. In the wheel,
-- the mouse moves a cursor of our own (deltas from the pose plugin, M.mouse): point at a slot, a tab
-- or a key cap and click. RMB = favourite / back, MMB next slot, MOUSE4/5 page; the mouse wheel changes the page (Shift+wheel
-- cycles slots, ALT held + wheel changes the emote volume).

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
-- Category filter of the wheel (TAB / L-stick click): cat.pages holds the filtered pages, nil = every emote
local cat = { i = 1, pages = nil, n = 0 }
local results_n = 0

local corpus = nil
local corpus_ref = nil
local corpus_n = -1
local favs = {}        -- emote id -> true (persisted through M.take())
local LOCK = require("vi_emotes_locker") -- the locker (0.3.8): own file, full screen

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
        pending_volume = math.floor(math.clamp(value, 0.0, 2.0) * 100 + 0.5) / 100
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

-- The search key is ALT (either one). When the wheel itself was rebound to an ALT key it is TAB.
-- The edge comes from the held state: ALT and LALT / RALT report the same key press.
local search_held = true
local alt_used = true -- ALT was held for the volume (or longer than a tap): letting go is not a search
local alt_t = 0.0
local function search_key_label()
    local st = get_settings()
    local wk = if st then string.upper(tostring(st.wheel_key or "")) else ""
    return if wk == "ALT" or wk == "LALT" or wk == "RALT" then "TAB" else "ALT"
end
local function volume_key() -- held + mouse wheel = volume; CTRL when the wheel itself is bound to ALT
    return if search_key_label() == "TAB" then "CTRL" else "ALT"
end
local function key_held(k)
    return down(k) or down("L" .. k) or down("R" .. k)
end
-- ALT does two jobs: a tap (press and release) is the search, held it turns the mouse wheel into the volume
local function search_pressed()
    local hit
    if search_key_label() == "TAB" then
        local now = down("TAB")
        hit = now and not search_held
        search_held = now
        return hit
    end
    local now = key_held("ALT")
    if now and not search_held then
        alt_used, alt_t = false, 0.0
    end
    hit = search_held and not now and not alt_used and alt_t < 0.6
    search_held = now
    return hit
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
    if fid == nil then
        -- the font is still loading: measure with the default font, nothing to cache yet
        local okn, wn, hn = pcall(vise.ui.measure_text, s)
        if okn and type(wn) == "number" and type(hn) == "number" then
            return wn, hn
        end
        return #s * 9.0, 16.0
    end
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

-- The search index. VISE stops a callback after 120,000 steps and folding every name costs more than
-- that, so M.index_step() builds it a few names per tick after the start. A search before it is done
-- finds what is indexed so far.
local corpus_at = 0
local function ensure_corpus()
    local list = if deps and deps.get_all then deps.get_all() else nil
    if type(list) ~= "table" then
        list = {}
    end
    if corpus == nil or corpus_ref ~= list or corpus_n ~= #list then
        corpus, corpus_ref, corpus_n, corpus_at = {}, list, #list, 0
    end
    return corpus
end

-- true when everything is indexed
function M.index_step(count: number): boolean
    local out = ensure_corpus()
    if corpus_at >= corpus_n then
        return true
    end
    for i = corpus_at + 1, math.min(corpus_at + count, corpus_n) do
        local e = corpus_ref[i]
        local label = tostring(e.label or "")
        local nl = fold(label)
        local words = {}
        for wd in string.gmatch(nl, "%S+") do
            words[#words + 1] = wd
        end
        out[i] = { e = e, nl = nl, ni = fold(tostring(e.id or "")), words = words, ll = #label, alpha = string.lower(label), idx = i }
        corpus_at = i
    end
    return corpus_at >= corpus_n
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
    if string.find(entry.ni, q, 1, true) or (q == "fx" and entry.e.fx) then
        return 280 + b
    end
    return nil
end

local function score_multi(entry, nq, terms)
    for _, t in ipairs(terms) do
        if not (string.find(entry.nl, t, 1, true) or string.find(entry.ni, t, 1, true) or (t == "fx" and entry.e.fx)) then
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

-- ---------------------------------------------------------------------------
-- Categories, recently played, random pick
-- ---------------------------------------------------------------------------

local emote_id, is_fav, all_emotes, fav_list, draw_emote_icon -- defined below

-- { label, test }: "RECENT" is built from settings.recent instead of a test
-- "MY WHEEL" is the active set of the locker, "MOST PLAYED" comes from settings.plays
cat.LIST = {
    { "ALL" },
    { "MY WHEEL" },
    { "ICON", function(e) return LOCK.rarity(e) == "ICON" end },
    { "FAVOURITES", function(e) return is_fav(e) end },
    { "RECENT" },
    { "MOST PLAYED" },
    { "ORIGINALS", function(e) return e.original == true end },
    { "EFFECTS", function(e) return e.fx == true end },
    { "GROUP", function(e) return e.group ~= nil end },
    { "WALKING", function(e) return e.walk == true end },
}

function cat.emotes(i)
    local def = cat.LIST[i]
    local all = all_emotes()
    if not def or i == 1 then
        return all
    end
    local out = {}
    if def[1] == "MY WHEEL" then
        return LOCK.set_emotes()
    elseif def[1] == "MOST PLAYED" then
        local st = get_settings()
        local best = {}
        for id, n in pairs(if st and type(st.plays) == "table" then st.plays else {}) do
            best[#best + 1] = { id = id, n = tonumber(n) or 0 }
        end
        table.sort(best, function(a, b)
            if a.n ~= b.n then return a.n > b.n end
            return a.id < b.id
        end)
        for i = 1, math.min(40, #best) do
            local e = LOCK.find(best[i].id)
            if e then out[#out + 1] = e end
        end
        return out
    end
    if def[1] == "RECENT" then
        local st = get_settings()
        local ids = if st and type(st.recent) == "table" then st.recent else {}
        if #ids == 0 then
            return out
        end
        local want = {}
        for n, id in ipairs(ids) do
            want[id] = n
        end
        local found = {}
        for _, e in ipairs(all) do
            local n = want[emote_id(e)]
            if n and not found[n] then
                found[n] = e
            end
        end
        for n = 1, #ids do
            if found[n] then
                out[#out + 1] = found[n]
            end
        end
        return out
    end
    for _, e in ipairs(all) do
        if def[2](e) then
            out[#out + 1] = e
        end
    end
    return out
end

local function paginate(list)
    local out = {}
    for i = 1, #list, SLOTS do
        out[#out + 1] = table.move(list, i, math.min(i + SLOTS - 1, #list), 1, {})
    end
    return out
end

-- rebuild the filtered pages; an empty category falls back to every emote
function cat.apply(i)
    cat.i, cat.pages, cat.n = i, nil, 0
    if i > 1 then
        local list = cat.emotes(i)
        if #list == 0 then
            cat.i = 1
            return
        end
        cat.pages, cat.n = paginate(list), #list
    end
end

-- ---------------------------------------------------------------------------
-- Mouse cursor. Everything clickable registers its box while it is drawn (HIT.add); the slots of the
-- wheel are found by angle. M.mouse() moves the cursor and M.input() handles the click.
-- ---------------------------------------------------------------------------
local HIT = { n = 0, list = {}, x = 0, y = 0, vw = 1920, vh = 1080, seen = false, idle = 0, block = 0, geo = nil, hover = nil, press = 0 }

function HIT.begin(vw, vh)
    HIT.n, HIT.vw, HIT.vh = 0, vw, vh
end
-- fn(button, fx): button "L" | "R", fx = 0..1 inside the box; a returned (action, emote) goes to the main script
function HIT.add(x, y, w, h, fn, id)
    HIT.n += 1
    local b = HIT.list[HIT.n]
    if not b then
        b = {}
        HIT.list[HIT.n] = b
    end
    b.x, b.y, b.w, b.h, b.fn, b.id = x, y, w, h, fn, id
    return HIT.seen and HIT.hover == id and id ~= nil
end
function HIT.at()
    for i = HIT.n, 1, -1 do -- what was drawn last lies on top
        local b = HIT.list[i]
        if b and HIT.x >= b.x and HIT.x <= b.x + b.w and HIT.y >= b.y and HIT.y <= b.y + b.h then
            return b
        end
    end
    return nil
end
function HIT.slot()
    local g = HIT.geo
    if not g then
        return nil, false
    end
    local dx, dy = HIT.x - g.cx, HIT.y - g.cy
    local d = math.sqrt(dx * dx + dy * dy)
    if d < g.r0 then
        return nil, true -- the hub: keep the picked emote
    elseif d > g.r1 then
        return nil, false
    end
    local a = math.atan2(dx, -dy)
    return math.floor((a / TWO_PI) * SLOTS + 0.5) % SLOTS + 1, true
end
function HIT.draw(k)
    if not HIT.seen then
        return
    end
    local s = 34 * k * (1 - 0.18 * HIT.press)
    vise.ui.draw_image(UI_DIR .. "cursor.png", HIT.x - s * 0.17, HIT.y - s * 0.10, s, s, 1, 1, 1, 1)
end

local settings_open = false -- the settings panel beside the wheel
local settings_row = 1

-- every emote that fits, best first
local function search_list(q)
    local nq = fold(q)
    if nq == "" then
        return {}
    end
    local terms = {}
    for t in string.gmatch(nq, "%S+") do
        terms[#terms + 1] = t
    end
    if #terms == 0 then
        return {}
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
    local out = table.create(#hits)
    for i, h in hits do
        out[i] = h.e
    end
    return out
end

local function rebuild()
    local list = search_list(query)
    rpages, results_n = {}, #list
    for i = 1, results_n do
        local p = math.floor((i - 1) / SLOTS) + 1
        rpages[p] = rpages[p] or {}
        table.insert(rpages[p], list[i])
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

function emote_id(emote)
    if type(emote) ~= "table" then
        return nil
    end
    local id = emote.id or emote.pose or emote.label
    if id == nil then
        return nil
    end
    return tostring(id)
end

local fav_cache, fav_cache_src = nil, nil
function is_fav(emote)
    local id = emote_id(emote)
    return id ~= nil and favs[id] == true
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
    fav_cache = nil
    sound("nav")
    if cat.LIST[cat.i][1] == "FAVOURITES" then
        cat.apply(cat.i)
        local u = get_ui()
        if u and #query == 0 then
            u.page = math.clamp(u.page, 1, math.max(1, M.page_count()))
            local pg = M.page(u.page)
            if u.slot and u.slot > (if pg then #pg else 0) then
                u.slot = nil
            end
        end
    end
    queue({ kind = "fav", id = id, on = favs[id] == true })
end

function all_emotes()
    if deps and deps.get_all then
        return deps.get_all() or {}
    end
    return {}
end

-- cached until a favourite is toggled or the emote list is rebuilt (drawn every frame)
function fav_list()
    local all = all_emotes()
    if fav_cache and fav_cache_src == all then
        return fav_cache
    end
    local out = {}
    for _, e in ipairs(all) do
        if is_fav(e) then
            out[#out + 1] = e
        end
    end
    fav_cache, fav_cache_src = out, all
    return out
end

-- ---------------------------------------------------------------------------
-- Public API
-- ---------------------------------------------------------------------------

function M.attach(d)
    deps = d
    cat.i, cat.pages, cat.n = 1, nil, 0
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
    LOCK.close()
    favs = {}
    fav_cache = nil
    local st = d and d.get_settings and d.get_settings()
    if type(st) == "table" and type(st.favourites) == "table" then
        for _, id in ipairs(st.favourites) do
            if type(id) == "string" and id ~= "" then
                favs[id] = true
            end
        end
    end
    LOCK.attach({
        all = all_emotes, settings = get_settings, is_fav = is_fav, toggle_fav = toggle_fav, queue = queue, sound = sound,
        search = search_list, font = font, measure = measure, fit = fit, wrap = wrap, hit = HIT.add, icon = draw_emote_icon,
        blink = function() return blink end, search_key = search_key_label, pin = function() pinned = true end,
        unpin = function() -- back in the wheel: letting go of the wheel key closes it again
            if down(tostring(get_settings().wheel_key or "B")) then pinned = false end
        end,
    })
    -- The F4 / Insert menu window: real mouse cursor, slider and clickable buttons.
    if type(vise) == "table" and type(vise.ui) == "table" and vise.ui.on_menu then
        pcall(vise.ui.on_menu, M.draw_menu)
    end
end

function M.load_fonts()
    fw_load_fonts()
end

-- true while the volume key is held; asked for each notch of the mouse wheel, so it also ends the "tap"
function M.volume_held(): boolean
    if not key_held(volume_key()) then
        return false
    end
    alt_used = true
    return true
end

-- mouse movement in counts, clicks from the plugin (the game never sees them while the wheel is open)
function M.mouse(dx: number, dy: number, lmb: boolean, rmb: boolean, step: number)
    HIT.block = math.max(0, HIT.block - step)
    HIT.press = math.max(0, HIT.press - step * 7)
    if lmb then HIT.lmb = true end
    if rmb then HIT.rmb = true end
    if dx == 0 and dy == 0 then
        return
    end
    if not HIT.seen then
        HIT.seen = true
        local g = HIT.geo
        HIT.x, HIT.y = if g then g.cx else HIT.vw / 2, if g then g.cy else HIT.vh / 2
    end
    local k = HIT.vh / 1080 * 1.1
    HIT.x = math.clamp(HIT.x + dx * k, 0, HIT.vw - 1)
    HIT.y = math.clamp(HIT.y + dy * k, 0, HIT.vh - 1)
    local u = get_ui()
    local b = HIT.at()
    HIT.hover = if b then b.id else nil
    if b or not u then
        if u and u.slot and b and not b.keep then
            -- over a button: letting go of the wheel key must not start an emote by accident
            u.slot = nil
        end
        return
    end
    local slot, inside = HIT.slot()
    local list = M.page(u.page)
    if slot and list and list[slot] then
        if u.slot ~= slot then
            u.slot = slot
            FW.seg_t = 0.0
            sound("nav")
        end
    elseif not inside or slot then
        u.slot = nil
    end
end

function M.mouse_seen(): boolean
    return HIT.seen
end
function M.over_locker(): boolean
    return LOCK.open
end

local function click(button)
    HIT.press = 1
    local u = get_ui()
    local b = HIT.at()
    if b then
        return b.fn(button, math.clamp((HIT.x - b.x) / math.max(1, b.w), 0, 1))
    end
    local slot, inside = HIT.slot()
    local list = M.page(u.page)
    if button == "R" then
        if slot and list and list[slot] then
            toggle_fav(list[slot])
        elseif settings_open then
            settings_open = false
            sound("nav")
        else
            return "close"
        end
        return nil
    end
    local e = if list and u.slot and inside then list[u.slot] else nil
    if e then
        return "play", e
    end
    return nil
end

function M.settings_is_open(): boolean
    return settings_open
end

local function settings_step(row, delta)
    local rows = if deps.get_options then deps.get_options() else {}
    if rows[row] then
        queue({ kind = "option", id = rows[row].id, delta = delta })
    end
end

local function toggle_settings()
    settings_open = not settings_open
    settings_row = 1
    if settings_open then
        LOCK.close()
        pinned = true
    end
    sound("nav")
end

function M.opened()
    HIT.seen, HIT.hover, HIT.lmb, HIT.rmb, HIT.press = false, nil, false, false, 0
    settings_open = false
    search_held, alt_used = true, true -- a key already held while the wheel opens does not count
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
    LOCK.close()
    local u = get_ui()
    if cat.i > 1 then
        cat.apply(cat.i) -- favourites / recently played may have changed since
        if cat.i == 1 and u then
            u.page = 1
        end
    end
    local pc = M.page_count()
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
    LOCK.close()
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
    LOCK.tick(tonumber(step) or 0.0)
    anim = (anim + (tonumber(step) or 0.0)) % 3600.0
    alt_t += tonumber(step) or 0.0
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
    return focused or (LOCK.open and LOCK.S.typing)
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
    if cat.pages then
        return cat.pages[n]
    end
    local pages_ = (if deps.get_pages then deps.get_pages() else nil) or {}
    local pg = pages_[n]
    return if pg then pg.emotes else nil
end

-- identity of the page list on screen (search results or the wheel pages)
function M.page_list()
    if #query > 0 then
        return rpages
    end
    if cat.pages then
        return cat.pages
    end
    return if deps and deps.get_pages then deps.get_pages() else nil
end

function M.page_count(): number
    if not deps then
        return 0
    end
    if #query > 0 then
        return #rpages
    end
    if cat.pages then
        return #cat.pages
    end
    local pages_ = if deps.get_pages then deps.get_pages() else nil
    return if pages_ then #pages_ else 0
end

-- step to the next category that has emotes
function M.set_category(i: number)
    cat.apply(i)
    local u = get_ui()
    if u then
        u.page = 1
        u.slot = nil
    end
    FW.on_page(1)
    sound("page")
end

function M.next_category(delta: number)
    local n = #cat.LIST
    local i = cat.i
    for _ = 1, n do
        i = (i - 1 + delta) % n + 1
        cat.apply(i)
        if cat.i == i then
            break
        end
    end
    local u = get_ui()
    if u then
        u.page = 1
        u.slot = nil
    end
    FW.on_page(delta)
    sound("page")
end

-- the active set changed: show it
function M.refresh_set(show: boolean?)
    if show or cat.LIST[cat.i][1] == "MY WHEEL" then
        M.set_category(2)
    end
end

function M.category(): (string, number)
    return cat.LIST[cat.i][1], cat.n
end

-- A random emote of the active category. `dj`: only looping dances one person can do on the spot.
-- `avoid`: the emote that plays now.
function M.random(dj: boolean?, avoid)
    local src = cat.emotes(cat.i)
    for pass = 1, 2 do
        local pool = {}
        for _, e in ipairs(src) do
            if e ~= avoid and e.kind == "rdr" and (not dj or (e.loop and e.loop_wav and not e.group and not e.walk)) then
                pool[#pool + 1] = e
            end
        end
        if #pool > 0 then
            return pool[math.random(1, #pool)]
        end
        if pass == 1 then
            src = all_emotes() -- nothing suitable in this category
        end
    end
    return nil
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
    return LOCK.open
end

function M.locker_typing(): boolean
    return LOCK.open and LOCK.S.typing
end

function M.locker_scroll(delta: number)
    if LOCK.open and type(delta) == "number" and delta ~= 0 then
        LOCK.turn_page(if delta < 0 then 1 else -1)
    end
end

function M.toggle_locker()
    settings_open, focused = false, false
    LOCK.toggle()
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
    local search_hit = search_pressed() -- read every tick, also while the locker returns early

    -- Mouse cursor: the click comes from the plugin, or from VISE when it still sees the button
    local l, r = HIT.lmb or pressed("LMB"), HIT.rmb or pressed("RMB")
    HIT.lmb, HIT.rmb = false, false
    if HIT.seen then
        if (l or r) and HIT.block <= 0 then
            HIT.block = 0.12 -- one press can arrive on both ways
            return click(if l then "L" else "R")
        end
        local b = if HIT.drag then HIT.at() else nil
        if b and b.id == "volume" and down("LMB") then
            b.fn("L", math.clamp((HIT.x - b.x) / math.max(1, b.w), 0, 1))
        end
    end

    if LOCK.open then
        if pad_hit("B") then
            LOCK.toggle(false)
            return nil
        end
        return LOCK.input(pressed, down, LETTERS, DIGITS, search_hit)
    end

    if settings_open and (search_hit or pressed("L")) then
        settings_open = false -- straight on to the search / the locker
    end
    if settings_open then
        local rows = if deps.get_options then deps.get_options() else {}
        if pressed("UP") then
            settings_row = (settings_row - 2) % #rows + 1
            sound("nav")
        elseif pressed("DOWN") then
            settings_row = settings_row % #rows + 1
            sound("nav")
        elseif pressed("LEFT") then
            settings_step(settings_row, -1)
        elseif pressed("RIGHT") or pressed("ENTER") then
            settings_step(settings_row, 1)
        elseif pressed("ESC") or pressed("O") then
            settings_open = false
            sound("nav")
        end
        return nil
    end

    if st.wheel_key ~= "MOUSE4" and pressed("MOUSE4") then
        FW.on_page(-1)
        queue({ kind = "page", delta = -1 })
    end
    if st.wheel_key ~= "MOUSE5" and pressed("MOUSE5") then
        FW.on_page(1)
        queue({ kind = "page", delta = 1 })
    end

    -- ALT toggles typing; it pins the wheel open so both hands are free for the keyboard
    if search_hit then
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
        if not HIT.seen and pressed("LMB") then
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
        if not HIT.seen and pressed("RMB") then
            local list = M.page(u.page)
            if list and #list > 0 then
                move_slot(-1)
                return nil
            end
            return "close"
        end
        if st.wheel_key ~= "MMB" and pressed("MMB") then
            move_slot(if shift then -1 else 1)
            return nil
        end
        if pressed("UP") or pressed("LEFT") then
            move_slot(-1)
            return nil
        elseif pressed("DOWN") or pressed("RIGHT") then
            move_slot(1)
            return nil
        elseif st.wheel_key ~= "MINUS" and pressed("MINUS") then
            queue({ kind = "speed", delta = -0.1 })
            return nil
        elseif st.wheel_key ~= "EQUALS" and pressed("EQUALS") then
            queue({ kind = "speed", delta = 0.1 })
            return nil
        end
        local function free(key) -- a key the player bound to something else keeps that job
            return st.wheel_key ~= key and st.sync_key ~= key and st.conga_key ~= key
        end
        if (free("TAB") and search_key_label() ~= "TAB" and pressed("TAB")) or (st.pad_button ~= "LS" and pad_hit("LS")) then
            M.next_category(if shift then -1 else 1)
            return nil
        end
        if free("R") and not shift and pressed("R") then
            local emote = M.random(false, if deps.get_current then deps.get_current() else nil)
            if emote then
                return "play", emote
            end
            return nil
        end
        if free("O") and pressed("O") then
            toggle_settings()
            return nil
        end
        if free("N") and pressed("N") then
            local emote = M.selected(u.page, u.slot)
            if emote then
                queue({ kind = "queue", emote = emote })
            end
            return nil
        end
        if free("V") and pressed("V") then
            queue({ kind = "option", id = "dance_cam", delta = if shift then -1 else 1 })
            return nil
        end
        if free("G") and #query == 0 and pressed("G") then
            queue({ kind = "loadout", n = LOCK.set_no() % 4 + 1 })
            M.show_set = true
            return nil
        end
        if free("P") and pressed("P") then
            queue({ kind = "dj" })
            return nil
        end
        if st.wheel_key ~= "F" and pressed("F") then
            local emote = M.selected(u.page, u.slot)
            if emote then
                toggle_fav(emote)
            end
            return nil
        end
        -- in the Fortnite wheel pad X is Reset and pad Y is NPC Sync, nothing else
        local fn_style = st.wheel_style ~= "CLASSIC"
        if not fn_style and st.pad_button ~= "X" and pad_hit("X") then
            local emote = M.selected(u.page, u.slot)
            if emote then
                toggle_fav(emote)
            end
            return nil
        end
        if not fn_style and st.pad_button ~= "Y" and pad_hit("Y") then
            M.toggle_locker()
            return nil
        end
        if st.wheel_key ~= "L" and pressed("L") then
            M.toggle_locker()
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
        -- Letters do nothing here: only the search key above opens the search box, so a stray key
        -- never pulls the player out of the navigation.
        return nil
    end

    -- focused: text editing and result selection (F types an "f" here; it favourites only
    -- while the search box is not focused)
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
local function icon_ready(path)
    return not (deps and deps.icon_ready) or deps.icon_ready(path)
end

-- The atlas sheets (2112 px each) are only used by the CLASSIC wheel: the Fortnite wheel draws
-- the per-emote icons, and its locker should not pull five big sheets into memory for 58 px tiles.
local function use_atlas()
    local st = get_settings()
    return st ~= nil and st.wheel_style == "CLASSIC"
end

function M.icon_path(emote)
    local region = if use_atlas() then atlas_region(tostring(emote.id or "")) else nil
    return if region then region[1] else emote.icon
end

function draw_emote_icon(emote, cx, cy, size, alpha)
    local region = if use_atlas() then atlas_region(tostring(emote.id or "")) else nil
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
        if not icon_ready(emote.icon) then
            return true -- decoded within the next frames: no placeholder flash
        end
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
    elseif emote.walk then
        word = "TRAVERSAL"
    else
        word = "EMOTE"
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

-- "SPEED 120%   AUTO DJ" while one of them is active, else nil
local function status_text()
    local sp = if deps.get_speed then deps.get_speed() else 1.0
    local out = nil
    if math.abs(sp - 1.0) > 0.001 then
        out = `SPEED {math.floor(sp * 100 + 0.5)}%`
    end
    if deps.get_dj and deps.get_dj() then
        out = if out then out .. "   |   AUTO DJ" else "AUTO DJ"
    end
    return out
end

-- Settings panel right of the wheel: click a row (left half = back, right half = on), or use the arrows
local function draw_settings(vw, vh, k)
    local rows = if deps.get_options then deps.get_options() else {}
    local w, rh = math.min(vw * 0.30, 470 * k), 46 * k
    local h = 78 * k + #rows * rh + 46 * k
    local x, y = vw - w - 40 * k, (vh - h) / 2
    HIT.add(x, y, w, h, function() return nil end, "set.bg")
    vise.ui.draw_rect(x, y, w, h, 0.03, 0.045, 0.085, 0.95, 16 * k)
    vise.ui.draw_rect_outline(x, y, w, h, 1, 1, 1, 0.14, 16 * k, 1.2 * k)
    vise.ui.draw_text(x + 24 * k, y + 20 * k, "SETTINGS", 1, 1, 1, 1, font("title", 28 * k))
    local fl, fv = font("label", 17 * k), font("label", 16 * k)
    for i, row in ipairs(rows) do
        local ry = y + 70 * k + (i - 1) * rh
        local hot = HIT.add(x + 12 * k, ry, w - 24 * k, rh - 5 * k, function(b, fx)
            settings_row = i
            settings_step(i, if b == "R" or (not row.toggle and fx < 0.5) then -1 else 1)
        end, "set." .. i)
        if hot then settings_row = i end
        local sel = settings_row == i
        vise.ui.draw_rect(x + 12 * k, ry, w - 24 * k, rh - 5 * k, 1, 1, 1, if sel then 0.13 else 0.04, 9 * k)
        local _, lh = measure("A", fl)
        vise.ui.draw_text(x + 26 * k, ry + (rh - 5 * k - lh) / 2, row.label, 0.92, 0.94, 0.99, if sel then 1 else 0.82, fl)
        if row.toggle then
            -- switch
            local sw, sh = 46 * k, 24 * k
            local sx, sy = x + w - 26 * k - sw, ry + (rh - 5 * k - sh) / 2
            FW.sw = FW.sw or {}
            local want = if row.on then 1 else 0
            local t = FW.sw[row.id] or want
            t += (want - t) * 0.3
            FW.sw[row.id] = t
            vise.ui.draw_rect(sx, sy, sw, sh, 0.28 + 0.03 * t, 0.31 + 0.55 * t, 0.38 + 0.12 * t, 1, sh / 2)
            vise.ui.draw_rect(sx + 3 * k + (sw - sh) * t, sy + 3 * k, sh - 6 * k, sh - 6 * k, 1, 1, 1, 1, sh / 2)
        else
            local txt = "<   " .. row.value .. "   >"
            local tw, th = measure(txt, fv)
            vise.ui.draw_text(x + w - 26 * k - tw, ry + (rh - 5 * k - th) / 2, txt, 0.45, 1.0, 0.68, 1, fv)
        end
    end
    vise.ui.draw_text(x + 24 * k, y + h - 32 * k, "CLICK OR ARROWS   /   O CLOSE", 0.55, 0.62, 0.76, 0.95, font("small", 13 * k))
end


function M.draw_wheel(vw, vh)
    if not deps then
        return
    end
    local u = get_ui()
    local st = get_settings()
    if not u or not st then
        return
    end
    HIT.begin(vw, vh)
    if LOCK.open and u.wheel_open then
        local okl, errl = pcall(LOCK.draw, vw, vh)
        if okl then
            HIT.draw(math.min(vh / 1080.0, vw / 1500.0))
            return
        end
        ulog("locker: " .. tostring(errl))
        LOCK.close()
        HIT.begin(vw, vh)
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
    HIT.geo = { cx = cx, cy = cy, r0 = size * 0.19, r1 = size * 0.52 }
    local searching = #query > 0
    local list = M.page(u.page)
    local pages_n = if cat.pages then #cat.pages else #pages_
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
    xr = chip_right(xr, 30 * k, "LOCKER  L", C_MUTED, f_chip, k, false)

    -- ------------------------------------------------------------ search bar
    local sw = math.min(vw * 0.44, 720 * k)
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
        local ph_text = if focused then "TYPE TO SEARCH" else "SEARCH EMOTES   " .. search_key_label()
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
        rt = if cat.pages then `{cat.LIST[cat.i][1]}  {cat.n}` else `{on_pages} EMOTES`
        rc = if cat.pages then C_GOLD else C_MUTED
        ra = if cat.pages then 0.95 else 0.6
    end
    if rt then
        local rw, rh = measure(rt, f_res)
        vise.ui.draw_text(sx + sw - 18 * k - rw, mid_y - rh * 0.5, rt, rc[1], rc[2], rc[3], ra, f_res)
    end

    -- emote volume: a hairline meter, 3 px tall, with the value inline instead of a label box
    local vol = if st and type(st.music_volume) == "number" then math.clamp(st.music_volume, 0.0, 2.0) else 1.0
    local mv_w = math.min(220 * k, sw * 0.42)
    local mv_h = 2.0 * k
    local mv_x = sx + 46 * k
    local mv_y = sy + sh + 9 * k
    vise.ui.draw_rect(mv_x, mv_y, mv_w, mv_h, C_WHITE[1], C_WHITE[2], C_WHITE[3], 0.10, mv_h * 0.5)
    local fill_w = math.max(0, mv_w * math.clamp(vol / 2.0, 0, 1))
    if fill_w > 0 then
        vise.ui.draw_rect(mv_x, mv_y, fill_w, mv_h, C_CORAL[1], C_CORAL[2], C_CORAL[3], 0.80, mv_h * 0.5)
    end
    local f_vol = font("label", 10 * k)
    local vt = `VOL {math.floor(vol * 100 + 0.5)}`
    local status = status_text()
    if status then
        vt = vt .. "   |   " .. status
    end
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
            { search_key_label(), "NAVIGATE" },
            { "ESC", if #query > 0 then "CLEAR" else "CLOSE" },
        }
    elseif pinned then
        row1 = {
            { search_key_label(), "SEARCH", C_CORAL },
            { "1-8", "SELECT" },
            { "ENTER", "PLAY", C_GOLD },
            { "ESC", "CLOSE" },
        }
    else
        row1 = {
            { search_key_label(), "SEARCH", C_CORAL },
            { "1-8", "SELECT" },
            { "UP/DOWN", "MOVE" },
            { ", .", "PAGE" },
            { "TAB", "CATEGORY", C_CORAL },
            { "R", "RANDOM", C_GOLD },
            { "- +", "SPEED" },
            { "P", "AUTO DJ" },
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
            { "L", "LOCKER", C_PALM },
            { "MMB", "NEXT" },
            { "MOUSE4/5", "PAGE" },
            { "WHEEL", "PAGE", C_GOLD },
            { volume_key() .. "+WHEEL", "VOLUME", C_GOLD },
            { "SHIFT+WHEEL", "SLOT" },
        }
    end
    draw_row(row1, vh - 52 * k, false)
    draw_row(row2, vh - 26 * k, true)

    if settings_open then
        draw_settings(vw, vh, k)
    end
    HIT.draw(k)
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
    local real_vol = if type(st.music_volume) == "number" then math.clamp(st.music_volume, 0.0, 2.0) else 1.0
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
        local nv = ui_.slider_float("Emote volume", shown, 0.0, 2.0)
        local nv_num = tonumber(nv)
        if nv_num and nv_num == nv_num and math.abs(nv_num - shown) > 0.0005 then
            local clamped = math.clamp(nv_num, 0.0, 2.0)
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
        ui_.text(string.format("Volume: %d%%   (0%% - 200%%, saved automatically)", math.floor(cur * 100 + 0.5)))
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
        local pg_title = if cat.pages then cat.LIST[cat.i][1] elseif pg and pg.title then tostring(pg.title) else ""
        ui_.text(string.format("%s  -  Page %d / %d  -  %d emotes", pg_title, page, math.max(1, pages_n), count))
        local last_i = math.min(SLOTS, count)
        for i = 1, last_i do
            local emote = list[i]
            local label = string.format("%d. %s", i, clip_text(tostring(emote.label or "?"), 20))
            if emote.walk then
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
        local X_ = if deps.get_extra then deps.get_extra() else nil
        if ui_.button("Random emote") then
            local e = M.random(false, if deps.get_current then deps.get_current() else nil)
            if e then
                queue({ kind = "play", emote = e })
            end
        end
        ui_.same_line()
        if ui_.button(if deps.get_dj and deps.get_dj() then "Auto DJ: ON" else "Auto DJ: OFF") then
            queue({ kind = "dj" })
        end
        ui_.same_line()
        if X_ and ui_.button("FPS booster: " .. X_.boost_label()) then
            queue({ kind = "boost" })
        end
        if ui_.button("Category") then
            queue({ kind = "category" })
        end
        if ui_.button("NPC Sync (" .. sync_key .. ")") then
            queue({ kind = "sync" })
        end
        ui_.same_line()
        if ui_.button("Reset / Unstuck") then
            queue({ kind = "reset" })
        end
        ui_.text(if sync_is_on then "NPC sync: ON" else "NPC sync: OFF")
        ui_.text("In the wheel: LMB play/select | RMB close | MMB next slot")
        ui_.text("Wheel page | Alt (hold)+Wheel volume | Shift+Wheel slot | MOUSE4/5 page")
        ui_.text("Keyboard in wheel: arrows select | TAB category | R random")
        ui_.text("- / + emote speed | P Auto DJ | F favourite | L locker")
        ui_.text("N play next | V dance camera | G next wheel set | numpad 1-8 quick emotes")
    end, { x = 42, y = 42, w = 440, h = 650, bg = { 0.035, 0.045, 0.085, 0.94 } })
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
    cat_k = {},
    width_cache = {},
    width_n = 0,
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

local fw_font = nil -- the pushed Fortnite font (nil: default font or not ready, not cached)
local fw_sizes = {}
local fw_sizes_n = 0

local function fw_with_font(f, fn)
    local pushed = false
    local outer = fw_font
    if f then
        local ok, r = pcall(vise.ui.push_font, f)
        pushed = ok and r == true
    end
    if pushed then
        fw_font = f
    end
    local okf, err = pcall(fn)
    fw_font = outer
    if pushed then
        pcall(vise.ui.pop_font)
    end
    if not okf then
        -- a font or layout failure must never break the wheel frame
        ulog("fortnite wheel draw: " .. tostring(err))
    end
end

local function fw_measure(s)
    local by = if fw_font then fw_sizes[fw_font] else nil
    local hit = if by then by[s] else nil
    if hit then
        return hit[1], hit[2]
    end
    local ok, w, h = pcall(vise.ui.measure_text, s)
    if not (ok and type(w) == "number" and type(h) == "number") then
        return #s * 9.0, 16.0
    end
    if fw_font then
        if fw_sizes_n > 4096 then
            table.clear(fw_sizes)
            fw_sizes_n = 0
        end
        by = fw_sizes[fw_font]
        if not by then
            by = {}
            fw_sizes[fw_font] = by
        end
        by[s] = { w, h }
        fw_sizes_n += 1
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
    FW.vol_t = math.max(0.0, (FW.vol_t or 0.0) - dt)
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

-- measured once per text and font: the wheel's labels hardly change
local function fw_width(s)
    local c = FW.width_cache
    local id = fw_font or 0
    local f = c[id]
    if not f then
        f = {}
        c[id] = f
    end
    local w = f[s]
    if not w then
        if FW.width_n > 600 then -- names of a long session
            FW.width_cache, FW.width_n = { [id] = {} }, 0
            f = FW.width_cache[id]
        end
        w = { fw_measure(s) }
        f[s] = w
        FW.width_n += 1
    end
    return w[1], w[2]
end

-- One centred row of key caps: { key, label, on } ; `on` lights the entry (NPC sync, Auto DJ, speed)
local function fw_key_row(cx, y, sc, alpha, items)
    local pad, gap, sep = 9 * sc, 8 * sc, 24 * sc
    local total = -sep
    for _, it in ipairs(items) do
        it.kw = math.max(fw_width(it[1]) + pad * 2, 26 * sc)
        it.lw = fw_width(it[2])
        total += it.kw + gap + it.lw + sep
    end
    local _, lh = fw_width("A")
    local kh = lh + 9 * sc
    local x = cx - total / 2
    vise.ui.draw_rect(x - 16 * sc, y - kh / 2 - 7 * sc, total + 32 * sc, kh + 14 * sc, 0.03, 0.045, 0.085, 0.72 * alpha, 12 * sc)
    for _, it in ipairs(items) do
        local on = it[3] == true
        if it[4] and HIT.add(x - 6 * sc, y - kh / 2 - 6 * sc, it.kw + gap + it.lw + 12 * sc, kh + 12 * sc, it[4], "key." .. it[1]) then
            vise.ui.draw_rect(x - 6 * sc, y - kh / 2 - 5 * sc, it.kw + gap + it.lw + 12 * sc, kh + 10 * sc, 1, 1, 1, 0.16 * alpha, 7 * sc)
        end
        -- cap: a darker foot under a light face reads as a key
        vise.ui.draw_rect(x, y - kh / 2 + 2 * sc, it.kw, kh, 0.0, 0.0, 0.0, 0.55 * alpha, 5 * sc)
        if on then
            vise.ui.draw_rect(x, y - kh / 2, it.kw, kh, 0.35, 0.92, 0.58, 0.95 * alpha, 5 * sc)
        else
            vise.ui.draw_rect(x, y - kh / 2, it.kw, kh, 0.90, 0.93, 0.98, 0.92 * alpha, 5 * sc)
        end
        vise.ui.draw_text(x + (it.kw - fw_width(it[1])) / 2, y - lh / 2, it[1], 0.05, 0.07, 0.12, alpha)
        x += it.kw + gap
        if on then
            vise.ui.draw_text(x, y - lh / 2, it[2], 0.45, 1.0, 0.68, alpha)
        else
            vise.ui.draw_text(x, y - lh / 2, it[2], 0.84, 0.88, 0.95, 0.92 * alpha)
        end
        x += it.lw + sep
    end
end

function M.draw_wheel_fn(vw, vh)
    local u = get_ui()
    local st = get_settings() or {}
    if not u or not deps then
        return
    end
    local pages_ = (if deps.get_pages then deps.get_pages() else nil) or {}
    -- the same list M.input / M.selected use: search results while there is a query
    local searching = #query > 0
    local n_pages = M.page_count()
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
    HIT.geo = { cx = cx, cy = cy, r0 = size * 0.245, r1 = size * 0.475 }
    local page = M.page(u.page)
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
                    elseif emote.walk then
                        gr, gg, gb = 0.28, 0.95, 0.62
                    else
                        local rr = LOCK.RARITY[LOCK.rarity(emote)]
                        gr, gg, gb = 0.35 + rr[2] * 0.65, 0.35 + rr[3] * 0.65, 0.35 + rr[4] * 0.65
                    end
                    local gs = icon_s * 1.42
                    vise.ui.draw_image(fn_dir .. "fn_glow.png", ix - gs / 2, iy - gs / 2, gs, gs, gr, gg, gb, 0.28 * ea * page_a)
                end
                local drawn = emote.icon ~= nil and (not icon_ready(emote.icon) or vise.ui.draw_image(emote.icon, ix - icon_s / 2, iy - icon_s / 2, icon_s, icon_s, 1, 1, 1, ia))
                if not drawn then
                    fw_with_font(FW.fonts.sub or FW.fonts.hint, function()
                        local lines = fw_wrap2(string.upper(emote.label), 150 * sc)
                        local _, lh = fw_measure("A")
                        for k, line in ipairs(lines) do
                            fw_text_centered(ix, iy + (k - (#lines + 1) / 2) * lh * 1.05, line, 1, 1, 1, ia)
                        end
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
            if emote and (is_fav(emote) or emote.fx) then
                -- small dots on the inner edge: favourite = coral, effect = teal
                local n = (if is_fav(emote) then 1 else 0) + (if emote.fx then 1 else 0)
                local r0, dx = 5 * sc, 14 * sc
                local x = cx + sa_dir * ring_r * 0.785 + slide_x - (n - 1) * dx / 2
                local y = cy - ca_dir * ring_r * 0.785
                local function dot(r, g, b)
                    vise.ui.draw_rect(x - r0, y - r0, r0 * 2, r0 * 2, r, g, b, 0.95 * page_a, r0)
                    x += dx
                end
                if is_fav(emote) then dot(0.98, 0.42, 0.42) end
                if emote.fx then dot(0.34, 0.88, 0.92) end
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
    local tab_title = if cat.LIST[cat.i][1] == "MY WHEEL" and cat.pages then `MY WHEEL  -  SET {LOCK.set_no()}`
        elseif cat.pages then `{cat.LIST[cat.i][1]}  ({cat.n})`
        elseif pages_[u.page] then (pages_[u.page].title or "EMOTES") else "EMOTES"
    if searching or focused then
        local caret = if focused and blink < 0.55 then "_" else " "
        tab_title = if searching then `SEARCH:  {string.upper(query)}{caret}` else "TYPE TO SEARCH" .. caret
    end
    fw_with_font(FW.fonts.tab or FW.fonts.sub or FW.fonts.hint, function()
        local tw, th = fw_measure(tab_title)
        local bw = math.max(210 * sc, tw + 74 * sc)
        local bh = th + 18 * sc
        vise.ui.draw_rect(cx - bw / 2, top_y - bh / 2, bw, bh, 0.05, 0.07, 0.12, 0.80 * alpha_all, bh * 0.5)
        vise.ui.draw_rect_outline(cx - bw / 2, top_y - bh / 2, bw, bh, 1, 1, 1, 0.22 * alpha_all, bh * 0.5, 1.2)
        fw_text_centered(cx + slide_x * 0.5, top_y, tab_title, 1, 1, 1, page_a)
        local lbtn = if st.pad_page_mode == "BUMPERS" then "L1" else "L2"
        local rbtn = if st.pad_page_mode == "BUMPERS" then "R1" else "R2"
        for _, side in ipairs({ -1, 1 }) do
            HIT.add(cx + side * (bw / 2 + 26 * sc) - 24 * sc, top_y - 20 * sc, 48 * sc, 40 * sc, function()
                queue({ kind = "page", delta = side })
            end, "page." .. side)
        end
        fw_with_font(FW.fonts.key or FW.fonts.hint, function()
            fw_pill(cx - bw / 2 - 26 * sc, top_y, lbtn, 0.06, 0.08, 0.14, 0.80 * alpha_all, 0.90, 0.93, 1.0, alpha_all, 8 * sc, 4 * sc, 6 * sc, 0.20 * alpha_all)
            fw_pill(cx + bw / 2 + 26 * sc, top_y, rbtn, 0.06, 0.08, 0.14, 0.80 * alpha_all, 0.90, 0.93, 1.0, alpha_all, 8 * sc, 4 * sc, 6 * sc, 0.20 * alpha_all)
        end)
    end)

    -- category tabs (TAB): the highlight slides to the active one
    if not searching and not focused then
        fw_with_font(FW.fonts.hint or FW.fonts.sub, function()
            local ty = top_y - 58 * sc
            local pad, gap = 15 * sc, 5 * sc
            local _, lh = fw_width("A")
            local h = lh + 13 * sc
            local total = -gap
            local ws = {}
            for i, c in ipairs(cat.LIST) do
                ws[i] = fw_width(c[1]) + pad * 2
                total += ws[i] + gap
            end
            local x = cx - total / 2
            vise.ui.draw_rect(x - 6 * sc, ty - h / 2 - 5 * sc, total + 12 * sc, h + 10 * sc, 0.03, 0.045, 0.085, 0.72 * alpha_all, (h + 10 * sc) / 2)
            for i, c in ipairs(cat.LIST) do
                local want = if i == cat.i then 1.0 else 0.0
                local k = FW.cat_k[i] or want
                k += (want - k) * 0.28
                FW.cat_k[i] = k
                if HIT.add(x, ty - h / 2 - 4 * sc, ws[i], h + 8 * sc, function()
                    M.set_category(i)
                end, "tab." .. i) then
                    vise.ui.draw_rect(x, ty - h / 2, ws[i], h, 1.0, 1.0, 1.0, 0.16 * alpha_all, h / 2)
                end
                if k > 0.02 then
                    vise.ui.draw_rect(x, ty - h / 2, ws[i], h, 1.0, 1.0, 1.0, 0.94 * k * alpha_all, h / 2)
                end
                vise.ui.draw_text(x + pad, ty - lh / 2, c[1], 0.80 - 0.75 * k, 0.85 - 0.78 * k, 0.94 - 0.82 * k, alpha_all * (0.80 + 0.20 * k))
                x += ws[i] + gap
            end
        end)
    end
    -- where you are in the list: one slim bar
    if n_pages > 1 then
        local bw, bh, by = 250 * sc, 4 * sc, top_y + 30 * sc
        local tw = math.max(16 * sc, bw / n_pages)
        local want = (bw - tw) * (math.min(u.page, n_pages) - 1) / (n_pages - 1)
        FW.bar_x = (FW.bar_x or want) + (want - (FW.bar_x or want)) * 0.28
        vise.ui.draw_rect(cx - bw / 2, by - bh / 2, bw, bh, 1, 1, 1, 0.16 * alpha_all, bh / 2)
        vise.ui.draw_rect(cx - bw / 2 + math.clamp(FW.bar_x, 0, bw - tw), by - bh / 2, tw, bh, 1, 1, 1, 0.92 * alpha_all, bh / 2)
    end

    local sel_emote = if page and u.slot then page[u.slot] else nil
    local name = if sel_emote then string.upper(sel_emote.label)
        elseif searching and results_n == 0 then "NO RESULTS" else "SELECT EMOTE"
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
            elseif sel_emote.walk then
                fw_pill(cx, tag_y, "TRAVERSAL EMOTE",
                    0.12, 0.80, 0.48, 0.92 * alpha_all, 0.04, 0.08, 0.06, alpha_all, px, py, rnd)
            else
                local rr = LOCK.RARITY[LOCK.rarity(sel_emote)]
                fw_pill(cx, tag_y, rr[1], rr[2], rr[3], rr[4], 0.94 * alpha_all, 0.03, 0.05, 0.09, alpha_all, px, py, rnd)
            end
        end)
    end
    if sel_emote then
        fw_with_font(FW.fonts.key or FW.fonts.hint, function()
            local tags = {}
            if is_fav(sel_emote) then tags[#tags + 1] = { "FAVOURITE", 0.98, 0.42, 0.42 } end
            if sel_emote.fx then tags[#tags + 1] = { "EFFECT", 0.34, 0.88, 0.92 } end
            if #tags == 0 then
                return
            end
            local total, r0 = -18 * sc, 4.5 * sc
            for _, t in ipairs(tags) do
                total += fw_width(t[1]) + r0 * 2 + 6 * sc + 18 * sc
            end
            local _, lh = fw_width("A")
            local x = cx - total / 2
            for _, t in ipairs(tags) do
                vise.ui.draw_rect(x, page_y - r0, r0 * 2, r0 * 2, t[2], t[3], t[4], alpha_all, r0)
                vise.ui.draw_text(x + r0 * 2 + 6 * sc, page_y - lh / 2, t[1], 0.88, 0.91, 0.97, 0.95 * alpha_all)
                x += fw_width(t[1]) + r0 * 2 + 24 * sc
            end
            page_y += 26 * sc
        end)
    end
    fw_with_font(FW.fonts.sub or FW.fonts.hint, function()
        fw_text_centered(cx, page_y, if searching then `{results_n} FOUND   {math.min(u.page, n_pages)} / {n_pages}` else `{u.page} / {n_pages}`, 0.78, 0.84, 0.96, 0.90 * alpha_all)
    end)

    local playing = u.playing
    if playing and not searching then
        fw_with_font(FW.fonts.key or FW.fonts.hint, function()
            fw_text_centered(cx, cy - 116 * sc, "NOW PLAYING", 0.55, 0.62, 0.76, 0.95 * alpha_all)
            fw_text_centered(cx, cy - 98 * sc, string.upper(playing), 0.45, 1.0, 0.68, alpha_all)
        end)
    end
    local waiting = if deps.get_queue then deps.get_queue() else nil
    if waiting and #waiting > 0 and not searching then
        fw_with_font(FW.fonts.key or FW.fonts.hint, function()
            local more = if #waiting > 1 then ` +{#waiting - 1}` else ""
            fw_text_centered(cx, cy - 80 * sc, "NEXT: " .. string.upper(waiting[1].label) .. more, 1.0, 0.86, 0.36, alpha_all)
        end)
    end

    local bar_y = cy + base_size * 0.545
    fw_with_font(FW.fonts.hint or FW.fonts.sub, function()
        local page_keys = "SCROLL"
        if focused then
            fw_key_row(cx, bar_y, sc, alpha_all, {
                { "A-Z", "TYPE" }, { "ENTER", "PLAY" }, { "UP / DOWN", "PICK" }, { search_key_label(), "STOP TYPING" }, { "ESC", "CLEAR" },
            })
            return
        end
        -- opened with the controller (the wheel key is not held): show its buttons instead
        local okp, has_pad = pcall(vise.input.pad_connected)
        if okp and has_pad == true and not pinned and not down(tostring(st.wheel_key or "B")) then
            fw_key_row(cx, bar_y, sc, alpha_all, {
                { "R-STICK", "PICK" }, { "RELEASE", "PLAY" }, { if st.pad_page_mode == "BUMPERS" then "L1 / R1" else "L2 / R2", "PAGE" },
                { "L3", "CATEGORY" }, { "B / CIRCLE", "CANCEL" },
            })
            fw_key_row(cx, bar_y + 48 * sc, sc, alpha_all, {
                { "Y / TRIANGLE", if sync_on() then "NPC SYNC: ON" else "NPC SYNC", sync_on() }, { "R3 + UP", "CONGA" }, { "X / SQUARE", "RESET" },
            })
            return
        end
        fw_key_row(cx, bar_y, sc, alpha_all, {
            { "1-8", "PICK" }, { "ENTER", "PLAY" }, { page_keys, "PAGE", false, function(_, fx)
                queue({ kind = "page", delta = if fx < 0.35 then -1 else 1 })
            end }, { "TAB", "CATEGORY", false, function(b)
                M.next_category(if b == "R" then -1 else 1)
            end }, { search_key_label(), "SEARCH", false, function()
                focused, pinned = true, true
                sound("nav")
            end },
            { "F", "FAVOURITE" }, { "L", "LOCKER", false, function()
                M.toggle_locker()
            end }, { "O", "SETTINGS", settings_open, toggle_settings },
        })
        local sp = if deps.get_speed then deps.get_speed() else 1.0
        local fast = math.abs(sp - 1.0) > 0.001
        local dj = deps.get_dj ~= nil and deps.get_dj() == true
        fw_key_row(cx, bar_y + 48 * sc, sc, alpha_all, {
            { tostring(st.sync_key or "Y"), if sync_on() then "NPC SYNC: ON" else "NPC SYNC", sync_on(), function() queue({ kind = "sync" }) end },
            { tostring(st.conga_key or "C"), "CONGA", false, function() queue({ kind = "conga" }) end },
            { "R", "RANDOM", false, function()
                local e = M.random(false, if deps.get_current then deps.get_current() else nil)
                if e then
                    return "play", e
                end
                return nil
            end },
            { "P", if dj then "AUTO DJ: ON" else "AUTO DJ", dj, function() queue({ kind = "dj" }) end },
            { "N", "PLAY NEXT", false, nil },
            { "V", "CAMERA: " .. tostring(st.dance_cam or "OFF"), st.dance_cam ~= nil and st.dance_cam ~= "OFF", function(b)
                queue({ kind = "option", id = "dance_cam", delta = if b == "R" then -1 else 1 })
            end },
            { "- +", if fast then `SPEED {math.floor(sp * 100 + 0.5)}%` else "SPEED", fast, function(b, fx)
                queue({ kind = "speed", delta = if b == "R" or fx < 0.22 then -0.1 else 0.1 })
            end },
            { "SHIFT R", "RESET", false, function() queue({ kind = "reset" }) end },
        })
    end)

    -- emote volume: mouse wheel up / down. Brightens for a moment when the value changes.
    fw_with_font(FW.fonts.hint or FW.fonts.sub, function()
        local vol = if type(st.music_volume) == "number" then math.clamp(st.music_volume, 0.0, 2.0) else 1.0
        if FW.vol_seen ~= nil and FW.vol_seen ~= vol then
            FW.vol_t = 1.0
        end
        FW.vol_seen = vol
        local hot = math.clamp((FW.vol_t or 0.0) * 1.6, 0.0, 1.0)
        local label = "VOLUME"
        local value = if vol <= 0 then "MUTED" else `{math.floor(vol * 100 + 0.5)}%`
        local hint = "HOLD " .. volume_key() .. " + SCROLL"
        local lw, lh = fw_measure(label)
        local vw_max = math.max(fw_measure("200%"), (fw_measure("MUTED")))
        local hw = fw_measure(hint)
        local pad, gap, bar_w, bar_h = 16 * sc, 12 * sc, 230 * sc, 7 * sc
        local total = pad * 2 + lw + gap + bar_w + gap + vw_max + gap + hw
        local ph = lh + 14 * sc
        -- the booster box sits to the right of it: centre both together
        local X = if deps.get_extra then deps.get_extra() else nil
        local w1, w2 = fw_width("000 FPS"), fw_width("BOOST AUTO 100%")
        local box = if X and X.fps > 0 then w1 + w2 + pad * 2 + gap else 0
        local px = cx - (total + (if box > 0 then box + 10 * sc else 0)) / 2
        local py = bar_y + 95 * sc
        vise.ui.draw_rect(px, py - ph / 2, total, ph, 0.04, 0.06, 0.11, 0.78 * alpha_all, 10 * sc)
        vise.ui.draw_rect_outline(px, py - ph / 2, total, ph, 1, 1, 1, (0.14 + 0.36 * hot) * alpha_all, 10 * sc, 1.2)
        local x = px + pad
        vise.ui.draw_text(x, py - lh / 2, label, 0.90, 0.93, 0.99, alpha_all)
        x += lw + gap
        HIT.add(x - 4 * sc, py - ph / 2, bar_w + 8 * sc, ph, function(b, fx)
            HIT.drag = true
            queue_volume(if b == "R" then 1.0 else math.floor(fx * 40 + 0.5) / 20)
        end, "volume")
        vise.ui.draw_rect(x, py - bar_h / 2, bar_w, bar_h, 1, 1, 1, 0.16 * alpha_all, bar_h / 2)
        local fill = bar_w * vol / 2.0
        if fill > 0.5 then
            vise.ui.draw_rect(x, py - bar_h / 2, fill, bar_h, 0.10 + 0.88 * hot, 0.62 + 0.26 * hot, 1.0 - 0.46 * hot, alpha_all, math.min(bar_h, fill) / 2)
        end
        -- tick at 100 %
        vise.ui.draw_rect(x + bar_w / 2 - 0.75, py - bar_h, 1.5, bar_h * 2, 1, 1, 1, 0.45 * alpha_all, 0)
        x += bar_w + gap
        vise.ui.draw_text(x, py - lh / 2, value, 1.0, 1.0 - 0.12 * hot, 1.0 - 0.46 * hot, alpha_all)
        x += vw_max + gap
        vise.ui.draw_text(x, py - lh / 2, hint, 0.62, 0.68, 0.80, alpha_all)
        if box > 0 then
            local lv = X.level
            local t1, t2 = `{math.floor(X.fps + 0.5)} FPS`, `BOOST {X.boost_label()}`
            local bx = px + total + 10 * sc
            HIT.add(bx, py - ph / 2, box, ph, function() queue({ kind = "boost" }) end, "boost")
            vise.ui.draw_rect(bx, py - ph / 2, box, ph, 0.04, 0.06, 0.11, 0.78 * alpha_all, 10 * sc)
            vise.ui.draw_rect_outline(bx, py - ph / 2, box, ph, 1, 1, 1, 0.14 * alpha_all, 10 * sc, 1.2)
            vise.ui.draw_text(bx + pad, py - lh / 2, t1, 1, 1, 1, alpha_all)
            vise.ui.draw_text(bx + pad + w1 + gap, py - lh / 2, t2, 0.62 - 0.17 * lv, 0.68 + 0.32 * lv, 0.80 - 0.12 * lv, alpha_all)
        end
    end)

    if settings_open and u.wheel_open then
        draw_settings(vw, vh, math.min(vh / 1080.0, vw / 1500.0))
    end
    if u.wheel_open then
        HIT.draw(math.min(vh / 1080.0, vw / 1500.0))
    end
end


return M
