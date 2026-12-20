# Design and architecture

## Pillars

1. **Seeing is walking.** A path exists when two surfaces line up *on screen*. The player
   reshapes the world, or their view of it, until a path appears.
2. **Calm, readable, tactile.** Tap to walk and drag to turn. Handles glow, everything snaps to
   stops, and a mistake can always be undone.
3. **A story told by stone.** Minimal text: a short prologue, one inscription per passage, an
   epilogue. The world thaws from midnight blues to dawn as NERA travels.

## Story

The Silence froze a world of floating architecture mid-motion and broke its memories into
fragments. NERA, a small hooded traveller carrying a lumen, walks the four broken realms and
reawakens each passage. At the Last Horizon the light is lifted high and dawn returns.
The story appears in the prologue (4 lines), level inscriptions, the epilogue (5 lines) and
discoveries (`data/strings.json`).

## Signature mechanics

| Mechanic | What the player sees | Implementation |
|---|---|---|
| **Perspective Stitching** | Two ledges far apart in 3D meet on screen and NERA walks across | `NavGraph` links walk-tiles whose projected screen cells touch (see below). Levels place islands so seams form only at certain mechanism stops or camera views. |
| **Memory Architecture** | Translucent "memory" stairs and bridges solidify when NERA carries enough memory fragments | blocks with `"memory": N` are walkable only when `fragments >= N`. `ghost.gdshader` draws them faded until they wake. |
| **Gravity Wells** | NERA steps onto walls and undersides; a gravity bell flips a drawbridge | `links` of type `gravity` connect tiles with different "up" vectors. Bells with `style: gravity` drive mechanisms. |
| **Echo Mechanisms** | Ringing an echo stone leaves a ghost copy of a moved structure in place for a few heartbeats, which NERA can cross | bells with `"actions": [{"do":"echo"...}]` record a group's pose. The ghost stays walkable for `duration` seconds (solver: two operations). |
| **Living Architecture** | Vines grow into bridges, roots open and close paths, alcoves bloom | `triggers` set flags. Blocks with `requires` / `until` flags appear or vanish with an organic grow animation. Pressure plates can `toggle_flag`. |
| Rotating platforms, sliders, lifts | Drag a glowing ring or rail | groups of type `rotator` (axis + pivot) and `slider` (axis), snapping to `stops`. |
| Switches and plates | Step on a plate / ring a bell | `plates`, `bells` with actions `set/step/toggle/unlock/flag/echo`. |
| Hidden passages | Inscribed alcoves that open, glyph rooms off the main path | `requires` flags + optional glyph items reachable only by side routes. |
| Camera rotation | The world turns 90° and new seams form | `camera.rotatable`. World 4-1 is built around it. |

### The perspective rule

The camera is orthographic and isometric. For a view direction `D ∈ {(1,1,1), (1,1,-1), (-1,1,-1), (-1,1,1)}`,
a world cell `Q` projects to the screen cell `(Q.x − Q.y·D.x, Q.z − Q.y·D.z)`.
Two walkable top faces whose screen cells are 4-neighbours connect if their open edges
face each other, each is the front-most tile at its screen cell, and **both surfaces are
actually visible where they meet**. `NavGraph._seam_visible` casts rays from just inside each
tile's edge towards the camera through the occupancy grid; if anything is in the way the joint
is rejected. In practice this means:

- The higher (nearer) tile must leave through one of its *back* edges, the edges facing away
  from the camera (`d·D < 0`: `−x`/`−z` in the default view). If it left through a front edge,
  its own side face would be drawn across the joint and the "connection" would cross a visible
  wall. That was the W1-3 bug.
- Nothing else (pillars, hanging trim, stair undersides) may stand in front of the joint.

Raising an island by `h` shifts its footprint by `−h·(D.x, D.z)`, which is how a level designer
places a ledge so that it only "touches" another one from one angle. For a seam from higher
tile `H` down to lower tile `L` by `m` levels: `L = H + d − m·D`, with `d` a back edge of `H`.
`tools/screenmap.py` prints the screen map for any level state, and
`godot --headless -s tests/seam_audit.gd [-- level_id]` lists every seam NERA can use in any
reachable state, plus the joints that were rejected as not visible.

## Architecture

```
autoload/   Settings ─ Loc ─ Progress ─ Audio ─ Router          (global services)
core/       LevelModel → WorldState → NavGraph → LevelSolver     (pure logic, no nodes)
game/       LevelScene/LevelView (meshes, decor, lights) ← LevelController (input, rules,
            NERA, animations) ← CameraRig, WorldEnv, Nera, BlockMesher, MatLib, Palettes
ui/         MainMenu, Game (HUD/pause/completion), SettingsPanel, LevelSelect, StoryOverlay
```

- **Data-driven levels.** A level is one JSON file (`docs/LEVELS.md`). The same model feeds
  the renderer, the runtime controller and the solver, so a level the tests can solve is
  the level the player sees.
- **WorldState** holds everything that changes the walkable graph: group stops, flags,
  collected items, fired triggers, unlocked controls, echoes, camera view and fragment count.
  `nav_key()` caches graphs per state.
- **NavGraph** builds walk nodes (one per walkable face and orientation), 3D adjacency,
  perspective seams, stairs, ladders and gravity links for one `WorldState`.
