#import <objc/runtime.h>
#import <AppKit/NSSharingService.h>
#import <AppKit/NSMenu.h>
#import <AppKit/NSMenuItem.h>
#import <AppKit/NSPrivateConstants.h>
#import <objc/runtime.h>

// Values observed on macOS 26.1 (black-box probe of the public constants).
NSSharingServiceName const NSSharingServiceNameAddToAperture = @"com.apple.share.System.add-to-aperture";
NSSharingServiceName const NSSharingServiceNameAddToIPhoto = @"com.apple.share.System.add-to-iphoto";
NSSharingServiceName const NSSharingServiceNameAddToSafariReadingList = @"com.apple.share.System.add-to-safari-reading-list";
NSSharingServiceName const NSSharingServiceNameComposeEmail = @"com.apple.share.Mail.compose";
NSSharingServiceName const NSSharingServiceNameComposeMessage = @"com.apple.messages.ShareExtension";

NSSharingServiceName const NSSharingServiceNamePostOnFacebook = @"com.apple.share.Facebook.post";
NSSharingServiceName const NSSharingServiceNamePostOnTwitter = @"com.apple.share.Twitter.post";
NSSharingServiceName const NSSharingServiceNamePostOnSinaWeibo = @"com.apple.share.SinaWeibo.post";
NSSharingServiceName const NSSharingServiceNamePostOnTencentWeibo = @"com.apple.share.TencentWeibo.post";
NSSharingServiceName const NSSharingServiceNamePostOnLinkedIn = @"com.apple.share.LinkedIn.post";
NSSharingServiceName const NSSharingServiceNameSendViaAirDrop = @"com.apple.share.AirDrop.send";
NSSharingServiceName const NSSharingServiceNameCloudSharing = @"com.apple.share.CloudSharing";

// Values observed on macOS 26.7.3. No service exists behind these names.
NSSharingServiceName const NSSharingServiceNamePostImageOnFlickr = @"com.apple.share.Video.upload-image-Flickr";
NSSharingServiceName const NSSharingServiceNamePostVideoOnTudou = @"com.apple.share.Video.upload-Tudou";
NSSharingServiceName const NSSharingServiceNamePostVideoOnVimeo = @"com.apple.share.Video.upload-Vimeo";
NSSharingServiceName const NSSharingServiceNamePostVideoOnYouku = @"com.apple.share.Video.upload-Youku";
NSSharingServiceName const NSSharingServiceNameUseAsDesktopPicture = @"com.apple.share.System.set-desktop-image";
NSSharingServiceName const NSSharingServiceNameUseAsFacebookProfileImage = @"com.apple.share.Facebook.set-profile-image";
NSSharingServiceName const NSSharingServiceNameUseAsLinkedInProfileImage = @"com.apple.share.LinkedIn.set-profile-image";
NSSharingServiceName const NSSharingServiceNameUseAsTwitterProfileImage = @"com.apple.share.Twitter.set-profile-image";

// Not declared in a public header.
APPKIT_EXPORT NSSharingServiceName const NSSharingServiceNameUseAsAccountPicture;
APPKIT_EXPORT NSString *const NSSharingServiceParametersDefaultRecipientsKey;
NSSharingServiceName const NSSharingServiceNameUseAsAccountPicture = @"com.apple.share.System.set-account-picture";
NSString *const NSSharingServiceParametersDefaultRecipientsKey = @"NSSharingServiceParametersDefaultRecipientsKey";

@implementation NSSharingService

+ (NSArray<NSSharingService *> *) sharingServicesForItems: (NSArray *) items {
    return [NSArray array];
}

+ (NSSharingService *) sharingServiceNamed: (NSSharingServiceName) serviceName {
    return nil;
}

#if __BLOCKS__
- (instancetype) initWithTitle: (NSString *) title image: (NSImage *) image alternateImage: (NSImage *) alternateImage handler: (void (^)(void)) block {
    if ((self = [super init])) {
        NS_EXTRA(NSSharingService, self)->_title = [title copy];
        NS_EXTRA(NSSharingService, self)->_image = [image retain];
        NS_EXTRA(NSSharingService, self)->_alternateImage = [alternateImage retain];
        NS_EXTRA(NSSharingService, self)->_handler = [block copy];
    }
    return self;
}
#endif /* __BLOCKS__ */

