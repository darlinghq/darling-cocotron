// Copyright (C) 2026 Lubos Dolezel
//
// The accessibility actions of NSResponder, which a subclass calls on super, which selectors a responder allows, and
// what setting the focus and the value of a control or a text view does. No window is shown.
#import <AppKit/AppKit.h>
#include <objc/runtime.h>
#include <stdio.h>

extern NSArray *NSAccessibilityEntryPointActionNames(id element);
extern void NSAccessibilityEntryPointPerformAction(id element, NSString *action);
extern BOOL NSAccessibilityEntryPointIsAttributeSettable(id element, NSString *attribute);

static int failures;

#define EXPECT(condition, what)                                                                     \
    do {                                                                                            \
        BOOL ok = NO;                                                                               \
        @try {                                                                                      \
            ok = (condition);                                                                       \
        } @catch (NSException *e) {                                                                 \
            printf("  %s: %s\n", [[e name] UTF8String], [[e reason] UTF8String]);                   \
        }                                                                                           \
        printf("%s: %s\n", ok ? "PASS" : "FAIL", what);                                             \
        failures += !ok;                                                                            \
    } while (0)

static int oldActions, newActions;
static NSString *lastOldAction;

// Only the new method
@interface NewView : NSView
@end
@implementation NewView
- (BOOL) accessibilityPerformPress {
    newActions++;
    return [super accessibilityPerformPress];
}
- (NSArray *) accessibilityActionNames {
    return [NSArray arrayWithObject: NSAccessibilityPressAction];
}
- (void) setAccessibilityValue: (id) value {
    [super setAccessibilityValue: value];
}
@end

// Only the old method
@interface OldView : NSView
@end
@implementation OldView
- (void) accessibilityPerformAction: (NSString *) action {
    oldActions++;
    lastOldAction = action;
}
@end

@interface BothView : OldView
@end
@implementation BothView
- (BOOL) accessibilityPerformPress {
    newActions++;
    return [super accessibilityPerformPress];
}
@end

@interface OldResponder : NSResponder
@end
@implementation OldResponder
- (void) accessibilityPerformAction: (NSString *) action {
    oldActions++;
    lastOldAction = action;
}
@end

@interface AllowingView : NSView
@end
@implementation AllowingView
- (BOOL) isAccessibilitySelectorAllowed: (SEL) selector {
    return selector == @selector(setAccessibilityValue:) || [super isAccessibilitySelectorAllowed: selector];
}
@end

@interface Editor : NSObject <NSTextViewDelegate> {
  @public
    BOOL refuses;
    int asked, changed;
    NSRange range;
}
@end
@implementation Editor
- (BOOL) textView: (NSTextView *) view shouldChangeTextInRange: (NSRange) affected replacementString: (NSString *) string {
    asked++;
    range = affected;
    return !refuses;
}
- (void) textDidChange: (NSNotification *) note {
    changed++;
}
@end

static BOOL allows(id element, BOOL focus, BOOL value) {
    BOOL ok = [element isAccessibilitySelectorAllowed: @selector(setAccessibilityFocused:)] == focus &&
              [element isAccessibilitySelectorAllowed: @selector(setAccessibilityValue:)] == value &&
              NSAccessibilityEntryPointIsAttributeSettable(element, NSAccessibilityFocusedAttribute) == focus &&
              NSAccessibilityEntryPointIsAttributeSettable(element, NSAccessibilityValueAttribute) == value &&
              [element accessibilityIsAttributeSettable: NSAccessibilityFocusedAttribute] == focus &&
              [element accessibilityIsAttributeSettable: NSAccessibilityValueAttribute] == value;
    return ok;
}

// Whether setting the focus makes the view, or the editor inside it, the first responder
static BOOL takesFocus(NSView *view, BOOL old) {
    NSWindow *window = [view window];
    [window makeFirstResponder: nil];
    if (old)
        [view accessibilitySetValue: [NSNumber numberWithBool: YES] forAttribute: NSAccessibilityFocusedAttribute];
    else
        [view setAccessibilityFocused: YES];
    id responder = [window firstResponder];
    return [responder isKindOfClass: [NSView class]] && [responder isDescendantOf: view];
}

static BOOL calls(int old, int new) {
    BOOL ok = oldActions == old && newActions == new;
    if (!ok)
        printf("  old %d new %d\n", oldActions, newActions);
    oldActions = newActions = 0;
    return ok;
}

