/* Copyright (c) 2008 Johannes Fortmann

 Permission is hereby granted, free of charge, to any person obtaining a copy of
 this software and associated documentation files (the "Software"), to deal in
 the Software without restriction, including without limitation the rights to
 use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
 of the Software, and to permit persons to whom the Software is furnished to do
 so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in all
 copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
 SOFTWARE. */

#import <AppKit/NSApplication.h>
#import <AppKit/NSMenuWindow.h>
#import <AppKit/NSPanel.h>
#import <AppKit/NSPopUpWindow.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSWindow.h>
#import <Foundation/NSBundle.h>
#import <Foundation/NSException.h>
#import <Foundation/NSMutableData.h>
#import <Foundation/NSProcessInfo.h>
#import <Onyx2D/O2BitmapContext.h>
#import <Onyx2D/O2Context_builtin_FT.h>
#import <Onyx2D/O2ImageSource.h>
#import <Onyx2D/O2Surface.h>
#import <QuartzCore/CAWindowOpenGLContext.h>

#import "X11Display.h"
#import "X11SubWindow.h"
#import "X11Window.h"
#import <X11/Xatom.h>
#import <X11/Xutil.h>
#include <float.h>
#include "X11SizeHints.h"

// Input method composition. Input methods such as IBus with Unikey keep
// what is being typed as preedit text until a word is complete; with no
// preedit display ("XIMPreeditNothing") nothing showed while typing. The
// input context asks for on-the-spot preedit when the input method supports
// it and shows the preedit as marked text in the key window's first
// responder (NSTextInputClient), which the committed text then replaces.
static NSString *X11WindowStringFromXIMText(XIMText *text) {
    if (text == NULL || text->length == 0)
        return @"";
    if (text->encoding_is_wchar) {
        const wchar_t *wide = text->string.wide_char;
        if (wide == NULL)
            return @"";
        NSMutableString *result = [NSMutableString string];
        for (unsigned short index = 0; index < text->length && wide[index] != 0; index++) {
            uint32_t code = (uint32_t) wide[index];
            if (code >= 0x10000) {
                unichar pair[2] = { (unichar) (0xD800 + ((code - 0x10000) >> 10)),
                                    (unichar) (0xDC00 + ((code - 0x10000) & 0x3FF)) };
                [result appendString: [NSString stringWithCharacters: pair length: 2]];
            } else {
                unichar single = (unichar) code;
                [result appendString: [NSString stringWithCharacters: &single length: 1]];
            }
        }
        return result;
    }
    if (text->string.multi_byte == NULL)
        return @"";
    NSString *result = [NSString stringWithUTF8String: text->string.multi_byte];
    if (result == nil)
        result = [NSString stringWithCString: text->string.multi_byte
                                    encoding: NSISOLatin1StringEncoding];
    return result != nil ? result : @"";
}

static int X11WindowPreeditStart(XIC ic, XPointer client, XPointer call) {
    [(X11Window *) client _preeditStart];
    return -1; // no length limit
}

static void X11WindowPreeditDone(XIC ic, XPointer client, XPointer call) {
    [(X11Window *) client _preeditDone];
}

static void X11WindowPreeditDraw(XIC ic, XPointer client, XPointer callData) {
    XIMPreeditDrawCallbackStruct *call = (XIMPreeditDrawCallbackStruct *) callData;
    [(X11Window *) client _preeditReplaceFrom: call->chg_first
                                       length: call->chg_length
                                     withText: X11WindowStringFromXIMText(call->text)
                                        caret: call->caret];
}

static void X11WindowPreeditCaret(XIC ic, XPointer client, XPointer callData) {
    XIMPreeditCaretCallbackStruct *call = (XIMPreeditCaretCallbackStruct *) callData;
    call->position = (int) [(X11Window *) client _preeditMoveCaret: call->direction
                                                          position: call->position];
}

@implementation X11Window

