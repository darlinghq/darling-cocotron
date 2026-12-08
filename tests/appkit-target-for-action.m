/*
 * Copyright (C) 2026 Cristian Magherusan-Stanciu
 *
 * Licensed under the MIT license, the same as the rest of this project.
 */
// Regression tests for -[NSApplication targetForAction:to:from:],
// -[NSApplication targetForAction:], -[NSApplication sendAction:to:from:], and
// -[NSResponder supplementalTargetForAction:sender:] chain traversal.
// No window server required. No ARC.

#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures = 0;

#define CHECK(cond, ...) do { \
    if (!(cond)) { \
        fprintf(stderr, "FAIL %s:%d (%s): ", __func__, __LINE__, #cond); \
        fprintf(stderr, __VA_ARGS__); fprintf(stderr, "\n"); failures++; \
    } \
} while (0)

@protocol TestUnhandledSelector
@optional - (void) actUnhandled: (id) s;
@end

@interface ActionReceiver : NSObject { @public SEL _lastAction; id _lastSender; int _callCount; }
@end
@implementation ActionReceiver
- (void) record: (SEL) sel sender: (id) s { _lastAction = sel; _lastSender = s; _callCount++; }
#define RECV_ACT(name) - (void) name: (id) s { [self record: _cmd sender: s]; }
RECV_ACT(actFirstSupp) RECV_ACT(actFirstPrec) RECV_ACT(actMidSupp) RECV_ACT(actWinSupp)
RECV_ACT(actWinDelSupp) RECV_ACT(actWCSupp) RECV_ACT(actWinDocSupp) RECV_ACT(actAppSupp)
RECV_ACT(actAppNextSupp) RECV_ACT(actAppDelSupp) RECV_ACT(actCurDocSupp) RECV_ACT(actDocCtrlSupp)
RECV_ACT(actExplicitMiss)
#undef RECV_ACT
@end

@interface ProbeResponder : NSResponder {
  @public NSMutableSet *_directActions; NSMutableDictionary *_suppTargets;
  id _lastSuppSender, _lastDirectSender; SEL _lastDirectAction; int _suppCalls, _directCalls; BOOL _enablePrec, _suppReturnSelf;
}
- (void) addDirectAction: (SEL) action;
- (void) setSupplementalTarget: (id) target forAction: (SEL) action;
@end
@implementation ProbeResponder
- (instancetype) init {
    if ((self = [super init]) != nil) { _directActions = [NSMutableSet new]; _suppTargets = [NSMutableDictionary new]; }
    return self;
}
- (void) dealloc { [_directActions release]; [_suppTargets release]; [super dealloc]; }
- (BOOL) acceptsFirstResponder { return YES; }
- (void) addDirectAction: (SEL) a { if (a) [_directActions addObject: NSStringFromSelector(a)]; }
- (BOOL) respondsToSelector: (SEL) sel {
    if (sel == @selector(actChainPrec:)) return _enablePrec;
    if (sel == @selector(actWinNext:) || sel == @selector(actWCNext:) || sel == @selector(actAppNextDirect:) ||
        sel == @selector(actExplicitOnly:) || sel == @selector(actExplicitMiss:) || sel == @selector(actDeepEnd:))
        return [_directActions containsObject: NSStringFromSelector(sel)];
    return [super respondsToSelector: sel];
}
- (void) setSupplementalTarget: (id) t forAction: (SEL) a { if (t && a) [_suppTargets setObject: t forKey: NSStringFromSelector(a)]; }
- (id) supplementalTargetForAction: (SEL) a sender: (id) s {
    _suppCalls++; _lastSuppSender = s;
    if (_suppReturnSelf) return self;
    id t = a ? [_suppTargets objectForKey: NSStringFromSelector(a)] : nil;
    return t ?: [super supplementalTargetForAction: a sender: s];
}
- (void) actChainPrec: (id) s {}
#define DIRECT_ACT(name) - (void) name: (id) s { _lastDirectAction = _cmd; _lastDirectSender = s; _directCalls++; }
DIRECT_ACT(actWinNext) DIRECT_ACT(actWCNext) DIRECT_ACT(actAppNextDirect)
DIRECT_ACT(actExplicitOnly) DIRECT_ACT(actExplicitMiss) DIRECT_ACT(actDeepEnd)
#undef DIRECT_ACT
@end

