// Copyright (C) 2026 Lubos Dolezel
//
// An app may change layers on a thread while another one renders them. A frame reads the objects of its layers without
// retaining them, so an object that a setter replaces during a frame is released only when the frames that were open
// then have ended.

#import <CoreFoundation/CoreFoundation.h>
#import <Foundation/NSObject.h>
#include <stdint.h>

// A frame drains its own autorelease pool before it ends: a reference it still held afterwards could be the last one.
// Frames may nest and may overlap between threads. Pass the result to CAFrameEnd.
uint64_t CAFrameBegin(void);
void CAFrameEnd(uint64_t frame);

// Put an already owned value in the slot and give up the one that was there.
void CAReplaceObject(id *slot, id value);
void CAReplaceCFObject(const void **slot, const void *value);

// Give up a reference that a frame may still use.
void CARetireObject(id object);
