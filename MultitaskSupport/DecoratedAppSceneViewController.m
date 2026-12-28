#import "DecoratedAppSceneViewController.h"
#import "ResizeHandleView.h"
#import "LiveContainerSwiftUI-Swift.h"
#import "AppSceneViewController.h"
#import "UIKitPrivate+MultitaskSupport.h"
#import "PiPManager.h"
#import "VirtualWindowsHostView.h"
#import "../LiveContainer/Localization.h"
#import "utils.h"

@interface DecoratedAppSceneViewController()
@property(nonatomic) NSArray* activatedVerticalConstraints;
@property(nonatomic) NSString* dataUUID;
@property(nonatomic) int pid;
@property(nonatomic) NSMutableDictionary<NSNumber *, NSValue *> *strataPlaces;
@property(nonatomic) StrataWindowTools *strataTools;
@property(nonatomic) UIView *strataCornerCover;
@property(nonatomic) NSTimeInterval strataStarted;
@property(nonatomic) BOOL strataJIT, strataEnded, strataFailed, strataShowing, strataObserving, strataFullAfterPiP;
@property(nonatomic) UIBarButtonItem *maximizeButton;
@property(nonatomic) bool isAppTerminationRequested;
@property(nonatomic) UIInterfaceOrientationMask guestOrientationMask;
@end

@implementation DecoratedAppSceneViewController
- (instancetype)initWindowName:(NSString*)windowName bundleId:(NSString*)bundleId dataUUID:(NSString*)dataUUID rootVC:(UIViewController*)rootVC fullScreen:(BOOL)fullScreen window:(BOOL)window jitToken:(NSString*)jitToken {
    self = [super initWithNibName:nil bundle:nil];
    self.view = [[UIStackView alloc] initWithFrame:self.view.frame];
    [MultitaskDockManager.shared attachWindows];
    [MultitaskDockManager.shared.windowHostingView addSubview:self.view];
    [rootVC addChildViewController:self];
    
    _dataUUID = dataUUID;
    _scaleRatio = 1.0;
    _immersiveRequested = fullScreen;
    _strataWindow = window;
    _strataGame = [bundleId copy];
    _strataJIT = jitToken != nil;
    _strataStarted = NSProcessInfo.processInfo.systemUptime;
    _strataPlaces = [NSMutableDictionary new];
    _guestOrientationMask = UIInterfaceOrientationMaskAllButUpsideDown;
    {
        BOOL shared = NO;
        NSBundle *guestBundle = [LCSharedUtils findBundleWithBundleId:bundleId isSharedAppOut:&shared];
        NSArray *orientations = [guestBundle objectForInfoDictionaryKey:UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad ? @"UISupportedInterfaceOrientations~ipad" : @"UISupportedInterfaceOrientations"];
        if (!orientations) orientations = [guestBundle objectForInfoDictionaryKey:@"UISupportedInterfaceOrientations"];
        UIInterfaceOrientationMask mask = 0;
        for (NSString *orientation in orientations) {
            if ([orientation isEqual:@"UIInterfaceOrientationPortrait"]) mask |= UIInterfaceOrientationMaskPortrait;
            if ([orientation isEqual:@"UIInterfaceOrientationLandscapeLeft"]) mask |= UIInterfaceOrientationMaskLandscapeLeft;
            if ([orientation isEqual:@"UIInterfaceOrientationLandscapeRight"]) mask |= UIInterfaceOrientationMaskLandscapeRight;
            if ([orientation isEqual:@"UIInterfaceOrientationPortraitUpsideDown"]) mask |= UIInterfaceOrientationMaskPortraitUpsideDown;
        }
        if (mask) _guestOrientationMask = mask;
    }
    _isMaximized = fullScreen;
    _appSceneVC = [[AppSceneViewController alloc] initWithBundleId:bundleId dataUUID:dataUUID delegate:self jitToken:jitToken];
    if (!_appSceneVC) {
        [self.view removeFromSuperview];
        [self removeFromParentViewController];
        return self;
    }
    self.title = windowName;
    [self setupDecoratedView];
    
    [MultitaskDockManager.shared addRunningApp:windowName appUUID:dataUUID view:self.view];
    __weak typeof(self) weakSelf = self;
    self.strataTools = [[StrataWindowTools alloc] initWithWindow:self name:windowName];
    UICustomViewMenuElement *scaleItem = [UICustomViewMenuElement elementWithViewProvider:^UIView *(UICustomViewMenuElement *element) {
        return [weakSelf scaleSliderViewWithTitle:@"lc.multitask.scale".loc min:0.5 max:2.0 value:weakSelf.scaleRatio stepInterval:0.01];
    }];
    // Not on screen until it is ready, so that Omni isn't covered by an empty page while the game starts.
    if (fullScreen && !jitToken) self.view.hidden = YES;
    if (!jitToken) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [weakSelf strataTimeIsUp]; });
    [self.navigationItem setTitleMenuProvider:^UIMenu *(NSArray<UIMenuElement *> *suggestedActions){
        if(!weakSelf.appSceneVC.isAppRunning) {
            return [UIMenu menuWithTitle:NSLocalizedString(@"lc.multitaskAppWindow.appTerminated", nil) children:@[]];
        } else {
            NSArray *items = [[weakSelf.strataTools menuItems] arrayByAddingObjectsFromArray:[weakSelf placeItems]];
            return [UIMenu menuWithTitle:@"" children:[items arrayByAddingObject:scaleItem]];
        }
    }];
    
    UIImage *minimizeImage = [UIImage systemImageNamed:@"minus.circle"];
    UIImageConfiguration *minimizeConfig = [UIImageSymbolConfiguration configurationWithPointSize:18.0 weight:UIImageSymbolWeightMedium];
    minimizeImage = [minimizeImage imageWithConfiguration:minimizeConfig];
    UIBarButtonItem *minimizeButton = [[UIBarButtonItem alloc] initWithImage:minimizeImage style:UIBarButtonItemStylePlain target:self action:@selector(minimizeWindow)];
    minimizeButton.tintColor = [UIColor systemYellowColor];
    
    UIImage *maximizeImage = [UIImage systemImageNamed:@"arrow.up.left.and.arrow.down.right.circle"];
    UIImageConfiguration *maximizeConfig = [UIImageSymbolConfiguration configurationWithPointSize:18.0 weight:UIImageSymbolWeightMedium];
    maximizeImage = [maximizeImage imageWithConfiguration:maximizeConfig];
    self.maximizeButton = [[UIBarButtonItem alloc] initWithImage:maximizeImage style:UIBarButtonItemStylePlain target:self action:@selector(strataGoFull)];
    self.maximizeButton.tintColor = [UIColor systemGreenColor];
    
    UIImage *closeImage = [UIImage systemImageNamed:@"xmark.circle"];
    UIImageConfiguration *closeConfig = [UIImageSymbolConfiguration configurationWithPointSize:18.0 weight:UIImageSymbolWeightMedium];
    closeImage = [closeImage imageWithConfiguration:closeConfig];
    UIBarButtonItem *closeButton = [[UIBarButtonItem alloc] initWithImage:closeImage style:UIBarButtonItemStylePlain target:self action:@selector(closeWindow)];
    closeButton.tintColor = [UIColor systemRedColor];
    
    NSArray *barButtonItems = @[closeButton, self.maximizeButton, minimizeButton];
    if([NSUserDefaults.lcSharedDefaults boolForKey:@"LCMultitaskBottomWindowBar"]) {
        // resize handle overlaps the close button, so put the buttons on the left
        self.navigationItem.leftBarButtonItems = barButtonItems;
    } else {
        self.navigationItem.rightBarButtonItems = barButtonItems;
    }

    return self;
}
- (void)dealloc {
    if (_strataObserving) [NSUserDefaults.lcSharedDefaults removeObserver:self forKeyPath:@"LCMultitaskBottomWindowBar"];
}

