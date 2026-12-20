#!/usr/bin/env bash
# Render a level to PNG: tools/render.sh data/levels/w1_l1.json out.png [view] [quality] [group=stop ...]
cd "$(dirname "$0")/.."
timeout 120 xvfb-run -a -s "-screen 0 1600x900x24" godot --rendering-driver opengl3 --resolution 1280x720 -s tests/render_level.gd -- "$@" 2>&1 | grep -vE "^\s*$|^Godot Engine|OpenGL API" | head -40
