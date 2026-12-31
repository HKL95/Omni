#import "StrataTouchPad.h"
#import "StrataPadFit.h"
#import "StrataSharedPad.h"
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <Network/Network.h>
#import <dlfcn.h>
#import <objc/runtime.h>
#import <unistd.h>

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
/// Omni's floating controller plays this game. It goes before the game's own on-screen controller, which steps aside.
static BOOL StrataSharedOn;
/// Whether setting a value already calls the game's handlers: a button's own, and the whole gamepad's. Asked once, of a
/// controller nobody else sees. Many games, NX2Apple's among them, listen only to the gamepad's.
static BOOL StrataPadCallsKeys, StrataPadCallsGamepad;
/// The second player (see StrataSeatApply): its controller, and whether its phone is linked now.
static id<StrataTouchController> StrataSeatTwoPad;
static BOOL StrataSeatTwoOn;
static IMP StrataRealControllers, StrataRealCurrent, StrataRealCategory, StrataRealVendor, StrataRealVirtual;
/// What the game is told this controller is; nil leaves it as iOS made it.
static NSString *StrataPadCategory, *StrataPadVendor;

/// Something a hand holds: not a controller drawn on the screen by the game (GCVirtualController) or by another mod.
static BOOL StrataIsPhysical(id controller) {
    if ([controller respondsToSelector:NSSelectorFromString(@"isSnapshot")] && ((BOOL (*)(id, SEL))[controller methodForSelector:NSSelectorFromString(@"isSnapshot")])(controller, NSSelectorFromString(@"isSnapshot"))) return NO;
    NSString *maker = [controller respondsToSelector:NSSelectorFromString(@"vendorName")] ? [controller valueForKey:@"vendorName"] : nil;
    return ![maker isKindOfClass:NSString.class] || ![maker isEqualToString:@"Apple Touch Controller"];
}
static NSArray *StrataOnlyPhysical(NSArray *all) {
    return [all filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id one, NSDictionary *bindings) { return StrataIsPhysical(one); }]];
}
static NSArray *StrataPhysicalControllers(void) {
    Class pads = NSClassFromString(@"GCController");
    return StrataRealControllers ? StrataOnlyPhysical(((NSArray *(*)(id, SEL))StrataRealControllers)(pads, @selector(controllers))) : @[];
}
static NSString *StrataCategory(id self, SEL _cmd) {
    return self == StrataPadController && StrataPadCategory ? StrataPadCategory : ((NSString *(*)(id, SEL))StrataRealCategory)(self, _cmd);
}
static NSString *StrataVendor(id self, SEL _cmd) {
    return self == StrataPadController && StrataPadVendor ? StrataPadVendor : ((NSString *(*)(id, SEL))StrataRealVendor)(self, _cmd);
}
static void StrataNamePad(id pad);
static id<StrataTouchController> StrataMakePad(void) {
    @synchronized (NSNotificationCenter.defaultCenter) {
        if (!StrataPadController && !StrataPadMaking) {
            StrataPadMaking = YES;
            StrataPadController = [(Class<StrataTouchController>)NSClassFromString(@"GCController") controllerWithExtendedGamepad];
            StrataNamePad(StrataPadController);
            StrataPadMaking = NO;
        }
        return StrataPadController;
    }
}
/// The keyboard is playing now, or the on-screen controller was set to show even with real controllers connected.
static BOOL StrataKeysPlaying, StrataAlwaysPad;
/// The player numbers set in Omni's Controllers page, by "name#n". Empty unless the person set any.
static NSDictionary *StrataOrder;
/// Real controllers in that order, each with its player number. Others keep their places after them.
static NSArray *StrataArranged(NSArray *all) {
    if (!StrataOrder.count) return all;
    NSMutableDictionary<NSString *, NSNumber *> *seen = [NSMutableDictionary new];
    NSMapTable *rank = [NSMapTable strongToStrongObjectsMapTable];
    for (id controller in StrataOnlyPhysical(all)) {
        NSString *name = [controller respondsToSelector:NSSelectorFromString(@"vendorName")] ? [controller valueForKey:@"vendorName"] : nil;
        if (![name isKindOfClass:NSString.class]) name = @"Controller";
        seen[name] = @(seen[name].intValue + 1);
        NSNumber *player = StrataOrder[[NSString stringWithFormat:@"%@#%@", name, seen[name]]];
        if (![player isKindOfClass:NSNumber.class] || player.intValue < 1 || player.intValue > 4) continue;
        [rank setObject:player forKey:controller];
        @try {
            if ([[controller valueForKey:@"playerIndex"] integerValue] != player.integerValue - 1) [controller setValue:@(player.integerValue - 1) forKey:@"playerIndex"];
        } @catch (NSException *error) {}
    }
    return [all sortedArrayWithOptions:NSSortStable usingComparator:^NSComparisonResult(id a, id b) {
        NSNumber *first = [rank objectForKey:a] ?: @100, *second = [rank objectForKey:b] ?: @100;
        return [first compare:second];
    }];
}
static NSArray *StrataControllers(id self, SEL _cmd) {
    NSArray *real = ((NSArray *(*)(id, SEL))StrataRealControllers)(self, _cmd);
    NSMutableArray *list = [real mutableCopy];
    if (StrataPadConnected && !StrataPadMaking && !StrataOnlyPhysical(real).count) {
        id pad = StrataMakePad();
        if (pad) list = [@[pad] mutableCopy];
    }
    // The keyboard, or an on-screen controller kept on, plays beside the real controllers.
    if ((StrataKeysPlaying || StrataAlwaysPad) && StrataPadConnected && !StrataPadMaking) {
        id pad = StrataMakePad();
        if (pad && ![list containsObject:pad]) [list addObject:pad];
    }
    // The second player is a controller of its own, next to the first one and any real controller.
    if (StrataSeatTwoOn && StrataSeatTwoPad && ![list containsObject:StrataSeatTwoPad]) [list addObject:StrataSeatTwoPad];
    return StrataArranged(list);
}
static id StrataCurrentController(id self, SEL _cmd) {
    id real = ((id (*)(id, SEL))StrataRealCurrent)(self, _cmd);
    if (!StrataPadConnected || StrataPadMaking || (real && StrataIsPhysical(real) && !StrataKeysPlaying)) return real;
    return StrataMakePad() ?: real;
}
/// A game that draws iOS's own touch controller reads it here.
static id StrataVirtualController(id self, SEL _cmd) {
    id real = ((id (*)(id, SEL))StrataRealVirtual)(self, _cmd);
    return StrataPadConnected && !StrataPadMaking && real ? StrataMakePad() ?: real : real;
}
/// Another mod may have put its own controller in front since; the one chosen in Omni goes first.
static void StrataHook(void) {
    Class pads = NSClassFromString(@"GCController");
    Method controllers = class_getClassMethod(pads, @selector(controllers));
    if (controllers && method_getImplementation(controllers) != (IMP)StrataControllers) { IMP old = method_setImplementation(controllers, (IMP)StrataControllers); if (!StrataRealControllers) StrataRealControllers = old; }
    Method current = class_getClassMethod(pads, NSSelectorFromString(@"current"));
    if (current && method_getImplementation(current) != (IMP)StrataCurrentController) { IMP old = method_setImplementation(current, (IMP)StrataCurrentController); if (!StrataRealCurrent) StrataRealCurrent = old; }
    Method virtual = class_getInstanceMethod(NSClassFromString(@"GCVirtualController"), NSSelectorFromString(@"controller"));
    if (virtual && !StrataRealVirtual) StrataRealVirtual = method_setImplementation(virtual, (IMP)StrataVirtualController);
}
static void StrataName(NSString *style) {
    StrataPadCategory = [style isEqualToString:@"playstation"] ? @"DualSense" : [style isEqualToString:@"nintendo"] ? @"Switch Pro Controller" : [style isEqualToString:@"xbox"] ? @"Xbox One" : nil;
    StrataPadVendor = [style isEqualToString:@"playstation"] ? @"DualSense Wireless Controller" : [style isEqualToString:@"nintendo"] ? @"Pro Controller" : [style isEqualToString:@"xbox"] ? @"Xbox Wireless Controller" : nil;
}
static void StrataNamePad(id pad) {
    if (!StrataPadCategory || !pad) return;
    Method category = class_getInstanceMethod(object_getClass(pad), NSSelectorFromString(@"productCategory"));
    if (category && !StrataRealCategory) { StrataRealCategory = method_getImplementation(category); method_setImplementation(category, (IMP)StrataCategory); }
    Method vendor = class_getInstanceMethod(object_getClass(pad), NSSelectorFromString(@"vendorName"));
    if (vendor && !StrataRealVendor) { StrataRealVendor = method_getImplementation(vendor); method_setImplementation(vendor, (IMP)StrataVendor); }
}

