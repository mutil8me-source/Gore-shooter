#!/bin/bash
# Round-3 native QA suite: movement / grab scenarios (QaDriver), helmet labs,
# level passability. Prints one line per test; exit 1 if any fails.
cd "$(dirname "$0")/.."
G=/home/box/bin/godot
fail=0
t() { local out; out=$(timeout 60 $G --headless --path project -- --qa=$1 ${2:---noenemies} 2>&1 | grep "\[qa\]"); echo "${out:-[qa] $1 FAIL (no result)}"; [[ $out == *PASS* ]] || fail=1; }
for s in flip fliphold roll ledge hang flipgrab carry shootwood grabbutton; do t $s; done
t bodies --lab=one
for l in helmet pierce; do
  out=$(timeout 60 $G --headless --path project -- --lab=$l 2>&1 | grep -E "\[autotest\] (helmet|hit)" | tr '\n' ' ')
  echo "[lab] $l: $out"
done
python3 qa/passable.py | tail -1 || fail=1
exit $fail
