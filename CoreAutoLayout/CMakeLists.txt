project(CoreAutoLayout)

include(darling_framework)

# The Auto Layout model classes (NSLayoutConstraint, NSLayoutAnchor and its subclasses, the visual format
# parser and the constraint subclasses AppKit's nib loading and views make) and the layout engine that AppKit
# and UIKitCore both use. As on macOS, CoreAutoLayout sits below them: views and layout guides are reached
# only through selectors (DarlingLayoutItem.h).
set(CMAKE_C_FLAGS "${CMAKE_C_FLAGS} \
	-include math.h \
	-include stdlib.h \
	-include CoreFoundation/CoreFoundation.h \
	-include Foundation/Foundation.h \
	-Wno-nonportable-include-path \
	-Wno-deprecated-objc-isa-usage \
	-mmacosx-version-min=10.10"
)

set(CoreAutoLayout_sources
	NSLayoutConstraint.m
	NSLayoutAnchor.m
	NSAutoresizingMaskLayoutConstraint.m
	NSContentSizeLayoutConstraint.m
	NSIBPrototypingLayoutConstraint.m
	NSDictionaryOfVariableBindings.m
)

set_source_files_properties(${CoreAutoLayout_sources} PROPERTIES LANGUAGE C)

# The engine is Objective-C++ over the Kiwi constraint solver (third_party/kiwi), which reports what cannot be
# solved with C++ exceptions.
set_source_files_properties(DarlingLayout.mm PROPERTIES LANGUAGE CXX COMPILE_FLAGS "-std=c++14 -fexceptions")
set_source_files_properties(DarlingLayoutCatch.cpp PROPERTIES COMPILE_FLAGS "-std=c++14 -fexceptions")
set(CoreAutoLayout_engine_sources
	DarlingLayout.mm
	DarlingLayoutCatch.cpp
)

set(DYLIB_COMPAT_VERSION "1.0.0")
set(DYLIB_CURRENT_VERSION "1.0.0")

set(FRAMEWORK_VERSION "A")

# On macOS CoreAutoLayout links Foundation as an upward dependency while Foundation re-exports
# CoreAutoLayout's layout classes. Foundation links the first pass of this framework (CIRCULAR) and
# this framework links the finished Foundation upward, the way CFNetwork does.
add_framework(CoreAutoLayout
	FAT
	PRIVATE
	CIRCULAR
	CURRENT_VERSION
	SOURCES
		${CoreAutoLayout_sources}
		${CoreAutoLayout_engine_sources}
	VERSION ${FRAMEWORK_VERSION}
	DEPENDENCIES
		objc
		cxx
		system
		CoreFoundation
	LINK_FLAGS
		"-Wl,-upward_library,${CMAKE_BINARY_DIR}/src/external/foundation/Foundation"
)
add_dependencies(CoreAutoLayout
	Foundation
)

# The ppc slice (opt-in, see cmake/darling_ppc.cmake). On Mac OS X 10.4 and 10.5 there was no Auto Layout (10.7):
# AppKit's ppc slice re-exports this one, as its other slices do, and Foundation's ppc slice does not, so it links
# Foundation as an ordinary dependency.
if (DARLING_PPC)
	set(coreautolayout_ppc_mirror "${CMAKE_CURRENT_BINARY_DIR}/ppc-mirror/coreautolayout")
	set(cf_ppc_mirror_dir "${CMAKE_BINARY_DIR}/src/external/corefoundation/ppc-mirror")
	set(fnd_ppc_mirror "${CMAKE_BINARY_DIR}/src/external/foundation/ppc-mirror/foundation")
	set(appkit_headers_ppc_mirror "${CMAKE_BINARY_DIR}/src/external/cocotron/ppc-mirror/appkit-include")
	set(coreautolayout_ppc_sources "")
	foreach (source IN LISTS CoreAutoLayout_sources ITEMS DarlingLayout.mm)
		list(APPEND coreautolayout_ppc_sources "${coreautolayout_ppc_mirror}/${source}")
		# the Objective-C sources get the headers the other slices force-include; plain C++ does not
		set_property(SOURCE "${coreautolayout_ppc_mirror}/${source}" APPEND_STRING PROPERTY PPC_COMPILE_FLAGS
			" -include math.h -include stdlib.h -include CoreFoundation/CoreFoundation.h -include Foundation/Foundation.h")
	endforeach ()
	# the libdispatch object types are C types in C++
	foreach (source IN ITEMS "${coreautolayout_ppc_mirror}/DarlingLayout.mm" "${CMAKE_CURRENT_SOURCE_DIR}/DarlingLayoutCatch.cpp")
		set_property(SOURCE "${source}" APPEND_STRING PROPERTY PPC_COMPILE_FLAGS
			" -std=gnu++14 -fexceptions -frtti -DOS_OBJECT_USE_OBJC=0")
	endforeach ()
	darling_ppc_mirror(coreautolayout_ppc_mirror_target "${CMAKE_CURRENT_SOURCE_DIR}" "${coreautolayout_ppc_mirror}"
		BYPRODUCTS ${coreautolayout_ppc_sources})
	darling_ppc_library(CoreAutoLayout
		SOURCES ${coreautolayout_ppc_sources} DarlingLayoutCatch.cpp
		COMPILE_DEPENDS "${coreautolayout_ppc_mirror}.stamp" "${appkit_headers_ppc_mirror}.stamp"
			"${cf_ppc_mirror_dir}/corefoundation.stamp" "${fnd_ppc_mirror}.stamp"
		DEFINITIONS -DDEPLOYMENT_TARGET_MACOSX=1 -D__CONSTANT_CFSTRINGS__=1 -D__CONSTANT_STRINGS__=1
			-DOBJC_OLD_DISPATCH_PROTOTYPES=1
		INCLUDE_DIRECTORIES
			"${coreautolayout_ppc_mirror}" "${appkit_headers_ppc_mirror}"
			"${cf_ppc_mirror_dir}/corefoundation" "${cf_ppc_mirror_dir}/corefoundation/include"
			"${fnd_ppc_mirror}/include" "${fnd_ppc_mirror}/include/Foundation"
		COMPILE_OPTIONS -fconstant-cfstrings
		OUTPUT_NAME CoreAutoLayout
		INSTALL_NAME /System/Library/PrivateFrameworks/CoreAutoLayout.framework/Versions/A/CoreAutoLayout
		COMPATIBILITY_VERSION ${DYLIB_COMPAT_VERSION}
		CURRENT_VERSION ${DYLIB_CURRENT_VERSION}
		LIBRARIES system cxx CoreFoundation objc Foundation gcc_s_1
		STATIC_LIBGCC)
	add_dependencies(CoreAutoLayout_ppc coreautolayout_ppc_mirror_target appkit_headers_ppc_mirror_target cf_ppc_mirror
		foundation_ppc_mirror_target)
	darling_ppc_merge(CoreAutoLayout CoreAutoLayout)
endif ()
