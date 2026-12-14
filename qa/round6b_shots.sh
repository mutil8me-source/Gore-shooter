#!/bin/bash
# Round 6b screenshot series (headless Chromium, Pixel 7 landscape) -> qa/round6b/*.jpg + montages
cd "$(dirname "$0")"
O=/workspace/gore-shooter/qa/round6b
mkdir -p $O
run() { BOOT=500 SYNC="qa\\] start" SHOTS=$3 timeout 150 node webtest.mjs "$2" $O/$1.png 2>&1 | grep -E "qa\] [a-z]+ (PASS|FAIL)|NAN|ERR>" | cut -c1-200; }
run landing "?qa=landing&noenemies&hold&zoom=3" 700,900,1000,1100,1200,1300,1450,1700
run walk "?qa=footslip&noenemies&hold&zoom=3" 1500,1600,1700,1800,1900,2000,2100,2200
run punch "?qa=punch&lab=one&hold&zoom=3" 500,600,700,760,820,900,1000,1200
python3 - "$O" <<'PY'
import glob, os, sys
from PIL import Image
O = sys.argv[1]
for f in glob.glob(O + '/*.png'):
    Image.open(f).convert('RGB').save(f[:-4] + '.jpg', quality=82); os.remove(f)
for n in ['landing', 'walk', 'punch']:
    fs = sorted(glob.glob(f'{O}/{n}-[0-9]*.jpg'), key=lambda x: int(x.split('-')[-1][:-4]))
    if not fs: continue
    ims = [Image.open(f) for f in fs]
    w, h = ims[0].size
    # crop around the player (left side in the landing room, mid-left elsewhere), 4 x 2 grid
    x0, x1 = {'landing': (0.0, 0.42)}.get(n, (0.12, 0.62))
    crops = [im.crop((int(w * x0), int(h * 0.12), int(w * x1), h)) for im in ims]
    cw, ch = crops[0].size
    cw, ch = int(cw * 0.6), int(ch * 0.6)
    crops = [c.resize((cw, ch)) for c in crops]
    m = Image.new("RGB", (cw * 4, ch * 2))
    for i, c in enumerate(crops[:8]): m.paste(c, ((i % 4) * cw, (i // 4) * ch))
    m.save(f'{O}/{n}-montage.jpg', quality=82)
PY
