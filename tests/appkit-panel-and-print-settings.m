// Copyright (C) 2027 Lubos Dolezel
// guest test: settings of the open, save, print, page setup and color panels, of toolbars, pop-up buttons, sharing
// services, printers and print settings, and what the workspace answers where the host has the say. Defaults
// were observed on macOS 10.14.4, 26.7.3 and 27.3.
// Build: clang -framework AppKit appkit-panel-and-print-settings.m
#import <AppKit/AppKit.h>
#import <AppKit/NSUserInterfaceItemSearching.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

static void checkPrintAndPanels(void) {
    NSPrintInfo *info = [[NSPrintInfo alloc] init];
    CHECK(![info isSelectionOnly]);
    [info setSelectionOnly: YES];
    NSPrintInfo *copy = [info copy];
    CHECK([copy isSelectionOnly]);
    NSData *encoded = [NSKeyedArchiver archivedDataWithRootObject: info];
    NSPrintInfo *decoded = [NSKeyedUnarchiver unarchiveObjectWithData: encoded];
    CHECK([decoded isSelectionOnly]);
    CHECK(NSEqualSizes([decoded paperSize], [info paperSize]));
    NSPrinter *printer = [NSPrintInfo defaultPrinter];
    CHECK([NSPrinter printerWithName: @"missing-test-printer" domain: nil includeUnavailable: YES] == nil);
    // There is none on a system without printers.
    CHECK(printer == nil || [printer statusForTable: @"missing"] == NSPrinterTableNotFound);
    CHECK(![printer isKey: @"missing" inTable: @"missing"]);
    CHECK(![printer booleanForKey: @"missing" inTable: @"missing"]);
    CHECK([printer floatForKey: @"missing" inTable: @"missing"] == 0);
    CHECK([printer intForKey: @"missing" inTable: @"missing"] == 0);
    CHECK(NSIsEmptyRect([printer rectForKey: @"missing" inTable: @"missing"]));
    CHECK(NSEqualSizes([printer sizeForKey: @"missing" inTable: @"missing"], NSZeroSize));
    CHECK([printer stringForKey: @"missing" inTable: @"missing"] == nil);
    CHECK([printer stringListForKey: @"missing" inTable: @"missing"] == nil);
    CHECK(NSIsEmptyRect([printer imageRectForPaper: @"missing"]));
    CHECK(NSEqualSizes([NSPrintInfo sizeForPaperName: @"missing"], NSZeroSize));
    if (printer != nil) {
        [NSPrintInfo setDefaultPrinter: printer];
        CHECK([[NSPrintInfo defaultPrinter] isEqual: printer]);
        CHECK([printer acceptsBinary] && ![printer isOutputStackInReverseOrder]);
    }
    CHECK([[printer domain] length] == 0 && [[printer host] length] == 0 && [[printer note] length] == 0);
    CHECK(![printer isFontAvailable: @""]);
    (void) [printer isColor];
    NSPrintPanel *printPanel = [NSPrintPanel printPanel];
    CHECK([printPanel defaultButtonTitle] == nil);
    [printPanel setDefaultButtonTitle: @"Output"];
    CHECK([[printPanel defaultButtonTitle] isEqualToString: @"Output"]);
    [printPanel setDefaultButtonTitle: nil];
    CHECK([printPanel defaultButtonTitle] == nil);
    [printPanel setHelpAnchor: @"printing"];
    CHECK([[printPanel helpAnchor] isEqualToString: @"printing"]);
    [printPanel setJobStyleHint: NSPrintPhotoJobStyleHint];
    CHECK([[printPanel jobStyleHint] isEqualToString: NSPrintPhotoJobStyleHint]);
    NSPageLayout *layout = [NSPageLayout pageLayout];
    NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
    [layout setAccessoryView: view];
    CHECK([layout accessoryView] == view && [layout printInfo] == nil);
    [layout readPrintInfo];
    [layout writePrintInfo];
    [layout setAccessoryView: nil];
    // macOS lists a controller of its own for an accessory view, so this is a panel without one.
    layout = [NSPageLayout pageLayout];
    NSViewController *accessory = [[[NSViewController alloc] initWithNibName: nil bundle: nil] autorelease];
    [layout addAccessoryController: accessory];
    [layout addAccessoryController: accessory];
    CHECK([[layout accessoryControllers] count] == 2);
    [layout removeAccessoryController: accessory];
    CHECK([[layout accessoryControllers] count] == 0);
    NSPrintOperation *operation = [NSPrintOperation printOperationWithView: view];
    [operation setPrintInfo: info];
    CHECK([operation printInfo] == info);
    [operation setAccessoryView: view];
    CHECK([operation accessoryView] == view);
    [operation setPrintPanel: printPanel];
    CHECK([operation printPanel] == printPanel);
    NSPDFPanel *pdf = [NSPDFPanel panel];
    [operation setPDFPanel: pdf];
    CHECK([operation PDFPanel] == pdf);
    [operation setJobStyleHint: NSPrintPhotoJobStyleHint];
    CHECK([[operation jobStyleHint] isEqualToString: NSPrintPhotoJobStyleHint]);
    [printPanel setAccessoryView: view];
    CHECK([printPanel accessoryView] == view && [printPanel printInfo] == nil);
    [printPanel setAccessoryView: nil];
    CHECK([NSPrintOperation EPSOperationWithView: view insideRect: [view bounds]
                                         toPath: @"unused.eps" printInfo: info] != nil);
    [copy release];
    [info release];
}

