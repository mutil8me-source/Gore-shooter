#!/bin/bash
# Round 8 screenshot series (headless Chromium, Pixel 7 landscape) -> qa/round8/*.jpg + montages
cd "$(dirname "$0")"
O=/workspace/gore-shooter/qa/round8
mkdir -p $O
run() { [ -n "$ONLY" ] && [[ " $ONLY " != *" $1 "* ]] && return; BOOT=500 SYNC="qa\\] start" SHOTS=$3 timeout 200 node webtest.mjs "$2" $O/$1.png 2>&1 | grep -E "qa\] [a-z]+ (PASS|FAIL)|NAN|ERR>" | cut -c1-220; }
G=""; for i in 0 1 2 3 4 5 6 7; do G="$G$((i*1200+450)),$((i*1200+1000)),"; done
run grips "?qa=gripshow&noenemies&hold&zoom=4" ${G%,}
run axe "?qa=axe&noenemies&hold&zoom=4" 50,350,520,620,700,780,880,1100
run crouch "?qa=crouchwall&noenemies&hold&zoom=3" 200,700,1300,1900,2300,2700,3300,4300
run chain "?qa=chaingrab&noenemies&hold&zoom=2.4" 150,300,600,1000,1600,2400,3600,5000
run enemymelee "?qa=aimelee&noenemies&hold&zoom=2.6" 900,1700,2600,3500,6700,7600,8600,10200
run enemygun "?qa=aigun&noenemies&hold&zoom=2.2" 700,1500,2400,3300,4200,5100,6000,6800
run enemyclimb "?qa=aiclimb&noenemies&hold&zoom=1.8" 800,1800,2600,3200,3800,4400,5200,6400
python3 - "$O" <<'PY'
import glob, os, sys, math
from PIL import Image
O = sys.argv[1]
for f in glob.glob(O + '/*.png'):
    Image.open(f).convert('RGB').save(f[:-4] + '.jpg', quality=82); os.remove(f)
for n in ['grips', 'axe', 'crouch', 'chain', 'enemymelee', 'enemygun', 'enemyclimb']:
    fs = sorted(glob.glob(f'{O}/{n}-[0-9]*.jpg'), key=lambda x: int(x.split('-')[-1][:-4]))
    if not fs: continue
    ims = [Image.open(f) for f in fs]
    w, h = ims[0].size
    x0, x1 = {'enemygun': (0.0, 1.0), 'enemyclimb': (0.0, 1.0), 'chain': (0.1, 0.9)}.get(n, (0.2, 0.8))
    crops = [im.crop((int(w * x0), int(h * 0.08), int(w * x1), h)) for im in ims]
    cw, ch = crops[0].size
    cols = 4 if x1 - x0 < 0.9 else 2
    k = 0.6 if x1 - x0 < 0.7 else (0.42 if cols == 4 else 0.6)
    cw, ch = int(cw * k), int(ch * k)
    crops = [c.resize((cw, ch)) for c in crops]
    rows = math.ceil(len(crops) / cols)
    m = Image.new("RGB", (cw * cols, ch * rows))
    for i, c in enumerate(crops): m.paste(c, ((i % cols) * cw, (i // cols) * ch))
    m.save(f'{O}/{n}-montage.jpg', quality=82)
PY