#pragma mark Starting and ending

- (BOOL)strataAlive {
    if (self.strataEnded || !self.appSceneVC) return NO;
    if (self.appSceneVC.isAppRunning) return YES;
    return self.appSceneVC.pid == 0 && NSProcessInfo.processInfo.systemUptime - self.strataStarted < 30;
}
/// iOS sometimes never answers. The game must not stay "opening" for ever.
- (void)strataTimeIsUp {
    if (self.strataEnded || self.appSceneVC.pid > 0) return;
    [self appSceneVC:self.appSceneVC didInitializeWithError:[NSError errorWithDomain:@"StrataWindow" code:1 userInfo:@{NSLocalizedDescriptionKey: @"The game didn’t start in time. Open it again."}]];
}
/// Takes away what is left of a window whose game is gone.
- (void)strataDiscard {
    if (self.strataEnded) return;
    self.strataEnded = YES;
    [self.strataTools end];
    [self.appSceneVC appTerminationCleanUp];
    if (self.immersivePresented) {
        self.immersivePresented = NO;
        MultitaskDockManager.shared.immersiveGuestActive = NO;
        [self.presentingViewController dismissViewControllerAnimated:NO completion:nil];
    }
    [self.view removeFromSuperview];
    [self willMoveToParentViewController:nil];
    [self removeFromParentViewController];
}
/// Full screen as soon as the game has a picture. A page of Omni that is still closing gets three seconds.
- (void)strataShowFull {
    if (self.strataShowing) return;
    self.strataShowing = YES;
    [self strataShowFull:0 waited:0];
}
- (void)strataShowFull:(int)tries waited:(int)waited {
    if (!self.strataAlive || !self.immersiveRequested || self.immersivePresented) { self.strataShowing = NO; return; }
    [MultitaskDockManager.shared attachWindows];
    UIWindow *window = MultitaskDockManager.shared.windowHostingView.window;
    if (window.windowScene.activationState == UISceneActivationStateForegroundActive && self.appSceneVC.presenter) {
        UIViewController *top = window.rootViewController, *next;
        BOOL game = NO;
        while ((next = top.presentedViewController) && !next.isBeingDismissed) {
            if ([next isKindOfClass:DecoratedAppSceneViewController.class]) { game = YES; break; }
            top = next;
        }
        BOOL closing = top.presentedViewController.isBeingDismissed;
        BOOL page = !game && top != window.rootViewController;
        if (page) waited++;
        if (!closing && ![top isKindOfClass:UIAlertController.class] && (!page || waited > 30)) {
            self.strataShowing = NO;
            [self presentImmersiveFrom:top];
            return;
        }
    }
    __weak typeof(self) weakSelf = self;
    int64_t pause = (tries < 100 ? 100 : 500) * NSEC_PER_MSEC;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, pause), dispatch_get_main_queue(), ^{ [weakSelf strataShowFull:tries + 1 waited:waited]; });
}
- (void)strataTell:(NSString *)title message:(NSString *)message copy:(BOOL)copy {
    UIViewController *top = MultitaskDockManager.shared.keyWindow.rootViewController;
    while (top.presentedViewController && !top.presentedViewController.isBeingDismissed) top = top.presentedViewController;
    if (!top || [top isKindOfClass:UIAlertController.class]) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"lc.common.ok".loc style:UIAlertActionStyleCancel handler:nil]];
    if (copy) [alert addAction:[UIAlertAction actionWithTitle:@"lc.common.copy".loc style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) { UIPasteboard.generalPasteboard.string = message; }]];
    [top presentViewController:alert animated:YES completion:nil];
}

#pragma mark Full screen, window, corner

