/*
 This file is part of Darling.

 Copyright (C) 2019 Lubos Dolezel

 Darling is free softwareyou can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http//www.gnu.org/licenses/>.
*/

#import <Foundation/NSObject.h>
#import <Foundation/NSGeometry.h>
#import <Foundation/NSRange.h>

// Role and subrole values are the NSAccessibilityRole and NSAccessibilitySubrole strings of
// NSAccessibilityConstants.h, which cannot be imported here: through NSAttributedString.h
// it leads back to NSView.h, which imports this header.
@class NSArray, NSString, NSNumber, NSAttributedString, NSAccessibilityCustomAction;

// The minimum an object exposed to assistive applications provides.
@protocol NSAccessibilityElement <NSObject>

@required
- (NSRect) accessibilityFrame;
- (id) accessibilityParent;

@optional
- (BOOL) isAccessibilityFocused;
- (NSString *) accessibilityIdentifier;

@end

// The property-based accessibility API (macOS 10.10). NSView, NSWindow, NSCell, NSMenu, NSMenuItem
// and NSApplication implement these; there is no assistive-technology backend behind them.
@protocol NSAccessibility <NSObject>

@required
@property(getter = isAccessibilityElement) BOOL accessibilityElement;
@property NSRect accessibilityFrame;
@property(getter = isAccessibilityFocused) BOOL accessibilityFocused;
@property(assign) id accessibilityParent;
@property(copy) NSString *accessibilityIdentifier;

@optional
// The actions. YES when the action was performed.
- (BOOL) accessibilityPerformCancel;
- (BOOL) accessibilityPerformConfirm;
- (BOOL) accessibilityPerformDecrement;
- (BOOL) accessibilityPerformDelete;
- (BOOL) accessibilityPerformIncrement;
- (BOOL) accessibilityPerformPick;
- (BOOL) accessibilityPerformPress;
- (BOOL) accessibilityPerformRaise;
- (BOOL) accessibilityPerformShowAlternateUI;
- (BOOL) accessibilityPerformShowDefaultUI;
- (BOOL) accessibilityPerformShowMenu;
// Whether an accessibility client may call the method.
- (BOOL) isAccessibilitySelectorAllowed: (SEL) selector;
@property(copy) NSString *accessibilityRole;
@property(copy) NSString *accessibilityRoleDescription;
@property(copy) NSString *accessibilitySubrole;
@property(copy) NSString *accessibilityLabel;
@property(copy) NSString *accessibilityTitle;
@property(strong) id accessibilityValue;
@property(copy) NSString *accessibilityValueDescription;
@property(copy) NSString *accessibilityHelp;
@property(copy) NSString *accessibilityPlaceholderValue;
// The URL of the file the element represents, as a string (macOS 10.10); stored only.
@property(copy) NSString *accessibilityDocument;
@property(strong) id accessibilityMinValue;
@property(strong) id accessibilityMaxValue;
@property(getter = isAccessibilityEnabled) BOOL accessibilityEnabled;
@property(getter = isAccessibilitySelected) BOOL accessibilitySelected;
@property(getter = isAccessibilityRequired) BOOL accessibilityRequired;
@property(getter = isAccessibilityExpanded) BOOL accessibilityExpanded;
@property(copy) NSArray *accessibilityChildren;
@property(copy) NSArray *accessibilitySelectedChildren;
@property(copy) NSArray *accessibilityVisibleChildren;
@property(copy) NSArray *accessibilityRows;
@property(copy) NSArray *accessibilityColumns;
@property(getter = isAccessibilityHidden) BOOL accessibilityHidden;
@property NSInteger accessibilityOrientation; // an NSAccessibilityOrientation
@property(copy) NSArray *accessibilityContents;
@property(copy) NSArray *accessibilityLinkedUIElements;
// The elements that share keyboard focus with this one, such as the parts of a compound control;
// stored only.
@property(copy) NSArray *accessibilitySharedFocusElements;
@property(copy) NSArray *accessibilityServesAsTitleForUIElements;
@property(assign) id accessibilityTitleUIElement;
@property(assign) id accessibilityWindow;
@property(assign) id accessibilityTopLevelUIElement;
@property(copy) NSArray<NSAccessibilityCustomAction *> *accessibilityCustomActions;
// Of a window
@property(getter = isAccessibilityMain) BOOL accessibilityMain;
@property(getter = isAccessibilityMinimized) BOOL accessibilityMinimized;
@property(getter = isAccessibilityModal) BOOL accessibilityModal;
@property(strong) id accessibilityCloseButton;
@property(strong) id accessibilityMinimizeButton;
@property(strong) id accessibilityZoomButton;
@property(strong) id accessibilityDefaultButton;
@property(strong) id accessibilityCancelButton;
// Of the application
@property(getter = isAccessibilityFrontmost) BOOL accessibilityFrontmost;
@property(copy) NSArray *accessibilityWindows;
@property(strong) id accessibilityMainWindow;
@property(strong) id accessibilityFocusedWindow;
@property(strong) id accessibilityApplicationFocusedUIElement;
@property(strong) id accessibilityMenuBar;
@property(strong) id accessibilityExtrasMenuBar;

