module ak.clock

native {
    record AkClockConfig repr(C) {
        fixed_delta: F64;
        max_frame_delta: F64;
        max_steps: U32;
    }

    record AkFrameTiming repr(C) {
        frame: U64;
        tick: U64;
        real_time: F64;
        simulation_time: F64;
        frame_delta: F64;
        unclamped_delta: F64;
        fixed_delta: F64;
        accumulator: F64;
        alpha: F64;
        steps: U32;
        pending: U32;
        dropped: U32;
        clamped: Bool;
    }

    fn ak_clock_sanitize_delta(seconds: F64) -> F64 {
        if !is_finite(seconds) || seconds < 0.0 { return 0.0; }
        return seconds;
    }

    fn ak_clock_clamp_delta(seconds: F64, maximum: F64) -> F64 {
        let safe: F64 = ak_clock_sanitize_delta(seconds);
        let mut limit: F64 = maximum;
        if !(limit > 0.0) { limit = 0.25; }
        if limit < safe { return limit; }
        return safe;
    }

    fn ak_clock_config(config: AkClockConfig) -> AkClockConfig {
        let mut result: AkClockConfig = config;
        if !is_finite(result.fixed_delta) || result.fixed_delta <= 0.0 {
            result.fixed_delta = 1.0 / 60.0;
        }
        if !is_finite(result.max_frame_delta) || result.max_frame_delta <= 0.0 {
            result.max_frame_delta = 0.25;
        }
        if result.max_steps == 0 { result.max_steps = 1; }
        return result;
    }

    fn ak_clock_reset(config: AkClockConfig) -> AkFrameTiming {
        let mut result: AkFrameTiming = zero<AkFrameTiming>();
        result.fixed_delta = config.fixed_delta;
        return result;
    }

    fn ak_clock_step_count(steps: F64, maximum: U32) -> U32 {
        if steps >= cast<F64>(maximum) { return maximum; }
        return cast<U32>(steps);
    }

    fn ak_clock_begin(timing: AkFrameTiming, config: AkClockConfig, input: F64) -> AkFrameTiming {
        let safe: F64 = ak_clock_sanitize_delta(input);
        let delta: F64 = ak_clock_clamp_delta(safe, config.max_frame_delta);
        let step: F64 = config.fixed_delta;
        let mut tolerance: F64 = step * 0.5;
        if tolerance > 0.000000001 { tolerance = 0.000000001; }

        // Split the frame contribution before adding the carry. The work per
        // frame stays bounded even when the frame overshoots billions of ticks.
        let frame_remainder: F64 = fmod(delta, step);
        let mut due: F64 = floor((delta - frame_remainder) / step + 0.5);
        let until_step: F64 = step - frame_remainder;
        let mut remainder: F64 = 0.0;
        if timing.accumulator >= until_step {
            remainder = timing.accumulator - until_step;
            due = due + 1.0;
        } else {
            remainder = timing.accumulator + frame_remainder;
        }
        if remainder + tolerance >= step {
            remainder = remainder - step;
            due = due + 1.0;
        }

        let pending: U32 = ak_clock_step_count(due, config.max_steps);
        let mut alpha: F64 = remainder / step;
        if alpha < 0.0 { alpha = 0.0; }
        if alpha > 1.0 { alpha = 1.0; }

        let mut result: AkFrameTiming = timing;
        result.frame = wrapping_add(timing.frame, U64(1));
        result.real_time = timing.real_time + safe;
        result.frame_delta = delta;
        result.unclamped_delta = safe;
        result.fixed_delta = step;
        result.accumulator = remainder;
        result.alpha = alpha;
        result.steps = pending;
        result.pending = pending;
        result.dropped = ak_clock_step_count(due - cast<F64>(pending), U32(4294967295));
        result.clamped = safe != delta;
        return result;
    }

    fn ak_clock_consume(timing: AkFrameTiming, config: AkClockConfig) -> AkFrameTiming {
        if timing.pending == 0 { return timing; }
        let mut result: AkFrameTiming = timing;
        result.pending = timing.pending - U32(1);
        result.tick = wrapping_add(timing.tick, U64(1));
        result.simulation_time = cast<F64>(result.tick) * config.fixed_delta;
        return result;
    }
}
