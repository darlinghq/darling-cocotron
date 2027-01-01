/*
 Copyright (C) 2026 Lubos Dolezel

 This file is part of Darling.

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

#import <Foundation/Foundation.h>

// Calls callback(context) on the main thread, from its run loop in the common modes, each time the
// libnotify notification name is posted, until the registration is cancelled. The notifications arrive
// as Mach messages on one port. Unlike with notify_register_dispatch on the main queue, an exception
// of the callback reaches the caller of the run loop, and it works without Blocks. Returns NO if the name could not be registered;
// otherwise *token (when token is not NULL) is the registration, for _NSCancelNotifyObservation.
BOOL _NSObserveNotifyNameOnMainRunLoop(const char *name, void (*callback)(void *context), void *context,
                                       int *token);

// Ends a registration: the callback is not called again, also not for a notification already posted
void _NSCancelNotifyObservation(int token);
