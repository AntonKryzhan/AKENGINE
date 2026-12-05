module ak.numerics

native {
    fn ak_math_finite_f32(value: F32) -> Bool { return is_finite(value); }
    fn ak_math_finite_f64(value: F64) -> Bool { return is_finite(value); }

    fn ak_math_nearly_equal(a: F32, b: F32, absolute: F32, relative: F32) -> Bool {
        let difference: F32 = abs(a - b);
        if difference <= absolute { return true; }
        let mut magnitude: F32 = abs(a);
        if magnitude < abs(b) { magnitude = abs(b); }
        return difference <= relative * magnitude;
    }

    fn ak_math_clamp(value: F32, minimum: F32, maximum: F32) -> F32 {
        let mut low: F32 = minimum;
        let mut high: F32 = maximum;
        if low > high {
            low = maximum;
            high = minimum;
        }
        if value < low { return low; }
        if high < value { return high; }
        return value;
    }

    fn ak_math_saturate(value: F32) -> F32 {
        return ak_math_clamp(value, 0.0, 1.0);
    }

    fn ak_math_safe_divide(numerator: F32, denominator: F32, fallback: F32, epsilon: F32) -> F32 {
        if abs(denominator) <= epsilon { return fallback; }
        return numerator / denominator;
    }

    fn ak_math_wrap_angle(degrees: F32) -> F32 {
        let wrapped: F32 = fmod(degrees, 360.0);
        if wrapped < -180.0 { return wrapped + 360.0; }
        if wrapped > 180.0 { return wrapped - 360.0; }
        return wrapped;
    }

    fn ak_math_lerp(a: F32, b: F32, t: F32) -> F32 {
        return a + (b - a) * t;
    }
}
