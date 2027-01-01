/*
 This file is part of Darling.

 Copyright (C) 2021 Lubos Dolezel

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

#import <AppKit/NSApplication.h>
#import <AppKit/NSNib.h>
#import <AppKit/NSStoryboard-Private.h>
#import <AppKit/NSViewController.h>
#import <AppKit/NSWindowController.h>
#include <pthread.h>
#include <string.h>
#import <objc/runtime.h>
#import "NSStubForwarding-Private.h"

// A compiled .storyboardc is a directory holding one nib per scene plus an Info.plist that names the
// initial scene and maps scene identifiers to nib names.
static NSString *const NSStoryboardInitialIdentifierKey = @"NSStoryboardDesignatedEntryPointIdentifier";
static NSString *const NSStoryboardNibNamesKey = @"NSViewControllerIdentifiersToNibNames";
static NSString *const NSStoryboardMainMenuKey = @"NSStoryboardMainMenu";

// The storyboard whose nib is being instantiated on this thread. Kept in the
// thread dictionary: thread-local variables are not available to 32-bit
// Mach-O objects.
static NSString *const NSStoryboardInstantiatingKey = @"_NSStoryboardInstantiating";

static NSStoryboard *currentInstantiatingStoryboard(void) {
    return [[[NSThread currentThread] threadDictionary] objectForKey: NSStoryboardInstantiatingKey];
}

static void setCurrentInstantiatingStoryboard(NSStoryboard *storyboard) {
    NSMutableDictionary *dictionary = [[NSThread currentThread] threadDictionary];

    if (storyboard != nil)
        [dictionary setObject: storyboard forKey: NSStoryboardInstantiatingKey];
    else
        [dictionary removeObjectForKey: NSStoryboardInstantiatingKey];
}

// The scene owner that is loading with a creator block on this thread. The decoder may reach the scene's own
// controller from any object, in any order: UIFoundation's NIBArchive decoder says when it is decoding it, and in
// a keyed archive a key marks it.
static NSString *const NSStoryboardLoadingOwnerKey = @"_NSStoryboardLoadingSceneOwner";
#define SCENE_CONTROLLER_KEY "_DarlingSceneController"

static void setThreadObject(NSString *key, id object) {
    NSMutableDictionary *dictionary = [[NSThread currentThread] threadDictionary];

    if (object != nil)
        [dictionary setObject: object forKey: key];
    else
        [dictionary removeObjectForKey: key];
}

extern CFTypeID _CFKeyedArchiverUIDGetTypeID(void);
extern uint32_t _CFKeyedArchiverUIDGetValue(CFTypeRef uid);

// Equal UIDs can be separate objects, and CFEqual compares those by pointer.
static NSUInteger archivedIndex(id uid) {
    if (uid == nil || CFGetTypeID((CFTypeRef) uid) != _CFKeyedArchiverUIDGetTypeID())
        return NSNotFound;
    return _CFKeyedArchiverUIDGetValue((CFTypeRef) uid);
}

static id archivedObject(NSArray *objects, id uid) {
    NSUInteger index = archivedIndex(uid);
    return index < [objects count] ? [objects objectAtIndex: index] : nil;
}

// A copy with a true value under SCENE_CONTROLLER_KEY added to the destination of the File's Owner's sceneController
// connector; nil when there is no such connector or this is not a keyed archive.
static NSData *markKeyedArchive(NSData *data) {
    NSDictionary *plist = [NSPropertyListSerialization propertyListWithData: data
                                                                    options: NSPropertyListMutableContainers
                                                                     format: NULL
                                                                      error: NULL];
    if (![plist isKindOfClass: [NSDictionary class]])
        return nil;
    NSArray *objects = [plist objectForKey: @"$objects"];
    NSDictionary *top = [plist objectForKey: @"$top"];
    if (![objects isKindOfClass: [NSArray class]] || ![top isKindOfClass: [NSDictionary class]])
        return nil;
    NSDictionary *objectData = archivedObject(objects, [top objectForKey: @"IB.objectdata"]);
    if (![objectData isKindOfClass: [NSDictionary class]])
        return nil;
    NSUInteger root = archivedIndex([objectData objectForKey: @"NSRoot"]);
    if (root == NSNotFound)
        return nil;

    for (NSDictionary *connector in objects) {
        if (![connector isKindOfClass: [NSDictionary class]] ||
            archivedIndex([connector objectForKey: @"NSSource"]) != root ||
            ![archivedObject(objects, [connector objectForKey: @"NSLabel"]) isEqual: @"sceneController"])
            continue;
        NSMutableDictionary *controller = archivedObject(objects, [connector objectForKey: @"NSDestination"]);
        if (![controller isKindOfClass: [NSDictionary class]])
            continue;
        [controller setObject: [NSNumber numberWithBool: YES] forKey: @SCENE_CONTROLLER_KEY];
        return [NSPropertyListSerialization dataWithPropertyList: plist
                                                          format: NSPropertyListBinaryFormat_v1_0
                                                         options: 0
                                                           error: NULL];
    }
    return nil;
}

@interface NSNib (NSStoryboardCreator)
- (BOOL) _markSceneController;
@end

@implementation NSNib (NSStoryboardCreator)

// NO when it is known before loading that the block cannot be called. NSKeyedUnarchiver cannot say which object it
// is decoding, so a keyed archive is marked; of a NIBArchive only the decoder is checked here.
- (BOOL) _markSceneController {
    if ([_data length] >= 10 && memcmp([_data bytes], "NIBArchive", 10) == 0)
        return [NSClassFromString(@"UINibDecoder")
                instancesRespondToSelector: @selector(_isDecodingDestinationOfRootConnectorLabeled:)];
    NSData *marked = markKeyedArchive(_data);
    if (marked == nil)
        return NO;
    [_data release];
    _data = [marked retain];
    return YES;
}

@end

static void raiseNoController(NSString *nibName) {
    [NSException raise: NSInternalInconsistencyException
                format: @"Storyboard scene %@ cannot give its controller to the creator block", nibName];
}

// NSKeyedUnarchiver and UINibDecoder have it.
@interface NSCoder (NSStoryboardCreator)
- (void) replaceObject: (id) object withObject: (id) replacement;
// UINibDecoder only; without it a creator is not called for a NIBArchive scene.
- (BOOL) _isDecodingDestinationOfRootConnectorLabeled: (NSString *) label;
@end

#if __BLOCKS__
static void standIn(NSStoryboardSceneOwner *owner, id object) {
    if (owner->_standIn != object) {
        [owner->_creatorCoder replaceObject: owner->_standIn withObject: object];
        owner->_standIn = object;
    }
}

static id callCreator(NSStoryboardSceneOwner *owner, id placeholder, NSCoder *coder) {
    id controller = nil;

    owner->_creatorCalled = YES;
    owner->_creatorCoder = coder;
    owner->_standIn = placeholder;
    @try {
        controller = ((NSStoryboardControllerCreator) owner->_creator)(coder);
        // The default initializer would run the app's -initWithCoder: a second time.
        // ASSUMPTION: nil after initializing with the coder raises.
        if (controller == nil && owner->_standIn != placeholder)
            [NSException raise: NSInternalInconsistencyException
                        format: @"The creator block returned nil after initializing a controller"];
        // ASSUMPTION: any object is accepted, whether or not the block used the coder.
        if (controller != nil)
            standIn(owner, controller);
    } @catch (id exception) {
        // NSNib turns a NIBArchive decoding exception into a failed load; the storyboard raises this one again.
        owner->_creatorException = [exception retain];
        @throw;
    } @finally {
        owner->_creatorCoder = nil;
    }
    return controller;
}

static BOOL decodingSceneController(NSCoder *coder) {
    if ([coder respondsToSelector: @selector(_isDecodingDestinationOfRootConnectorLabeled:)])
        return [coder _isDecodingDestinationOfRootConnectorLabeled: @"sceneController"];
    return [coder allowsKeyedCoding] && [coder containsValueForKey: @SCENE_CONTROLLER_KEY];
}

// A subclass with its own -initWithCoder: keeps going on self after its superclass's, so only the class whose
// initializer is the outermost one (or a class swapper) hands the scene's controller to the block.
id _NSStoryboardControllerFromCreator(id self, Class base, NSCoder *coder) {
    NSStoryboardSceneOwner *owner =
            [[[NSThread currentThread] threadDictionary] objectForKey: NSStoryboardLoadingOwnerKey];

    // After the call only the controllers the block initializes matter, so the decoder is not asked about others.
    if (owner == nil || (owner->_creatorCalled && (base == Nil || owner->_creatorCoder != coder)) ||
        !decodingSceneController(coder))
        return nil;
    if (owner->_creatorCalled) {
        // The block is initializing the controller: references decoded from now on resolve to it.
        standIn(owner, self);
        return nil;
    }
    if (base != Nil &&
        [self methodForSelector: @selector(initWithCoder:)] != [base instanceMethodForSelector: @selector(initWithCoder:)])
        return nil;
    id made = [callCreator(owner, self, coder) retain];
    if (made != nil) {
        // References decoded before the block's [super initWithCoder:] still hold self.
        objc_setAssociatedObject(made, SCENE_CONTROLLER_KEY, self, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [self release];
    }
    return made;
}
#endif /* __BLOCKS__ */