@interface PrecedenceView : NSView { @public id _suppTarget, _lastSuppSender; BOOL _enablePrec; }
@end
@implementation PrecedenceView
- (BOOL) acceptsFirstResponder { return YES; }
- (BOOL) respondsToSelector: (SEL) sel { return sel == @selector(actChainPrec:) ? _enablePrec : [super respondsToSelector: sel]; }
- (id) supplementalTargetForAction: (SEL) a sender: (id) s {
    _lastSuppSender = s;
    if (a == @selector(actFirstSupp:) || a == @selector(actFirstPrec:)) return _suppTarget;
    return [super supplementalTargetForAction: a sender: s];
}
- (void) actChainPrec: (id) s {} - (void) actFirstDirect: (id) s {} - (void) actFirstPrec: (id) s {}
@end

@interface ProbeView : NSView { @public id _suppTarget; int _suppCalls; BOOL _enablePrec; }
@end
@implementation ProbeView
- (BOOL) respondsToSelector: (SEL) sel { return sel == @selector(actChainPrec:) ? _enablePrec : [super respondsToSelector: sel]; }
- (id) supplementalTargetForAction: (SEL) a sender: (id) s {
    _suppCalls++;
    if (a == @selector(actMidSupp:) || a == @selector(actFirstSupp:)) return _suppTarget;
    return [super supplementalTargetForAction: a sender: s];
}
- (void) actChainPrec: (id) s {}
@end

@interface ProbeWindow : NSWindow {
  @public id _suppTarget, _lastSuppSender; int _suppCallsForWindowAction; NSResponder *_overrideFirstResponder;
  BOOL _useOverrideFR, _enableWinDirect, _enableKeyVsMain, _enableMainOnly, _enablePrec;
}
@end
@implementation ProbeWindow
- (NSResponder *) firstResponder { return _useOverrideFR ? _overrideFirstResponder : [super firstResponder]; }
- (BOOL) respondsToSelector: (SEL) sel {
    if (sel == @selector(actWinDirect:) && !_enableWinDirect) return NO;
    if (sel == @selector(actKeyVsMain:) && !_enableKeyVsMain) return NO;
    if (sel == @selector(actMainOnly:) && !_enableMainOnly) return NO;
    if (sel == @selector(actChainPrec:) && !_enablePrec) return NO;
    return [super respondsToSelector: sel];
}
- (id) supplementalTargetForAction: (SEL) a sender: (id) s {
    _lastSuppSender = s;
    if (a == @selector(actWinSupp:)) { _suppCallsForWindowAction++; return _suppTarget; }
    return [super supplementalTargetForAction: a sender: s];
}
- (void) actWinDirect: (id) s {} - (void) actKeyVsMain: (id) s {} - (void) actMainOnly: (id) s {} - (void) actChainPrec: (id) s {}
@end

@interface ProbeWindowDelegate : NSObject <NSWindowDelegate> { @public id _suppTarget, _lastSuppSender; BOOL _enablePrec; }
@end
@implementation ProbeWindowDelegate
- (BOOL) respondsToSelector: (SEL) sel { return sel == @selector(actChainPrec:) ? _enablePrec : [super respondsToSelector: sel]; }
- (void) actWinDelDirect: (id) s {} - (void) actChainPrec: (id) s {}
- (id) supplementalTargetForAction: (SEL) a sender: (id) s { _lastSuppSender = s; return a == @selector(actWinDelSupp:) ? _suppTarget : nil; }
@end

@interface ProbeWindowController : NSWindowController { @public id _suppTarget, _lastSuppSender; int _suppCalls; BOOL _enablePrec; }
@end
@implementation ProbeWindowController
- (BOOL) respondsToSelector: (SEL) sel { return sel == @selector(actChainPrec:) ? _enablePrec : [super respondsToSelector: sel]; }
- (void) actWCDirect: (id) s {} - (void) actChainPrec: (id) s {}
- (id) supplementalTargetForAction: (SEL) a sender: (id) s {
    _lastSuppSender = s; _suppCalls++;
    return a == @selector(actWCSupp:) ? _suppTarget : [super supplementalTargetForAction: a sender: s];
}
@end

