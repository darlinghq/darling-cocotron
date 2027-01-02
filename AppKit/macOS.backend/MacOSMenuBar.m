/* Permission is hereby granted, free of charge, to any person obtaining a copy of
 this software and associated documentation files (the "Software"), to deal in
 the Software without restriction, including without limitation the rights to
 use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
 of the Software, and to permit persons to whom the Software is furnished to do
 so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in all
 copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
 SOFTWARE. */

#import "MacOSMenuBar.h"
#import "../private-include/AppKit/NSMenu+Private.h"
#import "../private-include/AppKit/NSMenuBarController.h"
#include <stdlib.h>
#import <AppKit/NSApplication.h>
#import <AppKit/NSMenuItem.h>
#import <AppKit/NSPanel.h>

@interface CGSConnection (MacOSMenuBarHost) // CGSConnectionMacOS
- (BOOL) setHostMenuItems: (const dh_menu_item *) items
                    count: (uint32_t) count
                     text: (const void *) text
                   length: (uint32_t) length;
- (void) answerQuitAsking: (BOOL) asking;
@end

@interface NSMenu (MacOSMenuBarValidate)
- (void) _validateItems;
@end

@interface NSApplication (MacOSMenuBarQuit)
- (BOOL) _isTerminateInProgress;
@end

// Looking at the menu runs the program's own validation, so it is done at most this often.
static const double updateGap = 0.3;

@implementation MacOSMenuBar

static void beforeWaiting(CFRunLoopObserverRef observer, CFRunLoopActivity activity, void *info) {
    [(MacOSMenuBar *) info update];
}

static NSString *hostApplicationName(NSMenuItem *firstItem) {
    NSString *appName = [NSMenuBarController applicationName];
    if ([appName length] != 0)
        return appName;
    if (firstItem == nil)
        return @"";
    return [[[firstItem submenu] title] length] != 0 ? [[firstItem submenu] title] : [firstItem title];
}

- (instancetype) initWithConnection: (CGSConnection *) connection {
    if ((self = [super init]) == nil)
        return nil;
    if (![connection respondsToSelector: @selector(setHostMenuItems:count:text:length:)]) {
        [self release];
        return nil;
    }
    _sent = calloc(1, sizeof *_sent);
    _built = calloc(1, sizeof *_built);
    if (_sent == NULL || _built == NULL) {
        [self release];
        return nil;
    }
    // An initial entry carries the app's name while probing whether the host has a menu bar.
    NSString *appName = [NSMenuBarController applicationName];
    if ([appName length] != 0)
        mab_menu_add(_sent, 0, DH_MENU_SUBMENU, DH_MENU_ENABLED, 0, 0, [appName UTF8String]);
    if (![connection setHostMenuItems: _sent->count != 0 ? _sent->items : NULL
                                count: _sent->count
                                 text: _sent->text_len != 0 ? _sent->text : NULL
                               length: _sent->text_len]) {
        [self release];
        return nil;
    }
    _connection = connection;
    CFRunLoopObserverContext context = {.version = 0, .info = self};
    _observer = CFRunLoopObserverCreate(kCFAllocatorDefault, kCFRunLoopBeforeWaiting, true, 0, beforeWaiting, &context);
    CFRunLoopAddObserver(CFRunLoopGetMain(), _observer, kCFRunLoopCommonModes);
    return self;
}

- (void) dealloc {
    if (_observer != NULL) {
        CFRunLoopObserverInvalidate(_observer);
        CFRelease(_observer);
    }
    [_timer invalidate];
    [_menu release];
    [_items release];
    free(_sent);
    free(_built);
    [super dealloc];
}

- (void) setMainMenu: (NSMenu *) menu {
    [menu retain];
    [_menu release];
    _menu = menu;
}

#pragma mark - Table

// The host's first menu ends with its own Hide, Hide Others, Show All and Quit.
static BOOL isHostItem(NSMenuItem *item) {
    SEL action = [item action];
    id target = [item target];
    return (target == nil || target == NSApp) &&
           (action == @selector(hide:) || action == @selector(hideOtherApplications:) ||
            action == @selector(unhideAllApplications:) || action == @selector(terminate:));
}

static uint32_t firstScalar(NSString *string) {
    if ([string length] == 0)
        return 0;
    uint32_t c = [string characterAtIndex: 0];
    if (c >= 0xD800 && c < 0xE000)
        return 0; // no key gives such a character
    return c;
}

- (void) addItemsOf: (NSMenu *) menu parent: (uint32_t) parent first: (BOOL) first to: (NSMutableArray *) items {
    BOOL separator = NO, any = NO; // one separator between two items, none at either end
    [menu _updateWithoutSubmenus];
    for (NSMenuItem *item in [NSArray arrayWithArray: [menu itemArray]]) {
        if ([item isHidden] || (first && isHostItem(item)))
            continue;
        if ([item isSeparatorItem]) {
            separator = any;
            continue;
        }
        if (separator && mab_menu_add(_built, parent, DH_MENU_SEPARATOR, 0, 0, 0, NULL) != 0)
            [items addObject: [NSMenuItem separatorItem]];
        separator = NO;
        any = YES;
        NSMenu *submenu = [item submenu];
        // A submenu opens whatever its own item says, as in the menus that the windows show.
        uint32_t state = ([item isEnabled] || submenu != nil ? DH_MENU_ENABLED : 0) |
                         ([item state] == NSOnState      ? DH_MENU_CHECKED
                          : [item state] == NSMixedState ? DH_MENU_MIXED
                                                         : 0);
        uint32_t number = mab_menu_add(_built, parent, submenu != nil ? DH_MENU_SUBMENU : DH_MENU_ITEM, state,
                                       firstScalar([item keyEquivalent]), [item keyEquivalentModifierMask],
                                       [[item title] UTF8String]);
        if (number == 0)
            return; // full, or too deep: what follows in this menu would not fit either
        [items addObject: item];
        if (submenu != nil)
            [self addItemsOf: submenu parent: number first: NO to: items];
    }
}

