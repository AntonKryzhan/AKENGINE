module ak.world
import ak.geometry

native {
    record AkWorldCell repr(C) { x: I64; y: I64; z: I64; }
    record AkWorldPosition repr(C) { cell: AkWorldCell; x: F64; y: F64; z: F64; }
    record AkWorldAxis repr(C) { cell: I64; local: F64; }
    record AkWorldDelta repr(C) { x: F64; y: F64; z: F64; }
    record AkCameraRelative repr(C) {
        value: AkVec3;
        distance: F64;
        float_step: F64;
        finite: Bool;
        precision_risk: Bool;
    }

    fn ak_world_cells_equal(a: AkWorldCell, b: AkWorldCell) -> Bool {
        return a.x == b.x && a.y == b.y && a.z == b.z;
    }

    fn ak_world_is_finite(position: AkWorldPosition) -> Bool {
        return is_finite(position.x) && is_finite(position.y) && is_finite(position.z);
    }

    fn ak_world_valid_size(size: F64) -> Bool { return is_finite(size) && size > 0.0; }

    fn ak_world_normalize_axis(axis: AkWorldAxis, size: F64) -> AkWorldAxis {
        let half: F64 = size * 0.5;
        if !is_finite(axis.local) || (axis.local >= -half && axis.local < half) { return axis; }

        let offset: F64 = floor((axis.local + half) / size);
        if !is_finite(offset) || offset < -9223372036854775808.0 || offset >= 9223372036854775808.0 {
            return axis;
        }
        let displacement: I64 = cast<I64>(offset);
        let cell: I64 = saturating_add(axis.cell, displacement);
        if wrapping_sub(cell, axis.cell) != displacement { return axis; }
        return AkWorldAxis(cell, axis.local - cast<F64>(displacement) * size);
    }

    fn ak_world_normalize(position: AkWorldPosition, size: F64) -> AkWorldPosition {
        if !ak_world_valid_size(size) { return position; }
        let x: AkWorldAxis = ak_world_normalize_axis(AkWorldAxis(position.cell.x, position.x), size);
        let y: AkWorldAxis = ak_world_normalize_axis(AkWorldAxis(position.cell.y, position.y), size);
        let z: AkWorldAxis = ak_world_normalize_axis(AkWorldAxis(position.cell.z, position.z), size);
        return AkWorldPosition(AkWorldCell(x.cell, y.cell, z.cell), x.local, y.local, z.local);
    }

    fn ak_world_make(x: F64, y: F64, z: F64, size: F64) -> AkWorldPosition {
        if !ak_world_valid_size(size) { return zero<AkWorldPosition>(); }
        return ak_world_normalize(AkWorldPosition(zero<AkWorldCell>(), x, y, z), size);
    }

    fn ak_world_local_float(position: AkWorldPosition) -> AkVec3 {
        return AkVec3(cast<F32>(position.x), cast<F32>(position.y), cast<F32>(position.z));
    }

    fn ak_world_cell_span(low: I64, high: I64) -> U64 {
        if low < 0 && high >= 0 {
            return cast<U64>(high) + cast<U64>(-(low + I64(1))) + U64(1);
        }
        return cast<U64>(high - low);
    }

    fn ak_world_cell_difference(to: I64, from: I64) -> F64 {
        if to >= from { return cast<F64>(ak_world_cell_span(from, to)); }
        return -cast<F64>(ak_world_cell_span(to, from));
    }

    fn ak_world_cell_delta(from: AkWorldCell, to: AkWorldCell, size: F64) -> AkVec3 {
        return AkVec3(
            cast<F32>(ak_world_cell_difference(to.x, from.x) * size),
            cast<F32>(ak_world_cell_difference(to.y, from.y) * size),
            cast<F32>(ak_world_cell_difference(to.z, from.z) * size));
    }

    fn ak_world_delta(position: AkWorldPosition, origin: AkWorldPosition, size: F64) -> AkWorldDelta {
        return AkWorldDelta(
            ak_world_cell_difference(position.cell.x, origin.cell.x) * size + (position.x - origin.x),
            ak_world_cell_difference(position.cell.y, origin.cell.y) * size + (position.y - origin.y),
            ak_world_cell_difference(position.cell.z, origin.cell.z) * size + (position.z - origin.z));
    }

    fn ak_world_delta_float(delta: AkWorldDelta) -> AkVec3 {
        return AkVec3(cast<F32>(delta.x), cast<F32>(delta.y), cast<F32>(delta.z));
    }

    fn ak_world_relative(position: AkWorldPosition, origin: AkWorldPosition, size: F64) -> AkVec3 {
        return ak_world_delta_float(ak_world_delta(position, origin, size));
    }

    fn ak_world_float_step(meters: F64) -> F64 {
        let magnitude: F64 = abs(meters);
        if !is_finite(magnitude) || magnitude == 0.0 {
            return cast<F64>(from_bits<F32>(U32(1)));
        }
        return ldexp(F64(1.0), cast<I32>(floor(log2(magnitude))) - I32(23));
    }

    fn ak_world_camera_relative(position: AkWorldPosition, camera: AkWorldPosition, size: F64,
                                       max_distance: F64) -> AkCameraRelative {
        if !ak_world_valid_size(size) || !ak_world_is_finite(position) || !ak_world_is_finite(camera) {
            return AkCameraRelative(zero<AkVec3>(), 0.0, 0.0, false, true);
        }
        let delta: AkWorldDelta = ak_world_delta(position, camera, size);
        let distance: F64 = sqrt(delta.x * delta.x + delta.y * delta.y + delta.z * delta.z);
        let value: AkVec3 = ak_world_delta_float(delta);
        let step: F64 = ak_world_float_step(distance);
        let finite: Bool = is_finite(value.x) && is_finite(value.y) && is_finite(value.z);
        return AkCameraRelative(value, distance, step, finite, !finite || distance > max_distance || step > 0.01);
    }

    fn ak_world_add_offset(position: AkWorldPosition, offset: AkVec3, size: F64) -> AkWorldPosition {
        return ak_world_normalize(AkWorldPosition(position.cell, position.x + cast<F64>(offset.x),
            position.y + cast<F64>(offset.y), position.z + cast<F64>(offset.z)), size);
    }

    fn ak_world_rebase(position: AkWorldPosition, new_origin: AkWorldPosition, size: F64) -> AkWorldPosition {
        let delta: AkWorldDelta = ak_world_delta(position, new_origin, size);
        return ak_world_make(delta.x, delta.y, delta.z, size);
    }

    fn ak_world_should_rebase(camera: AkWorldPosition, origin: AkWorldPosition, size: F64,
                                    threshold: F64) -> Bool {
        let delta: AkVec3 = ak_world_relative(camera, origin, size);
        let distance: F32 = ak_geo_length(delta);
        return cast<F64>(distance) >= threshold;
    }

    fn ak_world_depth_ratio(near: F32, far: F32) -> F64 {
        if near <= 0.0 || far <= near || !is_finite(near) || !is_finite(far) { return 0.0; }
        return cast<F64>(far) / cast<F64>(near);
    }
}
