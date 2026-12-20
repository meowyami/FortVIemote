import os, struct, sys, collections
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from selection import WANTED
UPD = 'fetched/update14/scripts/vi_emotes/poses'
cnt = collections.Counter()
odd = []
for e in WANTED:
    b = open(os.path.join(UPD, e + '.vian'), 'rb').read(68)
    if b[:4] != b'VIAN':
        odd.append((e, 'not VIAN', b[:8])); continue
    version, fps, frames, bones, loops, start, flags = struct.unpack_from('<IfIIIII', b, 4)
    cnt[(version, fps, loops, flags)] += 1
    if not (version == 3 and fps == 30 and loops == 1 and flags in (3, 7)) or not (0 <= start < frames):
        odd.append((e, version, fps, frames, bones, loops, start, flags))
print('combos (version, fps, loops, flags):', dict(cnt))
print('odd count', len(odd))
for o in odd[:20]: print(' ', o)
