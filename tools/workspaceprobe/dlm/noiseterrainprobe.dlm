module ak.noiseterrainprobe
import ak.editor.interaction

native {
    fn main() -> I32 {
        let mut s: AkLandStudio = zero<AkLandStudio>();
        ak_land_init(&mut s);
        let mut world: AkWorld = zero<AkWorld>();
        resize(&mut world.entities,1);
        world.entities[0].terrain = ak_terrain_generate(64,32.0,0.0,31);
        push(&mut s.adjacent,AkLandNeighbor(0,AkVec3(32.0,0.0,0.0),zero<AkTerrain>()));
        s.base = ak_terrain_generate(64,32.0,0.0,17);
        s.stroke = ak_terrain_copy(&s.base);
        let p: AkVec3 = AkVec3(15.75,0.0,0.25);
        ak_land_dab(&mut s,&world,5,p);
        if !s.changed || s.adjacent[0].stroke.cells != 64 { return 1; }
        let first: AkTerrain = ak_terrain_copy(&s.stroke);
        for j in 0..32 { ak_land_dab(&mut s,&world,5,p); }
        let mut changed: USize = 0;
        for j in 0..65 {
            if s.stroke.heights[j*65+64] != s.adjacent[0].stroke.heights[j*65] { return 2; }
            for k in 0..65 {
                let i: USize = j*65+k;
                let h: F32 = s.stroke.heights[i];
                if h != first.heights[i] || abs(h) > s.values[1] { return 3; }
                if h != 0.0 { changed = changed+1; }
                if k < 58 && h != 0.0 { return 4; }
            }
        }
        if changed < 24 { return 5; }
        // A separate pass can add height. Shift removes the same displacement.
        ak_land_abort(&mut s);
        s.base = ak_terrain_copy(&first);
        s.stroke = ak_terrain_copy(&first);
        ak_land_dab(&mut s,&world,5,p);
        for i in 0..4225 { if s.stroke.heights[i] != 2.0*first.heights[i] { return 6; } }
        ak_land_abort(&mut s);
        s.stroke = ak_terrain_copy(&first);
        s.erase = true;
        ak_land_dab(&mut s,&world,5,p);
        for i in 0..4225 { if abs(s.stroke.heights[i]) > 0.000001 { return 7; } }
        // A large footprint has slowly varying relief throughout its core.
        if !ak_terrain_stamp(&mut s.stroke,5,0.0,0.0,12.0,1.0,1.0,1.0,0,false) { return 8; }
        for j in 24..40 {
            for k in 24..40 {
                let i: USize = j*65+k;
                if abs(s.stroke.heights[i]-s.stroke.heights[i+1]) > 0.23 ||
                    abs(s.stroke.heights[i]-s.stroke.heights[i+65]) > 0.23 { return 9; }
            }
        }
        os_console(utf8_bytes("Sculpt Noise coverage, adjacent tiles, Shift reversal and smooth spatial sampling passed\n"),false);
        return 0;
    }
}