@interface NSStoryboardControllerPlaceholder : NSObject
@end

@implementation NSStoryboard

+ (NSStoryboard *) mainStoryboard {
    static NSStoryboard *mainStoryboard;
    static BOOL looked;
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;

    // looked for once, by the class first asked
    pthread_mutex_lock(&lock);
    if (!looked) {
        looked = YES;
        NSString *name = [[NSBundle mainBundle] objectForInfoDictionaryKey: @"NSMainStoryboardFile"];
        if (name != nil)
            mainStoryboard = [[self storyboardWithName: name bundle: nil] retain];
    }
    pthread_mutex_unlock(&lock);
    return mainStoryboard;
}

+ (instancetype) storyboardWithName: (NSStoryboardName) name bundle: (NSBundle *) bundle {
    if (name == nil)
        [NSException raise: NSInvalidArgumentException
                    format: @"+[NSStoryboard storyboardWithName:bundle:] name is nil"];
    if (bundle == nil)
        bundle = [NSBundle mainBundle];

    NSString *path = [bundle pathForResource: name ofType: @"storyboardc"];
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:
            [path stringByAppendingPathComponent: @"Info.plist"]];
    if (info == nil)
        [NSException raise: NSInvalidArgumentException
                    format: @"Could not find a storyboard named '%@' in bundle %@", name, bundle];

    NSStoryboard *storyboard = [[[self alloc] init] autorelease];
    NS_EXTRA(NSStoryboard, storyboard)->_path = [path copy];
    NS_EXTRA(NSStoryboard, storyboard)->_info = [info retain];
    return storyboard;
}

