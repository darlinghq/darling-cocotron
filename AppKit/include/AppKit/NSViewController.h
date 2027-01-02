#import <AppKit/NSPopover.h>
#import <AppKit/NSResponder.h>
#import <AppKit/AppKitIvarLayout.h>
#import <AppKit/NSStoryboardSegue.h>
#import <AppKit/NSUserInterfaceItemIdentification.h>

@class NSExtensionContext;
@class NSView, NSStoryboard, NSViewController;
@protocol NSViewControllerPresentationAnimator;

NS_ASSUME_NONNULL_BEGIN

typedef NS_OPTIONS(NSUInteger, NSViewControllerTransitionOptions) {
    NSViewControllerTransitionNone = 0x0,
    NSViewControllerTransitionCrossfade = 0x1,
    NSViewControllerTransitionSlideUp = 0x10,
    NSViewControllerTransitionSlideDown = 0x20,
    NSViewControllerTransitionSlideLeft = 0x40,
    NSViewControllerTransitionSlideRight = 0x80,
    NSViewControllerTransitionSlideForward = 0x140,
    NSViewControllerTransitionSlideBackward = 0x180,
    NSViewControllerTransitionAllowUserInteraction = 0x1000,
};

// Legacy ObjC ABI (i386): instance size must stay 0x34, Apple's; the ivars
// before the extras sit at Apple's offsets. Add new state to the extra
// struct, never as an ivar.
@interface NSViewController : NSResponder <NSSeguePerforming, NSUserInterfaceItemIdentification> {
    NSString *_nibName;
    NSBundle *_nibBundle;
    id _representedObject;
    NSString *_title;
    NSView *_view;
    NS_LEGACY_IVAR_PAD(_NSViewControllerReserved1, 20)
    NS_EXTRA_IVARS_BEGIN(NSViewController)
        NSUserInterfaceItemIdentifier _identifier;
        NSMutableArray *_childViewControllers;
        NSViewController *_parentViewController;
        NSStoryboard *_storyboard;
        NSDictionary *_externalObjectsTableForViewLoading;
        NSView *_sourceItemView;
        NSPoint _preferredScreenOrigin;
        NSSize _preferredContentSize;
        NSArray *_preferredSizeConstraints; // the width and the height of the view
        NSMutableArray *_editors; // registered via objectDidBeginEditing:
        id _autounbinder;
        BOOL _appeared; // between -viewWillAppear and -viewWillDisappear
        NSArray *_segueTemplates;
        NSUInteger _shownCount; // transitions to the controller
        NSMutableArray *_presentedViewControllers;
        // Retained while presented, so that a presenter outlives what it presents.
        NSViewController *_presentingViewController;
        id<NSViewControllerPresentationAnimator> _presentationAnimator;
        BOOL _isBeingDismissed;
        int8_t _manualAppearanceState;
    NS_EXTRA_IVARS_END(NSViewController)
}

- (instancetype) initWithNibName: (null_unspecified NSString *) name bundle: (nullable NSBundle *) bundle;

- (null_unspecified NSString *) nibName;
- (nullable NSBundle *) nibBundle;

@property(nullable, readonly, strong) NSView *viewIfLoaded API_AVAILABLE(macos(14.0));
@property(nullable, readonly, strong) NSExtensionContext *extensionContext API_AVAILABLE(macos(10.10));
@property(nullable, retain) NSView *sourceItemView API_AVAILABLE(macos(10.10));
@property NSPoint preferredScreenOrigin;
@property(readonly) NSSize preferredMinimumSize;
@property(readonly) NSSize preferredMaximumSize;
- (void) preferredContentSizeDidChangeForViewController: (NSViewController *) controller;
- (void) viewWillTransitionToSize: (NSSize) newSize;
@property (retain, null_resettable) NSView *view;
@property(copy) NSArray<__kindof NSViewController *> *childViewControllers;
@property(nullable, readonly) NSViewController *parentViewController;

- (void) addChildViewController: (NSViewController *) childViewController;
// Subclasses that track their children override these two; the other child
// methods go through them.
- (void) insertChildViewController: (NSViewController *) childViewController
                           atIndex: (NSInteger) index;
- (void) removeChildViewControllerAtIndex: (NSInteger) index;
- (void) removeFromParentViewController;
#if __BLOCKS__
// Puts the view of one child in the place of another's. A crossfade or slide is not drawn: the new view shows at once,
// and the old one is removed and the handler called when the current animation context's duration is over.
- (void) transitionFromViewController: (NSViewController *) fromViewController
                     toViewController: (NSViewController *) toViewController
                              options: (NSViewControllerTransitionOptions) options
                    completionHandler: (void (^_Nullable)(void)) completion API_AVAILABLE(macos(10.10));
