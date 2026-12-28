#import "StrataTouchPad.h"
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <objc/runtime.h>

// The controller is an ordinary snapshot made by GameController (iOS 13 and later), whose values may be set from here.
// The game finds it where it looks for controllers. The framework is loaded only when a game's controller is turned on.
@protocol StrataTouchKey <NSObject>
@property(nonatomic, readonly) BOOL isPressed;
@property(nonatomic, copy) void (^valueChangedHandler)(id, float, BOOL);
@property(nonatomic, copy) void (^pressedChangedHandler)(id, float, BOOL);
- (void)setValue:(float)value;
@end
@protocol StrataTouchDirection <NSObject>
@property(nonatomic, readonly) id<StrataTouchKey> up, down, left, right;
@property(nonatomic, copy) void (^valueChangedHandler)(id, float, float);
- (void)setValueForXAxis:(float)x yAxis:(float)y;
@end
@protocol StrataTouchGamepad <NSObject>
@property(nonatomic, readonly) id<StrataTouchKey> buttonA, buttonB, buttonX, buttonY, leftShoulder, rightShoulder, leftTrigger, rightTrigger;
@property(nonatomic, readonly) id<StrataTouchKey> leftThumbstickButton, rightThumbstickButton, buttonMenu, buttonOptions;
@property(nonatomic, readonly) id<StrataTouchDirection> dpad, leftThumbstick, rightThumbstick;
@property(nonatomic, copy) void (^valueChangedHandler)(id, id);
@end
@protocol StrataTouchController <NSObject>
+ (id)controllerWithExtendedGamepad;
@property(nonatomic, readonly) id<StrataTouchGamepad> extendedGamepad;
@property(nonatomic, copy) void (^controllerPausedHandler)(id);
@end

static id<StrataTouchController> StrataPadController;
static BOOL StrataPadConnected, StrataPadMaking;
/// Whether setting a value already calls the game's handlers. Asked once, of a controller nobody else sees.
static BOOL StrataPadCallsHandlers;
static IMP StrataRealControllers, StrataRealCurrent;

static NSArray *StrataPhysicalControllers(void) {
    Class pads = NSClassFromString(@"GCController");
    return StrataRealControllers ? ((NSArray *(*)(id, SEL))StrataRealControllers)(pads, @selector(controllers)) : @[];
}
static id<StrataTouchController> StrataMakePad(void) {
    @synchronized (NSNotificationCenter.defaultCenter) {
        if (!StrataPadController && !StrataPadMaking) {
            StrataPadMaking = YES;
            StrataPadController = [(Class<StrataTouchController>)NSClassFromString(@"GCController") controllerWithExtendedGamepad];
            StrataPadMaking = NO;
        }
        return StrataPadController;
    }
}
static NSArray *StrataControllers(id self, SEL _cmd) {
    NSArray *real = ((NSArray *(*)(id, SEL))StrataRealControllers)(self, _cmd);
    if (real.count || !StrataPadConnected || StrataPadMaking) return real;
    id pad = StrataMakePad();
    return pad ? @[pad] : real;
}
static id StrataCurrentController(id self, SEL _cmd) {
    id real = ((id (*)(id, SEL))StrataRealCurrent)(self, _cmd);
    if (real || !StrataPadConnected || StrataPadMaking) return real;
    return StrataMakePad();
}

typedef NS_ENUM(NSInteger, StrataPartKind) { StrataPartButton, StrataPartStick, StrataPartDpad };

