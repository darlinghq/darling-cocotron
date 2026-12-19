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

#import <Foundation/Foundation.h>

// For classes that exist so applications can bind them and that implement
// none of their API yet. Put NS_STUB_FORWARDING inside the @implementation:
// the first unimplemented message a class receives is logged, the rest are
// ignored, and every implemented method keeps its real signature.
__attribute__((visibility("hidden"))) void NSStubLogUnimplementedOnce(Class cls, SEL selector);

// Signature with an object result and one object argument per colon of the selector, so the
// forwarding machinery accepts messages that pass arguments and a nil result reads back as zero.
// Floating-point and struct results are not described correctly: a caller expecting one gets zero or garbage.
__attribute__((visibility("hidden"))) NSMethodSignature *NSStubSignatureForSelector(SEL selector);

#define NS_STUB_FORWARDING                                                      \
    -(NSMethodSignature *) methodSignatureForSelector : (SEL) selector {        \
        NSMethodSignature *signature = [super methodSignatureForSelector: selector]; \
        return signature != nil ? signature                                     \
                                : NSStubSignatureForSelector(selector);          \
    }                                                                           \
    -(void) forwardInvocation : (NSInvocation *) invocation {                   \
        NSStubLogUnimplementedOnce([self class], [invocation selector]);        \
        void *nilResult = NULL;                                                 \
        [invocation setReturnValue: &nilResult];                                \
    }