- (XIC) _createInputContextWithIM: (XIM) xim {
    XIC xic = NULL;
    XIMStyles *styles = NULL;
    BOOL onTheSpot = NO;

    if (xim == NULL)
        return NULL;
    if (XGetIMValues(xim, XNQueryInputStyle, &styles, NULL) == NULL && styles != NULL) {
        for (unsigned short index = 0; index < styles->count_styles; index++) {
            if (styles->supported_styles[index] == (XIMPreeditCallbacks | XIMStatusNothing))
                onTheSpot = YES;
        }
        XFree(styles);
    }

    if (onTheSpot) {
        _preeditCallbacks[0].client_data = (XPointer) self;
        _preeditCallbacks[0].callback = (XIMProc) X11WindowPreeditStart;
        _preeditCallbacks[1].client_data = (XPointer) self;
        _preeditCallbacks[1].callback = (XIMProc) X11WindowPreeditDone;
        _preeditCallbacks[2].client_data = (XPointer) self;
        _preeditCallbacks[2].callback = (XIMProc) X11WindowPreeditDraw;
        _preeditCallbacks[3].client_data = (XPointer) self;
        _preeditCallbacks[3].callback = (XIMProc) X11WindowPreeditCaret;
        XVaNestedList preedit = XVaCreateNestedList(0,
                XNPreeditStartCallback, &_preeditCallbacks[0],
                XNPreeditDoneCallback, &_preeditCallbacks[1],
                XNPreeditDrawCallback, &_preeditCallbacks[2],
                XNPreeditCaretCallback, &_preeditCallbacks[3], NULL);
        xic = XCreateIC(xim,
                XNInputStyle, XIMPreeditCallbacks | XIMStatusNothing,
                XNClientWindow, _window,
                XNFocusWindow, _window,
                XNPreeditAttributes, preedit,
                NULL);
        XFree(preedit);
    }

    if (xic == NULL) {
        xic = XCreateIC(xim,
                XNInputStyle, XIMPreeditNothing | XIMStatusNothing,
                XNClientWindow, _window,
                XNFocusWindow, _window,
                NULL);
    }

    static BOOL logged = NO;
    if (!logged) {
        logged = YES;
        NSLog(@"X11: input method %s, %s", XLocaleOfIM(xim),
              onTheSpot && xic != NULL ? "preedit shown in the text (on-the-spot)" : "no preedit display");
    }
    return xic;
}

- (id) _preeditClient {
    id client = [[NSApp keyWindow] firstResponder];
    if (client == nil)
        client = [_delegate firstResponder];
    if (![client respondsToSelector: @selector(setMarkedText:selectedRange:replacementRange:)])
        return nil;
    return client;
}

- (void) _showPreedit {
    id client = [self _preeditClient];
    NSString *string = _preeditString != nil ? [[_preeditString copy] autorelease] : @"";

    if (client == nil)
        return;
    if ([string length] == 0) {
        if ([client hasMarkedText]) {
            [client setMarkedText: @""
                    selectedRange: NSMakeRange(0, 0)
                 replacementRange: NSMakeRange(NSNotFound, 0)];
            [client unmarkText];
        }
        return;
    }
    [client setMarkedText: string
            selectedRange: NSMakeRange(_preeditCaret, 0)
         replacementRange: NSMakeRange(NSNotFound, 0)];
}

- (void) _preeditStart {
    [_preeditString release];
    _preeditString = [[NSMutableString alloc] init];
    _preeditCaret = 0;
}

- (void) _preeditDone {
    [_preeditString release];
    _preeditString = nil;
    _preeditCaret = 0;
    [self _showPreedit];
}

- (void) _preeditReplaceFrom: (int) first
                      length: (int) length
                    withText: (NSString *) text
                       caret: (int) caret
{
    if (_preeditString == nil)
        _preeditString = [[NSMutableString alloc] init];

    NSUInteger total = [_preeditString length];
    NSUInteger start = first < 0 ? 0 : MIN((NSUInteger) first, total);
    NSUInteger count = length < 0 ? 0 : MIN((NSUInteger) length, total - start);

    [_preeditString replaceCharactersInRange: NSMakeRange(start, count)
                                  withString: text != nil ? text : @""];
    _preeditCaret = caret < 0 ? 0 : MIN((NSUInteger) caret, [_preeditString length]);
    [self _showPreedit];
}

- (NSUInteger) _preeditMoveCaret: (XIMCaretDirection) direction position: (int) position {
    NSUInteger length = [_preeditString length];

    switch (direction) {
    case XIMForwardChar:
        if (_preeditCaret < length)
            _preeditCaret++;
        break;
    case XIMBackwardChar:
        if (_preeditCaret > 0)
            _preeditCaret--;
        break;
    case XIMLineStart:
        _preeditCaret = 0;
        break;
    case XIMLineEnd:
        _preeditCaret = length;
        break;
    case XIMAbsolutePosition:
        _preeditCaret = position < 0 ? 0 : MIN((NSUInteger) position, length);
        break;
    default:
        break;
    }
    [self _showPreedit];
    return _preeditCaret;
}

