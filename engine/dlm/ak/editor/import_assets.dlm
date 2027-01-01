module ak.editor.import_assets
import ak.editor.projects
import ak.assets

native {
    record AkIncomingFile repr(C) { name: Buffer<U8>; bytes: Buffer<U8>; existing: Bool; }
    record AkIncoming repr(C) { source: Buffer<U8>; destination: Buffer<U8>; files: Buffer<AkIncomingFile>; used: USize; }

    fn ak_incoming_file(doc: &mut AkDocument, batch: &mut AkIncoming, path: Slice<U8>, missing: Utf8) -> Bool {
        if !ak_project_safe(path) { return ak_edit_fail(doc,"Unsafe dependency outside import folder",path,0); }
        for i in 0..len(&batch.files) {
            if ak_text_equal(slice(&batch.files[i].name,0,len(&batch.files[i].name)),path) { return true; }
        }
        if len(&batch.files) >= 1024 { return ak_edit_fail(doc,"Import dependency limit",path,0); }
        let src: Buffer<U8> = ak_asset_join(slice(&batch.source,0,len(&batch.source)),path);
        let dst: Buffer<U8> = ak_asset_join(slice(&batch.destination,0,len(&batch.destination)),path);
        let target: Slice<U8> = slice(&dst,0,len(&dst));
        let existing: Bool = !ak_project_unused(target);
        let mut input: OsRead = os_file_read(slice(&src,0,len(&src)),268435456-batch.used);
        if input.status != 0 && existing && len(&batch.files) > 0 { input = os_file_read(target,268435456-batch.used); }
        if input.status != 0 { return ak_edit_fail(doc,missing,path,input.status); }
        if existing {
            let prior: OsRead = os_file_read(target,len(&input.bytes)+1);
            if prior.status != 0 || !ak_text_equal(slice(&prior.bytes,0,len(&prior.bytes)),slice(&input.bytes,0,len(&input.bytes))) {
                return ak_edit_fail(doc,"Name conflict, choose another Assets folder",path,0);
            }
        }
        if ak_composite_path(path) {
            let check: AkImage = ak_image_composite(slice(&input.bytes,0,len(&input.bytes)));
            if !check.valid {
                if ak_asset_has_extension(path,utf8_bytes(".psd")) {
                    return ak_edit_fail(doc,"PSD needs an 8-bit RGB composite. Flatten and export PNG",path,0);
                }
                return ak_edit_fail(doc,"Invalid or unsupported JPEG. Export RGB PNG",path,0);
            }
        }
        batch.used = batch.used+len(&input.bytes);
        push(&mut batch.files,AkIncomingFile(ak_text_copy(path),move input.bytes,existing));
        return true;
    }

    // Resolve paths only under the chosen model directory. Restore broken absolute
    // authoring links from siblings. Rewrite only references in the imported copy.
    fn ak_incoming_link(doc: &mut AkDocument, batch: &mut AkIncoming, owner: Slice<U8>, name: Slice<U8>,
        material: Bool, raw: Slice<U8>, start: &mut USize, end: USize, out: &mut Buffer<U8>) -> Bool {
        let logical: Buffer<U8> = ak_model_reference(owner,name);
        let path: Slice<U8> = slice(&logical,0,len(&logical));
        if len(path) == 0 || (len(name)>=6 && ak_text_equal(slice(&name,0,6),utf8_bytes("asset:"))) {
            return ak_edit_fail(doc,"Dependency escapes the import folder",name,0);
        }
        let mut message: Utf8 = "Missing MTL image beside the material";
        if material {
            message = "Missing mtllib file beside the OBJ";
            if !ak_asset_has_extension(path,utf8_bytes(".mtl")) { return ak_edit_fail(doc,"Expected .mtl",name,0); }
        } else if !ak_composite_path(path) && !ak_asset_has_extension(path,utf8_bytes(".png")) &&
            !ak_asset_has_extension(path,utf8_bytes(".bmp")) && !ak_asset_has_extension(path,utf8_bytes(".tga")) {
            return ak_edit_fail(doc,"Unsupported MTL image",path,0);
        }
        if !ak_incoming_file(doc,batch,path,message) { return false; }
        let mut cut: USize = 0;
        if name[0] == 47 || name[0] == 92 || (len(name)>1 && name[1] == 58) {
            for j in 0..len(name) { if name[j] == 47 || name[j] == 92 { cut = j+1; } }
        }
        let mut rewrite: Bool = cut != 0;
        for i in 0..len(name) { if name[i] == 92 { rewrite = true; } }
        if !rewrite { return true; }
        let mut pos: USize = *start;
        while pos+len(name) <= end {
            if ak_text_equal(slice(&raw,pos,len(name)),name) {
                ak_text_append(out,slice(&raw,*start,pos-*start));
                for j in cut..len(name) {
                    let mut b: U8 = name[j];
                    if b == 92 { b = 47; }
                    push(out,b);
                }
                *start = pos+len(name);
                return true;
            }
            pos = pos+1;
        }
        return ak_edit_fail(doc,"Cannot normalize continued path",name,0);
    }

    fn ak_incoming_wavefront(doc: &mut AkDocument, batch: &mut AkIncoming, index: USize, obj: Bool) -> Bool {
        let owner_: Buffer<U8> = ak_edit_copy(&batch.files[index].name);
        let owner: Slice<U8> = slice(&owner_,0,len(&owner_));
        let original: Buffer<U8> = ak_gl_take_bytes(&mut batch.files[index].bytes);
        let raw: Slice<U8> = slice(&original,0,len(&original));
        let mut copy_: Buffer<U8> = buffer<U8>(0);
        let mut at: USize = 0;
        let mut row: Buffer<U8> = buffer<U8>(0);
        while at < len(raw) {
            let mut start: USize = at;
            at = ak_import_line(raw,&mut row,at);
            let text: Slice<U8> = slice(&row,0,len(&row));
            let mut cursor: AkImportCursor = AkImportCursor(0,true);
            let word: AkImportSpan = ak_import_word(text,&mut cursor);
            let kind: Slice<U8> = slice(&text,word.at,word.count);
            if obj && ak_text_equal(kind,utf8_bytes("mtllib")) {
                let mut model: AkObjModel = zero<AkObjModel>();
                if !ak_obj_libraries(&mut model,text,&mut cursor) { return ak_edit_fail(doc,"Invalid mtllib",owner,0); }
                for j in 0..len(&model.libraries) {
                    let name: &Buffer<U8> = &model.libraries[j].text;
                    if !ak_incoming_link(doc,batch,owner,slice(name,0,len(name)),true,raw,&mut start,at,&mut copy_) { return false; }
                }
            } else if !obj && ak_mtl_map_kind(kind) != 0 {
                let mut map: AkMtlEntry = zero<AkMtlEntry>();
                let slot: U32 = ak_mtl_map_kind(kind);
                if !ak_mtl_map(&mut map,text,&mut cursor,slot) { return ak_edit_fail(doc,"Invalid MTL image reference",owner,0); }
                if slot == 2 {
                    if !ak_incoming_link(doc,batch,owner,slice(&map.normal,0,len(&map.normal)),false,raw,&mut start,at,&mut copy_) { return false; }
                } else if slot == 3 {
                    if !ak_incoming_link(doc,batch,owner,slice(&map.orm,0,len(&map.orm)),false,raw,&mut start,at,&mut copy_) { return false; }
                } else if !ak_incoming_link(doc,batch,owner,slice(&map.texture,0,len(&map.texture)),false,raw,&mut start,at,&mut copy_) { return false; }
            }
            ak_text_append(&mut copy_,slice(&raw,start,at-start));
        }
        if obj {
            let test: AkObjModel = ak_obj_parse(slice(&copy_,0,len(&copy_)));
            if !test.valid { return ak_edit_fail(doc,"Invalid OBJ at byte",owner,cast<I32>(test.offset)); }
        } else {
            let mtl: AkMtlData = ak_mtl_parse(slice(&copy_,0,len(&copy_)));
            if !mtl.valid { return ak_edit_fail(doc,"Invalid MTL at byte",owner,cast<I32>(mtl.offset)); }
        }
        batch.files[index].bytes = move copy_;
        return true;
    }
    fn ak_gl_take_bytes(bytes: &mut Buffer<U8>) -> Buffer<U8> { return move *bytes; }

    fn ak_import_stage(doc: &mut AkDocument, batch: &mut AkIncoming, name: Slice<U8>) -> Bool {
        if !ak_incoming_file(doc,batch,name,"Cannot read import source") { return false; }
        if ak_gl_path(name) {
            let mut src: AkAssetSource = ak_asset_source_open(slice(&batch.source,0,len(&batch.source)),utf8_bytes(""));
            let gl: AkGlModel = ak_gl_load(&mut src,name,slice(&batch.files[0].bytes,0,len(&batch.files[0].bytes)));
            if gl.status == -48 { return ak_edit_fail(doc,"Invalid TGE1 headers, materials or geometry",name,cast<I32>(gl.offset)); }
            if gl.status == -45 { return ak_edit_fail(doc,"FBX decode or supported limits",name,cast<I32>(gl.offset)); }
            if gl.status == -46 && len(&gl.dependencies) != 0 {
                let dep: &Buffer<U8> = &gl.dependencies[len(&gl.dependencies)-1].bytes;
                return ak_edit_fail(doc,"Missing or invalid FBX texture",slice(dep,0,len(dep)),0);
            }
            if gl.status != 0 { return ak_edit_fail(doc,"Check model geometry, buffers and images",name,gl.status); }
            for j in 0..len(&gl.dependencies) {
                let ref_: &Buffer<U8> = &gl.dependencies[j].bytes;
                if !ak_incoming_file(doc,batch,slice(ref_,0,len(ref_)),"Missing model resource") { return false; }
            }
        } else {
            let mut i: USize = 0;
            while i < len(&batch.files) {
                let obj: Bool = ak_asset_has_extension(slice(&batch.files[i].name,0,len(&batch.files[i].name)),utf8_bytes(".obj"));
                let mtl: Bool = ak_asset_has_extension(slice(&batch.files[i].name,0,len(&batch.files[i].name)),utf8_bytes(".mtl"));
                if (obj || mtl) && !ak_incoming_wavefront(doc,batch,i,obj) { return false; }
                i = i+1;
            }
        }
        // Commit children before the root. A missing dependency cannot leave an indexed model.
        for i in 0..len(&batch.files) {
            let incoming: &AkIncomingFile = &batch.files[len(&batch.files)-1-i];
            if incoming.existing { continue; }
            let path: Slice<U8> = slice(&incoming.name,0,len(&incoming.name));
            let dst: Buffer<U8> = ak_asset_join(slice(&batch.destination,0,len(&batch.destination)),path);
            let file: Slice<U8> = slice(&dst,0,len(&dst));
            let parent: USize = ak_settings_parent(file);
            if parent > 0 && os_make_directories(slice(&file,0,parent)) != 0 { return ak_edit_fail(doc,"Cannot create folder",path,0); }
            if !ak_project_unused(file) { return ak_edit_fail(doc,"Destination already exists",path,0); }
            let status: I32 = ak_import_create(file,slice(&incoming.bytes,0,len(&incoming.bytes)));
            if status != 0 { return ak_edit_fail(doc,"Cannot create new asset",path,status); }
        }
        return true;
    }

    trust "ak.assets.v1";
    extern "C" fn ak_create_asset_v1(name: Ptr<U8>, n: USize, data_: Ptr<U8>, size: USize) -> I32 from "ak.assets.v1" guarantees(NoUnwind);
    fn ak_import_create(file: Slice<U8>, bytes: Slice<U8>) -> I32 {
        unsafe { return ak_create_asset_v1(data(file),len(file),data(bytes),len(bytes)); }
    }
}
