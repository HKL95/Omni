#import "StrataGameSound.h"
#import <AudioToolbox/AudioToolbox.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import <stdatomic.h>
#import <unistd.h>
#import "../litehook/src/litehook.h"

static NSUserDefaults *StrataSoundDefaults;
static atomic_bool StrataMuted;
/// The silent mode setting the session was last set for.
static BOOL StrataSynced;

#pragma mark Muting: what the game plays is emptied or turned down on its way out

/// After an output unit has drawn its sound, it is emptied.
static OSStatus StrataSilence(void *context, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *time, UInt32 bus, UInt32 frames, AudioBufferList *data) {
    if (bus != 0 || !data || !flags || !(*flags & kAudioUnitRenderAction_PostRender) || !atomic_load(&StrataMuted)) return noErr;
    for (UInt32 i = 0; i < data->mNumberBuffers; i++) if (data->mBuffers[i].mData) memset(data->mBuffers[i].mData, 0, data->mBuffers[i].mDataByteSize);
    *flags |= kAudioUnitRenderAction_OutputIsSilence;
    return noErr;
}
static OSStatus StrataOutputUnitStart(AudioUnit unit) {
    // Once for each unit, however often it starts.
    AudioUnitRemoveRenderNotify(unit, StrataSilence, NULL);
    AudioUnitAddRenderNotify(unit, StrataSilence, NULL);
    return AudioOutputUnitStart(unit);
}
/// Sound queues have only a volume. The game's own is kept and put back.
static NSMutableDictionary<NSValue *, NSNumber *> *StrataQueues;
static void StrataTurnQueue(AudioQueueRef queue) {
    NSValue *key = [NSValue valueWithPointer:queue];
    @synchronized (StrataQueues) {
        NSNumber *kept = StrataQueues[key];
        if (atomic_load(&StrataMuted)) {
            AudioQueueParameterValue now = 1;
            if (!kept && AudioQueueGetParameter(queue, kAudioQueueParam_Volume, &now) == noErr) StrataQueues[key] = @(now);
            AudioQueueSetParameter(queue, kAudioQueueParam_Volume, 0);
        } else if (kept) {
            AudioQueueSetParameter(queue, kAudioQueueParam_Volume, kept.floatValue);
            [StrataQueues removeObjectForKey:key];
        }
    }
}
static NSMutableSet<NSValue *> *StrataOpenQueues;
static OSStatus StrataQueueStart(AudioQueueRef queue, const AudioTimeStamp *time) {
    @synchronized (StrataQueues) { [StrataOpenQueues addObject:[NSValue valueWithPointer:queue]]; }
    StrataTurnQueue(queue);
    return AudioQueueStart(queue, time);
}
static OSStatus StrataQueueDispose(AudioQueueRef queue, Boolean now) {
    @synchronized (StrataQueues) {
        NSValue *key = [NSValue valueWithPointer:queue];
        [StrataOpenQueues removeObject:key]; [StrataQueues removeObjectForKey:key];
    }
    return AudioQueueDispose(queue, now);
}
/// The players of AVFoundation, which don't go through the calls above from inside the game.
static NSHashTable *StrataPlayers;
static const char StrataVolumeKept;
static void StrataTurnPlayer(id player) {
    BOOL muted = atomic_load(&StrataMuted);
    NSNumber *kept = objc_getAssociatedObject(player, &StrataVolumeKept);
    if ([player isKindOfClass:AVPlayer.class]) {
        AVPlayer *video = player;
        if (muted && !kept) { objc_setAssociatedObject(player, &StrataVolumeKept, @(video.muted), OBJC_ASSOCIATION_RETAIN); video.muted = YES; }
        else if (!muted && kept) { video.muted = kept.boolValue; objc_setAssociatedObject(player, &StrataVolumeKept, nil, OBJC_ASSOCIATION_RETAIN); }
        return;
    }
    // AVAudioPlayer, and the main mixer of an AVAudioEngine.
    NSString *volume = [player isKindOfClass:AVAudioPlayer.class] ? @"volume" : @"outputVolume";
    if (muted) {
        float now = [[player valueForKey:volume] floatValue];
        if (!kept || now > 0) objc_setAssociatedObject(player, &StrataVolumeKept, @(now), OBJC_ASSOCIATION_RETAIN);
        [player setValue:@0 forKey:volume];
    } else if (kept) {
        [player setValue:kept forKey:volume];
        objc_setAssociatedObject(player, &StrataVolumeKept, nil, OBJC_ASSOCIATION_RETAIN);
    }
}
static void StrataKeepPlayer(id player) {
    if (!player) return;
    @synchronized (StrataPlayers) { [StrataPlayers addObject:player]; }
    StrataTurnPlayer(player);
}
static void StrataSwizzle(Class cls, SEL selector, id (^make)(IMP original)) {
    Method method = class_getInstanceMethod(cls, selector);
    if (method) method_setImplementation(method, imp_implementationWithBlock(make(method_getImplementation(method))));
}