static id make(Class class) {
    return [[[class alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSView *plain = make([NSView class]);
        id responder = [[[NSResponder alloc] init] autorelease], oldResponder = [[[OldResponder alloc] init] autorelease];

        EXPECT(![plain accessibilityPerformPress], "a view does not press");
        EXPECT(![make([NewView class]) accessibilityPerformPress] && calls(0, 1), "calling super");
        EXPECT(![make([OldView class]) accessibilityPerformPress] && calls(1, 0) &&
                       [lastOldAction isEqual: NSAccessibilityPressAction],
               "a view with the old method has that one called");
        EXPECT(![make([BothView class]) accessibilityPerformPress] && calls(1, 1), "calling super with the old method");
        EXPECT(![oldResponder accessibilityPerformPress] && calls(1, 0), "a responder with the old method has that one called");

        struct {
            SEL selector;
            NSString *action;
        } actions[] = {
            {@selector(accessibilityPerformCancel), NSAccessibilityCancelAction},
            {@selector(accessibilityPerformConfirm), NSAccessibilityConfirmAction},
            {@selector(accessibilityPerformDecrement), NSAccessibilityDecrementAction},
            {@selector(accessibilityPerformDelete), NSAccessibilityDeleteAction},
            {@selector(accessibilityPerformIncrement), NSAccessibilityIncrementAction},
            {@selector(accessibilityPerformPick), NSAccessibilityPickAction},
            {@selector(accessibilityPerformPress), NSAccessibilityPressAction},
            {@selector(accessibilityPerformRaise), NSAccessibilityRaiseAction},
            {@selector(accessibilityPerformShowAlternateUI), NSAccessibilityShowAlternateUIAction},
            {@selector(accessibilityPerformShowDefaultUI), NSAccessibilityShowDefaultUIAction},
            {@selector(accessibilityPerformShowMenu), NSAccessibilityShowMenuAction},
        };
        for (size_t i = 0; i < sizeof(actions) / sizeof(actions[0]); i++) {
            BOOL (*perform)(id, SEL) = (BOOL (*)(id, SEL)) [oldResponder methodForSelector: actions[i].selector];
            EXPECT([oldResponder respondsToSelector: actions[i].selector] && !perform(oldResponder, actions[i].selector) &&
                           calls(1, 0) && [lastOldAction isEqual: actions[i].action],
                   sel_getName(actions[i].selector));
        }

        NSString *raised = nil;
        @try {
            [responder accessibilityPerformPress];
        } @catch (NSException *e) {
            raised = [e reason];
        }
        EXPECT([raised rangeOfString: @"accessibilityPerformAction:"].length > 0, "a responder without the old method raises for it");

        // What clients are told
        EXPECT([NSAccessibilityEntryPointActionNames(plain) isEqual: [NSArray array]], "a view lists no action");
        EXPECT(NSAccessibilityEntryPointActionNames(responder) == nil, "nor does a responder");
        EXPECT([NSAccessibilityEntryPointActionNames(make([BothView class])) isEqual: [NSArray arrayWithObject: NSAccessibilityPressAction]],
               "a view with a method of its own lists the action");
        EXPECT((NSAccessibilityEntryPointPerformAction(make([OldView class]), NSAccessibilityPressAction), calls(1, 0)),
               "clients reach the old method");
        EXPECT((NSAccessibilityEntryPointPerformAction(make([NewView class]), NSAccessibilityPressAction), calls(0, 1)),
               "clients reach the new method, once");

        // Allowed selectors
        id elements[] = {responder, plain};
        for (int i = 0; i < 2; i++) {
            EXPECT([elements[i] isAccessibilitySelectorAllowed: @selector(accessibilityPerformPress)], "actions are allowed");
            EXPECT([elements[i] isAccessibilitySelectorAllowed: @selector(accessibilityLabel)], "getters are allowed");
            EXPECT(![elements[i] isAccessibilitySelectorAllowed: @selector(setAccessibilityLabel:)] &&
                           ![elements[i] isAccessibilitySelectorAllowed: @selector(setAccessibilityValue:)],
                   "setters are not");
            EXPECT([elements[i] isAccessibilitySelectorAllowed: @selector(setAccessibilityElement:)], "except setAccessibilityElement:");
            EXPECT(![elements[i] isAccessibilitySelectorAllowed: NULL], "NULL is not");
        }
        EXPECT([make([NewView class]) isAccessibilitySelectorAllowed: @selector(setAccessibilityValue:)] &&
                       ![make([NewView class]) isAccessibilitySelectorAllowed: @selector(setAccessibilityLabel:)],
               "a setter that the class overrides is allowed");
        EXPECT([make([AllowingView class]) isAccessibilitySelectorAllowed: @selector(setAccessibilityValue:)] &&
                       ![make([AllowingView class]) isAccessibilitySelectorAllowed: @selector(setAccessibilityLabel:)],
               "a class that asks super for the rest");
        EXPECT(!NSAccessibilityEntryPointIsAttributeSettable(plain, NSAccessibilityValueAttribute) &&
                       NSAccessibilityEntryPointIsAttributeSettable(make([NewView class]), NSAccessibilityValueAttribute) &&
                       NSAccessibilityEntryPointIsAttributeSettable(make([AllowingView class]), NSAccessibilityValueAttribute),
               "clients can set what is allowed");

        // The focus of a control can be set if it accepts it, the value only on its cell
        NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 200)
                                                        styleMask: NSWindowStyleMaskTitled
                                                          backing: NSBackingStoreBuffered
                                                            defer: YES] autorelease];
        [window setReleasedWhenClosed: NO];
        Class classes[] = {[NSButton class], [NSSlider class], [NSTextField class], [NSSecureTextField class]};
        for (int i = 0; i < 4; i++) {
            NSControl *control = make(classes[i]);
            printf("%s\n", class_getName(classes[i]));
            [[window contentView] addSubview: control];
            EXPECT(allows(control, YES, NO), "a control lets its focus be set");
            EXPECT(takesFocus(control, NO) && takesFocus(control, YES), "setting it makes the control first responder");
            [control setAccessibilityFocused: NO];
            EXPECT([[window firstResponder] isKindOfClass: [NSView class]], "setting NO does not take it away");
            [control setEnabled: NO];
            EXPECT(allows(control, NO, NO) && !takesFocus(control, NO), "a disabled one does not");
        }
        NSButton *refusing = make([NSButton class]);
        [[window contentView] addSubview: refusing];
        [refusing setRefusesFirstResponder: YES];
        EXPECT(allows(refusing, NO, NO) && !takesFocus(refusing, NO), "nor does one that refuses to be first responder");
        NSTextField *label = make([NSTextField class]);
        [[window contentView] addSubview: label];
        [label setStringValue: @"text"];
        [label setEditable: NO];
        EXPECT(allows(label, NO, NO) && !takesFocus(label, NO), "nor does a text field that is not editable");
        [label setSelectable: NO];
        EXPECT(allows(label, NO, NO) && !takesFocus(label, NO), "nor a label");
        [label setAccessibilityValue: @"other"];
        EXPECT([[label stringValue] isEqual: @"text"], "whose text stays");

        // A text view
        NSTextView *text = make([NSTextView class]);
        Editor *editor = [[[Editor alloc] init] autorelease];
        [[window contentView] addSubview: text];
        [text setString: @"one two"];
        [text setAllowsUndo: YES];
        [text setDelegate: editor];
        EXPECT(allows(text, YES, YES), "a text view lets its focus and value be set");
        EXPECT(takesFocus(text, NO) && takesFocus(text, YES), "setting the focus makes it first responder");
        EXPECT([[text accessibilityValue] isEqual: @"one two"], "its value is its text");
        [text setSelectedRange: NSMakeRange(1, 2)];
        [text setAccessibilityValue: @"new"];
        EXPECT([[text string] isEqual: @"new"] && [[text accessibilityValue] isEqual: @"new"], "setting the value changes the text");
        EXPECT(editor->asked == 1 && NSEqualRanges(editor->range, NSMakeRange(0, 7)) && editor->changed == 1,
               "the delegate is asked once about the whole text and told of the change");
        EXPECT(NSEqualRanges([text selectedRange], NSMakeRange(3, 0)), "the insertion point is at the end");
        EXPECT([[text undoManager] canUndo], "it can be undone");
        [[text undoManager] undo];
        EXPECT([[text string] isEqual: @"one two"] && ![[text undoManager] canUndo], "in one step");
        [text accessibilitySetValue: @"old way" forAttribute: NSAccessibilityValueAttribute];
        EXPECT([[text string] isEqual: @"old way"], "the old method does the same");
        editor->refuses = YES;
        editor->changed = 0;
        [text setAccessibilityValue: @"refused"];
        EXPECT([[text string] isEqual: @"old way"] && [[text accessibilityValue] isEqual: @"old way"] && editor->changed == 0,
               "the delegate can refuse it");
        editor->refuses = NO;
        [text setAccessibilityValue: [NSNumber numberWithInt: 5]];
        [text setAccessibilityValue: nil];
        [text setAccessibilityValue: [[[NSAttributedString alloc] initWithString: @"red"] autorelease]];
        EXPECT([[text string] isEqual: @"old way"] && [[text accessibilityValue] isEqual: @"old way"], "only strings are taken");
        [text setEditable: NO];
        EXPECT(allows(text, YES, NO) && takesFocus(text, NO), "one that is not editable takes only the focus");
        [text setAccessibilityValue: @"stored"];
        EXPECT([[text string] isEqual: @"old way"], "and keeps its text");
        [text setSelectable: NO];
        EXPECT(allows(text, NO, NO), "one that is not selectable takes neither");
        [window makeFirstResponder: nil];

        // The editor of a text field is a text view
        NSTextField *field = make([NSTextField class]);
        [[window contentView] addSubview: field];
        [field setStringValue: @"abc"];
        [window makeFirstResponder: field];
        [(id) [field currentEditor] setAccessibilityValue: @"xyz"];
        EXPECT([[field stringValue] isEqual: @"xyz"], "setting the value of a field's editor changes the field");
        NSSecureTextField *secure = make([NSSecureTextField class]);
        [[window contentView] addSubview: secure];
        [secure setStringValue: @"secret"];
        [window makeFirstResponder: secure];
        EXPECT([secure currentEditor] != nil && ![[(id) [secure currentEditor] accessibilityValue] isEqual: @"secret"],
               "the editor of a secure field does not tell its text");
    }
    printf("%d failures\n", failures);
    return failures != 0;
}
