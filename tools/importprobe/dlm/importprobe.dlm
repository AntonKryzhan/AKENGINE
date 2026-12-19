module ak.importprobe
import ak.editor.interaction

native {
    fn fail_(app: &AkEditor, code: I32) -> I32 {
        os_console(slice(&app.doc.error,0,len(&app.doc.error)),true);
        return code;
    }
    fn add_(app: &mut AkEditor, name: Utf8) -> Bool {
        let src: Buffer<U8> = ak_asset_join(utf8_bytes("incoming"),utf8_bytes(name));
        return ak_browser_import(&mut app.doc,&app.browser,slice(&src,0,len(&src)));
    }
    fn verify_clip(name: Utf8, skin: Bool) -> Bool {
        let mut src: AkAssetSource = ak_asset_source_open(utf8_bytes("project"),utf8_bytes(""));
        let file: OsRead = ak_asset_source_read(&mut src,utf8_bytes(name),1000000);
        let gl: AkGlModel = ak_gl_load(&mut src,utf8_bytes(name),slice(&file.bytes,0,len(&file.bytes)));
        if gl.status != 0 || len(&gl.mesh.rig.clips) != 1 || len(&gl.mesh.vertices) != 3 ||
            abs(gl.mesh.rig.clips[0].duration-1.0) > 0.0001 || (skin && len(&gl.mesh.rig.bones) != 2) { return false; }
        let mut play: AkPlayback = zero<AkPlayback>();
        play.mode = 2; play.rate = 1.0;
        for i in 0..3 {
            let pose: AkPose = ak_pose_sample(&gl.mesh.rig,play,cast<F64>(i)*0.5);
            let mesh: AkMesh = ak_mesh_deform(&gl.mesh,&pose);
            if abs(mesh.vertices[0].position.x-cast<F32>(i)) > 0.001 { return false; }
        }
        return true;
    }
    fn main() -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        app.doc.root = ak_text_copy(utf8_bytes("project"));
        if !ak_edit_new(&mut app.doc,false) { return 1; }
        let bad: Array<Utf8,6> = array<Array<Utf8,6>>("missing.obj","missing-map.mtl","escape.obj","bad.psd","broken.jpg","bad.fbx");
        for i in 0..6 {
            if add_(&mut app,bad[i]) || len(&app.doc.error) == 0 { return 2; }
            let path: Buffer<U8> = ak_asset_join(utf8_bytes("project"),utf8_bytes(bad[i]));
            if !ak_project_unused(slice(&path,0,len(&path))) { return 3; }
        }
        if add_(&mut app,"collision.jpg") { return 4; }
        let keep: OsRead = os_file_read(utf8_bytes("project/collision.jpg"),32);
        if !ak_text_equal(slice(&keep.bytes,0,len(&keep.bytes)),utf8_bytes("preserve")) { return 5; }
        os_console(utf8_bytes("negative imports and preserved destination passed\n"),false);
        let images: Array<Utf8,5> = array<Array<Utf8,5>>("check.png","grey.jpg","rgb.psd","rle.psd","scan.jpeg");
        for i in 0..5 {
            let path: Slice<U8> = utf8_bytes(images[i]);
            let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
            if !add_(&mut app,images[i]) || !ak_browser_bitmap(&mut frame,&app.doc.root,path) ||
                frame.width != 64 || !ak_browser_use(&mut app.doc,path,zero<AkWorldPosition>(),0) { return fail_(&app,cast<I32>(10+i)); }
            let physical: Buffer<U8> = ak_asset_join(utf8_bytes("project"),path);
            let raw: OsRead = os_file_read(slice(&physical,0,len(&physical)),100000);
            let texture: AkTexture = ak_stream_texture(slice(&raw.bytes,0,len(&raw.bytes)),ak_stream_format(path),false);
            if len(&texture.levels) != 3 || texture.levels[0].width != 4 || texture.levels[0].height != 2 { return 17; }
            if i != 1 && ((frame.pixels[32*64+32] >> 16) & U32(255)) < 190 { return 16; }
        }
        os_console(utf8_bytes("PNG JPEG PSD previews and Sprite Use passed\n"),false);
        let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
        app.media.lane = 5; app.media.curve = 1;
        ak_track_press(&mut app,3);
        if len(&app.doc.live.scene.world.entities[slot].keys) != 1 { return fail_(&app,20); }
        ak_track_press(&mut app,1);
        if app.media.lane != 16 { return 21; }
        ak_track_press(&mut app,1);
        if app.media.lane != 5 { return 22; }
        if ak_media_key(&mut app.doc,&mut app.media,AkSequenceKey(5,48000,1,1.25),false) { return 23; }
        if !ak_media_key(&mut app.doc,&mut app.media,AkSequenceKey(5,48000,1,0.0),false) ||
            !ak_edit_history(&mut app.doc,false) || !ak_edit_history(&mut app.doc,true) { return fail_(&app,24); }
        let mut state: AkMediaState = zero<AkMediaState>();
        let mut host: AkScriptHost = zero<AkScriptHost>();
        let mut source: AkAssetSource = ak_asset_source_open(utf8_bytes("project"),utf8_bytes(""));
        if !ak_media_open(&mut state,&mut app.doc.live.scene.world,&mut host,&mut source) { return 25; }
        for i in 0..3 {
            if i != 0 && !ak_media_advance(&mut state,&mut app.doc.live.scene.world,&mut host,zero<AkRasterCamera>(),0.5) { return 26; }
            if abs(app.doc.live.scene.world.entities[slot].sprite.opacity-(1.0-cast<F32>(i)*0.5)) > 0.0001 { return 27; }
        }
        os_console(utf8_bytes("Sprite Opacity keys, undo/redo, runtime samples 1, 0.5, 0 passed\n"),false);
        let models: Array<Utf8,6> = array<Array<Utf8,6>>("house.obj","foreign.obj","mesh.gltf","binary.fbx","move.fbx","skin.fbx");
        for i in 0..6 {
            let path: Slice<U8> = utf8_bytes(models[i]);
            let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
            if !add_(&mut app,models[i]) || !ak_browser_use(&mut app.doc,path,zero<AkWorldPosition>(),0) { return fail_(&app,cast<I32>(30+i)); }
            if !ak_browser_model(&mut frame,&app.doc.root,path,false,&mut app.doc.error) || frame.width != 64 { return fail_(&app,cast<I32>(40+i)); }
            if i >= 4 && !verify_clip(models[i],i == 5) { return cast<I32>(50+i); }
            os_console(path,false); os_console(utf8_bytes(" passed\n"),false);
        }
        if !ak_browser_use(&mut app.doc,utf8_bytes("check.png"),zero<AkWorldPosition>(),149) { return fail_(&app,59); }
        if !ak_browser_use(&mut app.doc,utf8_bytes("scan.jpeg"),zero<AkWorldPosition>(),149) { return fail_(&app,60); }
        os_console(utf8_bytes("3D material map passed\n"),false);
        return 0;
    }
}
