#import "WupsyViewBackground.h"

BOOL WupsyDisableViewBackground(NSObject *view) {
    static NSString *const key = @"drawsBackground";
    @try {
        [view setValue:@NO forKey:key];
        id value = [view valueForKey:key];
        return [value isKindOfClass:NSNumber.class] && ![value boolValue];
    } @catch (NSException *exception) {
        NSLog(@"Wupsy: transparent web view background unavailable (%@)", exception.name);
        return NO;
    }
}