static id<StrataTouchKey> StrataKeyNamed(NSString *name) {
    static NSDictionary *names; static dispatch_once_t once;
    dispatch_once(&once, ^{ names = @{@"a": @"buttonA", @"b": @"buttonB", @"x": @"buttonX", @"y": @"buttonY", @"l1": @"leftShoulder", @"r1": @"rightShoulder", @"l2": @"leftTrigger", @"r2": @"rightTrigger",
                                      @"l3": @"leftThumbstickButton", @"r3": @"rightThumbstickButton", @"menu": @"buttonMenu", @"options": @"buttonOptions"}; });
    // On a Nintendo controller the right button is A and the top one is X, and iOS names them by their letters.
    if ([StrataPadCategory isEqualToString:@"Switch Pro Controller"]) name = @{@"a": @"b", @"b": @"a", @"x": @"y", @"y": @"x"}[name] ?: name;
    id pad = (id)StrataPadController.extendedGamepad;
    return names[name] && [pad respondsToSelector:NSSelectorFromString(names[name])] ? [pad valueForKey:names[name]] : nil;
}
/// Tells those who listen to the whole gamepad, in its older and its newer form.
static void StrataChanged(id element) {
    id<StrataTouchGamepad> pad = StrataPadController.extendedGamepad;
    if (StrataPadCallsGamepad || !pad) return;
    if (pad.valueChangedHandler) pad.valueChangedHandler(pad, element);
    SEL newer = NSSelectorFromString(@"valueDidChangeHandler");
    if (![(id)pad respondsToSelector:newer]) return;
    void (^handler)(id, id) = ((id (*)(id, SEL))[(id)pad methodForSelector:newer])(pad, newer);
    if (handler) handler(pad, element);
}
static void StrataSendKey(id<StrataTouchKey> key, BOOL down) {
    if (!key) return;
    float value = down ? 1 : 0;
    [key setValue:value];
    if (!StrataPadCallsKeys) {
        if (key.valueChangedHandler) key.valueChangedHandler(key, value, down);
        if (key.pressedChangedHandler) key.pressedChangedHandler(key, value, down);
    }
    id<StrataTouchGamepad> pad = StrataPadController.extendedGamepad;
    StrataChanged(key);
    if (down && key == pad.buttonMenu && [(id)StrataPadController respondsToSelector:@selector(controllerPausedHandler)] && StrataPadController.controllerPausedHandler)
        StrataPadController.controllerPausedHandler(StrataPadController);
}
/// A stick or the D-pad. `way` is -1 to 1 both ways, up is negative.
static void StrataSendWay(id<StrataTouchDirection> direction, CGPoint way) {
    if (!direction) return;
    NSArray<id<StrataTouchKey>> *keys = @[direction.up, direction.down, direction.left, direction.right];
    BOOL before[4]; for (int i = 0; i < 4; i++) before[i] = keys[i].isPressed;
    [direction setValueForXAxis:way.x yAxis:-way.y];
    if (StrataPadCallsKeys) { StrataChanged(direction); return; }
    if (direction.valueChangedHandler) direction.valueChangedHandler(direction, way.x, -way.y);
    float values[4] = {MAX(0, -way.y), MAX(0, way.y), MAX(0, -way.x), MAX(0, way.x)};
    for (int i = 0; i < 4; i++) {
        BOOL now = keys[i].isPressed;
        if (keys[i].valueChangedHandler) keys[i].valueChangedHandler(keys[i], values[i], now);
        if (now != before[i] && keys[i].pressedChangedHandler) keys[i].pressedChangedHandler(keys[i], values[i], now);
    }
    StrataChanged(direction);
}
/// Asked once, of a controller nobody else sees.
static void StrataAskHandlers(void) {
    static BOOL asked;
    if (asked) return;
    asked = YES;
    id<StrataTouchController> other = [(Class<StrataTouchController>)NSClassFromString(@"GCController") controllerWithExtendedGamepad];
    id<StrataTouchKey> key = other.extendedGamepad.buttonA;
    key.valueChangedHandler = ^(id button, float value, BOOL pressed) { StrataPadCallsKeys = YES; };
    other.extendedGamepad.valueChangedHandler = ^(id pad, id element) { StrataPadCallsGamepad = YES; };
    [key setValue:1];
    // Answers come through a queue, so it is kept a moment.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [other self]; });
}
static void StrataTellPad(NSString *name) {
    id pad = StrataMakePad();
    if (pad && (StrataPadConnected || [name containsString:@"Disconnect"])) [NSNotificationCenter.defaultCenter postNotificationName:name object:pad];
}

typedef NS_ENUM(NSInteger, StrataPartKind) { StrataPartButton, StrataPartStick, StrataPartDpad };