+ (Visual *) visual {
    static Visual *ret = NULL;

    if (!ret) {
        int visuals_matched, i;
        XVisualInfo match = {0};
        Display *dpy = [(X11Display *) [NSDisplay currentDisplay] display];

        XVisualInfo *info = XGetVisualInfo(dpy, 0, &match, &visuals_matched);

        for (i = 0; i < visuals_matched; i++) {
            if (info[i].depth == 32 && (info[i].red_mask == 0xff0000 &&
                                        info[i].green_mask == 0x00ff00 &&
                                        info[i].blue_mask == 0x0000ff)) {
                ret = info[i].visual;
            }
        }
        XFree(info);
        if (!ret)
            ret = DefaultVisual(dpy, DefaultScreen(dpy));
    }

    return ret;
}

static NSData *makeWindowIcon() {
    static NSMutableData *res;

    if (res != nil)
        return res;

    // Figure out the path.
    NSBundle *bundle = [NSBundle mainBundle];
    NSString *name = [bundle objectForInfoDictionaryKey: @"CFBundleIconFile"];
    if (name == nil || [name length] == 0)
        return nil;
    NSString *path = [bundle pathForImageResource: name];
    if (path == nil) {
        NSLog(@"Cannot find an icon file named %@", name);
        return nil;
    }
    NSURL *url = [NSURL fileURLWithPath: path];

    O2ImageSource *imageSource = [O2ImageSource newImageSourceWithURL: url
                                                              options: nil];
    if (imageSource == nil) {
        NSLog(@"Cannot parse the icon");
        return nil;
    }

    res = [[NSMutableData alloc] initWithCapacity: 32 * 32 * 4 + 2];
    O2ColorSpace *colorSpace = O2ColorSpaceCreateDeviceRGB();

    // Go over the images, turning them into the required format
    // and appending them to res.
    for (NSUInteger i = 0; i < [imageSource count]; i++) {

        O2Image *image = [imageSource createImageAtIndex: i options: nil];
        NSUInteger width = O2ImageGetWidth(image);
        NSUInteger height = O2ImageGetHeight(image);

        // Render the image in ARGB.
        O2BitmapContext *context = (O2BitmapContext *) O2BitmapContextCreate(
                NULL, width, height, 8, width * 4, colorSpace,
                kO2ImageAlphaPremultipliedFirst | kO2BitmapByteOrder32Host);

        [context drawImage: image inRect: O2RectMake(0, 0, width, height)];
        int *imageData = O2BitmapContextGetData(context);

        // Convert to the format accepted by Xlib.
        NSMutableData *data =
                [NSMutableData dataWithLength: width * height * sizeof(long)];
        long *dataPtr = (long *) [data mutableBytes];
        int count = width * height;
        for (int i = 0; i < count; i++) {
            dataPtr[i] = imageData[i];
        }

        struct {
            long w, h;
        } size = {width, height};
        [res appendBytes: &size length: sizeof(size)];
        [res appendData: data];

        [context release];
        [image release];
    }

    [colorSpace release];
    [imageSource release];

    return res;
}

- (void) setWindowIcon {

    NSData *data = makeWindowIcon();

    if (data == nil)
        return;

    XChangeProperty(
            _display, _window, XInternAtom(_display, "_NET_WM_ICON", False),
            XInternAtom(_display, "CARDINAL", False), 32, PropModeReplace,
            [data bytes], [data length] / sizeof(long));
}

