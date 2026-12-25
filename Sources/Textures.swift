import CoreGraphics
import Foundation
import Metal

enum TextureFamily: String, CaseIterable, Identifiable {
    case liquid, ascii, glass, chrome, silk, halftone, halo, ray, crystal, landscape, flow, cosmos

    var id: String { rawValue }

    fileprivate var kind: Int32 { Int32(Self.allCases.firstIndex(of: self) ?? 0) }
}

struct TextureSpec {
    let id: String
    let family: TextureFamily
    let seed: Float
    let palette: [UInt32]

    static let all: [TextureSpec] = [
        TextureSpec(id: "ember", family: .liquid, seed: 3, palette: [0x120304, 0x4A0A0C, 0xA8161A, 0xE0302A, 0xFF7A5C]),
        TextureSpec(id: "abyss", family: .liquid, seed: 11, palette: [0x02060F, 0x07213F, 0x0C4F8A, 0x1F9BD1, 0xA6F0F2]),
        TextureSpec(id: "venom", family: .liquid, seed: 24, palette: [0x050A05, 0x12301A, 0x2F7A2C, 0x9FE02E, 0xF2FFB0]),
        TextureSpec(id: "nebula", family: .liquid, seed: 37, palette: [0x0A0418, 0x2E0F5C, 0x7A22C4, 0xF0489B, 0xFFC08A]),
        TextureSpec(id: "signal", family: .ascii, seed: 12, palette: [0x08090B, 0x1A1C21, 0x4C5058, 0xA4A9B2, 0xF4F5F7]),
        TextureSpec(id: "terminal", family: .ascii, seed: 21, palette: [0x020805, 0x06210F, 0x0E6B34, 0x2BD968, 0xD0FFDC]),
        TextureSpec(id: "blood", family: .ascii, seed: 33, palette: [0x0B0304, 0x2A070A, 0x7D1218, 0xEE3A34, 0xFFD2C4]),
        TextureSpec(id: "cobalt", family: .ascii, seed: 8, palette: [0x03061A, 0x0A1450, 0x2438C8, 0x6F8CFF, 0xE6ECFF]),
        TextureSpec(id: "dusk", family: .glass, seed: 2, palette: [0x120A2A, 0x4B1D7A, 0xD8386E, 0xFF8A3D, 0xFFE2A8]),
        TextureSpec(id: "lagoon", family: .glass, seed: 14, palette: [0x031A24, 0x075763, 0x10A79A, 0x7BE8B4, 0xF4FFD9]),
        TextureSpec(id: "orchid", family: .glass, seed: 26, palette: [0x1B1140, 0x4A3FD0, 0x9C7BFF, 0xF5A8E0, 0xFFF0EC]),
        TextureSpec(id: "tangerine", family: .glass, seed: 39, palette: [0x1A0603, 0x8A1C08, 0xF2500F, 0xFFA23A, 0xFFE9C2]),
        TextureSpec(id: "mercury", family: .chrome, seed: 7, palette: [0x07080A, 0x2A2E36, 0x7C8490, 0xD5DAE2, 0xFFFFFF]),
        TextureSpec(id: "holo", family: .chrome, seed: 15, palette: [0x1C1440, 0x5B6CFF, 0x7FE8E4, 0xFFB4E4, 0xFFFFFF]),
        TextureSpec(id: "gold", family: .chrome, seed: 27, palette: [0x140A02, 0x5C3208, 0xC98A1E, 0xFFD777, 0xFFF9E4]),
        TextureSpec(id: "gunmetal", family: .chrome, seed: 33, palette: [0x04070C, 0x101E30, 0x34557A, 0x92B8DA, 0xF0F8FF]),
        TextureSpec(id: "onyx", family: .silk, seed: 4, palette: [0x050506, 0x121316, 0x2A2C32, 0x5C6069, 0xA8ADB8]),
        TextureSpec(id: "wine", family: .silk, seed: 16, palette: [0x10020A, 0x3A0620, 0x7E1040, 0xCB2F62, 0xFF9AB0]),
        TextureSpec(id: "ultramarine", family: .silk, seed: 28, palette: [0x02041A, 0x0A1258, 0x1C2FB8, 0x4F74F5, 0xBCD2FF]),
        TextureSpec(id: "pearl", family: .silk, seed: 40, palette: [0x9A8F8A, 0xC6BBB4, 0xE2DAD3, 0xF4EFEA, 0xFFFFFF]),
        TextureSpec(id: "riso", family: .halftone, seed: 6, palette: [0xF6EBDD, 0xF6EBDD, 0xFF5A3C, 0x2A3BD0, 0x1A1440]),
        TextureSpec(id: "newsprint", family: .halftone, seed: 19, palette: [0x0B0B0C, 0x0B0B0C, 0x5A5D64, 0xF2F2EE, 0xFFFFFF]),
        TextureSpec(id: "acid", family: .halftone, seed: 31, palette: [0xD9FF3F, 0xD9FF3F, 0x0E9F5C, 0x0B1A12, 0x000000]),
        TextureSpec(id: "bubblegum", family: .halftone, seed: 44, palette: [0x2A0B4E, 0x2A0B4E, 0xFF4FA3, 0xFFC2E0, 0xFFF3B8]),
        TextureSpec(id: "sunrise", family: .halo, seed: 1, palette: [0xFDF1E7, 0xFBB018, 0xF2501C, 0xE0185A, 0xF3E2CC]),
        TextureSpec(id: "eclipse", family: .halo, seed: 2, palette: [0xC4161C, 0xFFC878, 0xFF5A1F, 0xA80F38, 0x160A14]),
        TextureSpec(id: "moonrise", family: .halo, seed: 3, palette: [0xE9F1FF, 0x8FD0FF, 0x3B6BFF, 0x4A1FB8, 0x090B22]),
        TextureSpec(id: "peach", family: .halo, seed: 4, palette: [0xFFF6F0, 0xFFB48A, 0xFF7FA8, 0xB58CFF, 0xEDEAF6]),
        TextureSpec(id: "solar", family: .ray, seed: 1, palette: [0x0D0810, 0x5A0F2A, 0xE8341C, 0xFF9A2A, 0xFFF1A6]),
        TextureSpec(id: "plasma", family: .ray, seed: 2, palette: [0x08061A, 0x2B1470, 0x8A2BE8, 0xFF6AD0, 0xFFE6FA]),
        TextureSpec(id: "glacier", family: .ray, seed: 3, palette: [0x040B14, 0x06354F, 0x0F86B8, 0x5FE0E8, 0xF0FFFF]),
        TextureSpec(id: "aurora", family: .ray, seed: 4, palette: [0x04100E, 0x07443A, 0x14A86A, 0x9CF06A, 0xFBFFD6]),
        TextureSpec(id: "amber", family: .crystal, seed: 1, palette: [0x3A0805, 0xB82A08, 0xF25A12, 0xE2B48C, 0xFFF0D2]),
        TextureSpec(id: "sapphire", family: .crystal, seed: 2, palette: [0x050A2C, 0x14309A, 0x3D74F0, 0x9CC4F5, 0xF4FAFF]),
        TextureSpec(id: "emerald", family: .crystal, seed: 3, palette: [0x03201A, 0x0A5C46, 0x1FA878, 0xA6DDB8, 0xF6FFE8]),
        TextureSpec(id: "rose", family: .crystal, seed: 4, palette: [0x3A0A2A, 0x9C2160, 0xEC5E96, 0xF4B6C4, 0xFFF4EE]),
        TextureSpec(id: "meadow", family: .landscape, seed: 2, palette: [0x2E86DE, 0xF4F1E4, 0x24482A, 0x7FA046, 0xC9B878]),
        TextureSpec(id: "prairie", family: .landscape, seed: 3, palette: [0x8FA3AE, 0xEADCC8, 0x3E4A2C, 0xB08A3C, 0xD98E32]),
        TextureSpec(id: "goldenhour", family: .landscape, seed: 4, palette: [0x6A4C93, 0xFFC38A, 0x3A2342, 0xB4553E, 0xF29A4A]),
        TextureSpec(id: "moonlight", family: .landscape, seed: 5, palette: [0x0E1C44, 0x8FA8D8, 0x0B1626, 0x24456A, 0x3E6C86]),
        TextureSpec(id: "tide", family: .flow, seed: 1, palette: [0x0A2A8C, 0x2F6BFF, 0xBFD6FF, 0xFF4B33, 0xFFC04A]),
        TextureSpec(id: "current", family: .flow, seed: 2, palette: [0x0B1B5E, 0x4A78F0, 0xE6ECFF, 0xFF8A4C, 0xFFB52E]),
        TextureSpec(id: "ribbon", family: .flow, seed: 3, palette: [0x0C0A38, 0x3F63DC, 0xDCEBFA, 0xD2602A, 0xF6E3A0]),
        TextureSpec(id: "coral", family: .flow, seed: 4, palette: [0x0A1478, 0x3A5CF5, 0xC4DCFF, 0xFF5540, 0xFF9C8A]),
        TextureSpec(id: "horizon", family: .cosmos, seed: 1, palette: [0x11162E, 0x1F4FA8, 0xEAF1FF, 0xFF9276, 0x43C97C]),
        TextureSpec(id: "crescent", family: .cosmos, seed: 2, palette: [0x05080F, 0x1668C8, 0xDCE9FF, 0x4FD8D0, 0xFFFFFF]),
        TextureSpec(id: "polaris", family: .cosmos, seed: 3, palette: [0x14224A, 0x2C5CD0, 0xDDE8FF, 0xFF9A6A, 0xFFFFFF]),
        TextureSpec(id: "orbit", family: .cosmos, seed: 4, palette: [0x0C0E1C, 0x2A68B8, 0xC2D8FA, 0xFF7A30, 0xFFE0A0])
    ]

