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

// The UUID of a display, made from what tells the display apart. Plain C so that tests can compile it alone.
#ifndef CG_DISPLAY_UUID_H
#define CG_DISPLAY_UUID_H

#include <CommonCrypto/CommonDigest.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

typedef struct {
    bool hasEDID;                      // vendor, model and serial are the monitor's own
    uint32_t vendor, model, serial;    // serial 0: the monitor gives none
    const char *connector;             // the window system's name of the output, or NULL
    uint32_t unit;                     // CGDisplayUnitNumber(), different for every connected display
} CGDisplayIdentity;

// The UUID of displays[index] among the connected displays. A monitor that has a serial number of its own keeps its
// UUID whatever output it is connected to. Without one, or when another connected monitor gives the same numbers,
// the output is part of the identity, so that two identical monitors differ.
// The UUID is a version 5 (SHA-1) name-based one (RFC 4122) in a name space of our own, so the serial number is not
// readable from it.
static inline void CGDisplayIdentityUUIDBytes(const CGDisplayIdentity *displays, size_t count, size_t index,
                                              uint8_t uuid[16])
{
    static const uint8_t nameSpace[16] = {0x9e, 0xac, 0x87, 0x4d, 0x4a, 0xd7, 0x4f, 0x2d,
                                          0xbb, 0xba, 0x0b, 0xbb, 0xe2, 0xec, 0xaf, 0x25};
    const CGDisplayIdentity *self = &displays[index];
    bool needsOutput = !self->hasEDID || self->serial == 0;

    for (size_t i = 0; !needsOutput && i < count; i++) {
        needsOutput = i != index && displays[i].hasEDID && displays[i].vendor == self->vendor &&
                      displays[i].model == self->model && displays[i].serial == self->serial;
    }

    char output[300] = "";
    if (needsOutput) {
        if (self->connector != NULL && self->connector[0] != '\0')
            snprintf(output, sizeof output, "output:%s", self->connector);
        else
            snprintf(output, sizeof output, "unit:%u", (unsigned) self->unit);
    }

    char name[360];
    if (self->hasEDID)
        snprintf(name, sizeof name, "edid:%u:%u:%u:%s", (unsigned) self->vendor, (unsigned) self->model,
                 (unsigned) self->serial, output);
    else
        snprintf(name, sizeof name, "%s", output);

    uint8_t digest[CC_SHA1_DIGEST_LENGTH];
    CC_SHA1_CTX context;
    CC_SHA1_Init(&context);
    CC_SHA1_Update(&context, nameSpace, sizeof nameSpace);
    CC_SHA1_Update(&context, name, (CC_LONG) strlen(name));
    CC_SHA1_Final(digest, &context);

    memcpy(uuid, digest, 16);
    uuid[6] = (uuid[6] & 0x0f) | 0x50;
    uuid[8] = (uuid[8] & 0x3f) | 0x80;
}

#endif
