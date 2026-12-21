module ak.armory
import ak.geometry

native {
    // SI at runtime. Pressure and stiffness in the material library use MPa and GPa.
    record AkBarrier repr(C) {
        preset: U32; sound: F32; strength: F32; modulus: F32; loss: F32; deformation: F32;
        dissipation: F32; thickness: F32; wear: F32;
    }
    record AkSolidProfile repr(C) {
        density: F32; sound: F32; strength: F32; modulus: F32; loss: F32; deformation: F32;
        friction: F32; restitution: F32;
    }

    fn ak_barrier_valid(p: AkBarrier) -> Bool {
        return p.preset >= 1 && p.preset <= 40 && p.sound >= 1.0 && p.sound <= 20000.0 &&
            p.strength >= 0.001 && p.strength <= 100000.0 && p.modulus >= 0.001 && p.modulus <= 2000.0 &&
            p.loss >= 0.0 && p.loss <= 1.0 && p.dissipation >= 0.0 && p.dissipation <= 1.0 &&
            p.thickness >= 0.0 && p.thickness <= 1000.0 && p.deformation >= 0.000001 && p.deformation <= 10.0 &&
            p.wear >= 0.0 && p.wear <= 1.0;
    }

    // Mode 0 is semi, 1 held, 2 burst. No magazine means no weapon component.
    record AkWeaponProfile repr(C) {
        magazine: U32; reserve: U32; mode: U32; burst: U32; pellets: U32; kind: U32; layers: U32;
        passes: U32; bounces: U32; instant: U32; input: U32; tracer: F32;
        rpm: F32; reload: F32; speed: F32; mass: F32; diameter: F32; drag: F32; gravity: F32;
        range: F32; power: F32; spread: F32; recoil: F32; muzzle: F32; air: F32; wind: AkVec3; blast: F32;
    }
    record AkMagazine repr(C) {
        rounds: U32; spare: U32; burst: U32; held: Bool; aim: AkVec3; timer: F64; loading: F64; shots: U64;
        last: U32; material: U32; distance: F32; path: F32; spent: F32; remaining: F32;
    }

    fn ak_weapon_default(style: U32) -> AkWeaponProfile {
        let mut p: AkWeaponProfile = zero<AkWeaponProfile>();
        p.magazine = 30; p.reserve = 120; p.mode = 1; p.burst = 3; p.pellets = 1;
        p.layers = 4294967295; p.passes = 4; p.bounces = 2;
        p.rpm = 600.0; p.reload = 1.8; p.speed = 320.0; p.mass = 0.008; p.diameter = 0.008;
        p.drag = 0.32; p.gravity = 1.0; p.range = 600.0; p.power = 35.0; p.recoil = 1.0; p.air = 1.2; p.tracer = 0.025;
        if style == 1 {
            p.mode = 0; p.instant = 1; p.rpm = 240.0; p.magazine = 12; p.reserve = 48;
        } else if style == 2 {
            p.mode = 0; p.pellets = 8; p.spread = 0.09; p.rpm = 90.0; p.power = 13.0;
            p.magazine = 6; p.reserve = 30; p.mass = 0.002; p.diameter = 0.005; p.range = 100.0;
        }
        return p;
    }

    fn ak_magazine_new(p: AkWeaponProfile) -> AkMagazine {
        let mut m: AkMagazine = zero<AkMagazine>();
        m.rounds = p.magazine; m.spare = p.reserve;
        return m;
    }

    fn ak_weapon_valid(p: AkWeaponProfile) -> Bool {
        return p.magazine >= 1 && p.magazine <= 100000 && p.reserve <= 10000000 && p.mode <= 2 &&
            p.burst >= 1 && p.burst <= 64 && p.pellets >= 1 && p.pellets <= 32 && p.kind <= 4 &&
            p.layers != 0 && p.passes <= 8 && p.bounces <= 8 && p.instant <= 1 && p.input <= 2 && p.tracer >= 0.0 && p.tracer <= 10.0 &&
            p.rpm >= 1.0 && p.rpm <= 6000.0 && p.reload >= 0.01 && p.reload <= 3600.0 &&
            p.speed >= 1.0 && p.speed <= 20000.0 && p.mass >= 0.000001 && p.mass <= 1000.0 &&
            p.diameter >= 0.0001 && p.diameter <= 5.0 && p.drag >= 0.0 && p.drag <= 10.0 &&
            p.gravity >= 0.0 && p.gravity <= 100.0 && p.range >= 0.01 && p.range <= 100000.0 &&
            p.power >= 0.0 && p.power <= 1.0e7 && p.spread >= 0.0 && p.spread <= 1.570797 &&
            p.recoil >= 0.0 && p.recoil <= 10.0 && p.muzzle >= 0.0 && p.muzzle <= 100.0 &&
            p.air >= 0.0 && p.air <= 2000.0 && ak_geo_vec_finite(p.wind) &&
            ak_geo_length_squared(p.wind) <= 1.0e6 && p.blast >= 0.0 && p.blast <= 10000.0;
    }

    fn ak_solid_name(id: U32) -> Utf8 {
        if id == 1 { return "Steel"; }
        if id == 2 { return "Wood"; }
        if id == 3 { return "Glass"; }
        if id == 4 { return "Concrete"; }
        if id == 5 { return "Brick"; }
        if id == 6 { return "Aluminum"; }
        if id == 7 { return "Stone"; }
        if id == 8 { return "Plastic"; }
        if id == 9 { return "Rubber"; }
        if id == 10 { return "Reinforced concrete"; }
        if id == 11 { return "Laminate"; }
        if id == 12 { return "Body panel"; }
        if id == 13 { return "Tungsten"; }
        if id == 14 { return "Cast iron"; }
        if id == 15 { return "Ceramic"; }
        if id == 16 { return "Foam"; }
        if id == 17 { return "Aerated block"; }
        if id == 18 { return "Fabric"; }
        if id == 19 { return "Leather"; }
        if id == 20 { return "Water"; }
        if id == 21 { return "Soft tissue"; }
        if id == 22 { return "Earth"; }
        if id == 23 { return "Sand"; }
        if id == 24 { return "Gravel"; }
        if id == 25 { return "Crushed stone"; }
        if id == 26 { return "Asphalt"; }
        if id == 27 { return "Paving slab"; }
        if id == 28 { return "Adobe"; }
        if id == 29 { return "Clay"; }
        if id == 30 { return "Alabaster"; }
        if id == 31 { return "Cement"; }
        if id == 32 { return "SIP panel"; }
        if id == 33 { return "Polystyrene"; }
        if id == 34 { return "PVC"; }
        if id == 35 { return "Natural rubber"; }
        if id == 36 { return "Armor I"; }
        if id == 37 { return "Armor II"; }
        if id == 38 { return "Armor III"; }
        if id == 39 { return "Armor IV"; }
        if id == 40 { return "Armor V"; }
        return "Solid stop";
    }

    // Authored game presets. IDs are stable, while every collider saves its own editable snapshot.
    fn ak_solid_profile(id: U32) -> AkSolidProfile {
        if id == 1 { return AkSolidProfile(7850.0,5100.0,350.0,200.0,0.1,0.005,0.42,0.38); } // Steel
        if id == 2 { return AkSolidProfile(600.0,4000.0,70.0,10.0,0.3,0.01,0.48,0.31); } // Wood
        if id == 3 { return AkSolidProfile(2500.0,5000.0,50.0,70.0,0.2,0.0005,0.28,0.26); } // Glass
        if id == 4 { return AkSolidProfile(2400.0,3200.0,3.0,25.0,0.2,0.001,0.66,0.16); } // Concrete
        if id == 5 { return AkSolidProfile(1900.0,3500.0,17.0,17.0,0.2,0.001,0.57,0.19); } // Brick
        if id == 6 { return AkSolidProfile(2700.0,5000.0,70.0,70.0,0.15,0.005,0.37,0.34); } // Aluminum
        if id == 7 { return AkSolidProfile(2600.0,4500.0,80.0,55.0,0.22,0.001,0.61,0.14); } // Stone
        if id == 8 { return AkSolidProfile(950.0,2200.0,30.0,2.0,0.2,0.01,0.32,0.42); } // Plastic
        if id == 9 { return AkSolidProfile(1100.0,1450.0,20.0,0.01,0.4,0.1,0.88,0.74); } // Rubber
        if id == 10 { return AkSolidProfile(2500.0,4000.0,20.0,30.0,0.15,0.002,0.65,0.16); } // Reinforced concrete
        if id == 11 { return AkSolidProfile(2500.0,4000.0,100.0,70.0,0.1,0.005,0.3,0.25); } // Laminate
        if id == 12 { return AkSolidProfile(7800.0,5100.0,250.0,210.0,0.15,0.005,0.35,0.31); } // Body panel
        if id == 13 { return AkSolidProfile(19250.0,5170.0,750.0,400.0,0.1,0.001,0.38,0.33); } // Tungsten
        if id == 14 { return AkSolidProfile(7200.0,4500.0,200.0,100.0,0.1,0.005,0.46,0.25); } // Cast iron
        if id == 15 { return AkSolidProfile(3200.0,6000.0,100.0,150.0,0.1,0.0005,0.39,0.28); } // Ceramic
        if id == 16 { return AkSolidProfile(50.0,300.0,0.1,0.01,0.5,0.05,0.47,0.08); } // Foam
        if id == 17 { return AkSolidProfile(600.0,1500.0,1.5,2.0,0.3,0.005,0.62,0.11); } // Aerated block
        if id == 18 { return AkSolidProfile(100.0,1500.0,1.0,1.0,0.5,0.05,0.52,0.07); } // Fabric
        if id == 19 { return AkSolidProfile(900.0,1640.0,20.0,0.5,0.3,0.02,0.48,0.14); } // Leather
        if id == 20 { return AkSolidProfile(1000.0,1480.0,0.1,2.2,0.7,0.1,0.02,0.0); } // Water
        if id == 21 { return AkSolidProfile(1000.0,1540.0,0.1,0.05,0.7,0.05,0.41,0.05); } // Soft tissue
        if id == 22 { return AkSolidProfile(1600.0,1500.0,1.0,0.1,0.4,0.05,0.66,0.09); } // Earth
        if id == 23 { return AkSolidProfile(1600.0,800.0,0.5,0.05,0.4,0.05,0.62,0.03); } // Sand
        if id == 24 { return AkSolidProfile(1800.0,2000.0,5.0,0.2,0.3,0.02,0.64,0.12); } // Gravel
        if id == 25 { return AkSolidProfile(1700.0,2000.0,10.0,15.0,0.3,0.01,0.68,0.13); } // Crushed stone
        if id == 26 { return AkSolidProfile(2300.0,2500.0,2.0,5.0,0.25,0.005,0.72,0.09); } // Asphalt
        if id == 27 { return AkSolidProfile(2400.0,3500.0,5.0,30.0,0.2,0.002,0.67,0.14); } // Paving slab
        if id == 28 { return AkSolidProfile(1800.0,1200.0,1.0,0.5,0.35,0.01,0.59,0.1); } // Adobe
        if id == 29 { return AkSolidProfile(1600.0,1500.0,5.0,1.0,0.3,0.02,0.53,0.06); } // Clay
        if id == 30 { return AkSolidProfile(2300.0,3000.0,20.0,40.0,0.2,0.001,0.45,0.22); } // Alabaster
        if id == 31 { return AkSolidProfile(3100.0,3000.0,2.0,20.0,0.2,0.002,0.54,0.13); } // Cement
        if id == 32 { return AkSolidProfile(600.0,2000.0,3.0,4.0,0.3,0.01,0.47,0.18); } // SIP panel
        if id == 33 { return AkSolidProfile(1050.0,2350.0,3.0,3.0,0.2,0.01,0.36,0.26); } // Polystyrene
        if id == 34 { return AkSolidProfile(1400.0,2380.0,50.0,3.0,0.2,0.01,0.37,0.27); } // PVC
        if id == 35 { return AkSolidProfile(920.0,1450.0,20.0,0.01,0.4,0.1,0.9,0.8); } // Natural rubber
        if id == 36 { return AkSolidProfile(1000.0,1500.0,20.0,0.5,0.5,0.02,0.42,0.16); } // Armor I
        if id == 37 { return AkSolidProfile(1100.0,2000.0,40.0,1.0,0.45,0.015,0.42,0.16); } // Armor II
        if id == 38 { return AkSolidProfile(1200.0,2500.0,80.0,2.0,0.4,0.01,0.42,0.15); } // Armor III
        if id == 39 { return AkSolidProfile(1400.0,3000.0,150.0,3.0,0.35,0.005,0.4,0.15); } // Armor IV
        if id == 40 { return AkSolidProfile(3500.0,6000.0,1500.0,200.0,0.05,0.001,0.4,0.14); } // Armor V
        return zero<AkSolidProfile>();
    }
}