/// Where this window was last, for the way the iPhone is held now.
- (CGRect)strataPlace {
    CGRect room = [self strataRoom];
    NSValue *known = self.strataPlaces[@(room.size.width > room.size.height)];
    if (known) return [StrataWindowPlace fit:known.CGRectValue room:room];
    return [StrataWindowPlace frame:self.strataGame room:room others:[self strataOtherWindows].count defaults:NSUserDefaults.lcSharedDefaults];
}
- (void)strataKeepPlace {
    if (self.isMaximized || self.strataCorner || self.immersivePresented) return;
    CGRect room = [self strataRoom];
    self.strataPlaces[@(room.size.width > room.size.height)] = @(self.view.frame);
    [StrataWindowPlace saveWithFrame:self.view.frame room:room game:self.strataGame defaults:NSUserDefaults.lcSharedDefaults];
}
/// The iPhone was turned, or Omni got another size.
- (void)strataScreenChanged {
    if (self.immersivePresented || self.strataEnded) return;
    if (self.strataCorner) { [self strataPlaceCorner:self.view.center animated:NO]; return; }
    self.view.frame = self.isMaximized ? MultitaskDockManager.shared.windowHostingView.bounds : [self strataPlace];
    [self.strataTools update];
}
- (void)strataGoFull {
    if (self.immersivePresented || !self.appSceneVC.isAppRunning) return;
    [self strataEndCorner];
    [self strataKeepPlace];
    self.immersiveRequested = YES;
    self.isMaximized = YES;
    [StrataWindowPlace saveWithFull:YES game:self.strataGame defaults:NSUserDefaults.lcSharedDefaults];
    [self strataShowFull];
}
- (void)strataMakeWindow {
    [StrataWindowPlace saveWithFull:NO game:self.strataGame defaults:NSUserDefaults.lcSharedDefaults];
    [self strataMakeWindowAt:nil then:nil];
}
- (void)strataMakeWindowAt:(NSValue *)place then:(void (^)(void))then {
    [self strataEndCorner];
    [self dismissImmersiveAnimated:NO completion:^{
        self.immersiveRequested = NO;
        self.isMaximized = NO;
        CGRect frame = place ? place.CGRectValue : [self strataPlace];
        self.view.autoresizingMask = UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleBottomMargin;
        self.view.frame = frame;
        self.view.clipsToBounds = YES;
        self.view.layer.cornerRadius = 14;
        self.view.layer.borderWidth = 1;
        self.resizeHandle.hidden = NO;
        self.resizeHandle.alpha = 1;
        [self updateVerticalConstraints];
        [self.view bringSubviewToFront:self.resizeHandle];
        self.view.hidden = NO;
        self.view.alpha = 0;
        self.view.transform = CGAffineTransformMakeScale(0.9, 0.9);
        [self bringToFront];
        [UIView animateWithDuration:0.3 delay:0 usingSpringWithDamping:0.9 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{
            self.view.alpha = 1;
            self.view.transform = CGAffineTransformIdentity;
        } completion:^(BOOL finished) { if (then) then(); }];
        [self.appSceneVC updateFrameWithSettingsBlock:^(UIMutableApplicationSceneSettings *settings) {
            settings.peripheryInsets = UIEdgeInsetsZero;
            settings.safeAreaInsetsPortrait = UIEdgeInsetsZero;
        }];
        [self strataKeepPlace];
        [self.strataTools update];
        [MultitaskDockManager.shared windowsChanged];
    }];
}
/// A small live picture of the game. The game keeps its size and never notices.
- (void)strataGoCorner {
    if (self.strataCorner || !self.appSceneVC.isAppRunning) return;
    [self strataKeepPlace];
    [self.view layoutIfNeeded];
    CGSize size = self.appSceneVC.view.bounds.size;
    self.appSceneVC.shouldIgnoreSceneUpdates = YES;
    _strataCorner = YES;
    [self dismissImmersiveAnimated:NO completion:^{
        if (self.strataEnded) return;
        self.view.autoresizingMask = UIViewAutoresizingNone;
        self.view.transform = CGAffineTransformIdentity;
        self.view.bounds = CGRectMake(0, 0, size.width, size.height);
        [self updateVerticalConstraints];
        self.resizeHandle.hidden = YES;
        self.view.clipsToBounds = YES;
        self.view.hidden = NO;
        self.view.alpha = 1;
        UIView *cover = [[UIView alloc] initWithFrame:self.view.bounds];
        cover.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        cover.isAccessibilityElement = YES;
        cover.accessibilityTraits = UIAccessibilityTraitButton;
        cover.accessibilityLabel = [NSString stringWithFormat:@"Back to %@", self.title];
        [cover addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(strataLeaveCorner)]];
        [cover addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(strataDragCorner:)]];
        [self.view addSubview:cover];
        self.strataCornerCover = cover;
        [self bringToFront];
        CGRect room = [self strataRoom];
        [self strataPlaceCorner:CGPointMake(CGRectGetMaxX(room), CGRectGetMaxY(room)) animated:YES];
        [self.strataTools update];
        [NSNotificationCenter.defaultCenter postNotificationName:@"LiveBoardResumeController" object:nil];
        [MultitaskDockManager.shared windowsChanged];
    }];
}
- (void)strataPlaceCorner:(CGPoint)point animated:(BOOL)animated {
    CGRect room = [self strataRoom];
    CGSize size = self.view.bounds.size;
    CGFloat scale = [StrataWindowPlace cornerScale:size room:room];
    CGPoint center = [StrataWindowPlace cornerCenter:CGSizeMake(size.width * scale, size.height * scale) near:point room:room];
    self.view.layer.cornerRadius = 14 / scale;
    self.view.layer.borderWidth = 1 / scale;
    void (^place)(void) = ^{ self.view.transform = CGAffineTransformMakeScale(scale, scale); self.view.center = center; };
    if (!animated || UIAccessibilityIsReduceMotionEnabled()) { place(); return; }
    [UIView animateWithDuration:0.35 delay:0 usingSpringWithDamping:0.86 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:place completion:nil];
}
- (void)strataDragCorner:(UIPanGestureRecognizer *)sender {
    UIView *host = self.view.superview;
    CGPoint point = [sender translationInView:host];
    [sender setTranslation:CGPointZero inView:host];
    CGPoint center = CGPointMake(self.view.center.x + point.x, self.view.center.y + point.y);
    self.view.center = center;
    if (sender.state != UIGestureRecognizerStateEnded && sender.state != UIGestureRecognizerStateCancelled) return;
    CGPoint speed = [sender velocityInView:host];
    [self strataPlaceCorner:CGPointMake(center.x + speed.x * 0.15, center.y + speed.y * 0.15) animated:YES];
}
/// Only takes the small picture's look away. The caller decides what comes next.
- (void)strataEndCorner {
    if (!self.strataCorner) return;
    _strataCorner = NO;
    self.appSceneVC.shouldIgnoreSceneUpdates = NO;
    [self.strataCornerCover removeFromSuperview];
    self.strataCornerCover = nil;
    self.view.transform = CGAffineTransformIdentity;
    self.view.layer.borderWidth = 0;
    if (self.immersiveRequested) self.view.frame = MultitaskDockManager.shared.windowHostingView.bounds;
}
- (void)strataLeaveCorner {
    if (!self.strataCorner) return;
    if (!self.immersiveRequested) { [self strataMakeWindowAt:nil then:nil]; return; }
    self.view.hidden = YES;
    [self strataEndCorner];
    [self strataShowFull];
    [MultitaskDockManager.shared windowsChanged];
}
/// Picture in picture. It needs a window, so full screen is left first and comes back afterwards.
- (void)strataOverApps {
    if ([PiPManager.shared isPiPWithVC:self.appSceneVC]) { [PiPManager.shared stopPiP]; return; }
    BOOL full = self.immersiveRequested;
    if (!full && !self.strataCorner) { [PiPManager.shared startPiPWithVC:self.appSceneVC]; return; }
    [self strataMakeWindowAt:nil then:^{
        self.strataFullAfterPiP = full;
        [PiPManager.shared startPiPWithVC:self.appSceneVC];
    }];
}

