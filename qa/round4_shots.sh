#!/bin/bash
# Round-4 screenshot series (headless Chromium, Pixel 7 landscape) -> qa/round4/*.jpg
cd "$(dirname "$0")"
O=/workspace/gore-shooter/qa/round4
run() { BOOT=500 SYNC="qa\\] start|lab start|\\[room\\]" SHOTS=$3 timeout 150 node webtest.mjs "$2" $O/$1.png 2>&1 | grep -E "qa\] [a-z]+ (PASS|FAIL)|NAN|ERR>"; jpg; }
jpg() { python3 -c "import glob,os;from PIL import Image;[(Image.open(f).convert('RGB').save(f[:-4]+'.jpg',quality=82),os.remove(f)) for f in glob.glob('$O/*.png')]"; }
for r in Lobby Kitchen Dining_room Living_room Bathroom Library Master_bedroom Nursery Garage Wine_cellar Gym Attic; do
  run room_${r,,} "?room=${r//_/%20}&noenemies&status" 2500
done
run carry "?qa=carrystable&noenemies&hold" 3300,4600,5900,7100,8300,9500
run carrydoor "?qa=carrydoor&noenemies&hold" 2500,3200,3500,4200
run punch "?qa=punch&lab=one&hold&slowmo=0.4&zoom=2.6" 600,1000,1400,1800
run kick "?qa=kick&lab=one&hold&slowmo=0.4&zoom=2.6" 600,1100,1600,2200,2800
run flinch "?qa=flinch&lab=one&hold&slowmo=0.25&zoom=2.6" 150,400,800,1300
run throwhit "?qa=throwhit&lab=one&hold&slowmo=0.5&zoom=2.2" 1500,2500,3000,3500
run spray "?qa=spray&lab=heart&hold&zoom=2.6" 1000,2500,4000,5500