/// One drawn part. Touches are handled by the pad, so a thumb can slide from button to button.
@interface StrataPadPart : UIView
@property(nonatomic) NSString *name;
@property(nonatomic) StrataPartKind kind;
@property(nonatomic) UIView *knob;
@property(nonatomic) UIImage *picture;
@property(nonatomic) UIColor *tint;
@property(nonatomic) BOOL lit, chosen;
/// The D-pad's shape, and its arrows: up, down, left, right.
@property(nonatomic) NSString *cross;
@property(nonatomic) NSArray<UIView *> *arms;
@property(nonatomic) CAShapeLayer *plus;
@end
/// What a button says in each style: a symbol after "#", or text. The same table is in StrataPadLayout.face.
static NSString *StrataFace(NSString *name, NSString *style) {
    NSDictionary *all = @{@"dpad": @"#dpad", @"menu": @"#line.3.horizontal", @"options": @"#ellipsis"};
    NSDictionary *own = [style isEqualToString:@"playstation"] ? @{@"a": @"#xmark", @"b": @"#circle", @"x": @"#square", @"y": @"#triangle", @"options": @"#square.and.arrow.up"}
        : [style isEqualToString:@"nintendo"] ? @{@"a": @"B", @"b": @"A", @"x": @"Y", @"y": @"X", @"l1": @"L", @"r1": @"R", @"l2": @"ZL", @"r2": @"ZR", @"menu": @"#plus", @"options": @"#minus"}
        : [style isEqualToString:@"xbox"] ? @{@"l1": @"LB", @"r1": @"RB", @"l2": @"LT", @"r2": @"RT", @"options": @"#square.on.square"} : @{};
    return own[name] ?: all[name] ?: name.uppercaseString;
}
static UIColor *StrataTint(NSString *name, NSString *style) {
    if (name.length != 1) return UIColor.whiteColor;
    NSDictionary *own = [style isEqualToString:@"playstation"] ? @{@"a": UIColor.systemBlueColor, @"b": UIColor.systemRedColor, @"x": UIColor.systemPinkColor, @"y": UIColor.systemGreenColor}
        : [style isEqualToString:@"nintendo"] ? @{} : @{@"a": UIColor.systemGreenColor, @"b": UIColor.systemRedColor, @"x": UIColor.systemBlueColor, @"y": UIColor.systemYellowColor};
    return own[name] ?: UIColor.whiteColor;
}
@implementation StrataPadPart
- (instancetype)initWithName:(NSString *)name style:(NSString *)style colors:(BOOL)colors picture:(UIImage *)picture label:(NSString *)label cross:(NSString *)cross {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    self.name = name;
    self.kind = [name hasSuffix:@"Stick"] ? StrataPartStick : [name isEqualToString:@"dpad"] ? StrataPartDpad : StrataPartButton;
    self.userInteractionEnabled = NO;
    self.picture = picture;
    self.tint = colors ? StrataTint(name, style) : UIColor.whiteColor;
    self.cross = cross;
    UIView *content;
    if (self.kind == StrataPartDpad && !picture) {
        content = [UIView new];
        if ([cross isEqualToString:@"cross"]) { self.plus = [CAShapeLayer layer]; [content.layer addSublayer:self.plus]; }
    } else if (picture) {
        // On a stick, the picture is its top.
        UIImageView *image = [[UIImageView alloc] initWithImage:picture];
        image.contentMode = UIViewContentModeScaleAspectFill; image.clipsToBounds = YES;
        content = image;
    } else if (self.kind == StrataPartStick) {
        content = [UIView new];
        content.backgroundColor = [UIColor colorWithWhite:1 alpha:0.7];
    } else {
        NSString *face = label ?: StrataFace(name, style);
        UIImageConfiguration *bold = [UIImageSymbolConfiguration configurationWithWeight:UIImageSymbolWeightBold];
        UIImage *symbol = [face hasPrefix:@"#"] ? [UIImage systemImageNamed:[face substringFromIndex:1] withConfiguration:bold] ?: [UIImage systemImageNamed:@"circle.grid.cross"] : nil;
        if (symbol) {
            UIImageView *image = [[UIImageView alloc] initWithImage:symbol];
            image.contentMode = UIViewContentModeScaleAspectFit; image.tintColor = self.tint;
            content = image;
        } else {
            UILabel *label = [UILabel new];
            label.text = face; label.textColor = self.tint; label.textAlignment = NSTextAlignmentCenter;
            label.font = [UIFont systemFontOfSize:name.length == 1 ? 22 : 15 weight:UIFontWeightBold];
            label.adjustsFontSizeToFitWidth = YES;
            content = label;
        }
    }
    self.knob = content;
    [self addSubview:content];
    if (self.kind == StrataPartDpad) {
        NSMutableArray *arms = [NSMutableArray array];
        for (NSString *symbol in @[@"arrowtriangle.up.fill", @"arrowtriangle.down.fill", @"arrowtriangle.left.fill", @"arrowtriangle.right.fill"]) {
            UIView *arm = [UIView new];
            if (!picture) {
                UIImageView *arrow = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol]];
                arrow.contentMode = UIViewContentModeScaleAspectFit; arrow.tintColor = UIColor.whiteColor;
                [arm addSubview:arrow];
            }
            [self addSubview:arm]; [arms addObject:arm];
        }
        self.arms = arms;
    }
    [self paint];
    return self;
}
- (void)paint {
    if (self.kind == StrataPartDpad) {
        // The whole stays as it is; only the pressed arrows light up.
        BOOL round = !self.picture && [self.cross isEqualToString:@"round"];
        CGColorRef line = (self.chosen ? UIColor.systemYellowColor : [UIColor colorWithWhite:1 alpha:0.75]).CGColor;
        CGFloat width = self.chosen ? 3 : 1.5;
        self.backgroundColor = round ? [UIColor colorWithWhite:0 alpha:0.45] : nil;
        self.layer.borderColor = line; self.layer.borderWidth = round || (self.picture && self.chosen) ? width : 0;
        self.plus.fillColor = [UIColor colorWithWhite:0 alpha:0.45].CGColor; self.plus.strokeColor = line; self.plus.lineWidth = width;
        BOOL apart = !self.picture && [self.cross isEqualToString:@"separate"];
        for (UIView *arm in self.arms) { arm.layer.borderColor = line; arm.layer.borderWidth = apart ? width : 0; }
        [self aim:CGPointZero];
        return;
    }
    BOOL bare = self.picture && self.kind != StrataPartStick;
    self.backgroundColor = bare ? nil : self.lit ? [UIColor colorWithWhite:1 alpha:0.45] : [UIColor colorWithWhite:0 alpha:0.45];
    self.knob.alpha = bare && self.lit ? 0.6 : 1;
    self.layer.borderColor = (self.chosen ? UIColor.systemYellowColor : [self.tint colorWithAlphaComponent:0.75]).CGColor;
    self.layer.borderWidth = self.chosen ? 3 : bare ? 0 : 1.5;
}
/// Lights the arrows of this direction, two of them for a diagonal. They grow a little at once and settle softly.
- (void)aim:(CGPoint)way {
    BOOL down[4] = {way.y < 0, way.y > 0, way.x < 0, way.x > 0};
    BOOL apart = !self.picture && [self.cross isEqualToString:@"separate"];
    for (NSUInteger i = 0; i < self.arms.count; i++) {
        UIView *arm = self.arms[i]; BOOL on = down[i];
        UIColor *color = on ? [UIColor colorWithWhite:1 alpha:0.6] : apart ? [UIColor colorWithWhite:0 alpha:0.45] : UIColor.clearColor;
        [UIView animateWithDuration:on ? 0.05 : 0.18 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{
            arm.backgroundColor = color;
            arm.transform = on ? CGAffineTransformMakeScale(1.14, 1.14) : CGAffineTransformIdentity;
            ((UIView *)arm.subviews.firstObject).tintColor = on ? UIColor.blackColor : UIColor.whiteColor;
        } completion:nil];
    }
}
- (void)setLit:(BOOL)lit { if (_lit != lit) { _lit = lit; if (self.kind != StrataPartDpad) [self paint]; } }
- (void)setChosen:(BOOL)chosen { if (_chosen != chosen) { _chosen = chosen; [self paint]; } }
- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    self.layer.cornerRadius = MIN(size.width, size.height) / 2;
    if (self.kind == StrataPartDpad) {
        CGFloat side = size.width; BOOL apart = [self.cross isEqualToString:@"separate"], round = [self.cross isEqualToString:@"round"];
        self.knob.frame = self.bounds; self.knob.layer.cornerRadius = self.picture ? self.layer.cornerRadius : 0;
        static const CGFloat ways[4][2] = {{0, -1}, {0, 1}, {-1, 0}, {1, 0}};
        for (NSUInteger i = 0; i < self.arms.count; i++) {
            UIView *arm = self.arms[i];
            CGFloat away = side * (round ? 0.3 : 0.33), wide = side * (apart ? 0.36 : round ? 0.3 : 0.34);
            arm.bounds = CGRectMake(0, 0, wide, wide); arm.center = CGPointMake(side / 2 + ways[i][0] * away, side / 2 + ways[i][1] * away);
            arm.layer.cornerRadius = apart || round || self.picture ? wide / 2 : side * 0.06;
            ((UIView *)arm.subviews.firstObject).frame = CGRectInset(arm.bounds, wide * 0.28, wide * 0.28);
        }
        if (self.plus) {
            CGFloat near = side * 0.33, far = side * 0.67, bend = side * 0.06;
            CGPoint corners[12] = {{near, 0}, {far, 0}, {far, near}, {side, near}, {side, far}, {far, far}, {far, side}, {near, side}, {near, far}, {0, far}, {0, near}, {near, near}};
            CGMutablePathRef path = CGPathCreateMutable();
            CGPathMoveToPoint(path, NULL, side / 2, 0);
            for (int i = 1; i <= 12; i++) { CGPoint one = corners[i % 12], two = corners[(i + 1) % 12]; CGPathAddArcToPoint(path, NULL, one.x, one.y, two.x, two.y, bend); }
            CGPathCloseSubpath(path);
            self.plus.frame = self.bounds; self.plus.path = path; CGPathRelease(path);
        }
    }
    else if (self.kind == StrataPartStick) { self.knob.layer.cornerRadius = size.width * 0.22; [self push:CGPointZero]; }
    else if (self.picture) { self.knob.frame = self.bounds; self.knob.layer.cornerRadius = self.layer.cornerRadius; }
    else {
        CGFloat edge = self.name.length == 1 && [self.knob isKindOfClass:UIImageView.class] ? size.width * 0.27 : 8;
        self.knob.frame = CGRectInset(self.bounds, edge, edge);
    }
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
/// Buttons that stay down until the next press, and those that repeat while held.
@property(nonatomic) NSMutableSet<NSString *> *stuck, *firing;
@property(nonatomic) NSTimer *turbo;
@property(nonatomic) BOOL beat;
@property(nonatomic) NSMutableArray<NSDictionary *> *past;
@property(nonatomic) UIView *lineX, *lineY;
/// Where a stick stands while a thumb holds it, when it starts under the thumb.
@property(nonatomic) NSMutableDictionary<NSString *, NSValue *> *moved;
/// When the file was last read or written here.
@property(nonatomic) NSDate *stamp;
@property(nonatomic) NSDate *touched;
@property(nonatomic) BOOL idle;
/// How the controller fits the game's window now, and where its uppermost button was when editing began.
@property(nonatomic) StrataPadFit fit;
@property(nonatomic) double highest;
/// The game's own view, while it stands above the controller.
@property(nonatomic, weak) UIView *raised;
@property(nonatomic) UIView *ground;
- (void)placeGame;
- (void)measure;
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
    self.stuck = [NSMutableSet set]; self.firing = [NSMutableSet set]; self.past = [NSMutableArray array];
    self.moved = [NSMutableDictionary dictionary]; self.touched = [NSDate date]; self.stamp = self.fileDate;
    [self build];
    self.handle = [self button:@"ellipsis" title:@"Edit the on-screen controller" action:@selector(handleTapped)];
    self.handle.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35]; self.handle.layer.cornerRadius = 13; self.handle.alpha = 0.5;
    [self addSubview:self.handle];
    return self;
}
- (void)build {
    for (UIView *part in self.parts.allValues) [part removeFromSuperview];
    NSMutableDictionary *parts = [NSMutableDictionary dictionary];
    NSString *cross = [@[@"round", @"separate"] containsObject:self.settings[@"cross"] ?: @""] ? self.settings[@"cross"] : @"cross";
    for (NSString *name in @[@"leftStick", @"rightStick", @"dpad", @"a", @"b", @"x", @"y", @"l1", @"r1", @"l2", @"r2", @"l3", @"r3", @"menu", @"options"]) {
        NSDictionary *pictures = [self.settings[@"pictures"] isKindOfClass:NSDictionary.class] ? self.settings[@"pictures"] : nil;
        NSString *picture = [pictures[name] isKindOfClass:NSString.class] ? [pictures[name] lastPathComponent] : nil;
        UIImage *image = picture ? [UIImage imageWithContentsOfFile:[[self.file URLByDeletingLastPathComponent] URLByAppendingPathComponent:[@"Pictures/" stringByAppendingString:picture]].path] : nil;
        parts[name] = [[StrataPadPart alloc] initWithName:name style:self.style colors:[self.settings[@"colors"] boolValue] picture:image label:[self text:@"labels" for:name] cross:cross];
        [self addSubview:parts[name]];
    }
    self.parts = parts;
    if (self.handle) [self bringSubviewToFront:self.handle];
}
- (NSDate *)fileDate { return [NSFileManager.defaultManager attributesOfItemAtPath:self.file.path error:nil].fileModificationDate; }
- (BOOL)yes:(NSString *)name other:(BOOL)other { id value = self.settings[name]; return [value isKindOfClass:NSNumber.class] ? [value boolValue] : other; }
/// Takes over what was changed in Omni while the game stayed open. Says whether anything did.
- (BOOL)refresh {
    if (self.editing || self.holding.count) return NO;
    NSDate *date = self.fileDate;
    if (!date || [date isEqualToDate:self.stamp ?: NSDate.distantPast]) return NO;
    self.stamp = date;
    NSDictionary *settings = [NSDictionary dictionaryWithContentsOfURL:self.file error:nil];
    if (![settings[@"landscape"] isKindOfClass:NSDictionary.class] || ![settings[@"portrait"] isKindOfClass:NSDictionary.class]) return NO;
    [self releaseAll];
    self.settings = CFBridgingRelease(CFPropertyListCreateDeepCopy(NULL, (__bridge CFDictionaryRef)settings, kCFPropertyListMutableContainers));
    self.away = NO; [self wake];
    [self build]; [self setNeedsLayout];
    return YES;
}
/// Almost gone after three seconds without a touch, if chosen.
- (void)rest {
    BOOL idle = [self yes:@"fades" other:NO] && !self.editing && !self.holding.count && -self.touched.timeIntervalSinceNow > 3;
    if (idle == self.idle) return;
    self.idle = idle;
    [UIView animateWithDuration:0.4 delay:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ [self setNeedsLayout]; [self layoutIfNeeded]; } completion:nil];
}
- (void)wake { self.touched = [NSDate date]; if (self.idle) { self.idle = NO; [self setNeedsLayout]; } }
- (UIButton *)button:(NSString *)symbol title:(NSString *)title action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setImage:[UIImage systemImageNamed:symbol] forState:UIControlStateNormal];
    button.tintColor = UIColor.whiteColor; button.accessibilityLabel = title;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (NSString *)style { id style = self.settings[@"style"]; return [style isKindOfClass:NSString.class] ? style : @"plain"; }
