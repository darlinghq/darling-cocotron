#import <AppKit/NSGraphics.h>
#import <AppKit/NSMenuItem.h>
#import <AppKit/NSPasteboard.h>
#import <AppKit/NSTextFinder.h>
#import <Foundation/NSObjCRuntime.h>
#import "NSFindSearch.h"

@implementation NSTextFinder

- (void) dealloc {
    [_NSFindPanelController forgetTarget: self];
    NS_EXTRA_FREE(NSTextFinder, self);
    [super dealloc];
}

- (id<NSTextFinderClient>) client {
    return NS_EXTRA(NSTextFinder, self)->_client;
}

- (void) setClient: (id<NSTextFinderClient>) client {
    NS_EXTRA(NSTextFinder, self)->_client = client;
}

- (id<NSTextFinderBarContainer>) findBarContainer {
    return NS_EXTRA(NSTextFinder, self)->_findBarContainer;
}

- (void) setFindBarContainer: (id<NSTextFinderBarContainer>) container {
    NS_EXTRA(NSTextFinder, self)->_findBarContainer = container;
}

- (BOOL) isIncrementalSearchingEnabled {
    return NS_EXTRA(NSTextFinder, self)->_incrementalSearchingEnabled;
}

- (void) setIncrementalSearchingEnabled: (BOOL) enabled {
    NS_EXTRA(NSTextFinder, self)->_incrementalSearchingEnabled = enabled;
}

- (BOOL) incrementalSearchingShouldDimContentView {
    return NS_EXTRA(NSTextFinder, self)->_dimContentView;
}

- (void) setIncrementalSearchingShouldDimContentView: (BOOL) dim {
    NS_EXTRA(NSTextFinder, self)->_dimContentView = dim;
}

- (BOOL) findIndicatorNeedsUpdate {
    return NS_EXTRA(NSTextFinder, self)->_findIndicatorNeedsUpdate;
}

- (void) setFindIndicatorNeedsUpdate: (BOOL) needsUpdate {
    NS_EXTRA(NSTextFinder, self)->_findIndicatorNeedsUpdate = needsUpdate;
}

- (NSArray *) incrementalMatchRanges {
    return [NSArray array];
}

- (id) initWithCoder: (NSCoder *) coder {
    return [self init];
}

- (void) encodeWithCoder: (NSCoder *) coder {
}

// The client's selection: firstSelectedRange, else the first of selectedRanges, else an insertion point at 0.
static NSRange clientSelection(id client) {
    NSRange range = NSMakeRange(0, 0);
    if ([client respondsToSelector: @selector(firstSelectedRange)]) {
        range = [client firstSelectedRange];
    } else if ([client respondsToSelector: @selector(selectedRanges)]) {
        NSArray *ranges = [client selectedRanges];
        if ([ranges count] > 0)
            range = [[ranges objectAtIndex: 0] rangeValue];
    }
    // a stale selection past the end of the string becomes an insertion point at the end
    NSUInteger length = [client respondsToSelector: @selector(string)] ? [[client string] length] : 0;
    if (range.location > length)
        range = NSMakeRange(length, 0);
    else if (NSMaxRange(range) > length)
        range.length = length - range.location;
    return range;
}

static void logOnce(BOOL *logged, NSString *what) {
    if (*logged)
        return;
    *logged = YES;
    NSLog(@"NSTextFinder: %@", what);
}

static void findInDirection(id client, BOOL backwards) {
    static BOOL logged;
    if (![client respondsToSelector: @selector(string)]) {
        logOnce(&logged, @"the client does not answer -string, nothing to search");
        NSBeep();
        return;
    }
    if ([client respondsToSelector: @selector(isSelectable)] && ![client isSelectable])
        return;

    NSRange found;
    if (!_NSFindPanelSearch([client string], clientSelection(client), backwards, &found))
        return;
    if ([client respondsToSelector: @selector(setSelectedRanges:)])
        [client setSelectedRanges: [NSArray arrayWithObject: [NSValue valueWithRange: found]]];
    if ([client respondsToSelector: @selector(scrollRangeToVisible:)])
        [client scrollRangeToVisible: found];
}

- (void) performAction: (NSTextFinderAction) op {
    id client = [self client];
    if (client == nil)
        return;

    switch (op) {
    case NSTextFinderActionNextMatch:
        findInDirection(client, NO);
        break;
    case NSTextFinderActionPreviousMatch:
        findInDirection(client, YES);
        break;
    case NSTextFinderActionSetSearchString: {
        NSRange selection = clientSelection(client);
        if (selection.length > 0 && [client respondsToSelector: @selector(string)]) {
            NSString *text = [[client string] substringWithRange: selection];
            NSPasteboard *findPboard = [NSPasteboard pasteboardWithName: NSFindPboard];
            [findPboard declareTypes: [NSArray arrayWithObject: NSStringPboardType] owner: nil];
            [findPboard setString: text forType: NSStringPboardType];
        }
        break;
    }
    // Divergence: macOS shows a find bar in findBarContainer; Darling shows NSTextView's find panel, with or without a container.
    case NSTextFinderActionShowFindInterface:
        [_NSFindPanelController showFindPanelForTarget: self];
        break;
    case NSTextFinderActionHideFindInterface:
        [_NSFindPanelController hideFindPanelForTarget: self];
        break;
    default: {
        static BOOL logged;
        logOnce(&logged, [NSString stringWithFormat: @"action %ld is not supported", (long) op]);
        NSBeep();
        break;
    }
    }
}

- (BOOL) validateAction: (NSTextFinderAction) op {
    if ([self client] == nil)
        return NO;
    switch (op) {
    case NSTextFinderActionShowFindInterface:
    case NSTextFinderActionNextMatch:
    case NSTextFinderActionPreviousMatch:
    case NSTextFinderActionSetSearchString:
    case NSTextFinderActionHideFindInterface:
        return YES;
    default:
        return NO;
    }
}

// The panel's target protocol. NSFindPanelAction 1/2/3/7 equal NSTextFinderAction 1/2/3/7, so the tag passes through.
- (NSString *) string {
    id client = [self client];
    return [client respondsToSelector: @selector(string)] ? [client string] : @"";
}

- (NSRange) selectedRange {
    return clientSelection([self client]);
}

- (void) performFindPanelAction: (id) sender {
    NSTextFinderAction action = NSTextFinderActionShowFindInterface;
    if ([sender respondsToSelector: @selector(tag)])
        action = (NSTextFinderAction) [(NSMenuItem *) sender tag];
    [self performAction: action];
}

- (void) cancelFindIndicator {
}


- (void) noteClientStringWillChange {
}

+ (void) drawIncrementalMatchHighlightInRect: (NSRect) rect {
}

@end