- (void) dealloc {
    [NS_EXTRA(NSSharingService, self)->_title release];
    [NS_EXTRA(NSSharingService, self)->_image release];
    [NS_EXTRA(NSSharingService, self)->_alternateImage release];
    [NS_EXTRA(NSSharingService, self)->_menuItemTitle release];
    [NS_EXTRA(NSSharingService, self)->_handler release];
    NS_EXTRA_FREE(NSSharingService, self);
    [super dealloc];
}

- (NSString *) title {
    return NS_EXTRA(NSSharingService, self)->_title;
}

- (NSImage *) image {
    return NS_EXTRA(NSSharingService, self)->_image;
}

- (NSImage *) alternateImage {
    return NS_EXTRA(NSSharingService, self)->_alternateImage;
}

- (NSString *) menuItemTitle {
    return NS_EXTRA(NSSharingService, self)->_menuItemTitle;
}

- (void) setMenuItemTitle: (NSString *) title {
    [NS_EXTRA(NSSharingService, self)->_menuItemTitle release];
    NS_EXTRA(NSSharingService, self)->_menuItemTitle = [title copy];
}

- (id <NSSharingServiceDelegate>) delegate {
    return NS_EXTRA(NSSharingService, self)->_delegate;
}

- (void) setDelegate: (id <NSSharingServiceDelegate>) delegate {
    NS_EXTRA(NSSharingService, self)->_delegate = delegate;
}

// Only a service created with a handler can perform; the built-in services
// are not available.
- (BOOL) canPerformWithItems: (NSArray *) items {
    return NS_EXTRA(NSSharingService, self)->_handler != nil;
}

// The delegate hears willShareItems: before the handler runs and didShareItems:
// after it, for an empty array too. A handler cannot report a failure, so
// didFailToShareItems:error: is never sent. The calls are made before this
// returns: macOS 10.14.4 x86_64 and 26.7.3 x86_64 (tier 2) logged will, handler and
// did before -performWithItems: and the menu action that calls it returned.
- (void) performWithItems: (NSArray *) items {
#if __BLOCKS__
    void (^handler)(void) = NS_EXTRA(NSSharingService, self)->_handler;
    id <NSSharingServiceDelegate> delegate = NS_EXTRA(NSSharingService, self)->_delegate;

    if (handler == nil)
        return;
    // The handler or a delegate method may release the service or the delegate.
    [self retain];
    [delegate retain];
    if ([delegate respondsToSelector: @selector(sharingService:willShareItems:)])
        [delegate sharingService: self willShareItems: items];
    handler();
    if ([delegate respondsToSelector: @selector(sharingService:didShareItems:)])
        [delegate sharingService: self didShareItems: items];
    [delegate autorelease];
    [self autorelease];
#endif /* __BLOCKS__ */
}

- (NSString *) accountName {
    // Custom services have no system account or share result.
    return nil;
}

- (NSArray *) attachmentFileURLs {
    return nil;
}

- (NSString *) messageBody {
    return nil;
}

- (NSURL *) permanentLink {
    return nil;
}

- (NSArray *) recipients {
    return objc_getAssociatedObject(self, @selector(recipients));
}

- (void) setRecipients: (NSArray *) value {
    objc_setAssociatedObject(self, @selector(recipients), value, OBJC_ASSOCIATION_COPY_NONATOMIC);
}

- (NSString *) subject {
    return objc_getAssociatedObject(self, @selector(subject));
}

- (void) setSubject: (NSString *) value {
    objc_setAssociatedObject(self, @selector(subject), value, OBJC_ASSOCIATION_COPY_NONATOMIC);
}

@end

// One -showRelativeToRect:ofView:preferredEdge: waiting to be presented.
@interface _NSSharingPickerShow : NSObject {
@public
    NSUInteger generation;
    NSArray *services;
    NSView *view;
    NSRect rect;
    NSRectEdge preferredEdge;
}
@end

@implementation _NSSharingPickerShow
- (void) dealloc {
    [services release];
    [view release];
    [super dealloc];
}
@end