/// One drawn part. Touches are handled by the pad, so a thumb can slide from button to button.
@interface StrataPadPart : UIView
@property(nonatomic) NSString *name;
@property(nonatomic) StrataPartKind kind;
@property(nonatomic) UIView *knob;
@property(nonatomic) BOOL lit, chosen;
@end
@implementation StrataPadPart
- (instancetype)initWithName:(NSString *)name {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    self.name = name;
    self.kind = [name hasSuffix:@"Stick"] ? StrataPartStick : [name isEqualToString:@"dpad"] ? StrataPartDpad : StrataPartButton;
    self.userInteractionEnabled = NO;
    self.layer.borderWidth = 1.5;
    self.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.75].CGColor;
    UIView *content;
    if (self.kind == StrataPartStick) {
        content = [UIView new];
        content.backgroundColor = [UIColor colorWithWhite:1 alpha:0.7];
    } else {
        NSDictionary *symbols = @{@"dpad": @"dpad", @"menu": @"line.3.horizontal", @"options": @"ellipsis"};
        UIImage *symbol = symbols[name] ? [UIImage systemImageNamed:symbols[name]] ?: [UIImage systemImageNamed:@"circle.grid.cross"] : nil;
        if (symbol) {
            UIImageView *image = [[UIImageView alloc] initWithImage:symbol];
            image.contentMode = UIViewContentModeScaleAspectFit; image.tintColor = UIColor.whiteColor;
            content = image;
        } else {
            UILabel *label = [UILabel new];
            label.text = name.uppercaseString; label.textColor = UIColor.whiteColor; label.textAlignment = NSTextAlignmentCenter;
            label.font = [UIFont systemFontOfSize:name.length == 1 ? 22 : 15 weight:UIFontWeightBold];
            label.adjustsFontSizeToFitWidth = YES;
            content = label;
        }
    }
    self.knob = content;
    [self addSubview:content];
    [self paint];
    return self;
}
- (void)paint {
    self.backgroundColor = self.lit ? [UIColor colorWithWhite:1 alpha:0.45] : [UIColor colorWithWhite:0 alpha:0.45];
    self.layer.borderColor = (self.chosen ? UIColor.systemYellowColor : [UIColor colorWithWhite:1 alpha:0.75]).CGColor;
    self.layer.borderWidth = self.chosen ? 3 : 1.5;
}
- (void)setLit:(BOOL)lit { if (_lit != lit) { _lit = lit; [self paint]; } }
- (void)setChosen:(BOOL)chosen { if (_chosen != chosen) { _chosen = chosen; [self paint]; } }
- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    self.layer.cornerRadius = MIN(size.width, size.height) / 2;
    if (self.kind == StrataPartStick) { self.knob.layer.cornerRadius = size.width * 0.22; [self push:CGPointZero]; }
    else self.knob.frame = CGRectInset(self.bounds, self.kind == StrataPartDpad ? 14 : 8, self.kind == StrataPartDpad ? 14 : 8);
}
/// Moves the stick's top; -1 to 1 both ways, up is negative.
- (void)push:(CGPoint)way {
    if (self.kind != StrataPartStick) return;
    CGFloat side = self.bounds.size.width, reach = side * 0.28;
    self.knob.bounds = CGRectMake(0, 0, side * 0.44, side * 0.44);
    self.knob.center = CGPointMake(side / 2 + way.x * reach, side / 2 + way.y * reach);
}
@end

@interface StrataTouchPadView : UIView
@property(nonatomic) NSURL *file;
@property(nonatomic) NSMutableDictionary *settings;
@property(nonatomic) NSDictionary<NSString *, StrataPadPart *> *parts;
@property(nonatomic) NSMapTable<UITouch *, NSString *> *holding;
@property(nonatomic) NSMutableDictionary<NSString *, NSNumber *> *sent;
@property(nonatomic) UIButton *handle;
@property(nonatomic) UIStackView *tools;
@property(nonatomic) UIVisualEffectView *bar;
@property(nonatomic) UIImpactFeedbackGenerator *tap;
@property(nonatomic) NSString *picked;
@property(nonatomic) CGPoint grip;
@property(nonatomic) BOOL editing, away;
@end

