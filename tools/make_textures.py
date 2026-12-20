"""Generate the 14 white RGBA particle sprites for the VI Emotes FX overlay.

Usage (from the repository root):
    python -X utf8 tools\\make_textures.py   -> addon/scripts/vi_emotes/fx/p_*.png
"""
import math, os, sys
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'addon', 'scripts', 'vi_emotes', 'fx')
os.makedirs(OUT, exist_ok=True)
S = 64      # final size
SS = 4      # supersample

def canvas():
    return Image.new('L', (S * SS, S * SS), 0)

def save(mask, name):
    img = mask.resize((S, S), Image.LANCZOS)
    rgba = Image.new('RGBA', (S, S), (255, 255, 255, 0))
    rgba.putalpha(img)
    rgba.save(os.path.join(OUT, name))
    print(name, os.path.getsize(os.path.join(OUT, name)))

def P(x, y):
    return (x * S * SS, y * S * SS)

# --- soft glow
m = canvas(); px = m.load()
N = S * SS
for y in range(N):
    for x in range(N):
        dx = (x + 0.5) / N * 2 - 1; dy = (y + 0.5) / N * 2 - 1
        r = min(1.0, math.sqrt(dx * dx + dy * dy))
        a = (1 - r) ** 2.2
        px[x, y] = int(255 * a)
save(m, 'p_glow.png')

# --- soft dot
m = canvas(); px = m.load()
for y in range(N):
    for x in range(N):
        dx = (x + 0.5) / N * 2 - 1; dy = (y + 0.5) / N * 2 - 1
        r = math.sqrt(dx * dx + dy * dy)
        a = max(0.0, min(1.0, (0.86 - r) / 0.22))
        px[x, y] = int(255 * a * a * (3 - 2 * a))
save(m, 'p_dot.png')

# --- 4-point sparkle star
m = canvas(); px = m.load()
for y in range(N):
    for x in range(N):
        dx = abs((x + 0.5) / N * 2 - 1); dy = abs((y + 0.5) / N * 2 - 1)
        v = math.sqrt(dx) + math.sqrt(dy)
        a = max(0.0, min(1.0, (1.0 - v) / 0.10))
        # bright core
        c = max(0.0, 1 - math.sqrt(dx * dx + dy * dy) / 0.22)
        px[x, y] = int(255 * max(a, c * 0.9))
save(m, 'p_star.png')

# --- 5-point star polygon
def star_poly(cx, cy, r_out, r_in, n=5, rot=-math.pi / 2):
    pts = []
    for i in range(2 * n):
        r = r_out if i % 2 == 0 else r_in
        a = rot + i * math.pi / n
        pts.append((cx + math.cos(a) * r, cy + math.sin(a) * r))
    return pts
m = canvas(); d = ImageDraw.Draw(m)
d.polygon(star_poly(0.5, 0.52, 0.44, 0.185), fill=255)
m = m.filter(ImageFilter.GaussianBlur(SS * 0.35))
save(m, 'p_star5.png')

# --- heart
m = canvas(); px = m.load()
for y in range(N):
    for x in range(N):
        u = ((x + 0.5) / N * 2 - 1) * 1.28
        v = -((y + 0.5) / N * 2 - 1) * 1.28 + 0.12
        f = (u * u + v * v - 1) ** 3 - u * u * v * v * v
        a = max(0.0, min(1.0, (-f) / 0.06))
        px[x, y] = int(255 * a)
save(m, 'p_heart.png')

# --- snowflake
m = canvas(); d = ImageDraw.Draw(m)
cx, cy = P(0.5, 0.5)
unit = S * SS
for k in range(6):
    a = k * math.pi / 3
    ex, ey = cx + math.cos(a) * unit * 0.44, cy + math.sin(a) * unit * 0.44
    d.line([cx, cy, ex, ey], fill=255, width=int(unit * 0.045))
    for frac, blen in ((0.55, 0.13), (0.78, 0.10)):
        bx, by = cx + math.cos(a) * unit * 0.44 * frac, cy + math.sin(a) * unit * 0.44 * frac
        for side in (-1, 1):
            ba = a + side * math.pi / 3
            d.line([bx, by, bx + math.cos(ba) * unit * blen, by + math.sin(ba) * unit * blen], fill=255, width=int(unit * 0.038))
    d.ellipse([ex - unit * 0.03, ey - unit * 0.03, ex + unit * 0.03, ey + unit * 0.03], fill=255)
