-- VI Emotes 0.3.8: the locker. Full screen: your wheel sets on the left, every emote in the middle, the
-- picked one on the right. Also here: rarities, the four wheel sets, play counts, the queue.
-- vi_emotes_ui.luau hands over its helpers in L.attach(); drawing only queues, the tick changes settings.
local L = { open = false }
local X = nil -- the helpers

local ROWS, COLS = 4, 6
local PER = ROWS * COLS
local SETS, SLOTS = 4, 8

-- ------------------------------------------------------------------ rarities (our own sorting, by what an emote can do)
L.RARITY = {
    ICON = { "ICON", 0.16, 0.80, 0.82, 6 },
    LEGENDARY = { "LEGENDARY", 0.95, 0.56, 0.20, 5 },
    EPIC = { "EPIC", 0.68, 0.36, 0.95, 4 },
    RARE = { "RARE", 0.22, 0.56, 0.98, 3 },
    UNCOMMON = { "UNCOMMON", 0.36, 0.76, 0.30, 2 },
}
-- emotes to well known songs and by artists
local ICONS = {}
for name in string.gmatch([[get griddy;toosie slide;savage;say so;copines;the renegade;pump up the jam;boy's a liar;california love;gangnam style;never gonna;hotline bling;the macarena;around the world;real slim shady;tunak tunak tun;dance monkey;i like to move it;bye bye bye;hips don't lie;jump around;jiggle jiggle;smeeze;get schwifty;take on me;mr. brightside;blinding lights;get lucky;all about that bass;nuthin but a g thang;mask off;humble;smooth operator;song 2;somebody that i used to know;wake me up;chandelier;roar;royals;woman;just a girl;buddy holly;black beatles;swag surfin';sucker;that's so true;latch;you should see me in a crown;big dawgs;havana;coffin;beggin';apt.;bad guy;birds of a feather;die with a smile;pink pony club;please please please;good luck, babe!;taste;made you look;lush life;new woman;like jennie;tik tok;bim bam boom;it's dynamite!;don't start now;last forever;leave the door open;wu-tang is forever;the dance laroi;master of puppets;never cantell;out west;rollie;lollipop;6 foot 7 foot;xo tour llif3;agora hills;gabriela;good 4 u;espresso;illegal;diet pepsi;in ha mood;day-o;pop muzik;come baby come;blah blah blah;break free;bodies;dark side;maps;lucid dreams;ma-ya-hi;push 2 start;manchild;whiplash;the pollo dance;the rick dance;lil' diplodoculus;snoop's walk;the quick style;tv off;miku miku beam;miku live;me rehuso;fame is a gun;let's get it started;back on 74;cry for me;what you want]], "[^;]+") do
    ICONS[name] = true
end
function L.rarity(e)
    local r = e.rarity
    if r == nil then
        r = if e.icon_series or ICONS[string.lower(tostring(e.label or ""))] then "ICON"
            elseif e.group then "LEGENDARY"
            elseif e.fx then "EPIC"
            elseif e.walk or e.original then "RARE"
            else "UNCOMMON"
        if e.hash ~= nil and L.catalog_ready then e.rarity = r end -- effects are only known once the catalog is
    end
    return r
end

-- ------------------------------------------------------------------ wheel sets: settings.loadouts = 32 ids in one list
local DEFAULT = {
    "vi_vice_nights", "vi_palm_shuffle", "vi_crown_drop", "vi_mirror_me", "vi_main_stage", "vi_star_quality", "vi_moon_glide", "vi_air_piano",
    "floss", "defaultdance", "orangejustice", "getgriddy", "electroswing", "takethel", "mikumiku", "dootdoot",
    "vi_heart_hands", "vi_chefs_kiss", "vi_drop_the_mic", "vi_captains_salute", "vi_facepalm", "vi_big_hello", "vi_slow_clap", "vi_so_tired",
    "vi_swamp_stomp", "vi_gator_snap", "vi_flamingo", "vi_airboat", "vi_rodeo_star", "vi_conga_solo", "vi_sunset_swing", "vi_beach_workout",
}
local by_id, by_src, by_n = {}, nil, 0
function L.find(id)
    local all = X.all()
    if by_src ~= all or by_n ~= #all then
        by_id, by_src, by_n = {}, all, #all
        for _, e in all do by_id[e.id] = by_id[e.id] or e end
    end
    return by_id[id]
