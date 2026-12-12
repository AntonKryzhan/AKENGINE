module ak.project
import ak.scene
import ak.settings
import ak.asset_source

native {
    record AkLevel repr(C) { path: Buffer<U8>; }
    record AkProject repr(C) {
        root: Buffer<U8>; assets: Buffer<U8>; name: Buffer<U8>;
        levels: Buffer<AkLevel>; start: USize; digest: U64; valid: Bool;
        profile: U32; hz: F64;
    }

    fn ak_project_safe(path: Slice<U8>) -> Bool {
        if len(path) > 1024 || !ak_asset_logical_path(path) { return false; }
        let mut i: USize = 0;
        while i < len(path) {
            let code: Utf8Step = utf8_next(path,i);
            if !code.valid || code.codepoint < 32 || code.codepoint == 127 || path[i] == 92 || path[i] == 58 ||
                path[i] == 34 || path[i] == 42 || path[i] == 63 || path[i] == 60 || path[i] == 62 || path[i] == 124 { return false; }
            if (path[i] == 32 || path[i] == 46) && (i+1 == len(path) || path[i+1] == 47) { return false; }
            i = code.next;
        }
        return true;
    }

    fn ak_project_root(path: Slice<U8>) -> Buffer<U8> {
        if ak_asset_has_extension(path,utf8_bytes("project.akproject")) {
            let at: USize = ak_settings_parent(path);
            if ak_text_equal(slice(&path,at,len(path)-at),utf8_bytes("project.akproject")) { return ak_asset_root(slice(&path,0,at)); }
        }
        return ak_asset_root(path);
    }

    fn ak_project_file(project: &AkProject, path: Slice<U8>) -> Buffer<U8> {
        return ak_asset_join(slice(&project.root,0,len(&project.root)),path);
    }

    fn ak_project_assets(project: &AkProject) -> Buffer<U8> {
        return ak_project_file(project,slice(&project.assets,0,len(&project.assets)));
    }

    fn ak_project_level(project: &AkProject, index: USize) -> Buffer<U8> {
        if index >= len(&project.levels) { return buffer<U8>(0); }
        return ak_project_file(project,slice(&project.levels[index].path,0,len(&project.levels[index].path)));
    }

    fn ak_project_index(project: &AkProject, path: Slice<U8>) -> USize {
        let guid: AkAssetGuid = ak_asset_guid(path);
        for i in 0..len(&project.levels) {
            let p: &Buffer<U8> = &project.levels[i].path;
            if ak_asset_same_guid(ak_asset_guid(slice(p,0,len(p))),guid) { return i; }
        }
        return len(&project.levels);
    }

    fn ak_project_register(project: &mut AkProject, path: Slice<U8>) -> Bool {
        if len(&project.levels) >= 1024 || !ak_project_safe(path) || len(path) <= ak_settings_parent(path)+8 ||
            !ak_asset_has_extension(path,utf8_bytes(".akscene")) || ak_settings_folded(path,utf8_bytes("game.akscene")) || ak_project_index(&*project,path) < len(&project.levels) { return false; }
        push(&mut project.levels,AkLevel(ak_text_copy(path)));
        return true;
    }

    fn ak_project_load(location: Slice<U8>) -> AkProject {
        let mut project: AkProject = zero<AkProject>();
        project.root = ak_project_root(location);
        let file: Buffer<U8> = ak_project_file(&project,utf8_bytes("project.akproject"));
        let bytes: OsRead = os_file_read(slice(&file,0,len(&file)),2097152);
        if bytes.status != 0 { return move project; }
        let input: Slice<U8> = slice(&bytes.bytes,0,len(&bytes.bytes));
        let mut cursor: AkSceneCursor = AkSceneCursor(0,true);
        let header: AkSceneSpan = ak_scene_word(input,&mut cursor);
        if !ak_scene_equals(input,header,utf8_bytes("AKPROJECT")) || ak_scene_u32(input,&mut cursor) != 1 { return move project; }
        let mut start: Buffer<U8> = buffer<U8>(0);
        while cursor.valid {
            ak_scene_skip_space(input,&mut cursor);
            if cursor.next == len(input) { break; }
            let key: AkSceneSpan = ak_scene_word(input,&mut cursor);
            let value: AkSceneSpan = ak_scene_text(input,&mut cursor,true);
            if !cursor.valid { return move project; }
            let path: Buffer<U8> = ak_scene_decode_text(input,value);
            let name: Slice<U8> = slice(&path,0,len(&path));
            if !ak_project_safe(name) { return move project; }
            if ak_scene_equals(input,key,utf8_bytes("assets")) && len(&project.assets) == 0 { project.assets = ak_text_copy(name); }
            else if ak_scene_equals(input,key,utf8_bytes("start")) && len(&start) == 0 { start = ak_text_copy(name); }
            else if ak_scene_equals(input,key,utf8_bytes("scene")) {
                if !ak_project_register(&mut project,name) { return move project; }
            } else { return move project; }
        }
        project.start = ak_project_index(&project,slice(&start,0,len(&start)));
        if !cursor.valid || project.start >= len(&project.levels) || len(&project.assets) == 0 { return move project; }
        let config: Buffer<U8> = ak_project_file(&project,utf8_bytes("project.aksettings"));
        let settings: AkSettingsLoad = ak_settings_load(slice(&config,0,len(&config)),false);
        if settings.status != 0 { return move project; }
        project.profile = settings.value.profile;
        project.hz = 1.0/settings.value.clock.fixed_delta;
        project.name = move settings.value.name;
        project.digest = ak_asset_hash(input,U64(14695981039346656037));
        project.valid = true;
        return move project;
    }

    fn ak_project_write(project: &mut AkProject) -> Bool {
        if project.start >= len(&project.levels) { return false; }
        let file: Buffer<U8> = ak_project_file(&*project,utf8_bytes("project.akproject"));
        let dst: Slice<U8> = slice(&file,0,len(&file));
        let old: OsRead = os_file_read(dst,2097152);
        if project.valid {
            if old.status != 0 || ak_asset_hash(slice(&old.bytes,0,len(&old.bytes)),U64(14695981039346656037)) != project.digest { return false; }
        } else if old.status != 2 && old.status != 3 { return false; }
        let mut out: Buffer<U8> = ak_text_copy(utf8_bytes("AKPROJECT 1\nassets "));
        ak_text_quoted(&mut out,slice(&project.assets,0,len(&project.assets)));
        ak_text_append(&mut out,utf8_bytes("\nstart "));
        ak_text_quoted(&mut out,slice(&project.levels[project.start].path,0,len(&project.levels[project.start].path)));
        for i in 0..len(&project.levels) {
            ak_text_append(&mut out,utf8_bytes("\nscene "));
            ak_text_quoted(&mut out,slice(&project.levels[i].path,0,len(&project.levels[i].path)));
        }
        push(&mut out,U8(10));
        if os_file_write_atomic(dst,slice(&out,0,len(&out))) != 0 { return false; }
        project.digest = ak_asset_hash(slice(&out,0,len(&out)),U64(14695981039346656037));
        project.valid = true;
        return true;
    }
}
