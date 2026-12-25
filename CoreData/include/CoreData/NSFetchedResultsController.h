// Copyright (C) 2026 Lubos Dolezel

#import <Foundation/Foundation.h>

@class NSFetchRequest, NSManagedObjectContext;
@protocol NSFetchedResultsControllerDelegate;

typedef NS_ENUM(NSUInteger, NSFetchedResultsChangeType) {
    NSFetchedResultsChangeInsert = 1,
    NSFetchedResultsChangeDelete = 2,
    NSFetchedResultsChangeMove = 3,
    NSFetchedResultsChangeUpdate = 4,
};

@protocol NSFetchedResultsSectionInfo
@property(nonatomic, readonly) NSString *name;
@property(nonatomic, readonly) NSString *indexTitle;
@property(nonatomic, readonly) NSUInteger numberOfObjects;
@property(nonatomic, readonly) NSArray *objects;
@end

@interface NSFetchedResultsController : NSObject {
    NSFetchRequest *_fetchRequest;
    NSManagedObjectContext *_managedObjectContext;
    NSString *_sectionNameKeyPath;
    NSString *_cacheName;
    id<NSFetchedResultsControllerDelegate> _delegate;
    NSArray *_fetchedObjects;
    NSArray *_sections;
    NSMapTable *_sortValues; // of a sectioned controller: each object's sort and section values at the last fetch
    BOOL _observing;
}

- (instancetype) initWithFetchRequest: (NSFetchRequest *) fetchRequest
                 managedObjectContext: (NSManagedObjectContext *) context
                   sectionNameKeyPath: (NSString *) sectionNameKeyPath
                            cacheName: (NSString *) name;

- (BOOL) performFetch: (NSError **) error;

@property(nonatomic, readonly) NSFetchRequest *fetchRequest;
@property(nonatomic, readonly) NSManagedObjectContext *managedObjectContext;
@property(nonatomic, readonly) NSString *sectionNameKeyPath;
@property(nonatomic, readonly) NSString *cacheName;
@property(nonatomic, assign) id<NSFetchedResultsControllerDelegate> delegate;

+ (void) deleteCacheWithName: (NSString *) name;

@property(nonatomic, readonly) NSArray *fetchedObjects;
- (id) objectAtIndexPath: (NSIndexPath *) indexPath;
- (NSIndexPath *) indexPathForObject: (id) object;

- (NSString *) sectionIndexTitleForSectionName: (NSString *) sectionName;
@property(nonatomic, readonly) NSArray *sectionIndexTitles;
@property(nonatomic, readonly) NSArray *sections;
- (NSInteger) sectionForSectionIndexTitle: (NSString *) title atIndex: (NSInteger) sectionIndex;

@end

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
- (NSString *) controller: (NSFetchedResultsController *) controller sectionIndexTitleForSectionName: (NSString *) sectionName;
@end
