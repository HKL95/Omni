#import <UIKit/UIKit.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#import <objc/runtime.h>
#import <atomic>
#import <os/lock.h>
#import <TargetConditionals.h>
#import "../Vendor/MetalFG/Headers/MetalFGWarper.h"

// Explicit guest-only entry point. This library has no injection constructor.
static thread_local bool internalDrawable = false;
static IMP originalNext;
static NSMutableDictionary<NSString *, NSValue *> *presentIMPs;
static NSLock *hookLock;
static NSInteger sourceRequest;
static NSHashTable *gameDisplayLinks;
static thread_local bool forwardingPresent = false;
struct PresentForward { bool previous; PresentForward(): previous(forwardingPresent) { forwardingPresent = true; } ~PresentForward() { forwardingPresent = previous; } };
// The game's most recent committed command buffer: used when a game presents its drawable directly
// ([drawable present]) instead of through -[MTLCommandBuffer presentDrawable:] (MoltenVK / Metal 4 style).
static id<MTLCommandBuffer> strataLastCommitted;
static NSLock *strataCommitLock;
static void StrataPresentDirect(id<CAMetalDrawable> drawable) { PresentForward guard; [drawable present]; }
static void StrataOnCompleted(id<MTLCommandBuffer> buffer, BOOL committed, void (^block)(id<MTLCommandBuffer>)) {
    if (!committed) { [buffer addCompletedHandler:block]; return; }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^{ [buffer waitUntilCompleted]; block(buffer); });
}
static NSString *hookKey(Class cls, SEL sel) { return [NSString stringWithFormat:@"%p:%s", cls, sel_getName(sel)]; }
static IMP originalFor(id obj, SEL sel) {
    [hookLock lock]; IMP found = NULL;
    for (Class cls = object_getClass(obj); cls && !found; cls = class_getSuperclass(cls)) found = (IMP)[presentIMPs[hookKey(cls, sel)] pointerValue];
    [hookLock unlock]; return found;
}
@class StrataFGEngine;
static StrataFGEngine *engine;
static void installPresentHooks(Class cls);

// Omni's own output, attached on top of the game's layer (from MetalFG v3.0.0). In-between and real frames are shown
// in it, so the game keeps all of its three drawables. The class name keeps other hooks away from it.
@interface StrataFGOverlayMetalLayer : CAMetalLayer
@end
@implementation StrataFGOverlayMetalLayer
- (id<CAAction>)actionForKey:(NSString *)event { return (id<CAAction>)NSNull.null; }
@end

@interface StrataFGEngine : NSObject {
    dispatch_queue_t _queue;
    os_unfair_lock _lock;        // guards the four below
    MetalFGWarper *_warper;
    __weak CAMetalLayer *_layer;
    StrataFGOverlayMetalLayer *_output;
    __weak CAMetalLayer *_outputHost;
    std::atomic<bool> _attaching, _covering;   // covering: our layer shows something, the game's own frames are hidden under it
    BOOL _benchmark, _showsRate;
    NSInteger _multiplier;       // requested 2, 3 or 4
    std::atomic<int> _effective; // after the display cap; below 2 the game's own frames are shown
    std::atomic<int> _waiting;   // finished frames that are not shown yet
    std::atomic<bool> _metalReady, _disabled, _background, _benchmarking;
    std::atomic<int> _errors;
    std::atomic<double> _pausedUntil;
    double _interval, _lastNative, _started;   // interval and lastNative: only where the game presents
    std::atomic<uint64_t> _native, _generated, _presented, _fallback;
    UILabel *_hud;
    NSURL *_report;
    std::atomic<int> _displayMax;
    std::atomic<bool> _hot;
    NSMapTable<CAMetalLayer *, NSDictionary *> *_surfaceFailures;
}
@property (atomic, copy) NSString *status;
@property (atomic, copy) NSDictionary *surfaceError;
@property (atomic, copy) NSString *skipReason;   // why the last native frame was not used for generation
- (instancetype)initWithConfig:(NSDictionary *)config report:(NSURL *)report;
- (void)prepare:(CAMetalLayer *)layer;
- (BOOL)intercept:(id<CAMetalDrawable>)drawable command:(id<MTLCommandBuffer>)buffer;
- (BOOL)intercept:(id<CAMetalDrawable>)drawable command:(id<MTLCommandBuffer>)buffer committed:(BOOL)committed;
- (void)observePresented:(id<CAMetalDrawable>)drawable;
- (void)report;
- (BOOL)hasMetal;
@end

