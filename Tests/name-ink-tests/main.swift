import Foundation
import Metal
// The effects are compiled on the iPhone, so a mistake in them would only show there. Compiled and drawn here instead.
guard let device = MTLCreateSystemDefaultDevice() ?? MTLCopyAllDevices().first else { print("No graphics here, not checked."); exit(1) }
let library = try device.makeLibrary(source: StrataInkShader.source, options: nil)
let plan = MTLRenderPipelineDescriptor()
plan.vertexFunction = library.makeFunction(name: "ink_vertex")
plan.fragmentFunction = library.makeFunction(name: "ink_fragment")
plan.colorAttachments[0].pixelFormat = .bgra8Unorm
let pipeline = try device.makeRenderPipelineState(descriptor: plan)
let width = 200, height = 120
func texture(_ format: MTLPixelFormat, _ usage: MTLTextureUsage) -> MTLTexture {
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
    descriptor.usage = usage
    return device.makeTexture(descriptor: descriptor)!
}
let area = MTLRegionMake2D(0, 0, width, height)
let picture = texture(.rgba8Unorm, .shaderRead), none = texture(.rgba8Unorm, .shaderRead), field = texture(.rg16Snorm, .shaderRead)
picture.replace(region: area, mipmapLevel: 0, withBytes: [UInt8]((0..<width * height).flatMap { [UInt8($0 % width), 120, 90, 255] }), bytesPerRow: width * 4)
none.replace(region: area, mipmapLevel: 0, withBytes: [UInt8](repeating: 0, count: width * height * 4), bytesPerRow: width * 4)
// A block of 140 by 60 in the middle stands for the letters.
let unit: Float = 60
field.replace(region: area, mipmapLevel: 0, withBytes: (0..<width * height).flatMap { index -> [Int16] in
    let x = abs(Float(index % width) + 0.5 - 100), y = abs(Float(index / width) + 0.5 - 60), away = min(70 - x, 30 - y)
    return [away > 0 ? 32767 : 0, Int16(max(-1, min(1, away / unit)) * 32767)]
}, bytesPerRow: width * 4)
// Each style alone, pairs, and all of them together.
for style in [1, 2, 4, 8, 16, 32, 3, 9, 36, 63] {
    let target = texture(.bgra8Unorm, [.renderTarget, .shaderRead]), pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = target; pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].storeAction = .store
    let buffer = device.makeCommandQueue()!.makeCommandBuffer()!, encoder = buffer.makeRenderCommandEncoder(descriptor: pass)!
    let values: [SIMD4<Float>] = [[0, 0, 200, 120], [200, 120, 200.0 / 120, 1], [Float(style), unit, 0, 0.1], [1, 1.4, -2, 0], [0, 0, 1, 11],
                                  [1, 0.9, 0.7, 1], [0.9, 0.7, 0.3, 1], [0.7, 0.5, 0.2, 1], [0, 0, 1, 0]]
    encoder.setRenderPipelineState(pipeline)
    encoder.setFragmentBytes(values, length: values.count * 16, index: 0)
    encoder.setFragmentTexture(picture, index: 0); encoder.setFragmentTexture(field, index: 1); encoder.setFragmentTexture(none, index: 2)
    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    encoder.endEncoding()
    let read = device.makeBuffer(length: width * height * 4, options: .storageModeShared)!, blit = buffer.makeBlitCommandEncoder()!
    blit.copy(from: target, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0), sourceSize: MTLSize(width: width, height: height, depth: 1),
              to: read, destinationOffset: 0, destinationBytesPerRow: width * 4, destinationBytesPerImage: width * height * 4)
    blit.endEncoding(); buffer.commit(); buffer.waitUntilCompleted()
    precondition(buffer.error == nil)
    let pixels = read.contents().assumingMemoryBound(to: UInt8.self)
    func cover(_ x: Int, _ y: Int) -> UInt8 { pixels[(y * width + x) * 4 + 3] }
    // Drawn where the letters are, and nothing at the edge of the area. A neon tube is clear inside.
    let most = (28..<92).map { cover(100, $0) }.max()!
    precondition(most > 150, "style \(style): \(most)")
    precondition(cover(0, 0) == 0 && cover(199, 119) == 0, "style \(style)")
}
print("Every effect compiles and draws.")
