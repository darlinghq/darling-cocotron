// CFLAGS: -framework AppKit
// -[NSTextView completionsForPartialWordRange:indexOfSelectedItem:] offers the spell checker's completions.
// Darling installs no spell engine, so the test stands in for one.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
    if (!ok) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

@interface Engine : NSObject
@end

@implementation Engine
- (NSArray *) suggestCompletionsForPartialWordRange: (NSRange) range inString: (NSString *) string
                                           language: (NSString *) language
{
    return [[string substringWithRange: range] isEqualToString: @"wo"] ? @[ @"world", @"word" ] : @[];
}
@end

// Records the index it is handed.
@interface Delegate : NSObject <NSTextViewDelegate> {
@public
    NSInteger index;
}
@end

@implementation Delegate
- (NSArray *) textView: (NSTextView *) textView completions: (NSArray *) words
    forPartialWordRange: (NSRange) range indexOfSelectedItem: (NSInteger *) anIndex
{
    index = *anIndex;
    return words;
}
@end

static Engine *engine;

static id currentEngine(id self, SEL _cmd)
{
    return engine;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        method_setImplementation(class_getClassMethod([NSSpellChecker class],
                                                      NSSelectorFromString(@"_currentSpellEngine")),
                                 (IMP) currentEngine);
        engine = [Engine new];

        NSTextView *view = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)];
        view.string = @"Hello wo";
        // Containers without a text view, before the view looks for a document tag.
        NSLayoutManager *layout = [[NSLayoutManager alloc] init];
        [layout addTextContainer: [[NSTextContainer alloc] initWithContainerSize: NSMakeSize(100, 100)]];
        [view.textStorage addLayoutManager: layout];
        [view.layoutManager addTextContainer: [[NSTextContainer alloc] initWithContainerSize: NSMakeSize(100, 100)]];
        view.selectedRange = NSMakeRange(8, 0);
        [view complete: nil];
        expect([view.string isEqualToString: @"Hello world"], "complete: inserts the first completion");
        view.string = @"Hello wo";
        NSInteger index = -1;
        NSArray *completions = [view completionsForPartialWordRange: NSMakeRange(6, 2) indexOfSelectedItem: &index];
        expect([completions isEqual: (@[ @"world", @"word" ])], "the spell checker's completions");
        expect(index == 0, "the first completion is selected");

        Delegate *delegate = [[Delegate alloc] init];
        delegate->index = 7;
        view.delegate = delegate;
        index = 7;
        view.string = @"Hello xy";
        [view completionsForPartialWordRange: NSMakeRange(6, 2) indexOfSelectedItem: &index];
        expect(delegate->index == 0 && index == 0, "the delegate is handed the index 0");
    }

    printf("%s\n", failures ? "FAILED" : "ALL PASSED");
    return failures != 0;
}
