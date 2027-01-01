/*
 * Copyright (C) 2026 Cristian Magherusan-Stanciu
 *
 * Licensed under the MIT license, the same as the rest of this project.
 */
// The delegate of a text field is a weak reference: it reads nil once the delegate is deallocated, and ending the edit of
// the field (the field editor resigns, which asks the delegate whether the text may end editing) must not message the
// freed object. A pane or window controller that dies before the views it was the delegate of is such a delegate.
//
// A live delegate keeps working: it is asked before editing ends and can veto it, hears the text notifications it
// implements, can be replaced or removed, and survives archiving. Applies to NSTextField, NSSecureTextField,
// NSSearchField and NSComboBox alike.
//
// QUIRK: the delegate reading nil after its death, and ending the edit not crashing, follow the public documentation,
// which declares the delegate property of NSTextField weak (tier 1). A third-party app that releases the delegate of a
// field being edited crashed under Darling before this (runtime observation, tier 3).
// Test: tests/appkit-textfield-weak-delegate.m
//
// Needs a window server. No ARC: clang -fno-objc-arc -framework AppKit appkit-textfield-weak-delegate.m
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

// The dead delegate: a deallocated (or deallocating) delegate takes this class, so a message sent to it is counted. The
// block of a deallocated one is freed: seeing the message relies on the allocator leaving the object's isa word alone,
// and without it a message to the freed object still ends in a crash, so the test fails before the fix either way.
static int messagesToDeadDelegates;

@interface DeadDelegate : NSObject
@end
@implementation DeadDelegate
- (void) controlTextDidEndEditing: (NSNotification *) note { messagesToDeadDelegates++; }
- (void) controlTextDidChange: (NSNotification *) note { messagesToDeadDelegates++; }
- (BOOL) respondsToSelector: (SEL) selector {
    fprintf(stderr, "FAIL: -respondsToSelector:%s sent to a deallocated delegate\n", sel_getName(selector));
    messagesToDeadDelegates++;
    return NO;
}
@end

@interface Delegate : NSObject <NSCoding> {
    @public
    BOOL vetoEndEditing;
    int askedToEnd, didEnd, didChange, comboChanged;
}
@end
@implementation Delegate
- (instancetype) initWithCoder: (NSCoder *) coder { return [super init]; }
- (void) encodeWithCoder: (NSCoder *) coder {}
- (BOOL) control: (NSControl *) control textShouldEndEditing: (NSText *) editor {
    askedToEnd++;
    return !vetoEndEditing;
}
- (void) controlTextDidEndEditing: (NSNotification *) note { didEnd++; }
- (void) controlTextDidChange: (NSNotification *) note { didChange++; }
- (void) comboBoxSelectionDidChange: (NSNotification *) note { comboChanged++; }
// The delegate is deallocated as a pane is: it becomes the dead delegate above for whoever still messages it.
- (void) dealloc {
    object_setClass(self, [DeadDelegate class]);
    [super dealloc];
}
@end

static NSWindow *gWindow;
static NSTextField *gField;

// A delegate that ends the field's edit from its own -dealloc, where its weak reference already reads nil.
@interface EndsEditInDealloc : NSObject
@end
@implementation EndsEditInDealloc
- (BOOL) control: (NSControl *) control textShouldEndEditing: (NSText *) editor { return YES; }
- (void) controlTextDidEndEditing: (NSNotification *) note {}
- (void) dealloc {
    object_setClass(self, [DeadDelegate class]);
    [gWindow makeFirstResponder: nil];
    [super dealloc];
}
@end

// A delegate that detaches itself from its -dealloc, the usual cleanup.
@interface ClearsInDealloc : NSObject
@end
@implementation ClearsInDealloc
- (void) controlTextDidEndEditing: (NSNotification *) note {}
- (void) controlTextDidChange: (NSNotification *) note {}
- (void) comboBoxSelectionDidChange: (NSNotification *) note {}
- (void) comboBoxWillPopUp: (NSNotification *) note {}
- (void) dealloc {
    [gField setDelegate: nil];
    [super dealloc];
}
@end

// The notification center's registrations, counted through its own storage (not public: -1 when it cannot be counted).
static NSInteger registrations(void) {
    id center = [NSNotificationCenter defaultCenter];
    Ivar ivar = class_getInstanceVariable(object_getClass(center), "_observers");
    if (ivar == NULL)
        return -1;
    id observers = object_getIvar(center, ivar);
    return [observers respondsToSelector: @selector(count)] ? (NSInteger) [(NSArray *) observers count] : -1;
}

static id *delegateSlotOf(NSTextField *field) {
    Ivar ivar = class_getInstanceVariable([NSTextField class], "_delegate");
    return (id *) ((char *) field + ivar_getOffset(ivar));
}

