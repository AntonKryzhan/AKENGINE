module ak.archive
import ak.asset_path
import std.native_binary

native {
    record AkArchive repr(C) { bytes: Buffer<U8>; at: USize; bad: Bool; reading: Bool; }
    fn ak_archive_hash(bytes: Slice<U8>) -> U64 { return ak_asset_hash(bytes,14695981039346656037); }
    fn ak_archive_new(magic: Utf8, key: U64) -> AkArchive {
        let mut b: Buffer<U8> = ak_text_copy(utf8_bytes(magic));
        assert(len(&b) == 8);
        resize(&mut b,32);
        write_le<U32>(&mut b,8,1); write_le<U64>(&mut b,16,key);
        return AkArchive(move b,32,false,false);
    }
    fn ak_archive_room(a: &mut AkArchive, count: USize) -> Bool {
        if a.bad || count > 268435456-a.at { a.bad = true; return false; }
        if a.at+count > len(&a.bytes) {
            let mut size: USize = len(&a.bytes)*2;
            if size < a.at+count { size = a.at+count; }
            if size > 268435456 { size = 268435456; }
            resize(&mut a.bytes,size);
        }
        return true;
    }
    fn ak_put32(a: &mut AkArchive, n: U32) -> Unit {
        if ak_archive_room(a,4) { write_le<U32>(&mut a.bytes,a.at,n); a.at = a.at+4; }
    }
    fn ak_put64(a: &mut AkArchive, n: U64) -> Unit {
        if ak_archive_room(a,8) { write_le<U64>(&mut a.bytes,a.at,n); a.at = a.at+8; }
    }
    fn ak_put_float(a: &mut AkArchive, n: F32) -> Unit {
        if !is_finite(n) { a.bad = true; return; }
        ak_put32(a,bits(n));
    }
    fn ak_put_real(a: &mut AkArchive, n: F64) -> Unit {
        if !is_finite(n) { a.bad = true; return; }
        ak_put64(a,bits(n));
    }
    fn ak_put_flag(a: &mut AkArchive, enabled: Bool) -> Unit {
        if enabled { ak_put32(a,1); } else { ak_put32(a,0); }
    }
    fn ak_take32(a: &mut AkArchive) -> U32 {
        if a.bad || a.at+4 > len(&a.bytes) { a.bad = true; return 0; }
        a.at = a.at+4;
        return read_le<U32>(&a.bytes,a.at-4);
    }
    fn ak_take64(a: &mut AkArchive) -> U64 {
        if a.bad || a.at+8 > len(&a.bytes) { a.bad = true; return 0; }
        a.at = a.at+8;
        return read_le<U64>(&a.bytes,a.at-8);
    }
    fn ak_take_float(a: &mut AkArchive) -> F32 {
        let n: F32 = from_bits<F32>(ak_take32(a));
        if !is_finite(n) { a.bad = true; return 0.0; }
        return n;
    }
    fn ak_take_real(a: &mut AkArchive) -> F64 {
        let n: F64 = from_bits<F64>(ak_take64(a));
        if !is_finite(n) { a.bad = true; return 0.0; }
        return n;
    }
    fn ak_take_flag(a: &mut AkArchive) -> Bool {
        let n: U32 = ak_take32(a);
        if n > 1 { a.bad = true; }
        return n == 1;
    }
    fn ak_archive_check(bytes: &Buffer<U8>, magic: Utf8, key: U64) -> Bool {
        let size: USize = len(bytes);
        if size < 32 || size > 268435456 || !ak_text_equal(slice(bytes,0,8),utf8_bytes(magic)) ||
            read_le<U32>(bytes,8) != 1 || cast<USize>(read_le<U32>(bytes,12)) != size || read_le<U64>(bytes,16) != key { return false; }
        return read_le<U64>(bytes,24) == ak_asset_hash(slice(bytes,32,size-32),ak_archive_hash(slice(bytes,0,24)));
    }
    fn ak_archive_end(a: &mut AkArchive) -> Bool {
        if a.bad || a.at < 32 { return false; }
        resize(&mut a.bytes,a.at);
        write_le<U32>(&mut a.bytes,12,cast<U32>(a.at));
        let hash: U64 = ak_asset_hash(slice(&a.bytes,32,a.at-32),ak_archive_hash(slice(&a.bytes,0,24)));
        write_le<U64>(&mut a.bytes,24,hash);
        return true;
    }
    fn ak_archive_backup(path: Slice<U8>) -> Buffer<U8> {
        let mut safe: Buffer<U8> = ak_text_copy(path);
        ak_text_append(&mut safe,utf8_bytes(".bak"));
        return move safe;
    }
    fn ak_archive_write(path: Slice<U8>, a: &mut AkArchive, magic: Utf8, key: U64) -> I32 {
        if len(path) == 0 || !ak_archive_end(a) || !ak_archive_check(&a.bytes,magic,key) { return -81; }
        let mut i: USize = len(path);
        while i > 0 && !os_path_separator(path[i-1]) { i = i-1; }
        if i > 0 {
            let made: I32 = os_make_directories(slice(&path,0,i));
            if made != 0 { return made; }
        }
        let old: OsRead = os_file_read(path,268435456);
        if old.status == 0 && ak_archive_check(&old.bytes,magic,key) {
            let safe: Buffer<U8> = ak_archive_backup(path);
            let backup: I32 = os_file_write_atomic(slice(&safe,0,len(&safe)),slice(&old.bytes,0,len(&old.bytes)));
            if backup != 0 { return backup; }
        }
        return os_file_write_atomic(path,slice(&a.bytes,0,a.at));
    }
}
