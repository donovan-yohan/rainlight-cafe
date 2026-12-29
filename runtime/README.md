# Rainlight Cafe — Bridge Mist

Open `project.godot` in Godot 4.7 GL Compatibility, let the asset import finish, and run the main scene. This local demo does not connect to real weather, audio or system media. The seated camera and physical controls come from the imported scene.

From the repository root with Godot on your path:

```sh
godot --headless --editor --path runtime --import
godot --path runtime -- --look thunderstorm
godot --path runtime -- --look heavy-snow
```

Press `H` for the local key guide, then `P` to cycle weather, `[` / `]` to adjust the hour, and `C` to toggle the day cycle. The cycle runs 24 simulated hours in four actual minutes. The weather selection and hour are independent (`--look` sets both initially; `--hour` can override that hour). Physical playback controls remain clickable with the help hidden.

| Family | Starting `--look` values |
| --- | --- |
| Sky and wind | `clear-blue`, `day`, `partly-cloudy`, `heavy-cloud`, `overcast`, `heavy-wind` |
| Rain and winter | `light-rain`, `rain`, `thunderstorm`, `light-snow`, `heavy-snow`, `blizzard` |
| Season and time | `autumn`, `dawn`, `golden-hour`, `blue-hour`, `night` |

`--no-wind` freezes procedural motion and disables the lightning pulse. `--art-hires` requests a 1030 × 3840 review buffer instead of 515 × 1920. `--no-precip` and `--no-litter` isolate airborne particles and settled leaves for capture. Thunder is a distant lighting pulse, without audio. Snow and leaf coverage are authored art states, not physical simulations.

Bridge Mist uses the [editable scene](../assets/rainlight-cafe.blend) with the planted shelf below the houses. In [the atmosphere shader](gorge_atmosphere.gdshader), `bridge_tail_enabled` controls the reduction in low haze behind the bridge in heavy rain.