- (NSString *)text:(NSString *)map for:(NSString *)name {
    NSDictionary *values = self.settings[map];
    id value = [values isKindOfClass:NSDictionary.class] ? values[name] : nil;
    return [value isKindOfClass:NSString.class] ? value : nil;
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
/// A game that only knows portrait keeps the whole window.
static BOOL StrataPlaysWide(void) {
    static BOOL wide; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSArray *ways = [NSBundle.mainBundle objectForInfoDictionaryKey:@"UISupportedInterfaceOrientations~iphone"] ?: [NSBundle.mainBundle objectForInfoDictionaryKey:@"UISupportedInterfaceOrientations"];
        wide = ![ways isKindOfClass:NSArray.class] || ways.count == 0 || [ways containsObject:@"UIInterfaceOrientationLandscapeLeft"] || [ways containsObject:@"UIInterfaceOrientationLandscapeRight"];
    });
    return wide;
}
- (void)measure {
    // The screen itself, however large the game's window is.
    CGSize whole = UIScreen.mainScreen.nativeBounds.size; CGFloat scale = MAX(1, UIScreen.mainScreen.nativeScale);
    double shorter = MIN(whole.width, whole.height) / scale, longer = MAX(whole.width, whole.height) / scale;
    if (!self.editing || self.highest <= 0) {
        double highest = 1;
        for (NSString *name in self.parts) {
            NSDictionary *place = [self place:name];
            if (!place || [place[@"hidden"] boolValue]) continue;
            highest = MIN(highest, StrataNumber(place, @"y", 0.5) - StrataPartSize(name).height * StrataNumber(place, @"scale", 1) / 2 / MAX(1, longer));
        }
        self.highest = highest;
    }
    self.fit = StrataPadFitMake(self.bounds.size.width, self.bounds.size.height, shorter, longer, self.highest, self.window.safeAreaInsets.top,
                                StrataPlaysWide() && [self yes:@"apart" other:YES] && !self.away && !self.hidden);
}
static BOOL StrataIsHigh(NSString *name) { return [name isEqualToString:@"menu"] || [name isEqualToString:@"options"]; }
/// In a tall window the game gets the upper part, so that no button lies on it. It is told its new size like after any turn of the screen.
- (void)placeGame {
    UIViewController *root = self.window.rootViewController;
    UIView *game = root.isViewLoaded ? root.view : nil;
    BOOL apart = self.fit.apart && !self.hidden && !self.away && game.superview && game != self.superview;
    if (self.raised && (!apart || self.raised != game)) {
        UIView *old = self.raised; self.raised = nil;
        if (old.superview) old.frame = old.superview.bounds;
    }
    self.ground.hidden = !apart;
    if (!apart) return;
    CGFloat top = self.window.safeAreaInsets.top;
    CGRect place = [self convertRect:CGRectMake(0, top, self.bounds.size.width, floor(self.fit.gameHeight)) toView:game.superview];
    self.raised = game;
    if (!CGRectEqualToRect(CGRectIntegral(game.frame), CGRectIntegral(place))) game.frame = place;
    if (!self.ground) {
        self.ground = [UIView new];
        self.ground.backgroundColor = [UIColor colorWithWhite:0.07 alpha:1];
        self.ground.userInteractionEnabled = NO;
        [self insertSubview:self.ground atIndex:0];
    }
    self.ground.frame = CGRectMake(0, top + floor(self.fit.gameHeight), self.bounds.size.width, MAX(0, self.bounds.size.height - top - floor(self.fit.gameHeight)));
}
- (void)layoutSubviews {
    [super layoutSubviews];
    [self measure];
    [self placeGame];
    StrataPadFit fit = self.fit;
    CGFloat opacity = MIN(1, MAX(0.15, StrataNumber(self.settings, @"opacity", 0.55)));
    CGRect room = self.bounds;
    UIEdgeInsets safe = self.window.safeAreaInsets;
    [self.parts enumerateKeysAndObjectsUsingBlock:^(NSString *name, StrataPadPart *part, BOOL *stop) {
        NSDictionary *place = [self place:name];
        BOOL hidden = !place || [place[@"hidden"] boolValue];
        part.hidden = !self.editing && (hidden || self.away);
        part.alpha = self.editing ? (hidden ? 0.25 : MAX(0.6, opacity)) : self.idle ? opacity * 0.25 : opacity;
        part.chosen = self.editing && [name isEqualToString:self.picked];
        CGFloat scale = MIN(2, MAX(0.5, StrataNumber(place, @"scale", 1)));
        CGSize size = StrataPartSize(name);
        CGFloat x = StrataPadFitX(fit, StrataNumber(place, @"x", 0.5)), y = StrataPadFitY(fit, StrataNumber(place, @"y", 0.5), StrataIsHigh(name));
        // Drawn smaller as a whole, so letters and lines shrink with the button.
        part.transform = CGAffineTransformMakeScale(fit.scale, fit.scale);
        CGSize drawn = CGSizeMake(size.width * scale, size.height * scale);
        size = CGSizeMake(drawn.width * fit.scale, drawn.height * fit.scale);
        // Kept clear of the edges, the notch and the home bar.
        x = MIN(MAX(x, MAX(4, safe.left * 0.6) + size.width / 2), room.size.width - MAX(4, safe.right * 0.6) - size.width / 2);
        y = MIN(MAX(y, 4 + size.height / 2), room.size.height - MAX(4, safe.bottom * 0.5) - size.height / 2);
        part.bounds = (CGRect){CGPointZero, drawn};
        NSValue *held = self.moved[name];
        part.center = held && !self.editing ? held.CGPointValue : CGPointMake(x, y);
    }];
    CGFloat top = MAX(6, safe.top);
    // Over the controller when it has its own place, else over the game.
    self.handle.frame = CGRectMake(CGRectGetMidX(room) - 22, fit.apart ? top + fit.gameHeight + 4 : top, 44, 26);
    self.handle.hidden = self.editing;
    CGSize wanted = [self.tools systemLayoutSizeFittingSize:UILayoutFittingCompressedSize];
    self.bar.bounds = CGRectMake(0, 0, MIN(room.size.width - 16, wanted.width + 20), 48);
    self.bar.center = CGPointMake(CGRectGetMidX(room), room.size.width > room.size.height ? CGRectGetMidY(room) : top + 60);
    self.tools.frame = CGRectInset(self.bar.bounds, 10, 2);
}

// MARK: Sending
- (id<StrataTouchKey>)real:(NSString *)name { return StrataKeyNamed(name); }
/// What a button presses: its own or another's, and maybe a second one.
- (NSArray *)keys:(NSString *)name {
    NSMutableArray *keys = [NSMutableArray array];
    id first = [self real:[self text:@"sends" for:name] ?: name];
    if (first) [keys addObject:first];
    NSString *also = [self text:@"also" for:name];
    id second = also ? [self real:also] : nil;
    if (second && second != first) [keys addObject:second];
    return keys;
}
/// A finger went down or up on a button.
- (void)press:(NSString *)name down:(BOOL)down {
    NSString *mode = [self text:@"modes" for:name];
    if ([mode isEqualToString:@"hold"]) {
        if (!down) return;
        BOOL now = ![self.stuck containsObject:name];
        if (now) [self.stuck addObject:name]; else [self.stuck removeObject:name];
        [self feel]; [self set:name down:now];
        return;
    }
    if ([self.sent[name] boolValue] == down && ![mode isEqualToString:@"turbo"]) return;
    if (down) [self feel];
    if ([mode isEqualToString:@"turbo"]) {
        if (down) [self.firing addObject:name]; else [self.firing removeObject:name];
        if (self.firing.count && !self.turbo) {
            double rate = MIN(30, MAX(2, StrataNumber(self.settings, @"turbo", 10)));
            __weak typeof(self) weakSelf = self;
            self.turbo = [NSTimer scheduledTimerWithTimeInterval:0.5 / rate repeats:YES block:^(NSTimer *timer) {
                typeof(self) pad = weakSelf;
                if (!pad) { [timer invalidate]; return; }
                pad.beat = !pad.beat;
                for (NSString *key in pad.firing.allObjects) [pad set:key down:pad.beat];
            }];
        } else if (!self.firing.count) { [self.turbo invalidate]; self.turbo = nil; }
        self.beat = down;
    }
    [self set:name down:down];
}
- (void)feel { if ([self.settings[@"haptics"] boolValue]) [self.tap impactOccurred]; }
- (void)set:(NSString *)name down:(BOOL)down {
    if ([self.sent[name] boolValue] == down) return;
    self.sent[name] = @(down);
    self.parts[name].lit = down;
    for (id<StrataTouchKey> key in [self keys:name]) [self send:key down:down from:name];
}
- (void)send:(id<StrataTouchKey>)key down:(BOOL)down from:(NSString *)name {
    // Two buttons may send the same one.
    for (NSString *other in self.sent) if (!down && ![other isEqualToString:name] && [self.sent[other] boolValue] && self.parts[other].kind == StrataPartButton && [[self keys:other] indexOfObjectIdenticalTo:key] != NSNotFound) return;
    StrataSendKey(key, down);
}
/// `way` is -1 to 1 both ways, up is negative.
- (void)aim:(NSString *)name way:(CGPoint)way {
    StrataPadPart *part = self.parts[name];
    [part push:way]; [part aim:way];
    part.lit = way.x != 0 || way.y != 0;
    id<StrataTouchGamepad> pad = StrataPadController.extendedGamepad;
    id<StrataTouchDirection> direction = [name isEqualToString:@"dpad"] ? pad.dpad : [name isEqualToString:@"leftStick"] ? pad.leftThumbstick : pad.rightThumbstick;
    StrataSendWay(direction, way);
}
- (void)releaseAll {
    [self.holding removeAllObjects];
    if (self.moved.count) { [self.moved removeAllObjects]; [self setNeedsLayout]; }
    [self.stuck removeAllObjects]; [self.firing removeAllObjects]; [self.turbo invalidate]; self.turbo = nil;
    self.sent[@"dpad"] = nil;
    for (StrataPadPart *part in self.parts.allValues) { if (part.kind != StrataPartButton) { if (part.lit) [self aim:part.name way:CGPointZero]; } else [self set:part.name down:NO]; }
}

