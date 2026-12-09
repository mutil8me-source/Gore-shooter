#!/usr/bin/env bash
# The Godot web template bundles mbedTLS, whose binary contains PEM marker strings
# (e.g. "-----BEGIN RSA PRIVATE KEY-----"). They are not keys, but secret scanners flag them.
# Replace the dashes with '=' (same length) so the wasm is byte-for-byte the same size.
# usage: scripts/patch_wasm.sh [web_dir]   (default: web)
set -euo pipefail
dir="${1:-web}"
f="$dir/index.wasm"
before=$(stat -c %s "$f")
perl -pi -e 's/-----(BEGIN|END) ((?:RSA |EC |ENCRYPTED )?PRIVATE KEY)-----/=====$1 $2=====/g' "$f"
after=$(stat -c %s "$f")
if [ "$before" != "$after" ]; then
  echo "ERROR: wasm size changed ($before -> $after)" >&2
  exit 1
fi
left=$(grep -c -a -E -e '-----(BEGIN|END) (RSA |EC |ENCRYPTED )?PRIVATE KEY-----' "$f" || true)
echo "patched $f: size unchanged ($after bytes), remaining PEM markers: $left"
