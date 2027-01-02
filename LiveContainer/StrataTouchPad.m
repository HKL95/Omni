#import "StrataTouchPad.h"
#import "StrataPadFit.h"
#import "StrataSharedPad.h"
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <Network/Network.h>
#import <dlfcn.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <CoreMotion/CoreMotion.h>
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
/// Set in a game that runs beside Omni, which speaks to it through this file.
static NSString *StrataSharedFile;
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
/// A button's outline, a stick's style and the share of its middle; `whole`: the picture covers the whole stick.
@property(nonatomic) NSString *outline, *stickLook;
/// Pictures for the D-pad's arrows (up, down, left, right), with NSNull where there is none.
@property(nonatomic) NSArray *armPictures;
/// A partner's picture drawn the other way round.
@property(nonatomic) BOOL mirrored;
@property(nonatomic) CGFloat knobShare;
@property(nonatomic) BOOL whole;
@property(nonatomic) UIImageView *base;
@property(nonatomic) CAShapeLayer *hairs;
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
- (instancetype)initWithName:(NSString *)name style:(NSString *)style colors:(BOOL)colors picture:(UIImage *)picture label:(NSString *)label cross:(NSString *)cross
                     outline:(NSString *)outline hue:(NSString *)hue stick:(NSString *)stick knob:(CGFloat)knob whole:(BOOL)whole arms:(NSArray *)armPictures mirrored:(BOOL)mirrored {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    self.armPictures = armPictures; self.mirrored = mirrored;
    self.name = name;
    self.kind = [name hasSuffix:@"Stick"] ? StrataPartStick : [name isEqualToString:@"dpad"] ? StrataPartDpad : StrataPartButton;
    self.userInteractionEnabled = NO;
    self.picture = picture;
    NSDictionary *hues = @{@"white": UIColor.whiteColor, @"black": UIColor.blackColor, @"red": UIColor.systemRedColor, @"orange": UIColor.systemOrangeColor, @"yellow": UIColor.systemYellowColor,
                           @"green": UIColor.systemGreenColor, @"blue": UIColor.systemBlueColor, @"purple": UIColor.systemPurpleColor, @"pink": UIColor.systemPinkColor};
    self.tint = hues[hue ?: @""] ?: (colors ? StrataTint(name, style) : UIColor.whiteColor);
    self.cross = cross;
    self.outline = outline; self.stickLook = stick ?: @"classic"; self.knobShare = knob; self.whole = whole && picture && self.kind == StrataPartStick;
    UIView *content;
    if (self.kind == StrataPartDpad && !picture) {
        content = [UIView new];
        if ([cross isEqualToString:@"cross"]) { self.plus = [CAShapeLayer layer]; [content.layer addSublayer:self.plus]; }
    } else if (picture && !self.whole) {
        // On a stick, the picture is its top.
        UIImageView *image = [[UIImageView alloc] initWithImage:picture];
        image.contentMode = UIViewContentModeScaleAspectFill; image.clipsToBounds = YES;
        if (self.mirrored) image.layer.transform = CATransform3DMakeScale(-1, 1, 1);
        content = image;
    } else if (self.kind == StrataPartStick) {
        content = [UIView new];
        content.backgroundColor = [UIColor colorWithWhite:1 alpha:self.whole ? 0.4 : 0.7];
        if (self.whole) {
            self.base = [[UIImageView alloc] initWithImage:picture];
            self.base.contentMode = UIViewContentModeScaleAspectFill; self.base.clipsToBounds = YES;
            [self addSubview:self.base];
        } else if ([self.stickLook isEqualToString:@"cross"]) {
            self.hairs = [CAShapeLayer layer];
            self.hairs.strokeColor = [self.tint colorWithAlphaComponent:0.5].CGColor; self.hairs.lineWidth = 1.5;
            [self.layer addSublayer:self.hairs];
        }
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
                // The arrow's own picture, or the "up" one turned its way.
                NSUInteger at = arms.count;
                id own = self.armPictures.count == 4 ? self.armPictures[at] : NSNull.null, up = self.armPictures.count == 4 ? self.armPictures[0] : NSNull.null;
                UIImage *image = [own isKindOfClass:UIImage.class] ? own : [up isKindOfClass:UIImage.class] ? up : nil;
                UIImageView *arrow = [[UIImageView alloc] initWithImage:image ?: [UIImage systemImageNamed:symbol]];
                arrow.contentMode = image ? UIViewContentModeScaleAspectFill : UIViewContentModeScaleAspectFit; arrow.tintColor = UIColor.whiteColor;
                arrow.tag = image ? 1 : 0;
                if (image && ![own isKindOfClass:UIImage.class]) { static const CGFloat turns[4] = {0, M_PI, -M_PI_2, M_PI_2}; arrow.transform = CGAffineTransformMakeRotation(turns[at]); }
                arrow.clipsToBounds = YES;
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
    if (self.kind == StrataPartStick) {
        NSString *look = self.whole ? @"whole" : self.stickLook;
        CGFloat edge = 1.5;
        UIColor *fill = [UIColor colorWithWhite:0 alpha:0.45], *line = [self.tint colorWithAlphaComponent:0.75];
        if ([look isEqualToString:@"whole"] || [look isEqualToString:@"knob"]) { fill = nil; edge = 0; }
        else if ([look isEqualToString:@"ring"]) { fill = nil; edge = self.bounds.size.width * 0.045; }
        else if ([look isEqualToString:@"cross"]) fill = [UIColor colorWithWhite:0 alpha:0.25];
        else if ([look isEqualToString:@"dish"]) { fill = [self.tint colorWithAlphaComponent:0.22]; line = [self.tint colorWithAlphaComponent:0.5]; }
        if (self.lit) fill = [UIColor colorWithWhite:1 alpha:0.35];
        self.backgroundColor = fill;
        self.layer.borderColor = (self.chosen ? UIColor.systemYellowColor : line).CGColor;
        self.layer.borderWidth = self.chosen ? 3 : edge;
        return;
    }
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
    CGFloat least = MIN(size.width, size.height);
    self.layer.cornerRadius = self.kind != StrataPartButton ? least / 2 : [self.outline isEqualToString:@"rounded"] ? least * 0.3 : [self.outline isEqualToString:@"square"] ? least * 0.1 : least / 2;
    if (self.kind == StrataPartDpad) {
        CGFloat side = size.width; BOOL apart = [self.cross isEqualToString:@"separate"], round = [self.cross isEqualToString:@"round"];
        self.knob.frame = self.bounds; self.knob.layer.cornerRadius = self.picture ? self.layer.cornerRadius : 0;
        static const CGFloat ways[4][2] = {{0, -1}, {0, 1}, {-1, 0}, {1, 0}};
        for (NSUInteger i = 0; i < self.arms.count; i++) {
            UIView *arm = self.arms[i];
            CGFloat away = side * (round ? 0.3 : 0.33), wide = side * (apart ? 0.36 : round ? 0.3 : 0.34);
            arm.bounds = CGRectMake(0, 0, wide, wide); arm.center = CGPointMake(side / 2 + ways[i][0] * away, side / 2 + ways[i][1] * away);
            arm.layer.cornerRadius = apart || round || self.picture ? wide / 2 : side * 0.06;
            // Bounds and centre, since a turned arrow has no meaningful frame.
            UIView *arrow = arm.subviews.firstObject;
            CGFloat shown = arrow.tag ? wide : wide * 0.44;
            arrow.bounds = CGRectMake(0, 0, shown, shown); arrow.center = CGPointMake(wide / 2, wide / 2);
            arrow.layer.cornerRadius = arrow.tag ? wide / 2 : 0;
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
    else if (self.kind == StrataPartStick) {
        self.knob.layer.cornerRadius = size.width * self.knobShare / 2;
        if (self.picture && !self.whole) self.knob.clipsToBounds = YES;
        self.base.frame = self.bounds; self.base.layer.cornerRadius = size.width / 2;
        if (self.hairs) {
            UIBezierPath *path = [UIBezierPath bezierPath];
            [path moveToPoint:CGPointMake(size.width * 0.07, size.height / 2)]; [path addLineToPoint:CGPointMake(size.width * 0.93, size.height / 2)];
            [path moveToPoint:CGPointMake(size.width / 2, size.height * 0.07)]; [path addLineToPoint:CGPointMake(size.width / 2, size.height * 0.93)];
            self.hairs.path = path.CGPath;
        }
        [self paint];
        [self push:CGPointZero];
    }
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
    self.knob.bounds = CGRectMake(0, 0, side * self.knobShare, side * self.knobShare);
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
@property(nonatomic) UIImpactFeedbackGenerator *tap;
@property(nonatomic) BOOL away;
/// Stands in for Omni's floating controller: its handle is the water drop, and a tap shows or hides the buttons.
@property(nonatomic) BOOL drop;
/// Which way it was built for: each way has its own look.
@property(nonatomic) NSString *built;
/// Buttons whose steps are playing.
@property(nonatomic) NSMutableDictionary<NSString *, NSNumber *> *running;
/// Buttons that stay down until the next press, and those that repeat while held.
@property(nonatomic) NSMutableSet<NSString *> *stuck, *firing;
@property(nonatomic) NSTimer *turbo;
/// When each macro button went down.
@property(nonatomic) NSMutableDictionary<NSString *, NSDate *> *macroDown;
/// Gyro aim: what tilting adds to the right stick, and what the thumb holds it at.
@property(nonatomic) CMMotionManager *motion;
@property(nonatomic) CGPoint tilt, thumb;
@property(nonatomic) BOOL beat;
/// Where a stick stands while a thumb holds it, when it starts under the thumb.
@property(nonatomic) NSMutableDictionary<NSString *, NSValue *> *moved;
/// When the file was last read or written here.
@property(nonatomic) NSDate *stamp;
@property(nonatomic) NSDate *touched;
@property(nonatomic) BOOL idle;
/// How the controller fits the game's window now, and where its uppermost button is.
@property(nonatomic) StrataPadFit fit;
@property(nonatomic) double highest;
/// The game's own view, while it stands above the controller.
@property(nonatomic, weak) UIView *raised;
@property(nonatomic) UIView *ground;
- (void)placeGame;
- (void)measure;
@end

// MARK: - Macro buttons: record what is played, then play it again

static void StrataSharedConnect(BOOL on);
static BOOL StrataLoadPads(void);
static NSUserDefaults *StrataMacroStore;
static NSString *StrataMacroGame;
/// The slot being recorded or played, 0 to 5; -1 for none.
static int StrataMacroRecording = -1, StrataMacroPlaying = -1;
static NSMutableArray<NSArray<NSNumber *> *> *StrataMacroTape;
static NSDictionary *StrataMacroSlot;
static CFAbsoluteTime StrataMacroBegan;
static NSUInteger StrataMacroAt;
static StrataSharedInput StrataMacroNow;
static dispatch_source_t StrataMacroTimer;
static UIButton *StrataMacroPill, *StrataMacroCover;
static CGFloat StrataMacroBright = -1;
static BOOL StrataMacroWasIdleOff;

static NSArray<NSString *> *StrataMacroButtons(void) { return @[@"a", @"b", @"x", @"y", @"l1", @"r1", @"l2", @"r2", @"l3", @"r3", @"menu", @"options"]; }
/// What is held now: on Omni's controller (touch and keyboard play through it) and on real ones.
static StrataSharedInput StrataMacroSample(void) {
    StrataSharedInput out = {0, 0, 0, 0, 0};
    NSMutableArray *pads = [NSMutableArray array];
    if (StrataPadController) [pads addObject:StrataPadController];
    NSArray *all = ((NSArray *(*)(id, SEL))objc_msgSend)(NSClassFromString(@"GCController"), @selector(controllers));
    [pads addObjectsFromArray:StrataOnlyPhysical(all ?: @[])];
    NSArray *real = @[@"buttonA", @"buttonB", @"buttonX", @"buttonY", @"leftShoulder", @"rightShoulder", @"leftTrigger", @"rightTrigger", @"leftThumbstickButton", @"rightThumbstickButton", @"buttonMenu", @"buttonOptions"];
    double ways[4] = {0, 0, 0, 0};
    for (id controller in pads) {
        id gamepad = [controller valueForKey:@"extendedGamepad"];
        if (!gamepad) continue;
        for (NSUInteger i = 0; i < 12; i++) {
            id key = controller == (id)StrataPadController ? (id)StrataKeyNamed(StrataMacroButtons()[i]) : [gamepad respondsToSelector:NSSelectorFromString(real[i])] ? [gamepad valueForKey:real[i]] : nil;
            if ([[key valueForKey:@"pressed"] boolValue]) out.buttons |= 1u << i;
        }
        NSArray *arrows = @[@"up", @"down", @"left", @"right"];
        for (NSUInteger i = 0; i < 4; i++) if ([[gamepad valueForKeyPath:[NSString stringWithFormat:@"dpad.%@.pressed", arrows[i]]] boolValue]) out.buttons |= 1u << (12 + i);
        NSArray *axes = @[@"leftThumbstick.xAxis.value", @"leftThumbstick.yAxis.value", @"rightThumbstick.xAxis.value", @"rightThumbstick.yAxis.value"];
        for (NSUInteger i = 0; i < 4; i++) {
            double value = [[gamepad valueForKeyPath:axes[i]] doubleValue] * (i % 2 ? -1 : 1);
            if (fabs(value) > fabs(ways[i]) && fabs(value) > 0.08) ways[i] = value;
        }
    }
    out.lx = (int8_t)(ways[0] * 127); out.ly = (int8_t)(ways[1] * 127); out.rx = (int8_t)(ways[2] * 127); out.ry = (int8_t)(ways[3] * 127);
    return out;
}
static void StrataMacroApply(StrataSharedInput next) {
    uint32_t changed = next.buttons ^ StrataMacroNow.buttons;
    for (NSUInteger i = 0; i < 12; i++) if (changed & (1u << i)) StrataSendKey(StrataKeyNamed(StrataMacroButtons()[i]), (next.buttons & (1u << i)) != 0);
    id<StrataTouchGamepad> pad = StrataPadController.extendedGamepad;
    if (changed & (0xFu << 12)) StrataSendWay(pad.dpad, CGPointMake((int)((next.buttons >> 15) & 1) - (int)((next.buttons >> 14) & 1), (int)((next.buttons >> 13) & 1) - (int)((next.buttons >> 12) & 1)));
    if (next.lx != StrataMacroNow.lx || next.ly != StrataMacroNow.ly) StrataSendWay(pad.leftThumbstick, CGPointMake(next.lx / 127.0, next.ly / 127.0));
    if (next.rx != StrataMacroNow.rx || next.ry != StrataMacroNow.ry) StrataSendWay(pad.rightThumbstick, CGPointMake(next.rx / 127.0, next.ry / 127.0));
    StrataMacroNow = next;
}
static UIWindow *StrataMacroWindow(void) {
    for (UIWindow *window in UIApplication.sharedApplication.windows) if (window.isKeyWindow) return window;
    return UIApplication.sharedApplication.windows.firstObject;
}
/// Takes away the dark cover and puts the brightness back. The macro goes on.
static void StrataMacroLight(void) {
    [StrataMacroCover removeFromSuperview]; StrataMacroCover = nil;
    if (StrataMacroBright >= 0) { UIScreen.mainScreen.brightness = StrataMacroBright; StrataMacroBright = -1; }
}
static void StrataMacroStop(void);
static void StrataMacroShow(NSString *text) {
    [StrataMacroPill removeFromSuperview]; StrataMacroPill = nil;
    UIWindow *window = StrataMacroWindow();
    if (!text || !window) return;
    UIButton *pill = [UIButton buttonWithType:UIButtonTypeSystem primaryAction:[UIAction actionWithHandler:^(UIAction *action) { StrataMacroStop(); }]];
    [pill setTitle:text forState:UIControlStateNormal];
    pill.tintColor = UIColor.whiteColor;
    pill.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightBold];
    pill.backgroundColor = StrataMacroRecording >= 0 ? [UIColor colorWithRed:0.8 green:0.1 blue:0.1 alpha:0.85] : [UIColor colorWithWhite:0 alpha:0.7];
    pill.layer.cornerRadius = 15;
    CGFloat width = [pill sizeThatFits:CGSizeMake(320, 30)].width + 28;
    pill.frame = CGRectMake((window.bounds.size.width - width) / 2, MAX(6, window.safeAreaInsets.top), width, 30);
    pill.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleBottomMargin;
    [window addSubview:pill];
    StrataMacroPill = pill;
}
static void StrataMacroSave(NSString *name, NSDictionary *slot) {
    NSMutableDictionary *games = [([StrataMacroStore dictionaryForKey:@"StrataMacroSlots"] ?: @{}) mutableCopy];
    NSMutableDictionary *slots = [([games[StrataMacroGame] isKindOfClass:NSDictionary.class] ? games[StrataMacroGame] : @{}) mutableCopy];
    slots[name] = slot;
    games[StrataMacroGame] = slots;
    [StrataMacroStore setObject:games forKey:@"StrataMacroSlots"];
}
static NSDictionary *StrataMacroLoad(NSString *name) {
    id games = [StrataMacroStore dictionaryForKey:@"StrataMacroSlots"][StrataMacroGame];
    id slot = [games isKindOfClass:NSDictionary.class] ? games[name] : nil;
    return [slot isKindOfClass:NSDictionary.class] ? slot : @{};
}
static void StrataMacroStop(void) {
    if (StrataMacroTimer) { dispatch_source_cancel(StrataMacroTimer); StrataMacroTimer = nil; }
    if (StrataMacroRecording >= 0 && StrataMacroTape.count > 1) {
        NSString *name = [NSString stringWithFormat:@"m%d", StrataMacroRecording + 1];
        NSMutableDictionary *slot = [StrataMacroLoad(name) mutableCopy];
        slot[@"frames"] = [StrataMacroTape copy];
        slot[@"length"] = @((NSInteger)((CFAbsoluteTimeGetCurrent() - StrataMacroBegan) * 1000));
        StrataMacroSave(name, slot);
    }
    if (StrataMacroPlaying >= 0) {
        StrataMacroApply((StrataSharedInput){0, 0, 0, 0, 0});
        UIApplication.sharedApplication.idleTimerDisabled = StrataMacroWasIdleOff;
    }
    StrataMacroRecording = StrataMacroPlaying = -1;
    StrataMacroTape = nil;
    StrataMacroLight();
    StrataMacroShow(nil);
}
static void StrataMacroTick(void) {
    double passed = (CFAbsoluteTimeGetCurrent() - StrataMacroBegan) * 1000;
    if (StrataMacroRecording >= 0) {
        StrataSharedInput now = StrataMacroSample();
        NSArray *last = StrataMacroTape.lastObject;
        if (!last || [last[1] unsignedIntValue] != now.buttons || [last[2] intValue] != now.lx || [last[3] intValue] != now.ly || [last[4] intValue] != now.rx || [last[5] intValue] != now.ry)
            [StrataMacroTape addObject:@[@((NSInteger)passed), @(now.buttons), @(now.lx), @(now.ly), @(now.rx), @(now.ry)]];
        // Ten minutes is plenty, and keeps the saved settings small.
        if (passed > 600000 || StrataMacroTape.count > 20000) StrataMacroStop();
        return;
    }
    NSArray *frames = [StrataMacroSlot[@"frames"] isKindOfClass:NSArray.class] ? StrataMacroSlot[@"frames"] : @[];
    while (StrataMacroAt < frames.count) {
        NSArray *frame = frames[StrataMacroAt];
        if (![frame isKindOfClass:NSArray.class] || frame.count < 6) { StrataMacroAt++; continue; }
        if ([frame[0] doubleValue] > passed) break;
        StrataMacroApply((StrataSharedInput){[frame[1] unsignedIntValue] & 0xffff, (int8_t)[frame[2] intValue], (int8_t)[frame[3] intValue], (int8_t)[frame[4] intValue], (int8_t)[frame[5] intValue]});
        StrataMacroAt++;
    }
    double length = [StrataMacroSlot[@"length"] doubleValue];
    if (StrataMacroAt < frames.count || passed < length) return;
    StrataMacroApply((StrataSharedInput){0, 0, 0, 0, 0});
    if (StrataMacroSlot[@"loop"] && ![StrataMacroSlot[@"loop"] boolValue]) { StrataMacroStop(); return; }
    double delay = StrataMacroSlot[@"delay"] ? MIN(3600, MAX(0, [StrataMacroSlot[@"delay"] doubleValue])) : 0.5;
    if (passed >= length + delay * 1000 + 20) { StrataMacroBegan = CFAbsoluteTimeGetCurrent(); StrataMacroAt = 0; }
}
static void StrataMacroRun(void) {
    StrataMacroBegan = CFAbsoluteTimeGetCurrent();
    StrataMacroAt = 0;
    StrataMacroTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(StrataMacroTimer, DISPATCH_TIME_NOW, NSEC_PER_SEC / 60, NSEC_PER_MSEC);
    dispatch_source_set_event_handler(StrataMacroTimer, ^{ StrataMacroTick(); });
    dispatch_resume(StrataMacroTimer);
}
static void StrataMacroRecord(int slot) {
    StrataMacroStop();
    if (!StrataMacroStore) return;
    StrataMacroRecording = slot;
    StrataMacroTape = [NSMutableArray array];
    StrataMacroShow([NSString stringWithFormat:@"● Recording M%d · tap to stop", slot + 1]);
    StrataMacroRun();
}
/// A macro button or its key: records an empty slot, plays a filled one, and stops whichever is running.
static void StrataMacroPressed(int slot) {
    if (!StrataMacroStore || slot < 0 || slot > 5) return;
    // The key can arrive both from Omni and from the game's own reading of it.
    static CFAbsoluteTime last; static int lastSlot = -1;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (slot == lastSlot && now - last < 0.25) return;
    last = now; lastSlot = slot;
    if (StrataMacroRecording == slot || StrataMacroPlaying == slot) { StrataMacroStop(); return; }
    if (StrataMacroRecording >= 0) return;
    StrataMacroStop();
    NSDictionary *saved = StrataMacroLoad([NSString stringWithFormat:@"m%d", slot + 1]);
    if (![saved[@"frames"] isKindOfClass:NSArray.class] || ![saved[@"frames"] count]) { StrataMacroRecord(slot); return; }
    if (!StrataLoadPads() || !StrataMakePad()) return;
    StrataKeysPlaying = YES;
    StrataSharedConnect(YES);
    StrataMacroSlot = saved;
    StrataMacroPlaying = slot;
    StrataMacroNow = (StrataSharedInput){0, 0, 0, 0, 0};
    StrataMacroWasIdleOff = UIApplication.sharedApplication.idleTimerDisabled;
    UIApplication.sharedApplication.idleTimerDisabled = YES;
    BOOL loops = !saved[@"loop"] || [saved[@"loop"] boolValue];
    int screen = [saved[@"screen"] intValue];
    UIWindow *window = StrataMacroWindow();
    if (loops && screen > 0 && window) {
        // An iPhone can't sleep while a game runs, so its screen is darkened instead. A touch lights it again.
        UIButton *cover = [UIButton buttonWithType:UIButtonTypeCustom primaryAction:[UIAction actionWithHandler:^(UIAction *action) { StrataMacroLight(); }]];
        cover.frame = window.bounds;
        cover.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        cover.backgroundColor = [UIColor colorWithWhite:0 alpha:screen > 1 ? 1 : 0.7];
        [window addSubview:cover];
        StrataMacroCover = cover;
        StrataMacroBright = UIScreen.mainScreen.brightness;
        UIScreen.mainScreen.brightness = screen > 1 ? 0 : MIN(StrataMacroBright, 0.15);
    }
    StrataMacroShow([NSString stringWithFormat:@"▶ M%d%@ · tap to stop", slot + 1, loops ? @" repeating" : @""]);
    StrataMacroRun();
}
void StrataMacroSetup(NSString *group, NSString *key) {
    if (!group || !key || StrataMacroStore) return;
    StrataMacroStore = [[NSUserDefaults alloc] initWithSuiteName:group];
    StrataMacroGame = [key copy];
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { StrataMacroStop(); }];
}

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
    self.stuck = [NSMutableSet set]; self.firing = [NSMutableSet set]; self.running = [NSMutableDictionary dictionary];
    self.moved = [NSMutableDictionary dictionary]; self.touched = [NSDate date]; self.stamp = self.fileDate;
    [self build];
    self.handle = [self button:@"ellipsis" title:@"Edit the on-screen controller" action:@selector(handleTapped)];
    [self.handle addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleHeld:)]];
    self.handle.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35]; self.handle.layer.cornerRadius = 13; self.handle.alpha = 0.5;
    [self addSubview:self.handle];
    return self;
}
- (void)build {
    for (UIView *part in self.parts.allValues) [part removeFromSuperview];
    NSMutableDictionary *parts = [NSMutableDictionary dictionary];
    self.built = self.side;
    NSString *cross = [@[@"round", @"separate"] containsObject:[self look:@"cross"] ?: @""] ? [self look:@"cross"] : @"cross";
    for (NSString *name in @[@"leftStick", @"rightStick", @"dpad", @"a", @"b", @"x", @"y", @"l1", @"r1", @"l2", @"r2", @"l3", @"r3", @"menu", @"options", @"m1", @"m2", @"m3", @"m4", @"m5", @"m6"]) {
        NSDictionary *pictures = [self.settings[@"pictures"] isKindOfClass:NSDictionary.class] ? self.settings[@"pictures"] : nil;
        NSString *picture = [pictures[name] isKindOfClass:NSString.class] ? [pictures[name] lastPathComponent] : nil;
        UIImage *image = picture ? [UIImage imageWithContentsOfFile:[[self.file URLByDeletingLastPathComponent] URLByAppendingPathComponent:[@"Pictures/" stringByAppendingString:picture]].path] : nil;
        NSDictionary *knobs = [self.settings[@"knobs"] isKindOfClass:NSDictionary.class] ? self.settings[@"knobs"] : nil;
        NSString *stick = [self text:@"sticks" for:name];
        NSArray *covered = [self.settings[@"wholePicture"] isKindOfClass:NSArray.class] ? self.settings[@"wholePicture"] : nil;
        double knob = knobs[name] ? MIN(0.8, MAX(0.25, StrataNumber(knobs, name, 0.44))) : [stick isEqualToString:@"knob"] ? 0.6 : 0.44;
        NSMutableArray *armPictures = nil;
        if ([name isEqualToString:@"dpad"] && [self.settings[@"arms"] isKindOfClass:NSDictionary.class] && [self.settings[@"arms"] count]) {
            armPictures = [NSMutableArray array];
            for (int i = 0; i < 4; i++) {
                id file = self.settings[@"arms"][[NSString stringWithFormat:@"%d", i]];
                UIImage *arm = [file isKindOfClass:NSString.class] ? [UIImage imageWithContentsOfFile:[[self.file URLByDeletingLastPathComponent] URLByAppendingPathComponent:[@"Pictures/" stringByAppendingString:[file lastPathComponent]]].path] : nil;
                [armPictures addObject:arm ?: NSNull.null];
            }
        }
        NSArray *flipped = [self.settings[@"flipped"] isKindOfClass:NSArray.class] ? self.settings[@"flipped"] : nil;
        parts[name] = [[StrataPadPart alloc] initWithName:name style:self.style colors:[[self look:@"colors"] boolValue] picture:image label:[self text:@"labels" for:name] cross:cross
                                                  outline:[self text:@"outlines" for:name] hue:[self text:@"hues" for:name] stick:stick knob:knob whole:[covered containsObject:name] arms:armPictures mirrored:[flipped containsObject:name]];
        [self addSubview:parts[name]];
    }
    self.parts = parts;
    if (self.handle) [self bringSubviewToFront:self.handle];
}
- (NSDate *)fileDate { return [NSFileManager.defaultManager attributesOfItemAtPath:self.file.path error:nil].fileModificationDate; }
/// Opacity, style, colours and D-pad shape: held upright they may be its own.
- (id)look:(NSString *)name {
    NSDictionary *tall = [self.side isEqualToString:@"portrait"] && [self.settings[@"tall"] isKindOfClass:NSDictionary.class] ? self.settings[@"tall"] : nil;
    return tall[name] ?: self.settings[name];
}
- (BOOL)yes:(NSString *)name other:(BOOL)other { id value = self.settings[name]; return [value isKindOfClass:NSNumber.class] ? [value boolValue] : other; }
/// Takes over what was changed in Omni while the game stayed open. Says whether anything did.
- (BOOL)refresh {
    if (self.holding.count) return NO;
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
    [self watchTilt];
    BOOL idle = [self yes:@"fades" other:NO] && !self.holding.count && -self.touched.timeIntervalSinceNow > 3;
    if (idle == self.idle) return;
    self.idle = idle;
    [UIView animateWithDuration:0.4 delay:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ [self setNeedsLayout]; [self layoutIfNeeded]; } completion:nil];
}
- (void)wake { [self watchTilt]; self.touched = [NSDate date]; if (self.idle) { self.idle = NO; [self setNeedsLayout]; } }
- (UIButton *)button:(NSString *)symbol title:(NSString *)title action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setImage:[UIImage systemImageNamed:symbol] forState:UIControlStateNormal];
    button.tintColor = UIColor.whiteColor; button.accessibilityLabel = title;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (NSString *)style { id style = [self look:@"style"]; return [style isKindOfClass:NSString.class] ? style : @"plain"; }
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
    if (name.length == 2 && [name hasPrefix:@"m"]) return CGSizeMake(46, 46);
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
    {
        double highest = 1;
        for (NSString *name in self.parts) {
            NSDictionary *place = [self place:name];
            if (!place || [place[@"hidden"] boolValue]) continue;
            highest = MIN(highest, StrataNumber(place, @"y", 0.5) - [self sizeOf:name].height * StrataNumber(place, @"scale", 1) / 2 / MAX(1, longer));
        }
        self.highest = highest;
    }
    self.fit = StrataPadFitMake(self.bounds.size.width, self.bounds.size.height, shorter, longer, self.highest, self.window.safeAreaInsets.top,
                                StrataPlaysWide() && [self yes:@"apart" other:YES] && !self.away && !self.hidden);
}
/// A button's own width and height against the usual, and circle or square made even. The same as StrataPadLayout.size.
- (CGSize)sizeOf:(NSString *)name {
    CGSize usual = StrataPartSize(name);
    if ([name hasSuffix:@"Stick"] || [name isEqualToString:@"dpad"]) return usual;
    double (^stretch)(NSString *) = ^double(NSString *key) {
        NSDictionary *map = [self.settings[key] isKindOfClass:NSDictionary.class] ? self.settings[key] : nil;
        return map[name] ? MIN(2, MAX(0.6, StrataNumber(map, name, 1))) : 1;
    };
    CGSize size = CGSizeMake(usual.width * stretch(@"widths"), usual.height * stretch(@"heights"));
    NSString *outline = [self text:@"outlines" for:name];
    if ([outline isEqualToString:@"circle"] || [outline isEqualToString:@"square"]) size.width = size.height = MIN(usual.width, usual.height) * stretch(@"widths");
    return size;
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
    if (![self.built isEqualToString:self.side]) { [self releaseAll]; [self build]; }
    [self measure];
    [self placeGame];
    StrataPadFit fit = self.fit;
    CGFloat opacity = MIN(1, MAX(0.15, ([[self look:@"opacity"] isKindOfClass:NSNumber.class] ? [[self look:@"opacity"] doubleValue] : 0.55)));
    CGRect room = self.bounds;
    UIEdgeInsets safe = self.window.safeAreaInsets;
    [self.parts enumerateKeysAndObjectsUsingBlock:^(NSString *name, StrataPadPart *part, BOOL *stop) {
        NSDictionary *place = [self place:name];
        BOOL hidden = !place || [place[@"hidden"] boolValue];
        part.hidden = hidden || self.away;
        NSDictionary *alphas = [self.settings[@"alphas"] isKindOfClass:NSDictionary.class] ? self.settings[@"alphas"] : nil;
        part.alpha = (self.idle ? opacity * 0.25 : opacity) * (alphas[name] ? MIN(1, MAX(0.15, StrataNumber(alphas, name, 1))) : 1);
        CGFloat scale = MIN(2, MAX(0.5, StrataNumber(place, @"scale", 1)));
        CGSize size = [self sizeOf:name];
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
        part.center = held ? held.CGPointValue : CGPointMake(x, y);
    }];
    CGFloat top = MAX(6, safe.top);
    // Over the controller when it has its own place, else over the game.
    self.handle.frame = CGRectMake(CGRectGetMidX(room) - 22, fit.apart ? top + fit.gameHeight + 4 : top, 44, 26);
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
/// A button with steps of its own plays them once each time it goes down. The bits are those of StrataSharedPad.h.
- (NSArray *)steps:(NSString *)name {
    NSDictionary *macros = [self.settings[@"macros"] isKindOfClass:NSDictionary.class] ? self.settings[@"macros"] : nil;
    return [macros[name] isKindOfClass:NSArray.class] && [macros[name] count] ? macros[name] : nil;
}
- (void)hold:(uint32_t)mask {
    NSArray *buttons = @[@"a", @"b", @"x", @"y", @"l1", @"r1", @"l2", @"r2", @"l3", @"r3", @"menu", @"options"];
    for (NSUInteger i = 0; i < buttons.count; i++) if (mask & (1u << i)) StrataSendKey(StrataKeyNamed(buttons[i]), YES);
    if (mask & (0xFu << 12)) StrataSendWay(StrataPadController.extendedGamepad.dpad, CGPointMake((int)((mask >> 15) & 1) - (int)((mask >> 14) & 1), (int)((mask >> 13) & 1) - (int)((mask >> 12) & 1)));
}
- (void)drop:(uint32_t)mask {
    NSArray *buttons = @[@"a", @"b", @"x", @"y", @"l1", @"r1", @"l2", @"r2", @"l3", @"r3", @"menu", @"options"];
    for (NSUInteger i = 0; i < buttons.count; i++) if (mask & (1u << i)) StrataSendKey(StrataKeyNamed(buttons[i]), NO);
    if (mask & (0xFu << 12)) StrataSendWay(StrataPadController.extendedGamepad.dpad, CGPointZero);
}
- (void)play:(NSString *)name step:(NSUInteger)index of:(NSArray *)steps {
    if (index >= steps.count || index >= 12) { [self.running removeObjectForKey:name]; return; }
    NSDictionary *step = [steps[index] isKindOfClass:NSDictionary.class] ? steps[index] : @{};
    uint32_t mask = [step[@"b"] unsignedIntValue] & 0xffff;
    double time = MIN(2000, MAX(30, StrataNumber(step, @"t", 100))) / 1000;
    [self hold:mask];
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(time * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf drop:mask];
        // A moment between steps, so that the same button twice is two presses.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 40), dispatch_get_main_queue(), ^{ [weakSelf play:name step:index + 1 of:steps]; });
    });
}
/// A finger went down or up on a button.
- (void)press:(NSString *)name down:(BOOL)down {
    // A macro button acts when let go; held for a moment, it records anew.
    if (name.length == 2 && [name hasPrefix:@"m"]) {
        self.parts[name].lit = down;
        if (!self.macroDown) self.macroDown = [NSMutableDictionary dictionary];
        if (down) { [self feel]; self.macroDown[name] = [NSDate date]; return; }
        NSDate *since = self.macroDown[name];
        if (!since) return;
        self.macroDown[name] = nil;
        int slot = [[name substringFromIndex:1] intValue] - 1;
        if (-since.timeIntervalSinceNow > 0.7) { [self feel]; StrataMacroRecord(slot); } else StrataMacroPressed(slot);
        return;
    }
    NSArray *steps = [self steps:name];
    if (steps) {
        self.parts[name].lit = down;
        if (down && !self.running[name]) { [self feel]; self.running[name] = @YES; [self play:name step:0 of:steps]; }
        return;
    }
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
/// Starts and stops the gyroscope with the controller; nothing runs unless the person switched gyro aim on.
- (void)watchTilt {
    BOOL wanted = self.window && !self.hidden && !self.away && StrataNumber(self.settings, @"gyro", 0) > 0;
    if (wanted == self.motion.deviceMotionActive) return;
    if (!wanted) { [self.motion stopDeviceMotionUpdates]; if (!CGPointEqualToPoint(self.tilt, CGPointZero)) { self.tilt = CGPointZero; [self sendRight]; } return; }
    if (!self.motion) {
        // Looked up by name, so that a game loads nothing it didn't ask for.
        dlopen("/System/Library/Frameworks/CoreMotion.framework/CoreMotion", RTLD_LAZY);
        self.motion = [NSClassFromString(@"CMMotionManager") new];
    }
    if (!self.motion.deviceMotionAvailable) return;
    self.motion.deviceMotionUpdateInterval = 1.0 / 60;
    __weak typeof(self) weakSelf = self;
    [self.motion startDeviceMotionUpdatesToQueue:NSOperationQueue.mainQueue withHandler:^(CMDeviceMotion *data, NSError *error) {
        typeof(self) pad = weakSelf;
        if (pad && data) [pad tilted:data.rotationRate];
    }];
}
- (void)tilted:(CMRotationRate)rate {
    if (!self.window || self.hidden || self.away) { [self watchTilt]; return; }
    CGPoint next = CGPointZero;
    double mode = StrataNumber(self.settings, @"gyro", 0);
    if (mode >= 2 || (mode >= 1 && [self.sent[@"l2"] boolValue])) {
        double turn, nod;
        switch (self.window.windowScene.interfaceOrientation) {
            case UIInterfaceOrientationLandscapeLeft: turn = rate.x; nod = -rate.y; break;
            case UIInterfaceOrientationPortrait: turn = -rate.y; nod = -rate.x; break;
            case UIInterfaceOrientationPortraitUpsideDown: turn = rate.y; nod = rate.x; break;
            default: turn = -rate.x; nod = rate.y; break;
        }
        double speed = MIN(3, MAX(0.25, StrataNumber(self.settings, @"gyroSpeed", 1)));
        double x = turn * speed / 2.5, y = nod * speed / 2.5 * ([self.settings[@"gyroFlip"] boolValue] ? -1 : 1), length = hypot(x, y);
        if (length > 0.03) { double out = MIN(1, 0.12 + 0.88 * length); next = CGPointMake(x * out / length, y * out / length); }
    }
    if (CGPointEqualToPoint(next, self.tilt)) return;
    self.tilt = next;
    [self sendRight];
}
- (void)sendRight {
    CGPoint way = CGPointMake(self.thumb.x + self.tilt.x, self.thumb.y + self.tilt.y);
    CGFloat length = MAX(1, hypot(way.x, way.y));
    StrataSendWay(StrataPadController.extendedGamepad.rightThumbstick, CGPointMake(way.x / length, way.y / length));
}

/// `way` is -1 to 1 both ways, up is negative.
- (void)aim:(NSString *)name way:(CGPoint)way {
    StrataPadPart *part = self.parts[name];
    [part push:way]; [part aim:way];
    part.lit = way.x != 0 || way.y != 0;
    id<StrataTouchGamepad> pad = StrataPadController.extendedGamepad;
    id<StrataTouchDirection> direction = [name isEqualToString:@"dpad"] ? pad.dpad : [name isEqualToString:@"leftStick"] ? pad.leftThumbstick : pad.rightThumbstick;
    if ([name isEqualToString:@"rightStick"]) { self.thumb = way; [self sendRight]; return; }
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
        CGFloat around = part.kind == StrataPartStick && [self yes:@"floating" other:NO] ? part.frame.size.width * 0.35 : 7 + (1 - self.fit.scale) * 8;
        CGRect area = CGRectInset(part.frame, -around, -around);
        CGFloat distance = hypot(point.x - part.center.x, point.y - part.center.y);
        if (CGRectContainsPoint(area, point) && distance < nearest) { nearest = distance; best = part.name; }
    }
    return best;
}
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (self.hidden) return nil;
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
        if (name) [self let:name go:touch];
    }
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self touchesEnded:touches withEvent:event]; }

