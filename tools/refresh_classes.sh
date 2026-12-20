#!/usr/bin/env bash
# Re-scan the project so new `class_name` scripts are registered (needed before
# running headless scripts that reference them).
cd "$(dirname "$0")/.." && timeout 90 godot --headless --editor --quit >/dev/null 2>&1 || true