- (instancetype) initWithDelegate: (NSWindow *) delegate {
    _delegate = delegate;
    _level = [delegate level];
    _styleMask = [delegate styleMask];
    _backingType = (CGSBackingStoreType)[delegate backingType];
    _deviceDictionary = [NSMutableDictionary new];

    X11Display* x11disp = (X11Display *) [NSDisplay currentDisplay];
    _display = [x11disp display];

    _frame = [self transformFrame: [delegate frame]];
    BOOL isPanel = [delegate isKindOfClass: [NSPanel class]];
    if (isPanel && _styleMask & NSDocModalWindowMask)
        _styleMask = NSBorderlessWindowMask;
    // TODO: get rid of these glX calls
    GLint att[] = {GLX_RGBA,
                   GLX_DOUBLEBUFFER,
                   GLX_RED_SIZE,
                   4,
                   GLX_GREEN_SIZE,
                   4,
                   GLX_BLUE_SIZE,
                   4,
                   GLX_DEPTH_SIZE,
                   4,
                   None};

    int screen = DefaultScreen(_display);

    if ((_visualInfo = glXChooseVisual(_display, screen, att)) == NULL) {
        NSLog(@"glXChooseVisual failed at %s %d", __FILE__, __LINE__);
    }

    Colormap cmap =
            XCreateColormap(_display, RootWindow(_display, _visualInfo->screen),
                            _visualInfo->visual, AllocNone);

    if (cmap < 0) {
        NSLog(@"XCreateColormap failed");
        [self release];
        return nil;
    }

    XSetWindowAttributes xattr;
    unsigned long xattr_mask;
    xattr.override_redirect =
            _styleMask == NSBorderlessWindowMask ? True : False;
    xattr_mask = CWOverrideRedirect | CWColormap;
    xattr.colormap = cmap;

    _window = XCreateWindow(
            _display, DefaultRootWindow(_display), _frame.origin.x,
            _frame.origin.y, _frame.size.width, _frame.size.height, 0,
            (_visualInfo == NULL) ? CopyFromParent : _visualInfo->depth,
            InputOutput,
            (_visualInfo == NULL) ? CopyFromParent : _visualInfo->visual,
            xattr_mask, &xattr);

    [self syncDelegateProperties];

    Atom atm = XInternAtom(_display, "WM_DELETE_WINDOW", False);
    XSetWMProtocols(_display, _window, &atm, 1);

    const char *name = [[[NSProcessInfo processInfo] processName] UTF8String];

    XClassHint classHint = {.res_name = (char *) name,
                            .res_class = (char *) name};
    XSetClassHint(_display, _window, &classHint);

    XSetWindowBackgroundPixmap(_display, _window, None);

    _isModal = [delegate isSheet] || [NSApp modalWindow] == delegate;
    // FIXME: There should be no need for this.
    _isModal |= [delegate isKindOfClass: NSClassFromString(@"NSSavePanel")];

    const char *windowType;
    BOOL isTransient = YES;
    if (_isModal) {
        windowType = "_NET_WM_WINDOW_TYPE_DIALOG";
    } else if ([delegate isKindOfClass: [NSMenuWindow class]] ||
               [delegate isKindOfClass: [NSPopUpWindow class]]) {
        windowType = "_NET_WM_WINDOW_TYPE_MENU";
    } else if (isPanel) {
        windowType = "_NET_WM_WINDOW_TYPE_UTILITY";
    } else {
        windowType = "_NET_WM_WINDOW_TYPE_NORMAL";
        isTransient = NO;
    }
    long windowTypeAtom = (long) XInternAtom(_display, windowType, False);
    XChangeProperty(_display, _window,
                    XInternAtom(_display, "_NET_WM_WINDOW_TYPE", False),
                    XA_ATOM, 32, PropModeReplace,
                    (const unsigned char *) &windowTypeAtom, 1);

    if (isTransient && [NSApp mainWindow]) {
        X11Window *mainWindow =
                (X11Window *) [[NSApp mainWindow] platformWindow];
        XSetTransientForHint(_display, _window, [mainWindow windowHandle]);
    }

    _xic = [self _createInputContextWithIM: x11disp->_xim];

    _cglWindow = CGLGetWindow((void *) _window);

    [(X11Display *) [NSDisplay currentDisplay] setWindow: self forID: _window];

    // FIXME: Move this call into setStyleMaskInternal below!
    if (_styleMask == NSBorderlessWindowMask) {
        [[self class] removeDecorationForWindow: _window onDisplay: _display];
    }
    [self setStyleMaskInternal: _styleMask force: YES];

    [self setWindowIcon];

    return self;
}

- (void) dealloc {
    [self invalidate];
    [_deviceDictionary release];
    [super dealloc];
}

- (NSUInteger) styleMask {
    return _styleMask;
}

