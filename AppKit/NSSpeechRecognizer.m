/*
 This file is part of Darling.

 Copyright (C) 2027 Lubos Dolezel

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

#import <AppKit/NSSpeechRecognizer.h>
#import <Foundation/Foundation.h>
#import <Foundation/NSLegacyIvarAccess.h>
#import <objc/runtime.h>

@implementation NSSpeechRecognizer

- (NSArray *) commands {
    NSArray *value;
    @synchronized (self) {
        value = [NS_EXTRA(NSSpeechRecognizer, self)->_commands retain];
    }
    return [value autorelease];
}

- (NSString *) displayedCommandsTitle {
    NSString *value;
    @synchronized (self) {
        value = [NS_EXTRA(NSSpeechRecognizer, self)->_title retain];
    }
    return [value autorelease];
}

- (id<NSSpeechRecognizerDelegate>) delegate {
    return objc_loadWeak(&NS_EXTRA(NSSpeechRecognizer, self)->_delegate);
}

- (BOOL) blocksOtherRecognizers {
    BOOL value;
    @synchronized (self) {
        value = NS_EXTRA(NSSpeechRecognizer, self)->_blocksOtherRecognizers;
    }
    return value;
}

- (BOOL) listensInForegroundOnly {
    BOOL value;
    @synchronized (self) {
        value = NS_EXTRA(NSSpeechRecognizer, self)->_listensInForegroundOnly;
    }
    return value;
}

- (void) setCommands: (NSArray *) commands {
    NSArray *copy = [commands copy];
    @synchronized (self) {
        [NS_EXTRA(NSSpeechRecognizer, self)->_commands release];
        NS_EXTRA(NSSpeechRecognizer, self)->_commands = copy;
    }
}

- (void) setDisplayedCommandsTitle: (NSString *) title {
    NSString *copy = [title copy];
    @synchronized (self) {
        [NS_EXTRA(NSSpeechRecognizer, self)->_title release];
        NS_EXTRA(NSSpeechRecognizer, self)->_title = copy;
    }
}

- (void) setDelegate: (id<NSSpeechRecognizerDelegate>) delegate {
    objc_storeWeak(&NS_EXTRA(NSSpeechRecognizer, self)->_delegate, delegate);
}

- (void) setBlocksOtherRecognizers: (BOOL) value {
    @synchronized (self) {
        NS_EXTRA(NSSpeechRecognizer, self)->_blocksOtherRecognizers = value;
    }
}

- (void) setListensInForegroundOnly: (BOOL) value {
    @synchronized (self) {
        NS_EXTRA(NSSpeechRecognizer, self)->_listensInForegroundOnly = value;
    }
}

- (instancetype) init {
    if ((self = [super init])) {
        NS_EXTRA(NSSpeechRecognizer, self)->_listensInForegroundOnly = YES;
    }
    return self;
}

// No speech recognition service is available to listen or signal a command.
- (void) startListening {}
- (void) stopListening {}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSSpeechRecognizer, self)) {
        [NS_EXTRA(NSSpeechRecognizer, self)->_commands release];
        [NS_EXTRA(NSSpeechRecognizer, self)->_title release];
        objc_storeWeak(&NS_EXTRA(NSSpeechRecognizer, self)->_delegate, nil);
    }
    NS_EXTRA_FREE(NSSpeechRecognizer, self);
    [super dealloc];
}

@end
