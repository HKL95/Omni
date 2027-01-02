#import "StrataGuestControls.h"
#import "StrataTouchPad.h"
#import "StrataGameSound.h"
#import "LCSharedUtils.h"
#import "utils.h"
#import <UIKit/UIKit.h>
#import <unistd.h>

// GameController is only used when the app has already loaded it, so it is never linked or loaded from here.
@protocol StrataPadButton <NSObject>
@property(nonatomic, readonly) BOOL isPressed;
@property(nonatomic) NSInteger preferredSystemGestureState;   // GCSystemGestureState: 0 enabled, 1 always receive, 2 disabled
@end
@protocol StrataPadProfile <NSObject>
@property(nonatomic, readonly) id<StrataPadButton> buttonHome, buttonMenu, buttonOptions, leftShoulder, rightShoulder;
@end
@protocol StrataPad <NSObject>
+ (NSArray *)controllers;
@property(nonatomic, readonly) id<StrataPadProfile> extendedGamepad;
@end

static NSUserDefaults *StrataReturnSettings(void) {
    static NSUserDefaults *settings; static dispatch_once_t once;
    dispatch_once(&once, ^{ settings = [[NSUserDefaults alloc] initWithSuiteName:[LCSharedUtils appGroupID]]; });
    return settings;
}
static BOOL StrataReturnFlag(NSString *key) { return [StrataReturnSettings() objectForKey:key] ? [StrataReturnSettings() boolForKey:key] : YES; }

/// Reads the buttons without installing any handler, so an app's own controller code is left exactly as it is.
@interface StrataReturnButtons : NSObject
@property(nonatomic, copy) BOOL (^active)(void);
@property(nonatomic, copy) void (^pressed)(void);
@property(nonatomic) BOOL home, homeWasDown, comboFired;
@property(nonatomic) NSString *combo;
@property(nonatomic) CFTimeInterval comboSince, settingsRead;
@end
@implementation StrataReturnButtons
- (void)start { [self next:1]; }
- (void)next:(NSTimeInterval)delay {
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [weakSelf check]; });
}
- (void)check {
    Class<StrataPad> pads = (Class<StrataPad>)NSClassFromString(@"GCController");
    NSArray *controllers = pads && self.active() ? [pads controllers] : nil;
    if (controllers.count == 0) { self.homeWasDown = NO; self.comboSince = 0; self.comboFired = NO; [self next:1]; return; }
    CFTimeInterval now = CACurrentMediaTime();
    if (now - self.settingsRead > 2) {
        self.settingsRead = now;
        self.home = StrataReturnFlag(@"StrataReturnHomeButton");
        self.combo = [StrataReturnSettings() stringForKey:@"StrataReturnCombo"] ?: @"menuOptions";
    }
    BOOL homeDown = NO, comboDown = NO;
    for (id<StrataPad> controller in controllers) {
        id<StrataPadProfile> pad = controller.extendedGamepad;
        if (!pad) continue;
        id<StrataPadButton> homeButton = pad.buttonHome;
        if (self.home && homeButton) {
            // Asks iOS to leave this button to Omni. iOS may still keep it, which is why there is a combination too.
            if (homeButton.preferredSystemGestureState == 0) homeButton.preferredSystemGestureState = 2;
            homeDown |= homeButton.isPressed;
        }
        if ([self.combo isEqualToString:@"menuOptions"]) comboDown |= pad.buttonMenu.isPressed && pad.buttonOptions.isPressed;
        else if ([self.combo isEqualToString:@"shoulders"]) comboDown |= pad.buttonMenu.isPressed && pad.leftShoulder.isPressed && pad.rightShoulder.isPressed;
    }
    BOOL fire = homeDown && !self.homeWasDown;
    self.homeWasDown = homeDown;
    if (!comboDown) { self.comboSince = 0; self.comboFired = NO; }
    else if (self.comboSince == 0) self.comboSince = now;
    else if (!self.comboFired && now - self.comboSince > 0.8) { self.comboFired = YES; fire = YES; }
    if (fire) self.pressed();
    [self next:1.0 / 30];
}
@end

void StrataWatchReturnButtons(BOOL (^active)(void), void (^pressed)(void)) {
    static StrataReturnButtons *buttons;
    if (buttons) return;
    buttons = [StrataReturnButtons new]; buttons.active = active; buttons.pressed = pressed;
    [buttons start];
}