- (void) setStyleMaskInternal: (NSUInteger) mask force: (BOOL) force {
    if (force || (mask & NSWindowStyleMaskResizable) !=
                         (_styleMask & NSWindowStyleMaskResizable)) {
        [self updateSizeHintsForStyleMask: mask
                                  minSize: [_delegate minSize]
                                  maxSize: [_delegate maxSize]];
    }

    if (!_mapped) {
        long states[2];
        int states_cnt = 0;
        if (_isModal) {
            states[states_cnt++] =
                    (long) XInternAtom(_display, "_NET_WM_STATE_MODAL", False);
        }
        if (mask & NSWindowStyleMaskFullScreen) {
            states[states_cnt++] = (long) XInternAtom(
                    _display, "_NET_WM_STATE_FULLSCREEN", False);
        }
        XChangeProperty(_display, _window,
                        XInternAtom(_display, "_NET_WM_STATE", False), XA_ATOM,
                        32, PropModeReplace, (const unsigned char *) states,
                        states_cnt);
    } else if (force || ((mask & NSWindowStyleMaskFullScreen) !=
                         (_styleMask & NSWindowStyleMaskFullScreen))) {
        XClientMessageEvent event = {0};
        event.type = ClientMessage;
        event.window = _window;
        event.message_type = XInternAtom(_display, "_NET_WM_STATE", False);
        event.format = 32;
        event.data.l[0] = (mask & NSWindowStyleMaskFullScreen) ? 1 : 2;
        event.data.l[1] =
                (long) XInternAtom(_display, "_NET_WM_STATE_FULLSCREEN", False);
        event.data.l[3] = 1;
        XSendEvent(_display, DefaultRootWindow(_display), False,
                   SubstructureNotifyMask | SubstructureRedirectMask,
                   (XEvent *) &event);
    }
}

// Advertise AppKit size limits through ICCCM WM_NORMAL_HINTS so the window
// manager can honor them when it handles top-level resize requests.
- (void) updateSizeHintsForStyleMask: (NSUInteger) mask
                             minSize: (NSSize) minimum
                             maxSize: (NSSize) maximum {
    XSizeHints *hints = XAllocSizeHints();
    if (hints == NULL)
        return;

    hints->flags = 0;
    if (mask & NSWindowStyleMaskResizable) {
        if (!NSEqualSizes(minimum, NSZeroSize)) {
            hints->flags |= PMinSize;
            hints->min_width = X11MinimumSizeHint(minimum.width);
            hints->min_height = X11MinimumSizeHint(minimum.height);
        }
        if (maximum.width != FLT_MAX || maximum.height != FLT_MAX) {
            hints->flags |= PMaxSize;
            hints->max_width = X11MaximumSizeHint(maximum.width);
            hints->max_height = X11MaximumSizeHint(maximum.height);
        }
    } else {
        int width = X11FixedSizeHint(_frame.size.width);
        int height = X11FixedSizeHint(_frame.size.height);
        hints->flags = PMinSize | PMaxSize;
        hints->min_width = hints->max_width = width;
        hints->min_height = hints->max_height = height;
    }

    XSetWMSizeHints(_display, _window, hints, XA_WM_NORMAL_HINTS);
    XFree(hints);
}

- (void) setMinSize: (NSSize) minSize maxSize: (NSSize) maxSize {
    [self updateSizeHintsForStyleMask: _styleMask
                              minSize: minSize
                              maxSize: maxSize];
}

- (void) setStyleMask: (NSUInteger) mask {
    NSLog(@"X11Window setStyleMask: 0x%lx\n", (unsigned long) mask);

    [self setStyleMaskInternal: mask force: NO];

    _styleMask = mask;
}

+ (void) removeDecorationForWindow: (Window) w onDisplay: (Display *) dpy {
    return;
    struct {
        unsigned long flags;
        unsigned long functions;
        unsigned long decorations;
        long input_mode;
        unsigned long status;
    } hints = {
            2, 0, 0, 0, 0,
    };
    XChangeProperty(dpy, w, XInternAtom(dpy, "_MOTIF_WM_HINTS", False),
                    XInternAtom(dpy, "_MOTIF_WM_HINTS", False), 32,
                    PropModeReplace, (const unsigned char *) &hints,
                    sizeof(hints) / sizeof(long));
}

- (void) ensureMapped {
    if (!_mapped) {
        XMapWindow(_display, _window);
        _mapped = YES;
    }
}

- (void) showWindowWithoutActivation {
    [self ensureMapped];
}

- (void) setDelegate: delegate {
    _delegate = delegate;
    [self syncDelegateProperties];
}

- delegate {
    return _delegate;
}

- (void) syncDelegateProperties {
    long mask = KeyPressMask | KeyReleaseMask | ExposureMask |
                StructureNotifyMask | EnterWindowMask | LeaveWindowMask |
                ButtonPressMask | ButtonReleaseMask | ButtonMotionMask |
                VisibilityChangeMask | FocusChangeMask |
                SubstructureRedirectMask;

    if ([_delegate acceptsMouseMovedEvents]) {
        mask |= PointerMotionMask;
    }
    XSelectInput(_display, _window, mask);

    [self updateSizeHintsForStyleMask: _styleMask
                              minSize: [_delegate minSize]
                              maxSize: [_delegate maxSize]];

    // TODO: background color
}