@implementation NSSharingServicePicker

- (instancetype) initWithItems: (NSArray *) items {
    if ((self = [super init])) {
        NS_EXTRA(NSSharingServicePicker, self)->_items = [items retain];
    }
    return self;
}

- (void) dealloc {
    objc_storeWeak((id *) &NS_EXTRA(NSSharingServicePicker, self)->_delegate, nil);
    [NS_EXTRA(NSSharingServicePicker, self)->_items release];
    NS_EXTRA_FREE(NSSharingServicePicker, self);
    [super dealloc];
}

// The delegate is a weak reference, as in the public interface.
- (id <NSSharingServicePickerDelegate>) delegate {
    return objc_loadWeak((id *) &NS_EXTRA(NSSharingServicePicker, self)->_delegate);
}

- (void) setDelegate: (id <NSSharingServicePickerDelegate>) delegate {
    objc_storeWeak((id *) &NS_EXTRA(NSSharingServicePicker, self)->_delegate, delegate);
}

// What the picker lists: the services proposed for the items, which the
// delegate may remove from, add to or reorder. Darling proposes none itself.
- (NSArray *) _servicesToList {
    NSArray *items = NS_EXTRA(NSSharingServicePicker, self)->_items;
    id <NSSharingServicePickerDelegate> delegate = [self delegate];
    NSArray *list = [NSSharingService sharingServicesForItems: items];

    if ([delegate respondsToSelector: @selector(sharingServicePicker:sharingServicesForItems:proposedSharingServices:)])
        list = [delegate sharingServicePicker: self sharingServicesForItems: items proposedSharingServices: list];
    return list != nil ? list : [NSArray array];
}

- (NSMenu *) _menuListing: (NSArray *) services {
    NSMenu *menu = [[[NSMenu alloc] initWithTitle: @"Share"] autorelease];
    NSUInteger index;

    for (index = 0; index < [services count]; index++) {
        NSSharingService *service = [services objectAtIndex: index];
        NSString *title = [service menuItemTitle] != nil ? [service menuItemTitle] : [service title];
        NSMenuItem *entry = [menu addItemWithTitle: title != nil ? title : @""
                                            action: @selector(_pickedFromMenu:)
                                     keyEquivalent: @""];

        [entry setTarget: self];
        [entry setRepresentedObject: service];
    }
    return menu;
}

// -menu is not in the public reference; it lists the services as the menu that
// older systems showed.
- (NSMenu *) menu {
    return [self _menuListing: [self _servicesToList]];
}

// The picker's delegate hears which service was picked, then supplies the
// service's own delegate, and only then does the service get the items.
// QUIRK: the order of the two delegate calls is not documented. Evidence:
// black-box observation (tier 2), choosing a delegate-supplied custom service
// through -menu and -[NSMenu performActionForItemAtIndex:] on macOS 10.14.4 x86_64
// and macOS 26.7.3 x86_64: didChooseSharingService:, delegateForSharingService:,
// willShareItems:, the handler, didShareItems:, in that order, on both systems.
// The real picker window could not be driven (no synthesized input was allowed),
// so the order for a pick made in it is inferred from the menu.
// Test: tests/appkit-sharing-service-picker.m (test_delegate_services_and_choice)
// The picker is kept alive across the calls because the delegate may release it
// from its callback.
- (void) _pickedFromMenu: (NSMenuItem *) entry {
    NSSharingService *picked = [entry representedObject];
    id <NSSharingServicePickerDelegate> delegate = [self delegate];
    NSArray *items = NS_EXTRA(NSSharingServicePicker, self)->_items;

    [self retain];
    if ([delegate respondsToSelector: @selector(sharingServicePicker:didChooseSharingService:)])
        [delegate sharingServicePicker: self didChooseSharingService: picked];
    if ([delegate respondsToSelector: @selector(sharingServicePicker:delegateForSharingService:)])
        [picked setDelegate: [delegate sharingServicePicker: self delegateForSharingService: picked]];
    [picked performWithItems: items];
    [self release];
}

