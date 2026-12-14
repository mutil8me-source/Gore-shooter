#!/bin/bash
# Round 7 screenshot series (headless Chromium, Pixel 7 landscape) -> qa/round7/*.jpg + montages
cd "$(dirname "$0")"
O=/workspace/gore-shooter/qa/round7
mkdir -p $O
run() { BOOT=500 SYNC="qa\\] start" SHOTS=$3 timeout 170 node webtest.mjs "$2" $O/$1.png 2>&1 | grep -E "qa\] [a-z]+ (PASS|FAIL)|NAN|ERR>" | cut -c1-200; }
run ko "?qa=ko&lab=one&hold&zoom=3" 1500,3000,4600,6000,7500,8800,9800,11500
run blades "?qa=blades&lab=one&hold&zoom=2.4" 950,1100,2450,2650,4000,4250,5550,5800
run guns "?qa=weapons&lab=one&hold&zoom=2.2" 900,1000,3700,3800,6500,6550,6650,7000
run bow "?qa=bow&noenemies&hold&zoom=2.2" 450,650,800,880,950,1050,1200,1500
run crouch "?qa=crouch&lab=one&hold&zoom=2.6" 700,1300,1900,2400,2800,3150,4500,5600
run stairs "?qa=stairs&noenemies&hold&zoom=2.2" 400,1100,1800,2500,3200,4300,5400,6500
run climb "?qa=ledge&noenemies&hold&zoom=3" 300,600,900,1100,1300,1500,1700,2000
run jump "?qa=flip&noenemies&hold&zoom=3" 100,200,300,400,500,650,800,1000
python3 - "$O" <<'PY'
import glob, os, sys
from PIL import Image
O = sys.argv[1]
for f in glob.glob(O + '/*.png'):
    Image.open(f).convert('RGB').save(f[:-4] + '.jpg', quality=82); os.remove(f)
for n in ['ko', 'blades', 'guns', 'bow', 'crouch', 'stairs', 'climb', 'jump']:
    fs = sorted(glob.glob(f'{O}/{n}-[0-9]*.jpg'), key=lambda x: int(x.split('-')[-1][:-4]))
    if not fs: continue
    ims = [Image.open(f) for f in fs]
    w, h = ims[0].size
    x0, x1 = {'stairs': (0.0, 1.0), 'bow': (0.0, 1.0), 'guns': (0.1, 0.9), 'blades': (0.15, 0.85)}.get(n, (0.12, 0.72))
    crops = [im.crop((int(w * x0), int(h * 0.1), int(w * x1), h)) for im in ims]
    cw, ch = crops[0].size
    k = 0.6 if x1 - x0 < 0.7 else 0.42
    cw, ch = int(cw * k), int(ch * k)
    crops = [c.resize((cw, ch)) for c in crops]
    m = Image.new("RGB", (cw * 4, ch * 2))
    for i, c in enumerate(crops[:8]): m.paste(c, ((i % 4) * cw, (i // 4) * ch))
    m.save(f'{O}/{n}-montage.jpg', quality=82)
PY
