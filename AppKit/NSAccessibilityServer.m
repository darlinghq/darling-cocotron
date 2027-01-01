/*
 This file is part of Darling.

 Copyright (C) 2026 Darling contributors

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

// Answers the accessibility requests of other processes (AXUIElement.h). HIServices receives and checks the messages
// and calls the functions here (HIServices/AXServer.h); they ask the objects through the methods of NSAccessibility.h.

#import "NSAccessibilityServer.h"
#import "NSWindow-Private.h"
#import "NSAccessibilityStorage.h"
#import <AppKit/NSApplication.h>
#import <AppKit/NSControl.h>
#import <AppKit/NSScreen.h>
#import <AppKit/NSSecureTextFieldCell.h>
#import <AppKit/NSSecureTextView.h>
#import <AppKit/NSTextView.h>
#import <AppKit/NSWindow.h>
#import <ApplicationServices/ApplicationServices.h>
#import <HIServices/AXServer.h>
#include <dlfcn.h>
#include <math.h>
#include <objc/runtime.h>
#include <pthread.h>

// Of the Objective-C runtime; the compiler emits calls to them for __weak, which the legacy runtime's code cannot use.
extern id objc_initWeakOrNil(id *location, id object);
extern id objc_loadWeakRetained(id *location);
extern void objc_destroyWeak(id *location);

// Methods an element of the program can have
@interface NSObject (NSAccessibilityServer)
- (id) accessibilityAttributeValue: (NSString *) attribute forParameter: (id) parameter;
@end

BOOL _NSAccessibilitySetIgnored;

// --- Tokens ---

static pthread_mutex_t tokensLock = PTHREAD_MUTEX_INITIALIZER;
static CFMutableDictionaryRef tokens; // NSNumber to _NSAccessibilityToken, which it does not retain
static AXServerToken lastToken;     // 0 is the application
static BOOL started;
static char tokenKey;

// Lives as long as the object it is attached to, which it does not keep alive
@interface _NSAccessibilityToken : NSObject {
  @public
    AXServerToken _token;
    id _object; // weak
}
@end

@implementation _NSAccessibilityToken

- (void) dealloc {
    if (_token != 0) {
        pthread_mutex_lock(&tokensLock);
        CFDictionaryRemoveValue(tokens, [NSNumber numberWithUnsignedLongLong: _token]);
        pthread_mutex_unlock(&tokensLock);
        AXServerElementDestroyed(_token);
    }
    objc_destroyWeak(&_object);
    [super dealloc];
}

@end

// 0 if the object is the application or cannot have a token because it is being deallocated
static AXServerToken tokenOf(id object) {
    if (object == NSApp)
        return 0;

    _NSAccessibilityToken *created = [_NSAccessibilityToken new];
    AXServerToken result = 0;

    pthread_mutex_lock(&tokensLock);
    _NSAccessibilityToken *token = objc_getAssociatedObject(object, &tokenKey);
    if (token == nil && objc_initWeakOrNil(&created->_object, object) != nil) {
        token = created;
        token->_token = ++lastToken;
        if (tokens == NULL)
            tokens = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, NULL);
        CFDictionarySetValue(tokens, [NSNumber numberWithUnsignedLongLong: token->_token], token);
        objc_setAssociatedObject(object, &tokenKey, token, OBJC_ASSOCIATION_RETAIN);
    }
    if (token != nil)
        result = token->_token;
    pthread_mutex_unlock(&tokensLock);
    [created release];
    return result;
}

// nil if the object is gone
static id objectOf(AXServerToken token) {
    if (token == 0)
        return NSApp;

    NSNumber *key = [NSNumber numberWithUnsignedLongLong: token];
    id object = nil;

    pthread_mutex_lock(&tokensLock);
    _NSAccessibilityToken *entry = tokens != NULL ? (id) CFDictionaryGetValue(tokens, key) : nil;
    if (entry != nil)
        object = objc_loadWeakRetained(&entry->_object);
    pthread_mutex_unlock(&tokensLock);
    return [object autorelease];
}

static BOOL isElement(id object) {
    return [object respondsToSelector: @selector(accessibilityAttributeValue:)] ||
           [object respondsToSelector: @selector(accessibilityRole)];
}

CFTypeRef NSAccessibilityCreateAXUIElementRef(id element) {
    if (!started || !isElement(element))
        return NULL;
    AXServerToken token = tokenOf(element);
    return token != 0 || element == NSApp ? AXServerCreateElement(token) : NULL;
}

void NSAccessibilityUnregisterUniqueIdForUIElement(id element) {
    if (element != nil)
        objc_setAssociatedObject(element, &tokenKey, nil, OBJC_ASSOCIATION_RETAIN);
}

// --- Values ---

// Accessibility clients count from the top of the main screen, AppKit from its bottom.
static CGFloat flipped(CGFloat y, CGFloat height) {
    NSArray *screens = [NSScreen screens];
    return ([screens count] > 0 ? NSMaxY([[screens objectAtIndex: 0] frame]) : 0) - y - height;
}

static BOOL hasType(NSValue *value, const char *type, const char *coreType) {
    return strcmp([value objCType], type) == 0 || strcmp([value objCType], coreType) == 0;
}

static id axValue(AXValueType type, const void *bytes) {
    return [(id) AXValueCreate(type, bytes) autorelease];
}

// The deepest nesting that HIServices sends. A container of the program can contain itself.
enum { kMaxDepth = 32 };

// What stands for a value in an answer, or nil for one that nothing stands for. HIServices refuses other types it does
// not know.
static id toClient(id value, int depth) {
    if (depth > kMaxDepth)
        return nil;
    if (isElement(value))
        return [(id) NSAccessibilityCreateAXUIElementRef(value) autorelease];
    if ([value isKindOfClass: [NSArray class]]) {
        NSMutableArray *result = [NSMutableArray arrayWithCapacity: [value count]];
        for (id item in value) {
            if ((item = toClient(item, depth + 1)) == nil)
                return nil;
            [result addObject: item];
        }
        return result;
    }
    if ([value isKindOfClass: [NSDictionary class]]) {
        NSMutableDictionary *result = [NSMutableDictionary dictionary];
        for (id key in value) {
            id item = toClient([value objectForKey: key], depth + 1);
            if (item == nil)
                return nil;
            [result setObject: item forKey: key];
        }
        return result;
    }
    if (![value isKindOfClass: [NSValue class]] || [value isKindOfClass: [NSNumber class]])
        return value;
    if (hasType(value, @encode(NSPoint), @encode(CGPoint))) {
        NSPoint point = [value pointValue];
        CGPoint result = CGPointMake(point.x, flipped(point.y, 0));
        return axValue(kAXValueCGPointType, &result);
    }
    if (hasType(value, @encode(NSSize), @encode(CGSize))) {
        NSSize size = [value sizeValue];
        return axValue(kAXValueCGSizeType, &size);
    }
    if (hasType(value, @encode(NSRect), @encode(CGRect))) {
        NSRect rect = [value rectValue];
        rect.origin.y = flipped(rect.origin.y, rect.size.height);
        return axValue(kAXValueCGRectType, &rect);
    }
    if (hasType(value, @encode(NSRange), @encode(CFRange))) {
        NSRange range = [value rangeValue];
        CFRange result = CFRangeMake(range.location, range.length);
        return axValue(kAXValueCFRangeType, &result);
    }
    return nil;
}

// The reverse, for a value from a request; the height is that of the object whose position a point is. nil if the value
// has an element that is not or no longer an object of this process, or a number or range that programs do not expect:
// any process can send one. macOS 26.7.3 refuses negative ranges too, but passes on NaN, infinity and ranges that end
// after the largest integer.
static id fromClient(id value, CGFloat height) {
    CFTypeID type = CFGetTypeID((CFTypeRef) value);

    if (type == AXUIElementGetTypeID()) {
        AXServerToken token;
        return AXServerGetToken((AXUIElementRef) value, &token) ? objectOf(token) : nil;
    }
    if (type == CFArrayGetTypeID()) {
        NSMutableArray *result = [NSMutableArray arrayWithCapacity: [value count]];
        for (id item in value) {
            if ((item = fromClient(item, 0)) == nil)
                return nil;
            [result addObject: item];
        }
        return result;
    }
    if (type == CFDictionaryGetTypeID()) {
        NSMutableDictionary *result = [NSMutableDictionary dictionary];
        for (id key in value) {
            id item = fromClient([value objectForKey: key], 0);
            if (item == nil)
                return nil;
            [result setObject: item forKey: key];
        }
        return result;
    }
    if (type == CFNumberGetTypeID())
        return isfinite([value doubleValue]) ? value : nil;
    if (type == CFDateGetTypeID())
        return isfinite(CFDateGetAbsoluteTime((CFDateRef) value)) ? value : nil;
    if (type != AXValueGetTypeID())
        return value;

    AXValueRef structure = (AXValueRef) value;
    NSPoint point;
    NSSize size;
    NSRect rect;
    CFRange range;
    if (AXValueGetValue(structure, kAXValueCGPointType, &point)) {
        point.y = flipped(point.y, height);
        return isfinite(point.x) && isfinite(point.y) ? [NSValue valueWithPoint: point] : nil;
    }
    if (AXValueGetValue(structure, kAXValueCGSizeType, &size))
        return isfinite(size.width) && isfinite(size.height) ? [NSValue valueWithSize: size] : nil;
    if (AXValueGetValue(structure, kAXValueCGRectType, &rect)) {
        rect.origin.y = flipped(rect.origin.y, rect.size.height);
        // Not finite either if one of the two numbers is not
        return isfinite(NSMaxX(rect)) && isfinite(NSMaxY(rect)) ? [NSValue valueWithRect: rect] : nil;
    }
    if (AXValueGetValue(structure, kAXValueCFRangeType, &range) && range.location >= 0 && range.length >= 0 &&
        range.length <= LONG_MAX - range.location)
        return [NSValue valueWithRange: NSMakeRange(range.location, range.length)];
    return nil;
}

// --- Attributes ---

static BOOL isOneOf(NSString *name, NSString *const *const *names) {
    for (; *names != NULL; names++) {
        if ([name isEqualToString: **names])
            return YES;
    }
    return NO;
}

static BOOL isSecureControl(id object) {
    return [object isKindOfClass: [NSControl class]] && [[object cell] isKindOfClass: [NSSecureTextFieldCell class]];
}

// A secure text field, its cell or the view its text is edited in. The text never leaves the process: the value is
// empty, and there are no attributes that tell about the text.
static BOOL isSecure(id element) {
    return [element isKindOfClass: [NSSecureTextFieldCell class]] || isSecureControl(element) ||
           [element isKindOfClass: [NSSecureTextView class]] ||
           ([element isKindOfClass: [NSText class]] && [element isFieldEditor] && isSecureControl([element delegate]));
}

static NSString *const *const textAttributes[] = {
    &NSAccessibilityNumberOfCharactersAttribute, &NSAccessibilitySelectedTextAttribute,
    &NSAccessibilitySelectedTextRangeAttribute, &NSAccessibilitySelectedTextRangesAttribute,
    &NSAccessibilityVisibleCharacterRangeAttribute, &NSAccessibilityInsertionPointLineNumberAttribute, NULL};

static NSString *const NSAccessibilityFrameAttributeName = @"AXFrame"; // has no public constant
static NSString *const *const frameAttributes[] = {&NSAccessibilityPositionAttribute, &NSAccessibilitySizeAttribute,
                                                   &NSAccessibilityFrameAttributeName, NULL};

// The old attributes of an element, or else the frame of the protocol
BOOL _NSAccessibilityGetFrame(id element, NSRect *frame) {
    if ([element respondsToSelector: @selector(accessibilityAttributeValue:)]) {
        id position = [element accessibilityAttributeValue: NSAccessibilityPositionAttribute];
        id size = [element accessibilityAttributeValue: NSAccessibilitySizeAttribute];
        if (position != nil && size != nil) {
            frame->origin = [position pointValue];
            frame->size = [size sizeValue];
            return YES;
        }
    }
    // The application has no frame of its own
    if (element == NSApp || ![element respondsToSelector: @selector(accessibilityFrame)])
        return NO;
    *frame = [element accessibilityFrame];
    return YES;
}

static NSArray *attributeNames(id element) {
    NSMutableArray *names = [NSMutableArray arrayWithArray: NSAccessibilityEntryPointAttributeNames(element)];
    NSRect frame;

    if (_NSAccessibilityGetFrame(element, &frame)) {
        for (NSString *const *const *name = frameAttributes; *name != NULL; name++) {
            if (![names containsObject: **name])
                [names addObject: **name];
        }
    }
    if (isSecure(element)) {
        for (NSString *const *const *name = textAttributes; *name != NULL; name++)
            [names removeObject: **name];
    }
    return names;
}

// The value as the program has it
static AXError getValue(id element, NSString *attribute, id *value) {
    NSRect frame;

    *value = nil;
    if (isSecure(element)) {
        if (isOneOf(attribute, textAttributes))
            return kAXErrorAttributeUnsupported;
        if ([attribute isEqualToString: NSAccessibilityValueAttribute]) {
            *value = @"";
            return kAXErrorSuccess;
        }
    }
    if (isOneOf(attribute, frameAttributes) && _NSAccessibilityGetFrame(element, &frame)) {
        if ([attribute isEqualToString: NSAccessibilitySizeAttribute])
            *value = [NSValue valueWithSize: frame.size];
        else if ([attribute isEqualToString: NSAccessibilityPositionAttribute]) // the top left corner
            *value = [NSValue valueWithPoint: NSMakePoint(NSMinX(frame), NSMaxY(frame))];
        else
            *value = [NSValue valueWithRect: frame];
        return kAXErrorSuccess;
    }
    *value = NSAccessibilityEntryPointValueForAttribute(element, attribute);
    if (*value == nil && _NSAccessibilityHasModernGetter(element, attribute))
        *value = _NSAccessibilityLegacyAttributeValue(element, attribute);
    if (*value == nil)
        return [attributeNames(element) containsObject: attribute] ? kAXErrorNoValue : kAXErrorAttributeUnsupported;
    if ([attribute isEqualToString: NSAccessibilityChildrenAttribute])
        *value = NSAccessibilityUnignoredChildren(*value);
    else if ([attribute isEqualToString: NSAccessibilityParentAttribute])
        *value = NSAccessibilityUnignoredAncestor(*value);
    return *value != nil ? kAXErrorSuccess : kAXErrorNoValue;
}

static AXError getArray(id element, NSString *attribute, NSArray **array) {
    AXError error = getValue(element, attribute, array);
    if (error == kAXErrorSuccess && ![*array isKindOfClass: [NSArray class]])
        error = kAXErrorIllegalArgument;
    return error;
}

BOOL _NSAccessibilityIsImplementedByAppKit(id element, SEL selector) {
    Dl_info method, appKit;
    return dladdr((void *) [element methodForSelector: selector], &method) != 0 && dladdr(&tokenKey, &appKit) != 0 &&
           method.dli_fbase == appKit.dli_fbase;
}

// AppKit's classes have all setters of the protocol, for their owner's use.
// QUIRK: a client may use the ones that a program overrides. Evidence: black-box observation on macOS 26.7.3 (tier 2).
// Test: tests/appkit-accessibility-server.m
static BOOL isSettable(id element, NSString *attribute) {
    if ([element respondsToSelector: @selector(accessibilityIsAttributeSettable:)] &&
        [element accessibilityIsAttributeSettable: attribute])
        return YES;
    SEL setter = _NSAccessibilityModernSetterForAttribute(attribute);
    return setter != NULL && [element respondsToSelector: setter] &&
           !_NSAccessibilityIsImplementedByAppKit(element, setter) &&
           NSAccessibilityEntryPointIsAttributeSettable(element, attribute);
}

// The answer when nothing was set. macOS 26.7.3 reports success for an attribute that the element has but does not let
// be set; this does not say that something was done that was not.
static AXError notSet(id element, NSString *attribute) {
    return [attributeNames(element) containsObject: attribute] ? kAXErrorIllegalArgument : kAXErrorAttributeUnsupported;
}

static AXError setValue(id element, NSString *attribute, id value) {
    SEL setter = @selector(accessibilitySetValue:forAttribute:);
    BOOL hasSetter = [element respondsToSelector: setter];
    NSRect frame = NSZeroRect;

    // A program's own method decides itself, whatever attribute it is.
    if ((!hasSetter || _NSAccessibilityIsImplementedByAppKit(element, setter)) && !isSettable(element, attribute))
        return notSet(element, attribute);
    if ([attribute isEqualToString: NSAccessibilityPositionAttribute])
        _NSAccessibilityGetFrame(element, &frame);
    if ((value = fromClient(value, NSHeight(frame))) == nil)
        return kAXErrorIllegalArgument;
    _NSAccessibilitySetIgnored = NO;
    if (hasSetter)
        [element accessibilitySetValue: value forAttribute: attribute];
    else
        _NSAccessibilityLegacySetAttributeValue(element, attribute, value);
    return _NSAccessibilitySetIgnored ? notSet(element, attribute) : kAXErrorSuccess;
}

// --- The functions for HIServices ---

static AXError errorOf(id exception) {
    if (![exception isKindOfClass: [NSException class]])
        return kAXErrorFailure;
    id code = [[exception userInfo] objectForKey: NSAccessibilityErrorCodeExceptionInfo];
    if ([code isKindOfClass: [NSNumber class]] && [code intValue] != kAXErrorSuccess)
        return [code intValue];
    return kAXErrorFailure;
}

// macOS answers a request of the process to itself on the thread that makes it. AppKit's objects belong to the main
// thread and that one can be waiting for this one, so such a request fails here on other threads.
#define ANSWER_BEGIN(token)                                                                                            \
    if (!pthread_main_np())                                                                                            \
        return kAXErrorCannotComplete;                                                                                 \
    NSAutoreleasePool *pool = [NSAutoreleasePool new];                                                                 \
    volatile AXError error = kAXErrorInvalidUIElement;                                                                 \
    @try {                                                                                                             \
        id element = objectOf(token);                                                                                  \
        if (element != nil) {

#define ANSWER_END                                                                                                     \
        }                                                                                                              \
    } @catch (id exception) {                                                                                          \
        error = errorOf(exception);                                                                                    \
    }                                                                                                                  \
    [pool release];                                                                                                    \
    return error;

static AXError answerWith(id value, CFTypeRef *result) {
    if (value == nil)
        return kAXErrorNoValue;
    *result = [toClient(value, 0) retain];
    return *result != NULL ? kAXErrorSuccess : kAXErrorFailure;
}

static AXError copyAttributeNames(AXServerToken token, CFArrayRef *names) {
    ANSWER_BEGIN(token)
        *names = (CFArrayRef) [attributeNames(element) retain];
        error = kAXErrorSuccess;
    ANSWER_END
}

static AXError copyAttributeValue(AXServerToken token, CFStringRef attribute, CFTypeRef *result) {
    ANSWER_BEGIN(token)
        id value;
        error = getValue(element, (NSString *) attribute, &value);
        if (error == kAXErrorSuccess)
            error = answerWith(value, result);
    ANSWER_END
}

static AXError getAttributeValueCount(AXServerToken token, CFStringRef attribute, CFIndex *count) {
    ANSWER_BEGIN(token)
        NSArray *array;
        error = getArray(element, (NSString *) attribute, &array);
        if (error == kAXErrorSuccess)
            *count = [array count];
    ANSWER_END
}

static AXError copyAttributeValues(AXServerToken token, CFStringRef attribute, CFIndex index, CFIndex maxValues,
                                   CFArrayRef *values)
{
    ANSWER_BEGIN(token)
        NSArray *array;
        error = getArray(element, (NSString *) attribute, &array);
        if (error == kAXErrorSuccess) {
            CFIndex count = [array count];
            if (index < 0 || maxValues < 0 || (index >= count && index > 0))
                error = kAXErrorIllegalArgument;
            else
                error = answerWith([array subarrayWithRange: NSMakeRange(index, MIN(maxValues, count - index))],
                                   (CFTypeRef *) values);
        }
    ANSWER_END
}

static AXError isAttributeSettable(AXServerToken token, CFStringRef attribute, Boolean *settable) {
    ANSWER_BEGIN(token)
        *settable = isSettable(element, (NSString *) attribute);
        error = *settable || [attributeNames(element) containsObject: (NSString *) attribute]
                        ? kAXErrorSuccess : kAXErrorAttributeUnsupported;
    ANSWER_END
}

static AXError setAttributeValue(AXServerToken token, CFStringRef attribute, CFTypeRef value) {
    ANSWER_BEGIN(token)
        error = setValue(element, (NSString *) attribute, (id) value);
    ANSWER_END
}

static NSArray *parameterizedAttributeNames(id element) {
    if (isSecure(element) || ![element respondsToSelector: @selector(accessibilityParameterizedAttributeNames)])
        return [NSArray array];
    NSArray *names = [element accessibilityParameterizedAttributeNames];
    return names != nil ? names : [NSArray array];
}

static AXError copyParameterizedAttributeNames(AXServerToken token, CFArrayRef *names) {
    ANSWER_BEGIN(token)
        *names = (CFArrayRef) [parameterizedAttributeNames(element) copy];
        error = kAXErrorSuccess;
    ANSWER_END
}

static AXError copyParameterizedAttributeValue(AXServerToken token, CFStringRef attribute, CFTypeRef parameter,
                                               CFTypeRef *result)
{
    ANSWER_BEGIN(token)
        if (![parameterizedAttributeNames(element) containsObject: (NSString *) attribute] ||
            ![element respondsToSelector: @selector(accessibilityAttributeValue:forParameter:)]) {
            error = kAXErrorParameterizedAttributeUnsupported;
        } else {
            id value = fromClient((id) parameter, 0);
            error = value == nil ? kAXErrorIllegalArgument
                                 : answerWith([element accessibilityAttributeValue: (NSString *) attribute
                                                                      forParameter: value], result);
        }
    ANSWER_END
}

static AXError copyActionNames(AXServerToken token, CFArrayRef *names) {
    ANSWER_BEGIN(token)
        NSArray *actions = NSAccessibilityEntryPointActionNames(element);
        *names = (CFArrayRef) (actions != nil ? [actions copy] : [NSArray new]);
        error = kAXErrorSuccess;
    ANSWER_END
}

static AXError copyActionDescription(AXServerToken token, CFStringRef action, CFStringRef *description) {
    ANSWER_BEGIN(token)
        if (![NSAccessibilityEntryPointActionNames(element) containsObject: (NSString *) action])
            error = kAXErrorActionUnsupported;
        else if ([element respondsToSelector: @selector(accessibilityActionDescription:)])
            error = answerWith([element accessibilityActionDescription: (NSString *) action],
                               (CFTypeRef *) description);
        else
            error = answerWith(NSAccessibilityActionDescription((NSString *) action), (CFTypeRef *) description);
    ANSWER_END
}

// An action can take long, such as one that opens a menu and returns when it is closed. The client's call then ends
// with kAXErrorCannotComplete after its timeout, and other requests are answered in the loop of the action.
// macOS 26.7.3 reports success also for an action whose method answers NO; here it is a failure.
static AXError performAction(AXServerToken token, CFStringRef action) {
    ANSWER_BEGIN(token)
        if (![NSAccessibilityEntryPointActionNames(element) containsObject: (NSString *) action])
            error = kAXErrorActionUnsupported;
        else
            error = _NSAccessibilityPerformAction(element, (NSString *) action) ? kAXErrorSuccess : kAXErrorFailure;
    ANSWER_END
}

static AXError copyElementAtPosition(AXServerToken token, float x, float y, AXUIElementRef *result) {
    ANSWER_BEGIN(token)
        if (![element respondsToSelector: @selector(accessibilityHitTest:)]) {
            error = kAXErrorNotImplemented;
        } else {
            id hit = [element accessibilityHitTest: NSMakePoint(x, flipped(y, 0))];
            error = answerWith(NSAccessibilityUnignoredAncestor(hit), (CFTypeRef *) result);
        }
    ANSWER_END
}

static const AXServerCallbacks callbacks = {
    copyAttributeNames, copyAttributeValue, getAttributeValueCount, copyAttributeValues, isAttributeSettable,
    setAttributeValue, copyParameterizedAttributeNames, copyParameterizedAttributeValue, copyActionNames,
    copyActionDescription, performAction, copyElementAtPosition};

// --- Notifications ---

void NSAccessibilityPostNotificationWithUserInfo(id element, NSAccessibilityNotificationName notification,
                                                 NSDictionary<NSAccessibilityNotificationUserInfoKey, id> *userInfo)
{
    if (notification == nil || !AXServerIsObserved((CFStringRef) notification) || !isElement(element))
        return;
    AXServerToken token = tokenOf(element);
    if (token != 0 || element == NSApp) {
        AXUIElementRef posted = AXServerCreateElement(token);
        AXServerPostNotificationWithUserInfo(posted, (CFStringRef) notification, (CFDictionaryRef) toClient(userInfo, 0));
        if (posted != NULL)
            CFRelease(posted);
    }
}

BOOL _NSAccessibilityValueIsObserved(void) {
    return AXServerIsObserved((CFStringRef) NSAccessibilityValueChangedNotification);
}

void _NSAccessibilityCellValueChanged(NSCell *cell) {
    NSView *view = [cell controlView];
    if ([view isKindOfClass: [NSControl class]] && [(NSControl *) view cell] == cell)
        NSAccessibilityPostNotification(cell, NSAccessibilityValueChangedNotification);
}

// The element for a responder, which can be a view that clients do not see: of a control it is the cell, also while a
// text field is edited by the editor of its window
static id elementOfResponder(NSResponder *responder) {
    if ([responder isKindOfClass: [NSText class]] && [(NSText *) responder isFieldEditor] &&
        [[(NSText *) responder delegate] isKindOfClass: [NSControl class]])
        responder = (NSResponder *) [(NSText *) responder delegate];
    id element = NSAccessibilityUnignoredDescendant(responder);
    return element != nil ? element : NSAccessibilityUnignoredAncestor(responder);
}

void _NSAccessibilityFirstResponderChanged(NSWindow *window) {
    if (AXServerIsObserved((CFStringRef) NSAccessibilityFocusedUIElementChangedNotification))
        NSAccessibilityPostNotification(elementOfResponder([window firstResponder]),
                                        NSAccessibilityFocusedUIElementChangedNotification);
}

// Private: tells the accessibility server that the focused element changed
void NSAccessibilityHandleFocusChanged(void) {
    _NSAccessibilityFirstResponderChanged([NSApp keyWindow]);
}

// Posts what follows from the notifications AppKit has anyway.
@interface _NSAccessibilityNotifier : NSObject
@end

@implementation _NSAccessibilityNotifier

// Not for windows that the application does not list, such as those of menus and tool tips. Any thread can order a
// window, so this does not look into the list, which has no lock.
// QUIRK: a window that is shown, moved or resized has two notifications, a general one and one for windows.
// Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2).
// Test: tests/appkit-accessibility-notifications.m
static void postForWindow(NSNotification *note, NSString *first, NSString *second) {
    if ((AXServerIsObserved((CFStringRef) first) || AXServerIsObserved((CFStringRef) second)) &&
        !([(NSWindow *) [note object] styleMask] & NSAppKitPrivateWindow)) {
        NSAccessibilityPostNotification([note object], first);
        NSAccessibilityPostNotification([note object], second);
    }
}

- (void) windowOrderedIn: (NSNotification *) note {
    postForWindow(note, NSAccessibilityCreatedNotification, NSAccessibilityWindowCreatedNotification);
}

// QUIRK: ordering a window out tells clients that it is destroyed, and ordering it in again that one is created.
// Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2).
// Test: tests/appkit-accessibility-notifications.m, "out" and "in"
- (void) windowOrderedOut: (NSNotification *) note {
    NSAccessibilityUnregisterUniqueIdForUIElement([note object]);
}

- (void) windowMoved: (NSNotification *) note {
    postForWindow(note, NSAccessibilityMovedNotification, NSAccessibilityWindowMovedNotification);
}

- (void) windowResized: (NSNotification *) note {
    postForWindow(note, NSAccessibilityResizedNotification, NSAccessibilityWindowResizedNotification);
}

- (void) windowMiniaturized: (NSNotification *) note {
    NSAccessibilityPostNotification([note object], NSAccessibilityWindowMiniaturizedNotification);
}

- (void) windowDeminiaturized: (NSNotification *) note {
    NSAccessibilityPostNotification([note object], NSAccessibilityWindowDeminiaturizedNotification);
}

- (void) windowBecameKey: (NSNotification *) note {
    NSAccessibilityPostNotification([note object], NSAccessibilityFocusedWindowChangedNotification);
    _NSAccessibilityFirstResponderChanged([note object]);
}

- (void) windowBecameMain: (NSNotification *) note {
    NSAccessibilityPostNotification([note object], NSAccessibilityMainWindowChangedNotification);
}

- (void) activated: (NSNotification *) note {
    NSAccessibilityPostNotification(NSApp, NSAccessibilityApplicationActivatedNotification);
}

- (void) deactivated: (NSNotification *) note {
    NSAccessibilityPostNotification(NSApp, NSAccessibilityApplicationDeactivatedNotification);
}

- (void) hidden: (NSNotification *) note {
    NSAccessibilityPostNotification(NSApp, NSAccessibilityApplicationHiddenNotification);
}

- (void) shown: (NSNotification *) note {
    NSAccessibilityPostNotification(NSApp, NSAccessibilityApplicationShownNotification);
}

// The editor of a window gets its text before it is put into a control, and loses it after it was taken out: a text
// that is in no window is not told of.
- (void) textChanged: (NSNotification *) note {
    if (_NSAccessibilityValueIsObserved() && [[note object] window] != nil)
        NSAccessibilityPostNotification(elementOfResponder([note object]), NSAccessibilityValueChangedNotification);
}

- (void) selectionChanged: (NSNotification *) note {
    if (AXServerIsObserved((CFStringRef) NSAccessibilitySelectedTextChangedNotification) &&
        [[note object] window] != nil && !isSecure([note object]))
        NSAccessibilityPostNotification(elementOfResponder([note object]), NSAccessibilitySelectedTextChangedNotification);
}

@end

static void startNotifier(void) {
    const struct {
        NSString *const *name;
        SEL selector;
    } sources[] = {
        {&NSWindowWillOrderOnScreenNotification, @selector(windowOrderedIn:)},
        {&NSWindowWillOrderOffScreenNotification, @selector(windowOrderedOut:)},
        {&NSWindowDidMoveNotification, @selector(windowMoved:)},
        {&NSWindowDidResizeNotification, @selector(windowResized:)},
        {&NSWindowDidMiniaturizeNotification, @selector(windowMiniaturized:)},
        {&NSWindowDidDeminiaturizeNotification, @selector(windowDeminiaturized:)},
        {&NSWindowDidBecomeKeyNotification, @selector(windowBecameKey:)},
        {&NSWindowDidBecomeMainNotification, @selector(windowBecameMain:)},
        {&NSApplicationDidBecomeActiveNotification, @selector(activated:)},
        {&NSApplicationDidResignActiveNotification, @selector(deactivated:)},
        {&NSApplicationDidHideNotification, @selector(hidden:)},
        {&NSApplicationDidUnhideNotification, @selector(shown:)},
        {&NSTextDidChangeNotification, @selector(textChanged:)},
        {&NSTextViewDidChangeSelectionNotification, @selector(selectionChanged:)},
    };
    _NSAccessibilityNotifier *notifier = [_NSAccessibilityNotifier new]; // lives as long as the application

    for (size_t i = 0; i < sizeof sources / sizeof *sources; i++)
        [[NSNotificationCenter defaultCenter] addObserver: notifier selector: sources[i].selector
                                                     name: *sources[i].name object: nil];
}

void _NSAccessibilityStartServer(void) {
    // If it fails, clients get an error; the application works without.
    started = AXServerStart(&callbacks) == kAXErrorSuccess;
    if (started)
        startNotifier();
}