// MARK: Touches
- (NSString *)partAt:(CGPoint)point buttonsOnly:(BOOL)only {
    NSString *best = nil; CGFloat nearest = CGFLOAT_MAX;
    for (StrataPadPart *part in self.parts.allValues) {
        if (part.hidden || (only && part.kind != StrataPartButton)) continue;
        // A stick that starts under the thumb is found from further away.
        CGFloat around = part.kind == StrataPartStick && [self yes:@"floating" other:NO] && !self.editing ? part.frame.size.width * 0.35 : 7 + (1 - self.fit.scale) * 8;
        CGRect area = CGRectInset(part.frame, -around, -around);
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
    CGFloat reach = part.frame.size.width * (part.kind == StrataPartStick ? 0.36 : 0.5);
    CGFloat x = (point.x - part.center.x) / reach, y = (point.y - part.center.y) / reach, length = hypot(x, y);
    if (part.kind == StrataPartDpad) {
        // Eight ways, with a still middle.
        if (length < 0.25) { x = 0; y = 0; } else { CGFloat across = x / length, down = y / length; x = fabs(across) > 0.38 ? (across > 0 ? 1 : -1) : 0; y = fabs(down) > 0.38 ? (down > 0 ? 1 : -1) : 0;
            // Only one way at a time, if chosen.
            if (x != 0 && y != 0 && ![self yes:@"diagonals" other:YES]) { if (fabs(across) >= fabs(down)) y = 0; else x = 0; } }
        NSNumber *way = @((int)(x * 3 + y));
        if ([self.sent[@"dpad"] isEqual:way]) return;
        self.sent[@"dpad"] = way;
        if ((x != 0 || y != 0) && [self.settings[@"haptics"] boolValue]) [self.tap impactOccurred];
    } else {
        double sense = MIN(2, MAX(0.5, StrataNumber(self.settings, @"sense", 1)));
        x *= sense; y *= sense; length *= sense;
        if (length > 1) { x /= length; y /= length; length = 1; }
        // Nothing in the middle, then smoothly from there.
        double dead = MIN(0.4, MAX(0, StrataNumber(self.settings, @"dead", 0.08)));
        double share = length <= dead || length == 0 ? 0 : (length - dead) / (1 - dead) / length;
        x *= share; y *= share;
    }
    [self aim:part.name way:CGPointMake(x, y)];
}
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self wake];
    for (UITouch *touch in touches) {
        CGPoint point = [touch locationInView:self];
        NSString *name = [self partAt:point buttonsOnly:NO];
        if (self.editing) {
            self.picked = name;
            if (name) [self remember];
            if (name) { CGPoint center = self.parts[name].center; self.grip = CGPointMake(center.x - point.x, center.y - point.y); [self.holding setObject:name forKey:touch]; }
            [self setNeedsLayout]; continue;
        }
        if (!name) continue;
        [self.holding setObject:name forKey:touch];
        StrataPadPart *part = self.parts[name];
        if (part.kind == StrataPartStick && !self.moved[name] && [self yes:@"floating" other:NO]) { self.moved[name] = [NSValue valueWithCGPoint:point]; part.center = point; }
        if (part.kind == StrataPartButton) [self press:name down:YES]; else [self steer:touch part:part];
    }
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UITouch *touch in touches) {
        NSString *name = [self.holding objectForKey:touch];
        if (!name) continue;
        CGPoint point = [touch locationInView:self];
        if (self.editing) {
            [self drag:name to:CGPointMake(point.x + self.grip.x, point.y + self.grip.y)];
            continue;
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
    else {
        self.sent[name] = nil; [self aim:name way:CGPointZero];
        if (self.moved[name]) { [self.moved removeObjectForKey:name]; [self setNeedsLayout]; }
    }
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    self.touched = [NSDate date];
    for (UITouch *touch in touches) {
        NSString *name = [self.holding objectForKey:touch];
        [self.holding removeObjectForKey:touch];
        if (self.editing) { self.lineX.hidden = self.lineY.hidden = YES; }
        if (name && !self.editing) [self let:name go:touch];
    }
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self touchesEnded:touches withEvent:event]; }

// MARK: Editing
/// The buttons that move together with this one. The same groups are in StrataPadLayout.
- (NSArray<NSString *> *)mates:(NSString *)name {
    if (self.settings[@"linked"] && ![self.settings[@"linked"] boolValue]) return @[name];
    for (NSArray *group in @[@[@"a", @"b", @"x", @"y"], @[@"l1", @"l2"], @[@"r1", @"r2"]]) if ([group containsObject:name]) return group;
    return @[name];
}
- (void)drag:(NSString *)name to:(CGPoint)point {
    CGSize room = self.bounds.size;
    NSArray *mates = [self mates:name];
    CGFloat snapX = -1, snapY = -1, nearX = 7, nearY = 7;
    for (NSString *other in [self.parts.allKeys arrayByAddingObject:@""]) {
        if ([mates containsObject:other] || (other.length && self.parts[other].alpha < 0.3)) continue;
        CGPoint there = other.length ? self.parts[other].center : CGPointMake(room.width / 2, room.height / 2);
        for (NSNumber *x in @[@(there.x), @(room.width - there.x)]) if (fabs(x.doubleValue - point.x) < nearX) { nearX = fabs(x.doubleValue - point.x); snapX = x.doubleValue; }
        if (fabs(there.y - point.y) < nearY) { nearY = fabs(there.y - point.y); snapY = there.y; }
    }
    if (snapX >= 0) point.x = snapX;
    if (snapY >= 0) point.y = snapY;
    CGPoint from = self.parts[name].center;
    CGFloat dx = point.x - from.x, dy = point.y - from.y;
    // The whole group stops at the edge, so its shape stays.
    for (NSString *mate in mates) {
        if (self.parts[mate].hidden) continue;
        CGRect frame = self.parts[mate].frame;
        dx = MIN(MAX(dx, -frame.origin.x), room.width - CGRectGetMaxX(frame)); dy = MIN(MAX(dy, -frame.origin.y), room.height - CGRectGetMaxY(frame));
    }
    for (NSString *mate in mates) {
        CGPoint center = self.parts[mate].center;
        NSMutableDictionary *place = [self place:mate];
        place[@"x"] = @(StrataPadFitShareX(self.fit, center.x + dx)); place[@"y"] = @(StrataPadFitShareY(self.fit, center.y + dy, StrataIsHigh(mate)));
    }
    if (!self.lineX) {
        self.lineX = [UIView new]; self.lineY = [UIView new];
        for (UIView *line in @[self.lineX, self.lineY]) { line.backgroundColor = UIColor.systemYellowColor; line.userInteractionEnabled = NO; [self addSubview:line]; }
    }
    self.lineX.hidden = snapX < 0; self.lineY.hidden = snapY < 0;
    self.lineX.frame = CGRectMake(point.x - 0.5, 0, 1, room.height); self.lineY.frame = CGRectMake(0, point.y - 0.5, room.width, 1);
    [self setNeedsLayout];
}
static id StrataDeepCopy(id value) { return value ? CFBridgingRelease(CFPropertyListCreateDeepCopy(NULL, (__bridge CFPropertyListRef)value, kCFPropertyListMutableContainers)) : nil; }
- (void)remember {
    NSDictionary *side = StrataDeepCopy(self.settings[self.side]);
    if (side) [self.past addObject:@{@"side": self.side, @"places": side}];
    if (self.past.count > 30) [self.past removeObjectAtIndex:0];
}
- (void)undo {
    NSDictionary *last = self.past.lastObject;
    if (!last) return;
    [self.past removeLastObject];
    self.settings[last[@"side"]] = StrataDeepCopy(last[@"places"]);
    [self setNeedsLayout];
}
/// A, B, X and Y in an even diamond, around where they are now.
- (void)align {
    CGSize room = CGSizeMake(self.fit.screenWidth, self.fit.screenHeight);
    [self remember];
    double x = 0, y = 0, scale = 0;
    for (NSString *name in @[@"a", @"b", @"x", @"y"]) { NSDictionary *place = [self place:name]; x += StrataNumber(place, @"x", 0.5) / 4; y += StrataNumber(place, @"y", 0.5) / 4; scale += StrataNumber(place, @"scale", 1) / 4; }
    double reach = 54 * scale * 0.84;
    x = MIN(MAX(x * room.width, reach + 27 * scale), room.width - reach - 27 * scale); y = MIN(MAX(y * room.height, reach + 27 * scale), room.height - reach - 27 * scale);
    NSDictionary *ways = @{@"a": @[@0, @1], @"b": @[@1, @0], @"x": @[@-1, @0], @"y": @[@0, @-1]};
    for (NSString *name in ways) {
        NSMutableDictionary *place = [self place:name];
        place[@"x"] = @((x + reach * [ways[name][0] doubleValue]) / room.width); place[@"y"] = @((y + reach * [ways[name][1] doubleValue]) / room.height); place[@"scale"] = @(scale);
    }
    [self setNeedsLayout];
}
- (void)link {
    BOOL linked = !self.settings[@"linked"] || [self.settings[@"linked"] boolValue];
    self.settings[@"linked"] = @(!linked);
    for (UIButton *button in self.tools.arrangedSubviews) if (button.tag == 7) [button setImage:[UIImage systemImageNamed:linked ? @"personalhotspot.slash" : @"link"] ?: [UIImage systemImageNamed:@"link"] forState:UIControlStateNormal];
    for (UIButton *button in self.tools.arrangedSubviews) if (button.tag == 7) button.alpha = linked ? 0.45 : 1;
}
- (void)handleTapped {
    if (self.away) { self.away = NO; [self setNeedsLayout]; return; }
    [self releaseAll];
    self.editing = YES; self.picked = nil;
    self.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
    self.bar = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark]];
    self.bar.layer.cornerRadius = 24; self.bar.clipsToBounds = YES;
    UIButton *done = [self button:@"checkmark" title:@"Done" action:@selector(done)];
    done.tintColor = UIColor.systemYellowColor;
    [self.past removeAllObjects];
    UIButton *link = [self button:@"link" title:@"Move groups together" action:@selector(link)];
    link.tag = 7; link.alpha = self.settings[@"linked"] && ![self.settings[@"linked"] boolValue] ? 0.45 : 1;
    self.tools = [[UIStackView alloc] initWithArrangedSubviews:@[
        [self button:@"arrow.uturn.backward" title:@"Undo" action:@selector(undo)], link, [self button:@"circle.grid.cross" title:@"Align A, B, X and Y" action:@selector(align)],
        [self button:@"minus.magnifyingglass" title:@"Smaller" action:@selector(smaller)], [self button:@"plus.magnifyingglass" title:@"Larger" action:@selector(larger)],
        [self button:@"eye" title:@"Show or hide this button" action:@selector(toggle)], [self button:@"circle.lefthalf.filled" title:@"Opacity" action:@selector(fade)],
        [self button:@"arrow.counterclockwise" title:@"Reset" action:@selector(reset)], [self button:@"rectangle.split.1x2" title:@"Controller below the game" action:@selector(part)], [self button:@"chevron.down" title:@"Put the controller away for now" action:@selector(putAway)], done]];
    CGFloat width = MIN(44, (self.bounds.size.width - 40) / self.tools.arrangedSubviews.count);
    for (UIView *view in self.tools.arrangedSubviews) [view.widthAnchor constraintEqualToConstant:width].active = YES;
    [self.bar.contentView addSubview:self.tools];
    [self addSubview:self.bar];
    [self setNeedsLayout];
}
/// The chosen part with its group, or all of them. A group grows from its middle.
- (void)resize:(double)factor {
    [self remember];
    NSArray *names = self.picked ? [self mates:self.picked] : self.parts.allKeys;
    double x = 0, y = 0;
    for (NSString *name in names) { NSDictionary *place = [self place:name]; x += StrataNumber(place, @"x", 0.5) / names.count; y += StrataNumber(place, @"y", 0.5) / names.count; }
    for (NSString *name in names) {
        NSMutableDictionary *place = [self place:name];
        double old = StrataNumber(place, @"scale", 1), next = MIN(2, MAX(0.5, old * factor));
        place[@"scale"] = @(next);
        if (!self.picked) continue;
        place[@"x"] = @(MIN(1, MAX(0, x + (StrataNumber(place, @"x", 0.5) - x) * next / old))); place[@"y"] = @(MIN(1, MAX(0, y + (StrataNumber(place, @"y", 0.5) - y) * next / old)));
    }
    [self setNeedsLayout];
}
- (void)smaller { [self resize:1 / 1.1]; }
- (void)larger { [self resize:1.1]; }
- (void)toggle {
    if (!self.picked) return;
    [self remember];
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
    [self remember];
    self.settings[self.side] = CFBridgingRelease(CFPropertyListCreateDeepCopy(NULL, (__bridge CFDictionaryRef)side, kCFPropertyListMutableContainers));
    self.picked = nil;
    [self setNeedsLayout];
}
/// Game above and controller below, or the controller over the game.
- (void)part {
    self.settings[@"apart"] = @(![self yes:@"apart" other:YES]);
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
    self.stamp = self.fileDate; [self wake];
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
    StrataHook();
    if (self.view.superview != window) { [self.view releaseAll]; self.view.frame = window.bounds; [window addSubview:self.view]; }
    // Games often add their own views later.
    else if (window.subviews.lastObject != self.view) [window bringSubviewToFront:self.view];
    if ([self.view refresh]) [self controllersChanged];
    // Games and iOS may give the game its old size again.
    [self.view placeGame];
    [self.view rest];
    if (!self.announced) { self.announced = YES; [self tell:@"GCControllerDidConnectNotification"]; [self tell:@"GCControllerDidBecomeCurrentNotification"]; }
}
- (void)tell:(NSString *)name { StrataTellPad(name); }
- (void)controllersChanged {
    BOOL free = StrataPhysicalControllers().count == 0;
    BOOL own = [self.view yes:@"on" other:NO] && free, shown = own && !StrataSharedOn;
    BOOL wanted = own || (StrataSharedOn && free);
    if (self.view.hidden == shown) {
        if (!shown) [self.view releaseAll];
        self.view.hidden = !shown; [self.view measure]; [self.view placeGame]; [self.view setNeedsLayout];
    }
    if (wanted == StrataPadConnected) return;
    StrataPadConnected = wanted;
    if (self.announced) [self tell:wanted ? @"GCControllerDidConnectNotification" : @"GCControllerDidDisconnectNotification"];
}
- (void)start {
    StrataAskHandlers();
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

static StrataTouchPadHost *StrataOwnPad;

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
    StrataHook();
    if ([settings[@"style"] isKindOfClass:NSString.class] && (!settings[@"tell"] || [settings[@"tell"] boolValue])) StrataName(settings[@"style"]);
    dispatch_async(dispatch_get_main_queue(), ^{
        StrataOwnPad = [StrataTouchPadHost new];
        StrataOwnPad.view = [[StrataTouchPadView alloc] initWithFile:file settings:settings];
        [StrataOwnPad start];
    });
}