- **LevelSolver** does breadth-first search over (state, reachable region). Operations are
  drag-to-stop, plate press, bell ring and camera turn. A greedy closure collects
  items and fires triggers. It reports the minimum number of operations, item reachability and
  dead-end states (states from which the exit can no longer be reached). `tests/run_tests.gd`
  fails on any unsolvable level, unreachable item or dead end.
- **LevelController** turns touch into intent (tap → path, drag → mechanism with snapping and
  rubber-banding, pinch/pan/double-tap camera), animates groups, NERA, falls and
  appearances, and re-queries `NavGraph` after each state change. It never mutates puzzle
  state that the solver doesn't model.
- **Router** fades between scenes, routes the Android back button to the active screen
  (`on_back()`), and calls `on_app_pause()` on focus loss so the game saves and pauses.

## Art direction: "Dreamlike Brutalist Fantasy"

- Heavy monolithic blocks with chamfered edges, inset panels, stairs and arches, all meshed
  from code (`BlockMesher`) with baked vertex ambient occlusion and soft tile seams.
- `architecture.gdshader`: palette-mapped albedo, height and fog gradient, rim light, AO,
  and a subtle stone grain. `sky.gdshader`: per-world gradient sky with stars or sun haze.
- Palettes (`scripts/game/palettes.gd`) per world:

| World | Mood | Key colours |
|---|---|---|
| 1 The Quiet Foundations | night, ivory stone | midnight blue, warm ivory, muted turquoise, gold |
| 2 The Hollow Sky | dusk, floating | dusty lavender, pale coral, ivory, deep indigo |
| 3 The Fractured Gardens | overgrown, green dawn | jade/leaf greens, turquoise, warm gold |
| 4 The Last Horizon | sunrise | burnt orange, pale coral, ivory, luminous gold |

- **NERA** (`nera.gd` + `nera.gdshader`): a geometric hooded silhouette (cone cloak, oversized
  hood, dark face mask, two glowing eyes, and Lumen, a companion light orb). Procedural animation: idle breathing,
  walk bob and cloak sway, turn, interact (reach), climb, fall, appear and celebrate.
  It hums a pentatonic phrase when tapped.

## Audio

Generated offline by `tools/audio/generate_audio.py`: one seamless music loop per world plus
the menu (additive pads, a vowel-formant choir in World 4, modal marimba/kalimba, FM glass
bells, soft bass, synthetic hall reverb via circular convolution), four ambience beds and
30 one-shots. Buses: Music, SFX, Ambience, each with its own volume setting. Music
cross-fades between worlds, ducks under completion stingers and drops while paused.

## Progression and saves

- `user://save.json`, written atomically (temp file + rename). It holds per-level completion,
  collected fragments, glyph found, best time and hints used, a mid-level snapshot (Continue),
  discoveries, and lifetime stats.
- Levels unlock in order. Fragments gate memory architecture inside a level. Glyphs are
  optional secrets.
- 12 discoveries: First Light, Foundations Remembered, Unbound, Gardener of Memory, Beyond the
  Horizon, Whole Again (all fragments), Reader of Walls (all glyphs), Listener (tap NERA 7×),
  Wanderer (1000 steps), Unguided (a world without hints), Inverted (40 wall steps),
  Afterimage (cross an echo bridge).
- `user://settings.cfg` stores volumes, quality, adaptive resolution, battery saver,
  orientation, sensitivity, haptics, hints and language.

## Development roadmap (as executed)

| Phase | Scope | Verification |
|---|---|---|
| 1 Foundation | project, renderer setup, model, nav graph, solver | unit tests in `run_tests.gd` |
| 2 Runtime | meshing, shaders, NERA, camera, input, mechanisms | autoplay of test levels, screenshots |
| 3 World 1 | tutorial levels: walking, rotation, sliding, ladders | solver + autoplay + renders |
| 4 World 2 | lifts, ferries, wall-walking wheel, gravity drawbridge | same |
| 5 World 3 | memory architecture, echoes, living vines, hidden paths | same |
| 6 World 4 | camera parallax, multi-stage climb, finale | same, plus dead-end analysis |
| 7 UI | menu, HUD, pause, settings, level select, story, i18n | `flow_test.gd`, landscape and portrait screenshots |
| 8 Audio | music, ambience, SFX generator | loudness, seam and spectrogram checks, load check in Godot |
| 9 Ship | icons, export preset, docs, perf probe | debug APK export + `apksigner verify`, exported pack smoke run |

## Known limitations and next steps

- **Not yet tested on a physical Android device.** The APK builds and signs and the exported
  pack runs on desktop. Touch feel, real frame rates, thermal behaviour and the audio mix
  need a device pass. Use Remote Debug in the editor with the profiler.
- The audio was generated and checked by measurement (levels, loop seams, spectra), not
  by ear. Expect to retune gains in `generate_audio.py` after listening.
- The default Godot UI font is used. A custom display font would strengthen the identity;
  add one under `assets/fonts/` and set it in `UiTheme`.
- Translations other than English were written without native-speaker review.
- Google Play needs an AAB (Gradle build template). See `docs/BUILD.md`.
- Ideas for later: more levels per world, a level editor that uses `screenmap.py` logic live,
  and accessibility options (high-contrast handles, larger HUD).
