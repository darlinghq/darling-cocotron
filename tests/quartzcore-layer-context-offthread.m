/*
 * A layer changed from a thread other than the main one asks its CALayerContext
 * for a frame without messaging the context from that thread: a layer does not
 * retain its context, which clears the layer's pointer while it is torn down on
 * the main thread, so a message sent from another thread can reach a context
 * that is being freed (and a perform it posts retains one that is beyond
 * saving).
 *
 * Part 1: every request that reaches the context from changes made on another
 * thread arrives on the main thread, and none is lost.
 * Part 2: while another thread keeps changing a layer, the main thread keeps
 * giving that layer new contexts and releasing the old ones. No request reaches
 * a context after it began to be torn down.
 * Part 3 (runs first): many changes make one request, and the last change
 * still gets a frame, wherever the main thread is when it is made. A layer
 * that is released with a request pending is freed after it.
 *
 * Needs CGL, which a headless guest provides.
 */
#import <Foundation/Foundation.h>
#import <QuartzCore/CALayer.h>
#import <QuartzCore/CALayerContext.h>
#import <QuartzCore/CATransaction.h>
#include <pthread.h>
#include <stdio.h>
#include <unistd.h>

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static unsigned requestsOnMain, requestsOffMain, requestsAfterTeardown;
// Contexts that began their teardown, by address, until another one takes the address.
static NSMutableSet *tornDown;

// Where the main thread is when the other thread makes a change.
enum { NOWHERE, BEFORE_REQUEST, AFTER_REQUEST, BEFORE_FRAME, AFTER_FRAME, PLACES };
static int place;
static void changeAt(int here);
// The border width of the layer when the latest frame began.
static CGFloat widthInFrame;

@interface TrackingContext : CALayerContext
@end

@implementation TrackingContext

- initWithFrame: (CGRect) rect {
	self = [super initWithFrame: rect];
	if (self != nil) {
		pthread_mutex_lock(&lock);
		[tornDown removeObject: [NSValue valueWithPointer: self]];
		pthread_mutex_unlock(&lock);
	}
	return self;
}

- (void) startTimerIfNeeded {
	pthread_mutex_lock(&lock);
	if ([NSThread isMainThread])
		requestsOnMain++;
	else
		requestsOffMain++;
	if ([tornDown containsObject: [NSValue valueWithPointer: self]])
		requestsAfterTeardown++;
	pthread_mutex_unlock(&lock);
	changeAt(BEFORE_REQUEST);
	[super startTimerIfNeeded];
	changeAt(AFTER_REQUEST);
}

- (void) timer: (NSTimer *) timer {
	changeAt(BEFORE_FRAME);
	widthInFrame = [[self layer] borderWidth];
	[super timer: timer];
	changeAt(AFTER_FRAME);
}

- (void) dealloc {
	pthread_mutex_lock(&lock);
	[tornDown addObject: [NSValue valueWithPointer: self]];
	pthread_mutex_unlock(&lock);
	[super dealloc];
}

@end

static int failures;

static void expect(BOOL ok, const char *what) {
	if (!ok) {
		fprintf(stderr, "FAIL: %s\n", what);
		failures++;
	}
}

