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
#include <CoreGraphics/CoreGraphicsPrivate.h>
#import <Foundation/Foundation.h>
#ifdef __BLOCKS__
#include <dispatch/dispatch.h>
#endif
#if defined(__clang__) /* the ppc slice has the atomic operations from its compat header */
#include <stdatomic.h>
#endif
#import <CoreGraphics/CGSConnection.h>
#import <CoreGraphics/CGSKeyboardLayout.h>
#import <CoreGraphics/CGSWindow.h>
#import <CoreGraphics/CGWindow.h>
#import <CoreGraphics/CGWindowPrivate.h>
#import <CoreGraphics/CGSSurface.h>
#import <CoreGraphics/CGSNativeConnection.h>
#include "CGSMainThread.h"
#include "CGEventTapInternal.h"
#include <pthread.h>
#include <math.h>
#include <stdio.h>
#include <CoreFoundation/CFNotificationCenter.h>
#include <notify.h>
#include <errno.h>
#include <stdlib.h>
#include <string.h>
#include <signal.h>
#include <unistd.h>

static NSMutableDictionary<NSNumber*, CGSConnection*>* g_connections = nil;
static Boolean g_denyConnections = FALSE;


static atomic_uint g_nextConnectionID = 1;
static Class g_backendClass = nil;

__attribute__((visibility("hidden"))) CFMutableArrayRef g_cgsNotifyProc;
__attribute__((visibility("hidden"))) pthread_mutex_t g_cgsNotifyProcMutex = PTHREAD_MUTEX_INITIALIZER;

typedef struct
{
	CGSNotifyProcPtr proc;
	CGSNotificationType notificationType;
	void* private;
} NotifyProcEntry;

CGError CGSSetDenyWindowServerConnections(Boolean deny)
{
	NSUInteger connectionCount;
	@synchronized(g_connections)
	{
		connectionCount = g_connections.count;
	}

	if (deny && connectionCount > 0)
	{
		return kCGErrorFailure;
	}

	g_denyConnections = deny;
	return kCGSErrorSuccess;
}

// Sets the window server's debugging options (SPI without a public header). Darling's window server has no
// debugging options, so the call changes nothing, whatever it is passed, and succeeds. macOS 10.14.4 and
// 26.7.3 answer kCGErrorInvalidConnection to an ordinary application (black-box observation with option
// value 0, from the GUI session); Darling grants what macOS reserves to privileged clients rather than
// refusing it, as it does for its other restrictions.
// Test: tests/coregraphics-cgs-set-debug-options.c
CGError CGSSetDebugOptions(uint32_t options)
{
	(void)options;
	return kCGSErrorSuccess;
}

// The counterpart of CGSSetDebugOptions() (SPI without a public header): no debugging option is ever set.
// macOS 26.7.3 answers kCGErrorInvalidConnection to an ordinary application (black-box observation, from an
// ssh session); Darling answers instead of refusing, as for the setter.
// Test: tests/coregraphics-cgs-debug-options.c
CGError CGSGetDebugOptions(uint32_t *options)
{
	if (options == NULL)
		return kCGErrorIllegalArgument;
	*options = 0;
	return kCGSErrorSuccess;
}

// Turns deferred window updates (SPI without a public header) on or off. Darling's window server has no such
// mode, so there is nothing to change.
CGError CGSDeferredUpdates(int mode)
{
	(void)mode;
	return kCGSErrorSuccess;
}

Boolean _CGSWindowServerConnectionsDenied(void)
{
	return g_denyConnections;
}

extern void _CGSResetMainConnection(void);

void CGSShutdownServerConnections(void)
{
	// The framework with the windows draws on the process' native connection, so it stays.
	if ([CGSConnection nativeObserver] != nil)
		return;
	@synchronized(g_connections)
	{
		[g_connections removeAllObjects];
	}
	_CGSResetMainConnection();
}

static void createConnections(void)
{
	g_connections = [[NSMutableDictionary alloc] initWithCapacity: 1];
}

__attribute__((constructor))
void CGSInitialize(void)
{
	static pthread_once_t once = PTHREAD_ONCE_INIT;
	pthread_once(&once, createConnections);
}

static NSInteger compareBackendPriority(id b1, id b2, void* context)
{
	NSNumber *p1 = [b1 objectForInfoDictionaryKey: @"NSPriority"];
	NSNumber *p2 = [b2 objectForInfoDictionaryKey: @"NSPriority"];
	return [p2 compare: p1];
}

static void _CGSLoadBackend(void)
{
	NSBundle* cgBundle = [NSBundle bundleForClass: [CGSConnection class]];
	NSMutableArray<NSBundle*>* backends = [NSMutableArray new];

	for (NSString *path in [cgBundle pathsForResourcesOfType: @"backend" inDirectory: @"Backends"])
	{
		NSBundle* backendBundle = [NSBundle bundleWithPath: path];
		if ([backendBundle load])
			[backends addObject: backendBundle];
	}

	// Sort them according to the NSPriority key in their Info.plist files.
	[backends sortUsingFunction: compareBackendPriority context: NULL];

	// Try to instantiate them in that order.
	for (NSBundle *backendBundle in backends)
	{
		Class cls = [backendBundle principalClass];
		if ([cls isAvailable])
		{
			g_backendClass = cls;
			break;
		}
	}
	[backends release];
}

static void _CGSLoadBackendOnce(void)
{
	static pthread_once_t once = PTHREAD_ONCE_INIT;
	pthread_once(&once, _CGSLoadBackend);
}

static void registerProcessConnection(void);

CGError CGSNewConnection(CGSDictionaryObj attribs, CGSConnectionID* connId)
{
	*connId = -1;

	if (g_denyConnections)
		return kCGErrorCannotComplete;

	_CGSLoadBackendOnce();

	if (!g_backendClass)
		return kCGErrorCannotComplete;
	
	CGSConnectionID newConnID = atomic_fetch_add(&g_nextConnectionID, 1);
	CGSConnection* conn = [[g_backendClass alloc] initWithConnectionID: newConnID];

	if (conn != nil)
	{
		*connId = newConnID;
		registerProcessConnection();
		@synchronized(g_connections)
		{
			[g_connections setObject: conn forKey: [NSNumber numberWithInt: newConnID]];
		}
		[conn release];
		return kCGSErrorSuccess;
	}
	else
		return kCGErrorFailure;
}

// The window server registry of processes that checked in: a process that opened a connection to
// the window system records itself under a libnotify name of its own pid. The state is the
// process' start time (in clock ticks since boot), so the entry of a process that ended is not
// taken for the one that got its pid afterwards. Both sides run without the window system.
static uint64_t processStartTime(pid_t pid)
{
	char path[64];
	snprintf(path, sizeof(path), "/proc/%d/stat", (int) pid);
	FILE* file = fopen(path, "r");
	if (file == NULL)
		return 0;

	char line[1024];
	size_t length = fread(line, 1, sizeof(line) - 1, file);
	fclose(file);
	line[length] = 0;

	// The process name (field 2) is in parentheses and may contain anything; the start time is
	// field 22, that is the 20th field after the closing parenthesis.
	char* cursor = strrchr(line, ')');
	if (cursor == NULL)
		return 0;
	for (int field = 0; field < 20 && cursor != NULL; field++)
	{
		cursor = strchr(cursor + 1, ' ');
		if (cursor == NULL)
			return 0;
	}
	return strtoull(cursor + 1, NULL, 10);
}

static BOOL registryName(pid_t pid, char* name, size_t size)
{
	return snprintf(name, size, kCGSProcessConnectionNotificationPrefix "%d", (int) pid) < (int) size;
}

static void registerProcessConnectionOnce(void)
{
	char name[64];
	int token;
	uint64_t start = processStartTime(getpid());

	if (!registryName(getpid(), name, sizeof(name)) ||
		notify_register_check(name, &token) != NOTIFY_STATUS_OK)
		return;
	notify_set_state(token, start != 0 ? start : 1);
	notify_post(kCGSProcessConnectionsNotificationName);
	// The token stays registered; the entry is replaced by the next process with this pid.
}

static void registerProcessConnection(void)
{
	static pthread_once_t once = PTHREAD_ONCE_INIT;
	pthread_once(&once, registerProcessConnectionOnce);
}

Boolean _CGSProcessHasConnection(pid_t pid)
{
	if (pid <= 0 || (kill(pid, 0) != 0 && errno != EPERM))
		return false;

	char name[64];
	int token;
	uint64_t state = 0;

	if (!registryName(pid, name, sizeof(name)) || notify_register_check(name, &token) != NOTIFY_STATUS_OK)
		return false;
	if (notify_get_state(token, &state) != NOTIFY_STATUS_OK)
		state = 0;
	notify_cancel(token);
	if (state == 0)
		return false;

	uint64_t start = processStartTime(pid);
	return start == 0 ? state == 1 : state == start;
}

static CGSConnection* nativeConnection(void);
static BOOL giveFocus(pid_t pid);

// libnotify, as the other requests to a process (see _CGSSendProcessCommand): the Darwin center of
// CFNotificationCenter does not reach other processes. The target's connection to the window system
// receives it.
static CGError postActivationRequest(pid_t pid)
{
	char name[64];
	snprintf(name, sizeof(name), kCGSProcessActivationNotificationPrefix "%d", (int) pid);
	return notify_post(name) == NOTIFY_STATUS_OK ? kCGErrorSuccess : kCGErrorCannotComplete;
}

static void giveFocusOnMainThread(void* context)
{
	const pid_t pid = (pid_t) (intptr_t) context;
	if (!giveFocus(pid))
		(void) postActivationRequest(pid);
}

