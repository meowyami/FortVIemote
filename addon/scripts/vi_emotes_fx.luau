-- VI Emotes visual effects (HUD overlay) for the Fortnite add-on.
--
-- Listens to the pose plugin events emitted by vi_emotes.luau and renders procedural
-- world effects for the player's active emote: ground rings, particles (orbit / rise /
-- fall / burst / fountain), light beams, lightning, fireworks and the golden Timeless
-- clock face. Definitions live in scripts/lib/vi_emotes_fx_catalog.luau (keyed by emote
-- id); particle textures are in scripts/vi_emotes/fx/.
--
-- All native calls happen on tick; the HUD callback only draws cached screen positions.

local Catalog = require("vi_emotes_fx_catalog")

local TAG = "[VI FX] "
local TEX_DIR = "vi_emotes/fx/"
local FONT_LABEL = "vi_emotes/ui/font_label.ttf"
local ROMAN = { "XII", "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X", "XI" }
local TWO_PI = math.pi * 2

local states = {}
local draws = {}
local paused = false
local camera = nil
local now = 0.0
local last_hex_t = -1.0
local player_hex = nil
local error_count = 0

local proj_x = buffer.create(4)
local proj_y = buffer.create(4)

local function call(name, sig, ...)
    return pcall(vise.native.call, name, sig, ...)
end

local function log_error(where, err)
    error_count += 1
    if error_count <= 6 then
        vise.log(TAG .. where .. " failed: " .. string.sub(tostring(err), 1, 180))
    end
end

local function hex_to_bin(hex)
    if type(hex) ~= "string" or #hex ~= 32 or hex:find("[^%x]") then
        return nil
    end
    return (hex:gsub("..", function(c)
        return string.char(tonumber(c, 16))
    end))
end

local function bin_to_hex(bin)
    if type(bin) ~= "string" or #bin ~= 16 then
        return nil
    end
    return (bin:gsub(".", function(c)
        return string.format("%02x", string.byte(c))
    end))
end

local function hash1(a, b)
    local x = math.sin(a * 12.9898 + (b or 0.0) * 78.233) * 43758.5453
    return x - math.floor(x)
end

-- ---------------------------------------------------------------- state setup

