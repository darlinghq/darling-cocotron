// The targets, data sources and delegates that AppKit objects hold as zeroing weak references

#import <Foundation/Foundation.h>
#import <objc/objc-internal.h>
#import <objc/runtime.h>

// Each method that messages a data source or delegate first loads the weak reference into a local of the ivar's
// name: the object is then held until the autorelease pool drains, and reads nil once its deallocation has begun.
#pragma clang diagnostic ignored "-Wshadow-ivar"
#define LOAD_DATA_SOURCE id const _dataSource = objc_loadWeak(&self->_dataSource)
#define LOAD_DELEGATE id const _delegate = objc_loadWeak(&self->_delegate)

// An owner that is deallocating is stored as nil. So is one that refuses weak references, which is logged once per
// class, because such an owner then hears nothing.
static inline void storeWeakOwner(id *slot, id owner) {
    if (objc_storeWeakOrNil(slot, owner) != nil || owner == nil || _objc_rootIsDeallocating(owner))
        return;
    Class cls = object_getClass(owner);
    SEL logged = sel_registerName("_NSRefusedWeakOwnerLogged");
    if (objc_getAssociatedObject(cls, logged) != nil)
        return;
    objc_setAssociatedObject(cls, logged, (id) cls, OBJC_ASSOCIATION_ASSIGN);
    NSLog(@"%s does not allow weak references: AppKit keeps nil instead of it", class_getName(cls));
}
