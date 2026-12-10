#!/bin/bash
# Round 5 screenshot series (headless Chromium, Pixel 7 landscape) -> qa/round5/*.jpg
cd "$(dirname "$0")"
O=/workspace/gore-shooter/qa/round5
run() { BOOT=500 SYNC="qa\\] start" SHOTS=$3 timeout 150 node webtest.mjs "$2" $O/$1.png 2>&1 | grep -E "qa\] [a-z]+ (PASS|FAIL)|NAN|ERR>"; jpg; }
jpg() { python3 -c "import glob,os;from PIL import Image;[(Image.open(f).convert('RGB').save(f[:-4]+'.jpg',quality=82),os.remove(f)) for f in glob.glob('$O/*.png')]"; }
run headdecor "?qa=headdecor&lab=one&hold&zoom=3.2" 500,1200,1800,2400,3000,4000,5500,7000
run throwcorpse "?qa=throwcorpse&lab=one&hold&zoom=3" 3600,3800,3950,4050,4150,4250,4400,4600