- (void) build {
    NSMutableArray *items = [NSMutableArray array];
    BOOL first = YES;
    mab_menu_clear(_built);
    [_menu _updateWithoutSubmenus];
    for (NSMenuItem *title in [NSArray arrayWithArray: [_menu itemArray]]) {
        // The bar holds menus only: a title that is an item itself has nothing to open.
        if ([title isHidden] || [title submenu] == nil)
            continue;
        NSString *name = first ? hostApplicationName(title)
                               : ([[[title submenu] title] length] != 0 ? [[title submenu] title] : [title title]);
        uint32_t number = mab_menu_add(_built, 0, DH_MENU_SUBMENU, DH_MENU_ENABLED, 0, 0, [name UTF8String]);
        if (number == 0)
            break;
        [items addObject: title];
        [self addItemsOf: [title submenu] parent: number first: first to: items];
        first = NO;
    }
    BOOL same = mab_menu_equal(_built, _sent);
    if (!same) {
        if (![_connection setHostMenuItems: _built->items
                                     count: _built->count
                                      text: _built->text
                                    length: _built->text_len]) {
            if (!_refused)
                NSLog(@"macOS.backend: the host refused the menu, the one before it stays");
            _refused = YES;
            return; // the numbers the host sends are still those of the old table
        }
        _refused = NO;
        mab_menu_table *old = _sent;
        _sent = _built;
        _built = old;
    }
    // A program that fills a menu again each time it is asked makes new items for the same table.
    [_items release];
    _items = [items copy];
}

- (void) update {
    mab_menu_update_state state = {.own_wake = _ownWake, .building = _building, .choices = _choices, .has_menu = _menu != nil,
                                   .running = [NSApp isRunning], .last = _last, .now = CFAbsoluteTimeGetCurrent(),
                                   .gap = updateGap};
    _ownWake = NO;
    if (mab_quit_ended(&_quit, [NSApp _isTerminateInProgress]))
        [_connection answerQuitAsking: NO]; // the user said no
    double wait = 0;
    switch (mab_menu_bar_update(&state, &wait)) {
    case MAB_MENU_UPDATE_BUILD:
        [self buildNow];
        break;
    case MAB_MENU_UPDATE_WAIT:
        if (_timer == nil) {
            _timer = [NSTimer timerWithTimeInterval: wait target: self selector: @selector(timerFired:) userInfo: nil
                                            repeats: NO];
            [[NSRunLoop mainRunLoop] addTimer: _timer forMode: NSRunLoopCommonModes];
        }
        break;
    case MAB_MENU_UPDATE_NONE:
        break;
    }
}

- (void) buildNow {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    _building = YES; // the program's validation may run the run loop
    @try {
        [self build];
    } @catch (NSException *exception) {
        [NSApp reportException: exception];
    } @finally {
        _building = NO;
        _last = CFAbsoluteTimeGetCurrent();
    }
    [pool release];
}

// The run loop goes back to sleep after this. Without _ownWake that would look like news and an idle program would never rest.
- (void) timerFired: (NSTimer *) timer {
    _timer = nil;
    _ownWake = YES;
    if (!_building && _choices == 0)
        [self buildNow];
}

#pragma mark - The user

// Actions and questions run the run loop, and the host's event is still being read here.
- (void) later: (SEL) selector with: (id) object {
    [self performSelector: selector withObject: object afterDelay: 0
                  inModes: [NSArray arrayWithObjects: NSDefaultRunLoopMode, NSModalPanelRunLoopMode,
                                                      NSEventTrackingRunLoopMode, nil]];
}

- (void) itemChosen: (uint32_t) number {
    long index = mab_menu_choice_index(number, (uint32_t) [_items count]);
    if (index < 0)
        return;
    _choices++;
    [self later: @selector(perform:) with: [_items objectAtIndex: (NSUInteger) index]];
}

- (void) perform: (NSMenuItem *) item {
    _choices--;
    NSMenu *menu = [item menu];
    // Validated again: the host's menu can be a moment old.
    [menu _validateItems];
    NSInteger index = menu == nil ? -1 : [menu indexOfItem: item];
    if (index >= 0)
        [menu performActionForItemAtIndex: index];
}

- (void) quitRequested {
    [self later: @selector(quit) with: nil];
}

- (void) quit {
    // Said before the program is asked: it is alive, and its questions may take the user as long as they like.
    BOOL ask = mab_quit_request(&_quit, [NSApp _isTerminateInProgress]);
    [_connection answerQuitAsking: YES];
    if (ask)
        [NSApp terminate: nil];
}

@end