@implementation StrataFGEngine
- (instancetype)initWithConfig:(NSDictionary *)config report:(NSURL *)report {
    if ((self = [super init])) {
        _benchmark = [config[@"mode"] isEqual:@"benchmark"];
        _showsRate = [config[@"hud"] isEqual:@"1"] || _benchmark;
        _multiplier = [config[@"mode"] isEqual:@"4x"] ? 4 : [config[@"mode"] isEqual:@"3x"] ? 3 : 2;
        _effective = 1; _lock = OS_UNFAIR_LOCK_INIT;
        _queue = dispatch_queue_create("Strata.FrameGeneration", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0));
        _interval = 1.0 / 60; _started = CACurrentMediaTime();
        _surfaceFailures = [NSMapTable weakToStrongObjectsMapTable];
        _report = report; self.status = @"Waiting for a compatible Metal surface";
        [self readDisplay];
        __weak StrataFGEngine *weak = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) { [weak report]; }];
        });
        // iOS refuses graphics work from an app in the background; that is no fault of the game.
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        for (NSString *name in @[UIApplicationDidEnterBackgroundNotification, UIApplicationWillEnterForegroundNotification, UIApplicationDidBecomeActiveNotification]) {
            BOOL leaving = [name isEqual:UIApplicationDidEnterBackgroundNotification];
            [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
                StrataFGEngine *me = weak; if (!me) return;
                me->_background = leaving;
                os_unfair_lock_lock(&me->_lock); MetalFGWarper *warper = me->_warper; os_unfair_lock_unlock(&me->_lock);
                [warper resetFrameHistory];
            }];
        }
    }
    return self;
}
// Low Power Mode holds the screen at 60 Hz, which UIScreen doesn't say.
- (void)readDisplay {
    NSProcessInfo *info = NSProcessInfo.processInfo;
    NSInteger most = MAX(1, UIScreen.mainScreen.maximumFramesPerSecond);
    _displayMax = (int)(info.lowPowerModeEnabled ? MIN(60, most) : most);
    _hot = info.thermalState == NSProcessInfoThermalStateCritical;
}
- (void)prepare:(CAMetalLayer *)layer {
    if (_disabled || !layer.device || layer.drawableSize.width < 250 || layer.drawableSize.height < 150) return;
    os_unfair_lock_lock(&_lock);
    MetalFGWarper *warper = _warper; CAMetalLayer *current = _layer;
    os_unfair_lock_unlock(&_lock);
    if (warper && warper.device == layer.device && warper.pixelFormat == layer.pixelFormat) {
        if (current == layer) return;
        // A game with several surfaces: the largest one is the game, and the same pipeline serves all.
        CGSize now = current.drawableSize, next = layer.drawableSize;
        if (current && now.width * now.height >= next.width * next.height && CACurrentMediaTime() - _lastNative < 1) return;
        os_unfair_lock_lock(&_lock); _layer = layer; os_unfair_lock_unlock(&_lock);
        [warper resetFrameHistory];
        return;
    }
    if (current && current != layer && CACurrentMediaTime() - _lastNative < 1) return;
    NSString *signature = [NSString stringWithFormat:@"%lu:%.0fx%.0f:%p", (unsigned long)layer.pixelFormat, layer.drawableSize.width, layer.drawableSize.height, layer.device];
    NSDictionary *previous; @synchronized(_surfaceFailures) { previous = [_surfaceFailures objectForKey:layer]; }
    if (![previous[@"surfaceSignature"] isEqual:signature]) previous = nil;
    NSInteger attempts = [previous[@"attempts"] integerValue];
    if (attempts >= 3 || [previous[@"retryAfter"] doubleValue] > CACurrentMediaTime()) return;
    NSString *stage = @"initializing optical-flow shaders";
    @try {
        MetalFGWarper *candidate = [[MetalFGWarper alloc] initWithDevice:layer.device pixelFormat:layer.pixelFormat];
        if (!candidate.isReady) @throw [NSException exceptionWithName:@"StrataShaderInitialization" reason:@"Metal did not create a ready optical-flow pipeline" userInfo:nil];
        stage = @"configuring optical-flow parameters";
        candidate.motionScale = 0.5; candidate.disocclusionThreshold = 0.18; candidate.uiSensitivity = 0.035; candidate.motionDeadzone = 0.0003; candidate.benchmarkOnly = _benchmark;
        __weak StrataFGEngine *weak = self;
        candidate.frameCompleted = ^(BOOL made, BOOL success) {
            StrataFGEngine *me = weak; if (!me) return;
            if (made && success) me->_generated.fetch_add(1);
            if (success) me->_errors = 0; else [me failed:@"Generation GPU error"];
            me->_benchmarking = false;
        };
        os_unfair_lock_lock(&_lock); _warper = candidate; _layer = layer; os_unfair_lock_unlock(&_lock);
        _metalReady = true; _benchmarking = false;
        @synchronized(_surfaceFailures) { [_surfaceFailures removeObjectForKey:layer]; }
        if (sourceRequest > 0) dispatch_async(dispatch_get_main_queue(), ^{
            NSArray *links; @synchronized(gameDisplayLinks) { links = gameDisplayLinks.allObjects; }
            for (CADisplayLink *link in links) link.preferredFramesPerSecond = sourceRequest;
        });
        self.status = _benchmark ? @"Uncapped offscreen 2× benchmark" : @"Ready";
    } @catch (NSException *exception) {
        NSString *reason = exception.reason ?: @"No reason supplied";
        if (reason.length > 768) reason = [reason substringToIndex:768];
        NSDictionary *failure = @{@"exception":exception.name ?: @"Unknown", @"reason":reason, @"stage":stage,
            @"layerClass":NSStringFromClass(layer.class), @"pixelFormat":@(layer.pixelFormat),
            @"width":@(layer.drawableSize.width), @"height":@(layer.drawableSize.height),
            @"surfaceSignature":signature, @"attempts":@(attempts + 1), @"retryAfter":@(CACurrentMediaTime() + 5),
            @"sampledAt":@(NSDate.date.timeIntervalSince1970)};
        @synchronized(_surfaceFailures) { [_surfaceFailures setObject:failure forKey:layer]; }
        self.surfaceError = failure;
        self.status = [NSString stringWithFormat:@"Metal setup failed (%ld/3): %@ — %@. Native rendering retained; other surfaces can still initialize.", (long)(attempts + 1), exception.name, reason];
        NSLog(@"[StrataFG] Surface error: %@", failure);
    }
}
- (BOOL)hasMetal { return _metalReady.load() && !_disabled.load(); }
// One bad frame doesn't end it: the game's own frames are shown for a moment, then it starts again.
- (void)failed:(NSString *)reason {
    if (_background) return;
    int count = _errors.fetch_add(1) + 1;
    _pausedUntil = CACurrentMediaTime() + 3;
    if (count >= 4) { _disabled = true; self.status = [reason stringByAppendingString:@"; native rendering retained"]; }
    else self.status = [reason stringByAppendingString:@"; trying again"];
    [self detach];
}
- (void)observePresented:(id<CAMetalDrawable>)drawable {
#if !TARGET_OS_SIMULATOR
    if ([drawable respondsToSelector:@selector(addPresentedHandler:)]) {
        [drawable addPresentedHandler:^(id<MTLDrawable> shown) { if (shown.presentedTime > 0) self->_presented.fetch_add(1); }];
    }
#endif
}

