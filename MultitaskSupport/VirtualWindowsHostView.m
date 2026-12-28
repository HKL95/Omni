//
//  VirtualWindowsHostView.m
//  LiveContainer
//
//  Created by Duy Tran on 22/2/26.
//
#import "DecoratedAppSceneViewController.h"
#import "VirtualWindowsHostView.h"
#import "LiveContainerSwiftUI-Swift.h"

@interface VirtualWindowsHostView()
@property(nonatomic) CGSize lastSize;
@end

@implementation VirtualWindowsHostView
- (instancetype)init {
    // Not taken from a scene: the external display's scene has no window. Autoresizing follows the host.
    CGRect frame = UIScreen.mainScreen.bounds;
    self = [super initWithFrame:frame];
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.shouldForwardTapAction = YES;
    return self;
}
/// SwiftUI may replace the view this one sits in. Open windows would then be gone from the screen.
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if(self.window || !self.subviews.count) return;
    dispatch_async(dispatch_get_main_queue(), ^{ if(!self.window) [MultitaskDockManager.shared attachWindows]; });
}
- (void)layoutSubviews {
    [super layoutSubviews];
    if(CGSizeEqualToSize(self.lastSize, self.bounds.size)) return;
    self.lastSize = self.bounds.size;
    for(UIView *view in self.subviews) {
        DecoratedAppSceneViewController *window = (id)view._viewDelegate;
        if([window isKindOfClass:DecoratedAppSceneViewController.class]) [window strataScreenChanged];
    }
}
- (BOOL)handleStatusBarTapAction:(UIAction *)action {
    if(!self.shouldForwardTapAction) return NO;
    // grab the frontmost app window, if it's visible pass this event to it
    UIView *frontmostView = self.subviews.lastObject;
    DecoratedAppSceneViewController *decoratedVC = (id)frontmostView._viewDelegate;
    if(![decoratedVC isKindOfClass:DecoratedAppSceneViewController.class]) return NO;
    if(!frontmostView.hidden) {
        [decoratedVC.appSceneVC handleStatusBarTapAction:action];
    }
    return !frontmostView.hidden;
}
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView* hitView = [super hitTest:point withEvent:event];
    if(hitView == self) {
        self.shouldForwardTapAction = NO;
        return nil;
    } else {
        self.shouldForwardTapAction = YES;
        // The window under the finger comes to the front.
        UIView *window = hitView;
        while (window && window.superview != self) window = window.superview;
        if (window && window != self.subviews.lastObject && event.type == UIEventTypeTouches) {
            dispatch_async(dispatch_get_main_queue(), ^{ if (window.superview == self && !window.hidden) [self bringSubviewToFront:window]; });
        }
        return hitView;
    }
}
@end
