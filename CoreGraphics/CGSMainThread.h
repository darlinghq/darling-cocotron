/*
This file is part of Darling.

Copyright (C) 2026 Lubos Dolezel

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

// Work for the main thread, as functions with a context. Where Blocks and libdispatch exist, the main queue runs it.
// Without them (the ppc slice: Mac OS X 10.4 and 10.5 had neither), a run loop source of the main run loop does, in
// its common modes, which is where the main queue is drained as well. Private to CoreGraphics and its backends: each
// image that includes this has its own copy.

#ifndef CGSMAINTHREAD_H
#define CGSMAINTHREAD_H

#include <CoreFoundation/CoreFoundation.h>
#include <notify.h>
#include <stdlib.h>

#ifdef __BLOCKS__
#include <dispatch/dispatch.h>
#else
#include <mach/mach.h>
#endif

typedef void (*CGSMainThreadFunction)(void* context);

#ifndef __BLOCKS__
struct CGSMainThreadCall {
	CGSMainThreadFunction function;
	void* context;
	CFRunLoopSourceRef source;
};

static void CGSMainThreadCallPerform(void* info)
{
	struct CGSMainThreadCall* call = (struct CGSMainThreadCall*) info;
	CFRunLoopSourceRef source = call->source;

	call->function(call->context);
	CFRunLoopSourceInvalidate(source);
	CFRelease(source);
}

static void CGSMainThreadCallRelease(const void* info)
{
	free((void*) info);
}
#endif

// Runs function(context) on the main thread, later (never before this returns)
static inline void _CGSPerformOnMainThread(CGSMainThreadFunction function, void* context)
{
#ifdef __BLOCKS__
	dispatch_async_f(dispatch_get_main_queue(), context, function);
#else
	struct CGSMainThreadCall* call = (struct CGSMainThreadCall*) malloc(sizeof(*call));
	if (call == NULL)
		return;
	call->function = function;
	call->context = context;

	CFRunLoopSourceContext sourceContext = { 0 };
	sourceContext.info = call;
	sourceContext.release = CGSMainThreadCallRelease;
	sourceContext.perform = CGSMainThreadCallPerform;
	call->source = CFRunLoopSourceCreate(NULL, 0, &sourceContext);
	if (call->source == NULL)
	{
		free(call);
		return;
	}

	CFRunLoopRef main = CFRunLoopGetMain();
	CFRunLoopAddSource(main, call->source, kCFRunLoopCommonModes);
	CFRunLoopSourceSignal(call->source);
	CFRunLoopWakeUp(main);
#endif
}

#ifndef __BLOCKS__
struct CGSMainThreadWatch {
	CGSMainThreadFunction function;
	void* context;
};

static void CGSMainThreadWatchFired(CFMachPortRef port, void* message, CFIndex size, void* info)
{
	struct CGSMainThreadWatch* watch = (struct CGSMainThreadWatch*) info;
	watch->function(watch->context);
}
#endif

// Calls function(context) on the main thread whenever the libnotify name is posted, from now on (as
// notify_register_dispatch on the main queue). Returns the status of the registration, whose token is in *token.
static inline uint32_t _CGSWatchNotificationOnMainThread(const char* name, int* token, CGSMainThreadFunction function,
	void* context)
{
#ifdef __BLOCKS__
	return notify_register_dispatch(name, token, dispatch_get_main_queue(), ^(int ignored) {
		function(context);
	});
#else
	mach_port_t port = MACH_PORT_NULL;
	uint32_t status = notify_register_mach_port(name, &port, 0, token);
	if (status != NOTIFY_STATUS_OK)
		return status;

	struct CGSMainThreadWatch* watch = (struct CGSMainThreadWatch*) malloc(sizeof(*watch));
	if (watch == NULL)
	{
		notify_cancel(*token);
		return NOTIFY_STATUS_FAILED;
	}
	watch->function = function;
	watch->context = context;

	// The watch lasts as long as the process, as the registrations that use this do
	CFMachPortContext portContext = { 0, watch, NULL, NULL, NULL };
	CFMachPortRef machPort = CFMachPortCreateWithPort(NULL, port, CGSMainThreadWatchFired, &portContext, NULL);
	CFRunLoopSourceRef source = machPort ? CFMachPortCreateRunLoopSource(NULL, machPort, 0) : NULL;
	if (source == NULL)
	{
		if (machPort)
			CFRelease(machPort);
		free(watch);
		notify_cancel(*token);
		return NOTIFY_STATUS_FAILED;
	}
	CFRunLoopAddSource(CFRunLoopGetMain(), source, kCFRunLoopCommonModes);
	CFRelease(source);
	return NOTIFY_STATUS_OK;
#endif
}

#endif
