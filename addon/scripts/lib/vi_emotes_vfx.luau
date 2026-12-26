-- Particle effects for emotes (player only). Particles live in the world, are projected to the
-- screen in the script tick and drawn as HUD sprites. Budget: MAX_LIVE particles, 3-9 native calls per
-- tick while an effect runs, none otherwise. Drawn on the HUD, so walls do not hide them.
local Cat = require("vi_emotes_vfx_catalog")
local DIR = "vi_emotes/vfx/"
local TAG = "[VI VFX] "
local MAX_LIVE = 120
local MAX_DIST = 40

local M = {}
local on, paused = true, false
local pending = {}      -- ped hex -> emote id, from "play" events
local active = nil      -- { hex, ped, id, list, t, bones }
local parts = {}        -- live particles
local draws, draw_n = {}, 0
local CORE = { 1, 1, 1 }
local PATHS = {}        -- [tex] = path, or list of paths for sprites with variants
local cam = nil

local function call(n, s, ...) return pcall(vise.native.call, n, s, ...) end
local function finite(n) return type(n) == "number" and n == n and math.abs(n) < 1e9 end
local function rnd(a, b) return a + (b - a) * math.random() end

local function key_of(id)
    local s = string.gsub(id, "^fn_", "")
    return (string.gsub(s, "_%x%x%x%x%x%x%x%x$", ""))
end
-- preset name of an emote id; clip variants (_move, _wait, _j1 ...) use their emote's effect
M.budget = 1 -- 0.4 .. 1: the FPS booster lowers it
function M.preset_of(id)
    if type(id) ~= "string" then return nil end
    local hit = Cat.by_name[key_of(id)]
    if hit then return hit end
    local base = string.match(id, "^(.+)_[^_]+$")
    return if base then Cat.by_name[key_of(base)] else nil
end
function M.has(id) return M.preset_of(id) ~= nil end

for _, list in Cat.presets do
    for _, e in list do
        if e.tex and not PATHS[e.tex] then
            if e.n then
                PATHS[e.tex] = {}
                for i = 1, e.n do PATHS[e.tex][i] = DIR .. e.tex .. "_" .. i .. ".png" end
                if type(e.core) == "string" then
                    PATHS[e.core] = {}
                    for i = 1, e.n do PATHS[e.core][i] = DIR .. e.core .. "_" .. i .. ".png" end
                end
            else
                PATHS[e.tex] = DIR .. e.tex .. ".png"
            end
        end
    end
end

-- ------------------------------------------------------------------ anchors
local BONES = {
    head = { "SKEL_Head" }, chest = { "SKEL_Spine3" }, hand_l = { "SKEL_L_Hand" }, hand_r = { "SKEL_R_Hand" },
    foot_l = { "SKEL_L_Foot" }, foot_r = { "SKEL_R_Foot" },
}
local function bone(st, which)
    local seen = st.pos[which]
    if seen ~= nil then return seen or nil end
    st.pos[which] = false
    local index = st.bones[which]
    if index == nil then
        local ok, n = call("PED::GET_PED_BONE_INDEX", "h,u32->i32", st.ped, vise.joaat(BONES[which][1]))
        index = if ok and type(n) == "number" and n >= 0 then n else false
        st.bones[which] = index
    end
    if not index then return nil end
    local ok, x, y, z = call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", st.ped, index)
    if ok and finite(x) and finite(y) and finite(z) then
        st.pos[which] = { x, y, z }
        return st.pos[which]
    end
    return nil
end
-- the ped's own position (capsule centre, about 1 m over the floor)
local function centre(st)
    if st.pos.centre == nil then
        local ok, x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", st.ped, true)
        st.pos.centre = if ok and finite(x) and finite(y) and finite(z) then { x, y, z } else false
    end
    return st.pos.centre or nil
end
local function anchor(st, at)
    if at == "hands" then at = if math.random() < .5 then "hand_l" else "hand_r" end
    if at == "feet" then at = if math.random() < .5 then "foot_l" else "foot_r" end
    if BONES[at] then
        local p = bone(st, at)
        if p then return p end
    end
    local c = centre(st)
    if not c then return nil end
    local dz = if at == "above" then 1.9 elseif at == "root" or at == "foot_l" or at == "foot_r" then -1.0
        elseif at == "head" then .65 elseif at == "chest" then .3 else 0
    return { c[1], c[2], c[3] + dz }