// The pop-up location (the menu's top left corner, in the view's coordinates)
// that puts a menu of `size` beside `edge` of `rect`, touching it and centred
// on the middle of that edge. The edge is read as the screen sees it: maxY is the
// visually upper edge and minY the visually lower one, also in a flipped view.
// QUIRK: that reading is not documented. Evidence: macOS 26.7.3 x86_64 (tier 2),
// anchors with room on the named side: in an unflipped and in a flipped view the
// picker lay above the anchor for maxY and below it for minY, touching and centred
// ("minY flipped=1 ... dyBottom(win.minY-anchor.maxY)=0 dxMid=0", "maxY flipped=1
// ... dyTop(win.maxY-anchor.minY)=0 dxMid=0"), and the same for macOS 10.14.4
// x86_64, whose menu-based picker put a flipped view's minY edge below and maxY
// edge above the rectangle. 10.14.4 places the menu at the rectangle's left
// edge for every edge but maxY and moves it differently in an unflipped view
// (menu top 8 points above the rectangle's upper edge, or 44 points below its
// lower edge); that is not copied.
// Test: tests/appkit-sharing-service-picker.m (test_placement)
static NSPoint locationBesideEdge(NSRect rect, NSSize size, NSRectEdge edge, BOOL flipped) {
    NSPoint point;
    CGFloat visualTop;  // y of the menu's top edge, in the view's own y direction

    if (edge == NSMinXEdge)
        point.x = NSMinX(rect) - size.width;
    else if (edge == NSMaxXEdge)
        point.x = NSMaxX(rect);
    else
        point.x = NSMidX(rect) - size.width / 2;

    if (flipped) {
        // y grows downwards: the rect's visual top is minY, its visual bottom maxY.
        if (edge == NSMaxYEdge)
            visualTop = NSMinY(rect) - size.height;
        else if (edge == NSMinYEdge)
            visualTop = NSMaxY(rect);
        else
            visualTop = NSMidY(rect) - size.height / 2;
    } else {
        // y grows upwards: the rect's visual top is maxY, its visual bottom minY.
        if (edge == NSMaxYEdge)
            visualTop = NSMaxY(rect) + size.height;
        else if (edge == NSMinYEdge)
            visualTop = NSMinY(rect);
        else
            visualTop = NSMidY(rect) + size.height / 2;
    }
    point.y = visualTop;
    return point;
}

// YES while a picker's menu is being tracked; there is one picker up at a time.
static BOOL gPickerUp;

