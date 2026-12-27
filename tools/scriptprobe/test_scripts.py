"""Integration tests for the DLM module builder and both AKENGINE hosts."""
import argparse
from pathlib import Path
import subprocess
import sys
import tempfile
import wave

HERE = Path(__file__).resolve().parent
BUILDER = HERE.parents[1] / "scripts/build_scripts.py"
SCENE = (HERE / "Smoke.akscene").read_text(encoding="utf-8")


def run(*cmd, error=None):
    result = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=120)
    log = result.stdout.decode("utf-8", "replace")
    if (error is None and result.returncode != 0) or (error is not None and
            (result.returncode != 1 or error not in log)):
        raise RuntimeError(f"{cmd} returned {result.returncode}\n{log}")
    return log


def require(value, message):
    if not value:
        raise AssertionError(message)


def verify(args, work):
    project = work / "project"
    code = project / "game/logic.dlm"
    code.parent.mkdir(parents=True)
    source = (HERE / "game/logic.dlm").read_text(encoding="utf-8")
    module = work / "logic.akdlm"
    compiler = [sys.executable, BUILDER, project, "-o", module, "--dlm", args.dlm, "--lib", args.lib]

    if args.windows_cc:
        compiler.extend(["--windows-cc", args.windows_cc])

    def build(tag, text):
        code.write_text(text, encoding="utf-8")
        run(*compiler)
        dest = work / tag
        dest.write_bytes(module.read_bytes())
        return dest

    initial = build("initial", source)
    code.write_text(source + "\nnative { fn Broken_fixed( }", encoding="utf-8")
    run(*compiler, error="CompileError")
    require(initial.read_bytes() == module.read_bytes() and Path(f"{module}.error").stat().st_size,
            "A compiler error replaced the live module or lost diagnostics")
    missing = build("missing", source.replace("Watch_", "Omitted_"))
    rejected = build("rejected", source.replace("    fn Watch_after",
                     "    fn Watch_reload(c: &mut AkScriptContext) -> Unit { ak_fail(c,91); }\n    fn Watch_after"))
    # Reload an ABI 1 module into a mixed ABI 2 module without losing timers or state.
    updated = build("updated", source.replace("c.state[0]+1.0", "c.state[0]+2.0").replace(
        "fn Motor_reload(c: &mut AkScriptContext) -> Unit {",
        "fn Motor_reload(c: &mut AkScriptContext, world: &AkScriptWorld) -> Unit {"
        " if !ak_world_get(world,c.entity).valid { ak_fail(c,92); }"))
    module.write_bytes(initial.read_bytes())
    require(not Path(f"{module}.error").exists(), "Stale compiler error")
    base = work / "empty.akscene"
    base.write_text(SCENE, encoding="utf-8")
    scene = work / "scene.akscene"
    package = work / "build.akpak"
    editor = work / "editor.akscene"
    player = work / "player.akscene"

    def edit(path, *commands, save=None, export=None, error=None):
        cmd = [args.editor, path, "--scripts", module, "--headless"]
        for line in commands:
            cmd.extend(["--edit", line])
        if save:
            cmd.extend(["--save", save])
        if export:
            cmd.extend(["--export", export])
        return run(*cmd, error=error)

    edit(base, "select Box", "script.add Motor", "script.param 0 6", "script.target 3", "script.channel 4",
         "script.add Watch", "script.channel 4", "script.up", "script.down", "script.remove",
         "edit.undo", "edit.redo", "edit.undo", save=scene, export=package)
    if args.prebuilt:
        # Keep the published manifest read-only. The probe later swaps a
        # different local manifest to exercise rejected and successful reloads.
        manifest = Path(args.prebuilt).resolve()
        run(args.editor, scene, "--headless", "--scripts", manifest,
            "--edit", "simulate 60", "--save", editor)
        stats = run(args.player, scene, "--headless", "--ticks", "60", "--scripts", manifest,
                    "--save", player, "--stream-stats")
        require("components=2" in stats and "delivered=33" in stats and "traces=120" in stats and
                player.read_bytes() == editor.read_bytes(), "Prebuilt module differs between Editor and Player")
        print("Prebuilt module, 60 ticks, Editor and Player matched:", manifest.read_text().strip())

    previous = package.read_bytes()
    marker = Path(f"{module}.error")
    marker.write_text("invalid script", encoding="utf-8")
    edit(scene, "select Box", "script.param 0 999", export=package, error="Fix script build errors")
    require(package.read_bytes() == previous, "Broken scripts corrupted package")
    marker.unlink()
    edit(scene, export=package)
    data = scene.read_text(encoding="utf-8")
    require(data.startswith("AKSCENE 21\n") and data.count("behaviour ") == 2 and
            "behaviour 2 1 Motor 1 4 3 1 6 " in data, "Invalid component round trip")
    run(args.probe, scene, module, missing, rejected, updated)
    module.write_bytes(initial.read_bytes())
    run(args.player, scene, "--headless", error="--scripts")
    run(args.player, package, "--headless", error="--scripts")
    edit(scene, "simulate 60", save=editor)
    for path, manifest in ((scene, module), (package, f"{package}.akdlm")):
        stats = run(args.player, path, "--headless", "--ticks", "60", "--scripts", manifest,
                    "--save", player, "--stream-stats")
        require("components=2" in stats and "delivered=33" in stats and "traces=120" in stats and
                player.read_bytes() == editor.read_bytes(), "Player, editor and export diverged")
    # Motor.fixed and Watch.after share one entity. The 57th tick ends an
    # eight-tick update interval, so both modes must cover the same distance.
    lod, checkpoint = work / "lod.akscene", work / "lod.aksave"
    for mode, traces, executed in (("ai", 114, 0), ("all", 16, 8)):
        edit(scene, f"sim.lod {mode} 1 2 3 0.25 2 4 8 64 1 4", save=lod)
        edit(lod, "simulate 57", save=editor)
        stats = run(args.player, lod, "--headless", "--scripts", module, "--ticks", "57",
                    "--save", player, "--stream-stats")
        box = next(line.split() for line in player.read_text(encoding="utf-8").splitlines() if '"Box"' in line)
        require(f"traces={traces} " in stats and f"simLodExecuted={executed} " in stats and "delivered=32 " in stats
                and abs(float(box[4]) - 5.7) < 0.0001 and float(box[5]) == 1 and player.read_bytes() == editor.read_bytes(),
                f"SIM1 {mode} changed script delta, fixed-clock events or editor parity: {stats}")
    # Save four ticks into the pending delta. The broadcast, reply and two
    # timer firings have already been delivered before the next update.
    stats = run(args.player, lod, "--headless", "--scripts", module, "--ticks", "5",
                "--save-game", checkpoint, "--stream-stats")
    require("traces=2 " in stats and "delivered=6 " in stats, "SIM1 delayed script messages or timers")
    stats = run(args.player, lod, "--headless", "--scripts", module, "--ticks", "52",
                "--load-game", checkpoint, "--save", player, "--stream-stats")
    require("traces=14 " in stats and "delivered=26 " in stats and "simLodTick=57 " in stats
            and "simLodExecuted=8 " in stats and player.read_bytes() == editor.read_bytes(),
            "SIM1 lost script delta, deadline or timer phase across a checkpoint")
    hud = work / "hud.akscene"
    build_hud = work / "hud.akpak"
    edit(base, "ui.canvas Game", "ui.text State", "ui.button Start", "ui.set code 47", "ui.set receiver Box",
         "select Box", "script.add Hud", "script.target 5", save=hud, export=build_hud)
    edit(hud, "ui.click Start", "script.step", "script.apply", save=editor)
    require('"Игра запущена"' in editor.read_text(encoding="utf-8"), "Missing multi-slot UTF-8 reply")
    for path, manifest in ((hud, module), (build_hud, f"{build_hud}.akdlm")):
        stats = run(args.player, path, "--scripts", manifest, "--headless", "--ui-click", "Start",
                    "--ticks", "1", "--save", player, "--stream-stats")
        require("delivered=1" in stats and "traces=1" in stats and editor.read_bytes() == player.read_bytes(),
                "Editor and player dispatched different UI events")
        run(args.player, player, "--headless", "--scripts", manifest, "--ui-click", "Start", error="UI click")
    ai, ai_pack = work / "ai.akscene", work / "ai.akpak"
    edit(hud, "select Box", "ai.add", "bt.add 1 Emit 91", "bt.set 2 Slot 3", save=ai, export=ai_pack)
    edit(ai, "simulate 6", save=editor)
    for path, manifest in ((ai, module), (ai_pack, f"{ai_pack}.akdlm")):
        stats = run(args.player, path, "--scripts", manifest, "--headless", "--ticks", "6",
                    "--save", player, "--stream-stats")
        require("btEvents=2 " in stats and "delivered=2 " in stats and '"AI ready"' in player.read_text(encoding="utf-8")
                and editor.read_bytes() == player.read_bytes(), "Behavior Tree event, blackboard, target or disable command failed")
    cue, packed, mix = work / "cue.akscene", work / "cue.akpak", work / "mix.wav"
    with wave.open(str(work / "ping.wav"), "wb") as w:
        w.setparams((1, 2, 48000, 0, "NONE", "NONE"))
        w.writeframes(bytes([0, 64]) * 1600)
    run(args.editor, hud, "--scripts", module, "--assets", work, "--headless", "--edit", "select Start",
        "--edit", "audio.add ping.wav", "--edit", "audio.set auto off", "--edit", "timeline.key Event 0 81",
        "--save", cue, "--export", packed)
    for path, manifest in ((cue, module), (packed, f"{packed}.akdlm")):
        extra = ["--assets", work] if path == cue else []
        stats = run(args.player, path, *extra, "--scripts", manifest, "--ticks", "1",
                    "--save", player, "--stream-stats", "--audio-out", mix)
        require("delivered=1" in stats and "starts=1" in stats and '"Cue"' in player.read_text(encoding="utf-8"),
                "Timeline event or mixed UI/audio script output was lost")
        with wave.open(str(mix), "rb") as w:
            w.setpos(400)
            require(w.readframes(1) == bytes([0, 16, 0, 16]), "Script gain, bus gain or PCM routing mismatch")
    managed = work / "Managed"
    run(args.editor, "--new-project", managed, "--headless")
    linked = managed / "Scenes/Group.akscene"
    edit(scene, "select Floor", "parent Box", save=linked)
    run(args.editor, "--project", managed, "--scripts", module, "--headless",
        "--edit", "project.add Scenes/Group.akscene", "--edit", "project.build")
    bundle = managed / "Build/game.akpak"
    edit(linked, "simulate 60", save=editor)
    run(args.player, "--pak", bundle, "Scenes/Group.akscene", "--scripts", f"{bundle}.akdlm",
        "--headless", "--ticks", "60", "--save", player)
    transforms = [row.split() for row in player.read_text(encoding="utf-8").splitlines() if row.startswith("entity ")]
    require(player.read_bytes() == editor.read_bytes() and abs(float(transforms[2][4]) - 6) < 0.0001,
            "Script motion did not propagate to the child across editor and project package")
    edit(scene, "script.break 3", "script.run 40", "script.apply", save=editor)
    edit(scene, "script.break_event 33", "script.run 40", "script.apply", save=player)
    require(player.read_bytes() == editor.read_bytes(), "Timer breakpoint missed")
    edit(scene, "script.step", "script.reload", "script.run 2", "script.apply", save=player)
    require(player.read_bytes() == editor.read_bytes(), "Step and run diverged")
    edit(scene, "script.play", "script.inspect 1", "script.on event", "script.run 30", "script.apply", save=editor)
    edit(scene, "script.step", "script.apply", save=player)
    require(player.read_bytes() == editor.read_bytes(), "Callback breakpoint missed")
    edit(scene, "script.step", "script.inspect 1", "script.state 0 42", "script.step", "script.apply", save=editor)
    edit(scene, "script.step", "script.inspect 1", "script.state 0 nan", error="")
    edit(scene, "script.step", "script.inspect 1", "script.state 16 42", error="")
    edit(scene, "script.step", "script.inspect 3", error="")
    edit(scene, "script.play", "script.state 0 42", error="")
    edit(scene, "script.play", "script.inspect 2", "script.on fixed", error="")
    edit(scene, "script.step", save=player)
    require(scene.read_bytes() == player.read_bytes(), "Save during Play leaked simulation changes")
    edit(scene, "script.step", export=package, error="Stop or apply")
    edit(scene, "select Box", "set script spin", "simulate 3", save=editor)
    box = next(line for line in editor.read_text(encoding="utf-8").splitlines() if '"Box"' in line)
    require(float(box.split()[4]) > 0 and float(box.split()[8]) > 0, "Built-in and DLM script did not coexist")
    edit(scene, "script.step", "script.send 4 22 1", "script.step", "script.stop", save=editor)
    require(scene.read_bytes() == editor.read_bytes(), "Stop modified the edit world")
    edit(scene, "select Box", "script.enabled 0", "script.select Watch", "script.enabled 0", save=editor)
    run(args.player, editor, "--headless", "--ticks", "1")
    edit(scene, "select Box", "script.target 2", "edit.duplicate_selection", save=editor)
    require("behaviour 4 1 Motor 1 4 4 1 " in editor.read_text(encoding="utf-8"), "Self-target not remapped")
    edit(scene, "select Floor", "scene.delete_selection", save=editor)
    require("behaviour 2 1 Motor 1 4 0 0 " in editor.read_text(encoding="utf-8"), "Dangling target")
    for bad in ("script.add Motor", "script.add ../Bad", "script.channel 256", "script.target 99",
                "script.param 8 1", "script.param 1 nan", "script.param 1 2 3"):
        edit(scene, "select Box", bad, error="")
    for value, error in ((1, "code=73"), (2, "code=-27"), (3, "code=-2")):
        edit(scene, "select Box", f"script.param 7 {value}", save=editor)
        fault = run(args.player, editor, "--headless", "--scripts", module, "--ticks", "1", error=error)
        fixed_line = source[:source.index("fn Motor_fixed")].count("\n") + 1
        require(f"game/logic.dlm:{fixed_line} " in fault, "Missing source location")
    for bad in (data.replace("Motor 1 4", "Motor 1 256"), data.replace("Watch", "Motor"),
                data.replace("Motor 1 4 3 1", "Motor 1 4 3 9"), data.replace("Watch", "../Watch")):
        editor.write_text(bad, encoding="utf-8")
        run(args.player, editor, "--headless", "--scripts", module, error="Scene")
    edit(base, "select Box", "set body.type dynamic", "set body.shape box", "script.add Watch",
         "select Floor", "set body.type static", "set body.shape box", save=editor)
    stats = run(args.player, editor, "--headless", "--scripts", module, "--ticks", "1",
                "--stream-stats", "--save", player)
    box = next(line for line in player.read_text(encoding="utf-8").splitlines() if '"Box"' in line)
    require("delivered=1" in stats and float(box.split()[6]) == 2, "Physics event not delivered")
    # Both hosts must see the same immediate physics snapshot. The scene is also run from a package.
    build("world", source + """
native {
    fn Sensor_start(c: &mut AkScriptContext, world: &AkScriptWorld) -> Unit {
        let box: AkObjectInfo = ak_world_find(world,utf8_bytes("Box"),0);
        let stale: AkObjectInfo = ak_world_get(world,AkScriptRef(box.entity.index,99));
        let camera: AkObjectInfo = ak_world_match(world,4,utf8_bytes("Sensor"),0);
        let behaviour: AkBehaviourInfo = ak_world_behaviour(world,camera.entity,utf8_bytes("Sensor"));
        let missing: AkBehaviourInfo = ak_world_behaviour(world,box.entity,utf8_bytes("Sensor"));
        if !camera.valid || camera.entity.index != c.entity.index || !behaviour.valid || !behaviour.enabled ||
            behaviour.target.index != box.entity.index || behaviour.params[2] != 42.0 || missing.valid ||
            ak_world_match(world,4,utf8_bytes(""),camera.next).valid { ak_fail(c,94); }
        let parent: AkObjectInfo = ak_world_child(world,zero<AkScriptRef>(),0);
        let origin: AkVec3 = AkVec3(0.0,-1.0,0.0);
        let travel: AkVec3 = AkVec3(0.0,0.0,8.0);
        let filter: AkQueryFilter = ak_query_filter(world);
        let ray: AkQueryHit = ak_raycast(world,origin,travel,filter);
        let sphere: AkQueryHit = ak_sphere_cast(world,origin,travel,0.25,filter);
        let area: AkQueryHit = ak_overlap_sphere(world,box.position,0.1,filter,0);
        let extra: AkQueryHit = ak_overlap_sphere(world,box.position,0.1,filter,area.next);
        if !box.valid || !box.body_enabled || stale.valid || parent.entity.index != c.entity.index ||
            !ray.hit || ray.entity.index != box.entity.index || abs(ray.distance-3.5) > 0.001 ||
            ray.normal.z > -0.999 || !sphere.hit || abs(sphere.distance-3.25) > 0.001 ||
            !area.hit || area.entity.index != box.entity.index || extra.hit { ak_fail(c,93); }
        ak_move(c,AkVec3(ray.distance,0.0,0.0));
        ak_trace(c,77,cast<F64>(sphere.distance));
    }
}
""")
    edit(base, "select Box", "set body.type static", "set body.shape box", "select Eye",
         "script.add Sensor", "script.target 2", "script.param 2 42", save=scene, export=package)
    edit(scene, "simulate 2", save=editor)
    for path, manifest in ((scene, module), (package, f"{package}.akdlm")):
        stats = run(args.player, path, "--headless", "--ticks", "2", "--scripts", manifest,
                    "--save", player, "--stream-stats")
        eye = next(line for line in player.read_text(encoding="utf-8").splitlines() if '"Eye"' in line)
        require(float(eye.split()[4]) == 3.5 and "traces=1" in stats and player.read_bytes() == editor.read_bytes(),
                "World query, module or package mismatch")
    # GAME2 uses one slot to exercise capacity, suspension, generation reuse and restoration.
    build("pools", source + """
native {
    fn Particle_start(c: &mut AkScriptContext) -> Unit {
        if c.entity.index != 4 || c.state[0] != 0.0 || c.target.index != 4 ||
            c.target.generation != c.entity.generation { ak_fail(c,101); }
        c.state[0] = 1.0;
        let generation: F64 = cast<F64>(c.entity.generation); ak_trace(c,81,generation);
    }

    fn Particle_stop(c: &mut AkScriptContext) -> Unit {
        if c.state[0] != 1.0 { ak_fail(c,102); }
    }

    fn Factory_start(c: &mut AkScriptContext, world: &AkScriptWorld) -> Unit {
        let p: AkScriptRef = c.target;
        if !ak_world_get(world,p).valid || ak_world_active(world,p) ||
            ak_world_find(world,utf8_bytes("Box #1"),0).valid { ak_fail(c,103); }
        ak_spawn(c,p,AkVec3(3.0,2.0,-1.0),11);
        ak_spawn(c,p,zero<AkVec3>(),12);
    }

    fn Factory_event(c: &mut AkScriptContext, world: &AkScriptWorld) -> Unit {
        if c.event.kind != 12 { return; }
        let id: AkScriptRef = c.event.peer;
        if c.event.code == 12 {
            if id.index != 0 || c.event.value != 0.0 { ak_fail(c,104); }
        } else {
            let info: AkObjectInfo = ak_world_get(world,id);
            if !info.valid || !info.body_enabled || !ak_world_active(world,id) || id.index != 4 { ak_fail(c,105); }
            if c.event.code == 11 && (info.position.x != 3.0 || info.position.y != 1.0 ||
                info.position.z != 3.0 || id.generation != 1) { ak_fail(c,106); }
            if c.event.code == 13 && id.generation != 2 { ak_fail(c,107); }
        }
        c.state[0] = c.state[0]+1.0;
    }

    fn Factory_fixed(c: &mut AkScriptContext, world: &AkScriptWorld) -> Unit {
        let old: AkScriptRef = AkScriptRef(4,1);
        let current: AkScriptRef = AkScriptRef(4,2);
        let p: AkScriptRef = c.target;
        if c.tick == 1 { ak_set_active(c,old,false); }
        if c.tick == 2 {
            if c.state[0] != 2.0 || !ak_world_get(world,old).valid || ak_world_get(world,old).body_enabled ||
                ak_world_active(world,old) { ak_fail(c,108); }
            ak_set_active(c,old,true);
        }
        if c.tick == 3 {
            if !ak_world_active(world,old) { ak_fail(c,109); }
            ak_release(c,old); ak_spawn(c,p,zero<AkVec3>(),13); ak_destroy(c,old);
        }
        if c.tick == 4 && (ak_world_get(world,old).valid || !ak_world_active(world,current)) { ak_fail(c,110); }
        if c.tick == 5 {
            if c.state[0] != 3.0 || !ak_world_active(world,current) { ak_fail(c,111); }
            ak_destroy(c,current);
        }
        if c.tick == 6 {
            if ak_world_get(world,current).valid { ak_fail(c,112); }
            ak_move(c,AkVec3(7.0,0.0,0.0));
        }
    }
}
""")
    edit(base, "select Box", "set body.type static", "set body.shape box", "script.add Particle",
         "script.target 2", "pool.set 1 0 0", "edit.undo", "edit.redo", "select Eye",
         "script.add Factory", "script.target 2", save=scene, export=package)
    edit(scene, "simulate 7", save=editor)
    result = editor.read_text(encoding="utf-8")
    require(result.startswith("AKSCENE 32") and result.count("\nentity ") == 3 and "pool 2 1 1 0 0" in result and
            '"Eye" 7 ' in result and "#1" not in result, "Pool Apply leaked slots or lost script changes")
    for path, manifest in ((scene, module), (package, f"{package}.akdlm")):
        args_ = [args.player, path, "--headless", "--scripts", manifest]
        stats = run(*args_, "--ticks", "7", "--save", player, "--stream-stats")
        require("traces=2" in stats and player.read_bytes() == editor.read_bytes(), "Pool host mismatch")
        for cut in (2, 4):
            checkpoint = work / f"pool-{cut}.aksave"
            run(*args_, "--ticks", str(cut), "--save-game", checkpoint)
            run(*args_, "--load-game", checkpoint, "--ticks", str(7-cut), "--save", player)
            require(player.read_bytes() == editor.read_bytes(), "Pool checkpoint lost state or pending spawn reply")
    invalid = work / "invalid-pool.akscene"
    for record in ("pool 2 1 0 0 0", "pool 2 1 1025 0 0", "pool 2 1 1 2 0",
                   "pool 2 1 1 0 -1", "pool 1 1 1 0 0", "pool 2 1 2 0 1\npool 2 1 2 0 1"):
        invalid.write_text(SCENE.replace("AKSCENE 6", "AKSCENE 32") + record + "\n", encoding="utf-8")
        run(args.player, invalid, "--headless", "--ticks", "1", error="invalid AKSCENE")
    edit(base, "select Box", "set body.type dynamic", "set body.shape box", "pool.set 4 1 0.05", save=editor)
    stats = run(args.player, editor, "--headless", "--ticks", "10", "--stream-stats", "--save", player)
    require("pools=1 spawned=1 released=1 rejectedCommands=0" in stats and
            player.read_bytes() == editor.read_bytes(), "Expiry, physics or authored snapshot mismatch")
    edit(scene, "select Box", "pool.remove", save=editor)
    require("pool " not in editor.read_text(encoding="utf-8"), "Removed pool persisted")
    # GAME3 exercises the actual script ABI, including filter persistence and both fixed-step barriers.
    build("forces", source + """
native {
    fn Thrust_start(c: &mut AkScriptContext, world: &AkScriptWorld) -> Unit {
        let id: AkScriptRef = c.target;
        let b: AkBodyInfo = ak_world_body(world,id);
        let shape: AkColliderInfo = ak_world_collider(world,id,0);
        if !b.valid || !b.enabled || b.kind != 2 || b.mass != 2.0 || b.driven || !b.continuous ||
            !shape.valid || shape.layer != 2 || shape.mask != 2147483649 || shape.events != 0 ||
            !shape.enabled || shape.trigger || shape.query_only || ak_world_collider(world,id,shape.next).valid ||
            ak_world_body(world,AkScriptRef(id.index,99)).valid { ak_fail(c,121); }
        ak_impulse(c,id,AkVec3(0.0,6.0,0.0));
        ak_velocity_change(c,id,AkVec3(0.0,0.0,-2.0));
        ak_radial_impulse(c,AkVec3(-2.0,-1.0,4.0),4.0,8.0,true,2,zero<AkScriptRef>());
        ak_move(c,AkVec3(7.0,0.0,0.0));
    }
    fn Thrust_fixed(c: &mut AkScriptContext) -> Unit {
        let id: AkScriptRef = c.target;
        if c.tick == 0 {
            ak_add_force(c,id,AkVec3(12.0,0.0,0.0));
            ak_accelerate(c,id,AkVec3(0.0,8.0,0.0));
        }
    }
    fn Thrust_after(c: &mut AkScriptContext, world: &AkScriptWorld) -> Unit {
        let id: AkScriptRef = c.target;
        let b: AkBodyInfo = ak_world_body(world,id);
        if !b.valid || abs(b.velocity.x-(2.0+6.0*c.dt)) > 0.0001 || abs(b.velocity.y-(3.0+8.0*c.dt)) > 0.0001 ||
            b.force.x != 0.0 || b.force.y != 0.0 { ak_fail(c,122); }
        if c.tick == 0 {
            if b.velocity.z != -2.0 { ak_fail(c,123); }
            ak_impulse(c,id,AkVec3(0.0,0.0,4.0));
            ak_impulse(c,AkScriptRef(id.index,99),AkVec3(0.0,0.0,2.0));
        } else if b.velocity.z != 0.0 { ak_fail(c,124); }
    }
    fn Listen_event(c: &mut AkScriptContext, world: &AkScriptWorld) -> Unit {
        if c.event.kind != 4 { return; }
        let hit: AkContactInfo = ak_world_contact(world,c.entity,0);
        if c.entity.index != 2 || !ak_contact_trigger(c.event) || !hit.valid || !hit.trigger || hit.peer.index != 3 ||
            hit.code != c.event.code || hit.collider == hit.peer_collider || hit.layer != 2 || hit.peer_layer != 1 ||
            hit.impulse != 0.0 || ak_contact_impact(c.event) || ak_world_contact(world,c.entity,hit.next).valid ||
            ak_world_contact(world,hit.peer,0).valid { ak_fail(c,125); }
        if c.tick == 0 && !ak_contact_entered(c.event) { ak_fail(c,126); }
        if c.tick == 1 && !ak_contact_stayed(c.event) { ak_fail(c,127); }
        if c.tick == 1 { ak_move(c,AkVec3(0.0,5.0,0.0)); }
        if c.tick == 2 && !ak_contact_exited(c.event) { ak_fail(c,128); }
        c.state[0] = c.state[0]+1.0;
    }
    fn Listen_after(c: &mut AkScriptContext) -> Unit {
        if c.tick == 2 && c.entity.index == 2 && c.state[0] != 3.0 { ak_fail(c,129); }
    }
}
""")
    edit(base, "select Box", "set body.type dynamic", "set body.mass 2", "set body.gravity 0", "set body.damping 0",
         "set body.ccd 1", "physics.layer 2", "physics.mask 2147483649", "physics.events 0", "select Eye",
         "script.add Thrust", "script.target 2", save=scene, export=package)
    for bad in ("physics.enabled 2", "physics.layer 4294967296", "physics.events -1", "physics.shape 1"):
        edit(scene, "select Box", bad, error="")
    edit(scene, "simulate 3", save=editor)
    require('"Eye" 7 ' in editor.read_text(encoding="utf-8"), "Body action script did not run")
    for path, manifest in ((scene, module), (package, f"{package}.akdlm")):
        stats = run(args.player, path, "--headless", "--scripts", manifest, "--ticks", "3", "--save", player, "--stream-stats")
        require("bodyActions=6" in stats and "bodyRejected=1" in stats and "radialHits=1" in stats and
                player.read_bytes() == editor.read_bytes(), "Body action host mismatch: " + stats)
    edit(base, "select Box", "set body.type dynamic", "set body.gravity 0", "physics.layer 2", "physics.events 1",
         "physics.trigger 1", "script.add Listen", "select Floor", "set body.type static", "physics.events 0",
         "script.add Listen", save=scene, export=package)
    edit(scene, "simulate 3", save=editor)
    for path, manifest in ((scene, module), (package, f"{package}.akdlm")):
        stats = run(args.player, path, "--headless", "--scripts", manifest, "--ticks", "3", "--save", player, "--stream-stats")
        require("delivered=3" in stats and player.read_bytes() == editor.read_bytes(), "Unilateral trigger delivery mismatch")
    # Save between a reaction and the next fixed tick, and again with a disabled victim.
    build("health", source + """
native {
    fn Emitter_fixed(c: &mut AkScriptContext, world: &AkScriptWorld) -> Unit {
        let id: AkScriptRef = c.target;
        if c.tick == 0 {
            let hp: AkHealthInfo = ak_world_health(world,id);
            if !hp.valid || hp.current != 100.0 || hp.armor != 50.0 || hp.resistance[0] != 25.0 ||
                ak_world_health(world,AkScriptRef(id.index,99)).valid { ak_fail(c,141); }
            ak_damage(c,id,40.0,0);
        }
        if c.tick == 1 { ak_radial_damage(c,AkVec3(-2.0,-1.0,4.0),4.0,20.0,3,2,true,false); }
        if c.tick == 2 {
            ak_damage(c,id,12.0,1); ak_heal(c,id,4.0); ak_repair_armor(c,id,6.0);
        }
        if c.tick == 3 { ak_damage(c,id,200.0,4); }
        if c.tick == 4 {
            if ak_world_active(world,id) || !ak_world_health(world,id).defeated { ak_fail(c,142); }
            ak_revive(c,id);
        }
        if c.tick == 5 { ak_damage(c,id,40.0,2); }
    }
    fn Emitter_event(c: &mut AkScriptContext) -> Unit {
        if !ak_health_dealt(c.event) { return; }
        if ak_armor_broken(c.event) { c.state[0] = c.state[0]+1.0; }
        if ak_defeated(c.event) { c.state[1] = c.state[1]+1.0; }
    }
    fn Emitter_after(c: &mut AkScriptContext, world: &AkScriptWorld) -> Unit {
        let hp: AkHealthInfo = ak_world_health(world,c.target);
        if !hp.valid || ak_world_health(world,AkScriptRef(3,1)).current != 100.0 { ak_fail(c,143); }
        if c.tick == 0 && (hp.armor != 20.0 || hp.current != 100.0 || hp.absorbed != 30.0 || hp.resisted != 10.0) { ak_fail(c,144); }
        if c.tick == 1 && (hp.armor != 0.0 || hp.current != 95.0 || hp.kind != 3 || hp.lost != 5.0) { ak_fail(c,145); }
        if c.tick == 2 && (hp.current != 99.0 || hp.armor != 6.0 || hp.resisted != 12.0) { ak_fail(c,146); }
        if c.tick == 3 && (!hp.defeated || hp.armor != 6.0) { ak_fail(c,147); }
        if c.tick == 4 && (hp.defeated || !ak_world_active(world,c.target) || hp.current != 100.0) { ak_fail(c,148); }
        if c.tick == 5 {
            if hp.current != 90.0 || hp.resisted != -20.0 || c.state[0] != 2.0 || c.state[1] != 1.0 { ak_fail(c,149); }
            ak_move(c,AkVec3(9.0,0.0,0.0));
        }
    }
    fn Receiver_event(c: &mut AkScriptContext) -> Unit {
        if !ak_health_received(c.event) { return; }
        if c.event.peer.index != c.entity.index { ak_fail(c,150); }
        if c.tick == 0 && c.event.code == 0 {
            let id: AkScriptRef = c.entity;
            ak_damage(c,id,20.0,0);
        }
    }
    fn Broken_event(c: &mut AkScriptContext) -> Unit {
        if ak_health_received(c.event) && ak_defeated(c.event) { c.state[0] = 1.0; }
    }
    fn Broken_stop(c: &mut AkScriptContext) -> Unit {
        if c.state[0] != 1.0 { ak_fail(c,151); }
    }
}
""")
    edit(base, "select Box", "set body.type static", "physics.layer 2", "health.add armored", "health.heat 100",
         "health.blast 0", "health.shock -50", "health.response hide", "script.add Receiver", "select Floor", "health.add",
         "select Eye", "script.add Emitter", "script.target 2", save=scene, export=package)
    require(scene.read_text().startswith("AKSCENE 33\n"), "Missing versioned health component")
    for bad in ("health.maximum 0", "health.armor -1", "health.shock 101", "health.delay nan", "health.pool 3", "health.add"):
        edit(scene, "select Box", bad, error="")
    invalid = work / "invalid-health.akscene"
    prefix = "health 2 1 100 0 0 0 0 0 0 0 0 0 "
    record = prefix + "0 0 0 0 0\n"
    invalid.write_text(SCENE.replace("AKSCENE 6", "AKSCENE 32") + record, encoding="utf-8")
    run(args.player, invalid, "--headless", "--ticks", "1", "--save", player)
    require("health " not in player.read_text(), "Pre-33 scene incorrectly enabled health")
    for data in (record * 2, record.replace("100", "nan"), record.replace("100", "0"),
                 prefix + "3 0 0 0 0\n", prefix + "0 3 1 2 6\n", prefix + "0 9 1 1 6\n",
                 prefix + "0 2 1 1 6\n", prefix + "0 0 0 1 6\n"):
        invalid.write_text(SCENE.replace("AKSCENE 6", "AKSCENE 33") + data, encoding="utf-8")
        run(args.player, invalid, "--headless", "--ticks", "1", error="invalid AKSCENE")
    edit(scene, "simulate 6", save=editor)
    require('"Eye" 9 ' in editor.read_text(), "Damage test hooks did not complete")
    for path, manifest in ((scene, module), (package, f"{package}.akdlm")):
        host = [args.player, path, "--headless", "--scripts", manifest]
        stats = run(*host, "--ticks", "6", "--save", player, "--stream-stats")
        require("damageHits=5 defeated=1" in stats and player.read_bytes() == editor.read_bytes(), "Health host mismatch")
        for step in (1, 4):
            checkpoint = work / f"health-{step}.aksave"
            run(*host, "--ticks", str(step), "--save-game", checkpoint)
            run(*host, "--load-game", checkpoint, "--ticks", str(6-step), "--save", player)
            require(player.read_bytes() == editor.read_bytes(), "Lost health, queued damage or revive during load")
    edit(base, "scene.new_mesh builtin:cube", "set name Shard", "set scale.x 0.1", "set scale.y 0.1", "set scale.z 0.1",
         "set body.type dynamic", "pool.set 3 0 0.05", "select Floor", "set body.type static", "select Box", "set position.y 1",
         "set body.type dynamic", "set body.ccd 1", "set velocity.y -120", "health.add breakable", "health.pool 4",
         "health.pieces 5", "script.add Broken", save=scene, export=package)
    for path, manifest in ((scene, module), (package, f"{package}.akdlm")):
        host = [args.player, path, "--headless", "--scripts", manifest]
        stats = run(*host, "--ticks", "6", "--stream-stats")
        require("damageHits=1 defeated=1 debrisSpawned=3 debrisMissed=2" in stats and
                "spawned=3 released=3" in stats, "CCD damage, debris capacity or expiry mismatch: " + stats)
        checkpoint = work / "fracture.aksave"
        run(*host, "--ticks", "1", "--save-game", checkpoint)
        stats = run(*host, "--load-game", checkpoint, "--ticks", "5", "--stream-stats")
        require("spawned=3 released=3" in stats and "defeated=1" in stats, "Debris respawned after load")
    # A shot crosses one panel then stops at another body. Save mid-reload and in flight.
    build("arsenal", source + """
native {
    fn Ranger_fixed(c: &mut AkScriptContext, world: &AkScriptWorld) -> Unit {
        let gun: AkScriptRef = c.entity;
        if c.tick == 0 || c.tick == 16 { ak_fire(c,gun,zero<AkVec3>()); }
        if c.tick == 1 { ak_reload(c,gun); }
        if c.tick == 6 { ak_supply_ammo(c,gun,4); }
    }
    fn Ranger_event(c: &mut AkScriptContext) -> Unit {
        if ak_weapon_event(c.event) && c.event.code == 2 && c.event.channel == 2 {
            c.state[0] = c.state[0]+1.0;
        }
    }
    fn Ranger_after(c: &mut AkScriptContext, world: &AkScriptWorld) -> Unit {
        let gun: AkWeaponInfo = ak_world_weapon(world,c.entity);
        if !gun.valid || gun.capacity != 2 || gun.shots == 0 { ak_fail(c,160); }
        if c.tick == 6 && (gun.reserve != 5 || gun.rounds != 2) { ak_fail(c,161); }
        if c.tick == 33 {
            let pane: AkScriptRef = AkScriptRef(2,1);
            let layer: AkBarrierInfo = ak_world_barrier(world,pane,ak_world_collider(world,pane,0).index);
            if !layer.valid || layer.preset != 2 || layer.wear <= 0.0 || gun.impact != 1 ||
                gun.shots != 2 || gun.rounds != 1 || c.state[0] != 2.0 || gun.spent <= 0.0 ||
                ak_world_health(world,AkScriptRef(3,1)).current >= 100.0 { ak_fail(c,162); }
            ak_move(c,AkVec3(8.0,0.0,0.0));
        }
    }
}
""")
    for mode, speed in (("ray", "320"), ("auto", "36")):
        edit(base, "select Eye", "set position.y 0", "weapon.add " + mode, "weapon.speed " + speed,
             "weapon.drag 0", "weapon.gravity 0", "weapon.magazine 2", "weapon.reserve 2", "weapon.reload 0.05",
             "script.add Ranger", "select Box", "set body.type static", "barrier.set Wood",
             "barrier.thickness_mm 0.5", "health.add", "select Floor", "set position.y 0", "set position.z 3",
             "set body.type static", "health.add", save=scene, export=package)
        require(scene.read_text().startswith("AKSCENE 34"), "Missing weapon scene version")
        edit(scene, "simulate 34", save=editor)
        require('"Eye" 8 ' in editor.read_text(), "Weapon event or query failed")
        for path, manifest in ((scene, module), (package, f"{package}.akdlm")):
            host = [args.player, path, "--headless", "--scripts", manifest]
            stats = run(*host, "--ticks", "34", "--save", player, "--stream-stats")
            require("shots=2 shotHits=4 penetrated=2 ricochets=0 reloads=1" in stats and
                    "damageHits=4" in stats and player.read_bytes() == editor.read_bytes(), "Ballistics mismatch " + stats)
            for step in (2, 6, 18):
                checkpoint = work / "travel.aksave"
                run(*host, "--ticks", str(step), "--save-game", checkpoint)
                stats = run(*host, "--load-game", checkpoint, "--ticks", str(34-step), "--save", player, "--stream-stats")
                require("shots=2 shotHits=4 penetrated=2" in stats and player.read_bytes() == editor.read_bytes(),
                        "Lost weapon or material state across load " + stats)
    # Bound Primary, deterministic spread and particles still in flight across a checkpoint.
    edit(base, "select Eye", "set position.y 0", "weapon.add auto", "weapon.input 1", "weapon.spread 1",
         "select Box", "set body.type static", "barrier.set sTeEl", "barrier.thickness_mm 2", save=scene)
    host = [args.player, scene, "--headless", "--hold", str(0x30001)]
    full, split = work / "full.aksave", work / "split.aksave"
    stats = run(*host, "--ticks", "60", "--stream-stats", "--save-game", full)
    require("shots=10 shotHits=10 penetrated=10" in stats and "inFlight=10" in stats, "Held fire mismatch " + stats)
    run(*host, "--ticks", "21", "--save-game", checkpoint)
    run(*host, "--ticks", "39", "--load-game", checkpoint, "--save-game", split)
    require(full.read_bytes() == split.read_bytes(), "Spread, wear or in-flight state lost")
    text = scene.read_text()
    weapon = next(s for s in text.splitlines() if s.startswith("weapon "))
    barrier = next(s for s in text.splitlines() if s.startswith("barrier "))
    for bad in (text + weapon + "\n", text + barrier + "\n", text.replace(weapon, weapon.replace("30 ", "0 ", 1)),
                text.replace(barrier, "barrier 3 1 " + barrier.split(" ", 3)[-1]),
                text.replace(barrier, barrier.replace("5100 ", "nan ")), text.replace("barrier 2 1 1 ", "barrier 2 1 41 ")):
        invalid.write_text(bad, encoding="utf-8")
        run(args.player, invalid, "--headless", "--ticks", "1", error="invalid AKSCENE")
    invalid.write_text(text.replace("AKSCENE 34", "AKSCENE 33"), encoding="utf-8")
    run(args.player, invalid, "--headless", "--ticks", "1", "--save", player)
    require("weapon " not in player.read_text() and "barrier " not in player.read_text(), "Legacy components enabled")
    edit(scene, "select Eye", "weapon.layers 2", "weapon.magazine 1", "weapon.reserve 0", save=player)
    stats = run(args.player, player, "--headless", "--ticks", "60", "--hold", str(0x30001), "--stream-stats")
    require("shots=1 shotHits=0" in stats, "Mask or empty magazine mismatch " + stats)
    edit(scene, "select Eye", "weapon.remove", "weapon.add scatter", "weapon.input 2", "weapon.spread 0",
         "select Box", "barrier.set 0", "health.add", save=player)
    stats = run(args.player, player, "--headless", "--ticks", "12", "--hold", str(0x30003), "--stream-stats")
    require("shots=1 shotHits=8 penetrated=0" in stats and "inFlight=0" in stats, "Pellet accounting mismatch " + stats)

    # The same blast is blocked behind the cube and reaches an exposed side face.
    edit(base, "select Eye", "set position.y 0", "weapon.add ray", "weapon.input 1", "weapon.blast 5",
         "weapon.power 10", "select Box", "set body.type static", "health.add", "select Floor",
         "set position.y 0", "set position.z 3", "set body.type static", "health.add", save=scene)
    host = [args.player, scene, "--headless", "--hold", str(0x30001), "--ticks", "1", "--stream-stats"]
    stats = run(*host)
    require("blasts=1 blastTargets=1 blastCover=1" in stats and "damageHits=2" in stats,
            "Solid cover or primary impact changed " + stats)
    edit(scene, "select Floor", "set position.x 2", "set position.z 0", save=player)
    host[1] = player
    stats = run(*host)
    require("blasts=1 blastTargets=2 blastCover=0" in stats and "damageHits=3" in stats,
            "Exposed receiver did not get splash " + stats)

    # Same path across the first plate, through the hole and into a second solid body.
    edit(base, "select Eye", "set position.y 0", "weapon.add auto", "weapon.input 1", "weapon.gravity 0",
         "weapon.spin 1", "weapon.rate_hz -240", "select Box", "set body.type static", "barrier.set Steel",
         "barrier.thickness_mm 2", "barrier.break 1", "barrier.cells 32", "barrier.budget 0", "select Floor",
         "set position.y 0", "set position.z 3", "set body.type static", "health.add", save=scene, export=package)
    text = scene.read_text()
    require(text.startswith("AKSCENE 35") and "rotor 1 1 " in text and "fracture 2 1 32 3 " in text, "Fracture scene")
    for path in (scene, package):
        host = [args.player, path, "--headless", "--hold", str(0x30001)]
        stats = run(*host, "--ticks", "18", "--workers", "0", "--stream-stats", "--save-game", full)
        require("shots=3 shotHits=4 penetrated=1" in stats and "cuts=1 " in stats and "removed=0 " not in stats
                and "activeChips=0 " in stats and "shed=0 " not in stats, "Uncut or duplicated surface " + stats)
        stats = run(*host, "--ticks", "1", "--workers", "4", "--stream-stats", "--save-game", checkpoint)
        require("cutJobs=32 " in stats and "inFlight=1" in stats, "Missing parallel remesh or flight " + stats)
        run(*host, "--ticks", "17", "--workers", "4", "--load-game", checkpoint, "--save-game", split)
        require(full.read_bytes() == split.read_bytes(), "Parallel fracture/checkpoint mismatch")
    for bad in (text + next(line for line in text.splitlines() if line.startswith("rotor ")) + "\n",
                text.replace("fracture 2 1 32 ", "fracture 2 1 33 "), text.replace("fracture 2 1 32 3 ", "fracture 2 1 32 10 "),
                text.replace("rotor 1 1 ", "rotor 2 1 "), text.replace("builtin:cube", "builtin:plane", 1)):
        invalid.write_text(bad, encoding="utf-8")
        run(args.player, invalid, "--headless", "--ticks", "1", error="invalid AKSCENE")
    # Blocked shots can dent the surface but must leave the back face closed.
    edit(scene, "select Box", "barrier.thickness_mm 1000", "barrier.cells 8", "barrier.budget 8", save=player)
    stats = run(args.player, player, "--headless", "--ticks", "180", "--hold", str(0x30001), "--stream-stats")
    require("shots=30 shotHits=30 penetrated=0" in stats and "dents=0 " not in stats and "shed=0 " in stats,
            "Stopped rounds bored a tunnel " + stats)
    edit(base, "select Floor", "set body.type static", "barrier.set Concrete", "barrier.break 1",
         "select Box", "set position.y 1", "set body.type dynamic", "set body.ccd 1", "set velocity.y -120", save=scene)
    stats = run(args.player, scene, "--headless", "--ticks", "2", "--workers", "4", "--stream-stats")
    require("cuts=0 " not in stats and "removed=0 " not in stats and "shed=" in stats, "Missing contact fracture " + stats)

    # Queue overflow across a save. A worker count change must not perturb the FIFO or the pieces.
    edit(base, "select Eye", "set position.y 0", "weapon.add auto", "weapon.input 1", "weapon.gravity 0",
         "weapon.diameter_mm 40", "select Box", "set body.type static", "barrier.set Concrete",
         "barrier.thickness_mm 1", "barrier.break 1", "barrier.cells 12", "barrier.radius 0.34",
         "barrier.toughness 0.04", "barrier.threshold 0.1", "barrier.budget 8", save=scene)
    lines = scene.read_text().splitlines()
    bank = ["AKSCENE 35", 'name "FIFO"']
    for group in (("entity",), ("weapon", "mesh"), ("body", "collider", "barrier", "fracture")):
        for j in range(80):
            for row in lines:
                parts = row.split()
                if not parts or parts[0] not in group or parts[1] not in ("1", "2"):
                    continue
                parts[1] = str(2*j+int(parts[1]))
                if parts[0] == "entity":
                    parts[4] = str((j%10)*3)
                    parts[5] = str((j//10)*3)
                bank.append(" ".join(parts))
    player.write_text("\n".join(bank)+"\n")
    host = [args.player, player, "--headless", "--hold", str(0x30001)]
    stats = run(*host, "--ticks", "1", "--workers", "4", "--stream-stats", "--save-game", checkpoint)
    require("cuts=32 " in stats and "pendingCuts=48 " in stats and "activeChips=96 " in stats, "Fracture budget " + stats)
    stats = run(*host, "--ticks", "3", "--workers", "0", "--load-game", checkpoint, "--stream-stats", "--save-game", split)
    require("cuts=80 " in stats and "pendingCuts=0 " in stats, "Lost deferred work " + stats)
    run(*host, "--ticks", "4", "--workers", "4", "--save-game", full)
    require(full.read_bytes() == split.read_bytes(), "Queued impacts or chip states lost on restore")

    # Synthetic controls exercise recovery of a known fit and reject invalid or degenerate inputs.
    csv = work / "measurements.csv"
    calibrator = HERE.parents[1] / "scripts/calibrate_fracture.py"
    rows = ["profile,area_m2,absorbed_j,heat_j,mass_kg,delta_k,power_w,length_m,section_m2,drop_k,split"]
    for k in range(1, 8):
        energy = (11.0+3.15*k/0.9)/0.75
        rows.append(f"4,{k*0.001},{energy},{energy*0.25},0.01,{energy*0.25/8.8},{k},0.01,0.01,{k/1.7}," +
                    ("test" if k > 5 else "fit"))
    csv.write_text("\n".join(rows))
    calibrated = work / "calibrated.akscene"
    run(sys.executable, calibrator, csv, "--editor", args.editor, "--entity", "2", "--scene", scene, "--output", calibrated)
    fitted = next(r.split() for r in calibrated.read_text().splitlines() if r.startswith("fracture "))
    require(all(abs(float(fitted[i])-v) < 1.e-5 for i, v in ((9, 11), (10, 3.15), (13, 880), (14, 1.7), (16, 0.25))),
            "Material regression or editor import failed")
    for invalid_rows in ([rows[0], rows[1], rows[1], rows[1]], [rows[0], rows[1].replace("0.001", "nan")]):
        csv.write_text("\n".join(invalid_rows))
        require(subprocess.run([sys.executable, calibrator, csv], stderr=subprocess.PIPE, timeout=10).returncode == 2,
                "Accepted a degenerate calibration series")


    build("fracture", source + """
native {
    fn Chisel_fixed(c: &mut AkScriptContext, world: &AkScriptWorld) -> Unit {
        let h: AkQueryHit = ak_raycast(world,zero<AkVec3>(),AkVec3(0.0,0.0,12.0),ak_query_filter(world));
        if !h.hit { ak_fail(c,170); return; }
        let info: AkFractureInfo = ak_world_fracture(world,h.entity,h.collider);
        if !info.enabled || info.style != 2 { ak_fail(c,171); }
        if c.tick == 0 { ak_fracture_hit(c,h,500.0); }
        if c.tick == 1 {
            if info.strikes != 1 || info.blocks < 2 || info.peak_kelvin < 298.0 || h.distance <= 3.5 { ak_fail(c,172); }
            ak_move(c,AkVec3(7.0,0.0,0.0));
        }
    }
}
""")
    edit(base, "select Eye", "set position.y 0", "script.add Chisel", "select Box", "set body.type static",
         "barrier.set Wood", "barrier.break 1", "barrier.grain 0", "barrier.stretch 4", save=scene)
    stats = run(args.player, scene, "--headless", "--scripts", module, "--ticks", "2", "--stream-stats", "--save", player)
    require("cuts=1 " in stats and '"Eye" 7 ' in player.read_text(), "DLM impact access " + stats)


    print("S47-S50 scripts, GAME1 queries, GAME2 pools, GAME3 physics, GAME4 health, GAME5 ballistics and GAME6 fracture passed")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--prebuilt", type=Path, help="Also test an existing trusted scriptprobe manifest")
    parser.add_argument("--windows-cc", help="Build reload candidates with the same MinGW-w64 compiler")
    for name in ("dlm", "lib", "editor", "player", "probe"):
        parser.add_argument("--" + name, required=True)
    with tempfile.TemporaryDirectory(prefix="ak dlm ") as root:
        verify(parser.parse_args(), Path(root))
