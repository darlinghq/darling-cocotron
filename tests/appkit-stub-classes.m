// CFLAGS: -framework AppKit
// Stub classes that applications bind by name: the class exists with the
// guessed superclass, an instance can be made, an unimplemented instance
// message is logged once per class and ignored, and an unimplemented class
// message still raises.
#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <objc/runtime.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static void expect(BOOL condition, NSString *message)
{
    if (!condition)
    {
        NSLog(@"FAIL: %@", message);
        exit(1);
    }
}

static int stderrSaved = -1;

static void captureStart(const char *path)
{
    stderrSaved = dup(2);
    int fd = open(path, O_CREAT | O_TRUNC | O_WRONLY, 0600);
    dup2(fd, 2);
    close(fd);
}

static NSUInteger captureStop(const char *path)
{
    dup2(stderrSaved, 2);
    close(stderrSaved);
    NSString *text = [NSString stringWithContentsOfFile:[NSString stringWithUTF8String:path]
                                               encoding:NSUTF8StringEncoding
                                                  error:NULL];
    return [[text componentsSeparatedByString:@"Stub called"] count] - 1;
}


// The macro must describe the arguments the caller passes and an object result.
static void checkStubSignatures(NSString *className)
{
    Class cls = NSClassFromString(className);
    expect(cls != Nil, [className stringByAppendingString:@" exists"]);
    id object = [[cls alloc] init];
    expect(object != nil, [className stringByAppendingString:@" can be created"]);
    NSString *names[] = { @"darlingNone", @"darlingOne:", @"darlingA:b:" };
    for (NSUInteger colons = 0; colons < 3; colons++)
    {
        NSMethodSignature *signature = [object methodSignatureForSelector:NSSelectorFromString(names[colons])];
        expect(signature != nil && [signature numberOfArguments] == 2 + colons,
               [className stringByAppendingFormat:@" %@ has one argument per colon", names[colons]]);
        expect(strcmp([signature methodReturnType], "@") == 0,
               [className stringByAppendingFormat:@" %@ returns an object", names[colons]]);
    }
    expect([object performSelector:NSSelectorFromString(@"darlingOne:") withObject:@"a"] == nil,
           @"one-argument stub selector answers nil");
    expect([object performSelector:NSSelectorFromString(@"darlingA:b:") withObject:@"a" withObject:@"b"] == nil,
           @"two-argument stub selector answers nil");
    [object release];
}

static void checkStub(NSString *name, Class superclass)
{
    Class cls = NSClassFromString(name);
    expect(cls != Nil, [name stringByAppendingString:@" exists"]);
    expect([cls isSubclassOfClass:superclass],
           [name stringByAppendingString:@" has the guessed superclass"]);
    id object = [[cls alloc] init];
    expect(object != nil, [name stringByAppendingString:@" can be created"]);

    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"appkit-stub-classes.log"];
    captureStart([path fileSystemRepresentation]);
    [object performSelector:NSSelectorFromString(@"darlingUnimplementedOne")];
    [object performSelector:NSSelectorFromString(@"darlingUnimplementedTwo")];
    NSUInteger lines = captureStop([path fileSystemRepresentation]);
    [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
    expect(lines == 1, [name stringByAppendingFormat:@" logs once per class, got %lu", (unsigned long)lines]);

    BOOL raised = NO;
    @try
    {
        [cls performSelector:NSSelectorFromString(@"darlingUnimplementedClassMessage")];
    }
    @catch (NSException *exception)
    {
        raised = YES;
    }
    expect(raised, [name stringByAppendingString:@" class messages still raise"]);
    [object release];
}

static void checkIvar(NSString *className, const char *ivarName)
{
    Class cls = NSClassFromString(className);
    expect(cls != Nil, [className stringByAppendingString:@" exists for ivar check"]);
    Ivar ivar = class_getInstanceVariable(cls, ivarName);
    expect(ivar != NULL, [className stringByAppendingFormat:@".%s ivar exists", ivarName]);
#if __OBJC2__
    NSString *sym = [NSString stringWithFormat:@"OBJC_IVAR_$_%@.%s", className, ivarName];
    void *addr = dlsym(RTLD_DEFAULT, [sym UTF8String]);
    expect(addr != NULL, [sym stringByAppendingString:@" symbol is exported"]);
    expect(*(const int32_t *)addr == ivar_getOffset(ivar),
           [sym stringByAppendingString:@" matches ivar_getOffset"]);
#endif
}

// Classes with API of their own or a superclass that applications use: a method that the class has keeps its signature,
// and an unknown one returns an object. The instance is not initialized, because some classes need arguments for that.
static void checkInheritedSignature(NSString *className)
{
    Class cls = NSClassFromString(className);
    expect(cls != Nil, [className stringByAppendingString:@" exists"]);
    id object = class_createInstance(cls, 0);
    const char *expected = [[NSObject instanceMethodSignatureForSelector:@selector(isEqual:)] methodReturnType];
    expect(strcmp([[object methodSignatureForSelector:@selector(isEqual:)] methodReturnType], expected) == 0,
           [className stringByAppendingString:@" keeps the signature of an inherited method"]);
    NSMethodSignature *unknown = [object methodSignatureForSelector:NSSelectorFromString(@"darlingOne:")];
    expect([unknown numberOfArguments] == 3 && strcmp([unknown methodReturnType], "@") == 0,
           [className stringByAppendingString:@" describes an unknown method"]);
    object_dispose(object);
}

