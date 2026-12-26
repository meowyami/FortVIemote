-- Which emotes get which particle effect. Names are emote ids without the "fn_" prefix and the
-- 8-digit hash. The effects are our own (original art in scripts/vi_emotes/vfx), modelled on the
-- theme of each emote; they are not the original game's particle files.
--
-- Emitter fields: tex, n (sprite variants tex_1..tex_n), flip (variants play as an animation, per second),
--   at (body anchor), stick (moves with it), off (metres), rate (per second) or burst + every (s), delay,
--   shape ("point" | "ring" | "disc" | "ball"), r (metres), vel, rnd (m/s), out (m/s away from the
--   anchor), grav, drag, life, size {start, end}, grow (size eases out), col (colours, one per particle),
--   ramp (colours over the life), a (alpha), flash (brightest at once), pulse, swirl (rad/s), sway,
--   asp (height / width), flat (lies on the ground), base (stands on its lower edge), lay (0 behind,
--   1 middle, 2 front), core (white middle: true, or a sprite).  trail = { anchors }: a light trail.
local WHITE = { { 1, 1, 1 } }
local PARTY = { { 1, .22, .35 }, { 1, .80, .10 }, { .20, .95, .45 }, { .15, .65, 1 }, { .80, .30, 1 } }
local GOLD, FIRE = { { 1, .78, .18 }, { 1, .90, .45 } }, { { 1, .55, .10 }, { 1, .32, .05 } }
local BLUE, CYAN = { { .15, .50, 1 }, { .40, .78, 1 } }, { { .05, .90, .95 }, { .45, 1, 1 } }
local PURPLE, GREEN = { { .58, .15, 1 }, { .85, .45, 1 } }, { { .20, 1, .30 }, { .65, 1, .30 } }
local RED, PINK = { { 1, .08, .12 }, { 1, .35, .25 } }, { { 1, .20, .50 }, { 1, .45, .70 }, { 1, .12, .30 } }
local DARK, ICE = { { .20, .04, .36 }, { .32, .08, .48 }, { .07, .03, .13 } }, { { .45, .80, 1 }, { .80, .95, 1 } }
local HANDS = { "hand_l", "hand_r" }

local function X(e, x) for k, v in x or {} do e[k] = v end return e end
-- fire: fire | fireb (blue) | fireg (gold) | firep (purple)
local function flame(at, rate, r, s, tex, x)
    return X({ tex = tex or "fire", n = 8, flip = 16, at = at, rate = rate, shape = "disc", r = r, vel = { 0, 0, .35 }, rnd = .08, life = { .35, .65 }, size = { s, s * .55 }, col = WHITE, a = .95, base = true, sway = .03 }, x)
end
local function embers(at, rate, col, x)
    return X({ tex = "core", at = at, rate = rate, shape = "disc", r = .45, vel = { 0, 0, 1.2 }, rnd = .4, life = { .6, 1.2 }, size = { .075, .02 }, col = col or FIRE, a = 1, sway = .14, core = true, lay = 2 }, x)
end
local function halo(col, a, x) -- a rim of light around the body
    return X({ tex = "halo", at = "root", off = { 0, 0, 1.02 }, stick = true, rate = 5, life = { .45, .6 }, size = { 1.30, 1.55 }, asp = 1.62, col = col, a = (a or .55) * .72, lay = 0 }, x)
end
local function glow(at, s, col, a, x)
    return X({ tex = "soft", at = at, stick = true, rate = 9, life = { .25, .35 }, size = { s, s * .85 }, col = col, a = a or .5, lay = 0 }, x)
end
local function orb(at, s, col, x) -- a ball of light that stays in the hand
    return X({ tex = "soft", at = at, stick = true, rate = 26, r = .01, life = { .14, .22 }, size = { s, s * .8 }, col = col, a = .65, lay = 1, core = true }, x)
end
local function trail(col, s, at, a) return { trail = at or HANDS, col = col, size = { s or .20 }, a = a or .55 } end
local function sparks(at, rate, col, s, x)
    return X({ tex = "spark", at = at, rate = rate, shape = "ball", r = .10, rnd = .35, life = { .3, .7 }, size = { (s or .16) * 1.3, .04 }, col = col, a = 1, core = true, lay = 2 }, x)
