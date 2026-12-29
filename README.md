# Rainlight Cafe

A 3D wallpaper in progress for a 515 × 1920 display. From a café counter above a river gorge, you can change the season, weather and time of day, or use the controls on the record player.

![Bridge Mist from the same seat in daylight, a thunderstorm, golden hour, a blizzard and at night](preview.png)

**Bridge Mist** is the latest build. It clears some of the storm haze behind the bridge while keeping the planted limestone shelf below the houses. This is a local demo: the weather and record player do not use live services or control system audio. The scene is capped at 30 FPS. Windows wallpaper hosting, touchscreen behavior and power use have not been verified.

## Run

Open [runtime/project.godot](runtime/project.godot) with Godot 4.7.2, let it import the assets, then run the main scene. The project uses GL Compatibility. You do not need Blender to run it.

Press `H` for help, `P` to cycle weather, `[` or `]` to change the hour, and `C` to toggle the day cycle. With help hidden, click the record player keys or drag the fader. See the [preset list](runtime/README.md) for launch options.

## Check the project

From the repository root with Godot and Python 3 on your path:

```sh
godot --headless --editor --path runtime --import
godot --headless --path runtime -- --self-test
python3 runtime/tests/run_checks.py --godot godot
```

The self-test checks picking, rendering setup, cel lighting and weather on the imported scene. Reports go in `runtime/reports/`. Headless checks do not measure frame pacing or display quality.

## Edit the scene

Open [assets/rainlight-cafe.blend](assets/rainlight-cafe.blend) in Blender 5.2.1. This is the editable Planted Ledge scene used by Bridge Mist. The textures are packed. Keep `ViewMain` as the seated camera and the player controls as separate objects. [Composition reference](references/accepted-a.png).

To reproduce the runtime model in a separate file:

```sh
blender -b assets/rainlight-cafe.blend --python-exit-code 1 --python authoring/export_scene.py -- check.glb
```

The [exporter](authoring/export_scene.py) applies the original selection rules and glTF axis conversion. The unedited scene produces the same bytes as [runtime/assets/rainlight-cafe.glb](runtime/assets/rainlight-cafe.glb) with Blender 5.2.1. The water and forest data are baked for that model. Their metadata records the original bake inputs, before the Blender paths were made relative. Geometry changes may require new bakes and matching asset hashes.