@interface ProbeDocument : NSDocument { @public id _suppTarget, _lastSuppSender; BOOL _asCurrentDoc, _enablePrec; }
@end
@implementation ProbeDocument
- (BOOL) respondsToSelector: (SEL) sel {
    if (sel == @selector(actWinDocDirect:) && _asCurrentDoc) return NO;
    if (sel == @selector(actCurDocDirect:) && !_asCurrentDoc) return NO;
    if (sel == @selector(actChainPrec:) && !_enablePrec) return NO;
    return [super respondsToSelector: sel];
}
- (void) actWinDocDirect: (id) s {} - (void) actCurDocDirect: (id) s {} - (void) actChainPrec: (id) s {}
- (id) supplementalTargetForAction: (SEL) a sender: (id) s {
    _lastSuppSender = s;
    if (!_asCurrentDoc && a == @selector(actWinDocSupp:)) return _suppTarget;
    if (_asCurrentDoc && a == @selector(actCurDocSupp:)) return _suppTarget;
    return nil;
}
@end

@interface ProbeAppDelegate : NSObject <NSApplicationDelegate> { @public id _suppTarget, _lastSuppSender; BOOL _enablePrec; }
@end
@implementation ProbeAppDelegate
- (BOOL) respondsToSelector: (SEL) sel { return sel == @selector(actChainPrec:) ? _enablePrec : [super respondsToSelector: sel]; }
- (void) actAppDelDirect: (id) s {} - (void) actExplicitMiss: (id) s {} - (void) actChainPrec: (id) s {}
- (id) supplementalTargetForAction: (SEL) a sender: (id) s { _lastSuppSender = s; return a == @selector(actAppDelSupp:) ? _suppTarget : nil; }
@end

@interface ProbeDocumentController : NSDocumentController {
  @public NSDocument *_overrideCurrentDocument; id _suppTarget, _lastSuppSender; BOOL _enablePrec;
}
@end
@implementation ProbeDocumentController
- (BOOL) respondsToSelector: (SEL) sel { return sel == @selector(actChainPrec:) ? _enablePrec : [super respondsToSelector: sel]; }
- (id) currentDocument { return _overrideCurrentDocument ?: [super currentDocument]; }
- (void) actDocCtrlDirect: (id) s {} - (void) actExplicitMiss: (id) s {} - (void) actChainPrec: (id) s {}
- (id) supplementalTargetForAction: (SEL) a sender: (id) s { _lastSuppSender = s; return a == @selector(actDocCtrlSupp:) ? _suppTarget : nil; }
@end

@interface ProbeApplication : NSApplication {
  @public NSWindow *_overrideKeyWindow, *_overrideMainWindow; id _suppTarget, _lastSuppSender; BOOL _enableCycleFallback, _enablePrec;
}
@end
@implementation ProbeApplication
- (NSWindow *) keyWindow { return _overrideKeyWindow; }
- (NSWindow *) mainWindow { return _overrideMainWindow; }
- (BOOL) respondsToSelector: (SEL) sel {
    if (sel == @selector(actCycleFallback:) && !_enableCycleFallback) return NO;
    if (sel == @selector(actChainPrec:) && !_enablePrec) return NO;
    return [super respondsToSelector: sel];
}
- (void) actAppDirect: (id) s {} - (void) actCycleFallback: (id) s {} - (void) actExplicitMiss: (id) s {} - (void) actChainPrec: (id) s {}
- (id) supplementalTargetForAction: (SEL) a sender: (id) s {
    _lastSuppSender = s;
    return a == @selector(actAppSupp:) ? _suppTarget : [super supplementalTargetForAction: a sender: s];
}
@end

static ProbeWindow *makeProbeWindow(void) {
    return [[ProbeWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 150)
                                          styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: YES];
}

