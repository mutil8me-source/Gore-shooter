#!/bin/bash
# Native QA suite: movement / grab / melee / rooms scenarios (QaDriver), helmet labs,
# house passability. Prints one line per test; exit 1 if any fails.
cd "$(dirname "$0")/.."
G=/home/box/bin/godot
fail=0
t() { local out; out=$(timeout 90 $G --headless --path project -- --qa=$1 ${2:---noenemies} 2>&1 | grep "\[qa\]" | grep -v "carry phase"); echo "${out:-[qa] $1 FAIL (no result)}"; [[ $out == *PASS* && $out != *NAN* ]] || fail=1; }
for s in flip fliphold roll ledge hang flipgrab carry shootwood grabbutton carrystable carrydoor meleebuttons hangkick runmelee enemyblock; do t $s; done
t rooms --enemies
for s in bodies throwhit throwbody flinch punch kick ko weapons blades crouch; do t $s --lab=one; done
for s in grips axe crouchwall chaingrab dangles; do t $s; done
for s in aidetect aiclimb aistairs aidoor aimelee aigun aicover aiflee aipickup aideath; do t $s; done
for s in bow stairs woodperf; do t $s; done
t spray --lab=heart
t headdecor --lab=one
t throwcorpse --lab=one
t ropes --lab=one
t footslip
t doors
t landing
t corpserest --lab=one
for l in helmet pierce; do
  out=$(timeout 60 $G --headless --path project -- --lab=$l 2>&1 | grep -E "\[autotest\] (helmet|hit)" | tr '\n' ' ')
  echo "[lab] $l: $out"
done
python3 qa/passable.py | tail -1 || fail=1
exit $fail
