#import "CAPathSegments.h"
#include <math.h>
#include <stdlib.h>

typedef struct {
    CAPathSegment *segments;
    NSUInteger count, capacity;
    CGPoint start, current;
    BOOL open; // the subpath has a segment
    BOOL failed;
} SegmentList;

static CGPoint pointBetween(CGPoint a, CGPoint b, double fraction) {
    return CGPointMake(a.x + (b.x - a.x) * fraction, a.y + (b.y - a.y) * fraction);
}

static void addElement(void *info, const CGPathElement *element) {
    SegmentList *list = info;
    const CGPoint *p = element->points;
    CAPathSegment segment = {{list->current}};

    switch (element->type) {
    case kCGPathElementMoveToPoint:
        list->start = list->current = p[0];
        list->open = NO;
        return;
    case kCGPathElementAddCurveToPoint:
        segment.points[1] = p[0];
        segment.points[2] = p[1];
        segment.points[3] = p[2];
        break;
    case kCGPathElementAddQuadCurveToPoint:
        segment.points[1] = pointBetween(list->current, p[0], 2 / 3.0);
        segment.points[2] = pointBetween(p[1], p[0], 2 / 3.0);
        segment.points[3] = p[1];
        break;
    default: // a line, or back to the start, which counts even if the path is there already
        segment.line = YES;
        segment.closes = element->type == kCGPathElementCloseSubpath;
        segment.points[3] = segment.closes ? list->start : p[0];
        segment.points[1] = pointBetween(list->current, segment.points[3], 1 / 3.0);
        segment.points[2] = pointBetween(list->current, segment.points[3], 2 / 3.0);
        break;
    }
    segment.starts = !list->open;
    list->open = !segment.closes;
    list->current = segment.points[3];

    if (list->count == list->capacity) {
        NSUInteger capacity = list->capacity * 2 + 8;
        CAPathSegment *segments = realloc(list->segments, capacity * sizeof(*segments));

        if (segments == NULL) {
            list->failed = YES;
            return;
        }
        list->segments = segments;
        list->capacity = capacity;
    }
    list->segments[list->count++] = segment;
}

CAPathSegment *CAPathCopySegments(CGPathRef path, NSUInteger *count) {
    SegmentList list = {0};

    CGPathApply(path, &list, addElement);
    if (list.failed) {
        free(list.segments);
        return NULL;
    }
    *count = list.count;
    return list.segments;
}

CGPoint CAPathSegmentPoint(const CAPathSegment *segment, double t) {
    const CGPoint *p = segment->points;
    double u = 1 - t, a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t;

    return CGPointMake(a * p[0].x + b * p[1].x + c * p[2].x + d * p[3].x,
                       a * p[0].y + b * p[1].y + c * p[2].y + d * p[3].y);
}

double CAPathSegmentAngle(const CAPathSegment *segment, double t) {
    const CGPoint *p = segment->points;
    double u = 1 - t, a = u * u, b = 2 * u * t, c = t * t;
    double x = a * (p[1].x - p[0].x) + b * (p[2].x - p[1].x) + c * (p[3].x - p[2].x);
    double y = a * (p[1].y - p[0].y) + b * (p[2].y - p[1].y) + c * (p[3].y - p[2].y);

    // QUIRK (observed on macOS 26.7.3): 0 where a control point on an end leaves no direction
    return hypot(x, y) < 1e-9 ? 0 : atan2(y, x);
}

double CAPathSegmentLength(const CAPathSegment *segment, double limit, double *t) {
    int steps = segment->line ? 1 : 128;
    CGPoint last = segment->points[0];
    double length = 0;

    for (int i = 1; i <= steps; i++) {
        CGPoint next = CAPathSegmentPoint(segment, (double) i / steps);
        double step = hypot(next.x - last.x, next.y - last.y);

        if (t != NULL && length + step >= limit) {
            *t = (i - 1 + (step > 0 ? (limit - length) / step : 0)) / steps;
            return limit;
        }
        length += step;
        last = next;
    }
    if (t != NULL)
        *t = 1;
    return length;
}
