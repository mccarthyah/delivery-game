#!/bin/sh
# Rebuild the browser preview in build/web (Godot 4.7.2 at tools/godot).
set -e
cd "$(dirname "$0")/.."
./tools/godot --headless --path . --export-release "Web" build/web/index.html || true
cp tools/web_base/index.html build/web/index.html
for f in build/web/index.web.template_release.*; do
  [ -e "$f" ] || continue
  mv "$f" "$(echo "$f" | sed s/index.web.template_release./index./)"
done
rm -f build/web/*.import build/web/export_presets.cfg
python3 build/web/serve.py