// Asks a process to activate its windows, with the permission of this process, which has the focus. Returns NO if there is
// no such permission to give; the process is then to be asked without one.
static BOOL giveFocus(pid_t pid)
{
	_CGSLoadBackendOnce();
	if ([g_backendClass nativeConnectionKind] != CGSNativeConnectionKindWayland || pid <= 0 || pid == getpid())
		return NO;
	// A process without a connection does not get one for this.
	if (!_CGSProcessHasConnection(getpid()) || !_CGSProcessHasConnection(pid))
		return NO;
	CGSConnection* connection = nativeConnection();
	if ([connection keyboardFocus] == NULL)
		return NO;
	// The surface that has the focus belongs to the main thread, which can destroy it at any time.
	if (!pthread_main_np())
	{
		_CGSPerformOnMainThread(giveFocusOnMainThread, (void*) (intptr_t) pid);
		return YES;
	}
	NSString* token = [connection copyActivationToken];
	const BOOL given = token != nil && _CGEventPortSendActivationToken([token UTF8String], pid);
	[token release];
	return given;
}

static void activateWithToken(void* context)
{
	NSString* token = (NSString*) context;
	[nativeConnection() activationRequestedWithToken: token];
	[token release];
}

void _CGSActivationTokenReceived(const char* bytes, size_t length)
{
	NSString* token = [[NSString alloc] initWithBytes: bytes length: length encoding: NSUTF8StringEncoding];
	if (token != nil)
		_CGSPerformOnMainThread(activateWithToken, token);
}

// _CGSActivateProcess() without a permission of this process
static CGError requestActivation(pid_t pid, uint32_t options)
{
	if (pid <= 0)
		return kCGErrorIllegalArgument;

	// A process that never connected to the window system has no windows to activate.
	if (pid != getpid() && !_CGSProcessHasConnection(pid))
		return kCGErrorCannotComplete;

	// The display server first, directly. Whatever it cannot do (it has no such request, or the
	// process has no window of its own kind there, as a Wayland client has none on an X server
	// that Xwayland provides) is asked of the process itself.
	_CGSLoadBackendOnce();

	// The processes report the changes of the input focus. When the focus is in a window of the process already, none
	// will come: another process became the front process without it (one that has no window for the focus). The request
	// ends here again, with the process as the front one.
	pid_t focused = 0, front = 0;
	if (g_backendClass != nil && [g_backendClass copyFrontProcessID: &focused] == kCGErrorSuccess && focused == pid &&
		_CGSGetFrontProcess(&front) == kCGErrorSuccess && front != pid &&
		_CGSRequestFrontApplication(pid, options) == kCGErrorSuccess)
		return kCGErrorSuccess;

	if (g_backendClass != nil &&
		[g_backendClass activateWindowsOfProcess: pid options: options] == kCGErrorSuccess)
		return kCGErrorSuccess;

	return postActivationRequest(pid);
}

CGError _CGSActivateProcess(pid_t pid, uint32_t options)
{
	return giveFocus(pid) ? kCGErrorSuccess : requestActivation(pid, options);
}

void _CGSGiveFocusToProcess(pid_t pid)
{
	(void) giveFocus(pid);
}

#define kCGSProcessHiddenNotificationPrefix "org.darlinghq.process-hidden."

CGError _CGSSendProcessCommand(pid_t pid, uint32_t command)
{
	const char* prefix;

	switch (command)
	{
		case kCGSProcessCommandHide: prefix = kCGSProcessHideNotificationPrefix; break;
		case kCGSProcessCommandUnhide: prefix = kCGSProcessUnhideNotificationPrefix; break;
		case kCGSProcessCommandQuit: prefix = kCGSProcessQuitNotificationPrefix; break;
		default: return kCGErrorIllegalArgument;
	}
	if (pid <= 0)
		return kCGErrorIllegalArgument;
	if (pid != getpid() && !_CGSProcessHasConnection(pid))
		return kCGErrorCannotComplete;

	// libnotify, as the registry and the hidden state: the Darwin center of CFNotificationCenter does
	// not reach other processes.
	char name[96];
	snprintf(name, sizeof(name), "%s%d", prefix, (int) pid);
	return notify_post(name) == NOTIFY_STATUS_OK ? kCGErrorSuccess : kCGErrorCannotComplete;
}

// The state of the process' libnotify name is its start time while its application is hidden, else
// 0, so a later process with the same pid does not inherit it. The process is the only writer.
static int g_hiddenToken = -1;

static void registerHiddenToken(void)
{
	char name[64];

	snprintf(name, sizeof(name), kCGSProcessHiddenNotificationPrefix "%d", (int) getpid());
	if (notify_register_check(name, &g_hiddenToken) != NOTIFY_STATUS_OK)
		g_hiddenToken = -1;
}

void _CGSSetProcessHidden(Boolean hidden)
{
	static pthread_once_t once = PTHREAD_ONCE_INIT;

	pthread_once(&once, registerHiddenToken);
	int token = g_hiddenToken;
	if (token < 0)
		return;
	uint64_t start = processStartTime(getpid());
	notify_set_state(token, hidden ? (start != 0 ? start : 1) : 0);
}

Boolean _CGSProcessIsHidden(pid_t pid)
{
	if (pid <= 0 || (kill(pid, 0) != 0 && errno != EPERM))
		return false;

	char name[64];
	int token;
	uint64_t state = 0;

	snprintf(name, sizeof(name), kCGSProcessHiddenNotificationPrefix "%d", (int) pid);
	if (notify_register_check(name, &token) != NOTIFY_STATUS_OK)
		return false;
	if (notify_get_state(token, &state) != NOTIFY_STATUS_OK)
		state = 0;
	notify_cancel(token);
	if (state == 0)
		return false;

	uint64_t start = processStartTime(pid);
	return start == 0 ? state == 1 : state == start;
}

// The activation policy of the application of a process (NSApplicationActivationPolicy: 0 regular,
// 1 accessory, 2 prohibited), published by the process under a libnotify name of its own pid, with
// its start time like the other per-process state, so that other processes know what kind of
// application they deal with: a regular application takes the menu bar over when it becomes the
// front process, an accessory one does not, a prohibited one cannot be the front process.
#define kCGSProcessPolicyNotificationPrefix "org.darlinghq.process-policy."

static int g_ownActivationPolicy = -1;
static int g_policyToken = -1;

static void registerPolicyToken(void)
{
	char name[64];

	snprintf(name, sizeof(name), kCGSProcessPolicyNotificationPrefix "%d", (int) getpid());
	if (notify_register_check(name, &g_policyToken) != NOTIFY_STATUS_OK)
		g_policyToken = -1;
}

void _CGSSetProcessActivationPolicy(int policy)
{
	static pthread_once_t once = PTHREAD_ONCE_INIT;

	if (policy < 0 || policy > 2)
		return;
	g_ownActivationPolicy = policy;
	pthread_once(&once, registerPolicyToken);
	int token = g_policyToken;
	if (token < 0)
		return;
	uint64_t start = processStartTime(getpid());
	notify_set_state(token, (start != 0 ? start : 1) * 4 + (uint64_t) (policy + 1));
}

// Whether the program may ask for the keyboard focus by its kind: what it declared with a policy, else the
// LSUIElement and LSBackgroundOnly keys of its Info.plist. A program that declares neither may.
bool _CGSProgramTakesFocus(void)
{
	if (g_ownActivationPolicy >= 0)
		return g_ownActivationPolicy == 0;

	NSBundle* bundle = [NSBundle mainBundle];

	return ![[bundle objectForInfoDictionaryKey: @"LSUIElement"] boolValue]
		&& ![[bundle objectForInfoDictionaryKey: @"LSBackgroundOnly"] boolValue];
}

CGError _CGSRequestWindowKeyboardFocus(uint32_t connection, uint32_t wid)
{
	CGS_SCOPED_POOL;
	// The first request is the program coming up, which may take the focus as an application that is launching
	// does; later ones only while it is the front process.
	static BOOL asked;
	CGS_SCOPED_WINDOW window = [_CGSConnectionForID(connection) copyWindowForId: wid];

	if (window == nil)
		return kCGErrorIllegalArgument;
	if (!_CGSProgramTakesFocus())
		return kCGErrorSuccess;

	pid_t front = 0;
	BOOL active = !asked || (_CGSGetFrontProcess(&front) == kCGErrorSuccess && front == getpid());

	asked = YES;
	return [window requestPlainKeyboardFocus: active];
}

CGError _CGSGetProcessActivationPolicy(pid_t pid, int* policy)
{
	if (pid <= 0 || policy == NULL)
		return kCGErrorIllegalArgument;
	if (kill(pid, 0) != 0 && errno != EPERM)
		return kCGErrorNoneAvailable;

	char name[64];
	int token;
	uint64_t state = 0;

	snprintf(name, sizeof(name), kCGSProcessPolicyNotificationPrefix "%d", (int) pid);
	if (notify_register_check(name, &token) != NOTIFY_STATUS_OK)
		return kCGErrorCannotComplete;
	if (notify_get_state(token, &state) != NOTIFY_STATUS_OK)
		state = 0;
	notify_cancel(token);
	if ((state & 3) == 0)
		return kCGErrorNoneAvailable;

	uint64_t start = processStartTime(pid);
	if ((start != 0 ? start : 1) != state / 4)
		return kCGErrorNoneAvailable;
	*policy = (int) (state & 3) - 1;
	return kCGErrorSuccess;
}

// The process that was activated last, for a display server that cannot be asked: the state of a
// libnotify name, which is shared by all processes.
static int g_frontProcessToken = -1;

static void registerFrontProcessToken(void)
{
	if (notify_register_check(kCGSFrontProcessNotificationName, &g_frontProcessToken) != NOTIFY_STATUS_OK)
		g_frontProcessToken = -1;
}

static int frontProcessToken(void)
{
	static pthread_once_t once = PTHREAD_ONCE_INIT;
	pthread_once(&once, registerFrontProcessToken);
	return g_frontProcessToken;
}

// Per-process flags (the input focus, the menu bar ownership) are kept by the process itself, under
// a libnotify name of its own pid (state: its start time while the flag is set, 0 once cleared), so
// that no two processes ever write the same state.
static BOOL processFlagName(const char* prefix, pid_t pid, char* name, size_t size)
{
	return snprintf(name, size, "%s%d", prefix, (int) pid) < (int) size;
}

