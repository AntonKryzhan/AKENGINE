module ak.transform
import ak.geometry
import ak.numerics

native {
    record AkEulerTransform repr(C) { position: AkVec3; rotation: AkVec3; scale: AkVec3; }
    record AkTransformPolicy repr(C) {
        min_scale: F32;
        max_scale: F32;
        max_position: F32;
        wrap_rotation: Bool;
        clamp_scale: Bool;
        clamp_position: Bool;
    }
    record AkScalarRepair repr(C) { value: F32; changed: Bool; non_finite: Bool; }
    record AkVectorRepair repr(C) { value: AkVec3; changed: Bool; non_finite: Bool; }
    record AkTransformRepair repr(C) {
        value: AkEulerTransform;
        changed: Bool;
        position_fixed: Bool;
        rotation_fixed: Bool;
        scale_fixed: Bool;
        report_scale: Bool;
        non_finite: Bool;
    }

    fn ak_transform_quat_finite(value: AkQuat) -> Bool {
        return is_finite(value.x) && is_finite(value.y) && is_finite(value.z) && is_finite(value.w);
    }

    fn ak_transform_mat_finite(value: AkMat4) -> Bool {
        for index in 0..16 {
            if !is_finite(value.values[index]) { return false; }
        }
        return true;
    }

    fn ak_transform_euler_finite(value: AkEulerTransform) -> Bool {
        return ak_geo_vec_finite(value.position) && ak_geo_vec_finite(value.rotation) && ak_geo_vec_finite(value.scale);
    }

    fn ak_transform_bound_scalar(value: F32, limit: F32) -> AkScalarRepair {
        if !is_finite(value) { return AkScalarRepair(0.0, true, true); }
        if abs(value) > limit {
            return AkScalarRepair(ak_geo_min_scalar(ak_geo_max_scalar(value, -limit), limit), true, false);
        }
        return AkScalarRepair(value, false, false);
    }

    fn ak_transform_join_repair(x: AkScalarRepair, y: AkScalarRepair, z: AkScalarRepair) -> AkVectorRepair {
        return AkVectorRepair(AkVec3(x.value, y.value, z.value), x.changed || y.changed || z.changed,
            x.non_finite || y.non_finite || z.non_finite);
    }

    fn ak_transform_bound_vector(value: AkVec3, limit: F32) -> AkVectorRepair {
        return ak_transform_join_repair(ak_transform_bound_scalar(value.x, limit),
            ak_transform_bound_scalar(value.y, limit), ak_transform_bound_scalar(value.z, limit));
    }

    fn ak_transform_scale_scalar(value: F32, policy: AkTransformPolicy) -> AkScalarRepair {
        if !is_finite(value) { return AkScalarRepair(1.0, true, true); }
        if !policy.clamp_scale { return AkScalarRepair(value, false, false); }
        let magnitude: F32 = abs(value);
        let mut clamped: F32 = magnitude;
        if magnitude < policy.min_scale {
            clamped = policy.min_scale;
        } else if magnitude > policy.max_scale {
            clamped = policy.max_scale;
        } else {
            return AkScalarRepair(value, false, false);
        }
        if value < 0.0 { clamped = -clamped; }
        return AkScalarRepair(clamped, true, false);
    }

    fn ak_transform_sanitize_scale(value: AkVec3, policy: AkTransformPolicy) -> AkVectorRepair {
        return ak_transform_join_repair(ak_transform_scale_scalar(value.x, policy),
            ak_transform_scale_scalar(value.y, policy), ak_transform_scale_scalar(value.z, policy));
    }

    fn ak_transform_sanitize_euler(transform: AkEulerTransform, policy: AkTransformPolicy) -> AkTransformRepair {
        let mut position: AkVectorRepair = AkVectorRepair(transform.position, false, false);
        if policy.clamp_position {
            position = ak_transform_bound_vector(transform.position, policy.max_position);
        } else if !ak_geo_vec_finite(transform.position) {
            position = AkVectorRepair(zero<AkVec3>(), true, true);
        }
        let position_fixed: Bool = !ak_geo_vec_nearly(position.value, transform.position, 0.000001, 0.000001);

        let mut rotation: AkVectorRepair = ak_transform_bound_vector(transform.rotation, 1000000000.0);
        if policy.wrap_rotation {
            rotation.value = AkVec3(ak_math_wrap_angle(rotation.value.x), ak_math_wrap_angle(rotation.value.y),
                ak_math_wrap_angle(rotation.value.z));
        }
        let rotation_fixed: Bool = !ak_geo_vec_nearly(rotation.value, transform.rotation, 0.000001, 0.000001)
            || rotation.non_finite;

        let scale: AkVectorRepair = ak_transform_sanitize_scale(transform.scale, policy);
        let report_scale: Bool = !ak_geo_vec_nearly(scale.value, transform.scale, 0.000001, 0.000001);

        return AkTransformRepair(AkEulerTransform(position.value, rotation.value, scale.value),
            position.changed || rotation.changed || rotation_fixed || scale.changed, position_fixed, rotation_fixed,
            scale.changed || report_scale, report_scale, position.non_finite || rotation.non_finite || scale.non_finite);
    }

    fn ak_transform_quat_from_euler(degrees: AkVec3) -> AkQuat {
        let radians: F32 = F32(3.14159265358979323846) / F32(180.0);
        let x: AkQuat = ak_geo_axis_angle(AkVec3(1.0, 0.0, 0.0), degrees.x * radians);
        let y: AkQuat = ak_geo_axis_angle(AkVec3(0.0, 1.0, 0.0), degrees.y * radians);
        let z: AkQuat = ak_geo_axis_angle(AkVec3(0.0, 0.0, 1.0), degrees.z * radians);
        return ak_geo_quat_normalize(ak_geo_quat_multiply(z, ak_geo_quat_multiply(y, x)));
    }

    fn ak_transform_trs(position: AkVec3, rotation: AkQuat, scale: AkVec3) -> AkMat4 {
        let translate: AkMat4 = ak_geo_mat_translation(position);
        let rotate: AkMat4 = ak_geo_mat_from_quat(rotation);
        let scaled: AkMat4 = ak_geo_mat_scale(scale);
        return ak_geo_mat_multiply(translate, ak_geo_mat_multiply(rotate, scaled));
    }

    fn ak_transform_from_euler(value: AkEulerTransform) -> AkMat4 {
        return ak_transform_trs(value.position, ak_transform_quat_from_euler(value.rotation), value.scale);
    }

    fn ak_transform_corner_axis(index: USize, minimum: F32, maximum: F32) -> F32 {
        if index == 0 { return minimum; }
        return maximum;
    }

    fn ak_transform_axis8(lo: F32, hi: F32, bits: U64) -> Simd<F32,8> {
        let mask: Mask<8> = mask_from_bits(bits);
        let a: Simd<F32,8> = simd_splat(lo);
        let b: Simd<F32,8> = simd_splat(hi);
        return simd_select(mask,b,a);
    }

    fn ak_transform_row8(m: AkMat4, i: USize, x: Simd<F32,8>, y: Simd<F32,8>, z: Simd<F32,8>) -> Simd<F32,8> {
        let a: Simd<F32,8> = simd_splat(m.values[i]);
        let b: Simd<F32,8> = simd_splat(m.values[4+i]);
        let c: Simd<F32,8> = simd_splat(m.values[8+i]);
        let d: Simd<F32,8> = simd_splat(m.values[12+i]);
        return a*x+b*y+c*z+d;
    }

    fn ak_transform_aabb(matrix: AkMat4, bounds: AkAabb) -> AkAabb {
        let mut transformed: AkAabb = ak_geo_empty_aabb();
        if !ak_geo_valid_aabb(bounds) { return transformed; }
        if matrix.values[3] == 0.0 && matrix.values[7] == 0.0 && matrix.values[11] == 0.0 && matrix.values[15] == 1.0 {
            let x: Simd<F32,8> = ak_transform_axis8(bounds.minimum.x,bounds.maximum.x,240);
            let y: Simd<F32,8> = ak_transform_axis8(bounds.minimum.y,bounds.maximum.y,204);
            let z: Simd<F32,8> = ak_transform_axis8(bounds.minimum.z,bounds.maximum.z,170);
            let u: Simd<F32,8> = ak_transform_row8(matrix,0,x,y,z);
            let v: Simd<F32,8> = ak_transform_row8(matrix,1,x,y,z);
            let w: Simd<F32,8> = ak_transform_row8(matrix,2,x,y,z);
            transformed.minimum = AkVec3(simd_reduce_min(u),simd_reduce_min(v),simd_reduce_min(w));
            transformed.maximum = AkVec3(simd_reduce_max(u),simd_reduce_max(v),simd_reduce_max(w));
            if ak_geo_valid_aabb(transformed) { return transformed; }
            transformed = ak_geo_empty_aabb();
        }
        for x in 0..2 {
            for y in 0..2 {
                for z in 0..2 {
                    let corner: AkVec3 = AkVec3(ak_transform_corner_axis(x, bounds.minimum.x, bounds.maximum.x),
                        ak_transform_corner_axis(y, bounds.minimum.y, bounds.maximum.y),
                        ak_transform_corner_axis(z, bounds.minimum.z, bounds.maximum.z));
                    transformed = ak_geo_expand(transformed, ak_geo_transform_point(matrix, corner));
                }
            }
        }
        return transformed;
    }

    fn ak_transform_usable(transform: AkEulerTransform, policy: AkTransformPolicy) -> Bool {
        let repair: AkTransformRepair = ak_transform_sanitize_euler(transform, policy);
        return !repair.non_finite && ak_transform_euler_finite(repair.value)
            && ak_transform_mat_finite(ak_transform_from_euler(repair.value));
    }
}
