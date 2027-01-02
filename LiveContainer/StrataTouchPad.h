#import <Foundation/Foundation.h>
/// Shows the in-game controller the person turned on for this game, or, for a game inside Omni, the floating one.
/// Does nothing at all, and loads nothing, for every other game.
void StrataStartTouchPad(NSString *group, NSString *key, BOOL inside);
/// Lets Omni's floating controller play this game. Only listens until it is used.
void StrataStartSharedPad(NSString *group);
/// A Magic Keyboard and mouse play this game, read in its own process.
void StrataStartKeys(NSString *group, NSString *key);
/// Lets a co-op controller join a game that runs inside Omni itself, where Omni's own listener is gone.
void StrataStartCoop(NSString *group);
/// Macro buttons record into, and play from, this game's slots in the app group.
void StrataMacroSetup(NSString *group, NSString *key);