static CGError setProcessFlag(const char* prefix, int* token, pid_t* token_pid, pid_t pid, BOOL value)
{
	char name[64];

	@synchronized([CGSConnection class])
	{
		if (*token < 0 || *token_pid != pid)
		{
			// The names of other processes' pids are only set on their behalf; the token of the
			// previous pid is not needed any more.
			if (*token >= 0)
				notify_cancel(*token);
			*token = -1;
			if (!processFlagName(prefix, pid, name, sizeof(name)) ||
				notify_register_check(name, token) != NOTIFY_STATUS_OK)
			{
				*token = -1;
				return kCGErrorCannotComplete;
			}
			*token_pid = pid;
		}
		uint64_t start = processStartTime(pid);
		if (notify_set_state(*token, value ? (start != 0 ? start : 1) : 0) != NOTIFY_STATUS_OK)
			return kCGErrorCannotComplete;
	}
	return kCGErrorSuccess;
}

static BOOL processFlag(const char* prefix, pid_t pid)
{
	char name[64];
	int token;
	uint64_t state = 0;

	if (!processFlagName(prefix, pid, name, sizeof(name)) || notify_register_check(name, &token) != NOTIFY_STATUS_OK)
		return NO;
	if (notify_get_state(token, &state) != NOTIFY_STATUS_OK)
		state = 0;
	notify_cancel(token);
	if (state == 0)
		return NO;
	uint64_t start = processStartTime(pid);
	return start == 0 ? state == 1 : state == start;
}

#define kCGSProcessFocusPrefix "org.darlinghq.process-focus."
#define kCGSProcessMenuBarPrefix "org.darlinghq.process-menubar."

static CGError setProcessFocus(pid_t pid, BOOL focused)
{
	static pid_t token_pid;
	static int token = -1;
	return setProcessFlag(kCGSProcessFocusPrefix, &token, &token_pid, pid, focused);
}

static BOOL processHasFocus(pid_t pid)
{
	return processFlag(kCGSProcessFocusPrefix, pid);
}

// The process that reported last that it has the focus, as long as it has not resigned since; this
// is all the processes themselves know, whichever display server there is.
static CGError reportedFrontProcess(pid_t* pid)
{
	int token = frontProcessToken();
	uint64_t state = 0;
	if (token < 0 || notify_get_state(token, &state) != NOTIFY_STATUS_OK)
		return kCGErrorCannotComplete;
	if (state == 0 || state > INT32_MAX || !processHasFocus((pid_t) state))
		return kCGErrorNoneAvailable;
	*pid = (pid_t) state;
	return kCGErrorSuccess;
}

static void syncFrontObservers(void);

CGError _CGSGetFrontProcess(pid_t* pid)
{
	CGS_SCOPED_POOL;
	if (pid == NULL)
		return kCGErrorIllegalArgument;

	// The processes report their focus gains and losses (and SetFrontProcess requests, which take
	// effect at once, as on macOS), so what they reported is the answer. The display server is only
	// asked when no process has the focus, to find a client that is not a Darling process (X11)
	// or that is one that does not report.
	CGError err = reportedFrontProcess(pid);
	if (err == kCGErrorSuccess)
		return err;

	_CGSLoadBackendOnce();
	if (g_backendClass != nil)
	{
		pid_t front = 0;
		err = [g_backendClass copyFrontProcessID: &front];
		if (err == kCGErrorSuccess)
		{
			*pid = front;
			return kCGErrorSuccess;
		}
		if (err != kCGErrorNotImplemented)
			return err;
	}

	return kCGErrorNoneAvailable;
}

CGError _CGSSetFrontProcess(pid_t pid)
{
	if (pid <= 0)
		return kCGErrorIllegalArgument;

	int token = frontProcessToken();
	CGError err = setProcessFocus(pid, YES);
	if (err != kCGErrorSuccess)
		return err;
	if (token < 0 || notify_set_state(token, (uint64_t) pid) != NOTIFY_STATUS_OK)
		return kCGErrorCannotComplete;
	// Every process that follows the front process (see kCGSFrontProcessNotificationName) asks again.
	notify_post(kCGSFrontProcessNotificationName);
	syncFrontObservers();
	return kCGErrorSuccess;
}

CGError _CGSResignFrontProcess(pid_t pid)
{
	if (pid <= 0)
		return kCGErrorIllegalArgument;

	CGError err = setProcessFocus(pid, NO);
	if (err != kCGErrorSuccess)
		return err;
	notify_post(kCGSFrontProcessNotificationName);
	syncFrontObservers();
	return kCGErrorSuccess;
}

// The window system's input focus moved to a window of this process, or away from the process'
// windows to another client (a Darling process that reports for itself, or one that is not). The
// process reports its own focus, so that the front process is right whichever client takes the focus
// and whether or not the framework above (AppKit) is in use. A process whose policy is prohibited is
// never the front process. Gaining the focus again, or losing what was already given up, changes nothing.
void _CGSNativeFocusReport(BOOL ours)
{
	pid_t self = getpid();

	if (ours)
	{
		pid_t front = 0;

		if (g_ownActivationPolicy == 2)
			return;
		if (reportedFrontProcess(&front) == kCGErrorSuccess && front == self)
			return;
		(void) _CGSSetFrontProcess(self);
	}
	else
	{
		if (!processHasFocus(self))
			return;
		(void) _CGSResignFrontProcess(self);
	}
}

// Whether the application has a menu bar that is shown along the top of the screen when no window of it carries its menu.
static bool g_applicationHasTopMenuBar;

void _CGSSetApplicationHasTopMenuBar(bool has)
{
	g_applicationHasTopMenuBar = has;
}

bool _CGSApplicationHasTopMenuBar(void)
{
	return g_applicationHasTopMenuBar;
}

// Whether no process but this one is known as the front process. A program that is prohibited from being the front one
// still has the focus when its window does, so it is not asked for being the front process itself.
static bool noOtherFrontProcess(pid_t pid)
{
	pid_t front = 0;

	return _CGSGetFrontProcess(&front) != kCGErrorSuccess || front == pid;
}

// Whether the focus that a window of this process leaves by going away stays with the process: no other process is the
// front one, and the application is not hidden.
bool _CGSKeepsFocusWithoutWindow(void)
{
	return !_CGSProcessIsHidden(getpid()) && noOtherFrontProcess(getpid());
}

// The process that owns the menu bar: a libnotify name holds its pid, and the process has marked
// itself (the start time again protects against a reused pid).
static int g_menuBarOwnerToken = -1;

static void registerMenuBarOwnerToken(void)
{
	if (notify_register_check(kCGSMenuBarOwnerNotificationName, &g_menuBarOwnerToken) != NOTIFY_STATUS_OK)
		g_menuBarOwnerToken = -1;
}

static int menuBarOwnerToken(void)
{
	static pthread_once_t once = PTHREAD_ONCE_INIT;
	pthread_once(&once, registerMenuBarOwnerToken);
	return g_menuBarOwnerToken;
}

CGError _CGSSetMenuBarOwnerProcess(pid_t pid)
{
	static pid_t token_pid;
	static int token = -1;

	if (pid <= 0)
		return kCGErrorIllegalArgument;

	int owner = menuBarOwnerToken();
	CGError err = setProcessFlag(kCGSProcessMenuBarPrefix, &token, &token_pid, pid, YES);
	if (err != kCGErrorSuccess)
		return err;
	if (owner < 0 || notify_set_state(owner, (uint64_t) pid) != NOTIFY_STATUS_OK)
		return kCGErrorCannotComplete;
	// The processes that follow the front process follow the menu bar owner too.
	notify_post(kCGSFrontProcessNotificationName);
	return kCGErrorSuccess;
}

CGError _CGSGetMenuBarOwnerProcess(pid_t* pid)
{
	if (pid == NULL)
		return kCGErrorIllegalArgument;

	int token = menuBarOwnerToken();
	uint64_t state = 0;
	if (token < 0 || notify_get_state(token, &state) != NOTIFY_STATUS_OK)
		return kCGErrorCannotComplete;
	if (state == 0 || state > INT32_MAX || !processFlag(kCGSProcessMenuBarPrefix, (pid_t) state))
		return kCGErrorNoneAvailable;

	// The processes that have the focus report it (and their resigning). Once the last process that
	// reported has resigned, another client of the display server has the focus, and no process
	// owns the menu bar then.
	pid_t front = 0;
	if (reportedFrontProcess(&front) != kCGErrorSuccess)
		return kCGErrorNoneAvailable;
	*pid = (pid_t) state;
	return kCGErrorSuccess;
}

// Observers of the front process, in this process. The transitions are detected by comparing the
// front process with the one the observers saw last, whichever process changed it and whether it
// was by a report, a request or the focus leaving: the change is noticed when libnotify delivers
// the name of kCGSFrontProcessNotificationName, and at once, in the calling thread, when this
// process itself reports or requests, so that a caller that goes on to post its own
// notifications finds the observers have run first.
typedef struct
{
	CGSFrontProcessObserver proc;
	void* info;
} FrontObserver;

static pthread_mutex_t g_frontObserverLock = PTHREAD_MUTEX_INITIALIZER;
static FrontObserver g_frontObservers[8];
static unsigned g_frontObserverCount;
static pid_t g_lastFront;
static BOOL g_syncingFront, g_syncFrontAgain;
static int g_frontWatchToken = -1;

static pid_t currentFrontOrNone(void)
{
	pid_t front = 0;
	if (_CGSGetFrontProcess(&front) != kCGErrorSuccess || front <= 0)
		return 0;
	return front;
}

