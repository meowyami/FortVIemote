"""Generate scripts/lib/vi_emotes_fx_catalog.luau for the 421 selected Fortnite emotes.

Every entry maps an emote id to a procedural HUD effect definition (rings, particles,
beams, lightning, fireworks, clock, source-baked Advanced Math glyphs).
The definitions are authored by theme for all selected emotes that have a known
Fortnite visual effect; emotes without an effect are simply absent from the catalog.

Usage (from the repository root):
    python -X utf8 tools\\make_fx_catalog.py   -> addon/scripts/lib/vi_emotes_fx_catalog.luau
"""
import json, math, os, re, struct, sys
sys.stdout.reconfigure(encoding='utf-8')
TOOLS = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(TOOLS)
sys.path.insert(0, TOOLS)
from selection import WANTED

CAT = {r['id']: r for r in json.load(open(os.path.join(ROOT, 'Cheesy-VI-Emotes', 'cheesy_catalog.json'), encoding='utf-8'))}
OUT = os.path.join(ROOT, 'addon', 'scripts', 'lib', 'vi_emotes_fx_catalog.luau')
UPD_POSES = os.path.join(ROOT, 'fetched', 'update14', 'scripts', 'vi_emotes', 'poses')

def vian_times(eid):
    b = open(os.path.join(UPD_POSES, eid + '.vian'), 'rb').read(68)
    version, fps, frames, bones, loops, start, flags = struct.unpack_from('<IfIIIII', b, 4)
    return round(start / fps, 3), round((frames - start) / fps, 3)

# ---------------------------------------------------------------- palette
GOLD = [(1.0, 0.84, 0.42), (1.0, 0.72, 0.26), (1.0, 0.94, 0.68)]
WHITE_GOLD = [(1.0, 0.95, 0.78), (1.0, 0.86, 0.5), (1.0, 1.0, 0.95)]
PINK = [(1.0, 0.42, 0.76), (1.0, 0.62, 0.88), (1.0, 0.80, 0.95)]
ROSE = [(1.0, 0.30, 0.48), (1.0, 0.48, 0.62), (1.0, 0.70, 0.82)]
RED = [(1.0, 0.22, 0.20), (1.0, 0.40, 0.22), (1.0, 0.58, 0.30)]
FIRE = [(1.0, 0.30, 0.10), (1.0, 0.52, 0.14), (1.0, 0.78, 0.30), (1.0, 0.92, 0.58)]
BLUE_FIRE = [(0.25, 0.62, 1.0), (0.45, 0.82, 1.0), (0.72, 0.94, 1.0), (0.20, 0.42, 0.95)]
ICE = [(0.62, 0.88, 1.0), (0.82, 0.96, 1.0), (0.48, 0.76, 1.0)]
WATER = [(0.35, 0.68, 1.0), (0.55, 0.85, 1.0), (0.80, 0.95, 1.0)]
CYAN = [(0.35, 0.92, 1.0), (0.62, 0.98, 1.0), (0.25, 0.72, 0.95)]
PURPLE = [(0.68, 0.42, 1.0), (0.86, 0.62, 1.0), (0.50, 0.30, 0.92)]
VIOLET = [(0.52, 0.30, 0.95), (0.72, 0.45, 1.0), (0.36, 0.18, 0.72)]
GREEN = [(0.42, 1.0, 0.52), (0.68, 1.0, 0.68), (0.25, 0.82, 0.42)]
POISON = [(0.45, 0.95, 0.35), (0.72, 1.0, 0.45), (0.25, 0.72, 0.32)]
LEAF = [(0.45, 0.86, 0.36), (0.65, 0.92, 0.42), (0.30, 0.66, 0.30)]
ELECTRIC = [(0.62, 0.86, 1.0), (0.92, 0.97, 1.0), (0.45, 0.68, 1.0)]
YELLOW = [(1.0, 0.92, 0.35), (1.0, 0.82, 0.22), (1.0, 0.97, 0.72)]
ORANGE = [(1.0, 0.62, 0.20), (1.0, 0.45, 0.15), (1.0, 0.82, 0.40)]
CONFETTI = [(1.0, 0.35, 0.45), (1.0, 0.82, 0.25), (0.35, 0.88, 1.0), (0.55, 1.0, 0.55), (0.80, 0.50, 1.0), (1.0, 0.60, 0.85)]
BILLS = [(0.42, 0.92, 0.52), (0.62, 1.0, 0.66), (0.30, 0.78, 0.42)]
SILVER = [(0.82, 0.92, 1.0), (0.95, 0.98, 1.0), (0.62, 0.78, 0.95)]
SAND = [(0.86, 0.74, 0.52), (0.72, 0.58, 0.38), (0.94, 0.86, 0.68)]
DARKPURPLE = [(0.42, 0.18, 0.62), (0.58, 0.26, 0.82), (0.28, 0.10, 0.44)]
PURPLE_RED = [(0.72, 0.25, 0.85), (0.95, 0.35, 0.42), (0.45, 0.20, 0.75)]
PASTEL = [(0.80, 0.70, 1.0), (1.0, 0.75, 0.90), (0.70, 0.90, 1.0), (1.0, 0.95, 0.75)]
NEON = [(0.35, 1.0, 0.55), (1.0, 0.40, 0.85), (0.35, 0.88, 1.0), (1.0, 0.92, 0.30)]
XYLO = [(1.0, 0.55, 0.35), (1.0, 0.85, 0.35), (0.50, 0.95, 0.65), (0.45, 0.85, 1.0), (0.80, 0.60, 1.0)]
GALAXY = [(0.62, 0.45, 1.0), (0.35, 0.85, 1.0), (1.0, 0.45, 0.85), (0.95, 0.85, 1.0)]

# ---------------------------------------------------------------- builders
def pulse(r, y, col, a=0.55, th=2.4, amp=0.05, spd=3.0, segs=36, dx=0.0, dy=0.0):
    return dict(style="pulse", r=r, y=y, col=col, a=a, th=th, amp=amp, spd=spd, segs=segs, dx=dx, dy=dy)

def solid(r, y, col, a=0.45, th=2.0, segs=36, dx=0.0, dy=0.0):
    return dict(style="solid", r=r, y=y, col=col, a=a, th=th, segs=segs, dx=dx, dy=dy)

def dashed(r, y, col, a=0.6, th=2.4, spd=1.2, dashes=10, duty=0.58, steps=3, dx=0.0, dy=0.0):
    return dict(style="dash", r=r, y=y, col=col, a=a, th=th, spd=spd, dashes=dashes, duty=duty, steps=steps, dx=dx, dy=dy)

def expand(r0, r1, y, col, a=0.6, th=2.6, spd=0.9, waves=2, segs=40, dx=0.0, dy=0.0):
    return dict(style="expand", r=r0, r1=r1, y=y, col=col, a=a, th=th, spd=spd, waves=waves, segs=segs, dx=dx, dy=dy)

def orbit(glyph, n, cols, r=1.0, y=1.1, spd=0.7, size=0.14, a=0.9, tw=0.3, radv=0.18, yamp=0.25, yspd=0.0, dir=1, dx=0.0, dy=0.0):
    return dict(glyph=glyph, n=n, mode="orbit", cols=cols, r=r, y=y, spd=spd, size=size, a=a, tw=tw, radv=radv, yamp=yamp, yspd=yspd, dir=dir, dx=dx, dy=dy)

def rise(glyph, n, cols, spread=0.6, y0=0.05, y1=2.2, rate=0.45, sway=0.18, swspd=1.6, size=0.12, sizev=0.0, a=0.85, tw=0.25, dx=0.0, dy=0.0):
    return dict(glyph=glyph, n=n, mode="rise", cols=cols, spread=spread, y0=y0, y1=y1, rate=rate, sway=sway, swspd=swspd, size=size, sizev=sizev, a=a, tw=tw, dx=dx, dy=dy)

def fall(glyph, n, cols, spread=1.1, y0=2.6, y1=0.0, rate=0.32, sway=0.25, swspd=1.4, size=0.13, sizev=0.0, a=0.9, tw=0.15, dx=0.0, dy=0.0):
    return dict(glyph=glyph, n=n, mode="fall", cols=cols, spread=spread, y0=y0, y1=y1, rate=rate, sway=sway, swspd=swspd, size=size, sizev=sizev, a=a, tw=tw, dx=dx, dy=dy)

def burst(glyph, n, cols, period=1.8, dur=0.9, speed=3.0, grav=2.2, y=1.1, up=0.35, upvar=0.25, size=0.12, a=0.95, tw=0.0, off=0.0, dx=0.0, dy=0.0):
    return dict(glyph=glyph, n=n, mode="burst", cols=cols, period=period, dur=dur, speed=speed, grav=grav, y=y, up=up, upvar=upvar, size=size, a=a, tw=tw, off=off, dx=dx, dy=dy)

def fountain(glyph, n, cols, y0=1.62, period=0.85, speed_up=2.6, speed_side=0.9, grav=5.0, spread=0.05, side=0, size=0.11, a=0.95, dx=0.0, dy=0.0):
    return dict(glyph=glyph, n=n, mode="fountain", cols=cols, y0=y0, period=period, sup=speed_up, sside=speed_side, grav=grav, spread=spread, side=side, size=size, a=a, dx=dx, dy=dy)

def halo(y, size, col, a=0.16, pulsing=0.04, spd=2.0, dx=0.0, dy=0.0):
    return dict(y=y, size=size, col=col, a=a, pulsing=pulsing, spd=spd, dx=dx, dy=dy)

def beams(n, col, a=0.45, th=3.0, r0=0.18, r1=1.5, ln=3.8, spin=0.4, y0=0.15, fan=1.0):
    return dict(n=n, col=col, a=a, th=th, r0=r0, r1=r1, ln=ln, spin=spin, y0=y0, fan=fan)