@implementation StrataTouchPadView
- (instancetype)initWithFile:(NSURL *)file settings:(NSDictionary *)settings {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    self.file = file;
    self.settings = CFBridgingRelease(CFPropertyListCreateDeepCopy(NULL, (__bridge CFDictionaryRef)settings, kCFPropertyListMutableContainers));
    self.multipleTouchEnabled = YES;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.holding = [NSMapTable weakToStrongObjectsMapTable];
    self.sent = [NSMutableDictionary dictionary];
    self.tap = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    NSMutableDictionary *parts = [NSMutableDictionary dictionary];
    for (NSString *name in @[@"leftStick", @"rightStick", @"dpad", @"a", @"b", @"x", @"y", @"l1", @"r1", @"l2", @"r2", @"l3", @"r3", @"menu", @"options"]) {
        parts[name] = [[StrataPadPart alloc] initWithName:name];
        [self addSubview:parts[name]];
    }
    self.parts = parts;
    self.handle = [self button:@"ellipsis" title:@"Edit the on-screen controller" action:@selector(handleTapped)];
    self.handle.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35]; self.handle.layer.cornerRadius = 13; self.handle.alpha = 0.5;
    [self addSubview:self.handle];
    return self;
}
- (UIButton *)button:(NSString *)symbol title:(NSString *)title action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setImage:[UIImage systemImageNamed:symbol] forState:UIControlStateNormal];
    button.tintColor = UIColor.whiteColor; button.accessibilityLabel = title;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

// MARK: Places
- (NSString *)side { return self.bounds.size.width > self.bounds.size.height ? @"landscape" : @"portrait"; }
- (NSMutableDictionary *)place:(NSString *)name {
    NSMutableDictionary *side = self.settings[self.side];
    if (![side isKindOfClass:NSMutableDictionary.class]) return nil;
    NSMutableDictionary *place = side[name];
    return [place isKindOfClass:NSMutableDictionary.class] ? place : nil;
}
static double StrataNumber(NSDictionary *map, NSString *key, double other) { id value = map[key]; return [value isKindOfClass:NSNumber.class] ? [value doubleValue] : other; }
static CGSize StrataPartSize(NSString *name) {
    if ([name hasSuffix:@"Stick"] || [name isEqualToString:@"dpad"]) return CGSizeMake(124, 124);
    if (name.length == 1) return CGSizeMake(54, 54);
    if ([name isEqualToString:@"menu"] || [name isEqualToString:@"options"]) return CGSizeMake(36, 36);
    return [name hasSuffix:@"3"] ? CGSizeMake(40, 40) : CGSizeMake(68, 40);
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat opacity = MIN(1, MAX(0.15, StrataNumber(self.settings, @"opacity", 0.55)));
    CGRect room = self.bounds;
    UIEdgeInsets safe = self.window.safeAreaInsets;
    [self.parts enumerateKeysAndObjectsUsingBlock:^(NSString *name, StrataPadPart *part, BOOL *stop) {
        NSDictionary *place = [self place:name];
        BOOL hidden = !place || [place[@"hidden"] boolValue];
        part.hidden = !self.editing && (hidden || self.away);
        part.alpha = self.editing ? (hidden ? 0.25 : MAX(0.6, opacity)) : opacity;
        part.chosen = self.editing && [name isEqualToString:self.picked];
        CGFloat scale = MIN(2, MAX(0.5, StrataNumber(place, @"scale", 1)));
        CGSize size = StrataPartSize(name); size.width *= scale; size.height *= scale;
        CGFloat x = StrataNumber(place, @"x", 0.5) * room.size.width, y = StrataNumber(place, @"y", 0.5) * room.size.height;
        // Kept clear of the edges, the notch and the home bar.
        x = MIN(MAX(x, MAX(4, safe.left * 0.6) + size.width / 2), room.size.width - MAX(4, safe.right * 0.6) - size.width / 2);
        y = MIN(MAX(y, 4 + size.height / 2), room.size.height - MAX(4, safe.bottom * 0.5) - size.height / 2);
        part.bounds = (CGRect){CGPointZero, size};
        part.center = CGPointMake(x, y);
    }];
    CGFloat top = MAX(6, safe.top);
    self.handle.frame = CGRectMake(CGRectGetMidX(room) - 22, top, 44, 26);
    self.handle.hidden = self.editing;
    CGSize fit = [self.tools systemLayoutSizeFittingSize:UILayoutFittingCompressedSize];
    self.bar.bounds = CGRectMake(0, 0, MIN(room.size.width - 16, fit.width + 20), 48);
    self.bar.center = CGPointMake(CGRectGetMidX(room), room.size.width > room.size.height ? CGRectGetMidY(room) : top + 60);
    self.tools.frame = CGRectInset(self.bar.bounds, 10, 2);
}

