module ak.visibilityprobe
import ak.vk_batch
import ak.vk_instances

native {
    fn visibility_caps() -> Unit {
        for i in 1..7 {
            let width: U32 = U32(1) << U32(i);
            assert(ak_vk_batch_wave_supported(width,32,29));
            assert(!ak_vk_batch_wave_supported(width,16,29));
            for bit in 0..5 {
                if bit != 1 { assert(!ak_vk_batch_wave_supported(width,32,U32(29) ^ (U32(1) << U32(bit)))); }
            }
        }
        assert(!ak_vk_batch_wave_supported(0,32,29) && !ak_vk_batch_wave_supported(1,32,29));
        assert(!ak_vk_batch_wave_supported(3,32,29) && !ak_vk_batch_wave_supported(128,32,29));
    }

    // The first round is warm-up. Keep a distracting adjacent marker to
    // catch an off-by-one in query selection. Times are deterministic inputs.
    fn visibility_trial(variants: USize, emit: U64, slow: USize, winner: U32) -> Unit {
        let mut trial: AkVisibilityTrial = zero<AkVisibilityTrial>();
        let mut g: AkPerfGpu = zero<AkPerfGpu>();
        g.status = 3; g.count = 3; g.ns[0] = 1; g.ns[2] = 2;
        for turn in 0..21 {
            for path in 0..variants {
                let route: U32 = ak_visibility_choose(&mut trial,variants,9,513+turn);
                if path == 0 { assert(route == 0); } else { assert(route == U32(path+1)); }
                assert(!trial.done && trial.marker == 0 && trial.bucket == 1024 && trial.cursor == path);
                g.ns[1] = 1000; g.total = 10000;
                if path == 1 { g.ns[1] = emit; }
                if path == 2 { g.ns[1] = 600; }
                if turn == 0 { g.ns[1] = 9999; g.total = 50000; }
                else if path == variants-1 && turn <= slow { g.total = 10001; }
                trial.marker = 2;
                ak_visibility_sample(&mut trial,variants,&g);
                assert(trial.sample[path].count == turn && trial.marker == 0);
            }
        }
        assert(trial.done && trial.winner == winner);
        assert(ak_visibility_choose(&mut trial,variants,9,1024) == winner);
        assert(ak_visibility_choose(&mut trial,variants,9,1025) == 0);
        assert(!trial.done && !trial.sample[0].warm && trial.bucket == 2048);
        trial.marker = 2;
        ak_visibility_sample(&mut trial,variants,&g);
        assert(trial.cursor == 1);
        assert(ak_visibility_choose(&mut trial,variants,10,1025) == 0 && trial.cursor == 0);
    }

    fn visibility_invalid() -> Unit {
        let mut g: AkPerfGpu = zero<AkPerfGpu>();
        for i in 0..4 {
            let mut trial: AkVisibilityTrial = zero<AkVisibilityTrial>();
            assert(ak_visibility_choose(&mut trial,3,1,3) == 0);
            g.status = 3; g.count = 1; g.total = 100; g.ns[0] = 10;
            if i == 0 { g.status = 2; }
            if i == 1 { g.count = 0; }
            if i == 2 { g.ns[0] = 0; }
            if i == 3 { g.total = 0; }
            trial.marker = 1;
            ak_visibility_sample(&mut trial,3,&g);
            assert(trial.done && trial.winner == 0 && trial.marker == 0);
        }
    }

    fn visibility_pack(lanes: USize) -> Unit {
        let mut workers: AkFrameWorkers = zero<AkFrameWorkers>();
        ak_jobs_prepare(&mut workers,lanes+1,2048);
        let mut items: Buffer<AkGpuObject> = buffer<AkGpuObject>(2061);
        let mut order: Buffer<USize> = buffer<USize>(2061);
        for i in 0..len(&items) {
            let x: F32 = F32(i);
            items[i].rotation = AkQuat(x,-0.0,1.0,-x);
            items[i].position = AkVec3(-x,2.0*x,x+0.25);
            items[i].scale = AkVec3(1.0,x+1.0,-1.0);
            items[i].radius = x+2.75;
            items[i].center = AkVec3(x+1.5,-x-0.5,0.0);
            items[i].key = U32(i)+0x800000;
            order[i] = len(&items)-1-i;
        }
        let mut offsets: Buffer<U32> = buffer<U32>(0);
        let mut jobs: AkJobStats = zero<AkJobStats>();
        let counts: Array<USize,8> = array<Array<USize,8>>(0,511,2048,519,512,513,2047,2049);
        for mode in 0..2 {
            let sorted: Bool = mode == 1;
            for case_ in 0..8 {
                let n: USize = counts[case_];
                let end: USize = 7+n*16;
                let mut words: Buffer<U32> = buffer<U32>(end+1);
                let mut expected: Buffer<U32> = buffer<U32>(end+1);
                words[6] = 0xabcdef; words[end] = 0x123456;
                let before: USize = jobs.waves;
                let packed: Bool = ak_gpu_pack_parallel(&mut words,&mut offsets,7,n,&items,&order,5,sorted,&workers,&mut jobs);
                assert(packed == (n >= 512 && lanes != 0));
                if packed {
                    assert(jobs.waves == before+1 && jobs.lanes == lanes && offsets[n] == U32(end));
                } else { assert(jobs.waves == before); }
                for i in 0..n {
                    let mut row: USize = i+5;
                    if sorted { row = order[row]; }
                    let at: USize = 7+i*16;
                    ak_gpu_write_object(&mut expected,at,items[row]);
                    if !packed {
                        for j in 0..16 { assert(words[at+j] == 0); }
                        simd_store(&mut words,at,ak_gpu_object_words(items[row]));
                    }
                }
                assert(words[6] == 0xabcdef && words[end] == 0x123456);
                for i in 7..end { assert(words[i] == expected[i]); }
            }
        }
    }

    fn main() -> Unit {
        visibility_caps();
        visibility_invalid();
        visibility_trial(2,950,0,0);
        visibility_trial(2,949,0,2);
        visibility_trial(3,800,0,3);
        visibility_trial(3,800,1,2);
        visibility_trial(2,700,2,0);
        visibility_pack(0);
        visibility_pack(1);
        visibility_pack(4);
    }
}