// Asks the delegate for the services now and pops the list up beside the named
// edge of the rectangle from a block on the main run loop, so this returns before the picker
// is on screen and does not wait for it to be dismissed.
// QUIRK: that return is not documented. Evidence: black-box observation on macOS
// 26.1 arm64 (tier 2): 15 of 15 cases returned after 122 to 291 ms with no
// window of the process on screen yet ("returned after 291.1 ms with 0
// window(s) already on screen", probe 643 case 0); macOS 26.7.3 x86_64 (tier 2)
// the same (first show returned before any picker window was on screen).
// macOS 10.14.4 x86_64 differs: its menu picker runs the menu inside the call.
// Test: tests/appkit-sharing-service-picker.m (test_show_returns_before_presenting)
// QUIRK: the placement is not documented. Evidence: macOS 26.1 arm64 (tier 2), 8
// of 8 edge cases with room on all sides: the picker window touches the named
// edge (gap 0) and is centred on the middle of that edge (offset 0, at most 0.5
// point), for two different window heights ("frame={{767,574},{266,288}} ...
// dx(left,mid,right)=(-103,0,103) dy(bottom,mid,top)=(30,159,288)" for maxY on an
// anchor {{870,544},{60,30}}); macOS 26.7.3 x86_64 (tier 2) the same for all four
// edges, in an unflipped and a flipped view. The probes had room on the named
// side: near a screen edge the pop-up moves the menu back onto the visible
// frame, which overrides this. Only that structure is copied, not the window size.
// The reading of the edge in a flipped view is described at locationBesideEdge.
// Test: tests/appkit-sharing-service-picker.m (test_placement)
// QUIRK: a second show before the first has presented replaces it: the delegate is
// asked in each call, and only the last show ends up on screen, also when the
// second show is on another picker, and the replaced picker's delegate is not told.
// Evidence: macOS 26.7.3 x86_64 (tier 2): two shows back to back on one picker and
// on two pickers, delegate asked twice, one window left, at the second anchor. (On
// that system the first window is briefly on screen before the second replaces it;
// that is not copied.)
// Test: tests/appkit-sharing-service-picker.m (test_second_show_replaces_the_first)
// QUIRK: a show made while the picker is up leaves the picker that is up as it is.
// The delegate is asked for the services in the call, and the new show then ends
// at once with didChooseSharingService: nil sent to its delegate, which is the
// picker's menu being dismissed without a choice. Evidence: macOS 10.14.4 x86_64
// (tier 2): second show from a timer while the first was up, on the same picker and
// on another one, "sharingServicesForItems ... ; didChooseSharingService(nil) ;
// second show returned" within 5 ms, the first window unchanged. macOS 26.7.3
// x86_64 differs (the picker that is up is replaced by the new one, the delegate
// is not asked again and receives no nil choice); the older behaviour is followed.
// Test: tests/appkit-sharing-service-picker.m (test_show_while_up_is_ignored)
// Darling's choice: with no services nothing is shown, whereas macOS 26.1 arm64
// (tier 2) still presents a window for an empty list from the delegate, a nil
// list (treated the same as empty), an empty items array and an item nothing can
// share, 4 of 4 cases ("empty items array, no delegate ... own windows=1 ;
// layer=101 size={266,123}", probe 643 case 5). What the window holds is not
// visible to the probe, so no empty window is invented here.
- (void) showRelativeToRect: (NSRect) rect ofView: (NSView *) view preferredEdge: (NSRectEdge) preferredEdge {
    NSArray *services = [self _servicesToList];
    NSUInteger generation = ++NS_EXTRA(NSSharingServicePicker, self)->_showGeneration;

    if ([services count] == 0)
        return;

    _NSSharingPickerShow *show = [[[_NSSharingPickerShow alloc] init] autorelease];
    show->generation = generation;
    show->services = [services retain];
    show->view = [view retain];
    show->rect = rect;
    show->preferredEdge = preferredEdge;

    // The block (or the delayed perform) keeps the picker, the view and the services alive
    // until it has run. Not dispatch_async to the main queue: the menu's tracking loop would
    // run nested in that block, and the main queue is not drained in a run loop nested in a
    // main-queue block, so every other main-queue block would wait until the picker closed.
    // On macOS the picker is an ordinary window and the application keeps running while it
    // is up.
#if __BLOCKS__
    CFRunLoopPerformBlock(CFRunLoopGetMain(), kCFRunLoopCommonModes, ^{
        [self _presentShow: show];
    });
    CFRunLoopWakeUp(CFRunLoopGetMain());
#else
    [self performSelectorOnMainThread: @selector(_presentShow:)
                           withObject: show
                        waitUntilDone: NO
                                modes: [NSArray arrayWithObject: NSRunLoopCommonModes]];
#endif /* __BLOCKS__ */
}

- (void) _presentShow: (_NSSharingPickerShow *) show {
    NSView *view = show->view;

    if (show->generation != NS_EXTRA(NSSharingServicePicker, self)->_showGeneration)
        return;
    // A picker is already up (this can run inside its tracking loop): a nested
    // pop-up would hide it from -close. The new show is dismissed without a choice.
    if (gPickerUp) {
        id <NSSharingServicePickerDelegate> delegate = [self delegate];

        if ([delegate respondsToSelector: @selector(sharingServicePicker:didChooseSharingService:)])
            [delegate sharingServicePicker: self didChooseSharingService: nil];
        return;
    }
    // The view left its window before the picker could be placed: nowhere to anchor it.
    if (view != nil && [view window] == nil)
        return;

    NSMenu *menu = [[self _menuListing: show->services] retain];
    NSPoint location = locationBesideEdge(show->rect, [menu size], show->preferredEdge, [view isFlipped]);

    NS_EXTRA(NSSharingServicePicker, self)->_presentedMenu = menu;
    gPickerUp = YES;
    BOOL chosen = [menu popUpMenuPositioningItem: nil atLocation: location inView: view];
    gPickerUp = NO;
    NS_EXTRA(NSSharingServicePicker, self)->_presentedMenu = nil;
    [menu release];

    // A picker dismissed without a choice says so with a nil service: the parameter is
    // optional in the public interface, and WebKit's WKShareSheet dismisses its sheet on nil.
    // GUESS: that -close does so too.
    id <NSSharingServicePickerDelegate> delegate = [self delegate];
    if (!chosen && [delegate respondsToSelector: @selector(sharingServicePicker:didChooseSharingService:)])
        [delegate sharingServicePicker: self didChooseSharingService: nil];
}