// MARK: The output on top of the game
- (void)detach {
    os_unfair_lock_lock(&_lock);
    StrataFGOverlayMetalLayer *layer = _output; _output = nil; _outputHost = nil;
    MetalFGWarper *warper = _warper;
    os_unfair_lock_unlock(&_lock);
    [warper resetFrameHistory];
    if (!layer) { _covering = false; return; }
    dispatch_async(dispatch_get_main_queue(), ^{
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        [layer removeFromSuperlayer];
        [CATransaction commit];
        os_unfair_lock_lock(&self->_lock); BOOL none = self->_output == nil; os_unfair_lock_unlock(&self->_lock);
        if (none) self->_covering = false;
    });
}
// On the queue. nil while it is being attached; the game's own frame is shown then.
- (CAMetalLayer *)outputFor:(CAMetalLayer *)game source:(id<MTLTexture>)source {
    os_unfair_lock_lock(&_lock);
    StrataFGOverlayMetalLayer *layer = _output; CAMetalLayer *host = _outputHost;
    os_unfair_lock_unlock(&_lock);
    CGSize size = CGSizeMake(source.width, source.height);
    if (layer && host == game && layer.pixelFormat == source.pixelFormat) {
        if (!CGSizeEqualToSize(layer.drawableSize, size)) layer.drawableSize = size;
        if (!CGRectEqualToRect(layer.frame, game.bounds) || layer.contentsScale != game.contentsScale) dispatch_async(dispatch_get_main_queue(), ^{
            [CATransaction begin]; [CATransaction setDisableActions:YES];
            layer.frame = game.bounds; layer.contentsScale = game.contentsScale; layer.contentsGravity = game.contentsGravity;
            [CATransaction commit];
        });
        return layer;
    }
    if (layer) [self detach];
    if (_attaching.exchange(true)) return nil;
    MTLPixelFormat format = source.pixelFormat;
    dispatch_async(dispatch_get_main_queue(), ^{
        StrataFGOverlayMetalLayer *made = [StrataFGOverlayMetalLayer layer];
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        made.device = game.device; made.pixelFormat = format; made.framebufferOnly = NO;
        made.maximumDrawableCount = 3; made.allowsNextDrawableTimeout = YES;
        made.colorspace = game.colorspace;
        if (@available(iOS 16.0, *)) made.wantsExtendedDynamicRangeContent = game.wantsExtendedDynamicRangeContent;
        made.opaque = game.opaque; made.contentsScale = game.contentsScale; made.contentsGravity = game.contentsGravity;
        made.frame = game.bounds; made.drawableSize = size;
        // Empty until its first frame, so the game stays visible meanwhile.
        // At the bottom, so buttons and text fields that the game keeps in the same view stay above it.
        [game insertSublayer:made atIndex:0];
        [CATransaction commit];
        os_unfair_lock_lock(&self->_lock); self->_output = made; self->_outputHost = game; os_unfair_lock_unlock(&self->_lock);
        self->_attaching = false;
    });
    return nil;
}