static void runFrontObservers(void)
{
	for (;;)
	{
		FrontObserver observers[8];
		unsigned count;
		pid_t previous, now = currentFrontOrNone();

		pthread_mutex_lock(&g_frontObserverLock);
		if (g_syncingFront)
		{
			// Called from an observer; the loop of the outer call looks again.
			g_syncFrontAgain = YES;
			pthread_mutex_unlock(&g_frontObserverLock);
			return;
		}
		previous = g_lastFront;
		if (previous == now || g_frontObserverCount == 0)
		{
			g_lastFront = now;
			pthread_mutex_unlock(&g_frontObserverLock);
			return;
		}
		g_lastFront = now;
		g_syncingFront = YES;
		g_syncFrontAgain = NO;
		count = g_frontObserverCount;
		memcpy(observers, g_frontObservers, sizeof(observers));
		pthread_mutex_unlock(&g_frontObserverLock);

		for (unsigned i = 0; i < count; i++)
			observers[i].proc(previous, now, observers[i].info);

		pthread_mutex_lock(&g_frontObserverLock);
		g_syncingFront = NO;
		BOOL again = g_syncFrontAgain;
		pthread_mutex_unlock(&g_frontObserverLock);
		if (!again)
			return;
	}
}

static void runFrontObserversWithContext(void* context)
{
	runFrontObservers();
}

static void syncFrontObservers(void)
{
	pthread_mutex_lock(&g_frontObserverLock);
	unsigned count = g_frontObserverCount;
	pthread_mutex_unlock(&g_frontObserverLock);
	if (count == 0)
		return;

	if (pthread_main_np())
		runFrontObservers();
	else
		_CGSPerformOnMainThread(runFrontObserversWithContext, NULL);
}

void _CGSAddFrontProcessObserver(CGSFrontProcessObserver proc, void* info)
{
	if (proc == NULL)
		return;

	pthread_mutex_lock(&g_frontObserverLock);
	if (g_frontObserverCount == sizeof(g_frontObservers) / sizeof(g_frontObservers[0]))
	{
		pthread_mutex_unlock(&g_frontObserverLock);
		return;
	}
	BOOL first = g_frontObserverCount == 0;
	g_frontObservers[g_frontObserverCount].proc = proc;
	g_frontObservers[g_frontObserverCount].info = info;
	g_frontObserverCount++;
	pthread_mutex_unlock(&g_frontObserverLock);

	pid_t now = currentFrontOrNone();
	if (first)
	{
		pthread_mutex_lock(&g_frontObserverLock);
		g_lastFront = now;
		pthread_mutex_unlock(&g_frontObserverLock);
		_CGSWatchNotificationOnMainThread(kCGSFrontProcessNotificationName, &g_frontWatchToken,
			runFrontObserversWithContext, NULL);
	}
	// A process that is the front process when it starts to watch has become it just now.
	if (now == getpid())
		proc(0, now, info);
}

CGError _CGSRequestFrontProcess(pid_t pid, uint32_t options)
{
	if (pid <= 0)
		return kCGErrorIllegalArgument;

	// Before the state changes: a panel of this process that hides when another application is active has the focus until then.
	const BOOL given = giveFocus(pid);

	// The state changes at once and for every process, as on macOS, where GetFrontProcess() and
	// NSWorkspace already answer with the requested process when the call returns. The window
	// system is asked to move the input focus after it; the processes report their focus as
	// before, which keeps the state right when the window system takes another decision.
	pid_t front = 0;
	if (reportedFrontProcess(&front) != kCGErrorSuccess || front != pid)
	{
		CGError err = _CGSSetFrontProcess(pid);
		if (err != kCGErrorSuccess)
			return err;
	}
	if (options & kCGSRequestFrontProcessMenuBarOwner)
	{
		CGError err = _CGSSetMenuBarOwnerProcess(pid);
		if (err != kCGErrorSuccess)
			return err;
	}

	// Whether the windows could be asked to activate is not an error of the request.
	if (!given)
		(void) requestActivation(pid, (options & kCGSRequestFrontProcessFrontWindowOnly) ? kCGSActivateProcessFrontWindowOnly : 0);
	return kCGErrorSuccess;
}

CGSConnection* _CGSConnectionForID(CGSConnectionID connId)
{
	@synchronized(g_connections)
	{
		// not +numberWithInt:, which autoreleases: C callers need not have a pool
		NSNumber* key = [[NSNumber alloc] initWithInt: connId];
		CGSConnection* connection = [g_connections objectForKey: key];

		[key release];
		return connection;
	}
}

static CGSConnectionID localWindowOwner(CGSWindowID windowID)
{
	@synchronized (g_connections)
	{
		for (NSNumber* identifier in g_connections)
		{
			CGS_SCOPED_WINDOW window = [[g_connections objectForKey: identifier] copyWindowForId: windowID];
			if (window != nil)
				return [identifier unsignedIntValue];
		}
	}
	return 0;
}

CGError CGSFindWindowAndOwner(CGSConnectionID cid, CGSWindowID startWindow,
	CGSWindowOrderingMode order, Boolean dragging, const CGPoint* screenPoint,
	CGPoint* windowPoint, CGSWindowID* windowID, CGSConnectionID* owner)
{
	(void)dragging;
	if (!screenPoint || !windowPoint || !windowID ||
		!isfinite(screenPoint->x) || !isfinite(screenPoint->y))
		return kCGErrorIllegalArgument;

	CGSConnection* connection;
	@synchronized (g_connections)
	{
		connection = [[g_connections objectForKey: [NSNumber numberWithInt: cid]] retain];
	}
	if (connection == nil)
		return kCGErrorFailure;

	NSArray<NSDictionary*>* windows = [connection copyWindowDescriptions];
	[connection release];
	// Match the native search: begin at the reference unless the caller asks for the window below it.
	NSUInteger start = 0;
	if (startWindow != 0)
	{
		for (NSUInteger i = 0; i < windows.count; ++i)
		{
			NSDictionary* description = [windows objectAtIndex: i];
			if ([[description objectForKey: (NSString*) kCGWindowNumber] unsignedIntValue] == startWindow &&
				[[description objectForKey: (NSString*) kCGWindowIsOnscreen] boolValue])
			{
				start = i + (order == kCGSOrderBelow);
				break;
			}
		}
	}

	CGPoint point = CGPointMake(trunc(screenPoint->x), trunc(screenPoint->y));
	*windowPoint = point;
	*windowID = 0;
	if (owner)
		*owner = 0;
	for (NSUInteger i = start; i < windows.count; ++i)
	{
		NSDictionary* description = [windows objectAtIndex: i];
		CFDictionaryRef boundsDictionary = (CFDictionaryRef) [description objectForKey: (NSString*) kCGWindowBounds];
		CGRect bounds;
		if (![[description objectForKey: (NSString*) kCGWindowIsOnscreen] boolValue] || !boundsDictionary ||
			!CGRectMakeWithDictionaryRepresentation(boundsDictionary, &bounds) || !CGRectContainsPoint(bounds, point))
			continue;
		*windowID = [[description objectForKey: (NSString*) kCGWindowNumber] unsignedIntValue];
		*windowPoint = CGPointMake(point.x - bounds.origin.x, point.y - bounds.origin.y);
		if (owner && [[description objectForKey: (NSString*) kCGWindowOwnerPID] intValue] == getpid())
			*owner = localWindowOwner(*windowID);
		break;
	}
	[windows release];
	return kCGErrorSuccess;
}

void* _CGSNativeDisplay(CGSConnectionID connId)
{
	return [_CGSConnectionForID(connId) nativeDisplay];
}

static CGSConnection* nativeConnection(void)
{
	CGSConnectionID connId = CGSMainConnectionID();
	return connId != 0 ? _CGSConnectionForID(connId) : nil;
}

CGSNativeConnectionKind _CGSNativeConnectionKind(void)
{
	CGSConnection* connection = nativeConnection();
	return connection != nil ? (CGSNativeConnectionKind) [[connection class] nativeConnectionKind] : CGSNativeConnectionKindNone;
}

void* _CGSNativeConnectionDisplay(void)
{
	CGSConnection* connection = nativeConnection();
	return connection != nil ? [connection nativeDisplay] : NULL;
}

void _CGSSetNativeConnectionObserver(id<CGSNativeConnectionObserver> observer)
{
	[CGSConnection setNativeObserver: observer];
}

void _CGSProcessNativeConnectionEvents(void)
{
	[nativeConnection() processPendingEvents];
}

void* _CGSNativeConnectionKeyboardFocus(void)
{
	return [nativeConnection() keyboardFocus];
}

BOOL _CGSNativeConnectionAnotherClientIsActivated(void)
{
	return [nativeConnection() anotherClientIsActivated];
}

BOOL _CGSNativeConnectionNonactivatingWindowHasFocus(void)
{
	return [nativeConnection() nonactivatingWindowHasFocus];
}

uint64_t _CGSNativeConnectionModifierFlags(void)
{
	return [nativeConnection() modifierFlags];
}

BOOL _CGSNativeConnectionRelativeMouseState(BOOL* requested, CGPoint* frozenRoot)
{
	return [nativeConnection() relativeMouseState: requested frozenRoot: frozenRoot];
}

BOOL _CGSNativeConnectionCarriesApplicationMenuAddress(void)
{
	return [nativeConnection() carriesApplicationMenuAddress];
}

BOOL _CGSNativeConnectionPlacesMenuBar(void)
{
	return [nativeConnection() placesMenuBar];
}

BOOL _CGSNativeConnectionGlobalMenuAvailable(void)
{
	return [nativeConnection() globalMenuAvailable];
}

void _CGSNativeConnectionSetGlobalMenuAvailable(BOOL available)
{
	[nativeConnection() setGlobalMenuAvailable: available];
}

// The DarlingMenuBarStyle preference: the application's domain, then the domain of the framework.
static NSString* menuBarStylePreference(void)
{
	CFStringRef key = CFSTR("DarlingMenuBarStyle");
	CFPropertyListRef value = CFPreferencesCopyAppValue(key, kCFPreferencesCurrentApplication);

	if (value == NULL || CFGetTypeID(value) != CFStringGetTypeID())
	{
		if (value != NULL)
			CFRelease(value);
		value = CFPreferencesCopyAppValue(key, CFSTR("org.darlinghq.AppKit"));
	}
	if (value != NULL && CFGetTypeID(value) != CFStringGetTypeID())
	{
		CFRelease(value);
		value = NULL;
	}
	return [(NSString*) value autorelease];
}

