/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// An init method that refuses its arguments releases the object and raises. The exception text names
// the class of the object, so the class has to be read before the release: reading it afterwards is a
// use after free. Covers the initializers that raise after releasing self: the gesture and tablet event
// classes (invalid event type) and the nib view template (keyed coder). The freed memory is scribbled,
// so the test does not depend on what the allocator leaves in a freed object; it starts itself again
// with MallocScribble and MallocPreScribble set when they are not.
#import <AppKit/AppKit.h>
#include <crt_externs.h>
#include <mach-o/dyld.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

// The classes the backends create events with (private).
@interface NSEvent_gesture : NSEvent
- (instancetype)initWithType:(NSEventType)type
                    location:(NSPoint)location
               modifierFlags:(NSEventModifierFlags)modifierFlags
                      window:(NSWindow *)window
                       phase:(NSEventPhase)phase
               magnification:(CGFloat)magnification
                    rotation:(float)rotation;
@end

@interface NSEvent_tablet : NSEvent
- (instancetype)initWithType:(NSEventType)type
                    location:(NSPoint)location
               modifierFlags:(NSEventModifierFlags)modifierFlags
                   timestamp:(NSTimeInterval)timestamp
                windowNumber:(NSInteger)windowNumber
                     context:(NSGraphicsContext *)context
                     cgEvent:(CGEventRef)cgEvent;
@end

static int failures;
static void expect(BOOL ok, const char *what)
{
    if (!ok)
        ++failures;
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    fflush(stdout);
}

// Runs the block, which makes an object fail to initialize; returns the exception.
static NSException *raised(void (^block)(void))
{
    @try {
        block();
    } @catch (NSException *exception) {
        return exception;
    }
    return nil;
}

static BOOL namesClass(NSException *exception, NSString *name)
{
    return [exception.name isEqual:NSInvalidArgumentException] && exception.reason != nil &&
           [exception.reason rangeOfString:name].location != NSNotFound;
}

int main(void)
{
    if (getenv("MallocScribble") == NULL || getenv("MallocPreScribble") == NULL) {
        setenv("MallocScribble", "1", 1);
        setenv("MallocPreScribble", "1", 1);
        char path[4096];
        uint32_t size = sizeof(path);
        if (_NSGetExecutablePath(path, &size) == 0)
            execv(path, *_NSGetArgv());
        fprintf(stderr, "FAIL cannot start again with MallocScribble\n");
        return 1;
    }
    @autoreleasepool {
        [NSApplication sharedApplication];

        for (int i = 0; i < 20; ++i) {
            NSException *gesture = raised(^{
                [[NSEvent_gesture alloc] initWithType:NSEventTypeKeyDown
                                             location:NSZeroPoint
                                        modifierFlags:0
                                               window:nil
                                                phase:NSEventPhaseBegan
                                        magnification:0
                                             rotation:0];
            });
            if (!(gesture && namesClass(gesture, @"NSEvent_gesture"))) {
                expect(NO, "a gesture event of another type raises an exception that names the class");
                break;
            }
            if (i == 19)
                expect(YES, "a gesture event of another type raises an exception that names the class");
        }

        for (int i = 0; i < 20; ++i) {
            NSException *tablet = raised(^{
                [[NSEvent_tablet alloc] initWithType:NSEventTypeKeyDown
                                            location:NSZeroPoint
                                       modifierFlags:0
                                           timestamp:0
                                        windowNumber:0
                                             context:nil
                                             cgEvent:NULL];
            });
            if (!(tablet && namesClass(tablet, @"NSEvent_tablet"))) {
                expect(NO, "a tablet event of another type raises an exception that names the class");
                break;
            }
            if (i == 19)
                expect(YES, "a tablet event of another type raises an exception that names the class");
        }

        Class templateClass = NSClassFromString(@"NSViewTemplate");
        if (templateClass == Nil) {
            printf("SKIP no NSViewTemplate class\n");
        } else {
            NSMutableData *data = [NSMutableData data];
            NSKeyedArchiver *archiver = [[NSKeyedArchiver alloc] initForWritingWithMutableData:data];
            [archiver encodeObject:@"x" forKey:@"root"];
            [archiver finishEncoding];
            NSKeyedUnarchiver *coder = [[NSKeyedUnarchiver alloc] initForReadingWithData:data];
            NSException *template = raised(^{
                [[templateClass alloc] initWithCoder:coder];
            });
            expect(template != nil && namesClass(template, @"NSViewTemplate"),
                   "a view template read from a keyed coder raises an exception that names the class");
        }
    }
    fprintf(stderr, "RESULT failures=%d\n", failures);
    if (failures == 0)
        printf("PASS appkit-event-init-failure\n");
    return failures ? 1 : 0;
}