// Dismisses the picker if it is up; a show that has not presented yet does not
// present afterwards.
- (void) close {
    NS_EXTRA(NSSharingServicePicker, self)->_showGeneration++;
    [NS_EXTRA(NSSharingServicePicker, self)->_presentedMenu cancelTracking];
}

- (NSMenuItem *) standardShareMenuItem {
    NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle: @"Share" action: NULL
                                         keyEquivalent: @""] autorelease];
    NSMenu *menu = [self _menuListing: [self _servicesToList]];
    [item setRepresentedObject: self];
    [item setSubmenu: menu];
    [item setEnabled: [menu numberOfItems] != 0];
    return item;
}

@end

// Values observed on macOS 26.1 (black-box probe of the exported symbols).
NSString *const _NSQuickActionPresentationModeFinder = @"Finder";
NSString *const _NSQuickActionPresentationModeTouchBar = @"TouchBar";
NSString *const NSServicePresentationModeContextMenu = @"ContextMenu";
NSString *const NSServicePresentationModeFinderPreview = @"FinderPreview";
NSString *const NSServicePresentationModeServicesMenu = @"ServicesMenu";
NSString *const NSServicePresentationModeTouchBar = @"TouchBar";
NSString *const _NSSharingServiceNameCloudSharingInvitation = @"com.apple.CloudSharingUI.invite";
NSString *const NSSharingServiceNameExportVideoOnFlickr = @"com.apple.share.Video.upload-video-Flickr";
NSString *const NSSharingServiceNamePostVideoOnFacebook = @"com.apple.share.Video.upload-Facebook";
NSString *const NSSharingServiceOptionAlternateItemIdentifierKey = @"NSSharingServiceOptionAlternateItemIdentifierKey";
NSString *const NSSharingServiceParametersAccountNameKey = @"NSSharingServiceParametersAccountNameKey";
NSString *const NSSharingServiceParametersAttachmentURLsKey = @"NSSharingServiceParametersAttachmentURLsKey";
NSString *const NSSharingServiceParametersDefaultSubjectKey = @"NSSharingServiceParametersDefaultSubjectKey";
NSString *const NSSharingServiceParametersMenuItemCustomTitleKey = @"NSSharingServiceParametersMenuItemCustomTitleKey";
NSString *const NSSharingServiceParametersMenuItemIsAlternateKey = @"NSSharingServiceParametersMenuItemIsAlternateKey";
NSString *const NSSharingServiceParametersMenuItemKeyEquivalentKey = @"NSSharingServiceParametersMenuItemKeyEquivalentKey";
NSString *const NSSharingServiceParametersMenuItemKeyEquivalentModifierMaskKey = @"NSSharingServiceParametersMenuItemKeyEquivalentModifierMaskKey";
NSString *const NSSharingServiceParametersRecipientsKey = @"NSSharingServiceParametersRecipientsKey";
// Measured on macOS 26.7.3.
NSString *const NSSharingServiceMailExportFileKey = @"file";
NSString *const NSSharingServiceMailExportFileObjectsKey = @"fileObjects";
NSString *const NSSharingServiceMailExportFilesKey = @"files";
NSString *const NSSharingServiceMailExportImageObjectsKey = @"imageObjects";
NSString *const NSSharingServiceMailExportImagesKey = @"images";
NSString *const NSSharingServiceMailExportTextKey = @"text";
NSString *const NSSharingServiceMailExportTextObjectKey = @"textObject";
NSString *const NSSharingServiceMailExportURLObjectKey = @"URLObject";
NSString *const NSSharingServiceMailExportWebArchiveObjectKey = @"webArchiveObject";
