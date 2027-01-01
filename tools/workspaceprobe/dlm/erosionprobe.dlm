module ak.erosionprobe
import ak.editor.land_erosion
import ak.editor.text_input
import std.native_os

native {
    // One continuous valley crossing a terrain border. The same 1 m
    // samples are exercised as a single grid and as two neighbouring tiles.
    fn erosion_valley(n: USize, start: USize) -> AkTerrain {
        let mut t: AkTerrain = ak_terrain_generate(n,cast<F32>(n),0.0,5);
        resize(&mut t.paint,len(&t.heights));
        for z in 0..n+1 {
            let d: F32 = cast<F32>(z)-cast<F32>(n)*0.5;
            for x in 0..n+1 {
                let i: USize = z*(n+1)+x;
                t.heights[i] = 20.0-0.33*cast<F32>(start+x)+0.04*d*d;
                t.paint[i] = 0x0000aa55;
            }
        }
        return move t;
    }

    // A perfect cone has no baked gullies. Erosion must incise connected
    // channels while leaving ridges between them and moving sediment downhill.
    fn erosion_cone(world: &AkWorld, n: USize) -> Bool {
        let mut s: AkLandStudio = zero<AkLandStudio>();
        ak_land_init(&mut s);
        s.stroke.cells = n; s.stroke.span = 2000.0;
        let side: USize = n+1;
        let dx: F32 = 2000.0/cast<F32>(n);
        resize(&mut s.stroke.heights,side*side);
        s.values[1] = 10.0;
        push(&mut s.stamps,AkVec3(0.0,1000.0,0.0));
        for j in 0..side {
            for i in 0..side {
                let x: F32 = cast<F32>(i)*dx-1000.0;
                let z: F32 = cast<F32>(j)*dx-1000.0;
                s.stroke.heights[j*side+i] = ak_geo_max_scalar(0.0,350.0-0.45*sqrt(x*x+z*z));
            }
        }
        s.base = ak_terrain_copy(&s.stroke);
        if !ak_land_erode(&mut s,world,64,27.1,15.0) { return false; }
        let mut deep: USize = 0; let mut ridges: USize = 0;
        let mut links: USize = 0; let mut fill: USize = 0;
        let mut balance: F64 = 0.0;
        // On the 4K grid a prolonged delta may cross the cone toe onto
        // the flat apron. Bound that undershoot to one millimetre.
        let mut floor_: F32 = 0.0;
        if n == 4095 { floor_ = -0.001; }
        for i in 0..len(&s.stroke.heights) {
            let old: F32 = s.base.heights[i];
            let h: F32 = s.stroke.heights[i];
            if !is_finite(h) || h < floor_ || h > 350.0 { return false; }
            if n == 4095 {
                let x: F32 = cast<F32>(i%side)*dx-1000.0;
                let z: F32 = cast<F32>(i/side)*dx-1000.0;
                if x*x+z*z >= 1000000.0 && h != old { return false; }
            }
            balance = balance+cast<F64>(h)-cast<F64>(old);
            if h > old+0.5 && old < 140.0 { fill = fill+1; }
            if old < 150.0 || old > 310.0 { continue; }
            if abs(old-h) < 0.25 { ridges = ridges+1; }
            if old-h < 6.0 { continue; }
            deep = deep+1;
            let mut connected: Bool = false;
            for k in 0..9 {
                let t: USize = i-side-1+side*(k/3)+(k%3);
                if s.base.heights[t] < old && s.stroke.heights[t] < h &&
                    s.base.heights[t]-s.stroke.heights[t] > 3.0 { connected = true; }
            }
            if connected { links = links+1; }
        }
        if n == 4095 {
            return deep > 20000 && 2*links > deep && ridges > 20000 && fill > 20000 && abs(balance) < 150.0;
        }
        return deep > 300 && 2*links > deep && ridges > 500 && fill > 300 && abs(balance) < 0.1;
    }

    // The same valley straddling a 4K tile junction. A local brush must use
    // individual samples even when the terrain itself is much larger.
    fn erosion_large(world: &AkWorld, reference: &AkTerrain) -> Bool {
        let mut s: AkLandStudio = zero<AkLandStudio>();
        ak_land_init(&mut s);
        s.stroke.cells = 4095; s.stroke.span = 4095.0;
        resize(&mut s.stroke.heights,4096*4096);
        let valley: AkTerrain = erosion_valley(64,0);
        for z in 0..65 {
            for x in 0..65 {
                s.stroke.heights[(2016+z)*4096+2016+x] = valley.heights[z*65+x];
            }
        }
        push(&mut s.stamps,AkVec3(0.5,12.0,0.5));
        if !ak_land_erode(&mut s,world,16,1.5,85.0) { return false; }
        for z in 0..65 {
            for x in 0..65 {
                if s.stroke.heights[(2016+z)*4096+2016+x] != reference.heights[z*65+x] { return false; }
            }
        }
        return true;
    }

    // A steep, continuous flank under a 128.75 m brush. Repeated strokes
    // should move sediment without digging isolated pits along grid lines.
    fn erosion_flank(world: &AkWorld) -> Bool {
        let mut s: AkLandStudio = zero<AkLandStudio>();
        ak_land_init(&mut s);
        s.stroke.cells = 4095; s.stroke.span = 4096.0;
        resize(&mut s.stroke.heights,4096*4096);
        s.values[1] = 98.06; s.values[2] = 0.0;
        push(&mut s.stamps,AkVec3(0.0,128.75,0.0));
        resize(&mut s.base.heights,288*288);
        for z in 0..288 {
            for x in 0..288 {
                let u: F32 = cast<F32>(x)-143.5;
                let v: F32 = cast<F32>(z)-143.5;
                let h: F32 = 247.0-0.60*sqrt(u*u+(v+175.0)*(v+175.0))+5.0*sin(u*0.068)*cos(v*0.03);
                s.stroke.heights[(z+1904)*4096+x+1904] = h;
                s.base.heights[z*288+x] = h;
            }
        }
        for stroke in 0..4 {
            if !ak_land_erode(&mut s,world,13,33.45,15.0) { return false; }
        }
        let mut pits: USize = 0;
        let mut mass: F64 = 0.0; let mut cut: F64 = 0.0;
        for z in 1..287 {
            for x in 1..287 {
                let i: USize = (z+1904)*4096+x+1904;
                let h: F32 = s.stroke.heights[i];
                let d: F64 = cast<F64>(h)-cast<F64>(s.base.heights[z*288+x]);
                mass = mass+d;
                if d >= 0.0 { continue; }
                cut = cut-d;
                let curve: F32 = s.stroke.heights[i-1]+s.stroke.heights[i+1]+
                    s.stroke.heights[i-4096]+s.stroke.heights[i+4096]-4.0*h;
                if abs(curve) > 4.0 { return false; }
                let mut outlet: Bool = false;
                for k in 0..9 {
                    if s.stroke.heights[i-4097+(k/3)*4096+k%3] < h { outlet = true; }
                }
                if !outlet { pits = pits+1; }
            }
        }
        return pits <= 2 && cut > 3000.0 && abs(mass) < 0.05;
    }

    // Count runs with at least 20 cm of incision across a slope. A larger
    // watershed should increase channel width, not the brush footprint.
    fn erosion_sizes(world: &AkWorld) -> Bool {
        let mut s: AkLandStudio = zero<AkLandStudio>();
        ak_land_init(&mut s);
        s.base = ak_terrain_generate(287,287.0,0.0,5);
        s.values[1] = 0.7; s.values[2] = 0.35;
        push(&mut s.stamps,AkVec3(0.0,100.0,0.0));
        for z in 0..288 {
            for x in 0..288 {
                let u: F32 = cast<F32>(x)-143.5;
                let v: F32 = cast<F32>(z)-143.5;
                s.base.heights[z*288+x] = 247.0-0.60*sqrt(u*u+(v+175.0)*(v+175.0))+5.0*sin(u*0.068)*cos(v*0.03);
            }
        }
        s.stroke = ak_terrain_copy(&s.base);
        if ak_land_erode_scaled(&mut s,world,16,1.5,50.0,0.0) ||
            ak_land_erode_scaled(&mut s,world,16,1.5,50.0,16.1) { return false; }
        if !ak_land_erode(&mut s,world,16,1.5,50.0) { return false; }
        let prior: AkTerrain = ak_terrain_copy(&s.stroke);
        let sizes: Array<F32,4> = array<Array<F32,4>>(0.25,1.0,4.0,16.0);
        let mut previous: F32 = 0.0;
        for t in 0..4 {
            s.stroke = ak_terrain_copy(&s.base);
            if !ak_land_erode_scaled(&mut s,world,16,1.5,50.0,sizes[t]) { return false; }
            let mut volume: F64 = 0.0;
            let mut runs: USize = 0; let mut width: USize = 0;
            let mut short: USize = 0; let mut medium: USize = 0; let mut wide: USize = 0;
            for z in 0..288 {
                let mut span: USize = 0;
                for x in 0..288 {
                    let k: USize = z*288+x;
                    let h: F32 = s.stroke.heights[k];
                    if !is_finite(h) || (t == 1 && h != prior.heights[k]) { return false; }
                    let u: F32 = cast<F32>(x)-143.5; let v: F32 = cast<F32>(z)-143.5;
                    if u*u+v*v >= 10000.0 && h != s.base.heights[k] { return false; }
                    volume = volume+cast<F64>(h)-cast<F64>(s.base.heights[k]);
                    if z < 100 || z >= 190 { continue; }
                    if s.base.heights[k]-h > 0.2 { span = span+1; continue; }
                    if span == 0 { continue; }
                    if span <= 3 { short = short+1; }
                    if span >= 4 && span < 12 { medium = medium+1; }
                    if span >= 20 { wide = wide+1; }
                    runs = runs+1; width = width+span; span = 0;
                }
            }
            if abs(volume) > 0.05 || runs == 0 { return false; }
            if t == 2 && (short < 10 || medium < 10 || wide < 10) { return false; }
            let mean: F32 = cast<F32>(width)/cast<F32>(runs);
            if mean < 1.2*previous { return false; }
            previous = mean;
        }
        return true;
    }

    fn main() -> I32 {
        let mut world: AkWorld = zero<AkWorld>();
        let mut s: AkLandStudio = zero<AkLandStudio>();
        ak_land_init(&mut s);
        let origin: AkVec3 = AkVec3(0.0,12.0,0.0);
        push(&mut s.stamps,origin);
        s.stroke = ak_terrain_generate(64,64.0,0.0,5);
        if ak_land_erode(&mut s,&world,16,1.5,50.0) { return 1; }
        s.base = erosion_valley(64,0);
        s.stroke = ak_terrain_copy(&s.base);
        if ak_land_erode(&mut s,&world,0,1.5,50.0) || ak_land_erode(&mut s,&world,65,1.5,50.0) ||
            ak_land_erode(&mut s,&world,16,0.0,50.0) || ak_land_erode(&mut s,&world,16,1.5,90.0) { return 2; }
        s.erase = true;
        if ak_land_erode(&mut s,&world,16,1.5,85.0) { return 3; }
        if !ak_land_erode(&mut s,&world,16,1.5,25.0) { return 4; }
        s.stroke = ak_terrain_copy(&s.base);
        s.erase = false;
        if !ak_land_erode(&mut s,&world,16,1.5,85.0) { return 5; }
        let mut mass: F64 = 0.0;
        let mut cut: USize = 0; let mut fill: USize = 0;
        let mut potential: F64 = 0.0;
        for i in 0..len(&s.stroke.heights) {
            let x: F32 = cast<F32>(i%65)-32.0; let z: F32 = cast<F32>(i/65)-32.0;
            let h: F32 = s.stroke.heights[i]; let old: F32 = s.base.heights[i];
            if !is_finite(h) || s.stroke.paint[i] != s.base.paint[i] { return 6; }
            if x*x+z*z >= 144.0 && h != old { return 7; }
            if h < old { cut = cut+1; }
            if h > old { fill = fill+1; }
            mass = mass+cast<F64>(h)-cast<F64>(old);
            potential = potential+cast<F64>(h)*cast<F64>(h)-cast<F64>(old)*cast<F64>(old);
        }
        if cut < 20 || fill < 20 || abs(mass) > 0.001 || potential >= 0.0 { return 8; }
        let result: AkTerrain = ak_terrain_copy(&s.stroke);
        s.stroke = ak_terrain_copy(&s.base);
        if !ak_land_erode(&mut s,&world,16,2.25,85.0) { return 9; }
        let mut distinct: USize = 0;
        for i in 0..len(&result.heights) {
            if result.heights[i] != s.stroke.heights[i] { distinct = distinct+1; }
        }
        if distinct < 20 { return 10; }
        s.base = erosion_valley(32,0);
        s.stroke = ak_terrain_copy(&s.base);
        resize(&mut world.entities,1);
        world.entities[0].terrain = erosion_valley(32,32);
        push(&mut s.adjacent,AkLandNeighbor(0,AkVec3(32.0,0.0,0.0),zero<AkTerrain>()));
        resize(&mut s.stamps,0);
        for i in 0..5 { push(&mut s.stamps,AkVec3(16.0,12.0,0.0)); }
        if !ak_land_erode(&mut s,&world,16,1.5,85.0) || s.adjacent[0].stroke.cells != 32 { return 11; }
        for z in 0..33 {
            for x in 0..33 {
                let at: USize = (z+16)*65+x;
                if s.stroke.heights[z*33+x] != result.heights[at] ||
                    s.adjacent[0].stroke.heights[z*33+x] != result.heights[at+32] { return 12; }
            }
        }
        // A wide channel must agree exactly on both sides of the join.
        let mut whole: AkLandStudio = zero<AkLandStudio>();
        ak_land_init(&mut whole);
        whole.stroke = erosion_valley(64,0);
        push(&mut whole.stamps,origin);
        s.stroke = ak_terrain_copy(&s.base);
        s.adjacent[0].stroke = zero<AkTerrain>();
        if !ak_land_erode_scaled(&mut whole,&world,16,1.5,85.0,4.0) ||
            !ak_land_erode_scaled(&mut s,&world,16,1.5,85.0,4.0) || s.adjacent[0].stroke.cells != 32 { return 18; }
        for z in 0..33 {
            for x in 0..33 {
                let at: USize = (z+16)*65+x;
                if s.stroke.heights[z*33+x] != whole.stroke.heights[at] ||
                    s.adjacent[0].stroke.heights[z*33+x] != whole.stroke.heights[at+32] { return 19; }
            }
        }
        if !erosion_sizes(&world) { return 20; }
        if !erosion_cone(&world,256) { return 13; }
        if os_arg_count() != 0 {
            let arg: Buffer<U8> = os_arg(0);
            if os_arg_count() != 1 || !ak_text_equal(slice(&arg,0,len(&arg)),utf8_bytes("--4k")) { return 15; }
            if !erosion_cone(&world,4095) { return 16; }
            if !erosion_flank(&world) { return 17; }
            os_console(utf8_bytes("4096 x 4096 drainage, connected gullies and deposition passed\n"),false);
        }
        if !erosion_large(&world,&result) { return 14; }
        os_console(utf8_bytes("Erosion downhill transport, sediment balance, variable channel widths, strata, talus, mask, repeated dabs, seams, cone gullies and 4K junction passed\n"),false);
        return 0;
    }
}