static void checkAppAndControls(void) {
    NSSavePanel *save = [NSSavePanel savePanel];
    [save setAllowsOtherFileTypes: YES];
    CHECK([save allowsOtherFileTypes]);
    CHECK(![save showsContentTypes]);
    [save setShowsContentTypes: YES];
    CHECK([save showsContentTypes]);
    [save setCurrentContentType: nil];
    CHECK([save currentContentType] == nil);
#ifndef __ppc__
    NSArray *types = [NSArray arrayWithObjects: [UTType typeWithIdentifier: @"public.png"],
                                                [UTType typeWithIdentifier: @"public.jpeg"], nil];
    [save setAllowedContentTypes: types];
    CHECK([[save currentContentType] isEqual: [types objectAtIndex: 0]]);
    [save setCurrentContentType: [types objectAtIndex: 1]];
    CHECK([[save currentContentType] isEqual: [types objectAtIndex: 1]]);
    BOOL raised = NO;
    @try {
        [save setCurrentContentType: [UTType typeWithIdentifier: @"com.adobe.pdf"]];
    } @catch (NSException *exception) {
        raised = [[exception name] isEqualToString: NSInternalInconsistencyException];
    }
    CHECK(raised);
    [save setAllowedContentTypes: [NSArray array]];
#endif
    (void) [save isExpanded];
    [save selectText: nil];
    [save validateVisibleColumns];
    NSOpenPanel *open = [NSOpenPanel openPanel];
    CHECK([open canDownloadUbiquitousContents] && [open canResolveUbiquitousConflicts] && ![(NSSavePanel *) open showsContentTypes]);
    CHECK([open isExpanded]);
    [open setCanDownloadUbiquitousContents: NO];
    [open setCanResolveUbiquitousConflicts: NO];
    CHECK(![open canDownloadUbiquitousContents] && ![open canResolveUbiquitousConflicts]);

    NSMenu *menu = [[[NSMenu alloc] initWithTitle: @"Choice"] autorelease];
    [menu addItemWithTitle: @"Entry" action: NULL keyEquivalent: @""];
    NSPopUpButton *pop = [NSPopUpButton popUpButtonWithMenu: menu target: nil action: NULL];
    CHECK([pop menu] == menu && ![pop pullsDown]);
    [pop setAltersStateOfSelectedItem: NO];
    [pop setUsesItemFromMenu: NO];
    CHECK(![pop altersStateOfSelectedItem] && ![pop usesItemFromMenu]);
    NSPopUpButton *pull = [NSPopUpButton pullDownButtonWithTitle: @"Choice" menu: menu];
    CHECK([pull pullsDown] && [[pull title] isEqualToString: @"Choice"]);
    CHECK([menu numberOfItems] == 1 && [[[menu itemAtIndex: 0] title] isEqualToString: @"Entry"]);
    NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(10, 10)] autorelease];
    CHECK([[NSPopUpButton pullDownButtonWithImage: image menu: menu] pullsDown]);
    CHECK([[NSPopUpButton pullDownButtonWithTitle: @"Choice" image: image menu: menu] image] == image);

    NSToolbar *toolbar = [[[NSToolbar alloc] initWithIdentifier: @"test-toolbar"] autorelease];
    NSView *accessory = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
    [toolbar setFullScreenAccessoryView: accessory];
    [toolbar setFullScreenAccessoryViewMinHeight: 8];
    [toolbar setFullScreenAccessoryViewMaxHeight: 24];
    CHECK([toolbar fullScreenAccessoryView] == accessory);
    CHECK([toolbar fullScreenAccessoryViewMinHeight] == 8 && [toolbar fullScreenAccessoryViewMaxHeight] == 24);
    NSToolbarItem *toolbarItem = [[[NSToolbarItem alloc] initWithItemIdentifier: @"loose"] autorelease];
    CHECK(![toolbarItem isVisible]);

    NSSharingService *service = [[[NSSharingService alloc] initWithTitle: @"Test" image: [[[NSImage alloc] initWithSize: NSMakeSize(8, 8)] autorelease]
                                                         alternateImage: nil handler: ^{}] autorelease];
    NSMutableArray *recipients = [NSMutableArray arrayWithObject: @"test@example.invalid"];
    [service setRecipients: recipients];
    [recipients removeAllObjects];
    [service setSubject: @"Subject"];
    CHECK([[service recipients] count] == 1 && [[service subject] isEqualToString: @"Subject"]);
    CHECK([service accountName] == nil && [service permanentLink] == nil && [service messageBody] == nil);
    CHECK([[service attachmentFileURLs] count] == 0);
    NSSharingServicePicker *picker = [[[NSSharingServicePicker alloc] initWithItems: [NSArray array]] autorelease];
    CHECK([picker standardShareMenuItem] != nil);
}