static void spin(NSTimeInterval seconds) {
	[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static CALayer *changedLayer;
static volatile BOOL stopChanging;
static unsigned changes;

static void *changeLayer(void *unused) {
	@autoreleasepool {
		float opacity = 0.5;
		while (!stopChanging) {
			@autoreleasepool {
				opacity = opacity == 0.5 ? 1 : 0.5;
				[changedLayer setOpacity: opacity];
				[changedLayer setNeedsDisplay];
				changes += 2;
			}
		}
	}
	return NULL;
}

// Without actions, whose animations would keep the frames coming.
static void changeWidth(CGFloat width) {
	[CATransaction begin];
	[CATransaction setDisableActions: YES];
	[changedLayer setBorderWidth: width];
	[CATransaction commit];
}

static void *setWidth(void *width) {
	@autoreleasepool {
		changeWidth(*(CGFloat *) width);
	}
	return NULL;
}

static void setWidthOnOtherThread(CGFloat width) {
	pthread_t thread;
	pthread_create(&thread, NULL, setWidth, &width);
	pthread_join(thread, NULL);
}

static void changeAt(int here) {
	if (here != place)
		return;
	place = NOWHERE;
	setWidthOnOtherThread(100 + here);
}

static int deallocated;

@interface CountedLayer : CALayer
@end

@implementation CountedLayer
- (void) dealloc {
	deallocated += [NSThread isMainThread] ? 1 : 100;
	[super dealloc];
}
@end

static void *setWidths(void *count) {
	@autoreleasepool {
		for (int i = 1; i <= *(int *) count; i++)
			changeWidth(i);
	}
	return NULL;
}

static void testRequests(void) {
	CALayer *layer = [[CountedLayer alloc] init];
	[layer setBounds: CGRectMake(0, 0, 16, 16)];
	changedLayer = layer;
	TrackingContext *context = [[TrackingContext alloc] initWithFrame: CGRectMake(0, 0, 16, 16)];
	[context setLayer: layer];
	spin(0.2);

	requestsOnMain = 0;
	int count = 5000;
	pthread_t thread;
	pthread_create(&thread, NULL, setWidths, &count);
	pthread_join(thread, NULL);
	spin(0.5);
	printf("%d changes made %u requests\n", count, requestsOnMain);
	expect(requestsOnMain == 1, "changes make one request until it is handled");
	expect(widthInFrame == count, "the last of many changes gets a frame");

	static const char *const names[PLACES] = {NULL, "before the timer is started", "after the timer is started",
	                                          "before a frame", "after a frame"};
	for (int i = NOWHERE + 1; i < PLACES; i++) {
		place = i;
		setWidthOnOtherThread(50);
		spin(0.2);
		if (place != NOWHERE || widthInFrame != 100 + i)
			fprintf(stderr, "a change %s gets no frame\n", names[i]);
		expect(place == NOWHERE && widthInFrame == 100 + i, "a change during a request or a frame gets a frame");
	}

	// Series of changes whose last one comes at any moment of the main thread's work.
	int lost = 0;
	for (int i = 0; i < 300; i++) {
		@autoreleasepool {
			count = 1000 + i * 7;
			pthread_create(&thread, NULL, setWidths, &count);
			spin(0.005);
			pthread_join(thread, NULL);
			spin(0.04);
			lost += widthInFrame != count;
		}
	}
	if (lost > 0)
		fprintf(stderr, "the last change got no frame in %d of 300 series\n", lost);
	expect(lost == 0, "the last of a series of changes gets a frame");

	// The layer goes while its request is pending.
	setWidthOnOtherThread(50);
	[context setLayer: nil];
	[layer release];
	changedLayer = nil;
	expect(deallocated == 0, "a pending request keeps the layer");
	spin(0.1);
	expect(deallocated == 1, "the layer is freed on the main thread after its request");
	[context invalidate];
	[context release];
}

int main(void) {
	@autoreleasepool {
		tornDown = [[NSMutableSet alloc] init];

		CALayer *layer = [CALayer layer];
		[layer setBounds: CGRectMake(0, 0, 16, 16)];

		TrackingContext *context = [[TrackingContext alloc] initWithFrame: CGRectMake(0, 0, 16, 16)];
		if (context == nil) {
			fprintf(stderr, "SKIP: no CGL context\n");
			return 0;
		}
		testRequests();

		changedLayer = layer;
		[context setLayer: layer];
		spin(0.2);

		// Part 1
		pthread_mutex_lock(&lock);
		requestsOnMain = requestsOffMain = 0;
		pthread_mutex_unlock(&lock);
		pthread_t thread;
		stopChanging = NO;
		changes = 0;
		pthread_create(&thread, NULL, changeLayer, NULL);
		usleep(100000);
		stopChanging = YES;
		pthread_join(thread, NULL);
		spin(0.2);
		expect(changes > 0, "the thread changed the layer");
		expect(requestsOffMain == 0, "changes made on another thread reach the context only on the main thread");
		expect(requestsOnMain > 0, "changes made on another thread still request a frame");
		[context invalidate];
		[context release];
		spin(0.1);

		// A layer without a context has nobody to ask, from any thread. Requests posted before
		// the context went away are delivered first.
		spin(0.5);
		pthread_mutex_lock(&lock);
		requestsOnMain = requestsOffMain = 0;
		pthread_mutex_unlock(&lock);
		stopChanging = NO;
		pthread_create(&thread, NULL, changeLayer, NULL);
		usleep(50000);
		stopChanging = YES;
		pthread_join(thread, NULL);
		spin(0.1);
		expect(requestsOnMain == 0 && requestsOffMain == 0, "a layer without a context requests nothing");

		// Part 2
		pthread_mutex_lock(&lock);
		requestsOnMain = requestsOffMain = requestsAfterTeardown = 0;
		pthread_mutex_unlock(&lock);
		stopChanging = NO;
		pthread_create(&thread, NULL, changeLayer, NULL);
		NSDate *end = [NSDate dateWithTimeIntervalSinceNow: 3];
		unsigned contexts = 0;
		while ([end timeIntervalSinceNow] > 0) {
			@autoreleasepool {
				TrackingContext *c = [[TrackingContext alloc] initWithFrame: CGRectMake(0, 0, 16, 16)];
				[c setLayer: layer];
				// the layer is the thread's to change, the context only lives briefly
				[c invalidate];
				[c release];
				contexts++;
				spin(0.001);
			}
		}
		stopChanging = YES;
		pthread_join(thread, NULL);
		spin(0.1);
		expect(contexts > 5, "contexts were replaced while the layer changed");
		expect(requestsAfterTeardown == 0, "no request reached a context after its teardown began");
		expect(requestsOffMain == 0, "no request reached a context from another thread");
	}
	if (failures == 0)
		printf("PASS\n");
	return failures ? 1 : 0;
}
