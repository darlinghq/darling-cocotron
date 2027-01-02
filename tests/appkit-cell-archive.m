// CFLAGS: -framework Foundation -framework AppKit
// Copyright (C) 2026 Darling contributors
//
// Segmented controls, level indicators, date pickers, search and token fields, path cells, tab views,
// matrices, forms and mixed buttons keep their public state through a keyed archive round trip. The delegates and
// targets of controls, matrices and menu items are not archived along, nor is a represented object without coding.
//
// Prints PASS, or FAIL lines and FAILED n.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
    if (!ok) {
        printf("FAIL %s\n", what);
        failures++;
    }
}

static id roundTrip(id object)
{
    @try {
        return [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: object]];
    } @catch (NSException *e) {
        printf("FAIL archiving %s raised %s\n", [[object className] UTF8String], [[e name] UTF8String]);
        failures++;
        return nil;
    }
}

static void segments(void)
{
    NSSegmentedControl *control = [[[NSSegmentedControl alloc] initWithFrame: NSMakeRect(0, 0, 200, 24)] autorelease];
    [control setSegmentCount: 2];
    [[control cell] setTrackingMode: NSSegmentSwitchTrackingSelectAny];
    [control setSegmentStyle: NSSegmentStyleRounded];
    [control setLabel: @"one" forSegment: 0];
    [control setLabel: @"two" forSegment: 1];
    [control setWidth: 60 forSegment: 1];
    [control setEnabled: NO forSegment: 0];
    [control setSelected: YES forSegment: 1];
    [[control cell] setTag: 7 forSegment: 1];
    [[control cell] setToolTip: @"tip" forSegment: 1];
    NSSegmentedControl *copy = roundTrip(control);
    expect([copy segmentCount] == 2, "segment count");
    if ([copy segmentCount] != 2)
        return;
    expect([[copy labelForSegment: 0] isEqual: @"one"] && [[copy labelForSegment: 1] isEqual: @"two"], "segment labels");
    expect([copy widthForSegment: 1] == 60 && ![copy isEnabledForSegment: 0] && [copy isEnabledForSegment: 1],
           "segment width and enabled");
    expect([copy isSelectedForSegment: 1] && ![copy isSelectedForSegment: 0] && [copy selectedSegment] == 1,
           "selected segment");
    expect([[copy cell] tagForSegment: 1] == 7 && [[[copy cell] toolTipForSegment: 1] isEqual: @"tip"],
           "segment tag and tool tip");
    expect([[copy cell] trackingMode] == NSSegmentSwitchTrackingSelectAny &&
           [copy segmentStyle] == NSSegmentStyleRounded, "tracking mode and style");
}

static void levelIndicator(void)
{
    NSLevelIndicator *level = [[[NSLevelIndicator alloc] initWithFrame: NSMakeRect(0, 0, 100, 20)] autorelease];
    NSLevelIndicatorCell *cell = [level cell];
    [cell setLevelIndicatorStyle: NSRatingLevelIndicatorStyle];
    [level setMinValue: 1];
    [level setMaxValue: 9];
    [level setWarningValue: 6];
    [level setCriticalValue: 8];
    [level setNumberOfTickMarks: 5];
    [level setNumberOfMajorTickMarks: 3];
    [cell setTickMarkPosition: NSTickMarkAbove];
    [level setDoubleValue: 4];
    NSLevelIndicator *copy = roundTrip(level);
    expect([[copy cell] levelIndicatorStyle] == NSRatingLevelIndicatorStyle && [copy minValue] == 1 &&
           [copy maxValue] == 9 && [copy doubleValue] == 4, "level indicator style, range and value");
    expect([copy warningValue] == 6 && [copy criticalValue] == 8 && [copy numberOfTickMarks] == 5 &&
           [copy numberOfMajorTickMarks] == 3 && [[copy cell] tickMarkPosition] == NSTickMarkAbove,
           "level indicator thresholds and tick marks");
}

