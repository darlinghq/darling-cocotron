// Regression test for NSSpellChecker -spellingPanel when NSSpellingViewController.nib is absent.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures = 0;

#define CHECK(cond)                                                            \
    do {                                                                       \
        if (!(cond)) {                                                         \
            fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond);            \
            failures++;                                                        \
        }                                                                      \
    } while (0)

static NSTextField *findEditableField(NSView *root) {
    if ([root isKindOfClass: [NSTextField class]] && [(NSTextField *) root isEditable])
        return (NSTextField *) root;
    for (NSView *sub in [root subviews]) {
        NSTextField *found = findEditableField(sub);
        if (found != nil)
            return found;
    }
    return nil;
}

static NSTextField *findStaticLabel(NSView *root) {
    if ([root isKindOfClass: [NSTextField class]] && ![(NSTextField *) root isEditable])
        return (NSTextField *) root;
    for (NSView *sub in [root subviews]) {
        NSTextField *found = findStaticLabel(sub);
        if (found != nil)
            return found;
    }
    return nil;
}

static NSTableView *findTableView(NSView *root) {
    if ([root isKindOfClass: [NSTableView class]])
        return (NSTableView *) root;
    for (NSView *sub in [root subviews]) {
        NSTableView *found = findTableView(sub);
        if (found != nil)
            return found;
    }
    return nil;
}

static NSButton *findButtonByTitle(NSView *root, NSString *title) {
    if ([root isKindOfClass: [NSButton class]] &&
        [[(NSButton *) root title] isEqualToString: title])
        return (NSButton *) root;
    for (NSView *sub in [root subviews]) {
        NSButton *found = findButtonByTitle(sub, title);
        if (found != nil)
            return found;
    }
    return nil;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSSpellChecker *checker = [NSSpellChecker sharedSpellChecker];
        CHECK(checker != nil);

        NSPanel *panel = nil;
        BOOL raised = NO;
        @try {
            panel = [checker spellingPanel];
        } @catch (NSException *ex) {
            fprintf(stderr, "EXCEPTION spellingPanel: %s: %s\n",
                    [[ex name] UTF8String], [[ex reason] UTF8String]);
            raised = YES;
        }
        CHECK(!raised);
        CHECK(panel != nil && [panel isKindOfClass: [NSPanel class]]);
        CHECK([checker spellingPanel] == panel);
        CHECK([panel frame].size.width >= 400.0 && [panel frame].size.height >= 200.0);

        NSView *cv = [panel contentView];
        NSTextField *wordField = findEditableField(cv);
        NSTextField *hintLabel = findStaticLabel(cv);
        NSTableView *tableView = findTableView(cv);
        CHECK(wordField != nil);
        CHECK(hintLabel != nil);
        CHECK(tableView != nil);
        CHECK([[tableView tableColumns] count] == 1);
        CHECK([tableView dataSource] != nil);
        CHECK([tableView delegate] != nil);
        CHECK([tableView numberOfRows] >= 0);
        CHECK([hintLabel isHidden]);

        struct {
            NSString *title;
            const char *selName;
        } expectedButtons[] = {
            { @"Change", "change:" },
            { @"Find Next", "findNext:" },
            { @"Ignore", "ignore:" },
            { @"Learn", "learn:" },
            { @"Guess", "guess:" },
        };
        for (size_t i = 0; i < sizeof(expectedButtons) / sizeof(expectedButtons[0]); i++) {
            NSButton *btn = findButtonByTitle(cv, expectedButtons[i].title);
            CHECK(btn != nil);
            CHECK([btn target] != nil);
            CHECK([btn action] == sel_registerName(expectedButtons[i].selName));
        }

        raised = NO;
        @try {
            [checker updateSpellingPanelWithMisspelledWord: @"teh"];
        } @catch (NSException *ex) {
            fprintf(stderr, "EXCEPTION update 'teh': %s: %s\n",
                    [[ex name] UTF8String], [[ex reason] UTF8String]);
            raised = YES;
        }
        CHECK(!raised);
        CHECK([[wordField stringValue] isEqualToString: @"teh"]);
        CHECK(![hintLabel isHidden]);
        CHECK([tableView numberOfRows] >= 0);

        raised = NO;
        @try {
            [checker updateSpellingPanelWithMisspelledWord: @""];
        } @catch (NSException *ex) {
            fprintf(stderr, "EXCEPTION update '': %s: %s\n",
                    [[ex name] UTF8String], [[ex reason] UTF8String]);
            raised = YES;
        }
        CHECK(!raised);
        CHECK([[wordField stringValue] isEqualToString: @""]);
        CHECK([hintLabel isHidden]);
        CHECK([tableView numberOfRows] == 0);

        raised = NO;
        @try {
            [checker updateSpellingPanelWithMisspelledWord: nil];
        } @catch (NSException *ex) {
            fprintf(stderr, "EXCEPTION update nil: %s: %s\n",
                    [[ex name] UTF8String], [[ex reason] UTF8String]);
            raised = YES;
        }
        CHECK(!raised);
        CHECK([[wordField stringValue] isEqualToString: @""]);
        CHECK([hintLabel isHidden]);
        CHECK([tableView numberOfRows] == 0);

        // Verify dealloc detaches table dataSource/delegate and button targets even if view outlives controller.
        Class vcClass = NSClassFromString(@"NSSpellingViewController");
        CHECK(vcClass != Nil);
        if (vcClass != Nil) {
            NSViewController *vc = nil;
            NSView *vcView = nil;
            NSTableView *vcTable = nil;
            NSButton *vcBtn = nil;
            // The references are weak: reading one keeps the controller until the pool is drained
            @autoreleasepool {
                vc = [[vcClass alloc] initWithNibName: @"NSSpellingViewController"
                                                                 bundle: [NSBundle bundleForClass: vcClass]];
                vcView = [[vc view] retain];
                vcTable = findTableView(vcView);
                vcBtn = findButtonByTitle(vcView, @"Change");
                CHECK(vcTable != nil && [vcTable dataSource] == (id) vc && [vcTable delegate] == (id) vc);
                CHECK(vcBtn != nil && [vcBtn target] == vc);
            }
            [vc release];
            CHECK([vcTable dataSource] == nil && [vcTable delegate] == nil);
            CHECK([vcBtn target] == nil);
            [vcView release];
        }
    }
    if (failures == 0)
        printf("PASS: appkit-spelling-panel\n");
    return failures ? 1 : 0;
}