// MARK: Sending
- (id<StrataTouchKey>)key:(NSString *)name {
    static NSDictionary *names; static dispatch_once_t once;
    dispatch_once(&once, ^{ names = @{@"a": @"buttonA", @"b": @"buttonB", @"x": @"buttonX", @"y": @"buttonY", @"l1": @"leftShoulder", @"r1": @"rightShoulder", @"l2": @"leftTrigger", @"r2": @"rightTrigger",
                                      @"l3": @"leftThumbstickButton", @"r3": @"rightThumbstickButton", @"menu": @"buttonMenu", @"options": @"buttonOptions"}; });
    id pad = (id)StrataPadController.extendedGamepad;
    return names[name] && [pad respondsToSelector:NSSelectorFromString(names[name])] ? [pad valueForKey:names[name]] : nil;
}
- (void)press:(NSString *)name down:(BOOL)down {
    if ([self.sent[name] boolValue] == down) return;
    self.sent[name] = @(down);
    self.parts[name].lit = down;
    if (down && [self.settings[@"haptics"] boolValue]) [self.tap impactOccurred];
    id<StrataTouchKey> key = [self key:name];
    if (!key) return;
    [key setValue:down ? 1 : 0];
    if (StrataPadCallsHandlers) return;
    float value = down ? 1 : 0;
    if (key.valueChangedHandler) key.valueChangedHandler(key, value, down);
    if (key.pressedChangedHandler) key.pressedChangedHandler(key, value, down);
    id<StrataTouchGamepad> pad = StrataPadController.extendedGamepad;
    if (pad.valueChangedHandler) pad.valueChangedHandler(pad, key);
    if (down && [name isEqualToString:@"menu"] && [(id)StrataPadController respondsToSelector:@selector(controllerPausedHandler)] && StrataPadController.controllerPausedHandler)
        StrataPadController.controllerPausedHandler(StrataPadController);
}
/// `way` is -1 to 1 both ways, up is negative.
- (void)aim:(NSString *)name way:(CGPoint)way {
    StrataPadPart *part = self.parts[name];
    [part push:way];
    part.lit = way.x != 0 || way.y != 0;
    id<StrataTouchGamepad> pad = StrataPadController.extendedGamepad;
    id<StrataTouchDirection> direction = [name isEqualToString:@"dpad"] ? pad.dpad : [name isEqualToString:@"leftStick"] ? pad.leftThumbstick : pad.rightThumbstick;
    if (!direction) return;
    NSArray<id<StrataTouchKey>> *keys = @[direction.up, direction.down, direction.left, direction.right];
    BOOL before[4]; for (int i = 0; i < 4; i++) before[i] = keys[i].isPressed;
    [direction setValueForXAxis:way.x yAxis:-way.y];
    if (StrataPadCallsHandlers) return;
    if (direction.valueChangedHandler) direction.valueChangedHandler(direction, way.x, -way.y);
    float values[4] = {MAX(0, -way.y), MAX(0, way.y), MAX(0, -way.x), MAX(0, way.x)};
    for (int i = 0; i < 4; i++) {
        BOOL now = keys[i].isPressed;
        if (keys[i].valueChangedHandler) keys[i].valueChangedHandler(keys[i], values[i], now);
        if (now != before[i] && keys[i].pressedChangedHandler) keys[i].pressedChangedHandler(keys[i], values[i], now);
    }
    if (pad.valueChangedHandler) pad.valueChangedHandler(pad, direction);
}
- (void)releaseAll {
    [self.holding removeAllObjects];
    self.sent[@"dpad"] = nil;
    for (StrataPadPart *part in self.parts.allValues) { if (part.kind != StrataPartButton) { if (part.lit) [self aim:part.name way:CGPointZero]; } else [self press:part.name down:NO]; }
}