- (void) invalidate {
    // This is essentially dealloc; we release our contexts
    // and windows, but unlike dealloc, this method can be called
    // several times, so set everything to nil/NULL/0.
    [_context release];
    _context = nil;

    [_delegate platformWindowDidInvalidateCGContext: self];
    _delegate = nil;

    [_caContext release];
    _caContext = nil;

    if (_cglContext != NULL) {
        CGLReleaseContext(_cglContext);
        _cglContext = NULL;
    }
    if (_cglWindow != NULL) {
        CGLDestroyWindow(_cglWindow);
        _cglWindow = NULL;
    }

    if (_window) {
        if (_xic != NULL)
            XDestroyIC(_xic);
        _xic = NULL;
        [_preeditString release];
        _preeditString = nil;

        [(X11Display *) [NSDisplay currentDisplay] setWindow: nil
                                                       forID: _window];
        XDestroyWindow(_display, _window);
        _window = 0;
    }
}

- (Window) windowHandle {
    return _window;
}

- (O2Context *) createCGContextIfNeeded {
    if (_context == nil) {
        O2ColorSpaceRef colorSpace = O2ColorSpaceCreateDeviceRGB();
        O2Surface *surface = [[O2Surface alloc]
                   initWithBytes: NULL
                           width: _frame.size.width
                          height: _frame.size.height
                bitsPerComponent: 8
                     bytesPerRow: 0
                      colorSpace: colorSpace
                      bitmapInfo: kO2ImageAlphaPremultipliedFirst |
                                  kO2BitmapByteOrder32Little];
        O2ColorSpaceRelease(colorSpace);
        _context = [[O2Context_builtin_FT alloc] initWithSurface: surface
                                                         flipped: NO];
    }
    return _context;
}

- (O2Context *) cgContext {
    return [self createCGContextIfNeeded];
}

- (void) invalidateContextWithNewSize: (NSSize) size
                         forceRebuild: (BOOL) forceRebuild
{
    if (!NSEqualSizes(_frame.size, size) || forceRebuild) {
        _frame.size = size;
        if (![_context resizeWithNewSize: size]) {
            [_context release];
            _context = nil;
            [_delegate platformWindowDidInvalidateCGContext: self];
        }
    }
}

- (void) invalidateContextWithNewSize: (NSSize) size {
    [self invalidateContextWithNewSize: size forceRebuild: NO];
}

- (void) setTitle: (NSString *) title {
    XTextProperty prop;
    const char *text = [title cString];
    XStringListToTextProperty((char **) &text, 1, &prop);
    XSetWMName(_display, _window, &prop);
}

// Compositors read the opacity of a whole window from this property.
- (void) setAlphaValue: (CGFloat) value {
    Atom opacity = XInternAtom(_display, "_NET_WM_WINDOW_OPACITY", False);

    if (value >= 1) {
        XDeleteProperty(_display, _window, opacity);
    } else {
        unsigned long cardinal =
                (unsigned long) (MAX(value, 0) * (double) 0xffffffff);
        XChangeProperty(_display, _window, opacity, XA_CARDINAL, 32,
                        PropModeReplace, (unsigned char *) &cardinal, 1);
    }
    XFlush(_display);
}

- (void) flashWindow {
    XWMHints *hints = XGetWMHints(_display, _window);

    if (hints == NULL)
        hints = XAllocWMHints();
    if (hints == NULL)
        return;
    hints->flags |= XUrgencyHint;
    XSetWMHints(_display, _window, hints);
    XFree(hints);
    XFlush(_display);
}

- (void) setFrame: (O2Rect) frame {
    frame = [self transformFrame: frame];
    XMoveResizeWindow(_display, _window, frame.origin.x, frame.origin.y,
                      frame.size.width, frame.size.height);
    [self invalidateContextWithNewSize: frame.size];
    _frame = frame;
    [self updateSizeHintsForStyleMask: _styleMask
                              minSize: [_delegate minSize]
                              maxSize: [_delegate maxSize]];
}

- (void) setHasShadow: (BOOL) value {
    _hasShadow = value;
}

- (void) setLevel: (int) value {
    _level = value;
}

- (void) setOpaque: (BOOL) value {
    _isOpaque = value;
}

- (void) sheetOrderFrontFromFrame: (NSRect) frame
                      aboveWindow: (CGWindow *) aboveWindow
{
    [self setFrame: frame];
    [self placeAboveWindow: [aboveWindow windowNumber]];
}

- (void) sheetOrderOutToFrame: (NSRect) frame {
    [self hideWindow];
}

- (void) showWindowForAppActivation: (O2Rect) frame {
    [self showWindowWithoutActivation];
}