+ (NSStoryboard *) _instantiatingStoryboard {
    return currentInstantiatingStoryboard();
}

- (void) dealloc {
    [NS_EXTRA(NSStoryboard, self)->_path release];
    [NS_EXTRA(NSStoryboard, self)->_info release];
    NS_EXTRA_FREE(NSStoryboard, self);
    [super dealloc];
}

- (NSString *) _pathForNibNamed: (NSString *) name {
    NSString *path = [[NS_EXTRA(NSStoryboard, self)->_path stringByAppendingPathComponent: name] stringByAppendingPathExtension: @"nib"];
    return [[NSFileManager defaultManager] fileExistsAtPath: path] ? path : nil;
}

- (NSArray *) _instantiateNibNamed: (NSString *) name owner: (id) owner {
    NSString *path = [self _pathForNibNamed: name];
    NSNib *nib = path == nil ? nil : [[[NSNib alloc] initWithContentsOfURL: [NSURL fileURLWithPath: path]] autorelease];
    NSMutableArray *topLevelObjects = [NSMutableArray array];
    NSMutableDictionary *nameTable = [NSMutableDictionary dictionaryWithObjectsAndKeys:
            topLevelObjects, NSNibTopLevelObjects, self, NSStoryboardSceneExternalObjectKey, nil];
    NSStoryboard *outer = [[currentInstantiatingStoryboard() retain] autorelease];
    BOOL loaded;

    if (owner != nil)
        [nameTable setObject: owner forKey: NSNibOwner];
    if ([owner isKindOfClass: [NSStoryboardSceneOwner class]] && ((NSStoryboardSceneOwner *) owner)->_creator != nil &&
        nib != nil && ![nib _markSceneController])
        raiseNoController(name);
    setCurrentInstantiatingStoryboard(self);
    @try {
        loaded = [nib instantiateNibWithExternalNameTable: nameTable];
    } @finally {
        setCurrentInstantiatingStoryboard(outer);
    }
    if (!loaded)
        [NSException raise: NSInternalInconsistencyException
                    format: @"Unable to load nib %@ of storyboard %@", name, NS_EXTRA(NSStoryboard, self)->_path];
    // The nib load retains top-level objects for its caller; this array keeps them instead.
    [topLevelObjects makeObjectsPerformSelector: @selector(autorelease)];
    return topLevelObjects;
}

// NSApplicationMain's counterpart of loading NSMainNibFile: the storyboard's main menu, then its
// initial window controller, shown and kept for the life of the app.
- (void) _instantiateAsMainStoryboard {
    NSString *menuName = [NS_EXTRA(NSStoryboard, self)->_info objectForKey: NSStoryboardMainMenuKey];
    if (menuName != nil)
        [[self _instantiateNibNamed: menuName owner: NSApp] retain];

    id controller = [self instantiateInitialController];
    if (controller == nil)
        return;
    if (![controller isKindOfClass: [NSWindowController class]])
        [NSException raise: NSInternalInconsistencyException
                    format: @"Initial controller %@ of main storyboard %@ is not a window controller", controller, NS_EXTRA(NSStoryboard, self)->_path];
    [controller retain];
    [controller showWindow: nil];
}