    static func find(_ id: String) -> TextureSpec? {
        all.first { $0.id == id }
    }
}

enum TextureArt {
    static let aspect = 1.6

    private struct Uniforms {
        var size: SIMD2<UInt32>
        var kind: Int32
        var seed: Float
        var colors: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
    }

    private struct Engine {
        let queue: MTLCommandQueue
        let pipeline: MTLComputePipelineState
    }

    private static let engine: Engine? = {
        guard
            let device = MTLCreateSystemDefaultDevice(),
            let queue = device.makeCommandQueue(),
            let library = try? device.makeLibrary(source: shader, options: nil),
            let function = library.makeFunction(name: "texture_art"),
            let pipeline = try? device.makeComputePipelineState(function: function)
        else { return nil }
        return Engine(queue: queue, pipeline: pipeline)
    }()

    static func image(_ spec: TextureSpec, maxPixel: Int) -> CGImage? {
        let width = min(max(maxPixel, 960), 3840)
        guard let art = render(spec, width: width, height: Int(Double(width) / aspect)) else { return nil }
        return maxPixel < width ? scaled(art, width: maxPixel) : art
    }

    private static func scaled(_ image: CGImage, width: Int) -> CGImage? {
        let height = max(1, Int(Double(width) / aspect))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    private static func render(_ spec: TextureSpec, width: Int, height: Int) -> CGImage? {
        let tones = spec.palette.map { hex in
            SIMD4<Float>(Float((hex >> 16) & 0xFF), Float((hex >> 8) & 0xFF), Float(hex & 0xFF), 255) / 255
        }
        guard
            let engine, tones.count == 5,
            let space = CGColorSpace(name: CGColorSpace.sRGB),
            let output = engine.queue.device.makeBuffer(length: width * height * 4, options: .storageModeShared),
            let commands = engine.queue.makeCommandBuffer(),
            let encoder = commands.makeComputeCommandEncoder()
        else { return nil }
        var uniforms = Uniforms(
            size: SIMD2(UInt32(width), UInt32(height)),
            kind: spec.family.kind,
            seed: spec.seed,
            colors: (tones[0], tones[1], tones[2], tones[3], tones[4])
        )
        encoder.setComputePipelineState(engine.pipeline)
        encoder.setBuffer(output, offset: 0, index: 0)
        encoder.setBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        let side = engine.pipeline.threadExecutionWidth
        let group = MTLSize(width: side, height: max(1, engine.pipeline.maxTotalThreadsPerThreadgroup / side), depth: 1)
        encoder.dispatchThreadgroups(
            MTLSize(width: (width + group.width - 1) / group.width, height: (height + group.height - 1) / group.height, depth: 1),
            threadsPerThreadgroup: group
        )
        encoder.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        guard
            commands.status == .completed,
            let provider = CGDataProvider(data: Data(bytes: output.contents(), count: width * height * 4) as CFData)
        else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
        )
    }

    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;

