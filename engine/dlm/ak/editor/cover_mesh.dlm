module ak.editor.cover_mesh
import ak.editor.land_tree

native {
    fn ak_cover_face(m: &mut AkMesh, a: USize, b: USize, c: USize, lod: USize) -> Unit {
        if lod == 0 { ak_mesh_triangle(m,cast<U32>(a),cast<U32>(b),cast<U32>(c)); }
        else { ak_mesh_reduced_face(&mut m.levels[lod-1],a,b,c); }
    }

    fn ak_cover_strip(m: &mut AkMesh, origin: AkVec3, delta: AkVec3, wing: AkVec3, bend: AkVec3,
        tip: F32, band: USize, detail: USize) -> Unit {
        let start: USize = len(&m.vertices);
        let half: F32 = 0.25*cast<F32>(band);
        for j in 0..5 {
            let t: F32 = cast<F32>(j)*0.25;
            let mid: AkVec3 = ak_geo_add(origin,ak_geo_add(ak_geo_scale(delta,t),ak_geo_scale(bend,t*(1.0-t))));
            let axis: AkVec3 = ak_geo_add(delta,ak_geo_scale(bend,1.0-2.0*t));
            let n: AkVec3 = ak_geo_normalize(ak_geo_cross(wing,axis),AkVec3(0.0,1.0,0.0));
            let mut radius: F32 = ak_math_lerp(1.0,tip,t*t);
            if band == 0 || band == 2 { radius = 0.055+sin(3.075*t+0.04); }
            for side in 0..2 {
                let d: F32 = 2.0*cast<F32>(side)-1.0;
                let norm: AkVec3 = ak_geo_normalize(ak_geo_add(n,ak_geo_scale(wing,d*2.7)),n);
                ak_mesh_vertex(m,ak_geo_add(mid,ak_geo_scale(wing,radius*d)),norm,half+0.125+d*0.115,t);
            }
        }
        for lod in 0..detail+1 {
            let mut steps: USize = 4;
            if lod == 1 { steps = 2; }
            if lod == 2 { steps = 1; }
            if lod == 2 && (band == 0 || band == 2) {
                for j in 0..2 {
                    let a: USize = start+1+j*8;
                    ak_cover_face(m,a,start+4,start+5,lod);
                    ak_cover_face(m,a,start+5,start+4,lod);
                }
                continue;
            }
            for j in 0..steps {
                let a: USize = start+j*8/steps; let b: USize = a+8/steps;
                ak_cover_face(m,a,a+1,b,lod); ak_cover_face(m,b,a+1,b+1,lod);
                ak_cover_face(m,b,a+1,a,lod); ak_cover_face(m,b+1,a+1,b,lod);
            }
        }
    }

    fn ak_cover_axis(a: F32) -> AkVec3 { return AkVec3(cos(a),0.0,sin(a)); }

    fn ak_cover_plant(m: &mut AkMesh, family: USize, key: U32) -> Unit {
        let counts: Array<USize,6> = array<Array<USize,6>>(8,17,11,0,9,7);
        let up: AkVec3 = AkVec3(0.0,1.0,0.0);
        for i in 0..counts[family-1] {
            let j: I32 = cast<I32>(i);
            let theta: F32 = cast<F32>(i)*2.39996323+0.36*ak_shader_hash(j,0,key);
            let dir: AkVec3 = ak_cover_axis(theta);
            let right: AkVec3 = AkVec3(-dir.z,0.0,dir.x);
            let h: F32 = 0.7+0.5*ak_shader_hash(j,1,key);
            let r: F32 = sqrt(ak_shader_hash(j,2,key));
            let base: AkVec3 = ak_geo_add(ak_geo_scale(dir,0.17*r),AkVec3(0.0,-0.05,0.0));
            let mut keep: USize = 2;
            if i%3 == 2 { keep = 1; }
            if family == 2 {
                let growth: AkVec3 = ak_geo_add(ak_geo_scale(dir,0.04+0.26*r),ak_geo_scale(up,h*(0.6-r*0.23)));
                ak_cover_strip(m,base,growth,ak_geo_scale(right,0.024),ak_geo_scale(dir,-0.19),0.04,3,keep);
            } else if family == 1 || family == 3 {
                let mut axis: AkVec3 = ak_geo_add(ak_geo_scale(dir,r*0.54),ak_geo_scale(up,0.24*h));
                let mut bend: AkVec3 = ak_geo_scale(up,0.75*h);
                let mut root: AkVec3 = ak_geo_scale(base,0.36);
                let mut width: F32 = 0.007; let mut pairs: USize = 7;
                if family == 3 {
                    axis = ak_geo_add(ak_geo_scale(dir,r*0.5),ak_geo_scale(up,(1.05-r*0.43)*h));
                    bend = ak_geo_scale(dir,-0.43); width = 0.019; pairs = 5;
                }
                root.y = -0.035;
                ak_cover_strip(m,root,axis,ak_geo_scale(right,width),bend,0.25,1,keep);
                for p in 0..pairs {
                    for side in 0..2 {
                        let sign: F32 = cast<F32>(side)*2.0-1.0;
                        let t: F32 = 0.21+0.78*(cast<F32>(p)+0.4*cast<F32>(side))/cast<F32>(pairs);
                        let at: AkVec3 = ak_geo_add(root,ak_geo_add(ak_geo_scale(axis,t),ak_geo_scale(bend,t*(1.0-t))));
                        let mut v: AkVec3 = ak_geo_add(ak_geo_scale(right,sign),ak_geo_scale(dir,0.65));
                        let mut span: F32 = 0.112*h*(1.25-t); let mut w: F32 = 0.02*(1.3-t);
                        let mut arc: F32 = 0.065; let mut leaf: USize = 0;
                        if p%2 == 0 { leaf = keep; }
                        if family == 3 {
                            v = ak_geo_add(ak_cover_axis(theta+sign*(t*5.0+0.8)),ak_geo_scale(up,0.32));
                            span = 0.22*h*(1.3-0.58*t); w = 0.071; arc = 0.15; leaf = keep;
                        }
                        let transverse: AkVec3 = ak_geo_normalize(ak_geo_cross(v,up),dir);
                        ak_cover_strip(m,at,ak_geo_scale(v,span),ak_geo_scale(transverse,w),ak_geo_scale(up,arc),0.0,0,leaf);
                    }
                }
            } else {
                let mut rise: F32 = 1.16*h;
                if family == 6 { rise = 0.49*h; }
                let axis: AkVec3 = ak_geo_add(ak_geo_scale(dir,0.17*r),ak_geo_scale(up,rise));
                let end: AkVec3 = ak_geo_add(base,axis);
                ak_cover_strip(m,base,axis,ak_geo_scale(right,0.009),zero<AkVec3>(),0.6,3,2);
                for k in 0..3 {
                    let t: F32 = 0.09+0.17*cast<F32>(k);
                    let d: AkVec3 = ak_cover_axis(theta+cast<F32>(k)*2.5);
                    let leaf: AkVec3 = ak_geo_add(ak_geo_scale(d,0.22*rise),ak_geo_scale(up,rise*(0.55-t*0.55)));
                    ak_cover_strip(m,ak_geo_add(base,ak_geo_scale(axis,t)),leaf,ak_geo_scale(ak_geo_cross(d,up),0.028),ak_geo_scale(up,0.21*rise),0.05,3,keep);
                }
                if family == 5 {
                    let head: AkVec3 = ak_geo_scale(axis,0.185);
                    ak_cover_strip(m,end,head,ak_geo_scale(right,0.023),zero<AkVec3>(),0.0,2,2);
                    ak_cover_strip(m,end,head,ak_geo_scale(dir,0.023),zero<AkVec3>(),0.0,2,keep);
                } else {
                    for petal in 0..6 {
                        let d: AkVec3 = ak_cover_axis(theta+cast<F32>(petal)*1.04719755);
                        let tip: AkVec3 = ak_geo_add(ak_geo_scale(d,0.047),ak_geo_scale(up,0.018*h));
                        ak_cover_strip(m,end,tip,ak_geo_scale(ak_geo_cross(d,up),0.019),ak_geo_scale(up,-0.024),0.0,2,keep);
                    }
                }
            }
        }
    }

    // The seams of the basalt rings reuse vertex positions across all three levels.
    fn ak_cover_stone(m: &mut AkMesh, key: U32) -> Unit {
        let radii: Array<F32,5> = array<Array<F32,5>>(0.47,0.62,0.57,0.37,0.22);
        let heights: Array<F32,5> = array<Array<F32,5>>(-0.2,0.04,0.26,0.41,0.45);
        for j in 0..5 {
            for i in 0..13 {
                let angle: F32 = 6.2831853*cast<F32>(i%12)/12.0;
                let d: AkVec3 = ak_cover_axis(angle);
                let rnd: F32 = ak_shader_hash(cast<I32>(i%12),cast<I32>(j),key)-0.5;
                let scale: F32 = radii[j]*(1.0+0.32*rnd+0.09*cos(3.0*angle));
                let pos: AkVec3 = AkVec3(scale*d.x+0.025*cast<F32>(j),heights[j]+0.095*rnd,scale*d.z*0.74);
                let n: AkVec3 = ak_geo_normalize(AkVec3(d.x,cast<F32>(j*j)*0.17-0.4+rnd*0.31,d.z*1.35),d);
                ak_mesh_vertex(m,pos,n,cast<F32>(i)/12.0,cast<F32>(j)*0.24);
            }
        }
        ak_mesh_vertex(m,AkVec3(0.1,0.48,0.0),AkVec3(0.0,1.0,0.0),0.5,1.0);
        ak_mesh_vertex(m,AkVec3(0.0,-0.22,0.0),AkVec3(0.0,-1.0,0.0),0.5,0.0);
        for lod in 0..3 {
            let step: USize = lod+1;
            for k in 0..12/step {
                let i: USize = k*step;
                let mut low: USize = i;
                for row in 1..5 {
                    if lod > 0 && row == 3 { continue; }
                    if lod == 2 && row == 1 { continue; }
                    let high: USize = row*13+i;
                    ak_cover_face(m,low,high,high+step,lod); ak_cover_face(m,low,high+step,low+step,lod);
                    low = high;
                }
                ak_cover_face(m,low,65,low+step,lod); ak_cover_face(m,i,i+step,66,lod);
            }
        }
    }


    fn ak_cover_texture(lib: &mut AkMeshLibrary, family: USize) -> USize {
        let n: USize = 128;
        let mut color: Buffer<U32> = buffer<U32>(n*n);
        let mut height: Buffer<F32> = buffer<F32>(n*n);
        let mut normal: Buffer<U32> = buffer<U32>(n*n);
        let key: U32 = U32(85037)+cast<U32>(family);
        for i in 0..n*n {
            let px: USize = i%n; let py: USize = i/n;
            let u: F32 = cast<F32>(px)/127.0; let v: F32 = cast<F32>(py)/127.0;
            let grain: F32 = ak_shader_hash(cast<I32>(px),cast<I32>(py),key);
            let d: F32 = abs((cast<F32>(px%32)+0.5)/16.0-1.0);
            let mut rgb: AkVec3 = zero<AkVec3>();
            if family == 4 {
                let t: F32 = ak_shader_fbm(6.0*u,v*7.0,key,5);
                let ridge: F32 = ak_math_saturate(1.0-abs(sin(t*6.0+v*15.0+grain*0.3))*6.0);
                let moss: F32 = ak_math_saturate((t+v*0.29-0.8)*5.0);
                let shade: F32 = 0.21+0.36*t+0.09*grain+0.1*v-0.07*ridge;
                rgb = AkVec3(shade*0.97-0.12*moss,shade+0.026*moss,shade*1.04-0.21*moss);
                height[i] = t+grain*0.085-0.18*ridge;
            } else {
                let vein: F32 = ak_math_saturate(1.0-abs(sin((v-d*0.095)*33.0))*5.0);
                let stem: F32 = ak_math_saturate(1.0-d*8.0);
                let green: F32 = 0.29+0.25*v+0.075*grain+0.086*vein+0.151*stem;
                let mut hue: F32 = 0.43;
                if family == 3 { hue = 0.34; }
                if family == 2 || family == 5 { hue = 0.72; }
                rgb = AkVec3(hue*green,green,0.28*green);
                height[i] = green*0.5+stem*0.14;
                if px/32 == 1 && family == 3 { rgb = AkVec3(0.35,0.235,0.12); }
                if px/32 == 2 {
                    if family == 5 { rgb = AkVec3(0.42+0.11*grain,0.245+0.12*grain,0.125); }
                    if family == 6 { rgb = AkVec3(0.99,0.48+0.4*v,0.05+0.25*v); }
                }
            }
            color[i] = ak_image_rgba(ak_texture_byte(rgb.x),ak_texture_byte(rgb.y),ak_texture_byte(rgb.z),255);
        }
        for i in 0..n*n {
            let x: USize = i%n; let y: USize = i/n;
            let dx: F32 = height[y*n+(x+n-1)%n]-height[y*n+(x+1)%n];
            let dy: F32 = height[((y+n-1)%n)*n+x]-height[((y+1)%n)*n+x];
            let v: AkVec3 = ak_geo_normalize(AkVec3(dx,dy,0.42),AkVec3(0.0,0.0,1.0));
            normal[i] = ak_image_rgba(ak_texture_byte(v.x*0.5+0.5),ak_texture_byte(v.y*0.5+0.5),ak_texture_byte(v.z*0.5+0.5),255);
        }
        let base: USize = len(&lib.textures);
        let diffuse: AkTexture = ak_texture_build_mode(AkImage(128,128,move color,true),&lib.linear,false);
        let normals: AkTexture = ak_texture_build_mode(AkImage(128,128,move normal,true),&lib.linear,true);
        push(&mut lib.textures,move diffuse); push(&mut lib.textures,move normals);
        return base;
    }

    fn ak_cover_install(lib: &mut AkMeshLibrary, family: USize) -> AkMeshBinding {
        if family < 1 || family > 6 { return zero<AkMeshBinding>(); }
        let found: AkMeshBinding = lib.ground.cover_assets[family-1];
        if found.mesh != 0 { return found; }
        let mut m: AkMesh = zero<AkMesh>(); m.bounds = ak_geo_empty_aabb();
        resize(&mut m.levels,2);
        m.levels[0].error = 0.032; m.levels[1].error = 0.12;
        let key: U32 = U32(6029)+cast<U32>(family)*U32(313);
        if family == 4 { ak_cover_stone(&mut m,key); }
        else { ak_cover_plant(&mut m,family,key); }
        let b: AkMeshBinding = AkMeshBinding(len(&lib.meshes),len(&lib.materials));
        let base: USize = ak_cover_texture(lib,family);
        let mut mat: AkMeshMaterial = ak_mesh_material(AkVec3(1.0,1.0,1.0));
        mat.texture = AkTextureMap(base,1.0,1.0,0.0,0.0,true);
        mat.maps.images[0] = base+1; mat.maps.clamp_mask = 1; mat.maps.normal_scale = 0.75;
        mat.surface.roughness = 0.84;
        if family != 4 { mat.effect = 1; lib.animated = true; }
        push(&mut lib.meshes,move m); push(&mut lib.materials,mat);
        lib.ground.cover_assets[family-1] = b;
        return b;
    }
}
