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

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Public API: macOS 10.12.2. Declarations from the public NSScrubberLayout.h header. Defaults
// (alpha 1, zero frame, itemIndex -1 from -init) observed on macOS 26.1.
@interface NSScrubberLayoutAttributes : NSObject <NSCopying> {
    NSInteger _itemIndex;
    NSRect _frame;
    CGFloat _alpha;
}

@property NSInteger itemIndex;
@property NSRect frame;
@property CGFloat alpha;

+ (instancetype) layoutAttributesForItemAtIndex: (NSInteger) index;

@end

NS_ASSUME_NONNULL_END