static void datePicker(void)
{
    NSDate *low = [NSDate dateWithTimeIntervalSinceReferenceDate: 1000];
    NSDate *high = [NSDate dateWithTimeIntervalSinceReferenceDate: 900000];
    NSDate *date = [NSDate dateWithTimeIntervalSinceReferenceDate: 5000];
    NSDatePicker *picker = [[[NSDatePicker alloc] initWithFrame: NSMakeRect(0, 0, 150, 24)] autorelease];
    [picker setDatePickerElements: NSYearMonthDayDatePickerElementFlag];
    [picker setDatePickerStyle: NSClockAndCalendarDatePickerStyle];
    [picker setDatePickerMode: NSRangeDateMode];
    [picker setMinDate: low];
    [picker setMaxDate: high];
    [picker setDateValue: date];
    [picker setTimeZone: [NSTimeZone timeZoneWithName: @"Asia/Tokyo"]];
    [picker setEnabled: NO];
    NSDatePicker *copy = roundTrip(picker);
    expect([copy datePickerElements] == NSYearMonthDayDatePickerElementFlag &&
           [copy datePickerStyle] == NSClockAndCalendarDatePickerStyle && [copy datePickerMode] == NSRangeDateMode,
           "date picker elements, style and mode");
    expect([[copy minDate] isEqual: low] && [[copy maxDate] isEqual: high] && [[copy dateValue] isEqual: date],
           "date picker dates");
    expect([[[copy timeZone] name] isEqual: @"Asia/Tokyo"] && ![copy isEnabled], "date picker time zone and enabled");

    NSCalendar *calendar =
            [[[NSCalendar alloc] initWithCalendarIdentifier: NSCalendarIdentifierBuddhist] autorelease];
    [calendar setTimeZone: [NSTimeZone timeZoneWithName: @"Asia/Kolkata"]];
    [calendar setFirstWeekday: 4];
    [picker setCalendar: calendar];
    [picker setPresentsCalendarOverlay: YES];
    copy = roundTrip(picker);
    expect([[[copy calendar] calendarIdentifier] isEqual: NSCalendarIdentifierBuddhist] &&
           [[[[copy calendar] timeZone] name] isEqual: @"Asia/Kolkata"] && [[copy calendar] firstWeekday] == 4,
           "date picker calendar, its time zone and first weekday");
    expect([copy presentsCalendarOverlay], "date picker calendar overlay");
}

static void searchAndTokens(void)
{
    NSSearchField *search = [[[NSSearchField alloc] initWithFrame: NSMakeRect(0, 0, 150, 22)] autorelease];
    NSSearchFieldCell *cell = [search cell];
    [cell setSendsWholeSearchString: YES];
    [cell setSendsSearchStringImmediately: YES];
    [cell setMaximumRecents: 4];
    [cell setRecentsAutosaveName: @"recents"];
    NSSearchFieldCell *copy = [roundTrip(search) cell];
    expect([copy sendsWholeSearchString] && [copy sendsSearchStringImmediately] && [copy maximumRecents] == 4 &&
           [[copy recentsAutosaveName] isEqual: @"recents"], "search field settings");

    NSTokenFieldCell *tokens = [[[NSTokenFieldCell alloc] initTextCell: @""] autorelease];
    [tokens setTokenStyle: NSPlainTextTokenStyle];
    [tokens setCompletionDelay: 2];
    [tokens setTokenizingCharacterSet: [NSCharacterSet characterSetWithCharactersInString: @";"]];
    NSTokenFieldCell *tokensCopy = roundTrip(tokens);
    expect([tokensCopy tokenStyle] == NSPlainTextTokenStyle && [tokensCopy completionDelay] == 2 &&
           [[tokensCopy tokenizingCharacterSet] characterIsMember: ';'], "token field cell settings");
}

// one item whose target and represented object cannot be archived, one with a string
static NSMenu *unarchivableMenu(id other)
{
    NSMenu *menu = [[[NSMenu alloc] initWithTitle: @"menu"] autorelease];
    NSMenuItem *item = [menu addItemWithTitle: @"first" action: @selector(copy:) keyEquivalent: @""];
    [item setTarget: other];
    [item setRepresentedObject: other];
    [[menu addItemWithTitle: @"second" action: NULL keyEquivalent: @""] setRepresentedObject: @"kept"];
    return menu;
}

static BOOL menuSurvived(NSMenu *menu)
{
    return [menu numberOfItems] == 2 && [[menu itemAtIndex: 0] target] == nil &&
           [[menu itemAtIndex: 0] representedObject] == nil && [[menu itemAtIndex: 0] action] == @selector(copy:) &&
           [[[menu itemAtIndex: 1] representedObject] isEqual: @"kept"];
}

