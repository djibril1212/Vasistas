#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

// Both send a system-wide event to whatever is on screen, and return nil on success.

/// Types into whichever field has keyboard focus.
NSString * _Nullable VasistasType(NSString * _Nonnull text);

/// One finger: down at `start`, held for `hold` seconds, moved to `end` over `move` seconds, then lifted.
NSString * _Nullable VasistasTouch(CGPoint start, CGPoint end, double hold, double move);

/// The root accessibility snapshot of each app in front, or nothing if iOS won't say.
NSArray * _Nonnull VasistasSnapshots(void);
