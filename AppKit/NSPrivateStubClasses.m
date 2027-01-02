/*
 This file is part of Darling.

 Copyright (C) 2026 Darling Developers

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

#import <AppKit/NSItemBadge.h>
#import <AppKit/NSTextFieldCell.h>
#import <AppKit/NSTextFormattingViewController.h>
#import <AppKit/NSView.h>
#import <AppKit/NSViewController.h>
#import "NSStubForwarding-Private.h"
#import <AppKit/NSPrivateConstants.h>

// Classes that are not in Apple's public headers and that stock applications
// import by name. The names come from demand analysis only (rung 5) and every
// superclass is a GUESS (rung 6), NSObject unless the name says otherwise.
// They exist so that the symbols bind; none implements anything, and the
// first unimplemented message to each is logged.

@interface NSGlassView : NSView
@end
@implementation NSGlassView
NS_STUB_FORWARDING
@end

// Exported ivars on NSPreferences (Contacts) and NSPreferencesModule (Photos)
// come from demand analysis (rung 5); ivar types are GUESS (id).
@interface NSPreferences : NSObject {
@public
    id _currentModule;
    id _preferencesPanel;
}
@end
@implementation NSPreferences
NS_STUB_FORWARDING
@end

@interface NSPreferencesModule : NSObject {
@public
    id _preferencesView;
}
@end
@implementation NSPreferencesModule
NS_STUB_FORWARDING
@end

@interface NSGlassContainerView : NSView
@end
@implementation NSGlassContainerView
NS_STUB_FORWARDING
@end

@interface _NS1DVelocityFilter : NSObject
@end
@implementation _NS1DVelocityFilter
NS_STUB_FORWARDING
@end

#if __OBJC2__
@interface NSSharingServiceItemProvider : NSItemProvider
@end
@implementation NSSharingServiceItemProvider
NS_STUB_FORWARDING
@end
#endif

// STUB: Preview imports this class by name. The superclass is a GUESS from the name; it draws nothing.
@interface NSScreenBackgroundView : NSView
@end
@implementation NSScreenBackgroundView
NS_STUB_FORWARDING
@end

// Mail sends -setVisible: to its subclass, and code that reads the inspector bar of a window (WebKit does) may ask whether
// it is visible. A forwarded message answers no defined value, so both are real. A new bar answers NO, which is a guess.
@interface NSInspectorBar : NSObject {
    BOOL _visible;
}
@end
@implementation NSInspectorBar
- (BOOL) isVisible {
    return _visible;
}
- (void) setVisible: (BOOL) flag {
    _visible = flag;
}
NS_STUB_FORWARDING
@end

@interface __NSInspectorBarItemController : NSObject
@end
@implementation __NSInspectorBarItemController
NS_STUB_FORWARDING
@end

// Private, Mail links it. Nothing keeps a history of input contexts here. The initializer is a method of its own because
// the forwarder would answer it with nil. Every other message (updateRecipientNames: in the same start) is forwarded.
@interface NSInputContextHistory : NSObject
@end

@implementation NSInputContextHistory

// Sent by a cache-free start of stock Mail (Darling's own "missing message" log, 2027-01-01). GUESS: both types.
- (instancetype) initWithRecipientIdentifiers: (NSArray *) recipients senderIdentifiers: (NSArray *) senders {
    static BOOL logged;
    if (!logged) {
        logged = YES;
        NSLog(@"-[NSInputContextHistory initWithRecipientIdentifiers:senderIdentifiers:] is a stub");
    }
    return [super init];
}

NS_STUB_FORWARDING
@end

@interface NSImageTextFieldCell : NSTextFieldCell
@end
@implementation NSImageTextFieldCell
NS_STUB_FORWARDING
@end

@implementation _NSTextFormattingViewController
NS_STUB_FORWARDING
@end

@interface _NSTextFormattingViewControllerComponentGroup : NSObject
@end
@implementation _NSTextFormattingViewControllerComponentGroup
NS_STUB_FORWARDING
@end

@interface _NSTextFormattingViewControllerConfiguration : NSObject
@end
@implementation _NSTextFormattingViewControllerConfiguration
NS_STUB_FORWARDING
@end

@interface NSEmojiImageAsset : NSObject
@end
@implementation NSEmojiImageAsset
NS_STUB_FORWARDING
@end

@interface NSEmojiImageStrike : NSObject
@end
@implementation NSEmojiImageStrike
NS_STUB_FORWARDING
@end

@interface _NSCloudSharingParticipantDetails : NSObject
@end
@implementation _NSCloudSharingParticipantDetails
NS_STUB_FORWARDING
@end

// Observed on macOS 26 (in6-probe9-20261226, p-appkit-pref):
// NSPopoverAnimationController -> NSObject (instanceSize=80, ivars omitted, NSSecureCoding=0, NSCopying=0).
@interface NSPopoverAnimationController : NSObject
@end
@implementation NSPopoverAnimationController
NS_STUB_FORWARDING
@end

// Observed on macOS 26 (in6-probe9-20261226, p-appkit-pref):
// NSToolbarItemBadge -> NSItemBadge -> NSObject (instanceSize=56, ivars omitted, NSSecureCoding=0, NSCopying=0;
// Darling's existing NSItemBadge conforms to NSCopying).
@interface NSToolbarItemBadge : NSItemBadge
@end
@implementation NSToolbarItemBadge
NS_STUB_FORWARDING
@end

// Measured on macOS 26.7.3.
NSString *const _NSTextFormattingViewControllerFontAttributesComponentKey = @"_NSTextFormattingViewControllerFontAttributesComponent";
NSString *const _NSTextFormattingViewControllerFontSizeComponentKey = @"_NSTextFormattingViewControllerFontSizeComponent";
NSString *const _NSTextFormattingViewControllerTextAlignmentComponentKey = @"_NSTextFormattingViewControllerTextAlignmentComponent";
NSString *const _NSTextFormattingViewControllerTextBackgroundColorComponentKey = @"_NSTextFormattingViewControllerTextBackgroundComponent";
