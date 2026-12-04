/*
 This file is part of Darling.

 Copyright (C) 2026 Darling Developers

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

#import <AppKit/NSStoryboardSegue.h>

@implementation NSStoryboardSegue

@synthesize identifier = _identifier;
@synthesize sourceController = _sourceController;
@synthesize destinationController = _destinationController;

+ (instancetype) segueWithIdentifier: (NSStoryboardSegueIdentifier) identifier
                              source: (id) sourceController
                         destination: (id) destinationController
                      performHandler: (void (^)(void)) performHandler
{
    NSStoryboardSegue *segue = [[[self alloc] initWithIdentifier: identifier
                                                          source: sourceController
                                                     destination: destinationController] autorelease];
    if (segue != nil)
        segue->_performHandler = [performHandler copy];
    return segue;
}

- (instancetype) init {
    NSStoryboardSegueIdentifier nilIdentifier = nil;
    id nilController = nil;
    return [self initWithIdentifier: nilIdentifier
                             source: nilController
                        destination: nilController];
}

- (instancetype) initWithIdentifier: (NSStoryboardSegueIdentifier) identifier
                             source: (id) sourceController
                        destination: (id) destinationController
{
    if ((self = [super init]) != nil) {
        _identifier = [identifier copy];
        _sourceController = [sourceController retain];
        _destinationController = [destinationController retain];
    }
    return self;
}

- (void) dealloc {
    [_identifier release];
    [_sourceController release];
    [_destinationController release];
    [_performHandler release];
    [super dealloc];
}

- (void) perform {
    if (_performHandler != NULL) {
        [[self retain] autorelease];
        _performHandler();
    }
}

@end