// MARK: Frames
// How many frames to show for each real one. The rate is smoothed, so one slow frame doesn't change it.
- (int)effectiveNow {
    double now = CACurrentMediaTime(), dt = now - _lastNative;
    BOOL first = _lastNative == 0; _lastNative = now;
    if (!first && dt > 0.125) {
        os_unfair_lock_lock(&_lock); MetalFGWarper *warper = _warper; os_unfair_lock_unlock(&_lock);
        dispatch_async(_queue, ^{ [warper resetFrameHistory]; });   // a pause or a loading screen: nothing in between to show
    } else if (!first && dt > 0.003) {
        double weight = dt > MAX(2.5 * _interval, _interval + 0.025) ? 0.04 : 0.15;
        _interval = _interval * (1 - weight) + dt * weight;
    }
    if (_benchmark) return 2;
    // Never more than the screen can show between two real frames. A little slack once it runs, so it doesn't flicker on and off.
    double room = _interval * _displayMax.load();
    int fit = (int)floor(room + (_effective.load() >= 2 ? 0.25 : 0.12));
    return MIN((int)_multiplier, fit);
}
- (BOOL)intercept:(id<CAMetalDrawable>)drawable command:(id<MTLCommandBuffer>)buffer { return [self intercept:drawable command:buffer committed:NO]; }
- (BOOL)intercept:(id<CAMetalDrawable>)drawable command:(id<MTLCommandBuffer>)buffer committed:(BOOL)committed {
    os_unfair_lock_lock(&_lock);
    MetalFGWarper *warper = _warper; CAMetalLayer *layer = _layer;
    os_unfair_lock_unlock(&_lock);
    NSString *skip = _disabled ? @"engine stopped after an error" : _background ? @"in the background" : !warper.isReady ? @"optical-flow pipeline not ready"
        : drawable.layer != layer ? @"frame from a different Metal layer" : drawable.texture.framebufferOnly ? @"write-only (framebufferOnly) surface"
        : drawable.texture.pixelFormat != warper.pixelFormat ? @"the surface changed its format"
        : [buffer.label hasPrefix:@"com.metalfg."] ? @"internal frame" : nil;
    if (skip) {
        // Ours must not stay on top of frames the game now shows itself.
        os_unfair_lock_lock(&_lock); BOOL covered = _output && drawable.layer == _outputHost; os_unfair_lock_unlock(&_lock);
        if (covered && !_background) [self detach];
        self.skipReason = skip; return NO;
    }
    int effective = [self effectiveNow];
    NSString *pause = _hot ? @"Paused while the iPhone is too hot" : CACurrentMediaTime() < _pausedUntil.load() ? self.status
        : effective < 2 ? @"Native cadence already near display limit; interpolation bypassed" : nil;
    self.skipReason = nil;
    if (_benchmark || pause) {
        [self observePresented:drawable];
        if (pause) { self.status = pause; _effective = 1; if (_covering) [self detach]; }
        // In benchmark mode the real native frame presents normally; only GPU generation is offscreen.
        BOOL measure = !pause && !_benchmarking.exchange(true);
        StrataOnCompleted(buffer, committed, ^(id<MTLCommandBuffer> cb) {
            if (cb.status != MTLCommandBufferStatusCompleted) { if (measure) self->_benchmarking = false; return; }
            self->_native.fetch_add(1);
            if (measure) dispatch_async(self->_queue, ^{ @autoreleasepool {
                warper.sourceOwner = drawable;
                [warper processSourceTexture:drawable.texture outputDrawable:nil];
                warper.sourceOwner = nil;
                if (!warper.lastFrameSubmitted) self->_benchmarking = false;
            } });
        });
        return NO;
    }
    _effective = effective;
    self.status = effective < _multiplier ? [NSString stringWithFormat:@"%d× (capped from %ld× by the %d Hz display)", effective, (long)_multiplier, _displayMax.load()]
        : [NSString stringWithFormat:@"%d× interpolation active", effective];
    // Whole refreshes, a touch less: asking for slightly more than one would cost a second one.
    double most = _displayMax.load(), refreshes = MAX(1.0, floor(_interval / effective * most + 0.25));
    CFTimeInterval hold = refreshes / most - 0.0005;
    StrataOnCompleted(buffer, committed, ^(id<MTLCommandBuffer> cb) {
        BOOL drawn = cb.status == MTLCommandBufferStatusCompleted;
        if (!drawn) return;
        self->_native.fetch_add(1); self->_waiting.fetch_add(1);
        dispatch_async(self->_queue, ^{ @autoreleasepool {
            int behind = self->_waiting.fetch_sub(1) - 1;
            [self show:drawable warper:warper count:effective hold:hold behind:behind];
        } });
    });
    return YES;
}
// On the queue, once the game's frame is finished. Every frame goes straight into our output's own line of drawables,
// and iOS keeps each one on screen for its share of the time.
- (void)show:(id<CAMetalDrawable>)drawable warper:(MetalFGWarper *)warper count:(int)count hold:(CFTimeInterval)hold behind:(int)behind {
    id<MTLTexture> source = drawable.texture;
    BOOL stopped = _background || _disabled || CACurrentMediaTime() < _pausedUntil.load();
    CAMetalLayer *output = stopped ? nil : [self outputFor:drawable.layer source:source];
    if (!output) {
        if (_background) return;
        [self observePresented:drawable];
        StrataPresentDirect(drawable); _fallback.fetch_add(1);
        return;
    }
    // Two or more frames behind: leave this one out rather than add delay.
    if (behind > 1) { _fallback.fetch_add(1); return; }
    @try {
        id<CAMetalDrawable> next = [self nextFrom:output];
        if (!next) { _fallback.fetch_add(1); return; }
        warper.interpolationPhase = 1.0f / (float)count;
        warper.presentationDuration = hold;
        warper.sourceOwner = drawable;   // the game gets its drawable back only after the GPU has read it
        [self observePresented:next];
        BOOL between = [warper processSourceTexture:source outputDrawable:next];
        warper.sourceOwner = nil;
        if (!warper.lastFrameSubmitted) { [self failed:@"Generation allocation failed"]; return; }
        _covering = true;
        if (!between) return;   // the first frame, shown as it is
        for (int index = 2; index <= count; index++) {
            if (_waiting.load() > 0) { _fallback.fetch_add(1); return; }   // the next frame is already here: go on to it
            next = [self nextFrom:output];
            if (!next) return;
            [self observePresented:next];
            if (index == count) [warper presentCachedNativeFrameToDrawable:next];
            else if ([warper renderInterpolatedPhase:(float)index / (float)count toDrawable:next]) _generated.fetch_add(1);
        }
    } @catch (NSException *exception) {
        NSLog(@"[StrataFG] %@", exception);
        [self failed:@"Generation error"];
    }
}
- (id<CAMetalDrawable>)nextFrom:(CAMetalLayer *)layer {
    internalDrawable = true;
    id<CAMetalDrawable> next = [layer nextDrawable];
    internalDrawable = false;
    return next;
}
- (void)report {
    [self readDisplay];
    double elapsed = MAX(0.001, CACurrentMediaTime() - _started);
    double native = _native.exchange(0) / elapsed, generated = _generated.exchange(0) / elapsed, shown = _presented.exchange(0) / elapsed;
    int effective = _benchmark ? 2 : _effective.load(), most = _displayMax.load();
    _started = CACurrentMediaTime();
    NSDictionary *data = @{@"schema":@1, @"pid":@(getpid()), @"sampledAt":@(NSDate.date.timeIntervalSince1970), @"nativeGPUFPS":@(native), @"generatedGPUFPS":@(generated), @"computedFPS":@(native + generated), @"presentedFPS":@(shown), @"displayMaximumHz":@(most), @"benchmark":@(_benchmark), @"status":self.status ?: @"Starting", @"skipReason":self.skipReason ?: @"", @"fallbackFrames":@(_fallback.load()), @"surfaceError":self.surfaceError ?: @{}, @"revision":@58, @"multiplier":@(_multiplier), @"effectiveMultiplier":@(effective)};
    NSData *json = [NSJSONSerialization dataWithJSONObject:data options:NSJSONWritingPrettyPrinted error:nil];
    [json writeToURL:_report options:NSDataWritingAtomic error:nil];
    if (!_showsRate || !_metalReady) return;
    UIWindow *window = nil;
    for (UIWindowScene *scene in UIApplication.sharedApplication.connectedScenes) if ([scene isKindOfClass:UIWindowScene.class]) for (UIWindow *candidate in scene.windows) if (candidate.isKeyWindow) window = candidate;
    if (!window) return;
    if (!_hud) { _hud = [[UILabel alloc] initWithFrame:CGRectMake(12, 54, 330, 66)]; _hud.numberOfLines = 3; _hud.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightMedium]; _hud.textColor = UIColor.whiteColor; _hud.backgroundColor = [UIColor.blackColor colorWithAlphaComponent:0.7]; _hud.layer.cornerRadius = 10; _hud.clipsToBounds = YES; _hud.userInteractionEnabled = NO; }
    if (_hud.superview != window) [window addSubview:_hud];
    _hud.text = [NSString stringWithFormat:@" FG %d× %@ | GPU %.0f + %.0f = %.0f\n Presented %.0f / %d Hz\n %@", effective, _benchmark ? @"BENCH" : @"", native, generated, native + generated, shown, most, self.skipReason ? [@"Skipped: " stringByAppendingString:self.skipReason] : (self.status ?: @"Starting")];
}
@end

