#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

// These send a system-wide event to whatever is on screen, and return nil on success.
// Points are those of the phone held upright, whichever way the app in front is turned.

/// Types into whichever field has keyboard focus.
NSString * _Nullable VasistasType(NSString * _Nonnull text);

/// One finger: down at `start`, held for `hold` seconds, moved to `end` over `move` seconds,
/// kept there for `linger` seconds, then lifted.
NSString * _Nullable VasistasTouch(CGPoint start, CGPoint end, double hold, double move, double linger);

/// Two fingers around `center`, from `before` points apart to `after` points apart.
NSString * _Nullable VasistasPinch(CGPoint center, double before, double after, double duration);

/// The root accessibility snapshot of each app in front, or nothing if iOS won't say.
NSArray * _Nonnull VasistasSnapshots(void);

/// How many characters the field with keyboard focus holds, or -1 if none has it.
NSInteger VasistasFocusedLength(NSArray * _Nonnull snapshots);