    struct Uniforms {
        uint2 size;
        int kind;
        float seed;
        float4 colors[5];
    };

    static float hash(float2 p) {
        float3 q = fract(float3(p.xyx) * 0.1031);
        q += dot(q, q.yzx + 33.33);
        return fract((q.x + q.y) * q.z);
    }

    static float noise(float2 p) {
        float2 i = floor(p);
        float2 f = p - i;
        float2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
        float a = hash(i);
        float b = hash(i + float2(1, 0));
        float c = hash(i + float2(0, 1));
        float d = hash(i + float2(1, 1));
        return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
    }

    static float fbm(float2 p, int octaves) {
        float total = 0.0;
        float gain = 0.5;
        float reach = 0.0;
        for (int i = 0; i < octaves; i++) {
            total += gain * noise(p);
            reach += gain;
            p = float2(0.8 * p.x - 0.6 * p.y, 0.6 * p.x + 0.8 * p.y) * 2.03 + 17.3;
            gain *= 0.5;
        }
        return total / reach;
    }

    static float2 turn(float2 p, float angle) {
        float c = cos(angle);
        float s = sin(angle);
        return float2(c * p.x - s * p.y, s * p.x + c * p.y);
    }

    static float3 ramp(constant Uniforms &u, float t) {
        t = clamp(t, 0.0, 1.0) * 4.0;
        int i = min(int(t), 3);
        return mix(u.colors[i].rgb, u.colors[i + 1].rgb, smoothstep(0.0, 1.0, t - float(i)));
    }

    static float3 liquid(float2 p, constant Uniforms &u) {
        float2 s = float2(u.seed * 7.31, u.seed * 3.17);
        float2 q = turn(p, -0.55 + 0.21 * u.seed) * float2(0.9, 1.9);
        float2 a = float2(fbm(q * 1.1 + s, 4), fbm(q * 1.1 + s + 5.2, 4)) - 0.5;
        float2 b = float2(fbm(q + 3.2 * a + s + 1.7, 4), fbm(q + 3.2 * a + s + 9.2, 4)) - 0.5;
        float h = fbm(q + 3.6 * b + s, 4);
        float bands = h * 9.0 + a.x * 3.0;
        float wave = 0.5 + 0.5 * sin(bands * 3.14159);
        float body = smoothstep(0.12, 0.88, wave);
        float tone = 0.08 + 0.62 * body * smoothstep(0.22, 0.62, h + 0.35 * b.y + 0.1);
        float vein = pow(1.0 - abs(2.0 * fract(bands * 1.5 + b.x * 2.0) - 1.0), 14.0);
        tone += 0.3 * vein * body;
        tone -= 0.3 * pow(1.0 - abs(2.0 * fract(bands * 0.5 + 0.3) - 1.0), 10.0);
        return ramp(u, tone);
    }

    constant uchar glyphs[12][7] = {
        {0, 0, 0, 0, 0, 0, 0},
        {0, 0, 0, 0, 0, 12, 12},
        {0, 12, 12, 0, 12, 12, 0},
        {0, 0, 0, 31, 0, 0, 0},
        {0, 4, 4, 31, 4, 4, 0},
        {0, 0, 17, 10, 4, 10, 17},
        {0, 0, 15, 16, 14, 1, 30},
        {15, 16, 16, 14, 1, 1, 30},
        {14, 17, 19, 21, 25, 17, 14},
        {14, 17, 17, 14, 17, 17, 14},
        {10, 10, 31, 10, 31, 10, 10},
        {14, 17, 23, 21, 23, 16, 14}
    };

    static float shape(float2 p, float seed) {
        float2 s = float2(seed * 5.13, seed * 2.71);
        float2 q = turn(p, 0.5 + seed * 0.37) * 1.75;
        float2 a = float2(fbm(q * 1.2 + s, 3), fbm(q * 1.2 + s + 7.7, 3)) - 0.5;
        float ridge = 1.0 - abs(2.0 * fbm(q * float2(0.9, 1.5) + 2.6 * a + s, 4) - 1.0);
        float mass = fbm(q * 0.9 + 1.4 * a + s + 21.0, 3);
        return smoothstep(0.5, 0.97, ridge) * smoothstep(0.26, 0.54, mass);
    }

    static float3 ascii(float2 p, constant Uniforms &u) {
        float2 cell = float2(0.0125, 0.0195);
        float2 id = floor(p / cell);
        float2 local = p / cell - id;
        float2 center = (id + 0.5) * cell;
        float light = shape(center, u.seed);
        float3 under = ramp(u, 0.02 + 0.3 * shape(p + 0.02, u.seed) + 0.12 * fbm(p * 1.5 + u.seed, 3));
        float level = light * 11.0 + (hash(id + u.seed) - 0.5) * 2.2 * step(0.04, light);
        int index = clamp(int(round(level)), 0, 11);
        float2 grid = float2(local.x * 6.0 - 0.5, local.y * 8.4 - 0.7);
        int2 dot = int2(floor(grid));
        float ink = 0.0;
        if (dot.x >= 0 && dot.x < 5 && dot.y >= 0 && dot.y < 7) {
            ink = float((glyphs[index][dot.y] >> (4 - dot.x)) & 1);
        }
        return mix(under, ramp(u, 0.4 + 0.6 * light), ink * (0.35 + 0.65 * light));
    }

