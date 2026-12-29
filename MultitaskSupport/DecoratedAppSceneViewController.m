#import "DecoratedAppSceneViewController.h"
#import "ResizeHandleView.h"
#import "LiveContainerSwiftUI-Swift.h"
#import "AppSceneViewController.h"
#import "UIKitPrivate+MultitaskSupport.h"
#import "PiPManager.h"
#import "VirtualWindowsHostView.h"
#import "../LiveContainer/Localization.h"
#import "utils.h"

@interface DecoratedAppSceneViewController() <UIGestureRecognizerDelegate>
/// Where the finger was when a window began to move.
@property(nonatomic) CGPoint moveStart;
@property(nonatomic) NSArray* activatedVerticalConstraints;
@property(nonatomic) NSString* dataUUID;
@property(nonatomic) int pid;
@property(nonatomic) CGRect originalFrame;
/// How the iPhone was held, and how large the room then was, when `originalFrame` was set.
@property(nonatomic) NSInteger placedWay;
@property(nonatomic) CGSize placedRoom;
@property(nonatomic) bool isAppTerminationRequested;
@property(nonatomic) UIInterfaceOrientationMask guestOrientationMask;
@property(nonatomic) StrataPlayHandle *playHandle;
@property(nonatomic) UIView *cornerCover;
@property(nonatomic) CGPoint cornerCenter;
@property(nonatomic) BOOL watchesBar;
@property(nonatomic) CGRect placeBeforeMove;
@property(nonatomic) UIView *snapHint;
@property(nonatomic) NSInteger snapZone;
@property(nonatomic) UIView *morphCover;
@property(nonatomic) BOOL opensInWindow;
@property(nonatomic, readwrite) BOOL onDisplay;
@property(nonatomic) UIView *displayStage;
@property(nonatomic) UIView *displayCover;
/// The second handle, at the lower left.
@property(nonatomic) UIView *otherHandle;
/// The size the game had when the pull on a corner began.
@property(nonatomic) CGSize sizeBeforePull;
@end

static BOOL strataNextOpensFull = NO;
static const CGFloat StrataBarHeight = 26;

/// A window's bar: thin, without the game's name, with four small buttons. The space between them moves the window.
@interface StrataWindowBar : UIView
@property(nonatomic) UIButton *more;
/// From the outer edge inwards: close, full size, put away.
@property(nonatomic) NSArray<UIButton *> *buttons;
@property(nonatomic) BOOL onLeft;
@property(nonatomic) UIView *grip;
@end
@implementation StrataWindowBar
+ (UIButton *)button:(NSString *)symbol color:(UIColor *)color label:(NSString *)label {
    UIButtonConfiguration *look = [UIButtonConfiguration plainButtonConfiguration];
    look.contentInsets = NSDirectionalEdgeInsetsZero;
    // A small dot with its sign; the whole of its room takes the finger.
    UIImageSymbolConfiguration *config = [[UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightSemibold]
        configurationByApplyingConfiguration:[UIImageSymbolConfiguration configurationWithPaletteColors:@[[UIColor colorWithWhite:0 alpha:0.7], color]]];
    look.image = [UIImage systemImageNamed:symbol withConfiguration:config];
    UIButton *button = [UIButton buttonWithConfiguration:look primaryAction:nil];
    button.accessibilityLabel = label;
    return button;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = UIColor.secondarySystemBackgroundColor;
    self.grip = [UIView new];
    self.grip.backgroundColor = UIColor.tertiaryLabelColor;
    self.grip.layer.cornerRadius = 2;
    self.grip.userInteractionEnabled = NO;
    [self addSubview:self.grip];
    return self;
}
- (void)setButtons:(NSArray<UIButton *> *)buttons more:(UIButton *)more {
    self.buttons = buttons; self.more = more;
    for (UIButton *button in buttons) [self addSubview:button];
    [self addSubview:more];
}
- (void)setOnLeft:(BOOL)onLeft { _onLeft = onLeft; [self setNeedsLayout]; }
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width, high = self.bounds.size.height, room = 32, edge = 4;
    [self.buttons enumerateObjectsUsingBlock:^(UIButton *button, NSUInteger i, BOOL *stop) {
        button.frame = CGRectMake(self.onLeft ? edge + room * i : width - edge - room * (i + 1), 0, room, high);
    }];
    self.more.frame = CGRectMake(self.onLeft ? width - edge - room : edge, 0, room, high);
    self.grip.frame = CGRectMake((width - 34) / 2, (high - 4) / 2, 34, 4);
}
@end
static NSString *const StrataWindowPlacesKey = @"StrataWindowPlaces";

