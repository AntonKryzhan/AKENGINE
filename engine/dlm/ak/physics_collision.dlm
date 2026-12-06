module ak.physics_collision
import ak.geometry

native {
    record AkPhysicsBox repr(C) { center: AkVec3; x: AkVec3; y: AkVec3; z: AkVec3; extent: AkVec3; }
    record AkPhysicsShape repr(C) { kind: U32; box_: AkPhysicsBox; a: AkVec3; b: AkVec3; radius: F32; }
    record AkPhysicsManifold repr(C) {
        normal: AkVec3;
        points: Array<AkVec3,4>;
        count: USize;
        separation: F32;
    }
    record AkPhysicsClosest repr(C) { a: AkVec3; b: AkVec3; }
    record AkPhysicsSat repr(C) { normal: AkVec3; separation: F32; feature: USize; }
    record AkPhysicsKnots repr(C) { times: Array<F32,8>; count: USize; }
    record AkPhysicsQuadratic repr(C) { a: F64; b: F64; c: F64; }
    record AkPhysicsFace repr(C) { vertices: Array<AkVec3,8>; count: USize; }
    record AkPhysicsShapeHit repr(C) { time: F32; normal: AkVec3; hit: Bool; }
    record AkPhysicsCapsuleHit repr(C) { time: F32; normal: AkVec3; point: AkVec3; separation: F32; hit: Bool; }

    fn ak_pc_min(a: F32, b: F32) -> F32 { if a < b { return a; } return b; }
    fn ak_pc_max(a: F32, b: F32) -> F32 { if a > b { return a; } return b; }
    fn ak_pc_component(a: AkVec3, axis: USize) -> F32 {
        if axis == 0 { return a.x; }
        if axis == 1 { return a.y; }
        return a.z;
    }

    fn ak_pc_axis(box_: AkPhysicsBox, axis: USize) -> AkVec3 {
        if axis == 0 { return box_.x; }
        if axis == 1 { return box_.y; }
        return box_.z;
    }

    fn ak_pc_round(shape: AkPhysicsShape) -> Bool { return shape.kind == 0 || shape.kind == 3; }

    fn ak_pc_to_local(box_: AkPhysicsBox, delta: AkVec3) -> AkVec3 {
        return AkVec3(ak_geo_dot(delta,box_.x),ak_geo_dot(delta,box_.y),ak_geo_dot(delta,box_.z));
    }

    fn ak_pc_from_local(box_: AkPhysicsBox, pos: AkVec3) -> AkVec3 {
        return ak_geo_add(ak_geo_add(ak_geo_scale(box_.x,pos.x),ak_geo_scale(box_.y,pos.y)),ak_geo_scale(box_.z,pos.z));
    }

    fn ak_pc_closest_box(p: AkVec3, half: AkVec3) -> AkVec3 {
        return AkVec3(ak_math_clamp(p.x,-half.x,half.x),ak_math_clamp(p.y,-half.y,half.y),ak_math_clamp(p.z,-half.z,half.z));
    }

    fn ak_pc_segment_point(p: AkVec3, start: AkVec3, end: AkVec3) -> AkVec3 {
        let d: AkVec3 = ak_geo_subtract(end,start);
        let sq: F32 = ak_geo_length_squared(d);
        if sq <= 0.000000000001 { return start; }
        let t: F32 = ak_math_saturate(ak_geo_dot(ak_geo_subtract(p,start),d) / sq);
        return ak_geo_add(start,ak_geo_scale(d,t));
    }

    fn ak_pc_segment_pair(a: AkVec3, b: AkVec3, c: AkVec3, d: AkVec3) -> AkPhysicsClosest {
        let ab: AkVec3 = ak_geo_subtract(b,a);
        let cd: AkVec3 = ak_geo_subtract(d,c);
        let ac: AkVec3 = ak_geo_subtract(a,c);
        let aa: F32 = ak_geo_length_squared(ab);
        let bb: F32 = ak_geo_length_squared(cd);
        let f: F32 = ak_geo_dot(cd,ac);
        let mut s: F32 = 0.0;
        let mut t: F32 = 0.0;
        if aa <= 0.000000000001 && bb <= 0.000000000001 { return AkPhysicsClosest(a,c); }
        if aa <= 0.000000000001 { t = ak_math_saturate(f/bb); }
        else {
            let g: F32 = ak_geo_dot(ab,ac);
            if bb <= 0.000000000001 { s = ak_math_saturate(-g/aa); }
            else {
                let abcd: F32 = ak_geo_dot(ab,cd);
                let denom: F32 = aa*bb - abcd*abcd;
                if denom > aa*bb*0.0000001 { s = ak_math_saturate((abcd*f - g*bb)/denom); }
                t = (abcd*s + f)/bb;
                if t < 0.0 { t = 0.0; s = ak_math_saturate(-g/aa); }
                else if t > 1.0 { t = 1.0; s = ak_math_saturate((abcd - g)/aa); }
            }
        }
        return AkPhysicsClosest(ak_geo_add(a,ak_geo_scale(ab,s)),ak_geo_add(c,ak_geo_scale(cd,t)));
    }

    fn ak_pc_box_radius(b: AkPhysicsBox, axis: AkVec3) -> F32 {
        return abs(ak_geo_dot(b.x,axis))*b.extent.x + abs(ak_geo_dot(b.y,axis))*b.extent.y
            + abs(ak_geo_dot(b.z,axis))*b.extent.z;
    }

    fn ak_pc_bounds(shape: AkPhysicsShape) -> AkAabb {
        if ak_pc_round(shape) {
            let r: F32 = shape.radius;
            return AkAabb(AkVec3(ak_pc_min(shape.a.x,shape.b.x)-r,ak_pc_min(shape.a.y,shape.b.y)-r,ak_pc_min(shape.a.z,shape.b.z)-r),
                AkVec3(ak_pc_max(shape.a.x,shape.b.x)+r,ak_pc_max(shape.a.y,shape.b.y)+r,ak_pc_max(shape.a.z,shape.b.z)+r));
        }
        let b: AkPhysicsBox = shape.box_;
        let extent: AkVec3 = AkVec3(ak_pc_box_radius(b,AkVec3(1.0,0.0,0.0)),ak_pc_box_radius(b,AkVec3(0.0,1.0,0.0)),
            ak_pc_box_radius(b,AkVec3(0.0,0.0,1.0)));
        return ak_geo_make_aabb_extents(b.center,extent);
    }

    fn ak_pc_insert_knot(knots: &mut AkPhysicsKnots, t: F32) -> Unit {
        let mut i: USize = knots.count;
        while i > 0 && knots.times[i - 1] > t {
            knots.times[i] = knots.times[i - 1];
            i = i - 1;
        }
        knots.times[i] = t;
        knots.count = knots.count + 1;
    }

    fn ak_pc_box_knots(origin: AkVec3, delta: AkVec3, extent: AkVec3, maximum: F32) -> AkPhysicsKnots {
        let mut knots: AkPhysicsKnots = zero<AkPhysicsKnots>();
        ak_pc_insert_knot(&mut knots,0.0);
        ak_pc_insert_knot(&mut knots,maximum);
        for axis in 0..3 {
            let velocity: F32 = ak_pc_component(delta,axis);
            if velocity == 0.0 { continue; }
            let start: F32 = ak_pc_component(origin,axis);
            let half: F32 = ak_pc_component(extent,axis);
            let first: F32 = (-half-start)/velocity;
            let second: F32 = (half-start)/velocity;
            if first > 0.0 && first < maximum { ak_pc_insert_knot(&mut knots,first); }
            if second > 0.0 && second < maximum && first != second { ak_pc_insert_knot(&mut knots,second); }
        }
        return knots;
    }

    fn ak_pc_box_quadratic(origin: AkVec3, delta: AkVec3, extent: AkVec3, begin: F32, end: F32) -> AkPhysicsQuadratic {
        let mut q: AkPhysicsQuadratic = zero<AkPhysicsQuadratic>();
        let mid: F64 = (cast<F64>(begin) + cast<F64>(end))*0.5;
        for axis in 0..3 {
            let o: F64 = cast<F64>(ak_pc_component(origin,axis));
            let d: F64 = cast<F64>(ak_pc_component(delta,axis));
            let e: F64 = cast<F64>(ak_pc_component(extent,axis));
            let sample: F64 = o + d*mid;
            if sample >= -e && sample <= e { continue; }
            let mut plane: F64 = e;
            if sample < -e { plane = -e; }
            let r: F64 = o + d*cast<F64>(begin) - plane;
            q.a = q.a + d*d;
            q.b = q.b + r*d;
            q.c = q.c + r*r;
        }
        return q;
    }

    fn ak_pc_segment_box(start: AkVec3, delta: AkVec3, extent: AkVec3) -> AkPhysicsClosest {
        let knots: AkPhysicsKnots = ak_pc_box_knots(start,delta,extent,1.0);
        let mut best: F64 = from_bits<F64>(U64(9218868437227405311));
        let mut time: F32 = 0.0;
        for i in 1..knots.count {
            let begin: F32 = knots.times[i - 1];
            let end: F32 = knots.times[i];
            if begin == end { continue; }
            let q: AkPhysicsQuadratic = ak_pc_box_quadratic(start,delta,extent,begin,end);
            let mut t: F64 = 0.0;
            if q.a > 0.0 && q.b < 0.0 {
                t = -q.b/q.a;
                let width: F64 = cast<F64>(end) - cast<F64>(begin);
                if t > width { t = width; }
            }
            let squared: F64 = q.c + t*(2.0*q.b + t*q.a);
            if squared < best { best = squared; time = begin + cast<F32>(t); }
            if best <= 0.0 { break; }
        }
        let p: AkVec3 = ak_geo_add(start,ak_geo_scale(delta,time));
        return AkPhysicsClosest(p,ak_pc_closest_box(p,extent));
    }

    fn ak_pc_box_face_normal(point: AkVec3, extent: AkVec3) -> AkVec3 {
        let dx: F32 = extent.x - abs(point.x);
        let dy: F32 = extent.y - abs(point.y);
        let dz: F32 = extent.z - abs(point.z);
        if dx <= dy && dx <= dz {
            if point.x < 0.0 { return AkVec3(-1.0,0.0,0.0); }
            return AkVec3(1.0,0.0,0.0);
        }
        if dy <= dz {
            if point.y < 0.0 { return AkVec3(0.0,-1.0,0.0); }
            return AkVec3(0.0,1.0,0.0);
        }
        if point.z < 0.0 { return AkVec3(0.0,0.0,-1.0); }
        return AkVec3(0.0,0.0,1.0);
    }

    fn ak_pc_contact(normal: AkVec3, point: AkVec3, separation: F32) -> AkPhysicsManifold {
        let mut result: AkPhysicsManifold = zero<AkPhysicsManifold>();
        result.normal = normal;
        result.points[0] = point;
        result.count = 1;
        result.separation = separation;
        return result;
    }

    fn ak_pc_round_pair(a: AkPhysicsShape, b: AkPhysicsShape, skin: F32, fallback: AkVec3) -> AkPhysicsManifold {
        let near: AkPhysicsClosest = ak_pc_segment_pair(a.a,a.b,b.a,b.b);
        let direction: AkVec3 = ak_geo_subtract(near.b,near.a);
        let distance: F32 = ak_geo_length(direction);
        let separation: F32 = distance - a.radius - b.radius;
        if !is_finite(distance) || separation > skin { return zero<AkPhysicsManifold>(); }
        let normal: AkVec3 = ak_geo_normalize(direction,fallback);
        let surface: AkVec3 = ak_geo_add(near.a,ak_geo_scale(normal,a.radius + separation*0.5));
        return ak_pc_contact(normal,surface,separation);
    }

    fn ak_pc_round_box(shape: AkPhysicsShape, box_: AkPhysicsBox, skin: F32) -> AkPhysicsManifold {
        let start: AkVec3 = ak_pc_to_local(box_,ak_geo_subtract(shape.a,box_.center));
        let delta: AkVec3 = ak_pc_to_local(box_,ak_geo_subtract(shape.b,shape.a));
        let near: AkPhysicsClosest = ak_pc_segment_box(start,delta,box_.extent);
        let gap: AkVec3 = ak_geo_subtract(near.b,near.a);
        let distance: F32 = ak_geo_length(gap);
        let mut separation: F32 = distance - shape.radius;
        if !is_finite(distance) || separation > skin { return zero<AkPhysicsManifold>(); }
        let mut normal: AkVec3 = zero<AkVec3>();
        let mut surface: AkVec3 = near.b;
        if distance > 0.000001 { normal = ak_geo_scale(gap,1.0/distance); }
        else {
            let end: AkVec3 = ak_geo_add(start,delta);
            let axes: Array<AkVec3,3> = array<Array<AkVec3,3>>(AkVec3(1.0,0.0,0.0),AkVec3(0.0,1.0,0.0),AkVec3(0.0,0.0,1.0));
            let mut depth: F32 = from_bits<F32>(U32(2139095039));
            for i in 0..3 {
                let a: F32 = ak_pc_component(start,i);
                let b: F32 = ak_pc_component(end,i);
                let half: F32 = ak_pc_component(box_.extent,i);
                let negative: F32 = half + ak_pc_max(a,b);
                let positive: F32 = half - ak_pc_min(a,b);
                if negative < depth { depth = negative; normal = axes[i]; }
                if positive < depth { depth = positive; normal = ak_geo_scale(axes[i],-1.0); }
            }
            surface = ak_pc_closest_box(ak_geo_subtract(near.a,ak_geo_scale(normal,depth)),box_.extent);
            separation = -shape.radius - depth;
        }
        return ak_pc_contact(ak_pc_from_local(box_,normal),ak_geo_add(box_.center,ak_pc_from_local(box_,surface)),separation);
    }

    fn ak_pc_sat(a: AkPhysicsBox, b: AkPhysicsBox, raw: AkVec3, feature: USize, best: AkPhysicsSat) -> AkPhysicsSat {
        let squared: F32 = ak_geo_length_squared(raw);
        if squared <= 0.000000000001 { return best; }
        let mut axis: AkVec3 = ak_geo_scale(raw,1.0/sqrt(squared));
        let distance: F32 = ak_geo_dot(ak_geo_subtract(b.center,a.center),axis);
        let separation: F32 = abs(distance) - ak_pc_box_radius(a,axis) - ak_pc_box_radius(b,axis);
        if separation <= best.separation { return best; }
        if distance < 0.0 { axis = ak_geo_scale(axis,-1.0); }
        return AkPhysicsSat(axis,separation,feature);
    }

    fn ak_pc_face_center(box_: AkPhysicsBox, axis: USize, direction: AkVec3) -> AkVec3 {
        let n: AkVec3 = ak_pc_axis(box_,axis);
        let mut h: F32 = ak_pc_component(box_.extent,axis);
        if ak_geo_dot(n,direction) < 0.0 { h = -h; }
        return ak_geo_add(box_.center,ak_geo_scale(n,h));
    }

    fn ak_pc_face(box_: AkPhysicsBox, n: AkVec3) -> AkPhysicsFace {
        let mut axis: USize = 0;
        let mut score: F32 = abs(ak_geo_dot(box_.x,n));
        for i in 1..3 {
            let value: F32 = abs(ak_geo_dot(ak_pc_axis(box_,i),n));
            if value > score { score = value; axis = i; }
        }
        let center: AkVec3 = ak_pc_face_center(box_,axis,n);
        let i: USize = (axis + 1) % 3;
        let j: USize = (axis + 2) % 3;
        let a: AkVec3 = ak_geo_scale(ak_pc_axis(box_,i),ak_pc_component(box_.extent,i));
        let b: AkVec3 = ak_geo_scale(ak_pc_axis(box_,j),ak_pc_component(box_.extent,j));
        let mut face: AkPhysicsFace = zero<AkPhysicsFace>();
        face.count = 4;
        face.vertices[0] = ak_geo_subtract(ak_geo_subtract(center,a),b);
        face.vertices[1] = ak_geo_subtract(ak_geo_add(center,a),b);
        face.vertices[2] = ak_geo_add(ak_geo_add(center,a),b);
        face.vertices[3] = ak_geo_add(ak_geo_subtract(center,a),b);
        return face;
    }

    fn ak_pc_clip(face: AkPhysicsFace, center: AkVec3, axis: AkVec3, limit: F32) -> AkPhysicsFace {
        let mut clipped: AkPhysicsFace = zero<AkPhysicsFace>();
        if face.count == 0 { return clipped; }
        let mut a: AkVec3 = face.vertices[face.count - 1];
        let mut da: F32 = ak_geo_dot(ak_geo_subtract(a,center),axis)-limit;
        for i in 0..face.count {
            let b: AkVec3 = face.vertices[i];
            let db: F32 = ak_geo_dot(ak_geo_subtract(b,center),axis)-limit;
            if (da < 0.0 && db > 0.0) || (da > 0.0 && db < 0.0) {
                clipped.vertices[clipped.count] = ak_geo_add(a,ak_geo_scale(ak_geo_subtract(b,a),da/(da-db)));
                clipped.count = clipped.count + 1;
            }
            if db <= 0.0 {
                clipped.vertices[clipped.count] = b;
                clipped.count = clipped.count + 1;
            }
            a = b;
            da = db;
        }
        return clipped;
    }

    fn ak_pc_boxes_face(reference: AkPhysicsBox, incident: AkPhysicsBox, axis: USize, direction: AkVec3,
        skin: F32, sat: AkPhysicsSat) -> AkPhysicsManifold {
        let center: AkVec3 = ak_pc_face_center(reference,axis,direction);
        let mut face: AkPhysicsFace = ak_pc_face(incident,ak_geo_scale(direction,-1.0));
        for i in 1..3 {
            let j: USize = (axis + i) % 3;
            let side: AkVec3 = ak_pc_axis(reference,j);
            let extent: F32 = ak_pc_component(reference.extent,j);
            face = ak_pc_clip(face,center,side,extent);
            face = ak_pc_clip(face,center,ak_geo_scale(side,-1.0),extent);
        }
        let mut result: AkPhysicsManifold = zero<AkPhysicsManifold>();
        result.normal = sat.normal;
        result.separation = sat.separation;
        let mut accepted: Array<AkVec3,8> = zero<Array<AkVec3,8>>();
        let mut count: USize = 0;
        for i in 0..face.count {
            let point: AkVec3 = face.vertices[i];
            let gap: F32 = ak_geo_dot(ak_geo_subtract(point,center),direction);
            if gap <= skin + 0.000001 {
                accepted[count] = ak_geo_subtract(point,ak_geo_scale(direction,gap*0.5));
                count = count + 1;
            }
        }
        if count == 0 { return ak_pc_contact(sat.normal,center,sat.separation); }
        result.count = count;
        if count > 4 { result.count = 4; }
        for i in 0..result.count { result.points[i] = accepted[i*count/result.count]; }
        return result;
    }

    fn ak_pc_box_edge(box_: AkPhysicsBox, axis: USize, direction: AkVec3) -> AkPhysicsClosest {
        let mut center: AkVec3 = box_.center;
        for i in 0..3 {
            if i == axis { continue; }
            let n: AkVec3 = ak_pc_axis(box_,i);
            let mut side: F32 = ak_pc_component(box_.extent,i);
            if ak_geo_dot(n,direction) < 0.0 { side = -side; }
            center = ak_geo_add(center,ak_geo_scale(n,side));
        }
        let d: AkVec3 = ak_geo_scale(ak_pc_axis(box_,axis),ak_pc_component(box_.extent,axis));
        return AkPhysicsClosest(ak_geo_subtract(center,d),ak_geo_add(center,d));
    }

    fn ak_pc_boxes(a: AkPhysicsBox, b: AkPhysicsBox, skin: F32) -> AkPhysicsManifold {
        let mut sat: AkPhysicsSat = AkPhysicsSat(AkVec3(0.0,1.0,0.0),-from_bits<F32>(U32(2139095039)),0);
        for i in 0..3 {
            sat = ak_pc_sat(a,b,ak_pc_axis(a,i),i,sat);
            if sat.separation > skin { return zero<AkPhysicsManifold>(); }
            sat = ak_pc_sat(a,b,ak_pc_axis(b,i),i + 3,sat);
            if sat.separation > skin { return zero<AkPhysicsManifold>(); }
        }
        for i in 0..3 {
            for j in 0..3 {
                sat = ak_pc_sat(a,b,ak_geo_cross(ak_pc_axis(a,i),ak_pc_axis(b,j)),6 + i*3 + j,sat);
                if sat.separation > skin { return zero<AkPhysicsManifold>(); }
            }
        }
        if sat.feature < 3 { return ak_pc_boxes_face(a,b,sat.feature,sat.normal,skin,sat); }
        let opposite: AkVec3 = ak_geo_scale(sat.normal,-1.0);
        if sat.feature < 6 { return ak_pc_boxes_face(b,a,sat.feature - 3,opposite,skin,sat); }
        let a_edge: AkPhysicsClosest = ak_pc_box_edge(a,(sat.feature - 6)/3,sat.normal);
        let b_edge: AkPhysicsClosest = ak_pc_box_edge(b,(sat.feature - 6)%3,opposite);
        let near: AkPhysicsClosest = ak_pc_segment_pair(a_edge.a,a_edge.b,b_edge.a,b_edge.b);
        return ak_pc_contact(sat.normal,ak_geo_scale(ak_geo_add(near.a,near.b),0.5),sat.separation);
    }

    fn ak_pc_collide(a: AkPhysicsShape, b: AkPhysicsShape, skin: F32, fallback: AkVec3) -> AkPhysicsManifold {
        if ak_pc_round(a) {
            if ak_pc_round(b) { return ak_pc_round_pair(a,b,skin,fallback); }
            return ak_pc_round_box(a,b.box_,skin);
        }
        if ak_pc_round(b) {
            let mut contact: AkPhysicsManifold = ak_pc_round_box(b,a.box_,skin);
            contact.normal = ak_geo_scale(contact.normal,-1.0);
            return contact;
        }
        return ak_pc_boxes(a.box_,b.box_,skin);
    }

    fn ak_pc_first_root(q: AkPhysicsQuadratic, limit: F32) -> F32 {
        if q.c <= 0.0 { return 0.0; }
        if q.a <= 0.0 || q.b >= 0.0 { return -1.0; }
        let discriminant: F64 = q.b*q.b - q.a*q.c;
        if discriminant < 0.0 { return -1.0; }
        let time: F64 = q.c/(-q.b + sqrt(discriminant));
        if time > cast<F64>(limit) { return -1.0; }
        return cast<F32>(time);
    }

    fn ak_pc_cast_box(box_: AkPhysicsBox, start: AkVec3, delta: AkVec3, radius: F32, limit: F32) -> AkPhysicsShapeHit {
        let o: AkVec3 = ak_pc_to_local(box_,ak_geo_subtract(start,box_.center));
        let d: AkVec3 = ak_pc_to_local(box_,delta);
        let knots: AkPhysicsKnots = ak_pc_box_knots(o,d,box_.extent,limit);
        for i in 1..knots.count {
            let begin: F32 = knots.times[i - 1];
            let end: F32 = knots.times[i];
            let mut q: AkPhysicsQuadratic = ak_pc_box_quadratic(o,d,box_.extent,begin,end);
            q.c = q.c - cast<F64>(radius)*cast<F64>(radius);
            let time: F32 = ak_pc_first_root(q,end - begin);
            if time < 0.0 { continue; }
            let at: AkVec3 = ak_geo_add(o,ak_geo_scale(d,begin + time));
            let outward: AkVec3 = ak_geo_subtract(at,ak_pc_closest_box(at,box_.extent));
            let normal: AkVec3 = ak_geo_normalize(outward,ak_pc_box_face_normal(at,box_.extent));
            return AkPhysicsShapeHit(begin + time,ak_pc_from_local(box_,normal),true);
        }
        return zero<AkPhysicsShapeHit>();
    }

    fn ak_pc_round_quadratic(offset: AkVec3, direction: AkVec3, radius: F32) -> AkPhysicsQuadratic {
        let x: F64 = cast<F64>(offset.x);
        let y: F64 = cast<F64>(offset.y);
        let z: F64 = cast<F64>(offset.z);
        let dx: F64 = cast<F64>(direction.x);
        let dy: F64 = cast<F64>(direction.y);
        let dz: F64 = cast<F64>(direction.z);
        return AkPhysicsQuadratic(dx*dx+dy*dy+dz*dz,x*dx+y*dy+z*dz,x*x+y*y+z*z-cast<F64>(radius)*cast<F64>(radius));
    }

    fn ak_pc_cast_round(shape: AkPhysicsShape, start: AkVec3, delta: AkVec3, radius: F32, limit: F32) -> AkPhysicsShapeHit {
        let r: F32 = radius + shape.radius;
        let closest: AkVec3 = ak_pc_segment_point(start,shape.a,shape.b);
        let offset: AkVec3 = ak_geo_subtract(start,closest);
        let fallback: AkVec3 = ak_geo_normalize(ak_geo_scale(delta,-1.0),AkVec3(0.0,1.0,0.0));
        if ak_pc_round_quadratic(offset,delta,r).c <= 0.0 {
            return AkPhysicsShapeHit(0.0,ak_geo_normalize(offset,fallback),true);
        }
        let mut best: F32 = ak_pc_first_root(ak_pc_round_quadratic(ak_geo_subtract(start,shape.a),delta,r),limit);
        let axis: AkVec3 = ak_geo_subtract(shape.b,shape.a);
        let length: F32 = ak_geo_length(axis);
        if length > 0.000001 {
            let b: F32 = ak_pc_first_root(ak_pc_round_quadratic(ak_geo_subtract(start,shape.b),delta,r),limit);
            if b >= 0.0 && (b < best || best < 0.0) { best = b; }
            let n: AkVec3 = ak_geo_scale(axis,1.0/length);
            let from_a: AkVec3 = ak_geo_subtract(start,shape.a);
            let y: F32 = ak_geo_dot(n,from_a);
            let dy: F32 = ak_geo_dot(n,delta);
            let side: F32 = ak_pc_first_root(ak_pc_round_quadratic(ak_geo_subtract(from_a,ak_geo_scale(n,y)),
                ak_geo_subtract(delta,ak_geo_scale(n,dy)),r),limit);
            if side >= 0.0 && (side < best || best < 0.0) {
                let height: F32 = y + dy*side;
                if height >= 0.0 && height <= length { best = side; }
            }
        }
        if best < 0.0 { return zero<AkPhysicsShapeHit>(); }
        let point: AkVec3 = ak_geo_add(start,ak_geo_scale(delta,best));
        let normal: AkVec3 = ak_geo_normalize(ak_geo_subtract(point,ak_pc_segment_point(point,shape.a,shape.b)),fallback);
        return AkPhysicsShapeHit(best,normal,true);
    }

    fn ak_pc_cast(shape: AkPhysicsShape, start: AkVec3, delta: AkVec3, radius: F32, limit: F32) -> AkPhysicsShapeHit {
        if ak_pc_round(shape) { return ak_pc_cast_round(shape,start,delta,radius,limit); }
        return ak_pc_cast_box(shape.box_,start,delta,radius,limit);
    }

    fn ak_pc_cast_capsule(source: AkPhysicsShape, target: AkPhysicsShape, travel: AkVec3, limit: F32) -> AkPhysicsCapsuleHit {
        let length: F32 = ak_geo_length(travel);
        let middle: AkVec3 = ak_geo_scale(ak_geo_add(source.a,source.b),0.5);
        let mut target_center: AkVec3 = target.box_.center;
        if ak_pc_round(target) { target_center = ak_geo_scale(ak_geo_add(target.a,target.b),0.5); }
        let fallback: AkVec3 = ak_geo_normalize(ak_geo_subtract(target_center,middle),AkVec3(0.0,-1.0,0.0));
        let mut time: F32 = 0.0;
        for i in 0..32 {
            let advance: AkVec3 = ak_geo_scale(travel,time);
            let mut probe: AkPhysicsShape = source;
            probe.a = ak_geo_add(source.a,advance);
            probe.b = ak_geo_add(source.b,advance);
            let manifold: AkPhysicsManifold = ak_pc_collide(probe,target,length*(limit - time) + 0.00001,fallback);
            if manifold.count == 0 { break; }
            let speed: F32 = ak_geo_dot(travel,manifold.normal);
            if manifold.separation <= 0.00001 {
                if time == 0.0 && length > 0.0 && speed <= 0.0000001 { break; }
                return AkPhysicsCapsuleHit(time,ak_geo_scale(manifold.normal,-1.0),manifold.points[0],manifold.separation,true);
            }
            if speed <= 0.0000001 { break; }
            let next: F32 = time + manifold.separation/speed;
            if next <= time || next > limit { break; }
            time = next;
        }
        return zero<AkPhysicsCapsuleHit>();
    }
}
