// NSStoryboard's creator blocks, on the storyboard written by appkit-storyboard-creator.py.
// usage: appkit-storyboard-creator DIRECTORY_WITH_Creator.storyboardc
#import <AppKit/AppKit.h>
#include <stdio.h>

static int checks, failures;
static void expect(BOOL ok, const char *what) {
    checks++;
    if (!ok) {
        printf("FAIL %s\n", what);
        failures++;
    }
}
static NSString *raisedName(void (^block)(void)) {
    @try {
        block();
    } @catch (NSException *exception) {
        return [exception name];
    }
    return nil;
}

@interface FixtureChild : NSObject { @public id parent; }
@end
@implementation FixtureChild
- (id) initWithCoder: (NSCoder *) coder {
    parent = [coder decodeObjectForKey: @"Parent"];
    return self;
}
@end

static int inits;

@interface FixtureViewController : NSViewController {
@public
    FixtureChild *child;
    int dependency;
}
- (id) initWithCoder: (NSCoder *) coder dependency: (int) value;
@end
@implementation FixtureViewController
- (id) initWithCoder: (NSCoder *) coder {
    self = [super initWithCoder: coder];
    child = [[coder decodeObjectForKey: @"Child"] retain];
    inits++;
    return self;
}
- (id) initWithCoder: (NSCoder *) coder dependency: (int) value {
    self = [self initWithCoder: coder];
    dependency = value;
    return self;
}
@end

@interface FixtureSplitViewController : NSSplitViewController @end
@implementation FixtureSplitViewController @end
@interface FixtureTabViewController : NSTabViewController @end
@implementation FixtureTabViewController @end

@interface FixtureWindowController : NSWindowController @end
@implementation FixtureWindowController @end
@interface FixtureHolder : NSObject { @public id controller, target, other; }
@end
@implementation FixtureHolder
- (id) initWithCoder: (NSCoder *) coder {
    return self;
}
- (void) setController: (id) value { controller = value; }
- (void) setOther: (id) value { other = value; }
- (void) setTarget: (id) value { target = value; }
- (void) setAction: (SEL) action {}
@end