#pragma mark Placing windows

/// The part of the screen a window may use.
- (CGRect)strataRoom {
    UIView *host = MultitaskDockManager.shared.windowHostingView;
    return UIEdgeInsetsInsetRect(host.bounds, host.window.safeAreaInsets);
}
/// The other windows that are showing, the front one first.
- (NSArray<DecoratedAppSceneViewController *> *)strataOtherWindows {
    NSMutableArray *found = [NSMutableArray new];
    for (UIView *view in MultitaskDockManager.shared.windowHostingView.subviews.reverseObjectEnumerator) {
        DecoratedAppSceneViewController *other = (id)view._viewDelegate;
        if (other == self || view.hidden || ![other isKindOfClass:DecoratedAppSceneViewController.class]) continue;
        [found addObject:other];
    }
    return found;
}
- (NSArray<UIMenuElement *> *)placeItems {
    CGRect room = [self strataRoom];
    BOOL wide = room.size.width > room.size.height;
    __weak typeof(self) weakSelf = self;
    NSMutableArray *items = [NSMutableArray arrayWithArray:@[
        [UIAction actionWithTitle:wide ? @"Left half" : @"Top half" image:[UIImage systemImageNamed:wide ? @"rectangle.lefthalf.filled" : @"rectangle.tophalf.filled"] identifier:nil handler:^(UIAction *action) { [weakSelf placeInHalf:0]; }],
        [UIAction actionWithTitle:wide ? @"Right half" : @"Bottom half" image:[UIImage systemImageNamed:wide ? @"rectangle.righthalf.filled" : @"rectangle.bottomhalf.filled"] identifier:nil handler:^(UIAction *action) { [weakSelf placeInHalf:1]; }],
    ]];
    if ([self strataOtherWindows].count) {
        [items addObject:[UIAction actionWithTitle:@"Share the screen" image:[UIImage systemImageNamed:wide ? @"rectangle.split.2x1" : @"rectangle.split.1x2"] identifier:nil handler:^(UIAction *action) {
            DecoratedAppSceneViewController *other = [weakSelf strataOtherWindows].firstObject;
            [weakSelf placeInHalf:0]; [other placeInHalf:1];
        }]];
    }
    return items;
}
- (void)placeInHalf:(int)half {
    CGRect room = [self strataRoom], frame = room;
    if (room.size.width > room.size.height) { frame.size.width = floor((room.size.width - 6) / 2); if (half) frame.origin.x = CGRectGetMaxX(room) - frame.size.width; }
    else { frame.size.height = floor((room.size.height - 6) / 2); if (half) frame.origin.y = CGRectGetMaxY(room) - frame.size.height; }
    if (self.isMaximized || self.strataCorner) { [self strataMakeWindowAt:@(frame) then:nil]; return; }
    [UIView animateWithDuration:0.3 delay:0 usingSpringWithDamping:0.9 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{
        self.view.frame = frame;
        [self.view layoutIfNeeded];
    } completion:^(BOOL finished) { [self strataKeepPlace]; }];
}
/// A window can't lose its bar behind the edge of the screen, where nothing could move it back.
- (CGRect)keptOnScreen:(CGRect)frame {
    CGRect room = [self strataRoom];
    CGFloat shown = MIN(frame.size.width, 120);
    BOOL bottomBar = [NSUserDefaults.lcSharedDefaults boolForKey:@"LCMultitaskBottomWindowBar"];
    CGFloat least = bottomBar ? CGRectGetMinY(room) + 44 - frame.size.height : CGRectGetMinY(room);
    CGFloat most = bottomBar ? CGRectGetMaxY(room) - frame.size.height : CGRectGetMaxY(room) - 44;
    frame.origin.x = MAX(CGRectGetMinX(room) + shown - frame.size.width, MIN(CGRectGetMaxX(room) - shown, frame.origin.x));
    frame.origin.y = MAX(least, MIN(MAX(least, most), frame.origin.y));
    return frame;
}
- (void)bringToFront { [self.view.superview bringSubviewToFront:self.view]; }


- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return self.immersivePresented ? self.guestOrientationMask : UIInterfaceOrientationMaskAllButUpsideDown;
}
- (BOOL)prefersStatusBarHidden { return self.immersivePresented; }
- (BOOL)prefersHomeIndicatorAutoHidden { return self.immersivePresented; }
- (void)presentImmersiveFrom:(UIViewController *)presenter {
    if (!self.immersiveRequested || self.immersivePresented || !self.appSceneVC.isAppRunning) return;
    // Switching from another full-screen app: iOS won't present over it, so keep its last frame on screen,
    // step it aside, then grow this app in over that frame (no flash, no failed switch).
    UIViewController *current = presenter.presentedViewController;
    if ([current isKindOfClass:DecoratedAppSceneViewController.class] && current != self) {
        UIWindow *window = presenter.view.window;
        UIView *cover = [current.view snapshotViewAfterScreenUpdates:NO];
        if (cover && window) { cover.frame = window.bounds; [window addSubview:cover]; }
        __weak typeof(self) weakSelf = self;
        [(DecoratedAppSceneViewController *)current dismissImmersiveAnimated:NO completion:^{
            // A game in a window's place is still open; put it away like the button does.
            [MultitaskDockManager.shared windowsChanged];
            [weakSelf presentImmersiveFrom:presenter];
            [UIView animateWithDuration:0.25 delay:0.12 options:0 animations:^{ cover.alpha = 0; } completion:^(BOOL f) { [cover removeFromSuperview]; }];
        }];
        return;
    }
    self.immersivePresented = YES;
    [self willMoveToParentViewController:nil];
    [self.view removeFromSuperview];
    [self removeFromParentViewController];
    self.view.transform = CGAffineTransformIdentity;
    self.view.layer.cornerRadius = 0;
    self.view.layer.borderWidth = 0;
    self.view.hidden = NO;
    self.view.alpha = 1;
    self.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.view.backgroundColor = UIColor.blackColor;
    self.modalPresentationStyle = UIModalPresentationFullScreen;
    MultitaskDockManager.shared.immersiveGuestActive = YES;
    [NSNotificationCenter.defaultCenter postNotificationName:@"LiveBoardPauseController" object:nil];
    [self updateVerticalConstraints];
    // iOS-style open: the app grows into place instead of popping on screen.
    BOOL animate = !UIAccessibilityIsReduceMotionEnabled();
    if (animate) { self.view.transform = CGAffineTransformMakeScale(0.84, 0.84); self.view.alpha = 0; self.view.layer.cornerRadius = 44; self.view.clipsToBounds = YES; }
    [presenter presentViewController:self animated:NO completion:^{
        if (animate) {
            [UIView animateWithDuration:0.38 delay:0 usingSpringWithDamping:0.88 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{
                self.view.transform = CGAffineTransformIdentity; self.view.alpha = 1; self.view.layer.cornerRadius = 0;
            } completion:^(BOOL f) { self.view.clipsToBounds = NO; }];
        }
        [self setNeedsStatusBarAppearanceUpdate];
        [self setNeedsUpdateOfHomeIndicatorAutoHidden];
        [self setNeedsUpdateOfSupportedInterfaceOrientations];
        [self.view.window.windowScene requestGeometryUpdateWithPreferences:[[UIWindowSceneGeometryPreferencesIOS alloc] initWithInterfaceOrientations:self.guestOrientationMask] errorHandler:^(NSError *error) {}];
        [self.appSceneVC updateFrameWithSettingsBlock:nil];
        [self.strataTools update];
        [MultitaskDockManager.shared windowsChanged];
    }];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (self.immersivePresented) {
        self.resizeHandle.hidden = YES;
        [self.strataTools layout];
        [self.appSceneVC updateFrameWithSettingsBlock:^(UIMutableApplicationSceneSettings *settings) {
            settings.peripheryInsets = self.view.safeAreaInsets;
            settings.safeAreaInsetsPortrait = LCUIEdgeInsetsRotateToOrientation(self.view.safeAreaInsets, self.view.window.windowScene.interfaceOrientation);
        }];
    }
}

- (void)setupDecoratedView {
    CGFloat navBarHeight = 44;
    self.view.frame = _isMaximized ? MultitaskDockManager.shared.windowHostingView.bounds : [self strataPlace];
    
    // Navigation bar
    UINavigationBar *navigationBar = [[UINavigationBar alloc] initWithFrame:CGRectMake(0, 0, self.view.frame.size.width, navBarHeight)];
    navigationBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    UINavigationItem *navigationItem = [[UINavigationItem alloc] initWithTitle:self.title];
    navigationBar.items = @[navigationItem];
    
    self.view.axis = UILayoutConstraintAxisVertical;
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.view.layer.cornerRadius = 14;
    self.view.layer.cornerCurve = kCACornerCurveContinuous;
    self.view.layer.masksToBounds = YES;

    self.navigationBar = navigationBar;
    self.navigationItem = navigationBar.items.firstObject;
    if (!self.navigationBar.superview) {
        [self.view addArrangedSubview:self.navigationBar];
    }
    
    CGRect contentFrame = CGRectMake(0, 0, self.view.frame.size.width, self.view.frame.size.height - navBarHeight);
    UIView *fixedPositionContentView = [[UIView alloc] initWithFrame:contentFrame];
    self.contentView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    if([NSUserDefaults.lcSharedDefaults boolForKey:@"LCMultitaskBottomWindowBar"]) {
        [self.view insertArrangedSubview:fixedPositionContentView atIndex:0];
    } else {
        [self.view addArrangedSubview:fixedPositionContentView];
    }
    [self.view sendSubviewToBack:fixedPositionContentView];
    
    self.contentView = [[UIView alloc] initWithFrame:contentFrame];
    self.contentView.layer.anchorPoint = self.contentView.layer.position = CGPointMake(0, 0);
    self.contentView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [fixedPositionContentView addSubview:self.contentView];
    
    UIPanGestureRecognizer *moveGesture = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(moveWindow:)];
    moveGesture.minimumNumberOfTouches = 1;
    moveGesture.maximumNumberOfTouches = 1;
    [self.navigationBar addGestureRecognizer:moveGesture];
    UITapGestureRecognizer *frontGesture = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(bringToFront)];
    frontGesture.cancelsTouchesInView = NO;
    frontGesture.delaysTouchesEnded = NO;
    [self.navigationBar addGestureRecognizer:frontGesture];

    // Resize handle (idea stolen from Notes debugging window)
    UIPanGestureRecognizer *resizeGesture = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(resizeWindow:)];
    resizeGesture.minimumNumberOfTouches = 1;
    resizeGesture.maximumNumberOfTouches = 1;
    self.resizeHandle = [[ResizeHandleView alloc] initWithFrame:CGRectMake(self.view.frame.size.width - navBarHeight, self.view.frame.size.height - navBarHeight, navBarHeight, navBarHeight)];
    self.resizeHandle.alpha = _isMaximized ? 0.0 : 1.0;
    [self.resizeHandle addGestureRecognizer:resizeGesture];
    [self.view addSubview:self.resizeHandle];
    
    self.view.layer.borderWidth = _isMaximized ? 0.0 : 1.0;
    self.view.layer.borderColor = UIColor.secondarySystemBackgroundColor.CGColor;
    
    [self addChildViewController:_appSceneVC];
    [self.view insertSubview:_appSceneVC.view atIndex:0];
    _appSceneVC.view.translatesAutoresizingMaskIntoConstraints = NO;
    
    [self updateVerticalConstraints];
    [NSLayoutConstraint activateConstraints:@[
        [_appSceneVC.view.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_appSceneVC.view.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor]
    ]];
    
    
    NSUserDefaults *defaults = NSUserDefaults.lcSharedDefaults;

    [defaults addObserver:self forKeyPath:@"LCMultitaskBottomWindowBar" options:NSKeyValueObservingOptionNew context:NULL];
    self.strataObserving = YES;
}


