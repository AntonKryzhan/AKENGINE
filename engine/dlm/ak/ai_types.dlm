module ak.ai_types
import ak.geometry

native {
    record AkNavProfile repr(C) { cell: F32; radius: F32; height: F32; step: F32; slope: F32; snap: F32; }
    // 0 = adaptive, 1 = polygon A*, 2 = portal hierarchy, 3 = integration field.
    record AkNavRouting repr(C) { mode: U32; group: U32; }
    fn ak_nav_routing(raw: AkNavRouting) -> AkNavRouting {
        if raw.group == 0 { return AkNavRouting(raw.mode,4); }
        return raw;
    }
    fn ak_nav_routing_valid(t: AkNavRouting) -> Bool {
        return t.mode <= 3 && t.group >= 2 && t.group <= 256;
    }
    fn ak_nav_routing_custom(t: AkNavRouting) -> Bool {
        return t.mode != 0 || (t.group != 0 && t.group != 4);
    }

    record AkNavTiling repr(C) { mode: U32; side: U32; radius: U32; capacity: U32; builds: U32; }

    fn ak_nav_tiling(raw: AkNavTiling) -> AkNavTiling {
        if raw.side == 0 { return AkNavTiling(0,32,2,96,4); }
        return raw;
    }
    fn ak_nav_tiling_valid(t: AkNavTiling) -> Bool {
        return t.mode <= 2 && (t.side == 16 || t.side == 32 || t.side == 64) &&
            t.radius <= 8 && t.capacity >= 9 && t.capacity <= 256 && t.builds >= 1 && t.builds <= 16 && t.builds <= t.capacity;
    }
    fn ak_nav_tiling_custom(t: AkNavTiling) -> Bool {
        return t.mode != 0 || (t.side != 0 && (t.side != 32 || t.radius != 2 || t.capacity != 96 || t.builds != 4));
    }
    record AkNavSource repr(C) { kind: U32; width: F32; depth: F32; height: F32; cost: F32; }
    record AkAgent repr(C) {
        mode: U32; channel: U32; speed: F32; acceleration: F32; stop: F32; range_: F32; fov: F32;
        turn: F32; repath: F32; offset: F32;
    }
    record AkTask repr(C) {
        kind: U32; parent: U32; slot: U32; value: F64; point: AkVec3; x: F32; y: F32;
    }
    record AkAiRequest repr(C) { agent: U32; generation: U32; op: U32; key: U32; value: F64; }

    fn ak_nav_profile(p: AkNavProfile) -> AkNavProfile {
        if p.cell == 0.0 { return AkNavProfile(0.25,0.3,1.8,0.35,45.0,1.5); }
        return p;
    }
    fn ak_nav_valid(p: AkNavProfile) -> Bool {
        return p.cell >= 0.05 && p.cell <= 16.0 && p.radius >= 0.0 && p.radius <= 16.0*p.cell &&
            p.height >= 0.1 && p.height <= 100.0 && p.step >= 0.0 && p.step < p.height &&
            p.slope >= 0.0 && p.slope <= 85.0 && p.snap >= 0.0 && p.snap <= 100.0;
    }
    fn ak_nav_name(kind: U32) -> Utf8 {
        let names: Array<Utf8,6> = array<Array<Utf8,6>>("Auto","Surface","Block","Area","Terrain","Ignore");
        return names[cast<USize>(kind)];
    }
    fn ak_nav_source_valid(s: AkNavSource) -> Bool {
        if s.kind == 0 { return true; }
        return s.kind <= 5 && s.width >= 0.01 && s.width <= 65536.0 && s.depth >= 0.01 && s.depth <= 65536.0 &&
            s.height >= 0.01 && s.height <= 65536.0 && s.cost >= 1.0 && s.cost <= 1000.0;
    }
    fn ak_agent_default() -> AkAgent { return AkAgent(1,0,3.5,15.0,0.15,20.0,120.0,360.0,0.25,0.0); }
    fn ak_agent_values(a: AkAgent) -> Array<F32,8> {
        return array<Array<F32,8>>(a.speed,a.acceleration,a.stop,a.range_,a.fov,a.turn,a.repath,a.offset);
    }
    fn ak_agent_set(a: &mut AkAgent, i: USize, v: F32) -> Unit {
        if i == 0 { a.speed = v; }
        if i == 1 { a.acceleration = v; }
        if i == 2 { a.stop = v; }
        if i == 3 { a.range_ = v; }
        if i == 4 { a.fov = v; }
        if i == 5 { a.turn = v; }
        if i == 6 { a.repath = v; }
        if i == 7 { a.offset = v; }
    }
    fn ak_agent_valid(a: AkAgent) -> Bool {
        return a.mode > 0 && a.mode <= 2 && a.channel <= 255 && a.speed > 0.0 && a.speed <= 1000.0 &&
            a.acceleration > 0.0 && a.acceleration <= 100000.0 && a.stop >= 0.0 && a.stop <= 10000.0 &&
            a.range_ >= 0.0 && a.range_ <= 100000.0 && a.fov >= 0.0 && a.fov <= 360.0 &&
            a.turn >= 0.0 && a.turn <= 10000.0 && a.repath >= 0.01 && a.repath <= 60.0 && abs(a.offset) <= 100.0;
    }
    fn ak_task_name(kind: U32) -> Utf8 {
        let names: Array<Utf8,24> = array<Array<Utf8,24>>("None","Sequence","Selector","Guard","Priority","Invert","Repeat","Cooldown",
            "Wait","MoveTo","MoveBy","Home","Near","CanSee","HasTarget","LookAt","Set","Add","AtLeast","Emit","Wander","Success","Fail","Timeout");
        return names[cast<USize>(kind)];
    }
    fn ak_task_children(kind: U32) -> USize {
        if kind >= 1 && kind <= 4 { return 127; }
        if (kind >= 5 && kind <= 7) || kind == 23 { return 1; }
        return 0;
    }
    fn ak_task_default(kind: U32, parent: U32) -> AkTask {
        let mut v: F64 = 0.0;
        if kind == 6 || kind == 7 || kind == 8 || kind == 12 || kind == 17 || kind == 19 { v = 1.0; }
        if kind == 20 || kind == 23 { v = 5.0; }
        return AkTask(kind,parent,0,v,zero<AkVec3>(),0.0,0.0);
    }
    fn ak_task_valid(node: AkTask) -> Bool {
        let v: F64 = node.value; let k: U32 = node.kind;
        if k == 0 || k > 23 || node.slot >= 16 || !is_finite(v) || abs(v) > 1.0e12 ||
            !ak_geo_vec_finite(node.point) || ak_geo_length_squared(node.point) > 1.0e12 ||
            !(abs(node.x) <= 32768.0 && abs(node.y) <= 32768.0) { return false; }
        if k == 19 { return v >= 0.0 && v <= 4294967295.0 && v == floor(v); }
        if k == 6 { return v >= 0.0 && v <= 1000000.0 && v == floor(v); }
        if k == 20 || k == 23 { return v > 0.0 && v <= 86400.0; }
        if (k >= 7 && k <= 12) || k == 13 { return v >= 0.0 && v <= 100000.0; }
        return true;
    }
    fn ak_tasks_valid(tasks: &Buffer<AkTask>) -> Bool {
        let n: USize = len(tasks);
        if n == 0 || n > 128 || tasks[0].parent != 0 { return false; }
        let mut counts: Array<USize,128> = zero<Array<USize,128>>();
        for i in 0..n {
            if !ak_task_valid(tasks[i]) { return false; }
            if i == 0 { continue; }
            let p: USize = cast<USize>(tasks[i].parent);
            if p == 0 || p > n { return false; }
            counts[p-1] = counts[p-1]+1;
            if counts[p-1] > ak_task_children(tasks[p-1].kind) { return false; }
            let mut j: USize = p;
            for depth in 0..31 {
                if j == 1 { break; }
                if j == 0 || j > n || j == i+1 { return false; }
                j = cast<USize>(tasks[j-1].parent);
            }
            if j != 1 { return false; }
        }
        return true;
    }
}