- (void) hideWindowForAppDeactivation: (O2Rect) frame {
    /* Ignored */
}

- (void) hideWindow {
    XUnmapWindow(_display, _window);
    _mapped = NO;
}

- (void) placeAboveWindow: (NSInteger) otherNumber {
    X11Window *other = [X11Window windowWithWindowNumber: otherNumber];
    [self ensureMapped];

    if (!other) {
        XRaiseWindow(_display, _window);
    } else {
        Window w[2] = {_window, other->_window};
        XRestackWindows(_display, w, 1);
    }
}

- (void) placeBelowWindow: (NSInteger) otherNumber {
    X11Window *other = [X11Window windowWithWindowNumber: otherNumber];
    [self ensureMapped];

    if (!other) {
        XLowerWindow(_display, _window);
    } else {
        Window w[2] = {other->_window, _window};
        XRestackWindows(_display, w, 1);
    }
}

// (making a window key doesn't show one that was ordered out)
- (void) makeKey {
    if (_mapped)
        XRaiseWindow(_display, _window);
}

- (void) makeMain {
}

- (void) captureEvents {
}

- (void) miniaturize {
    XIconifyWindow(_display, _window, DefaultScreen(_display));
}

- (void) deminiaturize {
    XRaiseWindow(_display, _window);
}

- (BOOL) isMiniaturized {
    Atom wmState = XInternAtom(_display, "_NET_WM_STATE", FALSE);
    Atom hiddenState = XInternAtom(_display, "_NET_WM_STATE_HIDDEN", FALSE);

    Atom type;
    int format;
    unsigned long nItem, bytesAfter;
    unsigned char *properties = NULL;
    BOOL rv = NO;

    if (XGetWindowProperty(_display, _window, wmState, 0, (~0L), FALSE, XA_ATOM,
                           &type, &format, &nItem, &bytesAfter,
                           &properties) == Success) {
        Atom *atoms = (Atom *) properties;
        for (int i = 0; i < nItem; i++) {
            if (atoms[i] == hiddenState) {
                rv = YES;
                break;
            }
        }
        XFree(properties);
    }

    return rv;
}

- (CGLContextObj) cglContext {
    return _cglContext;
}

- (void) createCGLContextObjIfNeeded {
    if (_cglContext == NULL) {
        CGLError error;

        if ((error = CGLCreateContext(NULL, NULL, &_cglContext)) !=
            kCGLNoError) {
            NSLog(@"CGLCreateContext failed at %s %d with error %d", __FILE__,
                  __LINE__, error);

            [NSException raise: NSGenericException
                        format: @"Failed to create GL context, CGL error %d",
                                error];
        }
        if ((error = CGLContextMakeCurrentAndAttachToWindow(
                     _cglContext, _cglWindow)) != kCGLNoError)
            NSLog(@"CGLContextMakeCurrentAndAttachToWindow failed with error "
                  @"%d",
                  error);
    }
    if (_cglContext != nil && _caContext == nil) {
        _caContext =
                [[CAWindowOpenGLContext alloc] initWithCGLContext: _cglContext];
    }
}

- (void) openGLFlushBuffer {
    CGLError error;

    CGLContextObj prevContext = CGLGetCurrentContext();

    [self createCGLContextObjIfNeeded];
    if (_caContext == nil)
        return;

    O2Surface *surface = [_context surface];
    size_t width = O2ImageGetWidth(surface);
    size_t height = O2ImageGetHeight(surface);

    [_caContext prepareViewportWidth: width height: height];
    [_caContext renderSurface: surface];

    glFlush();
    CGLFlushDrawable(_cglContext);

    CGLSetCurrentContext(prevContext);
}