// Stolen from UIKitester
- (UIView *)scaleSliderViewWithTitle:(NSString *)title min:(CGFloat)minValue max:(CGFloat)maxValue value:(CGFloat)initialValue stepInterval:(CGFloat)step {
    UIView *containerView = [[UIView alloc] init];
    containerView.translatesAutoresizingMaskIntoConstraints = NO;
    containerView.exclusiveTouch = YES;

    UIStackView *stackView = [[UIStackView alloc] init];
    stackView.axis = UILayoutConstraintAxisVertical;
    stackView.spacing = 0.0;
    stackView.translatesAutoresizingMaskIntoConstraints = NO;
    [containerView addSubview:stackView];
    
    [NSLayoutConstraint activateConstraints:@[
        [stackView.topAnchor constraintEqualToAnchor:containerView.topAnchor constant:10.0],
        [stackView.bottomAnchor constraintEqualToAnchor:containerView.bottomAnchor constant:-8.0],
        [stackView.leadingAnchor constraintEqualToAnchor:containerView.leadingAnchor constant:16.0],
        [stackView.trailingAnchor constraintEqualToAnchor:containerView.trailingAnchor constant:-16.0]
    ]];
    
    UILabel *label = [[UILabel alloc] init];
    label.text = title;
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.font = [UIFont boldSystemFontOfSize:12.0];
    [stackView addArrangedSubview:label];
    
    _UIPrototypingMenuSlider *slider = [[_UIPrototypingMenuSlider alloc] init];
    slider.minimumValue = minValue;
    slider.maximumValue = maxValue;
    slider.value = initialValue;
    slider.stepSize = step;
    
    NSLayoutConstraint *sliderHeight = [slider.heightAnchor constraintEqualToConstant:40.0];
    sliderHeight.active = YES;
    
    [stackView addArrangedSubview:slider];
    
    [slider addTarget:self action:@selector(scaleSliderChanged:) forControlEvents:UIControlEventValueChanged];
    
    return containerView;
}

- (void)scaleSliderChanged:(_UIPrototypingMenuSlider *)slider {
    self.scaleRatio = slider.value;
    self.appSceneVC.scaleRatio = _scaleRatio;
    if(self.appSceneVC.usesHostingControllerAPI) {
        self.appSceneVC.contentView.transform = CGAffineTransformMakeScale(_scaleRatio, _scaleRatio);
    } else {
        self.appSceneVC.contentView.layer.sublayerTransform = CATransform3DMakeScale(_scaleRatio, _scaleRatio, 1.0);
    }
    __weak typeof(self) weakSelf = self;
    [self.appSceneVC updateFrameWithSettingsBlock:^(UIMutableApplicationSceneSettings *settings) {
        if(weakSelf.isMaximized) {
            [weakSelf updateMaximizedSafeAreaWithSettings:settings];
        } else {
            // it seems some apps don't honor these settings so we don't cover the top of the app
            settings.peripheryInsets = UIEdgeInsetsZero;
            settings.safeAreaInsetsPortrait = UIEdgeInsetsZero;
        }
    }];
}

- (void)closeWindow {
    _isAppTerminationRequested = true;
    if([_appSceneVC isAppRunning]) {
        [_appSceneVC terminate];
        // iOS doesn't always report the end.
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            if (weakSelf && !weakSelf.strataEnded && !weakSelf.appSceneVC.isAppRunning) [weakSelf closeWindow];
        });
    } else {
        [_appSceneVC appTerminationCleanUp];
        [self appSceneVCAppDidExit:self.appSceneVC];
    }
}

- (void)dismissImmersiveAnimated:(BOOL)animated completion:(void (^)(void))completion {
    if (!self.immersivePresented) { if (completion) completion(); return; }
    UIViewController *root = self.presentingViewController;
    void (^finish)(void) = ^{
        // From below, so that a page the game has open goes too.
        [(root ?: self) dismissViewControllerAnimated:NO completion:^{
            self.immersivePresented = NO;
            MultitaskDockManager.shared.immersiveGuestActive = NO;
            self.view.transform = CGAffineTransformIdentity; self.view.alpha = 1; self.view.layer.cornerRadius = 0;
            if (self.strataEnded) { if (completion) completion(); return; }
            [MultitaskDockManager.shared attachWindows];
            [MultitaskDockManager.shared.windowHostingView addSubview:self.view];
            UIViewController *home = MultitaskDockManager.shared.windowHostingView.window.rootViewController ?: root;
            [home addChildViewController:self];
            [self didMoveToParentViewController:home];
            self.view.hidden = YES;
            [self.strataTools update];
            if (completion) completion();
        }];
    };
    if (!animated || UIAccessibilityIsReduceMotionEnabled()) { finish(); return; }
    // iOS-style close: the app shrinks and fades back into the launcher.
    self.view.clipsToBounds = YES;
    [UIView animateWithDuration:0.3 delay:0 usingSpringWithDamping:0.95 initialSpringVelocity:0 options:0 animations:^{
        self.view.transform = CGAffineTransformMakeScale(0.82, 0.82); self.view.alpha = 0; self.view.layer.cornerRadius = 44;
    } completion:^(BOOL f) { finish(); }];
}
- (void)minimizeWindow {
    if (self.immersivePresented) {
        [self dismissImmersiveAnimated:YES completion:^{
            [NSNotificationCenter.defaultCenter postNotificationName:@"LiveBoardResumeController" object:nil];
            [MultitaskDockManager.shared windowsChanged];
        }];
        return;
    }
    if (self.view.hidden) return;
    if (self.strataCorner) {
        self.view.hidden = YES;
        [self strataEndCorner];
        if (!self.immersiveRequested) { self.view.frame = [self strataPlace]; [self updateVerticalConstraints]; }
        [self.strataTools update];
        [MultitaskDockManager.shared windowsChanged];
        return;
    }
    [UIView animateWithDuration:0.22 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
        self.view.alpha = 0;
        self.view.transform = CGAffineTransformMakeScale(0.86, 0.86);
    } completion:^(BOOL finished) {
        if (!finished) return;
        self.view.hidden = YES;
        self.view.transform = CGAffineTransformIdentity;
        [self.view.superview sendSubviewToBack:self.view];
        [self.strataTools update];
        [MultitaskDockManager.shared windowsChanged];
    }];
}

- (void)minimizeWindowPiP {
    [UIView animateWithDuration:0.3 delay:0 options:UIViewAnimationOptionCurveEaseInOut animations:^{
        self.view.alpha = 0;
    } completion:^(BOOL finished) {
        self.view.hidden = YES;
        [MultitaskDockManager.shared windowsChanged];
    }];
}