def lightning(n, col, a=0.9, th=2.6, y0=0.15, y1=2.2, rad=0.95, jag=0.35, rate=11.0, steps=5):
    return dict(n=n, col=col, a=a, th=th, y0=y0, y1=y1, rad=rad, jag=jag, rate=rate, steps=steps)

def fireworks(n=4, period=1.9, rise_t=1.1, burst_t=1.3, sparks=22, rmin=5.0, rmax=9.0, hmin=7.0, hmax=12.0, size=0.17, cols=None):
    return dict(n=n, period=period, rise=rise_t, burst=burst_t, sparks=sparks, rmin=rmin, rmax=rmax, hmin=hmin, hmax=hmax, size=size, cols=cols or [GOLD, PINK, CYAN, GREEN, ORANGE, PURPLE])

def spec(rings=None, emit=None, halos=None, kind=None, clock=None, beams_=None, lightning_=None, fireworks_=None, adv=False):
    d = {}
    if kind: d['kind'] = kind
    if clock: d['clock'] = clock
    if rings: d['rings'] = list(rings)
    if emit: d['emit'] = list(emit)
    if halos: d['halos'] = list(halos)
    if beams_ is not None: d['beams'] = beams_
    if lightning_ is not None: d['lightning'] = lightning_
    if fireworks_ is not None: d['fireworks'] = fireworks_
    if adv: d['adv'] = True
    return d

# ---------------------------------------------------------------- recipes
RECIPES = {}

def add(labels, s):
    if isinstance(labels, str):
        labels = [labels]
    for lab in labels:
        assert lab not in RECIPES, ('duplicate recipe', lab)
        RECIPES[lab] = s

# ---- Timeless: golden clock face + hands + roman numerals + sparkles
add("Timeless", spec(
    kind="clock",
    clock=dict(r=1.25, y=1.12, col=GOLD[0], num_col=WHITE_GOLD[0], hand_col=WHITE_GOLD[1], minute_turns=1.0, hour_turns=0.0833),
    rings=[solid(1.62, 0.04, GOLD[0], a=0.28, th=1.8), pulse(1.25, 0.04, GOLD[0], a=0.45, th=2.2, amp=0.04, spd=2.2)],
    emit=[
        orbit('p_star', 14, GOLD + WHITE_GOLD, r=1.45, y=1.15, spd=0.55, size=0.17, a=0.95, tw=0.75, radv=0.12, yamp=0.35),
        orbit('p_glow', 8, WHITE_GOLD, r=1.05, y=1.1, spd=-0.35, size=0.10, a=0.7, tw=0.6, radv=0.1, yamp=0.18),
        rise('p_star', 10, GOLD, spread=0.95, y0=0.1, y1=2.6, rate=0.30, sway=0.2, size=0.10, a=0.8, tw=0.8),
        fall('p_dot', 8, WHITE_GOLD, spread=1.4, y0=3.0, y1=0.2, rate=0.16, sway=0.15, size=0.055, a=0.65, tw=0.8),
    ],
    halos=[halo(1.25, 2.4, GOLD[0], a=0.15, pulsing=0.04, spd=2.0)],
))

# ---- Fireworks
add("Grand Salute", spec(
    kind="fireworks",
    fireworks_=fireworks(n=4, period=1.9, rise_t=1.1, burst_t=1.35, sparks=22, rmin=5.5, rmax=9.5, hmin=7.5, hmax=12.5, size=0.18),
    rings=[pulse(1.35, 0.05, GOLD[0], a=0.35, th=2.2, amp=0.04, spd=2.4)],
    emit=[orbit('p_star', 8, GOLD, r=1.3, y=1.2, spd=0.5, size=0.13, a=0.8, tw=0.7, yamp=0.2)],
))

# ---- Source-baked Advanced Math glyphs (not among the selected 421 emotes; renderer keeps support)

# ---- generic preset builders
def sparkle_spec(cols, ring_col=None, glyph='p_star', n_orbit=12, n_rise=12, n_fall=0, halo_a=0.12, r=1.2):
    rc = ring_col or cols[0]
    em = [
        orbit(glyph, n_orbit, cols, r=r, y=1.15, spd=0.6, size=0.15, a=0.92, tw=0.75, radv=0.15, yamp=0.3),
        rise('p_glow', n_rise, cols, spread=0.8, y0=0.05, y1=2.4, rate=0.42, sway=0.22, size=0.10, a=0.75, tw=0.5),
    ]
    if n_fall:
        em.append(fall('p_star', n_fall, cols, spread=1.25, y0=2.9, y1=0.3, rate=0.22, sway=0.25, size=0.10, a=0.85, tw=0.8))
    return spec(
        rings=[pulse(r * 0.95, 0.04, rc, a=0.42, th=2.2, amp=0.05, spd=2.6), dashed(r * 1.15, 1.15, cols[0], a=0.22, th=1.8, spd=0.8, dashes=8, duty=0.5)],
        emit=em,
        halos=[halo(1.2, 2.1, rc, a=halo_a, pulsing=0.04, spd=2.2)],
    )

