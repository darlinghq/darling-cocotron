#import <objc/message.h>
#import <AppKit/NSAnimationContext.h>
#import <AppKit/NSLayoutAnchor.h>
#import <AppKit/NSLayoutConstraint.h>
#import <AppKit/NSLinkedOnOrAfter.h>
#import <AppKit/NSNib.h>
#import <AppKit/NSNibLoading.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSStoryboard-Private.h>
#import <AppKit/NSStoryboardSegueTemplate-Private.h>
#import <AppKit/NSViewController.h>
#import <AppKit/NSViewController-Private.h>
#import <AppKit/NSView.h>
#import <AppKit/NSWindow.h>
#import <AppKit/NSWindow-Private.h>

// How many views have a controller. While it is zero the appearance
// bookkeeping has nothing to look for and skips walking view hierarchies.
static NSUInteger linkedViewCount;

// A view's controller is its next responder, and the controller's next responder is what followed the view before
// (normally its superview; -[NSView _setSuperview:] keeps that up to date). A view the controller lets go of goes back
// to that responder; the controller keeps it (observed on macOS 26.7.3 and Mac OS X 10.14.4: after -setView: with an
// unattached view the controller still continues to the old view's superview).
static void removeFromResponderChain(NSViewController *controller, NSView *view) {
    if ([view nextResponder] == controller)
        [view setNextResponder: [controller nextResponder]];
}

static void unlinkView(NSViewController *controller, NSView *view) {
    if (view != nil && [view _viewController] == controller) {
        removeFromResponderChain(controller, view);
        [view _setViewController: nil];
        linkedViewCount--;
    }
}

@interface NSBundle (NSNibLoadingPath)
- (BOOL) _loadNibAtPath: (NSString *) path
        externalNameTable: (NSDictionary *) nameTable
                 withZone: (NSZone *) zone;
@end

@implementation NSViewController

NS_EXTRA_SYNTHESIZE_COPY(NSViewController, identifier, _identifier, NSUserInterfaceItemIdentifier, identifier, setIdentifier:)

// -init is initWithNibName:bundle: with no nib, so subclasses that set
// defaults in the designated initializer get them from a plain -init too.
- init {
    return [self initWithNibName: nil bundle: nil];
}

- initWithNibName: (NSString *) name bundle: (NSBundle *) bundle {
    _nibName = [name copy];
    _nibBundle = [bundle retain];
    return self;
}

- initWithCoder: (NSCoder *) coder {
#if __BLOCKS__
    id made = _NSStoryboardControllerFromCreator(self, [NSViewController class], coder);
    if (made != nil)
        return made;
#endif
    if ([coder allowsKeyedCoding]) {
        NS_EXTRA(NSViewController, self)->_sourceItemView = [[coder decodeObjectForKey: @"NSSourceItemView"] retain];
        _nibName = [[coder decodeObjectForKey: @"NSNibName"] copy];
        _title = [[coder decodeObjectForKey: @"NSTitle"] copy];
        NSString *bundleIdentifier =
                [coder decodeObjectForKey: @"NSNibBundleIdentifier"];
        if (bundleIdentifier != nil)
            _nibBundle = [NSBundle bundleWithIdentifier: bundleIdentifier];
        NS_EXTRA(NSViewController, self)->_storyboard = [[NSStoryboard _instantiatingStoryboard] retain];

        // The objects the view's nib asks its loader for; a storyboard scene archives them with the
        // controller. The controller itself is usually one of them: it is stored as NSNull so that
        // the table does not retain its owner.
        NS_EXTRA(NSViewController, self)->_segueTemplates =
                [[coder decodeObjectForKey: @"NSStoryboardSegueTemplates"] retain];
        NSDictionary *external = [coder decodeObjectForKey: @"NSExternalObjectsTableForViewLoading"];
        if ([external isKindOfClass: [NSDictionary class]]) {
            NSMutableDictionary *table = [NSMutableDictionary dictionaryWithCapacity: [external count]];

            for (id key in external) {
                id object = [external objectForKey: key];
                [table setObject: object == self ? (id) [NSNull null] : object forKey: key];
            }
            NS_EXTRA(NSViewController, self)->_externalObjectsTableForViewLoading = [table retain];
        }
    }

    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    if ([coder allowsKeyedCoding] && NS_EXTRA(NSViewController, self)->_sourceItemView != nil)
        [coder encodeObject: NS_EXTRA(NSViewController, self)->_sourceItemView forKey: @"NSSourceItemView"];
}