@implementation DecoratedAppSceneViewController
+ (BOOL)nextOpensFull { return strataNextOpensFull; }
+ (void)setNextOpensFull:(BOOL)value { strataNextOpensFull = value; }
- (NSString *)gameUUID { return self.dataUUID; }
- (instancetype)initWindowName:(NSString*)windowName bundleId:(NSString*)bundleId dataUUID:(NSString*)dataUUID rootVC:(UIViewController*)rootVC {
    return [self initWindowName:windowName bundleId:bundleId dataUUID:dataUUID rootVC:rootVC fullScreen:NO];
}
- (instancetype)initWindowName:(NSString*)windowName bundleId:(NSString*)bundleId dataUUID:(NSString*)dataUUID rootVC:(UIViewController*)rootVC fullScreen:(BOOL)fullScreen {
    return [self initWindowName:windowName bundleId:bundleId dataUUID:dataUUID rootVC:rootVC fullScreen:fullScreen jitToken:nil];
}
- (instancetype)initWindowName:(NSString*)windowName bundleId:(NSString*)bundleId dataUUID:(NSString*)dataUUID rootVC:(UIViewController*)rootVC fullScreen:(BOOL)fullScreen jitToken:(NSString*)jitToken {
    self = [super initWithNibName:nil bundle:nil];
    self.view = [[UIStackView alloc] initWithFrame:self.view.frame];
    // The host may have been left behind by a screen that is gone, or be under an open sheet.
    if (!fullScreen) [MultitaskDockManager.shared prepareStage];
    [MultitaskDockManager.shared.windowHostingView addSubview:self.view];
    [rootVC addChildViewController:self];
    BOOL opensFull = strataNextOpensFull;
    strataNextOpensFull = NO;
    _isStarting = YES;
    
    _dataUUID = dataUUID;
    _scaleRatio = 1.0;
    _immersiveRequested = fullScreen;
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
    // Asked for in a window, it opens in one, even if it filled the screen last time.
    _opensInWindow = !fullScreen && !opensFull;
    _isMaximized = !_opensInWindow || [NSUserDefaults.lcUserDefaults boolForKey:@"LCLaunchMultitaskMaximized"];
    _appSceneVC = [[AppSceneViewController alloc] initWithBundleId:bundleId dataUUID:dataUUID delegate:self jitToken:jitToken];
    if (!_appSceneVC) {
        [self.view removeFromSuperview];
        [self removeFromParentViewController];
        return self;
    }
    self.title = windowName;
    [self setupDecoratedView];
    
    [MultitaskDockManager.shared addRunningApp:windowName appUUID:dataUUID view:self.view];
    if (!fullScreen && _isMaximized && [NSUserDefaults.lcSharedDefaults boolForKey:@"LCMaxOneAppOnStage"]) [MultitaskDockManager.shared minimizeAllWindowsWithExcept:self];
    
    NSArray *menuItems = @[
        [UIAction actionWithTitle:@"Shrink to corner".loc image:[UIImage systemImageNamed:@"arrow.down.right.and.arrow.up.left"] identifier:nil handler:^(UIAction * _Nonnull action) { [self shrinkToCorner]; }],
        [UIAction actionWithTitle:@"lc.multitask.enablePip".loc image:[UIImage systemImageNamed:@"pip.enter"] identifier:nil handler:^(UIAction * _Nonnull action) { [self togglePiP]; }],
        [UICustomViewMenuElement elementWithViewProvider:^UIView *(UICustomViewMenuElement *element) {
            return [self scaleSliderViewWithTitle:@"lc.multitask.scale".loc min:0.5 max:2.0 value:self.scaleRatio stepInterval:0.01];
        }]
    ];
    

    __weak typeof(self) weakSelf = self;
    // Built each time it opens, for the places and the games there are then.
    UIDeferredMenuElement *now = [UIDeferredMenuElement elementWithUncachedProvider:^(void (^done)(NSArray<UIMenuElement *> *)) {
        if (!weakSelf.appSceneVC.isAppRunning) {
            done(@[[UIMenu menuWithTitle:NSLocalizedString(@"lc.multitaskAppWindow.appTerminated", nil) children:@[]]]);
        } else {
            done([[weakSelf placeItems] arrayByAddingObjectsFromArray:menuItems]);
        }
    }];
    UIButton *more = [StrataWindowBar button:@"ellipsis.circle.fill" color:UIColor.systemGrayColor label:@"More".loc];
    more.menu = [UIMenu menuWithTitle:@"" children:@[now]];
    more.showsMenuAsPrimaryAction = YES;

    UIButton *minimizeButton = [StrataWindowBar button:@"minus.circle.fill" color:UIColor.systemYellowColor label:@"Put away".loc];
    [minimizeButton addTarget:self action:@selector(minimizeWindow) forControlEvents:UIControlEventTouchUpInside];
    UIButton *maximizeButton = [StrataWindowBar button:@"arrow.up.left.and.arrow.down.right.circle.fill" color:UIColor.systemGreenColor label:@"Full size".loc];
    [maximizeButton addTarget:self action:@selector(maximizeWindow) forControlEvents:UIControlEventTouchUpInside];
    UIButton *closeButton = [StrataWindowBar button:@"xmark.circle.fill" color:UIColor.systemRedColor label:@"Close".loc];
    [closeButton addTarget:self action:@selector(closeWindow) forControlEvents:UIControlEventTouchUpInside];

    StrataWindowBar *bar = (StrataWindowBar *)self.navigationBar;
    [bar setButtons:@[closeButton, maximizeButton, minimizeButton] more:more];
    // The resize handle would lie on the close button, so a bar at the bottom has its buttons on the left.
    bar.onLeft = [NSUserDefaults.lcSharedDefaults boolForKey:@"LCMultitaskBottomWindowBar"];

    return self;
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
        [UIAction actionWithTitle:(wide ? @"Left half" : @"Top half").loc image:[UIImage systemImageNamed:wide ? @"rectangle.lefthalf.filled" : @"rectangle.tophalf.filled"] identifier:nil handler:^(UIAction *action) { [weakSelf placeInHalf:0]; }],
        [UIAction actionWithTitle:(wide ? @"Right half" : @"Bottom half").loc image:[UIImage systemImageNamed:wide ? @"rectangle.righthalf.filled" : @"rectangle.bottomhalf.filled"] identifier:nil handler:^(UIAction *action) { [weakSelf placeInHalf:1]; }],
    ]];
    if (self.canShareScreen) {
        [items addObject:[UIAction actionWithTitle:@"Share the screen".loc image:[UIImage systemImageNamed:wide ? @"rectangle.split.2x1" : @"rectangle.split.1x2"] identifier:nil handler:^(UIAction *action) { [weakSelf shareScreen]; }]];
    }
    for (NSString *name in MultitaskDockManager.shared.otherGames) {
        // "id|name"
        NSRange mark = [name rangeOfString:@"|"];
        if (mark.location == NSNotFound) continue;
        NSString *uuid = [name substringToIndex:mark.location], *title = [name substringFromIndex:mark.location + 1];
        if ([uuid isEqualToString:self.dataUUID]) continue;
        [items addObject:[UIAction actionWithTitle:title image:[UIImage systemImageNamed:@"gamecontroller.fill"] identifier:nil handler:^(UIAction *action) { [MultitaskDockManager.shared switchTo:uuid from:weakSelf]; }]];
    }
    return items;
}
/// The game to share the screen with: the next one on it, else the last one that was put away.
- (DecoratedAppSceneViewController *)strataPartner {
    DecoratedAppSceneViewController *seen = [self strataOtherWindows].firstObject;
    if (seen) return seen;
    for (UIView *view in MultitaskDockManager.shared.windowHostingView.subviews.reverseObjectEnumerator) {
        DecoratedAppSceneViewController *other = (id)view._viewDelegate;
        if (other == self || ![other isKindOfClass:DecoratedAppSceneViewController.class] || other.immersiveRequested || other.isClosing || !other.appSceneVC.isAppRunning) continue;
        if ([PiPManager.shared isPiPWithDecoratedVC:other]) continue;
        return other;
    }
    return nil;
}
- (BOOL)canShareScreen { return [self strataPartner] != nil; }
- (void)shareScreen {
    DecoratedAppSceneViewController *other = [self strataPartner];
    if (!other) return;
    BOOL away = other.view.hidden;
    if (away) {
        // Behind this one, and already in its half when it shows.
        [other.view.layer removeAllAnimations];
        other.view.transform = CGAffineTransformIdentity;
    }
    [self bringToFront];
    [self placeInHalf:0]; [other placeInHalf:1];
    if (away) {
        other.view.hidden = NO;
        other.view.alpha = 0;
        other.view.transform = CGAffineTransformMakeScale(0.9, 0.9);
        [UIView animateWithDuration:0.4 delay:0.06 usingSpringWithDamping:0.9 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{
            other.view.alpha = 1; other.view.transform = CGAffineTransformIdentity;
        } completion:^(BOOL done) { if (!other.view.hidden) [other.appSceneVC updateFrameWithSettingsBlock:nil]; }];
    }
    [MultitaskDockManager.shared windowsChanged];
}
- (void)togglePiP {
    [self backFromDisplay];
    if ([PiPManager.shared isPiPWithVC:self.appSceneVC]) [PiPManager.shared stopPiP];
    else [PiPManager.shared startPiPWithVC:self.appSceneVC];
}
- (CGRect)half:(int)half {
    CGRect room = [self strataRoom], frame = room;
    if (room.size.width > room.size.height) { frame.size.width = floor((room.size.width - 6) / 2); if (half) frame.origin.x = CGRectGetMaxX(room) - frame.size.width; }
    else { frame.size.height = floor((room.size.height - 6) / 2); if (half) frame.origin.y = CGRectGetMaxY(room) - frame.size.height; }
    return frame;
}
- (void)placeInHalf:(int)half {
    CGRect room = [self strataRoom], frame = [self half:half];
    if (room.size.width < 1 || room.size.height < 1) return;
    [self morph:^{
        self.originalFrame = CGRectMake(frame.origin.x / room.size.width, frame.origin.y / room.size.height, frame.size.width, frame.size.height);
        self.isMaximized = NO;
    }];
}

#pragma mark Changing size