#pragma mark The audio session: silent mode, and games side by side

static const char StrataWanted;
/// What the game asked for, turned into what Omni's settings ask for. Recording is left as it is.
static void StrataAdjust(AVAudioSessionCategory *category, AVAudioSessionMode *mode, AVAudioSessionCategoryOptions *options) {
    if ([*category isEqualToString:AVAudioSessionCategoryRecord] || [*category isEqualToString:AVAudioSessionCategoryMultiRoute]) return;
    if ([*category isEqualToString:AVAudioSessionCategoryPlayAndRecord]) { if (options) *options |= AVAudioSessionCategoryOptionMixWithOthers; return; }
    BOOL sync = [StrataSoundDefaults boolForKey:StrataSoundSyncKey];
    // The ambient kind is silent in silent mode, the playback kind is not.
    *category = sync ? AVAudioSessionCategoryAmbient : AVAudioSessionCategoryPlayback;
    if (mode) *mode = AVAudioSessionModeDefault;
    // Never stops another game's sound.
    if (options) *options = AVAudioSessionCategoryOptionMixWithOthers;
}
/// The session's own ways of setting a category call each other. Only the outermost is changed.
static __thread BOOL StrataSetting;
typedef BOOL (*StrataSetAll)(id, SEL, AVAudioSessionCategory, AVAudioSessionMode, AVAudioSessionCategoryOptions, NSError **);
static StrataSetAll StrataSetCategory;
static BOOL StrataSet(AVAudioSession *session, AVAudioSessionCategory category, AVAudioSessionMode mode, AVAudioSessionCategoryOptions options, NSError **error) {
    objc_setAssociatedObject(session, &StrataWanted, @[category ?: AVAudioSessionCategorySoloAmbient, mode ?: AVAudioSessionModeDefault, @(options)], OBJC_ASSOCIATION_RETAIN);
    StrataAdjust(&category, &mode, &options);
    StrataSetting = YES;
    BOOL done = StrataSetCategory(session, @selector(setCategory:mode:options:error:), category, mode, options, error);
    StrataSetting = NO;
    return done;
}
static void StrataHookSession(void) {
    Class cls = AVAudioSession.class;
    Method all = class_getInstanceMethod(cls, @selector(setCategory:mode:options:error:));
    if (!all) return;
    StrataSetCategory = (StrataSetAll)method_getImplementation(all);
    method_setImplementation(all, imp_implementationWithBlock(^BOOL(AVAudioSession *session, AVAudioSessionCategory category, AVAudioSessionMode mode, AVAudioSessionCategoryOptions options, NSError **error) {
        if (StrataSetting) return StrataSetCategory(session, @selector(setCategory:mode:options:error:), category, mode, options, error);
        return StrataSet(session, category, mode, options, error);
    }));
    StrataSwizzle(cls, @selector(setCategory:error:), ^id(IMP original) {
        return ^BOOL(AVAudioSession *session, AVAudioSessionCategory category, NSError **error) {
            if (StrataSetting) return ((BOOL (*)(id, SEL, id, NSError **))original)(session, @selector(setCategory:error:), category, error);
            return StrataSet(session, category, session.mode, 0, error);
        };
    });
    StrataSwizzle(cls, @selector(setCategory:withOptions:error:), ^id(IMP original) {
        return ^BOOL(AVAudioSession *session, AVAudioSessionCategory category, AVAudioSessionCategoryOptions options, NSError **error) {
            if (StrataSetting) return ((BOOL (*)(id, SEL, id, NSUInteger, NSError **))original)(session, @selector(setCategory:withOptions:error:), category, options, error);
            return StrataSet(session, category, session.mode, options, error);
        };
    });
    StrataSwizzle(cls, @selector(setCategory:mode:routeSharingPolicy:options:error:), ^id(IMP original) {
        return ^BOOL(AVAudioSession *session, AVAudioSessionCategory category, AVAudioSessionMode mode, AVAudioSessionRouteSharingPolicy policy, AVAudioSessionCategoryOptions options, NSError **error) {
            if (StrataSetting) return ((BOOL (*)(id, SEL, id, id, NSUInteger, NSUInteger, NSError **))original)(session, @selector(setCategory:mode:routeSharingPolicy:options:error:), category, mode, policy, options, error);
            return StrataSet(session, category, mode, options, error);
        };
    });
}
/// Applies the settings to what the game has asked for so far.
static void StrataApplySession(void) {
    AVAudioSession *session = AVAudioSession.sharedInstance;
    NSArray *wanted = objc_getAssociatedObject(session, &StrataWanted);
    AVAudioSessionCategory category = wanted ? wanted[0] : session.category;
    AVAudioSessionMode mode = wanted ? wanted[1] : session.mode;
    AVAudioSessionCategoryOptions options = wanted ? [wanted[2] unsignedIntegerValue] : session.categoryOptions;
    NSError *error = nil;
    if (!StrataSetCategory || !StrataSet(session, category, mode, options, &error)) NSLog(@"[Strata] game sound session: %@", error);
}