static BOOL route(id object, id drawable) {
    return !forwardingPresent && engine && [drawable conformsToProtocol:@protocol(CAMetalDrawable)] && ![objc_getAssociatedObject(drawable, &kMetalFGIsSyntheticKey) boolValue] && [engine intercept:drawable command:object];
}
static BOOL routeDirect(id drawable) {
    if (forwardingPresent || !engine || [objc_getAssociatedObject(drawable, &kMetalFGIsSyntheticKey) boolValue]) return NO;
    id<MTLCommandBuffer> buffer; [strataCommitLock lock]; buffer = strataLastCommitted; [strataCommitLock unlock];
    if (!buffer) { engine.skipReason = @"direct present before any committed command buffer"; return NO; }
    return [engine intercept:drawable command:buffer committed:YES];
}
static void installDrawableHooks(Class cls) {
    if (!cls) return;
    for (NSString *name in @[@"present", @"presentAtTime:", @"presentAfterMinimumDuration:"]) {
        SEL sel = NSSelectorFromString(name); [hookLock lock];
        if (presentIMPs[hookKey(cls, sel)]) { [hookLock unlock]; continue; }
        Method method = class_getInstanceMethod(cls, sel);
        if (!method) { [hookLock unlock]; continue; }
        IMP old = method_getImplementation(method), replacement;
        if ([name isEqualToString:@"present"]) replacement = imp_implementationWithBlock(^(id drawable) { if (!routeDirect(drawable)) { PresentForward guard; ((void(*)(id,SEL))originalFor(drawable, sel))(drawable, sel); } });
        else replacement = imp_implementationWithBlock(^(id drawable, CFTimeInterval time) { if (!routeDirect(drawable)) { PresentForward guard; ((void(*)(id,SEL,CFTimeInterval))originalFor(drawable, sel))(drawable, sel, time); } });
        presentIMPs[hookKey(cls, sel)] = [NSValue valueWithPointer:(const void *)old];
        if (!class_addMethod(cls, sel, replacement, method_getTypeEncoding(method))) method_setImplementation(class_getInstanceMethod(cls, sel), replacement);
        [hookLock unlock];
    }
}
static void installCommitHook(Class cls) {
    if (!cls) return;
    SEL sel = @selector(commit); [hookLock lock];
    if (presentIMPs[hookKey(cls, sel)]) { [hookLock unlock]; return; }
    Method method = class_getInstanceMethod(cls, sel);
    if (!method) { [hookLock unlock]; return; }
    IMP old = method_getImplementation(method);
    IMP replacement = imp_implementationWithBlock(^(id buffer) {
        if (![[(id<MTLCommandBuffer>)buffer label] hasPrefix:@"com.metalfg."]) { [strataCommitLock lock]; strataLastCommitted = buffer; [strataCommitLock unlock]; }
        ((void(*)(id,SEL))originalFor(buffer, sel))(buffer, sel);
    });
    presentIMPs[hookKey(cls, sel)] = [NSValue valueWithPointer:(const void *)old];
    if (!class_addMethod(cls, sel, replacement, method_getTypeEncoding(method))) method_setImplementation(class_getInstanceMethod(cls, sel), replacement);
    [hookLock unlock];
}
static void installPresentHooks(Class cls) {
    if (!cls) return;
    installCommitHook(cls);
    SEL plain = @selector(presentDrawable:), timed = @selector(presentDrawable:atTime:), duration = @selector(presentDrawable:afterMinimumDuration:);
    for (NSString *name in @[@"presentDrawable:", @"presentDrawable:atTime:", @"presentDrawable:afterMinimumDuration:"]) {
        SEL sel = NSSelectorFromString(name); [hookLock lock];
        if (presentIMPs[hookKey(cls, sel)]) { [hookLock unlock]; continue; }
        Method method = class_getInstanceMethod(cls, sel);
        if (!method) { [hookLock unlock]; continue; }
        IMP old = method_getImplementation(method), replacement;
        if (sel == plain) replacement = imp_implementationWithBlock(^(id object, id drawable) { if (!route(object, drawable)) { PresentForward guard; ((void(*)(id,SEL,id))originalFor(object, plain))(object, plain, drawable); } });
        else if (sel == timed) replacement = imp_implementationWithBlock(^(id object, id drawable, CFTimeInterval time) { if (!route(object, drawable)) { PresentForward guard; ((void(*)(id,SEL,id,CFTimeInterval))originalFor(object, timed))(object, timed, drawable, time); } });
        else replacement = imp_implementationWithBlock(^(id object, id drawable, CFTimeInterval time) { if (!route(object, drawable)) { PresentForward guard; ((void(*)(id,SEL,id,CFTimeInterval))originalFor(object, duration))(object, duration, drawable, time); } });
        presentIMPs[hookKey(cls, sel)] = [NSValue valueWithPointer:(const void *)old];
        if (!class_addMethod(cls, sel, replacement, method_getTypeEncoding(method))) method_setImplementation(class_getInstanceMethod(cls, sel), replacement);
        [hookLock unlock];
    }
}

