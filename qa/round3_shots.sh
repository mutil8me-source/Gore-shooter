#!/bin/bash
# Round-3 screenshot series (headless Chromium, Pixel 7 landscape) -> qa/round3/
cd "$(dirname "$0")"
O=/workspace/gore-shooter/qa/round3
run() { BOOT=500 SYNC="qa\\] start|lab start" SHOTS=$3 timeout 150 node webtest.mjs "$2" $O/$1.png 2>&1 | grep -E "qa\]|ERR>"; jpg; }
jpg() { python3 -c "import glob,os;from PIL import Image;[(Image.open(f).convert('RGB').save(f[:-4]+'.jpg',quality=85),os.remove(f)) for f in glob.glob('$O/*.png')]"; }
run flip "?qa=fliphold&noenemies&hold&slowmo=0.3&status&zoom=2.2" 1300,1900,2600,3400,4600
run roll "?qa=roll&noenemies&hold&slowmo=0.3&status&zoom=2.2" 3000,3700,4400,5200
run ledge "?qa=ledge&noenemies&hold&slowmo=0.35&zoom=2.2" 800,1500,2300,3200
run hang "?qa=hang&noenemies&hold&slowmo=0.5&zoom=2" 1500,3500,7200,7500
run carry "?qa=carry&noenemies&hold&slowmo=0.5&zoom=1.8" 1600,3500,4300,5000
run bodies "?qa=bodies&lab=one&hold&slowmo=0.5&zoom=2" 5000,5600,6600,9200
run shootwood "?qa=shootwood&noenemies&hold&slowmo=0.3&zoom=2" 1800,3000
run helmet "?lab=helmet&zoom=3.2&slowmo=0.25&status" 1200,2600
run pierce "?lab=pierce&zoom=3.2&slowmo=0.25&status" 1200,2600
run warehouse "?at=4100,-610&noenemies" 1500
run tower "?at=6400,-1210" 1500
run building "?at=700,-10" 1500