- (void) dealloc {
    [NS_EXTRA(NSViewController, self)->_sourceItemView release];
    unlinkView(self, _view);
    if (NS_EXTRA_ALLOCATED(NSViewController, self)) {
        [self _removePreferredSizeConstraints];
        [NS_EXTRA(NSViewController, self)->_externalObjectsTableForViewLoading release];
        [NS_EXTRA(NSViewController, self)->_identifier release];
        for (NSViewController *child in NS_EXTRA(NSViewController, self)->_childViewControllers)
            NS_EXTRA(NSViewController, child)->_parentViewController = nil;
        [NS_EXTRA(NSViewController, self)->_childViewControllers release];
        [NS_EXTRA(NSViewController, self)->_storyboard release];
        [NS_EXTRA(NSViewController, self)->_segueTemplates release];
        [NS_EXTRA(NSViewController, self)->_presentedViewControllers release];
        [NS_EXTRA(NSViewController, self)->_editors release];
        [NS_EXTRA(NSViewController, self)->_autounbinder release];
    }

    NS_EXTRA_FREE(NSViewController, self);
    [super dealloc];
}

- (NSView *) viewIfLoaded {
    return _view;
}

- (NSExtensionContext *) extensionContext {
    // A standalone view controller has no extension host.
    return [[self parentViewController] extensionContext];
}

// What a service with a user interface tells its host, and how the host's limits come back. There are no such services
// here, so these are kept but place nothing. Test: tests/appkit-layout-controls-api.m
- (NSView *) sourceItemView {
    return NS_EXTRA(NSViewController, self)->_sourceItemView;
}

- (void) setSourceItemView: (NSView *) view {
    [view retain];
    [NS_EXTRA(NSViewController, self)->_sourceItemView release];
    NS_EXTRA(NSViewController, self)->_sourceItemView = view;
}

- (NSPoint) preferredScreenOrigin {
    return NS_EXTRA(NSViewController, self)->_preferredScreenOrigin;
}

- (void) setPreferredScreenOrigin: (NSPoint) origin {
    NS_EXTRA(NSViewController, self)->_preferredScreenOrigin = origin;
}

- (NSSize) preferredMinimumSize {
    return NSMakeSize(20, 20);
}

- (NSSize) preferredMaximumSize {
    return NSMakeSize(CGFLOAT_MAX, CGFLOAT_MAX);
}

- (void) preferredContentSizeDidChangeForViewController: (NSViewController *) controller {
}

// Sent to the view controller of a service when its host resizes it, not for other size changes.
- (void) viewWillTransitionToSize: (NSSize) size {
}

// QUIRK: the parent and the presenter are told from the run loop, once for all changes until then, and the presenter also
// when the controller is presented. Not documented. Evidence: black-box observation on macOS 10.14.4, 26.7.3 and 27.3
// (tier 2). Test: tests/appkit-layout-controls-api.m
- (void) _tellPreferredContentSizeChanged {
    [NSObject cancelPreviousPerformRequestsWithTarget: self selector: @selector(_deliverPreferredContentSizeChange) object: nil];
    if ([self parentViewController] == nil && [self presentingViewController] == nil)
        return;
    [self performSelector: @selector(_deliverPreferredContentSizeChange)
               withObject: nil
               afterDelay: 0
                  inModes: [NSArray arrayWithObjects: NSRunLoopCommonModes, NSModalPanelRunLoopMode, NSEventTrackingRunLoopMode, nil]];
}