@interface StrataGuestControls : NSObject<UIGestureRecognizerDelegate>
@property(nonatomic) NSString *group;
@property(nonatomic) BOOL separateProcess;
@property(nonatomic) NSHashTable<UIWindow *> *installedWindows;
@property(nonatomic) UIView *notice;
@property(nonatomic) CFTimeInterval askedAt;
@end
@implementation StrataGuestControls
- (void)installInWindow:(UIWindow *)window {
    if (!window || [self.installedWindows containsObject:window]) return;
    NSString *touch = [StrataReturnSettings() stringForKey:@"StrataReturnTouch"] ?: @"three";
    if ([touch isEqualToString:@"off"]) return;
    [self.installedWindows addObject:window];
    UITapGestureRecognizer *gesture = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapped:)];
    gesture.numberOfTouchesRequired = [touch isEqualToString:@"four"] ? 4 : 3;
    gesture.numberOfTapsRequired = [touch isEqualToString:@"threeDouble"] ? 2 : 1;
    gesture.cancelsTouchesInView = NO;
    gesture.delaysTouchesEnded = NO;
    gesture.delaysTouchesBegan = NO;
    gesture.delegate = self;
    [window addGestureRecognizer:gesture];
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other { return YES; }
- (void)tapped:(UITapGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateRecognized) [self returnFromWindow:gesture.view.window ?: (UIWindow *)gesture.view];
}
- (UIWindow *)frontWindow {
    for (UIWindow *window in self.installedWindows) if (window.isKeyWindow) return window;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) if (window.isKeyWindow) return window;
    }
    return nil;
}
- (void)returnFromWindow:(UIWindow *)window {
    if (self.separateProcess) { [self minimize]; return; }
    // This app shares Omni's process and has to close, so unsaved progress would be lost. Ask once.
    CFTimeInterval now = CACurrentMediaTime();
    if (window && StrataReturnFlag(@"StrataReturnConfirm") && now - self.askedAt > 4) {
        self.askedAt = now;
        [self show:@"Do that again to close this game and return to Omni" inWindow:window];
        return;
    }
    [NSUserDefaults.lcUserDefaults removeObjectForKey:@"selected"];
    [NSUserDefaults.lcUserDefaults removeObjectForKey:@"selectedContainer"];
    [NSUserDefaults.lcUserDefaults removeObjectForKey:@"launchAppUrlScheme"];
    [LCSharedUtils launchToGuestAppWithClassicMode:0];
}
/// Omni shows this app from its own process: ask it to step back to the home page. The app stays open.
- (void)minimize {
    NSURL *root = [NSFileManager.defaultManager containerURLForSecurityApplicationGroupIdentifier:self.group];
    NSURL *directory = [root URLByAppendingPathComponent:@"Library/StrataControls"];
    if (!directory || ![NSFileManager.defaultManager createDirectoryAtURL:directory withIntermediateDirectories:YES attributes:nil error:nil]) return;
    NSDictionary *request = @{@"id":NSUUID.UUID.UUIDString, @"pid":@(getpid()), @"action":@"minimize", @"timestamp":@(NSDate.date.timeIntervalSince1970)};
    NSData *data = [NSJSONSerialization dataWithJSONObject:request options:0 error:nil];
    if ([data writeToURL:[directory URLByAppendingPathComponent:@"request.json"] options:NSDataWritingAtomic error:nil])
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFSTR("com.strata.controls.request"), NULL, NULL, true);
}
- (void)show:(NSString *)text inWindow:(UIWindow *)window {
    [self.notice removeFromSuperview];
    UILabel *label = [UILabel new];
    label.text = text; label.numberOfLines = 2; label.textAlignment = NSTextAlignmentCenter; label.textColor = UIColor.whiteColor;
    label.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    CGSize fit = [label sizeThatFits:CGSizeMake(MIN(420, window.bounds.size.width - 80), 200)];
    UIView *notice = [[UIView alloc] initWithFrame:CGRectMake(0, 0, fit.width + 36, fit.height + 24)];
    notice.backgroundColor = [UIColor colorWithWhite:0 alpha:0.82]; notice.layer.cornerRadius = 20; notice.layer.cornerCurve = kCACornerCurveContinuous;
    notice.userInteractionEnabled = NO;
    notice.center = CGPointMake(CGRectGetMidX(window.bounds), window.safeAreaInsets.top + notice.bounds.size.height / 2 + 16);
    notice.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleBottomMargin;
    label.frame = CGRectMake(18, 12, fit.width, fit.height);
    [notice addSubview:label]; [window addSubview:notice];
    self.notice = notice;
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, text);
    [UIView animateWithDuration:0.3 delay:3.6 options:0 animations:^{ notice.alpha = 0; } completion:^(BOOL finished) { [notice removeFromSuperview]; }];
}
@end

