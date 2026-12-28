// XCTest only drives an app it names. Its private event records reach whatever is on
// screen, the technique WebDriverAgent and agent-device use.
#import "Events.h"
#import <UIKit/UIKit.h>
#import <XCTest/XCTest.h>
#import <objc/message.h>

static NSString *const Unavailable = @"This iOS version doesn't offer the events Vasistas needs.";

/// Sends one pointer path and waits until iOS has played it.
static NSString *Synthesize(id path, double seconds) {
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
    ((void (*)(id, SEL, id))objc_msgSend)(record, addPath, path);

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
        return Synthesize(path, text.length / 15.0);
    } @catch (NSException *exception) {
        return exception.reason ?: Unavailable;
    }
}

NSString *VasistasTouch(CGPoint start, CGPoint end, double hold, double move) {
    @try {
        Class pathClass = NSClassFromString(@"XCPointerEventPath");
        SEL initPath = NSSelectorFromString(@"initForTouchAtPoint:offset:");
        SEL moveTo = NSSelectorFromString(@"moveToPoint:atOffset:");
        SEL lift = NSSelectorFromString(@"liftUpAtOffset:");
        if (![pathClass instancesRespondToSelector:initPath] || ![pathClass instancesRespondToSelector:moveTo] ||
            ![pathClass instancesRespondToSelector:lift]) {
            return Unavailable;
        }
        id path = ((id (*)(id, SEL, CGPoint, double))objc_msgSend)([pathClass alloc], initPath, start, 0);
        if (hold > 0) {
            ((void (*)(id, SEL, CGPoint, double))objc_msgSend)(path, moveTo, start, hold);
        }
        if (move > 0) {
            ((void (*)(id, SEL, CGPoint, double))objc_msgSend)(path, moveTo, end, hold + move);
        }
        double up = MAX(0.05, hold + move);
        ((void (*)(id, SEL, double))objc_msgSend)(path, lift, up);
        return Synthesize(path, up);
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