- (void) _deliverPreferredContentSizeChange {
    NSViewController *parent = [self parentViewController], *presenter = [self presentingViewController];
    [parent preferredContentSizeDidChangeForViewController: self];
    if (presenter != parent)
        [presenter preferredContentSizeDidChangeForViewController: self];
}

- (NSSize) preferredContentSize {
    return NS_EXTRA(NSViewController, self)->_preferredContentSize;
}

- (void) setPreferredContentSize: (NSSize) size {
    BOOL changed = !NSEqualSizes(NS_EXTRA(NSViewController, self)->_preferredContentSize, size);
    NS_EXTRA(NSViewController, self)->_preferredContentSize = size;
    [self _updatePreferredSizeConstraints];
    if (changed)
        [self _tellPreferredContentSizeChanged];
}

- (void) _removePreferredSizeConstraints {
    [NSLayoutConstraint deactivateConstraints: NS_EXTRA(NSViewController, self)->_preferredSizeConstraints];
    [NS_EXTRA(NSViewController, self)->_preferredSizeConstraints release];
    NS_EXTRA(NSViewController, self)->_preferredSizeConstraints = nil;
}

// Observed on macOS 26.7.3 (tier 2, black-box probe of the public API): in a window, the view gets a width and a height constraint just
// above the priority with which a window keeps its size, so the window fits itself to them and content that needs more
// room still gets it. A size without a width or a height changes nothing: the last full one stays in force.
// Test: tests/appkit-view-controller-preferred-size.m
- (void) _updatePreferredSizeConstraints {
    // Without a window the size is not asked for: while a nib is loaded, a subclass may not be ready to answer.
    if ([_view window] == nil)
        return;
    NSSize size = [self preferredContentSize];
    if (size.width <= 0 || size.height <= 0)
        return;
    NSArray *constraints = NS_EXTRA(NSViewController, self)->_preferredSizeConstraints;
    if (constraints != nil) {
        [[constraints objectAtIndex: 0] setConstant: size.width];
        [[constraints objectAtIndex: 1] setConstant: size.height];
        [NSLayoutConstraint activateConstraints: constraints]; // the program may have removed them
        return;
    }
    constraints = [NSArray arrayWithObjects: [[_view widthAnchor] constraintEqualToConstant: size.width],
                                             [[_view heightAnchor] constraintEqualToConstant: size.height], nil];
    for (NSLayoutConstraint *constraint in constraints)
        [constraint setPriority: NSLayoutPriorityWindowSizeStayPut + 1];
    [NSLayoutConstraint activateConstraints: constraints];
    NS_EXTRA(NSViewController, self)->_preferredSizeConstraints = [constraints retain];
}

- (NSString *) nibName {
    return _nibName;
}

- (NSBundle *) nibBundle {
    return _nibBundle;
}

- (NSStoryboard *) storyboard {
    return NS_EXTRA(NSViewController, self)->_storyboard;
}

- (NSView *) view {
    if (_view == nil) {
        [self loadView];
        if (_view != nil) {
            NSStoryboardPerformViewDidLoadSegues(NS_EXTRA(NSViewController, self)->_segueTemplates, self);
            [self viewDidLoad];
        }
    }

    return _view;
}

- (void) viewDidLoad {
}

- (void) viewWillAppear {
}

- (void) viewDidAppear {
}

- (void) viewWillDisappear {
}

- (void) viewDidDisappear {
}

// GUESS (not in the public documentation, not observed): the base implementation does nothing. A subclass that
// overrides it calls super, and GoPro Player's export options view calls it on a child controller it embeds.
- (void) updateViewConstraints {
}

- (void) viewWillLayout {
}

- (void) viewDidLayout {
}

- (BOOL) isViewLoaded {
    return _view != nil;
}

- (void) loadViewIfNeeded {
    (void)[self view];
}

- (NSString *) title {
    return _title;
}

- representedObject {
    return _representedObject;
}

