#import <AppKit/NSTitlebarAccessoryViewController.h>
#import <AppKit/NSScrollEdgeEffectStyle.h>
#import <AppKit/NSStoryboard-Private.h>
#import <AppKit/NSView.h>

// Private AppKit titlebar container views queried by class name (e.g.
// NSClassFromString(@"NSTitlebarContainerView")).
__attribute__((visibility("default")))
@interface NSTitlebarContainerView : NSView
@end

@implementation NSTitlebarContainerView
@end

__attribute__((visibility("default")))
@interface NSTitlebarView : NSView
@end

@implementation NSTitlebarView
@end

__attribute__((visibility("default")))
@interface NSTitlebarAccessoryClipView : NSView
@end

@implementation NSTitlebarAccessoryClipView
@end

@implementation NSTitlebarAccessoryViewController

@synthesize preferredScrollEdgeEffectStyle = _preferredScrollEdgeEffectStyle;
@synthesize automaticallyAdjustsSize = _automaticallyAdjustsSize;
@synthesize hidden = _hidden;
@synthesize fullScreenMinHeight = _fullScreenMinHeight;
@synthesize layoutAttribute = _layoutAttribute;

- (void) setHidden: (BOOL) hidden {
    _hidden = hidden;
    if ([self isViewLoaded] && [[[self view] superview] isKindOfClass: [NSTitlebarAccessoryClipView class]])
        [[[self view] superview] setHidden: hidden];
}

- (void) dealloc {
    [_preferredScrollEdgeEffectStyle release];
    [super dealloc];
}

- (instancetype) initWithNibName: (NSString *) name bundle: (NSBundle *) bundle {
    if ((self = [super initWithNibName: name bundle: bundle])) {
        _automaticallyAdjustsSize = YES;
        _hidden = NO;
        _fullScreenMinHeight = 0;
        _layoutAttribute = NSLayoutAttributeBottom;
    }
    return self;
}

// The archived properties aren't decoded: the defaults apply.
- (instancetype) initWithCoder: (NSCoder *) coder {
#if __BLOCKS__
    id made = _NSStoryboardControllerFromCreator(self, [NSTitlebarAccessoryViewController class], coder);
    if (made != nil)
        return made;
#endif
    if ((self = [super initWithCoder: coder])) {
        _automaticallyAdjustsSize = YES;
        _hidden = NO;
        _fullScreenMinHeight = 0;
        _layoutAttribute = NSLayoutAttributeBottom;
    }
    return self;
}

@end
