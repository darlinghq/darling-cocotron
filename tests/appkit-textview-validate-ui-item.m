#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures = 0;

static void reportCheck(const char *label, BOOL ok)
{
    printf("%s: %s\n", ok ? "PASS" : "FAIL", label);
    if (!ok)
        failures++;
}

@interface PlainValidatedItem : NSObject <NSValidatedUserInterfaceItem> {
    SEL _action;
    NSInteger _tag;
}
- (instancetype)initWithAction:(SEL)action tag:(NSInteger)tag;
@end

@implementation PlainValidatedItem
- (instancetype)initWithAction:(SEL)action tag:(NSInteger)tag
{
    self = [super init];
    if (self != nil) {
        _action = action;
        _tag = tag;
    }
    return self;
}

- (SEL)action
{
    return _action;
}

- (NSInteger)tag
{
    return _tag;
}
@end

static BOOL validateUI(NSTextView *view, SEL action, NSInteger tag)
{
    PlainValidatedItem *item = [[PlainValidatedItem alloc] initWithAction:action tag:tag];
    BOOL result = [view validateUserInterfaceItem:item];
    [item release];
    return result;
}

static BOOL validateMenu(NSTextView *view, SEL action, NSInteger tag, NSControlStateValue *outState)
{
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:@"Test" action:action keyEquivalent:@""];
    [item setTag:tag];
    [item setState:NSOffState];
    BOOL result = [view validateMenuItem:item];
    if (outState != NULL)
        *outState = [item state];
    [item release];
    return result;
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSTextView *view = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];

    reportCheck("NSTextView conforms to NSUserInterfaceValidations",
          [NSTextView conformsToProtocol:@protocol(NSUserInterfaceValidations)]);
    reportCheck("NSTextView responds to validateUserInterfaceItem:",
          [view respondsToSelector:@selector(validateUserInterfaceItem:)]);
    id nilItem = nil;
    reportCheck("validateUserInterfaceItem:nil returns NO",
          ![view validateUserInterfaceItem:nilItem]);
    reportCheck("validateUserInterfaceItem: with NULL action returns NO",
          !validateUI(view, NULL, 0));

    // Selectable, editable, empty text: selectAll: and paste: enabled; copy: and cut: disabled.
    [view setEditable:YES];
    [view setString:@""];
    reportCheck("selectAll: enabled on empty selectable view",
          validateUI(view, @selector(selectAll:), 0));
    reportCheck("paste: enabled on editable view",
          validateUI(view, @selector(paste:), 0));
    reportCheck("copy: disabled without selection",
          !validateUI(view, @selector(copy:), 0));
    reportCheck("cut: disabled without selection",
          !validateUI(view, @selector(cut:), 0));

    // Non-empty text with selection.
    [view setString:@"hello"];
    [view setSelectedRange:NSMakeRange(1, 3)];
    reportCheck("copy: enabled with selection",
          validateUI(view, @selector(copy:), 0));
    reportCheck("cut: enabled with selection on editable view",
          validateUI(view, @selector(cut:), 0));
    reportCheck("performFindPanelAction:SetFindString enabled with selection",
          validateUI(view, @selector(performFindPanelAction:), NSFindPanelActionSetFindString));

    // Read-only but selectable.
    [view setEditable:NO];
    reportCheck("read-only selectable view disables cut:",
          !validateUI(view, @selector(cut:), 0));
    reportCheck("read-only selectable view disables paste:",
          !validateUI(view, @selector(paste:), 0));
    reportCheck("read-only selectable view keeps copy: enabled",
          validateUI(view, @selector(copy:), 0));
    reportCheck("read-only selectable view keeps selectAll: enabled",
          validateUI(view, @selector(selectAll:), 0));

    // Unselectable clears editable and disables selectAll:, copy:, cut:, paste:.
    [view setEditable:YES];
    [view setSelectable:NO];
    reportCheck("setSelectable:NO clears editable",
          ![view isEditable] && ![view isSelectable]);
    reportCheck("unselectable view disables selectAll:",
          !validateUI(view, @selector(selectAll:), 0));
    reportCheck("unselectable view disables copy:",
          !validateUI(view, @selector(copy:), 0));

    // Non-NSMenuItem validated items must not crash on toggle actions.
    [view setEditable:YES];
    [view setAutomaticQuoteSubstitutionEnabled:YES];
    reportCheck("non-menu item toggleAutomaticQuoteSubstitution: succeeds when editable",
          validateUI(view, @selector(toggleAutomaticQuoteSubstitution:), 0));
    reportCheck("non-menu item toggleContinuousSpellChecking: succeeds without setState:",
          validateUI(view, @selector(toggleContinuousSpellChecking:), 0));

    NSControlStateValue state = NSOffState;
    BOOL menuToggle = validateMenu(view, @selector(toggleAutomaticQuoteSubstitution:), 0, &state);
    reportCheck("validateMenuItem: sets NSOnState and returns YES when editable",
          menuToggle && state == NSOnState);

    [view setEditable:NO];
    reportCheck("non-menu item toggleAutomaticQuoteSubstitution: returns NO when read-only",
          !validateUI(view, @selector(toggleAutomaticQuoteSubstitution:), 0));

    // Real NSToolbarItem (conforms to NSValidatedUserInterfaceItem, lacks setState:).
    NSToolbarItem *tbItem = [[NSToolbarItem alloc] initWithItemIdentifier:@"tb-test"];
    [view setEditable:YES];
    [tbItem setAction:@selector(toggleAutomaticQuoteSubstitution:)];
    reportCheck("NSToolbarItem toggleAutomaticQuoteSubstitution: succeeds when editable",
          [view validateUserInterfaceItem:tbItem]);
    [tbItem setAction:@selector(copy:)];
    reportCheck("NSToolbarItem copy: succeeds with selection",
          [view validateUserInterfaceItem:tbItem]);
    [tbItem release];

    // NSSecureTextView denies cut: and copy: via validateUserInterfaceItem:.
    Class secureClass = NSClassFromString(@"NSSecureTextView");
    reportCheck("NSSecureTextView class is present", secureClass != Nil);
    if (secureClass != Nil) {
        NSTextView *secureView = [[secureClass alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
        [secureView setEditable:YES];
        [secureView setString:@"secret"];
        [secureView setSelectedRange:NSMakeRange(0, 6)];
        reportCheck("NSSecureTextView validateUserInterfaceItem: denies cut:",
              !validateUI(secureView, @selector(cut:), 0));
        reportCheck("NSSecureTextView validateUserInterfaceItem: denies copy:",
              !validateUI(secureView, @selector(copy:), 0));
        reportCheck("NSSecureTextView validateUserInterfaceItem: allows paste:",
              validateUI(secureView, @selector(paste:), 0));
        reportCheck("NSSecureTextView validateUserInterfaceItem: allows selectAll:",
              validateUI(secureView, @selector(selectAll:), 0));
        [secureView release];
    }

    [view release];
    [pool drain];
    return failures == 0 ? 0 : 1;
}