#pragma mark Listening to Omni

static void StrataReadSound(void) {
    [StrataSoundDefaults synchronize];
    BOOL off = [StrataSoundDefaults boolForKey:StrataSoundsOffKey];
    BOOL behind = [[StrataSoundDefaults arrayForKey:StrataQuietGamesKey] containsObject:@(getpid())];
    atomic_store(&StrataMuted, off || behind);
    NSArray *players, *queues;
    @synchronized (StrataPlayers) { players = StrataPlayers.allObjects; }
    @synchronized (StrataQueues) { queues = StrataOpenQueues.allObjects; }
    for (id player in players) StrataTurnPlayer(player);
    for (NSValue *queue in queues) StrataTurnQueue(queue.pointerValue);
}
static void StrataSoundHeard(CFNotificationCenterRef center, void *observer, CFNotificationName name, const void *object, CFDictionaryRef info) {
    dispatch_async(dispatch_get_main_queue(), ^{
        StrataReadSound();
        // The session is only set again when the silent switch's setting changed.
        BOOL now = [StrataSoundDefaults boolForKey:StrataSoundSyncKey];
        if (now != StrataSynced) { StrataSynced = now; StrataApplySession(); }
    });
}

void StrataStartGameSound(NSString *group) {
    static dispatch_once_t once;
    if (!group) return;
    dispatch_once(&once, ^{
        StrataSoundDefaults = [[NSUserDefaults alloc] initWithSuiteName:group];
        StrataPlayers = [NSHashTable weakObjectsHashTable];
        StrataQueues = [NSMutableDictionary new];
        StrataOpenQueues = [NSMutableSet new];
        StrataReadSound();
        litehook_rebind_symbol(LITEHOOK_REBIND_GLOBAL, (void *)AudioOutputUnitStart, (void *)StrataOutputUnitStart, nil);
        litehook_rebind_symbol(LITEHOOK_REBIND_GLOBAL, (void *)AudioQueueStart, (void *)StrataQueueStart, nil);
        litehook_rebind_symbol(LITEHOOK_REBIND_GLOBAL, (void *)AudioQueueDispose, (void *)StrataQueueDispose, nil);
        StrataSwizzle(AVAudioPlayer.class, @selector(play), ^id(IMP original) {
            return ^BOOL(AVAudioPlayer *player) { StrataKeepPlayer(player); return ((BOOL (*)(id, SEL))original)(player, @selector(play)); };
        });
        StrataSwizzle(AVPlayer.class, @selector(play), ^id(IMP original) {
            return ^void(AVPlayer *player) { StrataKeepPlayer(player); ((void (*)(id, SEL))original)(player, @selector(play)); };
        });
        StrataSwizzle(AVAudioEngine.class, @selector(startAndReturnError:), ^id(IMP original) {
            return ^BOOL(AVAudioEngine *engine, NSError **error) {
                BOOL started = ((BOOL (*)(id, SEL, NSError **))original)(engine, @selector(startAndReturnError:), error);
                if (started) StrataKeepPlayer(engine.mainMixerNode);
                return started;
            };
        });
        StrataHookSession();
        StrataSynced = [StrataSoundDefaults boolForKey:StrataSoundSyncKey];
        // A game that never says anything about its sound follows the settings too.
        StrataApplySession();
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, StrataSoundHeard, CFSTR(StrataSoundSignal), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    });
}
