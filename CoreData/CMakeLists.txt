project(CoreData)

include(darling_framework)

remove_sdk_framework(CoreData)

set(CMAKE_C_FLAGS "${CMAKE_C_FLAGS} \
	-include math.h \
	-include stdlib.h \
	-include CoreFoundation/CoreFoundation.h \
	-include Foundation/Foundation.h \
	-Wno-nonportable-include-path \
	-Wno-deprecated-objc-isa-usage \
	-mmacosx-version-min=10.10"
)

include_directories(
	${CMAKE_SOURCE_DIR}/src/external/icu/icuSources/i18n
	${CMAKE_SOURCE_DIR}/src/external/icu/icuSources/common

	${CMAKE_CURRENT_SOURCE_DIR}
	${CMAKE_SOURCE_DIR}/src/external/sqlite
)

set(CoreData_sources
    CoreDataErrors.m
    NSAtomicStoreCacheNode.m
    NSAtomicStore.m
    NSAttributeDescription.m
    NSBatchDeleteRequest.m
    NSBatchInsertRequest.m
    NSExpressionDescription.m
    NSFetchIndexDescription.m
    NSBatchUpdateRequest.m
    NSEntityDescription.m
    NSEntityMapping.m
    NSFetchedPropertyDescription.m
    NSFetchedResultsController.m
    NSFetchRequest.m
    NSFetchRequestExpression.m
    NSFetchRows.m
    NSInMemoryPersistentStore.m
    NSManagedObjectContext.m
    NSManagedObjectID.m
    NSManagedObject.m
    NSManagedObjectModel.m
    NSManagedObjectMutableSet.m
    NSManagedObjectSetEnumerator.m
    NSManagedObjectSet.m
    NSMappingModel.m
    NSPersistentContainer.m
    NSPersistentStoreDescription.m
    NSPersistentStoreCoordinator.m
    NSPersistentStore.m
    NSPersistentStoreRequest.m
    NSPropertyDescription.m
    NSPropertyMapping.m
    NSOrderedRelationship.m
    NSRelationshipDescription.m
    NSSQLitePersistentStore.m
    NSSQLiteFetch.m
    NSSQLiteLegacy.m
    NSSQLiteRows.m
    NSSQLiteSchema.m
    NSXMLPersistentStore.m
    NSMergeConflict.m
    NSMergePolicy.m
    NSPersistenceUtilities.m
    NSVersionHashes.m
)

# The sources that need the modern Objective-C runtime (automatic property synthesis, Blocks); the ppc slice leaves them out.
set(CoreData_modern_sources
    NSCoreDataAdditions.m
    NSCoreDataConstants.m
    NSCoreDataMigration.m
    NSCoreDataPrivateClasses.m
)

set_source_files_properties(${CoreData_sources} ${CoreData_modern_sources} LANGUAGE C)

set(DYLIB_COMPAT_VERSION "1.0.0")
set(DYLIB_CURRENT_VERSION "752.0.0")

set(FRAMEWORK_VERSION "A")

generate_sdk_framework(CoreData
    VERSION ${FRAMEWORK_VERSION}
    HEADER "include/CoreData"
)

add_separated_framework(CoreData
	FAT
	CURRENT_VERSION
	SOURCES
		${CoreData_sources}
		${CoreData_modern_sources}
	VERSION ${FRAMEWORK_VERSION}
	DEPENDENCIES
		objc
		system
		CoreFoundation
		Foundation
		sqlite3
)

