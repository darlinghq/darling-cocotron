// Standalone regression test for NSOpenPanel file-package selection,
// _acceptablePaths, treatsFilePackagesAsDirectories, and _NSSavePanelNavigation.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <unistd.h>

static int failures = 0;

#define CHECK(cond, msg)                                                       \
    do {                                                                       \
        if (!(cond)) {                                                         \
            fprintf(stderr, "FAIL line %d: %s\n", __LINE__, (msg));            \
            failures++;                                                        \
        }                                                                      \
    } while (0)

@interface NSSavePanel (TestAccess)
- (BOOL) _canSelectURL: (NSURL *) url isDirectory: (BOOL) isDirectory;
- (NSArray *) _acceptablePaths;
- (IBAction) _selectFile: (id) sender;
@end

@interface _NSSavePanelNavigation : NSObject
+ (_NSSavePanelNavigation *) navigationForPanel: (NSSavePanel *) panel;
- (NSURL *) selectedFolderToOpen;
- (IBAction) _listDoubleClicked: (id) sender;
- (BOOL) outlineView: (NSOutlineView *) outlineView shouldSelectItem: (NSURL *) item;
@end

static NSDictionary *gInfoDict = nil;
static IMP gOrigInfoIMP = NULL;

static id SwizzledInfoDictionary(id self, SEL _cmd) {
    if (self == [NSBundle mainBundle] && gInfoDict != nil)
        return gInfoDict;
    return ((id (*)(id, SEL)) gOrigInfoIMP)(self, _cmd);
}

@interface VetoDelegate : NSObject <NSOpenSavePanelDelegate> {
@public
    NSString *vetoedName;
}
@end

@implementation VetoDelegate
- (BOOL) panel: (id) sender shouldEnableURL: (NSURL *) url {
    return vetoedName == nil || ![[url lastPathComponent] isEqualToString: vetoedName];
}
@end

static NSOutlineView *FindOutlineView(NSView *root) {
    if ([root isKindOfClass: [NSOutlineView class]])
        return (NSOutlineView *) root;
    for (NSView *sub in [root subviews]) {
        NSOutlineView *found = FindOutlineView(sub);
        if (found != nil)
            return found;
    }
    return nil;
}

static NSInteger RowNamed(NSOutlineView *list, NSString *name) {
    for (NSInteger i = 0; i < [list numberOfRows]; i++) {
        id item = [list itemAtRow: i];
        if ([[item lastPathComponent] isEqualToString: name])
            return i;
    }
    return -1;
}

static void SpinRunLoop(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop]
            runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static void ClickRow(NSWindow *panel, NSTableView *table, NSInteger row, NSInteger clickCount) {
    NSRect rect = [table rectOfRow: row];
    NSPoint point = [table convertPoint: NSMakePoint(NSMinX(rect) + 20, NSMidY(rect)) toView: nil];
    NSEvent *up = [NSEvent mouseEventWithType: NSLeftMouseUp location: point modifierFlags: 0
                                     timestamp: 0 windowNumber: [panel windowNumber] context: nil
                                   eventNumber: 0 clickCount: clickCount pressure: 0];
    NSEvent *down = [NSEvent mouseEventWithType: NSLeftMouseDown location: point modifierFlags: 0
                                       timestamp: 0 windowNumber: [panel windowNumber] context: nil
                                     eventNumber: 0 clickCount: clickCount pressure: 1];
    [NSApp postEvent: up atStart: NO];
    [panel sendEvent: down];
    SpinRunLoop(0.15);
}

static void DoubleClickRow(NSWindow *panel, NSTableView *table, NSInteger row) {
    ClickRow(panel, table, row, 1);
    ClickRow(panel, table, row, 2);
}

