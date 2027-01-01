// Copyright (C) 2026 Lubos Dolezel
//
// Showing a floating window does not take the focus from the document window (Window Manager Reference: a floating window
// is not activated, and is not the active window). A program that shows its palettes when a document window is activated
// and hides them when it is deactivated sees one activation, not an endless exchange. Needs a window system with a window
// manager.
#include <Carbon/Carbon.h>
#include <stdio.h>

static WindowRef g_palette;
static int g_activations, g_deactivations;

static OSStatus handler(EventHandlerCallRef call, EventRef event, void* context)
{
	if (GetEventKind(event) == kEventWindowActivated)
	{
		g_activations++;
		ShowWindow(g_palette);
	}
	else
	{
		g_deactivations++;
		HideWindow(g_palette);
	}
	return eventNotHandledErr;
}

static void pump(double seconds)
{
	CFAbsoluteTime end = CFAbsoluteTimeGetCurrent() + seconds;
	EventRecord record;

	while (CFAbsoluteTimeGetCurrent() < end)
		WaitNextEvent(everyEvent, &record, 2, NULL);
}

int main(void)
{
	ProcessSerialNumber process = { 0, kCurrentProcess };
	Rect bounds = { 100, 100, 300, 400 }, side = { 100, 450, 300, 520 };
	WindowRef document = NULL;
	EventTypeSpec specs[] = { { kEventClassWindow, kEventWindowActivated }, { kEventClassWindow, kEventWindowDeactivated } };

	TransformProcessType(&process, kProcessTransformToForegroundApplication);
	SetFrontProcess(&process);
	CreateNewWindow(kDocumentWindowClass, kWindowStandardDocumentAttributes, &bounds, &document);
	CreateNewWindow(kFloatingWindowClass, kWindowStandardFloatingAttributes, &side, &g_palette);
	InstallEventHandler(GetWindowEventTarget(document), NewEventHandlerUPP(handler), 2, specs, NULL, NULL);
	ShowWindow(document);
	pump(4);
	printf("activations %d, deactivations %d\n", g_activations, g_deactivations);
	int failed = g_activations < 1 || g_activations > 3 || g_deactivations > 2;
	puts(failed ? "FAILED" : "PASSED");
	return failed;
}