static void expectWired(FixtureViewController *controller, const char *what) {
    FixtureHolder *holder = [controller representedObject];

    expect([controller isMemberOfClass: [FixtureViewController class]] && [[controller title] isEqual: @"Scene"], what);
    // Without it a connection failed, and the checks below would read through nil.
    if (holder == nil) {
        expect(NO, "the controller's representedObject");
        return;
    }
    expect(controller->child != nil && controller->child->parent == controller, "reference from inside the controller");
    expect(holder->controller == controller, "outlet to the controller");
    expect(holder->target == controller, "action target");
    expect(holder->other != nil && holder->other != controller &&
                   ((FixtureViewController *) holder->other)->dependency == 0,
           "the other controller of the scene does not get the block");
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc < 2) return 2;
        NSBundle *bundle = [NSBundle bundleWithPath: [NSString stringWithUTF8String: argv[1]]];
        NSStoryboard *storyboard = [NSStoryboard storyboardWithName: @"Creator" bundle: bundle];
        __block int calls = 0;
        __block id made = nil;
        NSStoryboardControllerCreator creator = ^id(NSCoder *coder) {
            calls++;
            made = [[[FixtureViewController alloc] initWithCoder: coder dependency: 7] autorelease];
            return made;
        };

        FixtureViewController *controller = nil;
        // The controller's connections before and after sceneController, and a name decoded before them all.
        for (NSString *scene in @[ @"Scene", @"Last", @"Named", @"Separate", @"Xml" ]) {
            calls = inits = 0;
            controller = [storyboard instantiateControllerWithIdentifier: scene creator: creator];
            expect(calls == 1 && inits == 2, "called once; one -initWithCoder: for each of the two controllers");
            expect(controller == made && controller->dependency == 7, "the block's controller is returned");
            expect([controller storyboard] == storyboard, "it records its storyboard");
            expectWired(controller, [scene UTF8String]);

            calls = inits = 0;
            controller = [storyboard instantiateControllerWithIdentifier: scene creator: ^id(NSCoder *coder) {
                calls++;
                return nil;
            }];
            expect(calls == 1 && inits == 2 && controller->dependency == 0, "nil gives the default initializer");
            expectWired(controller, "default controller after nil");
        }
        if ([NSClassFromString(@"UINibDecoder")
                    instancesRespondToSelector: NSSelectorFromString(@"_isDecodingDestinationOfRootConnectorLabeled:")]) {
            for (NSString *scene in @[ @"Archive", @"ArchiveLast" ]) {
                calls = 0;
                controller = [storyboard instantiateControllerWithIdentifier: scene creator: creator];
                expect(calls == 1 && controller == made && [controller storyboard] == storyboard, [scene UTF8String]);
            }
        } else
            puts("SKIP NIBArchive scenes: this UINibDecoder cannot say which object it is decoding");

        for (NSString *kind in @[ @"Split", @"Tab" ]) {
            Class class = NSClassFromString([NSString stringWithFormat: @"Fixture%@ViewController", kind]);
            calls = 0;
            id plain = [storyboard instantiateControllerWithIdentifier: kind creator: ^id(NSCoder *coder) {
                calls++;
                return made = [[[class alloc] initWithCoder: coder] autorelease];
            }];
            expect(calls == 1 && plain == made && [plain isMemberOfClass: class], [kind UTF8String]);
        }

        calls = 0;
        controller = [storyboard instantiateInitialControllerWithCreator: creator];
        expect(calls == 1 && controller == made, "the initial controller");
        expect([raisedName(^{
                   [storyboard instantiateControllerWithIdentifier: @"Last" creator: ^id(NSCoder *coder) {
                       creator(coder);
                       return nil;
                   }];
               }) isEqual: NSInternalInconsistencyException],
               "nil after initializing raises instead of initializing a second controller");

        calls = 0;
        __block FixtureViewController *nested = nil;
        __block BOOL nestedHasDefault = NO;
        controller = [storyboard instantiateControllerWithIdentifier: @"Scene" creator: ^id(NSCoder *coder) {
            calls++;
            // The nested scene is only autoreleased, and the decoder that runs this block drains its own pool: check
            // the scene here, not after the outer one has loaded.
            nested = [storyboard instantiateControllerWithIdentifier: @"Scene"];
            nestedHasDefault = nested != nil && nested->dependency == 0;
            expectWired(nested, "nested scene");
            return creator(coder);
        }];
        expect(calls == 2 && nested != controller && nestedHasDefault, "a nested scene does not get the block");
        expectWired(controller, "outer scene");

        expect([raisedName(^{
                   [storyboard instantiateControllerWithIdentifier: @"Scene" creator: ^id(NSCoder *coder) {
                       [NSException raise: @"FixtureException" format: @"from the block"];
                       return nil;
                   }];
               }) isEqual: @"FixtureException"],
               "the block's exception reaches the caller");

        calls = 0;
        id window = [storyboard instantiateControllerWithIdentifier: @"Window" creator: ^id(NSCoder *coder) {
            calls++;
            return made = [[[FixtureWindowController alloc] initWithCoder: coder] autorelease];
        }];
        expect(calls == 1 && window == made && [window isMemberOfClass: [FixtureWindowController class]],
               "window controller without a custom class");

        calls = inits = 0;
        expect([raisedName(^{ [storyboard instantiateControllerWithIdentifier: @"Unmarked" creator: creator]; })
                       isEqual: NSInternalInconsistencyException] && calls == 0 && inits == 0,
               "a scene without the sceneController outlet raises before loading");
        expect([storyboard instantiateControllerWithIdentifier: @"Unmarked" creator: nil] != nil, "nil block");

        printf("storyboard creator checks=%d failures=%d\n", checks, failures);
    }
    return failures ? 1 : 0;
}
