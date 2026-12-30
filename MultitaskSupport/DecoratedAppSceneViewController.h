#import "FoundationPrivate.h"
#import "AppSceneViewController.h"

API_AVAILABLE(ios(16.0))
@interface DecoratedAppSceneViewController : UIViewController<AppSceneViewControllerDelegate>
@property(nonatomic) AppSceneViewController* appSceneVC;
@property(nonatomic) UIStackView *view;
/// The thin bar above (or below) a window.
@property(nonatomic) UIView *navigationBar;
@property(nonatomic) UIView *resizeHandle;
@property(nonatomic) UIView* contentView;

@property(nonatomic) BOOL isMaximized;
@property(nonatomic) BOOL immersiveRequested;
@property(nonatomic) BOOL immersivePresented;
- (void)presentImmersiveFrom:(UIViewController *)presenter;
@property(nonatomic) CGFloat scaleRatio;
- (instancetype)initWindowName:(NSString*)windowName bundleId:(NSString*)bundleId dataUUID:(NSString*)dataUUID rootVC:(UIViewController*)rootVC;
- (instancetype)initWindowName:(NSString*)windowName bundleId:(NSString*)bundleId dataUUID:(NSString*)dataUUID rootVC:(UIViewController*)rootVC fullScreen:(BOOL)fullScreen;
- (instancetype)initWindowName:(NSString*)windowName bundleId:(NSString*)bundleId dataUUID:(NSString*)dataUUID rootVC:(UIViewController*)rootVC fullScreen:(BOOL)fullScreen jitToken:(NSString*)jitToken;
/// Set just before a window is made: this game was asked for full screen, not in a window.
@property(class, nonatomic) BOOL nextOpensFull;
/// How the game was last asked to open. Opening it again after the setting changed gives it the other size.
@property(nonatomic, readonly) BOOL opensInWindow;
- (void)openInWindow:(BOOL)window NS_SWIFT_NAME(open(inWindow:));
/// The game's process isn't there yet.
@property(nonatomic) BOOL isStarting;
@property(nonatomic) BOOL isClosing;
/// On its way into its icon.
@property(nonatomic) BOOL isLeaving;
/// Small in a corner while Omni is used; a touch brings it back.
@property(nonatomic) BOOL inCorner;
@property(nonatomic, readonly) UIInterfaceOrientationMask guestOrientationMask;
@property(nonatomic, readonly) NSString *gameUUID;
/// Another open game can take the other half, also one that is put away.
@property(nonatomic, readonly) BOOL canShareScreen;
/// Where the window goes when it is put away and comes from when it returns: its icon in Omni.
- (CGAffineTransform)awayTransform;
- (void)roundLikeIcon;
- (void)dressWindow;
- (void)showHeard:(BOOL)heard others:(BOOL)others;
- (void)shrinkToCorner;
- (void)stepBehind;
/// The game fills a TV or monitor at its shape, and the iPhone goes black. NO if it can't.
- (BOOL)showOnDisplay:(UIView *)stage;
- (void)backFromDisplay;
@property(nonatomic, readonly) BOOL onDisplay;
- (void)leaveCorner;
- (void)maximizeWindow;
- (void)shareScreen;
- (void)togglePiP;
- (void)hostResized;
- (void)placeAfterTurn;
- (void)refreshHandle;
- (void)closeWindow;
- (void)minimizeWindow;
- (void)dismissImmersiveAnimated:(BOOL)animated completion:(void (^)(void))completion;
- (void)minimizeWindowPiP;
- (void)unminimizeWindowPiP;
- (void)updateVerticalConstraints;
@property(nonatomic, copy) void (^pidAvailableHandler)(NSNumber *pid, NSError *error);
@end