static void menusAndControls(void)
{
    NSObject *other = [[[NSObject alloc] init] autorelease];

    NSSearchField *search = [[[NSSearchField alloc] initWithFrame: NSMakeRect(0, 0, 150, 22)] autorelease];
    [[search cell] setSearchMenuTemplate: unarchivableMenu(other)];
    expect(menuSurvived([[roundTrip(search) cell] searchMenuTemplate]), "a search field with such a menu");

    NSSegmentedControl *segmented =
            [[[NSSegmentedControl alloc] initWithFrame: NSMakeRect(0, 0, 100, 24)] autorelease];
    [segmented setSegmentCount: 1];
    [segmented setMenu: unarchivableMenu(other) forSegment: 0];
    NSSegmentedControl *segmentedCopy = roundTrip(segmented);
    expect([segmentedCopy segmentCount] == 1 && menuSurvived([segmentedCopy menuForSegment: 0]),
           "a segmented control with such a menu");

    NSControl *control = [[[NSControl alloc] initWithFrame: NSMakeRect(0, 0, 50, 20)] autorelease];
    expect([control cell] == nil, "the plain control has no cell");
    [control setTarget: other];
    [control setAction: @selector(copy:)];
    NSControl *controlCopy = roundTrip(control);
    expect(controlCopy != nil && [controlCopy target] == nil && [controlCopy action] == @selector(copy:),
           "a control without a cell and with such a target");
}

static void form(void)
{
    NSForm *entries = [[[NSForm alloc] initWithFrame: NSMakeRect(0, 0, 200, 60)] autorelease];
    [entries addEntry: @"Name"];
    [[entries cellAtIndex: 0] setTitleWidth: 70];
    [[entries cellAtIndex: 0] setPlaceholderString: @"who"];
    [[entries cellAtIndex: 0] setStringValue: @"value"];
    NSFormCell *copy = [roundTrip(entries) cellAtIndex: 0];
    // the width is the archived one or, where the title needs more, larger
    expect([[copy title] isEqual: @"Name"] && [copy titleWidth] >= 70 && [[copy stringValue] isEqual: @"value"] &&
           [[copy placeholderString] isEqual: @"who"], "form entry");
}

static void pathCell(void)
{
    NSPathCell *cell = [[[NSPathCell alloc] initTextCell: @""] autorelease];
    NSURL *url = [NSURL fileURLWithPath: @"/usr/bin"];
    [cell setURL: url];
    [cell setPathStyle: NSPathStylePopUp];
    [cell setDoubleAction: @selector(copy:)];
    NSUInteger count = [[cell pathComponentCells] count];
    NSPathCell *copy = roundTrip(cell);
    expect([[copy URL] isEqual: url] && [copy pathStyle] == NSPathStylePopUp && [copy doubleAction] == @selector(copy:),
           "path cell URL, style and double action");
    expect(count > 0 && [[copy pathComponentCells] count] == count &&
           [[[[copy pathComponentCells] lastObject] URL] isEqual: [[[cell pathComponentCells] lastObject] URL]],
           "path component cells");
}

static void tabView(void)
{
    NSTabView *tabs = [[[NSTabView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
    [tabs setTabViewType: NSNoTabsLineBorder];
    [tabs setControlSize: NSSmallControlSize];
    [tabs setAllowsTruncatedLabels: YES];
    [tabs setDrawsBackground: NO];
    NSTabViewItem *first = [[[NSTabViewItem alloc] initWithIdentifier: @"a"] autorelease];
    NSTabViewItem *second = [[[NSTabViewItem alloc] initWithIdentifier: @"b"] autorelease];
    [second setLabel: @"Second"];
    [second setToolTip: @"tip"];
    NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(8, 8)] autorelease];
    [image lockFocus];
    NSRectFill(NSMakeRect(0, 0, 8, 8));
    [image unlockFocus];
    [second setImage: image];
    NSView *content = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 50)] autorelease];
    NSTextField *responder = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 80, 20)] autorelease];
    [content addSubview: responder];
    [second setView: content];
    [second setInitialFirstResponder: responder];
    [tabs addTabViewItem: first];
    [tabs addTabViewItem: second];
    [tabs selectTabViewItem: second];
    NSTabView *copy = roundTrip(tabs);
    expect([copy tabViewType] == NSNoTabsLineBorder && [copy controlSize] == NSSmallControlSize &&
           [copy allowsTruncatedLabels] && ![copy drawsBackground], "tab view settings");
    expect([copy numberOfTabViewItems] == 2, "tab view item count");
    if ([copy numberOfTabViewItems] != 2)
        return;
    NSTabViewItem *item = [copy tabViewItemAtIndex: 1];
    expect([[item identifier] isEqual: @"b"] && [[item label] isEqual: @"Second"] &&
           [[item toolTip] isEqual: @"tip"] && [item tabView] == copy, "tab view item");
    expect([copy selectedTabViewItem] == item, "selected tab");
    expect(NSEqualSizes([[item image] size], NSMakeSize(8, 8)), "tab view item image");
    expect([item initialFirstResponder] != nil &&
           [item initialFirstResponder] == [[[item view] subviews] lastObject], "tab view item first responder");
}