    static float3 glass(float2 p, constant Uniforms &u) {
        float ribs = 15.0;
        float x = p.x * ribs;
        float local = fract(x) - 0.5;
        float bend = local * 2.0;
        float2 q = float2(p.x + 0.17 * bend * abs(bend) - 0.05 * bend, p.y);
        float2 s = float2(u.seed * 4.1, u.seed * 1.9);
        float2 a = float2(fbm(q * 0.9 + s, 2), fbm(q * 0.9 + s + 4.4, 2)) - 0.5;
        float t = fbm(q * 0.95 + 1.9 * a + s + 2.0, 2);
        t = smoothstep(0.2, 0.86, t);
        float3 c = ramp(u, t);
        float edge = smoothstep(0.36, 0.5, abs(local));
        c *= 1.0 - 0.32 * edge * step(0.0, local);
        c += 0.13 * smoothstep(0.3, 0.46, -local) * (1.0 - smoothstep(0.46, 0.5, -local));
        return c;
    }

    static float relief(float2 p, float seed) {
        float2 s = float2(seed * 3.7, seed * 6.1);
        float2 q = turn(p, 0.4 + seed * 0.29);
        float2 a = float2(fbm(q * 0.9 + s, 2), fbm(q * 0.9 + s + 3.3, 2)) - 0.5;
        return fbm(q * float2(0.9, 1.5) + 2.4 * a + s, 2);
    }

    static float3 chrome(float2 p, constant Uniforms &u) {
        float e = 0.004;
        float h = relief(p, u.seed);
        float2 g = float2(relief(p + float2(e, 0), u.seed) - h, relief(p + float2(0, e), u.seed) - h) / e;
        float3 n = normalize(float3(-g * 1.5, 1.0));
        float sky = n.y * 0.62 + n.x * 0.38 + h * 1.1;
        float mirror = 0.5 + 0.5 * sin(sky * 7.0 + 1.2);
        float tone = mix(mirror, 0.5 + 0.5 * sin(sky * 15.0 + n.x * 5.0), 0.3);
        float3 c = ramp(u, tone * 0.9);
        float glint = pow(max(0.0, dot(n, normalize(float3(-0.45, -0.55, 0.72)))), 38.0);
        return c + glint * 0.45 * u.colors[4].rgb;
    }

    static float fold(float2 p, float seed) {
        float2 s = float2(seed * 2.9, seed * 5.3);
        float2 q = turn(p, 0.65 + seed * 0.17);
        float bend = fbm(q * float2(0.7, 1.1) + s, 2) * 5.0;
        float wide = sin(q.y * 7.0 + bend * 2.6);
        float fine = sin(q.y * 17.0 + bend * 5.2 + 2.0 * noise(q * 1.7 + s));
        return wide * 0.085 + fine * 0.022 * (0.4 + noise(q * 1.4 + s + 5.0));
    }

    static float3 silk(float2 p, constant Uniforms &u) {
        float e = 0.002;
        float h = fold(p, u.seed);
        float2 g = float2(fold(p + float2(e, 0), u.seed) - h, fold(p + float2(0, e), u.seed) - h) / e;
        float3 n = normalize(float3(-g * 1.5, 1.0));
        float light = 0.5 + 0.5 * dot(n, normalize(float3(-0.55, -0.7, 0.35)));
        float sheen = pow(max(0.0, dot(n, normalize(float3(-0.3, -0.45, 0.84)))), 16.0);
        float depth = smoothstep(-0.1, 0.1, h);
        return ramp(u, 0.6 * pow(light, 1.7) * (0.55 + 0.45 * depth) + 0.42 * sheen);
    }

    static float field(float2 p, float seed) {
        float2 s = float2(seed * 2.3, seed * 4.9);
        float2 a = float2(fbm(p * 1.1 + s, 2), fbm(p * 1.1 + s + 6.1, 2)) - 0.5;
        return smoothstep(0.2, 0.86, fbm(p * 1.25 + 2.4 * a + s, 2));
    }

    static float dots(float2 p, float angle, float pitch, float seed, float shift) {
        float2 q = turn(p, angle) / pitch;
        float2 id = floor(q) + 0.5;
        float level = field(turn(id * pitch, -angle), seed + shift);
        float radius = 0.7 * sqrt(level) * smoothstep(0.02, 0.12, level);
        return 1.0 - smoothstep(radius - 0.05, radius + 0.05, length(q - id));
    }

    static float3 halftone(float2 p, constant Uniforms &u) {
        float3 c = u.colors[0].rgb;
        c = mix(c, u.colors[2].rgb, dots(p, 0.35, 0.021, u.seed, 0.0));
        float level = field(p, u.seed + 1.7);
        float second = dots(p, 1.1, 0.021, u.seed, 1.7) * smoothstep(0.4, 0.7, level);
        return mix(c, u.colors[3].rgb, second);
    }

    static float3 halo(float2 p, constant Uniforms &u) {
        float side = fract(u.seed * 0.5) < 0.25 ? 1.0 : 0.0;
        float2 center = float2(mix(0.4, 1.2, side), 0.5 + 0.2 * sin(u.seed * 2.4));
        float2 d = p - center;
        float radius = 0.5;
        float angle = atan2(d.y, d.x);
        float sway = 0.5 + 0.5 * sin(angle + u.seed * 1.3);
        float reach = mix(0.32, 0.72, sway);
        float t = (length(d) - radius) / reach;
        float3 warm = mix(u.colors[1].rgb, u.colors[2].rgb, smoothstep(0.0, 0.3 + 0.35 * sway, t));
        warm = mix(warm, u.colors[3].rgb, smoothstep(0.12, 0.62, t) * (1.0 - 0.75 * sway));
        float3 c = mix(warm, u.colors[4].rgb, smoothstep(0.18, 1.0, t));
        float3 disk = mix(u.colors[0].rgb, u.colors[2].rgb, 0.4 * smoothstep(0.55, 0.0, length(p - center + float2(0.3, 0.1))) * step(dot(u.colors[4].rgb, float3(0.33)), 0.4));
        return mix(disk, c, smoothstep(-0.035, 0.03, length(d) - radius));
    }

    static float3 ray(float2 p, constant Uniforms &u) {
        float flip = fract(u.seed * 0.5) < 0.25 ? -1.0 : 1.0;
        float2 q = float2((p.x - 0.8) * flip, p.y - 0.5);
        float slope = 0.42 + 0.09 * sin(u.seed * 3.1);
        float d = (q.y - slope * q.x + 0.12 * q.x * q.x + 0.2) / sqrt(1.0 + slope * slope);
        float wide = d > 0.0 ? 0.13 : 0.2;
        float tone = 0.62 * exp(-abs(d) / wide) + 0.42 * exp(-d * d / 0.0011);
        tone += 0.36 * smoothstep(0.55, 1.15, q.y + 0.5 + 0.25 * q.x) * (0.7 + 0.3 * fbm(p * 1.4 + u.seed, 2));
        tone *= 0.82 + 0.3 * fbm(float2(q.x * 1.3 + u.seed, d * 2.0), 2);
        return ramp(u, tone);
    }