- (id) instantiateInitialController {
    NSString *identifier = [NS_EXTRA(NSStoryboard, self)->_info objectForKey: NSStoryboardInitialIdentifierKey];
    return identifier == nil ? nil : [self instantiateControllerWithIdentifier: identifier];
}

#if __BLOCKS__
// The block runs while the scene's own controller is decoded, with the decoder on its values.
// ASSUMPTION: that is when the nib first refers to it, before any outlet is connected or object awoken.
- (id) instantiateInitialControllerWithCreator: (NSStoryboardControllerCreator) block {
    NSString *identifier = [NS_EXTRA(NSStoryboard, self)->_info objectForKey: NSStoryboardInitialIdentifierKey];
    return identifier == nil ? nil : [self instantiateControllerWithIdentifier: identifier creator: block];
}

- (id) instantiateControllerWithIdentifier: (NSStoryboardSceneIdentifier) identifier
                                   creator: (NSStoryboardControllerCreator) block
{
    return [self _instantiateControllerWithIdentifier: identifier creatorBlock: block];
}
#endif /* __BLOCKS__ */

- (id) instantiateControllerWithIdentifier: (NSStoryboardSceneIdentifier) identifier {
    return [self _instantiateControllerWithIdentifier: identifier creatorBlock: nil];
}

- (id) _instantiateControllerWithIdentifier: (NSStoryboardSceneIdentifier) identifier creatorBlock: (id) creator {
    NSString *nibName = [[NS_EXTRA(NSStoryboard, self)->_info objectForKey: NSStoryboardNibNamesKey] objectForKey: identifier];
    if (nibName == nil)
        [NSException raise: NSInvalidArgumentException
                    format: @"Storyboard %@ doesn't contain a controller with identifier '%@'", NS_EXTRA(NSStoryboard, self)->_path, identifier];

    // A scene nib may hold several controllers. The scene's own one is the object
    // its File's Owner reaches through the sceneController outlet; the rest are
    // reachable only through connections of that controller.
    NSStoryboardSceneOwner *owner = [[[NSStoryboardSceneOwner alloc] init] autorelease];
    id controller = nil;
    NSArray *topLevelObjects = nil;
    id outer = [[[[NSThread currentThread] threadDictionary] objectForKey: NSStoryboardLoadingOwnerKey] retain];
    owner->_creator = creator;
    setThreadObject(NSStoryboardLoadingOwnerKey, creator != nil ? owner : nil);
    @try {
        topLevelObjects = [self _instantiateNibNamed: nibName owner: owner];
    } @catch (NSException *exception) {
        if (owner->_creatorException == nil)
            @throw;
    } @finally {
        setThreadObject(NSStoryboardLoadingOwnerKey, outer);
        [outer release];
    }
    if (owner->_creatorException != nil)
        @throw [[owner->_creatorException retain] autorelease];
    // Not called means the controller could not be left to the block; it must not be replaced by a default one.
    if (creator != nil && !owner->_creatorCalled)
        raiseNoController(nibName);
    for (id object in topLevelObjects) {
        // Scenes without the outlet: take the first window controller, else the
        // first view controller.
        if ([object isKindOfClass: [NSWindowController class]]) {
            if (controller == nil || ![controller isKindOfClass: [NSWindowController class]])
                controller = object;
        } else if (controller == nil && [object isKindOfClass: [NSViewController class]])
            controller = object;
    }
    if (owner->_sceneController != nil)
        controller = owner->_sceneController;
    if (controller == nil)
        [NSException raise: NSInternalInconsistencyException
                    format: @"Storyboard scene %@ has no top-level controller", nibName];
    if ([controller isKindOfClass: [NSWindowController class]])
        [controller _installStoryboardContentViewController];
    return controller;
}

@end

// File's Owner of a scene nib. Compiled scenes connect its sceneController outlet to the controller
// the scene stands for.
@implementation NSStoryboardSceneOwner

- (void) setSceneController: (id) controller {
    controller = [controller retain];
    [_sceneController release];
    _sceneController = controller;
}

- (void) dealloc {
    [_creatorException release];
    [_sceneController release];
    [super dealloc];
}

@end

@implementation NSStoryboardControllerPlaceholder

NS_STUB_FORWARDING

@end
