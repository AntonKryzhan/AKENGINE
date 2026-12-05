module ak.visibility
import ak.geometry
import ak.transform

native {
    record AkSpatialBounds repr(C) { local: AkAabb; world: AkAabb; sphere: AkSphere; }

    fn ak_vis_bounding_sphere(bounds: AkAabb) -> AkSphere {
        if !ak_geo_valid_aabb(bounds) { return AkSphere(zero<AkVec3>(), 1.0); }
        return AkSphere(ak_geo_center(bounds), ak_geo_length(ak_geo_extents(bounds)));
    }

    fn ak_vis_build_bounds(transform: AkEulerTransform, local: AkAabb) -> AkSpatialBounds {
        let mut bounds: AkAabb = local;
        if !ak_geo_valid_aabb(local) {
            bounds = ak_geo_make_aabb_extents(zero<AkVec3>(), AkVec3(0.5, 0.5, 0.5));
        }
        let world: AkAabb = ak_transform_aabb(ak_transform_from_euler(transform), bounds);
        return AkSpatialBounds(bounds, world, ak_vis_bounding_sphere(world));
    }

    fn ak_vis_classify(frustum: AkFrustum, bounds: AkAabb) -> U32 {
        if !ak_geo_valid_aabb(bounds) { return 0; }
        let mut classification: U32 = 2;
        for index in 0..6 {
            let plane: AkPlane = frustum.planes[index];
            if ak_geo_signed_distance(plane, ak_geo_support(bounds, plane.normal, true)) < 0.0 { return 0; }
            if ak_geo_signed_distance(plane, ak_geo_support(bounds, plane.normal, false)) < 0.0 { classification = 1; }
        }
        return classification;
    }

    fn ak_vis_orthographic(minimum: AkVec3, maximum: AkVec3) -> AkFrustum {
        return AkFrustum(array<Array<AkPlane,6>>(
            ak_geo_make_plane(AkVec3(1.0, 0.0, 0.0), -minimum.x), ak_geo_make_plane(AkVec3(-1.0, 0.0, 0.0), maximum.x),
            ak_geo_make_plane(AkVec3(0.0, 1.0, 0.0), -minimum.y), ak_geo_make_plane(AkVec3(0.0, -1.0, 0.0), maximum.y),
            ak_geo_make_plane(AkVec3(0.0, 0.0, 1.0), -minimum.z), ak_geo_make_plane(AkVec3(0.0, 0.0, -1.0), maximum.z)));
    }
}
