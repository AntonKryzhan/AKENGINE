# AK Engine v2.9 Project Settings Foundation

This patch introduces a single project settings contract for units, coordinate conventions, runtime budgets and build profile.

## Why this exists

A game engine must not let every subsystem invent its own conventions. Physics, renderer, animation, importers and editor tools must agree on:

- meters / seconds / kilograms as runtime units;
- radians internally and degrees only in UI/editor presentation;
- right-handed, Y-up world coordinates;
- camera-relative rendering for large worlds;
- reversed-Z depth policy for large far/near ranges;
- fixed simulation timestep and frame clamp policy;
- streaming and frames-in-flight budgets.

Without this layer, bugs appear much later as subtle incompatibilities: imported assets have the wrong scale, physics works in different units than rendering, culling assumes a different handedness, and shader pipelines use a different clip-space convention.

## Added API

```text
ProjectSettings
UnitsPolicy
CoordinateConvention
RuntimePolicy
SettingsValidationReport
SerializeProjectSettingsText
ParseProjectSettingsText
SaveProjectSettingsAtomic
LoadProjectSettings
BuildSettingsProbe
```

## Current default policy

```text
1 unit = 1 meter
1 time unit = 1 second
1 mass unit = 1 kilogram
radians internally, degrees in UI
right-handed world
Y-up
column-major math convention
Vulkan 0..1 clip space policy
counter-clockwise front face
camera-relative rendering enabled
reversed-Z enabled
fixed timestep = 1/60 s
max frame delta = 0.25 s
max fixed steps per frame = 8
max frames in flight = 2
```

## Rule

Subsystems should read policy from ProjectSettings or a derived runtime config. New hardcoded coordinate/unit policies should not be added to renderer, physics, asset importers or editor tools.

## DLM graphics profiles (S119–S122)

Open **Edit → Project Settings** (Ctrl+,) or **Graphics**. **Editor** saves Scene preferences to `.akcache/editor.graphics`. **Game** saves Game view, Play and Player defaults to `project.aksettings` for packaging. Preview uses the selected draft. Tab switches profiles, Ctrl+S saves the current profile, Revert restores it and Esc cancels pending edits. Scene tools edit authored values separately.

Both use optional decimal `graphics.<key>` entries in `AKSETTINGS 1`. See `ak_graphics_key` and `ak_graphics_valid` in `engine/dlm/ak/settings.dlm`. Environment and post use 0 for Scene, 1 for Off and 2 for On. Virtual textures use 0 for Auto, 1 for On and 2 for Off. Saving Default removes the overrides. Projects without graphics keys keep their previous renderer. A configured Game profile selects hybrid Vulkan when the player has no explicit renderer preference. RT requires Vulkan ray queries.

Editor commands accept `--edit "graphics.game rtgi 1"`, `graphics.editor <key> <value>`, `graphics.game preset low|medium|high|ultra|default`, `graphics.tab rt`, `graphics.revert`, `graphics.save` and `graphics.close`. Save each scope before closing or exporting.