end

-- ------------------------------------------------------------------ particles
local function spawn(st, e, sx, sy, sz)
    if #parts >= MAX_LIVE * M.budget then return end
    local at = e.at
    if at == "hands" then at = if math.random() < .5 then "hand_l" else "hand_r" end
    if at == "feet" then at = if math.random() < .5 then "foot_l" else "foot_r" end
    local p = anchor(st, at)
    if not p then return end
    local x, y, z = p[1], p[2], p[3]
    local off = e.off
    if off then x += off[1]; y += off[2]; z += off[3] end
    if sx then x += sx; y += sy; z += sz end
    local cx, cy = x, y
    local a, r = math.random() * 2 * math.pi, e.r or 0
    local dx, dy, dz = math.cos(a), math.sin(a), 0
    if e.shape == "ring" then
        x += dx * r; y += dy * r
    elseif e.shape == "disc" then
        local q = r * math.sqrt(math.random())
        x += dx * q; y += dy * q
    else
        dz = rnd(-1, 1)
        local f = math.sqrt(math.max(0, 1 - dz * dz))
        dx *= f; dy *= f
        local q = r * math.random() ^ (1 / 3)
        x += dx * q; y += dy * q; z += dz * q
    end
    local v, k, o = e.vel, e.rnd or 0, e.out or 0
    local col = e.col[math.random(#e.col)]
    local s = rnd(.8, 1.2)
    parts[#parts + 1] = {
        e = e, x = x, y = y, z = z, cx = cx, cy = cy, ang = a, r = r,
        vx = (if v then v[1] else 0) + dx * o + rnd(-k, k), vy = (if v then v[2] else 0) + dy * o + rnd(-k, k),
        vz = (if v then v[3] else 0) + dz * o + rnd(-k, k),
        t = 0, life = rnd(e.life[1], e.life[2]), s0 = e.size[1] * s, s1 = e.size[2] * s, col = col,
        ax = if e.stick then x - p[1] else nil, ay = y - p[2], az = z - p[3], at = at, -- stays with the body part
        ph = math.random() * 6.28, tex = if e.n then math.random(e.n) else 0,
    }
end

local function emit(st, dt)
    for i, e in st.list do
        local s = st.em[i]
        if e.trail or st.t < (e.delay or 0) then continue end
        if e.burst then
            s.next -= dt
            if s.next <= 0 then
                s.next = e.every
                -- one burst starts from one point
                local k = e.scatter or 0
                local bx, by, bz = rnd(-k, k), rnd(-k, k), rnd(-k, k) * .4
                for _ = 1, e.burst do spawn(st, e, bx, by, bz) end
            end
        else
            s.acc = math.min(s.acc + e.rate * dt, 6)
            while s.acc >= 1 do
                s.acc -= 1
                spawn(st, e)
            end
        end
    end
end

local function move(dt, st)
    local n = 0
    for i = 1, #parts do
        local p = parts[i]
        p.t += dt
        if p.t < p.life then
            local e = p.e
            p.vz += (e.grav or 0) * dt
            if e.drag then
                local k = math.max(0, 1 - e.drag * dt)
                p.vx *= k; p.vy *= k; p.vz *= k
            end
            p.z += p.vz * dt
            local q = if p.ax and st then anchor(st, p.at) else nil
            if q then
                p.ax += p.vx * dt; p.ay += p.vy * dt; p.az += p.vz * dt
                p.x, p.y, p.z = q[1] + p.ax, q[2] + p.ay, q[3] + p.az
            elseif e.swirl then
                p.ang += e.swirl * dt
                p.x = p.cx + math.cos(p.ang) * p.r
                p.y = p.cy + math.sin(p.ang) * p.r
            else
                p.x += p.vx * dt; p.y += p.vy * dt
            end
            n += 1
            parts[n] = p
        end
    end
    for i = #parts, n + 1, -1 do parts[i] = nil end
end

-- ------------------------------------------------------------------ projection
-- One camera read per tick instead of one native per particle. Whether the build reports the camera
-- angles in degrees or radians, and the field of view as vertical or horizontal, is measured against
-- the game's own GET_SCREEN_COORD_FROM_WORLD_COORD twice a second. If nothing fits, that native is
-- used for every particle (fewer of them are shown then).
local ux, uy = buffer.create(4), buffer.create(4)
local err = { 0, 0, 0, 0 }
local model, check_t, tried = nil, 0, 0

local function native_xy(x, y, z)
    buffer.writef32(ux, 0, -1); buffer.writef32(uy, 0, -1)
    local ok, vis = call("GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", "v3,buf,buf->b", x, y, z, ux, uy)
    if not ok or vis == false or vis == 0 then return nil end
    local sx, sy = buffer.readf32(ux, 0), buffer.readf32(uy, 0)
    if not finite(sx) or not finite(sy) or sx < 0 or sx > 1 or sy < 0 or sy > 1 then return nil end
    return sx, sy
end

local function basis(c, m, aspect)
    local k = if m == 1 or m == 3 then math.pi / 180 else 1
    local p, r, y = c.rx * k, c.ry * k, c.rz * k
    local cy, sy, cp, sp, cr, sr = math.cos(y), math.sin(y), math.cos(p), math.sin(p), math.cos(r), math.sin(r)
    local rx, ry = cy, sy
    local ax, ay, az = sy * sp, -cy * sp, cp
    local half = math.tan(math.rad(c.fov) * .5)
    if m >= 3 then half /= aspect end -- the field of view was horizontal
    return {
        fx = -sy * cp, fy = cy * cp, fz = sp,
        rx = rx * cr - ax * sr, ry = ry * cr - ay * sr, rz = -az * sr,
        ux = ax * cr + rx * sr, uy = ay * cr + ry * sr, uz = az * cr,
        k = 1 / (2 * half), aspect = aspect,
    }
end
local function project(c, b, x, y, z)
    local dx, dy, dz = x - c.x, y - c.y, z - c.z
    local d = dx * b.fx + dy * b.fy + dz * b.fz
    if d < .3 then return nil end
    return .5 + (dx * b.rx + dy * b.ry + dz * b.rz) * b.k / (d * b.aspect), .5 - (dx * b.ux + dy * b.uy + dz * b.uz) * b.k / d, d
end

local function read_camera()
    local a, x, y, z = call("CAMERA::GET_FINAL_RENDERED_CAM_COORD", "->v3")
    local b, rx, ry, rz = call("CAMERA::GET_FINAL_RENDERED_CAM_ROT", "i32->v3", 2)
    local f, fov = call("CAMERA::GET_FINAL_RENDERED_CAM_FOV", "->f32")
    if not (a and b and f and finite(x) and finite(y) and finite(z) and finite(rx) and finite(ry) and finite(rz) and finite(fov)) then
        return nil
    end
    if fov <= 1 or fov >= 179 then return nil end
    return { x = x, y = y, z = z, rx = rx, ry = ry, rz = rz, fov = fov }
end

local function calibrate(c, st, aspect)
    local p = centre(st)
    if not p then return end
    local got = 0
    local add = { 0, 0, 0, 0 }
    for _, o in { -.8, .8 } do
        local sx, sy = native_xy(p[1], p[2], p[3] + o)
        if sx then
            got += 1
            for m = 1, 4 do
                local x, y = project(c, basis(c, m, aspect), p[1], p[2], p[3] + o)
                add[m] += if x then math.min(1, math.abs(x - sx) + math.abs(y - sy)) else 1
            end
        end
    end
    if got < 2 then return end
    tried += 1
    local best = 1
    for m = 1, 4 do
        err[m] = err[m] * .6 + add[m] * .4
        if err[m] < err[best] then best = m end
    end
    local fits = err[best] < .06
    if tried == 1 then
        vise.log(TAG .. string.format("projection: %s (error %.3f)", if fits then ({ "degrees", "radians", "degrees, horizontal fov", "radians, horizontal fov" })[best] else "native fallback", err[best]))
    end
    model = if fits then best else 0
end

local function build_draws(st)
    draw_n = 0
    if #parts == 0 then return end
    local okv, w, h = pcall(vise.ui.viewport_size)
    if not okv or not finite(w) or not finite(h) or w <= 0 or h <= 0 then return end
    local c = read_camera()
    if not c then return end
    if st and (model == nil or check_t <= 0) then
        check_t = .5
        calibrate(c, st, w / h)
    end
    local b = basis(c, if model and model > 0 then model else 1, w / h)
    local use_native = model == nil or model == 0
    local elev = math.clamp(math.abs(b.fz), .10, 1) -- how much a ring on the ground is seen from above
    local function put(path, x, y, z, size, asp, lift, alpha, col)
        if draw_n >= (if use_native then 24 else 200) then return end
        local sx, sy, d
        if use_native then
            sx, sy = native_xy(x, y, z)
            d = math.sqrt((x - c.x) ^ 2 + (y - c.y) ^ 2 + (z - c.z) ^ 2)
        else
            sx, sy, d = project(c, b, x, y, z)
        end
        if not sx or d <= .6 or d >= MAX_DIST or sx < -.2 or sx > 1.2 or sy < -.2 or sy > 1.2 then return end
        size *= b.k * h / d
        -- close to the lens it thins out instead of filling the screen
        alpha *= math.clamp((d - .6) / .8, 0, 1)
        if size < 1 or alpha <= .01 then return end
        size = math.min(size, h * .8)
        draw_n += 1
        local q = draws[draw_n]
        if not q then q = {}; draws[draw_n] = q end
        local sh = size * asp
        q.path = path
        q.x, q.y, q.w, q.h, q.a, q.col = sx * w - size * .5, sy * h - sh * (.5 + lift), size, sh, math.min(1, alpha), col
    end
    -- glows and rings first, solid shapes over them, white cores on top
    for lay = 0, 2 do
        if lay == 1 and st and st.trails then
            for _, tr in st.trails do
                local e, H = tr.e, tr.hist
                local steps = 12
                for i = steps, 1, -1 do
                    -- where the hand was i * 25 ms ago
                    local want, p = i * .025, nil
                    for j = 2, #H do
                        if H[j].t >= want then
                            local A, B = H[j - 1], H[j]
                            local f = (want - A.t) / math.max(1e-4, B.t - A.t)
                            p = { A.x + (B.x - A.x) * f, A.y + (B.y - A.y) * f, A.z + (B.z - A.z) * f }
                            break
                        end
                    end
                    if p then
                        local k = 1 - i / (steps + 1)
                        local col = e.col[math.floor((tr.n + i * .5) % #e.col) + 1]
                        put(DIR .. "soft.png", p[1], p[2], p[3], e.size[1] * (.35 + .65 * k), 1, 0, e.a * k, col)
                        if i <= 8 then put(DIR .. "core.png", p[1], p[2], p[3], e.size[1] * .42 * k, 1, 0, .85 * k, CORE) end
                    end
                end
            end
        end
        for i = 1, #parts do
            local p = parts[i]
            local e = p.e
            if (e.lay or 1) == lay then
                local x, y = p.x, p.y
                if e.sway then
                    x += math.sin(p.t * 3.1 + p.ph) * e.sway
                    y += math.cos(p.t * 2.3 + p.ph) * e.sway
                end
                local u = p.t / p.life
                local g = if e.grow then 1 - (1 - u) ^ 3 else u
                -- in quickly, out softly; a flash is brightest at once
                local alpha = e.a * (if e.flash then (1 - u) ^ 1.5 else math.min(1, u * 8) * math.min(1, (1 - u) * 2.5))
                if e.pulse then alpha *= .75 + .25 * math.sin(p.t * e.pulse + p.ph) end
                local col = p.col
                local R = e.ramp
                if R then -- colours over its life
                    local q = u * (#R - 1)
                    local j = math.min(#R - 1, math.floor(q) + 1)
                    local A, B, f = R[j], R[j + 1], q - (j - 1)
                    col = { A[1] + (B[1] - A[1]) * f, A[2] + (B[2] - A[2]) * f, A[3] + (B[3] - A[3]) * f }
                end
                local tex = p.tex
                if e.n and e.flip then tex = (tex + math.floor(p.t * e.flip)) % e.n + 1 end
                local path = if e.n then PATHS[e.tex][tex] else PATHS[e.tex]
                put(path, x, y, p.z, p.s0 + (p.s1 - p.s0) * g, if e.flat then elev else e.asp or 1, if e.base then .42 else 0, alpha, col)
                if e.core then -- the same shape again, smaller and white: reads as light
                    put(if e.core == true then path else PATHS[e.core][tex], x, y, p.z, (p.s0 + (p.s1 - p.s0) * g) * (if e.core == true then .5 else 1), e.asp or 1, 0, alpha, CORE)
                end
            end
        end
    end
end

-- hand (foot, head) trails: the last 0.35 s of the way it took
local function track(st, dt)
    if not st.trails then return end
    for _, tr in st.trails do
        local H = tr.hist
        for i = 1, #H do H[i].t += dt end
        while #H > 0 and H[#H].t > .4 do table.remove(H) end
        local p = anchor(st, tr.at)
        if p then table.insert(H, 1, { x = p[1], y = p[2], z = p[3], t = 0 }) end
        tr.n = (tr.n + dt * 3) % 64
    end
end

-- ------------------------------------------------------------------ events
local function clear()
    active = nil
    table.clear(pending)
    table.clear(parts)
    draw_n = 0
end
vise.events.on("vi_emotes:pose", function(msg)
    if type(msg) ~= "table" then return end
    if msg.cmd == "fx" then
        on = msg.on ~= "0"
        if not on then clear() end
    elseif msg.cmd == "stop" then
        -- no new particles; the ones in the air finish
        if not msg.ped then
            active = nil
            table.clear(pending)
        else
            pending[msg.ped] = nil
            if active and active.hex == msg.ped then active = nil end
        end
    elseif msg.cmd == "play" and on and msg.sync ~= "1" and type(msg.ped) == "string" and type(msg.clip) == "string" then
        pending[msg.ped] = msg.clip
    end
end)
vise.events.on("vi_emotes:pose_status", function(msg)
    if type(msg) == "table" and msg.cmd == "paused" then paused = msg.value == "1" end
end)

local function start(ped, hex, clip)
    local preset = M.preset_of(clip)
    if active and active.hex == hex and active.preset == preset then return end -- walk <-> dance clip
    active = nil
    if not preset then return end
    local st = { hex = hex, ped = ped, preset = preset, list = Cat.presets[preset], t = 0, bones = {}, pos = {}, em = {} }
    for i, e in st.list do
        st.em[i] = { acc = 0, next = 0 }
        if e.trail then
            st.trails = st.trails or {}
            for _, at in e.trail do table.insert(st.trails, { e = e, at = at, hist = {}, n = 0 }) end
        end
    end
    active = st
    vise.log(TAG .. "effect: " .. preset)
end

local failed = false
local function tick(dt)
    if next(pending) then
        local ok, ped = call("PLAYER::PLAYER_PED_ID", "->h")
        if ok and vise.native.handle_valid(ped) then
            local hex = string.gsub(ped, ".", function(c) return string.format("%02x", string.byte(c)) end)
            local clip = pending[hex]
            if clip then start(ped, hex, clip) end
        end
        table.clear(pending)
    end
    if active and not vise.native.handle_valid(active.ped) then active = nil end
    if not active and #parts == 0 then
        draw_n = 0
        return
    end
    check_t -= dt
    if active then table.clear(active.pos) end -- bones are read once a tick, for everything
    move(dt, active)
    if active then
        active.t += dt
        emit(active, dt)
        track(active, dt)
    end
    build_draws(active)
end
vise.on_tick(function(dt)
    if failed or not on or not vise.native.available() then return end
    if paused then
        draw_n = 0
        return
    end
    -- effects are decoration: an error switches them off and never touches the emotes
    local ok, e = pcall(tick, math.clamp(dt, 0, .1))
    if not ok then
        failed = true
        clear()
        vise.log(TAG .. "switched off: " .. string.sub(tostring(e), 1, 200))
    end
end)
vise.ui.on_hud(function()
    if failed or paused or not on then return end
    for i = 1, draw_n do
        local q = draws[i]
        local c = q.col
        pcall(vise.ui.draw_image, q.path, q.x, q.y, q.w, q.h, c[1], c[2], c[3], q.a)
    end
end)
vise.on_unload(clear)

M._project, M._basis = project, basis
return M