# center hexagon
d.ellipse([cx - unit * 0.07, cy - unit * 0.07, cx + unit * 0.07, cy + unit * 0.07], fill=255)
m = m.filter(ImageFilter.GaussianBlur(SS * 0.3))
save(m, 'p_snow.png')

# --- bubble: ring + highlight
m = canvas(); d = ImageDraw.Draw(m)
u = S * SS
pad = int(u * 0.08)
d.ellipse([pad, pad, u - pad, u - pad], outline=255, width=int(u * 0.055))
d.arc([pad + int(u * 0.10), pad + int(u * 0.10), u - pad - int(u * 0.10), u - pad - int(u * 0.10)], 200, 265, fill=255, width=int(u * 0.06))
hx, hy = u * 0.33, u * 0.30
d.ellipse([hx - u * 0.055, hy - u * 0.04, hx + u * 0.055, hy + u * 0.04], fill=230)
m = m.filter(ImageFilter.GaussianBlur(SS * 0.25))
save(m, 'p_bubble.png')

# --- music note (eighth note)
m = canvas(); d = ImageDraw.Draw(m)
u = S * SS
# head (rotated ellipse approximated by polygon)
hx, hy, hrx, hry = 0.36, 0.74, 0.20, 0.14
pts = []
for i in range(48):
    t = i / 48 * 2 * math.pi
    x = math.cos(t) * hrx * u; y = math.sin(t) * hry * u
    ca, sa = math.cos(-0.38), math.sin(-0.38)
    px_ = hx * u + x * ca - y * sa; py_ = hy * u + x * sa + y * ca
    pts.append((px_, py_))
d.polygon(pts, fill=255)
# stem
sx = hx * u + hrx * u * 0.86
d.line([sx, hy * u - hrx * u * 0.3, sx, 0.14 * u], fill=255, width=int(u * 0.075))
# flag (curved)
fx0, fy0 = sx, 0.14 * u
flag = []
for i in range(24):
    t = i / 23
    fx = fx0 + (math.sin(t * math.pi * 0.85)) * u * 0.25 + t * u * 0.05
    fy = fy0 + t * u * 0.30
    flag.append((fx, fy))
for i in range(24):
    t = 1 - i / 23
    fx = fx0 + (math.sin(t * math.pi * 0.85)) * u * 0.25 + t * u * 0.05 - u * 0.055
    fy = fy0 + t * u * 0.30 + u * 0.03
    flag.append((fx, fy))
d.polygon(flag, fill=255)
m = m.filter(ImageFilter.GaussianBlur(SS * 0.35))
save(m, 'p_note.png')

# --- teardrop
m = canvas(); d = ImageDraw.Draw(m)
u = S * SS
d.polygon([(0.5 * u, 0.06 * u), (0.25 * u, 0.52 * u), (0.75 * u, 0.52 * u)], fill=255)
d.ellipse([0.20 * u, 0.36 * u, 0.80 * u, 0.94 * u], fill=255)
m = m.filter(ImageFilter.GaussianBlur(SS * 0.45))
save(m, 'p_drop.png')

# --- diamond gem
m = canvas(); d = ImageDraw.Draw(m)
u = S * SS
top = [(0.22 * u, 0.30 * u), (0.78 * u, 0.30 * u), (0.5 * u, 0.92 * u)]
top2 = [(0.08 * u, 0.36 * u), (0.92 * u, 0.36 * u), (0.22 * u, 0.30 * u), (0.78 * u, 0.30 * u)]
d.polygon([(0.08 * u, 0.36 * u), (0.30 * u, 0.10 * u), (0.70 * u, 0.10 * u), (0.92 * u, 0.36 * u), (0.5 * u, 0.94 * u)], fill=255)
m = m.filter(ImageFilter.GaussianBlur(SS * 0.2))
# facets: carve slightly darker lines
d2 = ImageDraw.Draw(m)
for a, b in [((0.08, 0.36), (0.30, 0.10)), ((0.30, 0.10), (0.5, 0.36)), ((0.70, 0.10), (0.5, 0.36)), ((0.92, 0.36), (0.5, 0.36)),
             ((0.30, 0.10), (0.40, 0.36)), ((0.70, 0.10), (0.60, 0.36)), ((0.08, 0.36), (0.40, 0.36)),
             ((0.92, 0.36), (0.60, 0.36)), ((0.40, 0.36), (0.5, 0.94)), ((0.60, 0.36), (0.5, 0.94)),
             ((0.08, 0.36), (0.92, 0.36))]:
    d2.line([a[0] * u, a[1] * u, b[0] * u, b[1] * u], fill=110, width=int(u * 0.035))