end
local function sets()
    local st = X.settings()
    local list = st.loadouts
    if type(list) ~= "table" or #list ~= SETS * SLOTS then
        list = table.clone(DEFAULT)
        st.loadouts = list
    end
    return list
end
function L.set_no() return math.clamp(math.floor(tonumber(X.settings().loadout) or 1), 1, SETS) end
function L.set_emotes(n)
    local out = {}
    for i = 1, SLOTS do
        local e = L.find(sets()[((n or L.set_no()) - 1) * SLOTS + i])
        if e then out[#out + 1] = e end
    end
    return out
end
function L.quick(i) return L.find(sets()[(L.set_no() - 1) * SLOTS + i]) end

-- ------------------------------------------------------------------ what the grid shows
local FILTERS = {
    { "ALL" },
    { "ICON", function(e) return L.rarity(e) == "ICON" end },
    { "LEGENDARY", function(e) return L.rarity(e) == "LEGENDARY" end },
    { "EPIC", function(e) return L.rarity(e) == "EPIC" end },
    { "RARE", function(e) return L.rarity(e) == "RARE" end },
    { "UNCOMMON", function(e) return L.rarity(e) == "UNCOMMON" end },
    { "NEW", function(e) return e.is_new38 == true end },
    { "FAVOURITES", function(e) return X.is_fav(e) end },
}
local SORTS = { "WHEEL ORDER", "A - Z", "RARITY", "MOST PLAYED", "NEW FIRST" }
local S = { filter = 1, sort = 1, page = 1, pick = 1, slot = 1, query = "", typing = false, list = nil, key = nil, t = 0, flash = 0, turn = 0 }
L.S = S
function L.dirty() S.list = nil end
local function plays(e) return tonumber(X.settings().plays[e.id]) or 0 end
L.plays = plays
-- Sorting 1,100 names costs more steps than one callback should use, so the list is built once per change and
-- the sort keys are made before (no function calls while comparing except the comparison itself).
local function build()
    local src = if S.query ~= "" then X.search(S.query) else X.all()
    local test = FILTERS[S.filter][2]
    local out = {}
    for _, e in src do
        if not test or test(e) then out[#out + 1] = e end
    end
    local kind = SORTS[S.sort]
    if S.query == "" and kind ~= "WHEEL ORDER" then
        if kind == "A - Z" then
            local keys, map = table.create(#out), {}
            for i, e in out do
                local k = string.lower(e.label) .. "\0" .. string.format("%04d", i)
                keys[i] = k map[k] = e
            end
            table.sort(keys) -- strings: compared inside the engine
            for i, k in keys do out[i] = map[k] end
        else -- few different values: collect them in buckets, no sorting of the emotes
            local buckets, vals = {}, {}
            for _, e in out do
                local v = if kind == "RARITY" then L.RARITY[L.rarity(e)][5] elseif kind == "MOST PLAYED" then plays(e) else (if e.is_new38 then 2 elseif e.original then 1 else 0)
                local b = buckets[v]
                if not b then b = {} buckets[v] = b vals[#vals + 1] = v end
                b[#b + 1] = e
            end
            table.sort(vals, function(a, b) return a > b end)
            out = {}
            for _, v in vals do table.move(buckets[v], 1, #buckets[v], #out + 1, out) end
        end
    end
    S.list = out
end
local function list()
    if not S.list or S.src ~= X.all() then
        S.src = X.all()
        build()
        local n = math.max(1, math.ceil(#S.list / PER))
        S.page = math.clamp(S.page, 1, n)
    end
    return S.list
end
L.list = list
local function page_n() return math.max(1, math.ceil(#list() / PER)) end
local function on_page() return math.min(PER, #list() - (S.page - 1) * PER) end
local function picked() return list()[(S.page - 1) * PER + S.pick] end
L.picked = picked
local function pick(i)
    local n = on_page()
    i = math.clamp(i, 1, math.max(1, n))
    if i ~= S.pick then S.pick = i S.t = 0 X.sound("nav") end
end
local function reset_page() S.list = nil S.page, S.pick, S.t = 1, 1, 0 end
function L.turn_page(d)
    local n = page_n()
    S.page = (S.page - 1 + d) % n + 1
    S.pick, S.t, S.turn = 1, 0, 0.12
    X.sound("page")
end
local function set_query(q) S.query = q reset_page() X.sound("nav") end
local function next_filter(d) S.filter = (S.filter - 1 + d) % #FILTERS + 1 reset_page() X.sound("page") end
local function next_sort(d) S.sort = (S.sort - 1 + d) % #SORTS + 1 reset_page() X.sound("nav") end
local function equip()
    local e = picked()
    if not e then return end
    X.queue({ kind = "equip", at = (L.set_no() - 1) * SLOTS + S.slot, id = e.id })
    S.flash, S.flash_slot = 1, S.slot
    S.slot = S.slot % SLOTS + 1
    X.sound("play")
end
local function use_set(n) X.queue({ kind = "loadout", n = n }) X.sound("page") end

function L.toggle(on)
    L.open = if on == nil then not L.open else on
    if L.open then S.typing = false S.t = 0 X.pin() else S.typing = false X.unpin() end
    X.sound(if L.open then "open" else "close")
end
function L.close()
    if L.open then X.unpin() end
    L.open = false S.typing = false
end

-- main script: play counts and sets are only changed in the tick
function L.apply(a)
    local st = X.settings()
    if a.kind == "equip" then sets()[a.at] = a.id
    elseif a.kind == "loadout" then st.loadout = math.clamp(a.n, 1, SETS) end
end

-- ------------------------------------------------------------------ keys. Returns ("play", emote) like the wheel
function L.input(pressed, down, letters, digits, search_hit)
    if search_hit then S.typing = not S.typing X.sound("nav") return nil end
    if pressed("ESC") then
        if S.query ~= "" then set_query("") S.typing = false elseif S.typing then S.typing = false else L.close() X.sound("close") end
        return nil
    end
    if pressed("ENTER") then local e = picked() if e then return "play", e end return nil end
    if pressed("UP") then
        if S.pick > COLS then pick(S.pick - COLS) end
    elseif pressed("DOWN") then pick(S.pick + COLS)
    elseif pressed("LEFT") then if S.pick == 1 then L.turn_page(-1) S.pick = on_page() else pick(S.pick - 1) end
    elseif pressed("RIGHT") then if S.pick >= on_page() then L.turn_page(1) else pick(S.pick + 1) end
    elseif pressed("PAGEUP") or pressed("MOUSE4") then L.turn_page(-1)
    elseif pressed("PAGEDOWN") or pressed("MOUSE5") then L.turn_page(1) end
    local shift = down("SHIFT") or down("LSHIFT") or down("RSHIFT")
    if S.typing then
        if pressed("BACKSPACE") or pressed("BACK") then if S.query ~= "" then set_query(string.sub(S.query, 1, -2)) end return nil end
        if #S.query < 28 then
            for _, k in letters do if pressed(k) then set_query(S.query .. string.lower(k)) return nil end end
            for _, k in digits do if pressed(k) then set_query(S.query .. k) return nil end end
            if pressed("SPACE") and S.query ~= "" and string.sub(S.query, -1) ~= " " then set_query(S.query .. " ") end
        end
        return nil
    end
    for i = 1, SLOTS do if pressed(tostring(i)) then S.slot = i X.sound("nav") return nil end end
    if pressed("TAB") then next_filter(if shift then -1 else 1)
    elseif pressed("S") then next_sort(if shift then -1 else 1)
    elseif pressed("E") then equip()
    elseif pressed("F") then local e = picked() if e then X.toggle_fav(e) if FILTERS[S.filter][1] == "FAVOURITES" then S.list = nil end end
    elseif pressed("N") then local e = picked() if e then X.queue({ kind = "queue", emote = e }) end
    elseif pressed("G") then use_set(L.set_no() % SETS + 1)
    elseif pressed("L") then L.close() X.sound("close") end
    return nil
end

function L.tick(dt)
    S.t = math.min(1, S.t + dt * 7)
    S.flash = math.max(0, S.flash - dt * 2.2)
    S.turn = math.max(0, S.turn - dt)
    S.in_t = if L.open then math.min(1, (S.in_t or 0) + dt * 7) else 0
end

-- ------------------------------------------------------------------ drawing
local function txt(s, f, x, y, c, a, align)
    local w, h = X.measure(s, f)
    x -= w * (align or 0)
    vise.ui.draw_text(x + 1, y + 1, s, 0, 0, 0, 0.5 * a, f)
    vise.ui.draw_text(x, y, s, c[1], c[2], c[3], a, f)
    return w, h
end
local WHITE, SOFT, DIM = { 1, 1, 1 }, { 0.80, 0.86, 0.96 }, { 0.56, 0.64, 0.78 }

local function card(e, x, y, w, h, k, a, sel, hot, small)
    local ui = vise.ui
    local r = L.RARITY[L.rarity(e)]
    local lift = if sel then 5 * k elseif hot then 2 * k else 0
    y -= lift
    if sel then ui.draw_rect(x - 4 * k, y - 4 * k, w + 8 * k, h + 8 * k, 1, 1, 1, 0.95 * a, 11 * k) end
    ui.draw_rect(x, y, w, h, r[2] * 0.30, r[3] * 0.30, r[4] * 0.34, a, 8 * k)
    if ui.draw_rect_gradient then ui.draw_rect_gradient(x + 3 * k, y + 3 * k, w - 6 * k, h - 6 * k, r[2] * 0.95, r[3] * 0.95, r[4] * 0.95, 0.62 * a, r[2] * 0.25, r[3] * 0.25, r[4] * 0.32, 0.9 * a, 1) end
    local foot = if small then 0 else 25 * k
    local s = math.min(w, h - foot) * (0.80 + (if sel then 0.06 * S.t else 0))
    if not X.icon(e, x + w / 2, y + (h - foot) / 2, s, a) then
        txt(string.sub(e.label, 1, 1), X.font("title", 34 * k), x + w / 2, y + (h - foot) / 2 - 20 * k, WHITE, a, 0.5)
    end
    if not small then
        ui.draw_rect(x, y + h - foot - 3 * k, w, 3 * k, r[2], r[3], r[4], a, 0)
        ui.draw_rect(x, y + h - foot, w, foot, 0.02, 0.035, 0.075, 0.90 * a, 7 * k)
        local f = X.font("label", 13 * k)
        local n = X.fit(string.upper(e.label), f, w - 12 * k)
        local _, lh = X.measure("A", f)
        txt(n, f, x + w / 2, y + h - foot + (foot - lh) / 2, WHITE, (if sel then 1 else 0.88) * a, 0.5)
        if X.is_fav(e) then ui.draw_rect(x + w - 17 * k, y + 8 * k, 9 * k, 9 * k, 0.98, 0.42, 0.42, a, 4.5 * k) end
    end
end
local function button(x, y, w, h, key, label, k, a, on, fn, id)
    local hot = X.hit(x, y, w, h, fn, id)
    local ui = vise.ui
    if on then ui.draw_rect(x, y, w, h, 1.0, 0.88, 0.20, (if hot then 1 else 0.94) * a, 8 * k)
    else ui.draw_rect(x, y, w, h, 1, 1, 1, (if hot then 0.26 else 0.11) * a, 8 * k) end
    local f, fk = X.font("label", 16 * k), X.font("label", 12 * k)
    local _, lh = X.measure("A", f)
    local kw, kh = X.measure(key, fk)
    local c = if on then { 0.06, 0.07, 0.10 } else WHITE
    local tw = X.measure(label, f)
    local cx = x + (w - tw - kw - 22 * k) / 2
    ui.draw_rect(cx, y + (h - kh - 6 * k) / 2, kw + 12 * k, kh + 6 * k, c[1], c[2], c[3], 0.20 * a, 4 * k)
    ui.draw_text(cx + 6 * k, y + (h - kh) / 2, key, c[1], c[2], c[3], a, fk)
    ui.draw_text(cx + kw + 22 * k, y + (h - lh) / 2, label, c[1], c[2], c[3], a, f)
end

function L.draw(vw, vh)
    local ui = vise.ui
    local k = math.min(vw / 1920, vh / 1080)
    local a = S.in_t or 1
    a = 1 - (1 - a) ^ 3
    local ox, oy = (vw - 1920 * k) / 2, (vh - 1080 * k) / 2 + (1 - a) * 22 * k
    local function px(x) return ox + x * k end
    local function py(y) return oy + y * k end
    X.hit(0, 0, vw, vh, function() S.typing = false return nil end, "lock.bg")
    ui.draw_rect(0, 0, vw, vh, 0.03, 0.06, 0.15, 0.90 * a, 0)
    if ui.draw_rect_gradient then ui.draw_rect_gradient(0, 0, vw, vh, 0.10, 0.22, 0.50, 0.55 * a, 0.02, 0.03, 0.09, 0.55 * a, 1) end

    -- left: the wheel sets
    txt("LOCKER", X.font("title", 46 * k), px(70), py(46), WHITE, a)
    txt(`{#X.all()} EMOTES`, X.font("label", 15 * k), px(72), py(104), DIM, a)
    local no = L.set_no()
    txt("MY WHEEL", X.font("title", 22 * k), px(70), py(150), SOFT, a)
    for n = 1, SETS do
        local x, y, w, h = px(70 + (n - 1) * 88), py(186), 78 * k, 38 * k
        local hot = X.hit(x, y, w, h, function() use_set(n) end, "lock.set" .. n)
        if n == no then ui.draw_rect(x, y, w, h, 1, 1, 1, 0.95 * a, 8 * k) else ui.draw_rect(x, y, w, h, 1, 1, 1, (if hot then 0.24 else 0.10) * a, 8 * k) end
        local f = X.font("label", 17 * k)
        local _, lh = X.measure("A", f)
        local c = if n == no then { 0.05, 0.08, 0.18 } else WHITE
        local tw = X.measure("SET " .. n, f)
        ui.draw_text(x + (w - tw) / 2, y + (h - lh) / 2, "SET " .. n, c[1], c[2], c[3], a, f)
    end
    local cw, ch = 164 * k, 152 * k
    for i = 1, SLOTS do
        local x, y = px(70 + ((i - 1) % 2) * 178), py(246 + math.floor((i - 1) / 2) * 168)
        local e = L.quick(i)
        local hot = X.hit(x, y, cw, ch, function(b)
            S.slot = i
            if b == "R" and e then return "play", e end
            X.sound("nav")
            return nil
        end, "lock.slot" .. i)
        if e then card(e, x, y, cw, ch, k, a, S.slot == i, hot, false)
        else ui.draw_rect(x, y, cw, ch, 1, 1, 1, 0.07 * a, 8 * k) end
        if S.flash > 0 and S.flash_slot == i then ui.draw_rect(x, y, cw, ch, 1, 1, 1, 0.75 * S.flash * a, 8 * k) end
        local f = X.font("label", 13 * k)
        ui.draw_rect(x + 6 * k, y + 6 * k, 22 * k, 22 * k, 0.02, 0.03, 0.08, 0.85 * a, 5 * k)
        txt(tostring(i), f, x + 17 * k, y + 9 * k, WHITE, a, 0.5)
    end

    -- middle: search, filters, grid
    local gx, gw = 480, 960
    local sx, sy, sw, sh = px(gx), py(46), 620 * k, 50 * k
    X.hit(sx, sy, sw, sh, function() S.typing = true X.sound("nav") end, "lock.search")
    ui.draw_rect(sx, sy, sw, sh, 0.01, 0.02, 0.06, 0.80 * a, 10 * k)
    ui.draw_rect_outline(sx, sy, sw, sh, 1, 1, 1, (if S.typing then 0.95 else 0.22) * a, 10 * k, 1.6 * k)
    local fs = X.font("label", 20 * k)
    local _, fh = X.measure("A", fs)
    local caret = if S.typing and X.blink() < 0.55 then "_" else ""
    if S.query ~= "" or S.typing then txt(string.upper(S.query) .. caret, fs, sx + 20 * k, sy + (sh - fh) / 2, WHITE, a)
    else txt("SEARCH EMOTES", fs, sx + 20 * k, sy + (sh - fh) / 2, DIM, a) end
    txt(X.search_key(), X.font("label", 13 * k), sx + sw - 16 * k, sy + 17 * k, DIM, a, 1)
    button(px(gx + 640), sy, 320 * k, sh, "S", if S.query ~= "" then "BEST MATCH" else SORTS[S.sort], k, a, false, function(b) next_sort(if b == "R" then -1 else 1) end, "lock.sort")
    local x = px(gx)
    local ff = X.font("label", 15 * k)
    for i, f in FILTERS do
        local w = X.measure(f[1], ff) + 28 * k
        local y, h = py(112), 36 * k
        local r = L.RARITY[f[1]]
        local hot = X.hit(x, y, w, h, function() S.filter = i reset_page() X.sound("page") end, "lock.f" .. i)
        local on = S.filter == i
        if on then ui.draw_rect(x, y, w, h, 1, 1, 1, 0.95 * a, h / 2) else ui.draw_rect(x, y, w, h, 1, 1, 1, (if hot then 0.24 else 0.10) * a, h / 2) end
        local _, lh = X.measure("A", ff)
        local c = if on then { 0.05, 0.08, 0.18 } elseif r then { 0.45 + r[2] * 0.55, 0.45 + r[3] * 0.55, 0.45 + r[4] * 0.55 } else WHITE
        ui.draw_text(x + 14 * k, y + (h - lh) / 2, f[1], c[1], c[2], c[3], a, ff)
        x += w + 8 * k
    end
    local items = list()
    local w, h, gap = 150, 186, 12
    local first = (S.page - 1) * PER
    local slide = S.turn * 160 * k
    for i = 1, PER do
        local e = items[first + i]
        if not e then break end
        local cx, cy = px(gx + ((i - 1) % COLS) * (w + gap)) + slide, py(168 + math.floor((i - 1) / COLS) * (h + gap))
        local hot = X.hit(cx, cy, w * k, h * k, function(b)
            if b == "R" then S.pick, S.t = i, 0 X.toggle_fav(e) return nil end
            if S.pick == i then return "play", e end -- the second click plays it
            pick(i)
            return nil
        end, "lock.e" .. i)
        card(e, cx, cy, w * k, h * k, k, a, S.pick == i, hot, false)
    end
    if #items == 0 then txt("NOTHING FOUND", X.font("title", 30 * k), px(gx + gw / 2), py(520), SOFT, a, 0.5) end
    local np = page_n()
    local fy = py(978)
    txt(`{#items} EMOTES     {S.page} / {np}`, X.font("label", 16 * k), px(gx + gw / 2), fy, SOFT, a, 0.5)
    for _, side in { -1, 1 } do
        local bx = px(gx + gw / 2 + side * 190) - 26 * k
        local hot = X.hit(bx, fy - 10 * k, 52 * k, 38 * k, function() L.turn_page(side) end, "lock.p" .. side)
        ui.draw_rect(bx, fy - 10 * k, 52 * k, 38 * k, 1, 1, 1, (if hot then 0.28 else 0.12) * a, 8 * k)
        txt(if side < 0 then "<" else ">", X.font("title", 22 * k), bx + 26 * k, fy - 6 * k, WHITE, a, 0.5)
    end

    -- right: the picked emote
    local e = items[first + S.pick]
    local dx, dw = 1488, 362
    if e then
        local r = L.RARITY[L.rarity(e)]
        local bx, by, bw = px(dx), py(46), dw * k
        ui.draw_rect(bx, by, bw, 400 * k, r[2] * 0.22, r[3] * 0.22, r[4] * 0.28, a, 16 * k)
        if ui.draw_rect_gradient then ui.draw_rect_gradient(bx + 4 * k, by + 4 * k, bw - 8 * k, 392 * k, r[2], r[3], r[4], 0.62 * a, r[2] * 0.2, r[3] * 0.2, r[4] * 0.3, 0.8 * a, 1) end
        local s = (300 + 26 * S.t) * k
        X.icon(e, bx + bw / 2, by + 200 * k, s, a * (0.4 + 0.6 * S.t))
        local fr = X.font("label", 15 * k)
        local rw, rh = X.measure(r[1], fr)
        ui.draw_rect(bx, py(466), rw + 24 * k, rh + 10 * k, r[2], r[3], r[4], a, 6 * k)
        ui.draw_text(bx + 12 * k, py(466) + 5 * k, r[1], 0.03, 0.04, 0.08, a, fr)
        local ft = X.font("title", 33 * k)
        local y = py(508)
        local _, lh = X.measure("A", ft)
        for _, line in X.wrap(string.upper(e.label), ft, bw, 2) do txt(line, ft, bx, y, WHITE, a) y += lh * 1.02 end
        y += 8 * k
        local info = {}
        info[#info + 1] = if e.group then `Group emote, {#e.group + 1} people` elseif e.walk then "Walk while you dance" elseif e.loop then "Repeats until you stop" else "Plays once"
        if e.fx then info[#info + 1] = "With effects" end
        if e.original then info[#info + 1] = "Made for VI Emotes" end
        local n = plays(e)
        info[#info + 1] = if n == 0 then "Not played yet" elseif n == 1 then "Played once" else `Played {n} times`
        local fi = X.font("small", 18 * k)
        for _, s2 in info do txt(s2, fi, bx, y, SOFT, 0.95 * a) y += 26 * k end
        local yb = py(706)
        button(bx, yb, bw, 58 * k, "ENTER", "PLAY", k, a, true, function() return "play", e end, "lock.play")
        button(bx, yb + 68 * k, bw, 48 * k, "E", `PUT IN SLOT {S.slot}`, k, a, false, function() equip() end, "lock.equip")
        button(bx, yb + 126 * k, (bw - 10 * k) / 2, 48 * k, "F", if X.is_fav(e) then "UNFAVOURITE" else "FAVOURITE", k, a, false, function() X.toggle_fav(e) end, "lock.fav")
        button(bx + (bw + 10 * k) / 2, yb + 126 * k, (bw - 10 * k) / 2, 48 * k, "N", "PLAY NEXT", k, a, false, function() X.queue({ kind = "queue", emote = e }) end, "lock.next")
    end
    txt("1-8 SLOT     G NEXT SET     TAB FILTER     SCROLL PAGE     RIGHT CLICK FAVOURITE     L BACK", X.font("small", 15 * k), px(gx + gw / 2), py(1030), DIM, a, 0.5)
end

function L.attach(x) X = x S.list = nil end
return L
