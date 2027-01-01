/*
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

#import <AppKit/NSTextView.h>
#import <Foundation/Foundation.h>

// The object an NSTextView hands out as its text checking controller. It keeps its client; spelling and grammar checking are not
// done here, so every other message is logged and ignored (the catch-all of Cocotron's unimplemented classes).
@interface NSTextCheckingController : NSObject {
    id _client;
}

- (instancetype)initWithClient:(id)client;
- (void)invalidate;   // a no-op: nothing is checked here
// Not retained: it dangles if the controller outlives its text view (the text view owns it).
@property(readonly, assign) id client;

@end

@interface NSTextView (NSTextCheckingController)
@property(readonly, strong) NSTextCheckingController *textCheckingController;
@end
