-- VI Emotes for VISE (GTA VI 1.0.2.1)
--
-- A port of the RDR2 "Emote Wheel" mod: a Fortnite-style wheel of 8 emotes per page, the
-- RDR2 mod's own 115 emotes (their real body animations, played by the vi-emotes-pose.asi
-- plugin), their intro + loop music, walking emotes, and NPC sync: the people around you
-- dance your emote with you, in time, and keep dancing when you walk away.
--
--   B (hold)            open the wheel, release B to play the highlighted emote
--   B (tap)             stop the emote, or play the last one again
--   In the wheel        1-8 pick a slot, 0 clears it (release = nothing happens),
--                       a tap on ALT opens the emote search (type a name), BACKSPACE deletes,
--                       ALT again stops typing and keeps the results, UP / DOWN move the
--                       selection, ENTER plays, ESC clears the search or closes the wheel,
--                       the MOUSE WHEEL, COMMA / PERIOD or PAGE UP / PAGE DOWN change page,
--                       ALT (held) + MOUSE WHEEL changes the emote volume (0 - 200 %),
--                       the mouse (with vise-mnk mouse look) or the right stick aims
--   Controller          hold D-pad LEFT to open the wheel, right stick aims,
--                       LB / RB (L1 / R1) change page, B (Circle) cancels, A plays while pinned,
--                       Y (Triangle) toggles NPC sync, X (Square) resets / unstucks,
--                       release D-pad LEFT to play; tap D-pad LEFT stops / repeats last emote
--   Y                   NPC sync: people nearby dance your emote with you; Y again stops them
--   SHIFT + R           reset / unstuck while the wheel is open (when the wheel key is not R)
--   W during a walking emote (marked "W" in the wheel) walks while you dance;
--   any other move (A, S, D, SPACE) ends the emote.
--
-- Keys avoid VODKA's own keyboard bindings and vise-mnk (I/J/K/L turn the camera there).
-- VISE menu: Insert > Extensions & Custom Menus > VI Emotes.
-- Emotes: scripts/lib/vi_emotes_rdr.luau (made by rdr_to_vian.py). Media: scripts/vi_emotes/rdr/.
-- Body animations: scripts/vi_emotes/poses/*.vian + plugins/vi-emotes-pose.asi. Without the
-- plugin (or if it cannot pose a ped) each emote falls back to a GTA dance.

local RDR = require("vi_emotes_rdr")

-- Visual effects (HUD sprites, source-timed from the emote's baked timeline). The module
-- registers its own tick + HUD handlers and listens to vi_emotes:pose / :pose_status, so
-- requiring it is all this script needs to do.
-- Requires live in one table so the main chunk stays under Luau's 200-local limit.
local REQ = {}
do
    local ok, mod = pcall(require, "vi_emotes_fx")
    if not ok then
        vise.log("[VI Emotes] visual effects module not loaded: " .. tostring(mod))
    end
    REQ.fx = mod
    -- particle effects (v0.3.6): own tick + HUD handlers, driven by the same events
    REQ.vfx_ok, REQ.vfx = pcall(require, "vi_emotes_vfx")
    if not REQ.vfx_ok then
        vise.log("[VI Emotes] particle effects not loaded: " .. tostring(REQ.vfx))
    end
    do
        local ok, mod = pcall(require, "vi_emotes_extra")
        if ok then
            REQ.extra = mod
        else
            vise.log("[VI Emotes] FPS booster not loaded: " .. tostring(mod))
        end
    end
    REQ.lock = require("vi_emotes_locker")
    do
        local ok, mod = pcall(require, "vi_emotes_camera")
        if ok then
            REQ.cam = mod
            mod.mode = "OFF"
        else
            vise.log("[VI Emotes] dance camera not loaded: " .. tostring(mod))
        end
    end
    REQ.list_ok, REQ.list = pcall(require, "vi_emotes_list")
    REQ.fn_ok, REQ.fn = pcall(require, "vi_emotes_fortnite")
end

local has_bridge, MenuBridge = pcall(require, "menu_bridge")
if not has_bridge then
    MenuBridge = nil
end

local TAG = "[VI Emotes] "
local SLOTS = 8
local HOLD_OPEN_S = 0.18
local UI_DIR = "vi_emotes/ui/"
local RDR_DIR = "vi_emotes/rdr/"
local FN_DIR = "vi_emotes/fortnite/"
local MUSIC_DIR = "vi_emotes/music/"
local SETTINGS_VERSION = 16
local MUSIC_GAIN = 0.55       -- overall music level (the menu volume multiplies this)
local WALK_SPEED = 1.4        -- metres a second of GTA's walk (move rate 1)
local DEFAULT_DANCE = 0xAF92DD46 -- stand_dance_techno_high: stand-in when there is no body animation
local RESCAN_INTERVAL = 1.0   -- seconds between full-area NPC rescans while sync is active

-- ---------------------------------------------------------------------------
-- Settings (saved in scripts/.data/vi_emotes.json)
-- ---------------------------------------------------------------------------

local DEFAULTS = {
    version = SETTINGS_VERSION,
    wheel_key = "B",
    sync_key = "Y",
    pad_button = "DPAD_LEFT",
    pad_page_mode = "BUMPERS", -- "BUMPERS" (L1/R1, default) or "TRIGGERS" (L2/R2)
    use_pose = true,         -- the RDR2 body animations (vi-emotes-pose plugin)
    party_auto = false,      -- people nearby join in by themselves when you dance
    sync_radius = 500,       -- metres (full streaming radius)
    sync_max = 500,          -- people at most (full rendered crowd)
    cancel_on_move = true,
    lock_rotation = true,    -- the character keeps facing where the emote started when you turn the camera
    music = true,            -- play the emote's music
    music_volume = 1.0,      -- 0 .. 2
    ui_sounds = true,        -- wheel tick / open / play sounds
    slow_wheel = false,      -- slow motion while the wheel is open (off by default)
    recent = {},             -- the last emotes you played, newest first (RECENT category in the wheel)
    favourites = {},         -- emote ids marked as favourites in the wheel / locker
    -- 0.3.8
    loadouts = {},           -- four wheel sets of eight emote ids, one after the other
    loadout = 1,             -- the active set
    plays = {},              -- emote id -> how often you played it
    quick_keys = true,       -- numpad 1-8 plays the active set without opening the wheel
    dance_cam = "OFF",       -- OFF, ORBIT, FRONT
    fx_amount = "HIGH",      -- how many particles: LOW, MEDIUM, HIGH
    fx = true,               -- source-timed visual effects (HUD sprites)
    boost = "AUTO",          -- FPS booster: OFF, AUTO, LIGHT, STRONG
    boost_target = 60,       -- frames a second AUTO aims for
    show_hud = false,        -- bottom status banner showing active emote and dancing NPC count
    wheel_in_vehicle = false,-- allow opening the emote wheel inside vehicles (off by default to keep car radio clean)
    quick_tap = false,       -- tap the wheel button to stop or replay the last emote (off by default: hold-only wheel)
    extra_pages = false,     -- also the GTA dances and the Fortnite-track pages of the first versions
    wheel_style = "FORTNITE", -- "FORTNITE" (VI-Emotes 2.0.1 wheel) or "CLASSIC" (our GTA VI night wheel)
    -- VI-Emotes 2.0.1: Conga Line (group emotes)
    conga_key = "C",         -- Conga Line in the wheel (KB/Mouse)
    conga_pad = "DPAD_UP",   -- Conga Line in the wheel (pad)
    conga_key_mod = "",      -- optional 1st key of a Conga Line combo (KB/Mouse)
    conga_pad_mod = "RS",    -- 1st button of the Conga Line combo (pad): RS/R3 + D-Pad Up
    conga_anywhere = true,   -- the Conga Line key / combo also works with the wheel closed
}

local settings = {}
-- v1.2.1 additions live in one table: the main chunk is at Luau's 200-local limit
local vx: any = {}
for k, v in pairs(DEFAULTS) do
    settings[k] = v
end

-- R3 / right-stick click is the camera/aim stick: it must never open, page or cancel the wheel.
-- VISE's pad_is_down("RS") and the game's own control 0x7F8D09B8 both fire while aiming, so the
-- wheel logic ignores any pad name that maps to RS.
local function pad_is_rs(name: string): boolean
    local up = string.upper(tostring(name or ""))
    return up == "RS" or up == "R3" or up == "RIGHT_STICK" or up == "RSTICK"
end

local function load_settings()
    local ok, saved = pcall(vise.storage.get, "settings")
    if ok and type(saved) == "table" then
        local version = tonumber(saved.version) or 1
        for k, v in pairs(saved) do
            if DEFAULTS[k] ~= nil and type(v) == type(DEFAULTS[k]) and k ~= "version" then
                if k == "plays" then
                    local clean = {}
                    for id, n in pairs(v) do
                        if type(id) == "string" and type(n) == "number" and n > 0 then
                            clean[id] = math.floor(n)
                        end
                    end
                    settings[k] = clean
                elseif k == "favourites" or k == "recent" or k == "loadouts" then
                    local clean = {}
                    if type(v) == "table" then
                        for _, id in ipairs(v) do
                            if type(id) == "string" and id ~= "" then
                                clean[#clean + 1] = id
                            end
                        end
                    end
                    settings[k] = clean
                else
                    settings[k] = v
                end
            end
        end
        if version < 2 then
            -- version 1 used J / P, which VODKA and vise-mnk already use
            settings.wheel_key = DEFAULTS.wheel_key
        end
        if version < 3 then
            -- version 3 is the RDR2 port: sync key and NPC sync numbers of the RDR2 mod
            if type(saved.party_key) == "string" and saved.party_key ~= "P" and saved.party_key ~= "J" then
                settings.sync_key = saved.party_key
            end
        end
        if version < 5 then
            -- version 5 raises NPC sync radius and crowd limit to full CPed pool
            settings.sync_radius = DEFAULTS.sync_radius
            settings.sync_max = DEFAULTS.sync_max
        end
        if version < 6 then
            -- version 6 disables wheel slow-motion by default
            settings.slow_wheel = false
        end
        if version < 7 then
            -- version 7 hides the bottom active-emote / NPC-count status banner by default
            settings.show_hud = false
        end
        if version < 8 then
            -- version 8 disables the emote wheel inside vehicles by default (avoids car radio conflicts)
            settings.wheel_in_vehicle = false
        end
        if version < 10 then
            -- version 10 keeps original LB/RB (L1/R1) wheel page buttons as default
            settings.pad_page_mode = "BUMPERS"
        end
        if version < 11 then
            -- version 11: RS / R3 is the aim stick, never the wheel button
            if pad_is_rs(settings.pad_button) then
                settings.pad_button = DEFAULTS.pad_button
            end
        end
        if version < 12 then
            -- version 12: 1,047 emotes (918 Fortnite); the wheel starts on the greatest-hits page
            if type(settings.favourites) ~= "table" then
                settings.favourites = {}
            end
        end
        if version < 13 then
            -- version 13: source-timed visual effects (Advanced Math glyphs, Grand Salute)
            settings.fx = true
        end
        if version < 14 then
            -- version 14: effects can be switched off in the VISE menu (Visual effects (FX))
            if type(settings.fx) ~= "boolean" then
                settings.fx = true
            end
        end
        if version < 15 then
            -- version 15: VI-Emotes 2.0.1 features (Conga Line + group emotes); the stock Conga
            -- pad combo is RS/R3 + D-Pad Up (a custom binding is kept)
            if settings.conga_pad == "DPAD_UP" and (settings.conga_pad_mod or "") == "" then
                settings.conga_pad_mod = DEFAULTS.conga_pad_mod
            end
        end
    end
    if pad_is_rs(settings.pad_button) then
        -- older builds let the player bind RS / R3; that is the aim stick, so fall back
        settings.pad_button = DEFAULTS.pad_button
    end
    if settings.pad_page_mode ~= "TRIGGERS" and settings.pad_page_mode ~= "BUMPERS" then
        settings.pad_page_mode = "BUMPERS"
    end
    settings.sync_radius = math.clamp(math.floor(settings.sync_radius), 10, 500)
    settings.sync_max = math.clamp(math.floor(settings.sync_max), 1, 500)
    settings.music_volume = math.clamp(settings.music_volume, 0.0, 2.0)
    if settings.wheel_style ~= "CLASSIC" then
        settings.wheel_style = "FORTNITE"
    end
    if settings.boost ~= "OFF" and settings.boost ~= "LIGHT" and settings.boost ~= "STRONG" then
        settings.boost = "AUTO"
    end
    if settings.fx_amount ~= "LOW" and settings.fx_amount ~= "MEDIUM" then
        settings.fx_amount = "HIGH"
    end
    settings.loadout = math.clamp(math.floor(tonumber(settings.loadout) or 1), 1, 4)
    if settings.dance_cam ~= "ORBIT" and settings.dance_cam ~= "FRONT" then
        settings.dance_cam = "OFF"
    end
    settings.boost_target = math.clamp(math.floor(settings.boost_target), 30, 240)
end

local function save_settings()
    settings.version = SETTINGS_VERSION
    pcall(vise.storage.set, "settings", settings)
end

load_settings()
for _, k in { "recent", "favourites", "loadouts", "plays" } do
    if settings[k] == DEFAULTS[k] then
        settings[k] = {} -- never write into the defaults
    end
end
save_settings()

-- ---------------------------------------------------------------------------
-- Catalog
-- ---------------------------------------------------------------------------

local function hash_of(value): number?
    if type(value) == "number" then
        return value
    end
    if type(value) ~= "string" or value == "" then
        return nil
    end
    if string.sub(value, 1, 2) == "0x" or string.sub(value, 1, 2) == "0X" then
        return tonumber(string.sub(value, 3), 16)
    end
    return vise.joaat(value)
end

local function slug(text: string): string
    local s = string.lower(text)
    s = string.gsub(s, "[^%w]+", "_")
    s = string.gsub(s, "^_+", "")
    s = string.gsub(s, "_+$", "")
    return s
end

-- GTA dances: the stand-in for an RDR2 emote with the same name on the Fortnite page,
-- or one of the dances by turns
local fallback_by_name = {}
local fallback_dances = {}
local function collect_dances(list)
    for _, cat in ipairs(list) do
        for _, e in ipairs(cat.emotes or {}) do
            local h = hash_of(e.hash or e.scenario)
            if h then
                local key = slug(tostring(e.label or ""))
                if fallback_by_name[key] == nil then
                    fallback_by_name[key] = h
                end
                if cat.party == true and #fallback_dances < 24 then
                    table.insert(fallback_dances, h)
                end
            end
        end
    end
end
if REQ.fn_ok and type(REQ.fn) == "table" then
    collect_dances(REQ.fn)
end
if REQ.list_ok and type(REQ.list) == "table" then
    collect_dances(REQ.list)
end

-- 1,047 emotes now: page 1 of the wheel is the "greatest hits" mix, and the rest of the
-- catalog follows in the same order it always had (RDR2 wheel order, then the Fortnite ids).
-- Sorting is stable, so every existing page keeps its relative order.
local RDR_SORTED = {}
do
    local ORDER = { "floss", "defaultdance", "orangejustice", "getgriddy", "electroswing", "takethel", "mikumiku", "dootdoot" }
    local rank = {}
    for i, id in ipairs(ORDER) do
        rank[id] = i
    end
    local head, tail = {}, {}
    for _, e in RDR do
        local r = rank[e.id]
        if r then
            head[#head + 1] = { r = r, e = e }
        else
            tail[#tail + 1] = e
        end
    end
    table.sort(head, function(a, b)
        return a.r < b.r
    end)
    for _, h in ipairs(head) do
        RDR_SORTED[#RDR_SORTED + 1] = h.e
    end
    table.move(tail, 1, #tail, #RDR_SORTED + 1, RDR_SORTED)
end

local FX_HAS: { [string]: boolean } = {}
do
    local ok, FXCAT = pcall(require, "vi_emotes_fx_catalog")
    if ok and type(FXCAT) == "table" then
        for id in pairs(FXCAT) do
            FX_HAS[id] = true
        end
    end
end

-- VISE stops a callback (and this main chunk) after 120,000 steps. With more than 1,100 emotes every
-- call in this loop counts: only what the wheel needs at once happens here, the rest (effect and
-- object marks, stand-in dances, search index) follows a few emotes per tick in vx.enrich().
local rdr_emotes = table.create(#RDR_SORTED)
for i, e in RDR_SORTED do
    local id = e.id
    local dir = RDR_DIR .. id
    rdr_emotes[i] = {
        label = e.label or id,
        id = id,
        kind = "rdr",
        pose = id,
        party = true,
        loop = e.loops ~= false,
        intro_s = e.intro_s or 0,
        loop_s = e.loop_s or 0,
        walk = e.move == true,
        walk_speed = e.move_speed or 0,
        move_pose = e.move_pose or (id .. "_move"),
        forward_only = e.forward_only ~= false,
        intro_wav = if e.intro_wav then dir .. "/intro.wav" else nil,
        loop_wav = if e.loop_wav then dir .. "/loop.wav" else nil,
        icon = dir .. "/icon.png",
        -- VI-Emotes 2.0.1 group-emote data (the builder used to drop these: every new group emote
        -- ran its leader clip alone instead of the waiting pose / partner clips / touch IK)
        group = if e.group and #e.group > 0 then e.group else nil,
        solo = if e.solo and e.solo ~= "" then e.solo else nil,
        jl_clips = e.jl_clips,
        original = e.original == true,
        icon_series = e.icon_series,
        is_new38 = e.new38,
        timed_fx = FX_HAS[id] == true, -- effects cut to the frame: always at 100 % speed
        fx = FX_HAS[id] == true,
        hash = DEFAULT_DANCE,
    }
end

local function scenario_emotes(list)
    local out = {}
    for _, cat in ipairs(list) do
        local cat_emotes = {}
        for _, e in ipairs(cat.emotes or {}) do
            local label = tostring(e.label or e.scenario or "?")
            local h = hash_of(e.hash or e.scenario)
            if h then
                table.insert(cat_emotes, {
                    label = label,
                    id = tostring(e.id or e.scenario or slug(label)),
                    kind = "scenario",
                    hash = h,
                    party = if e.party ~= nil then e.party == true else cat.party == true,
                    loop = e.loop ~= false,
                    music = e.music,
                })
            end
        end
        table.insert(out, { title = string.upper(tostring(cat.label)), emotes = cat_emotes })
    end
    return out
end

local all_emotes = {}
local pages = {}        -- { title, emotes }

local function add_pages(title: string, list)
    local count = math.max(1, math.ceil(#list / SLOTS))
    for p = 1, count do
        local slice = {}
        table.move(list, (p - 1) * SLOTS + 1, math.min(p * SLOTS, #list), 1, slice)
        table.move(slice, 1, #slice, #all_emotes + 1, all_emotes)
        if #slice > 0 then
            table.insert(pages, { title = title, emotes = slice })
        end
    end
end

-- Page titles: the wheel shows the title in the hub, so a page reads as a themed shelf
-- instead of a bare "EMOTES". The first page is the greatest-hits mix; the rest follow the
-- catalog order (RDR2 wheel order, then the Fortnite ids).
local PAGE_TITLES = {
    "EMOTE WHEEL", "DANCE FLOOR", "PARTY TRICKS", "GOOFY MOVES", "FORTNITE CLASSICS",
    "FORTNITE CLASSICS II", "FORTNITE CLASSICS III", "FORTNITE CLASSICS IV",
    "FORTNITE CLASSICS V", "FORTNITE CLASSICS VI", "FORTNITE CLASSICS VII",
    "FORTNITE CLASSICS VIII", "FORTNITE CLASSICS IX", "FORTNITE CLASSICS X",
    "FORTNITE CLASSICS XI", "FORTNITE CLASSICS XII", "FORTNITE CLASSICS XIII",
    "FORTNITE CLASSICS XIV", "FORTNITE CLASSICS XV", "FORTNITE CLASSICS XVI",
}

local function page_title(n: number): string
    return PAGE_TITLES[n] or ("EMOTES " .. tostring(n))
end

local function build_pages()
    all_emotes = {}
    pages = {}
    add_pages("EMOTES", rdr_emotes)
    -- rename the RDR2 pages in order (add_pages appended them as "EMOTES")
    local rdr_pages = math.max(1, math.ceil(#rdr_emotes / SLOTS))
    for i = 1, math.min(rdr_pages, #pages) do
        if pages[i].title == "EMOTES" then
            pages[i].title = page_title(i)
        end
    end
    if settings.extra_pages then
        for _, list in ipairs({ if REQ.fn_ok then REQ.fn else nil, if REQ.list_ok then REQ.list else nil }) do
            if type(list) == "table" then
                for _, cat in ipairs(scenario_emotes(list)) do
                    add_pages(cat.title, cat.emotes)
                end
            end
        end
    end
end

build_pages()
vise.log(TAG .. `{#all_emotes} emotes in {#pages} wheel pages`)

-- ---------------------------------------------------------------------------
-- Shared state (tick handlers write, the HUD reads)
-- ---------------------------------------------------------------------------

local ui = {
    wheel_open = false,
    page = 1,
    slot = nil :: number?,
    toast = "",
    toast_t = 0.0,
    playing = nil :: string?,
    walking = false,
    sync_count = 0,
    music_on = false,
}

local jobs = {}             -- queued work for the worker tick
local current = nil         -- emote the player is doing
local current_posed = false -- ... with its RDR2 body animation (false: a GTA dance)
local current_t = 0.0       -- seconds since it started
local last_emote = nil
local walking = false       -- walking emote: the walking version plays
local walk_phase = 0.0      -- 0..1 position inside the current emote's loop (kept across walk switches)

type GuestState = {
    posed: boolean,
    retry_pose: boolean?,
    retry_at: number?,
    frozen: boolean?,
    freeze_at: number?,
    hp: number?,
    d2: number?,
    pass: number?,
}
local guests: { [string]: GuestState } = {}
local guest_list = {}       -- same handles, in order
local injured_until: { [string]: number } = {} -- cooldown for hit/run-over NPCs so they ragdoll/die naturally
local sync_emote = nil      -- what the guests dance
local sync_on = false       -- NPC sync (Y): guests keep dancing after you stop
vx.guest_diag_t = 0      -- Party Mode diagnostics: guest summary every 5 s
vx.fallback_counts = {}
vx.stale_pending = {}  -- guests the plugin says the game stopped animating
vx.stale_stats = { forced = 0, on_screen = 0, near = 0, mid = 0, far = 0 }

local function toast(text: string)
    ui.toast = text
    ui.toast_t = 2.5
    -- the UI module keeps a short history for the last toast (shown under the title in the wheel)
    if vx.UIX and vx.UIX.note then
        pcall(vx.UIX.note, text)
    end
end

local function enqueue(job)
    if #jobs < 512 then
        table.insert(jobs, job)
    end
end

local ui_sound_cache: { [string]: string } = {}

local function ui_sound(name: string)
    if not settings.ui_sounds then
        return
    end
    local cached = ui_sound_cache[name]
    if cached then
        pcall(vise.audio.play, cached)
        return
    end
    -- the Fortnite wheel's own nav / play sounds when present, ours otherwise
    local fn_path = UI_DIR .. "fn/sfx/" .. name .. ".wav"
    local ok, played = pcall(vise.audio.play, fn_path)
    if ok and played ~= false then
        ui_sound_cache[name] = fn_path
    else
        local ui_path = UI_DIR .. name .. ".wav"
        ui_sound_cache[name] = ui_path
        pcall(vise.audio.play, ui_path)
    end
end

-- Redesigned wheel, search, HUD toast and status cards (scripts/lib/vi_emotes_ui.luau).
-- Only two fields are added to vx: the main chunk is at Luau's 200-local limit.
vx.speed = 1.0      -- emote speed of the player's own emote (0.5 .. 1.5, this session)
vx.queue = {}       -- emotes that play after the current one
vx.dj_on = false    -- Auto DJ: a new random dance every ~20 s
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
    icon_ready = function(p)
        return vx.icon_ready(p)
    end,
    get_queue = function()
        return vx.queue
    end,
    get_speed = function()
        return vx.speed
    end,
    get_options = function()
        return vx.options()
    end,
    get_extra = function()
        return REQ.extra
    end,
    get_dj = function()
        return vx.dj_on
    end,
})

-- Tell the effects module (lib/vi_emotes_fx.luau) whether effects are on. It listens for this
-- event and gates its tick + HUD draw on it, so the setting can be switched off at runtime.
local function fx_sync()
    pcall(vise.events.emit, "vi_emotes:pose", { cmd = "fx", on = if settings.fx then "1" else "0" })
end

-- ---------------------------------------------------------------------------
-- Natives (script tick only)
-- ---------------------------------------------------------------------------

vx.fx_sync = fx_sync

-- the slow part of the catalog, spread over the first ticks (see the note at rdr_emotes)
function vx.enrich()
    local dances = #fallback_dances
    for i, e in rdr_emotes do
        local id = e.id
        e.fx = e.fx or (REQ.vfx_ok and REQ.vfx.has(id))
        e.hash = fallback_by_name[slug(e.label)] or (if dances > 0 then fallback_dances[(i - 1) % dances + 1] else DEFAULT_DANCE)
        if i % 40 == 0 then
            vise.wait(0)
        end
    end
    REQ.lock.catalog_ready = true
    REQ.lock.dirty()
    vise.log(TAG .. "catalog ready")
    while true do
        -- also picks up a changed list (extra wheel pages switched on or off)
        local ok, done = pcall(vx.UIX.index_step, 25)
        vise.wait(if ok and not done then 0 else 1000)
    end
end
vise.on_tick(vx.enrich)
vx.step = 1 / 60
vx.m_age = 9

local function call(name: string, sig: string, ...)
    return pcall(vise.native.call, name, sig, ...)
end

-- Tick counter: lets the handlers of one frame share native reads (player ped, pad fallback).
-- Its own handler, so the counter keeps running even if another handler is retired by VISE.
vx.tick_n = 0
vise.on_tick(function()
    vx.tick_n += 1
end)

local function player_ped(): string?
    if vx.ped_tick == vx.tick_n then
        return vx.ped_now
    end
    local ok, ped = call("PLAYER::PLAYER_PED_ID", "->h")
    if ok and vise.native.handle_valid(ped) then
        vx.ped_now = ped
        vx.ped_tick = vx.tick_n
        return ped
    end
    return nil
end

local function exists(h: string): boolean
    local ok, r = call("ENTITY::DOES_ENTITY_EXIST", "h->b", h)
    return ok and r == true
end

local function coords(h: string): (number?, number?, number?)
    local ok, x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
    if ok then
        return x, y, z
    end
    return nil, nil, nil
end

local function heading(h: string): number
    local ok, r = call("ENTITY::GET_ENTITY_HEADING", "h->f32", h)
    if ok and type(r) == "number" and r == r then
        return r
    end
    return 0.0
end

local function flag(name: string, h: string): boolean
    local ok, r = call(name, "h->b", h)
    return ok and r == true
end

local function health(h: string): number?
    local ok, r = call("ENTITY::GET_ENTITY_HEALTH", "h->i32", h)
    if ok and type(r) == "number" then
        return r
    end
    return nil
end

local function in_vehicle(h: string, at_get_in: boolean?): boolean
    local ok, r = call("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", h, at_get_in == true, false, false)
    return ok and r == true
end

local function can_emote(h: string): boolean
    return exists(h)
        and not flag("ENTITY::IS_ENTITY_DEAD", h)
        and not in_vehicle(h)
        and not flag("PED::IS_PED_RAGDOLL", h)
        and not flag("PED::IS_PED_FALLING", h)
        and not flag("PED::IS_PED_SWIMMING", h)
        and not flag("ENTITY::IS_ENTITY_IN_AIR", h)
        and not flag("PED::IS_PED_CLIMBING", h)
        and not flag("PED::_IS_PED_CLIMBING_LADDER", h)
end

-- Levels out any residual pitch/roll tilt (e.g. from lying on a beach towel/lounger or leaning)
local function level_upright(h: string): boolean
    local ok, rx, ry = call("ENTITY::GET_ENTITY_ROTATION", "h,i32->v3", h, 2)
    if ok and type(rx) == "number" and type(ry) == "number" and (math.abs(rx) > 0.08 or math.abs(ry) > 0.08) then
        call("ENTITY::SET_ENTITY_HEADING", "h,f32->", h, heading(h))
        return true
    end
    return false
end

local function is_attached_blocking(h: string): boolean
    return flag("ENTITY::IS_ENTITY_ATTACHED_TO_ANY_VEHICLE", h)
        or flag("ENTITY::IS_ENTITY_ATTACHED_TO_ANY_PED", h)
end

local function is_in_scenario(h: string): boolean
    return flag("PED::IS_PED_USING_ANY_SCENARIO", h)
        or flag("TASK::IS_PED_ACTIVE_IN_SCENARIO", h)
end

local function can_recruit_guest(h: string): boolean
    if not exists(h)
        or flag("ENTITY::IS_ENTITY_DEAD", h)
        or in_vehicle(h)
        or is_attached_blocking(h)
        or flag("PED::IS_PED_RAGDOLL", h)
        or flag("PED::IS_PED_FALLING", h)
        or flag("PED::IS_PED_SWIMMING", h)
        or flag("PED::IS_PED_CLIMBING", h)
        or flag("PED::_IS_PED_CLIMBING_LADDER", h)
    then
        return false
    end
    -- Allow NPCs sitting/lying on chairs, benches, loungers, or scenario props even if flagged in-air.
    if flag("ENTITY::IS_ENTITY_ATTACHED_TO_ANY_OBJECT", h) or is_in_scenario(h) then
        return true
    end
    return not flag("ENTITY::IS_ENTITY_IN_AIR", h)
end

-- Disables post-pose Arm IK and Head/Camera Look-At IK while a posed emote is playing
-- so rotating the camera cannot hijack or twist the character's arms and head.
local function set_ik_enabled(h: string, on: boolean)
    call("PED::SET_PED_CAN_ARM_IK", "h,b->", h, on)
    call("PED::SET_PED_CAN_HEAD_IK", "h,b->", h, on)
    call("PED::SET_PED_CAN_USE_AUTO_CONVERSATION_LOOKAT", "h,b->", h, on)
    if not on then
        call("TASK::TASK_CLEAR_LOOK_AT", "h->", h)
    end
end

-- Re-asserted EVERY frame while a posed emote plays: GTA VI stores "no ambient / base idle /
-- gesture anims" as per-frame ped reset bits (component +0xE58, bits 16 and 35), so setting them only
-- every 0.15 s left ~8 of 9 frames open and the standing idle stances (crossed arms, hands on hips...)
-- still kicked in under the emote and twisted the arm helpers on the next switch.
function vx.hold_idle_block(h: string)
    call("PED::SET_PED_CAN_PLAY_AMBIENT_ANIMS", "h,b->", h, false)
    call("PED::SET_PED_CAN_PLAY_AMBIENT_BASE_ANIMS", "h,b->", h, false)
    call("PED::SET_PED_CAN_PLAY_GESTURE_ANIMS", "h,b->", h, false)
end

-- The standing idle stances are not "ambient anims": GTA VI drives them from two persistent ped
-- config flags (ePedScriptConfigFlags, names read from the game's own enum table):
-- 739 PCF_BlockFidgets and 903 PCF_IgnorePlayWaitStancesInPlace. Held on while a posed emote
-- plays, and put back to what they were when it ends.
vx.IDLE_CFG = { 739, 903 }
vx.idle_cfg_ped = nil
vx.idle_cfg_prev = {}

function vx.idle_cfg_restore()
    local h = vx.idle_cfg_ped
    vx.idle_cfg_ped = nil
    if h and exists(h) then
        for _, id in ipairs(vx.IDLE_CFG) do
            call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", h, id, vx.idle_cfg_prev[id] == true)
        end
    end
end

function vx.idle_cfg_hold(h: string)
    if vx.idle_cfg_ped ~= h then
        vx.idle_cfg_restore()
        vx.idle_cfg_ped = h
        for _, id in ipairs(vx.IDLE_CFG) do
            local ok, v = call("PED::GET_PED_CONFIG_FLAG", "h,i32->b", h, id)
            vx.idle_cfg_prev[id] = ok and v == true
        end
    end
    for _, id in ipairs(vx.IDLE_CFG) do
        call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", h, id, true)
    end
end

-- Disables GTA VI ambient/fidget/gesture idle overlays on the player during posed emotes
-- so standing idle fidgets (after ~10-15s) never distort shoulder/forearm helper channels.
local function set_player_anim_lock(h: string, locked: boolean)
    call("PED::SET_PED_CAN_PLAY_AMBIENT_ANIMS", "h,b->", h, not locked)
    call("PED::SET_PED_CAN_PLAY_AMBIENT_BASE_ANIMS", "h,b->", h, not locked)
    call("PED::SET_PED_CAN_PLAY_GESTURE_ANIMS", "h,b->", h, not locked)
    if locked then
        call("PED::_RESET_PED_GESTURE_ANIMS", "h->", h)
        call("TASK::CLEAR_PED_SECONDARY_TASK", "h->", h)
    end
end

-- what ends the player's emote besides can_emote: fighting, shooting, jumping, climbing
local function busy(h: string): boolean
    return flag("PED::IS_PED_IN_MELEE_COMBAT", h)
        or flag("PED::IS_PED_SHOOTING", h)
        or flag("PED::IS_PED_JUMPING", h)
        or flag("PED::IS_PED_CLIMBING", h)
end

local function start_scenario(ped: string, hash: number): boolean
    local ok = call(
        "TASK::TASK_START_SCENARIO_IN_PLACE_HASH",
        "h,u32,i32,b,u32,f32,b->",
        ped, hash, -1, true, 0, heading(ped), false
    )
    return ok
end

local function clear_tasks(ped: string, immediate: boolean)
    if immediate then
        call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, false, false)
    else
        call("TASK::CLEAR_PED_TASKS", "h,b,b->", ped, false, false)
    end
end

local walk_mbr: number? = nil
local walk_rate_ov = 1.0

local function move_blend_for_speed(ped: string, speed: number): number
    local target = if speed > 0.05 then speed else WALK_SPEED
    local ok, mbr = call("PED::_PED_GET_MOVE_BLEND_RATIO_FOR_SPEED", "h,f32->f32", ped, target)
    if ok and type(mbr) == "number" and mbr == mbr and mbr > 0.05 and mbr <= 3.0 then
        return math.clamp(mbr, 1.0, 2.65)
    end
    return math.clamp(target / WALK_SPEED, 1.0, 2.60)
end

local function clear_walk(ped: string)
    call("PED::_CLEAR_PED_MAX_MOVE_BLEND_RATIO", "h->", ped)
    call("PED::_CLEAR_PED_MOVE_RATE_OVERRIDE", "h->", ped)
    call("PED::SET_PED_MOVE_RATE_OVERRIDE", "h,f32->", ped, 1.0)
    walk_mbr = nil
    walk_rate_ov = 1.0
end

local function prime_walk(ped: string, target_speed: number)
    local spd = if target_speed > 0.05 then target_speed else WALK_SPEED
    if spd <= WALK_SPEED then
        -- Keep full walk gait (1.0) so RAGE's step-up and slope locomotion stays smooth on
        -- uneven surfaces, and scale ground pace once via a constant move rate override.
        walk_mbr = 1.0
        walk_rate_ov = math.clamp(spd / WALK_SPEED, 0.45, 1.0)
    else
        -- Above walk speed: let RAGE's exact blend ratio set the jog pace with neutral 1.0 rate
        -- so ground speed matches the emote without double-scaling or speeding up the dance.
        walk_mbr = move_blend_for_speed(ped, spd)
        walk_rate_ov = 1.0
    end
    call("PED::SET_PED_MAX_MOVE_BLEND_RATIO", "h,f32->", ped, walk_mbr :: number)
    call("PED::SET_PED_MOVE_RATE_OVERRIDE", "h,f32->", ped, walk_rate_ov)
end

local function time_scale(v: number)
    call("MISC::SET_TIME_SCALE", "f32->", v)
end

-- GET_PED_NEARBY_PEDS writes a pointer to a managed script array:
-- +0x10 element count, +0x28 the 16-byte entity handles.
local function nearby_peds(ped: string): { string }
    local out = {}
    local cell = buffer.create(64)
    local ok = call("PED::GET_PED_NEARBY_PEDS", "h,buf,i32->", ped, cell, -1)
    if not ok then
        return out
    end
    local lo = buffer.readu32(cell, 0)
    local hi = buffer.readu32(cell, 4)
    local addr = hi * 4294967296 + lo
    if addr < 0x10000 then
        return out
    end
    local header = vise.memory.read(addr, 0x30)
    if not header then
        return out
    end
    local count = buffer.readu32(header, 0x10)
    if buffer.readu32(header, 0x14) ~= 0 or count == 0 or count > 512 then
        return out
    end
    local items = vise.memory.read(addr + 0x28, count * 16)
    if not items then
        return out
    end
    for i = 0, count - 1 do
        local h = buffer.readstring(items, i * 16, 16)
        if vise.native.handle_valid(h) then
            table.insert(out, h)
        end
    end
    return out
end

-- ---------------------------------------------------------------------------
-- Body animations: the vi-emotes-pose.asi plugin
-- ---------------------------------------------------------------------------

local pose = {
    ready = false,          -- the plugin answered
    music_ready = false,    -- v1.0.3+: built-in XAudio2 pausable music player
    hello_t = 0.0,
    hellos = 0,
}

local game_paused = false
local plugin_paused = false
local resume_grace_t = 0.0

local function is_game_paused(): boolean
    return game_paused or plugin_paused
end

local function set_pause_state(p: boolean)
    if game_paused == p then
        return
    end
    game_paused = p
    pcall(vise.events.emit, "vi_emotes:pose", { cmd = "pause", paused = if p then "1" else "0" })
end

vx.HEX = {}
for i = 0, 255 do
    vx.HEX[string.char(i)] = string.format("%02x", i)
end
vx.UNHEX = {} -- a table instead of a function: hundreds of handles arrive at once
for i = 0, 255 do
    vx.UNHEX[string.format("%02x", i)] = string.char(i)
    vx.UNHEX[string.format("%02X", i)] = string.char(i)
end
local function hex_handle(h: string): string
    return (string.gsub(h, "[%z\1-\255]", vx.HEX))
end

local function pose_usable(emote): boolean
    return emote ~= nil and emote.pose ~= nil and settings.use_pose and pose.ready
end

local function pose_play(ped: string, clip: string, opts: { [string]: string }?)
    if #ped ~= 16 then
        return
    end
    local msg = { cmd = "play", clip = clip, ped = hex_handle(ped) }
    if opts then
        for k, v in pairs(opts) do
            msg[k] = v
        end
    end
    pcall(vise.events.emit, "vi_emotes:pose", msg)
end

local function pose_stop(ped: string?)
    if ped and #ped == 16 then
        pcall(vise.events.emit, "vi_emotes:pose", { cmd = "stop", ped = hex_handle(ped) })
    elseif not ped then
        pcall(vise.events.emit, "vi_emotes:pose", { cmd = "stop" })
    end
end

-- Emote speed (- / + in the wheel). It is for dancing alone on the spot: walking emotes would slide,
-- and NPC sync, group emotes and frame-timed effects need everyone on the same clock, so those
-- always run at 100 %. The music keeps its own tempo.
function vx.speed_now(): number
    local e = current
    if not e or not current_posed or e.walk or e.group or e.timed_fx or sync_on or #guest_list > 0 then
        return 1.0
    end
    return vx.speed
end

function vx.speed_tick(ped: string, step: number)
    local want = vx.speed_now()
    if vx.speed_ped ~= ped or vx.speed_sent ~= want then
        vx.speed_ped, vx.speed_sent = ped, want
        vx.speed_again = 0.3
    elseif vx.speed_again then
        -- once more a moment later: a clip that was still loading had no slot for the first one
        vx.speed_again -= step
        if vx.speed_again > 0 then
            return
        end
        vx.speed_again = nil
    else
        return
    end
    pcall(vise.events.emit, "vi_emotes:pose", { cmd = "rate", ped = hex_handle(ped), rate = string.format("%.2f", want) })
end

function vx.set_speed(delta: number)
    vx.speed = math.floor(math.clamp(vx.speed + delta, 0.5, 1.5) * 10 + 0.5) / 10
    ui_sound("nav")
    toast(`Emote speed: {math.floor(vx.speed * 100 + 0.5)}%`)
end

-- newest first, no doubles; saved with the next settled settings write, not on the frame it starts
function vx.remember(id: string?)
    if type(id) ~= "string" or id == "" then
        return
    end
    local list = { id }
    for _, old in ipairs(settings.recent) do
        if old ~= id and #list < 24 then
            list[#list + 1] = old
        end
    end
    settings.recent = list
    settings.plays[id] = math.min(99999, (settings.plays[id] or 0) + 1)
    REQ.lock.dirty()
    vx.vol_save_t = 1.5
end

function vx.boost_label(): string
    return `FPS booster: {settings.boost}  (press to switch)`
end

function vx.next_boost()
    local modes = { "OFF", "AUTO", "LIGHT", "STRONG" }
    settings.boost = modes[(table.find(modes, settings.boost) or 1) % #modes + 1]
    save_settings()
    vx.extra_sync()
    ui_sound("nav")
    toast("FPS booster: " .. settings.boost)
    if vx.boost_relabel then
        vx.boost_relabel()
    end
end

-- the settings panel of the wheel (O, or click SETTINGS): { id, label, toggle, on } or { id, label, value }
vx.OPTIONS = {
    { id = "fx", label = "Effects", toggle = true },
    { id = "fx_amount", label = "Effect amount", list = { "LOW", "MEDIUM", "HIGH" } },
    { id = "music", label = "Emote music", toggle = true },
    { id = "ui_sounds", label = "Wheel sounds", toggle = true },
    { id = "party_auto", label = "NPCs join by themselves", toggle = true },
    { id = "lock_rotation", label = "Keep facing direction", toggle = true },
    { id = "slow_wheel", label = "Slow motion in the wheel", toggle = true },
    { id = "boost", label = "FPS booster", list = { "OFF", "AUTO", "LIGHT", "STRONG" } },
    { id = "boost_target", label = "FPS target", list = { 30, 45, 60, 90, 120 } },
    { id = "dance_cam", label = "Dance camera", list = { "OFF", "ORBIT", "FRONT" } },
    { id = "quick_keys", label = "Quick emotes on numpad 1-8", toggle = true },
    { id = "wheel_style", label = "Wheel style", list = { "FORTNITE", "CLASSIC" } },
}
function vx.options()
    for _, o in ipairs(vx.OPTIONS) do
        if o.toggle then
            o.on = settings[o.id] == true
        else
            o.value = tostring(settings[o.id])
        end
    end
    return vx.OPTIONS
end
function vx.set_option(id: string, delta: number)
    for _, o in ipairs(vx.OPTIONS) do
        if o.id == id then
            if o.toggle then
                settings[id] = not settings[id]
            else
                local i = table.find(o.list, settings[id]) or 1
                settings[id] = o.list[(i - 1 + (if delta < 0 then -1 else 1)) % #o.list + 1]
            end
            save_settings()
            ui_sound("nav")
            if id == "fx" then
                vx.fx_sync()
            elseif id == "music" then
                if not settings.music then
                    enqueue({ kind = "music_off" })
                end
            elseif id == "slow_wheel" then
                enqueue({ kind = "time", scale = if settings.slow_wheel then 0.3 else 1.0 })
            elseif id == "dance_cam" then
                toast("Dance camera: " .. settings.dance_cam)
            elseif id == "boost" or id == "boost_target" then
                vx.extra_sync()
            end
            if vx.menu_refresh then
                vx.menu_refresh(id)
            end
            return
        end
    end
end

function vx.toggle_dj()
    vx.dj_on = not vx.dj_on
    ui_sound("nav")
    toast(if vx.dj_on then "Auto DJ: ON" else "Auto DJ: OFF")
    if vx.dj_on and not current then
        local e = vx.UIX.random(true, nil)
        if e then
            enqueue({ kind = "play", emote = e, dj = true })
        end
    end
end

local function tick_walk(ped: string, emote, is_walking: boolean)
    local spd = if emote.walk_speed and emote.walk_speed > 0.05 then emote.walk_speed else WALK_SPEED
    if not walk_mbr then
        prime_walk(ped, spd)
    end
    call("PED::SET_PED_MAX_MOVE_BLEND_RATIO", "h,f32->", ped, walk_mbr :: number)
    if is_walking then
        -- Constant move rate keeps slopes/stairs/sand smooth; clip playback stays 1.0x (on beat).
        call("PED::SET_PED_MOVE_RATE_OVERRIDE", "h,f32->", ped, walk_rate_ov)
    end
end

-- ---------------------------------------------------------------------------
-- Music: intro once, then the loop, heard from where the player (or the party) is
-- ---------------------------------------------------------------------------

local music = {
    id = nil :: number?,
    plugin = false,         -- true when played via vi-emotes-pose.asi XAudio2 (supports pause/resume)
    last_vol = -1.0,
    path = nil :: string?,  -- playing now
    next = nil :: string?,  -- after it ends (the loop)
    emote = nil,
    anchor = nil :: { number }?, -- a fixed place (NPC sync after you left) instead of the player
}
local missing_music = {}    -- [path] = true when play_at refused the file

local function music_paths(emote): { string }
    if emote.kind == "rdr" then
        local out = {}
        if emote.intro_wav then
            table.insert(out, emote.intro_wav)
        end
        if emote.loop_wav then
            table.insert(out, emote.loop_wav)
        end
        return out
    end
    if type(emote.music) == "string" and emote.music ~= "" then
        return { emote.music }
    end
    local paths = { MUSIC_DIR .. emote.id .. ".opus", MUSIC_DIR .. emote.id .. ".wav" }
    if emote.party then
        table.insert(paths, MUSIC_DIR .. "_ballo.opus")
        table.insert(paths, MUSIC_DIR .. "_ballo.wav")
    end
    return paths
end

local function music_stop()
    if music.plugin then
        pcall(vise.events.emit, "vi_emotes:pose", { cmd = "music_stop" })
        music.plugin = false
        music.last_vol = -1.0
    end
    if music.id then
        pcall(vise.audio.stop, music.id)
    end
    music.id = nil
    music.path = nil
    music.next = nil
    music.emote = nil
    music.anchor = nil
    ui.music_on = false
end

local function music_play(path: string, x: number, y: number, z: number): boolean
    if missing_music[path] then
        return false
    end
    local ok, id = pcall(vise.audio.play_at, path, x, y, z + 0.8,
        { near = 4, far = 45, volume = math.max(0.001, settings.music_volume * MUSIC_GAIN) })
    if ok and id then
        music.id = id
        music.path = path
        music.last_vol = settings.music_volume * MUSIC_GAIN
        ui.music_on = true
        vise.log(TAG .. "music: " .. path)
        return true
    end
    missing_music[path] = true
    return false
end

local function music_start(emote, x: number, y: number, z: number)
    music_stop()
    if not settings.music then
        return
    end
    music.emote = emote
    if emote.kind == "rdr" and pose.music_ready and (emote.intro_wav or emote.loop_wav) then
        local vol = settings.music_volume * MUSIC_GAIN
        music.plugin = true
        music.last_vol = vol
        music.path = emote.intro_wav or emote.loop_wav
        ui.music_on = true
        local imported = string.sub(emote.id or "", 1, 3) == "fn_" or emote.original == true
        pcall(vise.events.emit, "vi_emotes:pose", {
            cmd = "music_play",
            intro = emote.intro_wav or "",
            loop = emote.loop_wav or "",
            loop_flag = if emote.loop then "1" else "0",
            gapless = if imported then "1" else "0",
            vol = string.format("%.3f", vol),
        })
        vise.log(TAG .. "music: " .. tostring(music.path))
        return
    end
    local paths = music_paths(emote)
    if emote.kind == "rdr" then
        -- intro, then the loop over and over (the loop alone when there is no intro)
        if emote.intro_wav and emote.loop_wav then
            if music_play(emote.intro_wav, x, y, z) then
                music.next = emote.loop_wav
                return
            end
        end
        local loop = emote.loop_wav or emote.intro_wav
        if loop and music_play(loop, x, y, z) then
            music.next = loop
        end
        return
    end
    for _, path in ipairs(paths) do
        if music_play(path, x, y, z) then
            music.next = path
            return
        end
    end
end

local function music_tick(ped: string?)
    -- No emote, no music: do not pay two native calls every single frame for a listener that
    -- nothing is playing through. (The listener is refreshed on the frame the music starts.)
    if not music.emote then
        return
    end
    -- the plugin's player only needs the distance now and then, not four natives every frame
    if music.plugin and vx.tick_n % 4 ~= 0 then
        return
    end
    local okc, cx, cy, cz = call("CAMERA::GET_FINAL_RENDERED_CAM_COORD", "->v3")
    local okr, _, _, ch = call("CAMERA::GET_FINAL_RENDERED_CAM_ROT", "i32->v3", 2)
    if okc and okr then
        pcall(vise.audio.listener, cx, cy, cz, ch)
    end
    local x, y, z
    if music.anchor then
        x, y, z = music.anchor[1], music.anchor[2], music.anchor[3]
    elseif ped then
        x, y, z = coords(ped)
    end
    if not x then
        return
    end
    if music.plugin then
        local atten = 1.0
        if okc and cx then
            local dx, dy, dz = (x :: number) - (cx :: number), (y :: number) - (cy :: number), ((z :: number) + 0.8) - (cz :: number)
            local dist = math.sqrt(dx * dx + dy * dy + dz * dz)
            if dist > 4.0 then
                atten = math.clamp(1.0 - (dist - 4.0) / 41.0, 0.0, 1.0)
                atten = atten * atten
            end
        end
        local vol = settings.music_volume * MUSIC_GAIN * atten
        -- only resend when the level really moved: every event is a JSON round trip on the
        -- script thread and walking in and out of the 4 m radius used to send one every frame
        if math.abs(vol - music.last_vol) > 0.04 then
            music.last_vol = vol
            pcall(vise.events.emit, "vi_emotes:pose", { cmd = "music_vol", vol = string.format("%.3f", vol) })
        end
        return
    end
    local ok, still = false, false
    if music.id then
        ok, still = pcall(vise.audio.playing, music.id)
    end
    if ok and still then
        local want_vol = settings.music_volume * MUSIC_GAIN
        if music.path and math.abs(want_vol - music.last_vol) > 0.005 then
            -- play_at has no live volume setter: restart the current track at the new volume
            local path, old_id = music.path, music.id
            music.id = nil
            if old_id then
                pcall(vise.audio.stop, old_id)
            end
            music_play(path, x, y :: number, z :: number)
        else
            pcall(vise.audio.move, music.id, x, y :: number, (z :: number) + 0.8)
        end
    elseif music.next then
        -- the intro (or the loop) ended: the loop again
        local nxt = music.next :: string
        music.id = nil
        if not music_play(nxt, x, y :: number, z :: number) then
            music.next = nil
            ui.music_on = false
        end
    end
end

-- ---------------------------------------------------------------------------
-- NPC sync
-- ---------------------------------------------------------------------------

if REQ.extra then
    REQ.extra.attach({ call = call })
end

-- the settings of the FPS booster
function vx.extra_sync()
    if REQ.extra then
        REQ.extra.boost, REQ.extra.target = settings.boost, settings.boost_target
    end
end

local function lock_guest_state(h: string, on: boolean, posed: boolean?)
    call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", h, on)
    call("PED::SET_PED_KEEP_TASK", "h,b->", h, on)
    call("PED::SET_PED_CAN_RAGDOLL_FROM_PLAYER_IMPACT", "h,b->", h, not on)
    if on then
        call("PED::SET_PED_ALERTNESS", "h,i32->", h, 0)
        if posed ~= false then
            call("PED::SET_PED_CAN_PLAY_AMBIENT_ANIMS", "h,b->", h, false)
            call("PED::SET_PED_CAN_PLAY_AMBIENT_BASE_ANIMS", "h,b->", h, false)
        end
    else
        call("PED::SET_PED_CAN_PLAY_AMBIENT_ANIMS", "h,b->", h, true)
        call("PED::SET_PED_CAN_PLAY_AMBIENT_BASE_ANIMS", "h,b->", h, true)
    end
end

local function start_on_guest(h: string, emote): (boolean, boolean)
    if pose_usable(emote) then
        call("TASK::TASK_STAND_STILL", "h,i32->", h, -1)
        set_ik_enabled(h, false)
        pose_play(h, emote.pose, { sync = "1" })
        return true, true
    end
    return start_scenario(h, emote.hash or DEFAULT_DANCE), false
end

local function release_guest(h: string)
    local g = guests[h]
    if g and g.posed then
        pose_stop(h)
    end
    if exists(h) then
        call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, false)
        set_ik_enabled(h, true)
        if not flag("ENTITY::IS_ENTITY_DEAD", h) and not flag("PED::IS_PED_RAGDOLL", h) and not in_vehicle(h) then
            clear_tasks(h, false)
        end
        lock_guest_state(h, false, true)
    end
end

local pool_peds: { string } = {}
local pool_peds_seen: { [string]: boolean } = {}
local last_sync_logged = -1

local function yield_tick()
    if type(vise.wait) == "function" then
        vise.wait(0)
    end
end

vx.guard_errors = 0
function vx.guarded(what: string, fn: (...any) -> ...any, ...: any)
    local ok, err = pcall(fn, ...)
    if not ok then
        vx.guard_errors += 1
        if vx.guard_errors <= 5 or vx.guard_errors % 100 == 0 then
            vise.log(TAG .. `{what} failed (#{vx.guard_errors}): ` .. string.sub(tostring(err), 1, 160))
        end
    end
end

local function has_user_job(): boolean
    for _, j in ipairs(jobs) do
        if j.kind ~= "fallback" then
            return true
        end
    end
    return false
end

local function end_sync(allow_yield: boolean?)
    local to_release = guest_list
    local posed_map: { [string]: boolean } = {}
    for _, h in ipairs(to_release) do
        local g = guests[h]
        if g and g.posed then
            posed_map[h] = true
        end
    end
    guests = {}
    guest_list = {}
    injured_until = {}
    sync_emote = nil
    sync_on = false
    ui.sync_count = 0
    last_sync_logged = -1

    for idx, h in ipairs(to_release) do
        if not guests[h] then
            if posed_map[h] then
                pose_stop(h)
            end
            if exists(h) then
                call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, false)
                set_ik_enabled(h, true)
                if not flag("ENTITY::IS_ENTITY_DEAD", h) and not flag("PED::IS_PED_RAGDOLL", h) and not in_vehicle(h) then
                    clear_tasks(h, false)
                end
                lock_guest_state(h, false, true)
            end
        end
        if allow_yield and idx % 30 == 0 then
            yield_tick()
        end
    end
end

local function all_world_peds(ped: string, px: number, py: number, pz: number): { string }
    if pose.ready and #ped == 16 then
        pcall(vise.events.emit, "vi_emotes:pose", {
            cmd = "scan_peds",
            ped = hex_handle(ped),
            x = string.format("%.2f", px),
            y = string.format("%.2f", py),
            z = string.format("%.2f", pz),
            r = tostring(settings.sync_radius),
        })
    end
    local out = {}
    local seen: { [string]: boolean } = {}
    for _, h in ipairs(pool_peds) do
        if not seen[h] then
            seen[h] = true
            table.insert(out, h)
        end
    end
    for _, h in ipairs(nearby_peds(ped)) do
        if not seen[h] then
            seen[h] = true
            table.insert(out, h)
        end
    end
    return out
end

local sync_clock = 0.0
local recruit_t = 0.0

-- Changes the dance at the end of a loop, 20 s or a little more after it started
function vx.dj_tick()
    local e = current
    if not vx.dj_on or not e or ui.wheel_open or not e.loop or e.group or walking or vx.conga_emote or #jobs > 0 then
        return
    end
    local loop = if e.loop_s and e.loop_s > 0.5 then e.loop_s else 10.0
    local due = (e.intro_s or 0) + math.max(1, math.ceil(20.0 / loop)) * loop
    if current_t < math.min(due, 45.0) or sync_clock < (vx.dj_retry or 0) then
        return
    end
    vx.dj_retry = sync_clock + 2.0 -- if the change is refused, do not ask again every frame
    local nxt = vx.UIX.random(true, e)
    if nxt then
        enqueue({ kind = "play", emote = nxt, dj = true })
    end
end

-- "Play next": the queue goes on at the end of a loop, but every emote gets at least 6 seconds
function vx.enqueue_emote(e)
    if #vx.queue >= 12 then
        toast("The queue is full")
        return
    end
    if not current then
        enqueue({ kind = "play", emote = e })
        toast(e.label)
        return
    end
    vx.queue[#vx.queue + 1] = e
    ui_sound("nav")
    toast(`Next: {e.label} ({#vx.queue} waiting)`)
end
function vx.queue_tick()
    local e = current
    if #vx.queue == 0 or not e or not e.loop or walking or vx.conga_emote or vx.group_waiting or #jobs > 0 then
        return false
    end
    local loop = if e.loop_s and e.loop_s > 0.5 then e.loop_s else 8.0
    local due = (e.intro_s or 0) + math.max(1, math.ceil(6.0 / loop)) * loop
    if vx.queue_for ~= e or vx.queue_n ~= #vx.queue then
        -- added late in a long emote: wait for the end of the round that runs now
        vx.queue_for, vx.queue_n = e, #vx.queue
        local round = math.ceil(math.max(0.01, current_t - (e.intro_s or 0)) / loop)
        vx.queue_due = math.max(due, (e.intro_s or 0) + round * loop)
    end
    if current_t < vx.queue_due then
        return true
    end
    enqueue({ kind = "play", emote = table.remove(vx.queue, 1), keep_queue = true })
    return true
end

-- Returns true if the NPC was hit by a vehicle, took damage, ragdolled, or died:
-- in all of these cases they must be immediately unfrozen & released so they can be run over / die naturally.
local function guest_hurt_or_dead(h: string, g: GuestState?): boolean
    if flag("ENTITY::IS_ENTITY_DEAD", h)
        or flag("PED::IS_PED_RAGDOLL", h)
        or flag("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ANY_VEHICLE", h)
    then
        return true
    end
    local hp = health(h)
    if hp ~= nil and g ~= nil and g.hp ~= nil and hp < (g.hp :: number) - 1 then
        return true
    end
    return false
end

local function can_keep_guest(h: string, g: GuestState?, light: boolean?): (boolean, boolean)
    if not exists(h) then
        return false, false
    end
    if guest_hurt_or_dead(h, g) then
        return false, true
    end
    if light then
        return true, false
    end
    if in_vehicle(h) or is_attached_blocking(h) or flag("PED::IS_PED_SWIMMING", h) then
        return false, false
    end
    return true, false
end

local function guest_broke_state(h: string, g: GuestState): boolean
    if flag("ENTITY::IS_ENTITY_ATTACHED_TO_ANY_OBJECT", h)
        or flag("PED::IS_PED_FLEEING", h)
        or flag("PED::IS_PED_IN_MELEE_COMBAT", h)
        or flag("PED::IS_PED_SHOOTING", h)
        or flag("PED::IS_PED_RUNNING_MOBILE_PHONE_TASK", h)
        or flag("TASK::IS_PED_RUNNING_TASK_ITEM_INTERACTION", h)
        or flag("TASK::IS_PED_WALKING", h)
        or flag("TASK::IS_PED_RUNNING", h)
        or flag("TASK::IS_PED_SPRINTING", h)
    then
        return true
    end
    if g.posed and is_in_scenario(h) then
        return true
    end
    return false
end

local function enforce_guest_lock(h: string, g: GuestState)
    if flag("ENTITY::IS_ENTITY_ATTACHED_TO_ANY_OBJECT", h) then
        call("ENTITY::DETACH_ENTITY", "h,b,b->", h, true, true)
    end
    if g.posed and is_in_scenario(h) then
        call("PED::SET_PED_SHOULD_PLAY_IMMEDIATE_SCENARIO_EXIT", "h->", h)
    end
    lock_guest_state(h, true, g.posed)
    call("TASK::CLEAR_PED_SECONDARY_TASK", "h->", h)
    clear_tasks(h, true)
    level_upright(h)
    call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", h, 0.0, 0.0, 0.0)
    if g.frozen then
        call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, true)
    end
    if g.posed then
        call("TASK::TASK_STAND_STILL", "h,i32->", h, -1)
        set_ik_enabled(h, false)
    elseif sync_emote then
        start_scenario(h, sync_emote.hash or DEFAULT_DANCE)
    end
end

-- ---------------------------------------------------------------------------
-- Group emotes (Fortnite group emotes, e.g. You Never Can Tell): the people closest to the player,
-- within GROUP_RADIUS, take the other roles. Each role has its own clip and its place around the
-- player (Fortnite's GroupEmotePositionOffset: x right, y forward, metres, yaw added to the player's
-- heading), and plays in time with the player's clip (sync_clip). They stop with the player's emote.
-- ---------------------------------------------------------------------------

vx.GROUP_RADIUS = 3.0
vx.CONGA_RADIUS = 4.5 -- Conga Line: people you walk past a bit farther away join too
vx.partners = {}       -- [handle] = { role, frozen, freeze_at, hp }
vx.partner_list = {}
vx.partner_emote = nil

function vx.hand_ik_send(h: string, side: string, dr: number, df: number, dz: number, w: number)
    if not pose.ready or #h ~= 16 then
        return
    end
    pcall(vise.events.emit, "vi_emotes:pose", {
        cmd = "hand_ik",
        ped = hex_handle(h),
        side = side,
        dx = string.format("%.4f", dr),
        dy = string.format("%.4f", df),
        dz = string.format("%.4f", dz),
        w = string.format("%.3f", w),
    })
end

function vx.hand_ik_clear(h: string?)
    if not h or not pose.ready or #h ~= 16 then
        return
    end
    pcall(vise.events.emit, "vi_emotes:pose", {
        cmd = "hand_ik",
        ped = hex_handle(h),
        side = "B",
        dx = "0",
        dy = "0",
        dz = "0",
        w = "0",
    })
end

function vx.bone_side(name: string?): string?
    if type(name) ~= "string" then
        return nil
    end
    if string.find(name, "_L_", 1, true) then
        return "L"
    end
    if string.find(name, "_R_", 1, true) then
        return "R"
    end
    return nil
end

function vx.ped_basis(h: string, ffx: number, ffy: number): (number, number, number, number)
    local okf, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", h)
    if okf and type(fx) == "number" and type(fy) == "number" and fx * fx + fy * fy >= 0.25 then
        local fl = math.sqrt(fx * fx + fy * fy)
        fx, fy = fx / fl, fy / fl
        return fx, fy, fy, -fx
    end
    return ffx, ffy, ffy, -ffx
end

function vx.partner_free(h: string)
    vx.hand_ik_clear(h)
    pose_stop(h)
    if exists(h) then
        call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, false)
        set_ik_enabled(h, true)
        if not flag("ENTITY::IS_ENTITY_DEAD", h) and not flag("PED::IS_PED_RAGDOLL", h) and not in_vehicle(h) then
            clear_tasks(h, false)
        end
        lock_guest_state(h, false, true)
    end
end

-- puts a partner on its spot (x, y on the player's floor, facing set by its role); true when it took
function vx.partner_place(h: string, p): boolean
    call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, false)
    local ok = call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", h, p.tx, p.ty, p.tz, false, false, false, 0.0)
    local gx, gy = coords(h)
    if not ok or not gx or (gx - p.tx) ^ 2 + ((gy :: number) - p.ty) ^ 2 > 0.04 then
        call("ENTITY::SET_ENTITY_COORDS", "h,v3,b,b,b,f32->", h, p.tx, p.ty, p.tz, false, false, false, 0.0)
        gx, gy = coords(h)
    end
    call("ENTITY::SET_ENTITY_HEADING", "h,f32->", h, p.heading)
    call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", h, 0.0, 0.0, 0.0)
    if p.frozen then
        call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, true)
    end
    return gx ~= nil and (gx - p.tx) ^ 2 + ((gy :: number) - p.ty) ^ 2 <= 0.04
end

-- how far a partner is from its spot: metres (horizontal), degrees
function vx.partner_error(h: string, p): (number, number)
    local gx, gy = coords(h)
    if not gx then
        return 999, 0
    end
    local d = math.sqrt((gx - p.tx) ^ 2 + ((gy :: number) - p.ty) ^ 2)
    local dh = (heading(h) - p.heading + 3 * math.pi) % (2 * math.pi) - math.pi -- radians (GTA VI)
    return d, math.deg(dh)
end

vx.probe_results = {}
vx.probe_gen = 0

function vx.group_release()
    local list = vx.partner_list
    vx.partner_list = {}
    vx.partners = {}
    vx.partner_emote = nil
    vx.group_fr = nil
    vx.group_moving = false
    vx.group_settle_until = 0
    vx.trail = nil
    vx.group_player_clip = nil
    vx.group_jl_dir = nil
    table.clear(vx.touch_learn)
    table.clear(vx.probe_results)
    vx.hand_ik_clear(player_ped())
    for _, h in ipairs(list) do
        vx.partner_free(h)
    end
end

function vx.group_drop(h: string)
    if not vx.partners[h] then
        return
    end
    vx.partners[h] = nil
    local kept = {}
    for _, ph in ipairs(vx.partner_list) do
        if ph ~= h then
            table.insert(kept, ph)
        end
    end
    vx.partner_list = kept
    vx.partner_free(h)
end

-- people standing within GROUP_RADIUS of the player (same floor), closest first
function vx.group_candidates(ped: string, px: number, py: number, pz: number)
    local out = {}
    local seen: { [string]: boolean } = {}
    local rad = if vx.conga_emote then vx.CONGA_RADIUS else vx.GROUP_RADIUS
    local r2 = rad * rad
    local function consider(h: string)
        if seen[h] or h == ped then
            return
        end
        seen[h] = true
        local x, y, z = coords(h)
        if not x then
            return
        end
        local dx, dy, dz = x - px, (y :: number) - py, (z :: number) - pz
        local d2 = dx * dx + dy * dy
        if d2 > r2 or math.abs(dz) > 1.5 then
            return
        end
        if flag("PED::IS_PED_A_PLAYER", h) or not flag("PED::IS_PED_HUMAN", h) or not can_recruit_guest(h) then
            return
        end
        table.insert(out, { h = h, d2 = d2 })
    end
    for _, h in ipairs(nearby_peds(ped)) do
        consider(h)
    end
    if vx.conga_emote or #vx.partner_list >= 6 then
        -- the game's nearby list holds only the ~16 closest peds: with a long line they are all partners
        -- and nobody new was ever found (the Conga Line stopped growing at 16). The plugin's scan is
        -- sorted by distance: its first 64 are enough
        vx.scan_clock = sync_clock
        local w = all_world_peds(ped, px, py, pz)
        for i = 1, math.min(#w, 64) do
            consider(w[i])
        end
    end
    for _, h in ipairs(guest_list) do
        consider(h)
    end
    table.sort(out, function(a, b)
        return a.d2 < b.d2
    end)
    return out
end

-- world position of a ped bone by name (nil when the game does not give it)
function vx.bone_at(h: string, name: string): (number?, number?, number?)
    local okb, b = call("PED::GET_PED_BONE_INDEX", "h,u32->i32", h, vise.joaat(name))
    if not okb or type(b) ~= "number" or b < 0 then
        return nil
    end
    local ok, x, y, z = call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", h, b)
    if not ok or type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" or (x == 0 and y == 0 and z == 0) then
        return nil
    end
    return x, y, z
end

-- a ped's body size and how high its origin sits above its feet. Size = leg length (thigh->calf->foot,
-- the same in any pose) over the 0.86 m reference, clamped like the pose plugin scales the dance's root
-- motion, so the group spacing grows and shrinks with the bodies (nobody is stretched).
function vx.ped_size(h: string): (number, number?)
    local legs, n = 0, 0
    local foot_z = nil
    for _, side in ipairs({ "L", "R" }) do
        local tx, ty, tz = vx.bone_at(h, `SKEL_{side}_Thigh`)
        local cx, cy, cz = vx.bone_at(h, `SKEL_{side}_Calf`)
        local fx, fy, fz = vx.bone_at(h, `SKEL_{side}_Foot`)
        if tx and cx and fx then
            local a = math.sqrt((tx - cx) ^ 2 + ((ty :: number) - (cy :: number)) ^ 2 + ((tz :: number) - (cz :: number)) ^ 2)
            local b = math.sqrt((cx - fx) ^ 2 + ((cy :: number) - (fy :: number)) ^ 2 + ((cz :: number) - (fz :: number)) ^ 2)
            if a + b > 0.35 and a + b < 1.5 then
                legs += a + b
                n += 1
            end
        end
        if fz then
            foot_z = if foot_z then math.min(foot_z, fz :: number) else fz
        end
    end
    local size = if n > 0 then math.clamp(legs / n / 0.86, 0.7, 1.3) else 1.0
    local _, _, oz = coords(h)
    local drop = if oz and foot_z then (oz :: number) - (foot_z :: number) else nil
    return size, drop
end

function vx.shoulder_z(h: string): number?
    local _, _, lz = vx.bone_at(h, "SKEL_L_UpperArm")
    local _, _, rz = vx.bone_at(h, "SKEL_R_UpperArm")
    if lz and rz then
        return ((lz :: number) + (rz :: number)) * 0.5
    end
    return lz or rz
end

-- the player's place and facing when the group emote starts: every role keeps its spot around it
function vx.group_frame(ped: string)
    local px, py, pz = coords(ped)
    if not px then
        return nil
    end
    -- GTA VI entity headings are RADIANS (GET/SET_ENTITY_HEADING, binary-verified in VISE's examples)
    local hd = heading(ped)
    local okf, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", ped)
    if not okf or type(fx) ~= "number" or type(fy) ~= "number" or fx * fx + fy * fy < 0.25 then
        fx, fy = -math.sin(hd), math.cos(hd)
    end
    local fl = math.sqrt(fx * fx + fy * fy)
    fx, fy = fx / fl, fy / fl
    -- which way headings turn (GTA V: counter-clockwise), read from the game's own forward vector, so a
    -- role's yaw (degrees, counter-clockwise like GTA) turns the right way whatever the convention
    local ccw = (-math.sin(hd) - fx) ^ 2 + (math.cos(hd) - fy) ^ 2 <= (math.sin(hd) - fx) ^ 2 + (math.cos(hd) - fy) ^ 2
    local size, drop = vx.ped_size(ped)
    return { ped = ped, px = px, py = py :: number, pz = pz :: number, hd = hd, fx = fx, fy = fy, rx = fy, ry = -fx, -- right of forward (z up)
        ys = if ccw then 1 else -1, size = size, feet_z = if drop then (pz :: number) - drop else nil,
        sh_z = vx.shoulder_z(ped) }
end

-- Fixed millimeter-calibrated partner offsets (right, fwd in leader frame, metres) for the two
-- fixed story protagonists: Jason (size 0.91, leg 0.83m) <-> Lucia (size 1.04, leg 0.87m), whatever their outfit's
-- bone count. Until 20/12 the two names were the wrong way round here (the spots were always right for the pair
-- they were measured on: only the labels were swapped).
-- Key format: "<emote>:<role>:J2L" (Jason leader, Lucia partner) or "<emote>:<role>:L2J" (Lucia leader, Jason partner).
-- Derived directly from live vise.log probe measurements with err = 0.0mm; all other NPC pairs stay dynamic.
vx.JL_FIXED = {
    -- Bear Hug (identical spot both ways: bearhug_j / bearhug_l are exact 180-deg mirrors; Lucia plays bearhug_j)
    ["bearhug:1:L2J"]    = { x =  0.040, y = 1.120 },
    ["bearhug:1:J2L"]    = { x =  0.040, y = 1.120 },
    -- High Five (right hand slap)
    ["highfive:1:L2J"]   = { x =  0.80, y = 1.08 },
    ["highfive:1:J2L"]   = { x =  0.77, y = 1.03 },
    -- Fusion! Hah!! (both top & bottom index fingers)
    ["fusionhah:1:L2J"]  = { x = -1.42, y = 0.08 },
    ["fusionhah:1:J2L"]  = { x = -1.39, y = 0.02 },
    -- Shake & Split (right hand handshake)
    ["shakesplit:1:L2J"] = { x = -0.08, y = 1.21 },
    ["shakesplit:1:J2L"] = { x = -0.09, y = 1.10 },
    -- Feel It (both hands clasped)
    ["feelit:1:L2J"]     = { x =  0.03, y = 1.23 },
    ["feelit:1:J2L"]     = { x =  0.00, y = 1.18 },
    -- Side-by-side / facing non-touch group emotes
    ["lastforever:1:L2J"]  = { x =  1.47, y = 0.00 },
    ["lastforever:1:J2L"]  = { x =  1.47, y = 0.00 },
    ["nevercantell:1:L2J"] = { x =  0.00, y = 1.13 },
    ["nevercantell:1:J2L"] = { x =  0.00, y = 1.13 },
    -- Fortnite-direct group emotes: from the "dyn spot" the Jason/Lucia probes logged on 20/12 (both ways, mean of
    -- the plays; Jason-leads Fist Bump / Boop! / Bazooka re-measured with the dense 0.08 s contact sampling and
    -- Boop!'s nose target). Bazooka keeps 0.80 m on purpose (the handshake alone asks 0.65-0.67 m and the bodies go through
    -- each other): the arms reach the rest.
    ["fistbump:1:L2J"]   = { x =  0.026, y = 1.433 },
    ["fistbump:1:J2L"]   = { x =  0.018, y = 1.359 },
    ["boop:1:L2J"]       = { x =  0.036, y = 1.013 },
    ["boop:1:J2L"]       = { x = -0.028, y = 0.975 },
    ["illegal:1:L2J"]    = { x =  0.019, y = 1.390 },
    ["illegal:1:J2L"]    = { x = -0.009, y = 1.397 },
    ["bazooka:1:L2J"]    = { x = -0.80, y = -0.003 },
    ["bazooka:1:J2L"]    = { x = -0.80, y = -0.080 },
    ["businessupfront:1:L2J"] = { x = -0.010, y = 1.430 },
    ["businessupfront:1:J2L"] = { x = -0.052, y = 1.419 },
}

vx.PROTAG_MODELS = {
    ["0XC2EF4E3028B7EF11"] = true, -- vise-validate: model-hash (a protagonist; which one is not verified)
    ["0X0D55AC9A19F4487A"] = true, -- vise-validate: model-hash (the other protagonist)
}

function vx.jl_dir_from_size(s_a: number, s_b: number): string?
    -- Fast frame-0 match: Lucia measures 1.04, Jason 0.91 (leg bones; checked in game 20/12: the 0.91 player was Jason)
    if s_a >= 1.01 and s_a <= 1.07 and s_b >= 0.88 and s_b <= 0.94 then
        return "L2J"
    elseif s_b >= 1.01 and s_b <= 1.07 and s_a >= 0.88 and s_a <= 0.94 then
        return "J2L"
    end
    return nil
end

function vx.jl_dir_from_peds(ped_a: string?, ped_b: string?, s_a: number?, s_b: number?, skel_a: number?, skel_b: number?): string?
    -- Outfit/hair changes alter GTA VI protagonist bone counts (e.g. Jason 867 vs 902),
    -- so identify Jason <-> Lucia via immutable entity model hashes first.
    if ped_a and ped_b then
        local oka, ma = call("ENTITY::GET_ENTITY_MODEL", "h->u64", ped_a)
        local okb, mb = call("ENTITY::GET_ENTITY_MODEL", "h->u64", ped_b)
        if oka and okb and type(ma) == "string" and type(mb) == "string" then
            local ua, ub = string.upper(ma), string.upper(mb)
            if ua ~= ub and vx.PROTAG_MODELS[ua] and vx.PROTAG_MODELS[ub] then
                local sa_v = s_a or vx.ped_size(ped_a)
                local sb_v = s_b or vx.ped_size(ped_b)
                if math.abs(sa_v - sb_v) > 0.04 then
                    return if sa_v > sb_v then "L2J" else "J2L" -- the longer legs are Lucia's
                end
                return if ua == "0XC2EF4E3028B7EF11" then "L2J" else "J2L" -- vise-validate: model-hash
            end
            if not (skel_a and skel_b and skel_a >= 700 and skel_b >= 700) then
                return nil
            end
        end
    end
    -- Fallback for story/cutscene hero model variants (hero rigs have >= 700 bones vs crowd NPCs ~200-450)
    if skel_a and skel_b then
        if skel_a >= 700 and skel_b >= 700 and s_a and s_b then
            return vx.jl_dir_from_size(s_a, s_b)
        end
        return nil
    end
    if s_a and s_b then
        return vx.jl_dir_from_size(s_a, s_b)
    end
    return nil
end

-- Picks the player's actual clip for character-keyed Jason <-> Lucia group emotes (e.g. Bear Hug: Lucia always
-- plays bearhug_j, Jason bearhug_l, so the two directions are exact 180-deg mirrors).
function vx.pick_group_player_clip(ped: string, emote): string
    vx.group_player_clip = nil
    vx.group_jl_dir = nil
    if not emote.jl_clips or not emote.group then
        return emote.pose
    end
    local px, py, pz = coords(ped)
    if not px then
        return emote.pose
    end
    local cands = vx.group_candidates(ped, px, py :: number, pz :: number)
    if #cands == 0 then
        return emote.pose
    end
    local psize = vx.ped_size(ped)
    local csize = vx.ped_size(cands[1].h)
    local jl_dir = vx.jl_dir_from_peds(ped, cands[1].h, psize, csize)
    local pair = if jl_dir then emote.jl_clips[jl_dir] else nil
    if pair and type(pair.player) == "string" and pair.player ~= "" then
        vx.group_player_clip = pair.player
        vx.group_jl_dir = jl_dir
        return pair.player
    end
    return emote.pose
end

-- puts person h on role i of the group emote, in time with the player's clip
function vx.partner_add(emote, fr, i: number, h: string, moving: boolean?)
    local role = emote.group[i]
    if guests[h] then
        -- a party guest standing next to you takes the role: it leaves the party
        guests[h] = nil
        vx.left_party = true
    end
    local psize, pdrop = vx.ped_size(h)
    local tz = if fr.feet_z and pdrop then math.clamp(fr.feet_z + pdrop, fr.pz - 0.35, fr.pz + 0.35) else fr.pz
    local k = (fr.size + psize) / 2
    local fix_key = `{emote.pose}:{i}`
    local jl_dir = vx.jl_dir_from_peds(fr.ped, h, fr.size, psize)
    local jl_spot = if jl_dir then vx.JL_FIXED[`{fix_key}:{jl_dir}`] else nil
    local x = if jl_spot then jl_spot.x else (tonumber(role.x) or 0) * k
    local y = if jl_spot then jl_spot.y else (tonumber(role.y) or 0) * k
    local tx = fr.px + fr.rx * x + fr.fx * y
    local ty = fr.py + fr.ry * x + fr.fy * y
    local th = (fr.hd + fr.ys * math.rad(tonumber(role.yaw) or 0)) % (2 * math.pi)
    if role.trail and vx.trail and vx.partner_emote == emote then
        local qx, qy, qfx, qfy = vx.trail_point(fr.px, fr.py, math.max(0.3, -(tonumber(role.y) or 0) * vx.QUEUE_K))
        tx, ty = qx, qy
        th = (if fr.ys > 0 then math.atan2(-qfx, qfy) else math.atan2(qfx, qfy)) % (2 * math.pi)
    end
    lock_guest_state(h, true, true, true)
    call("ENTITY::CLEAR_ENTITY_LAST_DAMAGE_ENTITY", "h->", h)
    if flag("ENTITY::IS_ENTITY_ATTACHED_TO_ANY_OBJECT", h) then
        call("ENTITY::DETACH_ENTITY", "h,b,b->", h, true, true)
    end
    if is_in_scenario(h) then
        call("PED::SET_PED_SHOULD_PLAY_IMMEDIATE_SCENARIO_EXIT", "h->", h)
    end
    call("TASK::CLEAR_PED_SECONDARY_TASK", "h->", h)
    clear_tasks(h, true)
    local ox, oy, oz = coords(h)
    -- its root height above the ground as the game's physics keeps it (moving group emotes put it back there
    -- on every step); a seated or odd one is not trusted, yours stands in for it
    local rh0, ankle0 = nil, nil
    if ox and not is_in_scenario(h) then
        local g0 = vx.ground_z(ox, oy :: number, oz :: number)
        if g0 then
            local v = (oz :: number) - g0
            if v > 0.6 and v < 1.4 and (not vx.player_rh or math.abs(v - vx.player_rh) < 0.2) then
                rh0 = v
                -- its ankles above the ground standing on its own: where a planted foot belongs
                local fz = vx.foot_min_z(h, nil)
                if fz and fz - g0 > 0.03 and fz - g0 < 0.2 then
                    ankle0 = fz - g0
                end
            end
        end
    end
    local yang = fr.ys * math.rad(tonumber(role.yaw) or 0)
    local yc, ys = math.cos(yang), math.sin(yang)
    local pfx = fr.fx * yc - fr.fy * ys
    local pfy = fr.fx * ys + fr.fy * yc
    local jl_pair = if i == 1 and jl_dir and emote.jl_clips then emote.jl_clips[jl_dir] else nil
    local partner_clip = if jl_pair and type(jl_pair.partner) == "string" and jl_pair.partner ~= "" then jl_pair.partner else tostring(role.clip)
    local sync_clip = vx.group_player_clip or emote.pose
    local role_touch = role.touch
    if jl_dir == "J2L" and role.touch_j2l then
        role_touch = role.touch_j2l
    elseif jl_dir == "L2J" and role.touch_l2j then
        role_touch = role.touch_l2j
    end
    vx.probe_gen += 1
    local p = { role = i, frozen = false, freeze_at = sync_clock + 0.45, hp = health(h),
        tx = tx, ty = ty, tz = tz, tx_base = tx, ty_base = ty, heading = th, fx = pfx, fy = pfy,
        psize = psize, jl_locked = jl_spot ~= nil, dh_z = 0.0, ik = {}, probes = {}, probe_done = false, probe_tries = 0,
        probe_gen = vx.probe_gen, fixes = 0, k = k, fix_key = fix_key, touch = role_touch,
        drop = pdrop, dz0 = tz - fr.pz, -- for moving group emotes: root height above the feet, height vs yours
        min_dist = (tonumber(role.min_dist) or 0.0) * k, rh = rh0, ankle0 = ankle0, rh_adj = 0.0 }
    local placed = vx.partner_place(h, p)
    local psh_z = vx.shoulder_z(h)
    if fr.sh_z and psh_z then
        p.dh_z = math.clamp((fr.sh_z :: number) - (psh_z :: number), -0.35, 0.35)
    else
        p.dh_z = math.clamp((fr.size - psize) * 1.45, -0.35, 0.35)
    end
    local ed, eh = vx.partner_error(h, p)
    vise.log(TAG .. string.format(
        "group partner %d (%s): player (%.2f, %.2f) heading %.0f size %.2f -> spot (%.2f, %.2f, z %+.2f) heading %.0f size %.2f (spacing x%.2f); was (%.2f, %.2f), now %.2f m / %.0f deg off%s",
        i, partner_clip, fr.px, fr.py, math.deg(fr.hd), fr.size, tx, ty, tz - fr.pz, math.deg(th), psize, k, ox or 0, oy or 0, ed, eh,
        if placed then "" else " (TELEPORT FAILED)"))
    call("TASK::TASK_STAND_STILL", "h,i32->", h, -1)
    set_ik_enabled(h, false)
    if moving then
        -- you are walking: straight into the walk, carried by group_move_tick (never frozen meanwhile)
        p.freeze_at = math.huge
        p.mv_t = 0.0
        call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, true)
        pose_play(h, partner_clip .. "_move", { sync = "1", sync_clip = sync_clip .. "_move", fixed_facing = "1" })
    else
        pose_play(h, partner_clip, { sync = "1", sync_clip = sync_clip, fixed_facing = "1" })
    end
    vx.partners[h] = p
    table.insert(vx.partner_list, h)
end

function vx.prune_guest_list()
    if not vx.left_party then
        return
    end
    vx.left_party = false
    local kept = {}
    for _, gh in ipairs(guest_list) do
        if guests[gh] then
            table.insert(kept, gh)
        end
    end
    guest_list = kept
    ui.sync_count = #guest_list
end

function vx.group_start(ped: string, emote)
    local pclip, jdir = vx.group_player_clip, vx.group_jl_dir
    vx.group_release()
    vx.group_player_clip, vx.group_jl_dir = pclip, jdir
    local roles = emote.group
    if type(roles) ~= "table" or #roles == 0 or not pose_usable(emote) then
        return
    end
    local fr = vx.group_frame(ped)
    if not fr then
        return
    end
    vx.group_fr = fr
    vx.partner_emote = emote
    vx.group_fill_at = sync_clock + 0.6
    local cands = vx.group_candidates(ped, fr.px, fr.py, fr.pz)
    if #cands == 0 and settings.group_wait_toast then
        toast(`{emote.label}: nobody within {vx.GROUP_RADIUS} m yet`)
    end
    for i = 1, math.min(#roles, #cands) do
        vx.partner_add(emote, fr, i, cands[i].h)
    end
    vx.prune_guest_list()
    vise.log(TAG .. `group emote {emote.pose}: {#vx.partner_list} of {#roles} partner role(s) filled ({#cands} within {vx.GROUP_RADIUS} m)`)
end

-- looping group emotes: people who come close later take the free roles, in time with everyone
function vx.group_fill(ped: string)
    local emote = vx.partner_emote
    if not emote or current ~= emote or not emote.loop or not vx.group_fr or sync_clock < (vx.group_fill_at or 0) then
        return
    end
    -- walking emotes (Toony Stride): people you walk past join the line while you walk, like in Fortnite
    local moving_join = walking and emote.walk == true
    if (vx.group_moving or walking) and not moving_join then
        return
    end
    vx.group_fill_at = sync_clock + (if moving_join then 0.3 else 0.6)
    local roles = emote.group
    if #vx.partner_list >= #roles then
        return
    end
    local used = {}
    for _, h in ipairs(vx.partner_list) do
        used[vx.partners[h].role] = true
    end
    local fr = vx.group_fr
    if moving_join then
        -- spots behind where you are now (the line then settles onto your path)
        fr = vx.group_frame(ped) or fr
    end
    local added = 0
    for _, c in ipairs(vx.group_candidates(ped, fr.px, fr.py, fr.pz)) do
        if not vx.partners[c.h] then
            local free = nil
            for i = 1, #roles do
                if not used[i] then
                    free = i
                    break
                end
            end
            if not free then
                break
            end
            used[free] = true
            vx.partner_add(emote, fr, free, c.h, moving_join)
            added += 1
        end
    end
    if added > 0 then
        vx.prune_guest_list()
        if moving_join and not vx.group_moving then
            -- you were walking alone: the group walks from now on
            vx.group_moving = true
            vx.trail = nil
        end
        vise.log(TAG .. `group emote {emote.pose}: {added} more joined ({#vx.partner_list} of {#roles} roles){if moving_join then " while walking" else ""}`)
    end
end

-- Hands that should touch (catalog `touch` on a role): during the contact window the real hand bones of you
-- and the partner are compared with the gap the Fortnite animation has there (scaled to both bodies), and
-- the partner slides a few cm at a time until they meet. What it learns is kept for the next plays of the
-- emote (placed right from the start). learn_only contacts (an instant, like a high five slap) never move
-- the partner mid-move: they only teach the next play. Only the partner's spot changes: no bone is touched.
vx.touch_fix = {}
vx.touch_learn = {}
vx.TOUCH_MAX = 0.45 -- the most a role is ever moved from its catalog spot (metres)
function vx.touch_gap(gap, t: number): (number?, number?)
    local n = #gap
    if n == 0 then
        return nil
    end
    if t <= gap[1][1] then
        return gap[1][2], gap[1][3]
    end
    for j = 2, n do
        local b = gap[j]
        if t <= b[1] then
            local a = gap[j - 1]
            local u = (t - a[1]) / math.max(b[1] - a[1], 1e-3)
            return a[2] + (b[2] - a[2]) * u, a[3] + (b[3] - a[3]) * u
        end
    end
    return gap[n][2], gap[n][3]
end

-- Parses a probe_contact `pts` timeline string into samples in each ped's canonical body frame.
function vx.parse_probe_pts(pts_str: string?)
    local out = {}
    if type(pts_str) ~= "string" or pts_str == "" then
        return out
    end
    for item in string.gmatch(pts_str, "[^;]+") do
        local vals = {}
        for v in string.gmatch(item, "[^,]+") do
            table.insert(vals, tonumber(v))
        end
        if #vals >= 19 then
            table.insert(out, {
                t = vals[1],
                ax = vals[2], ay = vals[3], az = vals[4],
                bx = vals[5], by = vals[6], bz = vals[7],
                sax = vals[8], say = vals[9], saz = vals[10],
                sbx = vals[11], sby = vals[12], sbz = vals[13],
                wax = vals[14], way = vals[15], waz = vals[16],
                wbx = vals[17], wby = vals[18], wbz = vals[19],
            })
        elseif #vals >= 13 then
            table.insert(out, {
                t = vals[1],
                ax = vals[2], ay = vals[3], az = vals[4],
                bx = vals[5], by = vals[6], bz = vals[7],
                sax = vals[8], say = vals[9], saz = vals[10],
                sbx = vals[11], sby = vals[12], sbz = vals[13],
                wax = vals[2], way = vals[3], waz = vals[4],
                wbx = vals[5], wby = vals[6], wbz = vals[7],
            })
        end
    end
    return out
end

function vx.parse_reach_pair(s: string?): (number, number)
    if type(s) ~= "string" or s == "" then
        return 0.0, 0.0
    end
    local a, b = string.match(s, "^([^,]+),([^,]+)$")
    return tonumber(a) or 0.0, tonumber(b) or 0.0
end

-- Clamps wrist offset (vx, vy, vz) relative to shoulder socket inside [rmin, rmax] (matching C++ hand_ik).
function vx.clamp_to_reach(wx: number, wy: number, wz: number, rmin: number, rmax: number): (number, number, number)
    if rmax <= 0.05 then
        return wx, wy, wz
    end
    local d = math.sqrt(wx * wx + wy * wy + wz * wz)
    if d < 1e-4 then
        return wx, wy, wz
    end
    if d > rmax then
        local k = rmax / d
        return wx * k, wy * k, wz * k
    elseif rmin > 0.0 and d < rmin then
        local k = rmin / d
        return wx * k, wy * k, wz * k
    end
    return wx, wy, wz
end

-- Reach-aware 50/50 split of world-space hand delta (dx, dy, dz) between ped A (leader) and ped B (partner).
-- If one ped's arm hits its real spherical reach shell around its shoulder, the leftover residual transfers
-- automatically to the other ped so hands still meet accurately on tall/short or straight-arm pairs.
function vx.split_reach(
    dx: number, dy: number, dz: number,
    awx: number, awy: number, awz: number, armin: number, armax: number,
    bwx: number, bwy: number, bwz: number, brmin: number, brmax: number
): (number, number, number, number, number, number, number, number)
    -- Weight slightly by available arm-reach slack (capped near 50/50) so on fixed-height pairs
    -- like Jason <-> Lucia the longer/bent arm smoothly helps before the shorter arm locks out.
    local wa = 0.5
    if armax > 0.05 and brmax > 0.05 then
        local la = math.sqrt(awx * awx + awy * awy + awz * awz)
        local lb = math.sqrt(bwx * bwx + bwy * bwy + bwz * bwz)
        local sa = math.max(0.025, armax - la)
        local sb = math.max(0.025, brmax - lb)
        wa = math.clamp(sa / (sa + sb), 0.38, 0.62)
    end
    local wb = 1.0 - wa
    local ax, ay, az = -wa * dx, -wa * dy, -wa * dz
    local bx, by, bz = wb * dx, wb * dy, wb * dz
    if armax <= 0.05 and brmax <= 0.05 then
        return ax, ay, az, bx, by, bz, 0.0, 0.0
    end
    local moved = 0.0
    for _ = 1, 3 do
        -- Clamp A to its real shoulder reach, push leftover onto B
        local cax, cay, caz = vx.clamp_to_reach(awx + ax, awy + ay, awz + az, armin, armax)
        local nax, nay, naz = cax - awx, cay - awy, caz - awz
        local rax, ray, raz = nax - ax, nay - ay, naz - az
        if rax * rax + ray * ray + raz * raz > 1e-6 then
            ax, ay, az = nax, nay, naz
            bx += rax
            by += ray
            bz += raz
            moved = math.max(moved, math.sqrt(rax * rax + ray * ray + raz * raz))
        end
        -- Clamp B to its real shoulder reach, push leftover onto A
        local cbx, cby, cbz = vx.clamp_to_reach(bwx + bx, bwy + by, bwz + bz, brmin, brmax)
        local nbx, nby, nbz = cbx - bwx, cby - bwy, cbz - bwz
        local rbx, rby, rbz = nbx - bx, nby - by, nbz - bz
        if rbx * rbx + rby * rby + rbz * rbz > 1e-6 then
            bx, by, bz = nbx, nby, nbz
            ax += rbx
            ay += rby
            az += rbz
            moved = math.max(moved, math.sqrt(rbx * rbx + rby * rby + rbz * rbz))
        end
    end
    -- Final safety clamp on A & compute true remaining unreachable gap (0.000m when both arms meet!)
    local fax, fay, faz = vx.clamp_to_reach(awx + ax, awy + ay, awz + az, armin, armax)
    ax, ay, az = fax - awx, fay - awy, faz - awz
    local err_x = (bx - ax) - dx
    local err_y = (by - ay) - dy
    local err_z = (bz - az) - dz
    local unreach = math.sqrt(err_x * err_x + err_y * err_y + err_z * err_z)
    return ax, ay, az, bx, by, bz, moved, unreach
end

-- Pre-warms all group emote partner/solo clips into the plugin's RAM LRU cache (zero hitch on join).
vx.group_preloaded = false
function vx.preload_group_clips(extra: string?)
    if not pose.ready then
        return
    end
    local names = {}
    local seen = {}
    local function add(n: string?)
        if type(n) == "string" and n ~= "" and not seen[n] then
            seen[n] = true
            table.insert(names, n)
        end
    end
    if extra then
        add(extra)
    end
    for _, em in ipairs(all_emotes) do
        if type(em.group) == "table" and #em.group > 0 then
            add(em.pose)
            add(em.solo)
            for _, role in ipairs(em.group) do
                add(role.clip)
            end
            if type(em.jl_clips) == "table" then
                for _, pair in pairs(em.jl_clips) do
                    if type(pair) == "table" then
                        add(pair.player)
                        add(pair.partner)
                    end
                end
            end
        end
    end
    if #names > 0 then
        pcall(vise.events.emit, "vi_emotes:pose", { cmd = "preload", clips = table.concat(names, ",") })
    end
end

-- Recomputes the exact pre-calculated 3D reach-aware arm IK timeline curves for every contact window
-- of partner `h` from the cached offline FK probe curves and both peds' settled world coords.
function vx.probe_recompute_ik(ped: string, h: string, p, fr, just_placed: boolean?): (number, number)
    if not p or not p.touch or not fr then
        return 0.0, 0.0
    end
    local cur_px, cur_py, cur_pz = coords(ped)
    local cur_hx, cur_hy, cur_hz = coords(h)
    local lpx = cur_px or fr.px
    local lpy = (cur_py :: number?) or fr.py
    local lpz = (cur_pz :: number?) or fr.pz
    local phx = if just_placed then p.tx else (cur_hx or p.tx)
    local phy = if just_placed then p.ty else ((cur_hy :: number?) or p.ty)
    local phz = if just_placed then p.tz else ((cur_hz :: number?) or p.tz)
    local lfx, lfy, lrx, lry = vx.ped_basis(ped, fr.fx, fr.fy)
    local pfx, pfy, prx, pry = vx.ped_basis(h, p.fx or fr.fx, p.fy or fr.fy)
    local max_redist = 0.0
    local max_unreach = 0.0
    for ti, tc in ipairs(p.touch) do
        local pr = p.probes[ti]
        if pr and pr.pts and #pr.pts > 0 then
            local st = p.ik[ti] or { x = 0.0, y = 0.0, z = 0.0, active = false, curve = {} }
            local curve = {}
            local mid_i = math.max(1, math.ceil(#pr.pts * 0.5))
            local gap_tbl = tc.gap
            local ez_val = tc.ez or 0.0
            local g_scale = if tc.exact_gap then 1.0 else p.k
            if tc.nose and p.nose_gap then
                gap_tbl = p.nose_gap
                ez_val = p.nose_ez
                g_scale = 1.0
            elseif p.jl_dir == "J2L" and tc.gap_j2l then
                gap_tbl = tc.gap_j2l
                if tc.ez_j2l ~= nil then
                    ez_val = tc.ez_j2l
                end
                g_scale = 1.0
            elseif p.jl_dir == "L2J" and tc.gap_l2j then
                gap_tbl = tc.gap_l2j
                if tc.ez_l2j ~= nil then
                    ez_val = tc.ez_l2j
                end
                g_scale = 1.0
            end
            local raw_d = {}
            local sum_dx, sum_dy, sum_dz = 0.0, 0.0, 0.0
            for k, pt in ipairs(pr.pts) do
                local dx, dy, dz = 0.0, 0.0, 0.0
                if tc.height_only then
                    dz = math.clamp((lpz + pt.az) - (phz + pt.bz), -0.60, 0.60)
                else
                    local la_wx = lrx * pt.ax + lfx * pt.ay
                    local la_wy = lry * pt.ax + lfy * pt.ay
                    local pb_wx = prx * pt.bx + pfx * pt.by
                    local pb_wy = pry * pt.bx + pfy * pt.by
                    local ef, er = vx.touch_gap(gap_tbl, pt.t)
                    local gw_x = (lfx * (ef or 0.0) + lrx * (er or 0.0)) * g_scale
                    local gw_y = (lfy * (ef or 0.0) + lry * (er or 0.0)) * g_scale
                    local gw_z = ez_val * g_scale
                    dx = math.clamp((lpx + la_wx) - (phx + pb_wx) - gw_x, -0.45, 0.45)
                    dy = math.clamp((lpy + la_wy) - (phy + pb_wy) - gw_y, -0.45, 0.45)
                    dz = math.clamp((lpz + pt.az) - (phz + pt.bz) - gw_z, -0.60, 0.60)
                end
                raw_d[k] = { dx = dx, dy = dy, dz = dz }
                sum_dx += dx
                sum_dy += dy
                sum_dz += dz
            end
            local avg_dx = sum_dx / #pr.pts
            local avg_dy = sum_dy / #pr.pts
            local avg_dz = sum_dz / #pr.pts
            for k, pt in ipairs(pr.pts) do
                local dx = if tc.avg_delta then avg_dx else raw_d[k].dx
                local dy = if tc.avg_delta then avg_dy else raw_d[k].dy
                local dz = if tc.avg_delta then avg_dz else raw_d[k].dz
                -- Exact shoulder->WRIST vectors in world space (even when probing a fingertip like
                -- Fusion! Hah!! SKEL_*_Finger13) so reach-aware redistribution matches C++ hand_ik() to <1mm.
                local aw_x = lrx * (pt.wax - pt.sax) + lfx * (pt.way - pt.say)
                local aw_y = lry * (pt.wax - pt.sax) + lfy * (pt.way - pt.say)
                local aw_z = pt.waz - pt.saz
                local bw_x = prx * (pt.wbx - pt.sbx) + pfx * (pt.wby - pt.sby)
                local bw_y = pry * (pt.wbx - pt.sbx) + pfy * (pt.wby - pt.sby)
                local bw_z = pt.wbz - pt.sbz
                local lax, lay, laz, pbx, pby, pbz, redist, unreach = 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0
                if tc.one_sided == "a" then
                    local cax, cay, caz = vx.clamp_to_reach(aw_x - dx, aw_y - dy, aw_z - dz, pr.armin or 0.0, pr.armax or 0.0)
                    lax, lay, laz = cax - aw_x, cay - aw_y, caz - aw_z
                    local ex, ey, ez = lax + dx, lay + dy, laz + dz
                    unreach = math.sqrt(ex * ex + ey * ey + ez * ez)
                elseif tc.one_sided == "b" then
                    local cbx, cby, cbz = vx.clamp_to_reach(bw_x + dx, bw_y + dy, bw_z + dz, pr.brmin or 0.0, pr.brmax or 0.0)
                    pbx, pby, pbz = cbx - bw_x, cby - bw_y, cbz - bw_z
                    local ex, ey, ez = pbx - dx, pby - dy, pbz - dz
                    unreach = math.sqrt(ex * ex + ey * ey + ez * ez)
                else
                    lax, lay, laz, pbx, pby, pbz, redist, unreach = vx.split_reach(
                        dx, dy, dz,
                        aw_x, aw_y, aw_z, pr.armin or 0.0, pr.armax or 0.0,
                        bw_x, bw_y, bw_z, pr.brmin or 0.0, pr.brmax or 0.0
                    )
                end
                if redist > max_redist then
                    max_redist = redist
                end
                if unreach > max_unreach then
                    max_unreach = unreach
                end
                table.insert(curve, {
                    t = pt.t,
                    lax = lax, lay = lay, laz = laz,
                    pbx = pbx, pby = pby, pbz = pbz,
                })
                if k == mid_i then
                    st.x = dx
                    st.y = dy
                    st.z = dz
                end
            end
            st.curve = curve
            p.ik[ti] = st
        end
    end
    return max_redist, max_unreach
end

-- Linearly interpolates pre-calculated (la, pb) IK vectors along the contact curve at clip time `ct`.
function vx.eval_probe_ik(st, ct: number): (number, number, number, number, number, number)
    local curve = st and st.curve
    if not curve or #curve == 0 then
        local x, y, z = (st and st.x) or 0.0, (st and st.y) or 0.0, (st and st.z) or 0.0
        return -0.5 * x, -0.5 * y, -0.5 * z, 0.5 * x, 0.5 * y, 0.5 * z
    end
    local n = #curve
    if n == 1 or ct <= curve[1].t then
        local c = curve[1]
        return c.lax, c.lay, c.laz, c.pbx, c.pby, c.pbz
    end
    if ct >= curve[n].t then
        local c = curve[n]
        return c.lax, c.lay, c.laz, c.pbx, c.pby, c.pbz
    end
    for k = 2, n do
        local b = curve[k]
        if ct <= b.t then
            local a = curve[k - 1]
            local u = (ct - a.t) / math.max(b.t - a.t, 1e-4)
            return a.lax + (b.lax - a.lax) * u,
                   a.lay + (b.lay - a.lay) * u,
                   a.laz + (b.laz - a.laz) * u,
                   a.pbx + (b.pbx - a.pbx) * u,
                   a.pby + (b.pby - a.pby) * u,
                   a.pbz + (b.pbz - a.pbz) * u
        end
    end
    local c = curve[n]
    return c.lax, c.lay, c.laz, c.pbx, c.pby, c.pbz
end

-- Boop!: where the partner's nose tip really is, from its own face. The Fortnite gap puts the fingertip at the
-- height of the head bone, which on GTA faces is the mouth / chin (the GTA head bone sits at the top of the neck).
-- With the eye bones (FB_L/R_Eye_000) the nose tip is 3 cm in front of the eyeballs' centre and 4 cm below it;
-- without them, a typical GTA face: 10.5 cm in front of the head bone and 4 cm above it. Turned into the touch's
-- gap (fingertip bone = SKEL_R_Finger13, the last joint, 2 cm short of the tip) in your frame, in real metres.
function vx.nose_target(h: string, p, tc, pfx: number, pfy: number, prx: number, pry: number)
    local nf, nr, nu, src = 0.105, 0.0, 0.04, "default face"
    local hx, hy, hz = vx.bone_at(h, "SKEL_Head")
    local lx, ly, lz = vx.bone_at(h, "FB_L_Eye_000")
    local rx, ry, rz = vx.bone_at(h, "FB_R_Eye_000")
    if hx and lx and rx then
        local dx = (lx + rx) * 0.5 - hx
        local dy = ((ly :: number) + (ry :: number)) * 0.5 - (hy :: number)
        local dz = ((lz :: number) + (rz :: number)) * 0.5 - (hz :: number)
        local f = dx * pfx + dy * pfy + 0.03
        local r = dx * prx + dy * pry
        local u = dz - 0.04
        if f > 0.03 and f < 0.22 and math.abs(r) < 0.05 and u > -0.06 and u < 0.16 then
            nf, nr, nu, src = f, r, u, "eyes"
        else
            src = string.format("eyes odd (%.3f, %.3f, %.3f), default face", f, r, u)
        end
    end
    -- partner faces you: its forward is your backward, its right your left
    local t = tc.t_probe or tc.t0 or 0.0
    p.nose_gap = { { t, -nf - 0.02, -nr } }
    p.nose_ez = nu
    vise.log(TAG .. string.format("group nose %s: tip %.3f fwd / %+.3f right / %+.3f up of the head bone (%s)",
        tostring(p.fix_key), nf, nr, nu, src))
end

-- Runs on frame 1 (~33 ms after start, during blend-in): asks vi-emotes-pose.asi for exact multi-keyframe
-- offline FK timelines + arm reach shells on both real GTA VI skeletons, places the partner ONCE at the
-- exact millimeter, and builds smooth reach-aware open-loop 3D arm IK curves.
function vx.probe_partner(ped: string, h: string, p, fr)
    if p.probe_done or not p.touch or not pose.ready or #ped ~= 16 or #h ~= 16 then
        return
    end
    p.probe_tries += 1
    if p.probe_tries > 45 then
        p.probe_done = true
        return
    end
    local all_ok = true
    for ti, tc in ipairs(p.touch) do
        if not p.probes[ti] then
            local t0 = tc.t0 or (tc.t_probe or 0.0)
            local t1 = tc.t1 or t0
            local span = math.max(0.0, t1 - t0)
            -- a sample every 0.08 s of the contact (a handshake goes up and down: 3 samples cut through it). The
            -- plugin answers at most 8 per request, so long contacts are asked in pieces on the same spacing.
            local n_pts = if span <= 0.05 then 1 else math.clamp(math.ceil(span / 0.08) + 1, 2, 64)
            local t_p = tc.t_probe or ((t0 + t1) * 0.5)
            local pts = {}
            local res = nil
            local ok_all = true
            local j0 = 0
            while j0 < n_pts do
                local j1 = math.min(n_pts - 1, j0 + 7)
                local req = `{p.fix_key}:{ti}:{p.probe_gen}:{j0}`
                vx.probe_results[req] = nil
                local ta = if n_pts > 1 then t0 + span * j0 / (n_pts - 1) else t_p
                local tb = if n_pts > 1 then t0 + span * j1 / (n_pts - 1) else t_p
                local payload = {
                    cmd = "probe_contact",
                    req = req,
                    ped_a = hex_handle(ped),
                    ped_b = hex_handle(h),
                    bone_a = tc.a,
                    bone_b = tc.b,
                    t = string.format("%.3f", ta),
                }
                if j1 > j0 then
                    payload.t0 = string.format("%.3f", ta)
                    payload.t1 = string.format("%.3f", tb)
                    payload.n = tostring(j1 - j0 + 1)
                end
                pcall(vise.events.emit, "vi_emotes:pose", payload)
                local r = vx.probe_results[req]
                vx.probe_results[req] = nil
                if not r or r.ready ~= "1" then
                    ok_all = false
                    break
                end
                res = r
                local part = vx.parse_probe_pts(r.pts)
                if #part == 0 then
                    local ax, ay, az = tonumber(r.ax), tonumber(r.ay), tonumber(r.az)
                    local bx, by, bz = tonumber(r.bx), tonumber(r.by), tonumber(r.bz)
                    if ax and ay and az and bx and by and bz then
                        part = { { t = ta, ax = ax, ay = ay, az = az, bx = bx, by = by, bz = bz,
                                   sax = ax, say = ay, saz = az, sbx = bx, sby = by, sbz = bz,
                                   wax = ax, way = ay, waz = az, wbx = bx, wby = by, wbz = bz } }
                    end
                end
                for _, pt in ipairs(part) do
                    table.insert(pts, pt)
                end
                j0 = j1 + 1
            end
            if ok_all and res and #pts > 0 then
                local armin, armax = vx.parse_reach_pair(res.ra)
                local brmin, brmax = vx.parse_reach_pair(res.rb)
                p.skel_a = tonumber(res.sa) or 0
                p.skel_b = tonumber(res.sb) or 0
                p.probes[ti] = { pts = pts, t_mid = t_p, armin = armin, armax = armax, brmin = brmin, brmax = brmax }
            else
                all_ok = false
            end
        end
    end
    if not all_ok then
        return
    end
    p.probe_done = true
    -- Place partner ONCE using live leader position/basis and the average of all overlapping samples in
    -- the primary contact window (so dual-hand emotes like Feel It & Fusion! Hah!! center both hands).
    local cur_px, cur_py = coords(ped)
    local lpx = cur_px or fr.px
    local lpy = (cur_py :: number?) or fr.py
    local lfx, lfy, lrx, lry = vx.ped_basis(ped, fr.fx, fr.fy)
    local pfx, pfy, prx, pry = vx.ped_basis(h, p.fx or fr.fx, p.fy or fr.fy)
    for _, tc in ipairs(p.touch) do
        if tc.nose and not p.nose_gap then
            vx.nose_target(h, p, tc, pfx, pfy, prx, pry)
        end
    end
    local shift_f, shift_r = 0.0, 0.0
    local primary_t: number? = nil
    local sum_x, sum_y, cnt_p = 0.0, 0.0, 0
    local total_pts = 0
    for ti, tc in ipairs(p.touch) do
        local pr = p.probes[ti]
        if pr and pr.pts then
            total_pts += #pr.pts
            if not tc.height_only and (not tc.one_sided or tc.place) then
                if primary_t == nil then
                    primary_t = pr.t_mid
                end
                if math.abs(pr.t_mid - (primary_t :: number)) <= 0.25 then
                    for _, pt in ipairs(pr.pts) do
                        local la_wx = lrx * pt.ax + lfx * pt.ay
                        local la_wy = lry * pt.ax + lfy * pt.ay
                        local pb_wx = prx * pt.bx + pfx * pt.by
                        local pb_wy = pry * pt.bx + pfy * pt.by
                        local use_nose = tc.nose and p.nose_gap
                        local ef, er = vx.touch_gap(if use_nose then p.nose_gap else tc.gap, pt.t)
                        local gs = if use_nose then 1.0 else p.k
                        local gw_x = (lfx * (ef or 0.0) + lrx * (er or 0.0)) * gs
                        local gw_y = (lfy * (ef or 0.0) + lry * (er or 0.0)) * gs
                        sum_x += lpx + la_wx - pb_wx - gw_x
                        sum_y += lpy + la_wy - pb_wy - gw_y
                        cnt_p += 1
                    end
                end
            end
        end
    end
    local did_place = false
    -- the spot the contacts alone ask for (right, fwd of the leader): logged for calibrating JL_FIXED
    local dyn_r, dyn_f = 0.0, 0.0
    if cnt_p > 0 then
        local ddx, ddy = sum_x / cnt_p - lpx, sum_y / cnt_p - lpy
        dyn_r = ddx * lrx + ddy * lry
        dyn_f = ddx * lfx + ddy * lfy
    end
    -- Verify exact Jason <-> Lucia protagonist pair via entity model hash (outfit-invariant).
    -- When locked to a fixed J+L spot, keep (p.tx, p.ty) untouched (zero frame-1/2 teleport!) and
    -- only compute the exact multi-keyframe hand_ik curve for current ground slope / fixed Δz.
    local jl_dir = vx.jl_dir_from_peds(ped, h, fr.size, p.psize, p.skel_a, p.skel_b)
    p.jl_dir = jl_dir
    local jl_spot = if jl_dir then vx.JL_FIXED[`{p.fix_key}:{jl_dir}`] else nil
    if jl_spot then
        local want_tx = lpx + lrx * jl_spot.x + lfx * jl_spot.y
        local want_ty = lpy + lry * jl_spot.x + lfy * jl_spot.y
        shift_f = (want_tx - p.tx) * lfx + (want_ty - p.ty) * lfy
        shift_r = (want_tx - p.tx) * lrx + (want_ty - p.ty) * lry
        if math.abs(want_tx - p.tx) > 0.002 or math.abs(want_ty - p.ty) > 0.002 then
            p.tx = want_tx
            p.ty = want_ty
            did_place = true
        end
        p.jl_locked = true
    elseif p.jl_locked then
        -- Frame-0 heuristic matched but model/rig verification says not J+L: fall back to dynamic!
        p.jl_locked = false
    end
    if not p.jl_locked and cnt_p > 0 then
        local want_tx = sum_x / cnt_p
        local want_ty = sum_y / cnt_p
        local sdx, sdy = want_tx - p.tx_base, want_ty - p.ty_base
        local sm = math.sqrt(sdx * sdx + sdy * sdy)
        if sm > 0.65 then
            want_tx = p.tx_base + sdx / sm * 0.65
            want_ty = p.ty_base + sdy / sm * 0.65
        end
        -- the role's min_dist: never closer to you than that (the arms reach the rest, hand IK)
        local md = p.min_dist or 0.0
        if md > 0 then
            local mx, my = want_tx - lpx, want_ty - lpy
            local ml = math.sqrt(mx * mx + my * my)
            if ml < md and ml > 1e-3 then
                want_tx = lpx + mx / ml * md
                want_ty = lpy + my / ml * md
            end
        end
        shift_f = (want_tx - p.tx) * lfx + (want_ty - p.ty) * lfy
        shift_r = (want_tx - p.tx) * lrx + (want_ty - p.ty) * lry
        if math.abs(want_tx - p.tx) > 0.002 or math.abs(want_ty - p.ty) > 0.002 then
            p.tx = want_tx
            p.ty = want_ty
            did_place = true
        end
    end
    -- Reach-closure refinement (Pythagoras fix for dynamic NPC pairs):
    -- if a height delta leaves ANY contact unreachable inside both arms' spherical shells, pull the
    -- partner smoothly inward up to 0.18m until residual reaches 0.0mm.
    local max_redist, max_unreach = vx.probe_recompute_ik(ped, h, p, fr, did_place)
    if cnt_p > 0 and max_unreach > 0.002 then
        local closed = 0.0
        for _ = 1, 12 do
            if max_unreach <= 0.002 or closed >= 0.18 then
                break
            end
            local rx_v, ry_v = lpx - p.tx, lpy - p.ty
            local rl = math.sqrt(rx_v * rx_v + ry_v * ry_v)
            local floor_d = math.max(0.20, p.min_dist or 0.0)
            if rl <= floor_d + 1e-3 then
                break
            end
            local step_in = math.min(0.02, max_unreach * 0.65, 0.18 - closed, rl - floor_d)
            p.tx += rx_v / rl * step_in
            p.ty += ry_v / rl * step_in
            closed += step_in
            did_place = true
            max_redist, max_unreach = vx.probe_recompute_ik(ped, h, p, fr, true)
        end
    end
    if did_place then
        vx.partner_place(h, p)
    end
    local dz_parts = {}
    for ti = 1, math.min(#p.touch, 4) do
        local st = p.ik[ti]
        table.insert(dz_parts, string.format("%+.2f", if st then st.z else 0.0))
    end
    local pair_tag = if jl_dir then `FIXED-{jl_dir}({p.skel_a}/{p.skel_b})` else `{p.skel_a or 0}/{p.skel_b or 0}`
    vise.log(TAG .. string.format(
        "group probe %s [%s]: pre-placed (fwd %+.2fm, right %+.2fm), %d pts, dz %sm (redist %.2fm, err %.1fmm, tries=%d)%s",
        p.fix_key, pair_tag, shift_f, shift_r, total_pts,
        table.concat(dz_parts, "/"), max_redist, max_unreach * 1000.0, p.probe_tries,
        if cnt_p > 0 then string.format(", dyn spot (%.3f, %.3f)", dyn_r, dyn_f) else ""))
end

function vx.touch_tick(ped: string, _step: number)
    local emote = vx.partner_emote
    local fr = vx.group_fr
    if not emote or current ~= emote or not fr or #vx.partner_list == 0 then
        return
    end
    -- the clip time the plugin is at (looping emotes repeat from the end of the intro)
    local ct = current_t
    if emote.loop and emote.loop_s > 0 and ct > emote.intro_s then
        ct = emote.intro_s + (ct - emote.intro_s) % emote.loop_s
    end
    local lfx, lfy, lrx, lry = vx.ped_basis(ped, fr.fx, fr.fy)
    local leader_cmd: { [string]: { dr: number, df: number, dz: number, w: number } } = {}
    local leader_clr: { [string]: boolean } = {}
    for _, h in ipairs(vx.partner_list) do
        local p = vx.partners[h]
        if p and p.touch then
            if not p.probe_done then
                vx.probe_partner(ped, h, p, fr)
            end
            local pfx, pfy, prx, pry = vx.ped_basis(h, p.fx or fr.fx, p.fy or fr.fy)
            local part_cmd: { [string]: { dr: number, df: number, dz: number, w: number } } = {}
            local part_clr: { [string]: boolean } = {}
            for ti, tc in ipairs(p.touch) do
                local lead = tc.lead or 0.35
                local tail = tc.tail or 0.35
                local sa = vx.bone_side(tc.a)
                local sb = vx.bone_side(tc.b)
                local st = p.ik[ti]
                if not st then
                    st = { x = 0.0, y = 0.0, z = if tc.one_sided then 0.0 else (p.dh_z or 0.0), active = false }
                    p.ik[ti] = st
                end
                if ct >= tc.t0 - lead and ct <= tc.t1 + tail then
                    local w = 1.0
                    if ct < tc.t0 and lead > 1e-3 then
                        local u = math.clamp((ct - (tc.t0 - lead)) / lead, 0.0, 1.0)
                        w = u * u * (3.0 - 2.0 * u)
                    elseif ct > tc.t1 and tail > 1e-3 then
                        local u = math.clamp(1.0 - (ct - tc.t1) / tail, 0.0, 1.0)
                        w = u * u * (3.0 - 2.0 * u)
                    end
                    -- Smooth deterministic open-loop timeline interpolation with reach-aware split.
                    -- Arbitrate by highest weight per (ped, side) so overlapping/loop-wrapping windows
                    -- never overwrite an active w=1 target with an exiting w=0 command.
                    local lx, ly, lz, px_d, py_d, pz_d = vx.eval_probe_ik(st, ct)
                    local mag = math.abs(lx) + math.abs(ly) + math.abs(lz) + math.abs(px_d) + math.abs(py_d) + math.abs(pz_d)
                    if w > 1e-4 and mag > 0.004 then
                        if sa then
                            local prev = leader_cmd[sa]
                            if not prev or w > prev.w then
                                leader_cmd[sa] = { dr = lx * lrx + ly * lry, df = lx * lfx + ly * lfy, dz = lz, w = w }
                            end
                        end
                        if sb then
                            local prev = part_cmd[sb]
                            if not prev or w > prev.w then
                                part_cmd[sb] = { dr = px_d * prx + py_d * pry, df = px_d * pfx + py_d * pfy, dz = pz_d, w = w }
                            end
                        end
                        st.active = true
                    end
                elseif st.active then
                    if sa then
                        leader_clr[sa] = true
                    end
                    if sb then
                        part_clr[sb] = true
                    end
                    st.active = false
                end
            end
            for side, cmd in pairs(part_cmd) do
                vx.hand_ik_send(h, side, cmd.dr, cmd.df, cmd.dz, cmd.w)
            end
            for side in pairs(part_clr) do
                if not part_cmd[side] then
                    vx.hand_ik_send(h, side, 0.0, 0.0, 0.0, 0.0)
                end
            end
        end
    end
    for side, cmd in pairs(leader_cmd) do
        vx.hand_ik_send(ped, side, cmd.dr, cmd.df, cmd.dz, cmd.w)
    end
    for side in pairs(leader_clr) do
        if not leader_cmd[side] then
            vx.hand_ik_send(ped, side, 0.0, 0.0, 0.0, 0.0)
        end
    end
end

-- adds a correction (metres in your frame) to the role's learned fix, within TOUCH_MAX of the catalog spot;
-- returns the part that was accepted
function vx.touch_store(p, df: number, dr: number): (number, number)
    local fix = vx.touch_fix[p.fix_key] or { f = 0, r = 0 }
    local nf, nr = fix.f + df / p.k, fix.r + dr / p.k
    local m = math.sqrt(nf * nf + nr * nr)
    if m > vx.TOUCH_MAX then
        nf, nr = nf / m * vx.TOUCH_MAX, nr / m * vx.TOUCH_MAX
    end
    local af, ar = (nf - fix.f) * p.k, (nr - fix.r) * p.k
    fix.f, fix.r = nf, nr
    vx.touch_fix[p.fix_key] = fix
    return af, ar
end

function vx.touch_move(h: string, p, df: number, dr: number): (number, number)
    local fr = vx.group_fr
    local af, ar = vx.touch_store(p, df, dr)
    if af == 0 and ar == 0 then
        return 0, 0
    end
    p.tx += fr.fx * af + fr.rx * ar
    p.ty += fr.fy * af + fr.ry * ar
    vx.partner_place(h, p)
    return af, ar
end

-- one-shot group emotes (hug, high five...): the player holds the waiting pose until someone is close,
-- then the emote starts again with that person (like Fortnite's group emote request)
vx.group_waiting = nil
function vx.group_wait_tick(ped: string)
    local emote = vx.group_waiting
    if not emote or current ~= emote then
        vx.group_waiting = nil
        return
    end
    if sync_clock < (vx.group_wait_at or 0) then
        return
    end
    vx.group_wait_at = sync_clock + 0.3
    local px, py, pz = coords(ped)
    if px and #vx.group_candidates(ped, px, py :: number, pz :: number) > 0 then
        vx.group_waiting = nil
        enqueue({ kind = "play", emote = emote })
    end
end

-- every 0.15 s while partners dance: hurt / gone / dragged away partners are let go, the rest held
function vx.group_watch(ped: string?)
    if #vx.partner_list == 0 then
        return
    end
    local px, py, pz = nil, nil, nil
    if ped then
        px, py, pz = coords(ped)
    end
    for _, h in ipairs(table.clone(vx.partner_list)) do
        local p = vx.partners[h]
        if p then
            local keep = exists(h) and not guest_hurt_or_dead(h, p)
                and not in_vehicle(h) and not flag("PED::IS_PED_SWIMMING", h)
            if keep and px then
                local gx, gy, gz = coords(h)
                if not gx then
                    keep = false
                else
                    local dx, dy, dz = gx - px, (gy :: number) - (py :: number), (gz :: number) - (pz :: number)
                    -- queue roles (trail) stand their place in the line behind you
                    local lim = 6.0
                    local em = vx.partner_emote
                    local role = if em then em.group[p.role] else nil
                    if role and role.trail then
                        lim = math.max(6.0, -(tonumber(role.y) or 0) * p.k + 4.0)
                    end
                    keep = dx * dx + dy * dy + dz * dz <= lim * lim
                end
            end
            if not keep then
                vx.group_drop(h)
            elseif vx.group_moving then
                -- walking with you: group_move_tick carries it, only the pose lock is kept here
                if guest_broke_state(h, { posed = true } :: any) then
                    enforce_guest_lock(h, { posed = true, frozen = true } :: any)
                else
                    set_ik_enabled(h, false)
                end
            else
                if not p.frozen and sync_clock >= p.freeze_at
                    and (not flag("ENTITY::IS_ENTITY_IN_AIR", h) or sync_clock >= p.freeze_at + 1.2)
                then
                    local sx, sy, settled_z = coords(h)
                    if settled_z and math.abs((settled_z :: number) - p.tz) <= 0.55 then
                        p.tz = settled_z :: number
                        -- the height physics settled it at above the ground: what a moving group emote keeps
                        local g0 = vx.ground_z(sx :: number, sy :: number, settled_z :: number)
                        if g0 and (settled_z :: number) - g0 > 0.6 and (settled_z :: number) - g0 < 1.4 then
                            p.rh = (settled_z :: number) - g0
                        end
                    end
                    level_upright(h)
                    call("ENTITY::SET_ENTITY_HEADING", "h,f32->", h, p.heading)
                    call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", h, 0.0, 0.0, 0.0)
                    call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, true)
                    p.frozen = true
                    if ped and p.probe_done then
                        vx.probe_recompute_ik(ped, h, p, vx.group_fr)
                    end
                end
                -- something moved or turned it (AI, scenario exit, physics): back on its spot
                local ed, eh = vx.partner_error(h, p)
                if ed > 0.25 or math.abs(eh) > 8 then
                    p.fixes += 1
                    if p.fixes <= 5 or p.fixes % 50 == 0 then
                        vise.log(TAG .. string.format("group partner %d off its spot by %.2f m / %.0f deg (fix #%d)", p.role, ed, eh, p.fixes))
                    end
                    vx.partner_place(h, p)
                end
                if guest_broke_state(h, { posed = true } :: any) then
                    enforce_guest_lock(h, { posed = true, frozen = p.frozen } :: any)
                else
                    set_ik_enabled(h, false)
                end
            end
        end
    end
end

-- ---------------------------------------------------------------------------
-- Moving group emotes: Toony Stride and the 50-person Conga Line queue.
-- Ported from VI-Emotes 2.0.1 (lib/vi_emotes_queue.luau). These functions
-- share the group-emote state above (vx.partners, vx.partner_list,
-- vx.partner_emote, vx.group_fr) and the emote/player state of this script.
-- ---------------------------------------------------------------------------
do
    vx.group_moving = false
    vx.group_settle_until = 0
    vx.player_rh = nil
    vx.MOVE_TAU = 0.12 -- s: how closely the partners follow their moving spots
    vx.TRAIL_STEP = 0.08 -- m between trail points
    vx.TRAIL_MAX = 900 -- points: 72 m of path, enough for a 50-person Toony Stride queue
    vx.QUEUE_K = 0.97 -- queue (trail) spacing scale: Fortnite metres -> GTA, the same for every place in the line
    vx.ANKLE_REF = 0.095 -- m: a GTA ankle bone above the ground when standing, when a ped's own is unknown

    -- the lower of a ped's two ankle bones (world z); bone indices kept on p
    function vx.foot_min_z(h: string, p): number?
        local bl, br = if p then p.bi_l else nil, if p then p.bi_r else nil
        if not bl then
            local ok1, a = call("PED::GET_PED_BONE_INDEX", "h,u32->i32", h, vise.joaat("SKEL_L_Foot"))
            local ok2, b = call("PED::GET_PED_BONE_INDEX", "h,u32->i32", h, vise.joaat("SKEL_R_Foot"))
            if not ok1 or not ok2 or type(a) ~= "number" or type(b) ~= "number" or a < 0 or b < 0 then
                return nil
            end
            bl, br = a, b
            if p then
                p.bi_l, p.bi_r = a, b
            end
        end
        local oka, _, _, za = call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", h, bl)
        local okb, _, _, zb = call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", h, br)
        if not oka or not okb or type(za) ~= "number" or type(zb) ~= "number" or za == 0 or zb == 0 then
            return nil
        end
        return math.min(za, zb)
    end

    -- the point `dist` metres back along the trail from (px, py), and the way the path runs there (people joining
    -- a standing queue take their place in it, not a spot straight behind you)
    function vx.trail_point(px: number, py: number, dist: number): (number, number, number, number)
        local tr = vx.trail :: any
        local ax, ay = px, py
        local left = dist
        local lfx, lfy = 0.0, 1.0
        for i = 1, #tr do
            local b = tr[i]
            local sx, sy = b.x - ax, b.y - ay
            local sl = math.sqrt(sx * sx + sy * sy)
            if sl > 1e-4 then
                lfx, lfy = -sx / sl, -sy / sl
                if sl >= left then
                    local u = left / sl
                    return ax + sx * u, ay + sy * u, lfx, lfy
                end
                left -= sl
            end
            ax, ay = b.x, b.y
        end
        return ax - lfx * left, ay - lfy * left, lfx, lfy
    end

    -- the ground under (x, y), looking down from a metre above z (nil when the game finds none)
    function vx.ground_z(x: number, y: number, z: number): number?
        local zbuf, nbuf = buffer.create(4), buffer.create(16)
        local ok, hit = call("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "v3,buf,buf->b", x, y, z + 1.0, zbuf, nbuf)
        if ok and hit == true then
            local g = buffer.readf32(zbuf, 0)
            if g == g and math.abs(g - z) < 3.0 then
                return g
            end
        end
        return nil
    end

    -- the trail at the start of a walk: from you back through the partners where they stand (role order), then
    -- straight on, so nobody jumps onto a line it is not on
    function vx.trail_seed(px: number, py: number, pz: number, fx: number, fy: number)
        local tr = { { x = px, y = py, z = pz } }
        local emote = vx.partner_emote
        local order = {}
        for _, h in ipairs(vx.partner_list) do
            local p = vx.partners[h]
            local role = if p and emote then emote.group[p.role] else nil
            if p and role and role.trail then
                table.insert(order, { d = -(tonumber(role.y) or 0), p = p })
            end
        end
        table.sort(order, function(u, v)
            return u.d < v.d
        end)
        local lx, ly, dx, dy = px, py, -fx, -fy
        for _, o in ipairs(order) do
            local sx, sy = o.p.tx - lx, o.p.ty - ly
            local sl = math.sqrt(sx * sx + sy * sy)
            if sl > 0.05 then
                table.insert(tr, { x = o.p.tx, y = o.p.ty, z = pz })
                lx, ly, dx, dy = o.p.tx, o.p.ty, sx / sl, sy / sl
            end
        end
        for i = 1, 30 do
            table.insert(tr, { x = lx + dx * i * 0.1, y = ly + dy * i * 0.1, z = pz })
        end
        vx.trail = tr
    end

    function vx.group_move_set(ped: string, on: boolean)
        local emote = vx.partner_emote
        if on and (not emote or current ~= emote or not emote.walk or #vx.partner_list == 0) then
            return
        end
        if on == vx.group_moving then
            if not on and emote and current == emote and emote.walk and vx.group_fr then
                -- walked with nobody along yet: people who join now take spots around where you stopped
                vx.group_fr = vx.group_frame(ped) or vx.group_fr
            end
            return
        end
        vx.group_moving = on
        if not emote then
            return
        end
        if on then
            vx.trail = nil -- seeded from where everyone stands on the first step
            vx.group_settle_until = 0
            vx.my_fs, vx.ft_n, vx.me_bones = {}, 0, nil -- feet samples: walking ones only
            for _, h in ipairs(vx.partner_list) do
                local p = vx.partners[h]
                if p then
                    p.fs = nil
                end
            end
        else
            vx.group_settle_until = sync_clock + 0.7
        end
        for _, h in ipairs(vx.partner_list) do
            local p = vx.partners[h]
            local role = if p then emote.group[p.role] else nil
            if p and role then
                local clip = tostring(role.clip)
                if on then
                    -- stays frozen while carried (group_move_tick moves it): an unfrozen ped moved every frame
                    -- goes into GTA's in-air state (fall pose under the clip: feet up, toes pointing up)
                    p.frozen = false
                    p.mv_t = 0.0
                    p.freeze_at = math.huge
                    call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, true)
                    pose_play(h, clip .. "_move", { sync = "1", sync_clip = emote.pose .. "_move", fixed_facing = "1", blend = vx.WALK_BLEND })
                else
                    pose_play(h, clip, { sync = "1", sync_clip = emote.pose, fixed_facing = "1", blend = vx.WALK_BLEND })
                    -- frozen once it has glided onto its spot (group_move_tick keeps carrying it until then)
                    p.freeze_at = vx.group_settle_until + 0.05
                end
            end
        end
        if not on then
            -- the formation now stands where you stopped (people who join later take spots around here)
            local nfr = vx.group_frame(ped)
            if nfr then
                vx.group_fr = nfr
            end
        end
        vise.log(TAG .. string.format("group %s: %d partner(s) %s", tostring(emote.pose), #vx.partner_list,
            if on then "walk with you" else "stop with you"))
    end

    function vx.group_move_tick(ped: string, step: number)
        local emote = vx.partner_emote
        local settling = not vx.group_moving and sync_clock < vx.group_settle_until
        if not emote or current ~= emote or not ((vx.group_moving and walking) or settling) then
            return
        end
        local px, py, pz = coords(ped)
        local fr = vx.group_fr
        if not px or not fr then
            return
        end
        local hd = heading(ped)
        local fx, fy, rx, ry = vx.ped_basis(ped, -math.sin(hd), math.cos(hd))
        local ease = 1.0 - math.exp(-step / vx.MOVE_TAU)
        -- your own root height above the ground, as physics keeps it (10x a second)
        vx.player_rh_t = (vx.player_rh_t or 0.0) - step
        if vx.player_rh_t <= 0 then
            vx.player_rh_t = 0.1
            local g = vx.ground_z(px, py :: number, pz :: number)
            if g and (pz :: number) - g > 0.6 and (pz :: number) - g < 1.4 then
                vx.player_rh = (pz :: number) - g
            end
        end
        -- single-file roles (trail = true) walk on your path: the trail is where you were, newest first
        if not vx.trail then
            vx.trail_seed(px, py :: number, pz :: number, fx, fy)
        end
        local tr = vx.trail :: any
        if (px - tr[1].x) ^ 2 + ((py :: number) - tr[1].y) ^ 2 > vx.TRAIL_STEP * vx.TRAIL_STEP then
            table.insert(tr, 1, { x = px, y = py :: number, z = pz :: number })
            if #tr > vx.TRAIL_MAX then
                table.remove(tr)
            end
        end
        -- every queue spot on the trail in ONE walk along it (a 50-person line would walk it 50 times)
        local want = {}
        for _, h in ipairs(vx.partner_list) do
            local p = vx.partners[h]
            local role = if p then emote.group[p.role] else nil
            if p and role and role.trail and not p.frozen then
                -- one spacing for the whole line (each partner's own size would let neighbours overlap)
                table.insert(want, { p = p, d = math.max(0.3, -(tonumber(role.y) or 0) * vx.QUEUE_K) })
            end
        end
        if #want > 0 then
            table.sort(want, function(u, v)
                return u.d < v.d
            end)
            local ax, ay, az = px, py :: number, pz :: number
            local walked, wi = 0.0, 1
            local lfx, lfy = fx, fy
            for i = 1, #tr do
                local b = tr[i]
                local sx, sy = b.x - ax, b.y - ay
                local sl = math.sqrt(sx * sx + sy * sy)
                if sl > 1e-4 then
                    lfx, lfy = -sx / sl, -sy / sl
                    while wi <= #want and want[wi].d <= walked + sl do
                        local u = (want[wi].d - walked) / sl
                        want[wi].p.tw = { ax + sx * u, ay + sy * u, az + (b.z - az) * u, lfx, lfy }
                        wi += 1
                    end
                    walked += sl
                end
                ax, ay, az = b.x, b.y, b.z
                if wi > #want then
                    break
                end
            end
            -- past the end of the trail: on along its last direction
            while wi <= #want do
                local extra = want[wi].d - walked
                want[wi].p.tw = { ax - lfx * extra, ay - lfy * extra, az, lfx, lfy }
                wi += 1
            end
        end
        local my_rh = vx.player_rh or 1.0
        -- feet samples: you and every partner at the same moments, 10x a second; a window is 12 of them (1.2 s)
        local function low_mean(t): number?
            if not t or #t < 6 then
                return nil
            end
            local s = table.clone(t)
            table.sort(s)
            local k = math.max(1, #s // 4)
            local sum = 0.0
            for i = 1, k do
                sum += s[i]
            end
            return sum / k
        end
        vx.ft_t = (vx.ft_t or 0.1) - step
        local ft_sample = vx.ft_t <= 0
        local ft_window = false
        local my_low = nil
        if ft_sample then
            vx.ft_t = 0.1
            vx.ft_n = (vx.ft_n or 0) + 1
            ft_window = vx.ft_n % 12 == 0
            vx.me_bones = vx.me_bones or {}
            local fz = vx.foot_min_z(ped, vx.me_bones)
            if fz and vx.player_rh then
                local fs = vx.my_fs or {}
                vx.my_fs = fs
                table.insert(fs, fz - ((pz :: number) - vx.player_rh))
                if #fs > 12 then
                    table.remove(fs, 1)
                end
            end
            if ft_window then
                my_low = low_mean(vx.my_fs)
            end
        end
        local adj_ease = 1.0 - math.exp(-step / 0.8)
        for _, h in ipairs(vx.partner_list) do
            local p = vx.partners[h]
            local role = if p then emote.group[p.role] else nil
            if p and role and not p.frozen then
                local x = (tonumber(role.x) or 0) * p.k
                local y = (tonumber(role.y) or 0) * p.k
                local wx = px + rx * x + fx * y
                local wy = (py :: number) + ry * x + fy * y
                local wz0 = pz :: number
                local tfx, tfy = fx, fy
                if role.trail and p.tw then
                    wx, wy, wz0, tfx, tfy = p.tw[1], p.tw[2], p.tw[3], p.tw[4], p.tw[5]
                end
                -- feet on the ground, as yours are: 10x a second its lower foot's height above its ground is noted
                -- (at the same moments as yours); every 1.2 s the planted level (the mean of the lowest quarter) is
                -- compared with yours, each against its own standing ankle height. Half the difference goes into
                -- rh_adj, and the height follows rh_adj slowly (rh_adj_s, 0.8 s): a sudden 1-3 cm correction every
                -- window, from a minimum of only six samples, made the partners hop.
                if p.gz and ft_sample then
                    local fz = vx.foot_min_z(h, p)
                    if fz then
                        local fs = p.fs or {}
                        p.fs = fs
                        table.insert(fs, fz - p.gz)
                        if #fs > 12 then
                            table.remove(fs, 1)
                        end
                    end
                    if ft_window and my_low and vx.group_moving then
                        local theirs = low_mean(p.fs)
                        if theirs then
                            local err = (theirs - (p.ankle0 or vx.ANKLE_REF)) - (my_low - vx.ANKLE_REF)
                            if math.abs(err) > 0.01 then
                                p.rh_adj = math.clamp((p.rh_adj or 0.0) - err * 0.5, -0.15, 0.15)
                            end
                        end
                    end
                end
                p.rh_adj_s = (p.rh_adj_s or p.rh_adj or 0.0) + ((p.rh_adj or 0.0) - (p.rh_adj_s or p.rh_adj or 0.0)) * adj_ease
                local rh = (p.rh or my_rh) + p.rh_adj_s
                -- the ground under the spot (10x a second); until it is known, your ground level
                p.mv_t = (p.mv_t or 0.0) - step
                if p.mv_t <= 0 then
                    p.mv_t = 0.1
                    local g = vx.ground_z(wx, wy, wz0 - my_rh + rh)
                    if g and math.abs(g - (wz0 - my_rh)) <= 0.8 then
                        p.gz = g
                    elseif not g then
                        p.gz = wz0 - my_rh
                    end
                end
                local wz = (p.gz or (wz0 - my_rh)) + rh
                local far = (wx - p.tx) ^ 2 + (wy - p.ty) ^ 2 > 2.5 * 2.5
                local a = if far then 1.0 else ease
                p.tx += (wx - p.tx) * a
                p.ty += (wy - p.ty) * a
                p.tz += (wz - p.tz) * (if far then 1.0 else ease)
                local th
                if role.trail then
                    -- face along the path: heading from its forward vector, in the game's own turning sense
                    th = (if fr.ys > 0 then math.atan2(-tfx, tfy) else math.atan2(tfx, tfy)) % (2 * math.pi)
                    p.fx, p.fy = tfx, tfy
                else
                    th = (hd + fr.ys * math.rad(tonumber(role.yaw) or 0)) % (2 * math.pi)
                    local ryaw = fr.ys * math.rad(tonumber(role.yaw) or 0)
                    p.fx = fx * math.cos(ryaw) - fy * math.sin(ryaw)
                    p.fy = fx * math.sin(ryaw) + fy * math.cos(ryaw)
                end
                local dh = (th - p.heading + 3 * math.pi) % (2 * math.pi) - math.pi
                p.heading = (p.heading + dh * a) % (2 * math.pi)
                p.tx_base, p.ty_base = p.tx, p.ty
                -- moved while frozen (no physics: never "in the air"); if the game refuses to move a frozen ped,
                -- it is let go for the move and frozen again
                if p.mv_unfreeze then
                    call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, false)
                elseif not p.mv_held then
                    call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, true)
                    p.mv_held = true
                end
                call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", h, p.tx, p.ty, p.tz, false, false, false, 0.0)
                call("ENTITY::SET_ENTITY_HEADING", "h,f32->", h, p.heading)
                if p.mv_unfreeze then
                    call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, true)
                end
                p.mv_chk = (p.mv_chk or 0.5) - step
                if p.mv_chk <= 0 then
                    p.mv_chk = 0.5
                    local cx, cy = coords(h)
                    if cx and not p.mv_unfreeze and (cx - p.tx) ^ 2 + ((cy :: number) - p.ty) ^ 2 > 0.3 * 0.3 then
                        p.mv_unfreeze = true
                        vise.log(TAG .. string.format("group move: partner %d did not move while frozen (%.2f m off): unfreeze per step", p.role,
                            math.sqrt((cx - p.tx) ^ 2 + ((cy :: number) - p.ty) ^ 2)))
                    end
                end
            end
        end
        -- every 3 s while walking: how high the feet are above the ground (you and each partner), for the log
        vx.mv_diag_t = (vx.mv_diag_t or 0.0) + step
        if vx.group_moving and vx.mv_diag_t >= 3.0 then
            vx.mv_diag_t = 0.0
            local function feet(h: string): string
                local _, _, lz = vx.bone_at(h, "SKEL_L_Foot")
                local _, _, rz = vx.bone_at(h, "SKEL_R_Foot")
                local x, y, z = coords(h)
                if not lz or not rz or not x then
                    return "?"
                end
                local g = vx.ground_z(x, y :: number, z :: number)
                if not g then
                    return "?"
                end
                return string.format("feet %+.2f root %.2f%s", math.min(lz :: number, rz :: number) - g, (z :: number) - g,
                    if flag("ENTITY::IS_ENTITY_IN_AIR", h) then " IN AIR" else "")
            end
            local parts = { "you " .. feet(ped) }
            for i, h in ipairs(vx.partner_list) do
                local p = vx.partners[h]
                if p and i <= 6 then
                    table.insert(parts, string.format("#%d %s (rh %s adj %+.3f ankle %s)", p.role, feet(h),
                        if p.rh then string.format("%.2f", p.rh) else "-", p.rh_adj or 0.0,
                        if p.ankle0 then string.format("%.3f", p.ankle0) else "-"))
                end
            end
            if #vx.partner_list > 6 then
                table.insert(parts, `+{#vx.partner_list - 6} more`)
            end
            vise.log(TAG .. "group move: " .. table.concat(parts, ", "))
        end
    end

    -- Conga Line (the wheel's Conga key): with a moving emote on (the ones marked W), the people nearby line up
    -- single file behind you and do the same emote, walking your path like Toony Stride's queue. It borrows the
    -- group emote machinery: while it is on, the emote carries CONGA_N single-file roles (emote.group); they
    -- go again when you turn it off or play something else (vx.conga_tick).
    vx.CONGA_N = 50
    vx.conga_emote = nil
    function vx.conga_roles(emote)
        if not emote.conga_roles then
            local r = {}
            for i = 1, vx.CONGA_N do
                r[i] = { clip = emote.pose, x = 0.0, y = -1.1 * i, yaw = 0.0, trail = true }
            end
            emote.conga_roles = r
        end
        return emote.conga_roles
    end
    local function conga_end()
        local em = vx.conga_emote
        vx.conga_emote = nil
        if em then
            em.group = nil
            if vx.partner_emote == em then
                vx.group_release()
            end
        end
    end
    -- toggled from the wheel (job "conga"): party_on / end_party / toast come from vi_emotes.luau
    function vx.conga_toggle(ped: string?, party_on: boolean, end_party, toast)
        if vx.conga_emote then
            conga_end()
            toast("Conga Line off")
            vise.log(TAG .. "conga line off")
            return
        end
        local em = current
        if not ped or not em or not em.walk or em.kind ~= "rdr" then
            toast("Conga Line: play a moving emote (W) first")
            return
        end
        if em.group then
            toast(`{em.label} is already a group emote`)
            return
        end
        if party_on then
            end_party(false)
        end
        em.group = vx.conga_roles(em)
        vx.conga_emote = em
        vx.group_start(ped, em)
        if walking and #vx.partner_list > 0 then
            vx.group_move_set(ped, true)
        end
        toast(`Conga Line: people nearby join behind you ({em.label})`)
        vise.log(TAG .. `conga line on: {em.pose}, {#vx.partner_list} joined at once`)
    end
    -- the conga emote stopped or another one was played: the line breaks up
    function vx.conga_tick()
        if vx.conga_emote and current ~= vx.conga_emote then
            conga_end()
            vise.log(TAG .. "conga line off (emote changed)")
        end
    end
end

-- Fast, non-yielding round-robin guest maintenance (stays well under VISE's 120k step budget
-- without ever blocking music, player input, or recruitment):
-- * Always checks the closest nearby guests (<= 45m) + a rolling slice of 45 guests per tick.
-- * Immediately unfreezes & releases any guest hit by a vehicle, hurt, ragdolled, or killed.
-- * Freezes detached/settling guests once grounded, retries fallback poses, and blocks AI overrides.
local watch_cursor = 1

local function maintain_one_guest(h: string, g: GuestState, px: number?, py: number?, pz: number?, r2: number, drop_r2: number): boolean
    -- dead / ragdoll / hit / hurt and the distance are checked every pass (0.15 s); vehicle, water,
    -- broken-out tasks and the IK switch only every second one: about half the calls per guest
    g.pass = (g.pass or 0) + 1
    local light = g.posed and g.frozen == true and g.pass % 2 == 0
    local keep, hurt = can_keep_guest(h, g, light)
    local d2 = g.d2 or 0
    if keep and px then
        local gx, gy, gz = coords(h)
        if gx then
            local dx, dy, dz = gx - px, (gy :: number) - (py :: number), (gz :: number) - (pz :: number)
            d2 = dx * dx + dy * dy + dz * dz
            g.d2 = d2
            if current ~= nil and d2 > drop_r2 then
                keep = false
            end
        else
            keep = false
        end
    end
    if not keep then
        release_guest(h)
        guests[h] = nil
        if hurt then
            injured_until[h] = sync_clock + 8.0
        end
        return false
    end
    if not g.frozen and sync_clock >= (g.freeze_at or 0) then
        if not flag("ENTITY::IS_ENTITY_IN_AIR", h) or sync_clock >= (g.freeze_at or 0) + 1.2 then
            level_upright(h)
            call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", h, 0.0, 0.0, 0.0)
            call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, true)
            g.frozen = true
        end
    end
    if d2 <= 65 * 65 and not light then
        if guest_broke_state(h, g) then
            enforce_guest_lock(h, g)
        elseif g.posed then
            set_ik_enabled(h, false)
        end
    end
    if not g.posed and g.retry_pose and sync_clock >= (g.retry_at or 0) and d2 <= r2 and pose_usable(sync_emote) then
        g.retry_at = sync_clock + RESCAN_INTERVAL
        clear_tasks(h, true)
        level_upright(h)
        local ok, posed = start_on_guest(h, sync_emote)
        if ok then
            g.posed = posed
            lock_guest_state(h, true, posed)
            if posed then
                g.retry_pose = false
            end
        end
    end
    return true
end

local function watch_guests(ped: string?)
    local n = #guest_list
    if n == 0 or not sync_emote then
        return
    end
    local px, py, pz = nil, nil, nil
    if ped then
        px, py, pz = coords(ped)
    end
    local r2 = settings.sync_radius * settings.sync_radius
    local drop_r = settings.sync_radius + 25
    local drop_r2 = drop_r * drop_r
    local near_r2 = 45 * 45

    local checked: { [string]: boolean } = {}
    local dropped = false
    local done = 0
    -- each guest costs ~15-25 native calls: yield regularly so a big crowd never runs this tick
    -- handler past VISE's 120k-safepoint budget (an overrun stops the handler for good: no more
    -- NPC upkeep, and Y / wheel jobs are never processed again until the script reloads)
    local function pace()
        done += 1
        if done % 20 == 0 then
            yield_tick()
        end
    end

    -- 1) Always check nearby visible guests (within 45m, up to 35 closest)
    local near_done = 0
    for _, h in ipairs(guest_list) do
        local g = guests[h]
        if g and (g.d2 or 0) <= near_r2 then
            checked[h] = true
            if not maintain_one_guest(h, g, px, py, pz, r2, drop_r2) then
                dropped = true
            end
            pace()
            near_done += 1
            if near_done >= 35 then
                break
            end
        end
    end

    -- 2) Rolling slice of 45 guests across the full crowd so all 500 guests stay fresh without lag
    local batch = math.min(n, 45)
    for _ = 1, batch do
        if watch_cursor > n then
            watch_cursor = 1
        end
        local h = guest_list[watch_cursor]
        watch_cursor += 1
        if h and not checked[h] then
            local g = guests[h]
            if g then
                checked[h] = true
                if not maintain_one_guest(h, g, px, py, pz, r2, drop_r2) then
                    dropped = true
                end
                pace()
            else
                dropped = true
            end
        end
    end

    if dropped then
        local kept = {}
        for _, h in ipairs(guest_list) do
            if guests[h] then
                table.insert(kept, h)
            end
        end
        guest_list = kept
        ui.sync_count = #guest_list
    end
end

-- Fast, non-yielding area rescan & recruitment:
-- Recruits the closest 60 new NPCs immediately on frame 0; if more remain, schedules a quick
-- follow-up pass (0.08s) so huge crowds (400+) fill in under half a second with zero stalls.
local function recruit(ped: string)
    if not sync_emote then
        return
    end
    local px, py, pz = coords(ped)
    if not px then
        return
    end
    for ih, until_t in pairs(injured_until) do
        if sync_clock >= until_t then
            injured_until[ih] = nil
        end
    end
    local r2 = settings.sync_radius * settings.sync_radius

    -- Clean out any nil entries from guest_list
    local kept = {}
    for _, h in ipairs(guest_list) do
        if guests[h] then
            table.insert(kept, h)
        end
    end
    guest_list = kept

    -- Pass 1 (cheap, 1 native per ped): everyone in range, skipping already-recruited guests.
    -- The 10+ eligibility natives run only in pass 2, lazily, for the closest candidates we actually
    -- take. Both passes yield regularly: a 500 m / 500-ped crowd used to run this non-yielding scan
    -- past VISE's 120k-safepoint budget, which stops the whole worker tick handler for good (NPCs
    -- left frozen half-recruited, upkeep gone, and Y / wheel jobs never processed again).
    local emote = sync_emote
    local scanned = all_world_peds(ped, px, py :: number, pz :: number)
    -- yield before the first native batch too: the ped scan above can already have used a
    -- big slice of this frame's safepoint budget, and the per-ped coords loop is where the
    -- 100-190 ms vise-luau hitches on emote start came from.
    yield_tick()
    if sync_emote ~= emote then
        return
    end
    local candidates: { { h: string, d2: number } } = {}
    for i, h in ipairs(scanned) do
        if h ~= ped
            and not guests[h]
            and not (injured_until[h] and sync_clock < injured_until[h])
        then
            local x, y, z = coords(h)
            if x then
                local dx, dy, dz = x - px, (y :: number) - py, (z :: number) - (pz :: number)
                local d2 = dx * dx + dy * dy + dz * dz
                if d2 <= r2 then
                    table.insert(candidates, { h = h, d2 = d2 })
                end
            end
        end
        if i % 40 == 0 then
            yield_tick()
            if sync_emote ~= emote then
                return
            end
        end
    end
    if sync_emote ~= emote then
        return
    end
    table.sort(candidates, function(a, b)
        return a.d2 < b.d2
    end)

    local recruited_now = 0
    local checks = 0
    local MAX_PER_PASS = 60
    for _, cand in ipairs(candidates) do
        if sync_emote ~= emote then
            return
        end
        checks += 1
        if checks % 25 == 0 then
            yield_tick()
            if sync_emote ~= emote then
                return
            end
        end
        if guests[cand.h]
            or flag("PED::IS_PED_A_PLAYER", cand.h)
            or not flag("PED::IS_PED_HUMAN", cand.h)
            or not can_recruit_guest(cand.h)
        then
            continue
        end
        if recruited_now >= MAX_PER_PASS then
            -- More NPCs still waiting in the area: grab the next batch almost immediately
            recruit_t = math.max(recruit_t, RESCAN_INTERVAL - 0.08)
            break
        end
        if #guest_list >= settings.sync_max then
            -- If full, evict the farthest guest when a noticeably closer NPC is right next to us
            local far_idx: number? = nil
            local far_d2 = cand.d2 + 100
            for gidx, gh in ipairs(guest_list) do
                local gg = guests[gh]
                local gd2 = if gg then (gg.d2 or 0) else 0
                if gd2 > far_d2 then
                    far_d2 = gd2
                    far_idx = gidx
                end
            end
            if not far_idx then
                break
            end
            local evicted = table.remove(guest_list, far_idx :: number) :: string
            release_guest(evicted)
            guests[evicted] = nil
        end
        local h = cand.h
        local was_attached_obj = flag("ENTITY::IS_ENTITY_ATTACHED_TO_ANY_OBJECT", h)
        local in_scen = is_in_scenario(h)
        lock_guest_state(h, true, pose_usable(sync_emote))
        call("ENTITY::CLEAR_ENTITY_LAST_DAMAGE_ENTITY", "h->", h)
        if was_attached_obj then
            call("ENTITY::DETACH_ENTITY", "h,b,b->", h, true, true)
        end
        if in_scen then
            call("PED::SET_PED_SHOULD_PLAY_IMMEDIATE_SCENARIO_EXIT", "h->", h)
        end
        call("TASK::CLEAR_PED_SECONDARY_TASK", "h->", h)
        clear_tasks(h, true)
        local was_tilted = level_upright(h)
        call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", h, 0.0, 0.0, 0.0)
        local ok, posed = start_on_guest(h, sync_emote)
        if ok then
            local freeze_now = not was_attached_obj and not in_scen and not was_tilted and not flag("ENTITY::IS_ENTITY_IN_AIR", h)
            if freeze_now then
                call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, true)
            end
            guests[h] = {
                posed = posed,
                retry_pose = false,
                retry_at = 0,
                frozen = freeze_now,
                freeze_at = if freeze_now then 0 else sync_clock + 0.45,
                hp = health(h),
                d2 = cand.d2,
            }
            table.insert(guest_list, h)
            recruited_now += 1
            if recruited_now % 12 == 0 then
                yield_tick()
            end
        else
            lock_guest_state(h, false, true)
        end
    end
    ui.sync_count = #guest_list
    if ui.sync_count ~= last_sync_logged then
        last_sync_logged = ui.sync_count
        vise.log(TAG .. `sync: {ui.sync_count} dancing ({#scanned} world peds scanned)`)
    end
end

-- every guest switches to the new emote (closest first, batched every 60 guests)
local function switch_guests(emote)
    sync_emote = emote
    local snap = table.clone(guest_list)
    table.sort(snap, function(a, b)
        local ga, gb = guests[a], guests[b]
        return (if ga then (ga.d2 or 0) else 0) < (if gb then (gb.d2 or 0) else 0)
    end)
    for idx, h in ipairs(snap) do
        if sync_emote ~= emote then
            break
        end
        if guests[h] and exists(h) then
            local g = guests[h]
            local was_frozen = if g then g.frozen == true else false
            local freeze_at = if g then (g.freeze_at or 0) else 0
            local hp = if g then g.hp else health(h)
            local d2 = if g then g.d2 else 0
            if g and g.posed and not pose_usable(emote) then
                pose_stop(h)
            end
            clear_tasks(h, true)
            local _, posed = start_on_guest(h, emote)
            lock_guest_state(h, true, posed)
            guests[h] = {
                posed = posed,
                retry_pose = false,
                retry_at = 0,
                frozen = was_frozen,
                freeze_at = freeze_at,
                hp = hp,
                d2 = d2,
            }
        end
        if idx % 60 == 0 then
            yield_tick()
        end
    end
end

-- ---------------------------------------------------------------------------
-- Jobs (worker tick: may wait)
-- ---------------------------------------------------------------------------

local start_health = nil :: number?

local function stop_player(ped: string?)
    if ped and current then
        if current_posed then
            pose_stop(ped)
            set_ik_enabled(ped, true)
            set_player_anim_lock(ped, false)
            if walking or walk_mbr ~= nil then
                clear_walk(ped)
            end
        else
            clear_tasks(ped, false)
        end
    end
    current = nil
    current_posed = false
    vx.group_waiting = nil
    walking = false
    ui.walking = false
    ui.playing = nil
end

-- Rotation lock: while a posed emote plays the player has no task of its own, so GTA VI's on-foot
-- player control keeps turning the character toward the camera when you look around. Stop it at the
-- source: a scripted stand-still task replaces that control task for as long as the emote plays
-- (movement keys are read by this script, so stopping / walking still works). It is dropped while a
-- walking emote walks, when the setting is OFF, and with "Movement cancels emote" OFF while you move.
-- A heading hold stays behind it as a safety net (it does nothing while the task holds).
vx.heading_lock = nil
vx.heading_ped = nil
vx.rot_task_ped = nil

function vx.release_rotation(clear: boolean)
    local h = vx.rot_task_ped
    vx.rot_task_ped = nil
    vx.heading_lock = nil
    if h and clear and exists(h) then
        clear_tasks(h, false)
    end
end

function vx.hold_rotation(ped: string, moving: boolean)
    local moving_free = not settings.cancel_on_move and moving
    if not settings.lock_rotation or walking or moving_free then
        if vx.rot_task_ped then
            vx.release_rotation(true)
        end
        vx.heading_lock = nil
        return
    end
    if vx.rot_task_ped ~= ped then
        call("TASK::TASK_STAND_STILL", "h,i32->", ped, -1)
        vx.rot_task_ped = ped
        vx.heading_lock = heading(ped)
        vx.heading_ped = ped
        return
    end
    if vx.heading_lock == nil or vx.heading_ped ~= ped then
        vx.heading_lock = heading(ped)
        vx.heading_ped = ped
        return
    end
    local d = (heading(ped) - (vx.heading_lock :: number) + 540) % 360 - 180
    if math.abs(d) > 1.0 then
        call("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, vx.heading_lock)
    end
end

local function do_play(emote, from_sync: boolean?, from_dj: boolean?)
    local ped = player_ped()
    if not ped then
        return
    end
    if not can_emote(ped) then
        toast("Cannot emote right now")
        return
    end
    if current and current_posed and (walking or walk_mbr ~= nil) then
        clear_walk(ped)
    end
    if current and not current_posed then
        clear_tasks(ped, true)
    end
    walking = false
    ui.walking = false
    walk_phase = 0.0

    local posed = pose_usable(emote)
    -- VI-Emotes 2.0.1: a group emote holds its solo/waiting pose while nobody is within 3 m
    local wait_solo = false
    if posed and type(emote.group) == "table" and emote.solo then
        local wx, wy, wz = coords(ped)
        wait_solo = wx ~= nil and #vx.group_candidates(ped, wx, wy :: number, wz :: number) == 0
    end
    if posed then
        if not current then
            clear_tasks(ped, true)
        end
        set_player_anim_lock(ped, true)
        set_ik_enabled(ped, false)
        local played_clip = if wait_solo then emote.solo else vx.pick_group_player_clip(ped, emote)
        if wait_solo then
            vx.group_player_clip = nil
            vx.group_jl_dir = nil
        end
        pose_play(ped, played_clip)
        if emote.walk then
            prime_walk(ped, emote.walk_speed)
        end
        vise.log(TAG .. "pose: " .. tostring(played_clip))
    else
        if current and current_posed then
            pose_stop(ped)
            set_ik_enabled(ped, true)
            set_player_anim_lock(ped, false)
        end
        if not start_scenario(ped, emote.hash or DEFAULT_DANCE) then
            current = nil
            ui.playing = nil
            music_stop()
            toast("Emote unavailable: " .. emote.label)
            return
        end
    end
    -- group emotes end Party Mode NPC sync (the partners are handled by the group system)
    if emote.group and (sync_on or #guest_list > 0) then
        end_sync(false)
        if settings.party_group_toast then
            toast("Party Mode off (group emote)")
        end
    end
    -- VI-Emotes 2.0.1: a group emote (Conga Line included) starts its partner machinery
    if posed and type(emote.group) == "table" and #emote.group > 0 and not wait_solo then
        vx.group_start(ped, emote)
    elseif #vx.partner_list > 0 or vx.partner_emote then
        vx.group_release()
    end
    vx.group_waiting = if wait_solo then emote else nil
    if wait_solo and settings.group_wait_toast then
        toast(`{emote.label}: waiting for someone within {vx.GROUP_RADIUS} m`)
    end
    current = emote
    current_posed = posed
    current_t = 0
    vx.speed_sent = 1.0 -- the plugin starts every clip at 100 %
    vx.speed_ped = ped
    vx.speed_again = nil
    if not from_dj and not from_sync then
        vx.remember(emote.id)
    end
    start_health = health(ped)
    last_emote = emote
    ui.playing = emote.label
    ui_sound("play")
    local x, y, z = coords(ped)
    if wait_solo then
        music_stop()
    elseif x then
        music_start(emote, x, y :: number, z :: number)
    end

    if not wait_solo and not emote.group and (sync_on or #guest_list > 0 or (settings.party_auto and emote.party)) then
        if sync_emote ~= emote or (not from_sync and #guest_list > 0) then
            switch_guests(emote)
        end
        sync_emote = emote
        if not from_sync then
            recruit(ped)
            recruit_t = math.max(recruit_t, RESCAN_INTERVAL - 0.15)
        end
    end
end

local function do_stop(everyone: boolean)
    local ped = player_ped()
    stop_player(ped)
    -- VI-Emotes 2.0.1: the emote ended, so its group partners (and a Conga Line) let go
    vx.group_release()
    vx.group_moving = false
    vx.group_settle_until = 0
    if everyone or (not sync_on and #guest_list == 0) then
        music_stop()
        -- releasing a big guest list is dozens of natives per guest: let the worker breathe
        -- first so the frame that ends an emote does not stall
        yield_tick()
        end_sync(true)
    elseif music.emote and ped then
        -- Synced NPCs keep dancing until manually unlocked (Y or Reset): music stays with them
        local x, y, z = coords(ped)
        if x then
            music.anchor = { x, y :: number, z :: number }
        end
    end
end

local function do_reset()
    local ped = player_ped()
    pose_stop(nil)
    music_stop()
    time_scale(1.0)
    if ped then
        set_ik_enabled(ped, true)
        set_player_anim_lock(ped, false)
        clear_walk(ped)
        call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, false)
        clear_tasks(ped, true)
        level_upright(ped)
    end
    vx.group_release()
    vx.group_waiting = nil
    vx.group_moving = false
    vx.group_settle_until = 0
    vx.conga_emote = nil
    current = nil
    current_posed = false
    walking = false
    ui.walking = false
    ui.playing = nil
    end_sync(true)
    toast("Reset: emote & NPC sync stopped")
end

local function do_sync()
    local ped = player_ped()
    if not ped then
        return
    end
    if sync_on or #guest_list > 0 then
        if not current then
            music_stop()
        end
        end_sync(true)
        if settings.show_hud then
            toast("NPC sync: OFF")
        end
        return
    end
    local emote = current or last_emote
    if not emote then
        toast("Play an emote first, then press " .. settings.sync_key)
        return
    end
    sync_on = true
    -- you dance it too, from the start, so everyone is in time
    do_play(emote, true)
    if current ~= emote then
        sync_on = false
        return
    end
    sync_emote = emote
    recruit(ped)
    recruit_t = math.max(recruit_t, RESCAN_INTERVAL - 0.15)
    if settings.show_hud then
        toast(`NPC sync: {ui.sync_count} dancing with you`)
    end
end

local function do_walk(on: boolean)
    local ped = player_ped()
    if not ped or not current or not current_posed or not current.walk then
        walking = false
        ui.walking = false
        return
    end
    if on then
        walking = true
        ui.walking = true
        if not walk_mbr then
            prime_walk(ped, current.walk_speed)
        end
        local opts = { keep_phase = "1" }
        if walk_phase > 0 then
            opts.phase = string.format("%.4f", walk_phase)
        end
        pose_play(ped, current.move_pose or (current.pose .. "_move"), opts)
        vx.group_move_set(ped, true)
    else
        walking = false
        ui.walking = false
        call("PED::SET_PED_MOVE_RATE_OVERRIDE", "h,f32->", ped, 1.0)
        local opts = { loop = "1", keep_phase = "1" }
        if walk_phase > 0 then
            opts.phase = string.format("%.4f", walk_phase)
        end
        pose_play(ped, current.pose, opts)
        vx.group_move_set(ped, false)
    end
end

-- A source pose failure must never leave a frozen pose behind or masquerade as a different dance.
local function do_fallback(h: string, clip: string, reason: string?)
    local ped = player_ped()
    if ped and h == ped then
        if current and current_posed and current.pose and string.sub(clip, 1, #current.pose) == current.pose then
            do_stop(false)
            toast("Source animation unavailable; playback stopped")
        end
        return
    end
    local g = guests[h]
    if g then
        local key = if reason and reason ~= "" then reason else "prep"
        vx.fallback_counts[key] = (vx.fallback_counts[key] or 0) + 1
    end
    if g and g.posed and sync_emote then
        pose_stop(h)
        g.posed = false
        if reason == "no_skel" or reason == "no_pass" or reason == "lost" or reason == "full" then
            g.retry_pose = true
            g.retry_at = sync_clock + RESCAN_INTERVAL
        end
        if exists(h) then
            set_ik_enabled(h, true)
            -- Clear TASK_STAND_STILL before starting fallback scenario so the NPC never freezes stiff
            clear_tasks(h, true)
            start_scenario(h, sync_emote.hash or DEFAULT_DANCE)
        end
    end
end

local wheel_scroll = 0      -- pending mouse wheel notches from vi-emotes-pose.asi

vise.events.on("vi_emotes:pose_status", function(msg: any)
    if type(msg) ~= "table" then
        return
    end
    if msg.cmd == "ready" then
        if not pose.ready then
            vise.log(TAG .. "body animations: vi-emotes-pose " .. tostring(msg.version or "?"))
        end
        pose.ready = true
        pose.music_ready = msg.music == "1"
        if not vx.group_preloaded then
            vx.group_preloaded = true
            vx.preload_group_clips()
        end
    elseif msg.cmd == "probe_result" and type(msg.req) == "string" then
        vx.probe_results[msg.req] = msg
    elseif msg.cmd == "music_fail" then
        pose.music_ready = false
        music.plugin = false
        ui.music_on = false
        if music.emote then
            enqueue({ kind = "music_fallback" })
        end
    elseif msg.cmd == "pad" then
        vx.hw_pad_has = msg.has == "1"
        vx.hw_pad_mask = tonumber(msg.mask) or 0
    elseif msg.cmd == "mouse" then
        if ui.wheel_open then
            local dx = tonumber(msg.dx) or 0
            local dy = tonumber(msg.dy) or 0
            if dx ~= 0 or dy ~= 0 then
                vx.m_dx = (vx.m_dx or 0) + dx
                vx.m_dy = (vx.m_dy or 0) + dy
            end
            if msg.lmb == "1" then
                vx.m_lmb = true
            end
            if msg.rmb == "1" then
                vx.m_rmb = true
            end
        end
    elseif msg.cmd == "paused" then
        local was = plugin_paused
        plugin_paused = msg.value == "1"
        if was and not plugin_paused then
            resume_grace_t = 0.25
        end
    elseif msg.cmd == "shop_ui" then
        vx.shop_ui_open = msg.open == "1"
        vx.in_shop = msg.in_shop == "1"
    elseif msg.cmd == "wheel" then
        local d = tonumber(msg.delta)
        if ui.wheel_open and d and d ~= 0 then
            wheel_scroll += math.floor(d)
        end
    elseif msg.cmd == "stale" and type(msg.list) == "string" then
        for hex in string.gmatch(msg.list, "%x+") do
            if #hex == 32 then
                local h = (string.gsub(hex, "%x%x", vx.UNHEX))
                if guests[h] then
                    vx.stale_pending[h] = true
                end
            end
        end
    elseif msg.cmd == "peds" and type(msg.list) == "string" then
        if msg.first == "1" then
            pool_peds = {}
            pool_peds_seen = {}
        end
        for hex in string.gmatch(msg.list, "%x+") do
            if #hex == 32 then
                local h = (string.gsub(hex, "%x%x", vx.UNHEX))
                if vise.native.handle_valid(h) and not pool_peds_seen[h] then
                    pool_peds_seen[h] = true
                    table.insert(pool_peds, h)
                end
            end
        end
    elseif (msg.cmd == "prepared" and msg.ok == "0" or msg.cmd == "lost") and type(msg.ped) == "string" and #msg.ped == 32 then
        local h = string.gsub(msg.ped, "%x%x", function(byte)
            return string.char(tonumber(byte, 16) :: number)
        end)
        local rsn = if msg.cmd == "lost" then "lost" else tostring(msg.reason or "")
        enqueue({ kind = "fallback", ped = h, clip = tostring(msg.clip or ""), reason = rsn })
    end
end)

-- ---------------------------------------------------------------------------
-- VISE menu (Insert > Extensions & Custom Menus)
-- ---------------------------------------------------------------------------

local bridge = nil
local main_page = nil

local function radius_label(): string
    return `NPC sync radius: {settings.sync_radius} m  (press for +50)`
end

local function max_label(): string
    return `Max NPCs: {settings.sync_max}  (press for +50)`
end

local function volume_label(): string
    return `Music volume: {math.floor(settings.music_volume * 100 + 0.5)}%  (press for +25%)`
end

local function wheel_style_label(): string
    return `Wheel style: {settings.wheel_style or "FORTNITE"}  (press to switch)`
end

-- Emote music volume only (never game / engine volume): 0%..200% in settings.music_volume.
-- Used by the wheel meter and hotkeys, the VISE menu window slider and the menu action below.
function vx.apply_volume(value)
    local v = tonumber(value) or settings.music_volume
    if v ~= v then
        v = settings.music_volume
    end
    v = math.floor(math.clamp(v, 0.0, 2.0) * 100 + 0.5) / 100
    if settings.music_volume == v then
        return
    end
    settings.music_volume = v
    vx.vol_save_t = 0.6 -- written once the wheel / slider rests, not on every notch
    music.last_vol = -1.0
    if main_page then
        main_page:set_label("volume", volume_label())
    end
end

local PAD_BTN_LABELS: { [string]: string } = {
    DPAD_LEFT = "D-Pad Left",
    DPAD_RIGHT = "D-Pad Right",
    DPAD_UP = "D-Pad Up",
    DPAD_DOWN = "D-Pad Down",
    LB = "LB / L1",
    RB = "RB / R1",
    LT = "LT / L2",
    RT = "RT / R2",
    LS = "LS / L3",
    RS = "RS / R3",
    BACK = "Select / Share",
    TOUCHPAD = "Touchpad",
    A = "A / Cross",
    B = "B / Circle",
    X = "X / Square",
    Y = "Y / Triangle",
}

local REBIND_KB_KEYS: { string } = {
    "A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L", "M",
    "N", "O", "P", "Q", "R", "S", "T", "U", "V", "W", "X", "Y", "Z",
    "0", "1", "2", "3", "4", "5", "6", "7", "8", "9",
    "F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9", "F10", "F11", "F12",
    "TAB", "CAPS", "LSHIFT", "RSHIFT", "LCTRL", "RCTRL", "LALT", "RALT",
    "MMB", "MOUSE4", "MOUSE5",
    "NUM0", "NUM1", "NUM2", "NUM3", "NUM4", "NUM5", "NUM6", "NUM7", "NUM8", "NUM9",
    "GRAVE", "MINUS", "EQUALS", "LBRACKET", "RBRACKET", "SEMICOLON", "APOSTROPHE",
    "COMMA", "PERIOD", "SLASH", "BACKSLASH", "HOME", "END", "DELETE", "PAGEUP", "PAGEDOWN",
}

local REBIND_PAD_BTNS: { string } = {
    -- RS / R3 is deliberately not offered: it is the camera / aim stick click and it made the
    -- wheel open whenever the player aimed (reported bug, fixed in 0.3.1).
    "DPAD_LEFT", "DPAD_RIGHT", "DPAD_UP", "DPAD_DOWN",
    "LB", "RB", "LT", "RT", "LS",
    "BACK", "TOUCHPAD", "X", "Y", "B", "A",
}

local rebind_mode: string? = nil -- "kb" or "pad"
local rebind_t = 0.0
local rebind_arm_t = 0.0
local rebind_cooldown_t = 0.0

local function kb_bind_label(): string
    if rebind_mode == "kb" then
        return "Wheel key (KB/Mouse): [PRESS ANY KEY...]"
    end
    return `Wheel key (KB/Mouse): {settings.wheel_key}`
end

local function pad_bind_label(): string
    if rebind_mode == "pad" then
        return "Wheel button (Pad): [PRESS PAD BUTTON...]"
    end
    local pretty = PAD_BTN_LABELS[settings.pad_button] or settings.pad_button
    return `Wheel button (Pad): {pretty}`
end

local function pad_page_label(): string
    if settings.pad_page_mode == "BUMPERS" then
        return "Pad page buttons: LB / RB (L1 / R1)"
    end
    return "Pad page buttons: LT / RT (L2 / R2)"
end

local function refresh_bind_labels()
    if main_page then
        main_page:set_label("bind_kb", kb_bind_label())
        main_page:set_label("bind_pad", pad_bind_label())
    end
end

local function start_rebind(mode: string)
    rebind_mode = mode
    rebind_t = 8.0
    rebind_arm_t = 0.35
    refresh_bind_labels()
    if mode == "kb" then
        toast("Press any keyboard/mouse key for wheel (ESC cancels, BACKSPACE = B)")
    else
        toast("Press any controller button for wheel (ESC cancels, BACKSPACE = D-Pad Left)")
    end
end

if MenuBridge then
    local ok, err = pcall(function()
        bridge = MenuBridge.new()
        main_page = bridge:add_menu("vi_emotes", "VI Emotes", "Emote wheel, music, and NPC sync")
        main_page:add_action("stop", "Reset / Unstuck (stop all)", "Unstuck player, stop emote, music, and release all synced NPCs.", function()
            enqueue({ kind = "reset" })
        end)
        main_page:add_action("sync", "NPC sync (or press Y)", "Nearby NPCs dance your emote in sync with you.", function()
            enqueue({ kind = "sync" })
        end)
        main_page:add_action("conga", "Conga Line (C / RS+D-Pad Up)", "People nearby join behind you in single file while you walk a moving emote (Toony Stride and friends). Press again to stop the line.", function()
            enqueue({ kind = "conga" })
        end)
        main_page:add_action("random", "Random emote (R in the wheel)", "Plays a random emote of the category the wheel shows (TAB changes it).", function()
            local e = vx.UIX.random(false, current)
            if e then
                enqueue({ kind = "play", emote = e })
            end
        end)
        main_page:add_action("dj", "Auto DJ on / off (P in the wheel)", "A new random dance every 20 seconds or so, always at the end of a loop. Moving stops the dance as usual; the DJ goes on with your next emote.", function()
            vx.toggle_dj()
        end)
        main_page:add_toggle("conga_anywhere", "Conga Line key outside the wheel", "The key / combo also works while the emote wheel is closed (OFF = only inside the wheel).", settings.conga_anywhere, function(on)
            settings.conga_anywhere = on
            save_settings()
        end)
        main_page:add_action("wheel_style", wheel_style_label(), "FORTNITE = the VI-Emotes 2.0.1 wheel (Fortnite art, HeadingNow fonts, WidgetAnimation timings). CLASSIC = our GTA VI night wheel with search, locker and favourites.", function()
            settings.wheel_style = if settings.wheel_style == "CLASSIC" then "FORTNITE" else "CLASSIC"
            save_settings()
            main_page:set_label("wheel_style", wheel_style_label())
            toast("Wheel style: " .. settings.wheel_style)
        end)
        main_page:add_toggle("use_pose", "Custom body animations", "Use retargeted animations (vi-emotes-pose plugin). Off: GTA dances.", settings.use_pose, function(on)
            settings.use_pose = on
            save_settings()
        end)
        main_page:add_toggle("fx", "Visual effects (FX)", "Particle effects for emotes that have them (fire, snow, hearts, money, lightning ...). In the wheel, search for \"fx\" to list them. Off: no effects at all.", settings.fx, function(on)
            settings.fx = on
            save_settings()
            fx_sync()
        end)
        main_page:add_action("boost", vx.boost_label(), "AUTO thins out traffic, pedestrians and far details only while the frame rate is low. LIGHT / STRONG always do. OFF changes nothing.", vx.next_boost)
        vx.menu_refresh = function(id)
            if type(settings[id]) == "boolean" then
                pcall(function()
                    main_page:set_toggle(id, settings[id])
                end)
            elseif id == "boost" then
                main_page:set_label("boost", vx.boost_label())
            elseif id == "boost_target" then
                main_page:set_label("boost_target", `FPS booster target: {settings.boost_target}`)
            elseif id == "wheel_style" then
                main_page:set_label("wheel_style", wheel_style_label())
            end
        end
        vx.boost_relabel = function()
            main_page:set_label("boost", vx.boost_label())
        end
        main_page:add_action("boost_target", `FPS booster target: {settings.boost_target}`, "Frames a second AUTO aims for.", function()
            local t = { 30, 45, 60, 90, 120 }
            settings.boost_target = t[(table.find(t, settings.boost_target) or 2) % #t + 1]
            save_settings()
            vx.extra_sync()
            main_page:set_label("boost_target", `FPS booster target: {settings.boost_target}`)
        end)
        main_page:add_toggle("party_auto", "Auto-join party mode", "Nearby NPCs automatically join when you dance without pressing Y.", settings.party_auto, function(on)
            settings.party_auto = on
            save_settings()
        end)
        main_page:add_toggle("music", "Emote music", "Play each emote's intro and loop music.", settings.music, function(on)
            settings.music = on
            save_settings()
            if not on then
                enqueue({ kind = "music_off" })
            end
        end)
        main_page:add_action("volume", volume_label(), "From 0% to 200%. In the emote wheel: hold ALT and scroll. The VI Emotes menu window (F4/Insert) also has a draggable emote volume slider and clickable wheel controls.", function()
            local cur = math.clamp(settings.music_volume, 0.0, 2.0)
            vx.apply_volume(if cur >= 2.0 then 0.0 else cur + 0.25)
        end)
        main_page:add_toggle("ui_sounds", "Wheel UI sounds", "Navigation ticks and activation sound.", settings.ui_sounds, function(on)
            settings.ui_sounds = on
            save_settings()
        end)
        main_page:add_toggle("slow_wheel", "Slow motion on wheel", "Slows down time while the emote wheel is open.", settings.slow_wheel, function(on)
            settings.slow_wheel = on
            save_settings()
        end)
        main_page:add_toggle("show_hud", "Show status HUD", "Show bottom popup with active emote, dancing NPC count, and sync notifications.", settings.show_hud, function(on)
            settings.show_hud = on
            save_settings()
        end)
        main_page:add_toggle("wheel_in_vehicle", "Wheel in vehicles", "Allow opening the emote wheel while inside vehicles (off by default so it does not interfere with the car radio).", settings.wheel_in_vehicle, function(on)
            settings.wheel_in_vehicle = on
            save_settings()
        end)
        main_page:add_toggle("quick_tap", "Quick-tap emote", "Tap the wheel button to stop the active emote or replay the last emote (OFF = hold-only wheel).", settings.quick_tap, function(on)
            settings.quick_tap = on
            save_settings()
        end)
        main_page:add_action("bind_kb", kb_bind_label(), "Press Enter, then press any keyboard or mouse button (ESC cancels, BACKSPACE resets to B).", function()
            start_rebind("kb")
        end)
        main_page:add_action("bind_pad", pad_bind_label(), "Press Enter, then press any controller button (ESC cancels, BACKSPACE resets to D-Pad Left).", function()
            start_rebind("pad")
        end)
        main_page:add_action("pad_page", pad_page_label(), "Switch wheel page buttons between LT/RT (L2/R2, avoids VISE L1+Left & Kerosene R1+Left conflicts) and LB/RB (L1/R1).", function()
            settings.pad_page_mode = if settings.pad_page_mode == "BUMPERS" then "TRIGGERS" else "BUMPERS"
            save_settings()
            main_page:set_label("pad_page", pad_page_label())
        end)
        main_page:add_toggle("cancel_on_move", "Movement cancels emote", "A, S, D, SPACE stop the emote (W walks during traversal emotes).", settings.cancel_on_move, function(on)
            settings.cancel_on_move = on
            save_settings()
        end)
        main_page:add_toggle("lock_rotation", "Lock rotation during emotes", "The character keeps facing the same way while you turn the camera (walking emotes turn while they walk).", settings.lock_rotation, function(on)
            settings.lock_rotation = on
            save_settings()
        end)
        main_page:add_toggle("extra_pages", "Extra wheel pages", "Append GTA scenario dances and legacy pages at the end of the wheel.", settings.extra_pages, function(on)
            settings.extra_pages = on
            save_settings()
            build_pages()
            ui.page = 1
            ui.slot = nil
        end)
        main_page:add_action("radius", radius_label(), "From 50 to 500 metres.", function()
            settings.sync_radius = if settings.sync_radius >= 500 then 50 else math.min(500, settings.sync_radius + 50)
            save_settings()
            main_page:set_label("radius", radius_label())
        end)
        main_page:add_action("max", max_label(), "From 50 to 500 NPCs.", function()
            settings.sync_max = if settings.sync_max >= 500 then 50 else math.min(500, settings.sync_max + 50)
            save_settings()
            main_page:set_label("max", max_label())
        end)

        local search_page = bridge:add_menu("vi_emotes_search", "VI Emotes: Search", "")
        search_page:add_action("tip", "Search the wheel: press ALT", "Open the emote wheel, tap ALT and type a name to search every emote (ALT again stops typing, UP/DOWN or 1-8 pick a result, ENTER plays, ESC clears). Listed below: the first wheel pages that fit VISE's custom-menu limits.", function() end)
        -- Build the emote pages across ticks (one page per tick) with a fresh VISE 120,000-step
        -- budget per resume, yielding before the final sync. The rest of init stays tiny.
        -- VISE 0.8.0's menu bridge accepts at most 1024 JSON nodes (and 32 KiB), so the
        -- main/search pages leave room for 8 emote pages of 20 actions (963 nodes total).
        vise.on_tick(function()
            local per = 20
            local total = math.ceil(#rdr_emotes / per)
            local max_pages = 7
            local p = 1
            while p <= total and p <= max_pages do
                if #(bridge:to_json()) > 27000 then
                    break
                end
                local first, last = (p - 1) * per + 1, math.min(p * per, #rdr_emotes)
                local page = bridge:add_menu(`vi_emotes_rdr_{p}`, `VI Emotes: {first}-{last}`, "")
                for i = first, last do
                    local emote = rdr_emotes[i]
                    local mark = if emote.walk then "  (W)" else ""
                    page:add_action(`e{i}`, emote.label .. mark, "", function()
                        enqueue({ kind = "play", emote = emote })
                    end)
                end
                p += 1
                vise.wait(0)
            end
            if p <= total then
                search_page:set_label("tip", `Search all {#rdr_emotes} emotes in the wheel (press ALT)`)
            end
            vise.wait(0)
            bridge:sync(true)
            vx.menu_ready = true
            while true do
                vise.wait(60000)
            end
        end)
    end)
    if not ok then
        vise.log(TAG .. "VISE menu pages not added: " .. tostring(err))
        bridge = nil
    end
end

-- ---------------------------------------------------------------------------
-- Input tick (never waits)
-- ---------------------------------------------------------------------------

local hold_t = 0.0
local hold_down = false
local wheel_cancelled = false
local block_grace_t = 0.0
local sync_t = 0.0

-- Game PAD:: control hashes (verified on build 1.0.2.1 in scripts/lib/ui_kit_game.luau)
-- so PlayStation DualSense / DualShock and any controller the game reads work natively,
-- not only XInput pads seen by vise.input.pad_*.
-- VI-Emotes 2.0.1: the pose plugin reads the pad mask itself (works with every controller)
vx.PAD_BIT = {
    DPAD_UP = 1, DPAD_DOWN = 2, DPAD_LEFT = 4, DPAD_RIGHT = 8,
    A = 16, B = 32, X = 64, Y = 128,
    LB = 256, RB = 512, LT = 1024, RT = 2048,
    LS = 4096, RS = 8192, BACK = 16384, TOUCHPAD = 32768,
}
vx.hw_pad_has = false
vx.hw_pad_mask = 0

local GAME_PAD_BTNS: { [string]: { number } } = {
    DPAD_UP = { 0x911CB09E, 0x0DC15ADD, 0x6319DB71 },
    DPAD_DOWN = { 0x4403F97F, 0xB1DA5574, 0x05CA7C52 },
    DPAD_LEFT = { 0xAD7FCC5B, 0x1AF81D9E, 0xA65EBAB4 },
    DPAD_RIGHT = { 0x65F9EC5B, 0x82A9B758, 0xDEB34313 },
    A = { 0x43DBF61F, 0x37933367, 0xC7B5340A },
    B = { 0x308588E6, 0x22A3B800, 0x156F7119 },
    X = { 0xFBD7B3E6, 0xA4DB0458, 0x6DB8C62F },
    Y = { 0xD596CFB0, 0x771D6E13, 0x7C0162C0 },
    LB = { 0xCBD5B26E, 0xE624C062, 0xE885EF16 },
    RB = { 0x110AD1D2, 0x91E9231C, 0x17BEC168 },
    LT = { 0x26E9DC00, 0x2B314A1E, 0x51104035 },
    RT = { 0x8CC9CD42, 0x26E9CD17, 0x6FED71BC },
    LS = { 0xDB096B85 },
    RS = { 0x7F8D09B8 },
}

local GAME_PAD_TRIGGERS: { [string]: { number } } = {
    LT = { 0xF84FA74F, 0x26E9DC00, 0x2B314A1E, 0x51104035 },
    RT = { 0x07CE1E61, 0x8CC9CD42, 0x26E9CD17, 0x6FED71BC },
}

local GAME_PAD_AXES: { [string]: { hashes: { number }, invert: boolean } } = {
    RX = { hashes = { 0xA6B769E9, 0x3D23549A, 0xA987235F }, invert = false },
    RY = { hashes = { 0x27A5EBC0, 0xEB4130DF, 0xD2047988 }, invert = true },
    LX = { hashes = { 0x1F8EEF84, 0xFB56DD5B, 0x4D8FB4C1 }, invert = false },
    LY = { hashes = { 0x5418D8AB, 0x091178D0, 0xFDA83190 }, invert = true },
}

-- Gameplay controls suppressed each tick while the emote wheel is open so L1/R1,
-- Circle/B, Triangle/Y and Right Stick do not open the weapon wheel, punch or spin the camera.
local WHEEL_BLOCK: { number } = {
    0xAC4BD4F1, -- weapon wheel (L1/LB)
    0xDE794E3E, -- cover (R1/RB)
    0xE30CD707, -- reload (Circle/B)
    0xB2F377E8, -- melee (Circle/B)
    0xCEFD9220, -- enter vehicle (Triangle/Y)
    0x07CE1E61, -- attack
    0xF84FA74F, -- aim
    0xD9D0E1C0, -- jump
    0xD0842EDF, -- next weapon
    0xF78D7337, -- previous weapon
    0x972F8D1E, -- character wheel
    0x4CF871D0, -- phone
    0x0F39B3D4, -- radar mode
    0xB73BCA77, -- context
    0xF19BE385, -- context secondary
    0xF6BB7378, -- interact
    0xA987235F, -- look LR (camera)
    0xD2047988, -- look UD (camera)
    0x7F8D09B8, -- right stick click / R3 (aim stick click; opened the wheel in 0.3.0)
    0xDB096B85, -- left stick click / L3
    0x8FFFAF27, -- input movement LR (left stick)
    0x7380E7A8, -- input movement UD (left stick)
    0x4D8FB4C1, -- input look LR (right stick)
    0xA6B769E9, -- input look UD (right stick)
}

local pad_prev: { [string]: boolean } = {}
local pad_now: { [string]: boolean } = {}

local function key_down(name: string): boolean
    local ok, r = pcall(vise.input.is_down, name)
    return ok and r == true
end

local function key_pressed(name: string): boolean
    local ok, r = pcall(vise.input.just_pressed, name)
    return ok and r == true
end

vx.pad_seen = {}
vx.axis_seen = {}
local function pad_down(name: string, allow_rs: boolean?): boolean
    if pad_is_rs(name) and not allow_rs then
        return false
    end
    if vx.hw_pad_has then
        local bit = vx.PAD_BIT[name]
        if bit then
            return bit32.band(vx.hw_pad_mask, bit) ~= 0
        end
    end
    local ok, r = pcall(vise.input.pad_is_down, name)
    if ok and r == true then
        return true
    end
    if name == "LT" or name == "RT" then
        local oka, ax = pcall(vise.input.pad_axis, name)
        if oka and type(ax) == "number" and ax > 0.45 then
            return true
        end
    end
    -- Fallback for pads only the game sees: up to 7 natives per button. With the wheel closed and
    -- no button held it is asked every 3rd tick (~50 ms), otherwise every tick.
    local seen = vx.pad_seen[name]
    local age = if ui.wheel_open or hold_down then 1 else 3
    if seen and vx.tick_n - seen.t < age then
        return seen.v
    end
    if not seen then
        seen = { t = 0, v = false }
        vx.pad_seen[name] = seen
    end
    seen.t = vx.tick_n
    seen.v = vx.pad_native(name)
    return seen.v
end

function vx.pad_native(name: string): boolean
    local hashes = GAME_PAD_BTNS[name]
    if hashes and vise.native.available() then
        for _, h in ipairs(hashes) do
            local okc, down = call("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, h)
            if okc and down == true then
                return true
            end
        end
    end
    local thashes = GAME_PAD_TRIGGERS[name]
    if thashes and vise.native.available() then
        for _, h in ipairs(thashes) do
            local okc, v = call("PAD::GET_CONTROL_UNBOUND_NORMAL", "i32,u32->f32", 0, h)
            if okc and type(v) == "number" and v == v and v > 0.45 then
                return true
            end
        end
    end
    return false
end

local function poll_pad_edges()
    for _, btn in ipairs({ "LB", "RB", "LT", "RT", "B", "X", "Y", settings.conga_pad }) do
        pad_prev[btn] = pad_now[btn] == true
        pad_now[btn] = pad_down(btn)
    end
end

local function pad_pressed(name: string): boolean
    local ok, r = pcall(vise.input.pad_just_pressed, name)
    if ok and r == true then
        return true
    end
    return pad_now[name] == true and pad_prev[name] ~= true
end

local function pad_axis(name: string): number
    local ok, r = pcall(vise.input.pad_axis, name)
    if ok and type(r) == "number" and math.abs(r) > 0.05 then
        return r
    end
    -- Shared by the input and worker handlers of one tick. A centred stick is re-read every 3rd
    -- tick while the wheel is closed; a moving one every tick.
    local seen = vx.axis_seen[name]
    if seen and vx.tick_n - seen.t < (if ui.wheel_open or seen.v ~= 0 then 1 else 3) then
        return seen.v
    end
    if not seen then
        seen = { t = 0, v = 0.0 }
        vx.axis_seen[name] = seen
    end
    seen.t = vx.tick_n
    seen.v = vx.axis_native(name)
    return seen.v
end

function vx.axis_native(name: string): number
    local spec = GAME_PAD_AXES[name]
    if spec and vise.native.available() then
        local best = 0.0
        for _, h in ipairs(spec.hashes) do
            local okc, v = call("PAD::GET_CONTROL_NORMAL", "i32,u32->f32", 0, h)
            if not okc or type(v) ~= "number" or math.abs(v) < 0.01 then
                okc, v = call("PAD::GET_CONTROL_UNBOUND_NORMAL", "i32,u32->f32", 0, h)
            end
            if okc and type(v) == "number" and v == v and math.abs(v) > math.abs(best) then
                best = v
            end
        end
        if math.abs(best) > 0.01 then
            return if spec.invert then -best else best
        end
    end
    return 0.0
end

-- While the wheel is open every GTA control in WHEEL_BLOCK is switched off for the player
-- (on-foot group 0), plus the camera stick and the aim-stick click. VISE's own input reads
-- are not affected by these natives, so the wheel keeps working while GTA stays quiet.
local function block_wheel_controls()
    if not vise.native.available() then
        return
    end
    for _, h in ipairs(WHEEL_BLOCK) do
        call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, h, false)
    end
end

local function page_slots(): number
    local ok, page = pcall(vx.UIX.page, ui.page)
    if not ok or type(page) ~= "table" then
        return 0
    end
    return #page
end

local function select_slot(slot: number?)
    if slot ~= ui.slot then
        ui.slot = slot
        vx.UIX.fw_slot_changed()
        if slot then
            ui_sound("nav")
        end
    end
end

local function change_page(delta: number)
    local okc, count = pcall(vx.UIX.page_count)
    if not okc or type(count) ~= "number" or count == 0 then
        return
    end
    ui.page = ((ui.page - 1 + delta) % count) + 1
    vx.UIX.page_moved(delta)
    ui_sound("page")
    if ui.slot and ui.slot > page_slots() then
        ui.slot = nil
    end
end

local function open_wheel(open: boolean)
    if ui.wheel_open == open then
        return
    end
    ui.wheel_open = open
    wheel_scroll = 0
    if open then
        local ok_o, err_o = pcall(vx.UIX.opened)
        if not ok_o then
            vise.log(TAG .. "ui opened failed: " .. string.sub(tostring(err_o), 1, 160))
        end
        -- settle pad buttons so anything already held when opening does not trigger at once
        for _, btn in ipairs({ "LB", "RB", "LT", "RT", "B", "X", "Y", settings.conga_pad }) do
            local d = pad_down(btn)
            pad_now[btn] = d
            pad_prev[btn] = d
        end
    else
        local ok_c, err_c = pcall(vx.UIX.closed)
        if not ok_c then
            vise.log(TAG .. "ui closed failed: " .. string.sub(tostring(err_c), 1, 160))
        end
        block_grace_t = 0.20
    end
    pcall(vise.events.emit, "vi_emotes:pose", { cmd = "wheel", open = if open then "1" else "0" })
    if settings.slow_wheel then
        enqueue({ kind = "time", scale = if open then 0.3 else 1.0 })
    end
end

-- Moves the cursor of the wheel. The plugin reports the raw mouse; a build that turns the mouse into
-- the right stick (keyboard wheel, no raw movement seen) is read from there instead.
function vx.feed_mouse()
    local dx, dy = vx.m_dx or 0, vx.m_dy or 0
    local l, r = vx.m_lmb == true, vx.m_rmb == true
    vx.m_dx, vx.m_dy, vx.m_lmb, vx.m_rmb = 0, 0, false, false
    vx.m_age = if dx ~= 0 or dy ~= 0 then 0 else (vx.m_age or 9) + vx.step
    if vx.m_age > 1 and key_down(settings.wheel_key) then
        local rx, ry = pad_axis("RX"), pad_axis("RY")
        if rx * rx + ry * ry > 0.004 then
            dx, dy = rx * vx.step * 1500, -ry * vx.step * 1500
        end
    end
    pcall(vx.UIX.mouse, dx, dy, l, r, vx.step)
end

local function wheel_input()
    poll_pad_edges()
    if settings.pad_button ~= "B" and pad_pressed("B") then
        open_wheel(false)
        wheel_cancelled = true
        return
    end
    local in_locker = vx.UIX.locker_is_open()
    if settings.pad_button ~= "Y" and pad_pressed("Y") and not in_locker then
        enqueue({ kind = "sync" })
    end
    vx.feed_mouse()
    local ok_in, action, chosen = pcall(vx.UIX.input)
    in_locker = in_locker or vx.UIX.locker_is_open()
    if not ok_in then
        vx.ui_input_errors = (vx.ui_input_errors or 0) + 1
        if vx.ui_input_errors <= 3 or vx.ui_input_errors % 300 == 0 then
            vise.log(TAG .. "ui input failed (#" .. vx.ui_input_errors .. "): " .. string.sub(tostring(action), 1, 160))
        end
        action, chosen = nil, nil
    end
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
    local okt, typing_v = pcall(vx.UIX.is_typing)
    local typing = okt and typing_v == true
    local shift = key_down("SHIFT") or key_down("LSHIFT") or key_down("RSHIFT")
    local reset_kb = settings.wheel_key ~= "R" and shift and key_pressed("R") and not typing
    local reset_pad = settings.pad_button ~= "X" and pad_pressed("X") and not in_locker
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
        -- scroll down (negative delta) = next page, scroll up = previous page
        if vx.UIX.volume_held() then
            vx.apply_volume(settings.music_volume + wheel_scroll * 0.05)
        elseif vx.UIX.over_locker() then
            vx.UIX.locker_scroll(wheel_scroll)
        elseif shift and not typing then
            pcall(vx.UIX.step_slot, -wheel_scroll)
        else
            change_page(-wheel_scroll)
        end
        wheel_scroll = 0
    end
    if in_locker then -- the locker has its own keys
        block_wheel_controls()
        return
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
    if rx * rx + ry * ry > 0.36 and n > 0 and vx.m_age > 0.5 and not (vx.UIX.mouse_seen() and key_down(settings.wheel_key)) then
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

-- "forward" (W, or the left stick), "other" moves (A, S, D) and jump (SPACE)
local function move_keys(): (boolean, boolean, boolean)
    local fwd = key_down("W")
    local other = key_down("A") or key_down("S") or key_down("D")
    local jump = key_down("SPACE")
    local lx, ly = pad_axis("LX"), pad_axis("LY")
    if lx * lx + ly * ly > 0.04 then
        fwd = true -- the stick walks the way it points, like Fortnite
    end
    return fwd, other, jump
end

local move_t = 0.0
local still_t = 0.0
local walk_asked = false    -- a walk job is queued or done (the worker owns `walking`)

local function ask_stop()
    move_t += 1 / 60
    if move_t > 0.12 then
        move_t = 0
        enqueue({ kind = "stop", everyone = false })
    end
end

vise.on_tick(function(dt: number)
    local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
    vx.step = step
    local ok_take, uix_actions = pcall(vx.UIX.take)
    if not ok_take then
        vx.ui_take_errors = (vx.ui_take_errors or 0) + 1
        if vx.ui_take_errors <= 3 or vx.ui_take_errors % 300 == 0 then
            vise.log(TAG .. "ui take failed (#" .. vx.ui_take_errors .. "): " .. string.sub(tostring(uix_actions), 1, 160))
        end
        uix_actions = nil
    end
    if uix_actions then
        for _, action in ipairs(uix_actions) do
            local kind = action.kind
            if kind == "volume" then
                vx.apply_volume(action.value)
            elseif kind == "volume_delta" then
                vx.apply_volume(settings.music_volume + (tonumber(action.delta) or 0))
            elseif kind == "speed" then
                vx.set_speed(tonumber(action.delta) or 0)
            elseif kind == "dj" then
                vx.toggle_dj()
            elseif kind == "conga" then
                enqueue({ kind = "conga" })
            elseif kind == "option" then
                vx.set_option(action.id, tonumber(action.delta) or 1)
            elseif kind == "boost" then
                vx.next_boost()
            elseif kind == "queue" and action.emote then
                vx.enqueue_emote(action.emote)
            elseif kind == "equip" or kind == "loadout" then
                REQ.lock.apply(action)
                vx.UIX.refresh_set(kind == "loadout" and not vx.UIX.locker_is_open())
                vx.vol_save_t = 0.6
            elseif kind == "category" then
                vx.UIX.next_category(1)
            elseif kind == "page" then
                change_page(tonumber(action.delta) or 0)
            elseif kind == "open_wheel" then
                if not ui.wheel_open then
                    open_wheel(true)
                    ui.slot = ui.slot or 1
                    vx.UIX.pin()
                    ui_sound("open")
                end
            elseif kind == "close_wheel" then
                if ui.wheel_open then
                    open_wheel(false)
                    ui_sound("close")
                    wheel_cancelled = true
                end
            elseif kind == "sync" then
                enqueue({ kind = "sync" })
            elseif kind == "reset" then
                if ui.wheel_open then
                    open_wheel(false)
                    wheel_cancelled = true
                end
                pose_stop(nil)
                music_stop()
                jobs = {}
                enqueue({ kind = "reset" })
            elseif kind == "fav" then
                -- the UI module owns the live set; persist the full list to settings
                settings.favourites = vx.UIX.fav_ids and vx.UIX.fav_ids() or {}
                save_settings()
            elseif kind == "play" and action.emote then
                if ui.wheel_open then
                    open_wheel(false)
                    wheel_cancelled = true
                end
                -- close the locker so the chosen emote plays on a clean screen
                if vx.UIX.locker_is_open and vx.UIX.locker_is_open() then
                    vx.UIX.toggle_locker()
                end
                vx.walk_reset = true
                enqueue({ kind = "play", emote = action.emote })
            end
        end
    end
    if not vx.uix_tick_dead then
        local ok_t, err_t = pcall(vx.UIX.tick, step)
        if not ok_t then
            vx.uix_tick_dead = true
            vise.log(TAG .. "ui tick stopped: " .. string.sub(tostring(err_t), 1, 160))
        end
    end
    -- Keep-alive for the pose plugin (1.0.64+): without it the plugin gives mouse and keys back to
    -- the game 2 s after the wheel opened, while the wheel is still on screen.
    if ui.wheel_open then
        vx.wheel_ka_t = (vx.wheel_ka_t or 0) + step
        if vx.wheel_ka_t >= 0.5 then
            vx.wheel_ka_t = 0
            pcall(vise.events.emit, "vi_emotes:pose", { cmd = "wheel_ka" })
        end
    else
        vx.wheel_ka_t = 0
    end
    if vx.vol_save_t then
        vx.vol_save_t -= step
        if vx.vol_save_t <= 0 then
            vx.vol_save_t = nil
            save_settings()
        end
    end
    if vx.walk_reset then
        vx.walk_reset = false
        walk_asked = false
    end

    if ui.toast_t > 0 then
        ui.toast_t -= step
    end
    -- Every tick while the wheel matters, else ~10 times a second
    vx.veh_t = (vx.veh_t or 0) - step
    if settings.wheel_in_vehicle then
        vx.veh_block = false
    elseif (vx.veh_t <= 0 or ui.wheel_open or hold_down or block_grace_t > 0) and vise.native.available() then
        vx.veh_t = 0.1
        local ped = player_ped()
        vx.veh_block = ped ~= nil and in_vehicle(ped, true)
    end
    local wheel_blocked_vehicle = vx.veh_block == true

    if block_grace_t > 0 then
        if wheel_blocked_vehicle then
            block_grace_t = 0
        else
            block_grace_t -= step
            if not ui.wheel_open then
                block_wheel_controls()
            end
        end
    end

    if bridge then
        bridge:poll()
        sync_t += step
        if sync_t >= 0.25 and vx.menu_ready and bridge:is_dirty() then
            sync_t = 0
            bridge:sync(false)
        end
    end

    -- Ignore gameplay keys/pad while the game is paused or right after closing the Pause Menu
    -- so pressing B/Circle/ESC or navigating with WASD/stick never cancels the emote or jams the wheel.
    if dt > 0.35 then
        resume_grace_t = math.max(resume_grace_t, 0.25)
    end
    if is_game_paused() then
        if ui.wheel_open then
            open_wheel(false)
        end
        hold_down = false
        hold_t = 0
        move_t = 0
        still_t = 0
        resume_grace_t = 0.25
        return
    end
    if resume_grace_t > 0 then
        resume_grace_t -= step
        hold_down = false
        hold_t = 0
        move_t = 0
        still_t = 0
        return
    end

    if rebind_mode ~= nil then
        if ui.wheel_open then
            open_wheel(false)
        end
        hold_down = false
        hold_t = 0
        rebind_t -= step
        if rebind_arm_t > 0 then
            rebind_arm_t -= step
        elseif key_pressed("ESC") or rebind_t <= 0 then
            rebind_mode = nil
            rebind_cooldown_t = 0.25
            refresh_bind_labels()
            toast("Keybind change cancelled")
        elseif key_pressed("BACKSPACE") then
            if rebind_mode == "kb" then
                settings.wheel_key = DEFAULTS.wheel_key
                toast("Wheel key reset to " .. settings.wheel_key)
            else
                settings.pad_button = DEFAULTS.pad_button
                toast("Wheel button reset to " .. (PAD_BTN_LABELS[settings.pad_button] or settings.pad_button))
            end
            save_settings()
            rebind_mode = nil
            rebind_cooldown_t = 0.35
            refresh_bind_labels()
        elseif rebind_mode == "kb" then
            for _, k in ipairs(REBIND_KB_KEYS) do
                if key_pressed(k) then
                    settings.wheel_key = k
                    save_settings()
                    rebind_mode = nil
                    rebind_cooldown_t = 0.35
                    refresh_bind_labels()
                    toast("Wheel key set to: " .. k)
                    break
                end
            end
        elseif rebind_mode == "pad" then
            for _, btn in ipairs(REBIND_PAD_BTNS) do
                if pad_down(btn) then
                    settings.pad_button = btn
                    save_settings()
                    rebind_mode = nil
                    rebind_cooldown_t = 0.35
                    refresh_bind_labels()
                    toast("Wheel button set to: " .. (PAD_BTN_LABELS[btn] or btn))
                    break
                end
            end
        end
        return
    end
    if rebind_cooldown_t > 0 then
        rebind_cooldown_t -= step
        hold_down = false
        hold_t = 0
        return
    end

    if not vx.UIX.is_typing() and settings.wheel_key ~= settings.sync_key and key_pressed(settings.sync_key) then
        enqueue({ kind = "sync" })
    end

    -- quick emotes: numpad 1-8 plays the active set of the locker
    if settings.quick_keys and not ui.wheel_open and not wheel_blocked_vehicle then
        for i = 1, SLOTS do
            if key_pressed("NUMPAD" .. i) then
                local e = REQ.lock.quick(i)
                if e then
                    walk_asked = false
                    enqueue({ kind = "play", emote = e })
                end
                break
            end
        end
    end

    -- Conga Line key / combo (1st key held, then the 2nd): in the wheel, and with the wheel closed
    -- when conga_anywhere is on. One edge per press, from the held state (pad and KB alike).
    local ck, ckm, cp, cpm = settings.conga_key, settings.conga_key_mod, settings.conga_pad, settings.conga_pad_mod
    local kb_ok = ck ~= settings.wheel_key and ck ~= settings.wheel_key_mod and key_down(ck)
        and (ckm == "" or key_down(ckm))
    local pad_ok = cp ~= settings.pad_button and cp ~= settings.pad_mod
        and pad_down(cp, true) and (cpm == "" or pad_down(cpm, true))
    local conga_down = kb_ok or pad_ok
    if conga_down and not vx.conga_prev
        and not (kb_ok and ui.wheel_open and (vx.UIX.is_typing() or vx.UIX.locker_is_open())) -- "c" typed into the search box
        and (ui.wheel_open or (settings.conga_anywhere and (current ~= nil or vx.conga_emote)))
    then
        enqueue({ kind = "conga" })
    end
    vx.conga_prev = conga_down

    if wheel_blocked_vehicle then
        if ui.wheel_open then
            open_wheel(false)
            block_grace_t = 0
        end
        hold_down = false
        hold_t = 0
        wheel_cancelled = false
    else
        local down = key_down(settings.wheel_key) or pad_down(settings.pad_button)
        if down then
            if not hold_down then
                hold_down = true
                hold_t = 0
                wheel_cancelled = false
            end
            hold_t += step
            if not ui.wheel_open and not wheel_cancelled and not pad_is_rs(settings.pad_button) and hold_t >= HOLD_OPEN_S then
                open_wheel(true)
                ui.slot = nil
                ui_sound("open")
            end
            if ui.wheel_open then
                wheel_input()
            end
        elseif hold_down then
            hold_down = false
            local okp, pinned_now = pcall(vx.UIX.is_pinned)
            if ui.wheel_open and not (okp and pinned_now == true) then
                local oks, emote = pcall(vx.UIX.selected, ui.page, ui.slot)
                if not oks then
                    emote = nil
                end
                open_wheel(false)
                ui_sound("close")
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
        local okp2, pinned_now2 = pcall(vx.UIX.is_pinned)
        if ui.wheel_open and okp2 and pinned_now2 == true and not down then
            wheel_input()
        end
    end

    if not current then
        walk_asked = false
    elseif not ui.wheel_open then
        local fwd, other, jump = move_keys()
        local can_walk = current.walk and current_posed
        if jump or (other and can_walk and current.forward_only) then
            ask_stop()
        elseif (fwd or other) and not can_walk and settings.cancel_on_move then
            ask_stop()
        elseif (fwd or other) and can_walk then
            move_t = 0
            still_t = 0
            if not walk_asked then
                walk_asked = true
                enqueue({ kind = "walk", on = true })
            end
        else
            move_t = 0
            if walk_asked then
                still_t += step
                if still_t > 0.07 then
                    still_t = 0
                    walk_asked = false
                    enqueue({ kind = "walk", on = false })
                end
            end
        end
    end
end)

-- ---------------------------------------------------------------------------
-- Worker tick (runs natives, may wait)
-- ---------------------------------------------------------------------------

-- Dedicated non-yielding music tick (script thread only):
-- When vi-emotes-pose.asi v1.0.4+ is loaded, its OS-level pause watcher reads GTA VI's live
-- engine & audio pause flags directly so BOTH XAudio2 music and animations freeze instantly even
-- while the game's script VM is suspended during the Pause Menu.
vise.on_tick(function()
    if not vise.native.available() then
        return
    end
    if not pose.ready then
        local ok_pf, pf = call("MISC::_GET_PAUSE_STATE_FLAGS", "->i32")
        local ok_ft, ft = call("MISC::GET_FRAME_TIME", "->f32")
        local paused_now = (ok_pf and type(pf) == "number" and pf ~= 0)
            or (ok_ft and type(ft) == "number" and ft <= 0.0001)
        if paused_now ~= game_paused then
            set_pause_state(paused_now)
        end
    elseif game_paused then
        set_pause_state(false)
    end
    if not is_game_paused() then
        music_tick(player_ped())
    end
end)

local check_t = 0.0

vise.on_tick(function(dt: number)
    if not vise.native.available() then
        jobs = {}
        return
    end
    local step = if dt > 0 and dt < 0.5 then dt else 1 / 60

    -- ask the plugin whether it is there (it answers vi_emotes:pose_status "ready")
    if not pose.ready and pose.hellos < 10 then
        pose.hello_t -= step
        if pose.hello_t <= 0 then
            pose.hello_t = 2.0
            pose.hellos += 1
            pcall(vise.events.emit, "vi_emotes:pose", { cmd = "hello" })
            if pose.hellos == 10 then
                vise.log(TAG .. "vi-emotes-pose plugin not found: GTA dances instead of the RDR2 animations")
            end
        end
    end

    local processed = 0
    while #jobs > 0 do
        local job = table.remove(jobs, 1)
        -- one failing job must never stop this worker handler (VISE retires a handler on any
        -- runtime error, after which Y / wheel / reset would silently do nothing)
        vx.guarded("job " .. tostring(job.kind), function()
        if job.kind == "play" then
            if not job.dj and not job.keep_queue then
                table.clear(vx.queue) -- you picked something else
            end
            do_play(job.emote, false, job.dj)
        elseif job.kind == "stop" then
            table.clear(vx.queue)
            do_stop(job.everyone == true)
        elseif job.kind == "reset" then
            table.clear(vx.queue)
            do_reset()
        elseif job.kind == "sync" then
            do_sync()
        elseif job.kind == "walk" then
            do_walk(job.on == true)
        elseif job.kind == "fallback" then
            do_fallback(job.ped, job.clip, job.reason)
        elseif job.kind == "time" then
            time_scale(job.scale)
        elseif job.kind == "music_off" then
            music_stop()
        elseif job.kind == "conga" then
            vx.conga_toggle(player_ped(), sync_on or #guest_list > 0, end_sync, toast)
        elseif job.kind == "music_fallback" then
            local em = music.emote or current
            local p = player_ped()
            if em and p and not music.plugin then
                local x, y, z = coords(p)
                if x then
                    music_start(em, x, y :: number, z :: number)
                end
            end
        end
        end)
        processed += 1
        if processed % 40 == 0 and #jobs > 0 then
            yield_tick()
        end
    end

    local ped = player_ped()
    if is_game_paused() then
        return
    end
    if REQ.extra then
        REQ.extra.boost_tick(step, dt, sync_on or #guest_list > 0)
        if REQ.vfx_ok then
            REQ.vfx.budget = (if settings.fx_amount == "LOW" then 0.35 elseif settings.fx_amount == "MEDIUM" then 0.65 else 1) * (1 - 0.5 * REQ.extra.level)
        end
    end
    -- the player has been in the world for a moment: icons may be decoded now (see the HUD part)
    if not vx.world_ready and ped then
        vx.world_t = (vx.world_t or 0) + step
        vx.world_ready = vx.world_t >= 3.0
    end

    if vx.idle_cfg_ped and not (current and current_posed and ped == vx.idle_cfg_ped) then
        vx.idle_cfg_restore()
    end
    if (vx.rot_task_ped or vx.heading_lock) and not (current and current_posed) then
        -- emote over: drop the stand-still task (a GTA-dance emote replaced it already: keep that)
        vx.release_rotation(current == nil)
    end
    if next(vx.stale_pending) ~= nil then
        -- Diagnostics only: vi-emotes-pose re-arms stale NPC slots itself (1.0.23). Touching the
        -- transform / unfreezing did not help (tested), and PED::FORCE_PED_AI_AND_ANIMATION_UPDATE must
        -- NOT be used: it crashes the game on reduced-LOD peds (null anim component, write at +0xE5A).
        local px, py, pz = nil, nil, nil
        if ped then
            px, py, pz = coords(ped)
        end
        for h in pairs(vx.stale_pending) do
            local g = guests[h]
            if g and g.posed then
                vx.stale_stats.forced += 1
                if flag("ENTITY::IS_ENTITY_ON_SCREEN", h) then
                    vx.stale_stats.on_screen += 1
                end
                local gx, gy, gz = coords(h)
                if gx and px then
                    local dx, dy, dz = gx - px, (gy :: number) - (py :: number), (gz :: number) - (pz :: number)
                    local d = math.sqrt(dx * dx + dy * dy + dz * dz)
                    if d < 30 then
                        vx.stale_stats.near += 1
                    elseif d < 100 then
                        vx.stale_stats.mid += 1
                    else
                        vx.stale_stats.far += 1
                    end
                end
            end
        end
        table.clear(vx.stale_pending)
    end
    if sync_on or #guest_list > 0 then
        vx.guest_diag_t += step
        if vx.guest_diag_t >= 5.0 then
            vx.guest_diag_t = 0
            local posed, gta, retry = 0, 0, 0
            for _, gh in ipairs(guest_list) do
                local gs = guests[gh]
                if gs then
                    if gs.posed then
                        posed += 1
                    else
                        gta += 1
                    end
                    if gs.retry_pose then
                        retry += 1
                    end
                end
            end
            local fbs = ""
            for k, v in pairs(vx.fallback_counts) do
                fbs ..= ` {k}={v}`
            end
            table.clear(vx.fallback_counts)
            if fbs == "" then
                fbs = " none"
            end
            vise.log(TAG .. `guests {#guest_list}: custom pose {posed}, gta dance {gta} (retry {retry}); fallbacks last 5 s:{fbs}`)
            vise.log(TAG .. `frozen guests last 5 s: {vx.stale_stats.forced} (on screen {vx.stale_stats.on_screen}; <30 m {vx.stale_stats.near}, 30-100 m {vx.stale_stats.mid}, >100 m {vx.stale_stats.far})`)
            vx.stale_stats.forced, vx.stale_stats.on_screen, vx.stale_stats.near, vx.stale_stats.mid, vx.stale_stats.far = 0, 0, 0, 0, 0
        end
    end

    if current and ped then
        local rate = vx.speed_now()
        vx.speed_tick(ped, step)
        if not vx.queue_tick() then
            vx.dj_tick()
        end
        current_t += step * rate
        -- track the loop phase so switching to the walk clip (and back) keeps it instead of
        -- restarting at frame 0, which looked like the emote looping back on itself
        if current.loop_s and current.loop_s > 0.05 then
            walk_phase = (walk_phase + step * rate / current.loop_s) % 1.0
        end
        if current_posed then
            set_ik_enabled(ped, false)
            vx.hold_idle_block(ped)
            vx.idle_cfg_hold(ped)
            local mv_fwd, mv_other = move_keys()
            vx.hold_rotation(ped, mv_fwd or mv_other)
        end
        if current.walk and current_posed then
            tick_walk(ped, current, walking)
        end
        vx.conga_tick()
        if vx.partner_emote and #vx.partner_list > 0 then
            vx.guarded("touch", vx.touch_tick, ped, step)
            if vx.group_moving or sync_clock < vx.group_settle_until then
                vx.guarded("group_move", vx.group_move_tick, ped, step)
            end
        end
        -- one-shot emotes (RDR2 mod: loops=0) end with their intro (or one pass of the loop)
        local one_shot = if current.intro_s > 0 then current.intro_s else current.loop_s
        if not current.loop and current.kind == "rdr" and current_t > one_shot + 0.1 and vx.group_waiting ~= current then
            local nxt = table.remove(vx.queue, 1)
            if nxt then
                enqueue({ kind = "play", emote = nxt, keep_queue = true })
                current_t = -1 -- the next one starts with the next tick
            else
                do_stop(false)
            end
        end
    end

    if REQ.cam and ped and (settings.dance_cam ~= "OFF" or REQ.cam.on) then
        REQ.cam.mode = settings.dance_cam
        local x, y, z = coords(ped)
        if x then
            vx.guarded("camera", REQ.cam.tick, ped, x, y, z, current ~= nil and not walking and not ui.wheel_open, step)
        end
    elseif REQ.cam and REQ.cam.on then
        REQ.cam.stop()
    end

    check_t += step
    if check_t >= 0.15 then
        check_t = 0
        if current and ped then
            if current_posed then
                set_player_anim_lock(ped, true)
            end
            local hp = health(ped)
            local hurt = hp ~= nil and start_health ~= nil and hp < (start_health :: number)
            if not can_emote(ped) or busy(ped) or hurt then
                -- got hit, fell, entered a car, started a fight...
                table.clear(vx.queue)
                do_stop(false)
            end
        end
        if sync_emote and #guest_list > 0 then
            vx.guarded("watch_guests", watch_guests, ped)
        end
        if #vx.partner_list > 0 then
            vx.guarded("group_watch", vx.group_watch, ped)
        end
        if ped and vx.partner_emote then
            vx.guarded("group_fill", vx.group_fill, ped)
        end
        if ped and vx.group_waiting then
            vx.guarded("group_wait", vx.group_wait_tick, ped)
        end
    end
    sync_clock += step
    recruit_t += step
    if recruit_t >= RESCAN_INTERVAL then
        recruit_t = 0
        if ped and sync_emote and (current or sync_on or #guest_list > 0) then
            vx.guarded("recruit", recruit, ped) -- full-area rescan: newly spawned / arrived / unbusy NPCs join in sync
        end
    end
end)

-- ---------------------------------------------------------------------------
-- HUD
-- ---------------------------------------------------------------------------

-- The wheel, the search overlay, the HUD toast and the status cards are drawn by
-- scripts/lib/vi_emotes_ui.luau (vx.UIX); this section pre-warms textures and forwards frames.

-- Textures: draw_image decodes a PNG synchronously on the render thread the first time it sees a
-- path and keeps it in memory. Up to 0.3.5 every one of the 1,000+ emote icons was decoded one by
-- one right after start, on top of the game's own loading. Now only the active wheel's art, the
-- first page and the pages next to the one you look at are decoded ahead, and never before the
-- player is in the world. An icon that is not ready yet costs at most two decodes per frame.
vx.warm = { seen = {}, q = {}, left = 0, frame = 0, style = nil, pages = nil, page = nil }

function vx.warm_push(p: string?)
    if type(p) == "string" and p ~= "" and not vx.warm.seen[p] then
        table.insert(vx.warm.q, p)
    end
end

-- may this icon be drawn now? (true once decoded, or while this frame's decode budget lasts)
function vx.icon_ready(p: string): boolean
    local w = vx.warm
    if w.seen[p] then
        return true
    end
    if w.left <= 0 then
        return false
    end
    w.left -= 1
    w.seen[p] = true
    return true
end

function vx.warm_plan()
    local w = vx.warm
    local style = settings.wheel_style
    -- the page list on screen: a new table whenever the search or the catalog changes
    local list = vx.UIX.page_list()
    if w.style == style and w.pages == list and w.page == ui.page then
        return
    end
    w.style, w.pages, w.page = style, list, ui.page
    table.clear(w.q)
    if style == "CLASSIC" then
        vx.warm_push(UI_DIR .. "wheel_base.png")
        for i = 1, SLOTS do
            vx.warm_push(UI_DIR .. `wheel_sel_{i}.png`)
        end
        vx.warm_push(UI_DIR .. "glow.png")
    else
        vx.warm_push(UI_DIR .. "fn/fn_vignette.png")
        vx.warm_push(UI_DIR .. "fn/fn_glow.png")
        vx.warm_push(UI_DIR .. "fn/fn_wheel_base.png")
        for i = 0, SLOTS - 1 do
            vx.warm_push(UI_DIR .. `fn/fn_sel_{i}.png`)
            vx.warm_push(UI_DIR .. `fn/fn_arc_{i}.png`)
        end
    end
    local n = vx.UIX.page_count()
    if n > 0 then
        for _, d in ipairs({ 0, 1, -1 }) do
            for _, e in ipairs(vx.UIX.page((ui.page - 1 + d) % n + 1) or {}) do
                vx.warm_push(vx.UIX.icon_path(e))
            end
        end
    end
end

function vx.warm_step()
    local w = vx.warm
    w.left = 2
    if not vx.world_ready then
        return
    end
    if not w.fonts then
        w.fonts = true
        vx.UIX.load_fonts() -- eight font files: not on the frame the wheel opens
    end
    vx.warm_plan()
    w.frame += 1
    if w.frame % 3 ~= 0 then
        return
    end
    while #w.q > 0 do
        local p = table.remove(w.q, 1)
        if not w.seen[p] then
            w.seen[p] = true
            w.left -= 1
            pcall(vise.ui.draw_image, p, 0, 0, 1, 1, 1, 1, 1, 0)
            break
        end
    end
end

vise.ui.on_hud(function()
    local ok, vw, vh = pcall(vise.ui.viewport_size)
    if not ok or not vw or vw <= 0 or vh <= 0 then
        return
    end
    vx.guarded("icon warm-up", vx.warm_step)
    -- One pcall around the whole HUD body: a draw failure must never take the HUD callback down.
    local ok_d, err_d = pcall(function()
        if ui.wheel_open then
            vx.guarded("wheel_ui", vx.UIX.draw_wheel, vw, vh)
        else
            -- the Fortnite wheel fades out over 50 ms (Outro): keep drawing it until it is gone
            if vx.UIX.fw_open and vx.UIX.fw_open() then
                vx.guarded("wheel_ui", vx.UIX.draw_wheel, vw, vh)
            end
            vx.guarded("hud_ui", vx.UIX.draw_hud, vw, vh)
        end
    end)
    if not ok_d then
        vx.ui_draw_errors = (vx.ui_draw_errors or 0) + 1
        if vx.ui_draw_errors <= 3 or vx.ui_draw_errors % 300 == 0 then
            vise.log(TAG .. "hud draw failed (#" .. vx.ui_draw_errors .. "): " .. string.sub(tostring(err_d), 1, 160))
        end
    end
end)

-- ---------------------------------------------------------------------------
-- Cleanup on reload / removal
-- ---------------------------------------------------------------------------

if REQ.extra then
    REQ.extra.boost, REQ.extra.target = settings.boost, settings.boost_target
end

vise.on_unload(function(reason: string)
    if vx.vol_save_t then
        vx.vol_save_t = nil
        save_settings()
    end
    if reason == "shutdown" then
        return
    end
    if REQ.cam then
        pcall(REQ.cam.stop)
    end
    set_pause_state(false)
    music_stop()
    pose_stop(nil)
    vx.group_release()
    vx.group_moving = false
    vx.conga_emote = nil
    if ui.wheel_open then
        pcall(vise.events.emit, "vi_emotes:pose", { cmd = "wheel", open = "0" })
        if settings.slow_wheel then
            time_scale(1.0)
        end
    end
    local ped = player_ped()
    if ped and current then
        if current_posed then
            set_ik_enabled(ped, true)
            set_player_anim_lock(ped, false)
        end
        if walking or walk_mbr ~= nil then
            clear_walk(ped)
        end
        if not current_posed then
            clear_tasks(ped, false)
        end
    end
    for _, h in ipairs(guest_list) do
        release_guest(h)
    end
end)

fx_sync()
vise.log(TAG .. `ready: hold {settings.wheel_key} (or {settings.pad_button}) for the emote wheel, {settings.sync_key} for NPC sync`)
