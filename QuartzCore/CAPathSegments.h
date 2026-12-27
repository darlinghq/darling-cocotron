#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

// A line or curve of a path as a cubic curve
typedef struct {
    CGPoint points[4];
    BOOL line;
    BOOL starts; // a subpath
    BOOL closes; // it: the line back to its start
} CAPathSegment;

// The segments of a path, to be freed, or NULL if it has none
CAPathSegment *CAPathCopySegments(CGPathRef path, NSUInteger *count);

// Where the segment is at t (0 to 1) and which way it goes there
CGPoint CAPathSegmentPoint(const CAPathSegment *segment, double t);
double CAPathSegmentAngle(const CAPathSegment *segment, double t);

// The length of the segment. Given a t, sets it to the place where the segment is `limit` long.
double CAPathSegmentLength(const CAPathSegment *segment, double limit, double *t);

// The part of a path between two fractions (0 to 1) of its length, or NULL if there is none
CGPathRef CAPathCreateRange(CGPathRef path, double start, double end) CF_RETURNS_RETAINED;
