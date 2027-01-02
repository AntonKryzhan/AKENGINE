# AK Engine State

## FX37 · AKENGINE Vulkan destruction and Black Tide frame timing

- Extract the cumulative FX30–FX37 ZIP at the AKENGINE root over FX29 or a later FX build through FX36. Win64 builds include the editor, player, grain probe and Faultline. Shaders are embedded. Scene and checkpoint formats are unchanged. Rebuild custom binaries using the matching DLM modules because the in-memory fracture view and flight packet have changed.
- Editor Play and the Vulkan player can use ak.vk_physics for projectile sweeps, penetration, spin, blasts, cuts, structural stress and detached parts. The engine derives support links at bind time for up to 512 centered, axis-aligned, unconstrained static fracture boxes with one collider each. Black Tide keeps its authored links and asynchronous mission loop. Automatic binding does not infer supports for arbitrary imported meshes.
- Character motion, ordinary body simulation, gameplay, graph setup, publishing results and unsupported cases still use the CPU. The engine path waits for required compute results before consuming them. Flight packets allow 64 rounds, 12 blast records and 1024 colliders. Unsupported shots and cuts have CPU paths. The editor's manual single step retains its CPU path.
- Opaque, single-material cut meshes use local geometry plus a GPU transform. Each fenced frame slot checks mesh owner, revision and session before reuse. A cut or a newly visible uncached section can force a rebuild. Transparent and custom surfaces keep the original path.
- Black Tide targets 60 simulation ticks/s. The main loop can catch up by six steps per presentation, retains up to 0.5 s of debt, and waits for input or the next deadline between GPU fence checks. The HUD shows FPS and simulation Hz. T still selects quarter speed. F2 toggles per-second counters on stdout. sim_ms and draw_ms are totals over span_ms. They can include waiting. peak_draw_us is the longest draw attempt. pending_polls counts incomplete physics fences.
- Run projects/Faultline_BlackTide/CheckEdge.cmd with the window in focus for a 1720-tick live run. Only this stress scenario replenishes health, injects blasts at 42 supports in four buildings and walks backward to the map limit. From tick 640 it measures six seconds each facing the main ruin, looking away and facing it again. The log is under the printed TEMP directory. Use --snapshot for a separate 640-tick BMP and packet benchmark. scene_us covers 12 CPU scene collections per view without drawing. packetReuse probes a second collection with the residency flag set, without claiming measured device transfers.
- Run projects/Granular/Test.cmd to verify the shared solver independently of Faultline. The grain probe checks shot spin, fresh cuts, reset and a slab losing support. Black Tide Check.cmd covers re-hits, impulses, support, sliding and mission replay. Windows timing needs a native device test.
- Local DLM 0.154.0 Linux run on Mesa lavapipe, Vulkan validation enabled. Mode 10 completed 1720 ticks with 306 impact jobs, 78 released sections and 156 shattered sections. At the main house 49 sections detached and three furniture objects remained. The CPU packet check reused all 37 visible cut meshes. The independent rotated-wall re-hit test removed 24 then 60 cells in both paths.
- In ten alternating pairs of Clang -O1 builds at tick 640, median scene collection facing the ruin was 12.023 ms before the transform change and 9.474 ms after. Looking away was 4.521 and 5.027 ms respectively. These cold geometry packet samples include scheduling noise from concurrent builds and exclude rasterization and presentation. They do not measure device FPS.

### Cumulative Win64 package · 2027-01-02