end
local function ring(col, every, s, x) -- a wave running over the ground
    return X({ tex = "ring", at = "root", off = { 0, 0, .04 }, burst = 1, every = every, life = { .55, .6 }, size = { .3, s or 2.6 }, grow = true, col = col, a = .9, flash = true, flat = true, lay = 0 }, x)
end
local function pool(col, s, a) -- light on the ground
    return { tex = "soft", at = "root", off = { 0, 0, .03 }, stick = true, rate = 8, life = { .3, .4 }, size = { s or 2, s or 2 }, col = col, a = a or .5, flat = true, lay = 0 }
end
local function beams(rate, col, x) -- streaks of light rising around the body
    return X({ tex = "beam", at = "root", off = { 0, 0, .35 }, rate = rate, shape = "ring", r = .55, vel = { 0, 0, 1.9 }, life = { .35, .6 }, size = { .16, .10 }, asp = 4.5, col = col, a = .8, lay = 1 }, x)
end
local function boom(at, every, s, col, x) -- burst of rays
    return X({ tex = "burst", at = at, burst = 1, every = every, life = { .22, .3 }, size = { s * .5, s }, grow = true, col = col, a = 1, flash = true, lay = 1 }, x)
end
local function fall(tex, n, rate, s, col, grav, x)
    return X({ tex = tex, n = n, at = "root", off = { 0, 0, 2.3 }, rate = rate, shape = "disc", r = 1.3, vel = { 0, 0, -.8 }, rnd = .12, grav = grav or 0, life = { 2.2, 3.0 }, size = { s, s }, col = col, a = 1, sway = .16 }, x)
end
local function pop(tex, n, burst, every, at, s, col, x)
    return X({ tex = tex, n = n, at = at, burst = burst, every = every, out = 1.9, rnd = .6, grav = -2.2, drag = 1.2, life = { .8, 1.5 }, size = { s, s * .5 }, col = col, a = 1, lay = 2 }, x)
end
local function smoke(at, rate, s, col, a, x)
    return X({ tex = "smoke", n = 4, at = at, rate = rate, shape = "disc", r = .3, vel = { 0, 0, .32 }, rnd = .12, life = { .9, 1.6 }, size = { s * .45, s }, grow = true, col = col, a = a or .4, lay = 0 }, x)
end
local function rise(tex, n, rate, s, col, x)
    return X({ tex = tex, n = n, at = "chest", off = { 0, 0, -.1 }, rate = rate, shape = "ring", r = .6, vel = { 0, 0, .75 }, rnd = .1, life = { 1.1, 1.8 }, size = { s * .5, s }, grow = true, col = col, a = 1, sway = .14 }, x)
end
local function helix(tex, rate, s, col, x)
    return X({ tex = tex, at = "root", off = { 0, 0, .05 }, rate = rate, shape = "ring", r = .7, vel = { 0, 0, 1.0 }, life = { 1.4, 1.9 }, size = { s, s * .4 }, col = col, a = 1, swirl = 4.2, core = true, lay = 1 }, x)
end
local function bolts(at, rate, s, col, r, x)
    return X({ tex = "bolt", n = 5, at = at, rate = rate, shape = "ball", r = r or .4, life = { .08, .16 }, size = { s, s * 1.08 }, col = col, a = 1, flash = true, core = "boltc", lay = 2 }, x)
end

