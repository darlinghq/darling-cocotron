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
#import <AppKit/NSKeyValueBinding.h>
#import <AppKit/NSObject+BindingSupport.h>
#import <CoreData/NSEntityDescription.h>
#import <CoreData/NSFetchRequest.h>
#import <CoreData/NSManagedObjectContext.h>
#import "_NSManagedProxy.h"

@interface NSObjectController (forward)
- (void) _selectionWillChange;
- (void) _selectionDidChange;

@end

@interface NSObjectController ()
// YES for the controllers whose content is an array of objects (NSArrayController, NSTreeController).
- (BOOL) _holdsMultipleObjects;
- (void) _setFetchedObjects: (NSArray *) objects merge: (BOOL) merge;
- (void) _performFetch;
- (BOOL) _contentIsBound;
- (void) _contentWasSet;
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
            // version 1 an object (the _NSManagedProxy of an entity mode controller, else
            // nil) and a byte of unknown meaning.
            char editable = 1, automaticallyPreparesContent = 0;
            id className = [[coder decodeObject] retain];
            [coder decodeValuesOfObjCTypes: "cc", &editable, &automaticallyPreparesContent];
            id proxy = nil;
            if (version >= 1) {
                char unknownByte;
                proxy = [coder decodeObject];
                [coder decodeValuesOfObjCTypes: "c", &unknownByte];
            }

            _objectClassName = [className isKindOfClass: [NSString class]] ? [className copy] : nil;
            [className release];
            if (_objectClassName == nil)
                _objectClassName = @"NSMutableDictionary";
            _editable = editable != 0;
            _automaticallyPreparesContent = automaticallyPreparesContent != 0;
            if ([proxy isKindOfClass: [_NSManagedProxy class]]) {
                NS_EXTRA(NSObjectController, self)->_entityName = [[(_NSManagedProxy *) proxy entityName] copy];
                NS_EXTRA(NSObjectController, self)->_fetchPredicate = [[(_NSManagedProxy *) proxy fetchPredicate] retain];
            }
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
        // Observed on macOS 26.1 (an archived entity mode controller): the entity name and fetch predicate are
        // archived in the object under _NSManagedProxy, lazy fetching on the controller as _NSUsesLazyFetching.
        id proxy = [coder decodeObjectForKey: @"_NSManagedProxy"];
        if ([proxy isKindOfClass: [_NSManagedProxy class]]) {
            NS_EXTRA(NSObjectController, self)->_entityName = [[(_NSManagedProxy *) proxy entityName] copy];
            NS_EXTRA(NSObjectController, self)->_fetchPredicate = [[(_NSManagedProxy *) proxy fetchPredicate] retain];
        }
        NS_EXTRA(NSObjectController, self)->_usesLazyFetching = [coder decodeBoolForKey: @"_NSUsesLazyFetching"];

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

// Documented, and observed on macOS 26.1: the content becomes one new object of the object class (newObject).
- (void) prepareContent {
    id object = [self newObject];
    [self setContent: object];
    [object release];
}

// Documented: with automaticallyPreparesContent and a managed object context the initial content is fetched
// from the context with the fetch predicate; without a context (or entity name) prepareContent creates it.
- (void) awakeFromNib {
    NS_EXTRA(NSObjectController, self)->_awokeFromNib = YES;
    if (![self automaticallyPreparesContent])
        return;
    // Observed on macOS 26.1: awakeFromNib leaves the content of a bound controller as the binding set it (nibs
    // connect bindings before awakeFromNib), with or without a context. GUESS: the test is the binding, not content.
    if ([self _contentIsBound])
        return;
    // Observed on macOS 26.1: with a context and an entity name the fetch runs one run-loop turn later; with an
    // entity name but no context the content stays empty; with a context but no entity name the content is
    // prepared, nothing is fetched or raised. Every other fetch without an entity name raises.
    // Test: tests/appkit-object-controller-core-data.m
    if (NS_EXTRA(NSObjectController, self)->_entityName != nil) {
        if (NS_EXTRA(NSObjectController, self)->_managedObjectContext != nil)
            [self performSelector: @selector(_performFetch) withObject: nil afterDelay: 0.0];
    } else {
        [self prepareContent];
    }
}