CGSMenuBarStyle _CGSMenuBarStyle(void)
{
	NSString* style = [menuBarStylePreference() lowercaseString];

	if (style == nil)
	{
		CFStringRef key = CFSTR("DarlingInWindowMenuBar");
		Boolean valid = false;
		Boolean flag = CFPreferencesGetAppBooleanValue(key, kCFPreferencesCurrentApplication, &valid);

		if (!valid)
			flag = CFPreferencesGetAppBooleanValue(key, CFSTR("org.darlinghq.AppKit"), &valid);
		return valid && flag ? kCGSMenuBarStyleWindow : kCGSMenuBarStyleAuto;
	}
	if ([style isEqualToString: @"window"])
		return kCGSMenuBarStyleWindow;
	if ([style isEqualToString: @"main"])
		return kCGSMenuBarStyleMainWindow;
	if ([style isEqualToString: @"screen"])
		return kCGSMenuBarStyleScreen;
	return kCGSMenuBarStyleAuto;
}

BOOL _CGSMenuBarUsesWindows(void)
{
	switch (_CGSMenuBarStyle())
	{
		case kCGSMenuBarStyleWindow:
		case kCGSMenuBarStyleMainWindow:
			return YES;
		case kCGSMenuBarStyleScreen:
			// With no window system the menu counts as outside the windows
			if (_CGSNativeConnectionKind() == CGSNativeConnectionKindNone)
				return NO;
			return !(_CGSNativeConnectionPlacesMenuBar() || _CGSNativeConnectionGlobalMenuAvailable());
		default:
			return !_CGSNativeConnectionGlobalMenuAvailable();
	}
}

BOOL _CGSMenuStripOnMainWindowOnly(void)
{
	return _CGSMenuBarStyle() != kCGSMenuBarStyleWindow;
}

// NSApplicationPresentationAutoHideMenuBar and NSApplicationPresentationHideMenuBar
static const unsigned long kCGSPresentationHidesMenuBar = (1 << 2) | (1 << 3);

static unsigned long g_presentationOptions;

unsigned long _CGSPresentationOptions(void)
{
	return __atomic_load_n(&g_presentationOptions, __ATOMIC_RELAXED);
}

void _CGSSetPresentationOptions(unsigned long options)
{
	__atomic_store_n(&g_presentationOptions, options, __ATOMIC_RELAXED);
	CFRunLoopWakeUp(CFRunLoopGetMain());
}

bool _CGSMenuBarHidden(void)
{
	if (_CGSPresentationOptions() & kCGSPresentationHidesMenuBar)
		return YES;

	uint32_t count = 0;
	CGDirectDisplayID displays[16];

	if (CGGetActiveDisplayList(16, displays, &count) != kCGErrorSuccess)
		return NO;
	for (uint32_t i = 0; i < count; i++)
		if (CGDisplayIsCaptured(displays[i]))
			return YES;
	return NO;
}

static NSMutableSet* g_menuBarWindowOwners;

void _CGSMenuBarWindowSetShown(const void* owner, BOOL shown)
{
	CGS_SCOPED_POOL;
	@synchronized([CGSConnection class])
	{
		if (!g_menuBarWindowOwners)
			g_menuBarWindowOwners = [[NSMutableSet alloc] init];

		NSValue* key = [NSValue valueWithPointer: owner];

		if (shown)
			[g_menuBarWindowOwners addObject: key];
		else
			[g_menuBarWindowOwners removeObject: key];
	}
}

BOOL _CGSMenuBarWindowShownByOthers(const void* owner)
{
	CGS_SCOPED_POOL;
	@synchronized([CGSConnection class])
	{
		NSUInteger count = [g_menuBarWindowOwners count];

		return count > 1 || (count == 1 && ![g_menuBarWindowOwners containsObject: [NSValue valueWithPointer: owner]]);
	}
}

// The two processes whose menu bar window reserved space on the screen last: a libnotify name holds their pids, and each has
// marked itself for as long as it does.
#define kCGSProcessMenuBarWindowPrefix "org.darlinghq.process-menubar-window."
static int g_menuBarWindowToken = -1;

static void registerMenuBarWindowToken(void)
{
	if (notify_register_check("org.darlinghq.menubar-window", &g_menuBarWindowToken) != NOTIFY_STATUS_OK)
		g_menuBarWindowToken = -1;
}

static uint64_t menuBarWindowProcesses(void)
{
	static pthread_once_t once = PTHREAD_ONCE_INIT;
	uint64_t pids = 0;

	pthread_once(&once, registerMenuBarWindowToken);
	notify_get_state(g_menuBarWindowToken, &pids);
	return pids;
}

void _CGSMenuBarWindowReservesSpace(BOOL reserves)
{
	@synchronized([CGSConnection class])
	{
		static int windows, token = -1;
		static pid_t token_pid;

		windows += reserves ? 1 : -1;
		if (windows != (reserves ? 1 : 0))
			return;
		setProcessFlag(kCGSProcessMenuBarWindowPrefix, &token, &token_pid, getpid(), reserves);
		uint64_t pids = menuBarWindowProcesses();
		if (reserves && (pid_t) pids != getpid())
			notify_set_state(g_menuBarWindowToken, pids << 32 | (uint32_t) getpid());
	}
}

unsigned _CGSMenuBarWindowCount(void)
{
	uint64_t pids = menuBarWindowProcesses();

	return ((pid_t) pids != 0 && processFlag(kCGSProcessMenuBarWindowPrefix, (pid_t) pids)) +
		(pids >> 32 != 0 && processFlag(kCGSProcessMenuBarWindowPrefix, (pid_t) (pids >> 32)));
}

static NSMutableSet* g_menuStripOwners;

void _CGSMenuStripSetCarried(const void* owner, BOOL carried)
{
	CGS_SCOPED_POOL;
	@synchronized([CGSConnection class])
	{
		if (!g_menuStripOwners)
			g_menuStripOwners = [[NSMutableSet alloc] init];

		NSValue* key = [NSValue valueWithPointer: owner];

		if (carried)
			[g_menuStripOwners addObject: key];
		else
			[g_menuStripOwners removeObject: key];
	}
}

BOOL _CGSMenuStripCarriedByOthers(const void* owner)
{
	CGS_SCOPED_POOL;
	@synchronized([CGSConnection class])
	{
		NSUInteger count = [g_menuStripOwners count];

		return count > 1 || (count == 1 && ![g_menuStripOwners containsObject: [NSValue valueWithPointer: owner]]);
	}
}

// The owners that have a window for the strip, and the order their windows were made main in: most recent first. An
// owner whose window was never made main comes after those, in the order it said it has one.
static NSMutableArray* g_mainStripOwners;
static NSMutableSet* g_mainStripCandidates;

// Asks the main run loop for another pass, where every framework of the process checks its strips again
static void mainStripChoiceChanged(void)
{
	CFRunLoopWakeUp(CFRunLoopGetMain());
}

static void mainStripListsCreate(void)
{
	if (!g_mainStripOwners)
	{
		g_mainStripOwners = [[NSMutableArray alloc] init];
		g_mainStripCandidates = [[NSMutableSet alloc] init];
	}
}

void _CGSMenuStripWindowMadeMain(const void* owner)
{
	CGS_SCOPED_POOL;
	BOOL changed = NO;

	@synchronized([CGSConnection class])
	{
		mainStripListsCreate();

		NSValue* key = [NSValue valueWithPointer: owner];

		if ([g_mainStripOwners count] == 0 || ![[g_mainStripOwners objectAtIndex: 0] isEqual: key])
		{
			[g_mainStripOwners removeObject: key];
			[g_mainStripOwners insertObject: key atIndex: 0];
			changed = YES;
		}
	}
	if (changed)
		mainStripChoiceChanged();
}

void _CGSMenuStripSetHasMainWindow(const void* owner, BOOL has)
{
	CGS_SCOPED_POOL;
	BOOL changed = NO;

	@synchronized([CGSConnection class])
	{
		mainStripListsCreate();

		NSValue* key = [NSValue valueWithPointer: owner];

		if (has != [g_mainStripCandidates containsObject: key])
		{
			changed = YES;
			if (has)
			{
				[g_mainStripCandidates addObject: key];
				if (![g_mainStripOwners containsObject: key])
					[g_mainStripOwners addObject: key];
			}
			else
				[g_mainStripCandidates removeObject: key];
		}
	}
	if (changed)
		mainStripChoiceChanged();
}

BOOL _CGSMenuStripGoesToOwner(const void* owner)
{
	CGS_SCOPED_POOL;
	@synchronized([CGSConnection class])
	{
		NSValue* key = [NSValue valueWithPointer: owner];

		for (NSValue* other in g_mainStripOwners)
		{
			if ([g_mainStripCandidates containsObject: other])
				return [other isEqual: key];
		}
		return NO;
	}
}

void _CGSNativeConnectionPointerWindowsChanged(void)
{
	[nativeConnection() pointerWindowsChanged];
}

void _CGSNativeConnectionSelectTouchInput(unsigned long window)
{
	[nativeConnection() selectTouchInputOnNativeWindow: window];
}

void _CGSNativeConnectionObjectDestroyed(void* object)
{
	[nativeConnection() nativeObjectDestroyed: object];
}

void _CGSNativeConnectionFlushPendingKeyboardEvents(void)
{
	[nativeConnection() flushPendingKeyboardEvents];
}

void* _CGSNativeConnectionPointer(void)
{
	return [nativeConnection() nativePointer];
}

void _CGSNativeConnectionSetPointerSurfacePoint(double x, double y)
{
	[nativeConnection() setPointerSurfacePointX: x y: y];
}

bool _CGSSetCursorHiddenUntilMouseMoves(bool flag)
{
	CGSConnection* connection = nativeConnection();

	if (![connection managesPointer] || ![connection cancelsHiddenUntilMouseMoves])
		return false;
	[connection setCursorHiddenUntilMouseMoves: flag];
	return true;
}

bool _CGSNativeConnectionPointerLocked(void)
{
	return [nativeConnection() pointerLocked];
}

