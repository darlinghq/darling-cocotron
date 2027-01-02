/* Copyright (c) 2006-2007 Christopher J. W. Lloyd

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */
#import <AppKit/NSRaise.h>
#import <AppKit/NSUserDefaultsController.h>
#import <AppKit/NSUserDefaultsControllerProxy.h>
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSCoder.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSString.h>
#import <Foundation/NSUserDefaults.h>
#include <pthread.h>

static NSUserDefaultsController *gSharedUserDefaultsController = nil;
static pthread_once_t gSharedUserDefaultsControllerOnce = PTHREAD_ONCE_INIT;

static void initSharedUserDefaultsController(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    gSharedUserDefaultsController =
            [[NSUserDefaultsController alloc] initWithDefaults: nil
                                                 initialValues: nil];
    [pool release];
}

@implementation NSUserDefaultsController

+ sharedUserDefaultsController {
    pthread_once(&gSharedUserDefaultsControllerOnce,
                 initSharedUserDefaultsController);
    return gSharedUserDefaultsController;
}

- initWithDefaults: (NSUserDefaults *) defaults
        initialValues: (NSDictionary *) values
{
    if ((self = [super init]) == nil)
        return nil;

    if (defaults == nil)
        defaults = [NSUserDefaults standardUserDefaults];

    _defaults = [defaults retain];
    _initialValues = [values copy];
    _appliesImmediately = YES;
    _valueProxy =
            [[NSUserDefaultsControllerProxy alloc] initWithController: self];

    return self;
}

- init {
    return [self initWithDefaults: nil initialValues: nil];
}

- (void) dealloc {
    [_valueProxy invalidate];
    [_valueProxy release];
    [_defaults release];
    [_initialValues release];
    [super dealloc];
}

- (NSUserDefaults *) defaults {
    return _defaults;
}

- (NSDictionary *) initialValues {
    return _initialValues;
}

- (BOOL) appliesImmediately {
    return _appliesImmediately;
}

- (void) setInitialValues: (NSDictionary *) values {
    values = [values copy];
    [_initialValues release];
    _initialValues = values;
    [_valueProxy _setInitialValues: values];
}

- (void) setAppliesImmediately: (BOOL) flag {
    _appliesImmediately = flag;
    [_valueProxy _setAppliesImmediately: flag];
}

- (id) values {
    return _valueProxy;
}

- (id) initWithCoder: (id) coder {
    if (![coder allowsKeyedCoding]) {
        NSUnimplementedMethod();
    } else {
        BOOL sharedInstance = [coder decodeBoolForKey: @"NSSharedInstance"];
        if (sharedInstance) {
            [self release];
            // Be sure to retain the shared object - the caller must be able to
            // call release on it when done
            self = [[NSUserDefaultsController sharedUserDefaultsController]
                    retain];
        } else {
            self = [self init];
        }
    }
    return self;
}

- (BOOL) hasUnappliedChanges {
    return [_valueProxy hasUnappliedChanges];
}

- (void) save: sender {
    [_valueProxy save];
}

- (void) revert: sender {
    [_valueProxy revert];
}

- (void) revertToInitialValues: sender {
    [_valueProxy revertToInitialValues];
}

+ (void) awakeAfterUsingCoder: (NSCoder *) coder {
    NSUnimplementedMethod();
}

@end