static void checkImplemented(NSString *className)
{
    Class cls = NSClassFromString(className);
    expect(cls != Nil, [className stringByAppendingString:@" exists"]);
    id object = class_createInstance(cls, 0);
    expect([object methodSignatureForSelector:@selector(isEqual:)] != nil,
           [className stringByAppendingString:@" has the signature of an inherited method"]);
    expect([object methodSignatureForSelector:NSSelectorFromString(@"darlingOne:")] == nil,
           [className stringByAppendingString:@" has no signature for an unknown method"]);
    object_dispose(object);
}

static NSString *const inheritingClasses[] = {
    @"_NSRuleEditorViewSliceHolder", @"NSAccessibilityCustomChooser", @"NSAccessibilityCustomChooserItemResult",
    @"NSAccessibilityRemoteUIElement", @"NSButtonGroupTouchBarItem", @"NSCandidateListTouchBarItem",
    @"NSCarbonMenuImpl", @"NSCatalogColor", @"NSClickGestureRecognizer", @"NSColorPickerTouchBarItem",
    @"NSColorScaleSliderCell", @"NSCustomTouchBarItem", @"NSGroupTouchBarItem", @"NSIBHelpConnector",
    @"NSMovieView", @"NSPopoverTouchBarItem", @"NSPredicateEditor", @"NSPulseGestureRecognizer",
    @"NSRuleEditorViewSliceRow", @"NSSharingServicePickerTouchBarItem", @"NSSliderTouchBarItem",
    @"NSSpaceTouchBarItem", @"NSSplitViewController", @"NSSplitViewItem", @"NSStoryboardControllerPlaceholder",
    @"NSTokenAttachment", @"NSTouchBar", @"NSTouchBarItem", @"NSTouchBarItemContainerView", @"NSTouchBarView",
    @"NSTouchDevice",
};

// These were stubs as well and are implemented now: a message they do not know is an error again.
static NSString *const implementedClasses[] = {
    @"NSAlignmentFeedbackFilter", @"NSCollectionViewGridLayout", @"NSMagnificationGestureRecognizer",
    @"NSOpenGLLayer", @"NSPressGestureRecognizer", @"NSRotationGestureRecognizer", @"NSScrubber",
    @"NSScrubberArrangedView", @"NSScrubberFlowLayout", @"NSScrubberItemView", @"NSScrubberLayout",
    @"NSScrubberProportionalLayout", @"NSScrubberSelectionStyle", @"NSScrubberTextItemView", @"NSSliderAccessory",
    @"NSSliderAccessoryBehavior", @"NSSpeechSynthesizer",
};

int main(void)
{
    @autoreleasepool
    {
        checkStub(@"NSSeparatorToolbarItem", [NSToolbarItem class]);
        checkStub(@"NSGlassView", [NSView class]);
        checkStub(@"NSPreferences", [NSObject class]);
        checkStub(@"NSPreferencesModule", [NSObject class]);
        checkStub(@"NSGlassContainerView", [NSView class]);
        checkStub(@"_NS1DVelocityFilter", [NSObject class]);
#if __OBJC2__
        checkStub(@"NSSharingServiceItemProvider", [NSItemProvider class]);
#endif
        checkStub(@"NSInspectorBar", [NSObject class]);
        checkStub(@"__NSInspectorBarItemController", [NSObject class]);
        checkStub(@"NSImageTextFieldCell", [NSTextFieldCell class]);
        checkStub(@"_NSTextFormattingViewController", [NSViewController class]);
        checkStub(@"_NSTextFormattingViewControllerComponentGroup", [NSObject class]);
        checkStub(@"_NSTextFormattingViewControllerConfiguration", [NSObject class]);
        checkStub(@"NSTokenAttachmentCell", [NSTextAttachmentCell class]);
        checkStub(@"NSEmojiImageAsset", [NSObject class]);
        checkStub(@"NSEmojiImageStrike", [NSObject class]);
        checkStub(@"_NSCloudSharingParticipantDetails", [NSObject class]);
        checkStubSignatures(@"NSGlassView");
        checkStubSignatures(@"NSPreferences");
        checkStubSignatures(@"NSTokenAttachmentCell");
        // An inherited method keeps the signature that it has in the superclass.
        id tokenCell = [[[NSClassFromString(@"NSTokenAttachmentCell") alloc] init] autorelease];
        expect([[tokenCell methodSignatureForSelector:@selector(cellSize)] methodReturnLength] == sizeof(NSSize),
               @"NSTokenAttachmentCell cellSize returns a size");
        for (size_t i = 0; i < sizeof(inheritingClasses) / sizeof(inheritingClasses[0]); i++)
            checkInheritedSignature(inheritingClasses[i]);
        for (size_t i = 0; i < sizeof(implementedClasses) / sizeof(implementedClasses[0]); i++)
            checkImplemented(implementedClasses[i]);
        checkIvar(@"NSPreferences", "_currentModule");
        checkIvar(@"NSPreferences", "_preferencesPanel");
        checkIvar(@"NSPreferencesModule", "_preferencesView");
        NSLog(@"PASS: stub classes");
    }
    return 0;
}