int main(void) {
    @autoreleasepool {
        Method m = class_getInstanceMethod([NSBundle class], @selector(infoDictionary));
        gOrigInfoIMP = method_getImplementation(m);
        method_setImplementation(m, (IMP) SwizzledInfoDictionary);

        [NSApplication sharedApplication];
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *sub = [[NSTemporaryDirectory() stringByResolvingSymlinksInPath]
                stringByAppendingPathComponent:
                        [NSString stringWithFormat: @"openpanel-pkg-test-%d", getpid()]];
        NSString *pkg = [sub stringByAppendingPathComponent: @"Sample.mydocpkg"];
        NSString *otherPkg = [sub stringByAppendingPathComponent: @"Other.bundle"];
        NSString *plainDir = [sub stringByAppendingPathComponent: @"SubFolder"];
        NSString *txtFile = [sub stringByAppendingPathComponent: @"readme.txt"];
        NSString *pngFile = [sub stringByAppendingPathComponent: @"pic.png"];

        [fm createDirectoryAtPath: [pkg stringByAppendingPathComponent: @"Contents"]
                withIntermediateDirectories: YES attributes: nil error: NULL];
        [fm createDirectoryAtPath: otherPkg withIntermediateDirectories: YES attributes: nil error: NULL];
        [fm createDirectoryAtPath: plainDir withIntermediateDirectories: YES attributes: nil error: NULL];
        [@"a" writeToFile: txtFile atomically: NO encoding: NSUTF8StringEncoding error: NULL];
        [@"b" writeToFile: pngFile atomically: NO encoding: NSUTF8StringEncoding error: NULL];

        gInfoDict = [@{
            @"CFBundleDocumentTypes" : @[
                @{
                    @"CFBundleTypeName" : @"My Package",
                    @"CFBundleTypeExtensions" : @[ @"mydocpkg" ],
                    @"LSTypeIsPackage" : @YES,
                },
            ],
        } retain];

        NSOpenPanel *panel = [NSOpenPanel openPanel];
        [panel setDirectoryURL: [NSURL fileURLWithPath: sub isDirectory: YES]];
        [panel setCanChooseFiles: YES];
        [panel setCanChooseDirectories: NO];
        [panel setAllowsMultipleSelection: YES];
        [panel setAllowedFileTypes: @[ @"mydocpkg", @"txt" ]];
        [panel setTreatsFilePackagesAsDirectories: NO];

        NSURL *pkgURL = [NSURL fileURLWithPath: pkg isDirectory: YES];
        NSURL *otherPkgURL = [NSURL fileURLWithPath: otherPkg isDirectory: YES];
        NSURL *dirURL = [NSURL fileURLWithPath: plainDir isDirectory: YES];
        NSURL *txtURL = [NSURL fileURLWithPath: txtFile isDirectory: NO];
        NSURL *pngURL = [NSURL fileURLWithPath: pngFile isDirectory: NO];

        CHECK([panel _canSelectURL: pkgURL isDirectory: YES], "matching package selectable when canChooseFiles=YES");
        CHECK(![panel _canSelectURL: otherPkgURL isDirectory: YES], "non-matching package not selectable when canChooseDirectories=NO");
        CHECK([panel _canSelectURL: dirURL isDirectory: YES], "plain folder selectable for navigation");
        CHECK([panel _canSelectURL: txtURL isDirectory: NO], "matching file selectable");
        CHECK(![panel _canSelectURL: pngURL isDirectory: NO], "non-matching file not selectable");

        [panel setCanChooseDirectories: YES];
        CHECK([panel _canSelectURL: otherPkgURL isDirectory: YES], "non-matching package selectable when canChooseDirectories=YES");
        [panel setCanChooseDirectories: NO];

        [panel setTreatsFilePackagesAsDirectories: YES];
        CHECK([panel _canSelectURL: otherPkgURL isDirectory: YES], "package selectable as folder when treatsFilePackagesAsDirectories=YES");
        [panel setTreatsFilePackagesAsDirectories: NO];

        __block NSInteger modalCode = -1;
        [panel beginWithCompletionHandler: ^(NSModalResponse r) { modalCode = r; }];
        SpinRunLoop(0.3);

        NSOutlineView *list = FindOutlineView([panel contentView]);
        _NSSavePanelNavigation *nav = [_NSSavePanelNavigation navigationForPanel: panel];
        CHECK(list != nil && nav != nil, "panel has outline view and navigation");
        if (list != nil && nav != nil) {
            NSInteger pkgRow = RowNamed(list, @"Sample.mydocpkg");
            NSInteger otherPkgRow = RowNamed(list, @"Other.bundle");
            NSInteger dirRow = RowNamed(list, @"SubFolder");
            NSInteger txtRow = RowNamed(list, @"readme.txt");
            NSInteger pngRow = RowNamed(list, @"pic.png");
            CHECK(pkgRow >= 0 && otherPkgRow >= 0 && dirRow >= 0 && txtRow >= 0 && pngRow >= 0,
                  "all fixture rows appear in outline view");

            NSMutableIndexSet *rows = [NSMutableIndexSet indexSet];
            [rows addIndex: (NSUInteger) pkgRow];
            [rows addIndex: (NSUInteger) otherPkgRow];
            [rows addIndex: (NSUInteger) dirRow];
            [rows addIndex: (NSUInteger) txtRow];
            [rows addIndex: (NSUInteger) pngRow];
            [list selectRowIndexes: rows byExtendingSelection: NO];
            NSArray *accepted = [panel _acceptablePaths];
            CHECK([accepted containsObject: pkg], "_acceptablePaths accepts matching package");
            CHECK([accepted containsObject: txtFile], "_acceptablePaths accepts matching file");
            CHECK(![accepted containsObject: otherPkg], "_acceptablePaths rejects non-matching package");
            CHECK(![accepted containsObject: plainDir], "_acceptablePaths rejects plain dir");
            CHECK(![accepted containsObject: pngFile], "_acceptablePaths rejects non-matching file");

            VetoDelegate *delegate = [[VetoDelegate new] autorelease];
            delegate->vetoedName = @"Sample.mydocpkg";
            [panel setDelegate: delegate];
            CHECK(![[panel _acceptablePaths] containsObject: pkg],
                  "_acceptablePaths respects delegate panel:shouldEnableURL:");
            [panel setDelegate: nil];

            NSURL *listedOtherPkg = [list itemAtRow: otherPkgRow];
            CHECK(![nav outlineView: list shouldSelectItem: listedOtherPkg],
                  "non-matching package disabled in outline view when treatsFilePackagesAsDirectories=NO");
            [list selectRowIndexes: [NSIndexSet indexSetWithIndex: (NSUInteger) pkgRow] byExtendingSelection: NO];
            CHECK([nav selectedFolderToOpen] == nil, "selectedFolderToOpen returns nil for package by default");

            [panel setTreatsFilePackagesAsDirectories: YES];
            CHECK([nav outlineView: list shouldSelectItem: listedOtherPkg],
                  "non-matching package becomes selectable live when treatsFilePackagesAsDirectories=YES");
            CHECK([[panel _acceptablePaths] count] == 0, "package not accepted as file when treatsFilePackagesAsDirectories=YES");
            CHECK([[[nav selectedFolderToOpen] path] isEqualToString: pkg],
                  "selectedFolderToOpen returns package when treatsFilePackagesAsDirectories=YES");

            [panel _selectFile: nil];
            SpinRunLoop(0.2);
            CHECK(modalCode == -1, "panel stays open after entering package");
            CHECK([[[[panel directoryURL] path] stringByStandardizingPath]
                    isEqualToString: [pkg stringByStandardizingPath]],
                  "panel entered package directory when treatsFilePackagesAsDirectories=YES");

            [panel setTreatsFilePackagesAsDirectories: NO];
            [panel setDirectoryURL: [NSURL fileURLWithPath: sub isDirectory: YES]];
            SpinRunLoop(0.2);
            pkgRow = RowNamed(list, @"Sample.mydocpkg");
            [list selectRowIndexes: [NSIndexSet indexSetWithIndex: (NSUInteger) pkgRow] byExtendingSelection: NO];
            [panel _selectFile: nil];
            SpinRunLoop(0.2);
            CHECK(modalCode == NSModalResponseOK, "panel accepted matching package");
            CHECK([[panel filenames] isEqualToArray: @[ pkg ]], "panel recorded chosen package path");

            NSOpenPanel *dcPanel = [NSOpenPanel openPanel];
            [dcPanel setDirectoryURL: [NSURL fileURLWithPath: sub isDirectory: YES]];
            [dcPanel setCanChooseFiles: YES];
            [dcPanel setCanChooseDirectories: NO];
            [dcPanel setAllowedFileTypes: @[ @"mydocpkg" ]];
            [dcPanel setTreatsFilePackagesAsDirectories: YES];
            __block NSInteger dcCode = -1;
            [dcPanel beginWithCompletionHandler: ^(NSModalResponse r) { dcCode = r; }];
            SpinRunLoop(0.3);
            NSOutlineView *dcList = FindOutlineView([dcPanel contentView]);
            NSInteger dcPkgRow = RowNamed(dcList, @"Sample.mydocpkg");
            CHECK(dcPkgRow >= 0, "package row present for double-click test");
            if (dcPkgRow >= 0) {
                DoubleClickRow(dcPanel, dcList, dcPkgRow);
                CHECK(dcCode == -1, "double-click enters package instead of accepting when treatsFilePackagesAsDirectories=YES");
                CHECK([[[[dcPanel directoryURL] path] stringByStandardizingPath]
                        isEqualToString: [pkg stringByStandardizingPath]],
                      "double-click changed directory into package");

                [dcPanel setTreatsFilePackagesAsDirectories: NO];
                [dcPanel setDirectoryURL: [NSURL fileURLWithPath: sub isDirectory: YES]];
                SpinRunLoop(0.2);
                dcPkgRow = RowNamed(dcList, @"Sample.mydocpkg");
                DoubleClickRow(dcPanel, dcList, dcPkgRow);
                CHECK(dcCode == NSModalResponseOK, "double-click accepts package when treatsFilePackagesAsDirectories=NO");
                CHECK([[dcPanel filenames] isEqualToArray: @[ pkg ]], "double-click recorded package path");
            }

            [panel setCanChooseFiles: NO];
            [panel setCanChooseDirectories: YES];
            [panel setAllowsMultipleSelection: NO];
            [panel setTreatsFilePackagesAsDirectories: NO];
            [panel setDirectoryURL: [NSURL fileURLWithPath: sub isDirectory: YES]];
            SpinRunLoop(0.2);
            NSInteger dirSelectRow = RowNamed(list, @"SubFolder");
            NSInteger otherSelectRow = RowNamed(list, @"Other.bundle");
            NSInteger txtSelectRow = RowNamed(list, @"readme.txt");
            if (dirSelectRow >= 0 && otherSelectRow >= 0 && txtSelectRow >= 0) {
                NSMutableIndexSet *dirAndFile = [NSMutableIndexSet indexSet];
                [dirAndFile addIndex: (NSUInteger) otherSelectRow];
                [dirAndFile addIndex: (NSUInteger) dirSelectRow];
                [dirAndFile addIndex: (NSUInteger) txtSelectRow];
                [list setAllowsMultipleSelection: YES];
                [list selectRowIndexes: dirAndFile byExtendingSelection: NO];
                NSArray *dirAccepted = [panel _acceptablePaths];
                CHECK([dirAccepted containsObject: otherPkg], "package accepted when canChooseDirectories=YES");
                CHECK([dirAccepted containsObject: plainDir], "plain dir accepted when canChooseDirectories=YES");
                CHECK(![dirAccepted containsObject: txtFile], "file rejected when canChooseFiles=NO");
                [panel _selectFile: nil];
                SpinRunLoop(0.2);
                CHECK([[panel filenames] count] == 1, "allowsMultipleSelection=NO clamps accepted paths to one item");
            }
        }

        [fm removeItemAtPath: sub error: NULL];
        [gInfoDict release];
        gInfoDict = nil;
    }
    if (failures == 0) {
        printf("PASS\n");
        return 0;
    }
    return 1;
}
