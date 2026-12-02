#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Turns off the opaque background of a WKWebView through its undocumented
/// "drawsBackground" key, for which AppKit has no public replacement.
///
/// Returns YES only if the value was accepted and reads back as NO. An
/// Objective-C exception, such as NSUnknownKeyException after a future macOS
/// removed the key, is caught here because Swift cannot catch it.
FOUNDATION_EXPORT BOOL WupsyDisableViewBackground(NSObject *view);

NS_ASSUME_NONNULL_END
