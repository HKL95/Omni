// A game in a window follows Omni's sound settings, and only the game in front is heard.
// Omni and the games share these names.
#pragma once
#import <Foundation/Foundation.h>

/// Posted by Omni after any of the values below changed.
#define StrataSoundSignal "com.strata.sound.changed"
/// Process numbers of the open games that must be quiet now, kept in the app group's settings.
static NSString *const StrataQuietGamesKey = @"StrataQuietGames";
/// Omni's own two sound switches: everything off, and following the iPhone's silent mode.
static NSString *const StrataSoundsOffKey = @"StrataSoundsRespectSilent";
static NSString *const StrataSoundSyncKey = @"StrataSoundSyncsSilent";

/// In a game that runs in its own process, before the game starts.
void StrataStartGameSound(NSString *group);