static BOOL finds(NSString *words, NSString *title, NSUInteger from, NSRange expected) {
    NSRange found = NSMakeRange(77, 77);
    BOOL result = [NSApp searchString: words inUserInterfaceItemString: title
                          searchRange: NSMakeRange(from, [title length] - from) foundRange: &found];
    return result == (expected.location != NSNotFound) && NSEqualRanges(found, expected);
}

static void test_quirk_search_matches_word_beginnings(void) {
    NSRange none = NSMakeRange(NSNotFound, 0);
    NSString *accented = [NSString stringWithUTF8String: "Caf\303\251"];
    CHECK(finds(@"foo", @"a foo b", 0, NSMakeRange(2, 3)));
    CHECK(finds(@"FOO", @"a foo b", 0, NSMakeRange(2, 3)));
    CHECK(finds(@"oo", @"a foo b", 0, none));
    CHECK(finds(@"fo", @"foo foo", 1, NSMakeRange(4, 3)));
    CHECK(finds(@"foo", @"a foo b", 3, none));
    CHECK(finds(@"b", @"foo bar", 0, NSMakeRange(4, 3)));
    CHECK(finds(@"bar foo", @"foo bar", 0, NSMakeRange(0, 3)));
    CHECK(finds(@"foo bar", @"foo x bar", 0, NSMakeRange(0, 3)));
    CHECK(finds(@"foo zzz", @"foo bar", 0, none));
    CHECK(finds(@"f f", @"foo", 0, NSMakeRange(0, 3)));
    CHECK(finds(@" foo", @"foo", 0, NSMakeRange(0, 3)));
    CHECK(finds(@"b", @"a-b c", 0, NSMakeRange(2, 1)));
    CHECK(finds(@"b", @"a_b c", 0, none));
    CHECK(finds(@"bar", @"fooBar", 0, none));
    CHECK(finds(@"2", @"a 2b", 0, NSMakeRange(2, 2)));
    CHECK(finds(@"cafe", accented, 0, none));
    CHECK(finds(@"", @"abc", 0, none));
    CHECK(finds(@"a", @"", 0, none));
    CHECK([NSApp searchString: @"foo" inUserInterfaceItemString: @"foo" searchRange: NSMakeRange(0, 3) foundRange: NULL]);
    CHECK(![NSApp searchString: @"x" inUserInterfaceItemString: @"x" searchRange: NSMakeRange(0, NSUIntegerMax) foundRange: NULL]);
}

static void test_quirk_maximum_linear_exposure(void) {
    NSColorPanel *panel = [NSColorPanel sharedColorPanel];
    CHECK([panel maximumLinearExposure] == 0);
    [panel setMaximumLinearExposure: 2];
    CHECK([panel maximumLinearExposure] == 2);
    [panel setMaximumLinearExposure: 0.5];
    CHECK([panel maximumLinearExposure] == 2);
    [panel setMaximumLinearExposure: 1];
    [panel setMaximumLinearExposure: -1];
    CHECK([panel maximumLinearExposure] == 1);
}

static NSToolbarItemGroup *groupWithMode(NSToolbarItemGroupSelectionMode mode) {
    return [NSToolbarItemGroup groupWithItemIdentifier: @"group"
                                                titles: [NSArray arrayWithObjects: @"A", @"B", @"C", nil]
                                         selectionMode: mode labels: nil target: nil action: NULL];
}