#endif

@property(nullable, readonly, strong) NSStoryboard *storyboard;
// NSZeroSize until set. A window whose size follows the view takes this size.
@property NSSize preferredContentSize;
@property(nullable, nonatomic, copy) NSString *title;
- (nullable id) representedObject;

- (void) setRepresentedObject: (nullable id) object;



- (void) loadView;
@property(readonly, getter=isViewLoaded) BOOL viewLoaded; // 10.10
- (void) loadViewIfNeeded;
// Called once -view has loaded the view with -loadView; does nothing by default.
- (void) viewDidLoad;

// Sent when the view is about to be, or has just been, put into a visible
// window (added to one that is shown, or its window is ordered in) and when it is
// about to be, or has just been, taken out of one (removed, hidden, its window
// ordered out or closed). Each pair is sent for a controller and its children
// and does nothing by default.
- (void) viewWillAppear;
- (void) viewDidAppear;
- (void) viewWillDisappear;
- (void) viewDidDisappear;

// Override point for the controller's constraints; does nothing by default. Nothing here sends it: a subclass or its
// owner calls it.
- (void) updateViewConstraints API_AVAILABLE(macos(10.10));

// Sent immediately before and after -[NSView layout] on the controller's view.
- (void) viewWillLayout API_AVAILABLE(macos(10.10));
- (void) viewDidLayout API_AVAILABLE(macos(10.10));

- (void) discardEditing;

- (BOOL) commitEditing;
- (void) commitEditingWithDelegate: (nullable id) delegate
                 didCommitSelector: (nullable SEL) didCommitSelector
                       contextInfo: (nullable void *) contextInfo;
- (BOOL) commitEditingAndReturnError: (NSError **) error;

// NSEditorRegistration: the bound controls and objects that have uncommitted changes.
- (void) objectDidBeginEditing: (id) editor;
- (void) objectDidEndEditing: (id) editor;

@end

// Presents and dismisses a view controller. The two methods show and remove its view.
@protocol NSViewControllerPresentationAnimator <NSObject>
- (void) animatePresentationOfViewController: (NSViewController *) viewController
                          fromViewController: (NSViewController *) fromViewController;
- (void) animateDismissalOfViewController: (NSViewController *) viewController
                       fromViewController: (NSViewController *) fromViewController;
@end

@interface NSViewController (NSViewControllerPresentation)
// Both controllers and the animator are retained until the dismissal; macOS does not retain the presenter for every
// animator.
- (void) presentViewController: (NSViewController *) viewController
                      animator: (id<NSViewControllerPresentationAnimator>) animator API_AVAILABLE(macos(10.10));
- (void) dismissViewController: (NSViewController *) viewController API_AVAILABLE(macos(10.10));
// Has the presenting controller dismiss the receiver.
- (IBAction) dismissController: (nullable id) sender API_AVAILABLE(macos(10.10));
@property(nullable, readonly) NSArray<__kindof NSViewController *> *presentedViewControllers API_AVAILABLE(macos(10.10));
@property(nullable, readonly, assign) NSViewController *presentingViewController API_AVAILABLE(macos(10.10));
@end

@interface NSViewController (NSViewControllerPresentationAndTransitionStyles)
- (void) presentViewControllerAsSheet: (NSViewController *) viewController API_AVAILABLE(macos(10.10));
- (void) presentViewControllerAsModalWindow: (NSViewController *) viewController API_AVAILABLE(macos(10.10));
- (void) presentViewController: (NSViewController *) viewController
        asPopoverRelativeToRect: (NSRect) positioningRect
                         ofView: (NSView *) positioningView
                  preferredEdge: (NSRectEdge) preferredEdge
                       behavior: (NSPopoverBehavior) behavior
             hasFullSizeContent: (BOOL) hasFullSizeContent API_AVAILABLE(macos(14.0));

- (void) presentViewController: (NSViewController *) viewController
        asPopoverRelativeToRect: (NSRect) positioningRect
                         ofView: (NSView *) positioningView
                  preferredEdge: (NSRectEdge) preferredEdge
                       behavior: (NSPopoverBehavior) behavior API_AVAILABLE(macos(10.10));
@end

NS_ASSUME_NONNULL_END
