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

#import <AppKit/NSPasteboard.h>

// Pasteboard type names. Each older NSXxxPboardType (10.0 - 10.5) has a UTI counterpart
// (NSPasteboardTypeXxx, 10.6), and the two name the same data: a pasteboard stores its types under
// the UTI, and answers to the older name as well. The display backends keep their types in the
// canonical (UTI) spelling by running every type they are given through NSPasteboardCanonicalType()
// and every list they return through NSPasteboardTypesWithAliases().

// The UTI spelling of an older pasteboard type name; any other type is returned unchanged.
NSPasteboardType NSPasteboardCanonicalType(NSPasteboardType type);

// The older spelling of a UTI type that has one, or nil.
NSPasteboardType NSPasteboardLegacyAliasOfType(NSPasteboardType type);

// The canonical form of every type of the list, each followed by its older spelling, duplicates
// dropped. This is the shape of -[NSPasteboard types].
NSArray<NSPasteboardType> *NSPasteboardTypesWithAliases(NSArray<NSPasteboardType> *types);

// The data of a type that -types derives rather than stores: public.file-url on a pasteboard that holds a list
// of file names (NSFilenamesPboardType) is the first file's URL. nil for any other type, or when the pasteboard
// holds no such list. A pasteboard's -dataForType: falls back to this for a type it has no data of its own for.
NSData *NSPasteboardDerivedDataForType(NSPasteboard *pasteboard, NSPasteboardType type);

@interface NSPasteboard (NSPasteboardStoredFileURLs)
// Whether the pasteboard holds public.file-url data of its own, not only what it derives from a list of file
// names. A pasteboard whose types are not stored in CoreFoundation's pasteboard answers from the types it was
// given.
- (BOOL) _storesFileURLs;
@end

// The canonical form of every type of the list, without the older spellings, duplicates dropped.
NSArray<NSPasteboardType> *NSPasteboardCanonicalTypes(NSArray<NSPasteboardType> *types);

// Whether type is the same as, or a subtype of, conformsTo (exact match first, then the UTI hierarchy).
BOOL NSPasteboardTypeConformsTo(NSPasteboardType type, NSPasteboardType conformsTo);

// What NSPasteboardItem needs of the pasteboard that holds it. An item is identified by the
// identifier CoreFoundation's pasteboard gave it; the pasteboards of drag sessions are not backed by
// CoreFoundation and answer nil/NO.
@interface NSPasteboard (NSPasteboardItemSupport)
- (NSArray<NSPasteboardType> *) _typesOfItemID: (uint64_t) identifier;
- (NSData *) _dataForType: (NSPasteboardType) type ofItemID: (uint64_t) identifier;
- (BOOL) _setData: (NSData *) data forType: (NSPasteboardType) type ofItemID: (uint64_t) identifier;
@end

#if __BLOCKS__
// Answers a request to detect patterns or metadata.
void NSPasteboardDetect(BOOL nothing, id empty, void (^handler)(id result, NSError *error));
#endif
