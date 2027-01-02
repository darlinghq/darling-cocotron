project(cocotron)

# CoreGraphics and AppKit re-export their Swift overlay when this build has a Swift toolchain (the overlay is then
# built and installed alongside). Set this ON to re-export it without one, when the overlay is installed at its install
# name by another build (a mixed slot). The re-export is a non-weak load command, so leave it OFF unless it is.
# Darling's Network framework (src/frameworks/Network) reads it too. CoreText (CoreText/CMakeLists.txt) keeps the
# toolchain gate alone for now: no observed need.
option(DARLING_REEXPORT_SWIFT_OVERLAYS "Re-export the CoreGraphics, AppKit and Network Swift overlays even without a Swift toolchain in this build" OFF)

# Drawing, text and view display all run on the CPU here, and unoptimized
# they are several times slower, so build them optimized even when no build
# type is set and the rest of the tree is built at -O0.
if(NOT CMAKE_BUILD_TYPE)
	add_compile_options(-O2)
endif()

# The ppc slices of the frameworks below AppKit that declare their API in AppKit's headers (CoreAutoLayout,
# CollectionViewCore) read them from this copy (see darling_ppc_mirror()).
if (DARLING_PPC)
	darling_ppc_mirror(appkit_headers_ppc_mirror_target "${CMAKE_CURRENT_SOURCE_DIR}/AppKit/include"
		"${CMAKE_BINARY_DIR}/src/external/cocotron/ppc-mirror/appkit-include")
endif ()

add_subdirectory(CoreGraphics)
# Foundation re-exports CoreAutoLayout, so the top-level build adds it with Foundation (also without the GUI
# components); this covers builds that configure cocotron on its own.
if (NOT TARGET CoreAutoLayout)
	add_subdirectory(CoreAutoLayout)
endif ()
add_subdirectory(Onyx2D)
add_subdirectory(CollectionViewCore)
add_subdirectory(AppKit)
add_subdirectory(CoreText)
add_subdirectory(Cocoa)
add_subdirectory(CoreData)
add_subdirectory(QuartzCore)
