module ak.resume
import ak.pause
import ak.flow

native {
    // Bind the index to the ordered manifest, startup level and slot. The payload
    // contains IDs only. The level path always comes from the active project.
    fn ak_resume_key(f: &AkFlow, slot: USize) -> U64 {
        let mut key: U64 = 14695981039346656037 ^ cast<U64>(slot) ^ (cast<U64>(f.startup) << 8);
        for i in 0..len(&f.routes) {
            let path: &Buffer<U8> = &f.routes[i].name;
            key = ak_asset_hash(slice(path,0,len(path)),key ^ cast<U64>(len(path)));
        }
        return key;
    }

    fn ak_resume_path(u: &AkPlayerUser, key: U64) -> Buffer<U8> {
        let file: Slice<U8> = slice(&u.profile,0,len(&u.profile));
        let mut name: Buffer<U8> = ak_text_copy(utf8_bytes("Saves/Resume-"));
        ak_text_unsigned(&mut name,key); ak_text_append(&mut name,utf8_bytes(".akroute"));
        return ak_asset_join(slice(&file,0,ak_settings_parent(file)),slice(&name,0,len(&name)));
    }

    fn ak_resume_commit(f: &AkFlow, u: &AkPlayerUser, slot: USize) -> I32 {
        if len(&f.routes) <= 1 { return 0; }
        if f.current >= len(&f.routes) || slot > 6 { return -85; }
        let key: U64 = ak_resume_key(f,slot);
        let path: Buffer<U8> = ak_resume_path(u,key);
        let mut data_: AkArchive = ak_archive_new("AKRESUME",key);
        ak_put64(&mut data_,f.routes[f.current].key); ak_put64(&mut data_,u.key);
        return ak_archive_write(slice(&path,0,len(&path)),&mut data_,"AKRESUME",key);
    }

    fn ak_resume_select(f: &mut AkFlow, u: &mut AkPlayerUser, slot: USize) -> Bool {
        if len(&f.routes) <= 1 { return true; }
        let key: U64 = ak_resume_key(&*f,slot);
        let mut path: Buffer<U8> = ak_resume_path(&*u,key);
        for attempt in 0..2 {
            let data_: OsRead = os_file_read(slice(&path,0,len(&path)),48);
            if data_.status == 0 && len(&data_.bytes) == 48 && ak_archive_check(&data_.bytes,"AKRESUME",key) {
                let route: U64 = read_le<U64>(&data_.bytes,32);
                for i in 0..len(&f.routes) {
                    if route == f.routes[i].key {
                        f.current = i; u.scene_path = ak_flow_path(&*f,i);
                        u.key = read_le<U64>(&data_.bytes,40);
                        if attempt != 0 { os_console(utf8_bytes("Resume index recovered from backup\n"),true); }
                        return true;
                    }
                }
                return false;
            }
            ak_text_append(&mut path,utf8_bytes(".bak"));
        }
        return false;
    }
}
