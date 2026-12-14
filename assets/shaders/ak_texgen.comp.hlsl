// TEXGEN intermediate graph. Native Vulkan storage and dispatch for AK Engine.
#define NODE_CONSTANT 0
#define NODE_GRADIENT 1
#define NODE_NOISE 2
#define NODE_CELL 3
#define NODE_BRICKS 4
#define NODE_GLOWRECT 5
#define NODE_BLUR 6
#define NODE_NORMAL_FROM_HEIGHT 7
#define NODE_MERGE 8
#define NODE_COLOR_ADJUST 9
#define NODE_DISTORT 10
#define NODE_TEXTURE_INPUT 11
#define NODE_SCALAR 12
#define NODE_VECTOR2 13
#define NODE_UV_COORDINATES 14
#define NODE_TRANSFORM_2D 15
#define NODE_TILE_AND_OFFSET 16
#define NODE_SHAPE 17
#define NODE_GRID 18
#define NODE_STRIPES 19
#define NODE_HEXAGONS 20
#define NODE_PERLIN_NOISE 21
#define NODE_RIDGED_NOISE 22
#define NODE_VORONOI_ADVANCED 23
#define NODE_MATH 24
#define NODE_CLAMP 25
#define NODE_REMAP_RANGE 26
#define NODE_LEVELS 27
#define NODE_THRESHOLD 28
#define NODE_SMOOTHSTEP 29
#define NODE_GRADIENT_MAP 30
#define NODE_EDGE_DETECT 31
#define NODE_HEIGHT_BLEND 32
#define NODE_HEIGHT_TO_AO 33
#define NODE_HEIGHT_TO_CURVATURE 34
#define NODE_NORMAL_BLEND 35
#define NODE_MRA_PACK 36
#define NODE_ONE_MINUS 37
#define NODE_GRAYSCALE 38
#define NODE_POSTERIZE 39
#define NODE_HSV_ADJUST 40
#define NODE_CHANNEL_SELECT 41
#define NODE_CHANNEL_COMBINE 42
#define NODE_GAUSSIAN_BLUR 43
#define NODE_DIRECTIONAL_BLUR 44
#define NODE_SHARPEN 45
#define NODE_DILATE_ERODE 46
#define NODE_BEVEL 47
#define NODE_NORMAL_INTENSITY 48
#define NODE_NORMAL_ROTATE 49
#define NODE_CHANNEL_SPLIT 50
#define NODE_SCIFI_PANEL 53
#define NODE_RIVETS 54
#define NODE_VENT 55
#define NODE_SCRATCHES 56
#define NODE_CRACKS 57
#define NODE_LEAKS 58
#define NODE_CIRCUIT_TRACES 59
#define NODE_EMISSIVE_STRIPS 60
#define NODE_ALIEN_GROWTH 61
#define NODE_RANDOM_SCATTER 62
#define NODE_POLAR_COORDINATES 63
#define NODE_MIRROR_KALEIDOSCOPE 64
#define NODE_TWIRL 65
#define NODE_DIRECTIONAL_WARP 66
#define NODE_HIGH_PASS 67
#define NODE_RADIAL_BLUR 68
#define NODE_DISTANCE_TRANSFORM 69
#define NODE_SLOPE_BLUR 70
#define NODE_COLOR_BLEND 71
#define NODE_COLOR_TO_MASK 72
#define NODE_CURVE 73
#define NODE_ADVANCED_TILE_SAMPLER 76
#define NODE_REGION_ATTRIBUTES 77
#define NODE_PALETTE_RAMP16 78
#define NODE_HISTOGRAM_REMAP 79
#define NODE_CURL_NOISE 80
#define NODE_STOCHASTIC_TILING 81
#define NODE_MATERIAL_LAYER 82
#define NODE_NORMAL_VARIANCE_TO_ROUGHNESS 83
#define NODE_MIP_CONTEXT 84
#define NODE_GABOR_NOISE 85
#define NODE_WEATHERING_FROM_HEIGHT 86
#define NODE_SPLINE_PATH 87
#define NODE_GLYPH_SDF 88
#define NODE_EROSION 89
#define NODE_PAINT_PEEL 90
#define NODE_CRACKLE 91

#define OUTPUT_ALBEDO 0
#define OUTPUT_HEIGHT 1
#define OUTPUT_NORMAL 2
#define OUTPUT_ROUGHNESS 3
#define OUTPUT_METALLIC 4
#define OUTPUT_EMISSION 5
#define OUTPUT_MASK 6
#define OUTPUT_PACKED_MRA 7
#define OUTPUT_AO 8

#define BLEND_REPLACE 0
#define BLEND_ADD 1
#define BLEND_SUBTRACT 2
#define BLEND_MULTIPLY 3
#define BLEND_SCREEN 4
#define BLEND_OVERLAY 5
#define BLEND_DIFFERENCE 6
#define BLEND_MIN 7
#define BLEND_MAX 8
#define BLEND_LERP 9
#define BLEND_SOFT_LIGHT 10
#define BLEND_HARD_LIGHT 11
#define BLEND_LINEAR_BURN 12
#define BLEND_COLOR_DODGE 13
#define BLEND_DIVIDE 14

#define WRAP_REPEAT 0
#define WRAP_CLAMP 1
#define WRAP_MIRROR 2


// One command addresses a packed parameter block and one reusable image slot.
// Inputs are byte-normalized RGBA. Absent bindings point at the zero slot.
[[vk::binding(0,0)]] RWStructuredBuffer<uint> words;
[[vk::push_constant]] cbuffer Dispatch { uint cmd; uint dim; uint dst; uint kind; }
float4 param(uint k) {
    uint i=cmd+8+4*k;
    return asfloat(uint4(words[i],words[i+1],words[i+2],words[i+3]));
}
float4 fetchTex(uint address,int3 p) {
    uint c=words[address+(uint)clamp(p.y,0,(int)dim-1)*dim+(uint)clamp(p.x,0,(int)dim-1)];
    return float4(uint4(c,c>>8,c>>16,c>>24)&255u)/255.;
}
void storeTex(int2 p,float4 value) {
    uint4 rgba=uint4(saturate(value)*255.+.5);
    words[dst+p.y*dim+p.x]=rgba.x|(rgba.y<<8)|(rgba.z<<16)|(rgba.w<<24);
}
#define _InputA words[cmd+0]
#define _InputB words[cmd+1]
#define _InputMask words[cmd+2]
#define _InputC words[cmd+3]
#define _InputD words[cmd+4]
#define _InputE words[cmd+5]
#define _TextureInput _InputA
#define _MetallicInput _InputA
#define _RoughnessInput _InputB
#define _MaskInput _InputMask
#define _HeightInput _InputC
#define _NodeColorA param(0)
#define _NodeColorB param(1)
#define _NodeColorC param(2)
#define _NodeOffsetScale param(3)
#define _NodeSizeParams param(4)
#define _NodeAdjustParams param(5)
#define _NodeMiscParams param(6)
#define _NodeIntParams param(7)
#define _NodeFlagParams param(8)
#define _NodeBoolParams param(9)
#define _NodeValueParams param(10)
#define _NodeEnumParams param(11)
#define _NodeVectorValue param(12)
#define _NodeExtraParams param(13)
#define _NodeInputFlags param(14)
#define _NodeAdvancedInputFlags param(15)
#define _NodeListCounts param(16)
#define _TileParams param(17)
#define _PageParams param(18)
#define _GeneratorParams param(19)
#define _PackedDefaults param(20)
#define _PackedInputFlags param(21)
#define _EmissionTint param(22)


float Repeat01(float value)
{
    return frac(value);
}

float Mirror01(float value)
{
    float two = frac(value * 0.5) * 2.0;
    return two <= 1.0 ? two : 2.0 - two;
}

float2 WrapUv(float2 uv, int mode)
{
    if (mode == WRAP_CLAMP)
    {
        return saturate(uv);
    }
    if (mode == WRAP_MIRROR)
    {
        return float2(Mirror01(uv.x), Mirror01(uv.y));
    }
    return frac(uv);
}

float2 ComputeVirtualUv(uint2 pixel)
{
    float tileSize = _TileParams.x;
    float border = _TileParams.y;
    float mipResolution = max(tileSize, _TileParams.w);
    float u = ((_PageParams.x * tileSize) + ((float)pixel.x - border) + 0.5) / mipResolution;
    float v = ((_PageParams.y * tileSize) + ((float)pixel.y - border) + 0.5) / mipResolution;
    return float2(u, v);
}

float SmoothStep01(float t)
{
    t = saturate(t);
    return t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
}

// Patch 23 ABLF: analytic procedural footprint filtering. The same virtual
// mip resolution drives both compact and intermediate graph generators.
float TexGenMipResolution()
{
    return max(1.0, _TileParams.w);
}

float TexGenBandLimitedSoftness(float authoredSoftness, float cyclesPerUv)
{
    float footprint = abs(cyclesPerUv) / TexGenMipResolution();
    return max(max(0.0001, authoredSoftness), min(0.49, footprint * 0.75));
}

float TexGenOctaveBandWeight(float cyclesPerUv)
{
    float resolution = TexGenMipResolution();
    float nyquist = resolution * 0.5;
    return saturate((nyquist - abs(cyclesPerUv)) / max(1.0, resolution * 0.25));
}

float Hash01(int x, int y, int seed)
{
    uint h = (uint)seed;
    h ^= (uint)x * 374761393u;
    h = (h << 13u) ^ h;
    h ^= (uint)y * 668265263u;
    h *= 1274126177u;
    h ^= h >> 16u;
    return (float)(h & 0x00ffffffu) / 16777215.0;
}

float2 Hash22(int x, int y, int seed)
{
    return float2(Hash01(x, y, seed), Hash01(x, y, seed + 92821));
}

float ValueNoise(float x, float y, int seed)
{
    int ix = (int)floor(x);
    int iy = (int)floor(y);
    float fx = x - (float)ix;
    float fy = y - (float)iy;
    float sx = SmoothStep01(fx);
    float sy = SmoothStep01(fy);
    float a = Hash01(ix, iy, seed);
    float b = Hash01(ix + 1, iy, seed);
    float c = Hash01(ix, iy + 1, seed);
    float d = Hash01(ix + 1, iy + 1, seed);
    return lerp(lerp(a, b, sx), lerp(c, d, sx), sy);
}

float2 GradientDirection(int x, int y, int seed)
{
    float angle = Hash01(x, y, seed) * 6.28318530718;
    return float2(cos(angle), sin(angle));
}

float GradientNoise(float2 samplePosition, int seed)
{
    int2 cell = (int2)floor(samplePosition);
    float2 f = samplePosition - (float2)cell;
    float2 smooth = float2(SmoothStep01(f.x), SmoothStep01(f.y));
    float a = dot(GradientDirection(cell.x, cell.y, seed), f);
    float b = dot(GradientDirection(cell.x + 1, cell.y, seed), f - float2(1.0, 0.0));
    float c = dot(GradientDirection(cell.x, cell.y + 1, seed), f - float2(0.0, 1.0));
    float d = dot(GradientDirection(cell.x + 1, cell.y + 1, seed), f - float2(1.0, 1.0));
    return lerp(lerp(a, b, smooth.x), lerp(c, d, smooth.x), smooth.y) * 0.5 + 0.5;
}

float Luma(float4 color)
{
    return dot(color.rgb, float3(0.2126, 0.7152, 0.0722));
}

float ApplyContrast(float value, float contrast, float brightness)
{
    return saturate((value - 0.5) * max(0.0, contrast) + 0.5 + brightness);
}

float OverlayChannel(float a, float b)
{
    return a < 0.5 ? 2.0 * a * b : 1.0 - 2.0 * (1.0 - a) * (1.0 - b);
}

float SoftLightChannel(float a, float b)
{
    return b <= 0.5
        ? a - (1.0 - 2.0 * b) * a * (1.0 - a)
        : a + (2.0 * b - 1.0) * (sqrt(max(0.0, a)) - a);
}

float ColorDodgeChannel(float a, float b)
{
    return b >= 0.9999 ? 1.0 : saturate(a / max(0.0001, 1.0 - b));
}

float4 Blend(float4 a, float4 b, int mode, float amount)
{
    float4 result = b;
    if (mode == BLEND_REPLACE)
    {
        result = b;
    }
    else if (mode == BLEND_ADD)
    {
        result = a + b;
        result.a = max(a.a, b.a);
    }
    else if (mode == BLEND_SUBTRACT)
    {
        result = a - b;
        result.a = a.a;
    }
    else if (mode == BLEND_MULTIPLY)
    {
        result = a * b;
    }
    else if (mode == BLEND_SCREEN)
    {
        result = float4(1.0 - (1.0 - a.rgb) * (1.0 - b.rgb), max(a.a, b.a));
    }
    else if (mode == BLEND_OVERLAY)
    {
        result = float4(OverlayChannel(a.r, b.r), OverlayChannel(a.g, b.g), OverlayChannel(a.b, b.b), max(a.a, b.a));
    }
    else if (mode == BLEND_DIFFERENCE)
    {
        result = float4(abs(a.rgb - b.rgb), max(a.a, b.a));
    }
    else if (mode == BLEND_MIN)
    {
        result = min(a, b);
    }
    else if (mode == BLEND_MAX)
    {
        result = max(a, b);
    }
    else if (mode == BLEND_SOFT_LIGHT)
    {
        result = float4(SoftLightChannel(a.r, b.r), SoftLightChannel(a.g, b.g), SoftLightChannel(a.b, b.b), max(a.a, b.a));
    }
    else if (mode == BLEND_HARD_LIGHT)
    {
        result = float4(OverlayChannel(b.r, a.r), OverlayChannel(b.g, a.g), OverlayChannel(b.b, a.b), max(a.a, b.a));
    }
    else if (mode == BLEND_LINEAR_BURN)
    {
        result = float4(max(0.0, a.rgb + b.rgb - 1.0), max(a.a, b.a));
    }
    else if (mode == BLEND_COLOR_DODGE)
    {
        result = float4(ColorDodgeChannel(a.r, b.r), ColorDodgeChannel(a.g, b.g), ColorDodgeChannel(a.b, b.b), max(a.a, b.a));
    }
    else if (mode == BLEND_DIVIDE)
    {
        result = float4(a.rgb / max(abs(b.rgb), 0.0001), a.a);
    }

    return saturate(lerp(a, result, saturate(amount)));
}

float3 DecodeNormal(float3 encoded)
{
    float3 normal = encoded * 2.0 - 1.0;
    return dot(normal, normal) > 0.000001 ? normalize(normal) : float3(0.0, 0.0, 1.0);
}

float4 EncodeNormal(float3 normal)
{
    normal = dot(normal, normal) > 0.000001 ? normalize(normal) : float3(0.0, 0.0, 1.0);
    return float4(normal * 0.5 + 0.5, 1.0);
}

float3 RgbToHsv(float3 color)
{
    float4 K = float4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
    float4 p = color.g < color.b ? float4(color.bg, K.wz) : float4(color.gb, K.xy);
    float4 q = color.r < p.x ? float4(p.xyw, color.r) : float4(color.r, p.yzx);
    float d = q.x - min(q.w, q.y);
    float e = 1.0e-10;
    return float3(abs(q.z + (q.w - q.y) / (6.0 * d + e)), d / (q.x + e), q.x);
}

