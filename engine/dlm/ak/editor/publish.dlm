module ak.editor.publish
import ak.editor.projects
import ak.editor.publish_fs
import ak.editor.pe

native {
    record AkPublishOptions repr(C) {
        runtime: Buffer<U8>; dll_dir: Buffer<U8>; windows_scripts: Buffer<U8>; windows: Bool;
        libraries: Buffer<AkLevel>;
    }

    fn ak_publish_runtime(options: &AkPublishOptions) -> Buffer<U8> {
        if len(&options.runtime) != 0 { return ak_edit_copy(&options.runtime); }
        let exe: Buffer<U8> = ak_install_image();
        let parent: USize = ak_settings_parent(slice(&exe,0,len(&exe)));
        if parent == 0 { return buffer<U8>(0); }
        if options.windows { return ak_asset_join(slice(&exe,0,parent),utf8_bytes("ak_player.exe")); }
        return ak_asset_join(slice(&exe,0,parent),utf8_bytes("ak_player"));
    }

    fn ak_publish_find(directory: Slice<U8>, name: Slice<U8>, result: &mut Buffer<U8>) -> I32 {
        let mut dir: OsDirectory = os_open_directory(directory);
        if dir.status != 0 { return -1; }
        let guid: AkAssetGuid = ak_asset_guid(name);
        let mut part: Buffer<U8> = buffer<U8>(4096);
        while true {
            let item: OsDirectoryEntry = os_directory_next(&mut dir,&mut part);
            if item.status != 0 { return -1; }
            if item.kind == 0 { break; }
            if item.kind != 1 || item.count != len(name) { continue; }
            let entry: Slice<U8> = slice(&part,0,item.count);
            if !ak_asset_same_guid(guid,ak_asset_guid(entry)) { continue; }
            if len(&*result) != 0 { return -1; }
            *result = ak_asset_join(directory,entry);
        }
        if len(&*result) == 0 { return 0; }
        return 1;
    }

    fn ak_publish_search(name: Slice<U8>, exe: Slice<U8>, scripts: Slice<U8>, options: &AkPublishOptions,
        result: &mut Buffer<U8>) -> Bool {
        let mut code: I32 = 0;
        if len(&options.dll_dir) != 0 { code = ak_publish_find(slice(&options.dll_dir,0,len(&options.dll_dir)),name,result); }
        if code == 0 {
            let parent: USize = ak_settings_parent(exe);
            if parent == 0 { code = ak_publish_find(utf8_bytes("."),name,result); }
            else { code = ak_publish_find(slice(&exe,0,parent),name,result); }
        }
        if code == 0 && len(scripts) != 0 {
            let parent_: USize = ak_settings_parent(scripts);
            if parent_ == 0 { code = ak_publish_find(utf8_bytes("."),name,result); }
            else { code = ak_publish_find(slice(&scripts,0,parent_),name,result); }
        }
        return code == 1;
    }

    fn ak_publish_bytes(doc: &mut AkDocument, d: &mut AkDistribution, root: Slice<U8>, name: Slice<U8>, bytes: Slice<U8>) -> Bool {
        if !ak_dist_leaf(name) || ak_dist_index(&*d,name) < len(&d.files) || len(bytes) == 0 {
            return ak_edit_fail(doc,"Invalid or duplicate output file",name,0);
        }
        let path: Buffer<U8> = ak_asset_join(root,name);
        let target: Slice<U8> = slice(&path,0,len(&path));
        let code: I32 = os_file_write_atomic(target,bytes);
        if code != 0 { return ak_edit_fail(doc,"Cannot write game file",target,code); }
        push(&mut d.files,AkInstalledFile(ak_text_copy(name),cast<U64>(len(bytes)),ak_archive_hash(bytes)));
        if len(&d.files) == 1 && !ak_publish_executable(target) { return ak_edit_fail(doc,"Cannot set execute permission",target,0); }
        return true;
    }

    fn ak_publish_native(doc: &mut AkDocument, d: &mut AkDistribution, queue: &mut AkPeImports, root: Slice<U8>,
        name: Slice<U8>, source: Slice<U8>, script: Bool) -> Bool {
        let file: OsRead = os_file_read(source,268435456);
        if file.status != 0 { return ak_edit_fail(doc,"Cannot read native dependency",source,file.status); }
        let dll: Bool = len(&d.files) != 0;
        if !ak_publish_binary(&file.bytes,d.windows,dll,script,queue) {
            if !dll { return ak_edit_fail(doc,"Expected matching x64 ak_player",source,0); }
            return ak_edit_fail(doc,"Invalid x64 game library or import table",source,0);
        }
        return ak_publish_bytes(doc,d,root,name,slice(&file.bytes,0,len(&file.bytes)));
    }

    fn ak_publish_package(doc: &mut AkDocument, d: &mut AkDistribution, root: Slice<U8>) -> Bool {
        let name: Slice<U8> = utf8_bytes("game.akpak");
        if ak_dist_index(&*d,name) != len(&d.files) { return ak_edit_fail(doc,"Reserved game filename",name,0); }
        let path: Buffer<U8> = ak_asset_join(root,name);
        let target: Slice<U8> = slice(&path,0,len(&path));
        if !ak_edit_export_game(doc,target) { return false; }
        let size: OsFileSize = os_file_size(target);
        push(&mut d.files,AkInstalledFile(ak_text_copy(name),size.bytes,0));
        if size.status != 0 { return ak_edit_fail(doc,"Cannot stat package",target,size.status); }
        let mut block: Buffer<U8> = buffer<U8>(262144);
        let sum: AkAssetDigest = ak_asset_digest(target,size.bytes,&mut block);
        if sum.status != 0 { return ak_edit_fail(doc,"Cannot verify package",target,sum.status); }
        d.files[1].hash = sum.hash;
        return true;
    }

    fn ak_publish_module(doc: &mut AkDocument, d: &mut AkDistribution, queue: &mut AkPeImports, root: Slice<U8>,
        manifest: &OsRead, source: Slice<U8>) -> Bool {
        let name: Slice<U8> = utf8_bytes("game.akpak.akdlm");
        let binary: Buffer<U8> = ak_dist_script(source,&manifest.bytes,d.windows);
        let leaf: Buffer<U8> = ak_dist_script(name,&manifest.bytes,d.windows);
        if manifest.status != 0 || len(&binary) == 0 { return ak_edit_fail(doc,"Invalid game script manifest",source,manifest.status); }
        if !ak_publish_bytes(doc,d,root,name,slice(&manifest.bytes,0,len(&manifest.bytes))) { return false; }
        return ak_publish_native(doc,d,queue,root,slice(&leaf,0,len(&leaf)),slice(&binary,0,len(&binary)),true);
    }

    // FidelityFX loads on demand, so it is absent from the player's import table.
    // Only copy the verified pair next to the selected player template. Older
    // templates without either file remain publishable.
    fn ak_publish_fsr(doc: &mut AkDocument, d: &mut AkDistribution, root: Slice<U8>, exe: Slice<U8>) -> Bool {
        let folder: Slice<U8> = slice(&exe,0,ak_settings_parent(exe));
        let dll: Slice<U8> = utf8_bytes(ak_dist_fsr());
        let license: Slice<U8> = utf8_bytes(ak_dist_fsr_license());
        let binary: Buffer<U8> = ak_asset_join(folder,dll);
        let notice: Buffer<U8> = ak_asset_join(folder,license);
        let src: Slice<U8> = slice(&binary,0,len(&binary));
        let txt: Slice<U8> = slice(&notice,0,len(&notice));
        let image_size: OsFileSize = os_file_size(src);
        let text_size: OsFileSize = os_file_size(txt);
        if image_size.status != 0 && text_size.status != 0 { return true; }
        let image: OsRead = os_file_read(src,9332432);
        let text: OsRead = os_file_read(txt,1115);
        let mut deps: AkPeImports = zero<AkPeImports>();
        if image.status != 0 || len(&image.bytes) != 9332432 || !ak_pe_scan(&image.bytes,true,false,&mut deps) ||
            ak_archive_hash(slice(&image.bytes,0,len(&image.bytes))) != U64(12873351699991081857) {
            return ak_edit_fail(doc,"Missing or changed FidelityFX Vulkan provider",src,0);
        }
        if text.status != 0 || len(&text.bytes) != 1115 ||
            ak_archive_hash(slice(&text.bytes,0,len(&text.bytes))) != U64(18040801263947822558) {
            return ak_edit_fail(doc,"Missing or changed FidelityFX license",txt,0);
        }
        return ak_publish_bytes(doc,d,root,dll,slice(&image.bytes,0,len(&image.bytes))) &&
            ak_publish_bytes(doc,d,root,license,slice(&text.bytes,0,len(&text.bytes)));
    }

    fn ak_publish_stage(doc: &mut AkDocument, project: &AkProject, options: &AkPublishOptions, scripts: Slice<U8>,
        root: Slice<U8>, d: &mut AkDistribution) -> Bool {
        d.windows = options.windows;
        let player: Buffer<U8> = ak_publish_runtime(options);
        if len(&player) == 0 { return ak_edit_fail(doc,"No player template",root,0); }
        let exe: Slice<U8> = slice(&player,0,len(&player));
        let name: Buffer<U8> = ak_dist_executable(slice(&project.name,0,len(&project.name)),d.windows);
        let mut queue: AkPeImports = zero<AkPeImports>();
        if !ak_publish_native(doc,d,&mut queue,root,slice(&name,0,len(&name)),exe,false) { return false; }
        let mut file: OsRead = zero<OsRead>();
        let mut host: AkScriptHost = zero<AkScriptHost>();
        if !ak_component_prepare(doc,scripts,root,&mut file,&mut host) || !ak_publish_package(doc,d,root) { return false; }
        d.scripted = len(&file.bytes) != 0;
        let mut module_path: Buffer<U8> = buffer<U8>(0);
        if d.scripted {
            module_path = ak_text_copy(scripts);
            if d.windows && !os_path_separator(U8(92)) {
                if !ak_component_check(doc,&mut host,scripts,&file) { return false; }
                if len(&options.windows_scripts) == 0 { return ak_edit_fail(doc,"Cross build requires --windows-scripts",scripts,0); }
                module_path = ak_edit_copy(&options.windows_scripts);
                let mut errors: Buffer<U8> = ak_edit_copy(&module_path);
                ak_text_append(&mut errors,utf8_bytes(".error"));
                let diag: OsRead = os_file_read(slice(&errors,0,len(&errors)),32768);
                if len(&diag.bytes) != 0 { return ak_edit_fail(doc,"Windows script build failed",slice(&errors,0,len(&errors)),0); }
                file = os_file_read(slice(&module_path,0,len(&module_path)),64);
            }
            if !ak_publish_module(doc,d,&mut queue,root,&file,slice(&module_path,0,len(&module_path))) { return false; }
        }
        if d.windows && !ak_publish_fsr(doc,d,root,exe) { return false; }
        for k in 0..len(&options.libraries) {
            let item: &Buffer<U8> = &options.libraries[k].path;
            let dependency: Slice<U8> = slice(item,0,len(item));
            if ak_pe_system(dependency) || !ak_pe_import(&mut queue,dependency) {
                return ak_edit_fail(doc,"Expected a private DLL filename",dependency,0);
            }
        }
        let mut next: USize = 0;
        while next < len(&queue.names) {
            let need: Buffer<U8> = ak_edit_copy(&queue.names[next].path);
            let dll: Slice<U8> = slice(&need,0,len(&need));
            next = next+1;
            if ak_dist_index(&*d,dll) < len(&d.files) { continue; }
            let mut found: Buffer<U8> = buffer<U8>(0);
            if !ak_publish_search(dll,exe,slice(&module_path,0,len(&module_path)),options,&mut found) {
                return ak_edit_fail(doc,"Missing or ambiguous private DLL",dll,0);
            }
            if !ak_publish_native(doc,d,&mut queue,root,dll,slice(&found,0,len(&found)),false) { return false; }
        }
        // The script loader searches the module directory and system directories only.
        if d.scripted && d.windows == os_path_separator(U8(92)) {
            let staged: Buffer<U8> = ak_asset_join(root,utf8_bytes("game.akpak.akdlm"));
            if !ak_component_check(doc,&mut host,slice(&staged,0,len(&staged)),&file) { return false; }
        }
        let code: I32 = ak_dist_write(root,project,&*d);
        if code != 0 { return ak_edit_fail(doc,"Cannot write game manifest",root,code); }
        let installed: AkDistribution = ak_dist_read(root);
        if !ak_dist_check(root,&installed,true,false) { return ak_edit_fail(doc,"Distribution verification failed",root,0); }
        return true;
    }

    fn ak_publish_verify(path: Slice<U8>) -> Bool {
        let d: AkDistribution = ak_dist_read(path);
        if !ak_dist_check(path,&d,true,true) { return false; }
        let mut queue: AkPeImports = zero<AkPeImports>();
        for i in 0..len(&d.files) {
            if i == 1 || (d.scripted && i == 2) { continue; }
            let name: &Buffer<U8> = &d.files[i].name;
            // The optional AMD provider uses the installed Vulkan loader and
            // VC++ runtime. Keep ordinary private-DLL import checks unchanged.
            if d.windows && ak_text_equal(slice(name,0,len(name)),utf8_bytes(ak_dist_fsr_license())) { continue; }
            let file: Buffer<U8> = ak_asset_join(path,slice(name,0,len(name)));
            let image: OsRead = os_file_read(slice(&file,0,len(&file)),268435456);
            if d.windows && i > 0 && ak_text_equal(slice(name,0,len(name)),utf8_bytes(ak_dist_fsr())) &&
                ak_dist_index(&d,utf8_bytes(ak_dist_fsr_license())) < len(&d.files) {
                let mut deps: AkPeImports = zero<AkPeImports>();
                if image.status != 0 || d.files[i].hash != U64(12873351699991081857) ||
                    d.files[i+1].hash != U64(18040801263947822558) || !ak_pe_scan(&image.bytes,true,false,&mut deps) {
                    return ak_dist_bad(slice(name,0,len(name)));
                }
                continue;
            }
            if image.status != 0 || !ak_publish_binary(&image.bytes,d.windows,i != 0,d.scripted && i == 3,&mut queue) {
                return ak_dist_bad(slice(name,0,len(name)));
            }
        }
        for j in 0..len(&queue.names) {
            let dll: &Buffer<U8> = &queue.names[j].path;
            let dep: Slice<U8> = slice(dll,0,len(dll));
            if ak_dist_index(&d,dep) >= len(&d.files) { return ak_dist_bad(dep); }
        }
        return true;
    }

    fn ak_publish_sibling(path: Slice<U8>, tag: Utf8) -> Buffer<U8> {
        let mut name: Buffer<U8> = ak_text_copy(path);
        ak_text_append(&mut name,utf8_bytes(tag));
        ak_text_unsigned(&mut name,os_monotonic_ns());
        return move name;
    }

    fn ak_project_publish(doc: &mut AkDocument, project: &AkProject, scripts: Slice<U8>, options: &AkPublishOptions,
        arg: Slice<U8>, notice: &mut Buffer<U8>) -> Bool {
        if !project.valid { return ak_edit_fail(doc,"Open a project first",arg,0); }
        let title: Slice<U8> = slice(&project.name,0,len(&project.name));
        if !ak_dist_leaf(title) { return ak_edit_fail(doc,"Project name is not a valid game filename",title,0); }
        let mut dst: Buffer<U8> = ak_text_copy(arg);
        if len(arg) == 0 {
            if options.windows { dst = ak_project_file(project,utf8_bytes("Build/Windows")); }
            else { dst = ak_project_file(project,utf8_bytes("Build/Linux")); }
        }
        let mut length: USize = len(&dst);
        while length > 0 && os_path_separator(dst[length-1]) { length = length-1; }
        let path: Slice<U8> = slice(&dst,0,length);
        let parent: USize = ak_settings_parent(path);
        if !ak_edit_string(path) || !ak_dist_leaf(slice(&path,parent,length-parent)) {
            return ak_edit_fail(doc,"Invalid export directory",path,0);
        }
        let mut build: AkDocument = zero<AkDocument>();
        if !ak_project_prepare(doc,project,path,&mut build) { return false; }
        let mut old: AkDistribution = zero<AkDistribution>();
        let exists: I32 = ak_publish_existing(path,&mut old,title,options.windows,false);
        if exists < 0 { return ak_edit_fail(doc,"Refusing to overwrite an unmanaged or modified build",path,0); }
        if parent != 0 && os_make_directories(slice(&path,0,parent)) != 0 { return ak_edit_fail(doc,"Cannot create build directory",path,0); }
        let work: Buffer<U8> = ak_publish_sibling(path,".stage.");
        let stage: Slice<U8> = slice(&work,0,len(&work));
        if !ak_publish_mkdir(stage) { return ak_edit_fail(doc,"Cannot stage game",stage,0); }
        let mut d: AkDistribution = zero<AkDistribution>();
        if !ak_publish_stage(&mut build,project,options,scripts,stage,&mut d) {
            ak_publish_cleanup(stage,&d); doc.error = move build.error; return false;
        }
        let saved: Buffer<U8> = ak_publish_sibling(path,".previous.");
        let backup: Slice<U8> = slice(&saved,0,len(&saved));
        if exists != 0 && !ak_publish_move(path,backup) {
            ak_publish_cleanup(stage,&d); return ak_edit_fail(doc,"Cannot move previous build",path,0);
        }
        let mut prior: AkDistribution = zero<AkDistribution>();
        if (exists != 0 && ak_publish_existing(backup,&mut prior,title,options.windows,true) != exists) ||
            !ak_publish_move(stage,path) {
            ak_publish_cleanup(stage,&d);
            if exists != 0 && !ak_publish_move(backup,path) { return ak_edit_fail(doc,"Previous build retained at",backup,0); }
            return ak_edit_fail(doc,"Cannot publish game",path,0);
        }
        if exists != 0 { ak_publish_cleanup(backup,&prior); }
        *notice = ak_text_copy(utf8_bytes("Published "));
        ak_text_unsigned(notice,cast<U64>(len(&d.files)+1));
        ak_text_append(notice,utf8_bytes(" files   /   "));
        ak_text_append(notice,path);
        os_console(slice(&*notice,0,len(&*notice)),false); os_console(utf8_bytes("\n"),false);
        return true;
    }
}