local P = {
    fire = { pool({ { 1, .42, .08 } }, 2.4, .6), flame("root", 20, .55, .80), flame("feet", 12, .15, .55), embers("root", 14) },
    phoenix = { halo({ { 1, .42, .08 } }, .55), flame("hands", 26, .06, .50), flame("root", 12, .5, .75), trail({ { 1, .5, .1 }, { 1, .75, .2 } }, .30), embers("chest", 16), ring({ { 1, .5, .1 } }, 2.4) },
    fire_hands = { flame("hands", 34, .05, .42), trail({ { 1, .45, .08 }, { 1, .7, .2 } }, .28), glow("hands", .8, { { 1, .4, .08 } }, .5), embers("hands", 14, nil, { r = .1 }) },
    white_fire = { pool({ { .25, .55, 1 } }, 2.4, .6), flame("root", 22, .55, .80, "fireb"), halo(BLUE, .4), embers("root", 12, BLUE) },
    lighter = { flame("hand_r", 16, .005, .20, nil, { off = { 0, 0, .06 }, stick = true, vel = { 0, 0, .05 }, life = { .16, .26 } }), glow("hand_r", .7, { { 1, .55, .15 } }, .55) },
    rocket = { flame("feet", 30, .08, .60, nil, { vel = { 0, 0, -.6 } }), pool({ { 1, .5, .1 } }, 2.0, .6), smoke("feet", 10, .8, { { .92, .92, .95 } }, .5, { out = .8, vel = { 0, 0, .1 } }), embers("feet", 14) },
    sparkler = { sparks("hand_r", 46, GOLD, .15, { r = .04, rnd = .9, grav = -1.2 }), orb("hand_r", .45, GOLD), trail(GOLD, .16, { "hand_r" }) },
    fuse = { sparks("hands", 34, FIRE, .16, { rnd = .8, grav = -1.5 }), orb("hands", .34, FIRE), smoke("hands", 6, .4, { { .8, .8, .82 } }, .4) },
    fireworks = {
        pop("spark", nil, 22, 1.15, "above", .22, PARTY, { out = 2.6, grav = -1.1, scatter = .8, core = true }),
        pop("spark", nil, 18, 1.7, "above", .20, GOLD, { out = 2.1, grav = -1.0, delay = .6, scatter = .9, core = true }),
        boom("above", 1.15, 2.2, PARTY, { scatter = .5 }), boom("above", 1.7, 1.8, GOLD, { delay = .6, scatter = .6 }),
    },
    confetti = { fall("confetti", 4, 18, .15, PARTY, 0, { flip = 9 }), pop("confetti", 4, 26, 3.6, "above", .15, PARTY, { flip = 11, life = { 1.4, 2.2 }, out = 2.6 }), boom("above", 3.6, 1.6, GOLD) },
    money = { fall("bill", 4, 12, .30, WHITE, 0, { flip = 5 }), pop("bill", 4, 8, 2.4, "hands", .26, WHITE, { flip = 7, vel = { 0, 0, 1.8 }, out = .9, lay = 1 }), sparks("hands", 6, GREEN, .14) },
    coins = { fall("coin", 3, 14, .16, WHITE, -2.2, { flip = 11, sway = 0, life = { .95, 1.25 } }), sparks("root", 10, GOLD, .18, { off = { 0, 0, 1 }, r = .9, rnd = .1 }), pool(GOLD, 2.0, .45) },
    hearts = { rise("heart", nil, 8, .24, PINK), glow("chest", 1.5, PINK, .25), sparks("chest", 6, PINK, .14, { r = .7 }) },
    heart_burst = { rise("heart", nil, 5, .22, PINK), pop("heart", nil, 14, 2.2, "chest", .26, PINK, { grav = -.4 }), boom("chest", 2.2, 1.9, PINK), ring(PINK, 2.2, 2.4) },
    snow = { fall("flake", nil, 24, .12, { { 1, 1, 1 }, { .80, .93, 1 } }, 0, { r = 1.6 }), fall("core", nil, 16, .05, WHITE, 0, { r = 1.8 }), pool(ICE, 2.6, .3) },
    ice = { pool(ICE, 2.4, .5), halo(ICE, .35), trail(ICE, .24), fall("flake", nil, 8, .13, WHITE), smoke("feet", 9, .9, { { .82, .95, 1 } }, .4, { out = .5, vel = { 0, 0, .06 } }), sparks("root", 8, ICE, .16, { off = { 0, 0, .9 }, r = .8 }) },
    hot_cold = { flame("hand_r", 26, .04, .42), glow("hand_r", .8, { { 1, .4, .08 } }, .5), orb("hand_l", .5, ICE), sparks("hand_l", 10, ICE, .15), { tex = "flake", at = "hand_l", rate = 8, shape = "ball", r = .1, rnd = .35, life = { .6, 1.0 }, size = { .14, .06 }, col = WHITE, a = 1 }, trail(ICE, .2, { "hand_l" }) },
    bubbles = { { tex = "bubble", at = "head", rate = 10, shape = "ball", r = .25, vel = { 0, 0, .35 }, rnd = .35, life = { 1.6, 2.6 }, size = { .08, .26 }, grow = true, col = WHITE, a = .95, sway = .18 } },
    water = { pool(BLUE, 2.2, .45), ring(CYAN, 1.3, 2.4), { tex = "drop", at = "root", off = { 0, 0, .1 }, rate = 30, shape = "ring", r = .5, out = .9, vel = { 0, 0, 2.6 }, rnd = .4, grav = -6, life = { .6, .85 }, size = { .11, .07 }, col = { { .30, .68, 1 }, { .75, .92, 1 } }, a = .95 }, { tex = "bubble", at = "root", rate = 6, shape = "disc", r = .7, vel = { 0, 0, .7 }, life = { 1.0, 1.7 }, size = { .06, .18 }, col = WHITE, a = .9, sway = .12 } },
    rain = { fall("drop", nil, 36, .09, { { .55, .78, 1 } }, -4, { sway = 0, life = { .6, .75 }, vel = { 0, 0, -1.8 }, asp = 1.8, r = .9 }), smoke("above", 9, 1.3, { { .55, .60, .72 } }, .7, { vel = { 0, 0, .02 }, off = { 0, 0, .4 }, r = .6, lay = 1 }) },
    storm = { fall("drop", nil, 28, .09, { { .55, .78, 1 } }, -4, { sway = 0, life = { .6, .75 }, vel = { 0, 0, -1.8 }, asp = 1.8, r = .9 }), smoke("above", 10, 1.4, { { .36, .38, .50 } }, .8, { vel = { 0, 0, .02 }, off = { 0, 0, .4 }, r = .65, lay = 1 }), bolts("above", 2.4, 1.3, BLUE, .4), glow("above", 2.4, BLUE, .18) },
    lightning = { halo(BLUE, .6), bolts("chest", 13, .95, BLUE, .45), trail(BLUE, .26), pool(BLUE, 2.2, .5), sparks("root", 10, BLUE, .16, { off = { 0, 0, .9 }, r = .7 }), ring(BLUE, 1.8) },
    super_aura = { pool({ { 1, .72, .10 } }, 2.6, .65), halo({ { 1, .75, .12 } }, .75, { rate = 7, size = { 1.35, 1.8 } }), flame("root", 24, .55, 1.0, "fireg", { vel = { 0, 0, .9 } }), beams(12, GOLD), bolts("chest", 5, .85, BLUE, .5), embers("root", 10, GOLD), ring(GOLD, 1.5, 3.0) },
    orb_blue = { orb("hands", .75, BLUE), trail(BLUE, .26), sparks("hands", 12, BLUE, .16), glow("chest", 1.4, BLUE, .18), pool(BLUE, 1.8, .3) },
    orb_cyan = { orb("hands", .70, CYAN), trail(CYAN, .26), helix("spark", 12, .16, CYAN), beams(7, CYAN), pool(CYAN, 2.2, .5) },
    orb_red = { orb("head", .5, RED, { off = { 0, .08, .05 } }), trail(RED, .24, { "head" }), halo(RED, .4), embers("chest", 10, RED) },
    orb_purple = { orb("hands", .70, PURPLE), trail(PURPLE, .26), halo(PURPLE, .5), sparks("hands", 10, PURPLE, .15), pool(PURPLE, 2.0, .4) },
    punch = { trail(GOLD, .26), boom("hand_r", 2.0, 1.5, GOLD, { delay = .5 }), pop("spark", nil, 14, 2.0, "hand_r", .20, GOLD, { delay = .5, core = true }), ring(GOLD, 2.0, 2.4, { delay = .5 }) },
    rage = { halo(GREEN, .7), pool(GREEN, 2.4, .5), beams(8, GREEN), pop("smoke", 4, 10, 2.0, "feet", .7, { { .82, .76, .66 } }, { grav = 0, out = 1.5, a = .55, delay = .5, lay = 1 }), ring(GREEN, 2.0, 3.0, { delay = .5 }) },
    void = { halo(PURPLE, .5), helix("soft", 20, .45, DARK, { core = false, a = .9 }), smoke("root", 14, 1.1, DARK, .8, { off = { 0, 0, .2 } }), sparks("chest", 10, PURPLE, .16, { r = .8 }), ring(PURPLE, 1.8, 2.8) },
    poof = { pop("smoke", 4, 16, 3.5, "chest", .95, { { 1, 1, 1 }, { .90, .92, 1 } }, { grav = .2, out = 1.1, drag = 2, a = .85, life = { .6, 1.1 }, lay = 1 }), boom("chest", 3.5, 2.2, GOLD), sparks("chest", 9, GOLD, .16, { r = .7 }) },
    magic = { trail({ { 1, .45, .85 }, { .50, .60, 1 }, { 1, .85, .35 } }, .24), helix("star", 10, .18, { { 1, .80, .25 }, { .75, .50, 1 }, { .35, .85, 1 } }, { core = false }), sparks("hands", 14, { { 1, .5, .9 }, { .55, .65, 1 }, { 1, .85, .4 } }, .17), halo({ { .75, .45, 1 } }, .35), pool({ { .75, .45, 1 } }, 2.0, .4) },
    green_magic = { trail(GREEN, .28), orb("hands", .55, GREEN), smoke("feet", 14, 1.0, { { .30, .95, .45 } }, .5), helix("spark", 9, .16, GREEN), pool(GREEN, 2.2, .5) },
    stars = { rise("star", nil, 9, .20, { { 1, .82, .20 }, { 1, .95, .55 } }, { r = .8 }), trail(GOLD, .18), sparks("chest", 10, GOLD, .18, { r = .9 }) },
    space = { halo({ { .45, .30, 1 } }, .55), { tex = "spark", at = "chest", rate = 16, shape = "ball", r = 1.1, life = { .5, 1.1 }, size = { .05, .20 }, col = { { .85, .90, 1 }, { .65, .60, 1 }, { 1, .65, .95 } }, a = 1, core = true, lay = 2 }, helix("soft", 9, .30, { { .5, .3, 1 }, { 1, .35, .8 } }), pool({ { .45, .25, 1 } }, 2.4, .55) },
    glitter = { sparks("root", 36, { { 1, .80, .30 }, { 1, .50, .85 }, { .55, .85, 1 } }, .20, { off = { 0, 0, 1 }, r = .85, rnd = .08, vel = { 0, 0, -.25 } }) },
    mind_blown = { boom("head", 3.0, 2.6, PARTY, { delay = 1.0 }), pop("spark", nil, 26, 3.0, "head", .22, PARTY, { delay = 1.0, out = 2.4, core = true }), pop("smoke", 4, 9, 3.0, "head", .8, { { 1, .95, .9 } }, { delay = 1.0, grav = .4, a = .7, lay = 1 }), ring(PURPLE, 3.0, 2.6, { delay = 1.0 }) },
    shadow = { smoke("root", 18, 1.2, DARK, .85), halo({ { .40, .05, .70 } }, .45), trail(PURPLE, .24), sparks("chest", 5, PURPLE, .14, { r = .7 }) },
    serpent = { helix("soft", 30, .34, GREEN), smoke("feet", 12, 1.0, DARK, .7), trail(GREEN, .22), pool(GREEN, 2.0, .4) },
    spooky = { smoke("feet", 16, 1.2, { { .35, .95, .50 }, { .25, .55, .50 } }, .5), pool({ { .25, 1, .45 } }, 2.4, .5), halo({ { .30, 1, .50 } }, .25), embers("root", 8, GREEN) },
    blood = { smoke("feet", 16, 1.2, { { .62, .04, .10 }, { .16, .02, .06 } }, .7), pool(RED, 2.4, .5), halo(RED, .35), embers("root", 9, RED), flame("root", 5, .6, .5, "firep") },
    disco = {
        { tex = "soft", at = "root", off = { 0, 0, .04 }, rate = 12, shape = "ring", r = 1.0, life = { .5, .8 }, size = { 1.1, .8 }, col = PARTY, a = .75, swirl = 2.0, flat = true, lay = 0 },
        { tex = "beam", at = "root", off = { 0, 0, 1.2 }, rate = 7, shape = "ring", r = .9, life = { .35, .6 }, size = { .40, .30 }, asp = 6, col = PARTY, a = .45, lay = 0 },
        sparks("root", 18, PARTY, .20, { off = { 0, 0, 1.2 }, r = 1.0, rnd = .05 }),
    },
    glow_hands = { trail({ { .10, 1, .40 }, { 1, .15, .75 }, { .10, .70, 1 } }, .34, nil, .75), orb("hands", .5, { { .10, 1, .40 }, { 1, .15, .75 }, { .10, .70, 1 } }) },
    notes = { rise("note", 2, 6, .26, { { 1, .80, .20 }, { .30, .80, 1 }, { 1, .40, .70 } }, { r = .55 }), sparks("chest", 6, GOLD, .15, { r = .7 }) },
    miku = { rise("note", 2, 6, .25, CYAN, { r = .55 }), trail(CYAN, .26), sparks("chest", 9, CYAN, .16, { r = .8 }), pool(CYAN, 2.2, .45) },
    rock = { rise("note", 2, 4, .25, { { 1, .35, .15 }, { 1, .75, .15 } }), flame("root", 12, .8, .60), pool({ { 1, .35, .08 } }, 2.4, .5), embers("root", 12), sparks("hands", 8, FIRE, .16) },
    dust = { { tex = "smoke", n = 4, at = "feet", rate = 15, shape = "ring", r = .25, out = .6, vel = { 0, 0, .12 }, life = { .6, 1.0 }, size = { .22, .75 }, grow = true, col = { { .90, .82, .68 } }, a = .5, lay = 0 } },
    quake = { pop("smoke", 4, 16, 1.4, "feet", .85, { { .82, .74, .62 } }, { grav = .1, out = 1.9, drag = 1.6, a = .6, lay = 1 }), pop("salt", nil, 12, 1.4, "feet", .09, { { .50, .42, .34 } }, { grav = -4, out = 1.6, vel = { 0, 0, 1.8 } }), ring({ { 1, .75, .40 } }, 1.4, 3.4) },
    salt = { { tex = "salt", at = "hand_r", rate = 42, shape = "ball", r = .05, vel = { 0, 0, -.2 }, rnd = .25, grav = -2.5, life = { .5, .8 }, size = { .035, .03 }, col = WHITE, a = 1 }, sparks("hand_r", 8, WHITE, .12) },
    popcorn = { { tex = "popcorn", at = "hands", rate = 8, shape = "ball", r = .08, vel = { 0, 0, 1.7 }, rnd = .5, grav = -3.6, life = { .7, 1.0 }, size = { .15, .15 }, col = WHITE, a = 1 } },
    petals = { fall("petal", 3, 16, .18, { { 1, .55, .75 }, { 1, .78, .88 } }, 0, { flip = 5, sway = .28 }), sparks("chest", 5, PINK, .13, { r = .9 }) },
    steam = { smoke("head", 11, .7, WHITE, .5) },
    stink = { smoke("chest", 13, .85, { { .55, .85, .15 }, { .40, .65, .12 } }, .55), { tex = "bubble", at = "chest", rate = 4, shape = "disc", r = .4, vel = { 0, 0, .5 }, life = { .8, 1.3 }, size = { .05, .12 }, col = GREEN, a = .8 } },
    holy = { halo(GOLD, .6), beams(14, GOLD), pool(GOLD, 2.6, .65), helix("spark", 12, .18, GOLD), ring(GOLD, 2.2, 2.8) },
    potion = { { tex = "bubble", at = "chest", rate = 10, shape = "disc", r = .4, vel = { 0, 0, .55 }, life = { .9, 1.5 }, size = { .06, .20 }, col = GREEN, a = 1, sway = .1 }, smoke("root", 14, 1.0, { { .30, .95, .40 } }, .5), pool(GREEN, 2.2, .55), sparks("chest", 7, GREEN, .14, { r = .6 }) },
}