local function make_parts(n, cols, salt)
    local out = {}
    local nc = math.max(1, #cols)
    for i = 1, n do
        out[i] = {
            hash1(i, salt + 1.0),
            hash1(i, salt + 2.0),
            hash1(i, salt + 3.0),
            hash1(i, salt + 4.0),
            col = cols[(i - 1) % nc + 1],
        }
    end
    return out
end

local function new_state(ped_hex, id, def)
    local bin = hex_to_bin(ped_hex)
    if not bin then
        return nil
    end
    local st = {
        ped = bin,
        hex = ped_hex,
        clip = id,
        def = def,
        t = 0.0,
        loop = tonumber(def.loop) or 3.0,
        parts = {},
    }
    if type(def.emit) == "table" then
        for ei, e in ipairs(def.emit) do
            st.parts[ei] = make_parts(math.max(1, tonumber(e.n) or 8), e.cols or { { 1, 1, 1 } }, ei * 17.13 + #id * 0.37)
        end
    end
    if type(def.fireworks) == "table" then
        local fw = def.fireworks
        local n = math.max(1, tonumber(fw.sparks) or 20)
        local ga = math.pi * (3.0 - math.sqrt(5.0))
        local fwp = {}
        for i = 1, n do
            local yy = 1.0 - (i - 0.5) / n * 2.0
            local rr = math.sqrt(math.max(0.0, 1.0 - yy * yy))
            local th = ga * i
            fwp[i] = {
                x = math.cos(th) * rr,
                y = math.sin(th) * rr,
                z = yy,
                h = hash1(i, 9.1),
                h2 = hash1(i, 9.7),
            }
        end
        st.fw_parts = fwp
    end
    return st
end

-- ---------------------------------------------------------------- pose events

vise.events.on("vi_emotes:pose", function(msg)
    if type(msg) ~= "table" then
        return
    end
    if msg.cmd == "stop" then
        if type(msg.ped) == "string" then
            states[msg.ped] = nil
        else
            table.clear(states)
        end
        return
    end
    if msg.cmd == "pause" then
        paused = msg.paused == "1"
        return
    end
    if msg.cmd ~= "play" then
        return
    end
    if msg.sync == "1" then
        return -- synced NPCs dance without the player's HUD effects
    end
    local ped = msg.ped
    if type(ped) ~= "string" or #ped ~= 32 then
        return
    end
    local id = if type(msg.clip) == "string" then msg.clip:match("([^/\\]+)$") else nil
    if not id then
        return
    end
    id = id:gsub("%.vian$", "")
    local def = Catalog[id]
    if not def and string.sub(id, -5) == "_move" then
        id = string.sub(id, 1, -6)
        def = Catalog[id]
    end
    if not def then
        -- an emote without effects replaces any previous effect
        states[ped] = nil
        return
    end
    local st = states[ped]
    if msg.keep_phase == "1" and st and st.clip == id then
        return -- walk / stand toggle reuses the same clip: keep the effect timeline running
    end
    st = new_state(ped, id, def)
    if st then
        states[ped] = st
    end
end)

vise.events.on("vi_emotes:pose_status", function(msg)
    if type(msg) ~= "table" then
        return
    end
    if msg.cmd == "paused" then
        paused = msg.value == "1"
    end
    -- prop_reference and the other status messages are ignored
end)

-- ---------------------------------------------------------------- projection

local function project(wx, wy, wz)
    if not camera then
        return nil
    end
    buffer.writef32(proj_x, 0, -1.0)
    buffer.writef32(proj_y, 0, -1.0)
    local ok, visible = call("GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", "v3,buf,buf->b", wx, wy, wz, proj_x, proj_y)
    if not ok or visible ~= true then
        return nil
    end
    local sx, sy = buffer.readf32(proj_x, 0), buffer.readf32(proj_y, 0)
    if sx ~= sx or sy ~= sy or sx < -0.6 or sx > 1.6 or sy < -0.6 or sy > 1.6 then
        return nil
    end
    local dx, dy, dz = wx - camera.x, wy - camera.y, wz - camera.z
    local dist = math.sqrt(dx * dx + dy * dy + dz * dz)
    if dist < 0.4 then
        return nil
    end
    return sx, sy, dist
end

local function add_line(x1, y1, x2, y2, col, a, th)
    if a <= 0.012 then
        return
    end
    draws[#draws + 1] = { k = "l", x1 = x1, y1 = y1, x2 = x2, y2 = y2, r = col[1], g = col[2], b = col[3], a = a, th = th }
end

local function add_image(tex, sx, sy, dist, size, col, a)
    if a <= 0.012 or size <= 0.0 then
        return
    end
    draws[#draws + 1] = { k = "i", tex = tex, x = sx, y = sy, d = dist, s = size, r = col[1], g = col[2], b = col[3], a = a }
end

-- ---------------------------------------------------------------- per-frame render

local function render_state(st, dt, ped)
    local def = st.def
    st.t += dt
    local t = st.t
    local fade = math.min(1.0, t / 0.28)
    if fade <= 0.0 then
        return
    end

    local okc, px, py, pz = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, false)
    if not okc or type(px) ~= "number" or type(py) ~= "number" or type(pz) ~= "number" then
        return
    end
    local okh, heading = call("ENTITY::GET_ENTITY_HEADING", "h->f32", ped)
    local hr = if okh and type(heading) == "number" then math.rad(heading) else 0.0
    local ch, sh = math.cos(hr), math.sin(hr)

    local function world(lx, ly, lz)
        return px + ch * lx - sh * ly, py + sh * lx + ch * ly, pz + lz
    end

    local function proj_local(lx, ly, lz)
        local wx, wy, wz = world(lx, ly, lz)
        return project(wx, wy, wz)
    end

    local function put_particle(tex, lx, ly, lz, size, col, a)
        local sx, sy, d = proj_local(lx, ly, lz)
        if sx then
            add_image(tex, sx, sy, d, size, col, a)
        end
    end

    -- ---- soft halos (drawn first, behind everything else)
    if type(def.halos) == "table" then
        for _, hl in ipairs(def.halos) do
            local col = hl.col or { 1, 1, 1 }
            local pul = 1.0 + 0.28 * math.sin(t * (tonumber(hl.spd) or 2.0))
            local sx, sy, d = proj_local(tonumber(hl.dx) or 0.0, tonumber(hl.dy) or 0.0, tonumber(hl.y) or 1.2)
            if sx then
                add_image("p_glow", sx, sy, d, tonumber(hl.size) or 2.0, col, math.min(1.0, (tonumber(hl.a) or 0.15) * pul) * fade)
            end
        end
    end

    -- ---- Timeless: golden clock face (billboard) behind the character
    if def.kind == "clock" and type(def.clock) == "table" then
        local ck = def.clock
        local sx, sy, d = proj_local(0.0, 0.0, tonumber(ck.y) or 1.15)
        if sx then
            add_image("p_glow", sx, sy, d, (tonumber(ck.r) or 1.2) * 3.0, ck.col or { 1.0, 0.84, 0.42 }, 0.20 * fade)
            draws[#draws + 1] = { k = "clock", x = sx, y = sy, d = d, r = tonumber(ck.r) or 1.2, def = ck, t = t, loop = st.loop, a = fade }
        end
    end

    -- ---- ground rings
    if type(def.rings) == "table" then
        local function arc(a1, a2, rad, height, ox, oy, col, alpha, th, steps)
            local prev_x, prev_y = nil, nil
            for s = 0, steps do
                local ang = a1 + (a2 - a1) * (s / steps)
                local sx, sy, d = proj_local(ox + math.cos(ang) * rad, oy + math.sin(ang) * rad, height)
                if sx and prev_x then
                    add_line(prev_x, prev_y, sx, sy, col, alpha, th * math.clamp(5.0 / d, 0.6, 1.8))
                end
                if sx then
                    prev_x, prev_y = sx, sy
                else
                    prev_x, prev_y = nil, nil
                end
            end
        end

        for ri, ring in ipairs(def.rings) do
            local col = ring.col or { 1, 1, 1 }
            local a = (tonumber(ring.a) or 0.5) * fade
            local th = tonumber(ring.th) or 2.2
            local y = tonumber(ring.y) or 0.05
            local ox, oy = tonumber(ring.dx) or 0.0, tonumber(ring.dy) or 0.0
            local segs = math.max(8, math.floor(tonumber(ring.segs) or 36))
            local style = ring.style or "pulse"
            if style == "expand" then
                local r0, r1 = tonumber(ring.r) or 0.4, tonumber(ring.r1) or 2.0
                local waves = math.max(1, math.floor(tonumber(ring.waves) or 2))
                local spd = tonumber(ring.spd) or 0.9
                for w = 1, waves do
                    local ph = (t * spd + (w - 1) / waves) % 1.0
                    local rad = r0 + (r1 - r0) * ph
                    local aa = a * (1.0 - ph) * math.min(1.0, ph * 8.0 + 0.45)
                    arc(0.0, TWO_PI, rad, y, ox, oy, col, aa, th * (1.0 - ph * 0.45), segs)
                end
            elseif style == "dash" then
                local dashes = math.max(1, math.floor(tonumber(ring.dashes) or 8))
                local duty = tonumber(ring.duty) or 0.55
                local steps = math.max(1, math.floor(tonumber(ring.steps) or 3))
                local rot = t * (tonumber(ring.spd) or 1.0)
                local step_a = TWO_PI / dashes
                for d = 1, dashes do
                    local a0 = rot + (d - 1) * step_a
                    arc(a0, a0 + step_a * duty, tonumber(ring.r) or 1.0, y, ox, oy, col, a, th, steps)
                end
            elseif style == "pulse" then
                local amp = tonumber(ring.amp) or 0.05
                local spd = tonumber(ring.spd) or 3.0
                local rad = (tonumber(ring.r) or 1.0) * (1.0 + amp * math.sin(t * spd + ri * 1.3))
                local aa = a * (0.84 + 0.16 * math.sin(t * spd * 1.3 + ri))
                arc(0.0, TWO_PI, rad, y, ox, oy, col, aa, th, segs)
            else
                arc(0.0, TWO_PI, tonumber(ring.r) or 1.0, y, ox, oy, col, a, th, segs)
            end
        end
    end

    -- ---- light beams
    if type(def.beams) == "table" then
        local bm = def.beams
        local col = bm.col or { 1, 1, 1 }
        local n = math.max(1, math.floor(tonumber(bm.n) or 8))
        local a = tonumber(bm.a) or 0.45
        local th = tonumber(bm.th) or 3.0
        local r0, r1 = tonumber(bm.r0) or 0.2, tonumber(bm.r1) or 1.5
        local ln, spin = tonumber(bm.ln) or 3.8, tonumber(bm.spin) or 0.4
        local y0 = tonumber(bm.y0) or 0.15
        for i = 1, n do
            local ang = (i - 1) * TWO_PI / n + t * spin
            local ca, sa = math.cos(ang), math.sin(ang)
            local x1, y1, d1 = proj_local(ca * r0, sa * r0, y0)
            local x2, y2, d2 = proj_local(ca * r1, sa * r1, y0 + ln)
            if x1 and x2 then
                local flick = 0.8 + 0.2 * math.sin(t * 5.0 + i * 1.7)
                local dm = (d1 + d2) * 0.5
                local t1 = th * math.clamp(5.0 / dm, 0.6, 1.8)
                add_line(x1, y1, x2, y2, col, a * 0.35 * flick * fade, t1 * 2.8)
                add_line(x1, y1, x2, y2, col, a * flick * fade, t1)
                add_line(x1, y1, x2, y2, { 1, 1, 1 }, a * 0.45 * flick * fade, math.max(1.0, t1 * 0.4))
            end
        end
    end

    -- ---- lightning bolts
    if type(def.lightning) == "table" then
        local ln = def.lightning
        local col = ln.col or { 0.7, 0.85, 1.0 }
        local n = math.max(1, math.floor(tonumber(ln.n) or 4))
        local y0, y1 = tonumber(ln.y0) or 0.15, tonumber(ln.y1) or 2.2
        local rad = tonumber(ln.rad) or 1.0
        local jag = tonumber(ln.jag) or 0.35
        local rate = tonumber(ln.rate) or 10.0
        local steps = math.max(2, math.floor(tonumber(ln.steps) or 5))
        local slot = math.floor(t * rate)
        local frac = (t * rate) % 1.0
        local strike = 1.0 - frac / 0.55
        if strike > 0.0 then
            local a = (tonumber(ln.a) or 0.9) * strike * fade
            local th = tonumber(ln.th) or 2.6
            for i = 1, n do
                local seed = slot * 13.0 + i * 7.0
                if hash1(seed, 1.0) > 0.2 then
                    local ang = (i - 1) * TWO_PI / n + hash1(seed, 2.0) * 1.9
                    local base_r = rad * (0.55 + 0.45 * hash1(seed, 3.0))
                    local ox, oy = math.cos(ang) * base_r, math.sin(ang) * base_r
                    local top_r = base_r * (0.7 + 0.5 * hash1(seed, 4.0))
                    local tox, toy = math.cos(ang + 0.5) * top_r, math.sin(ang + 0.5) * top_r
                    local prev_x, prev_y, prev_d = nil, nil, nil
                    for s = 0, steps do
                        local u = s / steps
                        local jx, jy = 0.0, 0.0
                        if s > 0 and s < steps then
                            local amp = jag * (0.6 + 0.8 * hash1(seed, 10.0 + s)) * (1.0 - math.abs(u - 0.5)) * 1.6
                            local pa = ang + math.pi * 0.5 + (hash1(seed, 20.0 + s) - 0.5) * 2.2
                            jx = math.cos(pa) * amp
                            jy = math.sin(pa) * amp
                        end
                        local sx, sy, d = proj_local(ox + (tox - ox) * u + jx, oy + (toy - oy) * u + jy, y0 + (y1 - y0) * u)
                        if sx and prev_x then
                            local t1 = th * math.clamp(5.0 / ((d + prev_d) * 0.5), 0.6, 1.8)
                            add_line(prev_x, prev_y, sx, sy, col, a * 0.35, t1 * 2.8)
                            add_line(prev_x, prev_y, sx, sy, col, a, t1)
                            add_line(prev_x, prev_y, sx, sy, { 1, 1, 1 }, a * 0.55, math.max(1.0, t1 * 0.45))
                        end
                        if sx then
                            prev_x, prev_y, prev_d = sx, sy, d
                        else
                            prev_x, prev_y, prev_d = nil, nil, nil
                        end
                    end
                end
            end
        end
    end

    -- ---- particles
    if type(def.emit) == "table" then
        for ei, e in ipairs(def.emit) do
            local parts = st.parts[ei]
            if parts then
                local mode = e.mode or "orbit"
                local ex, ey = tonumber(e.dx) or 0.0, tonumber(e.dy) or 0.0
                local tex = e.glyph or "p_dot"
                local a_base = (tonumber(e.a) or 0.9) * fade
                local size = tonumber(e.size) or 0.12
                local n = #parts

                if mode == "orbit" then
                    local r = tonumber(e.r) or 1.0
                    local radv = tonumber(e.radv) or 0.15
                    local ybase = tonumber(e.y) or 1.1
                    local yamp = tonumber(e.yamp) or 0.25
                    local yspd = tonumber(e.yspd) or 0.0
                    local spd = tonumber(e.spd) or 0.6
                    local dir = tonumber(e.dir) or 1.0
                    local tw = tonumber(e.tw) or 0.0
                    for i = 1, n do
                        local p = parts[i]
                        local ang = (i - 1) * TWO_PI / n + t * spd * dir
                        local rr = r * (1.0 + (p[1] - 0.5) * 2.0 * radv)
                        local lx = ex + math.cos(ang) * rr
                        local ly = ey + math.sin(ang) * rr
                        local lz = ybase + (p[2] - 0.5) * 2.0 * yamp + math.sin(t * yspd + i * 1.9) * yamp * 0.6
                        local aa = a_base
                        local sz = size * (0.82 + 0.36 * p[3])
                        if tw > 0.0 then
                            local twk = 0.62 + 0.38 * math.sin(t * (2.4 + p[4] * 2.0) + i * 2.3)
                            aa *= (1.0 - tw) + tw * twk
                            sz *= 0.85 + 0.3 * twk
                        end
                        put_particle(tex, lx, ly, lz, sz, p.col, aa)
                    end
                elseif mode == "rise" or mode == "fall" then
                    local spread = tonumber(e.spread) or 0.6
                    local y0, y1 = tonumber(e.y0) or 0.05, tonumber(e.y1) or 2.2
                    local rate = tonumber(e.rate) or 0.4
                    local sway, swspd = tonumber(e.sway) or 0.18, tonumber(e.swspd) or 1.6
                    local sizev = tonumber(e.sizev) or 0.0
                    local tw = tonumber(e.tw) or 0.0
                    for i = 1, n do
                        local p = parts[i]
                        local age = ((t * rate) + (i - 1) / n + p[4] * 0.22) % 1.0
                        local lz = y0 + (y1 - y0) * age
                        local lx = ex + (p[1] - 0.5) * 2.0 * spread + math.sin(t * swspd + i * 1.7) * sway
                        local ly = ey + (p[2] - 0.5) * 2.0 * spread + math.cos(t * swspd * 0.8 + i * 2.1) * sway
                        local env = math.sin(math.pi * age)
                        local aa = a_base * math.min(1.0, env * 2.4)
                        if tw > 0.0 then
                            aa *= (1.0 - tw) + tw * (0.55 + 0.45 * math.sin(t * 3.1 + i * 2.7))
                        end
                        local sz = size * (1.0 + sizev * age) * (0.75 + 0.5 * p[3])
                        put_particle(tex, lx, ly, lz, sz, p.col, aa)
                    end
                elseif mode == "burst" then
                    local period = tonumber(e.period) or 1.8
                    local dur = tonumber(e.dur) or 0.9
                    local speed, grav = tonumber(e.speed) or 3.0, tonumber(e.grav) or 2.2
                    local ybase = tonumber(e.y) or 1.1
                    local up, upvar = tonumber(e.up) or 0.35, tonumber(e.upvar) or 0.25
                    local off = tonumber(e.off) or 0.0
                    local tw = tonumber(e.tw) or 0.0
                    for i = 1, n do
                        local p = parts[i]
                        local cyc = (t + off + p[4] * dur * 0.6) % period
                        if cyc < dur then
                            local u = cyc / dur
                            local ang = (i / n) * TWO_PI + p[1] * 1.7
                            local hs = speed * (0.35 + 0.65 * p[2])
                            local lx = ex + math.cos(ang) * hs * cyc
                            local ly = ey + math.sin(ang) * hs * cyc
                            local lz = ybase + (up + (p[3] - 0.5) * 2.0 * upvar) * cyc - 0.5 * grav * cyc * cyc
                            if lz > 0.02 then
                                local aa = a_base * (1.0 - u) ^ 0.7
                                if tw > 0.0 then
                                    aa *= (1.0 - tw) + tw * (0.6 + 0.4 * math.sin(t * 4.0 + i))
                                end
                                local sz = size * (0.65 + 0.55 * (1.0 - u)) * (0.75 + 0.5 * p[1])
                                put_particle(tex, lx, ly, lz, sz, p.col, aa)
                            end
                        end
                    end
                elseif mode == "fountain" then
                    local y0 = tonumber(e.y0) or 1.6
                    local period = tonumber(e.period) or 0.85
                    local sup, sside, grav = tonumber(e.sup) or 2.6, tonumber(e.sside) or 0.9, tonumber(e.grav) or 5.0
                    local spread = tonumber(e.spread) or 0.05
                    local side = tonumber(e.side) or 0
                    for i = 1, n do
                        local p = parts[i]
                        local age = (t + (i - 1) * period / n + p[4] * 0.12) % period
                        local vy = sup * (0.8 + 0.35 * p[1])
                        local vx, vh
                        if side == 1 then
                            vx = sside * (0.75 + 0.4 * p[2])
                            vh = (p[3] - 0.5) * 2.0 * spread * sside * 2.0
                        else
                            local ang = (i - 1) * 2.399963 + p[1] * spread * 3.0
                            local sp = sside * (0.45 + 0.55 * p[2])
                            vx = math.cos(ang) * sp
                            vh = math.sin(ang) * sp
                        end
                        local lz = y0 + vy * age - 0.5 * grav * age * age
                        if lz > 0.03 then
                            local u = age / period
                            local aa = a_base * (1.0 - u * u * 0.85) * (0.75 + 0.25 * p[3])
                            local sz = size * (0.8 + 0.4 * p[3])
                            put_particle(tex, ex + vx * age, ey + vh * age, lz, sz, p.col, aa)
                        end
                    end
                end
            end
        end
    end

    -- ---- fireworks (Grand Salute)
    if type(def.fireworks) == "table" and st.fw_parts then
        local fw = def.fireworks
        local n = math.max(1, math.floor(tonumber(fw.n) or 4))
        local period = tonumber(fw.period) or 1.9
        local rise_t = tonumber(fw.rise) or 1.1
        local burst_t = tonumber(fw.burst) or 1.3
        local rmin, rmax = tonumber(fw.rmin) or 5.0, tonumber(fw.rmax) or 9.0
        local hmin, hmax = tonumber(fw.hmin) or 7.0, tonumber(fw.hmax) or 12.0
        local fsize = tonumber(fw.size) or 0.17
        local palettes = fw.cols or { { { 1, 0.84, 0.42 }, { 1, 1, 0.85 } } }
        local npal = #palettes
        local sparks = #st.fw_parts
        for i = 1, n do
            local shifted = t + (i - 1) * period / n
            local cyc = shifted % period
            local k = math.floor(shifted / period)
            local la = hash1(i, k * 3.3 + 1.0) * TWO_PI
            local lr = rmin + (rmax - rmin) * hash1(i, k * 3.3 + 2.0)
            local lh = hmin + (hmax - hmin) * hash1(i, k * 3.3 + 3.0)
            local lx, ly = math.cos(la) * lr, math.sin(la) * lr
            if cyc < rise_t then
                local u = cyc / rise_t
                local lz = 0.2 + lh * (1.0 - (1.0 - u) ^ 1.6)
                local sx, sy, d = proj_local(lx, ly, lz)
                if sx then
                    add_image("p_glow", sx, sy, d, 1.0, { 1.0, 0.8, 0.5 }, 0.5 * fade)
                    add_image("p_dot", sx, sy, d, 0.22, { 1.0, 0.93, 0.72 }, 0.95 * fade)
                end
            elseif cyc < rise_t + burst_t then
                local age = cyc - rise_t
                local u = age / burst_t
                local pal = palettes[((i - 1 + k) % npal) + 1]
                local bcol = pal[1]
                local rad_exp = (rmax * 0.62) * (1.0 - (1.0 - u) ^ 2.4) + 0.25
                local bxs, bys, bd = proj_local(lx, ly, lh)
                if bxs then
                    add_image("p_glow", bxs, bys, bd, (rmax * 0.7) * (0.5 + u * 1.2), bcol, 0.5 * (1.0 - u) ^ 2 * fade)
                end
                local rad2 = rad_exp - 0.4
                local age2 = math.max(0.0, age - 0.14)
                for s = 1, sparks do
                    local fp = st.fw_parts[s]
                    local sc = pal[(s % #pal) + 1]
                    local flick = 0.7 + 0.3 * math.sin(t * 21.0 + s * 2.1 + i)
                    local aa = fade * (1.0 - u) ^ 1.25 * flick * (0.65 + 0.35 * fp.h)
                    local sx1, sy1, d1 = proj_local(lx + fp.x * rad_exp, ly + fp.y * rad_exp, lh + fp.z * rad_exp - 1.3 * age * age)
                    if sx1 then
                        add_image("p_star", sx1, sy1, d1, fsize * (1.05 - 0.45 * u) * (0.7 + 0.5 * fp.h2), sc, aa)
                    end
                    if rad2 > 0.1 then
                        local sx2, sy2, d2 = proj_local(lx + fp.x * rad2, ly + fp.y * rad2, lh + fp.z * rad2 - 1.3 * age2 * age2)
                        if sx2 then
                            add_image("p_dot", sx2, sy2, d2, fsize * 0.55 * (0.7 + 0.5 * fp.h2), sc, aa * 0.45)
                        end
                    end
                end
            end
        end
    end
end

local function tick(dt)
    table.clear(draws)
    camera = nil
    if paused or not vise.native.available() then
        return
    end
    local step = if type(dt) == "number" and dt > 0.0 and dt < 0.25 then dt else 1.0 / 60.0
    now += step
    if not next(states) then
        return
    end
    if now - last_hex_t >= 0.25 then
        last_hex_t = now
        local okp, ped = call("PLAYER::PLAYER_PED_ID", "->h")
        if not okp or type(ped) ~= "string" or #ped ~= 16 then
            return
        end
        local hex = bin_to_hex(ped)
        if hex ~= player_hex then
            player_hex = hex
            table.clear(states)
            return
        end
        -- drop stale states that do not belong to the player
        for k in pairs(states) do
            if k ~= player_hex then
                states[k] = nil
            end
        end
    end
    if not player_hex then
        return
    end
    local st = states[player_hex]
    if not st then
        return
    end
    local okp, ped = call("PLAYER::PLAYER_PED_ID", "->h")
    if not okp or type(ped) ~= "string" or #ped ~= 16 then
        return
    end
    local okcam, cx, cy, cz = call("CAMERA::GET_FINAL_RENDERED_CAM_COORD", "->v3")
    local okfov, fov = call("CAMERA::GET_FINAL_RENDERED_CAM_FOV", "->f32")
    if not okcam or not okfov or type(cx) ~= "number" or type(fov) ~= "number" or fov <= 1.0 or fov >= 179.0 then
        return
    end
    camera = { x = cx, y = cy, z = cz, fov = fov }
    render_state(st, step, ped)
end

vise.on_tick(function(dt)
    local ok, err = pcall(tick, dt)
    if not ok then
        log_error("tick", err)
    end
end)

-- ---------------------------------------------------------------- HUD rendering

local fonts = {}
local function get_font(px)
    local q = math.clamp(math.floor(px / 2.0 + 0.5) * 2, 8, 128)
    local id = fonts[q]
    if id == nil then
        local ok, f = pcall(vise.ui.load_font, FONT_LABEL, q)
        if ok and type(f) == "number" then
            fonts[q] = f
            return f
        end
        fonts[q] = false
        return nil
    end
    if id == false then
        return nil
    end
    return id
end

local function draw_clock(d, w, h, focal, k)
    local ck = d.def
    local cx, cy = d.x * w, d.y * h
    local r = d.r * focal / d.d
    if r < 26.0 then
        return
    end
    if r > h * 0.46 then
        r = h * 0.46
    end
    local a = d.a
    local col = ck.col or { 1.0, 0.84, 0.42 }
    local ncol = ck.num_col or { 1.0, 0.95, 0.78 }
    local hcol = ck.hand_col or { 1.0, 0.94, 0.62 }
    local segs = 60

    -- translucent face for contrast against the world
    vise.ui.draw_rect(cx - r * 0.95, cy - r * 0.95, r * 1.90, r * 1.90, 0.06, 0.045, 0.02, 0.24 * a, r * 0.95)

    local function circle(rad, color, alpha, th)
        local px, py = nil, nil
        for i = 0, segs do
            local ang = i / segs * TWO_PI
            local x, y = cx + math.sin(ang) * rad, cy - math.cos(ang) * rad
            if px then
                vise.ui.draw_line(px, py, x, y, 0, 0, 0, alpha * 0.45 * a, th * k + 2.0 * k)
                vise.ui.draw_line(px, py, x, y, color[1], color[2], color[3], alpha * a, th * k)
            end
            px, py = x, y
        end
    end

    circle(r, col, 0.92, 3.6)
    circle(r * 0.93, col, 0.5, 1.5)
    circle(r * 0.55, col, 0.32, 1.2)

    -- minute / hour ticks
    for i = 0, 59 do
        local ang = i / 60 * TWO_PI
        local major = (i % 5 == 0)
        local r0 = if major then r * 0.835 else r * 0.885
        local r1 = if major then r * 0.965 else r * 0.93
        local sx, sy = math.sin(ang), -math.cos(ang)
        vise.ui.draw_line(
            cx + sx * r0, cy + sy * r0, cx + sx * r1, cy + sy * r1,
            col[1], col[2], col[3], (if major then 0.9 else 0.5) * a, (if major then 2.6 else 1.3) * k
        )
    end

    -- roman numerals
    local fpx = math.max(10.0, r * 0.145)
    local fid = get_font(fpx)
    local pushed = false
    if fid then
        local okp, res = pcall(vise.ui.push_font, fid)
        pushed = okp and res == true
    end
    for i = 1, 12 do
        local ang = i / 12 * TWO_PI
        local rr = r * 0.70
        local x, y = cx + math.sin(ang) * rr, cy - math.cos(ang) * rr
        local s = ROMAN[i]
        local okm, tw, thh = pcall(vise.ui.measure_text, s)
        if okm and type(tw) == "number" and type(thh) == "number" then
            vise.ui.draw_text(x - tw * 0.5 + 1.5 * k, y - thh * 0.5 + 1.5 * k, s, 0, 0, 0, 0.55 * a)
            vise.ui.draw_text(x - tw * 0.5, y - thh * 0.5, s, ncol[1], ncol[2], ncol[3], 0.96 * a)
        end
    end
    if pushed then
        pcall(vise.ui.pop_font)
    end

    -- hands (minute hand fast, hour hand slow, like a real clock)
    local cyc = d.t / math.max(0.5, d.loop or 3.0)
    local min_a = cyc * (tonumber(ck.minute_turns) or 1.0) * TWO_PI
    local hour_a = cyc * (tonumber(ck.hour_turns) or 0.0833) * TWO_PI
    local function hand(ang, len, th, color, alpha)
        local x2, y2 = cx + math.sin(ang) * len, cy - math.cos(ang) * len
        local tx, ty = cx - math.sin(ang) * len * 0.18, cy + math.cos(ang) * len * 0.18
        vise.ui.draw_line(tx + 2.0 * k, ty + 2.0 * k, x2 + 2.0 * k, y2 + 2.0 * k, 0, 0, 0, 0.45 * a, th * k + 1.5 * k)
        vise.ui.draw_line(tx, ty, x2, y2, color[1], color[2], color[3], alpha * a, th * k)
    end
    hand(hour_a, r * 0.50, 6.5, hcol, 0.95)
    hand(min_a, r * 0.80, 4.0, hcol, 0.95)

    -- center jewel and a pulsing outer glint
    local hr = r * 0.075
    vise.ui.draw_rect(cx - hr, cy - hr, hr * 2.0, hr * 2.0, col[1], col[2], col[3], 0.98 * a, hr)
    vise.ui.draw_rect(cx - hr * 0.4, cy - hr * 0.4, hr * 0.8, hr * 0.8, 1, 1, 1, 0.95 * a, hr * 0.4)
    local gl = 0.5 + 0.5 * math.sin(d.t * 3.2)
    vise.ui.draw_rect_outline(cx - r * 1.01, cy - r * 1.01, r * 2.02, r * 2.02, col[1], col[2], col[3], (0.22 + 0.25 * gl) * a, r * 1.01, 1.6 * k)
end

local function hud_draw()
    if paused or #draws == 0 or not camera then
        return
    end
    local ok, w, h = pcall(vise.ui.viewport_size)
    if not ok or type(w) ~= "number" or type(h) ~= "number" or w <= 0 or h <= 0 then
        return
    end
    local k = h / 1080.0
    local focal = h / (2.0 * math.tan(math.rad(camera.fov) * 0.5))
    for _, d in ipairs(draws) do
        if d.k == "l" then
            vise.ui.draw_line(d.x1 * w, d.y1 * h, d.x2 * w, d.y2 * h, d.r, d.g, d.b, d.a, math.max(1.0, d.th * k))
        elseif d.k == "i" then
            local px = d.s * focal / d.d
            if px >= 1.0 and px <= h * 1.7 then
                vise.ui.draw_image(TEX_DIR .. d.tex .. ".png", d.x * w - px * 0.5, d.y * h - px * 0.5, px, px, d.r, d.g, d.b, d.a)
            end
        elseif d.k == "clock" then
            draw_clock(d, w, h, focal, k)
        end
    end
end

vise.ui.on_hud(function()
    local ok, err = pcall(hud_draw)
    if not ok then
        log_error("hud", err)
    end
end)

vise.on_unload(function()
    table.clear(states)
    table.clear(draws)
end)

local count = 0
for _ in pairs(Catalog) do
    count += 1
end
vise.log(TAG .. `ready: HUD visual effects for {count} emotes`)
