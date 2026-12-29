#import "../../Vendor/MetalFG/Headers/MetalFGWarper.h"
#import "../../Vendor/MetalFG/Headers/TouchTracker.h"
// Frame generation is compiled and run on the iPhone only. Here it makes frames between two pictures on this Mac.
@implementation MetalFGTouchTracker
+ (instancetype)sharedTracker { static MetalFGTouchTracker *one; static dispatch_once_t once; dispatch_once(&once, ^{ one = [self new]; }); return one; }
- (void)processTouchEvent:(id)event {}
- (simd_float2)normalizedVelocityForScreenSize:(CGSize)size { return simd_make_float2(0, 0); }
- (void)reset {}
@end
static const int W = 960, H = 540;
#define NEED(x, ...) do { if (!(x)) { printf(__VA_ARGS__); printf("\n"); return 1; } } while (0)
// Soft shapes, moved sideways by `shift` pixels.
static uint8_t shade(double x, double y, int channel) {
    double v = sin(x * 0.061 + channel) * cos(y * 0.047) + sin(x * 0.023 + y * 0.031) + 0.5 * sin(x * 0.11 - y * 0.09 + channel * 2);
    return (uint8_t)MAX(0, MIN(255, 128 + v * 48));
}
static NSData *picture(double shift) {
    NSMutableData *data = [NSMutableData dataWithLength:W * H * 4]; uint8_t *p = (uint8_t *)data.mutableBytes;
    for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) { for (int c = 0; c < 3; c++) p[(y * W + x) * 4 + c] = shade(x - shift, y, c); p[(y * W + x) * 4 + 3] = 255; }
    return data;
}
static double difference(const uint8_t *a, NSData *other) {
    const uint8_t *b = (const uint8_t *)other.bytes; double sum = 0; int n = 0;
    for (int y = 120; y < H - 120; y++) for (int x = 160; x < W - 160; x++) { sum += abs(a[(y * W + x) * 4] - b[(y * W + x) * 4]); n++; }
    return sum / n;
}
int main() { @autoreleasepool {
    id<MTLDevice> device = MTLCreateSystemDefaultDevice() ?: MTLCopyAllDevices().firstObject;
    NEED(device, "No graphics here, not checked.");
    id<MTLCommandQueue> queue = [device newCommandQueue];
    id<MTLTexture> (^texture)(NSData *) = ^id<MTLTexture>(NSData *data) {
        id<MTLBuffer> bytes = [device newBufferWithBytes:data.bytes length:data.length options:MTLResourceStorageModeShared];
        MTLTextureDescriptor *plan = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:W height:H mipmapped:NO];
        plan.usage = MTLTextureUsageShaderRead | MTLTextureUsageRenderTarget; plan.storageMode = MTLStorageModePrivate;
        id<MTLTexture> made = [device newTextureWithDescriptor:plan];
        id<MTLCommandBuffer> buffer = [queue commandBuffer]; id<MTLBlitCommandEncoder> blit = [buffer blitCommandEncoder];
        [blit copyFromBuffer:bytes sourceOffset:0 sourceBytesPerRow:W * 4 sourceBytesPerImage:W * H * 4 sourceSize:MTLSizeMake(W, H, 1) toTexture:made destinationSlice:0 destinationLevel:0 destinationOrigin:MTLOriginMake(0, 0, 0)];
        [blit endEncoding]; [buffer commit]; [buffer waitUntilCompleted];
        return made;
    };
    const double step = 12;
    for (NSNumber *phase in @[@0.5, @0.25, @0.75]) {
        MetalFGWarper *warper = [[MetalFGWarper alloc] initWithDevice:device pixelFormat:MTLPixelFormatBGRA8Unorm];
        NEED(warper.isReady, "The shaders don't compile.");
        warper.benchmarkOnly = YES; warper.interpolationPhase = phase.floatValue;
        dispatch_semaphore_t done = dispatch_semaphore_create(0); __block BOOL made = NO, fine = NO;
        warper.frameCompleted = ^(BOOL generated, BOOL success) { made = generated; fine = success; dispatch_semaphore_signal(done); };
        // Three frames: the third also uses the motion found before it.
        for (int frame = 0; frame < 3; frame++) {
            BOOL between = [warper processSourceTexture:texture(picture(frame * step)) outputDrawable:nil];
            NEED(warper.lastFrameSubmitted && between == (frame > 0), "Frame %d wasn't made.", frame);
            dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC));
            NEED(fine && made == (frame > 0), "The GPU refused frame %d.", frame);
        }
        id<MTLBuffer> read = [device newBufferWithLength:W * H * 4 options:MTLResourceStorageModeShared];
        id<MTLCommandBuffer> buffer = [queue commandBuffer]; id<MTLBlitCommandEncoder> blit = [buffer blitCommandEncoder];
        [blit copyFromTexture:warper.benchmarkTexture sourceSlice:0 sourceLevel:0 sourceOrigin:MTLOriginMake(0, 0, 0) sourceSize:MTLSizeMake(W, H, 1) toBuffer:read destinationOffset:0 destinationBytesPerRow:W * 4 destinationBytesPerImage:W * H * 4];
        [blit endEncoding]; [buffer commit]; [buffer waitUntilCompleted];
        const uint8_t *shown = (const uint8_t *)read.contents;
        double right = difference(shown, picture((1 + phase.doubleValue) * step)), before = difference(shown, picture(step)), after = difference(shown, picture(2 * step));
        printf("%.2f: %.2f from the true picture, %.2f from the one before, %.2f from the one after\n", phase.doubleValue, right, before, after);
        NEED(right < before * 0.6 && right < after * 0.6, "The frame in between is not where it should be.");
        [warper resetFrameHistory];
        NEED(![warper processSourceTexture:texture(picture(0)) outputDrawable:nil], "A frame from before the pause was used.");
        dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC));
    }
    printf("Frames in between are made and in the right place.\n");
    return 0;
} }