local USE = {
    fire = "vi_heatwave vi_firecracker hellfire_dance hell_again fiestaflame burning_bridges burn_ya_bass_off dragon_s_challenge spicy_start",
    phoenix = "rising_phoenix",
    fire_hands = "fireball shoryuken",
    white_fire = "cleansing_flame",
    lighter = "lighter",
    rocket = "rocket_rodeo rocket_spinner rocket_recline get_nitro_d nitrofueled lil_podracer lil_resistance_bomber",
    sparkler = "sparkler",
    fuse = "short_fuse",
    fireworks = "firework roman_candle grand_salute victory_colors",
    confetti = "vi_star_quality party_favor congratulations jubilation hooray champion_s_celebration crowning_achievement winner youreawinner crashsvictory kiss_the_cup raise_the_cup sweet_victory take_the_cake triumphant goal lunarparty sprite_party job_well_done perfect_score vi_cheer_jump",
    money = "make_it_rain pay_it_off riches share_the_wealth lavish spenddat",
    coins = "raining_doubloons lil_prized_piggy_bank",
    hearts = "vi_sugar_high vi_heart_hands heart_sign true_love smitten sweethearts lover_girl kiss_kiss trueheart",
    heart_burst = "love_flare heartillery heartburst heartbreak_shuffle cupid_s_arrow",
    snow = "snow_day snowshaker snowflakey snow_mix all_i_want_for_christmas_is_you lil_winterfest_tree take_the_elf",
    ice = "icy_wind ice_sculptor ice_moves",
    hot_cold = "half_cold_half_hot",
    bubbles = "blowing_bubbles jellyfishjam jellyfrog deep_explorer deep_end",
    water = "vi_wave_check waterworks water_cannon make_some_waves surf_s_up stayafloat sprinkler puddle_hopper big_wave cluster_s_backstroke vi_slow_wave vi_surf_rider",
    rain = "rain_check",
    storm = "stormy stormy_slog storm_s_comin tempest_flight",
    lightning = "high_boltage lightning_kick electroshuffle",
    super_aura = "vi_crown_drop trunks_charging_up vi_victory_flex",
    orb_blue = "rasenshuriken fusionhah beast_blastin",
    orb_cyan = "mikumikubeam",
    orb_red = "optic_blast lazer_blast lazer_flex laser_scan",
    orb_purple = "telekinetic_power_breakfast psychic_energy_manipulation aura_transfer mind_reader",
    punch = "pwr_punch punched_up cannon_spike vi_sky_punch",
    rage = "hulk_smash",
    void = "black_hole_roller oblivion",
    poof = "poof summoning_jutsu",
    magic = "llamacadabra mystical_magical dream_feet dream_stance metamorphosis shapeshifter shapeless_shift reality_s_master elemental_balance",
    green_magic = "mysterio_s_magic_trick",
    stars = "stargazing starlit wishin glowstar star_power moonlit_mystery planetary_vibe",
    space = "galaxian interstellarbass a_tear_in_space_airlock over_the_moon moon_bounce lunar_charge moongazer dimensional",
    glitter = "glitter shimmer",
    mind_blown = "mind_blown",
    shadow = "shadow_boxer shadow_spar shadow_vox dark_side dark_thoughts demonic_dab_hop vengeful_wish venom_unleashed we_are_venom stalking_death chaostheory zargnut_invisibility",
    serpent = "striking_shadow_snakes serpentine_summoning dual_serpents",
    spooky = "monster_mash zombified zombie_shambles technozombie frightfunk boo_box skele_dance",
    blood = "vecna_s_power_draw dracula live_from_haddonfield",
    disco = "vi_vice_nights vi_main_stage discofever boogiebomb lights_up flashbackbreakdown get_lucky diva_fever midnightsun vi_hands_up vi_disco_line",
    glow_hands = "vi_city_lights vi_neon_signature glowsticks vi_neon_bounce",
    notes = "vi_air_piano saxophone_solo xylo_bone keyed_up_slide whirly_keys dreamy_keys drum_roll taiko_drumbeat jug_band tiniest_violin sprout_of_tune opus_no_1 hootenanny key_sweeper synth_step syntheslicer sing_along vi_dj_set",
    miku = "mikumiku miku_live",
    rock = "vi_bass_face rock_out six_string_sniper strum_stepper runaround_riff parade_riffs slammin_bass rocket_keys vi_air_drums vi_air_guitar",
    dust = "dust_your_boots_off sand_walk rhyme_dust spidey_landing",
    quake = "earthquake titan_run_rampage",
    salt = "sumo_salt_throw pure_salt",
    popcorn = "popcorn jumbo_popcorn",
    petals = "sakura_s_victory_sway forget_me_not ribbon_dancer island_vibes",
    steam = "steamed caffeinated",
    stink = "something_stinks",
    holy = "wings_of_renown soar_above hero_s_beacon to_valhalla levitate heart_of_a_king",
    potion = "cauldron_chill",
}

local M = { presets = P, by_name = {}, use = USE }
for preset, names in USE do
    for name in string.gmatch(names, "%S+") do
        M.by_name[name] = preset
    end
end
return M
