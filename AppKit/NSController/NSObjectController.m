/* Copyright (c) 2006-2007 Christopher J. W. Lloyd, 2007-2008 Johannes Fortmann

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */
#import "NSControllerSelectionProxy.h"
#import "NSObservationProxy.h"
#import <AppKit/NSMenuItem.h>
#import <AppKit/NSObjectController.h>
#import <AppKit/NSRaise.h>
#import <Foundation/NSKeyValueObserving.h>
#import <Foundation/NSKeyedArchiver.h>
#import <Foundation/NSSet.h>
#import <Foundation/NSString.h>
#import <objc/runtime.h>

@interface NSObjectController (forward)
- (void) _selectionWillChange;
- (void) _selectionDidChange;

@end

@implementation NSObjectController
+ (void) initialize {
    [self setKeys: [NSArray arrayWithObjects: @"editable", nil]
            triggerChangeNotificationsForDependentKey: @"canAdd"];
    [self setKeys: [NSArray arrayWithObjects: @"editable", nil]
            triggerChangeNotificationsForDependentKey: @"canInsert"];
    [self setKeys: [NSArray arrayWithObjects: @"editable", @"selection", nil]
            triggerChangeNotificationsForDependentKey: @"canRemove"];
    [self setKeys: [NSArray arrayWithObjects: @"content", nil]
            triggerChangeNotificationsForDependentKey: @"contentObject"];
}

// QUIRK: the controller posts the changes of these keys itself, once per
// actual change, and observing them leaves the controller's class alone
// (+automaticallyNotifiesObserversForKey: is NO). Not documented. Evidence:
// black-box observation on macOS 10.14.4 and 26.7.3 (tier 2).
// Test: tests/appkit-arraycontroller-kvo.m
+ (BOOL) automaticallyNotifiesObserversForKey: (NSString *) key {
    static NSSet *manualKeys;
    if (manualKeys == nil)
        manualKeys = [[NSSet alloc] initWithObjects: @"content", @"objectClass", @"selectedObjects", @"selection",
                                                     @"canAdd", @"canRemove", nil];
    if ([manualKeys containsObject: key])
        return NO;
    return [super automaticallyNotifiesObserversForKey: key];
}

- (id) init {
    return [self initWithContent: nil];
}

- (id) initWithContent: (id) content {
    if ((self = [super init])) {
        _objectClassName = @"NSMutableDictionary";
        _content = [content retain];

        _editable = YES;
        _automaticallyPreparesContent = NO;

        _observedKeys = [[NSCountedSet alloc] init];
        _selection =
                [[NSControllerSelectionProxy alloc] initWithController: self];
    }

    return self;
}

- initWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding]) {
        if ((self = [super initWithCoder: coder])) {
            NSInteger version = [coder versionForClassName: @"NSObjectController"];

            // Class name, the editable and automatically-prepares-content bytes; from
            // version 1 an object (a Core Data proxy holder, not used here) and a byte of
            // unknown meaning.
            char editable = 1, automaticallyPreparesContent = 0;
            id className = [[coder decodeObject] retain];
            [coder decodeValuesOfObjCTypes: "cc", &editable, &automaticallyPreparesContent];
            if (version >= 1) {
                char unknownByte;
                [coder decodeObject];
                [coder decodeValuesOfObjCTypes: "c", &unknownByte];
            }

            _objectClassName = [className isKindOfClass: [NSString class]] ? [className copy] : nil;
            [className release];
            if (_objectClassName == nil)
                _objectClassName = @"NSMutableDictionary";
            _editable = editable != 0;
            _automaticallyPreparesContent = automaticallyPreparesContent != 0;
            _observedKeys = [[NSCountedSet alloc] init];
            _selection = [[NSControllerSelectionProxy alloc] initWithController: self];
        }
        return self;
    }

    if ((self = [super initWithCoder: coder])) {

        _objectClassName =
                [[coder decodeObjectForKey: @"NSObjectClassName"] copy];
        if (_objectClassName == nil)
            _objectClassName = @"NSMutableDictionary";

        _editable = [coder decodeBoolForKey: @"NSEditable"];
        _automaticallyPreparesContent =
                [coder decodeBoolForKey: @"NSAutomaticallyPreparesContent"];

        _observedKeys = [[NSCountedSet alloc] init];
        _selection =
                [[NSControllerSelectionProxy alloc] initWithController: self];
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    if ([coder allowsKeyedCoding]) {
        if (_objectClassName != nil) {
            [coder encodeObject: _objectClassName forKey: @"NSObjectClassName"];
        }
        if (_editable) {
            [coder encodeBool: YES forKey: @"NSEditable"];
        }
        if (_automaticallyPreparesContent) {
            [coder encodeBool: YES forKey: @"NSAutomaticallyPreparesContent"];
        }
    } else {
        NSUnimplementedMethod();
    }
}