    static float3 crystal(float2 p, constant Uniforms &u) {
        float2 q = turn(p, 0.62) * 15.0;
        float2 id = floor(q);
        float2 f = q - id;
        float2 apex = 0.5 + 0.44 * (float2(hash(id + u.seed), hash(id + u.seed + 41.0)) - 0.5);
        float2 v = f - apex;
        float2 a = float2(0, 0) - apex;
        float2 b = float2(1, 0) - apex;
        float2 c = float2(1, 1) - apex;
        float2 e = float2(0, 1) - apex;
        float ca = a.x * v.y - a.y * v.x;
        float cb = b.x * v.y - b.y * v.x;
        float cc = c.x * v.y - c.y * v.x;
        float ce = e.x * v.y - e.y * v.x;
        float face = ca >= 0.0 && cb < 0.0 ? 0.0 : cb >= 0.0 && cc < 0.0 ? 1.0 : cc >= 0.0 && ce < 0.0 ? 2.0 : 3.0;
        float2 key = id * 4.0 + float2(face, u.seed * 9.0);
        float split = step(0.0, dot(v, float2(hash(key + 3.0) - 0.5, hash(key + 8.0) - 0.5)));
        key += split * 57.0;
        float2 tilt = float2(hash(key), hash(key + 19.0)) - 0.5;
        float2 lens = p + tilt * 0.34 + v * 0.05 * (hash(key + 5.0) - 0.5);
        float2 s = float2(u.seed * 3.3, u.seed * 7.7);
        float2 w = float2(fbm(lens * 0.8 + s, 2), fbm(lens * 0.8 + s + 5.0, 2)) - 0.5;
        float t = smoothstep(0.24, 0.76, fbm(lens * 0.95 + 1.6 * w + s, 2));
        float lit = 0.72 + 0.5 * hash(key + 27.0) + 0.35 * dot(v, tilt * 2.0);
        float3 color = ramp(u, t * 0.86) * lit;
        float glint = smoothstep(0.86, 1.0, hash(key + 71.0)) * smoothstep(0.75, 0.0, length(v));
        return color + glint * 0.6 * u.colors[4].rgb;
    }

    static float3 scene(float2 p, constant Uniforms &u) {
        float2 s = float2(u.seed * 6.7, u.seed * 2.9);
        float horizon = 0.62;
        float3 sky = mix(u.colors[0].rgb, u.colors[1].rgb, 0.65 * smoothstep(0.1, horizon, p.y));
        float2 cp = float2(p.x * 1.7, p.y * 3.1) + s;
        float puff = fbm(cp + 0.9 * (fbm(cp * 1.3 + 4.0, 3) - 0.5), 5);
        float cloud = smoothstep(0.47, 0.63, puff);
        float shade = smoothstep(0.42, 0.72, fbm(cp + float2(0.05, 0.16), 5));
        float3 vapor = mix(min(u.colors[1].rgb * 1.08, 1.0), mix(u.colors[0].rgb, u.colors[1].rgb, 0.5), shade * 0.75);
        float3 c = mix(sky, vapor, cloud);

        float far = horizon - 0.13 * fbm(float2(p.x * 1.8 + s.x, 3.0), 4);
        float3 mountain = mix(u.colors[2].rgb, u.colors[0].rgb, 0.45);
        c = mix(c, mountain * (0.85 + 0.3 * noise(p * 30.0)), smoothstep(0.0, 0.006, p.y - far));

        float ground = horizon + 0.05 * (fbm(float2(p.x * 1.3 + s.y, 9.0), 3) - 0.5);
        float depth = clamp((p.y - ground) / (1.0 - ground), 0.0, 1.0);
        float patches = fbm(float2(p.x * 2.2, p.y * 9.0) + s, 4);
        float3 field = mix(u.colors[3].rgb, u.colors[4].rgb, smoothstep(0.35, 0.66, patches));
        float blade = noise(float2(p.x * mix(160.0, 70.0, depth) + 3.0 * noise(p * 14.0), p.y * 16.0 + s.x));
        field *= mix(0.95, 0.62 + 0.72 * blade, depth);
        field = mix(field, u.colors[2].rgb, 0.45 * smoothstep(0.5, 0.72, fbm(p * float2(3.0, 7.0) + s + 30.0, 4)));
        c = mix(c, field, smoothstep(0.0, 0.005, p.y - ground));

        float edge = max(smoothstep(0.5, 0.0, p.x), 0.8 * smoothstep(1.15, 1.6, p.x));
        float crown = 0.03 + 0.5 * edge * (0.45 + 0.75 * fbm(float2(p.x * 5.0 + s.x, 1.0), 2));
        crown += 0.07 * (fbm(p * 22.0 + s, 3) - 0.5) + 0.03 * (noise(p * 75.0) - 0.5);
        float trees = smoothstep(0.0, 0.006, p.y - (ground + 0.03 - crown)) * smoothstep(0.012, 0.0, p.y - ground - 0.05 - 0.03 * noise(float2(p.x * 40.0, 2.0)));
        float leaf = fbm(p * 34.0 + s, 3);
        float3 wood = mix(u.colors[2].rgb * 0.55, mix(u.colors[2].rgb, u.colors[3].rgb, 0.6), smoothstep(0.42, 0.72, leaf));
        return mix(c, wood, trees);
    }

    constant float bayer[16] = {0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5};