- (void) setRepresentedObject: object {
    object = [object retain];
    [_representedObject release];
    _representedObject = object;
}

- (void) setTitle: (NSString *) value {
    value = [value retain];
    [_title release];
    _title = value;
}

- (void) setView: (NSView *) value {
    value = [value retain];
    unlinkView(self, _view);
    if (value != _view)
        [self _removePreferredSizeConstraints];
    [_view release];
    _view = value;
    if (_view != nil) {
        NSViewController *previous = [_view _viewController];
        if (previous == nil)
            linkedViewCount++;
        else if (previous != self)
            removeFromResponderChain(previous, _view);
        [_view _setViewController: self];
        if ([_view nextResponder] != self) {
            if ([_view nextResponder] != nil)
                [self setNextResponder: [_view nextResponder]];
            [_view setNextResponder: self];
        }
    }
    [self _updatePreferredSizeConstraints];
}

- (NSArray *) childViewControllers {
    return NS_EXTRA(NSViewController, self)->_childViewControllers ? [[NS_EXTRA(NSViewController, self)->_childViewControllers copy] autorelease]
                                 : [NSArray array];
}

- (void) setChildViewControllers: (NSArray *) children {
    while ([NS_EXTRA(NSViewController, self)->_childViewControllers count] > 0)
        [self removeChildViewControllerAtIndex:
                      [NS_EXTRA(NSViewController, self)->_childViewControllers count] - 1];
    for (NSViewController *child in children)
        [self addChildViewController: child];
}

- (NSViewController *) parentViewController {
    return NS_EXTRA(NSViewController, self)->_parentViewController;
}

- (void) addChildViewController: (NSViewController *) child {
    [self insertChildViewController: child
                            atIndex: [NS_EXTRA(NSViewController, self)->_childViewControllers count]];
}

- (void) insertChildViewController: (NSViewController *) child
                           atIndex: (NSInteger) index
{
    if (child == nil || index < 0 ||
        index > (NSInteger) [NS_EXTRA(NSViewController, self)->_childViewControllers count])
        [NSException raise: NSInvalidArgumentException
                    format: @"-[%@ %@]: %@ cannot become child view controller %ld",
                            [self class], NSStringFromSelector(_cmd), child,
                            (long) index];
    // QUIRK: a controller that is a child already keeps its place, whatever the index. Not documented. Evidence:
    // black-box observation on macOS 26.7.3 (tier 2). Test: tests/appkit-viewcontroller-add-existing-child.m
    if ([child parentViewController] == self)
        return;

    [child retain];
    if ([child parentViewController] != nil)
        [child removeFromParentViewController];
    if (NS_EXTRA(NSViewController, self)->_childViewControllers == nil)
        NS_EXTRA(NSViewController, self)->_childViewControllers = [[NSMutableArray alloc] init];
    [NS_EXTRA(NSViewController, self)->_childViewControllers insertObject: child atIndex: index];
    NS_EXTRA(NSViewController, child)->_parentViewController = self;
    [child release];
}

- (void) removeChildViewControllerAtIndex: (NSInteger) index {
    if (index < 0 || index >= (NSInteger) [NS_EXTRA(NSViewController, self)->_childViewControllers count])
        [NSException raise: NSRangeException
                    format: @"-[%@ %@]: there is no child view controller %ld", [self class],
                            NSStringFromSelector(_cmd), (long) index];

    NSViewController *child = [NS_EXTRA(NSViewController, self)->_childViewControllers objectAtIndex: index];
    NS_EXTRA(NSViewController, child)->_parentViewController = nil;
    [NS_EXTRA(NSViewController, self)->_childViewControllers removeObjectAtIndex: index];
}

// A split view accessory is a child of the item's view controller. These leave out the overridable methods: a split or
// tab view controller would turn the child into an item of its own.
- (void) _adoptAccessory: (NSViewController *) child {
    if (NS_EXTRA(NSViewController, self)->_childViewControllers == nil)
        NS_EXTRA(NSViewController, self)->_childViewControllers = [[NSMutableArray alloc] init];
    [NS_EXTRA(NSViewController, self)->_childViewControllers addObject: child];
    NS_EXTRA(NSViewController, child)->_parentViewController = self;
}

