/*
This file is part of Darling.

Copyright (C) 2019 Lubos Dolezel

Darling is free software: you can redistribute it and/or modify
it under the terms of the GNU General Public License as published by
the Free Software Foundation, either version 3 of the License, or
(at your option) any later version.

Darling is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
GNU General Public License for more details.

You should have received a copy of the GNU General Public License
along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

#import "X11Pasteboard.h"
#import <X11/Xatom.h>
#include <poll.h>

// How long to wait for the application that owns the clipboard.
static const NSTimeInterval kSelectionTimeout = 2;

@implementation X11Pasteboard

static NSMutableDictionary<NSPasteboardName, X11Pasteboard *> *nameToPboard;

+ (X11Pasteboard *) pasteboardWithName: (NSPasteboardName) name {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
      nameToPboard = [NSMutableDictionary new];
    });

    if ([name isEqual: NSGeneralPboard] ||
        [name isEqual: NSPasteboardNameGeneral]) {
        name = @"CLIPBOARD";
    }

    if (nameToPboard[name] == nil) {
        nameToPboard[name] = [[X11Pasteboard alloc] initWithName: name];
    }

    return nameToPboard[name];
}

- (instancetype) initWithName: (NSPasteboardName) name {
    self = [super init];
    _name = [name retain];

    X11Display *x11Display = (X11Display *) [NSDisplay currentDisplay];

    _display = [x11Display display];
    _selectionName = XInternAtom(_display, [name UTF8String], False);
    _receivingProperty = XInternAtom(_display, "RECEIVING_PROPERTY", False);

    int screen = DefaultScreen(_display);
    _window = XCreateSimpleWindow(_display, RootWindow(_display, screen), -10,
                                  -10, 1, 1, 0, 0, 0);
    // The selection events are sent without asking for them.
    XSelectInput(_display, _window, PropertyChangeMask);

    [x11Display setWindow: self forID: _window];

    return self;
}

- (void) ensureSelectionOwner {
    if (_typeToData != nil) {
        // Already an owner.
        return;
    }

    XSetSelectionOwner(_display, _selectionName, _window,
                       CurrentTime); // FIXME: don't use CurrentTime
    XFlush(_display);

    _typeToData = [NSMutableDictionary new];
    _typeToOwner = [NSMutableDictionary new];
}

- (NSInteger) clearContents {
    [self ensureSelectionOwner];

    for (id owner in [NSSet setWithArray: [_typeToOwner allValues]]) {
        if ([owner respondsToSelector: @selector(pasteboardChangedOwner:)])
            [owner pasteboardChangedOwner: self];
    }
    [_typeToOwner removeAllObjects];
    [_typeToData removeAllObjects];

    return ++_changeCount;
}

- (void) giveUpSelectionOwner {
    if (_typeToData == nil)
        return;

    [self clearContents];

    [_typeToOwner release];
    _typeToOwner = nil;

    [_typeToData release];
    _typeToData = nil;
}

- (NSString *) name {
    return _name;
}

- (void) dealloc {
    [(X11Display *) [NSDisplay currentDisplay] setWindow: nil forID: _window];
    XDestroyWindow(_display, _window);

    [self giveUpSelectionOwner];
    [_name release];
    [super dealloc];
}

- (NSInteger) changeCount {
    return _changeCount;
}

- (void) selectionClear: (XSelectionClearEvent *) event {
    [self giveUpSelectionOwner];
}

+ (BOOL) isStringType: (NSPasteboardType) type {
    return [type isEqual: NSStringPboardType] ||
           [type isEqual: @"public.utf8-plain-text"];
}

+ (NSArray<NSString *> *) targetsForType: (NSPasteboardType) type {
    if ([self isStringType: type]) {
        return @[
            @"UTF8_STRING", @"STRING", @"TEXT", @"text/plain",
            @"text/plain;charset=utf-8"
        ];
    }
    // TODO...
    return @[ type ];
}

+ (NSPasteboardType) typeForTarget: (NSString *) target {
    if ([target isEqual: @"STRING"] || [target isEqual: @"TEXT"] ||
        [target isEqual: @"text/plain"] ||
        [target isEqual: @"text/plain;charset=utf-8"] ||
        [target isEqual: @"UTF8_STRING"]) {
        return NSStringPboardType;
    }
    // TODO...
    return target;
}

// Waits for an event of this type for our window.
- (BOOL) waitForEvent: (XEvent *) event type: (int) type {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: kSelectionTimeout];

    while (!XCheckTypedWindowEvent(_display, _window, type, event)) {
        NSTimeInterval left = [limit timeIntervalSinceNow];
        if (left <= 0)
            return NO;

        struct pollfd fd = {ConnectionNumber(_display), POLLIN, 0};
        poll(&fd, 1, MIN(left * 1000 + 1, 100));
    }
    return YES;
}

- (NSData *) readReceivingPropertyOfType: (Atom *) type format: (int *) format {
    unsigned char *value = NULL;
    unsigned long items = 0, remaining;

    XGetWindowProperty(_display, _window, _receivingProperty, 0, 0x1FFFFFFF,
                       True, AnyPropertyType, type, format, &items, &remaining,
                       &value);
    if (*type == None)
        return nil;

    // Xlib returns items of 32 bits as longs.
    NSUInteger size = *format == 32 ? sizeof(long) : *format / 8;
    NSData *data = [NSData dataWithBytes: value length: items * size];
    XFree(value);
    return data;
}

// Asks the application that owns the selection for it. `format` is 8 for data
// and 32 for a list of atoms.
- (NSData *) dataForTarget: (NSString *) target format: (int) expectedFormat {
    Atom type;
    int format;
    XEvent event;

    // Drop what a request that timed out left.
    while (XCheckTypedWindowEvent(_display, _window, SelectionNotify, &event))
        ;
    XDeleteProperty(_display, _window, _receivingProperty);
    XConvertSelection(_display, _selectionName,
                      XInternAtom(_display, [target UTF8String], False),
                      _receivingProperty, _window,
                      CurrentTime); // FIXME: don't use CurrentTime
    if (![self waitForEvent: &event type: SelectionNotify] ||
        event.xselection.property == None)
        return nil;

    while (XCheckTypedWindowEvent(_display, _window, PropertyNotify, &event))
        ;
    NSData *data = [self readReceivingPropertyOfType: &type format: &format];

    if (data != nil && type == XInternAtom(_display, "INCR", False)) {
        // Large data comes in pieces. The last one is empty.
        NSMutableData *all = [NSMutableData data];
        while ([self waitForEvent: &event type: PropertyNotify]) {
            if (event.xproperty.atom != _receivingProperty ||
                event.xproperty.state != PropertyNewValue)
                continue;
            data = [self readReceivingPropertyOfType: &type format: &format];
            if (data == nil)
                return nil;
            if ([data length] == 0)
                return format == expectedFormat ? all : nil;
            [all appendData: data];
        }
        return nil;
    }

    return format == expectedFormat ? data : nil;
}

- (NSData *) dataForType: (NSPasteboardType) type {
    if (type == nil)
        return nil;

    if (_typeToOwner != nil) {
        // We're the owner; just fetch the data directly.
        id<NSPasteboardTypeOwner> owner = _typeToOwner[type];
        [owner pasteboard: self provideDataForType: type];
        return _typeToData[type];
    }

    return [self dataForTarget: [X11Pasteboard targetsForType: type][0]
                        format: 8];
}

static NSStringEncoding encodingForType(NSPasteboardType type) {
    return [type isEqual: @"public.utf16-plain-text"] ? NSUnicodeStringEncoding
                                                      : NSUTF8StringEncoding;
}

- (NSString *) stringForType: (NSPasteboardType) type {
    NSData *data = [self dataForType: type];
    if (data == nil)
        return nil;

    return [[[NSString alloc] initWithData: data
                                  encoding: encodingForType(type)] autorelease];
}

- (NSInteger) addTypes: (NSArray<NSPasteboardType> *) types
                 owner: (id<NSPasteboardTypeOwner>) owner
{
    [self ensureSelectionOwner];
    for (NSPasteboardType type in types) {
        // Without an owner the data is set later, but the type is there.
        _typeToData[type] = owner == nil ? [NSData data] : nil;
        _typeToOwner[type] = owner;
    }
    return _changeCount;
}

- (NSInteger) declareTypes: (NSArray<NSPasteboardType> *) types
                     owner: (id<NSPasteboardTypeOwner>) owner
{
    [self clearContents];
    return [self addTypes: types owner: owner];
}

- (BOOL) setData: (NSData *) data forType: (NSPasteboardType) type {
    if (data == nil || type == nil)
        return NO;

    [self ensureSelectionOwner];
    // Make sure to retain data before releasing the owner,
    // because it might be the owner that is providing us
    // with this data.
    _typeToData[type] = data;
    // NOT SENT: [_typeToOwner[type] pasteboardChangedOwner: self];
    [_typeToOwner removeObjectForKey: type];
    return YES;
}

- (BOOL) setString: (NSString *) string forType: (NSPasteboardType) type {
    NSData *data = [string dataUsingEncoding: encodingForType(type)];
    return [self setData: data forType: type];
}

- (NSArray<NSPasteboardType> *) types {
    if (_typeToData != nil)
        return [[_typeToData allKeys]
                arrayByAddingObjectsFromArray: [_typeToOwner allKeys]];

    NSMutableArray<NSPasteboardType> *types = [NSMutableArray array];
    NSData *targets = [self dataForTarget: @"TARGETS" format: 32];
    const long *atoms = [targets bytes];

    for (NSUInteger i = 0; i < [targets length] / sizeof(long); i++) {
        char *name = XGetAtomName(_display, atoms[i]);
        NSPasteboardType type =
                [X11Pasteboard typeForTarget: [NSString stringWithUTF8String: name]];
        XFree(name);
        if (![types containsObject: type])
            [types addObject: type];
    }
    return types;
}

- (void) selectionNotify: (XSelectionEvent *) event {
    // -dataForTarget:format: takes these from the queue.
}

- (void) selectionRequest: (XSelectionRequestEvent *) event {
    void (^reply)(BOOL success) = ^(BOOL success) {
      XEvent replyEvent;
      XSelectionEvent *re = &replyEvent.xselection;
      re->type = SelectionNotify;
      re->requestor = event->requestor;
      re->selection = event->selection;
      re->target = event->target;
      re->property = success ? event->property : None;
      re->time = event->time;
      XSendEvent(_display, event->requestor, True, NoEventMask, &replyEvent);
      XFlush(_display);
    };

    if (event->target == None) {
        reply(NO);
        return;
    }

    char *rawTarget = XGetAtomName(_display, event->target);
    NSString *target = [NSString stringWithUTF8String: rawTarget];
    XFree(rawTarget);

    if ([target isEqual: @"TARGETS"]) {
        NSArray<NSPasteboardType> *types = [self types];
        size_t count = 1;
        for (NSPasteboardType type in types) {
            NSArray<NSString *> *ts = [X11Pasteboard targetsForType: type];
            count += [ts count];
        }
        long targets[count];
        size_t i = 0;
        for (NSPasteboardType type in types) {
            NSArray<NSString *> *ts = [X11Pasteboard targetsForType: type];
            for (NSString *t in ts) {
                targets[i++] = XInternAtom(_display, [t UTF8String], False);
            }
        }
        targets[i++] = event->target; // TARGETS itself

        XChangeProperty(_display, event->requestor, event->property,
                        XA_ATOM, 32, PropModeReplace,
                        (unsigned char *) targets, count);
        reply(YES);
        return;
    }

    NSPasteboardType type = [X11Pasteboard typeForTarget: target];
    if ([type isEqual: NSStringPboardType] &&
        ![[self types] containsObject: type])
        type = @"public.utf8-plain-text";

    id<NSPasteboardTypeOwner> owner = _typeToOwner[type];
    [owner pasteboard: self provideDataForType: type];

    NSData *data = _typeToData[type];
    if (data == nil) {
        reply(NO);
        return;
    }

    // TODO: INCR

    XChangeProperty(_display, event->requestor, event->property, event->target,
                    8, PropModeReplace, [data bytes], [data length]);

    reply(YES);
}

- (void) propertyNotify: (XPropertyEvent *) event {
    // TODO
}

- (id) delegate {
    // To sook somewhat like an X11Window to X11Display.
    return nil;
}

@end
