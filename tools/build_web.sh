#!/bin/sh
# Rebuild the browser build into build/web (Godot 4.7.2 at tools/godot).
# The same steps run in .github/workflows/pages.yml for the GitHub Pages deploy.
set -e
cd "$(dirname "$0")/.."
mkdir -p build/web
./tools/godot --headless --path . --export-release "HTML5" build/web/index.html
# 4.7.x extracts the template under its original name; rename it back.
for f in build/web/index.*template_release*; do
	[ -e "$f" ] || continue
	name="$(basename "$f" | sed -E 's/\.(web\.)?template_release//')"
	mv "$f" "build/web/$name"
done
rm -f build/web/*.import build/web/export_presets.cfg
echo "web build ready in build/web -- run: python3 build/web/serve.py"