// A cell that reports what the field's delegate slot holds as the cell dies. The field releases its cell from
// -[NSControl dealloc], after NSTextField's own -dealloc ran and before the field's memory is freed: a slot that still
// names the delegate would be written by the runtime when the delegate dies later, into memory the field no longer owns.
static id *watchedSlot;
static BOOL slotWasRead;
static id slotAtCellDeath;
@interface WatchingCell : NSTextFieldCell
@end
@implementation WatchingCell
- (void) dealloc {
    slotAtCellDeath = *watchedSlot;
    slotWasRead = YES;
    [super dealloc];
}
@end

static NSWindow *windowWith(NSTextField *field) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 100)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [[window contentView] addSubview: field];
    return window;
}

static NSTextField *newField(Class cls) {
    NSTextField *field = [[cls alloc] initWithFrame: NSMakeRect(10, 10, 200, 22)];
    [field setEditable: YES];
    return field;
}

// Ends the edit as a window does when a field's superview goes: the field editor resigns and the field is asked whether
// the text may end editing. Success is read off the field editor (-makeFirstResponder:'s own result is not under test).
static BOOL endEditing(NSWindow *window, NSTextField *field) {
    [window makeFirstResponder: nil];
    return [field currentEditor] == nil;
}

// Edits the field through its field editor, as typing does.
static void beginEditing(NSWindow *window, NSTextField *field) {
    [window makeFirstResponder: field];
    NSText *editor = [field currentEditor];
    CHECK(editor != nil);
    [editor insertText: @"secret"];
    [editor selectAll: nil];
    [editor deleteBackward: nil];
}

static void checkDeadDelegate(Class cls, const char *what) {
    fprintf(stderr, "-- dead delegate: %s\n", what);
    NSTextField *field = newField(cls);
    NSWindow *window = windowWith(field);
    Delegate *delegate = [[Delegate alloc] init];
    @autoreleasepool {      // reading a weak reference autoreleases its target: nothing may outlive the pool
        [field setDelegate: delegate];
        CHECK([field delegate] == delegate);
        beginEditing(window, field);
        CHECK(delegate->didChange > 0);
    }

    [delegate release];
    CHECK([field delegate] == nil);
    int before = messagesToDeadDelegates;
    // the field editor resigns and the field asks its (dead) delegate nothing
    CHECK(endEditing(window, field));
    CHECK(messagesToDeadDelegates == before);
    CHECK([field delegate] == nil);

    // editing again with no delegate works, and so do the notifications posted for the dead one
    beginEditing(window, field);
    CHECK(endEditing(window, field));
    [[NSNotificationCenter defaultCenter] postNotificationName: NSControlTextDidChangeNotification object: field];
    CHECK(messagesToDeadDelegates == before);
    [window release];
    [field release];
}

// The weak reference reads nil while the delegate deallocates: ending the edit from its -dealloc asks it nothing.
static void checkDelegateEndsEditInDealloc(Class cls, const char *what) {
    fprintf(stderr, "-- delegate ends the edit in its dealloc: %s\n", what);
    NSTextField *field = newField(cls);
    NSWindow *window = windowWith(field);
    gWindow = window;
    EndsEditInDealloc *delegate = [[EndsEditInDealloc alloc] init];
    @autoreleasepool {
        [field setDelegate: delegate];
        beginEditing(window, field);
    }
    int before = messagesToDeadDelegates;
    [delegate release];
    CHECK(messagesToDeadDelegates == before && [field currentEditor] == nil && [field delegate] == nil);
    gWindow = nil;
    [window release];
    [field release];
}

// A delegate calling -setDelegate: nil from its -dealloc leaves no registration of its behind in the notification center.
static void checkDelegateClearsItselfInDealloc(Class cls, const char *what) {
    fprintf(stderr, "-- delegate detaches itself in its dealloc: %s\n", what);
    NSTextField *field = newField(cls);
    gField = field;
    NSInteger before = registrations();
    ClearsInDealloc *delegate = [[ClearsInDealloc alloc] init];
    @autoreleasepool { [field setDelegate: delegate]; }
    if (before >= 0)
        CHECK(registrations() > before);
    [delegate release];
    CHECK([field delegate] == nil);
    if (before >= 0)
        CHECK(registrations() == before);   // not countable where the center keeps its registrations elsewhere
    gField = nil;
    [field release];
}

