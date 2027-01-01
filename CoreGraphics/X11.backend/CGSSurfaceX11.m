/*
 This file is part of Darling.

 Copyright (C) 2020 Lubos Dolezel

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/
#import "CGSSurfaceX11.h"
#import "CGSWindowX11.h"

@implementation CGSSurfaceX11

-(instancetype) initWithWindow:(CGSWindow*) window surfaceID:(CGSSurfaceID) surfaceID
{
	// A surface of another backend's window has no X11 window to live in.
	if (![window isKindOfClass: [CGSWindowX11 class]])
	{
		[self release];
		return nil;
	}

	self = [super initWithWindow: window surfaceID: surfaceID];
	if (self == nil)
		return nil;

	CGSWindowX11* x11Window = (CGSWindowX11*) window;
	_display = x11Window->_display;

	// The surface starts out covering its window. XGetGeometry() leaves the sizes
	// untouched when the window cannot be queried, which leaves a 1x1 surface.
	unsigned int width = 1, height = 1, borderWidth, depth;
	Window root, child;
	int x, y;
	XGetGeometry(_display, x11Window->_window, &root, &x, &y,
		&width, &height, &borderWidth, &depth);

	_xWindow = XCreateSimpleWindow(_display, x11Window->_window, 0, 0,
		width, height, 0, 0, 0);
	if (_xWindow == None)
	{
		NSLog(@"CoreGraphics X11 backend: cannot create a %u x %u surface for CGS window %d",
			width, height, (int) window.windowId);
		[self release];
		return nil;
	}

	_sizeQueued = YES;
	return self;
}

-(void) dealloc
{
	if (_display != NULL && _xWindow != None)
		XDestroyWindow(_display, _xWindow);

	[super dealloc];
}

-(void*) nativeWindow
{
	// The caller may give the window to a library that has a connection of its own to the X server, as EGL has: requests
	// of ours that are still queued, or on their way, would be missing from what it sees.
	// What lies outside of the screen is not part of a window for some drivers (OpenGL leaves it to them which pixels a
	// window owns): drawing there is lost, also for a window that is hidden, whose contents a program may well read or use
	// as a texture. They look at the place the window has when the EGL surface is made for it, so it is made with the X
	// window at the origin of the screen. A window larger than the screen still loses what is beyond it.
	CGSWindowX11* window = (CGSWindowX11*) _window;
	if (!window->_toplevelShown)
	{
		Window child;
		int x, y;
		if (XTranslateCoordinates(_display, window->_window, DefaultRootWindow(_display), 0, 0, &x, &y, &child))
		{
			XMoveWindow(_display, _xWindow, -x, -y);
			_atScreenOrigin = YES;
			_sizeQueued = YES;
		}
	}
	if (_sizeQueued)
	{
		XSync(_display, False);
		_sizeQueued = NO;
	}
	return (void*) (uintptr_t) _xWindow;
}

-(void) _windowWillShow
{
	if (!_atScreenOrigin)
		return;
	_atScreenOrigin = NO;
	XMoveWindow(_display, _xWindow, lround(_origin.x), lround(_origin.y));
}

-(CGError) setVisible:(BOOL) visible
{
	if (visible)
		XMapWindow(_display, _xWindow);
	else
		XUnmapWindow(_display, _xWindow);
	XFlush(_display);
	return kCGSErrorSuccess;
}

-(CGError) setBounds:(CGRect) rect
{
	// X11 refuses a zero-sized window, and a size below one pixel rounds down to it.
	if (!(rect.size.width >= 1) || !(rect.size.height >= 1))
		return kCGErrorIllegalArgument;

	_origin = rect.origin;
	if (_atScreenOrigin)
		XResizeWindow(_display, _xWindow, lround(rect.size.width), lround(rect.size.height));
	else
		XMoveResizeWindow(_display, _xWindow, lround(rect.origin.x), lround(rect.origin.y),
			lround(rect.size.width), lround(rect.size.height));
	_sizeQueued = YES;
	[self _boundsDidChange: rect];
	return kCGSErrorSuccess;
}

@end
