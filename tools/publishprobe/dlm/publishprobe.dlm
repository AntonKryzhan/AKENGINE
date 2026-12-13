module ak.publishprobe
import ak.editor.pe

native {
    fn probe_name(bytes: &mut Buffer<U8>, offset: USize, value: Utf8) -> Unit {
        let text: Slice<U8> = utf8_bytes(value);
        for i in 0..len(text) { (*bytes)[offset+i] = text[i]; }
        (*bytes)[offset+len(text)] = 0;
    }

    fn probe_pe() -> I32 {
        // One section with separate import and delay-import directories.
        let mut b: Buffer<U8> = buffer<U8>(1536);
        write_le<U16>(&mut b,0,0x5a4d); write_le<U32>(&mut b,60,64);
        write_le<U32>(&mut b,64,0x4550); write_le<U16>(&mut b,68,0x8664);
        write_le<U16>(&mut b,70,1); write_le<U16>(&mut b,84,240); write_le<U16>(&mut b,86,0x2002);
        write_le<U16>(&mut b,88,0x20b); write_le<U32>(&mut b,196,16);
        write_le<U32>(&mut b,340,4096); write_le<U32>(&mut b,344,1024); write_le<U32>(&mut b,348,512);
        write_le<U32>(&mut b,208,4096); write_le<U32>(&mut b,212,80);
        write_le<U32>(&mut b,304,4224); write_le<U32>(&mut b,308,64);
        write_le<U32>(&mut b,524,4352); write_le<U32>(&mut b,544,4384); write_le<U32>(&mut b,564,4416);
        write_le<U32>(&mut b,640,1); write_le<U32>(&mut b,644,4448);
        probe_name(&mut b,768,"kernel32.DLL"); probe_name(&mut b,800,"LIBa.dll");
        probe_name(&mut b,832,"libA.DLL"); probe_name(&mut b,864,"Delayed.dll");
        let mut queue: AkPeImports = zero<AkPeImports>();
        if !ak_pe_scan(&b,true,false,&mut queue) || len(&queue.names) != 2 { return 1; }
        if !ak_text_equal(slice(&queue.names[1].path,0,len(&queue.names[1].path)),utf8_bytes("Delayed.dll")) { return 2; }
        if ak_pe_scan(&b,false,false,&mut queue) || ak_pe_scan(&b,true,true,&mut queue) { return 3; }
        write_le<U32>(&mut b,644,0xffffffff);
        if ak_pe_scan(&b,true,false,&mut queue) { return 4; }
        write_le<U32>(&mut b,644,4448); write_le<U32>(&mut b,308,32);
        if ak_pe_scan(&b,true,false,&mut queue) { return 5; }
        write_le<U32>(&mut b,308,64); probe_name(&mut b,800,"../outside.dll");
        if ak_pe_scan(&b,true,false,&mut queue) { return 6; }
        probe_name(&mut b,800,"liba.dll"); write_le<U16>(&mut b,68,0x14c);
        if ak_pe_scan(&b,true,false,&mut queue) { return 7; }
        write_le<U16>(&mut b,68,0x8664); write_le<U32>(&mut b,348,0xffffffff);
        if ak_pe_scan(&b,true,false,&mut queue) { return 8; }
        write_le<U32>(&mut b,348,512);
        while len(&b) > 0 {
            let size: USize = len(&b)-1; resize(&mut b,size);
            if ak_pe_scan(&b,true,false,&mut queue) { return 9; }
        }
        return 0;
    }

    fn main() -> I32 {
        let invalid: Array<Utf8,11> = array<Array<Utf8,11>>("","..","/sys","c:/a","a/b","a\\b","CoN.txt","aux .txt","LPT9","foo.","game.akgame");
        for i in 0..len(&invalid) { if ak_dist_leaf(utf8_bytes(invalid[i])) { return 10; } }
        if !ak_dist_leaf(utf8_bytes("Sky City")) || !ak_pe_system(utf8_bytes("API-MS-Win-Core-file-l1-2-0.dll")) ||
            ak_pe_system(utf8_bytes("libgcc_s_seh-1.dll")) { return 11; }
        let status: I32 = probe_pe();
        if status != 0 { return status; }
        os_console(utf8_bytes("Publish probe passed (PE32+, imports, delay loads, paths, truncation)\n"),false);
        return 0;
    }
}