id _CGSNativeConnectionWaylandColorManager(void)
{
	return [nativeConnection() waylandColorManager];
}

id _CGSNativeConnectionWaylandRenderManager(void)
{
	return [nativeConnection() waylandRenderManager];
}

bool _CGSExtendedDynamicRangeAvailable(void)
{
	return [nativeConnection() extendedDynamicRangeAvailable] ? true : false;
}

bool _CGSNativeConnectionDisplaySleepPrevented(void)
{
	return [nativeConnection() displaySleepPrevented];
}

void _CGSNativeConnectionPointerLockTargetChanged(void)
{
	[nativeConnection() pointerLockTargetMayHaveChanged];
}

bool _CGSNativeConnectionIsDisplayOverlayWindow(void* nativeWindow)
{
	return [nativeConnection() isDisplayOverlayNativeWindow: nativeWindow];
}

int _CGSNativeConnectionKeyboardLayoutGroup(CFStringRef* name)
{
	CGSConnection* connection = nativeConnection();
	int group = [connection keyboardLayoutGroup];

	if (name != NULL)
		*name = group >= 0 ? (CFStringRef) [[connection keyboardLayoutName] retain] : NULL;
	return group;
}

void* _CGSNativeWindowForID(CGSConnectionID connId, CGSWindowID winId)
{
	CGSConnection* conn = _CGSConnectionForID(connId);
	CGS_SCOPED_WINDOW window = [conn copyWindowForId: winId];
	return [window nativeWindow];
}

// The surfaces of application windows (see _CGSAddWindowSurface). They are not CGSSurface
// objects: there is no CGS window behind an application window, only a native drawable, so
// the registry keeps what the window server calls need: the ids, the drawable and its size.
typedef struct WindowSurface
{
	CGSSurfaceID surfaceId;
	CGSWindowID windowId;
	void* nativeWindow;
	CGSize size;
	struct WindowSurface* next;
} WindowSurface;

static WindowSurface* g_windowSurfaces = NULL;
static pthread_mutex_t g_windowSurfacesMutex = PTHREAD_MUTEX_INITIALIZER;
// Surface ids of application windows start apart from the ones of CGS windows, which count
// up from 1 on each window.
static CGSSurfaceID g_nextWindowSurfaceId = 0x1000;

CGSSurfaceID _CGSAddWindowSurface(CGSWindowID winId, void* nativeWindow, CGSize size)
{
	WindowSurface* surface = (WindowSurface*) calloc(1, sizeof(WindowSurface));
	if (!surface)
		return 0;
	surface->windowId = winId;
	surface->nativeWindow = nativeWindow;
	surface->size = size;

	pthread_mutex_lock(&g_windowSurfacesMutex);
	surface->surfaceId = g_nextWindowSurfaceId++;
	surface->next = g_windowSurfaces;
	g_windowSurfaces = surface;
	pthread_mutex_unlock(&g_windowSurfacesMutex);
	return surface->surfaceId;
}

void _CGSSetWindowSurfaceSize(CGSSurfaceID surfaceId, CGSize size)
{
	pthread_mutex_lock(&g_windowSurfacesMutex);
	for (WindowSurface* s = g_windowSurfaces; s != NULL; s = s->next)
	{
		if (s->surfaceId == surfaceId)
		{
			s->size = size;
			break;
		}
	}
	pthread_mutex_unlock(&g_windowSurfacesMutex);
}

void _CGSRemoveWindowSurface(CGSSurfaceID surfaceId)
{
	pthread_mutex_lock(&g_windowSurfacesMutex);
	for (WindowSurface** link = &g_windowSurfaces; *link != NULL; link = &(*link)->next)
	{
		if ((*link)->surfaceId == surfaceId)
		{
			WindowSurface* gone = *link;
			*link = gone->next;
			free(gone);
			break;
		}
	}
	pthread_mutex_unlock(&g_windowSurfacesMutex);
}

bool _CGSWindowSurfaceForNativeWindow(void* nativeWindow, CGSConnectionID* connId,
                                      CGSWindowID* winId, CGSSurfaceID* surfaceId)
{
	bool found = false;
	pthread_mutex_lock(&g_windowSurfacesMutex);
	for (WindowSurface* s = g_windowSurfaces; s != NULL; s = s->next)
	{
		if (s->nativeWindow == nativeWindow)
		{
			*connId = _CGSDefaultConnection();
			*winId = s->windowId;
			*surfaceId = s->surfaceId;
			found = true;
			break;
		}
	}
	pthread_mutex_unlock(&g_windowSurfacesMutex);
	return found;
}

// The registered surface of an application window, copied out.
static bool windowSurfaceForIDs(CGSWindowID winId, CGSSurfaceID surfaceId, WindowSurface* out)
{
	bool found = false;
	pthread_mutex_lock(&g_windowSurfacesMutex);
	for (WindowSurface* s = g_windowSurfaces; s != NULL; s = s->next)
	{
		if (s->windowId == winId && s->surfaceId == surfaceId)
		{
			*out = *s;
			found = true;
			break;
		}
	}
	pthread_mutex_unlock(&g_windowSurfacesMutex);
	return found;
}

void* _CGSNativeWindowForSurfaceID(CGSConnectionID connId, CGSWindowID winId, CGSSurfaceID surfaceId)
{
	CGS_SCOPED_POOL;
	CGSConnection* conn = _CGSConnectionForID(connId);
	CGS_SCOPED_WINDOW window = [conn copyWindowForId: winId];
	void* native = [[window surfaceForId: surfaceId] nativeWindow];
	WindowSurface surface;
	if (native == NULL && conn != nil && windowSurfaceForIDs(winId, surfaceId, &surface))
		native = surface.nativeWindow;
	return native;
}

CGError _CGSCreateDisplayOverlayWindow(CGSConnectionID connId, CGRect bounds,
                                       CGSWindowID* winId, void** drawable)
{
	return _CGSCreateDisplayOverlayWindowWithStyle(connId, bounds, 0, winId, drawable);
}

CGError _CGSCreateDisplayOverlayWindowWithStyle(CGSConnectionID connId, CGRect bounds,
                                                uint32_t styleFlags, CGSWindowID* winId, void** drawable)
{
	CGS_SCOPED_POOL;
	if (winId == NULL || drawable == NULL)
		return kCGErrorIllegalArgument;

	CGSConnection* c = _CGSConnectionForID(connId);
	if (!c)
		return kCGErrorInvalidConnection;

	CGSRegionRef region = NULL;
	CGError err = CGSNewRegionWithRect(&bounds, &region);
	if (err != kCGErrorSuccess || region == NULL)
		return kCGErrorIllegalArgument;

	CGSWindow* window = [c newWindow: region];
	CGSRegionRelease(region);
	if (!window)
		return kCGErrorIllegalArgument;

	CGSWindowID wid = window.windowId;
	void* native = NULL;
	err = [window becomeDisplayOverlay: &native];
	// The style is set before the window is shown: it says whether showing it moves the keyboard focus
	if (err == kCGSErrorSuccess && styleFlags != 0)
		err = [window setStyle: styleFlags];
	if (err == kCGSErrorSuccess)
		err = [window orderWindow: kCGSOrderAbove relativeTo: nil];
	if (err != kCGSErrorSuccess)
	{
		[c destroyWindow: wid];
		return err;
	}

	*winId = wid;
	*drawable = native;
	[[NSNotificationCenter defaultCenter]
		postNotificationName: (NSString*) _kCGSDisplayOverlayWindowCreated
		object: nil
		userInfo: [NSDictionary dictionaryWithObject: [NSNumber numberWithUnsignedLong: (uintptr_t) native]
			forKey: @"NativeWindow"]];
	return kCGSErrorSuccess;
}

void CGSSetHotKeyWithExclusion(CGSConnectionID connId, int uid, uint16_t options, uint16_t key, CGSModifierFlags modifierFlags, int exclusion)
{
	[_CGSConnectionForID(connId) setHotKeyWithUID: uid keyCode: key flags: modifierFlags exclusion: exclusion];
}

void CGSSetHotKey(CGSConnectionID connId, int uid, uint16_t options, uint16_t key, CGSModifierFlags modifierFlags)
{
	CGSSetHotKeyWithExclusion(connId, uid, options, key, modifierFlags, 0);
}

bool CGSGetHotKey(CGSConnectionID connId, int uid, uint16_t* options, uint16_t* key, CGSModifierFlags* modifierFlags)
{
	CGKeyCode code = 0;
	CGEventFlags flags = 0;

	if (![_CGSConnectionForID(connId) getHotKeyWithUID: uid keyCode: &code flags: &flags])
		return false;
	if (options)
		*options = 0;
	if (key)
		*key = code;
	if (modifierFlags)
		*modifierFlags = (CGSModifierFlags) flags;
	return true;
}

void CGSRemoveHotKey(CGSConnectionID connId, int uid)
{
	[_CGSConnectionForID(connId) removeHotKeyWithUID: uid];
}

bool CGSIsHotKeyEnabled(CGSConnectionID connId, int uid)
{
	return [_CGSConnectionForID(connId) isHotKeyEnabledWithUID: uid];
}

void CGSSetHotKeyEnabled(CGSConnectionID connId, int uid, bool enabled)
{
	[_CGSConnectionForID(connId) setHotKeyWithUID: uid enabled: enabled];
}

CGError CGSGetGlobalHotKeyOperatingMode(CGSConnectionID connId, int* mode)
{
	CGSConnection* conn = _CGSConnectionForID(connId);

	return conn ? [conn getGlobalHotKeyOperatingMode: mode] : kCGErrorInvalidConnection;
}

CGError CGSSetGlobalHotKeyOperatingMode(CGSConnectionID connId, int mode)
{
	CGSConnection* conn = _CGSConnectionForID(connId);

	return conn ? [conn setGlobalHotKeyOperatingMode: mode] : kCGErrorInvalidConnection;
}

