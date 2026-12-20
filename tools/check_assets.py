import json, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from selection import WANTED, BASE_PICKS, INTRO_PICKS, NOINTRO_PICKS

cat = {r['id']: r for r in json.load(open('Cheesy-VI-Emotes/cheesy_catalog.json', encoding='utf-8'))}
rows = [cat[e] for e in WANTED]
print('total', len(rows), 'move', sum(bool(r['move']) for r in rows), 'intro', sum(bool(r['intro_wav']) for r in rows),
      'exp', sum(bool(r.get('exp')) for r in rows), 'new', sum(bool(r.get('new')) for r in rows))
for sub in ['icon.png', 'loop.wav']:
    m = [e for e in WANTED if not os.path.isfile('fetched/full/scripts/vi_emotes/rdr/' + e + '/' + sub)]
    print('missing', sub, len(m), m[:5])
m = [e for e in WANTED if not os.path.isfile('fetched/full/scripts/vi_emotes/rdr/' + e + '/intro.wav')]
print('no intro.wav files', len(m))
print('intro flag vs file mismatch', [e for e in WANTED if bool(cat[e]['intro_wav']) != os.path.isfile('fetched/full/scripts/vi_emotes/rdr/' + e + '/intro.wav')][:10])
m = [e for e in WANTED if not os.path.isfile('fetched/update14/scripts/vi_emotes/poses/' + e + '.vian')]
print('missing vian', len(m), m[:5])
# icons sizes
from PIL import Image
sizes = {}
for e in WANTED:
    im = Image.open('fetched/full/scripts/vi_emotes/rdr/' + e + '/icon.png')
    sizes[im.size] = sizes.get(im.size, 0) + 1
print('icon sizes', sizes)
# rows with exp
print('exp ids', [e for e in WANTED if cat[e].get('exp')][:10])
