# AK Engine v1.7 Render Foundation

This stage adds renderer-level invariants before a real Vulkan/DX12 backend exists.
The goal is to remove architectural traps early, while the current editor still uses the temporary Win32/GDI shell.

## Fixed architectural risks

### 1. Standard depth precision collapse

A normal depth buffer loses useful precision when `far / near` becomes large. Large worlds make this visible as:

- z-fighting;
- unstable decals;
- shadow acne/peter-panning getting worse with distance;
- distant surfaces flickering even if world coordinates are precise.

AK Engine now has an explicit `DepthPolicy` and default policy:

```text
reversed-Z
floating point depth
near = 0.05 m
infinite far-plane ready
```

The future Vulkan projection layer must use this policy instead of ad-hoc projection matrices.

### 2. Absolute world coordinates on GPU

Large world coordinates must never be uploaded to GPU as raw absolute positions. The renderer foundation now exposes camera-relative conversion:

```text
CPU world:  int64 cell + double local
GPU input:  float(cameraRelativePosition)
```

This protects vertex transforms, culling, picking overlays and debug drawing from float jitter.

### 3. Untracked render pass lifetime

Manual render pass sequencing later becomes unmaintainable in Vulkan/DX12 because resource states and barriers are explicit.

AK Engine now has a small `RenderGraphPlan` skeleton:

```text
resource declarations
pass declarations
read/write lists
transient/imported resource flags
basic validation
estimated barrier count
```

This is not yet the production RenderGraph. It is the contract that future Vulkan code must grow into.

## Default graph probe

The first graph contains:

```text
resources:
  swapchain
  scene_color
  scene_depth
  ui_color

passes:
  depth_prepass
  main_color
  editor_ui
  present
```

## Probe

Run:

```powershell
.\build\windows-vs-debug\bin\Debug\ak_renderprobe.exe
```

Expected result:

```text
[ ok ] reversed-Z ...
[ ok ] deviceZ near=1 far≈0
[ ok ] render graph passes=4 resources=4 ... warnings=0
```

## Rule going forward

Renderer code must not create arbitrary pass order or raw GPU lifetime ownership outside the graph/resource systems.
Vulkan integration should implement these contracts, not bypass them.

## AKARI in the DLM renderer

Open **Post FX → AKARI**, or use `view.akari` and `post akari 1`. The switch sets GTAO and GI gains to one. `post akari 0` clears both and exits debug view. `post ao`, `post radius`, `post gi` and `post range` use the existing HDR settings. All post commands take one number. The Light and World tabs expose the remaining controls.

The writer keeps AKSCENE 18 for default AKARI settings. Non-default controls use AKSCENE 19 with one `akari` record after `post`. Its 20 numeric fields follow `ak_akari_key` in order.

```text
quality history bounce world sky limit thickness debug bias softness near wide chroma grid cell shadow near_gain wide_gain directional debug_ev
```

Quality 0–3 selects 4, 6, 8 or 10 screen rays. The 24×6×24 surface cache retains camera-relative donors across frames. Positive world gain also enables voxel transport on resident meshes. Grid 0–2 selects 64, 96 or 128 cells per side. Cell size and trace distances use metres.

Debug 0 is the composite. Modes 1–17 show source, AO, ambient visibility, sky visibility, first, second and higher bounces, cached light, sky light, combined indirect, radiance and visibility atlases, world normals, diffuse response, coverage, donor lighting and newly captured donors.

AKARI runs on perspective views before atmospheric composition, transparency and bloom. Screen history rejects projections, camera cuts, scale or generation changes and deforming geometry. Rigid motion uses entity slots 1–2047. Higher slots retain current-frame lighting. GPU storage uses 224 bytes per low-resolution sample plus 331,776 bytes for the two atlas banks. The initial stride is four pixels per axis and doubles above 524,288 samples.

Use `cmake --build <build-directory> --target ak_akariprobe` with the DLM player enabled and a Vulkan device. Run `python scripts/compile_akari.py` with glslangValidator after editing AKARI shaders to refresh the embedded modules.

## S44–S46 perspective cameras and film

Open **Post FX → Lens / FX** or run `view.lens`. Lens controls TAA, SSR, focus distance in metres, aperture, motion blur, sharpening and LUT strength. Enter a .cube path with Load .cube. Auto controls exposure and internal resolution. SSR controls trace rejection and quality. Shot edits the selected perspective camera. All edits participate in undo and redo.

`post <name> <value>` accepts `ssr range taa focus aperture` and the following AKSCENE 20 `film` values in storage order.

```text
motion auto min_ev max_ev adapt lut scale min_scale target_ms ssr_depth ssr_rough samples max_blur sharpen middle_grey ssr_edge
```

**Post FX → Optics** (`view.optics`) separates foreground coverage and background fill at half resolution. Classic uses the existing aperture gain. Anamorphic adds oval bokeh and barrel distortion in Game and Player. Helios 40-2 uses an 85 mm thin lens on a 36 mm gate for blur size, plus an adjustable tangential pupil approximation. Aperture 4 is unity gain, 0 bypasses DOF. The authored field of view is preserved.

**Eye** (`view.flare`) and **Halo** (`view.halation`) use independent HDR thresholds before bloom. Eye synthesizes lashes, streaks and dust in screen space. Halo diffuses highlights into darker areas with separate channel widths. Both start off. The preset buttons enable them. Off zeros their gains.

AKSCENE 30 adds one optional `optics` line after `post`, with the HDR enabled flag and the following `post` keys in order. Profiles 0, 1 and 2 select Classic, Anamorphic and Helios. Range and radius use render pixels, angle uses degrees.

```text
profile fstop squeeze barrel swirl cat_eye rim
glare glare_threshold glare_range lashes streak streak_angle streak_decay dust
halation halo_radius halo_threshold dispersion warmth
```

A zero frame budget uses fixed scale. A positive budget adjusts scale by 1/16 after 24 samples within the configured bounds. Output dimensions stay fixed. The 2D canvas bypasses film. Reflection hits feed temporal resolve before exposure, lens filtering, bloom, tone mapping and the LUT. History resets on projection or resolution changes, camera cuts and time discontinuities. Motion uses rigid transforms for up to 2047 entity slots.

`shot <start> <blend> <target ID> <x> <y> <z> <orbit>` sets a timed shot in seconds. Use target zero for the camera transform. With a target, a zero offset aims from the camera location. Other offsets orbit in world space at degrees per second. The latest started shot wins. Use `shot off` to remove it. The scene stores camera and target generations.

`lut.load <path>` accepts a 2–33 point RGB cube with optional DOMAIN_MIN and DOMAIN_MAX. `lut.clear` removes it. Scene and package store the red-fastest samples inline. Regenerate the six embedded shaders with `python scripts/compile_film.py` and run the `ak_akariprobe` target.