    static float3 landscape(float2 p, constant Uniforms &u) {
        if (fract(u.seed * 0.5) < 0.25) {
            float cell = 1.0 / 168.0;
            float2 id = floor(p / cell);
            float3 c = scene((id + 0.5) * cell, u);
            int2 at = int2(id) & 3;
            float threshold = (bayer[at.y * 4 + at.x] + 0.5) / 16.0 - 0.5;
            return floor(clamp(c + threshold * 0.2, 0.0, 1.0) * 6.0 + 0.5) / 6.0;
        }
        float2 spot = p;
        float relief = 0.0;
        float tint = 0.0;
        for (int layer = 0; layer < 2; layer++) {
            float size = layer == 0 ? 0.034 : 0.019;
            float best = layer == 0 ? -1.0 : 0.35;
            float2 home = floor(p / size);
            for (int y = -1; y <= 1; y++) {
                for (int x = -1; x <= 1; x++) {
                    float2 id = home + float2(x, y);
                    float2 key = id + float(layer) * 131.0 + u.seed * 17.0;
                    float rank = hash(key);
                    if (rank <= best) { continue; }
                    float2 center = (id + 0.5 + 0.7 * (float2(hash(key + 7.0), hash(key + 13.0)) - 0.5)) * size;
                    float angle = (center.y > 0.64 ? 1.25 : 0.25) + 1.5 * (noise(center * 5.0 + u.seed) - 0.5) + 0.5 * (hash(key + 23.0) - 0.5);
                    float2 v = turn(p - center, -angle) / size;
                    float ragged = 0.1 * noise(float2(v.y * 18.0, rank * 90.0));
                    if (abs(v.x) > 1.0 - ragged * 2.0 || abs(v.y) > 0.42 - 0.12 * v.x * v.x) { continue; }
                    best = rank;
                    spot = center + (p - center) * 0.25;
                    relief = noise(float2(v.x * 1.6 + rank * 50.0, v.y * 16.0)) - 0.5 - 0.45 * v.y;
                    tint = hash(key + 31.0) - 0.5;
                }
            }
        }
        float weave = sin(p.x * 1000.0) * sin(p.y * 1000.0);
        return scene(spot, u) * (1.0 + 0.24 * relief + 0.14 * tint + 0.03 * weave);
    }

    static float sheet(float d, float sharp, float fall) {
        float t = max(d, 0.0) / fall;
        return smoothstep(-sharp, sharp, d) * exp(-t * t);
    }

    static float bump(float x, float width) {
        return exp(-x * x / (width * width));
    }

    static float bend(float2 q, float rise, float steep, float curve) {
        float t = tanh(steep * q.x);
        float slope = rise * steep * (1.0 - t * t) + 2.0 * curve * q.x;
        return (rise * t + curve * q.x * q.x - q.y) / sqrt(1.0 + slope * slope);
    }

    static float3 flow(float2 p, constant Uniforms &u) {
        float3 deep = u.colors[0].rgb;
        float3 blue = u.colors[1].rgb;
        float3 pale = u.colors[2].rgb;
        float3 warm = u.colors[3].rgb;
        float3 gold = u.colors[4].rgb;
        float2 q = p - float2(0.8, 0.5);
        if (u.seed < 1.5) {
            float d = bend(q, 0.4, 3.4, 0.0);
            float3 c = mix(deep, blue, 0.85 * exp(min(d, 0.0) / 0.16) + 0.25 * smoothstep(0.2, 0.9, q.x));
            float over = smoothstep(-0.006, 0.012 + 0.05 * abs(q.x), d);
            float3 light = mix(mix(pale, blue, smoothstep(0.1, 0.34, d)), deep, smoothstep(0.26, 0.62, d));
            c = mix(c, light, over);
            float lens = bump(q.x - 0.3 - 0.4 * d, 0.36);
            float3 heat = mix(gold, warm, smoothstep(0.015, 0.13, d));
            c = mix(c, mix(pale, float3(1.0, 0.72, 0.8), 0.8), over * 0.9 * bump(q.x - 0.12, 0.55) * bump(d - 0.2, 0.15));
            return mix(c, heat, over * smoothstep(0.12, 0.62, lens) * smoothstep(0.31, 0.12, d));
        }
        if (u.seed < 2.5) {
            float upper = q.y + 0.13 - 0.08 * tanh(3.0 * (q.x + 0.1)) - 0.05 * q.x;
            float lower = q.y + 0.02 + 0.17 * tanh(2.6 * (q.x + 0.12));
            float3 c = mix(blue, deep, smoothstep(0.05, 0.42, -upper + 0.18 * q.x));
            c = mix(c, pale, 0.6 * smoothstep(0.012, -0.012, upper) * exp(min(upper, 0.0) / 0.13));
            float gap = smoothstep(-0.01, 0.02, upper) * smoothstep(0.012, -0.004, lower);
            c = mix(c, mix(deep, pale, bump(q.x - 0.02, 0.2)), gap);
            c = mix(c, mix(warm, gold, 0.5), 0.95 * bump(upper - 0.004, 0.017) * smoothstep(0.32, -0.2, q.x));
            float over = smoothstep(-0.004, 0.01, lower) * smoothstep(-0.012, 0.02, upper);
            c = mix(c, mix(pale, blue, smoothstep(0.22, 0.6, lower)), over);
            float2 h = float2(q.x - 0.42, q.y - 0.16 - 0.1 * q.x);
            float bowl = length(h * float2(h.x > 0.0 ? 0.3 : 1.0, 2.1));
            float ring = bowl - 0.33;
            float glow = (ring < 0.0 ? bump(ring, 0.24) : bump(ring, 0.13)) * smoothstep(-0.13, 0.1, h.y + 0.04 - 0.1 * h.x);
            float3 heat = mix(warm, gold, smoothstep(0.02, -0.16, ring));
            return mix(c, heat, over * 0.95 * glow);
        }
        if (u.seed < 3.5) {
            float d = bend(turn(q, -0.12), 0.34, 2.6, -0.12);
            float e = bend(turn(q - float2(0.16, 0.1), -0.12), 0.42, 3.0, -0.1);
            float3 c = mix(deep, blue, 0.75 * exp(-abs(d + 0.12) / 0.22) + 0.3 * smoothstep(0.0, 0.9, q.x));
            c = mix(c, blue, sheet(d, 0.02, 0.42));
            c = mix(c, pale, sheet(d, 0.012 + 0.06 * abs(q.x), 0.15));
            c = mix(c, warm, 0.8 * bump(d + 0.012, 0.03) * bump(q.x + 0.05, 0.4));
            float under = smoothstep(0.02, -0.02, e);
            float3 body = mix(mix(gold, warm, smoothstep(0.02, 0.1, -e)), mix(deep, blue, 0.5), smoothstep(0.12, 0.34, -e));
            c = mix(c, body, under * smoothstep(-0.1, 0.3, q.x) * smoothstep(-0.5, -0.05, -e));
            return mix(c, pale, 0.95 * bump(e - 0.012, 0.045 + 0.03 * abs(q.x)));
        }
        float d = bend(turn(q, 0.1), 0.36, 2.8, 0.0);
        float3 c = mix(deep * 0.75, deep, smoothstep(-0.5, 0.5, q.y));
        float pinch = 0.12 + 0.34 * smoothstep(0.0, 0.7, abs(q.x - 0.06));
        c = mix(c, blue, 0.95 * sheet(d, 0.03, pinch * 1.55));
        c = mix(c, pale, 0.95 * sheet(d, 0.02, pinch * 0.8) * smoothstep(-0.95, -0.1, q.x));
        c = mix(c, blue, 0.9 * exp(min(d, 0.0) / 0.24) * smoothstep(0.0, -0.03, d) * smoothstep(-0.12, 0.45, q.x));
        float tail = smoothstep(0.02, -0.03, d) * exp(min(d, 0.0) / 0.16) * bump(q.x - 0.2, 0.3);
        c = mix(c, mix(warm, gold, smoothstep(0.1, 0.55, q.x)), tail);
        c = mix(c, warm, 0.85 * bump(d + 0.004, 0.028) * bump(q.x + 0.12, 0.42));
        return mix(c, gold, 0.75 * bump(d - pinch * 0.95, 0.07) * bump(q.x - 0.1, 0.28));
    }