def ember_spec(cols, ring_col, halo_a=0.18, n=26, burst_=True, extra=None):
    em = [
        rise('p_glow', n, cols, spread=0.6, y0=0.0, y1=2.3, rate=0.55, sway=0.25, swspd=2.4, size=0.14, sizev=-0.35, a=0.9, tw=0.45),
        rise('p_dot', n // 2, cols, spread=0.85, y0=0.05, y1=2.8, rate=0.38, sway=0.35, swspd=1.9, size=0.055, a=0.85, tw=0.6),
        orbit('p_glow', 8, cols, r=1.0, y=1.2, spd=0.9, size=0.11, a=0.7, tw=0.5, radv=0.25, yamp=0.45),
    ]
    if burst_:
        em.append(burst('p_dot', 14, cols, period=1.9, dur=0.8, speed=2.6, grav=2.4, y=1.0, up=0.5, upvar=0.25, size=0.07, a=0.85))
    if extra:
        em.extend(extra)
    return spec(
        rings=[pulse(0.95, 0.04, ring_col, a=0.55, th=2.4, amp=0.06, spd=3.4), expand(0.45, 1.75, 0.06, ring_col, a=0.4, th=2.0, spd=0.75, waves=2)],
        emit=em,
        halos=[halo(1.05, 2.2, ring_col, a=halo_a, pulsing=0.05, spd=3.0)],
    )

def bubble_spec(cols, ring_col, n=18, halo_a=0.12):
    return spec(
        rings=[pulse(1.1, 0.04, ring_col, a=0.45, th=2.2, amp=0.05, spd=2.2), dashed(1.3, 1.15, cols[0], a=0.2, th=1.8, spd=0.6, dashes=8, duty=0.5)],
        emit=[
            rise('p_bubble', n, cols, spread=0.85, y0=0.05, y1=2.6, rate=0.30, sway=0.3, swspd=1.3, size=0.17, sizev=0.25, a=0.9, tw=0.35),
            orbit('p_bubble', 6, cols, r=1.15, y=1.25, spd=0.45, size=0.15, a=0.75, tw=0.3, radv=0.2, yamp=0.4),
            rise('p_glow', 8, cols, spread=0.5, y0=0.1, y1=2.2, rate=0.4, sway=0.2, size=0.07, a=0.55, tw=0.5),
        ],
        halos=[halo(1.2, 2.1, ring_col, a=halo_a, pulsing=0.03, spd=1.8)],
    )

def heart_spec(cols, ring_col, n=14, halo_a=0.14, burst_n=10, y1=2.4):
    return spec(
        rings=[pulse(1.05, 0.04, ring_col, a=0.45, th=2.2, amp=0.05, spd=2.8)],
        emit=[
            rise('p_heart', n, cols, spread=0.7, y0=0.15, y1=y1, rate=0.34, sway=0.3, swspd=1.5, size=0.17, sizev=0.12, a=0.95, tw=0.15),
            orbit('p_heart', 5, cols, r=1.15, y=1.25, spd=0.55, size=0.13, a=0.8, tw=0.2, radv=0.15, yamp=0.3),
            burst('p_heart', burst_n, cols, period=2.2, dur=1.0, speed=2.2, grav=1.6, y=1.25, up=0.6, upvar=0.25, size=0.14, a=0.9),
        ],
        halos=[halo(1.25, 2.0, ring_col, a=halo_a, pulsing=0.04, spd=2.6)],
    )

def star_spec(cols, ring_col, n=14, halo_a=0.10, extra_glyph='p_star'):
    return spec(
        rings=[dashed(1.25, 0.05, ring_col, a=0.4, th=2.0, spd=0.5, dashes=10, duty=0.55), pulse(0.95, 1.15, ring_col, a=0.2, th=1.8, amp=0.05, spd=2.0)],
        emit=[
            orbit('p_star5', n, cols, r=1.3, y=1.25, spd=0.5, size=0.15, a=0.95, tw=0.75, radv=0.2, yamp=0.45),
            orbit(extra_glyph, 8, cols, r=0.95, y=1.35, spd=-0.75, size=0.12, a=0.85, tw=0.8, radv=0.15, yamp=0.3),
            rise('p_glow', 10, cols, spread=0.85, y0=0.05, y1=2.5, rate=0.32, sway=0.2, size=0.08, a=0.65, tw=0.7),
        ],
        halos=[halo(1.3, 2.1, ring_col, a=halo_a, pulsing=0.04, spd=2.0)],
    )

def notes_spec(cols, ring_col, n=14, halo_a=0.10):
    return spec(
        rings=[pulse(1.0, 0.04, ring_col, a=0.42, th=2.2, amp=0.06, spd=3.2), expand(0.5, 1.8, 0.06, ring_col, a=0.32, th=1.9, spd=0.9, waves=2)],
        emit=[
            orbit('p_note', n, cols, r=1.15, y=1.25, spd=0.65, size=0.17, a=0.95, tw=0.25, radv=0.2, yamp=0.35),
            rise('p_note', 8, cols, spread=0.7, y0=0.2, y1=2.5, rate=0.28, sway=0.32, swspd=1.8, size=0.14, a=0.85, tw=0.2),
            rise('p_glow', 8, cols, spread=0.6, y0=0.1, y1=2.2, rate=0.4, sway=0.2, size=0.08, a=0.6, tw=0.5),
        ],
        halos=[halo(1.2, 2.0, ring_col, a=halo_a, pulsing=0.04, spd=2.2)],
    )

def wave_spec(cols, ring_col, halo_a=0.12, n_rings=3, r1=2.4, spd=0.95, extra_emit=None):
    em = [
        orbit('p_dot', 10, cols, r=1.05, y=1.15, spd=1.2, size=0.07, a=0.85, tw=0.6, radv=0.2, yamp=0.25),
        orbit('p_glow', 6, cols, r=1.25, y=1.1, spd=-0.5, size=0.10, a=0.6, tw=0.4, radv=0.15, yamp=0.2),
        rise('p_dot', 10, cols, spread=0.7, y0=0.05, y1=2.0, rate=0.45, sway=0.15, size=0.05, a=0.75, tw=0.7),
    ]
    if extra_emit:
        em.extend(extra_emit)
    return spec(
        rings=[expand(0.4, r1, 0.05, ring_col, a=0.6, th=2.8, spd=spd, waves=n_rings), pulse(0.85, 1.15, ring_col, a=0.38, th=2.0, amp=0.10, spd=5.0), pulse(0.9, 0.04, ring_col, a=0.35, th=2.0, amp=0.06, spd=3.0)],
        emit=em,
        halos=[halo(1.1, 2.1, ring_col, a=halo_a, pulsing=0.06, spd=4.0)],
    )

def portal_spec(cols, ring_col, halo_a=0.16, glyph='p_star', r=1.15, dash_spd=1.6):
    return spec(
        rings=[
            dashed(r, 0.08, ring_col, a=0.7, th=3.0, spd=dash_spd, dashes=8, duty=0.62, steps=4),
            dashed(r * 0.78, 1.05, cols[1], a=0.55, th=2.4, spd=-dash_spd * 1.4, dashes=6, duty=0.5, steps=4),
            pulse(r * 1.05, 0.04, ring_col, a=0.4, th=2.0, amp=0.04, spd=2.4),
            expand(r * 0.5, r * 1.45, 0.06, cols[1], a=0.35, th=1.8, spd=0.7, waves=2),
        ],
        emit=[
            orbit(glyph, 16, cols, r=r * 0.95, y=1.15, spd=1.1, size=0.12, a=0.9, tw=0.6, radv=0.22, yamp=0.4),
            orbit('p_glow', 8, cols, r=r * 1.2, y=1.1, spd=-0.7, size=0.14, a=0.65, tw=0.5, radv=0.15, yamp=0.3),
            rise('p_dot', 12, cols, spread=0.8, y0=0.05, y1=2.5, rate=0.42, sway=0.25, swspd=2.2, size=0.055, a=0.85, tw=0.5),
        ],
        halos=[halo(1.15, 2.2, ring_col, a=halo_a, pulsing=0.05, spd=2.8)],
    )

def confetti_spec(cols, ring_col, n_fall=34, n_burst=22, halo_a=0.10):
    return spec(
        rings=[pulse(1.15, 0.04, ring_col, a=0.45, th=2.4, amp=0.05, spd=2.6), dashed(1.32, 1.15, ring_col, a=0.22, th=1.8, spd=0.8, dashes=8, duty=0.5)],
        emit=[
            fall('p_confetti', n_fall, cols, spread=1.45, y0=2.9, y1=0.1, rate=0.36, sway=0.35, swspd=2.6, size=0.15, a=0.95, tw=0.0),
            burst('p_confetti', n_burst, cols, period=2.0, dur=1.25, speed=3.4, grav=2.6, y=1.5, up=0.55, upvar=0.25, size=0.15, a=0.95),
            orbit('p_star', 8, [GOLD[0], GOLD[2]], r=1.25, y=1.3, spd=0.5, size=0.12, a=0.85, tw=0.7, yamp=0.25),
        ],
        halos=[halo(1.2, 2.1, ring_col, a=halo_a, pulsing=0.04, spd=2.4)],
    )

def leaves_spec(cols, ring_col, n_fall=16, halo_a=0.10):
    return spec(
        rings=[pulse(1.05, 0.04, ring_col, a=0.42, th=2.2, amp=0.05, spd=2.2)],
        emit=[
            fall('p_petal', n_fall, cols, spread=1.2, y0=2.7, y1=0.15, rate=0.30, sway=0.42, swspd=1.5, size=0.15, a=0.92, tw=0.1),
            orbit('p_petal', 8, cols, r=1.1, y=1.2, spd=0.5, size=0.13, a=0.8, tw=0.2, radv=0.2, yamp=0.4),
            rise('p_glow', 10, cols, spread=0.75, y0=0.05, y1=2.3, rate=0.35, sway=0.22, size=0.08, a=0.65, tw=0.5),
        ],
        halos=[halo(1.15, 2.0, ring_col, a=halo_a, pulsing=0.03, spd=1.8)],
    )

def snow_spec(cols, ring_col, n_fall=26, n_orbit=6, halo_a=0.10, extra=None):
    em = [
        fall('p_snow', n_fall, cols, spread=1.35, y0=2.9, y1=0.05, rate=0.34, sway=0.32, swspd=1.2, size=0.15, a=0.95, tw=0.15),
        orbit('p_snow', n_orbit, cols, r=1.15, y=1.2, spd=0.4, size=0.12, a=0.8, tw=0.3, radv=0.2, yamp=0.35),
        rise('p_glow', 8, cols, spread=0.7, y0=0.05, y1=2.2, rate=0.3, sway=0.18, size=0.09, a=0.55, tw=0.4),
    ]
    if extra:
        em.extend(extra)
    return spec(
        rings=[pulse(1.15, 0.04, ring_col, a=0.48, th=2.4, amp=0.05, spd=2.0), dashed(1.32, 1.15, ring_col, a=0.2, th=1.8, spd=0.6, dashes=8, duty=0.5)],
        emit=em,
        halos=[halo(1.2, 2.2, ring_col, a=halo_a, pulsing=0.03, spd=1.6)],
    )

def aura_spec(cols, ring_col, halo_a=0.2, n_glow=18, n_dot=14, burst_=False):
    em = [
        rise('p_glow', n_glow, cols, spread=0.65, y0=0.0, y1=2.4, rate=0.5, sway=0.25, swspd=2.6, size=0.15, sizev=-0.3, a=0.85, tw=0.4),
        rise('p_dot', n_dot, cols, spread=0.9, y0=0.05, y1=2.7, rate=0.4, sway=0.35, swspd=2.0, size=0.055, a=0.85, tw=0.6),
        orbit('p_glow', 8, cols, r=1.05, y=1.2, spd=0.8, size=0.12, a=0.7, tw=0.5, radv=0.22, yamp=0.45),
    ]
    if burst_:
        em.append(burst('p_star', 12, cols, period=2.1, dur=0.9, speed=2.6, grav=1.4, y=1.2, up=0.45, upvar=0.3, size=0.10, a=0.85))
    return spec(
        rings=[pulse(1.0, 0.04, ring_col, a=0.5, th=2.6, amp=0.07, spd=2.8), pulse(0.8, 1.2, ring_col, a=0.3, th=2.0, amp=0.09, spd=3.4), expand(0.5, 1.9, 0.06, ring_col, a=0.35, th=2.0, spd=0.65, waves=2)],
        emit=em,
        halos=[halo(1.15, 2.3, ring_col, a=halo_a, pulsing=0.06, spd=2.8)],
    )

def beams_spec(col, cols, ring_col, halo_a=0.16, n=10, ln=3.8, spin=0.4, extra=None):
    em = [
        orbit('p_star', 10, cols, r=1.25, y=1.3, spd=0.5, size=0.13, a=0.9, tw=0.7, radv=0.2, yamp=0.35),
        rise('p_glow', 14, cols, spread=0.8, y0=0.05, y1=2.8, rate=0.4, sway=0.2, size=0.11, a=0.75, tw=0.4),
    ]
    if extra:
        em.extend(extra)
    return spec(
        rings=[pulse(1.1, 0.04, ring_col, a=0.5, th=2.4, amp=0.05, spd=2.4), dashed(1.28, 1.15, ring_col, a=0.22, th=1.8, spd=0.7, dashes=10, duty=0.5)],
        emit=em,
        halos=[halo(1.3, 2.4, ring_col, a=halo_a, pulsing=0.05, spd=2.2)],
        beams_=beams(n, col, a=0.42, th=3.4, r0=0.16, r1=1.45, ln=ln, spin=spin, y0=0.12),
    )

def fire_spec(cols, ring_col, halo_a=0.2, blue=False):
    extra = [orbit('p_dot', 10, cols, r=1.0, y=1.3, spd=1.3, size=0.055, a=0.9, tw=0.5, radv=0.25, yamp=0.5)]
    return ember_spec(cols, ring_col, halo_a=halo_a, n=30, burst_=True, extra=extra)

def lightning_spec(col, cols, ring_col, halo_a=0.16, n=5, extra=None):
    em = [
        orbit('p_glow', 10, cols, r=1.1, y=1.2, spd=1.1, size=0.12, a=0.8, tw=0.6, radv=0.2, yamp=0.35),
        rise('p_dot', 12, cols, spread=0.85, y0=0.05, y1=2.6, rate=0.5, sway=0.25, swspd=2.8, size=0.055, a=0.9, tw=0.6),
    ]
    if extra:
        em.extend(extra)
    return spec(
        rings=[pulse(1.05, 0.04, ring_col, a=0.55, th=2.6, amp=0.08, spd=4.2), dashed(1.28, 1.2, ring_col, a=0.3, th=2.0, spd=1.4, dashes=8, duty=0.5)],
        emit=em,
        halos=[halo(1.2, 2.3, ring_col, a=halo_a, pulsing=0.09, spd=7.0)],
        lightning_=lightning(n, col, a=0.92, th=2.8, y0=0.12, y1=2.25, rad=1.0, jag=0.38, rate=11.0, steps=5),
    )

# ---------------------------------------------------------------- assign emotes
# golden / magic sparkles
add("Glitter", sparkle_spec([(1.0, 0.45, 0.82), (1.0, 0.72, 0.92), (1.0, 0.88, 0.55), (1.0, 0.96, 0.85)], ring_col=(1.0, 0.55, 0.85), n_orbit=14, n_rise=14, n_fall=14, halo_a=0.14))
add("BIBBIDIBA", sparkle_spec([(0.72, 0.55, 1.0), (1.0, 0.62, 0.9), (0.55, 0.88, 1.0), (1.0, 0.95, 0.75)], ring_col=(0.72, 0.62, 1.0), n_orbit=14, n_rise=14, n_fall=10, halo_a=0.15))
add("Boop!", sparkle_spec([(0.55, 0.92, 1.0), (1.0, 0.62, 0.88), (1.0, 0.95, 0.7)], ring_col=(1.0, 0.7, 0.92), n_orbit=9, n_rise=9, n_fall=0, r=0.95, halo_a=0.12))
add("Dream Feet", sparkle_spec(PASTEL, ring_col=(0.82, 0.74, 1.0), n_orbit=10, n_rise=12, n_fall=0, halo_a=0.12))
add("Dream Stance", sparkle_spec(PASTEL, ring_col=(0.85, 0.78, 1.0), n_orbit=10, n_rise=12, n_fall=0, halo_a=0.12))
add("Chandelier", sparkle_spec([(1.0, 0.95, 0.78), (1.0, 0.88, 0.6), (0.9, 0.96, 1.0)], ring_col=(1.0, 0.9, 0.65), glyph='p_diamond', n_orbit=12, n_rise=14, n_fall=10, halo_a=0.13))
add("Diamond Throne", sparkle_spec([(0.62, 0.9, 1.0), (0.85, 0.97, 1.0), (1.0, 1.0, 1.0)], ring_col=(0.62, 0.88, 1.0), glyph='p_diamond', n_orbit=12, n_rise=12, n_fall=8, halo_a=0.14))
add("Crowning Achievement", sparkle_spec(GOLD + WHITE_GOLD, ring_col=GOLD[0], n_orbit=12, n_rise=12, n_fall=8, halo_a=0.14))
add("Aura Transfer", aura_spec([(0.35, 0.95, 1.0), (1.0, 0.45, 0.88), (0.75, 0.65, 1.0)], (0.5, 0.85, 1.0), halo_a=0.2, burst_=True))
add("Brite Blade Dance", sparkle_spec([(1.0, 0.45, 0.85), (0.4, 0.9, 1.0), (1.0, 0.95, 0.9)], ring_col=(1.0, 0.5, 0.88), n_orbit=14, n_rise=12, n_fall=8, halo_a=0.16))
add("Brite Moves", sparkle_spec([(1.0, 0.5, 0.85), (0.45, 0.9, 1.0), (1.0, 0.95, 0.9)], ring_col=(0.5, 0.9, 1.0), n_orbit=12, n_rise=12, n_fall=6, halo_a=0.14))
add("Glowstar", star_spec(GOLD + WHITE_GOLD, GOLD[0], n=12, halo_a=0.18))
add("Glowsticks", spec(
    rings=[pulse(1.05, 0.04, (0.35, 1.0, 0.55), a=0.5, th=2.6, amp=0.06, spd=4.0), pulse(1.2, 1.15, (1.0, 0.4, 0.85), a=0.38, th=2.2, amp=0.06, spd=3.2), dashed(1.33, 0.06, (0.35, 0.88, 1.0), a=0.4, th=2.0, spd=1.6, dashes=10, duty=0.5)],
    emit=[
        orbit('p_glow', 16, NEON, r=1.2, y=1.2, spd=1.0, size=0.16, a=0.9, tw=0.7, radv=0.2, yamp=0.45),
        orbit('p_dot', 12, NEON, r=0.95, y=1.3, spd=-1.4, size=0.07, a=0.9, tw=0.6, radv=0.2, yamp=0.35),
        rise('p_glow', 12, NEON, spread=0.85, y0=0.05, y1=2.5, rate=0.45, sway=0.25, size=0.1, a=0.75, tw=0.6),
    ],
    halos=[halo(1.2, 2.3, (0.45, 0.95, 0.75), a=0.16, pulsing=0.07, spd=4.0)],
))
add("Stargazing", star_spec([(0.72, 0.82, 1.0), (1.0, 0.95, 0.75), (0.62, 0.55, 1.0), (0.85, 0.95, 1.0)], (0.55, 0.68, 1.0), n=16, halo_a=0.11, extra_glyph='p_star'))
add("Moon Bounce", star_spec([(1.0, 0.95, 0.72), (0.78, 0.86, 1.0), (1.0, 1.0, 0.92)], (1.0, 0.92, 0.68), n=12, halo_a=0.12, extra_glyph='p_moon'))
add("GALAXIAN", portal_spec(GALAXY, GALAXY[0], halo_a=0.17, glyph='p_star5', r=1.2, dash_spd=1.3))
add("Black Hole Roller", portal_spec([(0.35, 0.16, 0.55), (0.62, 0.32, 0.95), (0.9, 0.55, 1.0), (0.22, 0.08, 0.4)], (0.55, 0.3, 0.95), halo_a=0.22, glyph='p_glow', r=1.25, dash_spd=2.0))
add("Dimensional", portal_spec([(0.3, 0.85, 1.0), (0.55, 0.5, 1.0), (0.9, 0.95, 1.0), (0.75, 0.45, 1.0)], (0.4, 0.8, 1.0), halo_a=0.17, glyph='p_star', r=1.1, dash_spd=1.8))
add("Whirlwind", portal_spec(SILVER + [(0.62, 0.88, 1.0)], (0.75, 0.9, 1.0), halo_a=0.12, glyph='p_petal', r=1.2, dash_spd=3.0))

# ---- snow / ice / water
add("Snow Day", snow_spec([(0.95, 0.98, 1.0), (0.8, 0.92, 1.0), (1.0, 1.0, 1.0)], (0.62, 0.86, 1.0), n_fall=28, halo_a=0.1))
add("All I Want For Christmas Is You", snow_spec([(0.95, 0.98, 1.0), (0.82, 0.92, 1.0), (1.0, 0.9, 0.6)], (1.0, 0.86, 0.6), n_fall=22, n_orbit=8, halo_a=0.11, extra=[orbit('p_star', 8, GOLD, r=1.3, y=1.25, spd=0.55, size=0.12, a=0.85, tw=0.7, yamp=0.25)]))
add("Icy Wind", spec(
    rings=[pulse(1.1, 0.04, ICE[2], a=0.5, th=2.4, amp=0.05, spd=2.6), dashed(1.3, 1.15, ICE[0], a=0.34, th=2.2, spd=2.6, dashes=9, duty=0.55), expand(0.5, 2.1, 0.05, ICE[1], a=0.35, th=2.0, spd=0.9, waves=2)],
    emit=[
        fall('p_snow', 18, ICE, spread=1.3, y0=2.8, y1=0.1, rate=0.42, sway=0.4, swspd=2.4, size=0.14, a=0.92, tw=0.2),
        orbit('p_snow', 8, ICE, r=1.15, y=1.25, spd=1.5, size=0.12, a=0.85, tw=0.3, radv=0.2, yamp=0.35),
        orbit('p_glow', 8, ICE, r=1.3, y=1.15, spd=1.2, size=0.1, a=0.6, tw=0.4, radv=0.15, yamp=0.2),
    ],
    halos=[halo(1.2, 2.2, ICE[2], a=0.14, pulsing=0.04, spd=2.2)],
))
add("Ice Sculptor", sparkle_spec(ICE + [(1.0, 1.0, 1.0)], ring_col=ICE[2], glyph='p_diamond', n_orbit=12, n_rise=12, n_fall=10, halo_a=0.12))
add("Waterworks", spec(
    rings=[pulse(0.85, 0.04, WATER[0], a=0.5, th=2.4, amp=0.05, spd=2.6), solid(0.55, 0.03, WATER[1], a=0.35, th=2.0)],
    emit=[
        fountain('p_drop', 26, WATER, y0=1.6, period=0.82, speed_up=2.5, speed_side=1.0, grav=5.2, spread=0.05, side=1, size=0.115, a=0.95),
        rise('p_bubble', 8, WATER, spread=0.6, y0=0.25, y1=1.5, rate=0.26, sway=0.25, size=0.12, a=0.65, tw=0.3),
    ],
    halos=[halo(1.2, 2.0, WATER[0], a=0.12, pulsing=0.04, spd=2.4)],
))
add("Surf's Up!", spec(
    rings=[pulse(1.1, 0.04, WATER[0], a=0.5, th=2.6, amp=0.06, spd=2.8), expand(0.5, 2.2, 0.05, WATER[1], a=0.45, th=2.2, spd=1.0, waves=2)],
    emit=[
        fountain('p_drop', 30, WATER, y0=0.75, period=0.9, speed_up=2.7, speed_side=1.7, grav=4.8, spread=0.25, side=0, size=0.115, a=0.95),
        rise('p_bubble', 10, WATER, spread=0.9, y0=0.1, y1=2.0, rate=0.35, sway=0.3, size=0.13, a=0.7, tw=0.3),
        orbit('p_drop', 8, WATER, r=1.15, y=1.2, spd=1.1, size=0.11, a=0.85, tw=0.2, radv=0.2, yamp=0.4),
    ],
    halos=[halo(1.1, 2.2, WATER[0], a=0.13, pulsing=0.05, spd=3.0)],
))
add("Big Wave", spec(
    rings=[pulse(1.2, 0.04, WATER[0], a=0.5, th=2.8, amp=0.07, spd=2.4), expand(0.5, 2.6, 0.05, WATER[1], a=0.5, th=2.4, spd=0.8, waves=3)],
    emit=[
        fountain('p_drop', 34, WATER, y0=0.6, period=1.0, speed_up=3.0, speed_side=2.0, grav=4.6, spread=0.3, side=0, size=0.13, a=0.95),
        rise('p_bubble', 12, WATER, spread=1.0, y0=0.1, y1=2.2, rate=0.34, sway=0.32, size=0.15, a=0.7, tw=0.3),
        orbit('p_glow', 8, WATER, r=1.25, y=1.1, spd=0.9, size=0.1, a=0.6, tw=0.4, radv=0.15, yamp=0.25),
    ],
    halos=[halo(1.1, 2.3, WATER[0], a=0.15, pulsing=0.05, spd=2.8)],
))
add("A Tear In Space (Airlock)", spec(
    rings=[pulse(1.15, 0.04, (0.45, 0.6, 1.0), a=0.42, th=2.2, amp=0.06, spd=1.8), dashed(1.32, 1.2, (0.62, 0.75, 1.0), a=0.28, th=1.8, spd=0.5, dashes=9, duty=0.5)],
    emit=[
        orbit('p_drop', 10, [(0.55, 0.75, 1.0), (0.78, 0.88, 1.0), (0.62, 0.55, 1.0)], r=1.15, y=1.25, spd=0.35, size=0.11, a=0.88, tw=0.5, radv=0.2, yamp=0.4),
        orbit('p_star', 10, [(0.72, 0.85, 1.0), (0.95, 0.95, 1.0), (0.72, 0.62, 1.0)], r=1.35, y=1.2, spd=0.28, size=0.11, a=0.85, tw=0.8, radv=0.15, yamp=0.35),
        rise('p_glow', 10, [(0.5, 0.68, 1.0), (0.72, 0.62, 1.0)], spread=0.9, y0=0.05, y1=2.4, rate=0.22, sway=0.25, size=0.09, a=0.65, tw=0.6),
    ],
    halos=[halo(1.2, 2.2, (0.5, 0.68, 1.0), a=0.13, pulsing=0.04, spd=1.6)],
))

# ---- fire
add("Cleansing Flame", fire_spec(BLUE_FIRE, BLUE_FIRE[0], halo_a=0.22))
add("Hellfire Dance", fire_spec(FIRE, (1.0, 0.42, 0.15), halo_a=0.22))
add("Hell Again", fire_spec(RED + FIRE, (1.0, 0.32, 0.16), halo_a=0.2))
add("Burn Ya Bass Off", wave_spec(FIRE, (1.0, 0.55, 0.2), halo_a=0.2, n_rings=3, r1=2.4, spd=1.1, extra_emit=[rise('p_glow', 20, FIRE, spread=0.6, y0=0.0, y1=2.4, rate=0.55, sway=0.25, size=0.14, sizev=-0.3, a=0.9, tw=0.45)]))
add("Burning Bridges", spec(
    rings=[pulse(1.05, 0.04, (1.0, 0.45, 0.18), a=0.55, th=2.6, amp=0.06, spd=3.0), expand(0.5, 2.0, 0.06, (1.0, 0.6, 0.25), a=0.4, th=2.0, spd=0.7, waves=2)],
    emit=[
        rise('p_glow', 26, FIRE, spread=0.75, y0=0.0, y1=2.5, rate=0.5, sway=0.3, swspd=2.2, size=0.14, sizev=-0.3, a=0.88, tw=0.45),
        rise('p_dot', 16, [(0.3, 0.28, 0.3), (0.5, 0.46, 0.45), (0.85, 0.55, 0.3)], spread=0.95, y0=0.1, y1=2.8, rate=0.30, sway=0.4, swspd=1.4, size=0.12, sizev=0.4, a=0.5, tw=0.2),
        burst('p_dot', 14, FIRE, period=1.9, dur=0.8, speed=2.6, grav=2.4, y=1.0, up=0.5, upvar=0.25, size=0.07, a=0.85),
    ],
    halos=[halo(1.05, 2.2, (1.0, 0.45, 0.18), a=0.2, pulsing=0.05, spd=3.0)],
))
add("Dragon's Challenge", fire_spec(FIRE, (1.0, 0.5, 0.18), halo_a=0.2))
add("Cauldron Chill", bubble_spec(POISON + [(0.6, 1.0, 0.5), (0.85, 1.0, 0.6)], (0.4, 0.95, 0.4), n=20, halo_a=0.16))

# ---- bubbles
add("Blowing Bubbles", bubble_spec([(0.72, 0.9, 1.0), (1.0, 0.78, 0.95), (0.8, 1.0, 0.92), (1.0, 0.95, 0.78)], (0.62, 0.86, 1.0), n=18, halo_a=0.1))

# ---- hearts
add("Heartburst", heart_spec(PINK + ROSE, (1.0, 0.42, 0.62), n=16, halo_a=0.16, burst_n=12))
add("Heart Sign", heart_spec([(1.0, 0.45, 0.62), (1.0, 0.66, 0.78), (1.0, 0.82, 0.88)], (1.0, 0.5, 0.65), n=10, halo_a=0.12, burst_n=6))
add("Heart of a King", heart_spec(GOLD + ROSE, (1.0, 0.78, 0.35), n=12, halo_a=0.15, burst_n=8))
add("Cupid's Arrow", heart_spec(ROSE + PINK, (1.0, 0.48, 0.62), n=12, halo_a=0.14, burst_n=10))
add("BIG FEELING", heart_spec([(1.0, 0.35, 0.7), (1.0, 0.55, 0.85), (1.0, 0.78, 0.92)], (1.0, 0.45, 0.78), n=18, halo_a=0.17, burst_n=14))
add("brokenhearted", heart_spec([(0.55, 0.65, 1.0), (0.72, 0.78, 1.0), (0.85, 0.7, 1.0)], (0.6, 0.68, 1.0), n=12, halo_a=0.12, burst_n=6, y1=1.9))

# ---- confetti / celebration / money
add("And The Crowd Goes Wild", confetti_spec(CONFETTI, GOLD[0], halo_a=0.11))
add("Champion's Celebration", confetti_spec(CONFETTI + GOLD, GOLD[0], halo_a=0.13))
add("Winner!", confetti_spec(CONFETTI + GOLD, GOLD[0], n_fall=28, n_burst=20, halo_a=0.13))
add("Sweet Victory", confetti_spec(CONFETTI + GOLD, GOLD[1], n_fall=30, n_burst=20, halo_a=0.12))
add("Congratulations", confetti_spec(CONFETTI, (1.0, 0.6, 0.8), n_fall=28, n_burst=20, halo_a=0.1))
add("Hooray", confetti_spec(CONFETTI, (1.0, 0.75, 0.4), n_fall=26, n_burst=18, halo_a=0.1))
add("Jubilation", confetti_spec(CONFETTI + GOLD, (1.0, 0.7, 0.45), n_fall=28, n_burst=20, halo_a=0.11))
add("GOAL!", confetti_spec([(0.45, 1.0, 0.55), (1.0, 0.92, 0.4), (1.0, 1.0, 1.0)], (0.5, 1.0, 0.6), n_fall=22, n_burst=14, halo_a=0.1))
add("Make It Rain", spec(
    rings=[pulse(1.15, 0.04, BILLS[0], a=0.48, th=2.4, amp=0.05, spd=2.4), dashed(1.32, 1.15, GOLD[0], a=0.24, th=1.8, spd=0.8, dashes=8, duty=0.5)],
    emit=[
        fall('p_bill', 30, BILLS, spread=1.35, y0=3.0, y1=0.1, rate=0.42, sway=0.38, swspd=2.0, size=0.2, a=0.95, tw=0.0),
        rise('p_star', 10, GOLD, spread=0.8, y0=0.1, y1=2.6, rate=0.36, sway=0.22, size=0.1, a=0.82, tw=0.7),
        orbit('p_glow', 8, BILLS + GOLD, r=1.2, y=1.2, spd=0.6, size=0.11, a=0.65, tw=0.5, radv=0.2, yamp=0.3),
    ],
    halos=[halo(1.2, 2.1, GOLD[0], a=0.12, pulsing=0.04, spd=2.4)],
))

# ---- music / notes / bass waves
add("Dreamy Keys", notes_spec(PASTEL, (0.8, 0.72, 1.0), n=12, halo_a=0.12))
add("Xylo-bone", notes_spec(XYLO, XYLO[1], n=14, halo_a=0.12))
add("Jukebox Lean", notes_spec([(1.0, 0.82, 0.4), (1.0, 0.55, 0.45), (0.55, 0.85, 1.0)], (1.0, 0.75, 0.4), n=12, halo_a=0.12))
add("Sing Along", notes_spec([(1.0, 0.5, 0.8), (0.55, 0.82, 1.0), (1.0, 0.9, 0.6)], (1.0, 0.62, 0.82), n=14, halo_a=0.12))
add("Island Vibes", notes_spec([(0.45, 0.95, 0.55), (1.0, 0.88, 0.4), (1.0, 0.65, 0.35)], (1.0, 0.85, 0.45), n=12, halo_a=0.12))
add("Pump up the Jam", notes_spec([(1.0, 0.88, 0.35), (0.5, 1.0, 0.55), (1.0, 0.5, 0.75), (0.55, 0.85, 1.0)], (1.0, 0.82, 0.4), n=14, halo_a=0.12))
add("A-meow-zing Beat", notes_spec([(1.0, 0.65, 0.8), (1.0, 0.88, 0.5), (0.65, 0.9, 1.0)], (1.0, 0.7, 0.82), n=12, halo_a=0.1))
add("Rock Out", notes_spec([(1.0, 0.4, 0.35), (1.0, 0.82, 0.35), (0.92, 0.92, 0.95)], (1.0, 0.5, 0.4), n=12, halo_a=0.11))
add("Drum Roll", wave_spec([(1.0, 0.82, 0.45), (1.0, 0.55, 0.3), (1.0, 0.95, 0.8)], (1.0, 0.72, 0.4), halo_a=0.12, n_rings=3, r1=2.2, spd=1.6))
add("Beat Chopper", wave_spec([(1.0, 0.45, 0.85), (0.5, 0.88, 1.0), (1.0, 0.95, 0.85)], (1.0, 0.5, 0.85), halo_a=0.13, n_rings=3, r1=2.3, spd=1.3))
add("Boom Boom Bass", wave_spec([(0.68, 0.5, 1.0), (0.4, 0.72, 1.0), (0.88, 0.82, 1.0)], (0.62, 0.55, 1.0), halo_a=0.14, n_rings=3, r1=2.5, spd=1.1))
add("Bass Flexer", wave_spec([(0.4, 0.92, 1.0), (1.0, 0.88, 0.35), (0.85, 0.97, 1.0)], (0.45, 0.9, 1.0), halo_a=0.13, n_rings=3, r1=2.3, spd=1.2))
add("Bounce Wit' It", wave_spec([(1.0, 0.5, 0.8), (0.55, 0.85, 1.0), (1.0, 0.92, 0.6)], (1.0, 0.6, 0.82), halo_a=0.12, n_rings=3, r1=2.2, spd=1.3))
add("Mic Drop", wave_spec([(1.0, 0.84, 0.42), (1.0, 0.95, 0.75), (0.72, 0.86, 1.0)], (1.0, 0.84, 0.45), halo_a=0.13, n_rings=3, r1=2.4, spd=1.0, extra_emit=[orbit('p_star', 8, GOLD, r=1.3, y=1.3, spd=0.6, size=0.12, a=0.85, tw=0.7, yamp=0.25)]))

# ---- beams / royal / hero
add("Hero's Beacon", beams_spec((0.45, 0.82, 1.0), [(0.62, 0.9, 1.0), (1.0, 0.96, 0.8), (0.5, 0.72, 1.0)], (0.5, 0.85, 1.0), halo_a=0.18, n=12, ln=4.2, spin=0.35))
add("Bat Signal", beams_spec((1.0, 0.9, 0.55), [(1.0, 0.88, 0.5), (0.95, 0.95, 0.85)], (1.0, 0.88, 0.5), halo_a=0.16, n=7, ln=5.0, spin=0.22))
add("Behold!", beams_spec((1.0, 0.85, 0.45), GOLD + WHITE_GOLD, GOLD[0], halo_a=0.17, n=12, ln=3.8, spin=0.45))
add("Feelin' Royal", beams_spec((1.0, 0.82, 0.38), GOLD + [(0.9, 0.75, 1.0)], GOLD[0], halo_a=0.16, n=10, ln=3.6, spin=0.38))
add("Claim The Throne", beams_spec((1.0, 0.8, 0.35), GOLD + WHITE_GOLD, GOLD[1], halo_a=0.16, n=10, ln=4.0, spin=0.3))
add("Showtime", beams_spec((1.0, 0.78, 0.4), GOLD + PINK + CYAN, (1.0, 0.8, 0.45), halo_a=0.15, n=10, ln=3.8, spin=0.5))

# ---- lightning / electric
add("Summoning Jutsu", lightning_spec((0.55, 0.82, 1.0), [(0.45, 0.75, 1.0), (0.72, 0.92, 1.0), (0.3, 0.55, 1.0)], (0.45, 0.75, 1.0), halo_a=0.18, n=5))
add("Blanka Backflip", lightning_spec((0.75, 1.0, 0.45), [(0.55, 1.0, 0.45), (1.0, 0.95, 0.5), (0.85, 1.0, 0.7)], (0.55, 1.0, 0.5), halo_a=0.17, n=4))
add("Flash Kick", lightning_spec((1.0, 0.95, 0.45), YELLOW + [(1.0, 1.0, 0.85)], (1.0, 0.9, 0.4), halo_a=0.16, n=4))
add("Master of Puppets", lightning_spec((0.85, 0.55, 1.0), PURPLE_RED + [(1.0, 0.4, 0.35)], (0.72, 0.4, 0.95), halo_a=0.17, n=5))
add("Headbanger", lightning_spec((1.0, 0.45, 0.4), RED + [(0.85, 0.6, 1.0)], (1.0, 0.42, 0.38), halo_a=0.16, n=4))

# ---- shockwaves / impacts
add("HULK SMASH!", spec(
    rings=[expand(0.35, 3.4, 0.05, GREEN[0], a=0.7, th=3.6, spd=1.25, waves=3, segs=44), pulse(1.0, 0.04, GREEN[0], a=0.5, th=2.6, amp=0.06, spd=3.0)],
    emit=[
        burst('p_dot', 22, GREEN + [(0.75, 0.8, 0.7)], period=1.55, dur=0.75, speed=4.2, grav=3.2, y=0.6, up=0.45, upvar=0.3, size=0.1, a=0.95),
        rise('p_glow', 18, GREEN, spread=0.8, y0=0.0, y1=2.5, rate=0.5, sway=0.25, size=0.14, sizev=-0.3, a=0.85, tw=0.4),
        orbit('p_dot', 10, GREEN, r=1.1, y=1.1, spd=1.4, size=0.06, a=0.85, tw=0.5, radv=0.2, yamp=0.3),
    ],
    halos=[halo(1.1, 2.2, GREEN[0], a=0.17, pulsing=0.06, spd=4.0)],
))
add("earthquake", spec(
    rings=[expand(0.35, 3.2, 0.05, SAND[0], a=0.62, th=3.4, spd=1.1, waves=3, segs=44), pulse(1.05, 0.04, SAND[0], a=0.45, th=2.4, amp=0.07, spd=4.5)],
    emit=[
        burst('p_dot', 20, SAND + [(0.6, 0.52, 0.42)], period=1.7, dur=0.85, speed=3.6, grav=3.6, y=0.5, up=0.5, upvar=0.3, size=0.11, a=0.9),
        fall('p_dot', 14, SAND, spread=1.4, y0=2.6, y1=0.1, rate=0.5, sway=0.2, size=0.07, a=0.75, tw=0.2),
    ],
    halos=[halo(0.9, 2.2, SAND[0], a=0.12, pulsing=0.05, spd=4.5)],
))
add("Mind Blown", spec(
    rings=[expand(0.3, 2.8, 0.06, ORANGE[0], a=0.65, th=3.0, spd=1.1, waves=2), pulse(1.05, 0.04, ORANGE[0], a=0.45, th=2.4, amp=0.05, spd=3.0)],
    emit=[
        burst('p_star', 18, ORANGE + PINK + YELLOW, period=1.8, dur=0.9, speed=3.8, grav=2.0, y=1.55, up=0.4, upvar=0.35, size=0.14, a=0.95),
        burst('p_glow', 14, ORANGE + [(1.0, 0.85, 0.5)], period=1.8, dur=0.8, speed=2.8, grav=1.6, y=1.55, up=0.4, upvar=0.3, size=0.16, a=0.8),
        orbit('p_dot', 10, YELLOW, r=1.15, y=1.3, spd=1.5, size=0.055, a=0.85, tw=0.6, radv=0.2, yamp=0.3),
    ],
    halos=[halo(1.3, 2.2, ORANGE[0], a=0.16, pulsing=0.06, spd=3.6)],
))
add("It's Dynamite!", spec(
    rings=[expand(0.35, 2.9, 0.05, ORANGE[0], a=0.65, th=3.2, spd=1.2, waves=3), pulse(1.0, 0.04, YELLOW[0], a=0.45, th=2.4, amp=0.06, spd=4.0)],
    emit=[
        burst('p_dot', 24, ORANGE + YELLOW + FIRE, period=1.5, dur=0.75, speed=4.4, grav=3.0, y=1.1, up=0.4, upvar=0.3, size=0.09, a=0.95),
        burst('p_star', 12, YELLOW + [FIRE[3]], period=1.5, dur=0.7, speed=3.4, grav=2.2, y=1.2, up=0.4, upvar=0.3, size=0.14, a=0.9),
        rise('p_glow', 14, FIRE, spread=0.7, y0=0.05, y1=2.4, rate=0.5, sway=0.25, size=0.13, sizev=-0.3, a=0.85, tw=0.45),
    ],
    halos=[halo(1.15, 2.3, ORANGE[0], a=0.18, pulsing=0.07, spd=4.5)],
))
add("Chainsaw Dance", spec(
    rings=[pulse(1.0, 0.04, ORANGE[0], a=0.45, th=2.4, amp=0.05, spd=4.5)],
    emit=[
        burst('p_dot', 20, ORANGE + YELLOW + [(1.0, 0.9, 0.7)], period=0.9, dur=0.5, speed=3.0, grav=3.2, y=1.15, up=0.45, upvar=0.3, size=0.07, a=0.92, off=0.2),
        rise('p_dot', 12, ORANGE + FIRE, spread=0.75, y0=0.1, y1=2.2, rate=0.6, sway=0.3, size=0.055, a=0.8, tw=0.5),
    ],
    halos=[halo(1.15, 2.0, ORANGE[0], a=0.13, pulsing=0.05, spd=4.0)],
))
add("Shoryuken!", spec(
    rings=[pulse(1.0, 0.04, ORANGE[0], a=0.5, th=2.4, amp=0.05, spd=3.4)],
    emit=[
        rise('p_glow', 22, FIRE, spread=0.55, y0=0.0, y1=2.8, rate=0.7, sway=0.2, swspd=2.4, size=0.15, sizev=-0.3, a=0.9, tw=0.45),
        rise('p_dot', 14, ORANGE + YELLOW, spread=0.8, y0=0.05, y1=3.0, rate=0.5, sway=0.3, size=0.06, a=0.85, tw=0.5),
        orbit('p_glow', 8, FIRE, r=0.95, y=1.2, spd=1.3, size=0.11, a=0.7, tw=0.5, radv=0.2, yamp=0.4),
    ],
    halos=[halo(1.15, 2.2, ORANGE[0], a=0.17, pulsing=0.05, spd=3.2)],
))

# ---- aura / dark / demonic
add("Demonic Dab & Hop", aura_spec(PURPLE_RED + [(1.0, 0.4, 0.25)], (0.72, 0.3, 0.85), halo_a=0.22, burst_=True))
add("Dark Thoughts", aura_spec(DARKPURPLE + [(0.55, 0.4, 0.75)], (0.45, 0.25, 0.7), halo_a=0.22))
add("Dark Side", aura_spec(DARKPURPLE + RED, (0.55, 0.22, 0.6), halo_a=0.22))
add("Evil Plan", aura_spec([(0.4, 0.9, 0.45), (0.62, 0.4, 0.9), (0.3, 0.7, 0.4)], (0.45, 0.85, 0.5), halo_a=0.17))
add("Freddy's Coming", aura_spec([(0.55, 0.3, 0.25), (0.85, 0.35, 0.25), (0.4, 0.25, 0.3)], (0.7, 0.3, 0.25), halo_a=0.2))
add("We are Venom", aura_spec([(0.35, 0.25, 0.55), (0.55, 0.35, 0.85), (0.75, 0.75, 0.9)], (0.42, 0.3, 0.68), halo_a=0.24))
add("Beast Blastin'", spec(
    rings=[pulse(1.0, 0.04, (1.0, 0.48, 0.2), a=0.55, th=2.8, amp=0.08, spd=4.2), expand(0.45, 2.2, 0.06, (1.0, 0.6, 0.25), a=0.45, th=2.4, spd=1.2, waves=2)],
    emit=[
        rise('p_glow', 24, FIRE + PURPLE, spread=0.75, y0=0.0, y1=2.6, rate=0.55, sway=0.3, swspd=2.6, size=0.15, sizev=-0.3, a=0.88, tw=0.45),
        rise('p_dot', 16, ORANGE + PURPLE, spread=0.9, y0=0.05, y1=2.8, rate=0.42, sway=0.35, size=0.06, a=0.88, tw=0.6),
        orbit('p_star', 10, ORANGE + PURPLE, r=1.25, y=1.25, spd=1.0, size=0.12, a=0.85, tw=0.6, radv=0.2, yamp=0.4),
    ],
    halos=[halo(1.15, 2.4, (1.0, 0.5, 0.25), a=0.2, pulsing=0.07, spd=3.8)],
))
add("Potted Groot Dance", leaves_spec(LEAF + [(0.75, 0.95, 0.55)], (0.45, 0.86, 0.4), n_fall=18, halo_a=0.12))
add("Sand Walk", spec(
    rings=[expand(0.35, 1.7, 0.04, SAND[0], a=0.45, th=2.2, spd=1.0, waves=2), pulse(0.8, 0.03, SAND[0], a=0.4, th=2.0, amp=0.08, spd=3.0)],
    emit=[
        rise('p_dot', 18, SAND, spread=0.85, y0=0.0, y1=1.0, rate=0.5, sway=0.35, swspd=2.6, size=0.09, sizev=0.3, a=0.65, tw=0.1),
        orbit('p_dot', 10, SAND, r=0.95, y=0.35, spd=1.2, size=0.06, a=0.7, tw=0.2, radv=0.25, yamp=0.15),
    ],
    halos=[halo(0.6, 1.8, SAND[0], a=0.1, pulsing=0.03, spd=2.4)],
))

# ---- extra themed emotes (part 1: sparkle / stage / sound)
add("Miku Live", spec(
    rings=[pulse(1.1, 0.04, CYAN[0], a=0.5, th=2.4, amp=0.06, spd=3.6), expand(0.5, 2.1, 0.05, (1.0, 0.45, 0.82), a=0.4, th=2.2, spd=1.0, waves=2), dashed(1.28, 1.15, CYAN[0], a=0.34, th=2.0, spd=1.2, dashes=12, duty=0.5)],
    emit=[
        orbit('p_note', 12, [(0.35, 0.95, 1.0), (1.0, 0.45, 0.85), (0.6, 1.0, 0.75), (1.0, 0.92, 0.4)], r=1.2, y=1.25, spd=0.9, size=0.16, a=0.95, tw=0.25, radv=0.18, yamp=0.35),
        rise('p_star', 14, [(0.35, 0.95, 1.0), (1.0, 0.45, 0.85), (1.0, 0.95, 0.7)], spread=0.85, y0=0.05, y1=2.6, rate=0.42, sway=0.25, size=0.11, a=0.85, tw=0.8),
        orbit('p_glow', 10, [(1.0, 0.5, 0.9), (0.4, 0.9, 1.0)], r=0.95, y=1.2, spd=-1.2, size=0.12, a=0.7, tw=0.5, radv=0.2, yamp=0.4),
    ],
    halos=[halo(1.2, 2.3, (0.45, 0.75, 1.0), a=0.16, pulsing=0.06, spd=3.4)],
    beams_=beams(6, (0.45, 0.85, 1.0), a=0.30, th=2.8, r0=0.2, r1=1.6, ln=3.2, spin=-0.35, y0=0.12),
))
add("Wednesday's Dance", aura_spec([(0.42, 0.36, 0.68), (0.62, 0.52, 0.92), (0.3, 0.28, 0.5)], (0.45, 0.4, 0.78), halo_a=0.2, burst_=False))
add("Hot Marat", fire_spec([(1.0, 0.35, 0.18), (1.0, 0.58, 0.22), (1.0, 0.82, 0.4)], (1.0, 0.48, 0.2), halo_a=0.2))
add("Pirouette", sparkle_spec([(1.0, 0.62, 0.86), (1.0, 0.82, 0.94), (1.0, 0.95, 0.8), (0.82, 0.72, 1.0)], ring_col=(1.0, 0.66, 0.88), n_orbit=12, n_rise=12, n_fall=8, halo_a=0.14))
add("Stupid Sexy Skiing", snow_spec([(0.95, 0.98, 1.0), (0.8, 0.92, 1.0), (1.0, 0.9, 0.7)], (0.68, 0.86, 1.0), n_fall=20, n_orbit=6, halo_a=0.1))
add("BPM Breakdown", wave_spec([(0.4, 0.9, 1.0), (0.85, 0.5, 1.0), (1.0, 0.95, 0.8)], (0.5, 0.8, 1.0), halo_a=0.14, n_rings=3, r1=2.4, spd=1.4))
add("Blinding Lights", beams_spec((1.0, 0.3, 0.42), [(1.0, 0.35, 0.45), (0.35, 0.9, 1.0), (1.0, 0.9, 0.95)], (1.0, 0.4, 0.5), halo_a=0.16, n=10, ln=4.0, spin=0.5))
add("Hypno Stix", spec(
    rings=[pulse(1.0, 0.04, (1.0, 0.4, 0.9), a=0.5, th=2.6, amp=0.08, spd=3.4), pulse(1.22, 1.1, (0.4, 0.85, 1.0), a=0.4, th=2.2, amp=0.08, spd=-3.0), dashed(1.32, 0.05, (0.8, 0.55, 1.0), a=0.4, th=2.0, spd=1.8, dashes=10, duty=0.5)],
    emit=[
        orbit('p_glow', 14, [(1.0, 0.45, 0.9), (0.4, 0.85, 1.0), (0.82, 0.62, 1.0)], r=1.15, y=1.2, spd=1.4, size=0.14, a=0.85, tw=0.5, radv=0.2, yamp=0.45),
        orbit('p_dot', 12, [(1.0, 0.6, 0.95), (0.55, 0.9, 1.0)], r=0.85, y=1.25, spd=-2.0, size=0.065, a=0.9, tw=0.6, radv=0.25, yamp=0.35),
    ],
    halos=[halo(1.2, 2.3, (0.8, 0.5, 1.0), a=0.17, pulsing=0.07, spd=3.6)],
))
add("Hypnot-Eyes", spec(
    rings=[pulse(0.9, 0.04, (0.68, 0.45, 1.0), a=0.5, th=2.6, amp=0.08, spd=3.0), pulse(1.1, 1.15, (0.45, 0.85, 1.0), a=0.42, th=2.2, amp=0.09, spd=-2.6), expand(0.4, 1.9, 0.05, (0.72, 0.5, 1.0), a=0.35, th=2.0, spd=0.8, waves=2)],
    emit=[
        orbit('p_glow', 10, [(0.68, 0.45, 1.0), (0.45, 0.85, 1.0), (1.0, 0.55, 0.9)], r=1.1, y=1.25, spd=1.0, size=0.13, a=0.8, tw=0.5, radv=0.15, yamp=0.3),
        orbit('p_star', 8, [(0.8, 0.65, 1.0), (0.65, 0.9, 1.0)], r=1.3, y=1.3, spd=-0.6, size=0.12, a=0.85, tw=0.7, radv=0.2, yamp=0.35),
    ],
    halos=[halo(1.25, 2.2, (0.62, 0.45, 1.0), a=0.2, pulsing=0.06, spd=3.2)],
))
add("Llamacadabra", sparkle_spec([(0.78, 0.55, 1.0), (1.0, 0.84, 0.4), (0.55, 0.9, 1.0), (1.0, 0.7, 0.95)], ring_col=(0.8, 0.62, 1.0), glyph='p_star5', n_orbit=14, n_rise=14, n_fall=10, halo_a=0.16))
add("Brain Candy", sparkle_spec(PASTEL + [(1.0, 0.65, 0.85), (0.65, 1.0, 0.8)], ring_col=(1.0, 0.75, 0.9), glyph='p_star', n_orbit=12, n_rise=12, n_fall=8, halo_a=0.13))
add("Cannon Spike", spec(
    rings=[expand(0.3, 2.4, 0.05, (1.0, 0.78, 0.4), a=0.62, th=3.0, spd=1.4, waves=2), pulse(0.95, 0.04, (1.0, 0.6, 0.3), a=0.42, th=2.2, amp=0.05, spd=3.2)],
    emit=[
        burst('p_star', 16, ORANGE + YELLOW + [(1.0, 1.0, 1.0)], period=1.5, dur=0.75, speed=3.8, grav=2.6, y=1.15, up=0.4, upvar=0.3, size=0.13, a=0.95),
        burst('p_dot', 18, ORANGE + [(1.0, 0.9, 0.75)], period=1.5, dur=0.7, speed=3.0, grav=3.0, y=1.1, up=0.4, upvar=0.3, size=0.075, a=0.9),
        orbit('p_glow', 8, ORANGE + YELLOW, r=1.05, y=1.2, spd=1.2, size=0.11, a=0.7, tw=0.5, radv=0.2, yamp=0.35),
    ],
    halos=[halo(1.15, 2.1, (1.0, 0.72, 0.4), a=0.16, pulsing=0.06, spd=3.8)],
))
add("Cube Cruiser", portal_spec([(0.55, 0.32, 0.95), (0.78, 0.42, 1.0), (0.35, 0.18, 0.72), (0.9, 0.6, 1.0)], (0.62, 0.36, 0.98), halo_a=0.2, glyph='p_star5', r=1.15, dash_spd=1.4))
add("Elemental Balance", spec(
    rings=[pulse(1.05, 0.04, (0.6, 0.92, 1.0), a=0.48, th=2.4, amp=0.05, spd=2.4), dashed(1.28, 1.15, (0.95, 0.92, 0.85), a=0.32, th=2.0, spd=0.9, dashes=8, duty=0.5), expand(0.45, 2.0, 0.05, (0.55, 0.95, 0.85), a=0.35, th=2.0, spd=0.75, waves=2)],
    emit=[
        orbit('p_glow', 16, [(1.0, 0.5, 0.2), (0.35, 0.68, 1.0), (0.5, 0.92, 0.42), (0.95, 0.95, 1.0)], r=1.15, y=1.15, spd=0.7, size=0.15, a=0.85, tw=0.5, radv=0.2, yamp=0.45),
        orbit('p_drop', 8, WATER, r=1.3, y=1.1, spd=0.75, size=0.11, a=0.85, tw=0.2, radv=0.12, yamp=0.25),
        orbit('p_petal', 8, LEAF, r=1.3, y=1.1, spd=0.75, size=0.12, a=0.85, tw=0.2, radv=0.12, yamp=0.25),
        rise('p_dot', 14, [(1.0, 0.62, 0.25), (0.5, 0.85, 1.0), (0.65, 1.0, 0.55)], spread=0.8, y0=0.05, y1=2.4, rate=0.4, sway=0.25, size=0.06, a=0.85, tw=0.6),
    ],
    halos=[halo(1.15, 2.3, (0.75, 0.88, 1.0), a=0.16, pulsing=0.05, spd=2.6)],
))
add("Get H.O.T.", fire_spec(FIRE + [(1.0, 0.45, 0.3)], (1.0, 0.52, 0.22), halo_a=0.19))
add("Heartbreak Shuffle", heart_spec([(0.55, 0.65, 1.0), (0.75, 0.8, 1.0), (0.95, 0.62, 0.82)], (0.62, 0.7, 1.0), n=10, halo_a=0.12, burst_n=5, y1=1.9))
add("Surfin' Bird", spec(
    rings=[pulse(1.05, 0.04, WATER[0], a=0.48, th=2.4, amp=0.06, spd=2.8), expand(0.5, 2.0, 0.05, WATER[1], a=0.4, th=2.0, spd=1.1, waves=2)],
    emit=[
        fountain('p_drop', 22, WATER, y0=0.9, period=0.9, speed_up=2.4, speed_side=1.5, grav=4.8, spread=0.25, side=0, size=0.11, a=0.95),
        rise('p_bubble', 8, WATER, spread=0.8, y0=0.1, y1=1.9, rate=0.32, sway=0.3, size=0.13, a=0.7, tw=0.3),
        orbit('p_note', 6, [(1.0, 0.85, 0.4), (0.55, 0.85, 1.0)], r=1.2, y=1.3, spd=0.8, size=0.14, a=0.85, tw=0.25, radv=0.15, yamp=0.3),
    ],
    halos=[halo(1.15, 2.1, WATER[0], a=0.13, pulsing=0.05, spd=2.8)],
))
add("Viking War Cry", spec(
    rings=[pulse(1.05, 0.04, ICE[2], a=0.5, th=2.6, amp=0.06, spd=3.2), expand(0.4, 2.2, 0.05, ICE[0], a=0.45, th=2.2, spd=1.0, waves=2), dashed(1.3, 1.15, ICE[1], a=0.3, th=2.0, spd=1.0, dashes=9, duty=0.5)],
    emit=[
        rise('p_glow', 20, ICE + [(1.0, 1.0, 1.0)], spread=0.7, y0=0.0, y1=2.6, rate=0.5, sway=0.25, swspd=2.2, size=0.14, sizev=-0.3, a=0.85, tw=0.45),
        rise('p_snow', 14, ICE, spread=0.9, y0=0.1, y1=2.8, rate=0.38, sway=0.35, size=0.11, a=0.9, tw=0.2),
        orbit('p_diamond', 8, ICE + [(1.0, 1.0, 1.0)], r=1.2, y=1.2, spd=0.9, size=0.12, a=0.85, tw=0.5, radv=0.15, yamp=0.3),
    ],
    halos=[halo(1.2, 2.3, ICE[2], a=0.17, pulsing=0.05, spd=3.0)],
))
add("Coffin", portal_spec([(0.42, 0.2, 0.6), (0.62, 0.32, 0.88), (0.3, 0.14, 0.45), (0.8, 0.5, 0.95)], (0.5, 0.25, 0.78), halo_a=0.2, glyph='p_dot', r=1.1, dash_spd=0.9))
add("Boo Box", aura_spec([(0.68, 0.55, 1.0), (0.85, 0.82, 1.0), (0.5, 0.42, 0.85)], (0.65, 0.55, 1.0), halo_a=0.19, burst_=False))
add("Imperial March", beams_spec((1.0, 0.28, 0.28), [(1.0, 0.35, 0.3), (0.95, 0.75, 0.5), (0.7, 0.2, 0.25)], (1.0, 0.32, 0.3), halo_a=0.17, n=8, ln=4.2, spin=0.28))
add("Royals", sparkle_spec(GOLD + WHITE_GOLD + [(0.88, 0.75, 1.0)], ring_col=GOLD[0], glyph='p_diamond', n_orbit=10, n_rise=12, n_fall=6, halo_a=0.13))
add("Lush Life", sparkle_spec([(1.0, 0.86, 0.45), (1.0, 0.72, 0.85), (0.6, 0.9, 1.0), (1.0, 0.96, 0.82)], ring_col=(1.0, 0.82, 0.5), n_orbit=10, n_rise=10, n_fall=6, halo_a=0.12))

# copy APPLY: translate labels -> ids
by_label = {}
for eid in WANTED:
    lab = CAT[eid]['label']
    by_label.setdefault(lab, []).append(eid)

missing = [lab for lab in RECIPES if lab not in by_label]
if missing:
    print('MISSING LABELS:', missing)
    sys.exit(1)

# ---------------------------------------------------------------- emit Luau
def fmt(v, indent=0):
    if isinstance(v, bool):
        return 'true' if v else 'false'
    if isinstance(v, (int, float)):
        if isinstance(v, int) or float(v).is_integer():
            return str(int(v))
        s = ('%.4f' % v).rstrip('0').rstrip('.')
        return s if s not in ('-0', '') else '0'
    if isinstance(v, str):
        return json.dumps(v, ensure_ascii=True)
    if isinstance(v, (list, tuple)):
        return '{' + ','.join(fmt(x, indent) for x in v) + '}'
    if isinstance(v, dict):
        parts = []
        for k, val in v.items():
            parts.append(k + '=' + fmt(val, indent))
        return '{' + ','.join(parts) + '}'
    raise TypeError(type(v))

entries = []
total_fx = 0
for lab in sorted(RECIPES, key=lambda l: len(l)):
    for eid in by_label[lab]:
        s = RECIPES[lab]
        intro, loop = vian_times(eid)
        d = {'label': lab, 'intro': intro, 'loop': loop}
        d.update(s)
        entries.append((eid, lab, d))
        total_fx += 1

lines = []
lines.append('-- VI Emotes visual effects catalog (generated by make_fx_catalog.py).')
lines.append('-- Each entry is keyed by emote id and describes HUD-rendered world effects:')
lines.append('-- rings, particles (orbit/rise/fall/burst/fountain), beams, lightning, fireworks,')
lines.append('-- a golden clock face (Timeless) and the source-baked Advanced Math glyphs.')
lines.append('return {')
for eid, lab, d in entries:
    comments = lab.replace('\n', ' ')
    lines.append('-- ' + comments)
    lines.append('["%s"]=%s,' % (eid, fmt(d)))
lines.append('}')
out = '\n'.join(lines) + '\n'
os.makedirs(os.path.dirname(OUT), exist_ok=True)
open(OUT, 'w', encoding='utf-8', newline='\n').write(out)
print('emotes with FX:', total_fx, 'labels:', len(RECIPES), 'catalog bytes:', len(out))
kinds = {}
for _, _, d in entries:
    for k in ('kind', 'rings', 'emit', 'halos', 'beams', 'lightning', 'fireworks', 'clock'):
        if k in d:
            kinds[k] = kinds.get(k, 0) + 1
print('feature counts:', kinds)
print('labels:', ', '.join(sorted(RECIPES)))
