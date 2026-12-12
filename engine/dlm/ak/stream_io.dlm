module ak.stream_io
import ak.asset_source
import ak.obj
import ak.material
import ak.image_png
import ak.mesh_opt

native {
    record AkDecodedAsset repr(C) {
        model: AkObjModel; materials: AkMtlData; texture: AkTexture; sections: Buffer<USize>;
    }
    record AkStreamTransfer repr(C) {
        path: Buffer<U8>; offset: U64; size: U64; expected: U64; hash: U64;
        bytes: Buffer<U8>; start: USize; done: USize; count: USize;
        kind: U32; format: U32; probe: Bool;
    }
    record AkStreamResult repr(C) {
        transfer: AkStreamTransfer; decoded: AkDecodedAsset; resident: U64;
        read: USize; error_at: USize; status: I32;
    }
    record AkStreamFlight repr(C) { result: Receiver<AkStreamResult>; task: Task<Bool>; }

    fn ak_stream_format(path: Slice<U8>) -> U32 {
        if ak_asset_has_extension(path,utf8_bytes(".png")) { return 1; }
        if ak_asset_has_extension(path,utf8_bytes(".bmp")) { return 2; }
        if ak_asset_has_extension(path,utf8_bytes(".tga")) { return 3; }
        return 0;
    }

    fn ak_stream_texture(input: Slice<U8>, format: U32) -> AkTexture {
        let mut image: AkImage = zero<AkImage>();
        if format == 1 { image = ak_image_png(input); }
        else if format == 2 { image = ak_image_bmp(input); }
        else if format == 3 { image = ak_image_tga(input); }
        if !image.valid { return zero<AkTexture>(); }
        let linear: Array<F32,256> = ak_texture_linear();
        return ak_texture_build(move image,&linear);
    }

    fn ak_stream_mesh_size(model: &AkObjModel) -> U64 {
        let mesh: &AkMesh = &model.mesh;
        let mut size: USize = len(&mesh.vertices)*size_of<AkMeshVertex>() + len(&mesh.indices)*size_of<U32>() +
            len(&mesh.ranges)*(size_of<AkMeshRange>()+size_of<USize>()) + len(&mesh.meshlets)*size_of<AkMeshlet>() +
            (len(&model.libraries)+len(&model.names))*size_of<AkObjName>();
        for i in 0..len(&model.libraries) { size = size+len(&model.libraries[i].text); }
        for i in 0..len(&model.names) { size = size+len(&model.names[i].text); }
        return cast<U64>(size);
    }

    fn ak_stream_material_size(file: &AkMtlData) -> U64 {
        let mut size: USize = len(&file.entries)*size_of<AkMtlEntry>();
        for i in 0..len(&file.entries) {
            size = size+len(&file.entries[i].name)+len(&file.entries[i].texture);
        }
        return cast<U64>(size);
    }

    fn ak_stream_decode(result: &mut AkStreamResult) -> Unit {
        let input: Slice<U8> = slice(&result.transfer.bytes,result.transfer.start,result.transfer.done);
        if result.transfer.kind == 1 {
            let mut model: AkObjModel = ak_obj_parse(input);
            if !model.valid || !ak_mesh_validate(&model.mesh,len(&model.names)+1) {
                result.status = -15;
                result.error_at = model.offset;
                return;
            }
            ak_mesh_weld(&mut model.mesh);
            ak_mesh_partition(&mut model.mesh);
            for i in 0..len(&model.mesh.ranges) {
                push(&mut result.decoded.sections,model.mesh.ranges[i].material);
            }
            result.resident = ak_stream_mesh_size(&model);
            result.decoded.model = move model;
        } else if result.transfer.kind == 2 {
            let texture: AkTexture = ak_stream_texture(input,result.transfer.format);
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
        io.hash = ak_asset_hash(slice(&io.bytes,start,step.count),io.hash);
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
        if step.status == 0 && !result.transfer.probe && cast<U64>(result.transfer.done) == result.transfer.size {
            ak_stream_decode(&mut result);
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
