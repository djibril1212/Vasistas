// XCTest only drives an app it names. Its private event records reach whatever is on
// screen, the technique WebDriverAgent and agent-device use.
#import "Events.h"
#import <UIKit/UIKit.h>
#import <XCTest/XCTest.h>
#import <objc/message.h>

static NSString *const Unavailable = @"This iOS version doesn't offer the events Vasistas needs.";

/// Sends pointer paths, one per finger, and waits until iOS has played them.
static NSString *Synthesize(NSArray *paths, double seconds) {
    Class recordClass = NSClassFromString(@"XCSynthesizedEventRecord");
    SEL initRecord = NSSelectorFromString(@"initWithName:interfaceOrientation:");
    SEL addPath = NSSelectorFromString(@"addPointerEventPath:");
    SEL synthesize = NSSelectorFromString(@"synthesizeEvent:completion:");
    id synthesizer = [XCUIDevice.sharedDevice valueForKey:@"eventSynthesizer"];
    if (![recordClass instancesRespondToSelector:initRecord] || ![recordClass instancesRespondToSelector:addPath] ||
        ![synthesizer respondsToSelector:synthesize]) {
        return Unavailable;
    }
    id record = ((id (*)(id, SEL, NSString *, NSInteger))objc_msgSend)([recordClass alloc], initRecord,
                                                                      @"vasistas", UIInterfaceOrientationPortrait);
    for (id path in paths) {
        ((void (*)(id, SEL, id))objc_msgSend)(record, addPath, path);
    }

    __block BOOL finished = NO;
    __block NSString *failure = nil;
    void (^completion)(BOOL, NSError *) = ^(BOOL success, NSError *error) {
        failure = success ? nil : (error.localizedDescription ?: @"iOS rejected the event.");
        finished = YES;
    };
    ((void (*)(id, SEL, id, id))objc_msgSend)(synthesizer, synthesize, record, completion);

    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:10 + seconds];
    while (!finished && deadline.timeIntervalSinceNow > 0) {
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    }
    return finished ? failure : @"Timed out. Check the screen before retrying.";
}

NSString *VasistasType(NSString *text) {
    @try {
        Class pathClass = NSClassFromString(@"XCPointerEventPath");
        SEL initPath = NSSelectorFromString(@"initForTextInput");
        SEL typeText = NSSelectorFromString(@"typeText:atOffset:typingSpeed:shouldRedact:");
        if (![pathClass instancesRespondToSelector:initPath] || ![pathClass instancesRespondToSelector:typeText]) {
            return Unavailable;
        }
        id path = ((id (*)(id, SEL))objc_msgSend)([pathClass alloc], initPath);
        ((void (*)(id, SEL, NSString *, double, NSUInteger, BOOL))objc_msgSend)(path, typeText, text, 0, 30, YES); // YES keeps the text out of XCTest logs
        return Synthesize(@[path], text.length / 15.0);
    } @catch (NSException *exception) {
        return exception.reason ?: Unavailable;
    }
}

