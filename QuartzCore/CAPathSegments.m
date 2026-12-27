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

// The part of a segment between two values of t, by splitting it twice (de Casteljau)
static void cutSegment(CAPathSegment *segment, double from, double to) {
    CGPoint *p = segment->points;

    for (int end = 0; end < 2; end++) {
        double t = end == 0 ? to : from / to;
        CGPoint a = pointBetween(p[0], p[1], t), b = pointBetween(p[1], p[2], t), c = pointBetween(p[2], p[3], t);
        CGPoint d = pointBetween(a, b, t), e = pointBetween(b, c, t), f = pointBetween(d, e, t);

        if (end == 0) {
            p[1] = a;
            p[2] = d;
            p[3] = f;
        } else {
            p[0] = f;
            p[1] = e;
            p[2] = c;
        }
    }
}

// The place, or the end of the segment it differs from only by rounding
static double snap(double place, double length, double tolerance) {
    if (fabs(place) < tolerance)
        return 0;
    return fabs(place - length) < tolerance ? length : place;
}

// QUIRK (observed on macOS 26.7.3): the length decides which segment a fraction falls in and how
// far into it, but in a curve that is taken as the parameter of the curve, not as a length.
CGPathRef CAPathCreateRange(CGPathRef path, double start, double end) {
    NSUInteger count = 0;
    CAPathSegment *segments = CAPathCopySegments(path, &count);
    double *lengths = segments != NULL ? malloc(count * sizeof(double)) : NULL;
    double total = 0, passed = 0;
    CGMutablePathRef range = NULL;

    for (NSUInteger i = 0; lengths != NULL && i < count; i++)
        total += lengths[i] = CAPathSegmentLength(&segments[i], 0, NULL);

    if (total == 0 && count > 0) { // only points, which show with round caps
        range = CGPathCreateMutableCopy(path);
    } else if (total > 0) {
        BOOL drawing = NO; // the segment before this one is in the range up to its end
        BOOL whole = NO;   // and so is the subpath from its start

        range = CGPathCreateMutable();
        start *= total;
        end *= total;
        for (NSUInteger i = 0; i < count; i++) {
            CAPathSegment segment = segments[i];
            double length = lengths[i];
            double from = snap(start - passed, length, total * 1e-6);
            double to = snap(end - passed, length, total * 1e-6);

            passed += length;
            if (segment.starts) {
                drawing = NO;
                whole = from <= 0;
            }
            if (from >= length && !(length == 0 && from == 0))
                continue;
            if (to < 0 || (to == 0 && length > 0))
                break;
            if (length > 0 && (from > 0 || to < length))
                cutSegment(&segment, MAX(from / length, 0), MIN(to / length, 1));

            const CGPoint *p = segment.points;
            if (!drawing)
                CGPathMoveToPoint(range, NULL, p[0].x, p[0].y);
            if (segment.closes && whole && to >= length)
                CGPathCloseSubpath(range);
            else if (segment.line)
                CGPathAddLineToPoint(range, NULL, p[3].x, p[3].y);
            else
                CGPathAddCurveToPoint(range, NULL, p[1].x, p[1].y, p[2].x, p[2].y, p[3].x, p[3].y);
            drawing = YES;
        }
    }
    free(lengths);
    free(segments);
    return range;
}
