module ak.editor.recovery
import ak.editor.document

native {
    record AkBackup repr(C) { base: U64; hash: U64; selection: U32; }
    record AkRecoveryIndex repr(C) {
        sequence: U64; count: U32; pending: U32; slots: Array<AkBackup,8>;
    }
    record AkRecovery repr(C) {
        directory: Buffer<U8>; index: AkRecoveryIndex; revision: U64;
        due: U64; interval: U64; valid: Bool;
    }

    fn ak_recovery_directory(path: &Buffer<U8>) -> Buffer<U8> {
        let mut start: USize = len(path);
        while start > 0 && !os_path_separator(path[start-1]) { start = start-1; }
        let mut result: Buffer<U8> = ak_text_copy(slice(path,0,start));
        ak_text_append(&mut result,utf8_bytes(".akcache/"));
        ak_text_append(&mut result,slice(path,start,len(path)-start));
        ak_text_append(&mut result,utf8_bytes(".recovery"));
        return move result;
    }

    fn ak_recovery_file(directory: &Buffer<U8>, slot: USize) -> Buffer<U8> {
        let mut path: Buffer<U8> = ak_edit_copy(directory);
        if slot >= 8 { ak_text_append(&mut path,utf8_bytes("/index.bin")); }
        else {
            ak_text_append(&mut path,utf8_bytes("/backup-"));
            push(&mut path,cast<U8>(slot)+48);
            ak_text_append(&mut path,utf8_bytes(".akscene"));
        }
        return move path;
    }

    fn ak_recovery_encode(index: AkRecoveryIndex) -> Buffer<U8> {
        let mut bytes: Buffer<U8> = buffer<U8>(192);
        write_le<U32>(&mut bytes,0,U32(0x31524b41));
        write_le<U64>(&mut bytes,4,index.sequence);
        write_le<U32>(&mut bytes,12,index.count);
        write_le<U32>(&mut bytes,16,index.pending);
        for i in 0..8 {
            let at: USize = 20+20*i;
            write_le<U64>(&mut bytes,at,index.slots[i].base);
            write_le<U64>(&mut bytes,at+8,index.slots[i].hash);
            write_le<U32>(&mut bytes,at+16,index.slots[i].selection);
        }
        let digest: U64 = ak_asset_hash(slice(&bytes,0,184),U64(14695981039346656037));
        write_le<U64>(&mut bytes,184,digest);
        return move bytes;
    }

    fn ak_recovery_read(directory: &Buffer<U8>, index: &mut AkRecoveryIndex) -> Bool {
        let path: Buffer<U8> = ak_recovery_file(directory,8);
        let file: OsRead = os_file_read(slice(&path,0,len(&path)),192);
        if file.status != 0 { return file.status == 2; }
        let bytes: &Buffer<U8> = &file.bytes;
        if len(bytes) != 192 || read_le<U32>(bytes,0) != U32(0x31524b41) ||
            ak_asset_hash(slice(bytes,0,184),U64(14695981039346656037)) != read_le<U64>(bytes,184) { return false; }
        let count: U32 = read_le<U32>(bytes,12);
        let pending: U32 = read_le<U32>(bytes,16);
        let sequence: U64 = read_le<U64>(bytes,4);
        if count > 8 || pending > count || cast<U64>(count) > sequence { return false; }
        index.sequence = sequence;
        index.count = count;
        index.pending = pending;
        for i in 0..8 {
            let at: USize = 20+20*i;
            index.slots[i] = AkBackup(read_le<U64>(bytes,at),read_le<U64>(bytes,at+8),read_le<U32>(bytes,at+16));
        }
        return true;
    }

    fn ak_recovery_open(state: &mut AkRecovery, doc: &AkDocument, interval: U64) -> Unit {
        state.directory = ak_recovery_directory(&doc.path);
        state.index = zero<AkRecoveryIndex>();
        state.valid = ak_recovery_read(&state.directory,&mut state.index);
        state.interval = interval;
        state.due = saturating_add(os_monotonic_ns(),interval);
        state.revision = doc.saved;
    }

    fn ak_recovery_current(state: &AkRecovery) -> Bool {
        let mut actual: AkRecoveryIndex = zero<AkRecoveryIndex>();
        if !state.valid || !ak_recovery_read(&state.directory,&mut actual) { return false; }
        if actual.sequence != state.index.sequence || actual.pending != state.index.pending { return false; }
        if actual.count != state.index.count { return false; }
        if actual.count == 0 { return true; }
        let i: USize = cast<USize>((actual.sequence-1)%8);
        return actual.slots[i].hash == state.index.slots[i].hash;
    }

    fn ak_recovery_publish(state: &mut AkRecovery, next: AkRecoveryIndex) -> I32 {
        let bytes: Buffer<U8> = ak_recovery_encode(next);
        let path: Buffer<U8> = ak_recovery_file(&state.directory,8);
        let status: I32 = os_file_write_atomic(slice(&path,0,len(&path)),slice(&bytes,0,len(&bytes)));
        if status == 0 { state.index = next; }
        return status;
    }

    fn ak_recovery_ack(state: &mut AkRecovery, doc: &AkDocument) -> Bool {
        state.revision = doc.saved;
        if state.index.pending == 0 { return true; }
        if !ak_recovery_current(state) { return false; }
        let mut next: AkRecoveryIndex = state.index;
        next.pending = 0;
        return ak_recovery_publish(state,next) == 0;
    }

    fn ak_recovery_write(state: &mut AkRecovery, doc: &mut AkDocument) -> Bool {
        if !ak_recovery_current(state) || state.index.sequence == U64(18446744073709551615) {
            return ak_edit_fail(doc,"Recovery index changed or unreadable",utf8_bytes(""),0);
        }
        let mut bytes: Buffer<U8> = buffer<U8>(0);
        let mut status: I32 = ak_scene_encode(&doc.live.scene,&mut bytes);
        if status == 0 { status = os_make_directories(slice(&state.directory,0,len(&state.directory))); }
        let mut next: AkRecoveryIndex = state.index;
        let slot: USize = cast<USize>(next.sequence%8);
        let path: Buffer<U8> = ak_recovery_file(&state.directory,slot);
        if status == 0 { status = os_file_write_atomic(slice(&path,0,len(&path)),slice(&bytes,0,len(&bytes))); }
        if status == 0 {
            let row: U32 = ak_ecs_row(&doc.live.scene.world,doc.live.selected);
            next.slots[slot] = AkBackup(doc.source_hash,ak_edit_digest(&bytes),row);
            next.sequence = next.sequence+1;
            if next.count < 8 { next.count = next.count+1; }
            if next.pending < 8 { next.pending = next.pending+1; }
            status = ak_recovery_publish(state,next);
        }
        if status != 0 { return ak_edit_fail(doc,"Autosave failed",slice(&path,0,len(&path)),status); }
        state.revision = doc.live.revision;
        return true;
    }

    fn ak_recovery_restore(state: &mut AkRecovery, doc: &mut AkDocument, offset: U32) -> Bool {
        let index: AkRecoveryIndex = state.index;
        if !state.valid || offset >= index.count {
            return ak_edit_fail(doc,"No recovery snapshot available",utf8_bytes(""),0);
        }
        let slot: USize = cast<USize>((index.sequence-1-cast<U64>(offset))%8);
        let path: Buffer<U8> = ak_recovery_file(&state.directory,slot);
        let file: OsRead = os_file_read(slice(&path,0,len(&path)),536870912);
        if file.status != 0 || ak_edit_digest(&file.bytes) != index.slots[slot].hash {
            return ak_edit_fail(doc,"Damaged recovery snapshot",slice(&path,0,len(&path)),file.status);
        }
        let parsed: AkSceneLoad = ak_scene_parse_mode(slice(&file.bytes,0,len(&file.bytes)),true);
        if parsed.status != 0 { return ak_edit_fail(doc,"Cannot parse recovery snapshot",utf8_bytes(""),parsed.status); }
        let row: U32 = index.slots[slot].selection;
        let mut id: AkEntityId = zero<AkEntityId>();
        if row != 0 { id = ak_ecs_id_at(&parsed.scene.world,cast<USize>(row)-1); }
        let candidate: AkEditState = AkEditState(move parsed.scene,id,0,0);
        if !ak_edit_commit(doc,move candidate,true) { return false; }
        if offset == 0 { state.revision = doc.live.revision; }
        return true;
    }
}