// MARK: Touches
- (NSString *)partAt:(CGPoint)point buttonsOnly:(BOOL)only {
    NSString *best = nil; CGFloat nearest = CGFLOAT_MAX;
    for (StrataPadPart *part in self.parts.allValues) {
        if (part.hidden || (only && part.kind != StrataPartButton)) continue;
        CGRect area = CGRectInset(part.frame, -7, -7);
        CGFloat distance = hypot(point.x - part.center.x, point.y - part.center.y);
        if (CGRectContainsPoint(area, point) && distance < nearest) { nearest = distance; best = part.name; }
    }
    return best;
}
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (self.hidden) return nil;
    if (self.editing) return [super hitTest:point withEvent:event] ?: self;
    if (CGRectContainsPoint(CGRectInset(self.handle.frame, -4, -4), point)) return self.handle;
    // Everything beside the buttons belongs to the game.
    return [self partAt:point buttonsOnly:NO] ? self : nil;
}
- (void)steer:(UITouch *)touch part:(StrataPadPart *)part {
    CGPoint point = [touch locationInView:self];
    CGFloat reach = part.bounds.size.width * (part.kind == StrataPartStick ? 0.36 : 0.5);
    CGFloat x = (point.x - part.center.x) / reach, y = (point.y - part.center.y) / reach, length = hypot(x, y);
    if (part.kind == StrataPartDpad) {
        // Eight ways, with a still middle.
        if (length < 0.25) { x = 0; y = 0; } else { CGFloat across = x / length, down = y / length; x = fabs(across) > 0.38 ? (across > 0 ? 1 : -1) : 0; y = fabs(down) > 0.38 ? (down > 0 ? 1 : -1) : 0; }
        NSNumber *way = @((int)(x * 3 + y));
        if ([self.sent[@"dpad"] isEqual:way]) return;
        self.sent[@"dpad"] = way;
        if ((x != 0 || y != 0) && [self.settings[@"haptics"] boolValue]) [self.tap impactOccurred];
    } else {
        if (length > 1) { x /= length; y /= length; }
        if (length < 0.08) { x = 0; y = 0; }
    }
    [self aim:part.name way:CGPointMake(x, y)];
}
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UITouch *touch in touches) {
        CGPoint point = [touch locationInView:self];
        NSString *name = [self partAt:point buttonsOnly:NO];
        if (self.editing) {
            self.picked = name;
            if (name) { CGPoint center = self.parts[name].center; self.grip = CGPointMake(center.x - point.x, center.y - point.y); [self.holding setObject:name forKey:touch]; }
            [self setNeedsLayout]; continue;
        }
        if (!name) continue;
        [self.holding setObject:name forKey:touch];
        StrataPadPart *part = self.parts[name];
        if (part.kind == StrataPartButton) [self press:name down:YES]; else [self steer:touch part:part];
    }
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UITouch *touch in touches) {
        NSString *name = [self.holding objectForKey:touch];
        if (!name) continue;
        CGPoint point = [touch locationInView:self];
        if (self.editing) {
            NSMutableDictionary *place = [self place:name];
            place[@"x"] = @(MIN(1, MAX(0, (point.x + self.grip.x) / MAX(1, self.bounds.size.width))));
            place[@"y"] = @(MIN(1, MAX(0, (point.y + self.grip.y) / MAX(1, self.bounds.size.height))));
            [self setNeedsLayout]; continue;
        }
        StrataPadPart *part = self.parts[name];
        if (part.kind != StrataPartButton) { [self steer:touch part:part]; continue; }
        // Sliding onto the next button presses it instead.
        NSString *next = [self partAt:point buttonsOnly:YES];
        if (!next || [next isEqualToString:name]) continue;
        [self.holding setObject:next forKey:touch];
        [self let:name go:touch];
        [self press:next down:YES];
    }
}
/// Another finger may still hold the same button.
- (void)let:(NSString *)name go:(UITouch *)touch {
    for (UITouch *other in self.holding) if (other != touch && [[self.holding objectForKey:other] isEqualToString:name]) return;
    if (self.parts[name].kind == StrataPartButton) [self press:name down:NO];
    else { self.sent[name] = nil; [self aim:name way:CGPointZero]; }
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UITouch *touch in touches) {
        NSString *name = [self.holding objectForKey:touch];
        [self.holding removeObjectForKey:touch];
        if (name && !self.editing) [self let:name go:touch];
    }
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self touchesEnded:touches withEvent:event]; }

