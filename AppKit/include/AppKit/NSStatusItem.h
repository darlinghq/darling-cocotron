/* Copyright (c) 2006-2007 Christopher J. W. Lloyd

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

#import <CoreFoundation/CFBase.h>
#import <Foundation/Foundation.h>
#import <Foundation/NSLegacyIvarLayout.h>
#import <AppKit/NSButton.h>
NS_ASSUME_NONNULL_BEGIN


typedef NS_OPTIONS(NSUInteger, NSStatusItemBehavior) {
    NSStatusItemBehaviorRemovalAllowed = (1 << 1),
    NSStatusItemBehaviorTerminationOnRemoval = (1 << 2),
};

@class NSStatusBar, NSStatusItem, NSStatusItemNotifier, NSImage, NSAttributedString, NSMenu, NSView, NSWindow, NSStatusBarButton;

@interface NSStatusBarButton : NSButton {
    NS_EXTRA_IVARS_BEGIN(NSStatusBarButton)
    BOOL _appearsDisabled;
    // The item the button belongs to, which shows what the button shows
    // outside the application. Not retained: the item owns the button.
    NSStatusItem *_statusItem;
    NS_EXTRA_IVARS_END(NSStatusBarButton)
}
@property(nonatomic) BOOL appearsDisabled;
@end

@interface NSStatusItem : NSObject {
    SEL _doubleAction;
    NSView *_view;
    NSStatusItemBehavior _behavior;
    NSStatusBarButton *_button;
    NSString *_autosaveName;
    NSString *_defaultAutosaveName;
    BOOL _visible;
    BOOL _highlightMode;
    CGFloat _length;
    NSMenu *_menu;
    NS_EXTRA_SLOT_FOR_SUBCLASS(NSStatusItem)
    NS_EXTRA_IVARS_BEGIN(NSStatusItem)
    // View-Based Item Vars
    // Modern status item vars
    // Other Vars
    NSInteger _actionMask;
    // Shows the item in the desktop's system tray (NSStatusItemNotifier), nil
    // without a session bus or once the item is removed.
    NSStatusItemNotifier *_notifier;
    NS_EXTRA_IVARS_END_IN_SUPER(NSStatusItem)
}
@property (readonly) NSStatusBar *statusBar;

@property(nonatomic) NSStatusItemBehavior behavior;

@property (nullable, readonly) NSStatusBarButton *button;

@property(null_unspecified, nonatomic, copy) NSString *autosaveName;

@property(nonatomic, getter=isVisible) BOOL visible;

@property(nonatomic) SEL action;
@property(nonatomic) SEL doubleAction;
@property(nullable, nonatomic, assign) id target;

@property(nullable, nonatomic, retain) NSImage *image;
@property(nullable, nonatomic, retain) NSImage *alternateImage;

@property(nullable, nonatomic, copy) NSString *title;
- (nullable NSString *) toolTip;
- (void) setToolTip: (nullable NSString *) toolTip;
@property(nullable, nonatomic, copy) NSAttributedString *attributedTitle;

@property(nullable, nonatomic, retain) NSView *view;

@property(nonatomic) BOOL highlightMode;

@property(nonatomic, getter=isEnabled) BOOL enabled;

@property(nonatomic) CGFloat length;

@property(nullable, nonatomic, retain) NSMenu *menu;

- (void) popUpStatusItemMenu: (NSMenu *) menu;
- (NSInteger) sendActionOn: (NSInteger) mask;

- (void) drawStatusBarBackgroundInRect: (NSRect) rect
                         withHighlight: (BOOL) highlight;

@end

NS_ASSUME_NONNULL_END
