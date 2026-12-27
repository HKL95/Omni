#import <Foundation/Foundation.h>
/// Lets the user return to Omni from a running app: a finger tap or the controller. Nothing else is added to the app.
void StrataStartGuestControlsWithIdentity(NSString *group, NSString *appName, BOOL separateProcess, NSString *key);
/// The same controller buttons, watched by Omni itself while an app is shown full screen in its own process.
void StrataWatchReturnButtons(BOOL (^active)(void), void (^pressed)(void));