- (void) _dropAccessory: (NSViewController *) child {
    NS_EXTRA(NSViewController, child)->_parentViewController = nil;
    [NS_EXTRA(NSViewController, self)->_childViewControllers removeObjectIdenticalTo: child];
}

- (void) removeFromParentViewController {
    NSViewController *parent = NS_EXTRA(NSViewController, self)->_parentViewController;
    if (parent == nil)
        return;
    NSUInteger index = [NS_EXTRA(NSViewController, parent)->_childViewControllers indexOfObjectIdenticalTo: self];
    if (index != NSNotFound)
        [parent removeChildViewControllerAtIndex: index];
}

#if __BLOCKS__
// Without the controllers that have changed their state again since, as when the window was closed.
static NSArray *transitionsStillInEffect(NSArray *transitions) {
    NSMutableArray *current = [NSMutableArray array];
    for (NSUInteger i = 0; i < [transitions count]; i += 2) {
        NSViewController *controller = [transitions objectAtIndex: i];
        NSNumber *target = [transitions objectAtIndex: i + 1];
        if ([controller _appeared] == [target boolValue]) {
            [current addObject: controller];
            [current addObject: target];
        }
    }
    return current;
}

// The steps, final frames and exceptions were measured on macOS 26.7.3, except that macOS also raises for an effect in a
// view without a layer. Test: tests/appkit-viewcontroller-transition.m.
- (void) transitionFromViewController: (NSViewController *) from
                     toViewController: (NSViewController *) to
                              options: (NSViewControllerTransitionOptions) options
                    completionHandler: (void (^)(void)) completion
{
    if (from == nil || [from parentViewController] != self || to == nil || [to parentViewController] != self)
        [NSException raise: NSInternalInconsistencyException
                    format: @"-[%@ %@] %@ and %@ must both be children of the view controller", [self class],
                            NSStringFromSelector(_cmd), from, to];
    NSView *fromView = [from view], *superview = [fromView superview];
    if (superview == nil)
        [NSException raise: NSInternalInconsistencyException
                    format: @"-[%@ %@] the view of %@ has no superview", [self class], NSStringFromSelector(_cmd), from];
    // QUIRK: nothing happens then, and the handler is not called.
    if (from == to)
        return;

    NSView *toView = [to view];
    NSRect frame = [fromView frame], endFrame = frame;
    CGFloat up = [superview isFlipped] ? -frame.size.height : frame.size.height;
    if (options & NSViewControllerTransitionSlideUp)
        endFrame.origin.y += up;
    if (options & NSViewControllerTransitionSlideDown)
        endFrame.origin.y -= up;
    if (options & NSViewControllerTransitionSlideLeft)
        endFrame.origin.x -= frame.size.width;
    if (options & NSViewControllerTransitionSlideRight)
        endFrame.origin.x += frame.size.width;

    [toView setFrame: frame];
    [toView setAlphaValue: 1];
    [toView setHidden: NO];

    // Both controllers hear that the transition starts before the views change, and that it ended after.
    NSWindow *window = [superview window];
    NSArray *appearing = [NSViewController _appearanceTransitionsUnder: toView
                                                               window: window
                                                        windowVisible: [window _isShownForViewAppearance]
                                                        rootSuperview: superview
                                                        useRootHidden: NO
                                                           rootHidden: NO];
    NSArray *disappearing = [NSViewController _appearanceTransitionsUnder: fromView
                                                                  window: nil
                                                           windowVisible: NO
                                                           rootSuperview: nil
                                                           useRootHidden: NO
                                                              rootHidden: NO];
    [NSViewController _willPerformAppearanceTransitions: appearing];
    [NSViewController _willPerformAppearanceTransitions: disappearing];
    [superview addSubview: toView positioned: NSWindowAbove relativeTo: fromView];

    NS_EXTRA(NSViewController, to)->_shownCount++;
    NSUInteger count = NS_EXTRA(NSViewController, from)->_shownCount;
    void (^finish)(void) = ^{
        // A later transition that brings the old view back takes over.
        if (NS_EXTRA(NSViewController, from)->_shownCount == count) {
            if ([fromView superview] == superview)
                [fromView removeFromSuperview];
            [NSViewController _didPerformAppearanceTransitions: transitionsStillInEffect(appearing)];
            [NSViewController _didPerformAppearanceTransitions: transitionsStillInEffect(disappearing)];
        }
        if (completion != nil)
            completion();
    };

    const NSViewControllerTransitionOptions effects = NSViewControllerTransitionCrossfade |
            NSViewControllerTransitionSlideUp | NSViewControllerTransitionSlideDown |
            NSViewControllerTransitionSlideLeft | NSViewControllerTransitionSlideRight;
    if (!(options & effects)) {
        finish();
        return;
    }
    [fromView setFrame: endFrame];
    if (options & NSViewControllerTransitionCrossfade)
        [fromView setAlphaValue: 0];
    NSTimer *timer = [NSTimer timerWithTimeInterval: [[NSAnimationContext currentContext] duration]
                                            repeats: NO
                                              block: ^(NSTimer *fired) {
                                                  finish();
                                              }];
    [[NSRunLoop mainRunLoop] addTimer: timer forMode: NSRunLoopCommonModes];
}
#endif

