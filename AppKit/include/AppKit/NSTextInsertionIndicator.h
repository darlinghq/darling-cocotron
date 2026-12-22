/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
#import <AppKit/AppKitExport.h>
#import <AppKit/NSView.h>

@class NSColor, NSTimer;

typedef NS_ENUM(NSInteger, NSTextInsertionIndicatorDisplayMode) {
    NSTextInsertionIndicatorDisplayModeAutomatic = 0,
    NSTextInsertionIndicatorDisplayModeHidden = 1,
    NSTextInsertionIndicatorDisplayModeVisible = 2,
};

typedef NS_OPTIONS(NSInteger, NSTextInsertionIndicatorAutomaticModeOptions) {
    NSTextInsertionIndicatorAutomaticModeOptionsShowEffectsView = 1 << 0,
    NSTextInsertionIndicatorAutomaticModeOptionsShowWhileTracking = 1 << 1,
};

// Draws a text insertion point in a view of the application's own. In the automatic mode it blinks and stays lit for
// a moment after it moves. There is no dictation, so effectsViewInserter is stored but never called.
APPKIT_EXPORT
@interface NSTextInsertionIndicator : NSView {
@private
    NSTextInsertionIndicatorDisplayMode _displayMode;
    NSTextInsertionIndicatorAutomaticModeOptions _automaticModeOptions;
    NSColor *_color;
    void (^_effectsViewInserter)(NSView *);
    NSTimer *_blinkTimer;
    BOOL _blinkedOff;
}

@property NSTextInsertionIndicatorDisplayMode displayMode;
@property (null_resettable, copy) NSColor *color;
@property NSTextInsertionIndicatorAutomaticModeOptions automaticModeOptions;
@property (nullable, copy) void (^effectsViewInserter)(NSView *);

@end
