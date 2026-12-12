module ak.shader_graph
import ak.geometry

native {
    record AkShaderNode repr(C) {
        op: U32; x: I32; y: I32; value: AkVec3; pins: Array<U32,7>;
    }
    record AkShaderOrder repr(C) { schedule: Array<U32,33>; count: USize; valid: Bool; }

    fn ak_shader_name(op: U32) -> Utf8 {
        let names: Array<Utf8,50> = array<Array<Utf8,50>>(
            "Surface","Color","UV","Time","Normal","Fresnel","Base map","Normal map",
            "MR map","AO map","Glow map","Add","Subtract","Multiply","Divide","Power",
            "Min","Max","Mix","Smoothstep","Sine","Cosine","Fract","Clamp",
            "Invert","Abs","Red","Green","Blue","Dot","Normalize","Combine",
            "Noise","Checker","Length","UV scroll","UV scale","Base color","Emit color","Roughness",
            "Metallic","Value","Floor","FBM","Step","Distance","World N","Slope","World XYZ","View dir");
        return names[cast<USize>(op)];
    }

    fn ak_shader_inputs(op: U32) -> USize {
        if op == 0 { return 7; }
        if op >= 46 { return 0; }
        if op <= 5 || (op >= 37 && op <= 41) { return 0; }
        if op == 18 || op == 19 || op == 31 { return 3; }
        if (op >= 11 && op <= 17) || op == 29 || op >= 44 { return 2; }
        return 1;
    }

    fn ak_shader_node(op: U32, x: I32, y: I32) -> AkShaderNode {
        let mut v: AkVec3 = AkVec3(0.5,0.5,0.5);
        if op == 35 { v = AkVec3(0.1,0.0,0.0); }
        if op == 36 { v = AkVec3(5.0,5.0,1.0); }
        return AkShaderNode(op,x,y,v,zero<Array<U32,7>>());
    }

    fn ak_shader_order(nodes: &Buffer<AkShaderNode>) -> AkShaderOrder {
        let n: USize = len(nodes);
        let mut order: AkShaderOrder = zero<AkShaderOrder>();
        if n == 0 || n > 33 || nodes[0].op != 0 { return order; }
        let mut ready: Array<Bool,33> = zero<Array<Bool,33>>();
        let mut used: Array<Bool,33> = zero<Array<Bool,33>>();
        ready[0] = true;
        used[0] = true;
        for i in 0..n {
            let item: AkShaderNode = nodes[i];
            if item.op >= 50 || (i != 0 && item.op == 0) || !ak_geo_vec_finite(item.value) ||
                item.x < -8192 || item.x > 8192 || item.y < -8192 || item.y > 8192 { return order; }
            for j in 0..7 {
                if cast<USize>(item.pins[j]) >= n || (j >= ak_shader_inputs(item.op) && item.pins[j] != 0) { return order; }
            }
        }
        let mut total: USize = 0;
        while total+1 < n {
            let start: USize = total;
            for i in 1..n {
                if ready[i] { continue; }
                let node: AkShaderNode = nodes[i];
                if !ready[cast<USize>(node.pins[0])] || !ready[cast<USize>(node.pins[1])] || !ready[cast<USize>(node.pins[2])] { continue; }
                ready[i] = true;
                order.schedule[total] = cast<U32>(i);
                total = total+1;
            }
            if total == start { return order; }
        }
        for i in 0..7 { used[cast<USize>(nodes[0].pins[i])] = true; }
        for k in 0..total {
            let id: USize = cast<USize>(order.schedule[total-1-k]);
            if used[id] {
                for j in 0..3 { used[cast<USize>(nodes[id].pins[j])] = true; }
            }
        }
        for i in 0..total {
            let id: U32 = order.schedule[i];
            if used[cast<USize>(id)] {
                order.schedule[order.count] = id;
                order.count = order.count+1;
            }
        }
        order.valid = true;
        return order;
    }

    fn ak_shader_hash(x: I32, y: I32, seed: U32) -> F32 {
        let mut h: U32 = wrapping_mul(cast<U32>(cast<I64>(x)+2147483648),U32(0x9e3779b9)) ^ wrapping_mul(cast<U32>(cast<I64>(y)+2147483648),U32(0x85ebca6b)) ^ seed;
        h = wrapping_mul(h ^ (h >> 16),U32(0x7feb352d));
        h = wrapping_mul(h ^ (h >> 15),U32(0x846ca68b));
        return cast<F32>((h ^ (h >> 16)) >> 8)/16777216.0;
    }

    fn ak_shader_noise(x: F32, y: F32, seed: U32) -> F32 {
        let a: I32 = cast<I32>(floor(ak_math_clamp(x,-100000000.0,100000000.0)));
        let b: I32 = cast<I32>(floor(ak_math_clamp(y,-100000000.0,100000000.0)));
        let s: F32 = x-floor(x);
        let t: F32 = y-floor(y);
        let u: F32 = s*s*(3.0-2.0*s);
        let v: F32 = t*t*(3.0-2.0*t);
        let low: F32 = (1.0-u)*ak_shader_hash(a,b,seed)+u*ak_shader_hash(a+1,b,seed);
        let high: F32 = (1.0-u)*ak_shader_hash(a,b+1,seed)+u*ak_shader_hash(a+1,b+1,seed);
        return (1.0-v)*low+v*high;
    }

    fn ak_shader_fbm(x: F32, y: F32, seed: U32, octaves: USize) -> F32 {
        let mut scale: F32 = 1.0;
        let mut weight: F32 = 1.0;
        let mut sum: F32 = 0.0;
        let mut total: F32 = 0.0;
        for i in 0..octaves {
            sum = sum+weight*ak_shader_noise(x*scale,y*scale,seed ^ cast<U32>(i));
            total = total+weight;
            weight = weight*0.5;
            scale = scale*2.0;
        }
        if total == 0.0 { return 0.0; }
        return sum/total;
    }

    fn ak_shader_scalar(op: U32, a: F32, b: F32, c: F32) -> F32 {
        if op == 11 { return a+b; }
        if op == 12 { return a-b; }
        if op == 13 { return a*b; }
        if op == 14 { if abs(b) < 0.000001 { return 0.0; } return a/b; }
        if op == 15 { return exp(ak_math_clamp(log(ak_geo_max_scalar(abs(a),0.000001))*b,-40.0,11.0)); }
        if op == 16 { return ak_geo_min_scalar(a,b); }
        if op == 17 { return ak_geo_max_scalar(a,b); }
        if op == 18 { return a+(b-a)*c; }
        if op == 19 {
            if abs(b-a) < 0.000001 { if c < a { return 0.0; } return 1.0; }
            let t: F32 = ak_math_saturate((c-a)/(b-a));
            return t*t*(3.0-2.0*t);
        }
        if op == 20 { return sin(a); }
        if op == 21 { return cos(a); }
        if op == 22 { return a-floor(a); }
        if op == 23 { return ak_math_saturate(a); }
        if op == 24 { return 1.0-a; }
        if op == 25 { return abs(a); }
        if op == 42 { return floor(a); }
        if op == 44 && b >= a { return 1.0; }
        return 0.0;
    }
    fn ak_shader_splat(v: F32) -> AkVec3 { return AkVec3(v,v,v); }
}
