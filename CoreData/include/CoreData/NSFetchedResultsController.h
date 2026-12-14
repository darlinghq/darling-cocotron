// SPDX-License-Identifier: MIT
// API from the public documentation of NSFetchedResultsController.
#import <Foundation/NSObject.h>
#import <Foundation/NSObjCRuntime.h>
#import <CoreData/NSFetchRequest.h>

@class NSArray, NSString, NSIndexPath, NSManagedObjectContext, NSFetchedResultsController, NSError;

@protocol NSFetchedResultsSectionInfo
@property (nonatomic, readonly) NSString *name;
@property (nonatomic, readonly) NSString *indexTitle;
@property (nonatomic, readonly) NSUInteger numberOfObjects;
@property (nonatomic, readonly) NSArray *objects;
@end

typedef NS_ENUM(NSUInteger, NSFetchedResultsChangeType) {
    NSFetchedResultsChangeInsert = 1,
    NSFetchedResultsChangeDelete = 2,
    NSFetchedResultsChangeMove = 3,
    NSFetchedResultsChangeUpdate = 4
};

@protocol NSFetchedResultsControllerDelegate <NSObject>
@optional
- (void) controller: (NSFetchedResultsController *) controller
    didChangeObject: (id) anObject
        atIndexPath: (NSIndexPath *) indexPath
      forChangeType: (NSFetchedResultsChangeType) type
       newIndexPath: (NSIndexPath *) newIndexPath;
- (void) controller: (NSFetchedResultsController *) controller
   didChangeSection: (id<NSFetchedResultsSectionInfo>) sectionInfo
            atIndex: (NSUInteger) sectionIndex
      forChangeType: (NSFetchedResultsChangeType) type;
- (void) controllerWillChangeContent: (NSFetchedResultsController *) controller;
- (void) controllerDidChangeContent: (NSFetchedResultsController *) controller;
- (NSString *) controller: (NSFetchedResultsController *) controller
        sectionIndexTitleForSectionName: (NSString *) sectionName;
@end

// Fetches with its request, groups the result into sections by sectionNameKeyPath, and re-fetches
// when its context changes. Not kept: the cache (cacheName is recorded only), and the
// per-object and per-section change callbacks; the delegate gets controllerWillChangeContent: and
// controllerDidChangeContent: around each re-fetch.
@interface NSFetchedResultsController<ResultType : id<NSFetchRequestResult>> : NSObject {
    NSFetchRequest *_fetchRequest;
    NSManagedObjectContext *_context;
    NSString *_sectionNameKeyPath;
    NSString *_cacheName;
    id<NSFetchedResultsControllerDelegate> _delegate;
    NSArray *_fetchedObjects;
    NSArray *_sections;
    BOOL _observing;
}

- (instancetype) initWithFetchRequest: (NSFetchRequest<ResultType> *) fetchRequest
                 managedObjectContext: (NSManagedObjectContext *) context
                   sectionNameKeyPath: (NSString *) sectionNameKeyPath
                            cacheName: (NSString *) name;

- (BOOL) performFetch: (NSError **) error;

@property (nonatomic, readonly) NSFetchRequest<ResultType> *fetchRequest;
@property (nonatomic, readonly) NSManagedObjectContext *managedObjectContext;
@property (nonatomic, readonly) NSString *sectionNameKeyPath;
@property (nonatomic, readonly) NSString *cacheName;
@property (nonatomic, assign) id<NSFetchedResultsControllerDelegate> delegate;
@property (nonatomic, readonly) NSArray<ResultType> *fetchedObjects;
@property (nonatomic, readonly) NSArray<id<NSFetchedResultsSectionInfo>> *sections;
@property (nonatomic, readonly) NSArray<NSString *> *sectionIndexTitles;

+ (void) deleteCacheWithName: (NSString *) name;

- (ResultType) objectAtIndexPath: (NSIndexPath *) indexPath;
- (NSIndexPath *) indexPathForObject: (ResultType) object;
- (NSString *) sectionIndexTitleForSectionName: (NSString *) sectionName;
- (NSInteger) sectionForSectionIndexTitle: (NSString *) title atIndex: (NSInteger) sectionIndex;

@end
