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

#if __BLOCKS__
+ (instancetype) segueWithIdentifier: (NSStoryboardSegueIdentifier) identifier
                              source: (id) sourceController
                         destination: (id) destinationController
                      performHandler: (void (^)(void)) performHandler
{
    NSParameterAssert(performHandler != NULL);
    NSStoryboardSegue *segue = [[[self alloc] initWithIdentifier: identifier
                                                          source: sourceController
                                                     destination: destinationController] autorelease];
    if (segue != nil)
        segue->_performHandler = [performHandler copy];
    return segue;
}
#endif /* __BLOCKS__ */

- (instancetype) initWithIdentifier: (NSStoryboardSegueIdentifier) identifier
                             source: (id) sourceController
                        destination: (id) destinationController
{
    NSParameterAssert(sourceController);
    NSParameterAssert(destinationController);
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
    [_prepareHandler release];
    [super dealloc];
}

// QUIRK: -perform of a segue that has no perform handler raises NSInternalInconsistencyException (a subclass is
// expected to override it). The header does not say what the base class does. Evidence: black-box observation on
// macOS 10.14.4 and 26.7.3 (tier 2); likewise the init and factory methods assert that the source and destination
// controllers (and the handler of the factory) are not nil.
// Test: tests/appkit-wc-progress-textcontent-segue.m
- (void) perform {
    if (_performHandler == NULL) {
        [NSException raise: NSInternalInconsistencyException
                    format: @"Could not perform segue with identifier '%@'. A segue must either have a performHandler or it must override -perform.",
                            _identifier];
    }
#if __BLOCKS__
    [[self retain] autorelease];
    _performHandler();
#endif /* __BLOCKS__ */
}

@end