/// The battery, 0 to 1, or -1 while charging or unknown. The game's own setting for watching the battery is put back.
static float StrataBatteryLevel(void) {
    UIDevice *device = UIDevice.currentDevice;
    BOOL was = device.batteryMonitoringEnabled;
    if (!was) device.batteryMonitoringEnabled = YES;
    float level = device.batteryState == UIDeviceBatteryStateUnplugged ? device.batteryLevel : -1;
    if (!was) device.batteryMonitoringEnabled = NO;
    return level;
}

/// Counts how long an app that shares Omni's process is played, in a small file Omni adds up later.
/// Apps in their own process are counted by Omni itself. Only listens; nothing in the app is changed.
static void StrataCountPlaytime(NSString *group, NSString *key) {
    NSURL *root = [NSFileManager.defaultManager containerURLForSecurityApplicationGroupIdentifier:group];
    if (!root || [key isEqualToString:@"builtin:sidestore"] || !StrataReturnFlag(@"StrataPlaytime")) return;
    NSURL *folder = [root URLByAppendingPathComponent:@"Library/StrataPlaytime/Sessions"];
    [NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil];
    __block NSString *identifier = nil;
    __block CFTimeInterval began = 0;
    __block NSTimeInterval start = 0;
    // Battery used while not charging, and for how long that was.
    __block float level = -1;
    __block double used = 0, drained = 0;
    __block CFTimeInterval sampled = 0;
    void (^save)(BOOL) = ^(BOOL done) {
        if (!identifier) return;
        float now = StrataBatteryLevel();
        if (now >= 0 && level >= 0) { used += MAX(0, level - now) * 100; drained += CACurrentMediaTime() - sampled; }
        level = now; sampled = CACurrentMediaTime();
        NSDictionary *stretch = @{@"id": identifier, @"key": key, @"start": @(start), @"updated": @(NSDate.date.timeIntervalSince1970),
                                  @"seconds": @(CACurrentMediaTime() - began), @"done": @(done),
                                  @"battery": @(used), @"drained": @(drained)};
        NSData *data = [NSJSONSerialization dataWithJSONObject:stretch options:0 error:nil];
        [data writeToURL:[folder URLByAppendingPathComponent:[identifier stringByAppendingString:@".json"]] options:NSDataWritingAtomic error:nil];
        if (done) identifier = nil;
    };
    void (^begin)(void) = ^{
        if (identifier) return;
        identifier = NSUUID.UUID.UUIDString; began = CACurrentMediaTime(); start = NSDate.date.timeIntervalSince1970;
        level = StrataBatteryLevel(); sampled = began; used = 0; drained = 0;
    };
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { begin(); }];
    for (NSString *name in @[UIApplicationWillResignActiveNotification, UIApplicationWillTerminateNotification])
        [center addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { save(YES); }];
    NSTimer *timer = [NSTimer scheduledTimerWithTimeInterval:30 repeats:YES block:^(NSTimer *timer) { save(NO); }];
    timer.tolerance = 5;
    if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive) begin();
}

void StrataStartGuestControlsWithIdentity(NSString *group, NSString *appName, BOOL separateProcess, NSString *key) {
    // Off unless the person turned it on for this very game, or turned on the floating controller.
    StrataMacroSetup(group, key);
    StrataStartTouchPad(group, key, !separateProcess);
    // Only a game in its own process can be played from Omni.
    if (separateProcess) StrataStartSharedPad(group);
    if (![key isEqualToString:@"builtin:sidestore"]) {
        StrataStartKeys(group, key);
        // A game inside Omni takes Omni's place, so it listens for the co-op controller itself.
        if (!separateProcess) StrataStartCoop(group);
    }
    // A game in a window: Omni's sound settings, and quiet while another game is in front.
    if (separateProcess && ![key isEqualToString:@"builtin:sidestore"]) StrataStartGameSound(group);
    static StrataGuestControls *controls;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (controls) return;
        controls = [StrataGuestControls new];
        controls.group = group;
        if (!separateProcess && key) StrataCountPlaytime(group, key);
        controls.separateProcess = separateProcess;
        controls.installedWindows = [NSHashTable weakObjectsHashTable];
        [NSNotificationCenter.defaultCenter addObserverForName:UIWindowDidBecomeVisibleNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            if ([note.object isKindOfClass:UIWindow.class]) [controls installInWindow:note.object];
        }];
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:UIWindowScene.class]) continue;
            for (UIWindow *window in ((UIWindowScene *)scene).windows) [controls installInWindow:window];
        }
        StrataWatchReturnButtons(^BOOL{ return UIApplication.sharedApplication.applicationState == UIApplicationStateActive; },
                                 ^{ [controls returnFromWindow:[controls frontWindow]]; });
    });
}
