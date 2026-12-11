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
    # crop the middle of the frame (the player), 4 x 2 grid
    cw, ch = w * 2 // 5, h * 3 // 4
    crops = [im.crop(((w - cw) // 2, h - ch, (w + cw) // 2, h)).resize((cw // 2, ch // 2)) for im in ims]
    m = Image.new('RGB', (cw // 2 * 4, ch // 2 * 2))
    for i, c in enumerate(crops[:8]): m.paste(c, ((i % 4) * (cw // 2), (i // 4) * (ch // 2)))
    m.save(f'{O}/{n}-montage.jpg', quality=82)
PY