// MARK: Editing
- (void)handleTapped {
    if (self.away) { self.away = NO; [self setNeedsLayout]; return; }
    [self releaseAll];
    self.editing = YES; self.picked = nil;
    self.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
    self.bar = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark]];
    self.bar.layer.cornerRadius = 24; self.bar.clipsToBounds = YES;
    UIButton *done = [self button:@"checkmark" title:@"Done" action:@selector(done)];
    done.tintColor = UIColor.systemYellowColor;
    self.tools = [[UIStackView alloc] initWithArrangedSubviews:@[
        [self button:@"minus.magnifyingglass" title:@"Smaller" action:@selector(smaller)], [self button:@"plus.magnifyingglass" title:@"Larger" action:@selector(larger)],
        [self button:@"eye" title:@"Show or hide this button" action:@selector(toggle)], [self button:@"circle.lefthalf.filled" title:@"Opacity" action:@selector(fade)],
        [self button:@"arrow.counterclockwise" title:@"Reset" action:@selector(reset)], [self button:@"chevron.down" title:@"Put the controller away for now" action:@selector(putAway)], done]];
    for (UIView *view in self.tools.arrangedSubviews) [view.widthAnchor constraintEqualToConstant:44].active = YES;
    [self.bar.contentView addSubview:self.tools];
    [self addSubview:self.bar];
    [self setNeedsLayout];
}
/// The chosen part, or all of them.
- (void)resize:(double)factor {
    for (NSString *name in self.picked ? @[self.picked] : self.parts.allKeys) {
        NSMutableDictionary *place = [self place:name];
        place[@"scale"] = @(MIN(2, MAX(0.5, StrataNumber(place, @"scale", 1) * factor)));
    }
    [self setNeedsLayout];
}
- (void)smaller { [self resize:1 / 1.1]; }
- (void)larger { [self resize:1.1]; }
- (void)toggle {
    if (!self.picked) return;
    NSMutableDictionary *place = [self place:self.picked];
    place[@"hidden"] = @(![place[@"hidden"] boolValue]);
    [self setNeedsLayout];
}
- (void)fade {
    double now = StrataNumber(self.settings, @"opacity", 0.55), next = 0.25;
    for (NSNumber *step in @[@0.4, @0.55, @0.75, @1]) if (step.doubleValue > now + 0.01) { next = step.doubleValue; break; }
    self.settings[@"opacity"] = @(next);
    // Seen as it will be in the game.
    [self setNeedsLayout]; [self layoutIfNeeded];
    for (StrataPadPart *part in self.parts.allValues) if (part.alpha > 0.3) part.alpha = next;
}
- (void)reset {
    NSDictionary *defaults = self.settings[@"defaults"];
    id side = [defaults isKindOfClass:NSDictionary.class] ? defaults[self.side] : nil;
    if (![side isKindOfClass:NSDictionary.class]) return;
    self.settings[self.side] = CFBridgingRelease(CFPropertyListCreateDeepCopy(NULL, (__bridge CFDictionaryRef)side, kCFPropertyListMutableContainers));
    self.picked = nil;
    [self setNeedsLayout];
}
- (void)putAway { self.away = YES; [self done]; }
- (void)done {
    self.editing = NO; self.picked = nil; self.backgroundColor = nil;
    [self.holding removeAllObjects];
    [self.bar removeFromSuperview]; self.bar = nil; self.tools = nil;
    self.settings[@"custom"] = @YES;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:self.settings format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    [data writeToURL:self.file options:NSDataWritingAtomic error:nil];
    [self setNeedsLayout];
}
@end

