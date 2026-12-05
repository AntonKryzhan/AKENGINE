module ak.geometry
import ak.numerics

native {
    record AkVec3 repr(C) { x: F32; y: F32; z: F32; }
    record AkQuat repr(C) { x: F32; y: F32; z: F32; w: F32; }
    record AkMat4 repr(C) { values: Array<F32,16>; }
    record AkRay repr(C) { origin: AkVec3; direction: AkVec3; }
    record AkPlane repr(C) { normal: AkVec3; distance: F32; }
    record AkSphere repr(C) { center: AkVec3; radius: F32; }
    record AkAabb repr(C) { minimum: AkVec3; maximum: AkVec3; }
    record AkFrustum repr(C) { planes: Array<AkPlane,6>; }
    record AkRayInterval repr(C) { near: F32; far: F32; hit: Bool; }
    record AkRayHit repr(C) { distance: F32; hit: Bool; }

    fn ak_geo_min_scalar(a: F32, b: F32) -> F32 {
        if b < a { return b; }
        return a;
    }

    fn ak_geo_max_scalar(a: F32, b: F32) -> F32 {
        if a < b { return b; }
        return a;
    }

    fn ak_geo_add(a: AkVec3, b: AkVec3) -> AkVec3 {
        return AkVec3(a.x + b.x, a.y + b.y, a.z + b.z);
    }

    fn ak_geo_subtract(a: AkVec3, b: AkVec3) -> AkVec3 {
        return AkVec3(a.x - b.x, a.y - b.y, a.z - b.z);
    }

    fn ak_geo_scale(value: AkVec3, factor: F32) -> AkVec3 {
        return AkVec3(value.x * factor, value.y * factor, value.z * factor);
    }

    fn ak_geo_divide(value: AkVec3, divisor: F32) -> AkVec3 {
        return AkVec3(ak_math_safe_divide(value.x, divisor, 0.0, 0.000001),
            ak_math_safe_divide(value.y, divisor, 0.0, 0.000001),
            ak_math_safe_divide(value.z, divisor, 0.0, 0.000001));
    }

    fn ak_geo_min(a: AkVec3, b: AkVec3) -> AkVec3 {
        return AkVec3(ak_geo_min_scalar(a.x, b.x), ak_geo_min_scalar(a.y, b.y), ak_geo_min_scalar(a.z, b.z));
    }

    fn ak_geo_max(a: AkVec3, b: AkVec3) -> AkVec3 {
        return AkVec3(ak_geo_max_scalar(a.x, b.x), ak_geo_max_scalar(a.y, b.y), ak_geo_max_scalar(a.z, b.z));
    }

    fn ak_geo_dot(a: AkVec3, b: AkVec3) -> F32 {
        return a.x * b.x + a.y * b.y + a.z * b.z;
    }

    fn ak_geo_cross(a: AkVec3, b: AkVec3) -> AkVec3 {
        return AkVec3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x);
    }

    fn ak_geo_length_squared(value: AkVec3) -> F32 { return ak_geo_dot(value, value); }
    fn ak_geo_length(value: AkVec3) -> F32 { return sqrt(ak_geo_length_squared(value)); }

    fn ak_geo_normalize(value: AkVec3, fallback: AkVec3) -> AkVec3 {
        let squared: F32 = ak_geo_length_squared(value);
        if squared <= F32(0.000001) * F32(0.000001) { return fallback; }
        return ak_geo_scale(value, 1.0 / sqrt(squared));
    }

    fn ak_geo_vec_finite(value: AkVec3) -> Bool {
        return is_finite(value.x) && is_finite(value.y) && is_finite(value.z);
    }

    fn ak_geo_vec_nearly(a: AkVec3, b: AkVec3, absolute: F32, relative: F32) -> Bool {
        return ak_math_nearly_equal(a.x, b.x, absolute, relative)
            && ak_math_nearly_equal(a.y, b.y, absolute, relative)
            && ak_math_nearly_equal(a.z, b.z, absolute, relative);
    }

    fn ak_geo_quat_identity() -> AkQuat { return AkQuat(0.0, 0.0, 0.0, 1.0); }

    fn ak_geo_quat_normalize(value: AkQuat) -> AkQuat {
        let squared: F32 = value.x * value.x + value.y * value.y + value.z * value.z + value.w * value.w;
        if squared <= F32(0.000001) * F32(0.000001) { return ak_geo_quat_identity(); }
        let inverse: F32 = 1.0 / sqrt(squared);
        return AkQuat(value.x * inverse, value.y * inverse, value.z * inverse, value.w * inverse);
    }

    fn ak_geo_axis_angle(axis: AkVec3, radians: F32) -> AkQuat {
        let unit: AkVec3 = ak_geo_normalize(axis, AkVec3(0.0, 1.0, 0.0));
        let half: F32 = radians * 0.5;
        let sine: F32 = sin(half);
        return ak_geo_quat_normalize(AkQuat(unit.x * sine, unit.y * sine, unit.z * sine, cos(half)));
    }

    fn ak_geo_quat_multiply(a: AkQuat, b: AkQuat) -> AkQuat {
        return AkQuat(
            a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
            a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
            a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
            a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z);
    }

    fn ak_geo_rotate(rotation: AkQuat, vector: AkVec3) -> AkVec3 {
        let q: AkQuat = ak_geo_quat_normalize(rotation);
        let u: AkVec3 = AkVec3(q.x, q.y, q.z);
        let a: AkVec3 = ak_geo_scale(u, 2.0 * ak_geo_dot(u, vector));
        let b: AkVec3 = ak_geo_scale(vector, q.w * q.w - ak_geo_dot(u, u));
        let c: AkVec3 = ak_geo_scale(ak_geo_cross(u, vector), 2.0 * q.w);
        return ak_geo_add(ak_geo_add(a, b), c);
    }

    fn ak_geo_mat_identity() -> AkMat4 {
        let mut matrix: AkMat4 = zero<AkMat4>();
        matrix.values[0] = 1.0;
        matrix.values[5] = 1.0;
        matrix.values[10] = 1.0;
        matrix.values[15] = 1.0;
        return matrix;
    }

    fn ak_geo_mat_translation(translation: AkVec3) -> AkMat4 {
        let mut matrix: AkMat4 = ak_geo_mat_identity();
        matrix.values[12] = translation.x;
        matrix.values[13] = translation.y;
        matrix.values[14] = translation.z;
        return matrix;
    }

    fn ak_geo_mat_scale(scale: AkVec3) -> AkMat4 {
        let mut matrix: AkMat4 = ak_geo_mat_identity();
        matrix.values[0] = scale.x;
        matrix.values[5] = scale.y;
        matrix.values[10] = scale.z;
        return matrix;
    }

    fn ak_geo_mat_from_quat(rotation: AkQuat) -> AkMat4 {
        let q: AkQuat = ak_geo_quat_normalize(rotation);
        let xx: F32 = q.x * q.x;
        let yy: F32 = q.y * q.y;
        let zz: F32 = q.z * q.z;
        let xy: F32 = q.x * q.y;
        let xz: F32 = q.x * q.z;
        let yz: F32 = q.y * q.z;
        let wx: F32 = q.w * q.x;
        let wy: F32 = q.w * q.y;
        let wz: F32 = q.w * q.z;

        let mut matrix: AkMat4 = ak_geo_mat_identity();
        matrix.values[0] = 1.0 - 2.0 * (yy + zz);
        matrix.values[1] = 2.0 * (xy + wz);
        matrix.values[2] = 2.0 * (xz - wy);
        matrix.values[4] = 2.0 * (xy - wz);
        matrix.values[5] = 1.0 - 2.0 * (xx + zz);
        matrix.values[6] = 2.0 * (yz + wx);
        matrix.values[8] = 2.0 * (xz + wy);
        matrix.values[9] = 2.0 * (yz - wx);
        matrix.values[10] = 1.0 - 2.0 * (xx + yy);
        return matrix;
    }

    fn ak_geo_mat_multiply(a: AkMat4, b: AkMat4) -> AkMat4 {
        let mut matrix: AkMat4 = zero<AkMat4>();
        for column in 0..4 {
            for row in 0..4 {
                let mut value: F32 = 0.0;
                for k in 0..4 {
                    value = value + a.values[k * 4 + row] * b.values[column * 4 + k];
                }
                matrix.values[column * 4 + row] = value;
            }
        }
        return matrix;
    }

    fn ak_geo_mat_row(matrix: AkMat4, row: USize, vector: AkVec3) -> F32 {
        return matrix.values[row] * vector.x + matrix.values[4 + row] * vector.y + matrix.values[8 + row] * vector.z;
    }

    fn ak_geo_transform_point(matrix: AkMat4, point: AkVec3) -> AkVec3 {
        let x: F32 = ak_geo_mat_row(matrix, 0, point) + matrix.values[12];
        let y: F32 = ak_geo_mat_row(matrix, 1, point) + matrix.values[13];
        let z: F32 = ak_geo_mat_row(matrix, 2, point) + matrix.values[14];
        let w: F32 = ak_geo_mat_row(matrix, 3, point) + matrix.values[15];
        return AkVec3(ak_math_safe_divide(x, w, x, 0.000001), ak_math_safe_divide(y, w, y, 0.000001),
            ak_math_safe_divide(z, w, z, 0.000001));
    }

    fn ak_geo_transform_vector(matrix: AkMat4, vector: AkVec3) -> AkVec3 {
        return AkVec3(ak_geo_mat_row(matrix, 0, vector), ak_geo_mat_row(matrix, 1, vector), ak_geo_mat_row(matrix, 2, vector));
    }

    fn ak_geo_empty_aabb() -> AkAabb {
        let inf: F32 = infinity<F32>();
        return AkAabb(AkVec3(inf, inf, inf), AkVec3(-inf, -inf, -inf));
    }

    fn ak_geo_make_aabb(a: AkVec3, b: AkVec3) -> AkAabb {
        return AkAabb(ak_geo_min(a, b), ak_geo_max(a, b));
    }

    fn ak_geo_make_aabb_extents(center: AkVec3, extents: AkVec3) -> AkAabb {
        let half: AkVec3 = AkVec3(abs(extents.x), abs(extents.y), abs(extents.z));
        return AkAabb(ak_geo_subtract(center, half), ak_geo_add(center, half));
    }

    fn ak_geo_expand(bounds: AkAabb, point: AkVec3) -> AkAabb {
        return AkAabb(ak_geo_min(bounds.minimum, point), ak_geo_max(bounds.maximum, point));
    }

    fn ak_geo_union(a: AkAabb, b: AkAabb) -> AkAabb {
        return AkAabb(ak_geo_min(a.minimum, b.minimum), ak_geo_max(a.maximum, b.maximum));
    }

    fn ak_geo_center(bounds: AkAabb) -> AkVec3 {
        return ak_geo_scale(ak_geo_add(bounds.minimum, bounds.maximum), 0.5);
    }

    fn ak_geo_size(bounds: AkAabb) -> AkVec3 {
        return ak_geo_max(ak_geo_subtract(bounds.maximum, bounds.minimum), zero<AkVec3>());
    }

    fn ak_geo_extents(bounds: AkAabb) -> AkVec3 { return ak_geo_scale(ak_geo_size(bounds), 0.5); }

    fn ak_geo_surface_area(bounds: AkAabb) -> F32 {
        let size: AkVec3 = ak_geo_size(bounds);
        return 2.0 * (size.x * size.y + size.x * size.z + size.y * size.z);
    }

    fn ak_geo_contains(bounds: AkAabb, point: AkVec3) -> Bool {
        return point.x >= bounds.minimum.x && point.x <= bounds.maximum.x
            && point.y >= bounds.minimum.y && point.y <= bounds.maximum.y
            && point.z >= bounds.minimum.z && point.z <= bounds.maximum.z;
    }

    fn ak_geo_aabb_intersects(a: AkAabb, b: AkAabb) -> Bool {
        return a.minimum.x <= b.maximum.x && a.maximum.x >= b.minimum.x
            && a.minimum.y <= b.maximum.y && a.maximum.y >= b.minimum.y
            && a.minimum.z <= b.maximum.z && a.maximum.z >= b.minimum.z;
    }

    fn ak_geo_valid_aabb(bounds: AkAabb) -> Bool {
        return ak_geo_vec_finite(bounds.minimum) && ak_geo_vec_finite(bounds.maximum)
            && bounds.minimum.x <= bounds.maximum.x && bounds.minimum.y <= bounds.maximum.y
            && bounds.minimum.z <= bounds.maximum.z;
    }

    fn ak_geo_make_plane(normal: AkVec3, distance: F32) -> AkPlane {
        let length: F32 = ak_geo_length(normal);
        if length <= 0.000001 { return AkPlane(AkVec3(0.0, 1.0, 0.0), 0.0); }
        return AkPlane(ak_geo_scale(normal, 1.0 / length), distance / length);
    }

    fn ak_geo_plane_from_point(point: AkVec3, normal: AkVec3) -> AkPlane {
        let unit: AkVec3 = ak_geo_normalize(normal, AkVec3(0.0, 1.0, 0.0));
        return AkPlane(unit, -ak_geo_dot(unit, point));
    }

    fn ak_geo_signed_distance(plane: AkPlane, point: AkVec3) -> F32 {
        return ak_geo_dot(plane.normal, point) + plane.distance;
    }

    fn ak_geo_vec_array(value: AkVec3) -> Array<F32,3> {
        return array<Array<F32,3>>(value.x, value.y, value.z);
    }

    fn ak_geo_ray_aabb(ray: AkRay, bounds: AkAabb) -> AkRayInterval {
        let origins: Array<F32,3> = ak_geo_vec_array(ray.origin);
        let directions: Array<F32,3> = ak_geo_vec_array(ray.direction);
        let minimums: Array<F32,3> = ak_geo_vec_array(bounds.minimum);
        let maximums: Array<F32,3> = ak_geo_vec_array(bounds.maximum);
        let mut near: F32 = 0.0;
        let mut far: F32 = from_bits<F32>(U32(0x7f7fffff));
        for axis in 0..3 {
            let origin: F32 = origins[axis];
            let direction: F32 = directions[axis];
            if abs(direction) <= 0.000001 {
                if origin < minimums[axis] || origin > maximums[axis] { return zero<AkRayInterval>(); }
                continue;
            }
            let inverse: F32 = 1.0 / direction;
            let mut first: F32 = (minimums[axis] - origin) * inverse;
            let mut last: F32 = (maximums[axis] - origin) * inverse;
            if first > last {
                let previous: F32 = first;
                first = last;
                last = previous;
            }
            near = ak_geo_max_scalar(near, first);
            far = ak_geo_min_scalar(far, last);
            if near > far { return zero<AkRayInterval>(); }
        }
        return AkRayInterval(near, far, true);
    }

    fn ak_geo_ray_sphere(ray: AkRay, sphere: AkSphere) -> AkRayHit {
        let offset: AkVec3 = ak_geo_subtract(ray.origin, sphere.center);
        let b: F32 = ak_geo_dot(offset, ray.direction);
        let c: F32 = ak_geo_dot(offset, offset) - sphere.radius * sphere.radius;
        if c > 0.0 && b > 0.0 { return zero<AkRayHit>(); }
        let discriminant: F32 = b * b - c;
        if discriminant < 0.0 { return zero<AkRayHit>(); }
        return AkRayHit(ak_geo_max_scalar(0.0, -b - sqrt(discriminant)), true);
    }

    fn ak_geo_sphere_aabb(sphere: AkSphere, bounds: AkAabb) -> Bool {
        let closest: AkVec3 = AkVec3(
            ak_math_clamp(sphere.center.x, bounds.minimum.x, bounds.maximum.x),
            ak_math_clamp(sphere.center.y, bounds.minimum.y, bounds.maximum.y),
            ak_math_clamp(sphere.center.z, bounds.minimum.z, bounds.maximum.z));
        return ak_geo_length_squared(ak_geo_subtract(closest, sphere.center)) <= sphere.radius * sphere.radius;
    }

    fn ak_geo_support(bounds: AkAabb, normal: AkVec3, positive: Bool) -> AkVec3 {
        let mut point: AkVec3 = bounds.minimum;
        if (normal.x >= 0.0) == positive { point.x = bounds.maximum.x; }
        if (normal.y >= 0.0) == positive { point.y = bounds.maximum.y; }
        if (normal.z >= 0.0) == positive { point.z = bounds.maximum.z; }
        return point;
    }

    fn ak_geo_frustum_aabb(frustum: AkFrustum, bounds: AkAabb) -> Bool {
        for index in 0..6 {
            let plane: AkPlane = frustum.planes[index];
            if ak_geo_signed_distance(plane, ak_geo_support(bounds, plane.normal, true)) < 0.0 { return false; }
        }
        return true;
    }
}
