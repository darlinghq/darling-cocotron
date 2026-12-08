project(Cocoa)

remove_sdk_framework(Cocoa)

set(Cocoa_sources
	Cocoa.m
)

set_source_files_properties(${Cocoa_sources} LANGUAGE C)

set(DYLIB_COMPAT_VERSION "1.0.0")
set(DYLIB_CURRENT_VERSION "22.0.0")

set(FRAMEWORK_VERSION "A")

generate_sdk_framework(Cocoa
    VERSION ${FRAMEWORK_VERSION}
    HEADER "include/Cocoa"
)

add_framework(Cocoa
	FAT
	CURRENT_VERSION
	SOURCES
		${Cocoa_sources}
	VERSION ${FRAMEWORK_VERSION}
	DEPENDENCIES
		objc
		system
		Foundation
		AppKit
		CoreData
)

# As on macOS, Cocoa re-exports AppKit (which re-exports Foundation) and
# CoreData, so linking with -framework Cocoa alone resolves their symbols
reexport(Cocoa AppKit ${CMAKE_BINARY_DIR}/src/external/cocotron/AppKit/AppKit)
reexport(Cocoa CoreData ${CMAKE_BINARY_DIR}/src/external/cocotron/CoreData/CoreData)

# The ppc slice re-exports the ppc slices of AppKit and CoreData. Cocoa.m is compiled from AppKit's sanitized copy of
# cocotron (see AppKit/CMakeLists.txt).
if (DARLING_PPC)
	set(cocoa_ppc_cocotron "${CMAKE_BINARY_DIR}/src/external/cocotron/AppKit/ppc-mirror/cocotron")
	set(cocoa_ppc_mirrors "${CMAKE_BINARY_DIR}/src/external/cocotron")
	set(cf_ppc_mirror_dir "${CMAKE_BINARY_DIR}/src/external/corefoundation/ppc-mirror")
	set(fnd_ppc_mirror "${CMAKE_BINARY_DIR}/src/external/foundation/ppc-mirror/foundation")
	set_property(SOURCE "${cocoa_ppc_cocotron}/Cocoa/Cocoa.m" APPEND_STRING PROPERTY PPC_COMPILE_FLAGS " -fobjc-exceptions")
	darling_ppc_library(Cocoa
		SOURCES "${cocoa_ppc_cocotron}/Cocoa/Cocoa.m"
		COMPILE_DEPENDS "${cocoa_ppc_cocotron}.stamp"
		INCLUDE_DIRECTORIES
			"${cocoa_ppc_cocotron}/Cocoa/include" "${cocoa_ppc_cocotron}/AppKit/include"
			"${CMAKE_BINARY_DIR}/src/private-frameworks/UIFoundation/ppc-mirror/uifoundation/include"
			"${cocoa_ppc_mirrors}/QuartzCore/ppc-mirror/quartzcore/include"
			"${cocoa_ppc_mirrors}/AppKit/ppc-mirror/coreimage-include" "${cocoa_ppc_mirrors}/AppKit/ppc-mirror/corevideo-include"
			"${cocoa_ppc_mirrors}/CoreData/ppc-mirror/coredata/include" "${cocoa_ppc_mirrors}/CoreText/ppc-mirror/coretext/include"
			"${cocoa_ppc_mirrors}/CoreGraphics/ppc-mirror/coregraphics/include"
			"${cocoa_ppc_mirrors}/Onyx2D/ppc-mirror/onyx2d/include"
			"${cf_ppc_mirror_dir}/corefoundation/include" "${fnd_ppc_mirror}/include"
		OUTPUT_NAME Cocoa
		INSTALL_NAME /System/Library/Frameworks/Cocoa.framework/Versions/A/Cocoa
		COMPATIBILITY_VERSION ${DYLIB_COMPAT_VERSION}
		CURRENT_VERSION ${DYLIB_CURRENT_VERSION}
		REEXPORT AppKit CoreData
		LIBRARIES system objc
		STATIC_LIBGCC)
	add_dependencies(Cocoa_ppc AppKit_ppc CoreData_ppc)
	darling_ppc_merge(Cocoa Cocoa)
endif ()
