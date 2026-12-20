import json, re, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from selection import WANTED

def esc(s):
    out = []
    for ch in s:
        o = ord(ch)
        if o < 32 or ch in '\\"':
            if ch == '\\': out.append('\\\\')
            elif ch == '"': out.append('\\"')
            else: out.append('\\u%04x' % o)
        else:
            out.append(ch)
    return ''.join(out)

def item_json(id_, label, desc, kind, value=False):
    if kind == 'toggle':
        return '{"id":"%s","label":"%s","description":"%s","type":"toggle","value":%s}' % (esc(id_), esc(label[:80]), esc(desc[:240]), 'true' if value else 'false')
    return '{"id":"%s","label":"%s","description":"%s","type":"action"}' % (esc(id_), esc(label[:80]), esc(desc[:240]))

def menu_json(id_, title, desc, items):
    return '{"id":"%s","title":"%s","description":"%s","items":[%s]}' % (esc(id_), esc(title[:80]), esc(desc[:240]), ','.join(items))

orig = open('vi-emotes/scripts/lib/vi_emotes_rdr.luau', encoding='utf-8').read()
olabels = [json.loads('"' + x + '"') for x in re.findall(r'\blabel\s*=\s*"((?:\\.|[^"\\])*)"', orig)]
oisnew = ['is_new = true' in ln for ln in orig.splitlines() if '{ id =' in ln]
oexp = ['is_experimental = true' in ln for ln in orig.splitlines() if '{ id =' in ln]
omove = [bool(re.search(r'\bmove = true\b', ln)) for ln in orig.splitlines() if '{ id =' in ln]
cat = {r['id']: r for r in json.load(open('Cheesy-VI-Emotes/cheesy_catalog.json', encoding='utf-8'))}
flabels = [cat[e]['label'] for e in WANTED]
fmove = [bool(cat[e]['move']) for e in WANTED]
fexp = [bool(cat[e].get('exp')) for e in WANTED]

main_items = [
    ('stop', 'Reset / Unstuck (stop all)', 'Unstuck player, stop emote, music, and release all synced NPCs.', 'action', False),
    ('sync', 'NPC sync (or press Y)', 'Nearby NPCs dance your emote in sync with you.', 'action', False),
    ('use_pose', 'Custom body animations', 'Use retargeted animations (vi-emotes-pose plugin). Off: GTA dances.', 'toggle', True),
    ('party_auto', 'Auto-join party mode', 'Nearby NPCs automatically join when you dance without pressing Y.', 'toggle', False),
    ('music', 'Emote music', "Play each emote's intro and loop music.", 'toggle', True),
    ('volume', 'Music volume: 100%  (press for +25%)', 'From 25% to 200%.', 'action', False),
    ('ui_sounds', 'Wheel UI sounds', 'Navigation ticks and activation sound.', 'toggle', True),
    ('slow_wheel', 'Slow motion on wheel', 'Slows down time while the emote wheel is open.', 'toggle', False),
    ('show_hud', 'Show status HUD', 'Show bottom popup with active emote, dancing NPC count, and sync notifications.', 'toggle', False),
    ('wheel_in_vehicle', 'Wheel in vehicles', 'Allow opening the emote wheel while inside vehicles (off by default so it does not interfere with the car radio).', 'toggle', False),
    ('quick_tap', 'Quick-tap emote', 'Tap the wheel button to stop the active emote or replay the last emote (OFF = hold-only wheel).', 'toggle', False),
    ('bind_kb', 'Wheel key (KB/Mouse): B', 'Press Enter, then press any keyboard or mouse button (ESC cancels, BACKSPACE resets to B).', 'action', False),
    ('bind_pad', 'Wheel button (Pad): D-Pad Left', 'Press Enter, then press any controller button (ESC cancels, BACKSPACE resets to D-Pad Left).', 'action', False),
    ('pad_page', 'Pad page buttons: LB / RB (L1 / R1)', 'Switch wheel page buttons between LT/RT (L2/R2, avoids VISE L1+Left & Kerosene R1+Left conflicts) and LB/RB (L1/R1).', 'action', False),
    ('cancel_on_move', 'Movement cancels emote', 'A, S, D, SPACE stop the emote (W walks during traversal emotes).', 'toggle', True),
    ('lock_rotation', 'Lock rotation during emotes', 'The character keeps facing the same way while you turn the camera (walking emotes turn while they walk).', 'toggle', True),
    ('extra_pages', 'Extra wheel pages', 'Append GTA scenario dances and legacy pages at the end of the wheel.', 'toggle', False),
    ('radius', 'NPC sync radius: 500 m  (press for +50)', 'From 50 to 500 metres.', 'action', False),
    ('max', 'Max NPCs: 500  (press for +50)', 'From 50 to 500 NPCs.', 'action', False),
]

menus = [menu_json('vi_emotes', 'VI Emotes', 'Emote wheel, music, and NPC sync', [item_json(*it) for it in main_items])]
search_items = [item_json('tip', 'Search the wheel: type A-Z', 'In the wheel, type A-Z to search all 550 emotes, TAB pins it open, UP/DOWN or 1-8 pick, ENTER plays.', 'action')]
menus.append(menu_json('vi_emotes_search', 'VI Emotes: Search', '', search_items))
def total(): return len('{"menus":[' + ','.join(menus) + ']}')
print('base json', total())
per = 20
allrows = list(zip(olabels, oisnew, oexp, omove)) + [(l, True, e, m) for l, e, m in zip(flabels, fexp, fmove)]
n = len(allrows)
print('total emotes', n, 'pages', (n + per - 1) // per)
added_pages = 0
for p in range(1, (n + per - 1) // per + 1):
    before = total()
    first, last = (p - 1) * per + 1, min(p * per, n)
    items = []
    for i in range(first, last + 1):
        label, isnew, exp, move = allrows[i - 1]
        new_tag = '  [EXP]' if exp else ('  [NEW]' if isnew else '')
        mark = '  (W)' if move else ''
        items.append(item_json(f'e{i}', label + new_tag + mark, '', 'action'))
    mj = menu_json(f'vi_emotes_rdr_{p}', f'VI Emotes: {first}-{last}', '', items)
    after = before + len(mj) + 1
    print(f'page {p} [{first}-{last}] menu bytes {len(mj)} -> total {after}')
    if after > 30000:
        print('STOP before page', p, 'capped emotes', n - (p - 1) * per)
        break
    menus.append(mj)
    added_pages += 1
print('final total', total(), 'pages added', added_pages, 'items listed', added_pages * per)
