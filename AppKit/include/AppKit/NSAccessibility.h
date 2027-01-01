#import <AppKit/AppKitExport.h>
#import <Foundation/NSString.h>
#import <Foundation/NSGeometry.h>
@class NSView;

#import <AppKit/NSAccessibilityConstants.h>
#import <AppKit/NSAccessibilityProtocols.h>

// Private: the names of an element's actions and attributes, and whether it is an element for accessibility.
APPKIT_EXPORT NSArray *NSAccessibilityEntryPointActionNames(id element);
APPKIT_EXPORT NSArray *NSAccessibilityEntryPointAttributeNames(id element);
APPKIT_EXPORT BOOL NSAccessibilityEntryPointIsAccessibilityElement(id element);

// Private: AppKit SPI entry points absent from public macOS SDK headers; signatures inferred from the
// corresponding NSObject (NSAccessibility) methods.
APPKIT_EXPORT BOOL NSAccessibilityEntryPointIsAttributeSettable(id element,
                                                               NSAccessibilityAttributeName attribute);
APPKIT_EXPORT BOOL NSAccessibilityEntryPointIsAttributeSupported(id element,
                                                               NSAccessibilityAttributeName attribute);
APPKIT_EXPORT void NSAccessibilityEntryPointPerformAction(id element,
                                                          NSAccessibilityActionName action);

// Namespace for the NSAccessibility.* names Swift nests (AppKit.apinotes); not instantiated. The protocol of
// the same name lives in the separate protocol namespace.
typedef struct NSAccessibility {
    void *_reserved;
} NSAccessibility;

APPKIT_EXPORT void NSAccessibilityPostNotification(id element,
                                                   NSAccessibilityNotificationName notification);

APPKIT_EXPORT NSRect NSAccessibilityFrameInView(NSView *parentView, NSRect frame);
APPKIT_EXPORT NSPoint NSAccessibilityPointInView(NSView *parentView, NSPoint point);

APPKIT_EXPORT NSString *NSAccessibilityRoleDescription(NSAccessibilityRole role,
                                                       NSAccessibilitySubrole subrole);
APPKIT_EXPORT NSString *NSAccessibilityRoleDescriptionForUIElement(id element);
APPKIT_EXPORT void NSAccessibilityRaiseBadArgumentException(id element,
                                                            NSAccessibilityAttributeName attribute,
                                                            id value);

APPKIT_EXPORT NSString *NSAccessibilityActionDescription(NSAccessibilityActionName action);

APPKIT_EXPORT BOOL NSAccessibilitySetMayContainProtectedContent(BOOL flag);
APPKIT_EXPORT id NSAccessibilityUnignoredAncestor(id element);
APPKIT_EXPORT id NSAccessibilityUnignoredDescendant(id element);
APPKIT_EXPORT NSArray *NSAccessibilityUnignoredChildren(NSArray *originalChildren);
APPKIT_EXPORT NSArray *NSAccessibilityUnignoredChildrenForOnlyChild(id originalChild);

// The legacy attribute-based accessibility methods. NSView, NSWindow, NSCell, NSMenuItem
// and NSApplication implement them on top of the NSAccessibility protocol's methods.
@interface NSObject (NSAccessibility)
- (NSArray *) accessibilityAttributeNames;
- accessibilityAttributeValue: (NSString *) attribute;
- (BOOL) accessibilityIsAttributeSettable: (NSString *) attribute;
- (void) accessibilitySetValue: (id) value forAttribute: (NSString *) attribute;
- (NSArray *) accessibilityParameterizedAttributeNames;
- (NSArray *) accessibilityActionNames;
- (NSString *) accessibilityActionDescription: (NSString *) action;
- (void) accessibilityPerformAction: (NSString *) action;
- (BOOL) accessibilityIsIgnored;
// The element of the application that has the keyboard focus for accessibility, NSApplication's answer to it.
- accessibilityFocusedUIElement;
// The deepest element at a point of the screen. The one that is asked contains the point.
- accessibilityHitTest: (NSPoint) point;
@end

// There is no accessibility server: overrides aren't kept.
@interface NSObject (NSAccessibilityAdditions)
- (BOOL) accessibilitySetOverrideValue: (id) value forAttribute: (NSString *) attribute;
@end