static void matrix(void)
{
    NSButtonCell *prototype = [[[NSButtonCell alloc] init] autorelease];
    [prototype setButtonType: NSRadioButton];
    NSMatrix *radios = [[[NSMatrix alloc] initWithFrame: NSMakeRect(0, 0, 200, 60) mode: NSRadioModeMatrix
                                              prototype: prototype numberOfRows: 3 numberOfColumns: 1] autorelease];
    [radios setCellSize: NSMakeSize(90, 18)];
    [radios setIntercellSpacing: NSMakeSize(3, 4)];
    [radios setAllowsEmptySelection: YES];
    [radios setSelectionByRect: NO];
    [radios setAction: @selector(copy:)];
    [radios setDoubleAction: @selector(paste:)];
    [radios setFont: [NSFont systemFontOfSize: 9]];
    [radios setTarget: radios];
    [radios selectCellAtRow: 2 column: 0];
    [[radios cellAtRow: 1 column: 0] setTitle: @"middle"];
    NSMatrix *copy = roundTrip(radios);
    expect([copy numberOfRows] == 3 && [copy numberOfColumns] == 1 && [copy mode] == NSRadioModeMatrix,
           "matrix shape and mode");
    expect(NSEqualSizes([copy cellSize], NSMakeSize(90, 18)) &&
           NSEqualSizes([copy intercellSpacing], NSMakeSize(3, 4)) && [copy allowsEmptySelection] &&
           ![copy isSelectionByRect], "matrix layout and selection options");
    expect([copy selectedRow] == 2 && [[[copy cellAtRow: 1 column: 0] title] isEqual: @"middle"],
           "matrix cells and selection");
    expect([copy action] == @selector(copy:) && [copy doubleAction] == @selector(paste:), "matrix actions");
    expect([copy target] == copy && [[copy font] pointSize] == 9, "matrix target and font");
    [radios setTarget: [[[NSObject alloc] init] autorelease]];
    copy = roundTrip(radios);
    expect(copy != nil && [copy target] == nil, "a matrix with a target that cannot be archived");
}

static void buttonAndReferences(void)
{
    NSButton *button = [[[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 80, 24)] autorelease];
    [button setButtonType: NSSwitchButton];
    [button setAllowsMixedState: YES];
    [button setState: NSControlStateValueMixed];
    expect([(NSButton *) roundTrip(button) state] == NSControlStateValueMixed, "a mixed button state");

    // neither the delegate nor the target can be archived
    NSObject *other = [[[NSObject alloc] init] autorelease];
    NSTextField *field = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 100, 20)] autorelease];
    [field setDelegate: (id) other];
    [field setTarget: other];
    [field setAction: @selector(copy:)];
    [field setStringValue: @"text"];
    NSTextField *copy = roundTrip(field);
    expect([[copy stringValue] isEqual: @"text"] && [copy delegate] == nil && [copy target] == nil &&
           [copy action] == @selector(copy:), "a field with a delegate and a target");
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    segments();
    levelIndicator();
    datePicker();
    searchAndTokens();
    menusAndControls();
    form();
    pathCell();
    tabView();
    matrix();
    buttonAndReferences();

    [pool drain];
    if (failures)
        printf("FAILED %d\n", failures);
    else
        printf("PASS\n");
    return failures != 0;
}
