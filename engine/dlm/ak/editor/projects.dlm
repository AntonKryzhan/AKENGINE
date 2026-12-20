module ak.editor.projects
import ak.editor.scripts
import ak.editor.prefab

native {
    fn ak_project_unused(path: Slice<U8>) -> Bool {
        let size: OsFileSize = os_file_size(path);
        return size.status == 2 || size.status == 3;
    }

    fn ak_project_folder(project: &AkProject, name: Slice<U8>) -> Bool {
        let path: Buffer<U8> = ak_project_file(project,name);
        return os_make_directories(slice(&path,0,len(&path))) == 0;
    }

    fn ak_project_scene_new(project: &AkProject, path: Slice<U8>, canvas: Bool) -> Bool {
        if !ak_project_safe(path) || !ak_asset_has_extension(path,utf8_bytes(".akscene")) { return false; }
        let file: Buffer<U8> = ak_project_file(project,path);
        let full: Slice<U8> = slice(&file,0,len(&file));
        let folder: USize = ak_settings_parent(full);
        if !ak_project_unused(full) || (folder != 0 && os_make_directories(slice(&full,0,folder)) != 0) { return false; }
        let mut doc: AkDocument = zero<AkDocument>();
        doc.root = ak_project_assets(project);
        if !ak_edit_new(&mut doc,canvas) { return false; }
        let start: USize = ak_settings_parent(path);
        doc.live.scene.name = ak_text_copy(slice(&path,start,len(path)-start-8));
        return ak_edit_save(&mut doc,full);
    }

    fn ak_project_create(location: Slice<U8>, canvas: Bool) -> Bool {
        if !ak_edit_string(location) { return false; }
        let mut project: AkProject = zero<AkProject>();
        project.root = ak_project_root(location);
        project.assets = ak_text_copy(utf8_bytes("Assets"));
        let directory: Buffer<U8> = ak_edit_copy(&project.root);
        let root: Slice<U8> = slice(&directory,0,len(&directory));
        let start: USize = ak_settings_parent(root);
        if start == len(root) || ak_text_equal(root,utf8_bytes(".")) { return false; }
        let title: Slice<U8> = slice(&root,start,len(root)-start);
        if !ak_project_safe(title) { return false; }
        let manifest: Buffer<U8> = ak_project_file(&project,utf8_bytes("project.akproject"));
        let config: Buffer<U8> = ak_project_file(&project,utf8_bytes("project.aksettings"));
        let main: Buffer<U8> = ak_project_file(&project,utf8_bytes("Scenes/Main.akscene"));
        if !ak_project_unused(slice(&manifest,0,len(&manifest))) || !ak_project_unused(slice(&config,0,len(&config))) ||
            !ak_project_unused(slice(&main,0,len(&main))) { return false; }
        let mut settings: AkProjectSettings = ak_settings_default();
        settings.name = ak_text_copy(title);
        if !ak_project_folder(&project,utf8_bytes("Assets/Prefabs")) || !ak_project_folder(&project,utf8_bytes("Build")) ||
            !ak_project_folder(&project,utf8_bytes("game")) || !ak_project_scene_new(&project,utf8_bytes("Scenes/Main.akscene"),canvas) ||
            ak_settings_save(&settings,slice(&config,0,len(&config))) != 0 { return false; }
        return ak_project_register(&mut project,utf8_bytes("Scenes/Main.akscene")) && ak_project_write(&mut project);
    }

    fn ak_project_document(doc: &mut AkDocument, project: &AkProject, level: USize) -> Bool {
        if !project.valid || level >= len(&project.levels) { return false; }
        doc.root = ak_project_assets(project);
        doc.settings = ak_project_file(project,utf8_bytes("project.aksettings"));
        doc.path = ak_project_level(project,level);
        return ak_edit_reload(doc);
    }

    // A file chosen in Explorer or Ctrl+O is not relative to the current
    // project's Assets folder. Only adopt a manifest that owns this scene.
    fn ak_project_for_scene(path: Slice<U8>, row: &mut USize) -> AkProject {
        if !ak_asset_has_extension(path,utf8_bytes(".akscene")) { return zero<AkProject>(); }
        let clean: Buffer<U8> = ak_asset_root(path);
        let full: Slice<U8> = slice(&clean,0,len(&clean));
        let mut start: USize = ak_settings_parent(full);
        while start < len(full) {
            let dir: Slice<U8> = slice(&full,0,start);
            let file: Buffer<U8> = ak_asset_join(dir,utf8_bytes("project.akproject"));
            if !ak_project_unused(slice(&file,0,len(&file))) {
                let project: AkProject = ak_project_load(dir);
                if !project.valid { break; }
                let index: USize = ak_project_index(&project,slice(&full,start,len(full)-start));
                if index >= len(&project.levels) { break; }
                *row = index;
                return move project;
            }
            if start <= 1 { break; }
            let parent: USize = ak_settings_parent(slice(&full,0,start-1));
            if parent >= start || (parent == 2 && full[1] == 58) { break; }
            start = parent;
        }
        return zero<AkProject>();
    }

    fn ak_project_current(project: &AkProject, doc: &AkDocument) -> USize {
        for i in 0..len(&project.levels) {
            let path: Buffer<U8> = ak_project_level(project,i);
            if ak_edit_equal(&doc.path,slice(&path,0,len(&path))) { return i; }
        }
        return len(&project.levels);
    }

    fn ak_project_configure(project: &mut AkProject, key: Slice<U8>, value: Slice<U8>) -> Bool {
        let file: Buffer<U8> = ak_project_file(&*project,utf8_bytes("project.aksettings"));
        let dst: Slice<U8> = slice(&file,0,len(&file));
        let mut settings: AkSettingsLoad = ak_settings_load(dst,false);
        if settings.status != 0 || !ak_edit_string(value) { return false; }
        if ak_text_equal(key,utf8_bytes("name")) { settings.value.name = ak_text_copy(value); }
        else if ak_text_equal(key,utf8_bytes("hz")) {
            let hz: F64 = parse_decimal_f64(value);
            if !is_finite(hz) || hz < 1.0 || hz > 1000.0 { return false; }
            settings.value.clock.fixed_delta = 1.0/hz;
        } else if ak_text_equal(key,utf8_bytes("profile")) {
            settings.value.profile = ak_settings_profile(value);
            if settings.value.profile == 1 && !ak_settings_folded(value,utf8_bytes("development")) { return false; }
        } else { return false; }
        if ak_settings_save(&settings.value,dst) != 0 { return false; }
        project.profile = settings.value.profile;
        project.hz = 1.0/settings.value.clock.fixed_delta;
        project.name = move settings.value.name;
        return true;
    }

    fn ak_project_change(project: &mut AkProject, doc: &mut AkDocument, key: Slice<U8>, path: Slice<U8>) -> Bool {
        let mut next: AkProject = ak_project_load(slice(&project.root,0,len(&project.root)));
        if !next.valid || next.digest != project.digest { return ak_edit_fail(doc,"Project changed on disk. Reopen it",path,0); }
        let index: USize = ak_project_index(&next,path);
        let count: USize = len(&next.levels);
        if ak_text_equal(key,utf8_bytes("start")) {
            if index >= count { return ak_edit_fail(doc,"Unknown startup scene",path,0); }
            let file: Buffer<U8> = ak_project_level(&next,index);
            let scene: AkSceneLoad = ak_scene_load(slice(&file,0,len(&file)));
            if scene.status != 0 { return ak_edit_fail(doc,"Invalid startup scene",path,scene.status); }
            next.start = index;
        } else if ak_text_equal(key,utf8_bytes("remove")) {
            if index >= count || index == next.start || index == ak_project_current(&next,&*doc) {
                return ak_edit_fail(doc,"Cannot remove current, startup or unknown scene",path,0);
            }
            for i in index+1..count { next.levels[i-1].path = ak_edit_copy(&next.levels[i].path); }
            resize(&mut next.levels,count-1);
            if index < next.start { next.start = next.start-1; }
        } else if ak_text_equal(key,utf8_bytes("add")) || ak_text_equal(key,utf8_bytes("new2d")) || ak_text_equal(key,utf8_bytes("new3d")) {
            if !ak_project_register(&mut next,path) { return ak_edit_fail(doc,"Invalid or duplicate scene",path,0); }
            if ak_text_equal(key,utf8_bytes("add")) {
                let file: Buffer<U8> = ak_project_file(&next,path);
                let scene: AkSceneLoad = ak_scene_load(slice(&file,0,len(&file)));
                if scene.status != 0 { return ak_edit_fail(doc,"Cannot register scene",path,scene.status); }
            } else if !ak_project_scene_new(&next,path,ak_text_equal(key,utf8_bytes("new2d"))) {
                return ak_edit_fail(doc,"Cannot create scene without overwriting",path,0);
            }
        } else {
            if !ak_project_configure(project,key,path) { return ak_edit_fail(doc,"Invalid project setting",key,0); }
            return true;
        }
        if !ak_project_write(&mut next) { return ak_edit_fail(doc,"Cannot update project file",path,0); }
        *project = move next;
        return true;
    }

    fn ak_project_prepare(doc: &mut AkDocument, project: &AkProject, arg: Slice<U8>, build: &mut AkDocument) -> Bool {
        if ak_edit_dirty(&*doc) { return ak_edit_fail(doc,"Save the scene before building the project",arg,0); }
        let current: AkProject = ak_project_load(slice(&project.root,0,len(&project.root)));
        if !current.valid || current.digest != project.digest { return ak_edit_fail(doc,"Project changed on disk. Reopen it",arg,0); }
        if ak_project_current(project,&*doc) >= len(&project.levels) {
            return ak_edit_fail(doc,"Register or open a project scene before building",arg,0);
        }
        if !ak_project_document(build,project,project.start) { doc.error = ak_edit_copy(&build.error); return false; }
        let mut total: USize = 0;
        for i in 0..len(&project.levels) {
            if i == project.start { continue; }
            let file: Buffer<U8> = ak_project_level(project,i);
            let data_: OsRead = os_file_read(slice(&file,0,len(&file)),536870912-total);
            if data_.status != 0 { return ak_edit_fail(doc,"Cannot package level",slice(&file,0,len(&file)),data_.status); }
            total = total+len(&data_.bytes);
            push(&mut build.levels,AkPackedLevel(ak_edit_copy(&project.levels[i].path),move data_.bytes));
        }
        return true;
    }

    fn ak_project_build(doc: &mut AkDocument, project: &AkProject, scripts: Slice<U8>, arg: Slice<U8>) -> Bool {
        let mut build: AkDocument = zero<AkDocument>();
        if !ak_project_prepare(doc,project,arg,&mut build) { return false; }
        let mut dst: Buffer<U8> = ak_text_copy(arg);
        if len(arg) == 0 { dst = ak_project_file(project,utf8_bytes("Build/game.akpak")); }
        let path: Slice<U8> = slice(&dst,0,len(&dst));
        if !ak_asset_has_extension(path,utf8_bytes(".akpak")) { return ak_edit_fail(doc,"Expected an .akpak output path",path,0); }
        let parent: USize = ak_settings_parent(path);
        if parent > 0 && os_make_directories(slice(&path,0,parent)) != 0 { return ak_edit_fail(doc,"Cannot create build directory",path,0); }
        if !ak_component_export(&mut build,scripts,path) { doc.error = move build.error; return false; }
        return true;
    }
}
