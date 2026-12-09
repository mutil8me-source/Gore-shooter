#!/bin/bash
# Compile check: reimport + list script errors with locations.
cd "$(dirname "$0")/../project" && timeout 120 /home/box/bin/godot --headless --path . --import 2>&1 | grep -A1 -E "SCRIPT ERROR|ERROR|WARNING" | grep -v "^--$" | head -${1:-30}