/// Every change of size in one movement. The game takes its new size once, behind a picture of how it was, and the picture
/// gives way while the window travels. Resizing step by step instead would make the game draw itself anew all the way.
- (void)morph:(void (^)(void))change {
    UIView *view = self.view;
    CALayer *now = view.layer.presentationLayer ?: view.layer;
    CGRect from = now.frame;
    CGFloat round = now.cornerRadius * from.size.width / MAX(1, now.bounds.size.width);
    BOOL seen = view.window && !view.hidden && view.alpha > 0.5 && from.size.width > 1 && from.size.height > 1;
    UIView *cover = seen ? [view snapshotViewAfterScreenUpdates:NO] : nil;
    self.isLeaving = NO;
    [self.morphCover removeFromSuperview];
    [view.layer removeAllAnimations];
    [UIView performWithoutAnimation:^{
        [self endCornerAnimated:NO];
        change();
        view.transform = CGAffineTransformIdentity;
        [self.playHandle closePanel];
        [self updateVerticalConstraints];
        CGRect target = self.isMaximized ? view.superview.bounds : [self windowFrame];
        view.frame = target;
        [self dressWindow];
        [self.appSceneVC updateSettingsWithBlock:^(UIMutableApplicationSceneSettings *settings) {
            if (self.isMaximized) [self updateMaximizedFrameWithSettings:settings]; else [self updateWindowedFrameWithSettings:settings];
        }];
        view.frame = target;
        [view layoutIfNeeded];
    }];
    [self.appSceneVC updateFrameWithSettingsBlock:nil];
    [self refreshHandle];
    [self savePlace];
    [MultitaskDockManager.shared windowsChanged];
    CGRect to = view.frame;
    if (!cover || to.size.width < 1 || to.size.height < 1) return;
    cover.frame = view.bounds;
    cover.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    cover.userInteractionEnabled = NO;
    [view addSubview:cover];
    self.morphCover = cover;
    if (!UIAccessibilityIsReduceMotionEnabled()) {
        CGFloat last = view.layer.cornerRadius;
        view.transform = CGAffineTransformConcat(CGAffineTransformMakeScale(from.size.width / to.size.width, from.size.height / to.size.height),
                                                 CGAffineTransformMakeTranslation(CGRectGetMidX(from) - CGRectGetMidX(to), CGRectGetMidY(from) - CGRectGetMidY(to)));
        view.layer.cornerRadius = round;
        [UIView animateWithDuration:0.44 delay:0 usingSpringWithDamping:0.92 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{
            view.transform = CGAffineTransformIdentity;
            view.layer.cornerRadius = last;
        } completion:^(BOOL finished) {
            // The screen may have turned on the way.
            if (finished) [self hostResized];
        }];
    }
    [UIView animateWithDuration:0.24 delay:0.16 options:UIViewAnimationOptionCurveEaseInOut | UIViewAnimationOptionAllowUserInteraction animations:^{ cover.alpha = 0; } completion:^(BOOL finished) { [cover removeFromSuperview]; }];
}
- (CGAffineTransform)awayTransform {
    UIView *view = self.view;
    CGRect spot = self.gameUUID ? [StrataOpenSpots spotFor:self.gameUUID] : CGRectNull;
    CGSize size = view.bounds.size;
    if (CGRectIsNull(spot) || !view.superview || size.width < 1 || size.height < 1 || UIAccessibilityIsReduceMotionEnabled()) return CGAffineTransformMakeScale(0.86, 0.86);
    CGRect place = [view.superview convertRect:spot fromView:nil];
    CGFloat scale = MIN(place.size.width, place.size.height) / MIN(size.width, size.height);
    return CGAffineTransformConcat(CGAffineTransformMakeScale(scale, scale), CGAffineTransformMakeTranslation(CGRectGetMidX(place) - view.center.x, CGRectGetMidY(place) - view.center.y));
}
- (void)roundLikeIcon { self.view.layer.cornerRadius = MIN(self.view.bounds.size.width, self.view.bounds.size.height) * 0.23; }

#pragma mark Remembered size

- (NSInteger)strataWay { return MultitaskDockManager.shared.windowHostingView.window.windowScene.interfaceOrientation; }
- (void)setOriginalFrame:(CGRect)frame {
    _originalFrame = frame;
    _placedWay = [self strataWay];
    _placedRoom = [self strataRoom].size;
}
/// The iPhone turned: a window stays on the same spot of the glass, at the same size. Only what is in it turns.
/// Worked out from the place it was given, not from the view, which may have been moved by the turn already.
- (BOOL)keepPlaceAcrossTurn {
    NSInteger way = [self strataWay], old = self.placedWay;
    CGSize room = [self strataRoom].size, before = self.placedRoom, screen = MultitaskDockManager.shared.windowHostingView.bounds.size;
    if (way == UIInterfaceOrientationUnknown || old == UIInterfaceOrientationUnknown || way == old) return NO;
    // The new way is known a moment before the screen has its new shape.
    if ((screen.width > screen.height) != UIInterfaceOrientationIsLandscape(way) || room.width < 1 || room.height < 1 || before.width < 1) return NO;
    CGRect place = CGRectMake(self.originalFrame.origin.x * before.width, self.originalFrame.origin.y * before.height, self.originalFrame.size.width, self.originalFrame.size.height);
    CGRect turned = [StrataWindowPlace turn:place from:old to:way screen:screen];
    self.originalFrame = CGRectMake(turned.origin.x / room.width, turned.origin.y / room.height, turned.size.width, turned.size.height);
    return YES;
}
- (NSString *)placeSide { CGRect room = [self strataRoom]; return room.size.width > room.size.height ? @"wide" : @"tall"; }
/// Where this game's window was last, separately for portrait and landscape.
- (NSDictionary *)savedPlace {
    id all = [NSUserDefaults.lcSharedDefaults objectForKey:StrataWindowPlacesKey];
    id mine = [all isKindOfClass:NSDictionary.class] && self.dataUUID ? all[self.dataUUID] : nil;
    return [mine isKindOfClass:NSDictionary.class] ? mine : nil;
}
- (void)savePlace {
    // A game that was opened full screen never asked for a window.
    if (!self.dataUUID || self.immersiveRequested) return;
    [self keepPlaceAcrossTurn];
    NSUserDefaults *defaults = NSUserDefaults.lcSharedDefaults;
    NSMutableDictionary *all = [([defaults dictionaryForKey:StrataWindowPlacesKey] ?: @{}) mutableCopy];
    NSMutableDictionary *mine = [([self savedPlace] ?: @{}) mutableCopy];
    [mine removeObjectForKey:@"full"];
    if (!self.isMaximized && self.view.bounds.size.width > 100) mine[[self placeSide]] = NSStringFromCGRect(self.originalFrame);
    all[self.dataUUID] = mine;
    [defaults setObject:all forKey:StrataWindowPlacesKey];
}

/// The game is still open and is launched again. Its size stays as the person left it, unless they now chose the other way.
- (void)openInWindow:(BOOL)window {
    if (window == self.opensInWindow || self.immersivePresented || self.isClosing) return;
    self.opensInWindow = window;
    if (self.isMaximized != window && !(window && self.immersiveRequested)) return;
    [self morph:^{
        self.immersiveRequested = NO;
        self.view.autoresizingMask = UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleBottomMargin;
        self.isMaximized = !window;
    }];
}

#pragma mark In a corner

/// The picture is only scaled, so the game itself keeps its size and never notices.
- (void)shrinkToCorner {
    [self backFromDisplay];
    if (self.inCorner || self.immersivePresented || self.view.hidden) return;
    self.inCorner = YES;
    [self.playHandle closePanel];
    self.appSceneVC.shouldIgnoreSceneUpdates = YES;
    UIView *cover = [[UIView alloc] initWithFrame:self.view.bounds];
    cover.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    cover.backgroundColor = [UIColor colorWithWhite:0 alpha:0.001];
    cover.isAccessibilityElement = YES;
    cover.accessibilityTraits = UIAccessibilityTraitButton;
    cover.accessibilityLabel = [NSString stringWithFormat:@"Back to %@".loc, self.title ?: @"the game".loc];
    [cover addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(leaveCorner)]];
    [cover addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(moveCorner:)]];
    [self.view addSubview:cover];
    self.cornerCover = cover;
    CGRect room = [self strataRoom];
    self.cornerCenter = CGPointMake(CGRectGetMaxX(room), CGRectGetMinY(room));
    [self refreshHandle];
    [UIView animateWithDuration:0.42 delay:0 usingSpringWithDamping:0.86 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ [self placeCorner]; } completion:nil];
    [MultitaskDockManager.shared windowsChanged];
}
- (void)placeCorner {
    CGRect place = [StrataWindowPlace cornerFor:self.view.bounds.size near:self.cornerCenter in:[self strataRoom]];
    CGFloat scale = place.size.width / MAX(1, self.view.bounds.size.width);
    self.view.transform = CGAffineTransformMakeScale(scale, scale);
    self.view.center = CGPointMake(CGRectGetMidX(place), CGRectGetMidY(place));
    self.view.layer.cornerRadius = 16 / MAX(scale, 0.05);
    self.view.layer.borderWidth = 1 / MAX(scale, 0.05);
}
- (void)moveCorner:(UIPanGestureRecognizer *)sender {
    UIView *host = self.view.superview;
    CGPoint point = [sender translationInView:host], speed = [sender velocityInView:host];
    [sender setTranslation:CGPointZero inView:host];
    self.view.center = CGPointMake(self.view.center.x + point.x, self.view.center.y + point.y);
    if (sender.state != UIGestureRecognizerStateEnded && sender.state != UIGestureRecognizerStateCancelled) return;
    CGPoint end = CGPointMake(self.view.center.x + speed.x * 0.12, self.view.center.y + speed.y * 0.12);
    // Thrown off the side: put away, like Picture in Picture. A small quick move near the edge only moves it.
    CGFloat width = host.bounds.size.width, x = self.view.center.x;
    BOOL off = x < 0 || x > width;
    BOOL thrown = fabs(speed.x) > 900 && fabs(speed.x) > fabs(speed.y) * 1.5 && (end.x < 0 || end.x > width);
    if (sender.state == UIGestureRecognizerStateEnded && (off || thrown)) { [self minimizeWindow]; return; }
    self.cornerCenter = end;
    [UIView animateWithDuration:0.38 delay:0 usingSpringWithDamping:0.82 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ [self placeCorner]; } completion:nil];
}
/// Another game has taken the whole screen: out of sight at once, or both would go on drawing.
- (void)stepBehind {
    if (self.view.hidden || self.immersivePresented || self.inCorner) return;
    [self.playHandle closePanel];
    self.isLeaving = NO;
    self.view.hidden = YES;
    [self pauseIfHidden];
    [MultitaskDockManager.shared windowsChanged];
}
/// If chosen, a game that was put away rests like any app in the background, until it is opened again.
- (void)pauseIfHidden {
    if (![NSUserDefaults.lcSharedDefaults boolForKey:@"StrataPauseHidden"]) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (self.view.hidden && !self.immersivePresented && !self.isClosing && ![PiPManager.shared isPiPWithDecoratedVC:self]) [self.appSceneVC setResting:YES];
    });
}
#pragma mark On an external display