save(m, 'p_diamond.png')

# --- petal / leaf
m = canvas(); d = ImageDraw.Draw(m)
u = S * SS
leaf = []
for i in range(40):
    t = i / 39
    # vesica outline
    ang = t * 2 * math.pi
    x = 0.5 + 0.40 * math.sin(ang) * 0.72
    y = 0.5 - 0.44 * math.cos(ang) - 0.06 * math.sin(ang * 2) * 0.3
    leaf.append((x * u, y * u))
# simpler: rotated ellipse with pointed ends via polygon of vesica
leaf = []
for i in range(40):
    t = i / 39
    x = 0.5 + 0.24 * math.sin(t * math.pi) * (1 if i < 20 else 1)
# use two arcs: vesica piscis vertical
pts = []
for i in range(24):
    t = i / 23
    ang = -math.pi / 2 + t * math.pi
    pts.append(((0.5 + 0.42 * math.cos(ang) * 0.9) * u, (0.5 + 0.48 * math.sin(ang) * 0.95) * u))
for i in range(24):
    t = 1 - i / 23
    ang = -math.pi / 2 + t * math.pi
    pts.append(((0.5 - 0.42 * math.cos(ang) * 0.9) * u, (0.5 + 0.48 * math.sin(ang) * 0.95) * u))
# rotate 30 deg
ca, sa = math.cos(0.5), math.sin(0.5)
rpts = [((x - 0.5 * u) * ca - (y - 0.5 * u) * sa + 0.5 * u, (x - 0.5 * u) * sa + (y - 0.5 * u) * ca + 0.5 * u) for x, y in pts]
# that shape is a lens; fine as petal
d.polygon(rpts, fill=255)
# stem vein
d.line([0.5 * u - 0.28 * u * ca, 0.5 * u - 0.28 * u * sa, 0.5 * u + 0.28 * u * ca, 0.5 * u + 0.28 * u * sa], fill=140, width=int(u * 0.035))
m = m.filter(ImageFilter.GaussianBlur(SS * 0.3))
save(m, 'p_petal.png')

# --- banknote (bill)
m = canvas(); d = ImageDraw.Draw(m)
u = S * SS
d.rounded_rectangle([0.10 * u, 0.26 * u, 0.90 * u, 0.74 * u], radius=int(0.07 * u), outline=255, width=int(0.055 * u))
d.ellipse([0.40 * u, 0.37 * u, 0.60 * u, 0.63 * u], outline=255, width=int(0.05 * u))
d.ellipse([0.46 * u, 0.46 * u, 0.54 * u, 0.54 * u], fill=255)
m = m.filter(ImageFilter.GaussianBlur(SS * 0.25))
save(m, 'p_bill.png')

# --- confetti (tilted rectangle)
m = canvas(); d = ImageDraw.Draw(m)
u = S * SS
cx, cy, w, h, ang = 0.5 * u, 0.5 * u, 0.34 * u, 0.16 * u, 0.6
ca, sa = math.cos(ang), math.sin(ang)
pts = []
for dx, dy in ((-w/2, -h/2), (w/2, -h/2), (w/2, h/2), (-w/2, h/2)):
    pts.append((cx + dx * ca - dy * sa, cy + dx * sa + dy * ca))
d.polygon(pts, fill=255)
save(m, 'p_confetti.png')

# --- moon crescent
m = canvas(); d = ImageDraw.Draw(m)
u = S * SS
d.ellipse([0.10 * u, 0.10 * u, 0.90 * u, 0.90 * u], fill=255)
d.ellipse([0.26 * u, 0.02 * u, 0.98 * u, 0.74 * u], fill=0)
m = m.filter(ImageFilter.GaussianBlur(SS * 0.4))
save(m, 'p_moon.png')

print('textures done')