// MARK: Arranging
- (void)becomeDrop:(BOOL)shown {
    self.drop = YES; self.away = !shown;
    [self.handle setImage:[UIImage systemImageNamed:@"drop.fill"] forState:UIControlStateNormal];
    self.handle.accessibilityLabel = @"Floating controller";
    self.handle.alpha = 0.8;
    [self setNeedsLayout];
}
/// The "…" button. Omni's own editor arranges the controller, the same one as everywhere else, and this game takes
/// the change over as soon as it is saved. A game that runs inside Omni has no Omni to ask.
- (void)handleTapped {
    if (self.away) { self.away = NO; [self setNeedsLayout]; return; }
    [self releaseAll];
    if (self.drop) { self.away = YES; [self feel]; [self setNeedsLayout]; return; }
    if (StrataSharedFile) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFSTR("com.strata.editpad"), NULL, NULL, true);
        return;
    }
    UILabel *note = [UILabel new];
    note.text = @"Arrange this in Omni: the game’s Game Design › Controller";
    note.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold]; note.textColor = UIColor.whiteColor;
    note.textAlignment = NSTextAlignmentCenter; note.numberOfLines = 0;
    note.backgroundColor = [UIColor colorWithWhite:0 alpha:0.8]; note.layer.cornerRadius = 12; note.clipsToBounds = YES;
    note.frame = CGRectMake(MAX(12, CGRectGetMidX(self.bounds) - 160), CGRectGetMaxY(self.handle.frame) + 8, MIN(320, self.bounds.size.width - 24), 52);
    [self addSubview:note];
    [UIView animateWithDuration:0.4 delay:4 options:0 animations:^{ note.alpha = 0; } completion:^(BOOL finished) { [note removeFromSuperview]; }];
}
/// Held for a moment, "…" puts the controller away for now.
- (void)handleHeld:(UILongPressGestureRecognizer *)press {
    if (press.state != UIGestureRecognizerStateBegan) return;
    [self releaseAll];
    self.away = !self.away;
    [self feel]; [self setNeedsLayout];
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
    BOOL own = (self.view.drop || [self.view yes:@"on" other:NO]) && free, shown = own && !StrataSharedOn;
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

static NSURL *StrataPadFile(NSURL *root, NSString *key) {
    NSCharacterSet *other = [NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_."].invertedSet;
    // One "_" for each character, as in StrataPadLayout.fileName.
    NSMutableString *name = [NSMutableString string];
    [key enumerateSubstringsInRange:NSMakeRange(0, key.length) options:NSStringEnumerationByComposedCharacterSequences usingBlock:^(NSString *part, NSRange range, NSRange around, BOOL *stop) {
        [name appendString:[part rangeOfCharacterFromSet:other].location == NSNotFound ? part : @"_"];
    }];
    return [root URLByAppendingPathComponent:[NSString stringWithFormat:@"Library/StrataPads/%@.plist", name]];
}
static BOOL StrataPadFlag(NSDictionary *settings, NSString *name) { return [settings[name] isKindOfClass:NSNumber.class] && [settings[name] boolValue]; }

void StrataStartTouchPad(NSString *group, NSString *key, BOOL inside) {
    if (!group || !key) return;
    NSURL *root = [NSFileManager.defaultManager containerURLForSecurityApplicationGroupIdentifier:group];
    if (!root) return;
    NSURL *file = StrataPadFile(root, key);
    NSDictionary *settings = [NSDictionary dictionaryWithContentsOfURL:file error:nil];
    BOOL on = StrataPadFlag(settings, @"on"), own = on && !StrataPadFlag(settings, @"follows");
    // Omni's floating controller can't float over a game that took Omni's place, so the game draws it itself.
    NSUserDefaults *shared = [[NSUserDefaults alloc] initWithSuiteName:group];
    BOOL floats = inside && ![key isEqualToString:@"builtin:sidestore"] && [shared boolForKey:@"StrataSharedPad"];
    if (floats && !own) {
        NSURL *other = StrataPadFile(root, @"builtin:floating");
        NSDictionary *look = [NSDictionary dictionaryWithContentsOfURL:other error:nil];
        if (look) { file = other; settings = look; } else floats = NO;
    }
    if (!floats && !on) return;
    if (!dlopen("/System/Library/Frameworks/GameController.framework/GameController", RTLD_LAZY)) return;
    Class pads = NSClassFromString(@"GCController");
    Method controllers = class_getClassMethod(pads, @selector(controllers));
    if (!controllers || ![pads respondsToSelector:@selector(controllerWithExtendedGamepad)]) return;
    // Before the game starts, since many ask only once.
    StrataPadConnected = YES;
    StrataHook();
    if ([settings[@"style"] isKindOfClass:NSString.class] && (!settings[@"tell"] || [settings[@"tell"] boolValue])) StrataName(settings[@"style"]);
    BOOL shown = [shared boolForKey:@"StrataSharedPadOpen"];
    dispatch_async(dispatch_get_main_queue(), ^{
        StrataOwnPad = [StrataTouchPadHost new];
        StrataTouchPadView *view = [[StrataTouchPadView alloc] initWithFile:file settings:settings];
        if (floats) [view becomeDrop:shown];
        StrataOwnPad.view = view;
        [StrataOwnPad start];
    });
}

// MARK: - The floating controller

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
    for (int i = 0; i < 6; i++) if (changed & next.buttons & (1u << (24 + i))) StrataMacroPressed(i);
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
static StrataSharedInput StrataKeysLast;
/// What the mouse buttons press, whether moving it aims, how fast, and the movement since the last step.
static NSDictionary<NSString *, NSNumber *> *StrataKeysMouse;
static BOOL StrataKeysAims;
static double StrataKeysSpeed = 1, StrataMouseX, StrataMouseY;
static CFAbsoluteTime StrataKeysAt, StrataRealPadAt;

static id StrataClassValue(NSString *name, NSString *selector) {
    Class kind = NSClassFromString(name);
    SEL get = NSSelectorFromString(selector);
    return [kind respondsToSelector:get] ? ((id (*)(id, SEL))[kind methodForSelector:get])(kind, get) : nil;
}
static BOOL StrataDown(id button) { return [[button valueForKey:@"pressed"] boolValue]; }

/// Hides the pointer and lets the mouse turn without end while it aims. iPadOS does this only for a full-screen app.
static BOOL StrataKeysLocked;
static BOOL StrataLockPointer(id self, SEL _cmd) { return StrataKeysLocked; }
static id StrataLockChild(id self, SEL _cmd) { return nil; }
static void StrataKeysLock(BOOL on) {
    if (on == StrataKeysLocked) return;
    UIViewController *root = nil;
    for (UIWindow *window in UIApplication.sharedApplication.windows) if (window.isKeyWindow) root = window.rootViewController;
    if (!root) return;
    StrataKeysLocked = on;
    static Class done;
    if (on && done != root.class) {
        done = root.class;
        class_replaceMethod(done, NSSelectorFromString(@"prefersPointerLocked"), (IMP)StrataLockPointer, "B@:");
        class_replaceMethod(done, NSSelectorFromString(@"childViewControllerForPointerLock"), (IMP)StrataLockChild, "@@:");
    }
    [root setNeedsUpdateOfPrefersPointerLocked];
}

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
            if (StrataKeysAims && (code.integerValue == 224 || code.integerValue == 228)) continue;
            if (code && bit >= 0 && bit < 30 && StrataDown(button(input, byCode, code.integerValue))) bits |= 1u << bit;
        }
    }
    // While the mouse aims, holding Control gives the pointer back: it then moves and clicks as usual.
    BOOL freed = NO;
    if (StrataKeysAims && [input respondsToSelector:byCode]) {
        id (*held)(id, SEL, NSInteger) = (id (*)(id, SEL, NSInteger))[input methodForSelector:byCode];
        freed = StrataDown(held(input, byCode, 224)) || StrataDown(held(input, byCode, 228));
    }
    id mouse = [StrataClassValue(@"GCMouse", @"current") valueForKey:@"mouseInput"];
    for (NSString *name in StrataKeysMouse) {
        int bit = StrataKeysMouse[name].intValue;
        if (!freed && bit >= 0 && bit < 24 && StrataDown([mouse valueForKey:[name stringByAppendingString:@"Button"]])) bits |= 1u << bit;
    }
    // Moving the mouse aims. A game that listens to the mouse itself is left alone.
    static __weak id heard;
    if (StrataKeysAims && mouse && mouse != heard && ![mouse valueForKey:@"mouseMovedHandler"]) {
        heard = mouse;
        void (^moved)(id, float, float) = ^(id from, float x, float y) { StrataMouseX += x; StrataMouseY += y; StrataKeysAt = CFAbsoluteTimeGetCurrent(); };
        [mouse setValue:[moved copy] forKey:@"mouseMovedHandler"];
    }
    // The ways of the two sticks, and the mouse, as in StrataKeyboardMap.swift.
    double ways[4] = {0, 0, 0, 0};
    for (int stick = 0; stick < 2; stick++) {
        unsigned first = 16 + stick * 4;
        double x = (double)((bits >> (first + 3)) & 1) - (double)((bits >> (first + 2)) & 1), y = (double)((bits >> (first + 1)) & 1) - (double)((bits >> first) & 1);
        double length = MAX(1, hypot(x, y));
        ways[stick * 2] = x / length; ways[stick * 2 + 1] = y / length;
    }
    double dx = StrataMouseX, dy = StrataMouseY, moved = hypot(dx, dy);
    StrataMouseX = StrataMouseY = 0;
    if (StrataKeysAims && !freed && moved > 0.01) {
        double push = MIN(1, 0.18 + moved * StrataKeysSpeed / 22);
        ways[2] = dx / moved * push; ways[3] = -dy / moved * push;
    }
    StrataKeysLock(StrataKeysAims && !freed && mouse && mouse == heard && UIApplication.sharedApplication.applicationState == UIApplicationStateActive);
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (bits) StrataKeysAt = now;
    NSArray *real = StrataOnlyPhysical(StrataClassValue(@"GCController", @"controllers") ?: @[]);
    for (id controller in real) {
        id gamepad = [controller valueForKey:@"extendedGamepad"];
        for (NSString *name in @[@"buttonA", @"buttonB", @"buttonX", @"buttonY", @"leftShoulder", @"rightShoulder"])
            if (StrataDown([gamepad valueForKey:name])) StrataRealPadAt = now;
    }
    static uint32_t macroKeys;
    uint32_t held = bits & (0x3Fu << 24);
    for (int i = 0; i < 6; i++) if (held & ~macroKeys & (1u << (24 + i))) StrataMacroPressed(i);
    macroKeys = held;
    BOOL plays = [StrataKeysChoice isEqualToString:@"keyboard"] || !real.count || StrataKeysAt > StrataRealPadAt;
    StrataSharedInput send = {0, 0, 0, 0, 0};
    if (plays) send = (StrataSharedInput){bits & 0xffff, (int8_t)(ways[0] * 127), (int8_t)(ways[1] * 127), (int8_t)(ways[2] * 127), (int8_t)(ways[3] * 127)};
    if (send.buttons == StrataKeysLast.buttons && send.lx == StrataKeysLast.lx && send.ly == StrataKeysLast.ly && send.rx == StrataKeysLast.rx && send.ry == StrataKeysLast.ry) return;
    StrataKeysLast = send;
    if (StrataKeysSecond) {
        if (send.buttons || send.lx || send.ly || send.rx || send.ry) StrataSeatConnect(YES);
        if (StrataSeatTwoOn) StrataSeatApply(send);
    } else {
        StrataKeysPlaying = plays;
        StrataHook();
        StrataSharedConnect(YES);
        StrataSharedApply(send);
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
    StrataKeysMap = saved.count ? saved : @{@"upArrow": @12, @"downArrow": @13, @"leftArrow": @14, @"rightArrow": @15, @"w": @16, @"s": @17, @"a": @18, @"d": @19,
        @"z": @0, @"j": @0, @"x": @1, @"k": @1, @"c": @2, @"u": @2, @"v": @3, @"i": @3, @"q": @4, @"e": @5, @"tab": @6, @"r": @7, @"returnOrEnter": @10, @"keypadEnter": @10, @"escape": @10, @"delete": @11, @"spacebar": @0};
    StrataKeysMouse = @{@"left": @0, @"right": @1};
    StrataKeysAims = YES;
    // The layout Omni worked out for this game, when it did.
    NSDictionary *use = key ? [shared dictionaryForKey:@"StrataKeyboardResolved"][key] : nil;
    if ([use isKindOfClass:NSDictionary.class]) {
        if ([use[@"keys"] isKindOfClass:NSDictionary.class] && [use[@"keys"] count]) StrataKeysMap = use[@"keys"];
        if ([use[@"mouse"] isKindOfClass:NSDictionary.class]) StrataKeysMouse = use[@"mouse"];
        StrataKeysAims = [use[@"aims"] boolValue];
        StrataKeysSpeed = [use[@"speed"] doubleValue] ?: 1;
    }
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
        nw_advertise_descriptor_t advert = nw_advertise_descriptor_create_bonjour_service(NULL, "_omnipad._tcp", NULL);
        // So that this iPhone never lists itself as a game phone.
        NSData *mine = [[StrataCoopShared stringForKey:@"StrataPadSelf"] dataUsingEncoding:NSUTF8StringEncoding];
        if (mine.length) {
            nw_txt_record_t record = nw_txt_record_create_dictionary();
            nw_txt_record_set_key(record, "o", mine.bytes, mine.length);
            nw_advertise_descriptor_set_txt_record_object(advert, record);
        }
        nw_listener_set_advertise_descriptor(StrataCoopListener, advert);
        nw_listener_set_queue(StrataCoopListener, dispatch_get_main_queue());
        nw_listener_set_new_connection_handler(StrataCoopListener, ^(nw_connection_t link) { StrataCoopArrived(link); });
        nw_listener_start(StrataCoopListener);
    });
}