// MARK: - The floating controller

static NSString *StrataSharedFile;
static void *StrataSharedMap;
static uint32_t StrataSharedSeen;
static StrataSharedInput StrataSharedLast;
static BOOL StrataSharedAnnounced;

static BOOL StrataLoadPads(void) {
    if (!dlopen("/System/Library/Frameworks/GameController.framework/GameController", RTLD_LAZY)) return NO;
    Class pads = NSClassFromString(@"GCController");
    if (!class_getClassMethod(pads, @selector(controllers)) || ![pads respondsToSelector:@selector(controllerWithExtendedGamepad)]) return NO;
    StrataHook();
    return YES;
}
/// Shows or takes away the controller the game sees.
static void StrataSharedConnect(BOOL on) {
    if (on == StrataSharedOn) return;
    if (on && !StrataLoadPads()) return;
    StrataSharedOn = on;
    if (on) StrataAskHandlers();
    // With its own on-screen controller, that one's keeper sorts out what is shown.
    if (StrataOwnPad) { [StrataOwnPad controllersChanged]; return; }
    BOOL wanted = on && StrataPhysicalControllers().count == 0;
    if (wanted == StrataPadConnected) return;
    StrataPadConnected = wanted;
    if (!StrataSharedAnnounced && !wanted) return;
    StrataSharedAnnounced = YES;
    StrataTellPad(wanted ? @"GCControllerDidConnectNotification" : @"GCControllerDidDisconnectNotification");
    if (wanted) StrataTellPad(@"GCControllerDidBecomeCurrentNotification");
}
/// Sends what changed since the last state.
static void StrataSharedApply(StrataSharedInput next) {
    if (!StrataPadController || !StrataPadConnected) { StrataSharedLast = next; return; }
    static NSArray *names; static dispatch_once_t once;
    // In the order of the bits.
    dispatch_once(&once, ^{ names = @[@"a", @"b", @"x", @"y", @"l1", @"r1", @"l2", @"r2", @"l3", @"r3", @"menu", @"options"]; });
    uint32_t changed = next.buttons ^ StrataSharedLast.buttons;
    for (NSUInteger i = 0; i < names.count; i++)
        if (changed & (1u << i)) StrataSendKey(StrataKeyNamed(names[i]), (next.buttons & (1u << i)) != 0);
    id<StrataTouchGamepad> pad = StrataPadController.extendedGamepad;
    if (changed & (0xFu << StrataSharedUp)) {
        CGFloat x = ((next.buttons >> StrataSharedRight) & 1) - (CGFloat)((next.buttons >> StrataSharedLeft) & 1);
        CGFloat y = ((next.buttons >> StrataSharedDown) & 1) - (CGFloat)((next.buttons >> StrataSharedUp) & 1);
        StrataSendWay(pad.dpad, CGPointMake(x, y));
    }
    if (next.lx != StrataSharedLast.lx || next.ly != StrataSharedLast.ly) StrataSendWay(pad.leftThumbstick, CGPointMake(next.lx / 127.0, next.ly / 127.0));
    if (next.rx != StrataSharedLast.rx || next.ry != StrataSharedLast.ry) StrataSendWay(pad.rightThumbstick, CGPointMake(next.rx / 127.0, next.ry / 127.0));
    StrataSharedLast = next;
}
static void StrataSharedRead(void) {
    if (!StrataSharedMap) {
        StrataSharedMap = StrataSharedPadMap(StrataSharedFile.fileSystemRepresentation, false);
        if (!StrataSharedMap) return;
    }
    StrataSharedInput next;
    while (StrataSharedPadNext(StrataSharedMap, &StrataSharedSeen, &next)) {
        BOOL active = (next.buttons & StrataSharedActive) != 0;
        if (active) StrataSharedConnect(YES);
        StrataSharedApply(active ? next : (StrataSharedInput){0});
        if (!active) StrataSharedConnect(NO);
    }
}
// MARK: Second player. A controller of its own, fed by the other phone from pad-<pid>-2. It never shares input with the first
// one, so the first player's own controls keep working, with or without a real controller.
static void *StrataSeatTwoMap;
static NSString *StrataSeatTwoFile;
static uint32_t StrataSeatTwoSeen;
static StrataSharedInput StrataSeatTwoLast;
static NSArray *StrataSeatNames;