@end

// An element that groups others (the group role); it asks for nothing more.
@protocol NSAccessibilityGroup <NSAccessibilityElement>
@end

// The role protocols. An object adopts the one for its role and answers the methods it requires.
@protocol NSAccessibilityButton <NSAccessibilityElement>
@required
- (NSString *) accessibilityLabel;
- (BOOL) accessibilityPerformPress;
@end

@protocol NSAccessibilitySwitch <NSAccessibilityButton>
@required
- (NSString *) accessibilityValue;
@optional
- (BOOL) accessibilityPerformIncrement;
- (BOOL) accessibilityPerformDecrement;
@end

@protocol NSAccessibilityRadioButton <NSAccessibilityButton>
@required
- (NSNumber *) accessibilityValue;
@end

@protocol NSAccessibilityCheckBox <NSAccessibilityButton>
@required
- (NSNumber *) accessibilityValue;
@end

@protocol NSAccessibilityStaticText <NSAccessibilityElement>
@required
- (NSString *) accessibilityValue;
@optional
- (NSAttributedString *) accessibilityAttributedStringForRange: (NSRange) range;
- (NSRange) accessibilityVisibleCharacterRange;
@end

@protocol NSAccessibilityNavigableStaticText <NSAccessibilityStaticText>
@required
- (NSString *) accessibilityStringForRange: (NSRange) range;
- (NSInteger) accessibilityLineForIndex: (NSInteger) index;
- (NSRange) accessibilityRangeForLine: (NSInteger) lineNumber;
- (NSRect) accessibilityFrameForRange: (NSRange) range;
@end

@protocol NSAccessibilityProgressIndicator <NSAccessibilityGroup>
@required
- (NSNumber *) accessibilityValue;
@end

@protocol NSAccessibilityStepper <NSAccessibilityElement>
@required
- (NSString *) accessibilityLabel;
- (BOOL) accessibilityPerformIncrement;
- (BOOL) accessibilityPerformDecrement;
@optional
- (id) accessibilityValue;
@end

@protocol NSAccessibilitySlider <NSAccessibilityElement>
@required
- (NSString *) accessibilityLabel;
- (id) accessibilityValue;
- (BOOL) accessibilityPerformIncrement;
- (BOOL) accessibilityPerformDecrement;
@end

@protocol NSAccessibilityImage <NSAccessibilityElement>
@required
- (NSString *) accessibilityLabel;
@end

// The token of an element that is loaded on demand (declared in the SDK in NSAccessibilityConstants.h, which this
// header cannot import)
typedef id<NSSecureCoding, NSObject> NSAccessibilityLoadingToken;

// Elements that are loaded when an assistive technology asks for them (custom rotor results)
@protocol NSAccessibilityElementLoading <NSObject>
@required
- (id<NSAccessibilityElement>) accessibilityElementWithToken: (NSAccessibilityLoadingToken) token;
@optional
- (NSRange) accessibilityRangeInTargetElementWithToken: (NSAccessibilityLoadingToken) token;
@end
