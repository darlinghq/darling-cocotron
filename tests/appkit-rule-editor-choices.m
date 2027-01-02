// Copyright (C) 2027 Lubos Dolezel
//
// The criteria that a rule editor chooses for its rows, and the predicate they make. Observed on macOS 10.14.4 and 26.7.3.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static void expectString(int line, NSString *got, NSString *want) {
    if (![got isEqual: want]) {
        printf("FAIL %d:\n  got  %s\n  want %s\n", line, [got UTF8String], [want UTF8String]);
        failures++;
    }
}
#define EXPECT(got, want) expectString(__LINE__, got, want)
#define EXPECT_EXCEPTION(wanted, ...) do { \
        NSString *raised = nil; \
        @try { __VA_ARGS__; } @catch (NSException *e) { raised = [e name]; } \
        expectString(__LINE__, raised, wanted); \
    } while (0)

// Simple rows start with L0, L1 or L2, go on with one of two operators and end with a text field.
@interface Criteria : NSObject <NSRuleEditorDelegate>
@end

@implementation Criteria
- (NSInteger) ruleEditor: (NSRuleEditor *) editor numberOfChildrenForCriterion: (id) criterion withRowType: (NSRuleEditorRowType) type {
    if (criterion == nil)
        return type == NSRuleEditorRowTypeCompound ? 2 : 3;
    return [criterion hasPrefix: @"L"] ? 2 : [criterion hasPrefix: @"O"] ? 1 : 0;
}

- (id) ruleEditor: (NSRuleEditor *) editor child: (NSInteger) index forCriterion: (id) criterion withRowType: (NSRuleEditorRowType) type {
    if (criterion == nil)
        return [NSString stringWithFormat: type == NSRuleEditorRowTypeCompound ? @"C%ld" : @"L%ld", (long) index];
    if ([criterion hasPrefix: @"L"])
        return [NSString stringWithFormat: @"O%@%ld", criterion, (long) index];
    return [NSString stringWithFormat: @"V%@", criterion];
}

- (id) ruleEditor: (NSRuleEditor *) editor displayValueForCriterion: (id) criterion inRow: (NSInteger) row {
    if (![criterion hasPrefix: @"V"])
        return criterion;
    NSTextField *field = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 60, 20)] autorelease];
    [field setStringValue: @"val"];
    return field;
}

- (NSDictionary *) ruleEditor: (NSRuleEditor *) editor predicatePartsForCriterion: (id) criterion withDisplayValue: (id) value
                        inRow: (NSInteger) row {
    if ([criterion hasPrefix: @"C"])
        return [NSDictionary dictionaryWithObject: [NSNumber numberWithInt: NSAndPredicateType] forKey: NSRuleEditorPredicateCompoundType];
    if ([criterion hasPrefix: @"L"])
        return [NSDictionary dictionaryWithObject: [NSExpression expressionForKeyPath: criterion] forKey: NSRuleEditorPredicateLeftExpression];
    if ([criterion hasPrefix: @"O"])
        return [NSDictionary dictionaryWithObject: [NSNumber numberWithInt: NSEqualToPredicateOperatorType]
                                           forKey: NSRuleEditorPredicateOperatorType];
    return [NSDictionary dictionaryWithObject: [NSExpression expressionForConstantValue: [value stringValue]]
                                       forKey: NSRuleEditorPredicateRightExpression];
}
@end

static NSRuleEditor *editorWithMode(NSRuleEditorNestingMode mode, id delegate) {
    NSRuleEditor *editor = [[[NSRuleEditor alloc] initWithFrame: NSMakeRect(0, 0, 400, 200)] autorelease];
    [editor setNestingMode: mode];
    [editor setDelegate: delegate];
    return editor;
}

static NSPopUpButton *popUpWithTitle(NSView *view, NSString *title) {
    if ([view isKindOfClass: [NSPopUpButton class]] && [[(NSPopUpButton *) view itemTitles] containsObject: title])
        return (NSPopUpButton *) view;
    for (NSView *each in [view subviews]) {
        NSPopUpButton *found = popUpWithTitle(each, title);
        if (found != nil)
            return found;
    }
    return nil;
}

static NSString *join(NSArray *criteria) {
    return [criteria componentsJoinedByString: @","];
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    Criteria *delegate = [[Criteria alloc] init];
    NSRuleEditor *editor = editorWithMode(NSRuleEditorNestingModeCompound, delegate);
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 200) styleMask: NSTitledWindowMask
                                                     backing: NSBackingStoreBuffered defer: NO];
    [[window contentView] addSubview: editor];
    EXPECT([editor criteriaKeyPath], @"criteria");
    EXPECT([editor displayValuesKeyPath], @"displayValues");
    EXPECT([editor rowTypeKeyPath], @"rowType");
    EXPECT([editor subrowsKeyPath], @"subrows");
    CHECK([editor rowClass] == [NSMutableDictionary class]);
    [editor addRow: nil];
    CHECK([editor numberOfRows] == 2);
    EXPECT(join([editor criteriaForRow: 0]), @"C0");
    EXPECT(join([editor criteriaForRow: 1]), @"L0,OL00,VOL00");
    EXPECT([[editor predicate] predicateFormat], @"L0 == \"val\"");
    CHECK([editor rowForDisplayValue: [[editor displayValuesForRow: 1] lastObject]] == 1);
    CHECK([editor rowForDisplayValue: @"nothing"] == NSNotFound);

    // the next row takes the first criterion that is not in use
    [editor insertRowAtIndex: 1 withType: NSRuleEditorRowTypeSimple asSubrowOfRow: 0 animate: NO];
    EXPECT(join([editor criteriaForRow: 1]), @"L1,OL10,VOL10");
    EXPECT([[editor predicate] predicateFormat], @"L1 == \"val\" AND L0 == \"val\"");

    // values that are missing come from the delegate
    [editor setCriteria: [NSArray arrayWithObject: @"L2"] andDisplayValues: [NSArray array] forRowAtIndex: 1];
    EXPECT(join([editor criteriaForRow: 1]), @"L2,OL20,VOL20");

    // criteria with alternatives are pop-up buttons
    [window layoutIfNeeded];
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];
    NSPopUpButton *button = popUpWithTitle(editor, @"OL20");
    EXPECT(join([button itemTitles]), @"OL20,OL21");
    EXPECT([button titleOfSelectedItem], @"OL20");
    button = popUpWithTitle(editor, @"L1");
    EXPECT(join([button itemTitles]), @"L0,L1,L2");

    NSRuleEditor *list = editorWithMode(NSRuleEditorNestingModeList, delegate);
    [list addRow: nil];
    [list addRow: nil];
    CHECK([list numberOfRows] == 2);
    EXPECT([[list predicate] predicateFormat], @"L0 == \"val\" OR L1 == \"val\"");
    NSRuleEditor *simple = editorWithMode(NSRuleEditorNestingModeSimple, delegate);
    [simple addRow: nil];
    [simple addRow: nil];
    CHECK([simple numberOfRows] == 3);
    EXPECT([[simple predicate] predicateFormat], @"L0 == \"val\" AND L1 == \"val\"");
    [editor setDelegate: nil];
    [list setDelegate: nil];
    [simple setDelegate: nil];
    [window release];
    [delegate release];
    [pool drain];
    if (failures == 0)
        printf("OK\n");
    return failures != 0;
}
