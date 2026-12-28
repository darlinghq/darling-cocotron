/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
#import <CoreGraphics/CGEvent.h>
#import <Foundation/NSObject.h>
#import <X11/Xlib.h>

@class CGSConnectionX11;

// Gives posted CoreGraphics events to the X server as input, with the XTEST extension. Not where
// the server has no screen of its own (CGSX11ServerHasOwnScreen).
@interface CGSX11EventInjector : NSObject {
	CGSConnectionX11 *_connection; // not retained
}

// nil when the server takes no such input.
- (instancetype) initWithConnection: (CGSConnectionX11 *) connection;

// NO: the event is not one that can be given to the server.
- (BOOL) postEvent: (CGEventRef) event;

// Whether an event the server sent is one of those made by -postEvent: coming back to a window of this process.
// `posted` gets the event (owned by the caller) the first event of which this is the return, NULL for input the
// injector made on its own; `type` gets the CoreGraphics type the backend will make of it.
- (BOOL) takeEchoOfEvent: (XEvent *) event posted: (CGEventRef *) posted type: (CGEventType *) type;

@end