int main(void) {
    @autoreleasepool {
        ProbeApplication *app = (ProbeApplication *)[ProbeApplication sharedApplication];
        ProbeDocumentController *docCtrl = (ProbeDocumentController *)[ProbeDocumentController sharedDocumentController];
        CHECK([app isKindOfClass: [ProbeApplication class]] && [docCtrl isKindOfClass: [ProbeDocumentController class]], "singletons");
        ProbeAppDelegate *appDel = [[ProbeAppDelegate alloc] init];
        [app setDelegate: appDel];
        id sender = [[[NSObject alloc] init] autorelease];

        // 1. NULL action handling
        ProbeResponder *explicitDirect = [[[ProbeResponder alloc] init] autorelease];
        [explicitDirect addDirectAction: @selector(actExplicitOnly:)];
        CHECK([app targetForAction: NULL] == nil && [app targetForAction: NULL to: nil from: sender] == nil &&
              [app targetForAction: NULL to: explicitDirect from: sender] == nil, "NULL targetForAction");
        CHECK(![app sendAction: NULL to: nil from: sender] && ![app sendAction: NULL to: explicitDirect from: sender], "NULL sendAction");

        // 2. target != nil (returned as is; no nextResponder, supplemental, or app fallback)
        ActionReceiver *missSupp = [[[ActionReceiver alloc] init] autorelease];
        ProbeResponder *explicitNext = [[[ProbeResponder alloc] init] autorelease];
        [explicitNext addDirectAction: @selector(actExplicitMiss:)];
        ProbeResponder *explicitTarget = [[[ProbeResponder alloc] init] autorelease];
        [explicitTarget addDirectAction: @selector(actExplicitOnly:)];
        [explicitTarget setNextResponder: explicitNext];
        [explicitTarget setSupplementalTarget: missSupp forAction: @selector(actExplicitMiss:)];
        appDel->_suppTarget = missSupp; docCtrl->_suppTarget = missSupp;
        CHECK([app targetForAction: @selector(actExplicitOnly:) to: explicitTarget from: sender] == explicitTarget, "explicit direct");
        CHECK([app sendAction: @selector(actExplicitOnly:) to: explicitTarget from: sender] &&
              explicitTarget->_directCalls == 1 && explicitTarget->_lastDirectSender == sender, "explicit sendAction");
        // QUIRK (black-box observation on macOS 26.7.3 and 10.14.4): an explicit target is returned as it is, even when
        // it does not implement the action, and its responder chain and supplemental targets are not consulted.
        CHECK([app targetForAction: @selector(actExplicitMiss:) to: explicitTarget from: sender] == explicitTarget &&
              explicitNext->_directCalls == 0 && missSupp->_callCount == 0, "explicit target is returned as is");

        // 3. keyWindow == nil && mainWindow == nil: NSApp, delegate, nextResponder, docController
        ActionReceiver *appSupp = [[[ActionReceiver alloc] init] autorelease], *appNextSupp = [[[ActionReceiver alloc] init] autorelease];
        ActionReceiver *appDelSupp = [[[ActionReceiver alloc] init] autorelease], *curDocSupp = [[[ActionReceiver alloc] init] autorelease];
        ActionReceiver *docCtrlSupp = [[[ActionReceiver alloc] init] autorelease];
        ProbeResponder *appNext1 = [[[ProbeResponder alloc] init] autorelease], *appNext2 = [[[ProbeResponder alloc] init] autorelease];
        [appNext2 addDirectAction: @selector(actAppNextDirect:)];
        [appNext1 setNextResponder: appNext2];
        [appNext1 setSupplementalTarget: appNextSupp forAction: @selector(actAppNextSupp:)];
        [app setNextResponder: appNext1];
        app->_suppTarget = appSupp; appDel->_suppTarget = appDelSupp; docCtrl->_suppTarget = docCtrlSupp;
        ProbeDocument *curDoc = [[[ProbeDocument alloc] init] autorelease];
        curDoc->_asCurrentDoc = YES; curDoc->_suppTarget = curDocSupp; docCtrl->_overrideCurrentDocument = curDoc;

        CHECK([app targetForAction: @selector(actAppDirect:) to: nil from: sender] == app, "NSApp direct");
        CHECK([app targetForAction: @selector(actAppSupp:) to: nil from: sender] == appSupp && app->_lastSuppSender == sender, "NSApp supp");
        CHECK([app targetForAction: @selector(actAppSupp:) to: nil from: nil] == appSupp && app->_lastSuppSender == nil, "sender == nil");
        CHECK([app targetForAction: @selector(actAppNextSupp:) to: nil from: sender] == appNextSupp && appNext1->_lastSuppSender == sender, "NSApp next supp");
        CHECK([app targetForAction: @selector(actAppNextDirect:) to: nil from: sender] == appNext2, "NSApp next direct");
        CHECK([app targetForAction: @selector(actAppDelDirect:) to: nil from: sender] == appDel, "NSApp delegate direct");
        CHECK([app targetForAction: @selector(actUnhandled:) to: nil from: sender] == nil, "unhandled nil");
        CHECK([app sendAction: @selector(actAppSupp:) to: nil from: sender] && appSupp->_callCount == 1 && appSupp->_lastSender == sender, "send NSApp supp");
        CHECK([app sendAction: @selector(actAppNextSupp:) to: nil from: sender] && appNextSupp->_callCount == 1 && appNextSupp->_lastSender == sender, "send NSApp next supp");
        CHECK([app sendAction: @selector(actAppNextDirect:) to: nil from: sender] && appNext2->_directCalls == 1 && appNext2->_lastDirectSender == sender, "send NSApp next direct");

        // 4. Key window chain + full 13-level cross-level precedence + window.delegate == windowController
        ProbeWindow *keyWin = makeProbeWindow(), *mainWin = makeProbeWindow();
        ProbeWindowDelegate *keyDel = [[[ProbeWindowDelegate alloc] init] autorelease];
        ProbeWindowController *keyWC = [[[ProbeWindowController alloc] initWithWindow: keyWin] autorelease];
        ProbeResponder *wcNext = [[[ProbeResponder alloc] init] autorelease];
        [wcNext addDirectAction: @selector(actWCNext:)]; [keyWC setNextResponder: wcNext];
        ProbeDocument *winDoc = [[[ProbeDocument alloc] init] autorelease];
        [keyWC setDocument: winDoc]; [keyWin setDelegate: keyDel];

        ActionReceiver *firstSupp = [[[ActionReceiver alloc] init] autorelease], *midSupp = [[[ActionReceiver alloc] init] autorelease];
        ActionReceiver *winSupp = [[[ActionReceiver alloc] init] autorelease], *winDelSupp = [[[ActionReceiver alloc] init] autorelease];
        ActionReceiver *wcSupp = [[[ActionReceiver alloc] init] autorelease], *winDocSupp = [[[ActionReceiver alloc] init] autorelease];

        PrecedenceView *firstView = [[[PrecedenceView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
        firstView->_suppTarget = firstSupp;
        ProbeView *midView = [[[ProbeView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        midView->_suppTarget = midSupp;
        [midView addSubview: firstView]; [[keyWin contentView] addSubview: midView];
        CHECK([keyWin makeFirstResponder: firstView], "makeFirstResponder");
        ProbeResponder *winNext = [[[ProbeResponder alloc] init] autorelease];
        [winNext addDirectAction: @selector(actWinNext:)]; [keyWin setNextResponder: winNext];

        keyWin->_suppTarget = winSupp; keyWin->_enableWinDirect = YES; keyWin->_enableKeyVsMain = YES;
        keyDel->_suppTarget = winDelSupp; keyWC->_suppTarget = wcSupp; winDoc->_suppTarget = winDocSupp;
        mainWin->_enableKeyVsMain = YES; mainWin->_enableMainOnly = YES;
        app->_overrideKeyWindow = keyWin; app->_overrideMainWindow = mainWin;

        firstView->_enablePrec = midView->_enablePrec = keyWin->_enablePrec = winNext->_enablePrec = YES;
        // QUIRK (black-box observation on macOS 26.7.3 and 10.14.4): after the window the search visits the window
        // controller, then the window's delegate, then the controller's document.
        keyDel->_enablePrec = keyWC->_enablePrec = winDoc->_enablePrec = mainWin->_enablePrec = YES;
        app->_enablePrec = appNext1->_enablePrec = appDel->_enablePrec = curDoc->_enablePrec = docCtrl->_enablePrec = YES;
        CHECK([app targetForAction: @selector(actChainPrec:) to: nil from: sender] == firstView, "prec 1");
        firstView->_enablePrec = NO; CHECK([app targetForAction: @selector(actChainPrec:) to: nil from: sender] == midView, "prec 2");
        midView->_enablePrec = NO;   CHECK([app targetForAction: @selector(actChainPrec:) to: nil from: sender] == keyWin, "prec 3");
        keyWin->_enablePrec = NO;    CHECK([app targetForAction: @selector(actChainPrec:) to: nil from: sender] == winNext, "prec 4");
        winNext->_enablePrec = NO;   CHECK([app targetForAction: @selector(actChainPrec:) to: nil from: sender] == keyDel, "prec 5");
        keyDel->_enablePrec = NO;    CHECK([app targetForAction: @selector(actChainPrec:) to: nil from: sender] == keyWC, "prec 6");
        keyWC->_enablePrec = NO;     CHECK([app targetForAction: @selector(actChainPrec:) to: nil from: sender] == winDoc, "prec 7");
        winDoc->_enablePrec = NO;    CHECK([app targetForAction: @selector(actChainPrec:) to: nil from: sender] == mainWin, "prec 8");
        mainWin->_enablePrec = NO;   CHECK([app targetForAction: @selector(actChainPrec:) to: nil from: sender] == app, "prec 9");
        app->_enablePrec = NO;       CHECK([app targetForAction: @selector(actChainPrec:) to: nil from: sender] == appDel, "prec 10");
        appDel->_enablePrec = NO;    CHECK([app targetForAction: @selector(actChainPrec:) to: nil from: sender] == appNext1, "prec 11");
        // The document controller's current document (here one without a window) is not asked on its own (black-box
        // observation on macOS 26.7.3 and 10.14.4, x86_64).
        appNext1->_enablePrec = NO;  CHECK([app targetForAction: @selector(actChainPrec:) to: nil from: sender] == docCtrl, "prec 12 document controller, not the current document");
        curDoc->_enablePrec = NO;
        // The documents, the delegates and the controllers outside the responder chain are asked for the action itself;
        // their supplemental targets are not consulted.
        CHECK([app targetForAction: @selector(actWinDelSupp:) to: nil from: sender] == nil &&
              [app targetForAction: @selector(actWCSupp:) to: nil from: sender] == nil &&
              [app targetForAction: @selector(actWinDocSupp:) to: nil from: sender] == nil &&
              [app targetForAction: @selector(actAppDelSupp:) to: nil from: sender] == nil &&
              [app targetForAction: @selector(actCurDocSupp:) to: nil from: sender] == nil &&
              [app targetForAction: @selector(actDocCtrlSupp:) to: nil from: sender] == nil, "no supplemental targets below the responders");
        CHECK([app targetForAction: @selector(actCurDocDirect:) to: nil from: sender] == nil &&
              [app targetForAction: @selector(actDocCtrlDirect:) to: nil from: sender] == docCtrl, "document controller direct, current document not asked");
        docCtrl->_enablePrec = NO; docCtrl->_overrideCurrentDocument = nil;

        midView->_suppCalls = 0; keyWin->_suppCallsForWindowAction = 0;
        CHECK([app targetForAction: @selector(actFirstPrec:) to: nil from: sender] == firstView, "direct beats supp");
        CHECK([app targetForAction: @selector(actFirstDirect:) to: nil from: sender] == firstView, "first direct");
        CHECK([app targetForAction: @selector(actFirstSupp:) to: nil from: sender] == firstSupp && midView->_suppCalls == 0, "earlier supp beats later");
        CHECK([app targetForAction: @selector(actMidSupp:) to: nil from: sender] == midSupp, "mid supp");
        CHECK([app targetForAction: @selector(actWinDirect:) to: nil from: sender] == keyWin, "win direct");
        CHECK([app targetForAction: @selector(actWinSupp:) to: nil from: sender] == winSupp && keyWin->_suppCallsForWindowAction == 1, "win supp once");
        CHECK([app targetForAction: @selector(actWinNext:) to: nil from: sender] == winNext, "win nextResponder");
        CHECK([app targetForAction: @selector(actWinDelDirect:) to: nil from: sender] == keyDel, "winDel direct");
        CHECK([app targetForAction: @selector(actWCDirect:) to: nil from: sender] == keyWC, "wc direct");
        CHECK([app targetForAction: @selector(actWinDocDirect:) to: nil from: sender] == winDoc, "winDoc direct");
        CHECK([app targetForAction: @selector(actKeyVsMain:) to: nil from: sender] == keyWin, "key beats main");
        CHECK([app targetForAction: @selector(actMainOnly:) to: nil from: sender] == mainWin && [app targetForAction: @selector(actMainOnly:)] == mainWin, "main & 1-arg");
        CHECK([app sendAction: @selector(actFirstSupp:) to: nil from: sender] && firstSupp->_callCount == 1 && firstSupp->_lastSender == sender, "send first supp");


        // 4b. The main window is searched like the key window when it is another window, or when there is no key window:
        // its first responder chain, then the window, its controller, its delegate and the controller's document.
        {
            ProbeWindow *kw2 = makeProbeWindow(), *mw2 = makeProbeWindow();
            ProbeWindowDelegate *mDel = [[[ProbeWindowDelegate alloc] init] autorelease];
            ProbeWindowController *mWC = [[[ProbeWindowController alloc] initWithWindow: mw2] autorelease];
            ProbeDocument *mDoc = [[[ProbeDocument alloc] init] autorelease];
            [mWC setDocument: mDoc]; [mw2 setDelegate: mDel];
            PrecedenceView *mFirst = [[[PrecedenceView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
            [[mw2 contentView] addSubview: mFirst];
            CHECK([mw2 makeFirstResponder: mFirst], "main window first responder");
            mFirst->_enablePrec = mw2->_enablePrec = mWC->_enablePrec = mDel->_enablePrec = mDoc->_enablePrec = YES;
            app->_enablePrec = appDel->_enablePrec = docCtrl->_enablePrec = YES;
            ActionReceiver *mSupp = [[[ActionReceiver alloc] init] autorelease];
            mWC->_suppTarget = mSupp;
            for (int mode = 0; mode < 3; mode++) {
                // 0: another window is key, 1: no key window, 2: the main window is the key window
                app->_overrideKeyWindow = mode == 0 ? kw2 : mode == 1 ? nil : mw2;
                app->_overrideMainWindow = mw2;
                mFirst->_enablePrec = mw2->_enablePrec = mWC->_enablePrec = mDel->_enablePrec = mDoc->_enablePrec = YES;
                // the window controller is in the main window's chain, where its supplemental target is consulted like any
                // responder's (black-box observation on macOS 26.7.3 and 10.14.4, x86_64)
                CHECK([app targetForAction: @selector(actWCSupp:) to: nil from: sender] == mSupp, "main %d supplemental target of the controller in the chain", mode);
                CHECK([app targetForAction: @selector(actChainPrec:) to: nil from: sender] == mFirst, "main %d first responder", mode);
                mFirst->_enablePrec = NO;
                CHECK([app targetForAction: @selector(actChainPrec:) to: nil from: sender] == mw2, "main %d window", mode);
                mw2->_enablePrec = NO;
                CHECK([app targetForAction: @selector(actChainPrec:) to: nil from: sender] == mWC, "main %d window controller", mode);
                mWC->_enablePrec = NO;
                CHECK([app targetForAction: @selector(actChainPrec:) to: nil from: sender] == mDel, "main %d delegate", mode);
                mDel->_enablePrec = NO;
                CHECK([app targetForAction: @selector(actChainPrec:) to: nil from: sender] == mDoc, "main %d document", mode);
                mDoc->_enablePrec = NO;
                CHECK([app targetForAction: @selector(actChainPrec:) to: nil from: sender] == app, "main %d application", mode);
            }
            // the key window is searched before the main window
            app->_overrideKeyWindow = kw2; kw2->_enablePrec = YES; mFirst->_enablePrec = YES;
            CHECK([app targetForAction: @selector(actChainPrec:) to: nil from: sender] == kw2, "key window before main window");
            kw2->_enablePrec = NO; mFirst->_enablePrec = NO;
            app->_enablePrec = appDel->_enablePrec = docCtrl->_enablePrec = NO;
            app->_overrideKeyWindow = keyWin; app->_overrideMainWindow = mainWin;
            [mw2 setDelegate: nil]; [mWC setWindow: nil]; [mWC setDocument: nil];
            [kw2 release]; [mw2 release];
        }

        // 5. Broken/nil firstResponder, non-responding supp / supp == self, deep chain (>260), and cycles
        ProbeResponder *badSupp = [[[ProbeResponder alloc] init] autorelease], *badSuppNext = [[[ProbeResponder alloc] init] autorelease];
        [badSupp setSupplementalTarget: [[[NSObject alloc] init] autorelease] forAction: @selector(actWinNext:)];
        [badSupp setNextResponder: badSuppNext]; [badSuppNext addDirectAction: @selector(actWinNext:)];
        keyWin->_overrideFirstResponder = badSupp; keyWin->_useOverrideFR = YES;
        // QUIRK (black-box observation on macOS 26.7.3 and 10.14.4): a supplemental target that does not implement the
        // action (the responder itself included) raises NSInternalInconsistencyException.
        NSString *raised = nil;
        @try { [app targetForAction: @selector(actWinNext:) to: nil from: sender]; }
        @catch (NSException *e) { raised = [e name]; }
        CHECK([raised isEqualToString: NSInternalInconsistencyException], "non-responding supp raises");
        badSupp->_suppReturnSelf = YES; raised = nil;
        @try { [app targetForAction: @selector(actWinNext:) to: nil from: sender]; }
        @catch (NSException *e) { raised = [e name]; }
        CHECK([raised isEqualToString: NSInternalInconsistencyException], "supp == self raises");
        badSupp->_suppReturnSelf = NO;

        ProbeResponder *detachedFR = [[[ProbeResponder alloc] init] autorelease];
        keyWin->_overrideFirstResponder = detachedFR;
        CHECK([app targetForAction: @selector(actWinDirect:) to: nil from: sender] == keyWin &&
              [app targetForAction: @selector(actWinSupp:) to: nil from: sender] == winSupp &&
              [app targetForAction: @selector(actWinNext:) to: nil from: sender] == winNext, "detached FR reaches window");
        keyWin->_overrideFirstResponder = nil;
        CHECK([app targetForAction: @selector(actWinDirect:) to: nil from: sender] == keyWin, "nil FR reaches window");

        NSMutableArray *deepNodes = [NSMutableArray array];
        for (int i = 0; i < 270; i++) {
            ProbeResponder *n = [[[ProbeResponder alloc] init] autorelease];
            if (i > 0) [[deepNodes objectAtIndex: i - 1] setNextResponder: n];
            [deepNodes addObject: n];
        }
        [[deepNodes lastObject] addDirectAction: @selector(actDeepEnd:)];
        keyWin->_overrideFirstResponder = [deepNodes objectAtIndex: 0];
        CHECK([app targetForAction: @selector(actDeepEnd:) to: nil from: sender] == [deepNodes lastObject], "deep chain >260");
        for (ProbeResponder *n in deepNodes) [n setNextResponder: nil];

        ProbeResponder *selfCycle = [[[ProbeResponder alloc] init] autorelease];
        [selfCycle setNextResponder: selfCycle];
        keyWin->_overrideFirstResponder = selfCycle; app->_enableCycleFallback = YES;
        CHECK([app targetForAction: @selector(actUnhandled:) to: nil from: sender] == nil && selfCycle->_suppCalls == 1, "self-cycle once");
        CHECK([app targetForAction: @selector(actCycleFallback:) to: nil from: sender] == app, "self-cycle fallback");

        ProbeResponder *cycA = [[[ProbeResponder alloc] init] autorelease], *cycB = [[[ProbeResponder alloc] init] autorelease];
        [cycA setNextResponder: cycB]; [cycB setNextResponder: cycA];
        keyWin->_overrideFirstResponder = cycA;
        CHECK([app targetForAction: @selector(actUnhandled:) to: nil from: sender] == nil && cycA->_suppCalls == 1 && cycB->_suppCalls == 1, "2-node cycle once");
        CHECK([app targetForAction: @selector(actWinDelDirect:) to: nil from: sender] == keyDel &&
              [app targetForAction: @selector(actCycleFallback:) to: nil from: sender] == app, "2-node cycle fallback");

        [selfCycle setNextResponder: nil]; [cycA setNextResponder: nil]; [cycB setNextResponder: nil];
        keyWin->_useOverrideFR = NO; keyWin->_overrideFirstResponder = nil;
        app->_overrideKeyWindow = nil; app->_overrideMainWindow = nil;
        app->_suppTarget = nil; app->_lastSuppSender = nil; docCtrl->_suppTarget = nil; docCtrl->_lastSuppSender = nil;
        [keyWin setNextResponder: nil]; [keyWin setDelegate: nil]; [keyWin setWindowController: nil];
        [keyWC setNextResponder: nil]; [keyWC setDocument: nil]; [app setNextResponder: nil]; [app setDelegate: nil];
        [keyWin release]; [mainWin release]; [appDel release];
    }
    printf(failures == 0 ? "PASS: NSApplication targetForAction:to:from:\n" : "FAIL: %d failure(s)\n", failures);
    return failures != 0;
}
