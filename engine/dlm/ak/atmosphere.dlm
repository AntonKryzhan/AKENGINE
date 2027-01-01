module ak.atmosphere
import ak.world
import ak.shader_graph

native {
    // Latitude, east longitude, UTC offset (minutes), Y/M/D, H/M/S, world north (degrees).
    record AkGeoClock repr(C) { active: Bool; values: Array<F32,10>; }
    record AkCelestial repr(C) { sun: AkVec3; moon: AkVec3; }

    fn ak_geo_clock_valid(c: AkGeoClock) -> Bool {
        let v: Array<F32,10> = c.values;
        for i in 0..10 {
            if !is_finite(v[i]) || (i >= 2 && i <= 8 && v[i] != floor(v[i])) { return false; }
        }
        if abs(v[0]) > 90.0 || abs(v[1]) > 180.0 || v[2] < -720.0 || v[2] > 840.0 ||
            v[3] < 1901.0 || v[3] > 2099.0 || v[4] < 1.0 || v[4] > 12.0 || v[5] < 1.0 ||
            v[6] < 0.0 || v[6] >= 24.0 || v[7] < 0.0 || v[7] >= 60.0 || v[8] < 0.0 || v[8] >= 60.0 || abs(v[9]) > 360.0 { return false; }
        let lengths: Array<F32,12> = array<Array<F32,12>>(31.0,28.0,31.0,30.0,31.0,30.0,31.0,31.0,30.0,31.0,30.0,31.0);
        if v[4] == 2.0 && cast<U32>(v[3])%4 == 0 { return v[5] <= 29.0; }
        return v[5] <= lengths[cast<USize>(v[4])-1];
    }

    // Truncated VSOP87D Earth and Meeus 47.A/B numerical coefficients.
    // Time arguments are TT, sidereal rotation uses UT. Geometric horizon, no weather refraction.
    fn ak_orbit_series(rows: Slice<F64>, tau: F64) -> F64 {
        let mut sum: F64 = 0.0;
        for i in 0..len(rows)/3 { sum = sum+rows[i*3]*cos(rows[i*3+1]+rows[i*3+2]*tau); }
        return sum*0.00000001;
    }

    fn ak_orbit_delta(year: F64) -> F64 {
        if year < 1920.0 {
            let t: F64 = year-1900.0;
            return -2.79+t*(1.494119+t*(-0.0598939+t*(0.0061966-0.000197*t)));
        }
        if year < 1941.0 {
            let t: F64 = year-1920.0;
            return 21.20+t*(0.84493+t*(-0.0761+t*0.0020936));
        }
        if year < 1961.0 {
            let t: F64 = year-1950.0;
            return 29.07+t*(0.407+t*(-1.0/233.0+t/2547.0));
        }
        if year < 1986.0 {
            let t: F64 = year-1975.0;
            return 45.45+t*(1.067+t*(-1.0/260.0-t/718.0));
        }
        if year < 2005.0 {
            let t: F64 = year-2000.0;
            return 63.86+t*(0.3345+t*(-0.060374+t*(0.0017275+t*(0.000651814+t*0.00002373599))));
        }
        if year < 2017.0 { return 64.7+0.36*(year-2005.0); }
        if year < 2027.0 { return 69.184; }
        let t: F64 = year-2027.0;
        return 69.184+t*(0.46+0.014*t);
    }

    fn ak_horizon(lon: F64, lat: F64, ob: F64, sid: F64, phi: F64, parallax: F64, north: F64) -> AkVec3 {
        let x: F64 = cos(lon)*cos(lat);
        let y: F64 = sin(lon)*cos(lat)*cos(ob)-sin(lat)*sin(ob);
        let z: F64 = sin(lon)*cos(lat)*sin(ob)+sin(lat)*cos(ob);
        let east: F64 = y*cos(sid)-x*sin(sid);
        let meridian: F64 = x*cos(sid)+y*sin(sid);
        let geoid: F64 = 1.0/sqrt(1.0-0.00669437999*sin(phi)*sin(phi));
        let up: F64 = meridian*cos(phi)+z*sin(phi)-parallax/geoid;
        let pole: F64 = z*cos(phi)-meridian*sin(phi)+parallax*geoid*0.00669437999*sin(phi)*cos(phi);
        return ak_geo_normalize(AkVec3(cast<F32>(east*cos(north)+pole*sin(north)),cast<F32>(up),
            cast<F32>(pole*cos(north)-east*sin(north))),AkVec3(0.0,1.0,0.0));
    }

    fn ak_geo_ephemeris(c: AkGeoClock, elapsed_days: F64) -> AkCelestial {
        let v: Array<F32,10> = c.values;
        let y: F64 = cast<F64>(v[3]);
        let m: F64 = cast<F64>(v[4]);
        let utc: F64 = (cast<F64>(v[6])*3600.0+(cast<F64>(v[7])-cast<F64>(v[2]))*60.0+cast<F64>(v[8]))/86400.0+elapsed_days;
        let d: F64 = 367.0*y-floor(7.0*(y+floor((m+9.0)/12.0))/4.0)+floor(275.0*m/9.0)+cast<F64>(v[5])-730530.0+utc;
        let rad: F64 = 0.017453292519943295;
        let phi: F64 = cast<F64>(v[0])*rad;
        let north: F64 = cast<F64>(v[9])*rad;
        let jd: F64 = d-1.5;
        let ut: F64 = jd/36525.0;
        let t: F64 = (jd+ak_orbit_delta(2000.0+jd/365.2425)/86400.0)/36525.0;
        let tau: F64 = t*0.1;
        let t2: F64 = t*t;
        let node: F64 = rad*(125.04452+t*(-1934.136261+t*(0.0020708+t/450000.0)));
        let lp: F64 = rad*(218.3164477+t*(481267.88123421+t*(-0.0015786+t*(1.0/538841.0-t/65194000.0))));
        let ls: F64 = rad*(280.4665+36000.7698*t);
        let psi: F64 = rad*(-17.20*sin(node)-1.32*sin(2.0*ls)-0.23*sin(2.0*lp)+0.21*sin(2.0*node))/3600.0;
        let ob: F64 = rad*(23.4392911111+(-46.815*t-0.00059*t2+0.001813*t*t2+
            9.20*cos(node)+0.57*cos(2.0*ls)+0.10*cos(2.0*lp)-0.09*cos(2.0*node))/3600.0);
        let sid: F64 = (280.46061837+360.98564736629*jd+ut*ut*(0.000387933-ut/38710000.0)+cast<F64>(v[1]))*rad+psi*cos(ob);
        let solars: Array<F64,387> = array<Array<F64,387>>(
            175347045.673,0.0,0.0,
            3341656.456,4.66925680417,6283.0758499914,
            34894.275,4.62610241759,12566.1516999828,
            3417.571,2.82886579606,3.523118349,
            3497.056,2.74411800971,5753.3848848968,
            3135.896,3.62767041758,77713.7714681205,
            2676.218,4.41808351397,7860.4193924392,
            2342.687,6.13516237631,3930.2096962196,
            1273.166,2.03709655772,529.6909650946,
            1324.292,0.74246356352,11506.7697697936,
            901.855,2.04505443513,26.2983197998,
            1199.167,1.10962944315,1577.3435424478,
            857.223,3.50849156957,398.1490034082,
            779.786,1.17882652114,5223.6939198022,
            990.25,5.23268129594,5884.9268465832,
            753.141,2.53339053818,5507.5532386674,
            505.264,4.58292563052,18849.2275499742,
            492.379,4.20506639861,775.522611324,
            356.655,2.91954116867,0.0673103028,
            284.125,1.89869034186,796.2980068164,
            242.81,0.34481140906,5486.777843175,
            317.087,5.84901952218,11790.6290886588,
            271.039,0.31488607649,10977.078804699,
            206.16,4.80646606059,2544.3144198834,
            205.385,1.86947813692,5573.1428014331,
            202.261,2.45767795458,6069.7767545534,
            126.184,1.0830263021,20.7753954924,
            155.516,0.83306073807,213.299095438,
            115.132,0.64544911683,0.9803210682,
            102.851,0.63599846727,4694.0029547076,
            101.724,4.26679821365,7.1135470008,
            99.206,6.20992940258,2146.1654164752,
            132.212,3.41118275555,2942.4634232916,
            97.607,0.6810127227,155.4203994342,
            85.128,1.29870743025,6275.9623029906,
            74.651,1.75508916159,5088.6288397668,
            101.895,0.97569221824,15720.8387848784,
            84.711,3.67080093025,71430.69561812909,
            73.547,4.67926565481,801.8209311238,
            73.874,3.50319443167,3154.6870848956,
            78.756,3.03698313141,12036.4607348882,
            79.637,1.807913307,17260.1546546904,
            85.803,5.98322631256,161000.6857376741,
            56.963,2.78430398043,6286.5989683404,
            61.148,1.81839811024,7084.8967811152,
            69.627,0.83297596966,9437.762934887,
            56.116,4.38694880779,14143.4952424306,
            62.449,3.97763880587,8827.3902698748,
            51.145,0.28306864501,5856.4776591154,
            55.577,3.47006009062,6279.5527316424,
            41.036,5.36817351402,8429.2412664666,
            51.605,1.33282746983,1748.016413067,
            51.992,0.18914945834,12139.5535091068,
            49.0,0.48735065033,1194.4470102246,
            39.2,6.16832995016,10447.3878396044,
            35.566,1.77597314691,6812.766815086,
            36.77,6.04133859347,10213.285546211,
            36.596,2.56955238628,1059.3819301892,
            33.291,0.59309499459,17789.845619785,
            35.954,1.70876111898,2352.8661537718,
            40.938,2.39850881707,19651.048481098,
            30.047,2.73975123935,1349.8674096588,
            30.412,0.44294464135,83996.84731811189,
            23.663,0.48473567763,8031.0922630584,
            628331966747.491,0.0,0.0,
            206058.863,2.67823455584,6283.0758499914,
            4303.43,2.63512650414,12566.1516999828,
            425.264,1.59046980729,3.523118349,
            108.977,2.96618001993,1577.3435424478,
            93.478,2.59212835365,18849.2275499742,
            119.261,5.79557487799,26.2983197998,
            72.122,1.13846158196,529.6909650946,
            67.768,1.87472304791,398.1490034082,
            67.327,4.40918235168,5507.5532386674,
            59.027,2.8879703846,5223.6939198022,
            55.976,2.17471680261,155.4203994342,
            45.407,0.39803079805,796.2980068164,
            36.369,0.46624739835,775.522611324,
            28.958,2.64707383882,7.1135470008,
            19.097,1.84628332577,5486.777843175,
            20.844,5.34138275149,0.9803210682,
            18.508,4.96855124577,213.299095438,
            16.233,0.03216483047,2544.3144198834,
            17.293,2.99116864949,6275.9623029906,
            15.832,1.43049285325,2146.1654164752,
            14.615,1.20532366323,10977.078804699,
            11.877,3.25804815607,5088.6288397668,
            11.514,2.07502418155,4694.0029547076,
            9.721,4.23925472239,1349.8674096588,
            9.969,1.30262991097,6286.5989683404,
            9.452,2.69957062864,242.728603974,
            12.461,2.83432285512,1748.016413067,
            11.808,5.2737979048,1194.4470102246,
            8.577,5.64475868067,951.7184062506,
            10.641,0.76614199202,553.5694028424,
            7.576,5.30062664886,2352.8661537718,
            5.834,1.76649917904,1059.3819301892,
            6.385,2.65033984967,9437.762934887,
            52918.87,0.0,0.0,
            8719.837,1.07209665242,6283.0758499914,
            309.125,0.86728818832,12566.1516999828,
            27.339,0.05297871691,3.523118349,
            16.334,5.18826691036,26.2983197998,
            15.752,3.6845788943,155.4203994342,
            9.541,0.75742297675,18849.2275499742,
            8.937,2.05705419118,77713.7714681205,
            6.952,0.8267330541,775.522611324,
            5.064,4.66284525271,1577.3435424478,
            4.061,1.03057162962,7.1135470008,
            3.463,5.14074632811,796.2980068164,
            3.169,6.05291851171,5507.5532386674,
            3.02,1.19246506441,242.728603974,
            2.886,6.11652627155,529.6909650946,
            3.81,3.4405080349,5573.1428014331,
            2.714,0.30637881025,398.1490034082,
            2.371,4.38118838167,5223.6939198022,
            2.538,2.27992810679,553.5694028424,
            2.079,3.75435330484,0.9803210682,
            289.226,5.84384198723,6283.0758499914,
            34.955,0.0,0.0,
            16.819,5.48766912348,12566.1516999828,
            2.962,5.19577265202,155.4203994342,
            1.288,4.72200252235,3.523118349,
            0.635,5.96925937141,242.728603974,
            0.714,5.30045809128,18849.2275499742,
            114.084,3.14159265359,0.0,
            7.717,4.13446589358,6283.0758499914,
            0.765,3.83803776214,12566.1516999828,
            0.878,3.14159265359,0.0);
        let mut solar: F64 = 0.0;
        solar = solar*tau+ak_orbit_series(slice(&solars,384,3),tau);
        solar = solar*tau+ak_orbit_series(slice(&solars,375,9),tau);
        solar = solar*tau+ak_orbit_series(slice(&solars,354,21),tau);
        solar = solar*tau+ak_orbit_series(slice(&solars,294,60),tau);
        solar = solar*tau+ak_orbit_series(slice(&solars,192,102),tau);
        solar = solar*tau+ak_orbit_series(slice(&solars,0,192),tau);
        let ecls: Array<F64,21> = array<Array<F64,21>>(
            279.62,3.19870156017,84334.66158130829,
            101.643,5.42248619256,5507.5532386674,
            80.445,3.88013204458,5223.6939198022,
            43.806,3.70444689758,2352.8661537718,
            31.933,4.00026369781,1577.3435424478,
            9.03,3.8972906189,5507.5532386674,
            6.177,1.73038850355,5223.6939198022);
        let mut ecl: F64 = 0.0;
        ecl = ecl*tau+ak_orbit_series(slice(&ecls,15,6),tau);
        ecl = ecl*tau+ak_orbit_series(slice(&ecls,0,15),tau);
        let aus: Array<F64,129> = array<Array<F64,129>>(
            100013988.799,0.0,0.0,
            1670699.626,3.09846350771,6283.0758499914,
            13956.023,3.0552460962,12566.1516999828,
            3083.72,5.19846674381,77713.7714681205,
            1628.461,1.17387749012,5753.3848848968,
            1575.568,2.84685245825,7860.4193924392,
            924.799,5.45292234084,11506.7697697936,
            542.444,4.56409149777,3930.2096962196,
            472.11,3.66100022149,5884.9268465832,
            328.78,5.89983646482,5223.6939198022,
            345.983,0.96368617687,5507.5532386674,
            306.784,0.29867139512,5573.1428014331,
            174.844,3.01193636534,18849.2275499742,
            243.189,4.27349536153,11790.6290886588,
            211.829,5.84714540314,1577.3435424478,
            185.752,5.02194447178,10977.078804699,
            109.835,5.05510636285,5486.777843175,
            98.316,0.88681311277,6069.7767545534,
            86.499,5.68959778254,15720.8387848784,
            85.825,1.27083733351,161000.6857376741,
            62.916,0.92177108832,529.6909650946,
            57.056,2.01374292014,83996.84731811189,
            64.903,0.27250613787,17260.1546546904,
            49.384,3.24501240359,2544.3144198834,
            55.736,5.24159798933,71430.69561812909,
            103018.608,1.10748969588,6283.0758499914,
            1721.238,1.06442301418,12566.1516999828,
            702.215,3.14159265359,0.0,
            32.346,1.02169059149,18849.2275499742,
            30.799,2.84353804832,5507.5532386674,
            24.971,1.31906709482,5223.6939198022,
            18.485,1.42429748614,1577.3435424478,
            10.078,5.91378194648,10977.078804699,
            8.634,0.27146150602,5486.777843175,
            8.654,1.42046854427,6275.9623029906,
            4359.385,5.78455133738,6283.0758499914,
            123.633,5.57934722157,12566.1516999828,
            12.341,3.14159265359,0.0,
            8.792,3.62777733395,77713.7714681205,
            5.689,1.86958905084,5573.1428014331,
            3.301,5.47027913302,18849.2275499742,
            144.595,4.27319435148,6283.0758499914,
            6.729,3.91697608662,12566.1516999828);
        let mut au: F64 = 0.0;
        au = au*tau+ak_orbit_series(slice(&aus,123,6),tau);
        au = au*tau+ak_orbit_series(slice(&aus,105,18),tau);
        au = au*tau+ak_orbit_series(slice(&aus,75,30),tau);
        au = au*tau+ak_orbit_series(slice(&aus,0,75),tau);
        let sun: AkVec3 = ak_horizon(solar+180.0*rad+psi-rad*(20.4898/au+0.09033)/3600.0,-ecl,ob,sid,phi,0.0000426352/au,north);
        let el: F64 = rad*(297.8501921+t*(445267.1114034+t*(-0.0018819+t*(1.0/545868.0-t/113065000.0))));
        let ms: F64 = rad*(357.5291092+t*(35999.0502909+t*(-0.0001536+t/24490000.0)));
        let mm: F64 = rad*(134.9633964+t*(477198.8675055+t*(0.0087414+t*(1.0/69699.0-t/14712000.0))));
        let f: F64 = rad*(93.2720950+t*(483202.0175233+t*(-0.0036539+t*(-1.0/3526000.0+t/863310000.0))));
        let a1: F64 = rad*(119.75+131.849*t);
        let a2: F64 = rad*(53.09+479264.290*t);
        let a3: F64 = rad*(313.45+481266.484*t);
        let ecc: F64 = 1.0-0.002516*t-0.0000074*t2;
        let mut lon: F64 = 3958.0*sin(a1)+1962.0*sin(lp-f)+318.0*sin(a2);
        let mut lat: F64 = -2235.0*sin(lp)+382.0*sin(a3)+175.0*(sin(a1-f)+sin(a1+f))+127.0*sin(lp-mm)-115.0*sin(lp+mm);
        let mut dist: F64 = 385000560.0;
        let lr: Array<F64,360> = array<Array<F64,360>>(
            0.0,0.0,1.0,0.0,6288774.0,-20905355.0,
            2.0,0.0,-1.0,0.0,1274027.0,-3699111.0,
            2.0,0.0,0.0,0.0,658314.0,-2955968.0,
            0.0,0.0,2.0,0.0,213618.0,-569925.0,
            0.0,1.0,0.0,0.0,-185116.0,48888.0,
            0.0,0.0,0.0,2.0,-114332.0,-3149.0,
            2.0,0.0,-2.0,0.0,58793.0,246158.0,
            2.0,-1.0,-1.0,0.0,57066.0,-152138.0,
            2.0,0.0,1.0,0.0,53322.0,-170733.0,
            2.0,-1.0,0.0,0.0,45758.0,-204586.0,
            0.0,1.0,-1.0,0.0,-40923.0,-129620.0,
            1.0,0.0,0.0,0.0,-34720.0,108743.0,
            0.0,1.0,1.0,0.0,-30383.0,104755.0,
            2.0,0.0,0.0,-2.0,15327.0,10321.0,
            0.0,0.0,1.0,2.0,-12528.0,0.0,
            0.0,0.0,1.0,-2.0,10980.0,79661.0,
            4.0,0.0,-1.0,0.0,10675.0,-34782.0,
            0.0,0.0,3.0,0.0,10034.0,-23210.0,
            4.0,0.0,-2.0,0.0,8548.0,-21636.0,
            2.0,1.0,-1.0,0.0,-7888.0,24208.0,
            2.0,1.0,0.0,0.0,-6766.0,30824.0,
            1.0,0.0,-1.0,0.0,-5163.0,-8379.0,
            1.0,1.0,0.0,0.0,4987.0,-16675.0,
            2.0,-1.0,1.0,0.0,4036.0,-12831.0,
            2.0,0.0,2.0,0.0,3994.0,-10445.0,
            4.0,0.0,0.0,0.0,3861.0,-11650.0,
            2.0,0.0,-3.0,0.0,3665.0,14403.0,
            0.0,1.0,-2.0,0.0,-2689.0,-7003.0,
            2.0,0.0,-1.0,2.0,-2602.0,0.0,
            2.0,-1.0,-2.0,0.0,2390.0,10056.0,
            1.0,0.0,1.0,0.0,-2348.0,6322.0,
            2.0,-2.0,0.0,0.0,2236.0,-9884.0,
            0.0,1.0,2.0,0.0,-2120.0,5751.0,
            0.0,2.0,0.0,0.0,-2069.0,0.0,
            2.0,-2.0,-1.0,0.0,2048.0,-4950.0,
            2.0,0.0,1.0,-2.0,-1773.0,4130.0,
            2.0,0.0,0.0,2.0,-1595.0,0.0,
            4.0,-1.0,-1.0,0.0,1215.0,-3958.0,
            0.0,0.0,2.0,2.0,-1110.0,0.0,
            3.0,0.0,-1.0,0.0,-892.0,3258.0,
            2.0,1.0,1.0,0.0,-810.0,2616.0,
            4.0,-1.0,-2.0,0.0,759.0,-1897.0,
            0.0,2.0,-1.0,0.0,-713.0,-2117.0,
            2.0,2.0,-1.0,0.0,-700.0,2354.0,
            2.0,1.0,-2.0,0.0,691.0,0.0,
            2.0,-1.0,0.0,-2.0,596.0,0.0,
            4.0,0.0,1.0,0.0,549.0,-1423.0,
            0.0,0.0,4.0,0.0,537.0,-1117.0,
            4.0,-1.0,0.0,0.0,520.0,-1571.0,
            1.0,0.0,-2.0,0.0,-487.0,-1739.0,
            2.0,1.0,0.0,-2.0,-399.0,0.0,
            0.0,0.0,2.0,-2.0,-381.0,-4421.0,
            1.0,1.0,1.0,0.0,351.0,0.0,
            3.0,0.0,-2.0,0.0,-340.0,0.0,
            4.0,0.0,-3.0,0.0,330.0,0.0,
            2.0,-1.0,2.0,0.0,327.0,0.0,
            0.0,2.0,1.0,0.0,-323.0,1165.0,
            1.0,1.0,-1.0,0.0,299.0,0.0,
            2.0,0.0,3.0,0.0,294.0,0.0,
            2.0,0.0,-1.0,-2.0,0.0,8752.0);
        let bt: Array<F64,300> = array<Array<F64,300>>(
            0.0,0.0,0.0,1.0,5128122.0,
            0.0,0.0,1.0,1.0,280602.0,
            0.0,0.0,1.0,-1.0,277693.0,
            2.0,0.0,0.0,-1.0,173237.0,
            2.0,0.0,-1.0,1.0,55413.0,
            2.0,0.0,-1.0,-1.0,46271.0,
            2.0,0.0,0.0,1.0,32573.0,
            0.0,0.0,2.0,1.0,17198.0,
            2.0,0.0,1.0,-1.0,9266.0,
            0.0,0.0,2.0,-1.0,8822.0,
            2.0,-1.0,0.0,-1.0,8216.0,
            2.0,0.0,-2.0,-1.0,4324.0,
            2.0,0.0,1.0,1.0,4200.0,
            2.0,1.0,0.0,-1.0,-3359.0,
            2.0,-1.0,-1.0,1.0,2463.0,
            2.0,-1.0,0.0,1.0,2211.0,
            2.0,-1.0,-1.0,-1.0,2065.0,
            0.0,1.0,-1.0,-1.0,-1870.0,
            4.0,0.0,-1.0,-1.0,1828.0,
            0.0,1.0,0.0,1.0,-1794.0,
            0.0,0.0,0.0,3.0,-1749.0,
            0.0,1.0,-1.0,1.0,-1565.0,
            1.0,0.0,0.0,1.0,-1491.0,
            0.0,1.0,1.0,1.0,-1475.0,
            0.0,1.0,1.0,-1.0,-1410.0,
            0.0,1.0,0.0,-1.0,-1344.0,
            1.0,0.0,0.0,-1.0,-1335.0,
            0.0,0.0,3.0,1.0,1107.0,
            4.0,0.0,0.0,-1.0,1021.0,
            4.0,0.0,-1.0,1.0,833.0,
            0.0,0.0,1.0,-3.0,777.0,
            4.0,0.0,-2.0,1.0,671.0,
            2.0,0.0,0.0,-3.0,607.0,
            2.0,0.0,2.0,-1.0,596.0,
            2.0,-1.0,1.0,-1.0,491.0,
            2.0,0.0,-2.0,1.0,-451.0,
            0.0,0.0,3.0,-1.0,439.0,
            2.0,0.0,2.0,1.0,422.0,
            2.0,0.0,-3.0,-1.0,421.0,
            2.0,1.0,-1.0,1.0,-366.0,
            2.0,1.0,0.0,1.0,-351.0,
            4.0,0.0,0.0,1.0,331.0,
            2.0,-1.0,1.0,1.0,315.0,
            2.0,-2.0,0.0,-1.0,302.0,
            0.0,0.0,1.0,3.0,-283.0,
            2.0,1.0,1.0,-1.0,-229.0,
            1.0,1.0,0.0,-1.0,223.0,
            1.0,1.0,0.0,1.0,223.0,
            0.0,1.0,-2.0,-1.0,-220.0,
            2.0,1.0,-1.0,-1.0,-220.0,
            1.0,0.0,1.0,1.0,-185.0,
            2.0,-1.0,-2.0,-1.0,181.0,
            0.0,1.0,2.0,1.0,-177.0,
            4.0,0.0,-2.0,-1.0,176.0,
            4.0,-1.0,-1.0,-1.0,166.0,
            1.0,0.0,1.0,-1.0,-164.0,
            4.0,0.0,1.0,-1.0,132.0,
            1.0,0.0,-1.0,-1.0,-119.0,
            4.0,-1.0,0.0,-1.0,115.0,
            2.0,-2.0,0.0,1.0,107.0);
        for i in 0..60 {
            let k: USize = i*6;
            let h: USize = i*5;
            let u: F64 = lr[k]*el+lr[k+1]*ms+lr[k+2]*mm+lr[k+3]*f;
            let w: F64 = bt[h]*el+bt[h+1]*ms+bt[h+2]*mm+bt[h+3]*f;
            let mut l: F64 = 1.0;
            let mut b: F64 = 1.0;
            if lr[k+1] != 0.0 { l = ecc; }
            if abs(lr[k+1]) == 2.0 { l = ecc*ecc; }
            if bt[h+1] != 0.0 { b = ecc; }
            if abs(bt[h+1]) == 2.0 { b = ecc*ecc; }
            lon = lon+l*lr[k+4]*sin(u);
            dist = dist+l*lr[k+5]*cos(u);
            lat = lat+b*bt[h+4]*sin(w);
        }
        return AkCelestial(sun,ak_horizon(lp+lon*rad*0.000001+psi,lat*rad*0.000001,ob,sid,phi,6378137.0/dist,north));
    }

    // Direct froxel scattering. Extinction stays in the shared weather model.
    // 0..2 scatter / sun / local gain, 3..4 Henyey-Greenstein g, 5 shadow
    // strength, 6..8 linear tint, 9..11 near / far / fade (m), 12 cloud
    // occlusion, 13 depth slices (zero follows Graphics).
    record AkVolumeLighting repr(C) { enabled: Bool; values: Array<F32,14>; }

    fn ak_volume_defaults() -> AkVolumeLighting {
        return AkVolumeLighting(true,array<Array<F32,14>>(0.62,1.0,1.0,0.63,0.36,1.0,1.0,1.0,1.0,0.0,600.0,0.0,0.0,0.0));
    }

    fn ak_volume_limit(k: USize, upper: Bool) -> F32 {
        if k >= 14 { return 0.0; }
        if !upper {
            if k == 3 || k == 4 { return -0.95; }
            if k == 10 { return 0.1; }
            return 0.0;
        }
        let high: Array<F32,14> = array<Array<F32,14>>(8.0,8.0,8.0,0.95,0.95,1.0,4.0,4.0,4.0,599.9,600.0,300.0,1.0,64.0);
        return high[k];
    }

    fn ak_volume_valid(v: AkVolumeLighting) -> Bool {
        for k in 0..14 {
            let n: F32 = v.values[k];
            if !(n >= ak_volume_limit(k,false) && n <= ak_volume_limit(k,true)) { return false; }
        }
        let layers: F32 = v.values[13];
        return v.values[9]+0.1 <= v.values[10] && (layers == 0.0 || (layers >= 16.0 && layers == floor(layers)));
    }

    record AkWeather repr(C) {
        enabled: Bool; hour: F32; cycle: F32; haze: F32; clouds: F32; wind: F32;
        fog: F32; falloff: F32; floor_: F32; water: Bool; level: F32; waves: F32; absorption: F32; geo: AkGeoClock; volume: AkVolumeLighting;
        leaf_custom: Bool; leaf: Array<F32,4>;
    }
    record AkSkyFrame repr(C) {
        settings: AkWeather; eye: AkVec3; sun: AkVec3; tint: AkVec3; day: F32; seconds: F32; strength: F32; moon: AkVec3; phase: F32;
    }

    fn ak_weather_default() -> AkWeather {
        return AkWeather(true,15.0,720.0,1.3,0.42,1.6,0.007,0.095,0.0,false,-0.65,0.12,0.36,zero<AkGeoClock>(),ak_volume_defaults(),false,zero<Array<F32,4>>());
    }

    // Zero-initialized skies and every legacy scene use neutral multipliers.
    fn ak_leaf_light(w: AkWeather, index: USize) -> F32 {
        if !w.leaf_custom || index >= 4 { return 1.0; }
        return w.leaf[index];
    }

    fn ak_leaf_custom(w: AkWeather) -> Bool {
        for i in 0..4 { if ak_leaf_light(w,i) != 1.0 { return true; } }
        return false;
    }

    fn ak_volume_custom(w: AkWeather) -> Bool {
        if !w.enabled { return false; }
        if !w.volume.enabled { return true; }
        let d: AkVolumeLighting = ak_volume_defaults();
        for k in 0..14 { if w.volume.values[k] != d.values[k] { return true; } }
        return false;
    }

    fn ak_weather_valid(w: AkWeather) -> Bool {
        if !ak_volume_valid(w.volume) { return false; }
        for i in 0..4 {
            let value: F32 = ak_leaf_light(w,i);
            if !(value >= 0.0 && value <= 2.0) { return false; }
        }
        if (w.geo.active || w.geo.values[3] != 0.0) && !ak_geo_clock_valid(w.geo) { return false; }
        return w.hour >= 0.0 && w.hour <= 24.0 && w.cycle >= 0.0 && w.cycle <= 864000.0 &&
            w.haze >= 0.0 && w.haze <= 10.0 && w.clouds >= 0.0 && w.clouds <= 1.0 && abs(w.wind) <= 100.0 &&
            w.fog >= 0.0 && w.fog <= 5.0 && w.falloff >= 0.0 && w.falloff <= 8.0 && abs(w.floor_) <= 1000000.0 &&
            abs(w.level) <= 1000000.0 && w.waves >= 0.0 && w.waves <= 2.0 && w.absorption >= 0.001 && w.absorption <= 100.0;
    }

    fn ak_sky_fade(low: F32, high: F32, x: F32) -> F32 {
        let v: F32 = ak_math_saturate((x-low)/(high-low));
        return v*v*(3.0-2.0*v);
    }

    fn ak_sky_frame(w: AkWeather, eye: AkWorldPosition, time: F64) -> AkSkyFrame {
        if !w.enabled { return zero<AkSkyFrame>(); }
        let mut day: F64 = cast<F64>(w.hour)/24.0;
        if w.cycle > 0.0 { day = day+time/cast<F64>(w.cycle); }
        let angle: F32 = cast<F32>((day-floor(day)-0.25)*6.283185307179586);
        let az: F32 = w.geo.values[9]*0.01745329252;
        let mut sun: AkVec3 = AkVec3(cos(angle)*cos(az)+sin(angle)*0.5*sin(az),sin(angle)*0.8660254,sin(angle)*0.5*cos(az)-cos(angle)*sin(az));
        let mut moon: AkVec3 = ak_geo_scale(sun,-1.0);
        let mut phase: F32 = 1.0;
        if w.geo.active {
            let mut days: F64 = 0.0;
            if w.cycle > 0.0 { days = time/cast<F64>(w.cycle); }
            let sky: AkCelestial = ak_geo_ephemeris(w.geo,days);
            sun = sky.sun; moon = sky.moon;
            phase = ak_math_saturate(0.5-0.5*ak_geo_dot(sun,moon));
        }
        let daylight: F32 = ak_sky_fade(-0.15,0.16,sun.y);
        let strength: F32 = ak_sky_fade(-0.045,0.19,sun.y)*(2.4+3.0*ak_math_saturate(sun.y));
        let path: F32 = 1.0/ak_geo_max_scalar(sun.y+0.07,0.04);
        let tint: AkVec3 = AkVec3(exp(-0.013*path),exp(-0.082*path),exp(-0.185*path));
        let pos: AkVec3 = AkVec3(cast<F32>(cast<F64>(eye.cell.x%4096)*1024.0+eye.x),
            cast<F32>(cast<F64>(eye.cell.y)*1024.0+eye.y),cast<F32>(cast<F64>(eye.cell.z%4096)*1024.0+eye.z));
        return AkSkyFrame(w,pos,sun,tint,daylight,cast<F32>(time-floor(time/65536.0)*65536.0),strength,moon,phase);
    }

    fn ak_sky_ambient(f: AkSkyFrame) -> AkVec3 {
        let overcast: F32 = 1.0-0.28*f.settings.clouds;
        let skylight: AkVec3 = ak_geo_scale(AkVec3(0.13,0.158,0.20),overcast);
        let sun: AkVec3 = ak_geo_scale(f.tint,0.07);
        let night: AkVec3 = AkVec3(0.013,0.023,0.050);
        return ak_geo_add(night,ak_geo_scale(ak_geo_add(skylight,sun),f.day));
    }

    fn ak_phase_mie(mu: F32, g: F32) -> F32 {
        let d: F32 = ak_geo_max_scalar(1.0+g*g-2.0*g*mu,0.0001);
        return (1.0-g*g)/(12.5663706*d*sqrt(d));
    }

    fn ak_sky_channel(ray: F32, mie: F32, ray_phase: F32, mie_phase: F32, mass: F32, light: F32) -> F32 {
        let sigma: F32 = ray+mie;
        return light*(ray*ray_phase+mie*mie_phase)*(1.0-exp(-mass*sigma))/sigma;
    }

    fn ak_sky_color(f: AkSkyFrame, ray: AkVec3, clouds: Bool) -> AkVec3 {
        let mu: F32 = ak_math_clamp(ak_geo_dot(f.sun,ray),-1.0,1.0);
        let h: F32 = ak_geo_max_scalar(0.0,ray.y);
        let mass: F32 = 1.0/sqrt(0.0025+h*h);
        let mie: F32 = 0.021*f.settings.haze;
        let rp: F32 = 0.0596831*(1.0+mu*mu);
        let mp: F32 = ak_phase_mie(mu,0.79);
        let sky: AkVec3 = AkVec3(ak_sky_channel(0.058,mie,rp,mp,mass,f.tint.x),
            ak_sky_channel(0.135,mie,rp,mp,mass,f.tint.y),ak_sky_channel(0.310,mie,rp,mp,mass,f.tint.z));
        let disc: F32 = ak_sky_fade(0.99992,0.999985,mu)*32.0*f.day;
        let moon: F32 = ak_sky_fade(0.9997,0.99994,ak_geo_dot(f.moon,ray))*1.3*(1.0-f.day)*f.phase;
        let mut rgb: AkVec3 = ak_geo_add(ak_geo_scale(sky,25.0*f.day),ak_geo_scale(f.tint,disc));
        rgb = ak_geo_add(rgb,ak_geo_scale(AkVec3(0.34,0.55,1.0),0.018+moon));
        if h > 0.001 && clouds {
            if f.day < 0.9 {
                let stars: F32 = ak_shader_hash(cast<I32>(floor(ray.x*710.0)),cast<I32>(floor(ray.z*710.0)),728);
                if stars > 0.9988 { rgb = ak_geo_add(rgb,ak_shader_splat((stars-0.9988)*740.0*(1.0-f.day)*h)); }
            }
            if f.settings.clouds > 0.0 {
                let reach: F32 = ak_geo_max_scalar(0.0,925.0-f.eye.y)/ak_geo_max_scalar(0.03,h);
                let travel: F32 = f.seconds*f.settings.wind;
                let x: F32 = (f.eye.x+ray.x*reach-travel*4.0)*0.00162;
                let z: F32 = (f.eye.z+ray.z*reach-travel*1.3)*0.00162;
                let noise: F32 = ak_shader_fbm(x,z,921,4);
                let edge: F32 = ak_shader_noise(x+0.18*f.sun.x,z+0.18*f.sun.z,921);
                let cover: F32 = ak_sky_fade(0.72,0.93,noise+0.66*f.settings.clouds)*ak_sky_fade(0.01,0.15,h);
                let rim: F32 = ak_math_saturate(0.65+noise-edge)*ak_phase_mie(mu,0.65);
                let shade: AkVec3 = ak_geo_add(AkVec3(0.009,0.014,0.022),ak_geo_scale(f.tint,(1.6-edge+rim)*f.day));
                rgb = ak_geo_add(ak_geo_scale(rgb,1.0-cover),ak_geo_scale(shade,cover));
            }
        }
        let horizon: F32 = ak_sky_fade(-0.2,0.025,ray.y);
        return ak_geo_scale(rgb,0.17+0.83*horizon);
    }

    // Average density on the exponential part of the ray. A short vertical
    // span must converge to a horizontal ray, even on a long sight line.
    fn ak_fog_mean(t: F32) -> F32 {
        if t < 0.04 { return 1.0-t*(0.5-t*(0.166666667-t*0.041666667)); }
        return (1.0-exp(-t))/t;
    }

    fn ak_fog_integral(f: AkSkyFrame, ray: AkVec3, length_: F32) -> F32 {
        let h: F32 = f.eye.y-f.settings.floor_;
        let k: F32 = f.settings.falloff;
        let dy: F32 = ray.y*length_;
        let hi: F32 = h+ak_geo_max_scalar(dy,0.0);
        if k == 0.0 || hi <= 0.0 { return length_; }
        let lo: F32 = h+ak_geo_min_scalar(dy,0.0);
        if lo >= 0.0 { return length_*exp(-k*lo)*ak_fog_mean(k*abs(dy)); }
        // Below the base density is constant. Split only when crossing it.
        return length_*((hi*ak_fog_mean(k*hi)-lo)/abs(dy));
    }

    fn ak_sky_fog(f: AkSkyFrame, ray: AkVec3, length_: F32, rgb: AkVec3) -> AkVec3 {
        if f.settings.fog <= 0.0 { return rgb; }
        let depth: F32 = f.settings.fog*ak_fog_integral(f,ray,length_);
        let trans: F32 = exp(-depth);
        let mu: F32 = ak_math_clamp(ak_geo_dot(ray,f.sun),-1.0,1.0);
        // The CPU preview integrates unshadowed sunlight. Vulkan additionally
        // samples the local light grid, shadow maps and moving cloud layer.
        let v: Array<F32,14> = f.settings.volume.values;
        let mut gain: F32 = v[0]*v[1];
        if !f.settings.volume.enabled { gain = 0.0; }
        if gain > 0.0 && (v[9] > 0.0 || v[10] < 600.0 || v[11] > 0.0) {
            let fade: F32 = ak_geo_min_scalar(v[11],(v[10]-v[9])*0.5);
            let near: F32 = ak_geo_min_scalar(length_,v[9]+fade*0.5);
            let far: F32 = ak_geo_min_scalar(length_,v[10]-fade*0.5);
            let a: F32 = exp(-f.settings.fog*ak_fog_integral(f,ray,near));
            let b: F32 = exp(-f.settings.fog*ak_fog_integral(f,ray,far));
            gain = gain*ak_math_saturate((a-b)/ak_geo_max_scalar(1.0-trans,0.000001));
        }
        let tint: AkVec3 = AkVec3(f.tint.x*v[6],f.tint.y*v[7],f.tint.z*v[8]);
        let scatter: AkVec3 = ak_geo_add(ak_geo_scale(AkVec3(0.46,0.63,0.86),0.027+0.83*f.day),
            ak_geo_scale(tint,ak_phase_mie(mu,v[3])*f.strength*gain));
        return ak_geo_add(ak_geo_scale(rgb,trans),ak_geo_scale(scatter,1.0-trans));
    }

    fn ak_water_wave(f: AkSkyFrame, p: AkVec3) -> AkVec3 {
        if f.settings.waves == 0.0 { return zero<AkVec3>(); }
        let t: F32 = f.seconds*(0.82+0.06*f.settings.wind);
        let a: F32 = 0.64*p.x+0.27*p.z-2.61*t;
        let b: F32 = 0.76*p.x-0.85*p.z-3.35*t;
        let c: F32 = 1.87*p.x+0.89*p.z-4.51*t;
        let d: F32 = 3.8*p.x-2.62*p.z-6.73*t;
        let e: F32 = 7.65*p.x+4.14*p.z-9.24*t;
        let dx: F32 = 0.64*cos(a)+0.3572*cos(b)+0.4114*cos(c)+0.342*cos(d)+0.26775*cos(e);
        let dz: F32 = 0.27*cos(a)-0.3995*cos(b)+0.1958*cos(c)-0.2358*cos(d)+0.1449*cos(e);
        let h: F32 = sin(a)+0.47*sin(b)+0.22*sin(c)+0.09*sin(d)+0.035*sin(e);
        return ak_geo_scale(AkVec3(dx,h,dz),f.settings.waves);
    }

    fn ak_water_focus(f: AkSkyFrame, p: AkVec3) -> F32 {
        let w: AkWeather = f.settings;
        let depth: F32 = w.level-p.y;
        if depth <= 0.0 || depth >= 12.0 || f.sun.y <= 0.0 || w.waves <= 0.0 { return 1.0; }
        let k: F32 = depth*0.75/sqrt(0.4375+0.5625*f.sun.y*f.sun.y);
        let x: F32 = p.x+f.sun.x*k;
        let z: F32 = p.z+f.sun.z*k;
        let t: F32 = f.seconds*(0.82+0.06*w.wind);
        let a: F32 = sin(3.8*x-2.62*z-6.73*t);
        let b: F32 = sin(7.65*x+4.14*z-9.24*t);
        let area: F32 = 1.0-depth*w.waves*(0.48*a+0.66*b);
        let gain: F32 = ak_math_clamp(1.0/sqrt(0.038+area*area),0.64,2.45);
        return 1.0+(gain-1.0)*0.52*ak_sky_fade(0.0,0.32,f.sun.y)*exp(-depth*(0.13+w.absorption*0.5))*
            (1.0-ak_sky_fade(8.0,12.0,depth));
    }

    fn ak_water_distance(f: AkSkyFrame, ray: AkVec3, limit: F32) -> F32 {
        if !f.settings.water || abs(ray.y) < 0.0001 { return limit; }
        let plane: F32 = f.settings.level-f.eye.y;
        let mut t: F32 = plane/ray.y;
        if t <= 0.0 || t > limit+2.0*f.settings.waves/abs(ray.y) { return limit; }
        for i in 0..4 {
            let wave: AkVec3 = ak_water_wave(f,ak_geo_add(f.eye,ak_geo_scale(ray,t)));
            let slope: F32 = ray.y-ray.x*wave.x-ray.z*wave.z;
            if abs(slope) < 0.0001 { break; }
            let adjust: F32 = (ray.y*t-plane-wave.y)/slope;
            let bound: F32 = 1.82*f.settings.waves/abs(ray.y);
            t = ak_math_clamp(t-adjust,plane/ray.y-bound,plane/ray.y+bound);
        }
        if t > 0.0 && t < limit { return t; }
        return limit;
    }

    fn ak_water_color(f: AkSkyFrame, ray: AkVec3, wave: AkVec3, thickness: F32, bottom: AkVec3) -> AkVec3 {
        let mut n: AkVec3 = ak_geo_normalize(AkVec3(-wave.x,1.0,-wave.z),AkVec3(0.0,1.0,0.0));
        if ray.y > 0.0 { n = ak_geo_scale(n,-1.0); }
        let angle: F32 = ak_math_saturate(-ak_geo_dot(ray,n));
        let out: AkVec3 = ak_geo_add(ray,ak_geo_scale(n,2.0*angle));
        let grazing: F32 = 1.0-angle;
        let fresnel: F32 = 0.0204+0.9796*grazing*grazing*grazing*grazing*grazing;
        let reflection: AkVec3 = ak_sky_color(f,out,true);
        let water: AkVec3 = ak_geo_scale(AkVec3(0.012,0.145,0.185),0.06+f.day);
        let d: F32 = thickness*f.settings.absorption;
        let refraction: AkVec3 = AkVec3(water.x+(bottom.x-water.x)*exp(-1.6*d),
            water.y+(bottom.y-water.y)*exp(-0.52*d),water.z+(bottom.z-water.z)*exp(-0.30*d));
        let foam: F32 = ak_geo_max_scalar(1.0-ak_sky_fade(0.0,0.11+abs(wave.y),thickness),
            ak_sky_fade(0.26,0.82,wave.y)*ak_sky_fade(0.04,0.22,wave.x*wave.x+wave.z*wave.z));
        return ak_geo_add(ak_geo_add(ak_geo_scale(refraction,1.0-fresnel),ak_geo_scale(reflection,fresnel)),
            ak_shader_splat(foam*(0.045+0.65*f.day)));
    }
}
