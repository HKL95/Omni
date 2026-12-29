#import <Foundation/Foundation.h>
/// Shows the on-screen controller the person turned on for this game. Does nothing at all, and loads nothing, for every other game.
void StrataStartTouchPad(NSString *group, NSString *key);
/// Lets Omni's floating controller play this game. Only listens until it is used.
void StrataStartSharedPad(NSString *group);