CGError CGSReleaseConnection(CGSConnectionID connId)
{
	NSNumber* num = [NSNumber numberWithInt:connId];

	// The process' main connection is the one the observer's windows live on.
	if ([CGSConnection nativeObserver] != nil && connId == CGSMainConnectionID())
		return kCGSErrorSuccess;

	@synchronized(g_connections)
	{
		if (![g_connections objectForKey: num])
			return kCGErrorInvalidConnection;
		[g_connections removeObjectForKey: num];
	}
	return kCGSErrorSuccess;
}

CGSConnectionID _CGSDefaultConnection(void)
{
	return CGSMainConnectionID();
}

CGSConnectionID CGSDefaultConnectionForThread(void)
{
	return CGSMainConnectionID();
}

CGSConnectionID CGWindowContextGetConnection(CGContextRef context)
{
	(void)context;
	return CGSMainConnectionID();
}

CGSWindowID CGWindowContextGetWindow(CGContextRef context)
{
	(void)context;
	return 0;
}

typedef void *CGPixelAccessRef;

CGPixelAccessRef CGPixelAccessCreate(CGContextRef context, CGRect rect)
{
	(void)context;
	(void)rect;
	return NULL;
}

void CGPixelAccessRelease(CGPixelAccessRef access)
{
	(void)access;
}

int CGPixelAccessLock(CGPixelAccessRef access)
{
	(void)access;
	return 0;
}

void CGPixelAccessUnlock(CGPixelAccessRef access)
{
	(void)access;
}

CGImageRef CGPixelAccessCreateImageFromRect(CGPixelAccessRef access, CGRect rect)
{
	(void)access;
	(void)rect;
	return NULL;
}

CGRect CGPixelAccessTransformRect(CGPixelAccessRef access, CGRect rect)
{
	(void)access;
	return rect;
}

CGPoint CGSCurrentInputPointerPosition(void)
{
	return [_CGSConnectionForID(CGSMainConnectionID()) mouseLocation];
}

static CGError getWindow(CGSConnectionID cid, CGSWindowID wid, CGSWindow** out)
{
	CGSConnection* c = _CGSConnectionForID(cid);
	if (!c)
		return kCGErrorInvalidConnection;

	CGSWindow* window = [c copyWindowForId: wid];
	if (!window)
		return kCGErrorIllegalArgument;

	*out = window;
	return kCGSErrorSuccess;
}

CGError CGSNewWindow(CGSConnectionID conn, CFIndex flags, float x_offset, float y_offset, const CGSRegionRef region, CGSWindowID* windowID)
{
	CGS_SCOPED_POOL;
	CGSConnection* c = _CGSConnectionForID(conn);
	if (!c)
		return kCGErrorInvalidConnection;

	CGSWindow* window = [c newWindow: region];
	if (!window)
		return kCGErrorIllegalArgument;
	
	*windowID = window.windowId;
	return kCGSErrorSuccess;
}

CGSWindow* _CGSNewToplevelWindow(const CGSToplevelAttributes* attributes)
{
	CGSConnection* c = nativeConnection();
	return attributes != NULL ? [c newToplevelWindowWithAttributes: attributes] : nil;
}

NSArray<NSNumber*>* _CGSOrderedToplevelWindowIDs(void)
{
	return [nativeConnection() orderedToplevelWindowIDs];
}

BOOL _CGSToplevelWindowsSupportTranslucency(void)
{
	return [nativeConnection() supportsTranslucentToplevels];
}

CGError CGSReleaseWindow(CGSConnectionID cid, CGSWindowID wid)
{
	CGS_SCOPED_POOL;
	CGSConnection* c = _CGSConnectionForID(cid);
	if (!c)
		return kCGErrorInvalidConnection;
	return [c destroyWindow: wid];
}

CGError CGSSetWindowShape(CGSConnectionID cid, CGSWindowID wid, float x_offset, float y_offset, const CGSRegionRef shape)
{
	CGS_SCOPED_POOL;
	CGS_SCOPED_WINDOW window = nil;
	CGError err = getWindow(cid, wid, &window);

	if (err != kCGSErrorSuccess)
		return err;
	
	return [window setRegion: shape];
}

OSStatus CGSOrderWindow(CGSConnectionID cid, CGSWindowID wid, CGSWindowOrderingMode place, CGSWindowID relativeToWindow)
{
	CGS_SCOPED_POOL;
	CGSConnection* c = _CGSConnectionForID(cid);
	if (!c)
		return kCGErrorInvalidConnection;

	CGS_SCOPED_WINDOW window = [c copyWindowForId: wid];
	if (!window)
		return kCGErrorIllegalArgument;

	CGS_SCOPED_WINDOW relativeTo = [c copyWindowForId: relativeToWindow];
	return [window orderWindow: place relativeTo: relativeTo];
}

CGError _CGSWindowRecordOrigin(CGSConnectionID cid, CGSWindowID wid, const CGPoint *origin)
{
	CGS_SCOPED_POOL;
	CGS_SCOPED_WINDOW window = nil;
	CGError err = getWindow(cid, wid, &window);

	if (err != kCGSErrorSuccess)
		return err;

	return [window recordOrigin: origin];
}

CGError CGSMoveWindow(CGSConnectionID cid, CGSWindowID wid, const CGPoint *window_pos)
{
	CGS_SCOPED_POOL;
	CGS_SCOPED_WINDOW window = nil;
	CGError err = getWindow(cid, wid, &window);
	
	if (err != kCGSErrorSuccess)
		return err;
	
	return [window moveTo: window_pos];
}

extern CGError CGSSetWindowOpacity(CGSConnectionID cid, CGSWindowID wid, bool isOpaque);
extern CGError CGSSetWindowLevel(CGSConnectionID cid, CGSWindowID wid, CGWindowLevel level);

// Window server calls on application windows. There is no separate window
// server: the window id is the AppKit window number, which maps to the
// process's platform window (CGWindow, e.g. the X11 backend window). The
// connection id isn't checked, because applications typically pass
// -[NSGraphicsContext contextID] and every window belongs to this process.

static CGWindow* platformWindowForID(CGSWindowID wid)
{
	return [CGWindow windowWithWindowNumber: wid];
}

// Transforms are recorded and reported back, but not applied: the X11 backend
// has no way to scale or rotate a top-level window. Apps use them for window
// animations, which then simply don't show.
static NSMutableDictionary<NSNumber*, NSValue*>* g_windowTransforms = nil;

CGError CGSSetWindowTransformAtPlacement(CGSConnectionID cid, CGSWindowID wid, int32_t placement, int32_t reserved, CGAffineTransform transform)
{
	if (!platformWindowForID(wid))
		return kCGErrorIllegalArgument;

	NSValue* value = [NSValue valueWithBytes: &transform objCType: @encode(CGAffineTransform)];
	@synchronized([CGWindow class])
	{
		if (!g_windowTransforms)
			g_windowTransforms = [NSMutableDictionary new];
		[g_windowTransforms setObject: value forKey: [NSNumber numberWithUnsignedInt: wid]];
	}
	return kCGSErrorSuccess;
}

CGError CGSGetWindowTransformAtPlacement(CGSConnectionID cid, CGSWindowID wid, int32_t placement, void *reserved, CGAffineTransform *outTransform)
{
	if (!outTransform)
		return kCGErrorIllegalArgument;
	if (!platformWindowForID(wid))
		return kCGErrorIllegalArgument;

	CGAffineTransform transform = CGAffineTransformIdentity;
	@synchronized([CGWindow class])
	{
		NSValue* value = [g_windowTransforms objectForKey: [NSNumber numberWithUnsignedInt: wid]];
		if (value)
			[value getValue: &transform];
	}
	*outTransform = transform;
	return kCGSErrorSuccess;
}

int CGSServerOperationState(int state)
{
	return 0;
}

// The same window lookup and transform record as the AtPlacement calls:
// CGSSetWindowTransform is CGSSetWindowTransformAtPlacement with the default
// placement.
CGError CGSSetWindowTransform(CGSConnectionID cid, CGSWindowID wid, CGAffineTransform transform)
{
	return CGSSetWindowTransformAtPlacement(cid, wid, 0, 0, transform);
}

// Windows are not composited, so they cannot be warped. Removing a warp (a
// NULL mesh) leaves a window as it is and succeeds; anything else is not
// implemented.
CGError CGSSetWindowWarp(CGSConnectionID cid, CGSWindowID wid, int w, int h, float *mesh)
{
	if (!platformWindowForID(wid))
		return kCGErrorIllegalArgument;
	return (mesh == NULL) ? kCGSErrorSuccess : kCGErrorNotImplemented;
}

// Window contents are never captured (see CGDisplayStream), so any shape is
// already excluded from capture.
CGError CGSSetWindowCaptureExcludeShape(CGSConnectionID cid, CGSWindowID wid, CGRegionRef shape)
{
	if (!platformWindowForID(wid))
		return kCGErrorIllegalArgument;
	return kCGSErrorSuccess;
}

CGError CGSGetWindowProperty(CGSConnectionID cid, CGSWindowID wid, CFStringRef key, CFTypeRef *outValue)
{
	CGS_SCOPED_WINDOW window = nil;
	CGError err = getWindow(cid, wid, &window);
	
	if (err != kCGSErrorSuccess)
		return err;
	
	return [window getProperty: key value: outValue];
}

CGError CGSSetWindowProperty(CGSConnectionID cid, CGSWindowID wid, CFStringRef key, CFTypeRef value)
{
	CGS_SCOPED_WINDOW window = nil;
	CGError err = getWindow(cid, wid, &window);
	
	if (err != kCGSErrorSuccess)
		return err;
	
	return [window setProperty: key value: value];
}

// The window comes back too: it owns the surface, and the caller holds it while it uses the surface
CGError getSurface(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID sid, CGSWindow** window, CGSSurface** surface)
{
	CGError err = getWindow(cid, wid, window);
	if (err != kCGSErrorSuccess)
		return err;

	*surface = [*window surfaceForId: sid];
	return (*surface) ? kCGSErrorSuccess : kCGErrorIllegalArgument;
}