static id<StrataTouchKey> StrataSeatKey(id<StrataTouchGamepad> pad, NSString *name) {
    static NSDictionary *names; static dispatch_once_t once;
    dispatch_once(&once, ^{ names = @{@"a": @"buttonA", @"b": @"buttonB", @"x": @"buttonX", @"y": @"buttonY", @"l1": @"leftShoulder", @"r1": @"rightShoulder", @"l2": @"leftTrigger", @"r2": @"rightTrigger",
                                      @"l3": @"leftThumbstickButton", @"r3": @"rightThumbstickButton", @"menu": @"buttonMenu", @"options": @"buttonOptions"}; });
    return names[name] && [(id)pad respondsToSelector:NSSelectorFromString(names[name])] ? [(id)pad valueForKey:names[name]] : nil;
}
static void StrataSeatChanged(id<StrataTouchGamepad> pad, id element) {
    if (StrataPadCallsGamepad || !pad) return;
    if (pad.valueChangedHandler) pad.valueChangedHandler(pad, element);
    SEL newer = NSSelectorFromString(@"valueDidChangeHandler");
    if (![(id)pad respondsToSelector:newer]) return;
    void (^handler)(id, id) = ((id (*)(id, SEL))[(id)pad methodForSelector:newer])(pad, newer);
    if (handler) handler(pad, element);
}
static void StrataSeatPress(id<StrataTouchGamepad> pad, id<StrataTouchKey> key, BOOL down) {
    if (!key) return;
    float value = down ? 1 : 0;
    [key setValue:value];
    if (!StrataPadCallsKeys) {
        if (key.valueChangedHandler) key.valueChangedHandler(key, value, down);
        if (key.pressedChangedHandler) key.pressedChangedHandler(key, value, down);
    }
    StrataSeatChanged(pad, key);
}
static void StrataSeatWay(id<StrataTouchGamepad> pad, id<StrataTouchDirection> direction, CGPoint way) {
    if (!direction) return;
    NSArray<id<StrataTouchKey>> *keys = @[direction.up, direction.down, direction.left, direction.right];
    BOOL before[4]; for (int i = 0; i < 4; i++) before[i] = keys[i].isPressed;
    [direction setValueForXAxis:way.x yAxis:-way.y];
    if (!StrataPadCallsKeys) {
        if (direction.valueChangedHandler) direction.valueChangedHandler(direction, way.x, -way.y);
        float values[4] = {MAX(0, -way.y), MAX(0, way.y), MAX(0, -way.x), MAX(0, way.x)};
        for (int i = 0; i < 4; i++) {
            BOOL now = keys[i].isPressed;
            if (keys[i].valueChangedHandler) keys[i].valueChangedHandler(keys[i], values[i], now);
            if (now != before[i] && keys[i].pressedChangedHandler) keys[i].pressedChangedHandler(keys[i], values[i], now);
        }
    }
    StrataSeatChanged(pad, direction);
}
static id<StrataTouchController> StrataSeatTwoMake(void) {
    if (!StrataSeatTwoPad) {
        StrataSeatTwoPad = [(Class<StrataTouchController>)NSClassFromString(@"GCController") controllerWithExtendedGamepad];
        // Player two, where the game reads the player number.
        @try { [(id)StrataSeatTwoPad setValue:@1 forKey:@"playerIndex"]; } @catch (NSException *error) {}
    }
    return StrataSeatTwoPad;
}
/// Sends what changed in the second player's controls.
static void StrataSeatApply(StrataSharedInput next) {
    id<StrataTouchController> seat = StrataSeatTwoMake();
    id<StrataTouchGamepad> pad = seat.extendedGamepad;
    if (!StrataSeatNames) StrataSeatNames = @[@"a", @"b", @"x", @"y", @"l1", @"r1", @"l2", @"r2", @"l3", @"r3", @"menu", @"options"];
    uint32_t changed = next.buttons ^ StrataSeatTwoLast.buttons;
    for (NSUInteger i = 0; i < StrataSeatNames.count; i++)
        if (changed & (1u << i)) StrataSeatPress(pad, StrataSeatKey(pad, StrataSeatNames[i]), (next.buttons & (1u << i)) != 0);
    if (changed & (0xFu << StrataSharedUp)) {
        CGFloat x = ((next.buttons >> StrataSharedRight) & 1) - (CGFloat)((next.buttons >> StrataSharedLeft) & 1);
        CGFloat y = ((next.buttons >> StrataSharedDown) & 1) - (CGFloat)((next.buttons >> StrataSharedUp) & 1);
        StrataSeatWay(pad, pad.dpad, CGPointMake(x, y));
    }
    if (next.lx != StrataSeatTwoLast.lx || next.ly != StrataSeatTwoLast.ly) StrataSeatWay(pad, pad.leftThumbstick, CGPointMake(next.lx / 127.0, next.ly / 127.0));
    if (next.rx != StrataSeatTwoLast.rx || next.ry != StrataSeatTwoLast.ry) StrataSeatWay(pad, pad.rightThumbstick, CGPointMake(next.rx / 127.0, next.ry / 127.0));
    StrataSeatTwoLast = next;
}
/// The second player appears or goes, as a controller being connected or disconnected.
static void StrataSeatConnect(BOOL on) {
    if (on == StrataSeatTwoOn) return;
    StrataSeatTwoOn = on;
    if (on) StrataHook();
    id<StrataTouchController> seat = StrataSeatTwoMake();
    if (!on) StrataSeatApply((StrataSharedInput){0});
    [NSNotificationCenter.defaultCenter postNotificationName:on ? @"GCControllerDidConnectNotification" : @"GCControllerDidDisconnectNotification" object:seat];
}
static void StrataSeatTwoRead(void) {
    if (!StrataSeatTwoMap) {
        if (!StrataSeatTwoFile) return;
        StrataSeatTwoMap = StrataSharedPadMap(StrataSeatTwoFile.fileSystemRepresentation, false);
        if (!StrataSeatTwoMap) return;
    }
    StrataSharedInput next;
    while (StrataSharedPadNext(StrataSeatTwoMap, &StrataSeatTwoSeen, &next)) {
        BOOL active = (next.buttons & StrataSharedActive) != 0;
        if (active) StrataSeatConnect(YES);
        StrataSeatApply(active ? next : (StrataSharedInput){0});
        if (!active) StrataSeatConnect(NO);
    }
}

static void StrataSharedHeard(CFNotificationCenterRef center, void *observer, CFNotificationName name, const void *object, CFDictionaryRef info) { StrataSharedRead(); StrataSeatTwoRead(); }

void StrataStartSharedPad(NSString *group) {
    NSURL *root = group ? [NSFileManager.defaultManager containerURLForSecurityApplicationGroupIdentifier:group] : nil;
    if (!root) return;
    StrataSharedFile = [root URLByAppendingPathComponent:[NSString stringWithFormat:@"Library/StrataShared/pad-%d", getpid()]].path;
    StrataSeatTwoFile = [root URLByAppendingPathComponent:[NSString stringWithFormat:@"Library/StrataShared/pad-%d-2", getpid()]].path;
    // Only listens. The game is told of a controller when the floating one first speaks to it.
    char signal[64]; StrataSharedSignal(signal, sizeof signal, getpid());
    NSString *name = @(signal);
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, StrataSharedHeard, (__bridge CFStringRef)name, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    // Many games look for a controller only once, when they start. If the floating one is open now, it is there for that look.
    NSUserDefaults *shared = [[NSUserDefaults alloc] initWithSuiteName:group];
    // Only when player numbers were set: the game's list of controllers is then arranged by them.
    StrataOrder = [shared dictionaryForKey:@"StrataPlayerOrder"];
    StrataAlwaysPad = [[shared stringForKey:@"StrataOnScreenMode"] isEqualToString:@"always"];
    if (StrataOrder.count && StrataLoadPads()) StrataHook();
    if ([shared boolForKey:@"StrataSharedPad"] && [shared boolForKey:@"StrataSharedPadOpen"] && StrataLoadPads()) {
        StrataSharedOn = YES; StrataPadConnected = YES;
        dispatch_async(dispatch_get_main_queue(), ^{ StrataAskHandlers(); StrataSharedAnnounced = YES; StrataTellPad(@"GCControllerDidConnectNotification"); });
    }
}

// MARK: Keyboard and mouse. Read here, in the game's own process, which is where the keys arrive. Only read: no
// handler of the game's is replaced.
static dispatch_source_t StrataKeysTimer;
static NSDictionary<NSString *, NSNumber *> *StrataKeysMap;
static NSString *StrataKeysChoice;
static BOOL StrataKeysSecond;
static uint32_t StrataKeysLast;
static CFAbsoluteTime StrataKeysAt, StrataRealPadAt;

static id StrataClassValue(NSString *name, NSString *selector) {
    Class kind = NSClassFromString(name);
    SEL get = NSSelectorFromString(selector);
    return [kind respondsToSelector:get] ? ((id (*)(id, SEL))[kind methodForSelector:get])(kind, get) : nil;
}
static BOOL StrataDown(id button) { return [[button valueForKey:@"pressed"] boolValue]; }

static void StrataKeysTick(void) {
    // The keyboard's key numbers are those of USB. StrataKeyboardMap.swift has the same table.
    static NSDictionary<NSString *, NSNumber *> *codes; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableDictionary *table = [@{@"returnOrEnter": @40, @"escape": @41, @"delete": @42, @"tab": @43, @"spacebar": @44, @"minus": @45, @"equals": @46,
            @"openBracket": @47, @"closeBracket": @48, @"backslash": @49, @"semicolon": @51, @"quote": @52, @"grave": @53, @"comma": @54, @"period": @55,
            @"slash": @56, @"capsLock": @57, @"rightArrow": @79, @"leftArrow": @80, @"downArrow": @81, @"upArrow": @82, @"keypadEnter": @88,
            @"leftControl": @224, @"leftShift": @225, @"leftOption": @226, @"leftCommand": @227, @"rightControl": @228, @"rightShift": @229,
            @"rightOption": @230, @"rightCommand": @231} mutableCopy];
        for (int i = 0; i < 26; i++) table[[NSString stringWithFormat:@"%c", 'a' + i]] = @(4 + i);
        for (int i = 0; i < 10; i++) {
            char digit = "1234567890"[i];
            table[[NSString stringWithFormat:@"%c", digit]] = @(30 + i);
            table[[NSString stringWithFormat:@"keypad%c", digit]] = @(89 + i);
        }
        codes = table;
    });
    uint32_t bits = 0;
    id input = [StrataClassValue(@"GCKeyboard", @"coalescedKeyboard") valueForKey:@"keyboardInput"];
    SEL byCode = NSSelectorFromString(@"buttonForKeyCode:");
    if ([input respondsToSelector:byCode]) {
        id (*button)(id, SEL, NSInteger) = (id (*)(id, SEL, NSInteger))[input methodForSelector:byCode];
        for (NSString *name in StrataKeysMap) {
            NSNumber *code = codes[name];
            int bit = StrataKeysMap[name].intValue;
            if (code && bit >= 0 && bit < 16 && StrataDown(button(input, byCode, code.integerValue))) bits |= 1u << bit;
        }
    }
    id mouse = [StrataClassValue(@"GCMouse", @"current") valueForKey:@"mouseInput"];
    if (StrataDown([mouse valueForKey:@"leftButton"])) bits |= 1u << StrataSharedA;
    if (StrataDown([mouse valueForKey:@"rightButton"])) bits |= 1u << StrataSharedB;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (bits) StrataKeysAt = now;
    NSArray *real = StrataOnlyPhysical(StrataClassValue(@"GCController", @"controllers") ?: @[]);
    for (id controller in real) {
        id gamepad = [controller valueForKey:@"extendedGamepad"];
        for (NSString *name in @[@"buttonA", @"buttonB", @"buttonX", @"buttonY", @"leftShoulder", @"rightShoulder"])
            if (StrataDown([gamepad valueForKey:name])) StrataRealPadAt = now;
    }
    BOOL plays = [StrataKeysChoice isEqualToString:@"keyboard"] || !real.count || StrataKeysAt > StrataRealPadAt;
    uint32_t send = plays ? bits : 0;
    if (send == StrataKeysLast) return;
    StrataKeysLast = send;
    if (StrataKeysSecond) {
        if (send) StrataSeatConnect(YES);
        if (StrataSeatTwoOn) StrataSeatApply((StrataSharedInput){send, 0, 0, 0, 0});
    } else {
        StrataKeysPlaying = plays;
        StrataHook();
        StrataSharedConnect(YES);
        StrataSharedApply((StrataSharedInput){send, 0, 0, 0, 0});
    }
}

