// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// Regression test for the automatic grouping of radio buttons (Apple's NSButton documentation, macOS 10.8 and
// later; details from black-box probes X62 and X63 on macOS 26.1): radio buttons with the same direct superview
// and the same action form a group whatever their targets, and turning one on, by a click before the action is
// sent or by -setState:, turns the others off. A radio button with another action, one in a nested view, radio
// buttons with no action and push buttons are left alone, and clicking a push button with the same action
// clears nothing.
// From X63: every value setter, the cell's -setState: and a bound value clear the group too, an On radio clicked
// again stays On, and neither a radio with custom images nor a push button with the radio images is grouped.
//
// No display needed. No ARC.
// The grouping applies to programs built against the 10.8 SDK or later (macOS 10.14.4 leaves the radios of a
// program built against the 10.6 SDK ungrouped), so build this test with an SDK version of 10.8 or later recorded,
// e.g. -Wl,-sdk_version,10.14; appkit-radio-autogroup-old-sdk.m covers older SDKs.

#import <AppKit/AppKit.h>
#include <stdint.h>
#include <stdio.h>

extern uint32_t dyld_get_program_sdk_version(void);

static int failures = 0;

#define CHECK(cond)                                                                    \
    do {                                                                               \
        BOOL ok = (cond);                                                              \
        printf("%s %s:%d: %s\n", ok ? "ok  " : "FAIL", __func__, __LINE__, #cond);    \
        fflush(stdout);                                                                \
        if (!ok)                                                                       \
            failures++;                                                                \
    } while (0)

@interface RadioSink : NSObject {
  @public
    int _count;
    NSControlStateValue _aStateAtAction, _cStateAtAction;
    NSButton *_a, *_c;
}
- (void) pick: (id) sender;
- (void) other: (id) sender;
@end

@implementation RadioSink
- (void) pick: (id) sender {
    _count++;
    _aStateAtAction = [_a state];
    _cStateAtAction = [_c state];
}
- (void) other: (id) sender {}
@end

@interface RadioModel : NSObject {
    NSNumber *_sel;
}
@property(retain) NSNumber *sel;
@end

@implementation RadioModel
@synthesize sel = _sel;
- (void) dealloc {
    [_sel release];
    [super dealloc];
}
@end

@interface TestKeyWindow : NSWindow
@end

@implementation TestKeyWindow
- (BOOL) isKeyWindow { return YES; }
- (BOOL) isMainWindow { return YES; }
@end

static NSEvent *mouseEvent(NSEventType type, NSPoint pt, NSInteger winNum) {
    return [NSEvent mouseEventWithType: type
                              location: pt
                         modifierFlags: 0
                             timestamp: 0
                          windowNumber: winNum
                               context: nil
                           eventNumber: 0
                            clickCount: 1
                              pressure: 1.0];
}

static void click(NSButton *b) {
    NSWindow *win = [b window];
    NSRect r = [b convertRect: [b bounds] toView: nil];
    NSPoint pt = NSMakePoint(NSMidX(r), NSMidY(r));

    [NSApp postEvent: mouseEvent(NSEventTypeLeftMouseUp, pt, [win windowNumber]) atStart: NO];
    [b mouseDown: mouseEvent(NSEventTypeLeftMouseDown, pt, [win windowNumber])];
}

static NSButton *addButton(NSView *parent, NSButtonType type, CGFloat y, id target, SEL action,
                           NSControlStateValue state) {
    NSButton *b = [[[NSButton alloc] initWithFrame: NSMakeRect(10, y, 80, 20)] autorelease];
    [b setButtonType: type];
    [b setTitle: @"x"];
    [b setTarget: target];
    [b setAction: action];
    [b setState: state];
    [parent addSubview: b];
    return b;
}

static void testRadioAutoGroup(void) {
    NSWindow *win = [[TestKeyWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 300)
                                                     styleMask: NSWindowStyleMaskTitled
                                                       backing: NSBackingStoreBuffered
                                                         defer: NO];
    NSView *root = [win contentView];
    NSView *box = [[[NSView alloc] initWithFrame: NSMakeRect(150, 0, 140, 300)] autorelease];
    [root addSubview: box];
    RadioSink *sink = [[RadioSink alloc] init];
    RadioSink *otherSink = [[RadioSink alloc] init];
    SEL pick = @selector(pick:);

    // a is made by the factory, the others by -setButtonType: after creation.
    NSButton *a = [NSButton radioButtonWithTitle: @"a" target: sink action: pick];
    [a setFrame: NSMakeRect(10, 10, 80, 20)];
    [a setState: NSControlStateValueOn];
    [root addSubview: a];
    NSButton *b = addButton(root, NSButtonTypeRadio, 40, otherSink, pick, NSControlStateValueOff);
    NSButton *c = addButton(root, NSButtonTypeRadio, 70, sink, pick, NSControlStateValueOff);
    NSButton *otherAction = addButton(root, NSButtonTypeRadio, 100, sink, @selector(other:), NSControlStateValueOn);
    NSButton *push = addButton(root, NSButtonTypePushOnPushOff, 130, sink, pick, NSControlStateValueOn);
    NSButton *nilA = addButton(root, NSButtonTypeRadio, 160, nil, NULL, NSControlStateValueOn);
    NSButton *nilB = addButton(root, NSButtonTypeRadio, 190, nil, NULL, NSControlStateValueOff);
    NSButton *momentary = addButton(root, NSButtonTypeMomentaryPushIn, 220, sink, pick, NSControlStateValueOff);
    NSButton *elsewhere = addButton(box, NSButtonTypeRadio, 10, sink, pick, NSControlStateValueOn);
    NSButton *custom = addButton(root, NSButtonTypeRadio, 250, sink, pick, NSControlStateValueOn);
    NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(16, 16)] autorelease];
    [custom setImage: image];
    [custom setAlternateImage: image];
    NSButton *radioImagePush = addButton(root, NSButtonTypePushOnPushOff, 280, sink, pick, NSControlStateValueOn);
    [radioImagePush setImage: [NSImage imageNamed: @"NSRadioButton"]];
    [radioImagePush setAlternateImage: [NSImage imageNamed: @"NSHighlightedRadioButton"]];
    sink->_a = otherSink->_a = a;
    sink->_c = otherSink->_c = c;

    // b has another target and is still grouped; a is already off inside the action.
    click(b);
    CHECK([b state] == NSControlStateValueOn);
    CHECK([a state] == NSControlStateValueOff);
    CHECK([c state] == NSControlStateValueOff);
    CHECK(otherSink->_count == 1);
    CHECK(otherSink->_aStateAtAction == NSControlStateValueOff);

    click(c);
    CHECK([c state] == NSControlStateValueOn);
    CHECK([b state] == NSControlStateValueOff);
    CHECK([a state] == NSControlStateValueOff);
    CHECK(sink->_count == 1);

    // Programmatic -setState: On clears the group; Off clears nothing and re-selects nothing.
    [a setState: NSControlStateValueOn];
    CHECK([a state] == NSControlStateValueOn);
    CHECK([b state] == NSControlStateValueOff);
    CHECK([c state] == NSControlStateValueOff);
    [a setState: NSControlStateValueOff];
    CHECK([a state] == NSControlStateValueOff);
    CHECK([b state] == NSControlStateValueOff);
    CHECK([c state] == NSControlStateValueOff);

    // Clicking a (factory-made) clears c, already before a's action runs.
    [c setState: NSControlStateValueOn];
    click(a);
    CHECK([a state] == NSControlStateValueOn);
    CHECK([c state] == NSControlStateValueOff);
    CHECK(sink->_count == 2);
    CHECK(sink->_cStateAtAction == NSControlStateValueOff);

    // -performClick: c clears a, already before c's action runs.
    [c performClick: nil];
    CHECK([c state] == NSControlStateValueOn);
    CHECK([a state] == NSControlStateValueOff);
    CHECK(sink->_count == 3);
    CHECK(sink->_aStateAtAction == NSControlStateValueOff);
    CHECK(sink->_cStateAtAction == NSControlStateValueOn);

    // X62 item 6: clicking a push button that shares the action clears nothing.
    [momentary performClick: nil];
    CHECK(sink->_count == 4);
    CHECK([c state] == NSControlStateValueOn);
    CHECK(sink->_cStateAtAction == NSControlStateValueOn);

    // X63 item 1: a radio that is On stays On when clicked again, and its action is still sent.
    [c performClick: nil];
    CHECK([c state] == NSControlStateValueOn);
    CHECK(sink->_count == 5);
    click(c);
    CHECK([c state] == NSControlStateValueOn);
    CHECK(sink->_count == 6);

    // X63 item 4: the value setters and the cell's own -setState: clear the group too.
    [a setObjectValue: [NSNumber numberWithInt: 1]];
    CHECK([a state] == NSControlStateValueOn);
    CHECK([c state] == NSControlStateValueOff);
    [b setIntValue: 1];
    CHECK([b state] == NSControlStateValueOn);
    CHECK([a state] == NSControlStateValueOff);
    [c setIntegerValue: 1];
    CHECK([c state] == NSControlStateValueOn);
    CHECK([b state] == NSControlStateValueOff);
    [[a cell] setState: NSControlStateValueOn];
    CHECK([a state] == NSControlStateValueOn);
    CHECK([c state] == NSControlStateValueOff);

    // X63 item 5: a bound value of 0 changes nothing; 1 clears the group.
    RadioModel *model = [[RadioModel alloc] init];
    model.sel = [NSNumber numberWithInt: 0];
    [b bind: NSValueBinding toObject: model withKeyPath: @"sel" options: nil];
    CHECK([b state] == NSControlStateValueOff);
    CHECK([a state] == NSControlStateValueOn);
    model.sel = [NSNumber numberWithInt: 1];
    CHECK([b state] == NSControlStateValueOn);
    CHECK([a state] == NSControlStateValueOff);
    [b unbind: NSValueBinding];
    [model release];

    // X63 items 2 and 3: a radio with custom images and a push button with the radio images are not grouped.
    CHECK([custom state] == NSControlStateValueOn);
    CHECK([radioImagePush state] == NSControlStateValueOn);
    [custom setState: NSControlStateValueOff];
    [custom performClick: nil];
    CHECK([custom state] == NSControlStateValueOn);
    CHECK([b state] == NSControlStateValueOn);
    [radioImagePush setState: NSControlStateValueOff];
    [radioImagePush performClick: nil];
    CHECK([radioImagePush state] == NSControlStateValueOn);
    CHECK([b state] == NSControlStateValueOn);
    [a setState: NSControlStateValueOn];
    CHECK([custom state] == NSControlStateValueOn);
    CHECK([radioImagePush state] == NSControlStateValueOn);

    CHECK([otherAction state] == NSControlStateValueOn);
    CHECK([elsewhere state] == NSControlStateValueOn);
    CHECK([push state] == NSControlStateValueOn);

    click(nilB);
    CHECK([nilB state] == NSControlStateValueOn);
    CHECK([nilA state] == NSControlStateValueOn);

    // NSMatrix radio cells with the same action neither clear nor are cleared by a radio button beside the matrix.
    NSView *matrixBox = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 140, 300)] autorelease];
    [root addSubview: matrixBox];
    NSButtonCell *prototype = [[[NSButtonCell alloc] init] autorelease];
    [prototype setButtonType: NSButtonTypeRadio];
    [prototype setAction: pick];
    NSMatrix *matrix = [[[NSMatrix alloc] initWithFrame: NSMakeRect(10, 10, 80, 40)
                                                   mode: NSRadioModeMatrix
                                              prototype: prototype
                                           numberOfRows: 2
                                        numberOfColumns: 1] autorelease];
    [matrixBox addSubview: matrix];
    NSButton *lone = addButton(matrixBox, NSButtonTypeRadio, 60, sink, pick, NSControlStateValueOn);
    NSButton *lone2 = addButton(matrixBox, NSButtonTypeRadio, 90, sink, pick, NSControlStateValueOff);
    NSButtonCell *matrixCell = [matrix cellAtRow: 1 column: 0];
    [matrixCell setState: NSControlStateValueOn];
    CHECK([lone state] == NSControlStateValueOn);
    [lone setState: NSControlStateValueOn];
    CHECK([matrixCell state] == NSControlStateValueOn);

    // A radio cell whose control view is a button it does not belong to does not group as that button.
    NSButtonCell *loose = [[[NSButtonCell alloc] init] autorelease];
    [loose setButtonType: NSButtonTypeRadio];
    [loose setAction: pick];
    [loose setControlView: lone2];
    [loose setState: NSControlStateValueOn];
    CHECK([lone state] == NSControlStateValueOn);
    [loose setControlView: nil];

    [sink release];
    [otherSink release];
    [win release];
}

int main(void) {
    if (dyld_get_program_sdk_version() < 0x000a0800) {
        printf("FAIL: setup: built against SDK %#x; build with -Wl,-sdk_version,10.8 or later\nrc=1\n",
               dyld_get_program_sdk_version());
        return 1;
    }
    @autoreleasepool {
        [NSApplication sharedApplication];
        testRadioAutoGroup();
    }
    int rc = failures != 0;
    printf("%s: appkit-radio-autogroup failures=%d\nrc=%d\n", rc ? "FAIL" : "PASS", failures, rc);
    fflush(stdout);
    return rc;
}