static BOOL selectionIs(NSToolbarItemGroup *group, BOOL a, BOOL b, BOOL c, NSInteger index) {
    return [group isSelectedAtIndex: 0] == a && [group isSelectedAtIndex: 1] == b && [group isSelectedAtIndex: 2] == c &&
           [group selectedIndex] == index;
}

static void test_quirk_toolbar_group_selection(void) {
    NSToolbarItemGroup *group = groupWithMode(NSToolbarItemGroupSelectionModeSelectOne);
    [group setSelected: YES atIndex: 1];
    [group setSelected: YES atIndex: 2];
    CHECK(selectionIs(group, NO, NO, YES, 2));
    [group setSelected: NO atIndex: 2];
    CHECK(selectionIs(group, NO, NO, YES, 2));
    group = groupWithMode(NSToolbarItemGroupSelectionModeSelectAny);
    [group setSelected: YES atIndex: 1];
    [group setSelected: YES atIndex: 2];
    CHECK(selectionIs(group, NO, YES, YES, 2));
    [group setSelected: NO atIndex: 2];
    CHECK(selectionIs(group, NO, YES, NO, 2));
    group = groupWithMode(NSToolbarItemGroupSelectionModeMomentary);
    [group setSelected: YES atIndex: 1];
    CHECK(selectionIs(group, NO, NO, NO, -1));
    for (int i = 0; i < 2; i++) {
        BOOL raised = NO;
        @try {
            if (i == 0)
                [group isSelectedAtIndex: 9];
            else
                [group setSelected: YES atIndex: 9];
        } @catch (NSException *exception) {
            raised = [[exception name] isEqualToString: NSRangeException];
        }
        CHECK(raised);
    }
}

static void checkWorkspaceAndController(void) {
    NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
    CHECK([workspace desktopImageOptionsForScreen: [NSScreen mainScreen]] == nil);
    NSError *error = nil;
    NSURL *url = [NSURL fileURLWithPath: @"/unused-darling-test-image.png"];
    // Not where it would change the desktop of a real session.
    if (access("/usr/libexec/darling", F_OK) == 0) {
        CHECK(![workspace setDesktopImageURL: url forScreen: [NSScreen mainScreen] options: [NSDictionary dictionary] error: &error]);
        CHECK(error != nil);
    }
    CHECK(![workspace showSearchResultsForQueryString: @""]);
    NSNumber *identifier = [NSNumber numberWithInt: -1];
    CHECK(![workspace launchAppWithBundleIdentifier: @"invalid.example.no-application"
                                           options: NSWorkspaceLaunchDefault
                    additionalEventParamDescriptor: nil launchIdentifier: &identifier]);
    CHECK(identifier == nil);
    CHECK([workspace URLForApplicationWithBundleIdentifier: @"invalid.example.no-application"] == nil);
    CHECK([[workspace URLsForApplicationsWithBundleIdentifier: @"invalid.example.no-application"] count] == 0);

    NSDocumentController *controller = [[[NSDocumentController alloc] init] autorelease];
    [controller setShouldCreateUI: NO];
    CHECK(![controller shouldCreateUI]);
    CHECK([controller makeDocumentWithContentsOfURL: url ofType: @"invalid.example.document"] == nil);
    CHECK([controller openDocumentWithContentsOfURL: url display: NO] == nil);
    CHECK(![controller allowsAutomaticShareMenu]);
    CHECK([controller standardShareMenuItem] != nil);
    CHECK(![[NSHelpManager sharedHelpManager] registerBooksInBundle: [NSBundle mainBundle]]);
    CHECK([NSApp isProtectedDataAvailable]);

    Class cls = objc_getClass("NSPersistentDocument");
    if (cls != Nil) {
        id persistent = [[[cls alloc] init] autorelease];
        SEL configure = sel_registerName("configurePersistentStoreCoordinatorForURL:ofType:error:");
        if (persistent != nil && [persistent respondsToSelector: configure]) {
            BOOL (*configureStore)(id, SEL, NSURL *, NSString *, NSError **) =
                    (BOOL (*)(id, SEL, NSURL *, NSString *, NSError **)) [persistent methodForSelector: configure];
            error = nil;
            CHECK(!configureStore(persistent, configure, url, @"invalid.example.store", &error));
            CHECK(error != nil);
        }
    }
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    checkPrintAndPanels();
    test_quirk_maximum_linear_exposure();
    test_quirk_search_matches_word_beginnings();
    test_quirk_toolbar_group_selection();
    checkWorkspaceAndController();
    checkAppAndControls();
    [pool drain];
    if (failures == 0)
        printf("PASS appkit-panel-and-print-settings\n");
    return failures != 0;
}