// Draw log: what the first flushes of each window push to the screen (surface
// size, how many sampled pixels are non-zero / opaque) plus the window's
// configuration, to tell "nothing was drawn" apart from "drawn but not shown".
// Set DARLING_X11_FLUSH_DEBUG=1 to log every flush.
static void X11WindowLogFlush(NSWindow *nsWindow, O2Surface *surface, Window window) {
    static NSMutableDictionary *counts = nil;
    static int everyFlush = -1;
    if (everyFlush < 0)
        everyFlush = getenv("DARLING_X11_FLUSH_DEBUG") != NULL;
    if (surface == nil)
        return;
    if (counts == nil)
        counts = [[NSMutableDictionary alloc] init];

    NSNumber *key = [NSNumber numberWithUnsignedLong: (unsigned long) window];
    NSUInteger count = [[counts objectForKey: key] unsignedIntegerValue] + 1;
    [counts setObject: [NSNumber numberWithUnsignedInteger: count] forKey: key];
    if (!everyFlush && count > 3 && count % 200 != 0)
        return;

    size_t width = O2ImageGetWidth(surface);
    size_t height = O2ImageGetHeight(surface);
    size_t bpr = O2ImageGetBytesPerRow(surface);
    uint8_t *bytes = O2SurfaceGetPixelBytes(surface);
    unsigned long nonzero = 0, opaque = 0, total = 0;

    if (bytes != NULL) {
        for (size_t y = 0; y < height; y += 4) {
            uint32_t *row = (uint32_t *) (bytes + y * bpr);
            for (size_t x = 0; x < width; x += 4) {
                uint32_t p = row[x];
                total++;
                if (p & 0x00FFFFFF)
                    nonzero++;
                if ((p >> 24) == 0xFF)
                    opaque++;
            }
        }
    }
    NSLog(@"X11 flush #%lu window=0x%lx surface=%zux%zu nonzero=%lu opaque=%lu of %lu",
          (unsigned long) count, (unsigned long) window, width, height, nonzero,
          opaque, total);
    if (count == 1)
        NSLog(@"X11 flush window=0x%lx is %@ style=0x%lx opaque=%d alpha=%g bg=%@ "
              @"content=%@ wantsLayer=%d",
              (unsigned long) window, [nsWindow class],
              (unsigned long) [nsWindow styleMask], (int) [nsWindow isOpaque],
              (double) [nsWindow alphaValue], [nsWindow backgroundColor],
              [[nsWindow contentView] class], (int) [[nsWindow contentView] wantsLayer]);
}

- (void) flushBuffer {
    if (_context == nil)
        return;
    O2ContextFlush(_context);
    X11WindowLogFlush(_delegate, [_context surface], _window);
    [self openGLFlushBuffer];
}

- (void) setLastKnownCursorPosition: (CGPoint) point {
    _lastMotionPos = [self transformPoint: point];
}

- (NSPoint) mouseLocationOutsideOfEventStream {
    return [self transformPoint: _lastMotionPos];
}

- (O2Rect) frame {
    return [self transformFrame: _frame];
}

static int ignoreBadWindow(Display *display, XErrorEvent *errorEvent) {
    if (errorEvent->error_code == BadWindow)
        return 0;
    char buf[512];
    XGetErrorText(display, errorEvent->error_code, buf, 512);
    [NSException raise: NSInternalInconsistencyException
                format: @"X11 error: %s", buf];
    return 0;
}

- (void) frameChanged {
    XErrorHandler previousHandler = XSetErrorHandler(ignoreBadWindow);
    @try {
        Window root, parent;
        Window window = _window;
        int x, y;
        unsigned int w, h, d, b, nchild;
        Window *children;
        O2Rect rect = NSZeroRect;
        // recursively get geometry to get absolute position
        BOOL success = YES;
        while (window && success) {
            XGetGeometry(_display, window, &root, &x, &y, &w, &h, &b, &d);
            success = XQueryTree(_display, window, &root, &parent, &children,
                                 &nchild);
            if (children)
                XFree(children);

            // first iteration: save our own w, h
            if (window == _window)
                rect = NSMakeRect(0, 0, w, h);
            rect.origin.x += x;
            rect.origin.y += y;
            window = parent;
        };

        [self invalidateContextWithNewSize: rect.size];
        _frame = rect;
    } @finally {
        XSetErrorHandler(previousHandler);
    }
}

- (Visual *) visual {
    return DefaultVisual(_display, DefaultScreen(_display));
}

- (Drawable) drawable {
    return _window;
}

- (void) addEntriesToDeviceDictionary: (NSDictionary *) entries {
    [_deviceDictionary addEntriesFromDictionary: entries];
}

- (O2Rect) transformFrame: (O2Rect) frame {
    return NSMakeRect(frame.origin.x,
                      DisplayHeight(_display, DefaultScreen(_display)) -
                              frame.origin.y - frame.size.height,
                      fmax(frame.size.width, 1.0),
                      fmax(frame.size.height, 1.0));
}

- (NSPoint) transformPoint: (NSPoint) pos; {
    return NSMakePoint(pos.x, _frame.size.height - pos.y);
}

- (X11SubWindow *) createSubWindowWithFrame: (CGRect) frame {
    return [[[X11SubWindow alloc] initWithParentWindow: self
                                                 frame: frame] autorelease];
}

@end