- (void)unminimizeWindowPiP {
    [UIView animateWithDuration:0.3 delay:0 options:UIViewAnimationOptionCurveEaseInOut animations:^{
        self.view.hidden = NO;
        self.view.alpha = 1;
    } completion:^(BOOL finished) {
        [self.strataTools update];
        [MultitaskDockManager.shared windowsChanged];
        if (!self.strataFullAfterPiP) return;
        self.strataFullAfterPiP = NO;
        // After the picture is back in its window.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 500 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ if (!self.view.hidden && !self.strataCorner) [self strataGoFull]; });
    }];
}

- (void)appSceneVCAppDidExit:(AppSceneViewController*)vc {
    if (self.strataEnded) return;
    self.strataEnded = YES;
    BOOL manual = _isAppTerminationRequested;
    BOOL early = NSProcessInfo.processInfo.systemUptime - self.strataStarted < 12;
    [self.strataTools end];
    [MultitaskDockManager.shared removeWindow:self.view];
    if (self.immersivePresented) {
        self.immersivePresented = NO;
        [(self.presentingViewController ?: self) dismissViewControllerAnimated:NO completion:^{
            MultitaskDockManager.shared.immersiveGuestActive = NO;
            [NSNotificationCenter.defaultCenter postNotificationName:@"LiveBoardResumeController" object:nil];
        }];
    } else {
        [UIView animateWithDuration:0.2 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
            self.view.alpha = 0;
            self.view.transform = CGAffineTransformScale(self.view.transform, 0.9, 0.9);
        } completion:^(BOOL b){
            [self.view removeFromSuperview];
            [self willMoveToParentViewController:nil];
            [self removeFromParentViewController];
        }];
    }
    // The reason, if there is one, arrives a moment later.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 500 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        void (^handler)(NSNumber *, NSError *) = self.pidAvailableHandler;
        self.pidAvailableHandler = nil;
        if (handler) { handler(nil, [NSError errorWithDomain:@"StrataWindow" code:2 userInfo:@{NSLocalizedDescriptionKey: @"The game closed before it opened."}]); return; }
        if (manual || self.strataFailed || self.strataJIT) return;
        if (early) [self strataTell:[NSString stringWithFormat:@"%@ closed by itself", self.title ?: @"The game"] message:@"It ended a few seconds after it opened." copy:NO];
        else if (self.strataWindow) [MultitaskRelaunchManager scheduleRelaunchIfNeededWithBundleId:vc.bundleId dataUUID:self.dataUUID isManualTermination:NO];
    });
}

- (void)appSceneVC:(AppSceneViewController*)vc didInitializeWithError:(NSError *)error {
    dispatch_async(dispatch_get_main_queue(), ^{
        void (^handler)(NSNumber *, NSError *) = self.pidAvailableHandler;
        self.pidAvailableHandler = nil;
        if(error) {
            self.strataFailed = YES;
            [vc appTerminationCleanUp];
            // Whoever opened the game shows the reason. Later on, nobody else would.
            if (handler) handler(nil, error);
            else [self strataTell:@"lc.common.error".loc message:error.localizedDescription copy:YES];
        } else {
            self.pid = vc.pid;
            if (handler) handler(@(self.pid), nil);
        }
    });
}

- (void)appSceneVCWillActivateScene:(AppSceneViewController *)vc {
    // Set up initial settings such as frame, safe area, etc
    [self appSceneVC:vc didUpdateFromSettings:vc.presenter.scene.settings.mutableCopy transitionContext:nil lifecycleActionType:0];
}

- (void)appSceneVC:(AppSceneViewController*)vc didUpdateFromSettings:(UIMutableApplicationSceneSettings *)baseSettings transitionContext:(id)newContext lifecycleActionType:(uint32_t)actionType {
    if (self.immersivePresented) return; // full screen follows its own layout
    [self.appSceneVC updateSettingsWithBlock:^(UIMutableApplicationSceneSettings *settings) {
        settings.userInterfaceStyle = baseSettings.userInterfaceStyle;
        settings.interfaceOrientation = baseSettings.interfaceOrientation;
        settings.deviceOrientation = baseSettings.deviceOrientation;
        settings.foreground = YES;
        
        if(self.isMaximized) {
            [self updateMaximizedFrameWithSettings:settings];
        } else {
            [self updateWindowedFrameWithSettings:settings];
        }
        CGRect newFrame = CGRectMake(0, 0, self.view.bounds.size.width, self.view.bounds.size.height - (self.navigationBar.hidden ? 0 : self.navigationBar.frame.size.height)/self.scaleRatio);
        
        if(UIInterfaceOrientationIsLandscape(baseSettings.interfaceOrientation)) {
            settings.frame = CGRectMake(0, 0, newFrame.size.height, newFrame.size.width);
        } else {
            settings.frame = CGRectMake(0, 0, newFrame.size.width, newFrame.size.height);
        }
    }];
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    [self.view layoutIfNeeded];
    [UIView animateWithDuration:0.3 animations:^{
        BOOL bottomWindowBar = [change[NSKeyValueChangeNewKey] boolValue];
        if(bottomWindowBar) {
            self.navigationItem.leftBarButtonItems = self.navigationItem.rightBarButtonItems;
            self.navigationItem.rightBarButtonItems = nil;
            [self.view addArrangedSubview:self.navigationBar];
        } else {
            self.navigationItem.rightBarButtonItems = self.navigationItem.leftBarButtonItems;
            self.navigationItem.leftBarButtonItems = nil;
            [self.view insertArrangedSubview:self.navigationBar atIndex:0];
        }
        
        [self updateVerticalConstraints];
        
        if(_isMaximized) {
            [self.appSceneVC updateSettingsWithBlock:^(UIMutableApplicationSceneSettings *settings) {
                [self updateMaximizedFrameWithSettings:settings];
            }];
        }
        [self.view layoutIfNeeded];
    }];
}