- (void) prepareContent {
}

- (void) awakeFromNib {
    if ([self automaticallyPreparesContent]) {
        [self prepareContent];
    }
}

- (id) content {
    return [[_content retain] autorelease];
}

- (void) setContent: (id) value {
    if (value != _content) {
        [self willChangeValueForKey: @"content"];
        [self _selectionWillChange];

        [_content release];
        _content = [value retain];

        [self _selectionDidChange];
        [self didChangeValueForKey: @"content"];
    }
}

- (void) _setContentWithoutKVO: (id) value {
    if (_content != value) {
        [_content release];
        _content = [value retain];
    }
}

- (NSArray *) selectedObjects {
    // No content means no selected objects.
    if (_content == nil)
        return [NSArray array];
    return [NSArray arrayWithObject: _content];
}

- (id) selection {
    return _selection;
}

- (id) _defaultNewObject {
    return [[NSClassFromString(_objectClassName) alloc] init];
}

- (Class) objectClass {
    return NSClassFromString(_objectClassName);
}

- (void) setObjectClass: (Class) objectClass {
    if (objectClass == [self objectClass])
        return;

    NSString *name = objectClass != Nil ? [NSStringFromClass(objectClass) copy] : nil;

    [self willChangeValueForKey: @"objectClass"];
    [_objectClassName release];
    _objectClassName = name;
    [self didChangeValueForKey: @"objectClass"];
}

- (id) newObject {
    return [self _defaultNewObject];
}

- (void) _selectionWillChange {
    [self willChangeValueForKey: @"selection"];
    [_selection controllerWillChange];
}

- (void) _selectionDidChange {
    [_selection controllerDidChange];
    [self didChangeValueForKey: @"selection"];
}

- (void) dealloc {
    [_selection _detachController];
    [_selection release];
    _selection = nil;
    [_objectClassName release];
    [_content release];
    [_observedKeys release];
    [super dealloc];
}

- (BOOL) canAdd; {
    // The content is a single object: it can be added only while there is none (macOS 10.14.4 and 26.7.3).
    return [self isEditable] && _content == nil;
}

- (BOOL) canRemove; {
    return [self isEditable] && [[self selectedObjects] count];
}

- (void) _performAdd: (id) sender {
    id object = [self newObject];
    [self setContent: object];
    [object release];
}

- (void) add: (id) sender {
    if (![self canAdd])
        return;

    // The new object appears on a later run loop pass, not inside the call (macOS 10.14.4 and 26.7.3).
    [self performSelector: @selector(_performAdd:) withObject: sender afterDelay: 0.0];
}

- (void) remove: (id) sender {
    if (![self canRemove])
        return;

    [self setContent: nil];
}

// Only add: and remove: are judged here; any other action is left to its own target (YES, also for nil).
- (BOOL) validateUserInterfaceItem: (id<NSValidatedUserInterfaceItem>) item {
    SEL action = item != nil ? [item action] : NULL;

    if (action != NULL && sel_isEqual(action, @selector(add:)))
        return [self canAdd];
    if (action != NULL && sel_isEqual(action, @selector(remove:)))
        return [self canRemove];

    return YES;
}

- (BOOL) validateMenuItem: (NSMenuItem *) menuItem {
    return [self validateUserInterfaceItem: menuItem];
}

- (BOOL) isEditable {
    return _editable;
}

- (void) setEditable: (BOOL) value {
    _editable = value;
}

- (BOOL) automaticallyPreparesContent {
    return _automaticallyPreparesContent;
}

- (void) setAutomaticallyPreparesContent: (BOOL) value {
    _automaticallyPreparesContent = value;
}

- (void) addObserver: (NSObject *) observer
          forKeyPath: (NSString *) keyPath
             options: (NSKeyValueObservingOptions) options
             context: (void *) context
{
    [_observedKeys addObject: keyPath];
    [super addObserver: observer
            forKeyPath: keyPath
               options: options
               context: context];
}

- (void) removeObserver: (NSObject *) observer
             forKeyPath: (NSString *) keyPath
{
    [_observedKeys removeObject: keyPath];
    [super removeObserver: observer forKeyPath: keyPath];
}

- (id) _observedKeys {
    return _observedKeys;
}

- (id) _contentObject {
    return [self content];
}

- (void) _setContentObject: (id) val {
    [self setContent: val];
}
@end