void StrataStartKeys(NSString *group, NSString *key) {
    // A keyboard that plays games is an iPad's.
    if (!group || UIDevice.currentDevice.userInterfaceIdiom != UIUserInterfaceIdiomPad) return;
    NSUserDefaults *shared = [[NSUserDefaults alloc] initWithSuiteName:group];
    StrataKeysChoice = [shared stringForKey:@"StrataInputChoice"] ?: @"automatic";
    if ([StrataKeysChoice isEqualToString:@"controller"]) return;
    // This game's own keys when it has them, else the keys for all games.
    id own = key ? [shared dictionaryForKey:@"StrataKeyboardGameKeys"][key] : nil;
    NSDictionary *saved = [own isKindOfClass:NSDictionary.class] && [own count] ? own : [shared dictionaryForKey:@"StrataKeyboardKeys"];
    StrataKeysMap = saved.count ? saved : @{@"upArrow": @12, @"downArrow": @13, @"leftArrow": @14, @"rightArrow": @15, @"w": @12, @"s": @13, @"a": @14, @"d": @15,
        @"z": @0, @"j": @0, @"x": @1, @"k": @1, @"c": @2, @"u": @2, @"v": @3, @"i": @3, @"q": @4, @"e": @5, @"tab": @6, @"r": @7, @"returnOrEnter": @10, @"keypadEnter": @10, @"escape": @10, @"delete": @11, @"spacebar": @0};
    StrataKeysSecond = [shared integerForKey:@"StrataKeyboardPlayer"] == 2;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!StrataLoadPads()) return;
        void (^listen)(void) = ^{
            if (StrataKeysTimer) return;
            StrataKeysTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
            dispatch_source_set_timer(StrataKeysTimer, DISPATCH_TIME_NOW, NSEC_PER_SEC / 60, NSEC_PER_MSEC);
            dispatch_source_set_event_handler(StrataKeysTimer, ^{ StrataKeysTick(); });
            dispatch_resume(StrataKeysTimer);
        };
        for (NSString *name in @[@"GCKeyboardDidConnectNotification", @"GCMouseDidConnectNotification"])
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { listen(); }];
        // Nothing runs until there is a keyboard or a mouse.
        if (StrataClassValue(@"GCKeyboard", @"coalescedKeyboard") || StrataClassValue(@"GCMouse", @"current")) listen();
    });
}

// MARK: Co-op inside Omni. A game that needs Extra memory runs in Omni's own process, so Omni's own listener is gone
// while it runs: the game listens instead, in the same way (see StrataPadLink.swift), and is player two.
static nw_listener_t StrataCoopListener;
static nw_connection_t StrataCoopLink;
static NSUserDefaults *StrataCoopShared;
static CFAbsoluteTime StrataCoopHeard;
static dispatch_source_t StrataCoopTimer;

static void StrataCoopSend(nw_connection_t link, uint8_t byte) {
    dispatch_data_t data = dispatch_data_create(&byte, 1, dispatch_get_main_queue(), DISPATCH_DATA_DESTRUCTOR_DEFAULT);
    nw_connection_send(link, data, NW_CONNECTION_DEFAULT_MESSAGE_CONTEXT, false, ^(nw_error_t error) {});
}
static void StrataCoopRead(nw_connection_t link, uint32_t count, void (^then)(NSData *data)) {
    nw_connection_receive(link, count, count, ^(dispatch_data_t content, nw_content_context_t context, bool done, nw_error_t error) {
        NSData *data = content ? [(NSData *)content copy] : nil;
        then(!error && data.length == count ? data : nil);
    });
}
static void StrataCoopEnd(void) {
    if (!StrataCoopLink) return;
    nw_connection_cancel(StrataCoopLink);
    StrataCoopLink = nil;
    if (StrataCoopTimer) { dispatch_source_cancel(StrataCoopTimer); StrataCoopTimer = nil; }
    StrataSeatApply((StrataSharedInput){0});
    StrataSeatConnect(NO);
}
static void StrataCoopFrames(nw_connection_t link) {
    StrataCoopRead(link, 8, ^(NSData *data) {
        if (link != StrataCoopLink) return;
        if (!data) { StrataCoopEnd(); return; }
        const uint8_t *bytes = data.bytes;
        uint32_t buttons = bytes[0] | ((uint32_t)bytes[1] << 8) | ((uint32_t)bytes[2] << 16) | ((uint32_t)bytes[3] << 24);
        StrataCoopHeard = CFAbsoluteTimeGetCurrent();
        StrataSeatApply((StrataSharedInput){buttons, (int8_t)bytes[4], (int8_t)bytes[5], (int8_t)bytes[6], (int8_t)bytes[7]});
        StrataCoopFrames(link);
    });
}
static NSArray *StrataCoopTrusted(void) {
    NSData *data = [StrataCoopShared dataForKey:@"StrataPadTrusted"];
    id all = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    return [all isKindOfClass:NSArray.class] ? all : @[];
}
static void StrataCoopAccept(nw_connection_t link, NSString *token, NSString *name) {
    if (!StrataLoadPads()) { nw_connection_cancel(link); return; }
    StrataCoopEnd();
    StrataCoopLink = link;
    NSArray *trusted = StrataCoopTrusted();
    if (![[trusted valueForKey:@"id"] containsObject:token]) {
        NSArray *more = [trusted arrayByAddingObject:@{@"id": token, @"name": name, @"added": @(NSDate.date.timeIntervalSinceReferenceDate)}];
        NSData *data = [NSJSONSerialization dataWithJSONObject:more options:0 error:nil];
        if (data) [StrataCoopShared setObject:data forKey:@"StrataPadTrusted"];
    }
    StrataCoopSend(link, 1);
    StrataCoopHeard = CFAbsoluteTimeGetCurrent();
    StrataSeatConnect(YES);
    __block int beats = 0;
    StrataCoopTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(StrataCoopTimer, DISPATCH_TIME_NOW, NSEC_PER_SEC / 4, NSEC_PER_SEC / 20);
    dispatch_source_set_event_handler(StrataCoopTimer, ^{
        CFAbsoluteTime quiet = CFAbsoluteTimeGetCurrent() - StrataCoopHeard;
        if (quiet > 6) { StrataCoopEnd(); return; }
        if (quiet > 1) StrataSeatApply((StrataSharedInput){0});
        if (++beats % 4 == 0 && StrataCoopLink) StrataCoopSend(StrataCoopLink, 2);
    });
    dispatch_resume(StrataCoopTimer);
    StrataCoopFrames(link);
}
static void StrataCoopArrived(nw_connection_t link) {
    nw_connection_set_queue(link, dispatch_get_main_queue());
    nw_connection_start(link);
    StrataCoopRead(link, 20, ^(NSData *hello) {
        if (!hello) { nw_connection_cancel(link); return; }
        const uint8_t *bytes = hello.bytes;
        NSString *code = [[NSString alloc] initWithBytes:bytes length:4 encoding:NSASCIIStringEncoding];
        NSMutableString *token = [NSMutableString new];
        for (int i = 4; i < 20; i++) [token appendFormat:@"%02x", bytes[i]];
        BOOL known = [[StrataCoopTrusted() valueForKey:@"id"] containsObject:token];
        if (!known && ![code isEqualToString:[StrataCoopShared stringForKey:@"StrataPadHostCode"]]) {
            StrataCoopSend(link, 0);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ nw_connection_cancel(link); });
            return;
        }
        StrataCoopRead(link, 1, ^(NSData *length) {
            uint8_t count = length ? *(const uint8_t *)length.bytes : 0;
            if (!count) { if (length) StrataCoopAccept(link, token, @"Controller"); else nw_connection_cancel(link); return; }
            StrataCoopRead(link, count, ^(NSData *name) {
                NSString *text = name ? [[NSString alloc] initWithData:name encoding:NSUTF8StringEncoding] : nil;
                StrataCoopAccept(link, token, text.length ? text : @"Controller");
            });
        });
    });
}
void StrataStartCoop(NSString *group) {
    if (!group) return;
    StrataCoopShared = [[NSUserDefaults alloc] initWithSuiteName:group];
    // Only for someone who uses it: the switch is on, or a phone was paired before.
    if (![StrataCoopShared boolForKey:@"StrataPadHostOn"] && !StrataCoopTrusted().count) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (StrataCoopListener) return;
        nw_parameters_t parameters = nw_parameters_create_secure_tcp(NW_PARAMETERS_DISABLE_PROTOCOL, NW_PARAMETERS_DEFAULT_CONFIGURATION);
        nw_parameters_set_include_peer_to_peer(parameters, true);
        StrataCoopListener = nw_listener_create(parameters);
        if (!StrataCoopListener) return;
        nw_listener_set_advertise_descriptor(StrataCoopListener, nw_advertise_descriptor_create_bonjour_service(NULL, "_omnipad._tcp", NULL));
        nw_listener_set_queue(StrataCoopListener, dispatch_get_main_queue());
        nw_listener_set_new_connection_handler(StrataCoopListener, ^(nw_connection_t link) { StrataCoopArrived(link); });
        nw_listener_start(StrataCoopListener);
    });
}