# On macOS the Swift CoreData overlay (NSManagedObjectContext.fetch(_:), perform(schedule:_:), performAndWait(_:) and
# the CocoaError.Code values of CoreData) is part of CoreData.framework, so applications bind its symbols to CoreData.
# CoreData therefore re-exports the overlay, /usr/lib/swift/libswiftCoreData.dylib, which darling-swift builds from source
# (target swiftCoreData) when a Swift toolchain is available (cmake/swift_toolchain.cmake). The same arrangement as
# CoreText: the overlay links against CoreData, so CoreData re-exports an empty placeholder dylib that carries the
# overlay's install name. The overlay exists for the 64-bit slices only; without a Swift toolchain CoreData is built
# without the re-export. The placeholder is an Objective-C file because this directory prefixes every C file with
# Foundation/Foundation.h (CMAKE_C_FLAGS above), which a plain C file cannot parse.
if (SWIFT_TOOLCHAIN_FOUND AND BUILD_TARGET_64BIT)
	set(DYLIB_INSTALL_NAME "/usr/lib/swift/libswiftCoreData.dylib")
	set(DARLING_LIB_64BIT_ONLY TRUE)
	add_darling_library(swiftCoreData_placeholder SHARED swift_overlay_placeholder.m)
	set(DARLING_LIB_64BIT_ONLY FALSE)
	unset(DYLIB_INSTALL_NAME)
	target_link_libraries(swiftCoreData_placeholder system)
	set_target_properties(swiftCoreData_placeholder PROPERTIES
		LINKER_LANGUAGE C
		OUTPUT_NAME "swiftCoreData_placeholder")
	foreach (arch IN LISTS DARLING_ARCHS_64BIT)
		reexport(CoreData_${arch} swiftCoreData_placeholder
			"${CMAKE_CURRENT_BINARY_DIR}/libswiftCoreData_placeholder.dylib")
	endforeach ()
elseif (NOT SWIFT_TOOLCHAIN_FOUND)
	message(STATUS "CoreData: no Swift toolchain, so no Swift overlay to re-export")
endif ()

# The ppc slice (opt-in, see cmake/darling_ppc.cmake). CoreData was public API from Mac OS X 10.4; the API that takes a
# Block, and the queues of contexts (libdispatch), are left out, as no PPC Mac had them.
if (DARLING_PPC)
	set(cd_ppc_mirror "${CMAKE_CURRENT_BINARY_DIR}/ppc-mirror/coredata")
	set(cf_ppc_mirror_dir "${CMAKE_BINARY_DIR}/src/external/corefoundation/ppc-mirror")
	set(fnd_ppc_mirror "${CMAKE_BINARY_DIR}/src/external/foundation/ppc-mirror/foundation")
	set(coredata_ppc_sources "")
	foreach (source IN LISTS CoreData_sources)
		list(APPEND coredata_ppc_sources "${cd_ppc_mirror}/${source}")
	endforeach ()
	darling_ppc_mirror(coredata_ppc_mirror_target "${CMAKE_CURRENT_SOURCE_DIR}" "${cd_ppc_mirror}"
		BYPRODUCTS ${coredata_ppc_sources})
	darling_ppc_library(CoreData
		SOURCES ${coredata_ppc_sources}
		COMPILE_DEPENDS "${cd_ppc_mirror}.stamp" "${cf_ppc_mirror_dir}/corefoundation.stamp" "${fnd_ppc_mirror}.stamp"
		DEFINITIONS -DDEPLOYMENT_TARGET_MACOSX=1 -D__CONSTANT_CFSTRINGS__=1 -D__CONSTANT_STRINGS__=1
			-DOBJC_OLD_DISPATCH_PROTOTYPES=1
		INCLUDE_DIRECTORIES
			"${cd_ppc_mirror}" "${cd_ppc_mirror}/include"
			"${cf_ppc_mirror_dir}/corefoundation" "${cf_ppc_mirror_dir}/corefoundation/include"
			"${fnd_ppc_mirror}/include" "${fnd_ppc_mirror}/include/Foundation"
			"${CMAKE_SOURCE_DIR}/src/external/sqlite"
		COMPILE_OPTIONS
			-x objective-c -fnext-runtime -fobjc-exceptions -fconstant-cfstrings
			-include math.h -include stdlib.h -include CoreFoundation/CoreFoundation.h -include Foundation/Foundation.h
		OUTPUT_NAME CoreData
		INSTALL_NAME /System/Library/Frameworks/CoreData.framework/Versions/A/CoreData
		COMPATIBILITY_VERSION ${DYLIB_COMPAT_VERSION}
		CURRENT_VERSION ${DYLIB_CURRENT_VERSION}
		LIBRARIES system CoreFoundation objc Foundation sqlite3
		STATIC_LIBGCC)
	add_dependencies(CoreData_ppc coredata_ppc_mirror_target cf_ppc_mirror foundation_ppc_mirror_target)
	darling_ppc_merge(CoreData CoreData)
endif ()