- (void) loadView {
    NSString *name = [self nibName];
    NSBundle *bundle = [self nibBundle];

    if (bundle == nil)
        bundle = [NSBundle mainBundle];

    // Since OS X 10.10 a nil nibName means the nib named after the class.
    BOOL named = name != nil;
    if (!named) {
        // A Swift class name is module-qualified ("Module.Class"); the nib is named after the class alone.
        name = NSStringFromClass([self class]);
        NSRange dot = [name rangeOfString: @"." options: NSBackwardsSearch];
        if (dot.location != NSNotFound)
            name = [name substringFromIndex: NSMaxRange(dot)];
    }

    // A storyboard scene's view is archived in its own nib inside the storyboard.
    NSString *path = [NS_EXTRA(NSViewController, self)->_storyboard _pathForNibNamed: name];
    if (path == nil)
        path = [bundle pathForResource: name ofType: @"nib"];
    // QUIRK: with a nil nibName and no nib named after the class, the controller gets an empty view of 500x500
    // points that resizes with its superview. In a program built against an SDK older than 10.10 this raises.
    // Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2) with programs marked for the SDKs
    // 10.6, 10.9, 10.10, 10.14, 10.15, 11.0 to 15.5 and 26. Test: tests/viewcontroller-without-nib.m
    if (path == nil && !named && NSProgramLinkedOnOrAfterSDK(NS_SDK_VERSION_MACOSX_10_10)) {
        NSView *view = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 500, 500)];

        [view setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
        [self setView: view];
        [view release];
        return;
    }
    if (path == nil && !named)
        [NSException raise: NSInternalInconsistencyException
                    format: @"%@ was made without a nib name, and no nib has the name of its class", [self class]];
    // An explicit nibName with no such nib raises too (probe P16 case E, macOS 26.1).
    if (path == nil)
        [NSException raise: NSInternalInconsistencyException
                    format: @"There is no nib called %@ in %@",
                            name, bundle];

    NSMutableDictionary *nameTable = [NSMutableDictionary dictionaryWithObject: self forKey: NSNibOwner];
    NSDictionary *external = NS_EXTRA(NSViewController, self)->_externalObjectsTableForViewLoading;

    for (id key in external) {
        id object = [external objectForKey: key];
        [nameTable setObject: object == [NSNull null] ? self : object forKey: key];
    }

    // The path is resolved already; the bundle still supplies the nib's resources.
    [bundle _loadNibAtPath: path externalNameTable: nameTable withZone: NULL];
}

