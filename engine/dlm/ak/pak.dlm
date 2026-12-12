module ak.pak
import ak.asset_path

native {
    record AkPakEntry repr(C) {
        guid: AkAssetGuid;
        kind: Buffer<U8>;
        importer: Buffer<U8>;
        source: Buffer<U8>;
        cooked: Buffer<U8>;
        flags: U32;
        offset: U64;
        bytes: U64;
        hash: U64;
    }

    record AkPak repr(C) {
        file: OsReader;
        entries: Buffer<AkPakEntry>;
        buckets: Buffer<USize>; links: Buffer<USize>;
        payload: U64;
        status: I32;
    }

    record AkPakLines repr(C) { block: Buffer<U8>; offset: USize; count: USize; total: U64; status: I32; }
    record AkPakCursor repr(C) { at: USize; valid: Bool; }

    fn ak_pak_line(file: &mut OsReader, lines: &mut AkPakLines) -> Buffer<U8> {
        let mut line: Buffer<U8> = buffer<U8>(0);
        if lines.status != 0 { return move line; }
        while lines.total < 67108864 {
            if lines.offset == lines.count {
                let step: OsReadStep = os_read_chunk(file,&mut lines.block);
                if step.status != 0 || step.count == 0 {
                    lines.status = step.status;
                    if lines.status == 0 { lines.status = -7; }
                    return move line;
                }
                lines.offset = 0;
                lines.count = step.count;
            }
            let byte: U8 = lines.block[lines.offset];
            lines.offset = lines.offset + 1;
            lines.total = lines.total + 1;
            if byte == 10 {
                let length: USize = len(&line);
                if length != 0 && line[length - 1] == 13 { resize(&mut line,length - 1); }
                return move line;
            }
            push(&mut line,byte);
        }
        lines.status = -7;
        return move line;
    }

    fn ak_pak_prefix(line: Slice<U8>, cursor: &mut AkPakCursor, prefix: Slice<U8>) -> Bool {
        if !cursor.valid { return false; }
        if len(prefix) > len(line) - cursor.at {
            cursor.valid = false;
            return false;
        }
        for i in 0..len(prefix) {
            if line[cursor.at + i] != prefix[i] {
                cursor.valid = false;
                return false;
            }
        }
        cursor.at = cursor.at + len(prefix);
        return true;
    }

    fn ak_pak_field(line: Slice<U8>, cursor: &mut AkPakCursor, key: Slice<U8>, base: U64) -> U64 {
        if !ak_pak_prefix(line,cursor,key) { return 0; }
        let start: USize = cursor.at;
        while cursor.at < len(line) && line[cursor.at] != 32 { cursor.at = cursor.at + 1; }
        let number: AkTextNumber = ak_text_number(slice(&line,start,cursor.at - start),base);
        cursor.valid = number.valid;
        return number.value;
    }

    fn ak_pak_word(line: Slice<U8>, cursor: &mut AkPakCursor, key: Slice<U8>) -> Buffer<U8> {
        if !ak_pak_prefix(line,cursor,key) { return buffer<U8>(0); }
        let start: USize = cursor.at;
        while cursor.at < len(line) && line[cursor.at] != 32 { cursor.at = cursor.at + 1; }
        if cursor.at == start { cursor.valid = false; }
        return ak_text_copy(slice(&line,start,cursor.at - start));
    }

    fn ak_pak_string(line: Slice<U8>, cursor: &mut AkPakCursor, key: Slice<U8>) -> Buffer<U8> {
        let mut output: Buffer<U8> = buffer<U8>(0);
        if !ak_pak_prefix(line,cursor,key) || !ak_pak_prefix(line,cursor,utf8_bytes("\"")) { return move output; }
        while cursor.at < len(line) {
            let mut byte: U8 = line[cursor.at];
            cursor.at = cursor.at + 1;
            if byte == 34 { return move output; }
            if byte == 92 {
                if cursor.at == len(line) { break; }
                byte = line[cursor.at];
                cursor.at = cursor.at + 1;
                if byte == 110 { byte = 10; }
                else if byte == 114 { byte = 13; }
            }
            push(&mut output,byte);
        }
        cursor.valid = false;
        return move output;
    }

    fn ak_pak_entry(line: Slice<U8>, cursor: &mut AkPakCursor) -> AkPakEntry {
        let mut entry: AkPakEntry = zero<AkPakEntry>();
        if !ak_pak_prefix(line,cursor,utf8_bytes("entry ")) || len(line) - cursor.at < 33 {
            cursor.valid = false;
            return move entry;
        }
        let high: AkTextNumber = ak_text_number(slice(&line,cursor.at,16),16);
        let low: AkTextNumber = ak_text_number(slice(&line,cursor.at + 16,16),16);
        if !high.valid || !low.valid || (high.value == 0 && low.value == 0) {
            cursor.valid = false;
            return move entry;
        }
        entry.guid = AkAssetGuid(high.value,low.value);
        cursor.at = cursor.at + 32;

        entry.kind = ak_pak_word(line,cursor,utf8_bytes(" kind="));
        let flags: U64 = ak_pak_field(line,cursor,utf8_bytes(" flags="),16);
        if flags > 4294967295 { cursor.valid = false; }
        else { entry.flags = cast<U32>(flags); }
        entry.offset = ak_pak_field(line,cursor,utf8_bytes(" offset="),10);
        entry.bytes = ak_pak_field(line,cursor,utf8_bytes(" size="),10);
        entry.hash = ak_pak_field(line,cursor,utf8_bytes(" hash="),16);
        entry.importer = ak_pak_word(line,cursor,utf8_bytes(" importer="));
        entry.source = ak_pak_string(line,cursor,utf8_bytes(" source="));
        entry.cooked = ak_pak_string(line,cursor,utf8_bytes(" cooked="));
        if cursor.at != len(line) || !ak_asset_logical_path(slice(&entry.source,0,len(&entry.source))) {
            cursor.valid = false;
        }
        return move entry;
    }

    fn ak_pak_open(path: Slice<U8>) -> AkPak {
        let mut pak: AkPak = AkPak(os_open_reader(path),buffer<AkPakEntry>(0),buffer<USize>(0),buffer<USize>(0),0,0);
        let size: OsFileSize = os_read_size(&pak.file);
        pak.status = size.status;
        if pak.status != 0 { return move pak; }
        let mut lines: AkPakLines = AkPakLines(buffer<U8>(16384),0,0,0,0);
        let magic: Buffer<U8> = ak_pak_line(&mut pak.file,&mut lines);
        if !ak_text_equal(slice(&magic,0,len(&magic)),utf8_bytes("AKPAK 1")) {
            pak.status = -7;
            if lines.status != 0 { pak.status = lines.status; }
            return move pak;
        }

        let entries: Buffer<U8> = ak_pak_line(&mut pak.file,&mut lines);
        let mut count_cursor: AkPakCursor = AkPakCursor(0,true);
        let count: U64 = ak_pak_field(slice(&entries,0,len(&entries)),&mut count_cursor,utf8_bytes("entries "),10);
        let bytes: Buffer<U8> = ak_pak_line(&mut pak.file,&mut lines);
        let mut size_cursor: AkPakCursor = AkPakCursor(0,true);
        let payload: U64 = ak_pak_field(slice(&bytes,0,len(&bytes)),&mut size_cursor,utf8_bytes("payload_bytes "),10);
        if !count_cursor.valid || count_cursor.at != len(&entries) ||
            !size_cursor.valid || size_cursor.at != len(&bytes) || payload > size.bytes ||
            count > size.bytes / 60 {
            pak.status = -7;
            return move pak;
        }
        let stats: Buffer<U8> = ak_pak_line(&mut pak.file,&mut lines);
        let mut stats_cursor: AkPakCursor = AkPakCursor(0,true);
        if !ak_pak_prefix(slice(&stats,0,len(&stats)),&mut stats_cursor,utf8_bytes("stats ")) {
            pak.status = -7;
            return move pak;
        }

        for i in 0..cast<USize>(count) {
            let line: Buffer<U8> = ak_pak_line(&mut pak.file,&mut lines);
            let mut cursor: AkPakCursor = AkPakCursor(0,true);
            let entry: AkPakEntry = ak_pak_entry(slice(&line,0,len(&line)),&mut cursor);
            if !cursor.valid || entry.offset > payload || entry.bytes > payload - entry.offset {
                pak.status = -7;
                if lines.status != 0 { pak.status = lines.status; }
                return move pak;
            }
            push(&mut pak.entries,move entry);
        }
        let end: Buffer<U8> = ak_pak_line(&mut pak.file,&mut lines);
        if !ak_text_equal(slice(&end,0,len(&end)),utf8_bytes("ENDTOC")) || lines.total > size.bytes - payload {
            pak.status = -7;
            if lines.status != 0 { pak.status = lines.status; }
            return move pak;
        }
        pak.payload = lines.total;
        let n: USize = len(&pak.entries);
        if n != 0 {
            resize(&mut pak.buckets,n);
            resize(&mut pak.links,n);
            let mut i: USize = n;
            while i != 0 {
                i = i-1;
                let path_: &Buffer<U8> = &pak.entries[i].source;
                let bucket: USize = ak_pak_bucket(slice(path_,0,len(path_)),n);
                pak.links[i] = pak.buckets[bucket];
                pak.buckets[bucket] = i+1;
            }
        }
        return move pak;
    }

    fn ak_pak_bucket(path: Slice<U8>, count: USize) -> USize {
        let hash: U64 = ak_asset_hash(path,U64(14695981039346656037));
        return cast<USize>(hash % cast<U64>(count));
    }

    fn ak_pak_find(pak: &AkPak, path: Slice<U8>) -> USize {
        let normalized: Buffer<U8> = ak_asset_root(path);
        let target: Slice<U8> = slice(&normalized,0,len(&normalized));
        if len(&pak.buckets) == 0 { return len(&pak.entries); }
        let mut cursor: USize = pak.buckets[ak_pak_bucket(target,len(&pak.buckets))];
        while cursor != 0 {
            let entry: &AkPakEntry = &pak.entries[cursor-1];
            if ak_text_equal(slice(&entry.source,0,len(&entry.source)),target) { return cursor-1; }
            cursor = pak.links[cursor-1];
        }
        return len(&pak.entries);
    }

    fn ak_pak_read(pak: &mut AkPak, index: USize, limit: USize) -> OsRead {
        if pak.status != 0 { return OsRead(buffer<U8>(0),pak.status); }
        if index >= len(&pak.entries) { return OsRead(buffer<U8>(0),-8); }
        let entry: &AkPakEntry = &pak.entries[index];
        if (entry.flags & U32(8)) != 0 { return OsRead(buffer<U8>(0),-8); }
        if entry.bytes > cast<U64>(limit) { return OsRead(buffer<U8>(0),-1); }
        let status: I32 = os_read_seek(&mut pak.file,pak.payload + entry.offset);
        if status != 0 { return OsRead(buffer<U8>(0),status); }
        let mut bytes: Buffer<U8> = buffer<U8>(cast<USize>(entry.bytes));
        let step: OsReadStep = os_read_chunk(&mut pak.file,&mut bytes);
        if step.status != 0 { return OsRead(buffer<U8>(0),step.status); }
        if step.count != len(&bytes) { return OsRead(buffer<U8>(0),-7); }
        if entry.hash != 0 && ak_asset_hash(slice(&bytes,0,len(&bytes)),U64(14695981039346656037)) != entry.hash {
            return OsRead(buffer<U8>(0),-9);
        }
        return OsRead(move bytes,0);
    }
}
