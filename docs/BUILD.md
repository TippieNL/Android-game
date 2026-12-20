# Building Echoes of the Impossible

## 1. Toolchain

| Tool | Version used | Notes |
|---|---|---|
| Godot | 4.8 stable (standard) | editor + **Android export templates** (Editor → Manage Export Templates → Download) |
| JDK | 17 or 21 (OpenJDK) | 21 was used here |
| Android SDK | platform `android-36`, build-tools `36.1.0`, platform-tools | Android Studio's SDK manager or `sdkmanager` |
| Python 3 + numpy, Pillow, ffmpeg (libvorbis) | only to regenerate assets | generated files are committed |

In Godot: **Editor → Editor Settings → Export → Android**, set:

- `Java SDK Path`, for example `/usr/lib/jvm/java-21-openjdk-amd64`
- `Android SDK Path`, for example `~/Android/Sdk`
- `Debug Keystore`. Godot creates one if it is empty. Otherwise make one:

```bash
keytool -genkeypair -v -keystore debug.keystore -storepass android -alias androiddebugkey \
  -keypass android -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Android Debug,O=Android,C=US"
```

## 2. Debug APK (sideload / testing)

```bash
godot --headless --export-debug "Android" build/EchoesOfTheImpossible-debug.apk
adb install -r build/EchoesOfTheImpossible-debug.apk
```

Or connect a phone with USB debugging and use the editor's **Remote Debug → Run on device** button
(top right), which also streams logs and the profiler.

## 3. Release build (signed)

The preset (`export_presets.cfg`, "Android") is configured for release: package
`nl.tippie.echoes`, arm64-v8a, version 1.0.0 (code 1), `package/signed=true`, immersive mode,
VIBRATE as the only permission. **No keystore or password is stored in the repository.**

### Create an upload/release key (once, keep it safe and backed up)

```bash
keytool -genkeypair -v -keystore ~/keys/echoes-release.keystore -alias echoes \
  -keyalg RSA -keysize 2048 -validity 10000
```

### Provide the key at export time

Environment variables (recommended for CI):

```bash
export GODOT_ANDROID_KEYSTORE_RELEASE_PATH=~/keys/echoes-release.keystore
export GODOT_ANDROID_KEYSTORE_RELEASE_USER=echoes
export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD='…'
godot --headless --export-release "Android" build/EchoesOfTheImpossible.apk
```

Or enter it in **Project → Export → Android → Keystore → Release**. Godot stores that in
`.godot/export_credentials.cfg`, which is git-ignored.

Verify:

```bash
$ANDROID_HOME/build-tools/36.1.0/apksigner verify --print-certs build/EchoesOfTheImpossible.apk
```

### Google Play (AAB)

Play requires an Android App Bundle, which Godot builds through Gradle:

1. **Project → Install Android Build Template…**. This creates `android/build/`; leave it uncommitted, or commit it if you customise it.
2. In the Android preset: `Gradle Build → Use Gradle Build = On`, `Export Format = AAB`,
   and optionally enable `armeabi-v7a` for older 32-bit phones.
3. Bump `version/code` for every upload.
4. Export with `--export-release` as above (the file name must end in `.aab`).

## 4. Regenerating generated content

Everything below is committed, so you only need it after changing a generator.

```bash
python3 tools/audio/generate_audio.py           # music, ambience, SFX  (~2 min; numpy + ffmpeg)
python3 tools/audio/generate_audio.py sfx:bell  # a single asset
python3 tools/make_icons.py                     # launcher / adaptive / themed icons + icon.svg
python3 tools/strings_src.py                    # data/strings.json (5 languages)
godot --headless --editor --quit                # re-import assets / refresh the class cache
```

## 5. Tests and review tools

```bash
godot --headless -s tests/run_tests.gd                      # solver: all levels solvable, items reachable, no dead ends
godot --headless -s tests/seam_audit.gd [-- w1_l3 ...]      # every usable perspective seam per level + rejected (hidden) joints
godot --headless res://tests/autoplay.tscn [-- w2_l3 ...]   # play levels through the real controller
godot --headless res://tests/motion_test.tscn [-- w1_l2]    # NERA motion on stairs/ladders/walls + tap-while-walking
xvfb-run -a godot --rendering-driver opengl3 -s tests/flow_test.gd -- /tmp/shots   # UI flow + screenshots
xvfb-run -a godot --rendering-driver opengl3 -s tests/perf_probe.gd                # draw calls / triangles per level
tools/render.sh data/levels/w3_l2.json out.png [view] [quality] [group=stop ...]   # render a level state
python3 tools/screenmap.py data/levels/w4_l1.json view=1                           # ASCII screen map (perspective seams)
xvfb-run -a godot --rendering-driver opengl3 -s tests/shot_scene.gd -- res://scenes/main_menu.tscn out.png 3 - 720 1280
```

`flow_test.gd` resets the local save of the machine it runs on.

## 6. Performance settings

- Renderer: **GL Compatibility** (widest Android support, lowest power use).
- Settings → Graphics quality: Low/Medium/High changes the 3D render scale (0.7/0.85/1.0),
  MSAA (off/2×/4×); Low also turns off glow and real-time shadows. The UI always renders at native resolution.
- Adaptive resolution (on by default): drops the 3D render scale in steps when the frame rate
  stays under target for 2.5 s, and restores it after 8 s at target.
- Battery saver: caps at 30 FPS.
- Measured cost per level: 86–174 draw calls, 16k–74k triangles (`tests/perf_probe.gd`).