- (BOOL)showOnDisplay:(UIView *)stage {
    UIView *game = self.appSceneVC.contentView;
    CGSize room = stage.bounds.size;
    if (self.onDisplay || !game || !self.appSceneVC.isAppRunning || self.inCorner || self.isStarting || self.isClosing || self.isLeaving || self.view.hidden || room.width < room.height || room.height < 1) return NO;
    // A game that is only for portrait looks the same on a mirrored screen.
    if (!(self.guestOrientationMask & UIInterfaceOrientationMaskLandscape) || [PiPManager.shared isPiPWithDecoratedVC:self]) return NO;
    // As high as the iPhone is wide and as wide as the display's shape asks for, so texts and buttons keep a sensible size.
    CGSize phone = UIScreen.mainScreen.bounds.size;
    CGFloat height = MIN(phone.width, phone.height), width = round(height * room.width / room.height);
    [self scaleTo:1];
    [self.appSceneVC updateSettingsWithBlock:^(UIMutableApplicationSceneSettings *settings) {
        settings.interfaceOrientation = UIInterfaceOrientationLandscapeRight;
        settings.deviceOrientation = UIDeviceOrientationLandscapeLeft;
        settings.frame = CGRectMake(0, 0, height, width);
        settings.peripheryInsets = UIEdgeInsetsZero;
        settings.safeAreaInsetsPortrait = UIEdgeInsetsZero;
    }];
    // From here on the iPhone's own size and turns don't reach the game.
    self.appSceneVC.shouldIgnoreSceneUpdates = YES;
    self.onDisplay = YES;
    UIView *holder = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, height)];
    holder.clipsToBounds = YES;
    holder.center = CGPointMake(room.width / 2, room.height / 2);
    CGFloat scale = MIN(room.width / width, room.height / height);
    holder.transform = CGAffineTransformMakeScale(scale, scale);
    [stage addSubview:holder];
    [holder addSubview:game];
    self.displayStage = holder;

    UIView *cover = [[UIView alloc] initWithFrame:self.appSceneVC.view.frame];
    cover.backgroundColor = UIColor.blackColor;
    UIButton *back = [UIButton buttonWithType:UIButtonTypeSystem];
    [back setTitle:@"Show on iPhone".loc forState:UIControlStateNormal];
    back.tintColor = [UIColor colorWithWhite:0.4 alpha:1];
    [back addAction:[UIAction actionWithHandler:^(UIAction *action) { [StrataGameDisplay.shared showOnPhone]; }] forControlEvents:UIControlEventTouchUpInside];
    back.translatesAutoresizingMaskIntoConstraints = cover.translatesAutoresizingMaskIntoConstraints = NO;
    [cover addSubview:back];
    [self.view insertSubview:cover aboveSubview:self.appSceneVC.view];
    UIView *place = self.appSceneVC.view;
    [NSLayoutConstraint activateConstraints:@[
        [cover.topAnchor constraintEqualToAnchor:place.topAnchor], [cover.bottomAnchor constraintEqualToAnchor:place.bottomAnchor],
        [cover.leadingAnchor constraintEqualToAnchor:place.leadingAnchor], [cover.trailingAnchor constraintEqualToAnchor:place.trailingAnchor],
        [back.centerXAnchor constraintEqualToAnchor:cover.centerXAnchor], [back.centerYAnchor constraintEqualToAnchor:cover.centerYAnchor],
    ]];
    self.displayCover = cover;
    return YES;
}
- (void)backFromDisplay {
    if (!self.onDisplay) return;
    self.onDisplay = NO;
    UIView *game = self.appSceneVC.contentView;
    if (game && game.superview == self.displayStage) [self.appSceneVC.view insertSubview:game atIndex:0];
    [self.displayStage removeFromSuperview]; self.displayStage = nil;
    [self.displayCover removeFromSuperview]; self.displayCover = nil;
    self.appSceneVC.shouldIgnoreSceneUpdates = self.inCorner;
    if (!self.appSceneVC.isAppRunning) return;
    [self scaleTo:_scaleRatio];
    [self updateVerticalConstraints];
    self.appSceneVC.shouldSkipDebounceOnce = YES;
    [self.appSceneVC updateFrameWithSettingsBlock:nil];
    [self.view setNeedsLayout];
}
- (void)scaleTo:(CGFloat)scale {
    if (self.appSceneVC.usesHostingControllerAPI) self.appSceneVC.contentView.transform = CGAffineTransformMakeScale(scale, scale);
    else self.appSceneVC.contentView.layer.sublayerTransform = CATransform3DMakeScale(scale, scale, 1);
}
/// Back to its own size.
- (void)endCornerAnimated:(BOOL)animated {
    if (!self.inCorner) return;
    self.inCorner = NO;
    [self.cornerCover removeFromSuperview]; self.cornerCover = nil;
    self.appSceneVC.shouldIgnoreSceneUpdates = NO;
    void (^back)(void) = ^{
        self.view.transform = CGAffineTransformIdentity;
        self.view.frame = self.isMaximized ? self.view.superview.bounds : [self windowFrame];
        [self dressWindow];
        [self.view layoutIfNeeded];
    };
    if (animated) [UIView animateWithDuration:0.42 delay:0 usingSpringWithDamping:0.9 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:back completion:nil];
    else back();
}
- (void)leaveCorner {
    if (!self.inCorner) return;
    [self endCornerAnimated:YES];
    [self bringToFront];
    [self refreshHandle];
    [MultitaskDockManager.shared windowsChanged];
    // Omni may have turned the screen meanwhile.
    for (NSNumber *wait in @[@0.1, @0.7]) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (!self.inCorner && !self.view.hidden) { [self hostResized]; [self.appSceneVC updateFrameWithSettingsBlock:nil]; }
    });
}
/// Its bar, border and corners, for the size it has.
- (void)dressWindow {
    BOOL big = self.isMaximized;
    self.view.layer.cornerRadius = big ? 0 : 14;
    self.view.layer.borderWidth = big ? 0 : 1;
    self.resizeHandle.alpha = self.otherHandle.alpha = big ? 0 : 1;
}
- (CGRect)windowFrame {
    [self keepPlaceAcrossTurn];
    CGRect room = [self strataRoom];
    CGRect frame = CGRectMake(self.originalFrame.origin.x * room.size.width, self.originalFrame.origin.y * room.size.height, self.originalFrame.size.width, self.originalFrame.size.height);
    frame.size.width = MIN(frame.size.width, room.size.width);
    frame.size.height = MIN(frame.size.height, room.size.height);
    return [self keptOnScreen:frame];
}
/// A window that was put away while the iPhone turned is in its spot before it shows again.
- (void)placeAfterTurn {
    if (!self.isMaximized && [self keepPlaceAcrossTurn]) self.view.frame = [self windowFrame];
}
/// The screen turned or Omni's window changed.
- (void)hostResized {
    if (self.immersivePresented || self.view.hidden) return;
    if (self.inCorner) { [self placeCorner]; return; }
    // On its way in or out: its size is set when that ends.
    if (!CGAffineTransformIsIdentity(self.view.transform)) return;
    BOOL turned = !self.isMaximized && [self keepPlaceAcrossTurn];
    CGRect frame = self.isMaximized ? self.view.superview.bounds : turned ? [self windowFrame] : [self keptOnScreen:self.view.frame];
    if (self.isMaximized) self.view.layer.cornerRadius = 0;
    if (!CGRectEqualToRect(frame, self.view.frame) && frame.size.width > 1) self.view.frame = frame;
}
/// The small handle stands in for the bar while the game fills the screen.
- (void)refreshHandle {
    BOOL shows = (self.isMaximized || self.immersivePresented) && !self.inCorner && [StrataPlayHandle isOn];
    if (shows && !self.playHandle) {
        self.playHandle = [[StrataPlayHandle alloc] initWithOwner:self];
        [self.view addSubview:self.playHandle];
    }
    self.playHandle.hidden = !shows;
    if (!shows) [self.playHandle closePanel]; else [self.playHandle place];
}
/// A window can't lose its bar behind the edge of the screen, where nothing could move it back.
- (CGRect)keptOnScreen:(CGRect)frame {
    CGRect room = [self strataRoom];
    CGFloat shown = MIN(frame.size.width, 120);
    BOOL bottomBar = [NSUserDefaults.lcSharedDefaults boolForKey:@"LCMultitaskBottomWindowBar"];
    CGFloat least = bottomBar ? CGRectGetMinY(room) + StrataBarHeight - frame.size.height : CGRectGetMinY(room);
    CGFloat most = bottomBar ? CGRectGetMaxY(room) - frame.size.height : CGRectGetMaxY(room) - StrataBarHeight;
    frame.origin.x = MAX(CGRectGetMinX(room) + shown - frame.size.width, MIN(CGRectGetMaxX(room) - shown, frame.origin.x));
    frame.origin.y = MAX(least, MIN(MAX(least, most), frame.origin.y));
    return frame;
}
- (void)bringToFront { [(VirtualWindowsHostView *)MultitaskDockManager.shared.windowHostingView raise:self.view]; }


- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return self.immersivePresented ? self.guestOrientationMask : UIInterfaceOrientationMaskAllButUpsideDown;
}
- (BOOL)prefersStatusBarHidden { return self.immersivePresented; }
- (BOOL)prefersHomeIndicatorAutoHidden { return self.immersivePresented; }
/// iOS would otherwise hold back touches near the edges, where the handle is.
- (UIRectEdge)preferredScreenEdgesDeferringSystemGestures { return self.immersivePresented ? UIRectEdgeAll : UIRectEdgeNone; }
- (void)presentImmersiveFrom:(UIViewController *)presenter {
    if (!self.immersiveRequested || self.immersivePresented || !self.appSceneVC.isAppRunning) return;
    [self.appSceneVC setResting:NO];
    // Switching from another full-screen app: iOS won't present over it, so keep its last frame on screen,
    // step it aside, then grow this app in over that frame (no flash, no failed switch).
    UIViewController *current = presenter.presentedViewController;
    if ([current isKindOfClass:DecoratedAppSceneViewController.class] && current != self) {
        UIWindow *window = presenter.view.window;
        UIView *cover = [current.view snapshotViewAfterScreenUpdates:NO];
        if (cover && window) { cover.frame = window.bounds; [window addSubview:cover]; }
        __weak typeof(self) weakSelf = self;
        [(DecoratedAppSceneViewController *)current dismissImmersiveAnimated:NO completion:^{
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
    self.modalPresentationStyle = UIModalPresentationFullScreen;
    MultitaskDockManager.shared.immersiveGuestActive = YES;
    [NSNotificationCenter.defaultCenter postNotificationName:@"LiveBoardPauseController" object:nil];
    [self updateVerticalConstraints];
    // iOS-style open: the app grows into place instead of popping on screen.
    BOOL animate = !UIAccessibilityIsReduceMotionEnabled();
    CGRect spot = self.gameUUID ? [StrataOpenSpots spotFor:self.gameUUID] : CGRectNull;
    if (animate) { self.view.transform = CGAffineTransformMakeScale(0.84, 0.84); self.view.alpha = 0; self.view.layer.cornerRadius = 44; self.view.clipsToBounds = YES; }
    [presenter presentViewController:self animated:NO completion:^{
        if (animate) {
            CGRect whole = self.view.superview.bounds;
            if (!CGRectIsNull(spot) && whole.size.width > 1) {
                // Out of its icon.
                CGFloat scale = MAX(0.12, MIN(spot.size.width, spot.size.height) / MIN(whole.size.width, whole.size.height));
                self.view.transform = CGAffineTransformConcat(CGAffineTransformMakeScale(scale, scale), CGAffineTransformMakeTranslation(CGRectGetMidX(spot) - CGRectGetMidX(whole), CGRectGetMidY(spot) - CGRectGetMidY(whole)));
            }
            [UIView animateWithDuration:0.42 delay:0 usingSpringWithDamping:0.88 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{
                self.view.transform = CGAffineTransformIdentity; self.view.alpha = 1; self.view.layer.cornerRadius = 0;
            } completion:^(BOOL f) { self.view.clipsToBounds = NO; }];
        }
        // Leaving the launcher's view cleared this, and the end of the game would go unnoticed.
        self.appSceneVC.delegate = self;
        [self refreshHandle];
        [self setNeedsStatusBarAppearanceUpdate];
        [self setNeedsUpdateOfHomeIndicatorAutoHidden];
        [self setNeedsUpdateOfScreenEdgesDeferringSystemGestures];
        [self setNeedsUpdateOfSupportedInterfaceOrientations];
        [self.view.window.windowScene requestGeometryUpdateWithPreferences:[[UIWindowSceneGeometryPreferencesIOS alloc] initWithInterfaceOrientations:self.guestOrientationMask] errorHandler:^(NSError *error) {}];
        [self.appSceneVC updateFrameWithSettingsBlock:nil];
    }];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (!self.inCorner) [self.playHandle place];
    if (self.immersivePresented) {
        self.resizeHandle.hidden = self.otherHandle.hidden = YES;
        [self.appSceneVC updateFrameWithSettingsBlock:^(UIMutableApplicationSceneSettings *settings) {
            settings.peripheryInsets = self.view.safeAreaInsets;
            settings.safeAreaInsetsPortrait = LCUIEdgeInsetsRotateToOrientation(self.view.safeAreaInsets, self.view.window.windowScene.interfaceOrientation);
        }];
    }
}

- (void)setupDecoratedView {
    CGFloat navBarHeight = StrataBarHeight;
    // As large as the screen allows, and a little lower and to the side of the windows already open.
    CGRect room = [self strataRoom];
    CGFloat step = 26 * ([self strataOtherWindows].count % 4);
    CGSize size;
    if (room.size.width > room.size.height) {
        size.height = MIN(room.size.height - 12, 320 + navBarHeight);
        size.width = MIN(room.size.width - 40, (size.height - navBarHeight) * 1.6);
    } else {
        size.width = MIN(room.size.width - 32, 380);
        size.height = MIN(room.size.height - 40, size.width * 1.4 + navBarHeight);
    }
    size = CGSizeMake(MAX(240, floor(size.width)), MAX(200, floor(size.height)));
    CGRect frame = CGRectMake(floor(CGRectGetMidX(room) - size.width / 2) + step, floor(CGRectGetMidY(room) - size.height / 2) + step, size.width, size.height);
    frame = [self keptOnScreen:frame];
    
    NSString *saved = [self savedPlace][[self placeSide]];
    CGRect last = [saved isKindOfClass:NSString.class] ? CGRectFromString(saved) : CGRectZero;
    BOOL known = last.size.width >= 220 && last.size.height >= 180;
    // The place is kept as part of the room, the size in points.
    self.originalFrame = known ? last : CGRectMake(frame.origin.x / MAX(1, room.size.width), frame.origin.y / MAX(1, room.size.height), frame.size.width, frame.size.height);
    self.view.frame = _isMaximized ? MultitaskDockManager.shared.windowHostingView.bounds : [self windowFrame];
    
    // Navigation bar
    StrataWindowBar *navigationBar = [[StrataWindowBar alloc] initWithFrame:CGRectMake(0, 0, self.view.frame.size.width, navBarHeight)];
    navigationBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    
    self.view.axis = UILayoutConstraintAxisVertical;
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.view.layer.cornerRadius = _isMaximized ? 0 : 14;
    self.view.layer.cornerCurve = kCACornerCurveContinuous;
    self.view.layer.masksToBounds = YES;

    self.navigationBar = navigationBar;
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
    moveGesture.delegate = self;
    [self.navigationBar addGestureRecognizer:moveGesture];
    UITapGestureRecognizer *frontGesture = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(bringToFront)];
    frontGesture.cancelsTouchesInView = NO;
    frontGesture.delaysTouchesEnded = NO;
    [self.navigationBar addGestureRecognizer:frontGesture];
    UITapGestureRecognizer *fullGesture = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(maximizeWindow)];
    fullGesture.numberOfTapsRequired = 2;
    fullGesture.delaysTouchesEnded = NO;
    fullGesture.delegate = self;
    [self.navigationBar addGestureRecognizer:fullGesture];

    // Resize handle (idea stolen from Notes debugging window)
    UIPanGestureRecognizer *resizeGesture = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(resizeWindow:)];
    resizeGesture.minimumNumberOfTouches = 1;
    resizeGesture.maximumNumberOfTouches = 1;
    // Small, because the game gets no touches there.
    CGFloat corner = 36;
    self.resizeHandle = [[ResizeHandleView alloc] initWithFrame:CGRectMake(self.view.frame.size.width - corner, self.view.frame.size.height - corner, corner, corner)];
    [self.resizeHandle addGestureRecognizer:resizeGesture];
    [self.view addSubview:self.resizeHandle];
    if (![NSUserDefaults.lcSharedDefaults boolForKey:@"LCMultitaskBottomWindowBar"]) {
        self.otherHandle = [[ResizeHandleView alloc] initWithFrame:CGRectMake(0, self.view.frame.size.height - corner, corner, corner)];
        self.otherHandle.autoresizingMask = UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleTopMargin;
        self.otherHandle.transform = CGAffineTransformMakeScale(-1, 1);
        UIPanGestureRecognizer *otherGesture = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(resizeWindow:)];
        otherGesture.maximumNumberOfTouches = 1;
        [self.otherHandle addGestureRecognizer:otherGesture];
        [self.view addSubview:self.otherHandle];
    }
    self.resizeHandle.alpha = self.otherHandle.alpha = _isMaximized ? 0.0 : 1.0;
    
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
    self.watchesBar = YES;
    [self updateOriginalFrame];
    [self refreshHandle];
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
    // Asked once is enough.
    if (self.isClosing) return;
    _isAppTerminationRequested = true;
    self.isClosing = YES;
    if([_appSceneVC isAppRunning]) {
        // Some games take a few seconds to end when asked. Their window leaves at once all the same.
        if (self.immersivePresented) {
            [self dismissImmersiveAnimated:NO completion:^{
                [self.appSceneVC terminate];
                [NSNotificationCenter.defaultCenter postNotificationName:@"LiveBoardResumeController" object:nil];
            }];
            return;
        }
        [self.playHandle closePanel];
        [UIView animateWithDuration:0.2 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
            self.view.alpha = 0;
            self.view.transform = CGAffineTransformScale(self.view.transform, 0.9, 0.9);
        } completion:^(BOOL finished) {
            self.view.hidden = YES;
            [MultitaskDockManager.shared windowsChanged];
        }];
        [_appSceneVC terminate];
    } else {
        [self appSceneVCAppDidExit:self.appSceneVC];
    }
}

