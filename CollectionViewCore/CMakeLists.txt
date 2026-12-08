project(CollectionViewCore)

include(darling_framework)

set(CMAKE_C_FLAGS "${CMAKE_C_FLAGS} \
	-include math.h \
	-include stdlib.h \
	-include CoreFoundation/CoreFoundation.h \
	-include Foundation/Foundation.h \
	-Wno-nonportable-include-path \
	-Wno-deprecated-objc-isa-usage \
	-mmacosx-version-min=10.10"
)

# The private framework that owns the NSCollectionLayout* classes on macOS. AppKit re-exports it, so an application
# that imports one of them from AppKit binds here. It is the stand-in for plain Darling only: a dyld-cache stage must
# not carry it (no CollectionViewCore.framework in the stage or its framework path, and its install name in the
# stage's cache policy), because the cache's own CollectionViewCore defines the same classes and a second copy
# shadows it. The same rule as the UIFoundation stand-in.
#
# It must not import anything from AppKit, which links and re-exports it. The public declarations stay in AppKit's
# headers (NSCollectionViewCompositionalLayout.h), which is all this code needs from AppKit.
set(CollectionViewCore_sources
	NSCollectionLayout.m
)

set_source_files_properties(${CollectionViewCore_sources} LANGUAGE C)

set(DYLIB_COMPAT_VERSION "1.0.0")
set(DYLIB_CURRENT_VERSION "1.0.0")

set(FRAMEWORK_VERSION "A")

add_framework(CollectionViewCore
	FAT
	CURRENT_VERSION
	PRIVATE
	SOURCES
		${CollectionViewCore_sources}
	VERSION ${FRAMEWORK_VERSION}
	DEPENDENCIES
		objc
		system
		CoreFoundation
		Foundation
)

# The ppc slice (opt-in, see cmake/darling_ppc.cmake). On Mac OS X 10.4 and 10.5 there were no compositional
# layouts (10.15): AppKit's ppc slice re-exports this one, as its other slices do; the API that takes a Block is left
# out.
if (DARLING_PPC)
	set(collectionviewcore_ppc_mirror "${CMAKE_CURRENT_BINARY_DIR}/ppc-mirror/collectionviewcore")
	set(cf_ppc_mirror_dir "${CMAKE_BINARY_DIR}/src/external/corefoundation/ppc-mirror")
	set(fnd_ppc_mirror "${CMAKE_BINARY_DIR}/src/external/foundation/ppc-mirror/foundation")
	set(appkit_headers_ppc_mirror "${CMAKE_BINARY_DIR}/src/external/cocotron/ppc-mirror/appkit-include")
	set(qc_ppc_mirror "${CMAKE_BINARY_DIR}/src/external/cocotron/QuartzCore/ppc-mirror/quartzcore")
	set(collectionviewcore_ppc_sources "")
	foreach (source IN LISTS CollectionViewCore_sources)
		list(APPEND collectionviewcore_ppc_sources "${collectionviewcore_ppc_mirror}/${source}")
	endforeach ()
	darling_ppc_mirror(collectionviewcore_ppc_mirror_target "${CMAKE_CURRENT_SOURCE_DIR}" "${collectionviewcore_ppc_mirror}"
		BYPRODUCTS ${collectionviewcore_ppc_sources})
	darling_ppc_library(CollectionViewCore
		SOURCES ${collectionviewcore_ppc_sources}
		COMPILE_DEPENDS "${collectionviewcore_ppc_mirror}.stamp" "${appkit_headers_ppc_mirror}.stamp"
			"${qc_ppc_mirror}.stamp"
			"${cf_ppc_mirror_dir}/corefoundation.stamp" "${fnd_ppc_mirror}.stamp"
		DEFINITIONS -DDEPLOYMENT_TARGET_MACOSX=1 -D__CONSTANT_CFSTRINGS__=1 -D__CONSTANT_STRINGS__=1
			-DOBJC_OLD_DISPATCH_PROTOTYPES=1
		INCLUDE_DIRECTORIES
			"${collectionviewcore_ppc_mirror}" "${appkit_headers_ppc_mirror}" "${qc_ppc_mirror}/include"
			"${cf_ppc_mirror_dir}/corefoundation" "${cf_ppc_mirror_dir}/corefoundation/include"
			"${fnd_ppc_mirror}/include" "${fnd_ppc_mirror}/include/Foundation"
		COMPILE_OPTIONS
			-x objective-c -fnext-runtime -fobjc-exceptions -fconstant-cfstrings
			-include math.h -include stdlib.h -include CoreFoundation/CoreFoundation.h -include Foundation/Foundation.h
		OUTPUT_NAME CollectionViewCore
		INSTALL_NAME /System/Library/PrivateFrameworks/CollectionViewCore.framework/Versions/A/CollectionViewCore
		COMPATIBILITY_VERSION ${DYLIB_COMPAT_VERSION}
		CURRENT_VERSION ${DYLIB_CURRENT_VERSION}
		LIBRARIES system CoreFoundation objc Foundation
		STATIC_LIBGCC)
	add_dependencies(CollectionViewCore_ppc collectionviewcore_ppc_mirror_target appkit_headers_ppc_mirror_target
		quartzcore_ppc_mirror_target cf_ppc_mirror foundation_ppc_mirror_target)
	darling_ppc_merge(CollectionViewCore CollectionViewCore)
endif ()