- (BOOL) _contentIsBound {
    return [self infoForBinding: NSContentBinding] != nil || [self infoForBinding: NSContentArrayBinding] != nil ||
           [self infoForBinding: NSContentObjectBinding] != nil || [self infoForBinding: NSContentSetBinding] != nil;
}

// The content a context change empties before its fetch.
- (void) _clearContentForFetch {
    [self setContent: nil];
}

- (id) content {
    return [[_content retain] autorelease];
}

// Hook for the controllers that arrange their content: called once the content is stored (also when the same content
// is set again, without notifications), before "content" is posted, so an observer of "content" sees the new arrangement.
// Evidence: black-box observation on macOS 26.1 (tier 2), probe P32: arrangedObjects already hold the new content inside
// the one "content" callback. Test: tests/appkit-controller-content-arranged.m
- (void) _contentWasSet {
}

- (void) setContent: (id) value {
    if (value != _content) {
        [self willChangeValueForKey: @"content"];
        if (![self _holdsMultipleObjects])
            [self _selectionWillChange];

        [_content release];
        _content = [value retain];

        if (![self _holdsMultipleObjects])
            [self _selectionDidChange];
        [self _contentWasSet];
        [self didChangeValueForKey: @"content"];
    } else {
        [self _contentWasSet];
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
    if (NS_EXTRA_ALLOCATED(NSObjectController, self)) {
        [NS_EXTRA(NSObjectController, self)->_managedObjectContext release];
        [NS_EXTRA(NSObjectController, self)->_entityName release];
        [NS_EXTRA(NSObjectController, self)->_fetchPredicate release];
    }
    [_selection release];
    _selection = nil;
    [_objectClassName release];
    [_content release];
    [_observedKeys release];
    NS_EXTRA_FREE(NSObjectController, self);
    [super dealloc];
}

- (void) addObject: (id) object {
    [self setContent: object];
}

- (void) removeObject: (id) object {
    if (object == [self content])
        [self setContent: nil];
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

- (void) removeObserver: (NSObject *) observer
             forKeyPath: (NSString *) keyPath
                context: (void *) context
{
    [super removeObserver: observer forKeyPath: keyPath context: context];
    [_observedKeys removeObject: keyPath];
}

#pragma mark Core Data support

- (NSManagedObjectContext *) managedObjectContext {
    return NS_EXTRA(NSObjectController, self)->_managedObjectContext;
}

- (void) setManagedObjectContext: (NSManagedObjectContext *) context {
    if (context != NS_EXTRA(NSObjectController, self)->_managedObjectContext) {
        [NS_EXTRA(NSObjectController, self)->_managedObjectContext release];
        NS_EXTRA(NSObjectController, self)->_managedObjectContext = [context retain];
        // Observed on macOS 26.1: a context set after awakeFromNib, with automaticallyPreparesContent, empties the
        // content and fetches one run-loop turn later (raising then if there is no entity name); the setter itself
        // neither fetches nor raises. Without automaticallyPreparesContent nothing is fetched.
        // GUESS (not probed): a bound content is left alone, as awakeFromNib does, and taking the context away drops
        // a pending automatic fetch.
        if (NS_EXTRA(NSObjectController, self)->_awokeFromNib && [self automaticallyPreparesContent] &&
            ![self _contentIsBound]) {
            if (context != nil) {
                [self _clearContentForFetch];
                [self performSelector: @selector(_performFetch) withObject: nil afterDelay: 0.0];
            } else {
                [NSObject cancelPreviousPerformRequestsWithTarget: self selector: @selector(_performFetch) object: nil];
            }
        }
    }
}

- (NSString *) entityName {
    return NS_EXTRA(NSObjectController, self)->_entityName;
}

- (void) setEntityName: (NSString *) name {
    if (name != NS_EXTRA(NSObjectController, self)->_entityName) {
        [NS_EXTRA(NSObjectController, self)->_entityName release];
        NS_EXTRA(NSObjectController, self)->_entityName = [name copy];
    }
}

- (NSPredicate *) fetchPredicate {
    return NS_EXTRA(NSObjectController, self)->_fetchPredicate;
}

- (void) setFetchPredicate: (NSPredicate *) predicate {
    if (predicate != NS_EXTRA(NSObjectController, self)->_fetchPredicate) {
        [NS_EXTRA(NSObjectController, self)->_fetchPredicate release];
        NS_EXTRA(NSObjectController, self)->_fetchPredicate = [predicate retain];
    }
}

// Documented as an efficiency setting only. GUESS: the flag is kept and fetches still read everything in one request;
// the batching it enables (and the batch size default com.apple.CocoaBindings.LazyFetchBatchSize) is not implemented.
- (BOOL) usesLazyFetching {
    return NS_EXTRA(NSObjectController, self)->_usesLazyFetching;
}

- (void) setUsesLazyFetching: (BOOL) flag {
    NS_EXTRA(NSObjectController, self)->_usesLazyFetching = flag;
}

// Black-box probes on macOS 26.7.3 (tier 2): without a context the default request raises
// NSInternalInconsistencyException; with a context but no entity name, or a name the model does not have, it raises
// the same exception. The texts are our own.
// Test: tests/appkit-object-controller-core-data.m
- (NSFetchRequest *) defaultFetchRequest {
    if (NS_EXTRA(NSObjectController, self)->_managedObjectContext == nil)
        [NSException raise: NSInternalInconsistencyException
                    format: @"The controller has no managed object context to fetch from"];
    NSString *name = NS_EXTRA(NSObjectController, self)->_entityName;
    NSEntityDescription *entity = name == nil ? nil : [NSEntityDescription entityForName: name
                                                                  inManagedObjectContext: NS_EXTRA(NSObjectController, self)->_managedObjectContext];
    if (entity == nil)
        [NSException raise: NSInternalInconsistencyException
                    format: @"The managed object context knows no entity called %@", name];
    NSFetchRequest *request = [[[NSFetchRequest alloc] init] autorelease];
    [request setEntity: entity];
    [request setPredicate: NS_EXTRA(NSObjectController, self)->_fetchPredicate];
    return request;
}

// GUESS: nothing public documents the single-object case. A controller whose content is an array (array and tree
// controllers) takes the fetched objects as its content; one with a single content object takes the first object
// (none leaves it empty). merge: adds the objects the content does not hold yet, and is ignored by a single
// content object controller (a fetched object replaces its content).
- (BOOL) _holdsMultipleObjects {
    return NO;
}

- (void) _setFetchedObjects: (NSArray *) objects merge: (BOOL) merge {
    if ([self _holdsMultipleObjects]) {
        NSMutableArray *content = [NSMutableArray array];
        if (merge && [_content isKindOfClass: [NSArray class]])
            [content addObjectsFromArray: _content];
        for (id object in objects)
            if (![content containsObject: object])
                [content addObject: object];
        [self setContent: content];
        return;
    }
    [self setContent: [objects count] ? [objects objectAtIndex: 0] : nil];
}

// Documented: "performs a number of actions that you cannot reproduce"; the ones here are the request, the
// execution on the context and the content update. A nil request is the default fetch request (probed on macOS 26.7.3).
- (BOOL) fetchWithRequest: (NSFetchRequest *) request
                    merge: (BOOL) merge
                    error: (NSError **) error
{
    if (NS_EXTRA(NSObjectController, self)->_managedObjectContext == nil)
        [NSException raise: NSInternalInconsistencyException
                    format: @"%@: fetchWithRequest:merge:error: needs a managed object context", [self class]];
    if (request == nil)
        request = [self defaultFetchRequest];
    NSArray *objects = [NS_EXTRA(NSObjectController, self)->_managedObjectContext executeFetchRequest: request error: error];
    if (objects == nil)
        return NO;
    [self _setFetchedObjects: objects merge: merge];
    return YES;
}

// Documented: the fetch happens in the next iteration of the run loop. GUESS: a failed fetch raises there
// (the documentation says the error is presented as a sheet), and a missing context or entity name raises there too.
- (void) fetch: (id) sender {
    // Probed on macOS 26.7.3: nothing is raised here, not even without a context or an entity name; the fetch (and its
    // raise) happens when the run loop turns.
    [self performSelector: @selector(_performFetch) withObject: nil afterDelay: 0.0];
}

- (void) _performFetch {
    NSError *error = nil;
    if (![self fetchWithRequest: nil merge: NO error: &error])
        [NSException raise: NSInternalInconsistencyException
                    format: @"%@: fetch: failed: %@", [self class], error];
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
