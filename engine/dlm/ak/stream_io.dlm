module ak.stream_io
import ak.asset_source
import ak.obj
import ak.material
import ak.image_png
import ak.mesh_opt
import ak.mesh_lod
import ak.gltf
import ak.mesh_cache

native {
    record AkDecodedAsset repr(C) {
        gl: AkGlMaterials; gl_cost: AkGlCost;
        order: AkMeshOrder;
        model: AkObjModel; materials: AkMtlData; texture: AkTexture; sections: Buffer<USize>;
    }
    record AkStreamTransfer repr(C) {
        options: AkTextureSide; gl_usage: AkGlUsage;
        logical: Buffer<U8>; root: Buffer<U8>; package_path: Buffer<U8>;
        path: Buffer<U8>; offset: U64; size: U64; expected: U64; hash: U64;
        bytes: Buffer<U8>; start: USize; done: USize; count: USize;
        kind: U32; format: U32; probe: Bool; header: Bool; overrides: Bool;
    }
    record AkStreamResult repr(C) {
        transfer: AkStreamTransfer; decoded: AkDecodedAsset; resident: U64; pending: AkImportWrite;
        read: USize; error_at: USize; status: I32;
    }
    record AkStreamFlight repr(C) { result: Receiver<AkStreamResult>; task: Task<Bool>; }

    fn ak_stream_format(path: Slice<U8>) -> U32 {
        if ak_asset_has_extension(path,utf8_bytes(".png")) { return 1; }
        if ak_asset_has_extension(path,utf8_bytes(".bmp")) { return 2; }
        if ak_asset_has_extension(path,utf8_bytes(".tga")) { return 3; }
        if ak_composite_path(path) { return 4; }
        return 0;
    }

    fn ak_stream_header_size(format: U32) -> USize {
        if format == 1 { return 33; }
        if format == 2 { return 54; }
        return 18;
    }

    fn ak_stream_texture_size(bytes: Slice<U8>, format: U32) -> U64 {
        if len(bytes) < ak_stream_header_size(format) { return 0; }
        let mut width: USize = 0;
        let mut height: USize = 0;
        if format == 1 {
            if ak_png_word(bytes,0) != U32(0x89504e47) || ak_png_word(bytes,4) != U32(0x0d0a1a0a) ||
                ak_png_word(bytes,8) != 13 || ak_png_word(bytes,12) != U32(0x49484452) { return 0; }
            let header: AkPngHeader = ak_png_header(slice(&bytes,16,13));
            width = header.width;
            height = header.height;
        } else if format == 2 {
            if bytes[0] != 66 || bytes[1] != 77 { return 0; }
            width = cast<USize>(ak_image_le32(bytes,18));
            let h: U32 = ak_image_le32(bytes,22);
            height = cast<USize>(h);
            if (h & U32(2147483648)) != 0 { height = cast<USize>((~h)+1); }
        } else {
            width = cast<USize>(ak_image_le16(bytes,12));
            height = cast<USize>(ak_image_le16(bytes,14));
        }
        if !ak_image_size(width,height) { return 0; }
        let mut total: USize = 0;
        while true {
            total = total+width*height*size_of<U32>()+size_of<AkTextureLevel>();
            if width == 1 && height == 1 { return cast<U64>(total); }
            width = ak_texture_down_size(width);
            height = ak_texture_down_size(height);
        }
    }

    fn ak_stream_texture(input: Slice<U8>, format: U32, raw: Bool) -> AkTexture {
        return ak_stream_import(input,format,raw,false,zero<AkTextureImport>());
    }

    fn ak_stream_import(input: Slice<U8>, format: U32, raw: Bool, normal: Bool, options: AkTextureImport) -> AkTexture {
        let mut image: AkImage = zero<AkImage>();
        if format == 1 { image = ak_image_png(input); }
        else if format == 2 { image = ak_image_bmp(input); }
        else if format == 3 { image = ak_image_tga(input); }
        else if format == 4 { image = ak_image_composite(input); }
        if !image.valid { return zero<AkTexture>(); }
        let linear: Array<F32,256> = ak_texture_linear();
        return ak_texture_import(move image,&linear,raw,normal,options);
    }

    fn ak_stream_prepare_mesh(mesh: &mut AkMesh, order: &mut AkMeshOrder, keep_original: Bool) -> Unit {
        if len(&mesh.rig.weights) != 0 || len(&mesh.patches) != 0 { return; }
        if mesh.canopy.key != 0 { ak_mesh_partition(mesh); return; }
        ak_mesh_weld(mesh);
        if len(&mesh.indices) > 96 && len(&mesh.vertices) > 32 {
            if keep_original {
                resize(&mut order.indices,len(&mesh.indices));
                for i in 0..len(&mesh.indices) { order.indices[i] = mesh.indices[i]; }
            }
            if ak_mesh_reorder(mesh) {
                ak_mesh_fetch_pair(mesh,&mut order.indices);
                if keep_original {
                    ak_stream_choose_order(mesh,order,true);
                    ak_mesh_partition(mesh);
                    ak_stream_choose_order(mesh,order,false);
                }
            } else { order.indices = buffer<U32>(0); }
        }
        ak_mesh_partition(mesh);
        ak_mesh_lods(mesh);
    }

    fn ak_stream_mesh_size(model: &AkObjModel) -> U64 {
        let mesh: &AkMesh = &model.mesh;
        let mut size: USize = len(&mesh.vertices)*size_of<AkMeshVertex>() + len(&mesh.indices)*size_of<U32>() +
            len(&mesh.ranges)*(size_of<AkMeshRange>()+size_of<USize>()) + len(&mesh.meshlets)*size_of<AkMeshlet>() +
            (len(&model.libraries)+len(&model.names))*size_of<AkObjName>();
        size = size+len(&mesh.canopy.tint)*8+len(&mesh.canopy.capsules)*size_of<AkPlantCapsule>();
        size = size+len(&mesh.canopy.meadow)*size_of<AkMeadowCluster>();
        size = size+len(&mesh.canopy.crown)*size_of<AkCrownCluster>()+len(&mesh.canopy.reduced)*4+
            len(&mesh.canopy.splats)*size_of<AkCrownVertex>()+len(&mesh.canopy.assemblies)*4;
        size = size+ak_gl_rig_size(&mesh.rig);
        for i in 0..len(&mesh.levels) {
            let lod: &AkMeshLod = &mesh.levels[i];
            size = size+size_of<AkMeshLod>()+len(&lod.indices)*size_of<U32>()+len(&lod.ranges)*size_of<AkMeshRange>();
        }
        for i in 0..len(&model.libraries) { size = size+len(&model.libraries[i].text); }
        for i in 0..len(&model.names) { size = size+len(&model.names[i].text); }
        return cast<U64>(size);
    }

    fn ak_stream_material_size(file: &AkMtlData) -> U64 {
        let mut size: USize = len(&file.entries)*size_of<AkMtlEntry>();
        for i in 0..len(&file.entries) {
            size = size+len(&file.entries[i].name)+len(&file.entries[i].texture)+len(&file.entries[i].normal)+len(&file.entries[i].orm);
        }
        return cast<U64>(size);
    }

    fn ak_stream_decode(result: &mut AkStreamResult) -> Unit {
        let input: Slice<U8> = slice(&result.transfer.bytes,result.transfer.start,result.transfer.done);
        if result.transfer.kind == 1 {
            let mut model: AkObjModel = zero<AkObjModel>();
            let mut extra: USize = 0;
            let mut cache: AkMeshCache = ak_mesh_cache_open(input,&result.transfer.path,result.transfer.offset,
                &result.transfer.logical,result.transfer.overrides);
            let mut eligible: Bool = len(&result.transfer.logical) == 0;
            let mut hit: Bool = false;
            if len(&result.transfer.logical) != 0 {
                let mut source: AkAssetSource = ak_asset_source_open(slice(&result.transfer.root,0,len(&result.transfer.root)),
                    slice(&result.transfer.package_path,0,len(&result.transfer.package_path)));
                let gl: AkGlModel = ak_gl_load_prepared(&mut source,slice(&result.transfer.logical,0,len(&result.transfer.logical)),
                    input,true,&mut result.pending,true,&mut cache.model.mesh,&mut eligible);
                if gl.status != 0 { result.status = gl.status; result.error_at = gl.offset; return; }
                hit = eligible && cache.model.valid && len(&gl.mesh.meshlets) != 0;
                model.mesh = move gl.mesh;
                model.valid = true;
                extra = gl.materials.bytes+len(&gl.materials.entries)*size_of<AkMeshMaterial>();
                extra = extra+len(&gl.materials.refs)*size_of<AkGlMapRef>();
                for i in 0..len(&gl.materials.refs) { extra = extra+len(&gl.materials.refs[i].path); }
                result.decoded.gl = move gl.materials;
            } else if cache.model.valid {
                model = ak_mesh_cache_take(&mut cache);
                hit = true;
            } else { model = ak_obj_parse(input); }
            if !model.valid || !ak_mesh_validate(&model.mesh,len(&model.names)+1+len(&result.decoded.gl.entries)) {
                result.status = -15;
                result.error_at = model.offset;
                return;
            }
            let keep: Bool = result.transfer.overrides || len(&model.libraries) != 0 || extra != 0;
            if hit {
                result.decoded.order = move cache.order;
            } else {
                ak_stream_prepare_mesh(&mut model.mesh,&mut result.decoded.order,keep);
                if eligible && len(&cache.path) != 0 {
                    ak_mesh_cache_save(&cache,&model,&result.decoded.order,&mut result.pending);
                }
            }
            for i in 0..len(&model.mesh.ranges) {
                push(&mut result.decoded.sections,model.mesh.ranges[i].material);
            }
            result.resident = ak_stream_mesh_size(&model)+cast<U64>(extra+
                len(&result.decoded.order.indices)*size_of<U32>()+len(&result.decoded.order.meshlets)*size_of<AkMeshlet>());
            result.decoded.model = move model;
        } else if result.transfer.kind == 0x40000002 {
            let linear: Array<F32,256> = ak_texture_linear();
            let options: AkTextureImport = ak_texture_read_side(&result.transfer.options);
            result.decoded.gl_cost.encoded = len(input);
            let texture: AkTexture = ak_gl_map_import(slice(&result.transfer.logical,0,len(&result.transfer.logical)),
                input,result.transfer.gl_usage,options,&linear,
                &mut result.decoded.gl_cost,268435456,&mut result.pending);
            if len(&texture.levels) == 0 { result.status = -43; return; }
            result.resident = cast<U64>(result.decoded.gl_cost.bytes);
            result.decoded.texture = move texture;
        } else if result.transfer.kind == 2 || result.transfer.kind == 0x80000002 || result.transfer.kind == 0xc0000002 {
            let options: AkTextureImport = ak_texture_read_side(&result.transfer.options);
            let texture: AkTexture = ak_stream_import(input,result.transfer.format,result.transfer.kind != 2,
                result.transfer.kind == 0xc0000002,options);
            if len(&texture.levels) == 0 { result.status = -19; return; }
            result.resident = cast<U64>(len(&texture.pixels)*size_of<U32>()+len(&texture.levels)*size_of<AkTextureLevel>());
            result.decoded.texture = move texture;
        } else if result.transfer.kind == 3 {
            let materials: AkMtlData = ak_mtl_parse(input);
            if !materials.valid {
                result.status = -16;
                result.error_at = materials.offset;
                return;
            }
            result.resident = ak_stream_material_size(&materials);
            result.decoded.materials = move materials;
        } else { result.resident = result.transfer.size; }
    }

    fn ak_stream_read_step(io: &mut AkStreamTransfer) -> OsReadStep {
        let physical: Slice<U8> = slice(&io.path,0,len(&io.path));
        if io.probe {
            let size: OsFileSize = os_file_size(physical);
            io.size = size.bytes;
            return OsReadStep(0,size.status);
        }
        let start: USize = io.start+io.done;
        let step: OsReadStep = os_file_read_at(physical,io.offset+cast<U64>(io.done),&mut io.bytes,start,io.count);
        if step.status != 0 { return step; }
        if step.count != io.count { return OsReadStep(step.count,-7); }
        if io.expected != 0 { io.hash = ak_asset_hash(slice(&io.bytes,start,step.count),io.hash); }
        io.done = io.done+step.count;
        if cast<U64>(io.done) == io.size && io.expected != 0 && io.expected != io.hash {
            return OsReadStep(step.count,-9);
        }
        return step;
    }

    fn ak_stream_read(transfer: AkStreamTransfer) -> AkStreamResult {
        let mut result: AkStreamResult = zero<AkStreamResult>();
        result.transfer = move transfer;
        let step: OsReadStep = ak_stream_read_step(&mut result.transfer);
        result.status = step.status;
        result.read = step.count;
        if step.status == 0 && !result.transfer.probe {
            if result.transfer.header {
                if result.transfer.done == len(&result.transfer.bytes) {
                    result.resident = ak_stream_texture_size(slice(&result.transfer.bytes,0,result.transfer.done),result.transfer.format);
                    if result.resident == 0 { result.status = -19; }
                }
            } else if cast<U64>(result.transfer.done) == result.transfer.size { ak_stream_decode(&mut result); }
        }
        return move result;
    }

    fn ak_stream_worker(input: AkStreamTransfer, output: Sender<AkStreamResult>) -> Bool guarantees(ThreadSafe) {
        let result: AkStreamResult = ak_stream_read(move input);
        return send(&output,move result);
    }

    fn ak_stream_launch(workers: &Executor, transfer: AkStreamTransfer) -> AkStreamFlight {
        let output: Sender<AkStreamResult> = channel<AkStreamResult>(1);
        let reader: Receiver<AkStreamResult> = channel_receiver(&output);
        let task: Task<Bool> = spawn(workers,ak_stream_worker,move transfer,move output);
        return AkStreamFlight(move reader,move task);
    }
}
