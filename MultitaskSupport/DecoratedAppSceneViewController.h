#import "FoundationPrivate.h"
#import "AppSceneViewController.h"

API_AVAILABLE(ios(16.0))
@interface DecoratedAppSceneViewController : UIViewController<AppSceneViewControllerDelegate>
@property(nonatomic) AppSceneViewController* appSceneVC;
@property(nonatomic) UIStackView *view;
@property(nonatomic) UINavigationBar *navigationBar;
@property(nonatomic) UINavigationItem *navigationItem;
@property(nonatomic) UIView *resizeHandle;
@property(nonatomic) UIView* contentView;

@property(nonatomic) BOOL isMaximized;
@property(nonatomic) BOOL immersiveRequested;
@property(nonatomic) BOOL immersivePresented;
- (void)presentImmersiveFrom:(UIViewController *)presenter;
@property(nonatomic) CGFloat scaleRatio;
/// window: the player may make it smaller, put it in a corner and use the tools at its edge.
- (instancetype)initWindowName:(NSString*)windowName bundleId:(NSString*)bundleId dataUUID:(NSString*)dataUUID rootVC:(UIViewController*)rootVC fullScreen:(BOOL)fullScreen window:(BOOL)window jitToken:(NSString*)jitToken;
@property(nonatomic, readonly) BOOL strataWindow;
@property(nonatomic, readonly) BOOL strataCorner;
@property(nonatomic, readonly) NSString *strataGame;
/// Running, or only just started. A window whose game is gone must never count as open.
@property(nonatomic, readonly) BOOL strataAlive;
- (void)strataShowFull;
- (void)strataGoFull;
- (void)strataMakeWindow;
- (void)strataGoCorner;
- (void)strataLeaveCorner;
- (void)strataOverApps;
- (void)strataDiscard;
- (void)strataScreenChanged;
- (void)closeWindow;
- (void)minimizeWindow;
- (void)dismissImmersiveAnimated:(BOOL)animated completion:(void (^)(void))completion;
- (void)minimizeWindowPiP;
- (void)unminimizeWindowPiP;
- (void)updateVerticalConstraints;
@property(nonatomic, copy) void (^pidAvailableHandler)(NSNumber *pid, NSError *error);
@end