    static float star(float2 v, float size) {
        v = abs(v) / size;
        float core = exp(-dot(v, v) * 14.0);
        float cross = exp(-v.x * 22.0 - v.y * 2.6) + exp(-v.y * 22.0 - v.x * 2.6);
        return min(1.0, core + 0.9 * cross + 0.12 * exp(-length(v) * 3.0));
    }

    static float dust(float2 p, float seed, float amount) {
        float2 cell = p * 190.0;
        float2 id = floor(cell);
        float2 spot = 0.25 + 0.5 * float2(hash(id + seed), hash(id + seed + 37.0));
        return step(1.0 - amount, hash(id + seed + 71.0)) * smoothstep(0.24, 0.05, length(cell - id - spot));
    }

    static float3 cosmos(float2 p, constant Uniforms &u) {
        float3 deep = u.colors[0].rgb;
        float3 blue = u.colors[1].rgb;
        float3 pale = u.colors[2].rgb;
        float3 warm = u.colors[3].rgb;
        float3 gold = u.colors[4].rgb;
        float2 q = p - float2(0.8, 0.5);
        if (u.seed < 1.5) {
            float line = 0.2 + 0.05 * q.x;
            float up = line - q.y;
            float3 c = mix(deep, blue, exp(-max(up, 0.0) / 0.3));
            float comet = q.x - 0.42 + 0.62 * (1.0 - exp(-max(up, 0.0) / 0.13)) + 0.25 * up;
            float beam = comet > 0.0 ? bump(comet, 0.42) : bump(comet, 0.035 + 0.1 * up);
            c = mix(c, pale, 0.9 * beam * exp(-max(up, 0.0) / 0.17));
            c = mix(c, gold, 0.85 * bump(up - 0.1 + 0.12 * (q.x + 0.2), 0.05) * bump(q.x + 0.22, 0.26));
            c = mix(c, warm, 0.95 * bump(up - 0.012 - 0.03 * smoothstep(0.4, -0.5, q.x), 0.034) * smoothstep(0.95, 0.1, q.x));
            c = mix(c, pale, bump(up, 0.012) * smoothstep(-0.2, 0.5, q.x));
            float under = max(-up, 0.0);
            float shaft = q.x - 0.5 + 2.6 * under;
            float3 ground = mix(deep * 0.35, blue, 0.95 * bump(shaft, 0.16 + 1.1 * under) * smoothstep(0.5, 0.05, under));
            ground = mix(ground, warm, 0.7 * bump(shaft, 0.3) * exp(-under / 0.03));
            c = mix(c, ground, smoothstep(-0.004, 0.02 + 0.02 * smoothstep(-0.2, 0.5, q.x), -up));
            return c;
        }
        if (u.seed < 2.5) {
            float2 v = turn(q - float2(-0.3, 0.02), 0.22);
            float d = v.x - sqrt(v.y * v.y * 2.6 + 0.05) + 0.224;
            d /= sqrt(1.0 + 1.6 * smoothstep(0.0, 0.4, abs(v.y)));
            float reach = 1.0 + 1.3 * smoothstep(0.0, 0.6, abs(v.y));
            float3 c = mix(deep, blue, 0.9 * exp(-max(-d, 0.0) / 0.2) * smoothstep(0.3 * reach, 0.04, d));
            c = mix(c, pale, 0.95 * bump(d - 0.035, (d < 0.035 ? 0.04 : 0.06) * reach) * smoothstep(-0.62, 0.0, v.y));
            c = mix(c, warm, 0.6 * bump(d - 0.12, 0.05) * bump(v.y + 0.33, 0.17));
            return c;
        }
        if (u.seed < 3.5) {
            float line = 0.12;
            float y = q.y - line;
            float3 c = mix(mix(deep, blue, 0.62), blue, smoothstep(-0.6, 0.0, y));
            float depth = max(y, 0.0);
            float wave = q.x - 0.05 - 0.26 * sin(depth * 15.0 + 0.6) * exp(-depth * 1.2);
            float3 sea = mix(deep, blue, 0.75 * smoothstep(0.06, 0.4, depth + 0.12 * q.x) + 0.25 * noise(float2(q.x * 2.0, depth * 9.0)));
            sea = mix(sea, pale, 0.92 * bump(wave, 0.09 + 0.7 * depth) * smoothstep(0.0, 0.02, depth) * smoothstep(0.2, 0.09, depth));
            float swell = depth - 0.24 - 0.13 * q.x;
            sea = mix(sea, pale, 0.85 * sheet(swell, 0.05, 0.11) * smoothstep(1.0, -0.3, q.x + 0.3));
            c = mix(c, sea, smoothstep(-0.008, 0.014, y));
            c = mix(c, warm, 0.8 * bump(y - 0.028 - 0.05 * (q.x - 0.2), 0.007) * bump(q.x - 0.22, 0.13));
            return c;
        }
        float rim = length(q - float2(-0.25, 1.5)) - 1.25;
        float air = max(rim, 0.0);
        float day = smoothstep(-1.0, 0.1, q.x);
        float3 c = mix(deep, blue, 0.95 * exp(-air / 0.42));
        c = mix(c, pale, 0.95 * day * exp(-air / 0.13));
        float2 v = turn(q - float2(0.08, -0.17), -0.3);
        float arc = v.y - 0.3 * v.x * v.x + 0.05 * sin(v.x * 4.0);
        float span = smoothstep(0.72, 0.1, abs(v.x));
        c = mix(c, pale, 0.9 * span * (arc < 0.0 ? bump(arc, 0.05 + 0.14 * span) : bump(arc, 0.02)));
        c = mix(c, mix(gold, warm, smoothstep(-0.02, 0.014, arc)), 0.95 * bump(arc - 0.002, 0.018) * bump(v.x - 0.2, 0.26));
        c = mix(c, mix(warm, gold, smoothstep(0.0, 0.03, rim)), 0.95 * bump(rim - 0.004, 0.022) * smoothstep(-0.95, -0.1, q.x));
        c = mix(c, deep * 0.7, smoothstep(0.004, -0.03, rim));
        return c;
    }

