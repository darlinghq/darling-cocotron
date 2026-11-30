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
 *
 * Needs CGL, which a headless guest provides.
 */
#import <Foundation/Foundation.h>
#import <QuartzCore/CALayer.h>
#import <QuartzCore/CALayerContext.h>
#include <pthread.h>
#include <stdio.h>
#include <unistd.h>

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static unsigned requestsOnMain, requestsOffMain, requestsAfterTeardown;
// Contexts that began their teardown, by address, until another one takes the address.
static NSMutableSet *tornDown;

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
	[super startTimerIfNeeded];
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

int main(void) {
	@autoreleasepool {
		tornDown = [[NSMutableSet alloc] init];

		CALayer *layer = [CALayer layer];
		[layer setBounds: CGRectMake(0, 0, 16, 16)];
		changedLayer = layer;

		TrackingContext *context = [[TrackingContext alloc] initWithFrame: CGRectMake(0, 0, 16, 16)];
		if (context == nil) {
			fprintf(stderr, "SKIP: no CGL context\n");
			return 0;
		}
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