/// One finger's path, or nil if this iOS can't make one.
static id Finger(CGPoint start, CGPoint end, double hold, double move, double linger) {
    Class pathClass = NSClassFromString(@"XCPointerEventPath");
    SEL initPath = NSSelectorFromString(@"initForTouchAtPoint:offset:");
    SEL moveTo = NSSelectorFromString(@"moveToPoint:atOffset:");
    SEL lift = NSSelectorFromString(@"liftUpAtOffset:");
    if (![pathClass instancesRespondToSelector:initPath] || ![pathClass instancesRespondToSelector:moveTo] ||
        ![pathClass instancesRespondToSelector:lift]) {
        return nil;
    }
    id path = ((id (*)(id, SEL, CGPoint, double))objc_msgSend)([pathClass alloc], initPath, start, 0);
    if (hold > 0) {
        ((void (*)(id, SEL, CGPoint, double))objc_msgSend)(path, moveTo, start, hold);
    }
    // A finger reports where it is all along the way: gestures that start at an edge are
    // recognized from those first small steps.
    int steps = (int)ceil(move * 60);
    for (int step = 1; step <= steps; step++) {
        double done = (double)step / steps;
        CGPoint point = CGPointMake(start.x + (end.x - start.x) * done, start.y + (end.y - start.y) * done);
        ((void (*)(id, SEL, CGPoint, double))objc_msgSend)(path, moveTo, point, hold + move * done);
    }
    // A resting finger still trembles. Without that, iOS remembers only the speed it came with.
    int rests = (int)ceil(linger * 30);
    for (int rest = 1; rest <= rests; rest++) {
        CGPoint point = CGPointMake(end.x, end.y + (rest % 2 && rest < rests ? 0.5 : 0));
        ((void (*)(id, SEL, CGPoint, double))objc_msgSend)(path, moveTo, point, hold + move + linger * rest / rests);
    }
    ((void (*)(id, SEL, double))objc_msgSend)(path, lift, MAX(0.05, hold + move + linger + 0.001)); // never before the last step
    return path;
}

NSString *VasistasTouch(CGPoint start, CGPoint end, double hold, double move, double linger) {
    @try {
        id path = Finger(start, end, hold, move, linger);
        if (!path) return Unavailable;
        return Synthesize(@[path], MAX(0.05, hold + move + linger));
    } @catch (NSException *exception) {
        return exception.reason ?: Unavailable;
    }
}

NSString *VasistasPinch(CGPoint center, double before, double after, double duration) {
    @try {
        NSMutableArray *paths = [NSMutableArray array];
        for (NSNumber *side in @[@-0.5, @0.5]) {
            // Slightly slanted, the way two fingers sit.
            double dx = side.doubleValue * 0.8, dy = side.doubleValue * 0.6;
            id path = Finger(CGPointMake(center.x + dx * before, center.y + dy * before),
                             CGPointMake(center.x + dx * after, center.y + dy * after), 0.05, duration, 0.05);
            if (!path) return Unavailable;
            [paths addObject:path];
        }
        return Synthesize(paths, duration + 0.1);
    } @catch (NSException *exception) {
        return exception.reason ?: Unavailable;
    }
}

NSArray *VasistasSnapshots(void) {
    NSMutableArray *roots = [NSMutableArray array];
    @try {
        id client = [XCUIDevice.sharedDevice valueForKey:@"accessibilityInterface"];
        SEL request = NSSelectorFromString(@"requestSnapshotForElement:attributes:parameters:error:");
        if (![client respondsToSelector:request]) return roots;
        for (id application in [client valueForKey:@"activeApplications"]) {
            NSError *error = nil;
            id result = ((id (*)(id, SEL, id, id, id, NSError **))objc_msgSend)(client, request, application, nil, nil, &error);
            id root = [result valueForKey:@"rootElementSnapshot"];
            if (root) [roots addObject:root];
        }
    } @catch (NSException *exception) {
        return @[];
    }
    return roots;
}

static NSInteger FocusedLength(id node, int depth) {
    if (depth > 60) return -1;
    if ([[node valueForKey:@"hasKeyboardFocus"] boolValue]) {
        id value = [node valueForKey:@"value"];
        NSString *text = [value isKindOfClass:NSString.class] ? value : @"";
        // An empty field reports its placeholder as its value.
        if ([text isEqual:[node valueForKey:@"placeholderValue"]]) return 0;
        return (NSInteger)text.length;
    }
    for (id child in [node valueForKey:@"children"]) {
        NSInteger length = FocusedLength(child, depth + 1);
        if (length >= 0) return length;
    }
    return -1;
}

NSInteger VasistasFocusedLength(NSArray *snapshots) {
    @try {
        for (id root in snapshots) {
            NSInteger length = FocusedLength(root, 0);
            if (length >= 0) return length;
        }
    } @catch (NSException *exception) {
        return -1;
    }
    return -1;
}
