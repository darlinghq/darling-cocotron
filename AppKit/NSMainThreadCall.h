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

#import <Foundation/NSObject.h>

// Calls the function with the context on the main thread: through the main dispatch queue where there is
// libdispatch, else by a main thread perform in the common run loop modes. With wait, returns after the call
// (the caller must not be the main thread); without, returns at once.
__attribute__((visibility("hidden")))
void NSPerformFunctionOnMainThread(void (*function)(void *context), void *context, BOOL wait);
