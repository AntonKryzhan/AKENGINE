module ak.codecs
import std.native_os

native {
    trust "ak.assets.v1";
    record AkCodecRequest repr(C) {
        mode: U32; width: U32; height: U32; error: U32;
        bytes: Ptr<U8>; length: USize; pixels: Ptr<U32>; count: USize; packet: OpaqueHandle;
    }
    extern "C" fn ak_codecs_v1(req: Ptr<AkCodecRequest>, size: USize) -> I32 from "ak.assets.v1" guarantees(NoUnwind,ThreadSafe);
    fn ak_codec_decode(input: Slice<U8>, mode: U32, width: &mut USize, height: &mut USize) -> Buffer<U32> {
        let mut out: Buffer<U32> = buffer<U32>(0);
        if len(input) < 4 || len(input) > 268435456 { return move out; }
        unsafe {
            let mut req: AkCodecRequest = zero<AkCodecRequest>();
            req.mode = mode; req.bytes = data(input); req.length = len(input);
            let size: USize = size_of<AkCodecRequest>();
            if ak_codecs_v1(as_raw(borrowed_ptr(&mut req)),size) != 0 {
                *width = cast<USize>(req.error);
                return move out;
            }
            resize(&mut out,req.count);
            req.pixels = data(&mut out);
            req.mode = mode+1;
            if ak_codecs_v1(as_raw(borrowed_ptr(&mut req)),size) != 0 { resize(&mut out,0); }
            *width = cast<USize>(req.width); *height = cast<USize>(req.height);
        }
        return move out;
    }
}