The [FX37 download](https://github.com/AntonKryzhan/AKENGINE/tree/main/downloads/FX37) contains the changes since [FX29](https://github.com/AntonKryzhan/AKENGINE/commit/863dd448f096de5ff19d1598720abe3eb8741b5b). Earlier installation notes below apply only to the individual patches. The Black Tide scene uses the Art, Coast and Unit directories bundled in the ZIP. Use the packaged editor in `build/Win64` with `Edit.cmd`. The shader sources and embedded modules ship together.

The six input ZIPs passed CRC checks. All four supplied executables passed the Win64 UCRT checks in `scripts/build_win64.py`. Packaging ran on Linux without a Windows desktop or Visual Studio. Native Windows execution, hardware GPU timing and the interactive editor smoke test were not repeated during publication.

## FX36 · Faultline Black Tide · Vulkan physics

- Extract over FX35. Launch `projects/Faultline_BlackTide/Play.cmd`. The executable embeds the compute shaders. The level, assets, inputs and checkpoint format are unchanged.
- Vulkan integrates rounds, sweeps through intact and damaged colliders, handles penetration, ricochets and blast shielding, and evaluates heat and fracture at impacts. A second kernel builds cut surfaces with UVs, normals and collision boxes. Slab state is reused on the device until changed externally. The solver skips empty submissions.
- DLM commits results at the next fixed step. Player movement, mission logic, heat diffusion and event dispatch still run on the CPU. Gameplay queries and drawing still need host geometry. Disconnected cuts and outputs beyond 512 boxes or 4,096 quads per cut use the host mesh builder. The Black Tide GPU path expects at most 1,024 colliders and eight external blasts per step. Batches over 64 rounds, more than four explosive rounds or unsupported weapon profiles use CPU ballistics.
- `Check.cmd` writes `BlackTide-test.log`. Use the labeled 480-tick runs for diagnostics on the same machine. Rendering is excluded. Vulkan `simulation_us` includes device initialization and `steps_us` excludes it. The CPU reference disables the GPU particle pool and can produce a different collapse sequence. Check `CPU flights`, `CPU surfaces`, `wait_us` and `savedUploadBytes` alongside the GPU job counts. The GPU route also exercises checkpoints. Rebuild embedded shaders with `python scripts/compile_grains.py`.

## FX35 · Faultline Black Tide · Vulkan fracture and persistent fragments

- Extract over FX34. Run `projects/Faultline_BlackTide/Play.cmd` to play or `Check.cmd` to run the tests. Shaders are embedded. The map, assets, controls and checkpoint format are unchanged.
- The Vulkan solver handles local cuts, section capacity, load transfer, fatigue, detached slab motion, friction and impact fracture. Moving and sleeping wall sections remain targets. Shots eject debris along the shot axis with separate back spall. Off-centre contacts transfer angular impulse.
- Each settled fragment retains its own transform, dimensions, material and shape in a 16,384-entry GPU ring. Oldest entries are recycled at capacity. Fragments react to impacts and loss of support. Small debris has no player collision and is transient across save/load. Smoke and sparks still expire.
- The CPU still handles gameplay rays, dispatch, applying topology changes, rebuilding damaged meshes and updating collider proxies. The following fixed step synchronizes with the solver fence. Per-fragment state stays on the device. `--gpu-test` exercises repeated shots on a rotated detached panel, support failure, sliding, fracture and feedback. `--gpu-sim` and `--cpu-sim` are simulation-only runs.

## FX34 · Faultline Black Tide · Structural damage and settled debris

- Apply over FX33 and launch `projects/Faultline_BlackTide/Play.cmd`. The standalone executable embeds its shaders. The level, textures, checkpoint format and controls are unchanged.
- In `ak.structure`, add parent members before their dependants, calibrate the intact frame once, then check edits before solving. The solver apportions load and moments over up to four authored supports per member. Contact area and remaining section come from connected cut cells. Excess load accumulates over time and can detach members in sequence. Ordinary hits on masonry cut locally. Glazing, explosions and impacts of falling bodies can also cause whole-member failure.
- Vulkan builds up to 1,024 static clusters per scene. Each occupied 50 × 20 × 50 cm cell uses a single mesh instance. Settled fragments stop integrating. Increment the rubble revision on support changes and change the session on reset. Piles are visual, have no gameplay collider and are not serialized. The first 23 distinct texture sets use source maps. Unmapped materials and overflow use tinted geometry. Smoke and sparks retain their separate pass.
- `Check.cmd` runs the structure, local damage, mission and checkpoint checks and renders the sample impacts. `tools/grainprobe` covers GPU material selection, history, resting debris and reset. Regenerate embedded shaders with `python scripts/compile_grains.py`.

## FX33 · Faultline Black Tide · Vulkan debris

- Run `projects/Faultline_BlackTide/Play.cmd` in the extracted folder. The game includes the compiled shaders. `Continue.cmd` resumes a checkpoint. The supplied AKSCENE 35 and asset paths are unchanged. The new solver runs in the standalone game. The included engine source changes apply over FX32.
- In a Vulkan game loop, call `ak_rubble_start` on a fresh grain pool with a stable world anchor and a distinct scene epoch. Call `ak_rubble_begin` before each fixed 60 Hz tick and `ak_rubble_finish` after the last local break event. CPU physics still owns structural bodies, collision cuts, movement, damage, AI and saves. The sparse broad phase avoids static pair checks while preserving triggers and ordered pairs.
- Up to 2,048 visual fragments use a shared chipped mesh and swept sphere contacts against the scene. A 32 × 32 grid indexes up to 4,096 collision shapes including cut blocks. New fragments replace the oldest slots. The last 16 blast events can wake fragments. GPU memory holds motion across frame slots, with no CPU readback of fragment transforms. These fragments have one-way scene contacts. They do not block the character or collide with each other.
- Up to 64 concurrent impacts each simulate 128 grains with contacts inside the burst and scene sweeps, plus 32 dust sprites and 16 flecks. Dust and flecks use visual motion. The original CPU path remains available to games that do not opt in.
- `Check.cmd` runs movement, collapse, defeat, victory and save recovery. It compares the CPU work of `--cpu-sim` and `--gpu-sim` in microseconds over 480 ticks with rendering excluded. It then runs `Faultline.exe 2 76` with a BMP destination in the temporary directory to exercise three Vulkan frames. The extended `ak_grainprobe` checks indirect rendering, expiration and pool rollover (codes 31–38). Rebuild kernels with `python scripts/compile_grains.py`.

## FX30–FX32 · Granular impact patch over FX29

- **FX30** routes additive point emitters through Vulkan Compute even in mixed batches. Forced CPU emitters and overlapping alpha point emitters retain the billboard path.
- **FX31** submits a 160-byte visual event per retained impact. One 128-lane workgroup handles grid contacts, gravity, drag, restitution, friction, dust, flecks and depth sorting. Up to 64 independent bursts share the 65,536-sprite budget with normal emitters. A full pool replaces its oldest event. Each active frame slot keeps 263,168 bytes of history on device when storage allows. A missing history is reconstructed from the seed and the 60 Hz simulation tick. Grains interact within their own burst against one sampled support plane. The CPU owns damage, topology, large fragments and save games. Visual bursts expire after two seconds and are transient. AKSCENE 35 and the software path are unchanged.
- **FX32** adds `projects/Granular/Impact.akscene`. Extract the patch at the engine root. `Play.cmd` runs the fixed-clock `--fracture-show` sequence using the scene's input-enabled weapons. `Manual.cmd` uses primary fire for all three panels and secondary fire for the steel dent. `Edit.cmd` opens the scene. `Test.cmd` runs the probe and captures four Vulkan frames at tick 320, saving the last frame, profile and logs under a new directory in `%TEMP%`.

Rebuild the embedded SPIR-V with `python scripts/compile_grains.py`. Build `ak_grainprobe` with the existing `--qa` option. Run it from the engine root. Failure codes 10–20 concern simulation and 21–28 concern rendering.

DLM 0.154.0 checks on Linux with Mesa lavapipe passed for mixed GPU/CPU routing, visible pixel changes, pool saturation, expiration and material impacts. The 900-tick demo produced 119 shots, 10,195 removed cells and 21 split parts on both simulation paths. The 320-tick Vulkan snapshot reported 20 jobs and 3,520 particles. These checks do not measure hardware frame rates.

## Windows x64 binaries · 2027-01-01

The [download list](README.md) includes the FX29 Pristan Vulkan editor and player plus five optional tools. The date identifies the upload. These are prebuilt executables supplied separately from the source tree. This publication changes no engine APIs or scene formats. Extract the selected ZIPs at the repository root. The editor ZIP uses LZMA and can be opened with 7-Zip.

All seven executables passed the Win64 PE and UCRT checks in `scripts/build_win64.py`. The archives were checked against the supplied binaries. [SHA-256 checksums](downloads/AKENGINE_Win64_2027-01-01.sha256) cover the ZIPs and their extracted files. The binaries were not run on Windows during packaging on Linux.

## FX29 · Pristan Vulkan source

The editor, player, renderer, shader sources and probes include the FX16–FX29 changes and the subsequent terrain, model cache and Vulkan updates for Pristan. Build with [DLM 0.154.0](https://github.com/AntonKryzhan/DLM/tree/be230c602408f495570664b6cfadb76261329243) and the matching standard library pinned in [scripts/dlm_sdk.json](scripts/dlm_sdk.json). The Sever and Pristan projects are distributed separately. The prebuilt downloads above are unchanged.

### Model streaming and visibility

The editor and player retain recently hidden decoded assets of at least 64 KiB for up to 90 streaming updates. Reuse is limited to one eighth of the existing residency budget, capped at 128 MiB. Under pressure the normal in-flight guard applies. Opening a scene or importing assets can populate .akcache/models and .akcache/treegen. These folders contain disposable derived data for rigid GLB geometry, external material maps and vegetation. Source changes or a bad checksum trigger a fresh import.

The editor and player cache prepared static GLB and OBJ meshes as .akcache/models/*.aklod (AKLOD001). The first import writes local material slots, meshlets, alternate index order and LOD ranges and errors. Sources from 1 KiB to 64 MiB with self-contained geometry and a prepared record within 64 MiB are eligible. A miss, source change or validation failure falls back to normal import. External images and MTL files are resolved on each load. For OBJ, use norm or map_Kn for tangent-space RGB normals and map_ORM for packed occlusion, roughness and metallic in R, G and B. The bump and map_Bump aliases expect RGB normal maps.

Vulkan updates camera-dependent terrain in a reserved span before static meshes. Each frame slot commits its terrain revision on successful submission. A larger span, wider index type or a change to static geometry still triggers a full repack.

Raster visibility can use a 9 × 9 octahedral atlas starting with a single compatible distant rigid instance. Up to eight distinct rigid meshes receive atlases per frame slot. The mesh remains available for close views and shadows. Skinned, moving and incompatible surfaces keep mesh LOD. TreeGen selects crown clusters and impostors by projected size and the current pixel budget. Vulkan skips host uploads for ranges fully generated by visibility and indirect emission. The streaming, vegetation and VT probes cover reuse, pressure, imports and packet transfers.

### Terrain rendering and profiling

The editor and player use early depth testing for opaque PBR terrain with a direct atlas. Custom graphs, blended surfaces and ray pipelines keep the general shader. Run scripts/compile_land.py after changing the opaque terrain shader. Camera-driven tessellation keeps texture descriptors resident. Directional shadow pages track the emitted triangles of intersecting terrain blocks, including stitches.

F3 exports terrainEpoch and opaqueLandDraws in scenePreparation. In the editor, vkFrameNs, vkPostNs and vkMaterialNs split the existing Vulkan setup time. vkFrameBuilt, vkGenerationChanged and vkSetCountChanged identify frame creation and material refresh triggers.

### HD terrain materials

Landscape → Paint → Material preserves square image maps with sides of 256, 512, 1024, 2048 or 4096 pixels. The channels can use different sizes. The 128 × 128 preview stays available to older render paths and the editor. All layers use terrain UVs for colour, normal, ORM and emission. The near, base and distant scales in Tiling fade together across the assigned maps. Textures can stretch on steep slopes.

HD layers use up to two anisotropic taps. The CPU writes wrapped mip levels directly into the atlas and shares its stamp until a texture edit invalidates it.

Scenes with HD planes use AKSCENE 47. Each layer appends a 16-bit size code after its existing data. Each nibble, starting at the low end, stores zero for preview only or the base-two exponent for colour, normal, ORM and emission in that order. Nonzero planes follow as one packed 24-bit RGB stream using the terrain grid codec. The per-terrain limit is 68,157,440 plane pixels including previews for unextended planes, subject to a 16384 × 16384 atlas and the scene grid limit. The editor rejects allocations outside these limits. Scenes without HD data keep their previous version rules. Use the matching editor and player together.

Run tools/workspaceprobe/dlm/terrainhdprobe.dlm for import, mixed resolutions, packed round trip, wrapped atlas borders, mip and stamp equivalence and channel reset. The Vulkan checks use software Vulkan on Linux. Windows desktop playback and RTX performance require a hardware run.

## Landscape · Terrain Size and Erosion · FX29

Select a terrain, then open Landscape → Terrain Size. Tile X/Z is the square span (1–16384 local meters), Cells / side accepts 4–4095 on a single finite terrain and 4–256 on linked or streaming tiles and Height scale multiplies the current relief (0.01–100). Apply once to resize the connected grid around the selected center. The grid follows the same edge, corner and transform rules as painting. Resampling keeps shared borders, layer weights, texture assets, graph data and planted vegetation. Coarsening filters fine details. Undo restores the original samples. Infinite terrain uses vertical transform scaling for generated tiles.

Native grid imports a square image of 5–4096 samples per side at one vertex per pixel. Use a single finite terrain. For example, a 4096 × 4096 map has 4095 cells per side and 16 × 16 internal draw tiles. The last tiles are clipped. The landscape has a single shared grid for sculpt, erosion, paint, collision and export. Fit to grid resamples to the applied resolution and also accepts rectangular sources. Increasing the existing cell count interpolates the saved heights. Reimport the original to recover detail previously lost to resizing.

Export uses the current resolution. Export PNG16 writes one unsigned grayscale sample per vertex, row zero at local −Z. Auto range maps the tile extrema to black and white and stores the two signed elevations in the optional akHT chunk. External images without this chunk use the Black and White elevations. Manual range always uses those two elevations and clips on export. Disable Infinite under Tiles for import or erosion. With Infinite enabled export reads the authored source grid.

Landscape → Sculpt → Erosion computes runoff, transport and settling over the brushed area on release. Strength controls transport, Flow steps sets 1–64 iterations, Rock beds sets the thickness of the resistant and friable strata cycle, and Talus sets the slope threshold for rockfall. Shift runs gravity alone. Start with a radius covering several cells. Wet erosion concentrates incision along drainage paths. Large storms first cut the main channels over a wider catchment grid and then route finer tributaries on the incised relief. Transfer only the height differences to preserve underlying samples. Esc cancels a stroke, Ctrl+Z undoes it. This heightfield cannot form overhangs.

Gully size adjusts wet channel width independently of brush radius. Drag the logarithmic slider from 0.25× to 16× or use the 1× button to restore the original solver. Esc cancels a drag. Only subsequent wet strokes use the new scale. Large channels retain finer tributaries, with widths limited by the footprint and sample spacing. Run erosionprobe --4k to check transport, seams and channel widths.

Large grids use AKSCENE 45 with packed heights and masks. The scene byte limit is 512 MiB. Update both the editor and the player. Graph stamping and procedural streaming still use grids of at most 256 cells per side. Run landsizeprobe, heightprobe, erosionprobe, tiledprobe and largeioprobe in tools/workspaceprobe/dlm. Pass --4k to erosionprobe to include the large cone test. Small paint strokes on a large grid update the affected mask and material mip regions. Run landsizeprobe with --paint to compare those updates against full bakes. Run workspaceprobe with --land and --land-vulkan separately.

## Terrain detail · FX29

Above 256 cells per side, draw tiles partition the grid into blocks of up to 32 × 32 cells. A quadtree refines by height error and camera distance. Its leaves share boundary vertices across tile and level changes. Terrain detail and Terrain LOD control the selection within a bounded working set. Inside the detail radius a persistent level of detail depends on measured relief. The highest-error 8 × 8 pages qualify for finer spacing within fixed budgets. Camera distance can add finer detail, and the relief constraint fades beyond the radius. A distant orbit reuses the mesh when the whole field is in range and the projected error cannot add splits. Dense noise and zero error still respect the mesh budget. The original heights remain available at every distance. The normal estimate includes diagonal samples without moving the vertices.

On these tiled grids, non-flat source cells near the camera can now split into four intervals per axis through the first 50 m and two intervals through 75 m at 1 m pitch. A shorter Terrain detail setting reduces both radii proportionally. The inner and outer radii are capped at 52 and 100 source cells before adding a travel margin for up to six cells of motion per axis. Shared edge samples connect adjacent levels. Hermite interpolation preserves corner heights, clamps to the cell extrema and limits displacement from the source triangles to 0.08 local units or 12% of the cell width, whichever is smaller. The saved grid and collision surface are unchanged. Grids of up to 256 cells per side retain their two-way near split.

Near terrain receives automatic directional shadow bias in raster and ray modes. Grazing sunlight and disagreement between the receiver plane and smooth normal drive up to 4 cm of normal offset. The correction fades from 50 to 90 m and has no profile key. The tiled probe checks spacing, shared edges, original samples and distant reuse. Software Vulkan comparisons on a synthetic slope show reduced faceting with some fine stripes and speckles remaining at grazing angles. Native Windows and RTX performance are unverified.

With workers enabled, grids of at least 1024 cells can rebuild a view in the background. One reusable snapshot per active 4096 x 4096 grid holds approximately 64 MiB of heights and 4 MiB of tile metadata. The previous complete mesh remains visible until the replacement is ready. A completed job requests a frame even if camera input stops. Editing or undo invalidates pending geometry. New erosion strokes distribute incision across channel banks. Loading a scene never re-erodes existing heights.

For smaller grids, Graphics → Quality has two independent settings for each Editor and Game profile. Terrain detail (m) selects nearby 8×8 blocks by distance from the camera to their bounds. The default is 50 m. Both grid types accept 0–8,000,000 m (8,000 km). Zero disables near refinement. Use the distance steps or enter whole metres. Camera clipping and streaming radii remain independent. Terrain LOD (px) controls the maximum projected height error for distant patches. Auto follows the global LOD setting. A larger value up to 8 px allows coarser geometry and zero preserves the source resolution outside the near blocks. Optional AKSETTINGS 1 keys are graphics.terrainDetailM and graphics.terrainLodCentiPx (801 means Auto).

The terrain builder caches an extra mesh range for curved cells and merged planar runs. Vulkan switches index ranges without rebuilding geometry on camera movement. This trades additional resident memory for stable uploads. Blocks retain all source edge samples. Interpolated heights stay within the cell extrema and within the smaller of 0.08 local units or 12% of the cell width from the original triangles. Physics, picking, scatter and the saved height field keep the original grid.

Camera draws, directional and local shadow maps and ray queries share the same terrain block mask and distant LOD. A change of mask or level invalidates the affected shadow pages even when the triangle count stays constant. Ray tracing shares the resident vertex stream across patches of each terrain mesh and updates the index ranges and BLAS of changed patches on camera motion.

In Graphics → Shadows, Shadow distance (m) defaults to Auto. In Auto the strongest directional light also captures distant terrain in three overlapping depth maps spanning 640, 2048 and 9216 m in light space. The fade follows the camera continuously even when the depth grid snaps. Near virtual pages keep their resolution. The extra maps use 12 MiB per active D32 atlas, blend across borders and reuse unchanged projections until a grid crossing, a depth or sun change, a terrain update or an atlas relocation. Ray shadows combine with this terrain visibility by taking the lower visibility. Other casters keep their existing range in Auto.

Enter 16–32,768 m for a camera-centred sun shadow radius or 0 for Auto. The optional graphics.shadowDistanceM key is independent for Editor and Game. Manual mode fades visibility back to full light over the outer 10% of the radius in raster and ray modes. Up to three cached maps cover terrain and rigid objects large enough to cast distant shadows. Their texel footprint grows with range. The camera far plane, resident objects, local lights and RT ray length remain separate. Run shadowprobe to check range changes, instancing, refresh masks, relocation and the raster and hybrid draw lists.

Distance checks used DLM 0.154.0 and software Vulkan on Linux. At 1,300 m, Auto matched the previous reference frame byte for byte. At 6,050 m the test ridge cast a visible shadow with an 8,000 m range in raster and hybrid RT. The 4,096 m cutoff matched the shadows-off control. Windows GUI checks and hardware timing require a Windows system with a physical GPU. Visual Studio and a physical GPU were unavailable on the Linux build host.

At grazing angles terrain normals keep their original orientation through the lighting horizon. Sculpt Noise uses a continuous field across tiles and applies the strongest overlapping dab per stroke. Existing peaks stay intact until edited with Smooth.

Run noiseterrainprobe, relieftopologyprobe, reliefprobe and terrainshadowprobe under tools/workspaceprobe/dlm. The last test compares camera indices with shadow blocks and fresh and cached ray packets over five views. Pass --rt to terrainshadowprobe on a Vulkan ray-query device to check sparse uploads, repeated frames and the return to the starting view under both depth conventions. Pass --vulkan to reliefprobe to compare CPU selection against GPU triangle counts. Add --large for a 256×256 tile with multiple indirect batches and Hi-Z enabled. Run workspaceprobe with --graphics, --land and --land-vulkan separately.

## Landscape · Paint · FX29

One numbered palette replaces the colour buttons and the second texture panel. Layer 1 starts with the terrain material. Drop a Project image, a single-material MTL or a TEXGEN .aktex recipe on a row or directly on + Layer. Clicking + Layer reserves the next free channel. Empty rows stay local to this selection. Use Material to assign a Project asset, browse an image with ... or capture the terrain’s Inspector material. Drop individual colour, normal, packed AO/roughness/metallic or emission maps onto their rows. Paint → Tiling sets Base tiling (1–64 repeats across the terrain), Near multiplier (1–64, 1 disables), Near range (50–300 m, default 100) and Near fade (1–300 m, default 50) for each assigned layer. At base 64 and multiplier 4, Vulkan uses 256 repeats through 100 m and smoothly returns to 64 by 150 m. Far tiling (0 disables, 1–64 repeats) starts at Far start (1–65535 m) or the end of the enabled near fade, whichever is later, and reaches full strength at 1.25 times that distance. Each scale keeps fixed UVs and its own mip level. Only a fade samples two scales. Colour, normal, packed maps and emission share the transition. The CPU fallback uses Base tiling. Each layer retains the 128 × 128 compatibility maps and can also contain HD planes.

Click a layer to paint. Shift erases only its mask. Painting Layer 1 restores the underlying surface. Limits affect brush and Fill using terrain-local height and slope in degrees. They are per-layer tool settings for the current terrain selection. Fill, Clear and Delete ask for confirmation. Clear removes coverage, Delete also removes the material. Layer 1 can be unassigned. Physical slots remain stable for graph outputs, with 12 channels per tile. Existing untextured mask data can be erased or assigned a material. Custom near settings use AKSCENE 46 and require the updated editor and player. With default near settings the existing version selection applies, including AKSCENE 44 for smaller grids with distant tiling and 45 for large grids. Earlier scenes default to 1×, 100 m and 50 m, retaining their original tiling.

Paint history exchanges masks on changed tiles without copying the world. Compatible finite terrain reuses material slots. Streaming tiles, forest dependencies and incompatible material bindings keep the full asset path. Run workspaceprobe --land and --land-vulkan, and the independent paintbrushprobe, paintmapsprobe, paintrefreshprobe, paintrepeatprobe and largeioprobe under tools/workspaceprobe/dlm in scratch directories. Near and far tiling tested with direct and virtual textures on Linux Vulkan (llvmpipe). Native Windows and NVIDIA performance remain unverified.

### TEXGEN materials

Import a TEXGEN .aktex file into Project or browse for it in Material. Applying it to a layer or its colour slot bakes albedo, normal (from height if needed), packed AO/roughness/metallic and emission. Drop it on a specific PBR map to replace only that map. With a terrain selected and Paint active, Layer N in TEXGEN applies the current graph or a Library preset directly.

Apply preserves the layer mask and tiling. It creates one undo step when the maps change. Scenes store the resulting maps, so editing a recipe requires applying it again. The player needs no TEXGEN files. Run tools/workspaceprobe/dlm/painttexprobe in a scratch directory with Vulkan. Validation used Linux software Vulkan and a MinGW Win64 cross-build. Native Windows desktop and MSVC checks remain pending.

### Tiling

Opaque Vulkan terrain samples the embedded layer maps at their own repeat rates and blends them with the original paint masks. Each map has its own periodic mip chain. Up to four samples along the footprint reduce blur at grazing angles. Existing scenes need no conversion. The 513 × 513 bake remains available to the CPU renderer, transparent surfaces and materials with a separate occlusion map.

Run paintrepeatprobe with --direct and --virtual, each with and without --color. The probe measures stripe transitions at 4×, 24×, 38× and 64×. At 38× the bake retained 2 of 27 transitions and the layer sampler retained all 27 on software Vulkan.

## Scene flight and large-map editing · FX29

Hover the 3D Scene to fly with WASD. Q descends and E ascends along world Y. Hold RMB and scroll to set the session speed from 1/16× to 16×. Three steps double or halve the rate. The status bar shows m/s during orbit. Shift accelerates 4×. The wheel alone zooms. 2D, text entry and Game keep their controls.

Structural edits transfer unchanged terrain between the live scene and history. Brush strokes index nearby samples, erase in a batch and retain the terrain preview. Resident meshes and materials survive regular object removal, repeated drops and plant strokes. Undo exchanges recycled bindings. New external resources and changes to streamed forest sources still use the full loader. The scene format is unchanged.

Run tools/workspaceprobe/dlm/wasdprobe.dlm for input and tools/workspaceprobe/dlm/editbench.dlm for edits, slot reuse, rollback, history wrap and Play/Stop. The latter uses Scenes/Island.akscene and Assets when run in the LOST project, otherwise it builds a test tile. Pass --vulkan to compare rendered frames across painting, erasure, undo and redo.

## TreeGen editing · FX29

Double-click a .treegen in Project or Assets, or choose Info → Edit in TreeGen. Use and drag still place the model. Select an individual tree in Scene or Hierarchy and click TreeGen to edit its source. Unlinked tree objects also offer Edit in TreeGen in the Hierarchy footer. Right-click the TreeGen tab for a new plant. Baked meadow tiles must be rebuilt from their source plants.

Save to AK starts at the original file. Confirm replacement to update all references to that asset in the current scene, or choose a different filename for a separate asset. A changed source on disk requires a new name or reopening. TGE1 and AKSCENE stay unchanged. Deploy build/Win64/ak_editor.exe and Vegetation/TreeGen.html together, keeping the installed TreeStudio and WebView2 DLLs.

Run tools/vegetationprobe/dlm/treeedit.dlm with two distinct valid plant exports and an empty scratch directory. It exercises selection, invalid-file dispatch, shared mesh reload, scene preservation and conflicting saves.

## FX25–FX29 · Vulkan scene and visibility work

FX25 reuses per-slot transforms for rigid entities and streamed ground. Translation updates the eye-relative position, rotation recomputes the projected pivot, and changes of world cell or mesh bounds invalidate the history. Bent plants and changed poses are resolved from the live scene. The ground history covers 32 to 65,536 entries per slot.

FX26 compares instance rows and read-only terrain, Meadow and emission data against the last submitted packet in the slot. Sparse transform uploads cover the first through last changed 64-byte rows of a page. Writable indirect commands, counters and visible lists are still refreshed. Allocation changes and failed submissions invalidate reuse.

FX27 uses serial SIMD for small command tables. Starting at 8,192 jobs each frame slot alternates six real packs between serial and worker paths, then selects workers only if median time per descriptor improves by more than 5%. The choice resets after 600 eligible uses, a change of worker count or a twofold change in table size. Both paths preserve descriptor order. The profile field packWorkerLanes is zero for serial packing. FX28 dispatches consecutive singleton jobs in groups of up to 64 and short jobs of 2–16 instances in groups of up to four. Large jobs and terrain retain their individual workgroups. Classification, visibility tests, LOD and output ranges are unchanged.

FX29 uses bitwise SIMD for packet comparisons and transform, terrain height and paint transfers. The profile records instanceSavedBytes and descriptorSavedBytes as parts of packetSavedBytes. Compare emitGroups to emitJobs for the emission pass only.

Use DLM 0.154.0. Run gpuprobe, vtprobe and jobsprobe (also with --surface), then check Field, Alderwater, Oak and Aster with fixed camera and quality. Compare frame intervals and GPU timings on the target device. No project or asset conversion is required.

## FX22–FX24 · Scene collection and frame pacing

FX22 retains the immutable TreeGen and pine payload in the owning Vulkan frame slot. The renderer rewrites the camera, plant headers, weather, dynamic lists and terrain data. Mesh generation, geometry epoch, bucket order, packet layout and the Meadow path gate reuse. A packet above 64 MiB is not retained. The trace field `hostPacketReusedBytes` counts CPU payload reuse separately from `packetSavedBytes` on upload.

FX23 allows active animated Vulkan views to draw between fixed simulation ticks. The player's Video frame limit still applies. The trace separates the requested period, event waits, frame throttling, fence waits, acquisition and presentation. Player `AK_PRESENT_MODE=auto` prefers mailbox. Values `fifo`, `mailbox` and `immediate` request a specific mode. Unsupported choices fall back to FIFO. The editor keeps its existing presentation policy.

FX24 resolves the Game profile of a loose level under Scenes with sibling Assets to the existing project root settings in both editor and player. Explicit settings and package rules take priority. Previous per-scene profiles are left in place. Save Game settings again to change the shared file.

Use DLM 0.154.0. Run vegetationprobe with a TreeGen oak, jobsprobe --surface under Vulkan validation, and tools/workspaceprobe/test_workspace.py with the editor and player. Compare Field and Aster on the target GPU with the same camera, resolution and quality, checking frame intervals as well as CPU collection and GPU time. No shader or scene migration is required.

## FX19–FX21 · Vulkan visibility and foliage

FX19 expands Meadow patches on the GPU with VK_EXT_mesh_shader. Each workgroup handles up to 32 vertices and 32 triangles and uses the same terrain, wind, tint and LOD inputs as the indexed path. The profiler records meshGrassRuns. Unsupported devices, single draw mode and species beyond the 16 MiB mesh packet budget keep the indexed renderer.

FX20 reuses the HDR target before lighting for per-pixel opaque draw and instance keys. Two or more eligible complex draws enable the visibility pass. G-buffer replay skips unowned 2×2 quads before sampling materials. Other draws retain full shading. RTGI shares the first candidate material evaluation across matching hits in a 2×2 group and preserves per-ray lighting and filtering.

FX21 uses sparse 4×4×4 occupancy masks and wind bounds for shared TreeGen crown sections. Visible sections keep their authored triangles and existing LOD rules. Current-frame Hi-Z refines uncertain tile boundaries against finer depth. The 256×192 level costs 192 KiB when the storage buffer range permits it.

Use DLM v0.154.0 from scripts/dlm_sdk.json. Shader regeneration order is compile_meadow.py, compile_shadows.py, compile_fx9.py and compile_visibility.py --lib <DLM/lib> in scripts. Run meadowprobe with Meadow.treegen, ownershipprobe, vegetationprobe and checkvox with a TreeGen asset, and tools/gpuprobe/test_gpu.py with --vulkan. No scene or asset migration is required.

## FX16–FX18 · Vulkan ray queries

FX16 stops sampling a soft sun shadow when one opaque triangle covers the entire light cone. The deferred path filters partial visibility across compatible receiver planes. Hard shadows, cutout tests, source radii and quality budgets stay intact.

FX17 uses screen depth to bound the first reflection query on water and smooth rigid surfaces when SSR is enabled. The nearest scene hit wins. A miss retries at full ray distance. The weather water flag is independent of SSR settings.

FX18 separates an opaque prefix or suffix inside mixed TreeGen BLAS. A portable 16-cell opacity map classifies uniform alpha footprints and keeps bilinear sampling for uncertain hits. Static triangle BLAS use fenced Vulkan size queries and compact copies when aligned savings reach 1/32 of their arena. Profiles expose rtMeasuredBlas, rtCompactedBlas, rtCompactSavedBytes and rtRetiringBytes.

Rebuild the affected shaders with scripts/compile_shadows.py and scripts/compile_fx9.py. Run shadowprobe --rt, shadowprobe --rtgi and python tools/reflectionprobe/check.py with the player path.

## DLM S08.3-S10 - Vulkan visibility and frame uploads

Player keeps `--visibility reference` by default. `cpu` packs instance data with SIMD and the worker pool. `shared` and `subgroup` compact draw lists in the existing Vulkan graph. `auto` samples GPU timings per frame slot. Regenerate the two modules with `scripts/compile_visibility.py` and the pinned SDK. Run `tools/s10probe/s10.py` with the previous and current Player for fixed-camera comparisons. Software Vulkan parity does not establish hardware performance.

## FX13–FX15 · Vulkan scene uploads, visibility and pipeline reuse

FX13 keeps immutable canopy blocks, pine atlases, rig weights and morph tables in the fenced scene buffer. Instance pages use an exact SIMD comparison of packed transforms. A new device allocation, layout change or failed submission invalidates reuse. Camera movement inside a 1024 m cell can reuse unchanged RT instances, including their TLAS transforms. Rays convert between view space and the current cell in the shader.

FX14 selects the subgroup visibility shader when the Vulkan device supports the required compute operations. Eligible opaque batches use an ordered scan and VK_KHR_draw_indirect_count. The fixed-count path remains available and transparency keeps the authored order. Profiles export waveVisibility, countedCalls, countedSlots and packetSavedBytes. Counted slots measure candidate capacity before compaction.

FX15 persists validated pipeline data under AKEngine/Vulkan in the local application cache. A missing, incompatible or corrupt entry starts cold. The single-slot player may collect a CPU scene packet while the previous frame is pending. Device writes, history advancement and image acquisition remain fence ordered. No scene or material conversion is required.

Run vtprobe --surface, shadowprobe --rt and --rtgi, tools/gpuprobe/test_gpu.py and the pipeline cache probe in tools/gpuprobe/dlm/cache.dlm. Rebuild visibility with scripts/compile_akari.py and the ray variants with scripts/compile_fx9.py.

## ST1 · Stability and CPU cost on FX12

Sky, LUT and camera shot edits keep reversible field changes alongside the existing Post FX history. Structural edits still retain full snapshots. The FSR number field accepts legacy weights and rounds mode entries. Terrain sampling rejects incomplete grids and brushes with a zero effective radius.

Pending resource releases are coalesced, paused streaming lanes resume when their budgets return and loose reads skip unused digests. Scene and package verification stay active. Vulkan retries retire an acquired chain after failed recording, refresh each texture slot once and reserve bounded space for growing frame buffers. SIMD covers terrain and byte copies, TGE1 map and index import, alpha masks and mapped U32 uploads.

Run tools/streamingprobe/dlm/streamprobe.dlm from the repository root. Additional regression coverage lives in veg8probe/stability, fx9probe/postswitch, fx9probe/switchbench with the scene path and --sky, workspaceprobe --land and vtprobe --surface. No scene or asset conversion is required.

## FX12 · Clustered TreeGen foliage on FX11

Vulkan Deferred uses Graphics → Graphics → Meshlets and Graphics → Quality → LOD error (px). The default budget is 1.5 render pixels. Lower values retain more detail. The budget also affects terrain. Use --no-meshlets to compare the original draws. Keep multi-draw indirect enabled where supported.

The TGE1 loader builds per-species clusters from ordered material ranges. The GPU first selects an authored level per instance, then tests its clusters against the frustum and available Hi-Z. Fine and coarse alternatives share wind-expanded bounds and a projected error test. Folded leaf cards reuse the corners. On the last mesh tier, compatible leaves within a 24³ grid cell can share an area-preserving textured quad. Error estimates use rest geometry. This uses triangle rasterization and the existing impostor atlas. No voxel rasterizer, virtual geometry pages or branch micro-instancing are required. Custom topology keeps its original triangles. The Meadow path accounts for plant fade, terrain height and submerged roots. Extra geometry and cached attributes trade memory for less work per frame. The original shadow, ray and collision geometry stays independent.

No project, scene or asset conversion is needed. The visibility module is embedded by the ak_visibility.comp entry in scripts/compile_veg8.py. Run tools/vegetationprobe/dlm on Oak.treegen and tools/veg8probe/dlm/skyprobe.dlm on Meadow.treegen. For cooked Alderwater run python projects/Alderwater/check_fx12.py GAME PLAYER --baseline FX11_PLAYER --frames 24 --out results. Omitting --baseline compares Meshlets off and on in the same binary. The fixed views use 1280 × 720 with virtual textures and FSR off. Oak keeps shadows. Compare visibleTriangles, vkPeak and medianGpuMs separately.

## FX11 · Vegetation stability and ray reflections

The Vulkan path filters meadow coverage at the raster footprint, damps undersampled ground and leaf detail, and preserves ambient and local lighting on Forward+ grass. Film tonemapping limits high-contrast vegetation spikes before sharpening. Contact shadows, AKARI, RTGI and reflections use consistent sample offsets with FSR. Water uses its own surface depth for temporal reconstruction. The direct editor view softens sparse selection edges and allows up to four refinement frames at rest.

Graphics → Ray Tracing → RT reflections now traces from the displaced normal of the analytic water interface even with SSR off. Screen-space results fill missing ray coverage. Solid and blended receivers share the reflection query and use angle-dependent Fresnel. Rough receivers at or above 0.68 skip mirror rays. The RT scene still omits camera-facing meadow cards, particles and BLEND geometry as hit targets.

Run python tools/reflectionprobe/check.py path/to/ak_player.exe on a Vulkan ray-query device. It checks offscreen and visible hits, range, masked cutouts, material response and SSR composition. Regenerate the embedded shaders with scripts/compile_editor.py, scripts/compile_film.py and scripts/compile_fx9.py in that order. Keep the FX10 AMD runtime. Scene, project and public API formats are unchanged.

## FX10 · AMD FSR on FX9

Post FX → AMD FSR (view.fsr) selects Off, Native AA, Quality, Balanced, Performance or Ultra Performance. Use post fsr 0 through 5 and post sharpen 0.2 for RCAS. The Editor and Game graphics profiles can override scene settings. graphics.fsr accepts 0 for inherit, 1 for off, 2 for the legacy enable override and 3 through 7 for explicit modes. graphics.taa remains a read alias. Old scenes keep post slot 13, where 0 is off and weights in (0, 0.97] select Native AA. Save a copy before using new scaling modes with an older executable.

The Vulkan HDR 3D path runs FidelityFX Super Resolution 3.1.4 between scene-space lighting/reflections and display-space lens effects. Inputs include linear HDR, depth, camera and rigid motion in render pixels, subpixel jitter and a reactive mask for vegetation and water. Wind deformation uses the mask. CPU preview cannot run this GPU pass. A missing runtime or unsupported device uses native resolution without projection jitter. Frame generation is outside this integration.

Win64 builds use the unmodified AMD Vulkan runtime and headers from https://github.com/GPUOpen-LibrariesAndSDKs/FidelityFX-SDK/tree/v1.1.4 (c6efa6bf7f2027b3ec94f28578bb5965eabb9e55). Keep amd_fidelityfx_vk.dll and AMD-FidelityFX-LICENSE.txt next to each executable. Install the x64 Visual C++ runtime. Run python scripts/compile_film.py then python scripts/compile_fx9.py to rebuild the embedded passes. tools/fsrprobe/dlm checks the panel and compatibility. tools/akariprobe/dlm exercises five modes, history reset and depth conventions. Validation of a Linux build of the AMD sources reports a storage format warning for rw_luma_history. The signed Windows runtime has not been modified to suppress it.

## FX9 · Post FX and vegetation lighting on VEG8

Post FX labels open the matching controls. On/Off still toggles the effect. Drag the track below a parameter name to preview, then release to commit one undo step. Indirect uses AKARI and Light, Voxel GI uses World, TAA uses Lens. Enabling Voxel GI raises a zero Indirect gain to one. Water now follows SSR intensity, distance and quality. A zero SSR gain also removes the old independent screen-space lake reflection. Sky and waves remain. No changes to the scene or TreeGen formats.

The editor reuses post descriptors and prewarms eligible targets. Interactive voxel updates can run on a worker using a bounded snapshot. The volume biases its coverage forward and uses sparse index tiles for large grids. Vegetation filters use the VEG8 surface classes. Terrain-displaced Meadow cards receive shadows but their flat source meshes are excluded from ray and voxel occluders. RT leaf geometry does not follow every wind deformation.

Run python scripts/compile_fx9.py to update the 28 affected SPIR-V variants together. Focused native programs in tools/fx9probe/dlm cover the editor panel, mixed history and Vulkan switching (postswitch with an argument), CPU edit timing (switchbench with a scene path) and ray geometry (rayprobe with Meadow and oak TreeGen paths). The AKARI, film, RT and RTGI probes and the Alderwater scene edit/reopen checks ran with software Vulkan on Linux. The cross-built Win64 editor and player passed PE validation. Native Windows GPU timings remain unmeasured.

## VEG8 · SIM3 and Alderwater

TreeGen TGE1 import recognizes leaf, leaves, needle, grass, bark and wood material sections. Data from akProject.transmission and the optional underside tint feed Vulkan Deferred. A 32³ transient leaf-area grid and five directional sweeps over the finest mesh produce a shared six-bit sky term for all authored LODs. Tagged vertices use RGB8 plus six exposure bits and two section bits, keeping the same two-word tint/wind payload. Unrecognized sections and ground-cover tiles retain RGB10. Rebuild the matching impostor, object ID, shadow, G-buffer, resolve and TAA modules together with python scripts/compile_veg8.py. The tag in the floating-point coverage channel identifies thin surfaces, bark and impostors for temporal filtering. The thickness term is a roughness and cavity estimate. There is no measured thickness map.

Sky → TreeGen and the four environment commands transmission, canopy_ao, bounce and bark_lift set scene multipliers in [0, 2]. The view command is view.foliage. Non-default settings add the optional leaflight record after environment and select AKSCENE 43. The command environment treegen reset restores the neutral values and lets the writer select the earliest compatible version. The binary TGE1 format is unchanged. Interactive checks live in tools/veg8probe/dlm.

Alderwater's original three scenes remain at version 36. The optional Field scene opens directly with explicit assets so installation need not replace the project manifest. The --walk player keeps the existing crouch and character controller. Only the special akMeadow patches use the demo grass path and the first Grassland height grid. Sand weights above the old dry tint range change patch colour and suppress wildflowers. Ground-cover Y scale controls height. CPU preview is intended for placement. Use Vulkan Deferred with --no-vt for the demo. The editor and Field checks run on disposable copies via projects/Alderwater/check_editor.py and check_veg8.py.

## SIM3 · Spatial queries and visibility

Play and Player share a stackless BVH for rays, sweeps, overlaps, character probes and CCD. The owner checks poses and shapes at query phase boundaries and refits changed leaves, including in-phase movement and fracture geometry. Candidates retain collider order for ties and overlap cursors. Small sets, dense overlap iteration and unscoped calls keep the linear path. ABI v2 scripts request indexing through a read hint. Workers never mutate the tree.

Only agents with a visibility guard allocate a memo. Range and FOV are checked on each evaluation. Exact eye, travel, observer and target generations, a separate tree of blocking navigation volumes, and changed subtrees in both indexes validate reuse. The previous blocker is checked even if it left the segment. SIM2 workers return private results for ordered publication. Trees and memos are runtime-only and start cold after load. AKSCENE, AKSAVE01 and script ABI versions are unchanged.

CPU HUD, profile JSON and `--stream-stats` expose query and sight node counts, builds, refits, checks, cache hits, invalidations, physical rays, candidate counts, volume tests and linear scans. Counters include queries after the range and FOV gates.

## SIM2 · Parallel AI batches

Play and Player use the existing frame worker pool. Automatic sizing uses four lanes once the pool is active. Player accepts `--workers 0` for serial execution or `--workers 1` through `--workers 16`. AI keeps a single lane and small batches inline. No scene, save or script changes are required.

WORLD2 and SIM1 select eligible agents first. Workers evaluate behavior trees, visibility and route samples in balanced waves of up to 1024 agents. Each range owns packed task state and a private signal list. The owner applies results in agent order, resumes suspended leaves and controls path admission, HPA* and flow caches, evictions and script delivery. A second pass computes avoidance, grounding, sweeps and turning. Transform and controller writes remain ordered, as do sweeps that can depend on an earlier collider rotation.

Decision and motion dispatch calibrate independently. Each eligible stage starts with three warm-up passes and compares five samples per mode, including publication. The median time per agent selects the mode with a 6.25% dead band. Recheck after 240 eligible passes or reset on a new lane count or a twofold workload change. Timing affects dispatch and worker counters only. It never changes SIM1 budgets, game clocks, admissions or gameplay order.

CPU HUD shows active agents, lanes, ranges and ordered work. In `--stream-stats` and profile JSON, `aiDecisions`, `aiFollows` and `aiMotion` count worker results for decisions, intervening route samples and motion. `aiOrdered` counts agents requiring a path query, cache preparation or deferral. `aiMessages` counts queued messages. The `aiTotal*` counters accumulate across ticks. Compare serial and parallel state with `tools/aiprobe/test_ai.py`.

## SIM1 · Simulation LOD and tick budgets

Nav → Sim LOD offers Off, AI and AI + scripts. Use `sim.lod ai 32 96 256 4 2 6 20 256 16 12` to set the three horizontal distances and exit margin in metres, three update periods in ticks, work units, path admissions and maximum extra delay. Near actors are eligible every tick. Defaults restores the old scene encoding. Only custom policies require AKSCENE 42. The optional AKSAVE01 section SLD1 persists deadlines, active time and outstanding path waits.

WORLD2 dormancy applies first. Simulation anchors take precedence over controlled actors, the primary scene camera and finally the world origin. Pinned actors and expired deadlines may exceed the budgets. Each eight BT nodes cost one unit rounded up, each script instance costs two. Script update pairs share accumulated active time in All mode. Timers, messages, physics and following validated routes retain their fixed clock. Work units are deterministic estimates independent of CPU speed. Check work, overspend, path waits and tier counts in Play, CPU HUD, `--stream-stats` and profile JSON.

## WORLD4 · HPA* and shared flow fields

Nav → Auto route uses the portal hierarchy on tiled maps. When four or more enabled, awake agents share a MoveTo target it uses a flow field. Untiled Auto retains polygon A*. Use `nav.routing auto|astar|hpa|flow [2..256]` or the Nav controls and Flow group threshold. HPA* enables automatic tiling and conflicts with explicit Single. Flow Fields also works in Single. Overlay shows stitched entrances or the selected goal's vector field. Only non-default settings write AKSCENE 41 with `navrouting mode threshold`. The mode IDs follow the command order starting at zero. Existing saves carry task state, while graph references are rebuilt.

HPA* retains seam entrances on each layer, computes directed shortest paths within a tile on demand and refines the abstract route into portals for the funnel. Its cache holds up to 4096 local trees and 12 MiB of predecessor cells. Flow Fields integrates costs backwards from the destination polygon, shares that solution across precise endpoints and samples directions through successive openings. The LRU holds up to 16 fields under a 64 MiB payload budget. Changed graph epochs retire fields, while unchanged local tile versions retain HPA* trees.

When the initial corridor is disconnected, a bounded search requests missing tiles between exposed reachable boundaries, up to half the tile capacity. Agents move only on confirmed connections. Very wide detours may need a higher tile cap. Destination tolerance and local avoidance still apply to every agent. The player’s `--stream-stats` and profile JSON expose search work, field reuse, evictions, steering samples, fallbacks and detour requests.

## WORLD3 · Streaming NavMesh

Nav → Auto tiles follows WORLD2 regions. Streaming forces tiles and Single keeps the whole-mesh baker. Use Grid and Focus to inspect cached coverage and portals. The command `nav.tiles on 32 2 96 4` sets tile width in cells (16, 32, 64), neighbourhood rings (0–8), cache slots (9–256) and builds per tick (1–16). `nav.tiles auto 32 2 96 4` restores defaults. Only custom settings require AKSCENE 40. Older profiles and AKSAVE01 stay readable.

Active agents, route corridors and region centres request geometry from a spatial index. Jobs bake overlapping borders and publish a stitched polygon graph in request order. Changed bounds retire affected tiles and route versions. Cold tiles age out after 120 ticks with periodic sweeps, or sooner under slot or estimated memory pressure. A waiting task retains its destination. Long moves use successive local goals, so a detour beyond loaded coverage can require more rings or slots. Player `--stream-stats` and profile JSON expose queue depth, clipping, reuse, seams, worker builds, waits, replans and estimated bytes.

## WORLD2 · Independent streaming and simulation regions

Select an object with a transform and use Add Component → World Region. Streaming adds an asset window to the camera. Simulation gates actors by horizontal distance. Stream + Sim combines both. Always tick keeps the selected actor running outside every circle. Up to 32 enabled sources follow world transforms. The command `region both 1 2 4 512 64 128` sets active, preload and retain radii in 1024 m cells, simulation radius and exit margin in metres, then priority (0–255). Streamed terrain uses the active radius in native terrain tiles.

Overlapping windows share residency and activation budgets. The primary camera keeps its terrain ring. Extra visual tiles and remote controller collision patches have separate memory limits, up to 64 each. Player --stream-stats reports demand, clipping, controller overflow and actor transitions. Profile JSON includes per-tick region tests.

Only scenes with a region component require AKSCENE 39. Without simulation sources, simulation stays global. Optional RGN1 save data preserves per-source hysteresis. Worldprobe, forestprobe, aiprobe and workspaceprobe --regions exercise budgets, terrain, dormancy, saves and editor history.

## Sky volumetrics and landscape palettes

Sky → Volumetric Lighting exposes Lighting, Medium, God Rays and Reset. The Vulkan volume pass consumes scattering, light gains, anisotropy, shadow strength, tint, distance, fade, cloud shadow and slice count. Zero slices selects automatic quality. Graphics overrides and zero density are indicated in the panel.

Sky → Volumetric → Medium shows the world height where fog density reaches 50%. Fog base uses world Y in metres. Density is constant below the base and decreases exponentially above it. Height falloff is in inverse metres. The step on both Sky panels is 0.001. At zero falloff the fog is uniform and the base has no effect. Air and Graphics → Environment must allow fog. Turning off God Rays leaves height fog available.

The meadow sky and its terrain share height fog with the rest of the scene. The CPU and Vulkan paths integrate near-horizontal rays without subtracting nearly equal values. The scene format and defaults are unchanged. Use groundprobe for editor controls and tools/workspaceprobe/dlm/fogheightprobe.dlm for Vulkan. The Win64 builds require a separate desktop check on the target GPU.

Landscape → Plants holds 20 Trees and 20 Grass slots per terrain. Use + with a Project mesh, File, or drag onto a slot. Brush, Shift erase and Scatter use the selected model. Painting reuses resident geometry, native LODs, materials and impostors. Replacing a slot leaves painted objects and applied biome links intact. Use + Forests or select a palette in Trees or Cover to add or replace a model, then Apply.

AKSCENE 38 stores only non-default volumetric profiles, occupied palette slots and explicit custom plant types. Existing scenes retain their previous version until a new feature needs it. Groundprobe, shadowprobe, workspaceprobe --palette and forestprobe exercise editing, persistence and rendering.

## WORLD1B · Terrain patches and streaming

Terrain grids retain full-resolution heights and edge samples. CPU, forward Vulkan and deferred Vulkan select up to six levels per patch using projected geometric error. The deferred path emits one indexed indirect command per patch. Sun pages use light-space patch bounds and clip full resolution blocks separately. Player --stream-stats and captured profiles report terrainLod0 through terrainLod5, terrainCulled and terrainTriangles. --lod-error-px 0 selects full camera detail.

Moving terrain windows prepare incoming meshes and material mip chains on a worker. Stream counters baked and adopted track prepared and accepted tiles. Editing, physics, native impostors and scene serialization keep their original inputs. Worldprobe, workspaceprobe, gpuprobe, groundprobe and forestprobe cover topology, mixed levels, selection, material maps and streamed revisits.

## WORLD1A · Texture residency and large scenes

Editor and Player share external glTF images by source and import semantics. Within a Vulkan swapchain both frame slots reference the same immutable direct images. A retired slot refreshes changed images and material bindings, preserving compatible virtual atlases and invalidating edited pages. VT selects the threshold before allocating the pools, using the device requirements, page tables and pinned mip tails. Explicit --no-vt remains available.

Profiler and Player --stream-stats expose textureCreated, textureReused, textureSharedBytes and textureDescriptorWrites for the last binding. Editor reports Vulkan fallback operation and code in the toolbar and Console. Scene formats and native tree impostors are unchanged. Vtprobe --surface exercises pressure, dual-slot reuse, hot reload and mode changes. Gpuprobe covers external image reuse and distinct import modes.

## VEG7 · Forest visibility, streaming and ray tracing

Dense foliage shares GPU visibility masks across material draws. Moving groups reduce bounds in sets of eight on the GPU. Terrain windows prefetch the approaching strip and build incoming tiles on workers. Player --stream-stats reports samples, prefetch hits, reused tiles and pending work. --no-meshlets keeps the direct path available.

RT shares TreeGen geometry across sections with per-triangle materials and updates changed procedural blocks in place. Dense native ground cover shares topology and rounds only the RT wind input to 1/128. Scene versions, saved damage and native impostor bindings are unchanged. Forestprobe checks streamed revisits and RT packing. Gpuprobe checks visibility and partial updates against full builds.

## VEG6 · Interactive forests

Landscape / Forests / Motion → Enable on terrain → Apply. The terrain shares one response across its biomes. Sky wind drives local gusts during Play. Reach and recovery control contact with moving physics shapes. Cut sets the fracture energy in kJ for a 14 cm radius trunk, zero keeps trees intact. Impact sets the fraction of body energy transferred. Player --stream-stats reports the grid, active bends, contacts and fallen trees.

Optional nodes 132–136 keep existing scene versions and native mesh, LOD and impostor bindings. Damage uses terrain-local keys and an optional save-game tail. Forestprobe checks the controls, swept contact, recovery, timber impacts, save restoration and streamed return.

## VEG5 · Forest ground cover

Landscape / Forests / Cover adds fern, grass, shrub, rock, reed and bloom layers to a biome. Auto mix inserts only missing families in one undo step. Drag a static mesh from Project onto Cover to replace the selected model. Apply, then save the scene. Per ha is the requested density before filtering. Shade and Wet range from −1 (open or dry) to +1 (shaded or wet). Gap is the trunk clearance in metres. Patch at zero disables patch noise.

Optional graph nodes 128–131 store the layer, size, canopy response and moisture mask. Scene and graph versions are unchanged. Existing graphs keep their original tree sequence and streaming footprint. Cover shares the 8192-site tile budget, runs after the trees and uses a 90×90 maximum candidate grid. Canopy influence uses scaled crown estimates from the biome trees. Streaming samples 5×5 tiles for a 3×3 visible area. Finite terrains each use their own forest. The six built-in meshes have three LODs, mipmapped colour and normal maps. Native tree impostors are unchanged.

[Forest probe](tools/forestprobe/dlm/forestprobe.dlm) with an Oak.treegen path checks layer editing, shared references, clearings, cross-tile shade and trunk clearance, mesh LODs, save/load, preview parity and return after a teleport. Add --capture to write the six panels and two Vulkan renders.

## VEG4 · Mixed forests on terrain

Select a terrain and open Landscape / Forests. Add a biome, set water-relative height, slope, procedural moisture and soil channel (0 means any). Species accepts Project drops and native tree recipes. Weights are relative, zero mutes one species. Pattern controls the shared seed, minimum spacing, local clustering and scale. Add clearings on the preview or pick in Scene. Apply commits the graph and owned mesh sources together. Save the scene to persist them.

Nodes 119–127 extend the existing graph. Habitat and exclusion masks connect to the second ports of Moisture and Tree clusters. A Water band without a height input samples the authored terrain. Plant detail 3 is a non-rendered source owned by a terrain. Legacy plant kinds 1 and 2 retain their roles. Graph mesh references follow entity IDs through scene load, clone and prefab operations. Apply new Project references before exporting a graph. Standalone graph references use scene-local handles.

The shared grid uses terrain-local metres and a deterministic neighbour test across signed tiles. Trees per hectare is a target before environmental filtering, limited by spacing, 90×90 candidates and the existing 8192-site tile budget. The preview shows the authoring tile. Finite terrains retain their own render and collision meshes. Streaming uses the existing 3×3 ring and native tree LODs, impostors and colliders.

[Forest probe](tools/forestprobe/dlm/forestprobe.dlm) takes an Oak.treegen path. Pass --capture as a second argument to save the four panels.

## VEG1–3 · TreeGen Studio and native terrain trees

Win64 builds can stage the offline [TreeGen Studio 2.28.0](https://github.com/SamG-Coder/ProcThreeTree/releases/tag/v2.28.0) with `scripts/build_win64.py --vegetation`. [The packager](scripts/build_vegetation.py) pins the editor, optional oak samples and WebView2 SDK by digest and includes their notices. For a cached build of the editor extension alone use `python scripts/build_vegetation.py --offline --cache PATH --output build/Win64 --samples`. Keep Vegetation beside ak_editor.exe. Only the TreeGen editor window needs the WebView2 Runtime. Its installed host accepts bounded TGE1 packets. The engine owns validation, the save dialog and the project asset index.

Select a .treegen asset in Project to reopen it, or open TreeGen with no tree selected to start a new one. Save to AK writes one TGE1 file inside Assets with an optional akProject field for editable Studio state. Existing exports reopen from their recipe. Use the model in Scene or Landscape / Tiles / Add mesh + scatter, then Mesh ref into Scatter in the forest graph. Player, scene loading and AKPAK use [the native reader](engine/dlm/ak/treegen.dlm). Limits are 256 MiB per file, 16 MiB per header, eight mesh levels and 4,194,304 vertices. Terrain instances share trunk and branch capsule definitions for character contacts.

The Vulkan path keeps authored levels, vertex tint, wind and material maps. A per-content 9×9 octahedral atlas uses native GPU baking, BC3/BC5 and the .akcache/oct cache. Mesh LODs remain available if the atlas cannot be used. The existing pine path and scene versions are unchanged.

[vegetationprobe](tools/vegetationprobe/dlm/vegetationprobe.dlm) takes an oak .treegen file and checks truncation, mesh ranges, two collections, coverage of 81 views, deferred rendering, terrain recipe serialization, streaming, capsule sharing, a terrain frame and compact tab layout. The index width is selected across the base mesh and all included LODs. The probe checks 65,535 and 65,536 on both initial upload and cache reuse. Local checks used both upstream oaks, a new plant and a five-level Studio edit on Vulkan llvmpipe. The offline Studio save/reopen check used Chromium with simulated WebView messages. The editor exported a scene with two trees and builtin:pine to AKPAK. Player streamed both assets and drew five instances. Seven invalid TGE1 inputs were rejected. Win64 binaries passed the cross-build and UCRT import checks. Windows WebView2 interaction and hardware GPU timings require a desktop run.

## R03 · SOUNDER

[The project](projects/Sounder) uses two scenes, one linked mine prefab, animated sprites, HUD, audio and a trusted DLM module. Play and Player share logical input in AKREPLAY 1. Each record holds a positive tick count followed by idle or lowercase action names joined with +. Spaces in action names become hyphens. Edges occur on transitions. Player accepts --replay with an optional --ticks prefix. The corresponding editor command is play.replay. The trajectory check includes scene index, flow mode, transforms, component masks and lifetime states.

After a successful slot write, multi-level games maintain a versioned AKRESUME index under Saves. It points into the registered level list. --resume-slot validates the current scene bytes and fixed delta before loading. --load-slot and existing .aksave files retain their level-local meaning. Old slots without an index still open with --level and --load-slot.

[Release test](tools/publishprobe/r03.py) runs the actual toolbar, keyboard and project panel handlers without an OS picker. It compares both manifests, all five files, Play, source Player and a relocated build. The separate Windows job consumes the ZIP without an SDK. Hardware Vulkan and interactive desktop acceptance remain separate.

Windows checkout originally added 75 CR bytes to Furnace.akscene. Sounder pins LF for text assets. The fresh Windows job compares the shipped and rebuilt game packages and resumes each build's final checkpoint in the other executable. R04 covers stable asset IDs and migration.

[Windows R02 on 901fbf2](https://github.com/AntonKryzhan/AKENGINE/actions/runs/51960569940) passed after the software Vulkan fix.

## R02 · Required DLM checks

[Windows on 191ccb6](https://github.com/AntonKryzhan/AKENGINE/actions/runs/51957351250) passed two clean builds, the standalone, 7 negative tests, 4 quick cases, 19/20 full and all five VS 2022 probes. TEXGEN export failed in the graph worker. CI now checks the system Vulkan loader and CPU driver before compiling, registers the driver for the lifetime of the hosted job, installs Pillow for embedded image imports and captures worker logs. A separate Linux run on llvmpipe passed all 14 software Vulkan cases with warm caches. The shadow test checks every resident frame for two vec4 bounds plus one word per probe at budgets 17, 64 and 256.

The [QA commands](README.md#проверки-r02) build the Workspace and Play probes alongside both hosts, Scriptprobe and the test DLL. The runner records the revision, commands, input hashes, timings, frames, logs and counts. Check-Win64.cmd exercises the DLL and asset project switch without an SDK. The legacy PowerShell gate resolves the selected preset and fails if a required probe is absent. Linked prefab tests now cover AKSCENE 37 plus unpacked UI 23 and media 24. No changes to the runtime API or asset formats.

Linux passed 14 SDK checks, 7 gate tests, 4 quick and 20 full groups. The hardware profile returned 2 on llvmpipe. Full includes TEXGEN export through software Vulkan. MapMagic needs external Unity graphs. [Windows CI on de144f7](https://github.com/AntonKryzhan/AKENGINE/actions/runs/51955163152) passed the SDK suite, both clean builds with identical hashes including the offline Cyrillic path, and Check-Win64.cmd. Editor and Player matched after 60 ticks with 33 deliveries and 120 traces. The negative test then compared a short TEMP spelling with a long one. It now checks the actual file at argument 1. Independent suites run after a test failure when their prerequisites passed. A failed gate still fails the job. The GPU profile test checks separate reflection, TAA, exposure, lens and DOF counters. Software Vulkan VFX and profiling passed with a warm shader cache after cold timeouts. Desktop and physical GPU acceptance are open. R03 follows with the two-level Publish acceptance project.

## R01 · Reproducible DLM builds

The shared SDK checker resolves actual entry point imports for CMake, Win64 and script builds. The lock records the DLM revision, library digest and script ABI layouts. The optional Win64 bundle stages both hosts, a script probe and a versioned module before replacing any working outputs. The original CLI options, scene files and AKDLM 1 format are unchanged.

Changes cover AKNativeDLM, the Editor, Player and asset compiler CMake dependencies, SDK metadata, codec pins, both builders, SDK and script integration tests, the Windows workflow and roadmap links. Linux checks passed for the asset compiler, five C++ command and scene probes, twelve SDK tests, the DLM script suite with one prebuilt module in both hosts, and the Publish suite including a Win64 cross-export. The VS 2022 generator is unavailable on Linux, so windows-vs-debug could not configure or build. Native Windows acceptance requires the Windows run and its reports. R02 follows with mandatory test profiles.

Two Linux-hosted Win64 cross-builds in separate directories (one with Cyrillic characters) produced matching PE, DLL, manifest and data hashes. The first Windows job failed in MSVC linking DLM with LNK2019 for ldexpf. The workflow now builds the pinned compiler with the GNU target and UCRT64 linker used by DLM's own Windows launcher.

## Roadmap · 26 December 2026

[Next patch R01](tasks/NEXT_PATCH.md) starts with a reproducible Windows x64 build of the DLM editor, player and script module. [R02 and R03](ENGINE_ROADMAP.md#r02) cover mandatory tests and the first game through Publish. Viewport work continues alongside these milestones under [R08](ENGINE_ROADMAP.md#r08) and [R14](ENGINE_ROADMAP.md#r14).

The README links to the updated ENGINE_ROADMAP.md, tasks/NEXT_PATCH.md, tasks/ACCEPTANCE.md and docs/roadmap/EDITOR_8.md. This entry records a planning change only. Engine code, downloads, public APIs and serialized formats are unchanged.

Checked the 25 milestones and their dependencies, 12 acceptance cases, 48 audit entries and pinned AKENGINE source locations against EDITOR 8. Reproduced the incomplete SDK failure before compilation. The static import walk reached 243 engine modules from Editor and 179 from Player, including 17 editor modules in the Player graph.

Linux checks passed for the existing Win64 downloads with `build_win64.py --verify-only` and for the three existing CMake/Ninja probes `ak_commandprobe`, `ak_editorcommandstateprobe` and `ak_editormenutoolbarprobe`. The Windows preset `cmake --preset windows-vs-debug` failed because Visual Studio 17 2022 is unavailable on Linux. The command `cmake --build --preset windows-vs-debug` consequently had no configured build/windows-vs-debug directory. Windows desktop and hardware acceptance remain open.

## EDITOR 8 · Project asset browser

Search by path or full GUID. Use Check all to compare each source and its .akimport settings with the last build index, or Build/game.akpak when available. Info shows the cook target, diagnostics and copy/retry actions. Packed means that the recorded source hashes match. It does not certify the package payload or transitive dependencies.

Project decodes visible files up to 8 MiB in the background. Selection and explicit checks allow 64 MiB per source. The editor keeps up to 192 thumbnails. Scene and prefab previews read the saved document without activating scripts. XYZ and PTS show a sample of up to 32,768 points. Other cloud formats use an icon. Indexed means the reader has no preview for that format.

Changes cover editor.dlm, assets.dlm and editor modules asset_cards, asset_jobs, browser, chrome, commands, interaction, shelf, shell, startup, studio, viewport, workbench and workspace. The DLM workspace probe and its Python runner cover the new workflow. Use `assets.check [file.akpak]`, `assets.state Issues`, `assets.sort Status`, `assets.type Cloud` and `assets.info path` with --edit. Existing scene, asset GUID and package formats are unchanged.

Linux checks cover the workspace suite with BC textures, --asset-cards, studio, gizmos, terrain and TEXGEN on Vulkan with Mesa lavapipe, and nine CMake/Ninja probes. The Visual Studio 17 2022 generator and Windows desktop were unavailable. Cross-build verification used MinGW-w64 UCRT and a PE import check.

The v11.0 viewport work covers Vulkan resizing, DPI, focus and in-flight frames. See the [current priorities](ENGINE_ROADMAP.md).

## EDITOR 1–7 · Studio

Scene input coalesces motion and skips hidden picking. Copy, paste and undo can reuse resident assets. Add Component manages Sprite, Animation and Rect Transform for compatible objects. Removing World cell or Bounds hides the inspector view and preserves spatial data. Project builds, publishing and scene selection use native Windows dialogs.

Use Create prefab variant on a linked root. Apply, return from prefab mode, reopen or rescan to merge changes. Sync linked prefabs also refreshes on demand. Alt-click an editable property to restore it. Keep the project's .akrefs baselines with its sources. AKSCENE 37 stores the prefab revision or extended module flags when needed. Old files load without conversion on disk.

Open a texture in Project and reimport it to save .akimport settings. Normal mips, size, filtering and BC1/3/4/5/6H/7 also apply to streamed resources. AKPAK carries the settings. Unsupported BC or very small textures use uncompressed pixels. Geo / time uses solar and lunar series with observer parallax.

Run the workspace test with the probe executable. Use AK_TEST_TEXTURE_BC=1 on Vulkan with BC support. The additional --studio-next-vulkan check covers display and HDR scopes. Verify Windows interaction and frame times on the target GPU before making performance claims.

## Editor · Scene tools, prefab editing and color correction

Move has XY, XZ and YZ handles. Edit the metre field beside Snap or drag it horizontally. Geo / time uses the same gesture. Health and Weapon are Inspector components. Use Systems → Module to explicitly select a trusted script file.

Drag a hierarchy root to Project, or drag an existing prefab to empty space to copy it. Dropping on another prefab requests confirmation. Double-click a prefab to edit its hierarchy. Scene saves and returns to the original document. Discard drops pending prefab edits. Revert reloads a linked instance.

Grade opens three wheels, four scopes and LUT mix. Vulkan scopes use the display frame or scene HDR from −10 to +6 EV. Software mode samples a 256×144 preview. Click ACES to cycle ACEScg, ACEScct and AP0. Right-click a control to reset it. Apply bakes a 33³ LUT for Player. Saving the scene preserves editable settings in a matching .akgrade file.

## Editor · Scene gizmos and wheel navigation

Open Gizmos next to 2D or use View → Gizmos. Select a particle icon to see its spawn volume and initial velocity spread, even between bursts. Mesh centers and sprite icons start hidden. Layout → Save layout stores these choices in the existing editor layout. Scene and player formats are unchanged.

In perspective view the wheel follows the cursor through the orbit pivot. Minimum travel per step is 0.25 m, 0.025 m with Ctrl or 1 m with Shift. Orthographic zoom stays anchored to the cursor. Run the workspace probe with `--gizmos` or `--gizmos-vulkan`.

## Editor · Components and geographic sky

Use GameObject → Null Object for a transform, Add Component for optional object systems, and Systems for scene tools. The inspector can disable runtime modules without discarding authored values. Bounds and World cell expose the spatial data owned by the engine. Scene rotation and scale support axis dragging. Console → Copy includes the current selection and diagnostic history.

Sky → Geo / time uses local civil time, UTC offset in minutes and a north rotation. Geographic sky and module masks opt into AKSCENE 36. Graphics → Quality → BC3 color textures applies to ordinary Vulkan color textures on supported devices. Data maps and virtual pages retain their formats. Flight contacts have a shared per-step limit of 64 pair impacts and 262144 candidate pairs. Run the workspace probe with `--studio-modules` and `--weapons` and the texture probe with `--vulkan`.

## GAME5 + GAME6 · Impact and separation

Projectile blasts use one closest surface per eligible body, including cut geometry. A single visibility ray applies the strongest intervening cover. `AkArsenal.capture_shots` also exposes this tick's `pulses`. Scripted radial damage keeps its existing behavior. Matrix samples a horizontal +Z launch at 60 Hz. Range and wear are temporary editor values.

`--stream-stats` reports `flightBuilds`, `flightRefits`, `flightReuse`, `blastTargets`, `blastCover`, `cutMeshes`, `splitParts`, `detachedCells`, `chipWake` and `chipKicks`. Face-connected voxel runs retain the largest component per cut primitive. Up to 32 smaller components generate approximate debris per split, subject to the shared budget. Secondary impulses test up to 32 nearby fragments per blast. These are gameplay approximations. Scene, save and script formats are unchanged. Run the workspace probe with `--weapons` to check cache equivalence, cover, split volumes, impulses and editor inputs.

## Faultline · Villa 07

`projects/Faultline/Play.cmd` runs the native DLM game at a fixed 60 Hz. The scene uses AKSCENE 35. Keep the identifiers in section names when editing. `S` precedes a three-digit ID, four three-digit support IDs (000 for empty) and the minimum surviving support count. Each support must precede its dependent by ID. `D` plus a three-digit ID attaches fittings to a section. The project approximates support failure and uses the physics solver for released bodies. This is a gameplay model.

`AkArsenal.capture_shots` opts native game loops into shot events without a script subscriber and defaults to false. Build from the repo root with `python projects/Faultline/src/build.py --lib <DLM-SDK>/lib` using MinGW UCRT. Run `Faultline.exe --test` from the project directory to check input, firing, reload, movement, reset and collapse. For a Vulkan capture use `Faultline.exe 2 50 impact.bmp`.

## GAME6 · Local fracture, thermal response and spin

`view.fracture`, `barrier.break 1`, `view.spin`, `weapon.spin 1`. Opt-in AKSCENE 35 stores per-collider profiles and projectile rotor controls. Save games preserve occupancy, sparse heat, angular momentum, debris and pending strikes. DLM scripts use `ak_world_fracture` and `ak_fracture_hit` with a world query hit. An authored static primitive needs a single centered solid collider. The visible mesh is smoothed and the solver uses merged cells. Chips use one-way sweeps, sleep and billboards. The shared limits are 128 impacted primitives, 32 strikes per tick, 4096 pending strikes, 96 active collision chips and 1536 chips overall. Check `pendingCuts`, `cutOverflow` and `visualFallback` in `--stream-stats`.

Temperature uses local specific enthalpy and nearest-neighbor conduction. Element heat capacity ratios use NIST Chemistry WebBook Shomate fits for [Al](https://webbook.nist.gov/cgi/cbook.cgi?ID=C7429905&Mask=2), [Cu](https://webbook.nist.gov/cgi/cbook.cgi?ID=C7440508&Mask=2), [W](https://webbook.nist.gov/cgi/cbook.cgi?ID=C7440337&Mask=2) and [Fe](https://webbook.nist.gov/cgi/cbook.cgi?ID=C7439896&Mask=2) within the clamped ranges in `armory.dlm`. Iron approximates ferrous profiles and copper approximates the projectile. No measured fracture series is bundled.

## GAME5 · Weapons and impact materials

`view.weapon`, `view.flight`, `view.barrier` and `view.matrix` open the editor tabs. Use `weapon.add auto|ray|scatter` on an emitter and `barrier.set Steel` on a target collider. Only scenes with weapons or impact profiles use AKSCENE 34. Each barrier follows its collider. Material presets replace the contact coefficients and store an editable snapshot. Clearing a barrier restores solid stops and keeps the contact settings. Depth 0 uses the box, sphere or capsule chord. The model spends a gameplay energy budget per crossing, tracks wear per collider and supports up to eight penetrations and eight ricochets per projectile. Matrix uses fresh profiles at muzzle speed. The profiles are estimates for game balancing.

Call `ak_fire`, `ak_trigger`, `ak_reload`, `ak_supply_ammo`, `ak_world_weapon` and `ak_world_barrier` from DLM. A zero aim uses local +Z. Other vectors use world space. Event 15 goes to the weapon with codes 0–5 for fire, stop, penetration, ricochet, reload and empty. Impact events carry the target in peer, profile ID in channel and spent energy in value. Damage scales with the fraction of launch energy spent on that hit. Blast adds radial damage on stop. The optional AKSAVE01 extension stores magazines, commands, flights, counters and wear. Tracers are transient. Run `workspaceprobe --weapons`, the script and VFX suites, and Player `--stream-stats`.

## GAME4 · Health and destruction

Open `Scene → Health` or `view.health`. Use `health.add` with optional `armored` or `breakable`. Health requires AKSCENE 33 or later. The health record stores the owner ID, maximum HP, armor, four resistance percentages, regeneration per second, delay in seconds, impulse threshold, damage per N·s above threshold, response, pool ID, piece count and launch speed. Keep (0) leaves the object available to scripts. Hide (1) suspends it until revival. Destroy (2) retires it or returns a pooled instance. The latter two require a standalone object eligible for lifecycle control. Fragments use 1–64 instances of a separate dynamic pool. Only the strongest new impact per step counts, subject to the collider event mask.

`ak_world_health` reads live values. Use `ak_damage`, `ak_radial_damage`, `ak_heal`, `ak_repair_armor` and `ak_revive`. Damage kinds 0–3 are kinetic, heat, shock and blast. Resistance (−100 to 100 percent) applies before armor. Direct (4) bypasses both. Radial damage uses body origins and a layer mask. Events 13 (recipient) and 14 (source) carry the attacker in source and the recipient in peer. Codes 0–6 mean hit, armor broken, defeated, healed, repaired, revived and blocked. Damage from start or fixed runs after physics. Event and after hooks enqueue for the next step. The optional AKSAVE01 tail persists vitals and queued commands. Script ABI layouts are unchanged. Check with `workspaceprobe --health`, `tools/scriptprobe/test_scripts.py` and Player `--stream-stats`.

## GAME3 · Body actions and contacts

Open `Scene → Physics` or `view.physics`. Choose a zero-based collider with `physics.shape`. Set unsigned 32-bit masks with `physics.layer`, `physics.mask` and `physics.events`. The switches `physics.enabled`, `physics.trigger` and `physics.query_only` accept 0 or 1. Collision masks are bilateral. Each side controls its own notifications. Scene versions and script ABI layouts are unchanged.

Use `ak_world_body`, `ak_world_collider` and `ak_world_contact` in world-aware hooks. For colliders and contacts start with cursor 0 and pass `.next` while valid. Read contacts in event or after hooks for this step. Points are relative to the script owner. Normals point from the queried body to its peer. Kind 4 code 8 reports a swept impact with no retained touching pair. A retained pair gets the usual enter or stay with `.swept` set.

`ak_add_force` (N), `ak_accelerate` (m/s²), `ak_impulse` (N·s) and `ak_velocity_change` (m/s) take a context, target and world vector. Each uses two of eight output slots. `ak_radial_impulse` uses three slots and takes an owner-relative centre, radius, signed strength, linear falloff flag, layer mask and optional excluded handle. It acts once per eligible body origin, skipping zero distance. Start and fixed commands drain before physics. Event and after commands drain after physics. Use `workspaceprobe --contacts`, `tools/scriptprobe/test_scripts.py` and Player `--stream-stats` for verification.

## GAME2 · Object lifecycle and pools

`Scene → Pools` or `view.pools` configures standalone templates. `pool.set 32 0 2` reserves 32 slots on Play, starts empty and releases after two simulated seconds. Capacity is 1–1024 per pool, up to 4096 slots per scene. Only scenes with pools need AKSCENE 32. Temporary instances stay out of scene exports and Apply. Gameplay checkpoints retain generations, suspension and remaining time.

`ak_spawn(c, prototype, offset, token)` uses a world-axis offset in metres from the template. Commands commit at the end of the fixed step. Event kind 12 echoes the token in `code`, with a new handle in `peer` or zero on failure. Use `ak_world_active`, `ak_set_active`, `ak_release` and `ak_destroy`. Existing script ABI layouts are unchanged. Hierarchies, joints, character controllers, navigation, cameras, UI, audio, timeline, terrain, trails, decals and legacy gameplay drivers stay outside the pool. Run `workspaceprobe --pools` and `tools/scriptprobe/test_scripts.py` for coverage.

## GAME1 · Read-only world access and scene queries

An optional second hook parameter `world: &AkScriptWorld` selects the size-checked `ak_script_v2` entry for that module. One-argument handlers can coexist. Unchanged projects still build v1 and existing v1 images load unchanged. Keep the borrowed world on the calling thread within the hook. Read results describe the current scene before applying the caller’s pending output.

`ak_world_get`, `ak_world_find`, `ak_world_child`, `ak_world_match` and `ak_world_behaviour` return value copies. Use cursor 0 then `.next` while valid. Match requires all specified ECS bits and optionally an enabled behaviour. Positions and hit points are owner-relative in world axes. Cast travel includes length. Overlap returns one collider per cursor step, including separate shapes on the same body. Zero layers match nothing. The default excludes the caller and triggers. Scene → Queries and `view.queries` use the same calls. Preview state stays outside scene files.

Verification covers script reload and packages, `workspaceprobe --queries`, editor undo, UI rendering, and legacy GATEFALL playback on Linux. Win64 binaries are cross-compiled. Native Windows execution and the MSVC presets remain unverified.

## FPS12 · DLM motion, trail uploads and Play

Active native behaviours participate in mesh and light motion tracking. DDGI separates moving instances from the static surface signature. Vulkan keeps eligible meshes resident when trails appear, move or expire. Transparent rendering and picking bind transient strip data from the fenced staging buffer. The GPU probe covers script motion, trail lifetime, depth ordering and resident buffer reuse.

Windows Play offers an explicit module picker and confirmation when active behaviours need a manifest. Headless runs still require an explicit module. Existing scene, script and settings formats are unchanged. Linux headless playback and software Vulkan tests passed. The native Windows dialog and hardware frame times still need verification.

## FPS11 · Infinite terrain in Scene and Game

Scene, Game and Player share the 3×3 procedural field and scatter meshes. In edit mode Scene streams around the view or its orbit pivot. Play keeps the field and collisions on the Game camera. Landscape → Tiles → Match Game camera copies the perspective shot without editing the scene. Picking, height sampling and player placement use the stitched mesh heights. Sculpting remains limited to the authored tile. The scene format is unchanged.

The ground probe compares Scene → Game → Scene with grid and gizmos off, then checks picking, an orthographic height sample, orbit, Play and player placement. On lavapipe the forest capture matched after the requested sun shadow refinement. Direct Windows presentation still needs a hardware check.

## FPS10 · Wide shot autofocus

CPU and Vulkan now use measured depth beyond 14 m. The lens keeps the close range curve and moves smoothly from f/2 at 14 m to f/4 at 40 m. Focus continues to follow distant geometry at f/4. Fewer than three valid samples fall back to 40 m or the far clip if closer. The editor displays the full measured range.

The Vulkan probe checks a cut to a box at 60 m with both depth conventions. On lavapipe, the Dawn flythrough measured 42.97 m at tick 4550 and 48.81 m at tick 4710, both at f/4. At tick 4710 the manual 40 m and Aperture 4 render matched FPS9 byte for byte.

## FPS9 · Raster shadows, animation, indirect lighting and autofocus

The virtual texture upload now moves the white fallback texel and small resident textures together with the page table when inserting shadow lists. The ASTER boat and window frames reproduced the tint on FPS8 at tick 890. Both builds used 20 virtual textures and 1,674 shadow draws. A separate all-white test now requires identical pixels with and without paging. Ray shadows skip raster face clears on the 1 × 1 placeholder atlas.

The Vulkan skinning pass reads existing joint and morph data and deforms bind-pose vertices before BLAS refits. Mixed meshes keep a CPU path with dirty vertex transfers. Smooth zoom reprojects RTGI with the previous camera scale. Automatic quality reduces soft sun sampling from 12 to 8 or 4 rays under load. During playback, sampled geometry refreshes at 12 Hz for DDGI and 10 Hz for AKARI. Edits, cuts and coverage changes can trigger earlier work.

The editor and player share a 25-point depth meter. The GPU keeps the lens state in the exposure history. The editor reads one 8-byte sample after its existing frame fence. Manual values stay in the document. The optional `autofocus 1` record is written only when enabled.

On a 160 × 90 lavapipe test of the first ten ASTER camera samples, spaced by 16 ms, steady RT uploads fell from 21,310,160 to 117,120 bytes per frame. With ray tracing off and voxel lighting and DDGI on, AKARI reused its volume on eight of nine warm frames and DDGI refreshed 24 to 82 probes per frame. These are workload counters. Hardware frame rates need a separate measurement.

## FPS8 · ASTER reflections and editable project scenes

The ASTER hybrid renderer crashed in the Vulkan fragment stage with ray reflections enabled on Mesa lavapipe. Reflection queries now skip helper invocations in the opaque, AKARI, RTGI and transparent paths. The shader change keeps the original RTX settings. The Win64 RTX launcher enables local exception diagnostics in `Aster/User/AKPlayer-*.log` and requests an `Aster-RTX.json` profile. Minidumps are written locally when available.

Opening a registered scene directly or through the editor's Open Scene command now resolves its owning manifest and assets. An explicit asset root still takes precedence at startup. A targeted camera shot sets the opening orbit without changing the authored camera. The workspace probe covers nested scene discovery, edits and reloads. It also checks identical imports separately from conflicting ones and expects the current 52 graphics fields.

The headless-surface Vulkan test sampled the production player loop at 15 camera times from 0 to 76 seconds at 160 × 90 and drew three further frames with a 1280 × 720 output and the original resolution scaling. All samples used RT shadows, reflections and GI with 1,830 instances. Vulkan synchronization validation reported no errors. Editor tests moved the beacon lamp on a copy of ASTER, undid and redid the edit, saved and reopened the scene. Both Windows executables also loaded the project headlessly in Wine and the editor saved a renamed entity. Hardware-specific confirmation on the reporting RTX 4060 is still needed.

## FPS7 · Startup and validation

Added `projects/Sandbox/project.akproject` to open the existing scene with the README commands. The manifest uses the existing AKPROJECT 1 format. The Win64 editor opened Sandbox headlessly in Wine. The Win64 player completed both ASTER scenes in Wine with audio output. Linux software Vulkan passed the editor/player GPU checks and rendered Sandbox. Native Windows presentation and hardware ray queries still need a device run.

A separate CPU harness measured the 1280 × 720 ASTER camera near 36 seconds, across two runs of 20 warm samples each per build. Median preparation dropped from 325.85 ms on FPS1 to 162.25 ms on FPS7. The median DDGI stage took 16.19 ms and AKARI took 134.59 ms on FPS7. These samples exclude GPU execution and presentation. Next, capture the same flight with `Aster/Profile-FPS7.cmd` on Windows and check the AKARI timings and procedural ray hits.

## FPS7 · Integration checks

The final depth prepass shortlist pins only the selected occluders to LOD0. Local DDGI edits refresh nearby probe neighborhoods while the scheduled sweep continues at the configured budget. Shadow tests count the 32-byte bounds header and the update list. The separate ASTER launchers request a two-pixel error budget without changing project settings.

## FPS7 · Procedural forest BLAS

Vulkan ray queries can intersect procedural grass and pine lobes inside conservative AABBs. Dense eligible buckets use Morton clusters of up to 128 plants. The TLAS moves a cluster as a unit. Content and topology decide which BLAS must refit. Wind is evaluated at the hit, inside fixed bounds. The triangle path remains available with --no-meshlets and for custom materials, skinning and sparse stands. Packet checks and SPIR-V validation ran without hardware ray tracing.

## FPS6 · Forest clusters and streaming

Morton-sorted 64-instance tiles now cover pine stands and repeated rigid imports. The asset streamer applies separate draw, prefetch and release thresholds to static built-in vegetation and imports in Vegetation folders. Demand includes camera range, shadow coverage and hysteresis. The GPU probe checks admission and retreat. Existing project settings are preserved.

## FPS5 · Vulkan atlas bake

The pine atlas is baked on first Vulkan packet use. A triangle dispatch and a separate 4 × 4 block encoder produce interleaved BC3 tint/depth and BC5 normals. The shaders decode the storage-buffer blocks directly. The .akcache/oct entry is keyed by geometry and format revision and checked before reuse. Unavailable compute falls back to the CPU rasterizer. The Vulkan probe checks every view, cache round-trip and rejection of a damaged payload.

## FPS4 · Octahedral foliage

The built-in pine uses 81 orthographic directions at 48 × 48, with three-view interpolation and per-view depth reprojection. The G-buffer, object IDs and editor picking share the sampling code. The probe checks all directions, coverage and matching poles. Unsupported scale transforms stay on geometry.

## FPS3 · Imported mesh LOD and sun shadows

Rigid imports without a useful closed-ring reduction use material-local vertex clustering. The error bound is measured in mesh space and feeds projected error selection. Sun pages use at most 1.5 texels of geometric error at the largest instance scale in a batch. Local maps use full geometry. Dynamic rigs and billboard quads are excluded from shadow reductions. The GPU probe covers split vertex grids, material ranges and shadow selection.

## FPS2 · Incremental DDGI and AKARI

DDGI and AKARI retain sparse surfaces in ordered runs. Animated poses are sampled independently. Movement, selection, mesh generation and material changes revalidate each run. Grid scrolls invalidate local coordinates. AKARI reuses ray links only for identical ordered points, normals, sample count and reach. The AKARI probe compares all grid entries with a full rebuild and exercises an isolated edit.

## Vulkan geometry reuse on R4

- The deferred renderer reserves vertex and index capacity once per geometry upload. Each fenced frame can reuse the base meshes of animated objects and one shared UV quad for GPU emitters. Poses, morph data, emitter depth and particle state are refreshed per frame. CPU billboards, ribbons and direct geometry keep the original upload path.
- The scene, settings and shader formats are unchanged. The gpuprobe regression covers skin and morph offsets, emitter activation, depth order after camera rotation, geometry invalidation and the CPU fallback.
- The Linux Vulkan check passed on software Vulkan. Fifteen ASTER captures across the Fast, standard and Dawn runs matched R4 byte for byte. This check does not measure Windows GPU performance.

## Editor R4 on R3

- Landscape Graph adds 48 node kinds (71 through 118), Forest and Town graphs, weighted scene mesh references, Paint gates, global roads and pins. The Game ring evaluates terrain and scatter in metres using half-open tile ownership. World overlays stay out of the repeating source masks.
- Tree assets are editable AKGRAPH 1 subgraphs with a shared mesh, two index LODs, a bark and leaf atlas, optional layer PBR, wind and character trunk collision. Load tree appends the species. Add Branches to grow another level. Materials reference the receiving terrain's Paint slots.
- The scene container remains v31. R4 reads existing graphs. Earlier builds cannot read new node IDs. Static Mesh ref slots and generations belong to the scene. Use Next mesh to bind templates after moving a graph. No external tree SDK.
- The Game streamer renders the first active streaming terrain in Vulkan deferred. The editable map is a 32 by 32 approximation. Each tile holds at most 8192 new sites. The orthogonal town uses perimeter lots and a shared grading level. Manual overrides need deliberate placement. Rigid-body city collision, generated navigation and arbitrary intersection solving are outside this patch.
- Build with scripts/build_win64.py --world to add ak_worldprobe.exe and Check-World.cmd. Run probes in empty working directories. The wrapper creates its own temporary directory. worldshot exercises the Play camera, Game streaming, Vulkan and Stop. File and build checks are listed in the R4 test archive.

## Editor R3 on R2

- The editor and player round positive timer remainders up to a whole nanosecond before the checked U64 conversion. profileprobe covers fractional deadlines and saturation.
- Win64 runs Library and graph GPU jobs in a child process. The editor requests a process-local FPS Monitor Vulkan layer exclusion before Vulkan startup. Set AK_ALLOW_FPSMON=1 to opt in. Check the actual loaded-module line in the session log. A null execution address with a return into the overlay was observed on Present. Its internal cause is unknown.
- Open graph shows the board. Tiles accepts a Project mesh via Add mesh + scatter or drop. The character controller samples the streamed ring during Game. General rigid-body and navigation streaming are unchanged. Scene format stays at v31.
- Lens resolve retains the foreground coverage mask at focus. lenscheck now checks that ray mode is active and produces matched raster, PCSS and penumbra comparisons. Exit 6 means the ray comparison was unavailable.
- Build with scripts/build_win64.py --workflows and both baked preview resources. Check-Workflows.cmd requires the test binary, samples and Vulkan. The /cpu switch omits GPU pixel assertions. Collect-Logs.cmd includes the latest workflow log. The hardware overlay case still needs a test on the affected machine.

## Editor R2 on 1476427

- Win64 Library previews run in a child of the editor. Collect-Logs.cmd packages recent TEMP logs and one check profile locally. Pass /dumps to include matching minidumps. Two previously reported access violations at address zero lack stacks. Neither TEXGEN nor Play crashes have been reproduced on the target driver here.
- Raster and RT shadow selection is exclusive. Soft directional ray shadows require hardware ray queries. Stopped wind reuses shadow pages. Probe shading reuses common terms. Post FX adds section resets, isolation and buffer views. DOF reconstructs foreground coverage.
- Scene v31 adds painted material layers, repeats and opt-in camera streaming. The Vulkan game view streams the first enabled terrain in a 3 by 3 ring and can scatter a static mesh. No physics or navigation tiles are generated. Keep backups before saving with v31.
- Run transitionprobe, groundprobe, lenscheck and rendercost in separate scratch folders. The Windows check samples provide incoming/skin.fbx and incoming/check.png for the transition probe. Software Vulkan measurements do not establish hardware speedups.

## Portable imports, Sprite keys and frame diagnostics

- Import uses the Win32 open dialog with model, material, image and audio filters. The CLI keeps `assets.import <source>` and `assets.use <logical path>`. Import stages up to 1,024 files / 256 MiB before creating dependencies and then the root. OBJ follows mtllib and MTL map_Kd, glTF follows the buffers and images used by the loader. Authoring-machine drive and UNC references in OBJ/MTL use a sibling basename. Only the new copy is rewritten. Different same-name files cause a diagnostic. Disk failure during commit can leave new dependencies.
- FBX uses ufbx 0.17.1, with its external file loading disabled. Material color, primary color texture, triangles and rigid or linear skin animation enter the existing mesh, clip and playback paths. World TRS samples at 30 Hz include both ends of each clip. One skin per mesh, eight weights, 4,096 joint entries and up to 128 stacks are supported. Hierarchy editing, shear, morph animation and exact DCC round trips are outside this import path. Set Playback to `loop`, Clip to `0` and Rate to `1` for the first clip.
- JPEG uses stb_image (JPEG only). PSD v1 reads the merged RGB/RGBA plane at 8 bits per channel, raw or PackBits. Flatten unsupported PSDs and export an RGB PNG. The existing Opacity track can now address a Sprite without a widget. +Key creates the first key for a compatible target. Widget opacity retains priority on mixed entities. Scene serialization is unchanged.
- Build with `python scripts/build_win64.py --lib <DLM-lib> --output <fresh-dir>` using DLM 0.152.1 and MinGW-w64 UCRT. Both programs link the memory readers in engine/dlm/native. The editor also links editor_log.c. scripts/asset_codecs.py checks pinned source hashes before compilation. Set AK_CODEC_DIR to a directory with ufbx.c, ufbx.h and stb_image.h for an offline build. The readers use their public domain license options. No extra codec DLLs are required.
- TEXGEN can reuse an exact 256px startup image built by `texgenpreview --first TexGen.aktfirst` and embedded with `--texgen-first TexGen.aktfirst`. Catalog and pixel digests control reuse. Without it, the background preview path remains available. A presentation error during the tool transition logs the operation and switches the viewport to CPU for the session. On Windows see `%TEMP%/AKEditor-<pid>-<tick>.log` for phase transitions and best-effort exception data. The reported RTX exit has not been reproduced.
- CPU HUD and JSON now separate fence, frame limiter, event polling and swapchain delays. The separate Frame pacing trace track records waits of at least 50 microseconds. These events can overlap CPU categories. DDGI reserves space for the scheduling payload before appending it. The scrolling grid no longer has to grow the packed index buffer for these tags. There is no change to quality presets.
- Run `python scripts/test_editor_patch.py --lib <DLM-lib> --output <new-dir> --vulkan` with Pillow, GCC and a headless Vulkan implementation. Omit --vulkan for import, Sprite, profile, media and VFX probes only. texswitch covers VFX, Undo, a pending frame, three TEXGEN visits and an injected presentation failure. scenecost exports two 32-frame traces on generated terrain without Play, foliage, Post FX or RT. The Windows test bundle includes Check-Editor.cmd and sample files for isolated sessions. Pass /test to run its headless checks.

## Scene preparation during camera motion

- F12 opens the profiler. F10 cycles to SCENE PREP. F11 holds the largest preparation sample excluding startup and the first frame. Left and Right step through history. F3 writes `AK-Scene-<monotonic ns>.json` in the working directory. The v1 JSON adds `scenePreparation` with 16 CPU timings in ns, selection, view, Play and lighting state. Its Chrome trace keeps both preparation intervals for the last 240 samples even if the shared span ring wraps. Background lighting runs on a separate track and is excluded from CPU totals.
- Moving across the AKARI grid threshold previously rebuilt geometry, links and indirect light inline. Vulkan Direct Scene can now queue one immutable rigid snapshot. It samples the last complete world-space field until the next valid field is ready. Lighting at the volume boundary can update later. Cold builds, edits, cuts, lost coverage, skinned data, serial mode and asset copies over 32 MiB retain synchronous refresh. The voxel transforms, bounce filter and DDGI packing preserve the original quality settings.
- `workspaceprobe --scene-motion` exercises headless Vulkan Direct with Play off, 8000 grass clumps, 120 pines, AKARI 96³ and DDGI enabled, and hardware RT disabled. Each step turns 2.5 degrees and moves focus by -0.52 m on X. Against `9670b49`, two 24-frame runs per selection and version on Linux lavapipe gave median/P95/max preparation times in ms of Camera 16.62/168.98/224.99 to 10.96/22.00/41.24 and Terrain 9.30/140.15/151.63 to 11.97/40.63/114.90. Each set excludes the first frame of each run. This is a generated test terrain. Untitled.akscene and physical RTX timing were unavailable.
- `workspaceprobe --scene-volume` checks pending work, payload equality after adoption, light edits and cuts. The synchronous comparisons matched 352 lighting packet hashes and 20 offscreen color and picking pairs. Profile ring, Vulkan synchronization, foliage and Win64 UCRT headless checks passed. A 114.9 ms Terrain sample hit scene collection and DDGI inputs with a cached AKARI field. The same step took 7.75 ms on the second run. Its cause and physical Windows pacing still need a local trace.

## Camera motion and frame pacing

- While a Vulkan submission is pending, the editor checks input and waits on its oldest fence for up to 1 ms. Editor and player use an input-aware Win32 waitable timer for fixed steps and frame deadlines. Existing simulation rates, graphics settings and idle behavior remain available.
- Rigid instances reuse pose data during camera motion. DDGI shares one visibility pass with voxelization. DDGI and AKARI merge worker results in scene order. AKARI traces links in blocks and filters each new volume once.
- F12 CPU and GPU views show the most recent successful Present interval in ms and, at full panel width, P95 for the last FPS window (up to 240 intervals). JSON adds `presentIntervalNs` and `presentP95Ns`. These are application timings, not monitor scanout.
- Against `aef55393`, seven paired Linux DLM 0.152.1 runs with four workers, 8,000 grass clumps and 120 pines produced identical lighting payload hashes over 44 camera positions. Median DDGI rebuild time fell from 16.53 to 7.86 ms and AKARI recentering from 74.09 to 32.46 ms. Occasional rebuilds still exceed the 60 Hz budget.
- `profileprobe`, `shadowprobe --motion`, RT/RTGI, foliage and editor presentation tests passed. Both 14-frame Vulkan motion comparisons on lavapipe matched RGB and picking IDs with synchronization validation enabled. Win64 UCRT builds passed the timer, player and Safe editor tests under Wine. Physical Windows GPU pacing still needs confirmation.

## Vulkan foliage, ray tracing and presentation rate

- Dense built-in grass uses four-metre cells, cached 64-instance bounds and a GPU rejection test. Compatible 2,048-instance jobs share an indirect command array. The single-draw path and object IDs are preserved. Each retired frame slot caches rigid transforms, instance placement and acceleration-structure command storage.
- From 32 plants of one species, eligible untextured built-ins share ray geometry across tints. Grass retains all blades with 33 triangles per clump. Pines use the first crown LOD with 112 triangles. Only the RT wind input is rounded to 1/64 for heights from 0.125 through 4. Raster meshes, actual transforms, custom shaders, skins and imported assets keep their original geometry. Ray silhouettes and wind can differ slightly.
- F12 shows the profiler. FPS counts successful Vulkan presents or software window blits over at least 0.5 s of monotonic time. F10 cycles CPU, GPU, memory and GPU FX. The JSON field `presentFpsTenths` is zero during warmup. Timings follow GPU passes. Combined lighting and weather shaders retain combined timings.
- `gpuprobe --foliage` reproduces the 8,000 grass and 120 pine packet. Against `16fdf4cc`, BLAS count went from 8,120 to 92, stored BLAS triangles from 524,000 to 6,670 and hit-buffer bytes from 29,632,784 to 363,584. On lavapipe at 320×180, indirect draw calls went from 5 to 2 with the same pixel checksum. The 14-frame water scene with 3,072 clumps and 160 pines retained 53 total draw calls and matched RGB and picking IDs.
- DLM 0.152.1, Vulkan synchronization validation and SPIR-V validation passed. The editor foliage test kept 561 instances in 86 BLAS. All 44 RTGI presentation samples matched their summed GPU groups. Win64 UCRT builds passed PE checks and Wine Safe mode tests, including the 1280×720 player render. Recheck frame pacing and shutdown on a physical Windows GPU.

## Vulkan scene submission and effects

- The editor and player retain static vertex and index ranges per fenced frame. Library rebuilds, streaming changes and layout changes invalidate them. Dynamic geometry still uses the upload path. Compatible shadow casters share instance lists.
- The editor writes opaque object IDs with the G-buffer. Blended picking preserves those IDs and depth. Direct viewports send gizmo strokes to the UI batch. Safe mode and mixed panels keep the software path.
- Ocean FFT columns release their scratch space for caustics. Exact 2:1 bloom levels after threshold use four bilinear samples. Diagnostic views omit unused bloom work. Rebuild the embedded shaders with scripts/compile_editor.py and scripts/compile_shadows.py.
- `mesh`, `asset_render`, `residency` and `vk_instances` reuse exact bound rotations. `vk_scene` sends isolated legacy point emitters to compute and copies packet words in SIMD blocks. Mixed transparencies and explicit CPU emitters keep their ordered path.
- `vk_sun`, `vk_akari`, `vk_deferred` and `vk_post` reuse projected bounds, scatter occupied voxel addresses, instance compatible depth seeds, cache post bindings and skip unused coverage and diagnostic bloom work. Public commands, asset and scene formats are unchanged.
- With DLM 0.152.1 and lavapipe, workspaceprobe --gpu-cache, --pipeline, --vulkan, --land-vulkan, --present and --startup passed with Vulkan validation. The extended gpuprobe, akariprobe, shadowprobe, vfxprobe, profileprobe and 44-frame presentation checks passed. The workspace and TEXGEN integration suites passed, including all 530 recipes. The local-light probe now checks independent cloud storage and zero storage with clouds disabled.
- Compared with `1c54c27b` on lavapipe at 320×180 with 3,072 grass instances, 160 pines and water. The median after the first frame went from 564,296 to 330,808 bytes of uploads, 109 to 53 Vulkan draw calls, 9 to 8 render passes, 6 to 5 compute dispatches and 26 to 1 descriptor updates. In two 14-frame runs all object IDs matched and the maximum RGB channel difference was 1/255. Counts include indirect calls once per command.
- Rebuild both Win64 executables together. MinGW UCRT binaries passed PE checks. Under Wine the player rendered a 1280×720 image. In Safe mode the editor kept repeated card selections in Library and passed eight Library and Escape cycles. MSVC and physical GPU timings were unavailable on the Linux host. Next, compare Play frame times with the same scene and camera on the target Windows GPU.

## S127–S130 · Vulkan editor UI and frame pacing

- Scene and Game batch panel rectangles, glyph coverage, icons and image regions. Identical compact batches reuse their slot. Software tools and Safe mode retain pixel rendering. Editor composition uses up to two independently fenced slots under `maxFramesInFlight`. Both share a single ordered 3D history. With a target FPS, Play, effects and camera drags follow monotonic deadlines.
- Local shadow maps allocate rows of eight faces and return spare rows after 120 consecutive smaller requests. UI upload buffers contract after eight small uses per slot. Scene and project formats are unchanged.
- `ak_workspaceprobe --pipeline` checks queue limits, pixel fallback, buffer reuse, atlas growth and shrinkage, asynchronous object selection and deadlines. Run it alongside `--present` and `--startup`. Linux lavapipe supports these checks with synchronization validation. This Linux host lacks the Visual Studio 17 2022 generator and MSVC. Win64 uses MinGW UCRT. Measure frame intervals and high-DPI resizing on a physical Windows GPU before hardware sign-off.

## Lens profiles and highlight diffusion

- Post FX → Optics exposes Classic, Anamorphic and Helios 40-2. Use Eye for procedural glare and Halo for halation. Scene keeps straight lines for editing. Game and Player apply the barrel control.
- Optional AKSCENE 30 optics records store these controls. Existing scenes retain their earlier version until a new control is changed.
- Run the AKARI probe for silhouette coverage, focus protection, highlight isolation, scene round-trips and Vulkan history. Workspace probes cover numeric limits, switching profiles and direct presentation.

## Editor startup

- The window paints immediately. The 3D viewport shows a CPU preview with picking while a worker creates Vulkan pipelines and the first scene fence is polled. The editor redraws the latest view before presenting. The asset browser indexes metadata on open. Rescan still computes content hashes.
- For recovery, run `ak_editor.exe --safe` or place `scripts/Start-Editor-Safe.cmd` beside the executable and run it. The blank CPU scene uses default graphics and layout, serial frame jobs and manual asset indexing until Rescan. Saved settings stay intact. The console reports each startup stage.
- While Vulkan prepares its first frame, the CPU preview renders geometry and picking without atmospheric or post passes. Software fallback restores configured effects within the interactive preview budget. Headless CPU captures keep their full resolution.
- Build both Windows executables with `python scripts/build_win64.py --lib path/to/DLM/lib --output build/Win64`. Use a MinGW-w64 UCRT compiler via `--cc`. Add `--verify-only` to check the PE imports of an existing pair.
- Run `ak_workspaceprobe --startup` and `--present` with headless surface support. Cold and warm starts, input, resize, failed surface creation and picking passed on Linux with lavapipe. Win64 under Wine passed safe, normal, clean and legacy CPU launches, window resize, close and a player scene load. Native Windows GPU startup still needs verification.

## TEXGEN, water and terrain graphs

- Interactive previews and node thumbnails share one background Vulkan job per editor. Switch recipes or close TEXGEN with Esc while it runs. The next frame accepts only current results. Reopen the tab to retry a failed preview. Headless rendering, Bake TGA and Apply PBR still wait for their output. Run `ak_workspaceprobe --texgen-startup` for opening, input, undo, thumbnail caching and pixel comparisons.
- Library draws a CPU canvas and routes input without waiting for the scene. When a Vulkan swapchain already owns the window, it presents that canvas after its fence signals. Clicks, including double-clicks, only select a preview. Open graph or Enter loads the recipe. Use < Graph to return to the previous graph without loading the selection. Esc clears the search and then returns to the graph. Use `#ID` for duplicate names. Favorites and the last 32 opened recipes are stored in `.akcache/editor.layout.texgen`. Run `ak_workspaceprobe --texgen-library` with and without thumbnails and `--pipeline` for the live swapchain transition.
- In Library, drag with the left button to rotate Sphere, Cube or Cylinder and with the right button to move the key light. The wheel and +/- zoom. In 2D, drag to pan. Reset restores the view and lights. Key and Ambient adjust intensity. Click the light color to cycle Warm, White and Cool. Apply PBR bakes the selected recipe onto the selected scene mesh at the graph's bake resolution. It keeps Library open, preserves graph edits and adds one scene undo step.
- The TEXGEN browser, canvas, library and preview worker use the new texgen_surface.dlm module for the detail view. The selected recipe gets 256 x 256 albedo, normal when available, packed metal/roughness/AO and optional emission. A thumbnail remains usable during generation or when Vulkan is unavailable. Dragging limits the preview to 144 pixels per side until release. No public API or serialized formats changed.
- With DLM 0.152.1, workspaceprobe passed on Linux with lavapipe, including Library with and without AKP1, all 530 recipes, 92 node types and the Vulkan UI pipeline. Editor and player tests passed. Library and Graph baked identical maps for Laboratory Service Vent. Win64 was built with MinGW UCRT because this host lacks the Visual Studio 2022 generator, MSVC and Ninja. Under Wine, the Win64 editor passed repeated clicks, orbit and light controls on all three shapes, Reset and Enter/Esc in safe mode without Vulkan. Next, check the preview on a physical Windows GPU.
- The standalone Win64 build embeds a fallback catalog. To include 96×96 thumbnails, build `tools/texgenpreview/dlm/texgenpreview.dlm` with the editor's DLM flags, run `texgenpreview TexGen.aktpreview` beside the catalog and pass `--texgen-previews TexGen.aktpreview` to `scripts/build_win64.py`. AKP1 stores the recipe count, catalog and pixel hashes and top-down RGB tiles. A missing or mismatched bank triggers background rendering of visible cards.
- Open TEXGEN from the viewport tab or Window → Scene tools. Keep `TexGen.aktlib` beside the editor for custom or unbundled catalogs. Use Library for the bundled 530 recipes, Nodes for wiring, Image for a source texture and +Graph for inline reuse. Apply PBR bakes material maps for the selected mesh. The player reads the baked files. AKTEX 1 keeps the original shared-image format. AKTEX 2 stores node image IDs and emission tint, with an AKTM image table of AKTI RGBA8 chunks. The limits are 256 nodes and 16,777,216 source pixels per graph. Select an image node before Image to change only that source. AKTL contains compressed recipes.
- Rebuild the library with `python scripts/import_texgen.py TEXGEN assets/TexGen.aktlib` using the original TEXGEN folder. For single recipes use `python scripts/import_texgen.py file.asset file.aktex --assets path/to/Assets`. This expands local subgraphs and embeds source images with Pillow. Rebuild Vulkan shaders with `scripts/compile_texgen.py`, `scripts/compile_vfx.py` and `scripts/compile_shadows.py`. Vulkan water now reuses FFT scratch for four refracted light maps. Flame uses five combustion steps and narrower untextured billboards. Existing emitter rates are preserved.
- In TEXGEN and Landscape graphs, Space or right-click opens search. Drag an output to empty space to add a compatible node. Right-click a link to insert a node. Home fits all, F focuses the selection, M toggles the minimap and Ctrl+L arranges nodes. In TEXGEN, type numbers with a dot or comma, Enter to confirm, Esc to cancel, Shift to scrub slowly and right-click a value to reset.
- Run `ak_workspaceprobe --node-ui`, `ak_workspaceprobe --texgen-vulkan`, `tools/workspaceprobe/test_texgen.py` with Editor and Player paths plus `--import` for the optional Pillow test, and `tools/workspaceprobe/test_mapmagic.py` with both paths and a MapMagic Demo/Graphs folder. Test material output and frame times on Windows hardware after updating both binaries.

## Play editing, scene files and terrain

- F5 starts or pauses Play in either view. Ctrl+1 / Ctrl+2 switch Scene / Game without restarting. Scene owns gizmos and camera input. Game receives gameplay input. Edits to original objects via Scene gizmos or Inspector Transform update the authoring snapshot. F7 / Esc keeps these edits, F8 applies the simulation, Ctrl+S writes the authoring snapshot. Live edits are unavailable after a level transition.
- Ctrl/Shift-click selects multiple objects. Ctrl+A/C/X/V/D, Delete and Undo/Redo act on selected subtrees. The scene clipboard is internal. Text fields use Unicode clipboard data on Windows. File → Open Scene (Ctrl+O), Save (Ctrl+S) and Save As (Ctrl+Shift+S) use Windows dialogs. Headless edits retain path arguments.
- AKSCENE 29 adds `plant child generation terrain generation source` with source 1 for manual planting and 2 for graph output. Only terrain-owned grass and pines are hidden in Hierarchy. The editor adopts unambiguous stock plant instances from older scenes. Scene 29 also supports graphs with up to 192 nodes and kinds 1–70, including Read Height and Read Layer. Use the matching Player.
- Landscape → Graph opens and saves AKGRAPH 1 files. Each graph starts with seed and node count, followed by kind, two one-based inputs (0 means disconnected), two parameters and canvas X/Y. Copy a graph, select a mask in a second graph and use Mix biome. Apply commits the terrain, layers and explicit Grass/Trees outputs. Layer-only graphs preserve elevation. Populate also evaluates Scatter. Tiles → Fill 3x3 creates missing neighbors. Headless commands include `terrain.graph.open`, `terrain.graph.save` and `terrain.graph valley|expand`.
- Open graph accepts text MapMagic 2 GraphSerializer200Beta .asset files. It approximates generators with native nodes and reports skipped nodes/layers. Check the preview before Apply. Sibling biome and Function210 graphs resolve through .asset.meta GUIDs. Calls expand into editable nodes by named ports. Matrix sets map to three paint channels. The supplied ForestObjects, ForestTrees, Grass and incomplete MoveHeight brushes only recover editable branches. Unity prefabs, external graphs, serialized overrides, custom generators and infinite generation require separate authoring. Source files are read-only.
- After loading a graph, use Landscape → Sculpt or Paint → Stamp graph. Click to apply height and layers locally with radius, strength and hardness. Point-based Spot masks follow the cursor. Each click, including shared tile edges, is one undo step. Esc exits. Use Sculpt → Place player + camera, then F5 to test. The next click in Move player start moves the existing character. Headless edits accept `terrain.graph.stamp X Z radius strength` (strength above zero through 1) and `terrain player X Z` in tile-local meters.
- Run `tools/workspaceprobe/test_workspace.py` with Editor, Player and workspace probe paths for input, Play, graph import, regeneration and undo coverage. Linux CPU and lavapipe checks passed. Win64 was cross-built. Next, exercise native dialogs, clipboard and Play on Windows with a physical GPU.

## Ocean, clouds, fire and biomes

- Sky → Calm, Swell or Gale sets wind, waves, absorption, cloud cover, haze and fog. Sea level and time stay editable. Vulkan uses two 128² spectral bands and a 320² cloud hemisphere in `ak_volume.comp`, also when fog is off. `ak_atmosphere.glsl` handles surface intersections, reflection, absorption, foam and caustics. Software uses analytic waves and a cheaper cloud model.
- VFX → Fire selects Flame. Per-particle fuel, entrained oxygen, heat and soot drive the flame and smoke in `vfx.dlm` and `ak_vfx.comp`. Existing presets in saved scenes retain their original shapes.
- Landscape → Graph → Biomes adds 12 node types and the Coast and Alpine recipes. Copy and Swap keep one graph in memory across tile changes. Apply before Populate. Headless edits accept `terrain.graph coast|alpine|apply|grid|populate`, `environment sea calm|swell|gale` and `vfx.preset Fire`.
- `mesh.dlm` bakes a 30 KiB, eight-view pine atlas per mesh library. Vulkan can draw two triangles at the far level and uses the same silhouette for picking. Steep views and incompatible transforms retain geometry. RT and shadow passes keep meshes.
- Linux CPU and lavapipe passed `tools/workspaceprobe/test_coast.py`, `tools/gpuprobe/test_gpu.py` and `tools/vfxprobe/test_vfx.py` with Editor and Player paths and `--vulkan`. Nine standard pines used one G-buffer draw with 18 far triangles versus 6,300 at full detail. `ak_workspaceprobe --pine` checked object IDs at 16 angles. Next, profile wave presets, LOD transitions and flame overdraw on Windows with the RTX 4060. See [rendering references](docs/Environment_Notices.md).

## Terrain Studio and numeric editing

- Drag a number horizontally in the inspector, Sky, Post FX, Graphics or Landscape. Shift adjusts finely, Ctrl speeds up and Esc cancels. Release commits once. `editor/numbers.dlm` bounds finite values and handles linked ranges. Invalid numeric text releases focus and preserves the previous value.
- Open Landscape → Tiles → + Terrain or + Flat. Drag a PNG, TGA or BMP onto Height or a Paint layer. Shift reverses raising, samples the Set height tool or erases paint and plants. Each stroke is one undo operation. Sculpt and Paint extend to eight aligned neighbors. `editor/land.dlm` stages changed meshes and mip chains when bindings stay stable.
- Landscape → Graph has 26 node types and up to 32 nodes. Drag output to input, right-click an input to disconnect, pan the background and zoom with the wheel. Apply writes the graph, heights and layer masks to the selected tile. Apply to 3 x 3 tiles includes existing aligned neighbors. Apply before switching tiles or saving. Populate places the current plant type from a connected Scatter output.
- `scene.dlm` reads AKSCENE 1–28. Paint, graph or embedded layer data requires at least version 27. Only Flame and node types 15–26 require version 28. Update Editor and Player together. Each terrain supports 4–256 cells per side, four blended RGB layers (128×128 imported samples each), and one Height and Scatter output each. Terrain grids divisible by four from 16 cells preserve boundary vertices at both reduced levels. Pines share wind weights across 700, 112 and 40 triangle levels.
- Linux CPU and lavapipe passed `ak_workspaceprobe --land` and `--land-vulkan`, four-tile seams, undo, invalid graph rejection and painted terrain package parity. Nine Ninja smoke probes passed. Win64 uses MinGW UCRT. The host lacks the Visual Studio 17 2022 generator. Next, measure brush latency and foliage LOD transitions on Windows with the RTX 4060.

## Vulkan graphics preview and foliage

- `vk_rt_scene.dlm` and `vk_rt.dlm` cache rigid and wind geometry. `ak_rt_wind.comp` bends rest vertices before BLAS refits. RTGI keeps history through wind and gradual daylight. AKARI reuses rigid voxel visibility during relighting. Graphics drafts retain compatible Vulkan resources. Scene, project and package formats are unchanged.
- `ak_workspaceprobe --foliage` requires Vulkan ray queries and RTGI. It checks 480 grass clumps, 80 pines, camera motion, a daylight cut and live graphics edits. One renderer build and 35,904 bytes of RT uploads per animated frame replaced five builds and 3,171,264 bytes in the 15-frame Game and Play test. Rebuild embedded shaders with `python scripts/compile_shadows.py`.
- Linux lavapipe passed Vulkan synchronization validation, workspace, profiling, shadow, probe, ray query and RTGI tests. Nine Ninja smoke probes passed. Win64 cross-builds use MinGW UCRT. The Visual Studio 17 2022 generator is unavailable here. Next, measure Play frame times and GPU timestamps on Windows with the RTX 4060.

## S123–S126 · Direct Vulkan editor presentation

- The 3D window uses `editor/dlm/editor.dlm`, `engine/dlm/ak/editor/present.dlm` and `assets/shaders/ak_editor_present.frag`. Scene color and IDs stay on the GPU. The CPU prepares the UI commands. The editor polls fences, coalesces orbit and pan motion, and reads one four-byte ID on demand. Captures retain the offscreen path.
- The toolbar shows Vulkan Direct on hardware. The Present counter includes the UI upload and the WSI call, including calls delayed until the composition fence signals. Internal window and frame records changed. Scene, project, package and command formats are unchanged.
- `ak_workspaceprobe --present` passed 20 frames, two swapchains and three asynchronous picks under Vulkan synchronization validation on Linux lavapipe. CPU, auto and offscreen Vulkan probes, project packaging, profiling, shadows, ray queries and RTGI passed. Nine Ninja smoke probes passed. Win64 uses MinGW UCRT. The Linux host lacks the Visual Studio 17 2022 generator, so the Windows debug preset could not configure or build.
- Next, measure camera motion and frame pacing with a Windows desktop and a discrete GPU. Check resize, minimize, DPI changes and material drops during motion.

## S119–S122 · Project Settings

- Open Graphics, Edit → Project Settings or Ctrl+,. The panel shows the selected adapter, local heap and RT availability. Editor affects Scene. Game drives Game view, Play and exported Player defaults. Each profile has its own Save and Revert. Preview leaves scene data and undo history intact.
- `engine/dlm/ak/editor/graphics*.dlm` owns drafts and controls. `settings.dlm` validates 49 optional graphics keys, and `vk_graphics.dlm` shares their interpretation with `runtime/dlm/player.dlm`. Local overrides live under `.akcache`. Only Game settings ship. Command 90 opens the panel. Existing scene and package versions stay unchanged.
- DLM checks and native Linux builds passed for Editor, Player and workspace probe. CPU, auto and Vulkan workspace probes, package round trip, profile and shadow suites including ray queries and RTGI passed on Linux with lavapipe. The same test scene reported RT mode 0 in Scene and 7 in Game and packaged Player. Nine Ninja smoke probes passed.
- Win64 cross-build uses MinGW UCRT. This host lacks the Visual Studio 17 2022 generator, so the Windows debug build directory could not be generated. Windows desktop input, discrete GPU performance and VRAM reporting still need hardware verification.

## DLM editor viewport

- Interactive 3D Scene and Game default to hardware Vulkan. Check the toolbar for the backend and Console for the adapter or fallback reason. The editor reuses the device, frame resources and unchanged views. Picking uses a separate integer attachment.
- `--viewport auto` uses reduced CPU previews when hardware Vulkan is unavailable. `--viewport cpu` forces full resolution. `--viewport vulkan` also accepts software drivers for validation. Orthographic and 2D views use the CPU. Headless output defaults to full CPU rendering.
- Run `ak_workspaceprobe`, `ak_workspaceprobe --auto` and `ak_workspaceprobe --vulkan`. Rebuild the editor picking shaders with `python scripts/compile_editor.py`.
- Offscreen Vulkan captures prefer host-cached memory. Color and picking IDs share a persistent mapping and one invalidation after the fence. The windowed path composites the grid and selection border directly on the GPU.
- The workspace probe passed in CPU, auto and Vulkan modes. With a selected Terrain at 1351×711 on Linux lavapipe, 96 moving frames per build gave median Editor + Readback of 10.69 → 8.30 ms and full-frame P95 of 43.86 → 44.15 ms. Final images matched byte for byte.
- Win64 cross-built with MinGW UCRT. The Linux host lacks the Visual Studio 17 2022 generator, so the Windows debug preset could not configure or build. Verify camera motion and P95 on Windows with a discrete GPU.

## DLM editor workspace

- Drag the three splitters to resize Hierarchy, Inspector and the Project / Console / History dock. Layout > Save layout writes a 32-byte AKD1 record with a checksum to the project or scene directory under `.akcache/editor.layout`. Interactive startup restores valid settings. A missing or invalid record leaves the defaults in place.
- Q/W/E/R select hand, move, rotate and scale. Shift+R rescans assets. Alt+left drag orbits, F frames selection, X changes local/world space, Shift+Space maximizes the view. Ctrl+1/2 selects Scene/Game, Ctrl+P starts or stops Play and Ctrl+K searches commands. Window > Scene tools expands the viewport for panels that need more space.
- Ctrl+F accepts names and filters such as `t:mesh floor`. Drag entities to parent them, drop on Project to save a prefab or drag an asset to the viewport or a compatible property. Drag X/Y/Z labels to change a transform in one undo step. Alt+Left/Right navigates selection history. Esc cancels the current interaction. Ctrl+Q requests exit.
- Command IDs 0–41 and scene, project and package formats are unchanged. IDs 42–89 also work through `--edit`. Run `ak_workspaceprobe` for pointer, shortcut, layout, preview and history checks. Win64 is cross-compiled. Native desktop input and DPI still need Windows verification.

## S115–S118 RTGI, ReSTIR GI and SVGF

- Player and Editor accept `--rtgi` independently of `--rt` in Vulkan Deferred, Hybrid and Forward+. Use `--rtgi-rays 1..8` per cell (default 2) and `--rtgi-history 1..64` frames (default 24). Set history to 1 to disable temporal reuse. `--no-restir` selects plain Monte Carlo and `--no-svgf` skips the three spatial wavelet passes. Defaults, scenes and packages are unchanged.
- `vk_rtgi.dlm` uses one fenced slot and at most 128 MiB of history. Opaque receivers get one diffuse bounce from the S114 TLAS. ReSTIR reconnects samples with visibility tests. SVGF accumulates luminance moments and feeds the finest scale back into history. F10 shows samples, history and passes. In `akProfile`, `rtGiHistory` is the available frame count before local rejection. `rtGiReset` is 0 for continuity, 1 for initialization or resource reload, 2 for camera cuts, 3 for scene or lighting changes and 4 for quality changes.
- Rebuild shaders with `python scripts/compile_shadows.py`. Check `ak_shadowprobe --rtgi`, `ak_shadowprobe --rtgi-surface` and `tools/shadowprobe/test_shadows.py <editor> <player> --vulkan --rt --rtgi`. Tested with DLM 0.152.1 and Vulkan lavapipe. Win64 cross-build only. Linux has no Windows desktop and CMake could not create the Visual Studio 17 2022 generator. Next check GPU time and history stability on RTX hardware.

## S111–S114 Vulkan ray queries

- Player and Editor accept `--rt`, `--rt-shadows`, `--rt-reflections` and `--rt-distance 1..8192` in metres (default 128). Deferred, Hybrid and Forward+ use Vulkan 1.2 with buffer device addresses, KHR acceleration structures and ray queries. Unsupported devices report raster fallback. Defaults, scenes and packages are unchanged.
- `vk_rt_abi.dlm`, `vk_rt_scene.dlm` and `vk_rt.dlm` manage shared indexed BLAS, deformed mesh refits and camera-relative TLAS per fenced slot. F10 and `akProfile` expose builds, refits and memory. `rtTlas` is 0 for reuse, 1 for build and 2 for update.
- `ak_ray.glsl` handles cutouts, direct shadows for the key sun and selected local lights, and single-bounce glossy reflections. HDR alpha carries hit confidence to Film SSR. Blended surfaces receive lighting but do not occlude rays. Secondary diffuse and emission maps use mips up to 1024 pixels per axis.
- Rebuild with `python scripts/compile_shadows.py`. Checked `ak_shadowprobe --rt`, `ak_shadowprobe --rt-surface` and `tools/shadowprobe/test_shadows.py <editor> <player> --vulkan --rt` with DLM 0.152.1 and Vulkan lavapipe. Win64 cross-build only. Linux has no Windows desktop and CMake could not create the Visual Studio 17 2022 generator. Next check GPU time and image stability on RTX hardware.

## S107–S110 Dynamic diffuse GI and reflection probes

- Enable `--ddgi` in Editor or Player for Vulkan Deferred, Hybrid and Forward+. `--irradiance-probes` and `--reflection-probes` select the individual terms. Existing scenes, packages and defaults are unchanged.
- `vk_probes.dlm` and `ak_probes.comp` track 8×4×8 world probes over an 80³ voxel grid. Each update traces 256 directions. `--probe-spacing 1|2|4|8` sets metres (default 2). `--probe-budget 1..256` sets the warm refresh count (default 64 before adaptive limits). New layers and scene edits can require more work. `--no-probe-denoise` disables the spatial and temporal filters.
- F10 and `akProfile` report refreshes, rays, history and memory. Rebuild shaders with `scripts/compile_shadows.py` and `scripts/compile_film.py`. The shadow probes below cover emitters behind the eye, light bins, wall occlusion, denoising, both depth conventions and surface resets.
- Checked with DLM 0.152.1 and Vulkan lavapipe. Win64 cross-build only. Linux has no Windows desktop and CMake could not create the Visual Studio 17 2022 generator. Next check GPU time and history stability on Windows hardware.

## S103–S106 Clustered local lighting

- Vulkan Deferred, Hybrid and AKARI share a 32×24×24 logarithmic light grid. Player `--renderer vulkan-forward-plus` or Editor `--forward-plus` shades opaque local lights during geometry rendering. Transparent surfaces and height fog use the same grid. Lights beyond the first 4096 are evaluated directly.
- Point lights and spots wider than 82° use six cached 256² faces. Other spots use one. `--local-shadow-faces 6..64` defaults to 32. Lights outside that budget still illuminate surfaces and fog. `--volume-slices 16..64` defaults to 48 before adaptive quality. Scene and package formats are unchanged.
- Compare with `--no-clustered`, `--no-local-shadows`, `--no-shadow-cache` or `--no-volumetrics`. F10 and `akProfile` report lighting costs and reuse. Run the shadow probes below for moving lights, cache invalidation, fog, virtual textures, TAA and full traversal comparisons.

## S99–S102 Virtual shadow maps

- Vulkan Deferred and Hybrid cache the strongest directional light in four snapped cascades. Each frame slot maps 832 virtual pages to 128² atlas tiles with an 8-texel guard. Coarse coverage takes priority. Depth feedback selects fine detail under pressure. PCSS filters the atlas and screen-space rays add contacts on opaque receivers.
- Editor and Player accept `--shadow-pages 64..256` (default 256), `--no-shadows`, `--no-pcss`, `--no-contact-shadows` and `--no-shadow-cache`. F10 and `akProfile` expose page residency, reuse and redraw counts. Scene and package formats are unchanged.
- Rebuild shader modules with `python scripts/compile_shadows.py`. Run `ak_shadowprobe --vulkan`, `tools/shadowprobe/test_shadows.py <editor> <player> --vulkan` and, with VK_EXT_headless_surface, `ak_shadowprobe --surface`.

## S95–S98 Virtual textures and adaptive quality

- Vulkan Deferred and Hybrid use fragment feedback for maps over 512 pixels on either axis. `--vt` lowers the threshold to 128, `--no-vt` forces direct images. Canvas and devices without fragment stores keep direct images. GPU uploads use 128² pages with gutters and pinned small mips. The CPU retains decoded mip chains.
- Player and Editor accept `--vram-mb 1..8192` for the texture images and page tables across all frame slots. This also lowers the threshold to 128. The default cache limit is the smaller of 256 MiB and one eighth of the largest local heap. `--texture-upload-kb 67..65536` limits detail transfers per frame (default 4096 KiB). Initial pinned mips are separate.
- `--auto-quality` targets 60 FPS or use `--target-fps 15..360` for adaptive LOD, texture bias and eligible windowed Film resolution. F10 and `akProfile` report cache and quality counters. Run `ak_vtprobe`, `tools/vtprobe/test_vt.py <editor> <player> --vulkan` and, with VK_EXT_headless_surface, `ak_vtprobe --surface`.

## S91–S94 GPU visibility and instancing

- Vulkan Deferred and Hybrid classify 64 instances per workgroup and compact up to 2048 per indirect batch. Opaque LOD0 meshlets use up to 64 vertices and 96 triangles. Incomplete partitions and workloads beyond the 2,097,152 meshlet-instance budget use whole sections. Shadows retain their full caster list.
- Up to 64 static single-LOD occluders seed a four-level Hi-Z pyramid from current alpha-tested depth. Player and Editor accept `--lod-error-px 0..8` (default 1.5, zero locks LOD0), `--no-hiz`, `--no-meshlets` and `--no-mdi`. Multi-draw requires both indirect features.
- `akProfile` reports instances, depth seeds, indirect calls and commands. The final captured frame includes LOD, rejection and visible triangle counts. Run the `ak_gpuprobe` target, then `ak_gpuprobe --vulkan` and `tools/gpuprobe/test_gpu.py <editor> <player> --vulkan`.

## S87–S90 DLM job system and frame scheduling

- Player and Editor accept `--workers 0..16`. Zero runs ECS and render kernels serially. The default pool starts on demand with four workers. Hierarchy jobs run by depth. Physics transforms and render packets commit in stable order.
- Windowed Vulkan Deferred and Hybrid use up to two independently fenced frame slots, bounded by `maxFramesInFlight`. Each slot owns its render targets and texture copies. AKARI and Film keep one slot for ordered history. Capture series prepare the next packet before waiting and download only the final image.
- `akProfile` adds worker, job, item, wave and ECS change counts. `framesInFlight` reports allocated slots. `prepareAheadNs` measures CPU preparation before the preceding fence wait. Run `ak_jobsprobe`, `tools/jobsprobe/test_jobs.py <editor> <player> --vulkan` and, with VK_EXT_headless_surface and timestamp support, `ak_jobsprobe --surface`.

## S83–S86 DLM profiler

- F12 toggles the profiler in Player and Editor. F10 cycles CPU, GPU and memory. F11 freezes capture for Left/Right inspection. In Editor, F9 captures four Vulkan Hybrid frames at 1280×720. Use `profile.vulkan N` for 1–240 frames, `profile.budget 16667` for a budget in µs and `profile.save trace.json` for export.
- Both hosts accept `--profiler` and `--profile trace.json`. Player accepts `--frame-budget-us N` and `--profile-frames N` with `--render` and `--profile` to repeat the final snapshot. Deferred and Hybrid reuse the device and temporal history. The panel shows warm percentiles from the second frame. The trace retains first-frame setup.
- Chrome Trace JSON includes `akProfile` v1, 240 samples and up to 8192 spans. CPU durations include labelled waits. GPU timestamps are relative to submission and unavailable results use null. Vulkan totals count tracked allocations. Host-visible and device-local bytes may overlap. Run `ak_profileprobe` and add `--vulkan` to `tools/profileprobe/test_profile.py` for render tests.

## S79–S82 DLM game loop and asynchronous levels

- Play and the player share level routing, background scene and media decoding, spawn-area streaming and activation between fixed steps. Preloading keeps simulation running. Blocking loads show progress and accept cancellation. Failed loads offer retry or return. Stop restores the original editor scene. Apply rejects a switched level.
- In a component use `ak_load_level(c,path)` or `ak_preload_level(c,path)` with a registered project path as UTF-8 bytes. Event kind 7 sends code 1 when ready, 2 on failure and 3 on cancellation. Use `ak_activate_level`, `ak_cancel_level`, `ak_restart_level`, `ak_next_level`, `ak_startup_level`, `ak_pause_game`, `ak_finish_game(c,won)`, `ak_quit_game` and `ak_time_scale(c,0.05..4.0)`. The first transition request wins per tick. Quit takes priority. Script ABI v1 and file formats are unchanged.
- Editor commands use `play.status` and `play.<action>`. Player diagnostics use `--flow-stats`, `--loading-frame file.bmp` and ordered `--at tick "action"` with load/preload followed by a path, activate, cancel, restart, next, startup, pause, resume, win, lose, retry or quit. Headless runs wait at tick boundaries for deterministic replay. Run `ak_flowprobe` for worker, Play, script, package, save and recovery tests.

## S75–S78 DLM standalone game builds

- Save the project and choose **Publish game** or use `ak_editor --project Game --windows Game/Build/Windows`. The native target uses `--publish`. Both accept `--runtime` and trusted `--scripts` modules. The editor commands are `project.publish` and `project.windows`. Rebuilds require an empty folder or an intact export of the same game.
- `python scripts/build_game.py Game --editor bin/ak_editor.exe --zip Game/Build/Game.zip` compiles project behaviours and packs verified files. CMake exposes `ak_game` with `-DAK_GAME_PROJECT=<project>`. Linux cross builds use `--windows --runtime ak_player.exe --windows-cc zig` or MinGW. Use `--dll-dir` to resolve private imports and repeat `--include-dll` for dynamically loaded DLLs.
- AKGAME01 schema 1 records the platform, startup level, level paths and file sizes and hashes. Unknown schemas require re-export. Keep the executable, manifest, AKPAK and native libraries together. Only run trusted builds. Checksums detect corruption and do not authenticate code.
- Use `ak_editor --verify-build <folder>` or the game's `--verify-game`, `--list-levels` and `--level Scenes/Other.akscene`. Profiles use LocalAppData or XDG data under AKENGINE/<game>. `--portable` selects adjacent UserData. Run `ak_publishprobe` for packaging, dependency, rollback and relocation checks.
- DLM 0.152.1 Linux tests and Win64 cross-linking passed. This Linux host lacks the Visual Studio 17 2022 generator, MSVC and a Windows desktop. Native Windows startup remains unverified.

## S71–S74 DLM input, gamepads, saves and settings

- Esc or Start opens the player menu. Tab or LB/RB changes pages. Enter or A captures a binding, Delete or X clears it, F10 or Y applies changes. Window size and renderer take effect on restart. Editor Play reads the same profile and keeps its F5–F8 shortcuts.
- Each of 22 actions has two keyboard/mouse bindings and a gamepad binding. Windows uses system XInput, Linux optionally loads SDL2. DLM v1 exposes `ak_control_name`, `ak_control_id`, `ak_action_pressed`, `ak_action_held`, `ak_save_slot` and `ak_load_slot`. Slot 0 holds the checkpoint, 1–5 are manual and 6 is quick save/load (F5/F9).
- `--user-dir` overrides UserData beside project settings or the package. AKUSER01 and AKSAVE01 use schema 1, little-endian lengths, checksum and atomic replacement with a last-good backup. Saves require the original scene bytes and fixed timestep. Unknown versions are rejected. `--save` still exports AKSCENE. Use `--save-game` / `--load-game` for files or `--save-slot` / `--load-slot` for numbered slots.
- Run `ak_playprobe` for input, menu, script and restore tests. The probe binary also accepts `--virtual-pad` on Linux with SDL2 virtual joystick support and no attached controllers.

## S67–S70 DLM particles, GPU VFX, decals and trails

- VFX edits 2D and 3D emitters, shape, forces, blend and four points per lifetime curve. Drag in the preview to orbit, use the wheel to zoom and scrub below the graph. Use F5 to follow moving trail sources. Decals project along local −Y. Scale XZ controls the footprint and Y controls depth. Image accepts a project texture on a dedicated projector.
- Vulkan Deferred and Hybrid run enhanced 3D emitters in compute with up to 4096 particles per emitter and 65536 per GPU batch. Alpha sorts within each emitter. Legacy and 2D emitters use CPU simulation. Use Backend CPU for comparison. Projectors use 16×9 tile lists and a texture level up to 256 px. Each trail retains up to 256 points.
- AKSCENE 26 adds optional `vfx`, `decal` and `trail` records. DLM v1 adds `ak_vfx_play`, `ak_vfx_stop` and `ak_vfx_clear_trail`. Run `ak_vfxprobe` and `python tools/vfxprobe/test_vfx.py <editor> <player> --vulkan`. Rebuild embedded SPIR-V with `python scripts/compile_vfx.py`.

## S63–S66 DLM NavMesh, agents and Behavior Tree

- NavMesh bakes Terrain, static box tops and authored surfaces in meters. Static colliders cut clearance. Use Surface, Block, Area or Ignore on individual objects. The scene shares one cell size, radius, height, step, slope and snap profile. Path previews the route to Target.
- Behavior attaches an agent. Click the type for the palette, select a parent and use + Child. Drag nodes, click an output and then a child to reparent, use Up and Down for sibling order. F5 shows active branches and blackboard values. MoveBy and Wander use the spawn position. Guard and Priority reevaluate each tick. Set Offset to the height of the pivot above the feet.
- AKSCENE 25 adds optional navigation, navsource, agent and task records. Trees allow 128 nodes, 32 levels and 16 numeric slots. Emit sends event kind 9 with the selected slot value and target peer. DLM v1 scripts can call `ak_ai_set`, `ak_ai_target` and `ak_ai_enable`. Run `ak_aiprobe`, `ak_scriptprobe` and `ak_player <scene> --headless --ticks 360 --stream-stats`.

## S59–S62 DLM audio, UI animation and Timeline

- Drop a project WAV onto the viewport or use `audio.add path.wav`. Mixer edits the selected source and six buses. F5 auditions live faders, Mute and Solo. F7 discards changes. The active camera listens in world meters. PCM 8/16/24/32 and float32 mono/stereo WAV at 8–192 kHz decode once per path, up to 256 MiB total. Output is stereo PCM16 at 48 kHz via WinMM or ALSA.
- Timeline uses seconds in the inspector. Click the track name to cycle, scrub to preview, edit Value or use + Key, drag a key to retime it. Curves describe the segment after a key. `timeline.key <track> <seconds> <value> [curve]` omits the value for Play and Stop. Event sends kind 8 with source, code and local seconds to the widget receiver or channel on the next script dispatch.
- AKSCENE 24 adds optional sound, bus, timeline and sorted per-entity key records in 1/48000 s units. Earlier scenes retain their formats. Scripts share the v1 output slots for `ak_audio_*`, `ak_mixer_gain` and `ak_timeline_*`. Run `ak_mediaprobe` and `ak_scriptprobe`. Use `ak_player game.akpak --ticks 60 --audio-out mix.wav --stream-stats` for offline verification.

## S55–S58 DLM game UI

- Game UI opens the screen-space designer. Create widgets in the toolbar, drag the eight handles, use Snap or switch aspect ratios. The inspector edits anchors, pivots, row/column/grid layout, ARGB colors, UTF-8 captions (Shift+Enter for a line break) and event bindings. Drag textures from Assets. F5 runs the HUD.
- AKSCENE 23 stores widgets and receiver handles. Earlier scenes retain their formats until UI is added. In DLM, event kind 5 activates a control, 6 reports optional hover/press/focus transitions, 7 reports text changes. Use `event.source`, `code` and `value`. Receiver 0 routes by channel. The v1 ABI shares eight output slots between messages and `ak_ui_set_*` calls, with nine UTF-8 bytes per text slot.
- Run `ak_uiprobe`, `ak_workspaceprobe` and `ak_scriptprobe`. Add `--vulkan` to `tools/uiprobe/test_ui.py <editor> <player>` to verify GPU pixels. Use `ak_player <scene> --ui-click <name> --ticks 1 --headless` for deterministic input.

## S51–S54 DLM workspace

- Drag a scene row onto a parent, Root or Assets. AKSCENE 22 stores parent handles and linked prefab paths. World transforms remain authoritative. Hierarchies reject cycles and depths above 256.
- Save a branch as a relative `.akprefab` under Assets. Apply writes the source, Revert reloads one instance and Unpack keeps the objects. Assets supports folder, type, sort, search, preview, Import and drops into the viewport or a compatible inspector field.
- Create with `ak_editor --new-project DIR`, reopen with `--project DIR`. AKPROJECT 1 lists scenes and startup alongside `project.aksettings`. Project Build writes `Build/game.akpak`. Run the startup scene with `ak_player game.akpak` or another registered level with `ak_player --pak game.akpak Scenes/Other.akscene`. Scripted builds still require `--scripts`.
- Run `ak_workspaceprobe` and `ak_scriptprobe` for pointer interactions, prefab references, project packaging and scripted transforms.

## S47–S50 DLM gameplay and editor debugging

- Place native functions named `Type_start`, `Type_fixed`, `Type_event`, `Type_after`, `Type_reload` or `Type_stop` in project modules under `game/`. Import `ak.script_api` and use the signature `(c: &mut AkScriptContext) -> Unit`. Run `python scripts/build_scripts.py <project> -o game.akdlm --watch` with DLM on PATH. Only load trusted native code via `--scripts game.akdlm` in either host.
- The Scripts panel attaches up to 32 distinct types per entity. AKSCENE 21 stores ordered bindings, channel, target, enabled flag and eight parameters. Older scenes keep their format. The 16 state values, four timers, pending messages and tick survive a successful reload. Reload handlers may only migrate state. A failed build, class check or migration keeps the active module.
- Fixed steps run start once, due timers, fixed callbacks, built-in gameplay and physics, message delivery and after callbacks. Event kinds 1–4 cover user messages, timers, gameplay and physics. Replies wait for the next step. At most 4,096 messages and 65,536 recipient visits are allowed per delivery. Stop runs in reverse order.
- Use F5 to play or pause, F6 to step, F7 to revert and F8 to apply. Tick, event and callback breakpoints pause at step boundaries. Click state values to edit on pause. Source locations point to handler declarations. Headless edits include `script.add`, `script.param`, `script.run`, `script.inspect`, `script.state`, `script.on`, `script.break_event`, `script.send`, `script.reload` and `view.scripts`.
- Ship the exported `.akpak` with its `.akpak.akdlm` and versioned DLL or SO. Pass that manifest explicitly to the player. Build the `ak_scriptprobe` target with Python 3 and both DLM hosts enabled. Linux integration and AKARI probes passed with DLM 0.152.1. Windows x64 cross-linking passed. Native Windows execution remains unverified.

## S44–S46 DLM cameras and post-processing

- TAA keeps the camera orientation and pixel coverage fixed for geometry, sky, picking and outlines. CPU and Vulkan smooth edges in the color pass and reproject history for moving objects and cameras. The Game profile can enable TAA during Play even if the scene stores zero history.
- `ak_workspaceprobe` and `ak_workspaceprobe --vulkan` compare terrain IDs with TAA off and across nine fresh TAA frames, then verify that a real camera rotation changes the mask. `ak_akariprobe` checks edge filtering, history rejection and projection stability.
- Software and Vulkan perspective views support SSR, TAA, focus and motion blur, metering, 3D LUTs, sharpening and adaptive resolution. Camera shots share the simulation clock across Play, player and export.
- AKSCENE 20 stores film controls, LUT samples and target references. Scenes without these records retain the previous format. See `docs/AK_Render_Foundation.md`.
- DLM 0.152.1 Linux builds, headless editor controls, scene and package comparisons, 67 regression renders and the extended `ak_akariprobe` passed. Mesa lavapipe passed Vulkan synchronization validation. Windows x64 editor and player cross-linked.
- Validate live swapchain resizing and frame pacing on Windows hardware. Screen reflections depend on visible geometry. Deforming surfaces skip rigid reprojection.

## AKARI lighting on the S43 DLM renderer

- The DLM runtime, software viewport and Post FX controls now share AKARI settings. Vulkan uses five compute pipelines, a bounded two-bank history and an HDR lighting resolve. DLM also implements the software path and optional scene voxel transport.
- The integration touches the renderer and scene modules in `engine/dlm/ak`, the editor, player, GLSL and embedded SPIR-V, and adds `scripts/compile_akari.py` and the `ak_akariprobe` CMake target. See [the rendering contract](docs/AK_Render_Foundation.md#akari-in-the-dlm-renderer).
- Verified with DLM 0.152.1 on Linux and Mesa lavapipe. Editor, player and asset compiler built. The AKARI probe and six legacy command, editor, render, RHI and Vulkan probes passed. Disabled captures matched S43 on the test scene. The editor package round-trip preserved custom lighting settings.
- Windows x64 player and editor cross-linked. Native Visual Studio and physical GPU testing remain open. Check frame time, disocclusion and transparent edges on Windows before accepting performance or image quality.

## Historical C++ state

## Current repository baseline

- Root project: `AKEngine`
- Primary local path used by the operator: `D:\AKENGINE`
- Build system: CMake
- Primary compiler/generator: Visual Studio 17 2022 / MSVC
- Alternate local generator: Ninja with MSVC environment
- Language target: C++20/23 style, current CMake requires `cxx_std_20`
- Current project version in `CMakeLists.txt`: `10.8.0`
- Latest functional patch present in this archive: post-v10.8 one-file editorui Scene View yaw/navigation no-op hardening, command-palette overflow hardening, and panel-search validation patches after `v10.8 - Inspector Component Editing Expansion`

## Primary build commands

```powershell
cmake --preset windows-vs-debug
cmake --build --preset windows-vs-debug
```

Optional Ninja/MSVC path:

```powershell
cmake --preset windows-ninja-debug
cmake --build --preset windows-ninja-debug
```

Expected Visual Studio debug binaries:

```text
build/windows-vs-debug/bin/Debug/ak_editor.exe
build/windows-vs-debug/bin/Debug/ak_player.exe
build/windows-vs-debug/bin/Debug/ak_assetc.exe
```

## Important architectural decisions

- Windows-first, Vulkan-first later, C++/CMake/MSVC stack.
- Editor UX may be inspired by Unity, but implementation must stay custom and architecture-specific.
- World units: meters, seconds, kilograms.
- Angles: radians internally; degrees at UI/tool boundaries.
- World space: right-handed, Y-up.
- Large World Coordinates: world cell `int64` + local `double` position.
- Renderer precision policy: camera-relative rendering and reversed-Z.
- Simulation policy: fixed tick, `uint64` counters, double real time; do not use absolute float time.
- Entity/resource lifetime: generational handles; deferred release for resources.
- Persistent asset references: stable `AssetGuid`, not raw source paths.
- File formats: magic/version/schema/migration policy.
- Saves/writes: atomic write policy where possible.
- Future physics: deterministic CPU gameplay physics first; GPU acceleration later for massive particles/fluids/cloth/voxel/debris.

## Current high-level module map

```text
engine/core            — version, logging, result-style primitives, base contracts
engine/platform        — platform/window bridge
engine/math            — vector/quaternion/matrix/geometry math
engine/ecs             — entity/component foundation
engine/scene           — scene components and scene serialization path
engine/assets          — asset database contracts
engine/package         — AKPAK package foundation
engine/vfs             — loose/package virtual file access
engine/streaming       — budgeted asset streaming
engine/world           — Large World Coordinates
engine/worldtopology   — planar/planet/toroidal topology policies
engine/worldpartition  — streaming cell foundation
engine/settings        — units/coordinate/runtime policies
engine/serialization   — versioned schema/key-value document foundation
engine/resources       — generation handles and resource manager
engine/render          — render policy and RenderGraph descriptors
engine/rhi             — Vulkan/RHI runtime foundations
engine/editorui        — editor runtime models, commands, panels, Scene View, gizmos
engine/physics         — native physics foundations
engine/destruction     — CSG destruction bridge into physics/bounds/resources/world partition
engine/csg             — primitive/mesh CSG boolean foundation
engine/remesh          — voxel surface extraction foundation
engine/debugdraw       — debug visualization runtime
engine/projectile      — projectile/ballistics/voxel damage path
engine/vehicle         — vehicle physics foundation
engine/character       — character controller foundation
engine/ragdoll         — animation/physics bridge foundation
engine/softbody        — cloth/softbody XPBD foundation
engine/fluid           — fluid/buoyancy foundation
engine/forcefield      — force-field/area effects
engine/pointcloud      — point cloud import/runtime/out-of-core foundations
engine/ntc             — neural texture compression policy foundation
```

## Latest editor state

The editor currently has a GDI shell/preview bridge, not a final Vulkan/ImGui viewport. This is expected.

Recently completed editor runtime layers:

- v10.1 menu/toolbar runtime.
- v10.2 transform gizmo runtime foundation.
- v10.3 translate/rotate/scale transform tools.
- v10.4 world/local transform space.
- v10.5 Scene View 2D/3D runtime foundation.
- v10.6 Scene View camera navigation and picking hardening.
- v10.7 Scene View overlay and orientation widget runtime foundation.
- v10.8 Inspector component editing expansion.
- Post-v10.8 one-file hardening: Inspector property editing validation/live-preview/cancel correctness, command-palette property edit rejection, selection no-op/large-delta/scroll overflow handling, hierarchy/asset selection Inspector revision propagation, Scene View camera sanitizer/mode/focus coordinate/navigation/yaw robustness, Asset Browser selection/inspector/search synchronization, panel-model validation/search diagnostics, and editor scroll clipping/range/thumb/wheel overflow robustness.

Current Scene View behavior direction:

- 2D mode: orthographic/top-down style editing path.
- 3D mode: perspective camera contract, focus-preserving orbit/pan/dolly, axis snaps, and GDI perspective-grid preview bridge.
- Scene View overlay state now exposes backend-neutral controls for 2D/3D mode, snap, transform tool/space, focus/frame/reset, and X/Y/Z orientation-axis hit-tests.
- Transform tools and spaces are represented in runtime/editorui state, not only hardcoded in the window code.

Current Inspector runtime direction:

- Inspector property descriptors now cover Transform, World Position, Camera, Light, Mesh, Bounds, and Destructible component groups in the backend-neutral panel model.
- Numeric properties can expose min/max ranges and step metadata for deterministic editor widgets.
- Property editing validation covers finite numeric values, camera FOV range clamping, undo-per-commit behavior, cancel restore, and proxy rebuild requests.
- Recent one-file fixes tightened integer validation order, reversed min/max range handling, integer supported-range rejection, and live-preview revision increments only when a property value actually changes.
- Recent cancel-edit hardening now restores inspector/frame revisions only when the original value actually changes the property.
- Recent Scene View camera sanitization now keeps the near plane below the maximum far-plane relationship and preserves equality at the minimum far/near separation.
- Recent Scene View camera mode sanitization now restores invalid camera modes to 2D before enforcing the matching projection contract.
- Recent Scene View mode input hardening now clamps invalid requested mode inputs to 2D before switching projection/camera contracts.
- Recent Scene View focus placement hardening now clamps camera focus and derived camera position coordinates through the same camera-coordinate bounds used by sanitizer paths.
- Recent Scene View navigation hardening now suppresses no-op focus/2D zoom change reporting, ignores 2D zoom input when the viewport is unusable, and keeps orthographic ray origins inside the camera coordinate policy.
- Recent Scene View focus/frame hardening now rejects non-finite and out-of-camera-range bounds/focus coordinates instead of accepting every finite value.
- Recent Scene View ray/navigation hardening now clamps orthographic ray origins, 2D pan/zoom centers, 3D pan focus/position offsets, and dolly positions through the camera-coordinate policy.
- Recent Scene View navigation revision hardening now reports pan/orbit/dolly changes only when the navigation pose actually changes after clamping.
- Recent Scene View overlay hardening now uses saturating coordinate offsets for toolbar/orientation controls near extreme viewport coordinates.
- Recent Scene View wheel hardening now clamps very large wheel deltas before applying 2D zoom or 3D dolly movement.
- Recent Scene View axis snap hardening now suppresses camera revision increments when snapping leaves the mode/projection/navigation pose unchanged.
- Recent Scene View camera sanitization now normalizes yaw angles instead of allowing large accumulated yaw values through the sanitizer.
- Recent Asset Browser interaction hardening now normalizes `asset:` stable IDs before lookup and rejects empty asset IDs/empty item GUIDs.
- Recent Asset Browser search hardening now skips assets with empty GUIDs when building panel search records.
- Recent Asset Browser selection hardening now refreshes Inspector selection state when an asset is selected.
- Recent panel-model validation hardening now fails diagnostics for empty or duplicate property paths and invalid Asset Browser selected indexes, and panel search indexing now skips properties with empty paths.
- Recent hierarchy and Asset Browser selection hardening now increments Inspector panel revision when selection state is refreshed for selected scene entities or assets, while suppressing hierarchy/asset model revisions when the selected flags/index do not change.
- Recent command-palette property edit hardening now reports rejected setting/property edit results instead of marking the model dirty for missing or read-only properties.
- Recent command-palette selection hardening now suppresses palette/model revisions when moving selection by a zero-result delta or large wrapped delta keeps the same selected result, and now uses saturating arithmetic for selected-row visibility, total content height, move deltas, and wheel scroll deltas.
- Recent property commit hardening now avoids dirty flags, proxy rebuild requests, panel revisions, and search rebuilds when a committed value is unchanged.
- Recent editor scroll hardening now increments scroll revision when metrics change even if the clamped offset stays the same, normalizes negative content/viewport metrics before clamping/thumb layout, propagates invalid clip-stack state, clamps tiny scrollbar tracks to a track-sized minimum thumb, and saturates clip rectangle ends/spans, virtual list/grid content pixels, range counts, item visibility math, ceil division, wheel deltas, and scrollbar thumb coordinates.

## Current generated/cache state

This archive may contain `.akcache/` and `build/` directories. Treat them as local generated state, not source of truth. Codex should not edit these directories unless a task explicitly targets generated artifacts.

## Latest patch summary

Patch: `post-v10.8 - architecture/state sync after latest five one-file Scene View yaw/navigation, command-palette bounds, and panel-search hardening commits`.

Changed files:

```text
ENGINE_STATE.md
```

Intent:

```text
Synchronize the repository state file with the latest five one-file Scene View yaw/navigation, command-palette bounds, and panel-search hardening commits without changing production code, CMake, docs, probes, tests, generated output, or zip artifacts.
Record the changed subsystems, risks, intentionally skipped docs/probes, and next small patch candidates.
```

Public API / format changes:

```text
None in this architecture/state sync patch.
The reviewed commits only touched editor runtime implementation files, with no observed serialized format, scene format, command ID, CMake target, or asset contract changes in the inspected stats/diffs.
```

Verification result:

```text
AGENTS.md -> read
ENGINE_STATE.md -> read
QUALITY_GATE.md -> read
ENGINE_ROADMAP.md -> intentionally skipped by operator constraint: architecture sync only, use git history first, review only last five commits
tasks/NEXT_PATCH.md -> intentionally skipped by operator constraint: architecture sync only, use git history first, review only last five commits
nearby docs and CMake context reads -> intentionally skipped by operator constraint: architecture sync only, use git history first, review only last five commits, no docs/CMake work
git status --short -> clean before patch
git log --oneline -5 -> reviewed d0a310c, 41ab4b3, 41e9186, 6e61dda, 8a9f68a
git show --stat --oneline -5 -> reviewed; all five commits were one-file editorui implementation patches
git show --patch --stat --unified=60 d0a310c -- engine/editorui/src/EditorSceneView.cpp -> reviewed
git show --patch --stat --unified=60 41ab4b3 -- engine/editorui/src/EditorSceneView.cpp -> reviewed
git show --patch --stat --unified=60 41e9186 -- engine/editorui/src/EditorPanelModels.cpp -> reviewed
git show --patch --stat --unified=60 6e61dda -- engine/editorui/src/EditorCommandPalette.cpp -> reviewed
git show --patch --stat --unified=60 8a9f68a -- engine/editorui/src/EditorSceneView.cpp -> reviewed
git diff --stat -> ENGINE_STATE.md only, 1 file changed, 34 insertions, 30 deletions
git diff --check -> passed; Git warned that LF will be replaced by CRLF the next time Git touches ENGINE_STATE.md
git status --short after patch -> `M ENGINE_STATE.md` only
cmake configure/build -> intentionally skipped by operator constraint: architecture sync only, edit only ENGINE_STATE.md, no code
probes/tests -> intentionally skipped by operator constraint: no probes, no tests
docs update -> intentionally skipped by operator constraint: do not edit docs/
zip readability test -> intentionally skipped by operator constraint: do not create zip archives
```

Next recommended step:

```text
Prefer one more narrow editorui verification or behavior patch before a broader feature if verification finds gaps.
Best one-file candidates:
1. EditorSceneView.cpp: verify whether `FrameEditorSceneViewCamera` should suppress revisions when framing resolves to the same sanitized camera pose.
2. EditorSceneView.cpp: review orbit and sanitizer yaw normalization together so equivalent yaw values do not cause unnecessary revision churn.
3. EditorCommandPalette.cpp: verify scrollbar/thumb and visible-row behavior under saturated result counts and large wheel deltas.
4. EditorPanelModels.cpp: expose named diagnostics for skipped empty property paths, duplicate property paths, and invalid selected indexes instead of only aggregate failure.
5. Otherwise continue with v10.9 - Asset Browser thumbnails and import status model, but only as a normal feature patch with docs/probes/CMake policy restored.
```

## Post-v10.8 architecture sync notes

Reviewed commits:

```text
d0a310c Patch: Scene View yaw sanitizer normalization
41ab4b3 Patch: Scene View axis snap no-op revision suppression
41e9186 Patch: Panel search skips empty property paths
6e61dda Patch: Command palette saturated selection and scroll bounds
8a9f68a Patch: Scene View wheel delta clamping
```

Changed subsystems:

```text
engine/editorui Scene View camera sanitization, yaw normalization, wheel zoom/dolly clamping, axis snap pose comparison, and navigation revision reporting
engine/editorui Command Palette selected-row visibility, total content height, move-delta, and wheel-scroll overflow handling
engine/editorui Panel model search indexing for empty property paths, alongside existing property-path diagnostics
```

Architectural risks noticed:

```text
The last five patches were implementation-only and one-file, so docs/probe coverage is intentionally skipped in this sync until the operator lifts the no-docs/no-probes/no-tests constraint.
Scene View yaw sanitization now normalizes angles; callers should not depend on persistent accumulated yaw outside the normalized representation.
Scene View wheel input now clamps very large deltas; high-resolution or batched wheel devices should be verified later against intended zoom/dolly responsiveness.
Scene View axis snapping now suppresses revisions when the navigation pose is unchanged; callers should treat revision changes as state changes, not input acknowledgements.
Command Palette arithmetic now saturates selected-row and content-height calculations; extremely large result sets should still be checked for coherent scrollbar and visible-row behavior when probes are allowed again.
Panel search now skips properties with empty paths; this avoids invalid search IDs, but malformed descriptors become undiscoverable rather than surfaced through the search index itself.
Docs, probes, tests, production code, CMake, and zip artifacts are intentionally skipped by operator instruction for this architecture sync.
```

## Checks that were expected around v10.8

The latest patch reported these checks in the available environment:

```text
ak_editorpropertyprobe
ak_editorpanelprobe
ak_commandprobe
ak_editormenutoolbarprobe
ak_editorcommandstateprobe
ak_editor target build
zip readability test
```

Windows/MSVC verification should still be run on the operator machine after local changes:

```powershell
cmake --preset windows-vs-debug
cmake --build --preset windows-vs-debug

.\build\windows-vs-debug\bin\Debug\ak_editorsceneviewprobe.exe
.\build\windows-vs-debug\bin\Debug\ak_editorpropertyprobe.exe
.\build\windows-vs-debug\bin\Debug\ak_editorpanelprobe.exe
.\build\windows-vs-debug\bin\Debug\ak_editortransformgizmoprobe.exe
.\build\windows-vs-debug\bin\Debug\ak_editormenutoolbarprobe.exe
.\build\windows-vs-debug\bin\Debug\ak_editorcommandstateprobe.exe
.\build\windows-vs-debug\bin\Debug\ak_commandprobe.exe
.\build\windows-vs-debug\bin\Debug\ak_editor.exe
```

## Historical documentation mismatch at v10.8

`README.md` still describes an older v5.0/vehicle-stage baseline. Do not rely on it as the current state authority until it is updated. Use this file, `ENGINE_ROADMAP.md`, the CMake project version, and the module docs under `docs/`.

## Historical patch candidates at v10.8

The strongest next step is likely one of:

1. `v10.9 - Asset Browser thumbnails and import status model`.
2. `v11.0 - Editor/runtime Vulkan viewport bridge hardening`.
3. `v11.1 - Inspector scene bridge for ECS-backed property application`.

The asset browser work shipped in EDITOR 8. Follow [the current task](tasks/NEXT_PATCH.md) for the DLM engine.

## State update protocol

Every Codex patch should append or update:

- patch title/version;
- changed files;
- public API/format changes;
- checks run and their exact result;
- checks skipped and the exact reason;
- next recommended step.

Do not remove historical decisions unless they were superseded by a committed migration.