- (void)dismissImmersiveAnimated:(BOOL)animated completion:(void (^)(void))completion {
    if (!self.immersivePresented) { if (completion) completion(); return; }
    UIViewController *root = self.presentingViewController;
    void (^finish)(void) = ^{
        [self dismissViewControllerAnimated:NO completion:^{
            [self settleAfterImmersive:root];
            if (completion) completion();
        }];
    };
    UIWindow *window = self.view.window;
    // The screen is about to turn: a picture flying to its icon would arrive in the wrong place.
    BOOL turns = MultitaskDockManager.turnsOnReturn;
    UIView *cover = animated && !UIAccessibilityIsReduceMotionEnabled() && window ? [self.view snapshotViewAfterScreenUpdates:NO] : nil;
    if (!cover) { finish(); return; }
    // A picture of the game leaves over the launcher, which is there from the start.
    cover.frame = window.bounds;
    cover.clipsToBounds = YES;
    cover.layer.cornerCurve = kCACornerCurveContinuous;
    cover.userInteractionEnabled = NO;
    [window addSubview:cover];
    [self dismissViewControllerAnimated:NO completion:^{
        [self settleAfterImmersive:root];
        if (turns) {
            [UIView animateWithDuration:0.2 animations:^{ cover.alpha = 0; } completion:^(BOOL done) { [cover removeFromSuperview]; }];
            if (completion) completion();
            return;
        }
        CGRect spot = self.gameUUID ? [StrataOpenSpots spotFor:self.gameUUID] : CGRectNull;
        CGSize size = cover.bounds.size;
        CGFloat scale = 0.82;
        CGPoint center = CGPointMake(CGRectGetMidX(window.bounds), CGRectGetMidY(window.bounds));
        if (!CGRectIsNull(spot)) { scale = MIN(spot.size.width, spot.size.height) / MAX(1, MIN(size.width, size.height)); center = CGPointMake(CGRectGetMidX(spot), CGRectGetMidY(spot)); }
        [UIView animateWithDuration:0.4 delay:0 usingSpringWithDamping:0.94 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{
            cover.transform = CGAffineTransformMakeScale(scale, scale); cover.center = center;
            cover.layer.cornerRadius = MIN(size.width, size.height) * 0.23;
        } completion:nil];
        [UIView animateWithDuration:0.18 delay:CGRectIsNull(spot) ? 0 : 0.18 options:UIViewAnimationOptionAllowUserInteraction animations:^{ cover.alpha = 0; } completion:^(BOOL done) {
            [cover removeFromSuperview];
            if (completion) completion();
        }];
    }];
}
/// The game's view goes back among the windows, out of sight.
- (void)settleAfterImmersive:(UIViewController *)root {
    self.immersivePresented = NO;
    MultitaskDockManager.shared.immersiveGuestActive = NO;
    self.view.transform = CGAffineTransformIdentity; self.view.alpha = 1; self.view.layer.cornerRadius = 0;
    [MultitaskDockManager.shared.windowHostingView addSubview:self.view];
    [root addChildViewController:self];
    [self didMoveToParentViewController:root];
    self.view.hidden = YES;
    self.appSceneVC.delegate = self;
    [self.playHandle closePanel];
    [self pauseIfHidden];
}
- (void)minimizeWindow {
    if (self.immersivePresented) {
        [self dismissImmersiveAnimated:YES completion:^{
            // Another game may have opened meanwhile.
            if (!MultitaskDockManager.shared.immersiveGuestActive && !MultitaskDockManager.shared.windowInFront) [NSNotificationCenter.defaultCenter postNotificationName:@"LiveBoardResumeController" object:nil];
        }];
        return;
    }
    if (self.view.hidden) return;
    [self.playHandle closePanel];
    if (self.isMaximized && !self.inCorner) {
        // What this game covered would only be in the way: the person goes back to Omni.
        NSArray<UIView *> *all = self.view.superview.subviews;
        for (DecoratedAppSceneViewController *other in [self strataOtherWindows]) {
            if (other.inCorner || [all indexOfObject:other.view] > [all indexOfObject:self.view]) continue;
            other.isLeaving = NO;
            [other.view.layer removeAllAnimations];
            other.view.transform = CGAffineTransformIdentity;
            other.view.hidden = YES;
        }
    }
    [self.morphCover removeFromSuperview];
    self.isLeaving = YES;
    if (self.isMaximized && !self.inCorner && MultitaskDockManager.turnsOnReturn) {
        // The screen is about to turn: fade at once, so the turn needn't wait for the way to the icon.
        [UIView animateWithDuration:0.14 delay:0 options:UIViewAnimationOptionCurveEaseIn | UIViewAnimationOptionAllowUserInteraction animations:^{ self.view.alpha = 0; } completion:^(BOOL finished) { [self putAway]; }];
        return;
    }
    CGAffineTransform away = [self awayTransform];
    [UIView animateWithDuration:0.36 delay:0 usingSpringWithDamping:0.96 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{
        self.view.transform = away;
        [self roundLikeIcon];
    } completion:^(BOOL finished) { [self putAway]; }];
    [UIView animateWithDuration:0.16 delay:0.14 options:UIViewAnimationOptionCurveEaseIn | UIViewAnimationOptionAllowUserInteraction animations:^{ self.view.alpha = 0; } completion:nil];
}