// The editors are the objects that announced uncommitted changes with -objectDidBeginEditing:, normally the
// controls bound to the view controller's content. An editor takes itself off the list with
// -objectDidEndEditing: once it has committed or discarded.
- (void) objectDidBeginEditing: (id) editor {
    if (editor == nil)
        return;
    if (NS_EXTRA(NSViewController, self)->_editors == nil)
        NS_EXTRA(NSViewController, self)->_editors = [[NSMutableArray alloc] init];
    [NS_EXTRA(NSViewController, self)->_editors addObject: editor];
}

- (void) objectDidEndEditing: (id) editor {
    NSMutableArray *editors = NS_EXTRA(NSViewController, self)->_editors;
    NSUInteger index = [editors indexOfObjectIdenticalTo: editor];
    if (index != NSNotFound)
        [editors removeObjectAtIndex: index];
}

- (void) discardEditing {
    // An editor may remove itself while it discards, so walk a snapshot.
    for (id editor in [[NS_EXTRA(NSViewController, self)->_editors copy] autorelease])
        [editor discardEditing];
}

// QUIRK: the editors are asked to commit most recently registered first, and the first one that refuses
// stops the pass (the editors not asked yet keep their uncommitted changes). Not documented. Evidence: black-box
// observation on macOS 26.7.3, x86_64 (tier 2): with a refusing editor registered after a committing one only the
// refusing one was asked and -commitEditing returned NO; registered the other way round both were asked.
// Test: viewcontroller-commit-editing.m (test_quirk_commit_order). YES when nothing is being edited.
- (BOOL) commitEditing {
    for (id editor in [[[NS_EXTRA(NSViewController, self)->_editors copy] autorelease] reverseObjectEnumerator]) {
        if (![editor commitEditing])
            return NO;
    }
    return YES;
}

- (void) commitEditingWithDelegate: delegate
                 didCommitSelector: (SEL) didCommitSelector
                       contextInfo: (void *) contextInfo
{
    BOOL committed = [self commitEditing];

    if (delegate != nil && didCommitSelector != NULL) {
        // The selector has the form -editor:didCommit:contextInfo:.
        void (*send)(id, SEL, id, BOOL, void *) = (void (*)(id, SEL, id, BOOL, void *)) objc_msgSend;
        send(delegate, didCommitSelector, self, committed, contextInfo);
    }
}

// Like -commitEditing (same order, stops at the first refusal), asking each editor for its error where it can
// give one.
- (BOOL) commitEditingAndReturnError: (NSError **) error {
    for (id editor in [[[NS_EXTRA(NSViewController, self)->_editors copy] autorelease] reverseObjectEnumerator]) {
        BOOL committed = [editor respondsToSelector: @selector(commitEditingAndReturnError:)]
                ? [editor commitEditingAndReturnError: error]
                : [editor commitEditing];
        if (!committed)
            return NO;
    }
    return YES;
}

- (void) prepareForSegue: (NSStoryboardSegue *) segue sender: (id) sender {
}

// Only the segues that fire by themselves when the view loads are performed; one performed by identifier is not.
// A controller without a matching segue returns without raising on macOS 10.14.4 and 26.7.3, whether or not it came from a storyboard.
- (void) performSegueWithIdentifier: (NSStoryboardSegueIdentifier) identifier sender: (id) sender {
}

- (BOOL) shouldPerformSegueWithIdentifier: (NSStoryboardSegueIdentifier) identifier sender: (id) sender {
    return YES;
}

// Private container appearance transition pair (not in public headers; not verified on macOS).
// Test: tests/appkit-window-titlebar-vc-appearance.m
- (void) beginAppearanceTransition: (BOOL) isAppearing {
    BOOL appearing = isAppearing != NO;
    if ((NS_EXTRA(NSViewController, self)->_appeared != NO) == appearing)
        return;
    NS_EXTRA(NSViewController, self)->_manualAppearanceState = appearing ? 1 : -1;
    NS_EXTRA(NSViewController, self)->_appeared = appearing;
    if (appearing)
        [self viewWillAppear];
    else
        [self viewWillDisappear];
}

