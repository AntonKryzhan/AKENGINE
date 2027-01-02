module ak.armory
import ak.geometry
import ak.world

native {
    record AkRotor repr(C) {
        length: F32; rate: F32; lift: F32; align: F32; specific: F32; cooling: F32; damping: F32;
    }
    record AkBreakProfile repr(C) {
        cells: U32; style: U32; seed: U32; budget: U32; grain: U32;
        radius: F32; threshold: F32; toughness: F32; life: F32; stretch: F32;
        specific: F32; conductivity: F32; soften: F32; heat: F32; latent: F32;
    }
    record AkCutBlock repr(C) { center: AkVec3; half: AkVec3; }
    record AkCutVolume repr(C) {
        low: USize; high: USize; collider: USize; kind: U32; extent: AkVec3; step: AkVec3; nx: USize; ny: USize; nz: USize;
        bits_: Buffer<U32>; flat: Buffer<U8>; blocks: Buffer<AkCutBlock>; dirty: Bool; initial: USize; remaining: USize; strikes: U32;
        peak: F32; heat: Buffer<F32>; active: Buffer<USize>; clock: F32;
    }
    record AkStrike repr(C) {
        collider: USize; point: AkWorldPosition; direction: AkVec3; normal: AkVec3; joules: F32; code: U32;
    }

    // Transient fracture emitters. Only event data crosses the CPU/GPU boundary.
    record AkGrainBurst repr(C) {
        origin: AkWorldPosition; normal: AkVec3; gravity: AkVec3; color: AkVec3; plane: AkVec3;
        clearance: F32; radius: F32; speed: F32; friction: F32; bounce: F32; age: F32;
        style: U32; seed: U32; stamp: U32; source: U32;
    }
    // GPU-only transient debris. All positions are relative to a fixed world cell.
    // Slots carry immutable launch data so in-flight frames can reuse their upload.
    record AkRubblePool repr(C) {
        enabled: Bool; anchor: AkWorldPosition; gravity: AkVec3; tick: U32; epoch: U32;
        serial: U32; expiry: U32; launch: Buffer<U32>; hulls: Buffer<U32>;
        pulses: Buffer<U32>; cursor: USize; clipped: U32;
        session: U32; revision: U32; sources: Buffer<U32>; members: Buffer<U32>;
        moving: Bool; reactive_until: U32; static_rows: USize; static_revision: U32;
    }
    record AkGrainPool repr(C) {
        rubble: AkRubblePool;
        gpu: Bool; compute_cuts: Bool; serial: U32; replaced: U32; events: Buffer<AkGrainBurst>;
    }
    record AkPiece repr(C) {
        tips: Array<AkVec3,8>; source: AkEntityId; origin: AkWorldPosition; velocity: AkVec3; rotation: AkQuat; spin: AkVec3; half: AkVec3;
        color: AkVec3; age: F32; life: F32; bounce: F32; friction: F32; style: U32; flags: U32;
    }
    record AkCutStats repr(C) {
        hits: U64; removed: U64; dents: U64; shed: U64; fallback: U64; overflow: U64; jobs: U64;
        physical: USize; sleeping: USize; peak: F32; heat: F64; rotation: F32; temperature: F32;
    }

    fn ak_rotor_default() -> AkRotor {
        return AkRotor(0.024,180.0,0.12,0.035,385.0,45.0,0.02);
    }

    fn ak_rotor_valid(p: AkRotor) -> Bool {
        return p.length >= 0.0001 && p.length <= 10.0 && abs(p.rate) <= 20000.0 &&
            p.lift >= 0.0 && p.lift <= 2.0 && p.align >= 0.0 && p.align <= 4.0 &&
            p.specific >= 10.0 && p.specific <= 10000.0 && p.cooling >= 0.0 && p.cooling <= 10000.0 &&
            p.damping >= 0.0 && p.damping <= 100.0;
    }

    fn ak_break_valid(p: AkBreakProfile) -> Bool {
        return p.cells >= 8 && p.cells <= 32 && p.style >= 1 && p.style <= 9 && p.budget <= 32 &&
            p.grain <= 2 && p.radius >= 0.001 && p.radius <= 100.0 && p.threshold >= 0.0 && p.threshold <= 1.0e8 &&
            p.toughness >= 0.001 && p.toughness <= 100000.0 && p.life >= 0.1 && p.life <= 60.0 &&
            p.stretch >= 1.0 && p.stretch <= 16.0 && p.specific >= 10.0 && p.specific <= 10000.0 &&
            p.conductivity >= 0.001 && p.conductivity <= 1000.0 && p.soften >= 300.0 && p.soften <= 6000.0 &&
            p.heat >= 0.0 && p.heat <= 1.0 && p.latent >= 0.0 && p.latent <= 1.0e7;
    }

    fn ak_break_name(i: U32) -> Utf8 {
        let modes: Array<Utf8,10> = array<Array<Utf8,10>>("Off","Aggregate","Timber","Metal","Glass","Polymer","Grains","Layers","Soft","Liquid");
        if i > 9 { return "Off"; }
        return modes[cast<USize>(i)];
    }

    // Shomate Cp (J/mol K), converted to J/kg K. Solid element ranges only.
    // NIST Chemistry WebBook C7429905, C7439896, C7440337, C7440508.
    fn ak_heat_curve(id: U32, kelvin: F32) -> F32 {
        let mut t: F32 = ak_math_clamp(kelvin,298.0,933.0)*0.001;
        if id == 6 { return (28.0892+t*(-5.414849+t*(8.560423+t*3.42737))-0.277375/(t*t))/0.026981539; }
        if id == 13 {
            t = ak_math_clamp(kelvin,298.0,1900.0)*0.001;
            return (23.95930+t*(2.63968+t*(1.25775-t*0.254642))-0.048407/(t*t))/0.18384;
        }
        if id == 1 || id == 14 || id == 12 {
            t = ak_math_clamp(kelvin,298.0,700.0)*0.001;
            return (18.42868+t*(24.64301+t*(-8.91372+t*9.664706))-0.012643/(t*t))/0.055845;
        }
        if id == 0 {
            t = ak_math_clamp(kelvin,298.0,1358.0)*0.001;
            return (17.72891+t*(28.0987+t*(-31.25289+t*13.97243))+0.068611/(t*t))/0.063546;
        }
        return 1.0;
    }

    // Fracture controls are independent of projectile damage and contact hardness.
    fn ak_break_default(i: U32) -> AkBreakProfile {
        if i == 1 { return AkBreakProfile(24,3,137,3,1,0.065,36.0,24.0,6.0,1.0,449.0,47.0,1570.0,0.65,240000.0); } // Steel
        if i == 2 { return AkBreakProfile(24,2,137,7,1,0.105,8.0,2.6,6.0,4.6,1600.0,0.15,550.0,0.12,600000.0); } // Wood
        if i == 3 { return AkBreakProfile(24,4,137,11,1,0.24,3.0,0.08,6.0,1.7,840.0,1.05,950.0,0.09,300000.0); } // Glass
        if i == 4 { return AkBreakProfile(24,1,137,9,1,0.17,14.0,0.42,6.0,1.0,880.0,1.7,1070.0,0.15,600000.0); } // Concrete
        if i == 5 { return AkBreakProfile(24,1,137,9,1,0.15,10.0,0.33,6.0,1.0,840.0,0.72,1250.0,0.15,600000.0); } // Brick
        if i == 6 { return AkBreakProfile(24,3,137,3,1,0.09,16.0,16.0,6.0,1.0,897.0,220.0,850.0,0.65,397000.0); } // Aluminum
        if i == 7 { return AkBreakProfile(24,1,137,9,1,0.105,25.0,0.9,6.0,1.0,800.0,2.9,1370.0,0.15,500000.0); } // Stone
        if i == 8 { return AkBreakProfile(24,5,137,4,1,0.08,10.0,3.0,6.0,1.3,1400.0,0.25,415.0,0.33,160000.0); } // Plastic
        if i == 9 { return AkBreakProfile(24,8,137,1,1,0.047,18.0,8.0,6.0,1.2,1800.0,0.16,490.0,0.39,300000.0); } // Rubber
        if i == 10 { return AkBreakProfile(24,1,137,9,1,0.118,26.0,1.6,6.0,1.0,900.0,2.3,1050.0,0.15,650000.0); } // Reinforced concrete
        if i == 11 { return AkBreakProfile(24,7,137,6,1,0.11,16.0,4.2,6.0,2.3,1040.0,0.85,590.0,0.21,220000.0); } // Laminate
        if i == 12 { return AkBreakProfile(24,3,137,3,1,0.078,10.0,13.0,6.0,1.0,449.0,48.0,1510.0,0.65,240000.0); } // Body panel
        if i == 13 { return AkBreakProfile(24,3,137,3,1,0.04,80.0,35.0,6.0,1.0,132.0,165.0,3350.0,0.65,192000.0); } // Tungsten
        if i == 14 { return AkBreakProfile(24,1,137,9,1,0.09,24.0,1.5,6.0,1.0,460.0,52.0,1340.0,0.15,228000.0); } // Cast iron
        if i == 15 { return AkBreakProfile(24,4,137,11,1,0.145,7.0,0.16,6.0,1.7,780.0,18.0,1590.0,0.09,450000.0); } // Ceramic
        if i == 16 { return AkBreakProfile(24,5,137,4,1,0.23,1.0,0.05,6.0,1.3,1400.0,0.035,370.0,0.33,80000.0); } // Foam
        if i == 17 { return AkBreakProfile(24,1,137,9,1,0.205,4.0,0.11,6.0,1.0,980.0,0.18,1000.0,0.15,500000.0); } // Aerated block
        if i == 18 { return AkBreakProfile(24,7,137,6,1,0.074,2.0,1.1,6.0,2.3,1300.0,0.06,470.0,0.21,260000.0); } // Fabric
        if i == 19 { return AkBreakProfile(24,7,137,6,1,0.066,5.0,2.5,6.0,2.3,1500.0,0.16,510.0,0.21,280000.0); } // Leather
        if i == 20 { return AkBreakProfile(24,9,137,0,1,0.19,0.0,0.01,6.0,1.0,4180.0,0.6,373.0,0.32,2257000.0); } // Water
        if i == 21 { return AkBreakProfile(24,8,137,1,1,0.077,2.0,1.5,6.0,1.2,3500.0,0.52,330.0,0.39,1300000.0); } // Soft tissue
        if i == 22 { return AkBreakProfile(24,6,137,1,1,0.17,4.0,0.14,6.0,1.0,1200.0,0.8,800.0,0.08,420000.0); } // Earth
        if i == 23 { return AkBreakProfile(24,6,137,1,1,0.19,2.0,0.06,6.0,1.0,830.0,0.3,1500.0,0.08,500000.0); } // Sand
        if i == 24 { return AkBreakProfile(24,6,137,1,1,0.126,5.0,0.4,6.0,1.0,870.0,1.2,1400.0,0.08,450000.0); } // Gravel
        if i == 25 { return AkBreakProfile(24,6,137,1,1,0.131,7.0,0.5,6.0,1.0,810.0,1.4,1410.0,0.08,440000.0); } // Crushed stone
        if i == 26 { return AkBreakProfile(24,1,137,9,1,0.103,12.0,0.8,6.0,1.0,920.0,0.75,340.0,0.15,120000.0); } // Asphalt
        if i == 27 { return AkBreakProfile(24,1,137,9,1,0.127,10.0,0.4,6.0,1.0,880.0,1.5,1060.0,0.15,620000.0); } // Paving slab
        if i == 28 { return AkBreakProfile(24,1,137,9,1,0.21,4.0,0.08,6.0,1.0,1000.0,0.65,810.0,0.15,340000.0); } // Adobe
        if i == 29 { return AkBreakProfile(24,6,137,1,1,0.16,3.0,0.17,6.0,1.0,970.0,0.9,970.0,0.08,440000.0); } // Clay
        if i == 30 { return AkBreakProfile(24,1,137,9,1,0.159,5.0,0.23,6.0,1.0,1090.0,0.56,430.0,0.15,310000.0); } // Alabaster
        if i == 31 { return AkBreakProfile(24,1,137,9,1,0.137,8.0,0.39,6.0,1.0,850.0,1.25,1000.0,0.15,510000.0); } // Cement
        if i == 32 { return AkBreakProfile(24,7,137,6,1,0.135,4.0,0.64,6.0,2.3,1340.0,0.12,390.0,0.21,130000.0); } // SIP panel
        if i == 33 { return AkBreakProfile(24,5,137,4,1,0.11,3.0,0.17,6.0,1.3,1250.0,0.18,360.0,0.33,95000.0); } // Polystyrene
        if i == 34 { return AkBreakProfile(24,5,137,4,1,0.106,8.0,1.1,6.0,1.3,920.0,0.17,355.0,0.33,110000.0); } // PVC
        if i == 35 { return AkBreakProfile(24,8,137,1,1,0.055,16.0,9.0,6.0,1.2,1850.0,0.14,480.0,0.39,280000.0); } // Natural rubber
        if i == 36 { return AkBreakProfile(24,7,137,6,1,0.1,15.0,4.0,6.0,2.3,1250.0,0.35,530.0,0.21,190000.0); } // Armor I
        if i == 37 { return AkBreakProfile(24,7,137,6,1,0.09,20.0,6.0,6.0,2.3,1180.0,0.43,575.0,0.21,210000.0); } // Armor II
        if i == 38 { return AkBreakProfile(24,7,137,6,1,0.08,25.0,8.0,6.0,2.3,1120.0,0.5,610.0,0.21,240000.0); } // Armor III
        if i == 39 { return AkBreakProfile(24,7,137,6,1,0.07,35.0,12.0,6.0,2.3,1000.0,0.6,655.0,0.21,260000.0); } // Armor IV
        if i == 40 { return AkBreakProfile(24,7,137,6,1,0.06,46.0,16.0,6.0,2.3,940.0,0.8,700.0,0.21,300000.0); } // Armor V
        return zero<AkBreakProfile>();
    }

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
        range: F32; power: F32; spread: F32; recoil: F32; muzzle: F32; air: F32; wind: AkVec3; blast: F32; rotor: AkRotor;
    }
    record AkMagazine repr(C) {
        rounds: U32; spare: U32; burst: U32; held: Bool; aim: AkVec3; timer: F64; loading: F64; shots: U64;
        last: U32; material: U32; distance: F32; path: F32; spent: F32; remaining: F32;
    }

    fn ak_weapon_default(style: U32) -> AkWeaponProfile {
        let mut p: AkWeaponProfile = zero<AkWeaponProfile>();
        p.magazine = 30; p.reserve = 120; p.mode = 1; p.burst = 3; p.pellets = 1;
        p.layers = 4294967295; p.passes = 4; p.bounces = 4;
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
        return (p.rotor.length == 0.0 || (p.instant == 0 && ak_rotor_valid(p.rotor))) && p.magazine >= 1 && p.magazine <= 100000 && p.reserve <= 10000000 && p.mode <= 2 &&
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
