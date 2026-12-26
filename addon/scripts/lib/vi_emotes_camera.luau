-- VI Emotes 0.3.8: the dance camera. ORBIT goes slowly around you, FRONT looks at your face. You can still look
-- around: its angle follows the game's own camera underneath. Any failure gives the picture back to the game.
local K = { mode = "OFF", on = false }
local cam, bad, w, ang, last_rz, dist, eye_z = nil, false, 0, 0, nil, 3.2, nil
local hitb, posb, norb, entb = buffer.create(16), buffer.create(16), buffer.create(16), buffer.create(16)
local fails = 0
local function call(name, sig, ...)
    local r = table.pack(pcall(vise.native.call, name, sig, ...))
    if not r[1] then
        fails += 1
        if fails >= 6 and not bad then
            bad = true
            vise.log("[VI Emotes] dance camera off: " .. string.sub(tostring(r[2]), 1, 160))
        end
        return nil
    end
    return table.unpack(r, 2, r.n)
end
local function fin(...)
    for i = 1, select("#", ...) do
        local v = select(i, ...)
        if type(v) ~= "number" or v - v ~= 0 then return false end
    end
    return true
end
function K.stop()
    if cam then
        call("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, false, 0, true, false, 0)
        call("CAMERA::SET_CAM_ACTIVE", "i32,b->", cam, false)
        call("CAMERA::DESTROY_CAM", "i32,b->", cam, false)
    end
    cam, w, K.on, last_rz, eye_z = nil, 0, false, nil, nil
end
local function wrap(a) return (a + math.pi) % (2 * math.pi) - math.pi end
local function free_way(x, y, z, ex, ey, ez, ped) -- 0..1 of the way until a wall
    local h = call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32", x, y, z, ex, ey, ez, 17, ped, 7)
    if type(h) ~= "number" or h == 0 then return 1 end
    buffer.fill(hitb, 0, 0)
    if call("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->i32", h, hitb, posb, norb, entb, false) ~= 2 or buffer.readi32(hitb, 0) == 0 then return 1 end
    local hx, hy, hz = buffer.readf32(posb, 0), buffer.readf32(posb, 4), buffer.readf32(posb, 8)
    if not fin(hx, hy, hz) then return 1 end
    local full = math.sqrt((ex - x) ^ 2 + (ey - y) ^ 2 + (ez - z) ^ 2)
    return math.clamp((math.sqrt((hx - x) ^ 2 + (hy - y) ^ 2 + (hz - z) ^ 2) - 0.25) / math.max(0.1, full), 0.15, 1)
end
-- x, y, z: the character. want: an emote plays and nothing else is on the screen
function K.tick(ped, x, y, z, want, dt)
    if bad then
        if cam then K.stop() end
        return
    end
    want = want and K.mode ~= "OFF"
    if not want and not cam then return end
    local gx, gy, gz = call("CAMERA::GET_GAMEPLAY_CAM_COORD", "->v3")
    local rx, _, rz = call("CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", 2) -- radians
    local fov = call("CAMERA::GET_GAMEPLAY_CAM_FOV", "->f32")
    if not fin(gx, gy, gz, rx, rz) then K.stop() return end
    if not fin(fov) or fov < 15 or fov > 110 then fov = 50 end
    if not cam then
        local h = call("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32", vise.joaat("DEFAULT_SCRIPTED_CAMERA"), gx, gy, gz, rx, 0, rz, fov, true, 2)
        if type(h) ~= "number" or h == 0 or h == -1 then
            bad = true
            vise.log("[VI Emotes] dance camera could not be made, the game's camera stays")
            return
        end
        cam, K.on, w, last_rz = h, true, 0, rz
        ang = if K.mode == "FRONT" then wrap(call("ENTITY::GET_ENTITY_HEADING", "h->f32", ped) or rz) + math.pi else rz
        call("CAMERA::SET_CAM_ACTIVE", "i32,b->", cam, true)
        call("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, false, 0, true, false, 0)
    end
    w = math.clamp(w + (if want then dt / (if K.mode == "FRONT" then 1.1 else 0.7) else -dt / 0.45), 0, 1)
    if not want and w <= 0 then K.stop() return end
    ang += wrap(rz - (last_rz or rz)) + (if K.mode == "ORBIT" then 0.22 * dt else 0) -- the mouse turns it further
    last_rz = rz
    eye_z = if eye_z then eye_z + (z - eye_z) * (1 - math.exp(-5 * dt)) else z -- jumps of the dance do not shake it
    local pitch = math.clamp(rx, -0.7, 0.45)
    local tx, ty, tz = x, y, eye_z + 0.15
    local c = math.cos(pitch)
    local ex, ey, ez = tx + math.sin(ang) * c * dist, ty - math.cos(ang) * c * dist, tz - math.sin(pitch) * dist + 0.25
    local f = free_way(tx, ty, tz, ex, ey, ez, ped)
    ex, ey, ez = tx + (ex - tx) * f, ty + (ey - ty) * f, tz + (ez - tz) * f
    local e = w * w * (3 - 2 * w)
    -- travels around the character on its way from and to the game's camera, never through it
    local yaw = rz + wrap(ang - rz) * e
    local p2 = math.atan2(tz - ez, math.max(0.1, math.sqrt((tx - ex) ^ 2 + (ty - ey) ^ 2)))
    local gd = math.sqrt((gx - tx) ^ 2 + (gy - ty) ^ 2)
    local ed = math.sqrt((ex - tx) ^ 2 + (ey - ty) ^ 2)
    local d = gd + (ed - gd) * e
    local ga = math.atan2(gx - tx, -(gy - ty)) -- where the game's camera stands around the character
    local at = ga + wrap(ang - ga) * e
    local cx, cy, cz = tx + math.sin(at) * d, ty - math.cos(at) * d, gz + (ez - gz) * e
    call("CAMERA::SET_CAM_COORD", "i32,v3,b->", cam, cx, cy, cz, false)
    call("CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", cam, rx + (p2 - rx) * e, 0, wrap(yaw), 2, false)
    call("CAMERA::SET_CAM_FOV", "i32,f32->", cam, fov + (46 - fov) * e)
end
return K
