module ak.editor.numbers
import ak.editor.weather

native {
    record AkNumberDrag repr(C) { field_: USize; x: I32; start: F64; moved: Bool; track: I32; }

    fn ak_sky_number(f: USize) -> Bool {
        return (f >= 940 && f < 954) || (f >= 955 && f < 959);
    }

    fn ak_number_field(f: USize) -> Bool {
        if f >= 821 && f <= 826 { return true; }
        return ak_sky_number(f) || f == 930 || (f >= 920 && f <= 929) || (f >= 2 && f <= 16) || (f >= 19 && f <= 25) || (f >= 28 && f <= 33) ||
            (f >= 39 && f <= 46) || (f >= 50 && f <= 61) || f == 65 || f == 66 ||
            (f >= 70 && f <= 76) || (f >= 78 && f <= 80) || (f >= 82 && f <= 101) ||
            (f >= 103 && f <= 111) || (f >= 114 && f <= 131) || (f >= 133 && f <= 148) ||
            (f >= 154 && f < 230) || (f >= 232 && f <= 241) || (f >= 248 && f <= 268) ||
            (f >= 850 && f <= 911) || (f >= 282 && f <= 295) || (f >= 302 && f <= 326) || f == 328 || f == 332 || f == 333 || f == 402 ||
            (f >= 406 && f <= 416) || (f >= 420 && f <= 426) || f == 430 || f == 433 || f == 434 ||
            (f >= 500 && f <= 505) || (f >= 507 && f <= 514) || (f >= 523 && f <= 530) ||
            (f >= 543 && f <= 548) || (f >= 550 && f <= 559) || (f >= 603 && f <= 622) || (f >= 631 && f <= 639) ||
            (f >= 651 && f <= 662) || (f >= 710 && f < 766) || (f >= 785 && f <= 819) || (f >= 830 && f < 850);
    }

    fn ak_number_parse(text: &mut Buffer<U8>, value: &mut F64) -> Bool {
        if len(&*text) == 0 || len(&*text) > 128 { return false; }
        let mut digits: Bool = false;
        let mut point: Bool = false;
        let mut exponent: Bool = false;
        for i in 0..len(&*text) {
            let c: U8 = text[i];
            if c >= 48 && c <= 57 { digits = true; }
            else if (c == 44 || c == 46) && !point && !exponent { text[i] = U8(46); point = true; }
            else if (c == 69 || c == 101) && digits && !exponent { exponent = true; digits = false; }
            else if (c != 43 && c != 45) || (i != 0 && text[i-1] != 69 && text[i-1] != 101) { return false; }
        }
        if !digits { return false; }
        *value = parse_decimal_f64(slice(&*text,0,len(&*text)));
        return is_finite(*value);
    }

    fn ak_weather_bound(i: USize, n: F32) -> F32 {
        if i >= 11 { return 0.0; }
        let low: Array<F32,11> = array<Array<F32,11>>(0.0,0.0,0.0,0.0,-100.0,0.0,0.0,-1000000.0,-1000000.0,0.0,0.001);
        let high: Array<F32,11> = array<Array<F32,11>>(24.0,864000.0,10.0,1.0,100.0,5.0,8.0,1000000.0,1000000.0,2.0,100.0);
        return ak_math_clamp(n,low[i],high[i]);
    }

    fn ak_post_bound(doc: &AkDocument, k: USize, n: F32) -> F32 {
        let mut v: F32 = n;
        if k >= 62 && k < 82 { v = ak_math_clamp(v,ak_optic_limit(k-62,false),ak_optic_limit(k-62,true)); }
        else if k < 16 { v = ak_math_clamp(v,ak_post_limit(k,false),ak_post_limit(k,true)); }
        else if k >= 17 && k < 37 { v = ak_math_clamp(v,ak_akari_limit(k-17,false),ak_akari_limit(k-17,true)); }
        else if k >= 38 && k < 54 {
            v = ak_math_clamp(v,ak_film_limit(k-38,false),ak_film_limit(k-38,true));
            let mut p: AkPost = doc.live.scene.world.post;
            if !ak_post_valid(p) { p = ak_post_defaults(); }
            if k == 40 { v = ak_geo_min_scalar(v,p.film[3]); }
            if k == 41 { v = ak_geo_max_scalar(v,p.film[2]); }
        } else if k == 55 { return ak_math_clamp(v,0.0,86400.0); }
        else if k == 56 { return ak_math_clamp(v,0.0,3600.0); }
        else if k == 57 { return floor(ak_math_clamp(v,0.0,cast<F32>(len(&doc.live.scene.world.slots)))+0.5); }
        else if k >= 58 && k <= 60 {
            let a: F32 = ak_shot_value(doc,4+(k-57)%3);
            let b: F32 = ak_shot_value(doc,4+(k-56)%3);
            let limit: F32 = sqrt(ak_geo_max_scalar(0.0,999999700000.0-a*a-b*b));
            return ak_math_clamp(v,-limit,limit);
        } else if k == 61 { return ak_math_clamp(v,-720.0,720.0); }
        else { return floor(ak_math_saturate(v)+0.5); }
        // Preserve legacy AA weights. Larger entries select discrete FSR modes.
        if k == 13 && v > 0.97 { return ak_fsr_value(cast<USize>(floor(v+0.5))); }
        if k == 1 || k == 17 || k == 24 || k == 30 || k == 49 || k == 62 { v = floor(v+0.5); }
        return v;
    }

    fn ak_number_integer(f: USize) -> Bool {
        if (f >= 785 && f < 788) || (f >= 817 && f < 820) || f == 789 || f == 793 { return true; }
        if f >= 511 && f <= 514 { return true; }
        if f >= 554 && f <= 559 { return true; }
        if (f >= 821 && f <= 823) || f == 826 { return true; }
        return f == 953 || (f >= 922 && f <= 928) || (f >= 889 && f <= 892) || f == 850 || f == 851 || f == 854 || f == 855 || (f >= 871 && f <= 873) || (f >= 11 && f <= 13) || f == 50 || (f >= 57 && f <= 61) || f == 75 || f == 76 ||
            f == 78 || f == 82 || (f >= 114 && f <= 118) || f == 122 || f == 130 || f == 169 ||
            f == 185 || f == 192 || f == 198 || f == 217 || f == 222 || f == 225 || f == 328 ||
            f == 232 || f == 233 || f == 266 || f == 267 || f == 332 || f == 333 || f == 402 || f == 547 || f == 548 ||
            (f >= 710 && f != 717 && f != 764 && f < 766) || f == 830;
    }

    fn ak_number_wide(f: USize) -> Bool {
        return f <= 4 || (f >= 11 && f <= 13) || (f >= 234 && f <= 241) || (f >= 248 && f <= 268);
    }

    fn ak_number_step(f: USize) -> F64 {
        if f == 557 { return 1.0; }
        if f >= 550 && f <= 552 { return 0.25; }
        if f == 553 { return 0.05; }
        if f == 512 { return 1.0; }
        if f == 511 || f == 513 || f == 514 { return 0.125; }
        if f >= 821 && f <= 823 { return 0.125; }
        if f >= 955 && f < 959 { return 0.01; }
        if f >= 824 && f <= 826 { return 1.0; }
        if f >= 940 && f < 954 {
            let step: Array<F64,14> = array<Array<F64,14>>(0.005,0.01,0.01,0.002,0.002,0.005,0.005,0.005,0.005,0.1,1.0,0.1,0.005,0.25);
            return step[f-940];
        }
        if f == 930 { return 0.01; }
        if f == 920 || f == 921 || f == 929 { return 0.1; }
        if f == 922 { return 1.0; }
        if f >= 850 && f <= 911 {
            if f == 910 || f == 911 { return 1.0; }
            if ak_number_integer(f) || f == 852 || f == 860 || f == 865 || f == 875 || f == 878 { return 1.0; }
            return 0.01;
        }
        if f == 264 { return 0.1; }
        if f == 265 || f == 268 { return 0.01; }
        if f == 830 { return 0.125; }
        if f == 839 || f == 842 || f == 846 { return 0.25; }
        if f == 833 { return 0.001; }
        if f >= 830 && f < 850 { return 0.01; }
        if f == 787 || f == 818 || f == 819 { return 1.0; }
        if f == 788 { return 0.5; }
        if f == 790 { return 0.01; }
        if f == 794 { return 0.05; }
        if f == 791 || f == 792 || f == 795 { return 0.25; }
        if f >= 796 && f < 800 { return 0.25; }
        if f == 805 || f == 812 || f == 814 { return 0.25; }
        if f == 806 || f == 807 || f == 808 || f == 811 { return 0.5; }
        if f == 800 || f == 804 || f == 813 { return 0.05; }
        if f >= 710 && f < 766 {
            if f == 717 || f == 764 { return 0.01; }
            return cast<F64>(ak_graphics_range(f-710).step)*0.1;
        }
        if ak_number_integer(f) { return 0.125; }
        if f >= 157 && f <= 167 {
            let steps: Array<F64,11> = array<Array<F64,11>>(0.05,6.0,0.02,0.005,0.05,0.0002,0.0001,0.05,0.025,0.0025,0.005);
            return steps[f-157];
        }
        if f == 15 || f == 215 || f == 221 || f == 220 { return 0.001; }
        if (f >= 5 && f <= 7) || f == 14 || f == 24 || f == 25 || f == 87 || f == 140 || f == 229 { return 0.5; }
        if f == 16 || f == 416 || f == 422 { return 1.0; }
        if f == 180 || f == 182 || f == 214 || f == 218 || (f >= 302 && f <= 309) { return 0.1; }
        return 0.01;
    }

    fn ak_number_bound(doc: &AkDocument, f: USize, n: F32) -> F32 {
        if f >= 821 && f <= 826 {
            if f == 824 { return ak_math_clamp(n,1.0,1000000.0); }
            if f == 825 { return ak_math_clamp(n,0.0,100000.0); }
            if f == 826 { return ak_math_clamp(n,0.0,255.0); }
            if ak_ecs_row(&doc.live.scene.world,doc.live.selected) == 0 { return 0.0; }
            let r: AkRegionSource = doc.live.scene.world.entities[cast<USize>(doc.live.selected.index)-1].region;
            if f == 821 { return ak_math_clamp(n,0.0,cast<F32>(r.preload)); }
            if f == 822 { return ak_math_clamp(n,cast<F32>(r.active),cast<F32>(r.retain)); }
            return ak_math_clamp(n,cast<F32>(r.preload),16.0);
        }
        if f >= 955 && f < 959 { return ak_math_clamp(n,0.0,2.0); }
        if f >= 940 && f < 954 {
            let i: USize = f-940;
            let mut v: F32 = ak_math_clamp(n,ak_volume_limit(i,false),ak_volume_limit(i,true));
            if i == 13 {
                if v < 8.0 { return 0.0; }
                return ak_geo_max_scalar(16.0,floor(v+0.5));
            }
            if i == 9 || i == 10 {
                let mut a: AkVolumeLighting = doc.live.scene.world.weather.volume;
                if !ak_volume_valid(a) { a = ak_volume_defaults(); }
                if i == 9 { v = ak_geo_min_scalar(v,a.values[10]-0.1); }
                else { v = ak_geo_max_scalar(v,a.values[9]+0.1); }
            }
            return v;
        }
        if f == 930 { return ak_math_clamp(n,0.001,1024.0); }
        if f >= 920 && f <= 929 {
            let low: Array<F32,10> = array<Array<F32,10>>(-90.0,-180.0,-720.0,1901.0,1.0,1.0,0.0,0.0,0.0,-360.0);
            let high: Array<F32,10> = array<Array<F32,10>>(90.0,180.0,840.0,2099.0,12.0,31.0,23.0,59.0,59.0,360.0);
            let mut limit: F32 = high[f-920];
            if f == 925 {
                let c: AkGeoClock = ak_weather_clock(doc.live.scene.world.weather);
                let days: Array<F32,12> = array<Array<F32,12>>(31.0,28.0,31.0,30.0,31.0,30.0,31.0,31.0,30.0,31.0,30.0,31.0);
                limit = days[cast<USize>(ak_math_clamp(c.values[4],1.0,12.0))-1];
                if c.values[4] == 2.0 && cast<U32>(c.values[3])%4 == 0 { limit = 29.0; }
            }
            return ak_math_clamp(n,low[f-920],limit);
        }
        if f >= 157 && f <= 167 { return ak_weather_bound(f-157,n); }
        if f >= 830 && f < 850 { return ak_post_bound(doc,f-768,n); }
        if f >= 168 && f < 230 { return ak_post_bound(doc,f-168,n); }
        if f >= 710 && f < 766 {
            let r: AkGraphicsRange = ak_graphics_range(f-710);
            if f == 717 || f == 764 { return ak_math_clamp(n,0.0,8.0); }
            let v: F32 = floor(ak_math_clamp(n,cast<F32>(r.low),cast<F32>(r.high))+0.5);
            if f == 721 && v > 0.0 && v < 15.0 { return 15.0; }
            if f == 765 && v > 0.0 && v < 16.0 { return 16.0; }
            if f == 758 && v > 0.0 && v < 25.0 { return 25.0; }
            if f == 732 { if v < 3.0 { return v; } if v < 6.0 { return 4.0; } return 8.0; }
            return v;
        }
        if (f >= 51 && f <= 56) || f == 43 || f == 101 || (f >= 103 && f <= 107) || f == 111 ||
            f == 121 || f == 129 || f == 148 || f == 310 || f == 311 || f == 322 || f == 409 || f == 414 ||
            f == 423 || f == 426 || (f >= 631 && f <= 634) || (f >= 636 && f <= 638) || f == 662 { return ak_math_saturate(n); }
        if f >= 8 && f <= 10 {
            if n < 0.0 { return ak_math_clamp(n,-1000000.0,-0.0001); }
            return ak_math_clamp(n,0.0001,1000000.0);
        }
        if f == 14 { return ak_math_clamp(n,1.0,179.0); }
        if f == 39 || f == 144 { return ak_math_clamp(n,0.0001,1000000.0); }
        if f == 40 || f == 42 || (f >= 133 && f <= 139) || f == 145 || f == 146 { return ak_math_clamp(n,0.0,1000000.0); }
        if f == 65 || f == 86 || f == 526 { return ak_math_clamp(n,0.0,100000.0); }
        if f == 66 { if n <= 0.0 { return 0.0; } return ak_math_clamp(n,0.001,1000000.0); }
        if f == 74 { return ak_math_clamp(n,0.0001,1000000.0); }
        if f == 75 || f == 232 || f == 333 || f == 402 { return ak_math_clamp(n,0.0,255.0); }
        if f == 76 { return ak_math_clamp(n,0.0,1000000000.0); }
        if f == 78 || (f >= 114 && f <= 118) || f == 130 { return ak_math_clamp(n,0.0,65535.0); }
        if f == 79 { return ak_math_clamp(n,-1000.0,1000.0); }
        if f == 80 { return ak_math_clamp(n,-100000000.0,100000000.0); }
        if f == 85 { return ak_math_clamp(n,-86400.0,86400.0); }
        if f == 87 { return ak_math_clamp(n,0.0,180.0); }
        if f == 88 || f == 610 { return ak_math_clamp(n,0.0,100.0); }
        if f == 92 || f == 93 { return ak_math_clamp(n,0.0,10000.0); }
        if f == 94 { return ak_math_clamp(n,-100000.0,100000.0); }
        if (f >= 95 && f <= 100) || f == 635 { return ak_math_clamp(n,0.0,128.0); }
        if f >= 108 && f <= 110 { return ak_math_clamp(n,0.0,65504.0); }
        if f == 119 { return ak_math_clamp(n,0.1,100000.0); }
        if f == 120 { return ak_math_clamp(n,0.0,60.0); }
        if f == 131 { return ak_math_clamp(n,-10000.0,10000.0); }
        if f == 140 { return ak_math_clamp(n,0.0,89.0); }
        if f == 328 { return ak_math_clamp(n,1.0,256.0); }
        if f == 406 || f == 420 { return ak_math_clamp(n,0.0,8.0); }
        if f == 407 { return ak_math_clamp(n,0.125,4.0); }
        if f == 408 || f == 421 || f == 639 { return ak_math_clamp(n,-1.0,1.0); }
        if f == 412 || (f >= 611 && f <= 622) { return ak_math_clamp(n,0.0,16.0); }
        if f == 413 { return ak_math_clamp(n,0.0,4.0); }
        if f == 415 || f == 433 { return ak_math_clamp(n,0.0,86400.0); }
        if f == 430 { return ak_math_clamp(n,0.001,86400.0); }
        if f == 416 || f == 422 { return ak_math_clamp(n,20.0,22000.0); }
        if f == 424 { return ak_math_clamp(n,0.001,1.0); }
        if f == 425 { return ak_math_clamp(n,1.0,40.0); }
        if f >= 500 && f <= 505 {
            let p: AkNavProfile = ak_nav_profile(doc.live.scene.world.navigation);
            if f == 500 { return ak_math_clamp(n,ak_geo_max_scalar(0.05,p.radius/16.0),16.0); }
            if f == 501 { return ak_math_clamp(n,0.0,p.cell*16.0); }
            if f == 502 { return ak_math_clamp(n,ak_geo_max_scalar(0.1,p.step+0.0001),100.0); }
            if f == 503 { return ak_math_clamp(n,0.0,p.height-0.0001); }
            if f == 504 { return ak_math_clamp(n,0.0,85.0); }
            return ak_math_clamp(n,0.0,100.0);
        }
        if f >= 507 && f <= 509 { return ak_math_clamp(n,0.01,65536.0); }
        if f == 510 { return ak_math_clamp(n,1.0,1000.0); }
        if f == 511 { return ak_math_clamp(n,0.0,8.0); }
        if f == 514 { return ak_math_clamp(n,2.0,256.0); }
        if f == 512 || f == 513 {
            let t: AkNavTiling = ak_nav_tiling(doc.live.scene.world.nav_tiles);
            if f == 512 { return ak_math_clamp(n,ak_geo_max_scalar(9.0,cast<F32>(t.builds)),256.0); }
            return ak_math_clamp(n,1.0,ak_geo_min_scalar(16.0,cast<F32>(t.capacity)));
        }
        if f == 523 { return ak_math_clamp(n,0.0001,1000.0); }
        if f == 524 { return ak_math_clamp(n,0.0001,100000.0); }
        if f == 525 || f == 528 || (f >= 603 && f <= 605) { return ak_math_clamp(n,0.0,10000.0); }
        if f == 527 { return ak_math_clamp(n,0.0,360.0); }
        if f == 529 { return ak_math_clamp(n,0.01,60.0); }
        if f == 530 { return ak_math_clamp(n,-100.0,100.0); }
        if f >= 550 && f <= 559 {
            let p: AkSimPolicy = ak_sim_policy(doc.live.scene.world.sim_policy);
            if f < 554 {
                let distances: Array<F32,4> = array<Array<F32,4>>(p.margin,p.near_,p.mid,p.far_);
                let i: USize = (f-549)%4;
                let mut low: F32 = 0.0;
                let mut high: F32 = 1000000.0;
                if i > 0 {
                    let a: F32 = distances[i-1];
                    low = ak_geo_min_scalar(distances[i],ak_geo_max_scalar(1.0,a+ak_geo_max_scalar(0.001,a*0.000001)));
                }
                if i < 3 {
                    let b: F32 = distances[i+1];
                    high = ak_geo_max_scalar(distances[i],b-ak_geo_max_scalar(0.001,b*0.000001));
                }
                return ak_math_clamp(n,low,high);
            }
            if f == 554 { return ak_math_clamp(n,1.0,cast<F32>(p.distant)); }
            if f == 555 { return ak_math_clamp(n,cast<F32>(p.medium),cast<F32>(p.background)); }
            if f == 556 { return ak_math_clamp(n,cast<F32>(p.distant),3600.0); }
            if f == 557 { return ak_math_clamp(n,1.0,1048576.0); }
            if f == 558 { return ak_math_clamp(n,1.0,65536.0); }
            return ak_math_clamp(n,1.0,3600.0);
        }
        if f == 609 || f == 657 || f == 658 { return ak_math_clamp(n,0.0,1000.0); }
        if f == 659 { return ak_math_clamp(n,0.001,3600.0); }
        if ak_ecs_row(&doc.live.scene.world,doc.live.selected) != 0 {
            let e: &AkEntity = &doc.live.scene.world.entities[cast<USize>(doc.live.selected.index)-1];
            if f >= 302 && f <= 326 {
                let u: AkWidget = e.widget;
                if (f == 304 || f == 305) && u.kind == 1 { return ak_math_clamp(n,1.0,65536.0); }
                if f == 306 { return ak_math_clamp(n,0.0,u.right); }
                if f == 307 { return ak_math_clamp(n,0.0,u.bottom); }
                if f == 308 { return ak_math_clamp(n,u.left,1.0); }
                if f == 309 { return ak_math_clamp(n,u.top,1.0); }
                if f == 312 && u.max_w > 0.0 { return ak_math_clamp(n,0.0,u.max_w); }
                if f == 313 && u.max_h > 0.0 { return ak_math_clamp(n,0.0,u.max_h); }
                if f == 314 && n > 0.0 { return ak_math_clamp(n,u.min_w,1000000.0); }
                if f == 315 && n > 0.0 { return ak_math_clamp(n,u.min_h,1000000.0); }
                if f == 319 { return ak_math_clamp(n,1.0,512.0); }
                if f == 323 { return ak_math_clamp(n,u.low,u.high); }
                if f == 324 { return ak_math_clamp(n,-1000000.0,ak_geo_min_scalar(u.value,u.high-ak_geo_max_scalar(0.0001,abs(u.high)*0.000001))); }
                if f == 325 { return ak_math_clamp(n,ak_geo_max_scalar(u.value,u.low+ak_geo_max_scalar(0.0001,abs(u.low)*0.000001)),1000000.0); }
                if f >= 312 { return ak_math_clamp(n,0.0,1000000.0); }
                return ak_math_clamp(n,-1000000.0,1000000.0);
            }
            if f == 15 { return ak_math_clamp(n,0.0001,e.camera.far-ak_geo_max_scalar(0.00001,e.camera.far*0.000001)); }
            if f == 16 { return ak_math_clamp(n,e.camera.near+ak_geo_max_scalar(0.0001,e.camera.near*0.000001),1.0e12); }
            if f >= 19 && f <= 23 {
                if f == 23 && e.light.kind != 0 { return ak_math_clamp(n,0.0001,1000000.0); }
                return ak_math_clamp(n,0.0,1000000.0);
            }
            if f == 24 { return ak_math_clamp(n,0.0,e.light.outer); }
            if f == 25 { return ak_math_clamp(n,e.light.inner,180.0); }
            if f >= 28 && f <= 30 { return ak_geo_min_scalar(n,ak_edit_axis(e.bounds.local.maximum,f-28)); }
            if f >= 31 && f <= 33 { return ak_geo_max_scalar(n,ak_edit_axis(e.bounds.local.minimum,f-31)); }
            if f == 57 || f == 58 { return ak_math_clamp(n,1.0,16384.0); }
            if f == 59 { return ak_math_clamp(n,0.0,cast<F32>(e.sprite.columns*e.sprite.rows-e.sprite.frames)); }
            if f == 60 { return ak_math_clamp(n,1.0,cast<F32>(e.sprite.columns*e.sprite.rows-e.sprite.first)); }
            if f == 61 { return ak_math_clamp(n,0.0,1000.0); }
            if f >= 70 && f <= 72 {
                let a: F32 = ak_edit_axis(e.script.axis,(f-69)%3);
                let b: F32 = ak_edit_axis(e.script.axis,(f-68)%3);
                let limit: F32 = sqrt(ak_geo_max_scalar(0.0,999999700000.0-a*a-b*b));
                return ak_math_clamp(n,-limit,limit);
            }
            if f == 73 {
                if e.script.kind == 1 || e.script.kind == 2 { return ak_math_clamp(n,-1000000.0,1000000.0); }
                return ak_math_clamp(n,0.0,1000000.0);
            }
            if f == 83 {
                if e.emitter.mode != 1 { return floor(ak_math_clamp(n,1.0,4096.0)+0.5); }
                return ak_math_clamp(n,0.0001,ak_geo_min_scalar(4096.0,4096.0/e.emitter.lifetime));
            }
            if f == 84 {
                if e.emitter.mode != 1 { return ak_math_clamp(n,0.001,3600.0); }
                return ak_math_clamp(n,0.001,ak_geo_min_scalar(3600.0,4096.0/e.emitter.rate));
            }
            if f == 410 { return ak_math_clamp(n,0.01,e.sound.far-ak_geo_max_scalar(0.001,e.sound.far*0.000001)); }
            if f == 411 { return ak_math_clamp(n,e.sound.near+ak_geo_max_scalar(0.001,e.sound.near*0.000001),1000000.0); }
            if f == 660 { return ak_math_clamp(n,0.001,ak_geo_min_scalar(1000.0,e.trail.teleport)); }
            if f == 661 { return ak_math_clamp(n,e.trail.spacing,100000.0); }
        }
        return ak_math_clamp(n,-1000000000.0,1000000000.0);
    }
}
