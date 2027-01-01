/* The formatting bar of a text view that uses an inspector bar. Darling's own; the scroll view lays it out. */
#import <AppKit/NSScrollView.h>
#import <AppKit/NSView.h>

@class NSColor, NSTextView, NSPopUpButton, NSButton, NSColorWell, NSSegmentedControl;

@interface _NSTextInspectorBarView : NSView {
    NSTextView *_client;        // not retained; the client detaches itself
    NSMutableArray *_textViews; // the views that use this bar, not retained; each removes itself
    NSPopUpButton *_familyPopUp;
    NSPopUpButton *_facePopUp;
    NSPopUpButton *_sizePopUp;
    NSButton *_boldButton;
    NSButton *_italicButton;
    NSButton *_underlineButton;
    NSColorWell *_textColorWell;
    NSColorWell *_backgroundColorWell;
    NSColor *_shownTextColor; // what a well showed for the selection: its action with that colour is no choice
    NSColor *_shownHighlight;
    NSSegmentedControl *_alignmentControl;
    NSPopUpButton *_spacingPopUp;
    NSPopUpButton *_listPopUp;
    NSString *_faceFamily; // the family the face menu was filled for
    int _fontChange;       // what -convertFont: does while a control acts
}
+ (CGFloat) barHeight;
- (NSTextView *) client;
- (void) setClient: (NSTextView *) client;
- (void) update;
- (void) addTextView: (NSTextView *) view;
- (void) removeTextView: (NSTextView *) view;
- (NSTextView *) anyTextView;
@end

@interface NSScrollView (NSTextInspectorBar)
- (_NSTextInspectorBarView *) _inspectorBarView;
- (void) _setInspectorBarView: (_NSTextInspectorBarView *) bar;
@end
