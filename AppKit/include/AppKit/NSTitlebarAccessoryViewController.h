#import <AppKit/NSViewController.h>
#import <AppKit/NSLayoutConstraint.h>
#import <AppKit/AppKitIvarLayout.h>
#import <Foundation/Foundation.h>

@class NSScrollEdgeEffectStyle;

@interface NSTitlebarAccessoryViewController : NSViewController {
    NSScrollEdgeEffectStyle *_preferredScrollEdgeEffectStyle;
    BOOL _automaticallyAdjustsSize;
    BOOL _hidden;
    CGFloat _fullScreenMinHeight;
    NSLayoutAttribute _layoutAttribute;
    NS_LEGACY_IVAR_PAD(_NSTitlebarAccessoryViewControllerReserved, 20)
}

@property (retain) NSScrollEdgeEffectStyle *preferredScrollEdgeEffectStyle;
// The view is put into the title bar view; hidden and layoutAttribute place it there. The other two are stored only.
@property BOOL automaticallyAdjustsSize;
@property (getter=isHidden) BOOL hidden;
@property CGFloat fullScreenMinHeight;
@property NSLayoutAttribute layoutAttribute;

@end