- (void) endAppearanceTransition {
    int8_t state = NS_EXTRA(NSViewController, self)->_manualAppearanceState;
    NS_EXTRA(NSViewController, self)->_manualAppearanceState = 0;
    if (state == 0 || (NS_EXTRA(NSViewController, self)->_appeared != NO) != (state > 0))
        return;
    if (state > 0)
        [self viewDidAppear];
    else
        [self viewDidDisappear];
}

@end

static BOOL hiddenInHierarchy(NSView *view, NSView *root, NSView *rootSuperview,
                              BOOL useRootHidden, BOOL rootHidden) {
    for (NSView *v = view; v != nil;) {
        if (v == root) {
            if (useRootHidden ? rootHidden : [v isHidden])
                return YES;
            v = rootSuperview;
        } else {
            if ([v isHidden])
                return YES;
            v = [v superview];
        }
    }
    return NO;
}

static void collectTransitions(NSView *view, NSView *root, NSWindow *window, BOOL visible,
                               NSView *rootSuperview, BOOL useRootHidden, BOOL rootHidden,
                               NSMutableArray **list) {
    NSViewController *controller = [view _viewController];
    if (controller != nil) {
        BOOL target = visible && window != nil &&
                      !hiddenInHierarchy(view, root, rootSuperview, useRootHidden, rootHidden);
        if (target != [controller _appeared]) {
            if (*list == nil)
                *list = [NSMutableArray array];
            [*list addObject: controller];
            [*list addObject: [NSNumber numberWithBool: target]];
        }
    }
    for (NSView *subview in [view subviews])
        collectTransitions(subview, root, window, visible, rootSuperview, useRootHidden,
                           rootHidden, list);
}

@implementation NSViewController (NSViewController_appearance)

- (BOOL) _appeared {
    return NS_EXTRA(NSViewController, self)->_appeared;
}

- (void) _setAppeared: (BOOL) appeared {
    NS_EXTRA(NSViewController, self)->_appeared = appeared;
}

+ (NSArray *) _appearanceTransitionsUnder: (NSView *) root
                                   window: (NSWindow *) window
                            windowVisible: (BOOL) visible
                            rootSuperview: (NSView *) rootSuperview
                            useRootHidden: (BOOL) useRootHidden
                                rootHidden: (BOOL) rootHidden
{
    if (linkedViewCount == 0 || root == nil)
        return nil;
    NSMutableArray *list = nil;
    collectTransitions(root, root, window, visible, rootSuperview, useRootHidden, rootHidden,
                       &list);
    return list;
}

// The list alternates controller, target state. The state is recorded before the
// first callback so that anything the callbacks trigger sees the new one.
+ (void) _willPerformAppearanceTransitions: (NSArray *) transitions {
    NSUInteger count = [transitions count];
    for (NSUInteger i = 0; i < count; i += 2) {
        NSViewController *controller = [transitions objectAtIndex: i];
        BOOL target = [[transitions objectAtIndex: i + 1] boolValue];
        [controller _setAppeared: target];
    }
    for (NSUInteger i = 0; i < count; i += 2) {
        NSViewController *controller = [transitions objectAtIndex: i];
        if ([[transitions objectAtIndex: i + 1] boolValue])
            [controller viewWillAppear];
        else
            [controller viewWillDisappear];
    }
}

+ (void) _didPerformAppearanceTransitions: (NSArray *) transitions {
    NSUInteger count = [transitions count];
    for (NSUInteger i = 0; i < count; i += 2) {
        NSViewController *controller = [transitions objectAtIndex: i];
        if ([[transitions objectAtIndex: i + 1] boolValue])
            [controller viewDidAppear];
        else
            [controller viewDidDisappear];
    }
}

@end