static void checkLiveDelegate(Class cls, const char *what) {
    fprintf(stderr, "-- live delegate: %s\n", what);
    NSTextField *field = newField(cls);
    NSWindow *window = windowWith(field);
    Delegate *delegate = [[Delegate alloc] init];
    [field setDelegate: delegate];

    // it is asked before editing ends, and a veto keeps the field editor
    beginEditing(window, field);
    delegate->vetoEndEditing = YES;
    CHECK(!endEditing(window, field));
    CHECK(delegate->askedToEnd == 1);
    delegate->vetoEndEditing = NO;
    CHECK(endEditing(window, field));
    CHECK(delegate->askedToEnd == 2);
    CHECK(delegate->didEnd == 1);

    // replaced: only the new delegate is asked and notified
    Delegate *other = [[Delegate alloc] init];
    [field setDelegate: other];
    CHECK([field delegate] == other);
    int didChange = delegate->didChange, asked = delegate->askedToEnd;
    beginEditing(window, field);
    CHECK(endEditing(window, field));
    CHECK(other->askedToEnd == 1 && other->didEnd == 1 && other->didChange > 0);
    CHECK(delegate->didChange == didChange && delegate->askedToEnd == asked);

    // removed: nobody is asked or notified
    [field setDelegate: nil];
    CHECK([field delegate] == nil);
    int otherAsked = other->askedToEnd, otherEnded = other->didEnd, otherChanged = other->didChange;
    beginEditing(window, field);
    CHECK(endEditing(window, field));
    CHECK(other->askedToEnd == otherAsked && other->didEnd == otherEnded && other->didChange == otherChanged);
    [delegate release];
    [other release];
    [window release];
    [field release];
}

static void checkComboBox(void) {
    fprintf(stderr, "-- combo box\n");
    NSComboBox *combo = (NSComboBox *) newField([NSComboBox class]);
    NSWindow *window = windowWith(combo);
    Delegate *delegate = [[Delegate alloc] init];
    @autoreleasepool {
        [combo setDelegate: (id) delegate];
        [[NSNotificationCenter defaultCenter] postNotificationName: NSComboBoxSelectionDidChangeNotification
                                                            object: combo];
        CHECK(delegate->comboChanged == 1);
        beginEditing(window, combo);
    }
    [delegate release];
    CHECK([combo delegate] == nil);
    int before = messagesToDeadDelegates;
    [[NSNotificationCenter defaultCenter] postNotificationName: NSComboBoxSelectionDidChangeNotification object: combo];
    CHECK(endEditing(window, combo));
    CHECK(messagesToDeadDelegates == before);
    [window release];
    [combo release];
}

static void checkArchive(void) {
    fprintf(stderr, "-- archive\n");
    NSTextField *field = newField([NSTextField class]);
    Delegate *delegate = [[Delegate alloc] init];
    [field setDelegate: delegate];
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject: field];
    CHECK(data != nil);
    NSKeyedUnarchiver *unarchiver = [[NSKeyedUnarchiver alloc] initForReadingWithData: data];
    NSTextField *decoded = [unarchiver decodeObjectForKey: NSKeyedArchiveRootObjectKey];
    CHECK([[decoded delegate] isKindOfClass: [Delegate class]]);   // the unarchiver still holds it
    [unarchiver finishDecoding];
    [unarchiver release];

    @autoreleasepool {
        [delegate release];
        CHECK([field delegate] == nil);
        data = [NSKeyedArchiver archivedDataWithRootObject: field];     // a dead delegate is archived as none
        CHECK(data != nil);
    }
    [field release];
}

static void checkFieldDeathUnregistersSlot(void) {
    fprintf(stderr, "-- field dies first\n");
    NSTextField *field = newField([NSTextField class]);
    WatchingCell *cell = [[WatchingCell alloc] initTextCell: @""];
    [field setCell: cell];
    [cell release];
    Delegate *delegate = [[Delegate alloc] init];
    [field setDelegate: delegate];
    watchedSlot = delegateSlotOf(field);
    slotAtCellDeath = delegate;
    [field release];
    CHECK(slotWasRead && slotAtCellDeath == nil);
    [delegate release];     // must not write into the dead field
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        Class classes[] = {[NSTextField class], [NSSecureTextField class], [NSSearchField class], [NSComboBox class]};
        const char *names[] = {"NSTextField", "NSSecureTextField", "NSSearchField", "NSComboBox"};
        for (int i = 0; i < 4; i++) {
            checkDeadDelegate(classes[i], names[i]);
            checkLiveDelegate(classes[i], names[i]);
            checkDelegateEndsEditInDealloc(classes[i], names[i]);
        }
        checkDelegateClearsItselfInDealloc([NSTextField class], "NSTextField");
        checkDelegateClearsItselfInDealloc([NSComboBox class], "NSComboBox");
        checkComboBox();
        checkArchive();
        checkFieldDeathUnregistersSlot();
    }
    if (failures)
        printf("FAIL textfield-weak-delegate (%d)\n", failures);
    else
        printf("PASS textfield-weak-delegate\n");
    return failures != 0;
}
