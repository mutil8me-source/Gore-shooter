#!/bin/bash
# Round 4b screenshot series (headless Chromium, Pixel 7 landscape) -> qa/round4b/*.jpg
cd "$(dirname "$0")"
O=/workspace/gore-shooter/qa/round4b
run() { BOOT=500 SYNC="qa\\] start" SHOTS=$3 timeout 150 node webtest.mjs "$2" $O/$1.png 2>&1 | grep -E "qa\] [a-z]+ (PASS|FAIL)|NAN|ERR>"; jpg; }
jpg() { python3 -c "import glob,os;from PIL import Image;[(Image.open(f).convert('RGB').save(f[:-4]+'.jpg',quality=82),os.remove(f)) for f in glob.glob('$O/*.png')]"; }
run runmelee "?qa=runmelee&noenemies&hold&slowmo=0.4&zoom=2.4" 1900,2200,2500,2800,3100,3400,3700,4000,5200,5500,5800,6100
run hangkick "?qa=hangkick&noenemies&hold&slowmo=0.5&zoom=2.4" 2200,2600,3000,3400,4400,4800,5200
run enemyblock "?qa=enemyblock&noenemies&hold&zoom=2" 1500,2500,4000,6500
run corpserest "?qa=corpserest&lab=one&hold&zoom=2.2" 2500,8000,14000,20000