- (void)putAway {
    // Brought back while it was leaving.
    if (!self.isLeaving) return;
    self.isLeaving = NO;
    self.view.hidden = YES;
    self.view.transform = CGAffineTransformIdentity;
    [self dressWindow];
    [self endCornerAnimated:NO];
    [self.view.superview sendSubviewToBack:self.view];
    [self pauseIfHidden];
    [MultitaskDockManager.shared windowsChanged];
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
    } completion:^(BOOL finished) { [MultitaskDockManager.shared windowsChanged]; }];
}

- (void)maximizeWindow {
    [self updateOriginalFrame];
    [self morph:^{ self.isMaximized = !self.isMaximized; }];
}

/// Lets go of everything the window holds, so a later launch starts from nothing.
- (void)leaveForGood {
    [self.playHandle closePanel];
    if (self.watchesBar) { self.watchesBar = NO; [NSUserDefaults.lcSharedDefaults removeObserver:self forKeyPath:@"LCMultitaskBottomWindowBar"]; }
    [MultitaskDockManager.shared removeRunningApp:self.dataUUID view:self.view];
    [self.view removeFromSuperview];
    [self willMoveToParentViewController:nil];
    [self removeFromParentViewController];
}
- (void)appSceneVCAppDidExit:(AppSceneViewController*)vc {
    BOOL isManual = _isAppTerminationRequested, seen = self.immersivePresented || !self.view.hidden;
    if (self.isClosing && !isManual) return;
    // A game that ends while starting reports it as an error instead.
    BOOL starting = self.isStarting;
    self.isStarting = NO;
    self.isClosing = YES;
    if (self.immersivePresented) {
        self.immersivePresented = NO;
        [self dismissViewControllerAnimated:NO completion:^{
            MultitaskDockManager.shared.immersiveGuestActive = NO;
            [self leaveForGood];
            [NSNotificationCenter.defaultCenter postNotificationName:@"LiveBoardResumeController" object:nil];
        }];
    } else {
        [UIView animateWithDuration:0.2 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
            self.view.alpha = 0;
            self.view.transform = CGAffineTransformScale(self.view.transform, 0.9, 0.9);
        } completion:^(BOOL b) { [self leaveForGood]; }];
    }
    if (!isManual && !starting) [MultitaskRelaunchManager gameEndedWithBundleId:vc.bundleId dataUUID:self.dataUUID name:self.title ?: @"The game" seen:seen];
}

- (void)appSceneVC:(AppSceneViewController*)vc didInitializeWithError:(NSError *)error {
    dispatch_async(dispatch_get_main_queue(), ^{
        if(error) {
            BOOL told = self.pidAvailableHandler != nil;
            if (self.pidAvailableHandler) {
                void (^handler)(NSNumber *, NSError *) = self.pidAvailableHandler;
                self.pidAvailableHandler = nil;
                handler(nil, error);
            }
            [vc appTerminationCleanUp];
            // Nothing may stay behind, or the next launch would find an empty window.
            if (!self.isClosing) { self.isClosing = YES; self.isStarting = NO; [self leaveForGood]; }
            // Whoever asked for the game shows the error.
            if (told || !vc) return;
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"lc.common.error".loc message:error.localizedDescription preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:@"lc.common.ok".loc style:UIAlertActionStyleCancel handler:nil]];
            [alert addAction:[UIAlertAction actionWithTitle:@"lc.common.copy".loc style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
                UIPasteboard.generalPasteboard.string = error.localizedDescription;
            }]];
            [MultitaskDockManager.shared show:alert];
        } else {
            self.pid = vc.pid;
            self.isStarting = NO;
            [self updateOriginalFrame];
            if (self.pidAvailableHandler) {
                void (^handler)(NSNumber *, NSError *) = self.pidAvailableHandler;
                self.pidAvailableHandler = nil;
                handler(@(self.pid), nil);
            }
        }
    });
}

- (void)appSceneVCWillActivateScene:(AppSceneViewController *)vc {
    // Set up initial settings such as frame, safe area, etc
    [self appSceneVC:vc didUpdateFromSettings:vc.presenter.scene.settings.mutableCopy transitionContext:nil lifecycleActionType:0];
}

