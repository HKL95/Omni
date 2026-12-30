//
//  VirtualWindowsHostView.m
//  LiveContainer
//
//  Created by Duy Tran on 22/2/26.
//
#import "DecoratedAppSceneViewController.h"
#import "VirtualWindowsHostView.h"
#import "LiveContainerSwiftUI-Swift.h"

@implementation VirtualWindowsHostView
- (instancetype)init {
    // Not taken from a scene: the external display's scene has no window. Autoresizing follows the host.
    CGRect frame = UIScreen.mainScreen.bounds;
    self = [super initWithFrame:frame];
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.shouldForwardTapAction = YES;
    return self;
}
static BOOL StrataIsCorner(UIView *view) {
    DecoratedAppSceneViewController *window = (id)view._viewDelegate;
    return [window isKindOfClass:DecoratedAppSceneViewController.class] && window.inCorner;
}
- (void)raise:(UIView *)view {
    if (view.superview != self || StrataIsCorner(view)) return;
    UIView *front = nil;
    for (UIView *other in self.subviews.reverseObjectEnumerator) if (other != view && !StrataIsCorner(other)) { front = other; break; }
    NSArray<UIView *> *all = self.subviews;
    if (front && [all indexOfObject:view] < [all indexOfObject:front]) {
        [self insertSubview:view aboveSubview:front];
        // The sound goes with the window in front.
        if (@available(iOS 16.0, *)) [MultitaskDockManager.shared windowsChanged];
    }
}
- (void)layoutSubviews {
    [super layoutSubviews];
    for (UIView *view in self.subviews) {
        DecoratedAppSceneViewController *window = (id)view._viewDelegate;
        if ([window isKindOfClass:DecoratedAppSceneViewController.class]) [window hostResized];
    }
}
- (BOOL)handleStatusBarTapAction:(UIAction *)action {
    if(!self.shouldForwardTapAction) return NO;
    // grab the frontmost app window, if it's visible pass this event to it
    UIView *frontmostView = self.subviews.lastObject;
    if(!frontmostView.hidden) {
        DecoratedAppSceneViewController *decoratedVC = (id)frontmostView._viewDelegate;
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
            dispatch_async(dispatch_get_main_queue(), ^{ if (!window.hidden) [self raise:window]; });
        }
        return hitView;
    }
}
@end