CGError CGSAddSurface(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID *sid)
{
	CGS_SCOPED_POOL;
	CGS_SCOPED_WINDOW window = nil;

	CGError err = getWindow(cid, wid, &window);
	if (err != kCGSErrorSuccess)
		return err;
	
	CGSSurface* surface = [window createSurface];
	if (!surface)
		return kCGErrorFailure;
	
	*sid = surface.surfaceId;
	return kCGSErrorSuccess;
}

CGError CGSRemoveSurface(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID sid)
{
	CGS_SCOPED_POOL;
	CGS_SCOPED_WINDOW window = nil;
	CGSSurface* surface;

	CGError err = getSurface(cid, wid, sid, &window, &surface);
	if (err != kCGSErrorSuccess)
		return err;

	[surface invalidate];
	return kCGSErrorSuccess;
}

// Shows or hides a surface of a window. The surface is in the window's drawing, above what the window has drawn,
// when its mode is above (1) or in (2), and out of it when the mode is 0. Below (-1) is not available, as for
// windows, and the surface to order against is not used: a window has no other surfaces than the one OpenGL draws
// to.
CGError CGSOrderSurface(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID sid, int place, int relativeTo)
{
	CGS_SCOPED_POOL;
	CGS_SCOPED_WINDOW window = nil;
	CGSSurface* surface;

	CGError err = getSurface(cid, wid, sid, &window, &surface);
	if (err != kCGSErrorSuccess)
		return err;
	if (place < 0 || place > 2)
		return kCGErrorNotImplemented;

	return [surface setVisible: place != 0];
}

CGError CGSSetSurfaceBounds(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID sid, CGRect rect)
{
	CGS_SCOPED_POOL;
	CGS_SCOPED_WINDOW window = nil;
	CGSSurface* surface;

	CGError err = getSurface(cid, wid, sid, &window, &surface);
	if (err != kCGSErrorSuccess)
		return err;

	return [surface setBounds: rect];
}

// The bounds of one of the application's own windows, by window number, in global display
// coordinates (origin at the top left of the main display). An AppKit window is not a CGS
// window, but its number is a window id like any other, so the window server calls that take
// one see its frame, including the title bar.
static bool applicationWindowBounds(CGSWindowID wid, CGRect* outBounds)
{
	CGWindow* window = platformWindowForID(wid);
	if (!window)
		return false;
	CGRect frame = [window frame];
	if (CGRectIsNull(frame))
		return false;
	// The frame is in AppKit's global space, with the origin at the bottom left of the main display.
	frame.origin.y = CGDisplayBounds(CGMainDisplayID()).size.height - CGRectGetMaxY(frame);
	*outBounds = frame;
	return true;
}

// QUIRK: a failed CGSGetWindowBounds() reports kCGErrorFailure for a window
// that does not exist, and sets the result to CGRectNull. Not documented.
// Evidence: black-box observation on macOS 26.7.3 (tier 2).
// Test: coregraphics-cgs-bounds.c (test_quirk_missing_window_bounds).
CGError CGSGetWindowBounds(CGSConnectionID cid, CGSWindowID wid, CGRect *outBounds)
{
	if (outBounds == NULL)
		return kCGErrorIllegalArgument;

	CGS_SCOPED_WINDOW window = nil;
	CGError err = getWindow(cid, wid, &window);

	if (err == kCGErrorIllegalArgument) {
		if (applicationWindowBounds(wid, outBounds))
			return kCGSErrorSuccess;
		*outBounds = CGRectNull;
		return kCGErrorFailure;
	}
	if (err != kCGSErrorSuccess)
		return err;

	return [window getRect: outBounds];
}

// The bounds last given to CGSSetSurfaceBounds(). QUIRK: until then they are
// CGRectNull. Not documented. Evidence: black-box observation on macOS 26.7.3
// (tier 2). Test: coregraphics-cgs-bounds.c (test_quirk_surface_bounds_null).
CGError CGSGetSurfaceBounds(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID sid, CGRect *outBounds)
{
	CGS_SCOPED_POOL;
	if (outBounds == NULL)
		return kCGErrorIllegalArgument;

	CGS_SCOPED_WINDOW window = nil;
	CGSSurface* surface;
	CGError err = getSurface(cid, wid, sid, &window, &surface);

	if (err == kCGErrorIllegalArgument)
	{
		// A drawable of an application window: it covers its own area, from its origin.
		WindowSurface windowSurface;
		if (windowSurfaceForIDs(wid, sid, &windowSurface))
		{
			*outBounds = CGRectMake(0, 0, windowSurface.size.width, windowSurface.size.height);
			return kCGSErrorSuccess;
		}
	}
	if (err != kCGSErrorSuccess)
		return err;

	return [surface getBounds: outBounds];
}

CGSConnection* _CGSConnectionFromEventRecord(const CGSEventRecordPtr record)
{
	if (!record)
		return nil;
	return _CGSConnectionForID(record->connection);
}

static void simplyFree(CFAllocatorRef allocator, const void* mem)
{
	free((void*) mem);
}

static void createNotifyProcs(void)
{
	CFArrayCallBacks cb = {
		.release = simplyFree,
		.version = 0,
	};
	g_cgsNotifyProc = CFArrayCreateMutable(NULL, 0, &cb);
}

CGError CGSRegisterNotifyProc(CGSNotifyProcPtr proc, CGSNotificationType notificationType, void* private)
{
	static pthread_once_t once = PTHREAD_ONCE_INIT;

	pthread_once(&once, createNotifyProcs);

	NotifyProcEntry* e = (NotifyProcEntry*) malloc(sizeof(NotifyProcEntry));
	e->proc = proc;
	e->notificationType = notificationType;
	e->private = private;

	pthread_mutex_lock(&g_cgsNotifyProcMutex);
	CFArrayAppendValue(g_cgsNotifyProc, e);
	pthread_mutex_unlock(&g_cgsNotifyProcMutex);

	return kCGSErrorSuccess;
}

CGError CGSRemoveNotifyProc(CGSNotifyProcPtr proc, CGSNotificationType notificationType)
{
	if (!g_cgsNotifyProc)
		return kCGSErrorSuccess;

	pthread_mutex_lock(&g_cgsNotifyProcMutex);

	// This code is not too efficient, but it is called so rarely (if ever), it doesn't matter.
	for (CFIndex i = 0; i < CFArrayGetCount(g_cgsNotifyProc); i++)
	{
		NotifyProcEntry* e = (NotifyProcEntry*) CFArrayGetValueAtIndex(g_cgsNotifyProc, i);
		if (e->proc == proc && e->notificationType == notificationType)
		{
			CFArrayRemoveValueAtIndex(g_cgsNotifyProc, i);
			break;
		}
	}

	pthread_mutex_unlock(&g_cgsNotifyProcMutex);

	return kCGSErrorSuccess;
}

// Posts a hot key press or release, as a system-defined event, to the event stream, and tells the
// procs registered for such events. Called by the backends (through -postHotKeyEventForUID:...) on the main run loop.
__attribute__((visibility("hidden")))
void _CGSPostHotKeyEvent(CGSConnectionID connection, int uid, BOOL pressed, CGEventFlags flags, CGPoint location, uint64_t time)
{
	CGSEventRecord record;
	NSMutableArray* procs = [NSMutableArray array];

	memset(&record, 0, sizeof(record));
	record.length = sizeof(record);
	record.type = NX_SYSDEFINED;
	record.location = location;
	record.windowLocation = location;
	record.time = time;
	record.flags = flags;
	record.window = 0;
	record.connection = connection;
	record.data.compound.subType = pressed ? kCGSHotKeyPressedSubtype : kCGSHotKeyReleasedSubtype;
	record.data.compound.misc.L[0] = uid;

	// The procs are called outside the lock: one may register or remove procs
	pthread_mutex_lock(&g_cgsNotifyProcMutex);
	for (CFIndex i = 0; g_cgsNotifyProc && i < CFArrayGetCount(g_cgsNotifyProc); i++)
	{
		NotifyProcEntry* e = (NotifyProcEntry*) CFArrayGetValueAtIndex(g_cgsNotifyProc, i);
		if (e->notificationType == CGSNotificationSingleEventType(NX_SYSDEFINED) || e->notificationType == kCGSNotificationAllEvents)
			[procs addObject: [NSData dataWithBytes: e length: sizeof(*e)]];
	}
	pthread_mutex_unlock(&g_cgsNotifyProcMutex);

	// The hot key is an event of the process like any other: it goes through the event taps into
	// the event stream, which HIToolbox reads (and AppKit through it). The procs registered for
	// system-defined events are told about it as well.
	CGEventRef event = CGEventCreateWithEventRecord(&record, sizeof(record));

	if (event)
	{
		_CGSEventStreamPost(event);
		CFRelease(event);
	}

	for (NSData* entry in procs)
	{
		const NotifyProcEntry* e = [entry bytes];
		e->proc(e->notificationType, &record, sizeof(record), e->private);
	}
}

// The current keyboard layout of the window-system backend: a dictionary with the 'uchr' data
// (key "data", CFData) and the layout's "name" and "fullName" strings, or NULL when the backend has
// no layout (no connection, or a connection that cannot describe one). The caller releases it.
// Used by the Text Input Sources API (HIToolbox).
CFDictionaryRef _CGSCopyCurrentKeyboardLayoutInfo(void)
{
	CGSConnection* connection = _CGSConnectionForID(_CGSDefaultConnection());
	CGSKeyboardLayout* layout = [connection createKeyboardLayout];
	if (!layout || !layout.layout || layout.layoutLength == 0)
	{
		[layout release];
		return NULL;
	}

	CFDataRef data = CFDataCreate(NULL, (const UInt8*) layout.layout, layout.layoutLength);
	NSDictionary* info = [NSDictionary dictionaryWithObjectsAndKeys:
		(id) data, @"data",
		layout.name ? layout.name : @"?", @"name",
		layout.fullName ? layout.fullName : @"?", @"fullName",
		nil];
	CFRelease(data);
	[layout release];
	return (CFDictionaryRef) [info retain];
}