extern "C" __attribute__((visibility("default"))) void StrataFrameGenStart(NSDictionary *config, NSString *directory) {
    if (engine || ![@[@"2x", @"3x", @"4x", @"benchmark"] containsObject:config[@"mode"]]) return;
    hookLock = [NSLock new]; presentIMPs = [NSMutableDictionary new]; strataCommitLock = [NSLock new];
    [[NSFileManager defaultManager] createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:nil];
    engine = [[StrataFGEngine alloc] initWithConfig:config report:[NSURL fileURLWithPath:[directory stringByAppendingPathComponent:@"latest.json"]]];
    sourceRequest = [config[@"sourceFPS"] integerValue];
    if (sourceRequest > 0) {
        gameDisplayLinks = [NSHashTable weakObjectsHashTable];
        sourceRequest = MIN(sourceRequest, UIScreen.mainScreen.maximumFramesPerSecond);
        Method method = class_getInstanceMethod(CADisplayLink.class, @selector(setPreferredFramesPerSecond:));
        IMP old = method_getImplementation(method);
        method_setImplementation(method, imp_implementationWithBlock(^(id obj, NSInteger value) {
            @synchronized(gameDisplayLinks) { [gameDisplayLinks addObject:obj]; }
            ((void(*)(id,SEL,NSInteger))old)(obj,@selector(setPreferredFramesPerSecond:),[engine hasMetal] ? sourceRequest : value);
        }));
        Method rangeMethod = class_getInstanceMethod(CADisplayLink.class, @selector(setPreferredFrameRateRange:));
        IMP rangeOld = method_getImplementation(rangeMethod);
        method_setImplementation(rangeMethod, imp_implementationWithBlock(^(id obj, CAFrameRateRange range) {
            @synchronized(gameDisplayLinks) { [gameDisplayLinks addObject:obj]; }
            if ([engine hasMetal]) range = CAFrameRateRangeMake(sourceRequest, sourceRequest, sourceRequest);
            ((void(*)(id,SEL,CAFrameRateRange))rangeOld)(obj,@selector(setPreferredFrameRateRange:),range);
        }));
    }
    Method next = class_getInstanceMethod(CAMetalLayer.class, @selector(nextDrawable)); originalNext = method_getImplementation(next);
    method_setImplementation(next, imp_implementationWithBlock(^id(CAMetalLayer *layer) {
        if (!internalDrawable && layer.device && layer.drawableSize.width >= 250 && layer.drawableSize.height >= 150) {
            layer.framebufferOnly = NO; layer.maximumDrawableCount = 3; layer.allowsNextDrawableTimeout = YES;
            [engine prepare:layer];
            static id<MTLDevice> hookedDevice;
            if (hookedDevice != layer.device) {
                hookedDevice = layer.device;
                id<MTLCommandQueue> probe = [layer.device newCommandQueue];
                installPresentHooks(object_getClass([probe commandBuffer]));
                installPresentHooks(object_getClass([probe commandBufferWithUnretainedReferences]));
                installPresentHooks(object_getClass([probe commandBufferWithDescriptor:[MTLCommandBufferDescriptor new]]));
            }
        }
        id drawable = ((id(*)(id,SEL))originalNext)(layer,@selector(nextDrawable));
        if (!internalDrawable && drawable) objc_setAssociatedObject(drawable, &kMetalFGIsSyntheticKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (drawable) { static Class hookedDrawable; if (object_getClass(drawable) != hookedDrawable) { hookedDrawable = object_getClass(drawable); installDrawableHooks(hookedDrawable); } }
        return drawable;
    }));
    [engine report];
}
