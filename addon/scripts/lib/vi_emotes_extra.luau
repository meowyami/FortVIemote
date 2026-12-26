-- VI Emotes extras: the FPS booster. Runs in the main script's worker tick; the main script hands over
-- its native-call helper in M.attach(). An error switches only the booster off.
local M = { boost = "AUTO" }
local D: any = nil -- helpers of vi_emotes.luau

local function call(n, s, ...) return D.call(n, s, ...) end
local function log(t) vise.log("[VI Emotes] " .. t) end

-- ------------------------------------------------------------------ FPS booster
-- Thins out traffic and pedestrians that the game would still spawn, and pulls detail distances in a
-- little. OFF / LIGHT / STRONG are fixed; AUTO moves between 0 and full by the measured frame rate and
-- gives up for a while when it brings nothing (frame limit, or the graphics card is the bottleneck).
M.BOOST_MODES = { "OFF", "AUTO", "LIGHT", "STRONG" }
M.level = 0
M.fps = 0
M.target = 60
local ema, eval_t, full_t, rest_t, base_fps, rest_len = nil, 0, 0, 0, nil, 300

function M.boost_label()
    return if M.boost == "AUTO" then `AUTO {math.floor(M.level * 100 + .5)}%` else M.boost
end

local function auto_step(dt)
    eval_t += dt
    if rest_t > 0 then rest_t -= dt; M.level = math.max(0, M.level - dt * .2); return end
    if eval_t < 1 or not ema then return end
    eval_t = 0
    local fps = 1 / ema
    if fps < M.target - 5 then
        if M.level == 0 then base_fps = fps end
        M.level = math.min(1, M.level + .1)
    elseif fps > M.target + 5 or M.level < .05 then
        M.level = math.max(0, M.level - .05)
    elseif fps > M.target - 1.5 then
        M.level = math.max(0, M.level - .01) -- frame limit at the target: feel for how little is enough
    end
    if M.level >= 1 then
        full_t += 1
        if full_t >= 45 and base_fps and fps < base_fps * 1.06 then
            full_t, rest_t = 0, rest_len
            log(string.format("FPS booster: no gain here (%.0f -> %.0f fps), pausing it for %d minutes", base_fps, fps, rest_len / 60))
            rest_len = math.min(3600, rest_len * 2)
        end
    else
        full_t = 0
    end
end

function M.frame(dt, raw, crowd)
    if raw > 0 and raw < .25 then
        ema = if ema then ema + (raw - ema) * .04 else raw
        M.fps = 1 / ema
    end
    if M.boost == "AUTO" then
        auto_step(dt)
    else
        M.level = if M.boost == "STRONG" then 1 elseif M.boost == "LIGHT" then .5 else 0
    end
    local L = M.level
    if L <= .01 then return end
    local cars = 1 - .6 * L
    call("VEHICLE::SET_VEHICLE_DENSITY_MULTIPLIER_THIS_FRAME", "f32->", cars)
    call("VEHICLE::SET_RANDOM_VEHICLE_DENSITY_MULTIPLIER_THIS_FRAME", "f32->", cars)
    call("VEHICLE::SET_PARKED_VEHICLE_DENSITY_MULTIPLIER_THIS_FRAME", "f32->", 1 - .5 * L)
    if not crowd then -- dancing crowds keep their people
        call("PED::SET_PED_DENSITY_MULTIPLIER_THIS_FRAME", "f32->", 1 - .5 * L)
        call("PED::SET_SCENARIO_PED_DENSITY_MULTIPLIER_THIS_FRAME", "f32->", 1 - .4 * L)
    end
    if L > .3 then call("STREAMING::OVERRIDE_LODSCALE_THIS_FRAME", "f32->", 1 - .2 * L) end
end

-- ------------------------------------------------------------------ glue
local dead = false
function M.attach(d) D = d end
function M.boost_tick(dt, raw, crowd)
    if dead then return end
    local ok, err = pcall(M.frame, dt, raw, crowd)
    if not ok then
        dead, M.level = true, 0
        log("FPS booster switched off: " .. string.sub(tostring(err), 1, 200))
    end
end
return M