float3 HsvToRgb(float3 hsv)
{
    float3 p = abs(frac(hsv.xxx + float3(0.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0);
    return hsv.z * lerp(float3(1.0, 1.0, 1.0), saturate(p - 1.0), hsv.y);
}

float4 NormalizeOutput(float4 color, int outputType)
{
    if (outputType == OUTPUT_ROUGHNESS || outputType == OUTPUT_METALLIC || outputType == OUTPUT_MASK || outputType == OUTPUT_HEIGHT || outputType == OUTPUT_AO)
    {
        float scalar = saturate(Luma(color));
        return float4(scalar, scalar, scalar, 1.0);
    }

    if (outputType == OUTPUT_EMISSION)
    {
        color.rgb *= _EmissionTint.rgb;
        return saturate(color);
    }

    if (outputType == OUTPUT_NORMAL)
    {
        return EncodeNormal(DecodeNormal(color.rgb));
    }

    return saturate(color);
}

float4 FinalizeNode(float4 color)
{
    if (_NodeBoolParams.x > 0.5)
    {
        color.rgb = 1.0 - color.rgb;
    }

    // Intermediate node values are output-agnostic. Output normalization is
    // applied exactly once by CSFinalizeOutput (or the dedicated Normal/MRA
    // finalizer), which allows one node/output-port evaluation to be shared
    // safely by every page-packet channel.
    return saturate(color);
}

float4 SampleInput(uint textureInput, int2 pixel, int physicalSize)
{
    int2 safePixel = clamp(pixel, int2(0, 0), int2(physicalSize - 1, physicalSize - 1));
    return fetchTex(textureInput,int3(safePixel, 0));
}

float4 SampleInputBilinear(uint textureInput, float2 pixelUv, int physicalSize)
{
    pixelUv = saturate(pixelUv);
    float2 p = pixelUv * (float)(physicalSize - 1);
    int2 p0 = (int2)floor(p);
    int2 p1 = min(p0 + 1, int2(physicalSize - 1, physicalSize - 1));
    float2 f = p - (float2)p0;
    float4 a = fetchTex(textureInput,int3(p0, 0));
    float4 b = fetchTex(textureInput,int3(p1.x, p0.y, 0));
    float4 c = fetchTex(textureInput,int3(p0.x, p1.y, 0));
    float4 d = fetchTex(textureInput,int3(p1, 0));
    return lerp(lerp(a, b, f.x), lerp(c, d, f.x), f.y);
}

float2 VirtualUvToTileUv(float2 virtualUv)
{
    float tileSize = _TileParams.x;
    float border = _TileParams.y;
    float physicalSize = max(1.0, _TileParams.z);
    float mipResolution = max(tileSize, _TileParams.w);
    float2 virtualPixel = virtualUv * mipResolution - float2(_PageParams.x, _PageParams.y) * tileSize + border - 0.5;
    return (virtualPixel + 0.5) / physicalSize;
}

float4 SampleTextureAsset(float2 uv, int wrapMode)
{
    uint width;
    uint height;
    width=dim; height=dim;
    if (width == 0 || height == 0)
    {
        return float4(1.0, 0.0, 1.0, 1.0);
    }

    uv = WrapUv(uv, wrapMode);
    float2 p = uv * float2(max(1u, width - 1u), max(1u, height - 1u));
    int2 p0 = (int2)floor(p);
    int2 p1 = min(p0 + 1, int2((int)width - 1, (int)height - 1));
    float2 f = p - (float2)p0;
    float4 a = fetchTex(_TextureInput,int3(p0, 0));
    float4 b = fetchTex(_TextureInput,int3(p1.x, p0.y, 0));
    float4 c = fetchTex(_TextureInput,int3(p0.x, p1.y, 0));
    float4 d = fetchTex(_TextureInput,int3(p1, 0));
    return lerp(lerp(a, b, f.x), lerp(c, d, f.x), f.y);
}

float4 EvalGradient(float2 uv)
{
    float radians = _NodeSizeParams.z * 0.017453292519943295;
    float2 direction = float2(cos(radians), sin(radians));
    float2 p = uv + _NodeOffsetScale.xy;
    float t = dot(p, direction);
    float frequency = max(0.001, _NodeOffsetScale.z);
    t = SmoothStep01(frac(t * frequency));
    return lerp(_NodeColorA, _NodeColorB, t);
}

float4 EvalNoise(float2 uv, int baseSeed)
{
    float fx = max(0.001, abs(_NodeOffsetScale.z));
    float fy = max(0.001, abs(_NodeOffsetScale.w));
    int octaves = clamp((int)round(_NodeFlagParams.z), 1, 10);
    int seed = baseSeed + (int)round(_NodeFlagParams.w);
    float amplitude = 1.0;
    float frequency = 1.0;
    float total = 0.0;
    float norm = 0.0;

    [loop]
    for (int i = 0; i < 10; i++)
    {
        if (i >= octaves)
        {
            break;
        }

        float octaveWeight = TexGenOctaveBandWeight(max(fx, fy) * frequency);
        if (octaveWeight <= 0.0001)
        {
            break;
        }
        float n = ValueNoise(uv.x * fx * frequency + _NodeOffsetScale.x, uv.y * fy * frequency + _NodeOffsetScale.y, seed + i * 1013);
        if (_NodeBoolParams.y > 0.5)
        {
            n = abs(n * 2.0 - 1.0);
        }
        total += n * amplitude * octaveWeight;
        norm += amplitude * octaveWeight;
        amplitude *= 0.5;
        frequency *= 2.0;
    }

    float value = norm > 0.0 ? total / norm : 0.5;
    value = ApplyContrast(value, _NodeAdjustParams.x, _NodeAdjustParams.y);
    value = saturate(value * max(0.0, _NodeSizeParams.w));
    return lerp(_NodeColorA, _NodeColorB, value);
}

float4 EvalPerlinNoise(float2 uv, int baseSeed, bool ridged)
{
    float2 frequencyBase = max(abs(_NodeOffsetScale.zw), float2(0.001, 0.001));
    int octaves = clamp((int)round(_NodeFlagParams.z), 1, 10);
    int seed = baseSeed + (int)round(_NodeFlagParams.w);
    float amplitude = 1.0;
    float frequency = 1.0;
    float total = 0.0;
    float norm = 0.0;

    [loop]
    for (int i = 0; i < 10; i++)
    {
        if (i >= octaves)
        {
            break;
        }

        float octaveWeight = TexGenOctaveBandWeight(max(frequencyBase.x, frequencyBase.y) * frequency);
        if (octaveWeight <= 0.0001)
        {
            break;
        }
        float2 samplePosition = uv * frequencyBase * frequency + _NodeOffsetScale.xy;
        float n = GradientNoise(samplePosition, seed + i * 1013);
        if (ridged)
        {
            n = 1.0 - abs(n * 2.0 - 1.0);
            n *= n;
        }
        total += n * amplitude * octaveWeight;
        norm += amplitude * octaveWeight;
        amplitude *= 0.5;
        frequency *= 2.0;
    }

    float value = norm > 0.0 ? total / norm : 0.5;
    value = ApplyContrast(value, _NodeAdjustParams.x, _NodeAdjustParams.y);
    value = saturate(value * max(0.0, _NodeSizeParams.w));
    return lerp(_NodeColorA, _NodeColorB, value);
}

float4 EvalCell(float2 uv, int baseSeed)
{
    float fx = max(1.0, abs(_NodeOffsetScale.z));
    float fy = max(1.0, abs(_NodeOffsetScale.w));
    float x = uv.x * fx + _NodeOffsetScale.x;
    float y = uv.y * fy + _NodeOffsetScale.y;
    int cx = (int)floor(x);
    int cy = (int)floor(y);
    float best = 999999.0;
    float second = 999999.0;
    int seed = baseSeed + (int)round(_NodeFlagParams.w);

    [unroll]
    for (int oy = -1; oy <= 1; oy++)
    {
        [unroll]
        for (int ox = -1; ox <= 1; ox++)
        {
            int gx = cx + ox;
            int gy = cy + oy;
            float2 random = Hash22(gx, gy, seed);
            float2 featurePoint = float2((float)gx, (float)gy) + random;
            float2 delta = featurePoint - float2(x, y);
            float distanceSquared = dot(delta, delta);
            if (distanceSquared < best)
            {
                second = best;
                best = distanceSquared;
            }
            else if (distanceSquared < second)
            {
                second = distanceSquared;
            }
        }
    }

    float d1 = sqrt(best);
    float d2 = sqrt(second);
    float value = _NodeBoolParams.z > 0.5
        ? saturate((d2 - d1) / max(0.0001, d2 + d1))
        : saturate(d1);
    value = pow(saturate(value), max(0.05, _NodeMiscParams.y));
    value = ApplyContrast(value, _NodeAdjustParams.x, _NodeAdjustParams.y);
    return lerp(_NodeColorA, _NodeColorB, value);
}

float4 EvalVoronoiAdvanced(float2 uv, int baseSeed)
{
    float2 frequency = max(abs(_NodeOffsetScale.zw), float2(1.0, 1.0));
    float2 samplePosition = uv * frequency + _NodeOffsetScale.xy;
    int2 cell = (int2)floor(samplePosition);
    float best = 999999.0;
    float second = 999999.0;
    float bestId = 0.0;
    int seed = baseSeed + (int)round(_NodeFlagParams.w);

    [unroll]
    for (int oy = -1; oy <= 1; oy++)
    {
        [unroll]
        for (int ox = -1; ox <= 1; ox++)
        {
            int2 neighbor = cell + int2(ox, oy);
            float2 random = Hash22(neighbor.x, neighbor.y, seed);
            float2 feature = (float2)neighbor + random;
            float2 delta = feature - samplePosition;
            float distanceSquared = dot(delta, delta);
            if (distanceSquared < best)
            {
                second = best;
                best = distanceSquared;
                bestId = Hash01(neighbor.x, neighbor.y, seed + 314159);
            }
            else if (distanceSquared < second)
            {
                second = distanceSquared;
            }
        }
    }

    float f1 = sqrt(best);
    float f2 = sqrt(second);
    int mode = (int)round(_NodeEnumParams.z);
    float value = mode == 1 ? f2
        : mode == 2 ? f2 - f1
        : mode == 3 ? saturate((f2 - f1) * 2.0)
        : mode == 4 ? bestId
        : f1;
    value = ApplyContrast(saturate(value), _NodeAdjustParams.x, _NodeAdjustParams.y);
    return lerp(_NodeColorA, _NodeColorB, value);
}

float4 EvalBricks(float2 uv, int baseSeed)
{
    float tilesX = max(1.0, abs(_NodeOffsetScale.z));
    float tilesY = max(1.0, abs(_NodeOffsetScale.w));
    float y = uv.y * tilesY + _NodeOffsetScale.y;
    int row = (int)floor(y);
    float stagger = ((row & 1) == 0) ? 0.0 : 0.5;
    float x = uv.x * tilesX + stagger + _NodeOffsetScale.x;
    int column = (int)floor(x);
    float localX = frac(x);
    float localY = frac(y);
    float mortar = clamp(_NodeMiscParams.z, 0.001, 0.45);
    float edgeX = min(localX, 1.0 - localX);
    float edgeY = min(localY, 1.0 - localY);
    float mortarMask = SmoothStep01(saturate(min(edgeX / mortar, edgeY / mortar)));
    float random = Hash01(column, row, baseSeed + (int)round(_NodeFlagParams.w));
    random = lerp(random, SmoothStep01(random), saturate(_NodeMiscParams.w));
    float4 brick = lerp(_NodeColorA, _NodeColorB, random);
    return lerp(_NodeColorC, brick, mortarMask);
}

float4 EvalGlowRect(float2 uv)
{
    float2 center = abs(_NodeOffsetScale.x) < 0.000001 && abs(_NodeOffsetScale.y) < 0.000001
        ? float2(0.5, 0.5)
        : _NodeOffsetScale.xy;
    float2 p = uv - center;
    float radians = -_NodeSizeParams.z * 0.017453292519943295;
    float cosine = cos(radians);
    float sine = sin(radians);
    float2 q = float2(p.x * cosine - p.y * sine, p.x * sine + p.y * cosine);
    float2 halfSize = max(float2(0.001, 0.001), _NodeSizeParams.xy);
    float distance = length(max(abs(q) - halfSize, 0.0));
    float glow = 1.0 - saturate(distance / max(0.0001, _NodeMiscParams.z));
    glow = pow(glow, max(0.05, _NodeMiscParams.y));
    glow *= max(0.0, _NodeSizeParams.w);
    float4 result = lerp(_NodeColorB, _NodeColorA, saturate(glow));
    result.a = saturate(glow);
    return result;
}

float4 EvalShape(float2 uv)
{
    float2 center = _NodeOffsetScale.xy;
    float2 p = uv - center;
    float radians = -_NodeSizeParams.z * 0.017453292519943295;
    float cosine = cos(radians);
    float sine = sin(radians);
    p = float2(p.x * cosine - p.y * sine, p.x * sine + p.y * cosine);
    float2 halfSize = max(_NodeSizeParams.xy, float2(0.0001, 0.0001));
    int shape = (int)round(_NodeEnumParams.y);
    float distanceValue;

    if (shape == 2)
    {
        distanceValue = length(p) - halfSize.x;
    }
    else if (shape == 3)
    {
        distanceValue = length(p / halfSize) - 1.0;
    }
    else if (shape == 4)
    {
        float2 q = abs(p);
        float halfSegment = max(0.0, halfSize.x - halfSize.y);
        q.x -= min(q.x, halfSegment);
        distanceValue = length(q) - halfSize.y;
    }
    else if (shape == 5)
    {
        float2 q = p / halfSize;
        distanceValue = max(abs(q.x) * 0.8660254 + q.y * 0.5, -q.y) - 0.5;
    }
    else if (shape == 6)
    {
        float outer = length(p) - halfSize.x;
        float inner = (halfSize.x - max(0.0001, _NodeMiscParams.z)) - length(p);
        distanceValue = max(outer, inner);
    }
    else if (shape == 7)
    {
        float angle = atan2(p.y, p.x);
        float radius = length(p);
        float spikes = max(3.0, round(max(3.0, _NodeValueParams.x)));
        float starRadius = lerp(halfSize.x, halfSize.y, 0.5 + 0.5 * cos(angle * spikes));
        distanceValue = radius - starRadius;
    }
    else
    {
        float radius = shape == 1 ? max(0.0, _NodeMiscParams.z) : 0.0;
        float2 q = abs(p) - max(halfSize - radius, 0.0);
        distanceValue = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
    }

    float feather = TexGenBandLimitedSoftness(_NodeMiscParams.y, 1.0);
    float mask = 1.0 - smoothstep(-feather, feather, distanceValue);
    return lerp(_NodeColorB, _NodeColorA, mask);
}

float4 EvalGrid(float2 uv)
{
    float2 cells = max(abs(_NodeOffsetScale.zw), float2(1.0, 1.0));
    float2 local = frac(uv * cells + _NodeOffsetScale.xy);
    float2 edge = min(local, 1.0 - local);
    float thickness = clamp(_NodeMiscParams.z, 0.0001, 0.49);
    float softness = TexGenBandLimitedSoftness(_NodeMiscParams.y, max(cells.x, cells.y));
    float lineMask = 1.0 - smoothstep(thickness, thickness + softness, min(edge.x, edge.y));
    return lerp(_NodeColorB, _NodeColorA, lineMask);
}

float4 EvalStripes(float2 uv)
{
    float radians = _NodeSizeParams.z * 0.017453292519943295;
    float2 direction = float2(cos(radians), sin(radians));
    float frequency = max(0.001, abs(_NodeOffsetScale.z));
    float phase = dot(uv + _NodeOffsetScale.xy, direction) * frequency;
    float local = frac(phase);
    float threshold = saturate(_NodeMiscParams.x);
    float softness = TexGenBandLimitedSoftness(_NodeMiscParams.y, frequency);
    float centeredPhase = abs(frac(local - threshold * 0.5 + 0.5) - 0.5);
    float mask = 1.0 - smoothstep(threshold * 0.5 - softness, threshold * 0.5 + softness, centeredPhase);
    float unresolved = saturate((frequency / TexGenMipResolution() - 0.5) * 2.0);
    mask = lerp(mask, threshold, unresolved);
    return lerp(_NodeColorB, _NodeColorA, mask);
}

float4 EvalHexagons(float2 uv)
{
    float2 scale = max(abs(_NodeOffsetScale.zw), float2(1.0, 1.0));
    float2 p = (uv + _NodeOffsetScale.xy) * scale;
    p.x *= 1.15470053838;
    float row = floor(p.y);
    p.x += fmod(abs(row), 2.0) * 0.5;
    float2 local = frac(p) - 0.5;
    local.x *= 0.8660254;
    float distanceValue = max(abs(local.x) * 0.8660254 + abs(local.y) * 0.5, abs(local.y)) - 0.25;
    float border = max(0.0001, _NodeMiscParams.z);
    float softness = TexGenBandLimitedSoftness(_NodeMiscParams.y, max(scale.x, scale.y));
    float mask = 1.0 - smoothstep(-border, -border + softness, distanceValue);
    return lerp(_NodeColorB, _NodeColorA, mask);
}

float4 EvalColorAdjust(float4 inputColor)
{
    float gamma = max(0.01, _NodeAdjustParams.w);
    float3 rgb = pow(saturate(inputColor.rgb), gamma);
    rgb.r = ApplyContrast(rgb.r, _NodeAdjustParams.x, _NodeAdjustParams.y);
    rgb.g = ApplyContrast(rgb.g, _NodeAdjustParams.x, _NodeAdjustParams.y);
    rgb.b = ApplyContrast(rgb.b, _NodeAdjustParams.x, _NodeAdjustParams.y);
    float luminance = dot(rgb, float3(0.2126, 0.7152, 0.0722));
    rgb = lerp(luminance.xxx, rgb, max(0.0, _NodeAdjustParams.z));
    return saturate(float4(rgb, inputColor.a));
}

float4 EvalMath(float4 a, float4 b)
{
    int operation = (int)round(_NodeEnumParams.x);
    float4 result = a * b;
    if (operation == 0) result = a + b;
    else if (operation == 1) result = a - b;
    else if (operation == 2) result = a * b;
    else if (operation == 3) result = a / max(abs(b), 0.000001);
    else if (operation == 4) result = pow(max(a, 0.000001), b);
    else if (operation == 5) result = fmod(a, max(abs(b), 0.000001));
    else if (operation == 6) result = min(a, b);
    else if (operation == 7) result = max(a, b);
    else if (operation == 8) result = (a + b) * 0.5;
    else if (operation == 9) result = abs(a - b);
    return result;
}

float4 EvalNormalBlend(float4 aColor, float4 bColor, float mask)
{
    float3 a = DecodeNormal(aColor.rgb);
    float3 b = DecodeNormal(bColor.rgb);
    int mode = (int)round(_NodeEnumParams.w);
    float3 blended;
    if (mode == 1)
    {
        blended = float3(a.xy + b.xy, a.z * b.z);
    }
    else if (mode == 2)
    {
        blended = float3(a.xy + b.xy, a.z);
    }
    else if (mode == 3)
    {
        blended = lerp(a, b, saturate(_NodeMiscParams.w));
    }
    else
    {
        float3 t = a + float3(0.0, 0.0, 1.0);
        float3 u = float3(-b.x, -b.y, b.z);
        blended = t * dot(t, u) / max(0.0001, t.z) - u;
    }

    float amount = saturate(_NodeMiscParams.w) * saturate(mask);
    float3 safeBlend = dot(blended, blended) > 0.000001 ? normalize(blended) : a;
    return EncodeNormal(lerp(a, safeBlend, amount));
}

float2 RotateCenteredUv(float2 uv, float angleDegrees)
{
    float2 p = uv - float2(0.5, 0.5);
    float radians = angleDegrees * 0.017453292519943295;
    float cosine = cos(radians);
    float sine = sin(radians);
    return float2(p.x * cosine - p.y * sine, p.x * sine + p.y * cosine) + float2(0.5, 0.5);
}

float4 EvalSciFiPanel(float2 uv, int baseSeed)
{
    float2 cells = max(abs(_NodeOffsetScale.zw), float2(1.0, 1.0));
    float2 p = uv * cells + _NodeOffsetScale.xy;
    int2 cellId = (int2)floor(p);
    float2 local = frac(p);
    float edgeDistance = min(min(local.x, 1.0 - local.x), min(local.y, 1.0 - local.y));
    float seamWidth = clamp(_NodeMiscParams.z, 0.002, 0.35);
    float softness = TexGenBandLimitedSoftness(_NodeMiscParams.y, max(cells.x, cells.y));
    float seamMask = 1.0 - smoothstep(seamWidth, seamWidth + softness, edgeDistance);
    int seed = baseSeed + (int)round(_NodeFlagParams.w);
    float randomValue = Hash01(cellId.x, cellId.y, seed);
    float insetSeed = Hash01(cellId.x, cellId.y, seed + 4177);
    float2 centered = local - 0.5;
    float insetDistance = max(abs(centered.x) - (0.18 + insetSeed * 0.10), abs(centered.y) - (0.10 + randomValue * 0.08));
    float insetMask = 1.0 - smoothstep(-softness, softness, insetDistance);
    float panelValue = (1.0 - seamMask) * lerp(0.55, 1.0, randomValue);
    panelValue = lerp(panelValue, panelValue * 0.45, insetMask * saturate(_NodeAdjustParams.x));
    panelValue = saturate(panelValue * max(0.0, _NodeSizeParams.w));
    return float4(panelValue, panelValue, panelValue, 1.0);
}

float4 EvalRivets(float2 uv, int baseSeed, float placementMask)
{
    float2 cells = max(abs(_NodeOffsetScale.zw), float2(1.0, 1.0));
    float2 p = uv * cells + _NodeOffsetScale.xy;
    int2 cellId = (int2)floor(p);
    float2 local = frac(p) - 0.5;
    int seed = baseSeed + (int)round(_NodeFlagParams.w);
    float2 jitter = (float2(Hash01(cellId.x, cellId.y, seed), Hash01(cellId.x, cellId.y, seed + 7919)) - 0.5) * 0.18;
    float radialDistance = length(local - jitter);
    float rivetRadius = clamp(_NodeMiscParams.z, 0.01, 0.45);
    float softness = TexGenBandLimitedSoftness(_NodeMiscParams.y, max(cells.x, cells.y));
    float rivetMask = 1.0 - smoothstep(rivetRadius, rivetRadius + softness, radialDistance);
    rivetMask = pow(saturate(rivetMask), max(0.05, _NodeAdjustParams.x));
    float value = saturate(rivetMask * placementMask * max(0.0, _NodeSizeParams.w));
    return float4(value, value, value, 1.0);
}

float4 EvalVent(float2 uv)
{
    float2 rotatedUv = RotateCenteredUv(uv + _NodeOffsetScale.xy, _NodeSizeParams.z);
    float2 cells = max(abs(_NodeOffsetScale.zw), float2(1.0, 1.0));
    float2 local = frac(rotatedUv * cells) - 0.5;
    float2 halfSize = clamp(_NodeSizeParams.xy, float2(0.02, 0.02), float2(0.49, 0.49));
    float cornerRadius = clamp(_NodeMiscParams.z, 0.0, min(halfSize.x, halfSize.y));
    float2 q = abs(local) - max(halfSize - cornerRadius, float2(0.0, 0.0));
    float slotDistance = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - cornerRadius;
    float softness = TexGenBandLimitedSoftness(_NodeMiscParams.y, max(cells.x, cells.y));
    float slotMask = 1.0 - smoothstep(-softness, softness, slotDistance);
    float value = saturate((1.0 - slotMask) * max(0.0, _NodeSizeParams.w));
    return float4(value, value, value, 1.0);
}

float4 EvalScratches(float2 uv, int baseSeed, float coverageMask)
{
    float2 p = RotateCenteredUv(uv + _NodeOffsetScale.xy, _NodeSizeParams.z);
    float density = max(1.0, abs(_NodeOffsetScale.w));
    float alongFrequency = max(1.0, abs(_NodeOffsetScale.z));
    float width = clamp(_NodeMiscParams.z, 0.001, 0.2);
    float maxFrequency = max(density, alongFrequency);
    float softness = TexGenBandLimitedSoftness(_NodeMiscParams.y, maxFrequency);
    float scratchMask = 0.0;
    int seed = baseSeed + (int)round(_NodeFlagParams.w);
    [unroll]
    for (int layerIndex = 0; layerIndex < 3; layerIndex++)
    {
        float layerY = p.y * density + (float)layerIndex * 0.371;
        int rowId = (int)floor(layerY);
        float rowLocal = frac(layerY) - 0.5;
        float rowShift = Hash01(rowId, layerIndex, seed + layerIndex * 1013) - 0.5;
        float strokeDistance = abs(rowLocal - rowShift * 0.55);
        float segmentPosition = p.x * alongFrequency + Hash01(rowId, layerIndex, seed + 1931) * alongFrequency;
        int segmentId = (int)floor(segmentPosition);
        float segmentLocal = frac(segmentPosition);
        float segmentLength = clamp(_NodeSizeParams.x * lerp(0.45, 1.0, Hash01(segmentId, rowId, seed + 3571)), 0.03, 0.98);
        float segmentSoftness = TexGenBandLimitedSoftness(0.0001, alongFrequency);
        float centeredSegment = abs(frac(segmentLocal - segmentLength * 0.5 + 0.5) - 0.5);
        float activeMask = 1.0 - smoothstep(
            segmentLength * 0.5 - segmentSoftness,
            segmentLength * 0.5 + segmentSoftness,
            centeredSegment);
        activeMask *= Hash01(segmentId, rowId, seed + 4919) >= saturate(1.0 - _NodeSizeParams.y) ? 1.0 : 0.0;
        float strokeMask = 1.0 - smoothstep(width, width + softness, strokeDistance);
        scratchMask = max(scratchMask, strokeMask * activeMask);
    }
    scratchMask = pow(saturate(scratchMask), max(0.05, _NodeAdjustParams.x));
    float value = saturate(scratchMask * coverageMask * max(0.0, _NodeSizeParams.w));
    return float4(value, value, value, 1.0);
}

float4 EvalCracks(float2 uv, int baseSeed)
{
    float2 frequency = max(abs(_NodeOffsetScale.zw), float2(1.0, 1.0));
    float2 samplePosition = uv * frequency + _NodeOffsetScale.xy;
    int2 cellId = (int2)floor(samplePosition);
    float bestDistance = 999999.0;
    float secondDistance = 999999.0;
    int seed = baseSeed + (int)round(_NodeFlagParams.w);
    [unroll]
    for (int oy = -1; oy <= 1; oy++)
    {
        [unroll]
        for (int ox = -1; ox <= 1; ox++)
        {
            int2 neighbor = cellId + int2(ox, oy);
            float2 feature = (float2)neighbor + float2(Hash01(neighbor.x, neighbor.y, seed), Hash01(neighbor.x, neighbor.y, seed + 92821));
            float distanceSquared = dot(feature - samplePosition, feature - samplePosition);
            if (distanceSquared < bestDistance)
            {
                secondDistance = bestDistance;
                bestDistance = distanceSquared;
            }
            else if (distanceSquared < secondDistance)
            {
                secondDistance = distanceSquared;
            }
        }
    }
    float edgeDistance = sqrt(secondDistance) - sqrt(bestDistance);
    float width = clamp(_NodeMiscParams.z, 0.001, 0.45);
    float softness = TexGenBandLimitedSoftness(_NodeMiscParams.y, max(frequency.x, frequency.y));
    float crackMask = 1.0 - smoothstep(width, width + softness, edgeDistance);
    float breakup = lerp(0.55, 1.0, ValueNoise(samplePosition.x * 2.3, samplePosition.y * 2.3, seed + 17011));
    crackMask = pow(saturate(crackMask * breakup), max(0.05, _NodeAdjustParams.x));
    float value = saturate(crackMask * max(0.0, _NodeSizeParams.w));
    return float4(value, value, value, 1.0);
}

float4 EvalLeaks(float2 uv, int baseSeed)
{
    float2 p = RotateCenteredUv(uv + _NodeOffsetScale.xy, _NodeSizeParams.z);
    float columns = max(1.0, abs(_NodeOffsetScale.z));
    float verticalFrequency = max(1.0, abs(_NodeOffsetScale.w));
    float columnPosition = p.x * columns;
    int columnId = (int)floor(columnPosition);
    float localX = frac(columnPosition) - 0.5;
    int seed = baseSeed + (int)round(_NodeFlagParams.w);
    float centerShift = (Hash01(columnId, 0, seed) - 0.5) * 0.65;
    float width = clamp(_NodeMiscParams.z * lerp(0.45, 1.35, Hash01(columnId, 1, seed)), 0.002, 0.45);
    float softness = TexGenBandLimitedSoftness(_NodeMiscParams.y, max(columns, verticalFrequency));
    float horizontalMask = 1.0 - smoothstep(width, width + softness, abs(localX - centerShift));
    float phase = frac(p.y * verticalFrequency + Hash01(columnId, 2, seed));
    float streakLength = clamp(_NodeSizeParams.x * lerp(0.35, 1.0, Hash01(columnId, 3, seed)), 0.02, 0.98);
    float tailMask = 1.0 - smoothstep(streakLength, min(1.0, streakLength + max(0.001, softness * 4.0)), phase);
    float breakup = lerp(0.35, 1.0, ValueNoise((float)columnId * 0.73, p.y * verticalFrequency * 2.7, seed + 6131));
    float value = saturate(horizontalMask * tailMask * breakup * max(0.0, _NodeSizeParams.w));
    return float4(value, value, value, 1.0);
}

float4 EvalCircuitTraces(float2 uv, int baseSeed)
{
    float2 cells = max(abs(_NodeOffsetScale.zw), float2(1.0, 1.0));
    float2 p = uv * cells + _NodeOffsetScale.xy;
    int2 cellId = (int2)floor(p);
    float2 local = frac(p) - 0.5;
    int seed = baseSeed + (int)round(_NodeFlagParams.w);
    float selector = Hash01(cellId.x, cellId.y, seed);
    float width = clamp(_NodeMiscParams.z, 0.002, 0.22);
    float softness = TexGenBandLimitedSoftness(_NodeMiscParams.y, max(cells.x, cells.y));
    float horizontalMask = 1.0 - smoothstep(width, width + softness, abs(local.y));
    float verticalMask = 1.0 - smoothstep(width, width + softness, abs(local.x));
    float traceMask = selector < 0.34 ? horizontalMask : selector < 0.68 ? verticalMask : max(horizontalMask, verticalMask);
    float2 padCenter = float2(selector < 0.5 ? -0.32 : 0.32, Hash01(cellId.x, cellId.y, seed + 4111) < 0.5 ? -0.32 : 0.32);
    float padRadius = clamp(width * 2.5, 0.03, 0.28);
    float padMask = 1.0 - smoothstep(padRadius, padRadius + softness, length(local - padCenter));
    float occupancy = Hash01(cellId.x, cellId.y, seed + 7993) >= saturate(_NodeAdjustParams.x) ? 1.0 : 0.0;
    float value = saturate(max(traceMask, padMask) * occupancy * max(0.0, _NodeSizeParams.w));
    return float4(value, value, value, 1.0);
}

float4 EvalEmissiveStrips(float2 uv, int baseSeed)
{
    float2 p = RotateCenteredUv(uv + _NodeOffsetScale.xy, _NodeSizeParams.z);
    float2 cells = max(abs(_NodeOffsetScale.zw), float2(1.0, 1.0));
    float2 cellPosition = p * cells;
    int2 cellId = (int2)floor(cellPosition);
    float2 local = frac(cellPosition) - 0.5;
    float2 halfSize = clamp(_NodeSizeParams.xy * 0.5, float2(0.01, 0.01), float2(0.49, 0.49));
    float2 d = abs(local) - halfSize;
    float shapeDistance = length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
    float glowRadius = max(_NodeMiscParams.z, TexGenBandLimitedSoftness(0.0001, max(cells.x, cells.y)));
    float glowMask = 1.0 - saturate(shapeDistance / glowRadius);
    glowMask = pow(saturate(glowMask), max(0.05, _NodeMiscParams.y));
    int seed = baseSeed + (int)round(_NodeFlagParams.w);
    float activeMask = Hash01(cellId.x, cellId.y, seed) >= saturate(_NodeMiscParams.x) ? 1.0 : 0.0;
    float amount = saturate(glowMask * activeMask * max(0.0, _NodeSizeParams.w));
    float4 colorValue = lerp(_NodeColorB, _NodeColorA, amount);
    colorValue.a = amount;
    return colorValue;
}

float4 EvalAlienGrowth(float2 uv, int baseSeed, float invasionMask)
{
    float2 p = uv * max(abs(_NodeOffsetScale.zw), float2(0.001, 0.001)) + _NodeOffsetScale.xy;
    int octaveCount = clamp((int)round(_NodeFlagParams.z), 1, 8);
    int seed = baseSeed + (int)round(_NodeFlagParams.w);
    float amplitude = 1.0;
    float frequency = 1.0;
    float total = 0.0;
    float norm = 0.0;
    [loop]
    for (int octaveIndex = 0; octaveIndex < 8; octaveIndex++)
    {
        if (octaveIndex >= octaveCount) break;
        float octaveWeight = TexGenOctaveBandWeight(max(abs(_NodeOffsetScale.z), abs(_NodeOffsetScale.w)) * frequency);
        if (octaveWeight <= 0.0001) break;
        float noiseValue = ValueNoise(p.x * frequency, p.y * frequency, seed + octaveIndex * 1013);
        float ridgedValue = 1.0 - abs(noiseValue * 2.0 - 1.0);
        ridgedValue *= ridgedValue;
        total += ridgedValue * amplitude * octaveWeight;
        norm += amplitude * octaveWeight;
        amplitude *= 0.55;
        frequency *= 2.05;
    }
    float growthField = norm > 0.0 ? total / norm : 0.5;
    float veinPattern = abs(sin((p.x + ValueNoise(p.x, p.y, seed + 1709) * 1.7) * 2.4) * cos((p.y - ValueNoise(p.y, p.x, seed + 2719) * 1.3) * 2.1));
    growthField = saturate(growthField * 0.72 + (1.0 - veinPattern) * saturate(_NodeMiscParams.z) * 1.8);
    float softness = TexGenBandLimitedSoftness(
        _NodeMiscParams.y,
        max(abs(_NodeOffsetScale.z), abs(_NodeOffsetScale.w)));
    float growthMask = smoothstep(_NodeMiscParams.x - softness, _NodeMiscParams.x + softness, growthField);
    growthMask = pow(saturate(growthMask), max(0.05, _NodeAdjustParams.x));
    float value = saturate(growthMask * invasionMask * max(0.0, _NodeSizeParams.w));
    return float4(value, value, value, 1.0);
}


float4 EvalRandomScatter(float2 uv, int baseSeed, float coverageMask)
{
    float2 cells = max(abs(_NodeOffsetScale.zw), float2(1.0, 1.0));
    float2 p = uv * cells + _NodeOffsetScale.xy;
    int2 baseCell = (int2)floor(p);
    int seedValue = baseSeed + (int)round(_NodeFlagParams.w);
    float bestValue = 0.0;
    [unroll]
    for (int oy = -1; oy <= 1; oy++)
    {
        [unroll]
        for (int ox = -1; ox <= 1; ox++)
        {
            int2 cellId = baseCell + int2(ox, oy);
            if (Hash01(cellId.x, cellId.y, seedValue + 811) < saturate(_NodeMiscParams.x)) continue;
            float2 jitter = (Hash22(cellId.x, cellId.y, seedValue) - 0.5) * saturate(_NodeSizeParams.y);
            float2 centerValue = (float2)cellId + 0.5 + jitter;
            float variation = lerp(0.35, 1.0, Hash01(cellId.x, cellId.y, seedValue + 3571));
            float radiusValue = max(0.001, _NodeMiscParams.z * variation);
            float distanceValue = length(p - centerValue);
            float softness = TexGenBandLimitedSoftness(_NodeMiscParams.y, max(cells.x, cells.y));
            float shapeValue = 1.0 - smoothstep(radiusValue, radiusValue + softness, distanceValue);
            bestValue = max(bestValue, shapeValue);
        }
    }
    float value = saturate(bestValue * coverageMask * max(0.0, _NodeSizeParams.w));
    return float4(value, value, value, 1.0);
}

float4 EvalColorToMask(float4 sourceColor)
{
    float distanceValue = length(sourceColor.rgb - _NodeColorA.rgb);
    float tolerance = max(0.0, _NodeMiscParams.x);
    float softness = max(0.0001, _NodeMiscParams.y);
    float value = 1.0 - smoothstep(tolerance, tolerance + softness, distanceValue);
    return float4(value, value, value, 1.0);
}

float EvalCubicCurveChannel(float value)
{
    float t = saturate(value);
    float inv = 1.0 - t;
    return saturate(inv * inv * inv * _NodeValueParams.x
        + 3.0 * inv * inv * t * _NodeValueParams.y
        + 3.0 * inv * t * t * _NodeValueParams.z
        + t * t * t * _NodeValueParams.w);
}

float4 EvalCurve(float4 sourceColor)
{
    return float4(
        EvalCubicCurveChannel(sourceColor.r),
        EvalCubicCurveChannel(sourceColor.g),
        EvalCubicCurveChannel(sourceColor.b),
        sourceColor.a);
}

float4 EvalPaletteRamp16Node(float4 sourceColor, float4 regionVariation)
{
    float value = saturate(Luma(sourceColor));
    if (_NodeInputFlags.y > 0.5)
    {
        value = saturate(value + (Luma(regionVariation) - 0.5) * max(0.0, _NodeSizeParams.w));
    }

    int count = clamp((int)round(_NodeListCounts.x), 0, 16);
    if (count <= 0)
    {
        return lerp(_NodeColorA, _NodeColorB, value);
    }
    if (count == 1)
    {
        return param(24+(0));
    }

    float previousPosition = saturate(param(40+(0)).x);
    if (value <= previousPosition)
    {
        return param(24+(0));
    }

    [loop]
    for (int i = 1; i < 16; i++)
    {
        if (i >= count) break;
        float position = saturate(param(40+(i)).x);
        if (value <= position || i == count - 1)
        {
            float t = saturate((value - previousPosition) / max(0.000001, position - previousPosition));
            float smoothT = SmoothStep01(t);
            float hardT = t >= 0.5 ? 1.0 : 0.0;
            t = lerp(hardT, smoothT, saturate(_NodeMiscParams.y));
            return lerp(param(24+(i - 1)), param(24+(i)), t);
        }
        previousPosition = position;
    }

    return param(24+(count - 1));
}

float4 EvalHistogramRemapNode(float4 sourceColor, float4 regionVariation)
{
    float quantile = saturate(Luma(sourceColor));
    if (_NodeInputFlags.y > 0.5)
    {
        quantile = saturate(quantile + (Luma(regionVariation) - 0.5) * max(0.0, _NodeSizeParams.w));
    }

    int count = clamp((int)round(_NodeListCounts.z), 0, 16);
    if (count <= 0)
    {
        return sourceColor;
    }

    float total = 0.0;
    [loop]
    for (int i = 0; i < 16; i++)
    {
        if (i >= count) break;
        total += max(0.0, param(40+(i)).y);
    }
    if (total <= 0.000001)
    {
        return sourceColor;
    }

    float target = quantile * total;
    float accumulated = 0.0;
    float remapped = quantile;
    [loop]
    for (int j = 0; j < 16; j++)
    {
        if (j >= count) break;
        float weight = max(0.0, param(40+(j)).y);
        if (target <= accumulated + weight || j == count - 1)
        {
            float local = weight > 0.000001 ? saturate((target - accumulated) / weight) : 0.0;
            remapped = (j + local) / max(1.0, (float)count);
            break;
        }
        accumulated += weight;
    }

    float sourceLuma = max(0.000001, Luma(sourceColor));
    float ratio = remapped / sourceLuma;
    float4 remappedColor = float4(sourceColor.rgb * ratio, sourceColor.a);
    return lerp(sourceColor, remappedColor, saturate(_NodeMiscParams.w));
}

float4 EvalMaterialLayerNode(float4 selectedBase, float4 selectedTop, uint2 pixel, int physicalSize, int outputSelector)
{
    bool hasBase = _NodeInputFlags.x > 0.5;
    bool hasTop = _NodeInputFlags.y > 0.5;
    bool hasBaseHeight = _NodeInputFlags.w > 0.5;
    bool hasTopHeight = _NodeAdvancedInputFlags.x > 0.5;
    bool hasLayerMask = _NodeAdvancedInputFlags.y > 0.5;

    float4 baseValue;
    float4 topValue;
    if (outputSelector == 2)
    {
        baseValue = hasBase ? selectedBase : _NodeValueParams.xxxx;
        topValue = hasTop ? selectedTop : _NodeValueParams.yyyy;
    }
    else if (outputSelector == 3)
    {
        baseValue = hasBase ? selectedBase : float4(0.5, 0.5, 1.0, 1.0);
        topValue = hasTop ? selectedTop : float4(0.5, 0.5, 1.0, 1.0);
    }
    else if (outputSelector == 4)
    {
        baseValue = hasBase ? selectedBase : _NodeValueParams.zzzz;
        topValue = hasTop ? selectedTop : _NodeValueParams.wwww;
    }
    else if (outputSelector == 5)
    {
        baseValue = hasBase ? selectedBase : _NodeVectorValue.xxxx;
        topValue = hasTop ? selectedTop : _NodeVectorValue.yyyy;
    }
    else if (outputSelector == 6)
    {
        baseValue = hasBase ? selectedBase : _NodeVectorValue.zzzz;
        topValue = hasTop ? selectedTop : _NodeVectorValue.wwww;
    }
    else
    {
        baseValue = hasBase ? selectedBase : _NodeColorA;
        topValue = hasTop ? selectedTop : _NodeColorB;
    }

    float baseHeight = hasBaseHeight ? saturate(Luma(SampleInput(_InputC, int2(pixel), physicalSize))) : saturate(_NodeValueParams.x);
    float topHeight = hasTopHeight ? saturate(Luma(SampleInput(_InputD, int2(pixel), physicalSize))) : saturate(_NodeValueParams.y);
    float layerMask = hasLayerMask ? saturate(Luma(SampleInput(_InputE, int2(pixel), physicalSize))) : 1.0;
    float transition = max(0.0001, _NodeMiscParams.y);
    float heightSignal = layerMask + (topHeight - baseHeight) * max(0.0, _NodeAdjustParams.x) + _NodeMiscParams.x - 0.5;
    float weight = smoothstep(-transition, transition, heightSignal) * saturate(_NodeMiscParams.w);

    if (outputSelector == 3)
    {
        float3 baseNormal = DecodeNormal(baseValue.rgb);
        float3 topNormal = DecodeNormal(topValue.rgb);
        float3 blendedNormal = normalize(lerp(baseNormal, topNormal, weight));
        return EncodeNormal(blendedNormal);
    }
    if (outputSelector >= 2 && outputSelector <= 6)
    {
        float scalarValue = lerp(Luma(baseValue), Luma(topValue), weight);
        return float4(scalarValue.xxx, 1.0);
    }

    float4 result = Blend(baseValue, topValue, (int)round(_NodeFlagParams.x), weight);
    result.a = 1.0;
    return result;
}

float GetPackedNodeGlyphRow(int flatIndex)
{
    int vectorIndex = flatIndex >> 2;
    int component = flatIndex & 3;
    float4 packed = param(24+(vectorIndex));
    if (component == 0) return packed.x;
    if (component == 1) return packed.y;
    if (component == 2) return packed.z;
    return packed.w;
}

float DistanceToSegment2(float2 p, float2 a, float2 b)
{
    float2 ab = b - a;
    float denominator = max(0.000001, dot(ab, ab));
    float t = saturate(dot(p - a, ab) / denominator);
    return length(p - (a + ab * t));
}

float4 EvalChannelSplitNode(float4 sourceColor, int outputSelector)
{
    float value = sourceColor.r;
    if (outputSelector == 1) value = sourceColor.g;
    else if (outputSelector == 2) value = sourceColor.b;
    else if (outputSelector == 3) value = sourceColor.a;
    else if (outputSelector == 4) value = Luma(sourceColor);
    value = saturate(value);
    return float4(value.xxx, 1.0);
}

float4 EvalSplinePathNode(float2 uv, int outputSelector)
{
    int pointCount = clamp((int)round(_NodeListCounts.x), 0, 64);
    if (pointCount < 2)
    {
        return 0.0.xxxx;
    }

    bool closedPath = _NodeListCounts.y > 0.5;
    float2 p = RotateCenteredUv(uv - _NodeOffsetScale.xy, -_NodeSizeParams.z);
    p = float2((p.x - 0.5) / max(0.0001, _NodeOffsetScale.z) + 0.5, (p.y - 0.5) / max(0.0001, _NodeOffsetScale.w) + 0.5);
    float bestDistance = 1e9;
    float2 bestTangent = float2(1.0, 0.0);
    int segmentCount = closedPath ? pointCount : pointCount - 1;
    [loop]
    for (int segment = 0; segment < 64; segment++)
    {
        if (segment >= segmentCount) break;
        float2 a = param(24+(segment)).xy;
        int nextSegment = segment + 1;
        if (nextSegment >= pointCount) nextSegment = 0;
        float2 b = param(24+(nextSegment)).xy;
        for (int oy = -1; oy <= 1; oy++)
        {
            for (int ox = -1; ox <= 1; ox++)
            {
                float2 offset = float2((float)ox, (float)oy);
                float distanceValue = DistanceToSegment2(p, a + offset, b + offset);
                if (distanceValue < bestDistance)
                {
                    bestDistance = distanceValue;
                    float2 tangent = b - a;
                    bestTangent = dot(tangent, tangent) > 0.000001 ? normalize(tangent) : float2(1.0, 0.0);
                }
            }
        }
    }

    float radius = max(0.0001, _NodeMiscParams.z);
    float softness = max(0.0001, _NodeMiscParams.y);
    float mask = (1.0 - smoothstep(radius, radius + softness, bestDistance)) * max(0.0, _NodeSizeParams.w);
    if (outputSelector == 1)
    {
        float distanceMask = saturate(0.5 + (radius - bestDistance) / max(0.0001, radius * 2.0));
        return float4(distanceMask.xxx, 1.0);
    }
    if (outputSelector == 2)
    {
        return float4(bestTangent * 0.5 + 0.5, 0.0, 1.0);
    }
    return float4(mask.xxx, 1.0);
}

float4 EvalGlyphSdfNode(float2 uv)
{
    int glyphCount = clamp((int)round(_NodeListCounts.x), 1, 64);
    float2 p = RotateCenteredUv(uv - _NodeOffsetScale.xy, -_NodeSizeParams.z);
    float2 halfSize = max(float2(0.001, 0.001), _NodeSizeParams.xy * 0.5);
    float2 local = p - float2(0.5, 0.5);
    float2 normalized = float2(local.x / halfSize.x, local.y / halfSize.y) * 0.5 + 0.5;
    if (normalized.x < 0.0 || normalized.x > 1.0 || normalized.y < 0.0 || normalized.y > 1.0)
    {
        return _NodeColorB;
    }

    float glyphX = normalized.x * glyphCount;
    int glyphIndex = clamp((int)floor(glyphX), 0, glyphCount - 1);
    float withinGlyphX = frac(glyphX);
    float cellXFloat = withinGlyphX * 6.0 - 0.5;
    float cellYFloat = (1.0 - normalized.y) * 8.0 - 0.5;
    int cellX = (int)floor(cellXFloat);
    int cellY = (int)floor(cellYFloat);
    if (cellX < 0 || cellX >= 5 || cellY < 0 || cellY >= 7)
    {
        return _NodeColorB;
    }

    float rowMask = GetPackedNodeGlyphRow(glyphIndex * 7 + cellY);
    float bit = fmod(floor(rowMask / exp2((float)cellX)), 2.0);
    if (bit < 0.5)
    {
        return _NodeColorB;
    }

    float fx = frac(cellXFloat) - 0.5;
    float fy = frac(cellYFloat) - 0.5;
    float edgeDistance = max(abs(fx), abs(fy)) - 0.5;
    float softness = max(0.0001, _NodeMiscParams.y * 12.0);
    float mask = 1.0 - smoothstep(-softness, 0.0, edgeDistance);
    return lerp(_NodeColorB, _NodeColorA, mask);
}

float4 SampleTextureVirtual(uint textureInput, float2 virtualUv, int physicalSize, int wrapMode)
{
    return SampleInputBilinear(textureInput, VirtualUvToTileUv(WrapUv(virtualUv, wrapMode)), physicalSize);
}

float VoronoiEdgeDistance(float2 p, float frequency, int seed)
{
    float2 grid = p * float2(frequency, frequency);
    int2 baseCell = int2(floor(grid));
    float best1 = 1e9;
    float best2 = 1e9;
    for (int oy = -1; oy <= 1; oy++)
    {
        for (int ox = -1; ox <= 1; ox++)
        {
            int2 cellId = baseCell + int2(ox, oy);
            float2 feature = float2(cellId) + Hash22(cellId.x, cellId.y, seed);
            float dist = distance(grid, feature);
            if (dist < best1)
            {
                best2 = best1;
                best1 = dist;
            }
            else if (dist < best2)
            {
                best2 = dist;
            }
        }
    }
    return max(0.0, best2 - best1);
}

float4 EvalRegionAttributes(float2 uv, int baseSeed, int outputSelector)
{
    float2 cells = max(float2(1.0, 1.0), _NodeOffsetScale.zw);
    float2 grid = WrapUv(uv + _NodeOffsetScale.xy, WRAP_REPEAT) * cells;
    int2 cellId = int2(floor(grid));
    float2 local = frac(grid);
    float random = Hash01(cellId.x, cellId.y, baseSeed + (int)round(_NodeFlagParams.w));
    if (outputSelector == 1) return float4(random.xxx, 1.0);
    if (outputSelector == 2) return float4(local, 0.0, 1.0);
    if (outputSelector == 3) return float4(local, 1.0 - local.x, 1.0 - local.y);
    if (outputSelector == 4)
    {
        float2 g = local * 2.0 - 1.0;
        float lenG = length(g);
        if (lenG > 0.0001) g /= lenG;
        return float4(g, 0.0, 1.0);
    }
    float id = frac((cellId.x * 0.06711056 + cellId.y * 0.00583715 + baseSeed * 0.00015731));
    return float4(id.xxx, 1.0);
}

float4 EvalCurlNoiseAdvanced(float2 uv, int baseSeed, int outputSelector)
{
    float eps = max(0.0001, _NodeMiscParams.y);
    float2 p = uv * max(float2(0.0001, 0.0001), _NodeOffsetScale.zw) + _NodeOffsetScale.xy;
    float nR = ValueNoise(p.x + eps, p.y, baseSeed + (int)round(_NodeFlagParams.w));
    float nL = ValueNoise(p.x - eps, p.y, baseSeed + (int)round(_NodeFlagParams.w));
    float nU = ValueNoise(p.x, p.y + eps, baseSeed + (int)round(_NodeFlagParams.w));
    float nD = ValueNoise(p.x, p.y - eps, baseSeed + (int)round(_NodeFlagParams.w));
    float ddx = (nR - nL) / max(0.0001, eps * 2.0);
    float ddy = (nU - nD) / max(0.0001, eps * 2.0);
    float2 curl = float2(ddy, -ddx);
    float magnitude = saturate(length(curl) * max(0.0, _NodeSizeParams.w));
    curl = saturate(curl * 0.5 + 0.5);
    return outputSelector == 1 ? float4(magnitude.xxx, 1.0) : float4(curl, 0.0, 1.0);
}

float4 EvalAdvancedTileSamplerNode(float2 uv, int baseSeed, int outputSelector, int physicalSize, int wrapMode, bool hasPattern, bool hasDistribution, bool hasCoverage)
{
    float2 cells = max(float2(1.0, 1.0), _NodeOffsetScale.zw);
    float2 grid = WrapUv(uv + _NodeOffsetScale.xy, wrapMode) * cells;
    int2 cellId = int2(floor(grid));
    float2 local = frac(grid);
    float2 jitter = (Hash22(cellId.x, cellId.y, baseSeed + (int)round(_NodeFlagParams.w)) - 0.5) * saturate(_NodeVectorValue.z);
    float2 patternUv = ((local - 0.5 - jitter) / max(float2(0.0001, 0.0001), _NodeSizeParams.xy)) + 0.5;
    float inside = (patternUv.x >= 0.0 && patternUv.x <= 1.0 && patternUv.y >= 0.0 && patternUv.y <= 1.0) ? 1.0 : 0.0;
    float4 distribution = hasDistribution ? SampleTextureVirtual(_InputB, uv, physicalSize, wrapMode) : float4(1.0, 1.0, 1.0, 1.0);
    float coverage = hasCoverage ? saturate(Luma(SampleTextureVirtual(_InputMask, uv, physicalSize, wrapMode))) : 1.0;
    float random = Hash01(cellId.x, cellId.y, baseSeed + (int)round(_NodeFlagParams.w));
    float randomPass = random <= saturate(distribution.a > 0.001 ? distribution.a : distribution.r) ? 1.0 : 0.0;
    float presence = inside * coverage * randomPass;
    float4 pattern = hasPattern ? SampleInputBilinear(_InputA, saturate(patternUv) * (physicalSize - 1), physicalSize) : EvalShape(patternUv);
    float maskValue = saturate(Luma(pattern)) * presence;
    if (outputSelector == 1) return float4(pattern.rgb * maskValue, 1.0);
    if (outputSelector == 2) return float4(maskValue.xxx, 1.0);
    if (outputSelector == 3) return float4(random.xxx, 1.0);
    if (outputSelector == 4) return float4(frac((cellId.x * 0.06711056 + cellId.y * 0.00583715 + baseSeed * 0.00015731)).xxx, 1.0);
    if (outputSelector == 5) return float4(local, 0.0, 1.0);
    if (outputSelector == 6)
    {
        float2 slope = distribution.xy * 2.0 - 1.0;
        return float4(slope * 0.5 + 0.5, 0.0, 1.0);
    }
    return float4(maskValue.xxx, 1.0);
}

float4 EvalStochasticTilingNode(float2 uv, int baseSeed, int physicalSize, int wrapMode)
{
    float2 cells = max(float2(1.0, 1.0), _NodeOffsetScale.zw);
    float rotation = _NodeSizeParams.z;
    float2 cell = floor((uv + _NodeOffsetScale.xy) * cells);
    float2 local = frac((uv + _NodeOffsetScale.xy) * cells);
    float4 accum = 0.0.xxxx;
    float weight = 0.0;
    for (int oy = 0; oy <= 1; oy++)
    {
        for (int ox = 0; ox <= 1; ox++)
        {
            float2 id = cell + float2(ox, oy);
            float2 jitter = (Hash22((int)id.x, (int)id.y, baseSeed + (int)round(_NodeFlagParams.w)) - 0.5) * saturate(_NodeVectorValue.x);
            float localWeight = saturate((1.0 - abs(local.x - ox)) * (1.0 - abs(local.y - oy)));
            float angle = rotation + (Hash01((int)id.x, (int)id.y, baseSeed + 179) - 0.5) * _NodeVectorValue.z;
            float2 puv = RotateCenteredUv((local - float2(ox, oy)) + 0.5 + jitter, angle);
            if (_NodeVectorValue.y > 0.5 && Hash01((int)id.x, (int)id.y, baseSeed + 911) > 0.5) puv.x = 1.0 - puv.x;
            accum += SampleInputBilinear(_InputA, saturate(puv) * (physicalSize - 1), physicalSize) * localWeight;
            weight += localWeight;
        }
    }
    float4 result = weight > 0.0001 ? accum / weight : SampleTextureVirtual(_InputA, uv, physicalSize, wrapMode);
    if (_NodeInputFlags.z > 0.5)
    {
        float mask = saturate(Luma(SampleTextureVirtual(_InputMask, uv, physicalSize, wrapMode)));
        result = lerp(SampleTextureVirtual(_InputA, uv, physicalSize, wrapMode), result, mask);
    }
    return result;
}

float4 EvalNormalVarianceToRoughnessNode(uint2 pixel, int physicalSize)
{
    int radius = max(1, (int)round(_NodeMiscParams.z));
    float3 mean = 0.0.xxx;
    float3 sq = 0.0.xxx;
    float count = 0.0;
    [loop]
    for (int y = -radius; y <= radius; y++)
    {
        [loop]
        for (int x = -radius; x <= radius; x++)
        {
            float3 n = DecodeNormal(SampleInput(_InputA, int2(pixel) + int2(x, y), physicalSize).rgb);
            mean += n;
            sq += n * n;
            count += 1.0;
        }
    }
    mean /= max(1.0, count);
    sq /= max(1.0, count);
    float variance = max(0.0, (sq.x - mean.x * mean.x) + (sq.y - mean.y * mean.y) + (sq.z - mean.z * mean.z));
    float baseRoughness = _NodeInputFlags.y > 0.5 ? Luma(SampleInput(_InputB, pixel, physicalSize)) : saturate(_NodeValueParams.x);
    float value = saturate(baseRoughness + variance * max(0.0, _NodeSizeParams.w));
    return float4(value.xxx, 1.0);
}

float4 EvalMipContextNode(int outputSelector)
{
    float maxMip = max(1.0, _NodeValueParams.z);
    float mip = saturate(_PageParams.z / maxMip);
    float resolution = max(1.0, _TileParams.w);
    float texelSize = 1.0 / resolution;
    float footprint = saturate(texelSize * resolution);
    float frequencyLimit = saturate((0.5 / max(0.000001, texelSize)) / max(1.0, resolution * 0.5));
    float edge1 = _NodeValueParams.x;
    float edge2 = max(edge1 + 0.0001, _NodeValueParams.y);
    float fade = 1.0 - smoothstep(edge1, edge2, _PageParams.z);
    if (outputSelector == 1) return float4(footprint.xxx, 1.0);
    if (outputSelector == 2) return float4(frequencyLimit.xxx, 1.0);
    if (outputSelector == 3) return float4(fade.xxx, 1.0);
    return float4(mip.xxx, 1.0);
}

float4 EvalGaborNoiseNode(float2 uv, int baseSeed)
{
    float2 frequency = max(float2(0.5, 0.5), _NodeOffsetScale.zw);
    float cells = max(frequency.x, frequency.y);
    float density = max(0.1, _NodeValueParams.x);
    float anisotropy = saturate(_NodeValueParams.y);
    float bandwidth = max(0.05, _NodeValueParams.z);
    int impulses = clamp((int)round(density * 8.0), 1, 16);
    float accum = 0.0;
    float norm = 0.0;
    float2 grid = uv * frequency + _NodeOffsetScale.xy;
    int2 baseCell = int2(floor(grid));
    for (int oy = -1; oy <= 1; oy++)
    {
        for (int ox = -1; ox <= 1; ox++)
        {
            int2 cellId = baseCell + int2(ox, oy);
            [loop]
            for (int i = 0; i < impulses; i++)
            {
                int impulseSeed = baseSeed + (int)round(_NodeFlagParams.w) + i * 811;
                float2 impulse = float2(cellId) + Hash22(cellId.x + i * 13, cellId.y - i * 17, impulseSeed);
                float2 d = grid - impulse;
                float theta = Hash01(cellId.x + i * 3, cellId.y - i * 7, impulseSeed + 41) * 6.2831853;
                float2 dir = float2(cos(theta), sin(theta));
                float sigma = max(0.05, bandwidth);
                float gaussian = exp(-dot(d, d) / max(0.0001, 2.0 * sigma * sigma));
                float carrier = cos(6.2831853 * dot(d, lerp(float2(cells, cells), abs(dir) * cells, anisotropy)));
                accum += gaussian * carrier;
                norm += gaussian;
            }
        }
    }
    float value = norm > 0.0001 ? accum / norm : 0.0;
    value = ApplyContrast(saturate(value * 0.5 + 0.5), _NodeAdjustParams.x, _NodeAdjustParams.y);
    value = saturate(value * max(0.0, _NodeSizeParams.w));
    return float4(value.xxx, 1.0);
}

float4 EvalWeatheringNode(uint2 pixel, float2 uv, int baseSeed, int outputSelector, int physicalSize)
{
    int radius = max(1, (int)round(_NodeMiscParams.z));
    float center = Luma(SampleInput(_InputA, pixel, physicalSize));
    float l = Luma(SampleInput(_InputA, int2(pixel) + int2(-radius, 0), physicalSize));
    float r = Luma(SampleInput(_InputA, int2(pixel) + int2(radius, 0), physicalSize));
    float d = Luma(SampleInput(_InputA, int2(pixel) + int2(0, -radius), physicalSize));
    float u = Luma(SampleInput(_InputA, int2(pixel) + int2(0, radius), physicalSize));
    float convexity = saturate(((center - l) + (center - r) + (center - d) + (center - u)) * 0.5 + 0.5);
    float cavity = saturate(1.0 - convexity);
    float noise = ValueNoise(uv.x * _NodeOffsetScale.z, uv.y * _NodeOffsetScale.w, baseSeed + (int)round(_NodeFlagParams.w));
    float secondary = _NodeInputFlags.y > 0.5 ? saturate(Luma(SampleTextureVirtual(_InputB, uv, physicalSize, WRAP_REPEAT))) : noise;
    float mask = _NodeInputFlags.z > 0.5 ? saturate(Luma(SampleTextureVirtual(_InputMask, uv, physicalSize, WRAP_REPEAT))) : 1.0;
    float convexWear = saturate(pow(convexity, max(0.05, _NodeAdjustParams.x)) * mask);
    float cavityDirt = saturate(pow(cavity, max(0.05, _NodeAdjustParams.z)) * mask);
    float chips = saturate(step(_NodeMiscParams.x, convexWear * (0.5 + secondary * 0.5)) * mask);
    float dust = saturate(cavityDirt * (1.0 - secondary * _NodeValueParams.x));
    float leak = saturate(cavity * secondary * mask);
    if (outputSelector == 1) return float4(cavityDirt.xxx, 1.0);
    if (outputSelector == 2) return float4(chips.xxx, 1.0);
    if (outputSelector == 3) return float4(dust.xxx, 1.0);
    if (outputSelector == 4) return float4(leak.xxx, 1.0);
    return float4(convexWear.xxx, 1.0);
}

float4 EvalErosionNode(uint2 pixel, float2 uv, int baseSeed, int physicalSize)
{
    float baseHeight = Luma(SampleInput(_InputA, pixel, physicalSize));
    float flow = _NodeInputFlags.y > 0.5 ? Luma(SampleInput(_InputB, pixel, physicalSize)) : 0.5;
    int iterations = clamp((int)round(_NodeValueParams.x), 1, 8);
    float stepSize = max(0.0005, _NodeMiscParams.z / max(1.0, (float)iterations));
    float2 currentUv = uv;
    float accumulated = 0.0;
    [loop]
    for (int i = 0; i < iterations; i++)
    {
        float angle = (flow + ValueNoise(currentUv.x * _NodeOffsetScale.z, currentUv.y * _NodeOffsetScale.w, baseSeed + i * 97)) * 6.2831853;
        float2 dir = float2(cos(angle), sin(angle));
        currentUv = WrapUv(currentUv + dir * stepSize, WRAP_REPEAT);
        accumulated += Luma(SampleTextureVirtual(_InputA, currentUv, physicalSize, WRAP_REPEAT));
    }
    float trail = accumulated / max(1.0, (float)iterations);
    float eroded = saturate(baseHeight - max(0.0, baseHeight - trail) * max(0.0, _NodeSizeParams.w));
    return float4(eroded.xxx, 1.0);
}

float4 EvalPaintPeelNode(uint2 pixel, int physicalSize)
{
    float baseMask = saturate(Luma(SampleInput(_InputA, pixel, physicalSize)));
    float noise = _NodeInputFlags.y > 0.5 ? saturate(Luma(SampleInput(_InputB, pixel, physicalSize))) : 0.5;
    float coverage = _NodeInputFlags.z > 0.5 ? saturate(Luma(SampleInput(_InputMask, pixel, physicalSize))) : 1.0;
    float left = Luma(SampleInput(_InputA, int2(pixel) + int2(-1, 0), physicalSize));
    float right = Luma(SampleInput(_InputA, int2(pixel) + int2(1, 0), physicalSize));
    float down = Luma(SampleInput(_InputA, int2(pixel) + int2(0, -1), physicalSize));
    float up = Luma(SampleInput(_InputA, int2(pixel) + int2(0, 1), physicalSize));
    float edge = saturate(abs(baseMask - left) + abs(baseMask - right) + abs(baseMask - down) + abs(baseMask - up));
    float peeled = saturate((baseMask * coverage) * step(_NodeMiscParams.x, noise + edge * max(0.0, _NodeAdjustParams.x)));
    return float4(peeled.xxx, 1.0);
}

float4 EvalCrackleNode(float2 uv, int baseSeed)
{
    float frequency = max(1.0, _NodeOffsetScale.z);
    float edge = VoronoiEdgeDistance(uv + _NodeOffsetScale.xy, frequency, baseSeed + (int)round(_NodeFlagParams.w));
    float width = max(0.0001, _NodeMiscParams.z);
    float mask = 1.0 - smoothstep(width, width + max(0.0001, _NodeMiscParams.y), edge);
    float breakup = ValueNoise(uv.x * frequency * 1.7, uv.y * frequency * 1.7, baseSeed + 913);
    float value = saturate(pow(saturate(mask * breakup), max(0.05, _NodeAdjustParams.x)) * max(0.0, _NodeSizeParams.w));
    return float4(value.xxx, 1.0);
}


void CSFinalizeOutput(uint3 id)
{
    uint physicalSizeU = (uint)round(_TileParams.z);
    if (id.x >= physicalSizeU || id.y >= physicalSizeU)
    {
        return;
    }

    int2 pixel = int2(id.xy);
    float4 value = fetchTex(_InputA,int3(pixel, 0));
    storeTex(pixel,NormalizeOutput(value, (int)round(_PageParams.w)));
}

void CSNode(uint3 id)
{
    uint physicalSizeU = (uint)round(_TileParams.z);
    if (id.x >= physicalSizeU || id.y >= physicalSizeU)
    {
        return;
    }

    int physicalSize = (int)physicalSizeU;
    int2 pixel = int2(id.xy);
    float2 uv = ComputeVirtualUv(id.xy);
    int type = (int)round(_NodeIntParams.x);
    int wrapMode = (int)round(_NodeFlagParams.y);
    int outputSelector = (int)round(_NodeExtraParams.w);
    int baseSeed = (int)round(_GeneratorParams.x);
    float2 wrappedUv = WrapUv(uv, wrapMode);
    float4 a = _NodeInputFlags.x > 0.5 ? fetchTex(_InputA,int3(pixel, 0)) : _NodeColorA;
    float4 b = _NodeInputFlags.y > 0.5 ? fetchTex(_InputB,int3(pixel, 0)) : _NodeColorB;
    float4 mask = _NodeInputFlags.z > 0.5 ? fetchTex(_InputMask,int3(pixel, 0)) : _NodeColorC;
    float4 result = float4(1.0, 0.0, 1.0, 1.0);

    if (type == NODE_CONSTANT)
    {
        result = _NodeColorA;
    }
    else if (type == NODE_GRADIENT)
    {
        result = EvalGradient(wrappedUv);
    }
    else if (type == NODE_NOISE)
    {
        result = EvalNoise(wrappedUv, baseSeed);
    }
    else if (type == NODE_CELL)
    {
        result = EvalCell(wrappedUv, baseSeed);
    }
    else if (type == NODE_BRICKS)
    {
        result = EvalBricks(wrappedUv, baseSeed);
    }
    else if (type == NODE_GLOWRECT)
    {
        result = EvalGlowRect(wrappedUv);
    }
    else if (type == NODE_MERGE)
    {
        float amount = saturate(_NodeMiscParams.w);
        if (_NodeInputFlags.z > 0.5)
        {
            amount *= saturate(Luma(mask));
        }
        result = Blend(a, b, (int)round(_NodeFlagParams.x), amount);
    }
    else if (type == NODE_COLOR_ADJUST)
    {
        result = EvalColorAdjust(a);
    }
    else if (type == NODE_TEXTURE_INPUT)
    {
        float2 textureUv = wrappedUv * _NodeOffsetScale.zw + _NodeOffsetScale.xy;
        result = SampleTextureAsset(textureUv, wrapMode);
    }
    else if (type == NODE_SCALAR)
    {
        result = float4(_NodeSizeParams.w, _NodeSizeParams.w, _NodeSizeParams.w, 1.0);
    }
    else if (type == NODE_VECTOR2)
    {
        result = _NodeVectorValue;
        if (abs(result.a) < 0.000001)
        {
            result.a = 1.0;
        }
    }
    else if (type == NODE_UV_COORDINATES)
    {
        result = float4(wrappedUv, 0.0, 1.0);
    }
    else if (type == NODE_TRANSFORM_2D || type == NODE_TILE_AND_OFFSET)
    {
        float2 sampleUv = uv;
        if (type == NODE_TRANSFORM_2D)
        {
            float2 pivot = float2(0.5, 0.5);
            sampleUv -= pivot;
            float radians = -_NodeSizeParams.z * 0.017453292519943295;
            float cosine = cos(radians);
            float sine = sin(radians);
            sampleUv = float2(sampleUv.x * cosine - sampleUv.y * sine, sampleUv.x * sine + sampleUv.y * cosine);
            sampleUv /= max(abs(_NodeOffsetScale.zw), float2(0.0001, 0.0001));
            sampleUv += pivot - _NodeOffsetScale.xy;
        }
        else
        {
            sampleUv = sampleUv * _NodeOffsetScale.zw + _NodeOffsetScale.xy;
        }
        sampleUv = WrapUv(sampleUv, wrapMode);
        result = SampleInputBilinear(_InputA, VirtualUvToTileUv(sampleUv), physicalSize);
    }
    else if (type == NODE_SHAPE)
    {
        result = EvalShape(wrappedUv);
    }
    else if (type == NODE_GRID)
    {
        result = EvalGrid(wrappedUv);
    }
    else if (type == NODE_STRIPES)
    {
        result = EvalStripes(wrappedUv);
    }
    else if (type == NODE_HEXAGONS)
    {
        result = EvalHexagons(wrappedUv);
    }
    else if (type == NODE_PERLIN_NOISE)
    {
        result = EvalPerlinNoise(wrappedUv, baseSeed, false);
    }
    else if (type == NODE_RIDGED_NOISE)
    {
        result = EvalPerlinNoise(wrappedUv, baseSeed, true);
    }
    else if (type == NODE_VORONOI_ADVANCED)
    {
        result = EvalVoronoiAdvanced(wrappedUv, baseSeed);
    }
    else if (type == NODE_MATH)
    {
        result = EvalMath(a, b);
    }
    else if (type == NODE_CLAMP)
    {
        float minimum = min(_NodeValueParams.x, _NodeValueParams.y);
        float maximum = max(_NodeValueParams.x, _NodeValueParams.y);
        result = clamp(a, minimum, maximum);
    }
    else if (type == NODE_REMAP_RANGE)
    {
        float denominator = abs(_NodeValueParams.y - _NodeValueParams.x) > 0.000001
            ? _NodeValueParams.y - _NodeValueParams.x
            : 1.0;
        result = _NodeValueParams.z + (a - _NodeValueParams.x) / denominator * (_NodeValueParams.w - _NodeValueParams.z);
    }
    else if (type == NODE_LEVELS)
    {
        float range = max(0.000001, _NodeValueParams.y - _NodeValueParams.x);
        float gamma = max(0.0001, _NodeAdjustParams.w);
        result = lerp(_NodeValueParams.z, _NodeValueParams.w, pow(saturate((a - _NodeValueParams.x) / range), 1.0 / gamma));
    }
    else if (type == NODE_THRESHOLD)
    {
        float value = Luma(a) >= _NodeMiscParams.x ? 1.0 : 0.0;
        result = float4(value, value, value, 1.0);
    }
    else if (type == NODE_SMOOTHSTEP)
    {
        float value = smoothstep(min(_NodeValueParams.x, _NodeValueParams.y), max(_NodeValueParams.x, _NodeValueParams.y), Luma(a));
        result = float4(value, value, value, 1.0);
    }
    else if (type == NODE_GRADIENT_MAP)
    {
        float value = saturate(Luma(a));
        float middle = clamp(_NodeValueParams.x, 0.001, 0.999);
        result = value <= middle
            ? lerp(_NodeColorA, _NodeColorB, value / middle)
            : lerp(_NodeColorB, _NodeColorC, (value - middle) / (1.0 - middle));
    }
    else if (type == NODE_HEIGHT_BLEND)
    {
        float heightA = Luma(a);
        float heightB = Luma(b);
        float blendMask = _NodeInputFlags.z > 0.5 ? Luma(mask) : _NodeMiscParams.w;
        float transition = saturate((heightB - heightA) * max(0.001, _NodeAdjustParams.x) + blendMask);
        float height = lerp(heightA, heightB, transition);
        result = float4(height, height, height, 1.0);
    }
    else if (type == NODE_NORMAL_BLEND)
    {
        result = EvalNormalBlend(a, b, _NodeInputFlags.z > 0.5 ? Luma(mask) : 1.0);
    }
    else if (type == NODE_MRA_PACK)
    {
        float metallic = _NodeInputFlags.x > 0.5 ? Luma(a) : _NodeValueParams.x;
        float roughness = _NodeInputFlags.y > 0.5 ? Luma(b) : _NodeValueParams.y;
        float ao = _NodeInputFlags.z > 0.5 ? Luma(mask) : _NodeValueParams.z;
        result = float4(metallic, roughness, ao, _NodeValueParams.w);
    }
    else if (type == NODE_ONE_MINUS)
    {
        result = float4(1.0 - a.rgb, a.a);
    }
    else if (type == NODE_GRAYSCALE)
    {
        float value = saturate(Luma(a));
        result = float4(value, value, value, a.a);
    }
    else if (type == NODE_POSTERIZE)
    {
        float levels = clamp(round(_NodeValueParams.x), 2.0, 256.0);
        float denominator = max(1.0, levels - 1.0);
        result = float4(round(saturate(a.rgb) * denominator) / denominator, a.a);
    }
    else if (type == NODE_HSV_ADJUST)
    {
        float3 hsv = RgbToHsv(saturate(a.rgb));
        hsv.x = frac(hsv.x + _NodeSizeParams.z / 360.0);
        hsv.y = saturate(hsv.y * max(0.0, _NodeAdjustParams.z));
        hsv.z = saturate(hsv.z + _NodeAdjustParams.y);
        result = float4(HsvToRgb(hsv), a.a);
    }
    else if (type == NODE_CHANNEL_SELECT)
    {
        int channel = (int)round(_NodeExtraParams.x);
        float value = channel == 1 ? a.g
            : channel == 2 ? a.b
            : channel == 3 ? a.a
            : channel == 4 ? Luma(a)
            : a.r;
        value = saturate(value);
        result = float4(value, value, value, 1.0);
    }
    else if (type == NODE_CHANNEL_COMBINE)
    {
        float red = _NodeInputFlags.x > 0.5 ? Luma(a) : _NodeValueParams.x;
        float green = _NodeInputFlags.y > 0.5 ? Luma(b) : _NodeValueParams.y;
        float blue = _NodeInputFlags.z > 0.5 ? Luma(mask) : _NodeValueParams.z;
        result = float4(red, green, blue, _NodeValueParams.w);
    }
    else if (type == NODE_NORMAL_INTENSITY)
    {
        float3 normal = DecodeNormal(a.rgb);
        normal.xy *= max(0.0, _NodeSizeParams.w);
        result = EncodeNormal(normal);
    }
    else if (type == NODE_NORMAL_ROTATE)
    {
        float3 normal = DecodeNormal(a.rgb);
        float radians = _NodeSizeParams.z * 0.017453292519943295;
        float cosine = cos(radians);
        float sine = sin(radians);
        normal.xy = float2(normal.x * cosine - normal.y * sine, normal.x * sine + normal.y * cosine);
        result = EncodeNormal(normal);
    }
    else if (type == NODE_SCIFI_PANEL)
    {
        result = EvalSciFiPanel(wrappedUv, baseSeed);
    }
    else if (type == NODE_RIVETS)
    {
        result = EvalRivets(wrappedUv, baseSeed, _NodeInputFlags.x > 0.5 ? saturate(Luma(a)) : 1.0);
    }
    else if (type == NODE_VENT)
    {
        result = EvalVent(wrappedUv);
    }
    else if (type == NODE_SCRATCHES)
    {
        result = EvalScratches(wrappedUv, baseSeed, _NodeInputFlags.x > 0.5 ? saturate(Luma(a)) : 1.0);
    }
    else if (type == NODE_CRACKS)
    {
        result = EvalCracks(wrappedUv, baseSeed);
    }
    else if (type == NODE_LEAKS)
    {
        result = EvalLeaks(wrappedUv, baseSeed);
    }
    else if (type == NODE_CIRCUIT_TRACES)
    {
        result = EvalCircuitTraces(wrappedUv, baseSeed);
    }
    else if (type == NODE_EMISSIVE_STRIPS)
    {
        result = EvalEmissiveStrips(wrappedUv, baseSeed);
    }
    else if (type == NODE_ALIEN_GROWTH)
    {
        result = EvalAlienGrowth(wrappedUv, baseSeed, _NodeInputFlags.x > 0.5 ? saturate(Luma(a)) : 1.0);
    }
    else if (type == NODE_RANDOM_SCATTER)
    {
        result = EvalRandomScatter(wrappedUv, baseSeed, _NodeInputFlags.x > 0.5 ? saturate(Luma(a)) : 1.0);
    }
    else if (type == NODE_COLOR_BLEND)
    {
        float amount = saturate(_NodeMiscParams.w);
        if (_NodeInputFlags.z > 0.5) amount *= saturate(Luma(mask));
        result = Blend(a, b, (int)round(_NodeFlagParams.x), amount);
    }
    else if (type == NODE_COLOR_TO_MASK)
    {
        result = EvalColorToMask(a);
    }
    else if (type == NODE_CURVE)
    {
        result = EvalCurve(a);
    }
    else if (type == NODE_CHANNEL_SPLIT)
    {
        result = EvalChannelSplitNode(a, outputSelector);
    }
    else if (type == NODE_PALETTE_RAMP16)
    {
        result = EvalPaletteRamp16Node(a, b);
    }
    else if (type == NODE_HISTOGRAM_REMAP)
    {
        result = EvalHistogramRemapNode(a, b);
    }
    else if (type == NODE_MATERIAL_LAYER)
    {
        result = EvalMaterialLayerNode(a, b, pixel, physicalSize, outputSelector);
    }
    else if (type == NODE_ADVANCED_TILE_SAMPLER)
    {
        result = EvalAdvancedTileSamplerNode(wrappedUv, baseSeed, outputSelector, physicalSize, wrapMode, _NodeInputFlags.x > 0.5, _NodeInputFlags.y > 0.5, _NodeInputFlags.z > 0.5);
    }
    else if (type == NODE_REGION_ATTRIBUTES)
    {
        result = EvalRegionAttributes(wrappedUv, baseSeed, outputSelector);
    }
    else if (type == NODE_CURL_NOISE)
    {
        result = EvalCurlNoiseAdvanced(wrappedUv, baseSeed, outputSelector);
    }
    else if (type == NODE_STOCHASTIC_TILING)
    {
        result = EvalStochasticTilingNode(wrappedUv, baseSeed, physicalSize, wrapMode);
    }
    else if (type == NODE_NORMAL_VARIANCE_TO_ROUGHNESS)
    {
        result = EvalNormalVarianceToRoughnessNode(pixel, physicalSize);
    }
    else if (type == NODE_MIP_CONTEXT)
    {
        result = EvalMipContextNode(outputSelector);
    }
    else if (type == NODE_GABOR_NOISE)
    {
        result = EvalGaborNoiseNode(wrappedUv, baseSeed);
    }
    else if (type == NODE_WEATHERING_FROM_HEIGHT)
    {
        result = EvalWeatheringNode(pixel, wrappedUv, baseSeed, outputSelector, physicalSize);
    }
    else if (type == NODE_SPLINE_PATH)
    {
        result = EvalSplinePathNode(wrappedUv, outputSelector);
    }
    else if (type == NODE_GLYPH_SDF)
    {
        result = EvalGlyphSdfNode(wrappedUv);
    }
    else if (type == NODE_EROSION)
    {
        result = EvalErosionNode(pixel, wrappedUv, baseSeed, physicalSize);
    }
    else if (type == NODE_PAINT_PEEL)
    {
        result = EvalPaintPeelNode(pixel, physicalSize);
    }
    else if (type == NODE_CRACKLE)
    {
        result = EvalCrackleNode(wrappedUv, baseSeed);
    }

    else if (type == 74) result = a;
    else if (type == 75 || type == 52 || type == 51) result = a;
    storeTex(pixel,FinalizeNode(result));
}


void CSCoordinateTransform(uint3 id)
{
    int physicalSize = (int)round(_TileParams.z);
    if (id.x >= (uint)physicalSize || id.y >= (uint)physicalSize) return;
    int2 pixel = int2(id.xy);
    float2 uv = ComputeVirtualUv(id.xy);
    float2 transformedUv = uv;
    int nodeType = (int)round(_NodeIntParams.x);
    int wrapMode = (int)round(_NodeFlagParams.y);

    if (nodeType == NODE_POLAR_COORDINATES)
    {
        float2 centerValue = float2(0.5, 0.5) + _NodeOffsetScale.xy;
        float2 deltaValue = uv - centerValue;
        float angleValue = atan2(deltaValue.y, deltaValue.x) / 6.28318530718 + 0.5 + _NodeSizeParams.z / 360.0;
        float radiusValue = length(deltaValue) * 2.0;
        transformedUv = float2(angleValue * _NodeOffsetScale.z, radiusValue * _NodeOffsetScale.w);
    }
    else if (nodeType == NODE_MIRROR_KALEIDOSCOPE)
    {
        float2 p = (uv - 0.5) * _NodeOffsetScale.zw;
        float radiusValue = length(p);
        float angleValue = atan2(p.y, p.x) + _NodeSizeParams.z * 0.017453292519943295;
        float segments = clamp(round(_NodeFlagParams.z), 1.0, 32.0);
        float segmentAngle = 6.28318530718 / segments;
        float folded = fmod(fmod(angleValue, segmentAngle) + segmentAngle, segmentAngle);
        folded = folded > segmentAngle * 0.5 ? segmentAngle - folded : folded;
        transformedUv = float2(cos(folded), sin(folded)) * radiusValue + 0.5;
    }
    else if (nodeType == NODE_TWIRL)
    {
        float2 centerValue = float2(0.5, 0.5) + _NodeOffsetScale.xy;
        float2 deltaValue = uv - centerValue;
        float radiusValue = max(0.0001, _NodeMiscParams.z);
        float falloff = saturate(1.0 - length(deltaValue) / radiusValue);
        float twistAngle = _NodeSizeParams.w * falloff * falloff;
        float cosine = cos(twistAngle);
        float sine = sin(twistAngle);
        transformedUv = float2(deltaValue.x * cosine - deltaValue.y * sine, deltaValue.x * sine + deltaValue.y * cosine) + centerValue;
    }

    transformedUv = WrapUv(transformedUv, wrapMode);
    storeTex(pixel,FinalizeNode(SampleInputBilinear(_InputA, VirtualUvToTileUv(transformedUv), physicalSize)));
}

void CSDirectionalWarp(uint3 id)
{
    int physicalSize = (int)round(_TileParams.z);
    if (id.x >= (uint)physicalSize || id.y >= (uint)physicalSize) return;
    int2 pixel = int2(id.xy);
    float fieldValue = Luma(SampleInput(_InputB, pixel, physicalSize));
    float centeredValue = lerp(fieldValue, fieldValue - 0.5, saturate(_NodeMiscParams.y));
    float radians = _NodeSizeParams.z * 0.017453292519943295;
    float2 directionValue = float2(cos(radians), sin(radians));
    float2 uv = ComputeVirtualUv(id.xy) + directionValue * centeredValue * _NodeSizeParams.w;
    uv = WrapUv(uv, (int)round(_NodeFlagParams.y));
    storeTex(pixel,FinalizeNode(SampleInputBilinear(_InputA, VirtualUvToTileUv(uv), physicalSize)));
}

void CSHighPass(uint3 id)
{
    int physicalSize = (int)round(_TileParams.z);
    if (id.x >= (uint)physicalSize || id.y >= (uint)physicalSize) return;
    int2 pixel = int2(id.xy);
    int radiusValue = clamp((int)round(_NodeMiscParams.z), 1, 24);
    float4 sourceColor = SampleInput(_InputA, pixel, physicalSize);
    float4 lowColor = 0.0;
    lowColor += SampleInput(_InputA, pixel + int2(-radiusValue, -radiusValue), physicalSize);
    lowColor += SampleInput(_InputA, pixel + int2(0, -radiusValue), physicalSize);
    lowColor += SampleInput(_InputA, pixel + int2(radiusValue, -radiusValue), physicalSize);
    lowColor += SampleInput(_InputA, pixel + int2(-radiusValue, 0), physicalSize);
    lowColor += sourceColor;
    lowColor += SampleInput(_InputA, pixel + int2(radiusValue, 0), physicalSize);
    lowColor += SampleInput(_InputA, pixel + int2(-radiusValue, radiusValue), physicalSize);
    lowColor += SampleInput(_InputA, pixel + int2(0, radiusValue), physicalSize);
    lowColor += SampleInput(_InputA, pixel + int2(radiusValue, radiusValue), physicalSize);
    lowColor /= 9.0;
    float4 detailColor = float4((sourceColor.rgb - lowColor.rgb) * _NodeSizeParams.w + 0.5, sourceColor.a);
    storeTex(pixel,FinalizeNode(lerp(sourceColor, detailColor, saturate(_NodeMiscParams.w))));
}

void CSRadialBlur(uint3 id)
{
    int physicalSize = (int)round(_TileParams.z);
    if (id.x >= (uint)physicalSize || id.y >= (uint)physicalSize) return;
    int2 pixel = int2(id.xy);
    int sampleCount = clamp((int)round(_NodeFlagParams.z), 3, 32);
    float2 centerValue = float2(0.5, 0.5) + _NodeOffsetScale.xy;
    float2 uv = ComputeVirtualUv(id.xy);
    float2 rayValue = uv - centerValue;
    float radiusScale = max(0.0, _NodeMiscParams.z) / 64.0;
    float4 sumColor = 0.0;
    [loop]
    for (int sampleIndex = 0; sampleIndex < 32; sampleIndex++)
    {
        if (sampleIndex >= sampleCount) break;
        float t = sampleCount <= 1 ? 0.0 : (float)sampleIndex / (float)(sampleCount - 1);
        float2 sampleUv = uv - rayValue * (_NodeSizeParams.w * radiusScale * t);
        sampleUv = WrapUv(sampleUv, (int)round(_NodeFlagParams.y));
        sumColor += SampleInputBilinear(_InputA, VirtualUvToTileUv(sampleUv), physicalSize);
    }
    storeTex(pixel,FinalizeNode(sumColor / max(1.0, (float)sampleCount)));
}

void CSDistanceTransform(uint3 id)
{
    int physicalSize = (int)round(_TileParams.z);
    if (id.x >= (uint)physicalSize || id.y >= (uint)physicalSize) return;
    int2 pixel = int2(id.xy);
    int radiusValue = clamp((int)round(_NodeMiscParams.z), 1, 24);
    bool centerInside = Luma(SampleInput(_InputA, pixel, physicalSize)) >= _NodeMiscParams.x;
    float bestDistance = (float)radiusValue + 1.0;
    [loop]
    for (int y = -24; y <= 24; y++)
    {
        if (abs(y) > radiusValue) continue;
        [loop]
        for (int x = -24; x <= 24; x++)
        {
            if (abs(x) > radiusValue) continue;
            float candidateDistance = length(float2((float)x, (float)y));
            if (candidateDistance >= bestDistance || candidateDistance > (float)radiusValue) continue;
            bool sampleInside = Luma(SampleInput(_InputA, pixel + int2(x, y), physicalSize)) >= _NodeMiscParams.x;
            if (sampleInside != centerInside) bestDistance = candidateDistance;
        }
    }
    float normalizedDistance = saturate(bestDistance / max(1.0, (float)radiusValue));
    float signedDistance = centerInside ? 0.5 + normalizedDistance * 0.5 : 0.5 - normalizedDistance * 0.5;
    float softness = max(0.0001, _NodeMiscParams.y);
    float resultValue = smoothstep(0.5 - softness, 0.5 + softness, signedDistance);
    storeTex(pixel,FinalizeNode(float4(resultValue, resultValue, resultValue, 1.0)));
}

void CSSlopeBlur(uint3 id)
{
    int physicalSize = (int)round(_TileParams.z);
    if (id.x >= (uint)physicalSize || id.y >= (uint)physicalSize) return;
    int2 pixel = int2(id.xy);
    int sampleCount = clamp((int)round(_NodeFlagParams.z), 2, 24);
    float2 currentUv = (float2(pixel) + 0.5) / (float)physicalSize;
    float stepDistance = max(0.0, _NodeMiscParams.z) / max(1.0, (float)physicalSize) / max(1.0, (float)sampleCount);
    float4 sumColor = 0.0;
    [loop]
    for (int sampleIndex = 0; sampleIndex < 24; sampleIndex++)
    {
        if (sampleIndex >= sampleCount) break;
        float2 pixelPosition = currentUv * (float)(physicalSize - 1);
        int2 slopePixel = (int2)round(pixelPosition);
        float hL = Luma(SampleInput(_InputB, slopePixel + int2(-1, 0), physicalSize));
        float hR = Luma(SampleInput(_InputB, slopePixel + int2(1, 0), physicalSize));
        float hD = Luma(SampleInput(_InputB, slopePixel + int2(0, -1), physicalSize));
        float hU = Luma(SampleInput(_InputB, slopePixel + int2(0, 1), physicalSize));
        float2 gradientValue = float2(hR - hL, hU - hD);
        currentUv -= gradientValue * _NodeSizeParams.w * stepDistance;
        currentUv = WrapUv(currentUv, (int)round(_NodeFlagParams.y));
        sumColor += SampleInputBilinear(_InputA, currentUv, physicalSize);
    }
    storeTex(pixel,FinalizeNode(sumColor / max(1.0, (float)sampleCount)));
}

void CSBlur(uint3 id)
{
    uint physicalSizeU = (uint)round(_TileParams.z);
    if (id.x >= physicalSizeU || id.y >= physicalSizeU)
    {
        return;
    }

    int physicalSize = (int)physicalSizeU;
    int radius = clamp((int)round(_NodeMiscParams.z), 1, 24);
    int2 pixel = int2(id.xy);
    float4 sum = 0.0;
    float weight = 0.0;

    [loop]
    for (int y = -24; y <= 24; y++)
    {
        if (abs(y) > radius)
        {
            continue;
        }

        [loop]
        for (int x = -24; x <= 24; x++)
        {
            if (abs(x) > radius)
            {
                continue;
            }

            sum += SampleInput(_InputA, pixel + int2(x, y), physicalSize);
            weight += 1.0;
        }
    }

    storeTex(pixel,FinalizeNode(weight > 0.0 ? sum / weight : SampleInput(_InputA, pixel, physicalSize)));
}

float GaussianWeight(float offset, float sigma)
{
    return exp(-(offset * offset) / max(0.0001, 2.0 * sigma * sigma));
}

void CSGaussianHorizontal(uint3 id)
{
    uint physicalSizeU = (uint)round(_TileParams.z);
    if (id.x >= physicalSizeU || id.y >= physicalSizeU)
    {
        return;
    }

    int physicalSize = (int)physicalSizeU;
    int radius = clamp((int)round(_NodeMiscParams.z), 1, 24);
    float sigma = max(0.35, _NodeSizeParams.w);
    int2 pixel = int2(id.xy);
    float4 sum = 0.0;
    float weightSum = 0.0;

    [loop]
    for (int x = -24; x <= 24; x++)
    {
        if (abs(x) > radius)
        {
            continue;
        }

        float weight = GaussianWeight((float)x, sigma);
        sum += SampleInput(_InputA, pixel + int2(x, 0), physicalSize) * weight;
        weightSum += weight;
    }

    storeTex(pixel,weightSum > 0.0 ? sum / weightSum : SampleInput(_InputA, pixel, physicalSize));
}

void CSGaussianVertical(uint3 id)
{
    uint physicalSizeU = (uint)round(_TileParams.z);
    if (id.x >= physicalSizeU || id.y >= physicalSizeU)
    {
        return;
    }

    int physicalSize = (int)physicalSizeU;
    int radius = clamp((int)round(_NodeMiscParams.z), 1, 24);
    float sigma = max(0.35, _NodeSizeParams.w);
    int2 pixel = int2(id.xy);
    float4 sum = 0.0;
    float weightSum = 0.0;

    [loop]
    for (int y = -24; y <= 24; y++)
    {
        if (abs(y) > radius)
        {
            continue;
        }

        float weight = GaussianWeight((float)y, sigma);
        sum += SampleInput(_InputA, pixel + int2(0, y), physicalSize) * weight;
        weightSum += weight;
    }

    storeTex(pixel,FinalizeNode(weightSum > 0.0 ? sum / weightSum : SampleInput(_InputA, pixel, physicalSize)));
}

void CSDirectionalBlur(uint3 id)
{
    uint physicalSizeU = (uint)round(_TileParams.z);
    if (id.x >= physicalSizeU || id.y >= physicalSizeU)
    {
        return;
    }

    int physicalSize = (int)physicalSizeU;
    int2 pixel = int2(id.xy);
    float2 pixelUv = ((float2)pixel + 0.5) / (float)physicalSize;
    float radians = _NodeSizeParams.z * 0.017453292519943295;
    float2 direction = float2(cos(radians), sin(radians));
    float distancePixels = max(0.0, _NodeMiscParams.z);
    int samples = clamp((int)round(_NodeFlagParams.z), 3, 32);
    float4 sum = 0.0;

    [loop]
    for (int i = 0; i < 32; i++)
    {
        if (i >= samples)
        {
            break;
        }

        float t = samples <= 1 ? 0.0 : ((float)i / (float)(samples - 1) - 0.5) * 2.0;
        float2 sampleUv = pixelUv + direction * (distancePixels * t / (float)physicalSize);
        sum += SampleInputBilinear(_InputA, sampleUv, physicalSize);
    }

    storeTex(pixel,FinalizeNode(sum / max(1.0, (float)samples)));
}

void CSSharpen(uint3 id)
{
    uint physicalSizeU = (uint)round(_TileParams.z);
    if (id.x >= physicalSizeU || id.y >= physicalSizeU)
    {
        return;
    }

    int physicalSize = (int)physicalSizeU;
    int radius = clamp((int)round(_NodeMiscParams.z), 1, 4);
    int2 pixel = int2(id.xy);
    float4 center = SampleInput(_InputA, pixel, physicalSize);
    float4 neighbors =
        SampleInput(_InputA, pixel + int2(-radius, 0), physicalSize) +
        SampleInput(_InputA, pixel + int2(radius, 0), physicalSize) +
        SampleInput(_InputA, pixel + int2(0, -radius), physicalSize) +
        SampleInput(_InputA, pixel + int2(0, radius), physicalSize);
    float4 sharpened = center + (center * 4.0 - neighbors) * max(0.0, _NodeSizeParams.w);
    sharpened.a = center.a;
    storeTex(pixel,FinalizeNode(sharpened));
}

void CSMorphology(uint3 id)
{
    uint physicalSizeU = (uint)round(_TileParams.z);
    if (id.x >= physicalSizeU || id.y >= physicalSizeU)
    {
        return;
    }

    int physicalSize = (int)physicalSizeU;
    int radius = clamp((int)round(_NodeMiscParams.z), 1, 12);
    int mode = (int)round(_NodeExtraParams.y);
    int2 pixel = int2(id.xy);
    float value = mode == 0 ? 0.0 : 1.0;

    [loop]
    for (int y = -12; y <= 12; y++)
    {
        if (abs(y) > radius)
        {
            continue;
        }

        [loop]
        for (int x = -12; x <= 12; x++)
        {
            if (abs(x) > radius)
            {
                continue;
            }

            float sampleValue = Luma(SampleInput(_InputA, pixel + int2(x, y), physicalSize));
            value = mode == 0 ? max(value, sampleValue) : min(value, sampleValue);
        }
    }

    storeTex(pixel,FinalizeNode(float4(value, value, value, 1.0)));
}

void CSBevel(uint3 id)
{
    uint physicalSizeU = (uint)round(_TileParams.z);
    if (id.x >= physicalSizeU || id.y >= physicalSizeU)
    {
        return;
    }

    int physicalSize = (int)physicalSizeU;
    int radius = clamp((int)round(_NodeMiscParams.z), 1, 12);
    int2 pixel = int2(id.xy);
    float heightLeft = Luma(SampleInput(_InputA, pixel + int2(-radius, 0), physicalSize));
    float heightRight = Luma(SampleInput(_InputA, pixel + int2(radius, 0), physicalSize));
    float heightDown = Luma(SampleInput(_InputA, pixel + int2(0, -radius), physicalSize));
    float heightUp = Luma(SampleInput(_InputA, pixel + int2(0, radius), physicalSize));
    float center = Luma(SampleInput(_InputA, pixel, physicalSize));
    float3 normal = normalize(float3(
        -(heightRight - heightLeft) * max(0.0, _NodeSizeParams.w),
        -(heightUp - heightDown) * max(0.0, _NodeSizeParams.w),
        1.0));
    float radians = _NodeSizeParams.z * 0.017453292519943295;
    float3 light = normalize(float3(cos(radians), sin(radians), 1.0));
    float lit = dot(normal, light) * 0.5 + 0.5;
    float amount = saturate(_NodeMiscParams.y);
    float value = lerp(lit, lit * center + 0.5 * (1.0 - center), amount);
    storeTex(pixel,FinalizeNode(float4(value, value, value, 1.0)));
}

void CSDistort(uint3 id)
{
    uint physicalSizeU = (uint)round(_TileParams.z);
    if (id.x >= physicalSizeU || id.y >= physicalSizeU)
    {
        return;
    }

    int physicalSize = (int)physicalSizeU;
    int2 pixel = int2(id.xy);
    float2 pixelUv = ((float2)pixel + 0.5) / (float)physicalSize;
    float4 displacement = fetchTex(_InputB,int3(pixel, 0));
    float2 offset = (displacement.rg * 2.0 - 1.0) * _NodeSizeParams.w;
    storeTex(pixel,FinalizeNode(SampleInputBilinear(_InputA, pixelUv + offset, physicalSize)));
}

void CSNormalFromHeight(uint3 id)
{
    uint physicalSizeU = (uint)round(_TileParams.z);
    if (id.x >= physicalSizeU || id.y >= physicalSizeU)
    {
        return;
    }

    int physicalSize = (int)physicalSizeU;
    int2 pixel = int2(id.xy);
    float heightLeft = Luma(SampleInput(_InputA, pixel + int2(-1, 0), physicalSize));
    float heightRight = Luma(SampleInput(_InputA, pixel + int2(1, 0), physicalSize));
    float heightDown = Luma(SampleInput(_InputA, pixel + int2(0, -1), physicalSize));
    float heightUp = Luma(SampleInput(_InputA, pixel + int2(0, 1), physicalSize));
    float strength = max(0.001, _GeneratorParams.y);
    storeTex(pixel,FinalizeNode(EncodeNormal(float3(
        -(heightRight - heightLeft) * strength,
        -(heightUp - heightDown) * strength,
        1.0))));
}

void CSEdgeDetect(uint3 id)
{
    uint physicalSizeU = (uint)round(_TileParams.z);
    if (id.x >= physicalSizeU || id.y >= physicalSizeU)
    {
        return;
    }

    int physicalSize = (int)physicalSizeU;
    int radius = clamp((int)round(_NodeMiscParams.z), 1, 4);
    int mode = (int)round(_NodeExtraParams.z);
    int2 p = int2(id.xy);
    float tl = Luma(SampleInput(_InputA, p + int2(-radius, radius), physicalSize));
    float tc = Luma(SampleInput(_InputA, p + int2(0, radius), physicalSize));
    float tr = Luma(SampleInput(_InputA, p + int2(radius, radius), physicalSize));
    float ml = Luma(SampleInput(_InputA, p + int2(-radius, 0), physicalSize));
    float mc = Luma(SampleInput(_InputA, p, physicalSize));
    float mr = Luma(SampleInput(_InputA, p + int2(radius, 0), physicalSize));
    float bl = Luma(SampleInput(_InputA, p + int2(-radius, -radius), physicalSize));
    float bc = Luma(SampleInput(_InputA, p + int2(0, -radius), physicalSize));
    float br = Luma(SampleInput(_InputA, p + int2(radius, -radius), physicalSize));
    float value;

    if (mode == 2)
    {
        value = abs(tl + tc + tr + ml + mr + bl + bc + br - 8.0 * mc);
    }
    else
    {
        float centerWeight = mode == 1 ? 10.0 : 2.0;
        float gx = -tl - centerWeight * ml - bl + tr + centerWeight * mr + br;
        float gy = -bl - centerWeight * bc - br + tl + centerWeight * tc + tr;
        value = sqrt(gx * gx + gy * gy);
    }

    value = saturate(value * max(0.0, _NodeSizeParams.w));
    storeTex(p,FinalizeNode(float4(value, value, value, 1.0)));
}

void CSHeightToAO(uint3 id)
{
    uint physicalSizeU = (uint)round(_TileParams.z);
    if (id.x >= physicalSizeU || id.y >= physicalSizeU)
    {
        return;
    }

    int physicalSize = (int)physicalSizeU;
    int2 pixel = int2(id.xy);
    float center = Luma(SampleInput(_InputA, pixel, physicalSize));
    int radius = clamp((int)round(_NodeMiscParams.z), 1, 32);
    int rings = clamp((int)round(_NodeFlagParams.z), 1, 4);
    float occlusion = 0.0;
    float samples = 0.0;

    [loop]
    for (int ring = 1; ring <= 4; ring++)
    {
        if (ring > rings)
        {
            break;
        }

        float ringScale = ((float)radius * (float)ring) * rcp(max(1.0, (float)rings));
        int distancePixels = max(1, (int)round(ringScale));
        [unroll]
        for (int direction = 0; direction < 8; direction++)
        {
            float angle = direction * 0.78539816339;
            int2 offset = int2(round(cos(angle) * distancePixels), round(sin(angle) * distancePixels));
            float neighbor = Luma(SampleInput(_InputA, pixel + offset, physicalSize));
            occlusion += max(0.0, neighbor - center);
            samples += 1.0;
        }
    }

    float ao = 1.0 - saturate(occlusion / max(1.0, samples) * max(0.0, _NodeSizeParams.w) * 4.0);
    storeTex(pixel,FinalizeNode(float4(ao, ao, ao, 1.0)));
}

void CSHeightToCurvature(uint3 id)
{
    uint physicalSizeU = (uint)round(_TileParams.z);
    if (id.x >= physicalSizeU || id.y >= physicalSizeU)
    {
        return;
    }

    int physicalSize = (int)physicalSizeU;
    int radius = clamp((int)round(_NodeMiscParams.z), 1, 8);
    int2 pixel = int2(id.xy);
    float center = Luma(SampleInput(_InputA, pixel, physicalSize));
    float left = Luma(SampleInput(_InputA, pixel + int2(-radius, 0), physicalSize));
    float right = Luma(SampleInput(_InputA, pixel + int2(radius, 0), physicalSize));
    float down = Luma(SampleInput(_InputA, pixel + int2(0, -radius), physicalSize));
    float up = Luma(SampleInput(_InputA, pixel + int2(0, radius), physicalSize));
    float curvature = (left + right + down + up - 4.0 * center) * max(0.0, _NodeSizeParams.w);
    float value = saturate(curvature * 0.5 + 0.5);
    storeTex(pixel,FinalizeNode(float4(value, value, value, 1.0)));
}

void CSPackMRA(uint3 id)
{
    uint physicalSizeU = (uint)round(_TileParams.z);
    if (id.x >= physicalSizeU || id.y >= physicalSizeU)
    {
        return;
    }

    int2 pixel = int2(id.xy);
    float metallic = _PackedInputFlags.x > 0.5 ? Luma(fetchTex(_MetallicInput,int3(pixel, 0))) : _PackedDefaults.x;
    float roughness = _PackedInputFlags.y > 0.5 ? Luma(fetchTex(_RoughnessInput,int3(pixel, 0))) : _PackedDefaults.y;
    float ao = _PackedInputFlags.z > 0.5 ? Luma(fetchTex(_MaskInput,int3(pixel, 0))) : _PackedDefaults.z;
    float height = _PackedInputFlags.w > 0.5 ? Luma(fetchTex(_HeightInput,int3(pixel, 0))) : _PackedDefaults.w;
    storeTex(pixel,saturate(float4(metallic, roughness, ao, height)));
}

[numthreads(8,8,1)]
void main(uint3 id : SV_DispatchThreadID)
{
    switch(kind)
    {
        case 6: CSBlur(id); break;
        case 7: CSNormalFromHeight(id); break;
        case 10: CSDistort(id); break;
        case 31: CSEdgeDetect(id); break;
        case 33: CSHeightToAO(id); break;
        case 34: CSHeightToCurvature(id); break;
        case 43: CSGaussianHorizontal(id); break;
        case 92: CSGaussianVertical(id); break;
        case 44: CSDirectionalBlur(id); break;
        case 45: CSSharpen(id); break;
        case 46: CSMorphology(id); break;
        case 47: CSBevel(id); break;
        case 63: case 64: case 65: CSCoordinateTransform(id); break;
        case 66: CSDirectionalWarp(id); break;
        case 67: CSHighPass(id); break;
        case 68: CSRadialBlur(id); break;
        case 69: CSDistanceTransform(id); break;
        case 70: CSSlopeBlur(id); break;
        case 93: CSFinalizeOutput(id); break;
        case 94: CSPackMRA(id); break;
        default: CSNode(id); break;
    }
}
