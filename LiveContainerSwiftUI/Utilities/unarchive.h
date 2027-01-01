#import <Foundation/Foundation.h>

extern int extract(NSString* fileToExtract, NSString* extractionPath, NSProgress* progress);
extern int extractSafely(NSString* fileToExtract, NSString* extractionPath, long long limit);