- (void)moveWindow:(UIPanGestureRecognizer*)sender {
    if (sender.state == UIGestureRecognizerStateBegan) [self bringToFront];
    if(_isMaximized) return;
    
    CGPoint point = [sender translationInView:self.view.superview];
    [sender setTranslation:CGPointZero inView:self.view.superview];

    self.view.center = CGPointMake(self.view.center.x + point.x, self.view.center.y + point.y);
    if (sender.state == UIGestureRecognizerStateEnded || sender.state == UIGestureRecognizerStateCancelled) {
        CGRect kept = [self keptOnScreen:self.view.frame];
        if (!CGRectEqualToRect(kept, self.view.frame)) {
            [UIView animateWithDuration:0.3 delay:0 usingSpringWithDamping:0.85 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ self.view.frame = kept; } completion:^(BOOL done) { [self strataKeepPlace]; }];
        } else { [self strataKeepPlace]; }
    }
}

- (void)resizeWindow:(UIPanGestureRecognizer*)sender {
    if (sender.state == UIGestureRecognizerStateBegan) [self bringToFront];
    if(_isMaximized) return;
    
    CGPoint point = [sender translationInView:self.view.superview];
    [sender setTranslation:CGPointZero inView:self.view.superview];

    // Never smaller than its bar with a name and three buttons, nor larger than the screen.
    CGRect frame = self.view.frame, room = [self strataRoom];
    frame.size.width = MIN(room.size.width, MAX(220, frame.size.width + point.x));
    frame.size.height = MIN(room.size.height, MAX(180, frame.size.height + point.y));
    self.view.frame = frame;
    if (sender.state == UIGestureRecognizerStateEnded || sender.state == UIGestureRecognizerStateCancelled) [self strataKeepPlace];
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesBegan:touches withEvent:event];
    // FIXME: how to bring view to front when touching the passthrough view?
    [self.view.superview bringSubviewToFront:self.view];
}

- (void)updateVerticalConstraints {
    [self.view layoutIfNeeded];
    [UIView animateWithDuration:0.3 animations:^{
        BOOL bottomWindowBar = [NSUserDefaults.lcSharedDefaults boolForKey:@"LCMultitaskBottomWindowBar"];
        BOOL hideWindowBar = self.immersiveRequested || self.strataCorner;
        CGFloat navBarHeight = hideWindowBar ? 0 : 44;
        self.navigationBar.alpha = hideWindowBar ? 0 : 1;
        self.navigationBar.hidden = hideWindowBar;
        
        // Update safe area insets
        if(self.isMaximized) {
            self.appSceneVC.shouldSkipDebounceOnce = YES;
            __weak typeof(self) weakSelf = self;
            [self.appSceneVC updateSettingsWithBlock:^(UIMutableApplicationSceneSettings *settings) {
                [weakSelf updateMaximizedFrameWithSettings:settings];
            }];
        }
        
        [NSLayoutConstraint deactivateConstraints:self.activatedVerticalConstraints];
        if(bottomWindowBar) {
            self.activatedVerticalConstraints = @[
                [self.appSceneVC.view.topAnchor constraintEqualToAnchor:self.view.topAnchor],
                [self.appSceneVC.view.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor constant:-navBarHeight],
                [self.navigationBar.heightAnchor constraintEqualToConstant:navBarHeight]
            ];
        } else {
            self.activatedVerticalConstraints = @[
                [self.appSceneVC.view.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:navBarHeight],
                [self.appSceneVC.view.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
                [self.navigationBar.heightAnchor constraintEqualToConstant:navBarHeight]
            ];
        }
        [NSLayoutConstraint activateConstraints:self.activatedVerticalConstraints];

        [self.view layoutIfNeeded];
    }];
}

- (UIEdgeInsets)updateMaximizedSafeAreaWithSettings:(UIMutableApplicationSceneSettings *)settings {
    BOOL bottomWindowBar = [NSUserDefaults.lcSharedDefaults boolForKey:@"LCMultitaskBottomWindowBar"];
    UIEdgeInsets safeAreaInsets = self.view.window.safeAreaInsets;
    if(self.navigationBar.hidden) {
        settings.peripheryInsets = safeAreaInsets;
        safeAreaInsets = UIEdgeInsetsZero;
    } else if(bottomWindowBar) {
        // allow the control bar to overlap the bottom safe area
        safeAreaInsets.bottom = 0;
        settings.peripheryInsets = safeAreaInsets;
        safeAreaInsets.top = safeAreaInsets.left = safeAreaInsets.right = 0;
    } else {
        settings.peripheryInsets = UIEdgeInsetsMake(0, safeAreaInsets.left, safeAreaInsets.bottom, safeAreaInsets.right);
        safeAreaInsets.bottom = safeAreaInsets.left = safeAreaInsets.right = 0;
    }
    
    // scale peripheryInsets to match the scale ratio
    settings.peripheryInsets = UIEdgeInsetsMake(settings.peripheryInsets.top/_scaleRatio, settings.peripheryInsets.left/_scaleRatio, settings.peripheryInsets.bottom/_scaleRatio, settings.peripheryInsets.right/_scaleRatio);
    if(UIDevice.currentDevice.userInterfaceIdiom != UIUserInterfaceIdiomPad) {
        UIInterfaceOrientation currentOrientation = UIApp.statusBarOrientation;
        if(UIInterfaceOrientationIsLandscape(currentOrientation)) {
            safeAreaInsets.top = 0;
        }
        settings.safeAreaInsetsPortrait = LCUIEdgeInsetsRotateToOrientation(settings.peripheryInsets, currentOrientation);

    } else {
        settings.safeAreaInsetsPortrait = UIEdgeInsetsMake(settings.peripheryInsets.top, settings.peripheryInsets.left, settings.peripheryInsets.bottom, settings.peripheryInsets.right);
    }
    
    safeAreaInsets.bottom = 0;
    return safeAreaInsets;
}

- (void)updateMaximizedFrameWithSettings:(UIMutableApplicationSceneSettings *)settings {
    if (self.immersivePresented) { return; }
    [self updateMaximizedSafeAreaWithSettings:settings];
    self.view.frame = MultitaskDockManager.shared.windowHostingView.bounds;
}

- (void)updateWindowedFrameWithSettings:(UIMutableApplicationSceneSettings *)settings {
    settings.peripheryInsets = UIEdgeInsetsZero;
    settings.safeAreaInsetsPortrait = UIEdgeInsetsZero;
    CGRect frame = self.view.frame, room = [self strataRoom];
    if (frame.size.width <= room.size.width && frame.size.height <= room.size.height) return;
    self.view.frame = [StrataWindowPlace fit:frame room:room];
}

@end
