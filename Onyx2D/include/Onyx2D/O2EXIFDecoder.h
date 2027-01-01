//
//  O2EXIFDecoder.h
//  AppKit
//
//  Created by Airy ANDRE on 22/03/13.
//
//

#import <Foundation/Foundation.h>

@interface O2EXIFDecoder : NSObject {
    NSMutableDictionary *_tags;
}
- (id) initWithBytes: (const uint8_t *) bytes length: (size_t) length;
/* A TIFF stream, as in a PNG eXIf chunk or a TIFF file. ifdOffset is that of
 * the directory to read, 0 for the first one. */
- (id) initWithTIFFBytes: (const uint8_t *) bytes length: (size_t) length ifdOffset: (size_t) ifdOffset;
- (NSMutableDictionary *) tags;
@end
