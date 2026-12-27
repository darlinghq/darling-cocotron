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

// An alert run by an application that is not active has the normal level on screen (macOS 27.3, black box), while its
// window keeps its level. Another program takes the focus, the alert runs, and the window system's state is printed
// for a check from outside: "ALERT active=<n> level=<level>", then the alert stays for a few seconds.

#import <AppKit/AppKit.h>
#include <stdio.h>

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		[NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];

		NSAlert* alert = [[NSAlert alloc] init];

		[alert setMessageText: @"alert-level"];
		[[alert window] setTitle: @"alert-level"];
		for (int i = 1; i <= 2; i++)
			[[NSRunLoop currentRunLoop] addTimer: [NSTimer timerWithTimeInterval: i * 6 target: [NSBlockOperation blockOperationWithBlock: ^{
				printf("ALERT active=%d level=%ld\n", (int) [NSApp isActive], (long) [[alert window] level]);
				fflush(stdout);
				if (i == 2)
					[NSApp stopModal];
			}] selector: @selector(main) userInfo: nil repeats: NO] forMode: NSRunLoopCommonModes];
		[alert runModal];
	}
	return 0;
}