    static float3 stars(float2 p, constant Uniforms &u) {
        float3 blue = u.colors[1].rgb;
        float3 pale = u.colors[2].rgb;
        float3 warm = u.colors[3].rgb;
        float3 gold = u.colors[4].rgb;
        float2 q = p - float2(0.8, 0.5);
        if (u.seed < 1.5) {
            return star(q - float2(-0.42, -0.3), 0.024) * mix(blue, pale, 0.5)
                + star(q - float2(0.3, -0.36), 0.026) * pale
                + star(q - float2(0.56, -0.2), 0.02) * warm
                + star(q - float2(-0.1, -0.22), 0.02) * warm
                + star(q - float2(0.12, -0.12), 0.018) * gold
                + star(q - float2(-0.62, -0.08), 0.02) * pale;
        }
        if (u.seed < 2.5) {
            return (star(q - float2(0.02, -0.3), 0.05) + star(q - float2(-0.56, 0.2), 0.042)) * pale;
        }
        if (u.seed < 3.5) {
            return (star(q - float2(0.3, 0.15), 0.03) + star(q - float2(0.02, -0.19), 0.085)) * pale;
        }
        return star(q - float2(-0.5, -0.3), 0.045) * pale;
    }

    static float speckle(float2 g, float seed) {
        return 0.65 * noise(g + seed) + 0.35 * noise(turn(g, 0.9) * 1.7 + seed + 53.0) - 0.5;
    }

    static float3 grainy(float2 p, constant Uniforms &u) {
        float2 g = p * 820.0;
        float s = u.seed * 13.0;
        float2 spray = float2(speckle(g, s + 211.0), speckle(g, s + 467.0));
        float3 c = clamp(u.kind == 10 ? flow(p + spray * 0.013, u) : cosmos(p + spray * 0.013, u), 0.0, 1.0);
        float light = dot(c, float3(0.3, 0.5, 0.2));
        c += speckle(g, s) * (0.12 + 0.08 * light * (1.0 - light) * 4.0);
        float2 cell = p * 430.0;
        float2 id = floor(cell);
        float2 spot = 0.3 + 0.4 * float2(hash(id + s), hash(id + s + 37.0));
        float mote = smoothstep(0.42, 0.12, length(cell - id - spot)) * step(0.94 - 0.1 * light, hash(id + s + 71.0));
        float pick = hash(id + s + 97.0);
        float3 tint = pick < 0.35 ? float3(1.0, 0.42, 0.36) : (pick < 0.5 ? float3(1.0, 0.8, 0.45) : (pick < 0.7 ? float3(0.35, 0.75, 1.0) : float3(1.0)));
        c = mix(c, tint, mote * (0.15 + 0.35 * hash(id + s + 131.0)) * (0.35 + 0.65 * light));
        c += float3(1.0) * dust(p, s, 0.004) * 0.4;
        return u.kind == 11 ? c + stars(p, u) : c;
    }

    static float3 paint(float2 p, constant Uniforms &u) {
        switch (u.kind) {
            case 0: return liquid(p, u);
            case 1: return ascii(p, u);
            case 2: return glass(p, u);
            case 3: return chrome(p, u);
            case 4: return silk(p, u);
            case 5: return halftone(p, u);
            case 6: return halo(p, u);
            case 7: return ray(p, u);
            case 8: return crystal(p, u);
            case 9: return landscape(p, u);
            default: return grainy(p, u);
        }
    }

    kernel void texture_art(device uchar4 *output [[buffer(0)]], constant Uniforms &u [[buffer(1)]], uint2 at [[thread_position_in_grid]]) {
        if (at.x >= u.size.x || at.y >= u.size.y) { return; }
        float3 total = float3(0.0);
        for (int y = 0; y < 2; y++) {
            for (int x = 0; x < 2; x++) {
                float2 spot = float2(at) + (float2(x, y) + 0.5) * 0.5;
                total += clamp(paint(spot / float(u.size.y), u), 0.0, 1.0);
            }
        }
        float3 c = total * 0.25;
        float grain = hash(floor(float2(at) * 1600.0 / float(u.size.y)) + u.seed * 13.0) - 0.5;
        c += grain * (u.kind == 1 || u.kind == 5 || u.kind >= 8 ? 0.012 : (u.kind == 6 || u.kind == 7 ? 0.085 : 0.035));
        output[at.y * u.size.x + at.x] = uchar4(uchar3(clamp(c, 0.0, 1.0) * 255.0 + 0.5), 255);
    }
    """
}