/// Keeps the pad on the game's window, and out of the way while a real controller is connected.
@interface StrataTouchPadHost : NSObject
@property(nonatomic) StrataTouchPadView *view;
@property(nonatomic) BOOL announced;
@end
@implementation StrataTouchPadHost
- (UIWindow *)window {
    UIWindow *best = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class] || ((UIWindowScene *)scene).screen != UIScreen.mainScreen) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (window.hidden || window.windowLevel != UIWindowLevelNormal || window.bounds.size.width < 200) continue;
            if (!best || window.isKeyWindow) best = window;
        }
    }
    return best;
}
- (void)place {
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    UIWindow *window = self.window;
    if (!window) return;
    if (self.view.superview != window) { [self.view releaseAll]; self.view.frame = window.bounds; [window addSubview:self.view]; }
    // Games often add their own views later.
    else if (window.subviews.lastObject != self.view) [window bringSubviewToFront:self.view];
    if (!self.announced) { self.announced = YES; [self tell:@"GCControllerDidConnectNotification"]; [self tell:@"GCControllerDidBecomeCurrentNotification"]; }
}
- (void)tell:(NSString *)name {
    id pad = StrataMakePad();
    if (pad && (StrataPadConnected || [name containsString:@"Disconnect"])) [NSNotificationCenter.defaultCenter postNotificationName:name object:pad];
}
- (void)controllersChanged {
    BOOL wanted = StrataPhysicalControllers().count == 0;
    if (wanted == StrataPadConnected) return;
    if (!wanted) [self.view releaseAll];
    StrataPadConnected = wanted; self.view.hidden = !wanted;
    if (self.announced) [self tell:wanted ? @"GCControllerDidConnectNotification" : @"GCControllerDidDisconnectNotification"];
}
- (void)askHandlers {
    id<StrataTouchController> other = [(Class<StrataTouchController>)NSClassFromString(@"GCController") controllerWithExtendedGamepad];
    id<StrataTouchKey> key = other.extendedGamepad.buttonA;
    key.valueChangedHandler = ^(id button, float value, BOOL pressed) { StrataPadCallsHandlers = YES; };
    [key setValue:1];
    // Answers come through a queue, so it is kept a moment.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [other self]; });
}
- (void)start {
    [self askHandlers];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    __weak typeof(self) weakSelf = self;
    for (NSString *name in @[@"GCControllerDidConnectNotification", @"GCControllerDidDisconnectNotification"])
        [center addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            if (note.object == StrataPadController) return;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 4), dispatch_get_main_queue(), ^{ [weakSelf controllersChanged]; });
        }];
    [center addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { [weakSelf.view releaseAll]; }];
    [self controllersChanged];
    NSTimer *timer = [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) { [weakSelf place]; }];
    timer.tolerance = 0.3;
}
@end

void StrataStartTouchPad(NSString *group, NSString *key) {
    if (!group || !key) return;
    NSURL *root = [NSFileManager.defaultManager containerURLForSecurityApplicationGroupIdentifier:group];
    NSCharacterSet *other = [NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_."].invertedSet;
    // One "_" for each character, as in StrataPadLayout.fileName.
    NSMutableString *name = [NSMutableString string];
    [key enumerateSubstringsInRange:NSMakeRange(0, key.length) options:NSStringEnumerationByComposedCharacterSequences usingBlock:^(NSString *part, NSRange range, NSRange around, BOOL *stop) {
        [name appendString:[part rangeOfCharacterFromSet:other].location == NSNotFound ? part : @"_"];
    }];
    NSURL *file = [root URLByAppendingPathComponent:[NSString stringWithFormat:@"Library/StrataPads/%@.plist", name]];
    NSDictionary *settings = file ? [NSDictionary dictionaryWithContentsOfURL:file error:nil] : nil;
    if (![settings[@"on"] isKindOfClass:NSNumber.class] || ![settings[@"on"] boolValue]) return;
    if (!dlopen("/System/Library/Frameworks/GameController.framework/GameController", RTLD_LAZY)) return;
    Class pads = NSClassFromString(@"GCController");
    Method controllers = class_getClassMethod(pads, @selector(controllers));
    if (!controllers || ![pads respondsToSelector:@selector(controllerWithExtendedGamepad)]) return;
    // Before the game starts, since many ask only once.
    StrataPadConnected = YES;
    StrataRealControllers = method_setImplementation(controllers, (IMP)StrataControllers);
    Method current = class_getClassMethod(pads, NSSelectorFromString(@"current"));
    if (current) StrataRealCurrent = method_setImplementation(current, (IMP)StrataCurrentController);
    static StrataTouchPadHost *host;
    dispatch_async(dispatch_get_main_queue(), ^{
        host = [StrataTouchPadHost new];
        host.view = [[StrataTouchPadView alloc] initWithFile:file settings:settings];
        [host start];
    });
}