- (void)appSceneVC:(AppSceneViewController*)vc didUpdateFromSettings:(UIMutableApplicationSceneSettings *)baseSettings transitionContext:(id)newContext lifecycleActionType:(uint32_t)actionType {
    [self.appSceneVC updateSettingsWithBlock:^(UIMutableApplicationSceneSettings *settings) {
        settings.userInterfaceStyle = baseSettings.userInterfaceStyle;
        settings.interfaceOrientation = baseSettings.interfaceOrientation;
        settings.deviceOrientation = baseSettings.deviceOrientation;
        settings.foreground = !self.appSceneVC.strataResting;
        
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
        ((StrataWindowBar *)self.navigationBar).onLeft = bottomWindowBar;
        if(bottomWindowBar) {
            [self.view addArrangedSubview:self.navigationBar];
        } else {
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

/// A finger on close, full screen or put away means that button, not a drag or a double tap on the bar.
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldReceiveTouch:(UITouch *)touch {
    for (UIView *view = touch.view; view && view != self.navigationBar; view = view.superview) {
        if ([view isKindOfClass:UIControl.class] && [NSStringFromClass(view.class) containsString:@"Button"]) return NO;
    }
    return YES;
}
- (void)moveWindow:(UIPanGestureRecognizer*)sender {
    if (sender.state == UIGestureRecognizerStateBegan) {
        [self bringToFront]; [self updateOriginalFrame]; self.placeBeforeMove = self.originalFrame; self.snapZone = -1;
        CGPoint at = [sender locationInView:self.view.superview], moved = [sender translationInView:self.view.superview];
        self.moveStart = CGPointMake(at.x - moved.x, at.y - moved.y);
    }
    if(_isMaximized) return;
    
    CGPoint point = [sender translationInView:self.view.superview];
    [sender setTranslation:CGPointZero inView:self.view.superview];

    self.view.center = CGPointMake(self.view.center.x + point.x, self.view.center.y + point.y);
    if (sender.state == UIGestureRecognizerStateEnded || sender.state == UIGestureRecognizerStateCancelled) {
        NSInteger zone = sender.state == UIGestureRecognizerStateEnded ? self.snapZone : -1;
        [self hintAt:-1];
        if (zone == 0 || zone == 1) { [self placeInHalf:(int)zone]; return; }
        // Back in a window it stands where it was before.
        if (zone == 2) { self.originalFrame = self.placeBeforeMove; [self morph:^{ self.isMaximized = YES; }]; return; }
        // It glides on a little in the direction it was thrown.
        CGPoint speed = [sender velocityInView:self.view.superview];
        CGRect kept = [self keptOnScreen:CGRectOffset(self.view.frame, fabs(speed.x) > 250 ? speed.x * 0.09 : 0, fabs(speed.y) > 250 ? speed.y * 0.09 : 0)];
        if (!CGRectEqualToRect(kept, self.view.frame)) {
            [UIView animateWithDuration:0.3 delay:0 usingSpringWithDamping:0.85 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ self.view.frame = kept; } completion:^(BOOL done) { [self updateOriginalFrame]; [self savePlace]; }];
        } else { [self updateOriginalFrame]; [self savePlace]; }
    } else [self hintAt:[StrataWindowPlace zoneFor:[sender locationInView:self.view.superview] from:self.moveStart in:[self strataRoom]]];
    [self updateOriginalFrame];
}
/// Shows where the window would go if it were let go here.
- (void)hintAt:(NSInteger)zone {
    if (zone == self.snapZone && (zone >= 0) == (self.snapHint != nil)) return;
    self.snapZone = zone;
    UIView *hint = self.snapHint, *host = self.view.superview;
    if (zone < 0) {
        self.snapHint = nil;
        [UIView animateWithDuration:0.18 animations:^{ hint.alpha = 0; } completion:^(BOOL done) { [hint removeFromSuperview]; }];
        return;
    }
    CGRect frame = CGRectInset(zone == 2 ? [self strataRoom] : [self half:(int)zone], 4, 4);
    if (!hint) {
        hint = [[UIView alloc] initWithFrame:CGRectInset(frame, 24, 24)];
        hint.backgroundColor = [UIColor colorWithWhite:1 alpha:0.16];
        hint.layer.cornerRadius = 18; hint.layer.cornerCurve = kCACornerCurveContinuous;
        hint.layer.borderWidth = 1.5; hint.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.5].CGColor;
        hint.userInteractionEnabled = NO;
        hint.alpha = 0;
        [host insertSubview:hint belowSubview:self.view];
        self.snapHint = hint;
    }
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    [UIView animateWithDuration:0.28 delay:0 usingSpringWithDamping:0.85 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{ hint.frame = frame; hint.alpha = 1; } completion:nil];
}

/// The game's picture is stretched while a finger pulls, and the game takes its new size once, at the end. Telling it at every
/// step made it build its pictures anew again and again, which is where the stutter came from.
- (void)resizeWindow:(UIPanGestureRecognizer*)sender {
    BOOL began = sender.state == UIGestureRecognizerStateBegan, ended = sender.state == UIGestureRecognizerStateEnded || sender.state == UIGestureRecognizerStateCancelled;
    if (began) [self bringToFront];
    if (_isMaximized || self.inCorner || self.onDisplay) {
        // Something else changed its size meanwhile.
        if (ended && self.sizeBeforePull.width > 0) [self endPull];
        return;
    }
    if (began) {
        self.sizeBeforePull = self.appSceneVC.view.bounds.size;
        self.appSceneVC.shouldIgnoreSceneUpdates = YES;
    }
    CGPoint point = [sender translationInView:self.view.superview];
    [sender setTranslation:CGPointZero inView:self.view.superview];

    // Never smaller than its bar and buttons need, nor larger than the screen.
    CGRect frame = self.view.frame, room = [self strataRoom];
    BOOL left = sender.view == self.otherHandle;
    CGFloat right = CGRectGetMaxX(frame);
    frame.size.width = MIN(room.size.width, MAX(220, frame.size.width + (left ? -point.x : point.x)));
    if (left) frame.origin.x = right - frame.size.width;
    frame.size.height = MIN(room.size.height, MAX(180, frame.size.height + point.y));
    self.view.frame = frame;
    [self.view layoutIfNeeded];
    [self updateOriginalFrame];
    if (ended) { [self endPull]; [self savePlace]; }
    else [self stretchGame];
}
- (void)scaleGameX:(CGFloat)x y:(CGFloat)y {
    if (self.appSceneVC.usesHostingControllerAPI) self.appSceneVC.contentView.transform = CGAffineTransformMakeScale(_scaleRatio * x, _scaleRatio * y);
    else {
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        self.appSceneVC.contentView.layer.sublayerTransform = CATransform3DMakeScale(_scaleRatio * x, _scaleRatio * y, 1.0);
        [CATransaction commit];
    }
}
- (void)stretchGame {
    CGSize now = self.appSceneVC.view.bounds.size, old = self.sizeBeforePull;
    if (old.width < 1 || old.height < 1) return;
    [self scaleGameX:now.width / old.width y:now.height / old.height];
}
- (void)endPull {
    if (self.onDisplay) { self.sizeBeforePull = CGSizeZero; return; }
    // The last picture stays until the game has drawn itself in its new size.
    UIView *place = self.appSceneVC.view, *cover = [place snapshotViewAfterScreenUpdates:NO];
    self.sizeBeforePull = CGSizeZero;
    self.appSceneVC.shouldIgnoreSceneUpdates = self.inCorner;
    [self scaleGameX:1 y:1];
    self.appSceneVC.shouldSkipDebounceOnce = YES;
    [self.appSceneVC updateFrameWithSettingsBlock:nil];
    if (!cover) return;
    cover.frame = place.frame; cover.userInteractionEnabled = NO;
    [self.view insertSubview:cover aboveSubview:place];
    [UIView animateWithDuration:0.22 delay:0.16 options:UIViewAnimationOptionAllowUserInteraction animations:^{ cover.alpha = 0; } completion:^(BOOL done) { [cover removeFromSuperview]; }];
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesBegan:touches withEvent:event];
    [self bringToFront];
}

- (void)updateVerticalConstraints {
    [self.view layoutIfNeeded];
    [UIView animateWithDuration:0.3 animations:^{
        BOOL bottomWindowBar = [NSUserDefaults.lcSharedDefaults boolForKey:@"LCMultitaskBottomWindowBar"];
        BOOL hideWindowBar = self.immersiveRequested || self.isMaximized; // full size means the whole screen; the handle has the controls
        CGFloat navBarHeight = hideWindowBar ? 0 : StrataBarHeight;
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
    UIEdgeInsets safeAreaInsets = (self.view.window ?: MultitaskDockManager.shared.windowHostingView.window).safeAreaInsets;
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
    UIEdgeInsets insets = [self updateMaximizedSafeAreaWithSettings:settings];
    if (self.inCorner || !CGAffineTransformIsIdentity(self.view.transform)) return;
    self.view.frame = UIEdgeInsetsInsetRect(MultitaskDockManager.shared.windowHostingView.bounds, insets);
}

- (void)updateWindowedFrameWithSettings:(UIMutableApplicationSceneSettings *)settings {
    CGRect maxFrame = [self strataRoom];
    settings.peripheryInsets = UIEdgeInsetsZero;
    settings.safeAreaInsetsPortrait = UIEdgeInsetsZero;
    if (self.inCorner) return;
    
    // Across a turn of the iPhone it goes to its own spot; otherwise it stays where it is, kept within reach.
    BOOL turned = [self keepPlaceAcrossTurn];
    CGRect newFrame = CGRectMake(self.originalFrame.origin.x * maxFrame.size.width, self.originalFrame.origin.y * maxFrame.size.height, self.originalFrame.size.width, self.originalFrame.size.height);
    CGPoint center = self.view.center;
    CGRect frame = CGRectZero;
    frame.size.width = MIN(newFrame.size.width, maxFrame.size.width);
    frame.size.height = MIN(newFrame.size.height, maxFrame.size.height);
    CGFloat oobOffset = MAX(30, frame.size.width - 30);
    frame.origin.x = MAX(maxFrame.origin.x - oobOffset, MIN(CGRectGetMaxX(maxFrame) - frame.size.width + oobOffset, center.x - frame.size.width / 2));
    frame.origin.y = MAX(maxFrame.origin.y, MIN(center.y - frame.size.height / 2, CGRectGetMaxY(maxFrame) - frame.size.height));
    if (turned) frame = [self windowFrame];
    if (!CGAffineTransformIsIdentity(self.view.transform) || CGRectEqualToRect(CGRectIntegral(frame), CGRectIntegral(self.view.frame))) return;
    [UIView animateWithDuration:0.3 animations:^{
        self.view.frame = frame;
    }];
}

- (void)updateOriginalFrame {
    if(_isMaximized || self.inCorner || !CGAffineTransformIsIdentity(self.view.transform)) return;
    CGRect maxFrame = [self strataRoom];
    if (maxFrame.size.width < 1 || maxFrame.size.height < 1) return;
    // save origin as normalized coordinates
    self.originalFrame = CGRectMake(self.view.frame.origin.x / maxFrame.size.width, self.view.frame.origin.y / maxFrame.size.height, self.view.frame.size.width, self.view.frame.size.height);
}

@end
