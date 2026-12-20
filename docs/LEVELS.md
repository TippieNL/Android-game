# Levels

## The 12 passages

| # | Name | Teaches / features | Min. ops* | Fragments | Glyph |
|---|---|---|---|---|---|
| 1-1 | First Light | tap to move, a bridge rises when NERA arrives (living trigger) | 0 | 1 | 1 |
| 1-2 | The Turning Stone | drag a rotating arm; a ladder up to a hidden ledge | 2 | 1 | 1 |
| 1-3 | Borrowed Height | a high arm that, turned, lines up with the low walkway, then with the low gate island | 2 | 1 | 1 |
| 2-1 | Drift | vertical lift + horizontal ferry; a floating fragment reached through a seam | 3 | 1 | 1 |
| 2-2 | Sideways Spire | wheel rotator; gravity links let NERA walk up a wall and over the top | 2 | 1 | 1 |
| 2-3 | The Falling Bridge | gravity bells flip a drawbridge; skiff slider; wall walking | 4 | 1 | 1 |
| 3-1 | Remembrance | memory stairs (1 fragment) and memory bridge (2); an alcove that blooms | 2 | 2 | 1 |
| 3-2 | Afterimage | echo stones keep a ghost of a moved bridge/ferry walkable | 4 | 2 | 1 |
| 3-3 | Overgrowth | growing vines, a root plate that toggles paths, memory stair, echo bridge | 3 | 2 | 1 |
| 4-1 | Parallax | turn the whole world: each island pair connects in exactly one view (start → middle → tower → gate) | 4 | 2 | 1 |
| 4-2 | The Climb | multi-stage: wall-climb wheel, echo span, memory stair to the plateau | 4 | 2 | 1 |
| 4-3 | The Last Horizon | finale: vine, dawn alcove, locked lift woken by a plate, gravity wall, echo span, memory-3 crown | 5 | 3 | 1 |

\* minimum number of mechanism operations found by the solver (`tests/run_tests.gd`).
Totals: 19 memory fragments, 12 glyphs. All levels have 0 dead-end states: whatever the
player does, the exit stays reachable.

## Level file format (`data/levels/<id>.json`)

Coordinates are integer cells `[x, y, z]`, y up. A walkable cell's top surface is at `y + 0.5`;
NERA stands on cell `[x, y+1, z]` above a block at `[x, y, z]`.

```jsonc
{
  "id": "w3_l2", "world": 3, "index": 2,
  "palette": "gardens",                       // foundations | hollow_sky | gardens | horizon
  "camera": {"view": 0, "rotatable": false, "zoom": 1.0},   // view 0..3 = the four iso angles
  "start": {"at": [1, 1, 1]}, "start_facing": [1, 0, 0],
  "goal":  {"at": [0, 1, -6], "facing": "-x"},             // the exit gate
  "groups": [ ... ], "items": [ ... ], "plates": [ ... ], "bells": [ ... ],
  "triggers": [ ... ], "links": [ ... ], "decor": [ ... ],
  "hints": ["hint_w3_l2_a", ...], "hint_targets": [[0, 1.5, 0], ...],
  "tutorial": "tut_echo",                     // strings.json key shown once
  "expect": {"min_ops": 4},                   // test fails if the solver disagrees
  "finale": false                             // true: epilogue + credits after completion
}
```

### Groups (architecture)

```jsonc
{"id": "static", "blocks": [ ... ]}                                     // never moves
{"id": "turn", "type": "rotator", "axis": "+y", "pivot": [6, 0, 0],
 "stops": [0, 1, 2, 3], "initial": 1, "control": "drag", "blocks": [ ... ]}  // stops = quarter turns
{"id": "lift", "type": "slider", "axis": "+y", "stops": [0, 1, 2, 3], "initial": 0,
 "control": "locked", "blocks": [ ... ]}                                // stops = cell offsets along axis
```

`control`: `drag` (player handle), `none` (moved only by bells, plates or triggers),
`locked` (becomes draggable after an `unlock` action).

Blocks:

| Key | Meaning |
|---|---|
| `box: [x0,y0,z0,x1,y1,z1]` / `at: [x,y,z]` | inclusive cell box or a single cell |
| `kind: "stair", dir: "-z"` | stair rising towards `dir` |
| `walk: false` | solid but not walkable (pillars, undersides) |
| `faces: [...]` | which faces are walkable for gravity sections (`+x`, `-z`, ...) |
| `mat` | palette key: `stone`, `trim`, `deep`, `leaf`, `glow`, `accent`, ... |
| `memory: N` | memory architecture: solid once NERA carries N fragments |
| `requires: "flag"` / `until: "flag"` | exists only while the flag is set / not set (living architecture) |

### Interactions

```jsonc
"items":    [{"id": "f1", "type": "fragment", "at": [7, 1, 1], "group": "bridge"},  // rides the group
             {"id": "g1", "type": "glyph", "at": [6, 1, 5], "up": "+y"}],
"plates":   [{"id": "p1", "at": [4, 1, -2], "once": false, "actions": [{"do": "toggle", "group": "ferry"}]}],
"bells":    [{"id": "lever", "at": [2, 1, 2], "from": [1, 1, 2], "style": "bell",       // bell | echo | gravity
              "duration": 14, "actions": [{"do": "toggle", "group": "bridge"}]}],
"triggers": [{"id": "wake", "cells": [[4, 1, 0]], "actions": [{"do": "set", "group": "bridge", "stop": 1}]}],
"links":    [{"type": "gravity", "from": {"at": [3, 1, 0], "up": "+y"}, "to": {"at": [4, 2, 0], "up": "-x"}},
             {"type": "ladder",  "from": {"at": [...]}, "to": {"at": [...]}}]
```

A bell occupies its `at` cell and is rung from the stand cell `from`.
Actions: `set {group, stop}`, `step {group, by}`, `toggle {group}`, `unlock {group}`,
`flag / unflag / toggle_flag {flag}`, `echo {group}`.

### Decor (non-interactive)

`pillar, spire, cone, sphere, box, prism, ring, orb, lantern, tree (radius, height), arch, obelisk`
with `at` (base position), `size`, `rot`, `mat`, `far` (background layer, never covers play),
`spin: [[axis], deg/s]`, `bob` (float amplitude).

## Adding a level

1. Create `data/levels/wX_lY.json` and add the id to `data/levels/index.json`.
2. Add `name_`, `insc_` and `hint_` strings in `tools/strings_src.py`, then run it.
3. Check seams with `python3 tools/screenmap.py data/levels/wX_lY.json [group=stop ...] [view=N]`
   and `godot --headless -s tests/seam_audit.gd -- wX_lY` (lists usable and rejected seams).
4. Run `godot --headless -s tests/run_tests.gd`: it must be solvable with every item reachable and
   no dead ends, and `expect.min_ops` must match.
5. Render key states with `tools/render.sh` and check that islands which should look separate
   have at least a 2-cell gap on screen, and that nearer or higher islands sit on the +u/+v side of
   the ones they seam with (in the default view), so their side faces don't overlap. The nav graph
   enforces this: a joint that crosses a visible side face is not walkable, so a misplaced island
   shows up as an unsolvable level or an unreachable item in step 4.
6. Play it with `godot --headless res://tests/autoplay.tscn -- wX_lY`.
