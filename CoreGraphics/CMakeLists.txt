project(CoreGraphics)

include(darling_framework)

remove_sdk_framework(CoreGraphics)

set(CMAKE_C_FLAGS "${CMAKE_C_FLAGS} \
	-include math.h \
	-include stdlib.h \
	-include CoreFoundation/CoreFoundation.h \
	-Wno-nonportable-include-path \
	-mmacosx-version-min=10.10"
)

# CGPathClipper.c needs exact zeros from a * b - c * d, which a fused multiply-add does not give
set_source_files_properties(CGPathClipper.c PROPERTIES COMPILE_OPTIONS -ffp-contract=off)

find_package(PkgConfig REQUIRED)
pkg_check_modules(PC_CAIRO cairo)

set_property(SOURCE 
	CGAffineTransform.m
	CGBitmapContext.m
	CGColor.m
	CGColorConversionInfo.m
	CGColorSpace.m
	CGColorTransform.m
	CGContext.m
	CGContextDelegate.m
	CGDataConsumer.m
	CGDataProvider.m
	CGDisplayList.m
	CGDirectDisplay.m
	CGDirectPalette.m
	CGDisplayConfiguration.m
	CGFont.m
	CGFunction.m
	CGGeometry.m
	CGGradient.m
	CGImageDestination.m
	CGImage.m
	CGImageProperties.m
	CGImageSource.m
	CGLayer.m
	CGLPixelSurface.m
	CGPath.m
	CGPattern.m
	CGPDFArray.m
	CGPDFContentStream.m
	CGPDFContext.m
	CGPDFDictionary.m
	CGPDFDocument.m
	CGPDFObject.m
	CGPDFOperatorTable.m
	CGPDFPage.m
	CGPDFScanner.m
	CGPDFStream.m
	CGPDFString.m
	CGPSConverter.m
	CGRemoteOperation.m
	CGShading.m
	CGStyle.m
	CGWindow.m
	CGWindowLevel.m
	CGSubWindow.m
	CGS.m
	CGSConnection.m
	CGSSharedWindows.m
	CGSWindow.m
	CGSSurface.m
	CGSRegion.m
	CGSServerSPI.m
	CGSSymbolicHotKeys.m
	CGSSelection.m
	CGSDrag.m
	CGSInputMethod.m

	APPEND PROPERTY COMPILE_FLAGS "-include Foundation/Foundation.h"
)

include_directories(
	${CMAKE_SOURCE_DIR}/src/external/icu/icuSources/i18n
	${CMAKE_SOURCE_DIR}/src/external/icu/icuSources/common

	${CMAKE_CURRENT_SOURCE_DIR}
	${CMAKE_CURRENT_SOURCE_DIR}/..
	${CMAKE_CURRENT_SOURCE_DIR}/../CoreText

	${PC_CAIRO_INCLUDE_DIRS}
)

if (HAVE_PIPEWIRE)
	include_directories(${CMAKE_SOURCE_DIR}/src/libpipewire/include)
	add_compile_definitions(HAVE_PIPEWIRE=1)
endif ()

set(CoreGraphics_sources
	CGAffineTransform.m
	CGBitmapContext.m
	CGColor.m
	CGColorConversionInfo.m
	CGColorSpace.m
	CGColorTransform.m
	CGContext.m
	CGContextDelegate.m
	CGDataConsumer.m
	CGDataProvider.m
	CGDisplayList.m
	CGDirectDisplay.m
	CGDirectPalette.m
	CGDisplayConfiguration.m
	CGDisplayGamma.c
	CGDisplayStream.m
	src/CGEvent.c
	src/CPS.c
	CGFont.m
	CGFunction.m
	CGGeometry.m
	CGGradient.m
	CGImage.m
	CGIOSurfaceContext.m
	CGLayer.m
	CGLPixelSurface.m
	CGPath.m
	CGPathClipper.c
	CGPattern.m
	CGPDFArray.m
	CGPDFContentStream.m
	CGPDFContext.m
	CGPDFDictionary.m
	CGPDFDocument.m
	CGPDFObject.m
	CGPDFOperatorTable.m
	CGPDFPage.m
	CGPDFScanner.m
	CGPDFStream.m
	CGPDFString.m
	CGPSConverter.m
	CGScreenRefresh.m
	CGShading.m
	CGStyle.m
	CGWindow.m
	CGWindowLevel.m
	CGSubWindow.m
	CGDisplayFade.m
	CGS.m
	CGSConnection.m
	CGSSharedWindows.m
	CGSWindow.m
	CGSSurface.m
	CGSKeyboardLayout.m
	CGSKeySymToUnicode.m
	CGSDisplaySPI.c
	CGSSessionSPI.c
	CGSession.c
	CGUnimplemented.c
	CGSRegion.m
	CGSScreen.m
	CGSServerSPI.m
	CGSSymbolicHotKeys.m
	CGSSelection.m
	CGSDrag.m
	CGSInputMethod.m
	CGSCursor.m
	CGPrivateFailLoud.c
	DarlingFileURIList.m
	CGSSpaceSPI.c
	CGBitmapContextSPI.c
	CGEvent.m
	CGEventKeyboardCharacters.m
	CGEventSource.m
	CGEventTap.m
	CGEventStream.m
	CGEventPort.m
	CGSecureEventInput.m
	CGSVirtualHID.m
	CGSTabletEvent.m
	CGEventObjC.m
	# KTFont+PDF.m 'KGPDFArray.h' file not found
)

set_source_files_properties(${CoreGraphics_sources} LANGUAGE C)

set(DYLIB_COMPAT_VERSION "64.0.0")
set(DYLIB_CURRENT_VERSION "1070.22.0")

set(FRAMEWORK_VERSION "A")

generate_sdk_framework(CoreGraphics
    VERSION ${FRAMEWORK_VERSION}
    HEADER "include/CoreGraphics"
)

add_separated_framework(CoreGraphics
	FAT
	CURRENT_VERSION
	SOURCES
		${CoreGraphics_sources}
	VERSION ${FRAMEWORK_VERSION}
	DEPENDENCIES
		objc
		system
		CoreFoundation
		Foundation
		Onyx2D
		GL
		IOKit
		IOSurface
		ColorSync
)

# CGDisplayStream uses the same ScreenCast/PipeWire session as the higher-level
# capture frameworks. The static client is linked per architecture slice.
if (HAVE_PIPEWIRE)
	foreach (arch IN LISTS DARLING_ARCHS)
		target_link_libraries(CoreGraphics_${arch} PRIVATE darling_pipewire_client)
	endforeach ()
endif ()

# NSBundle finds the backends through the framework's Resources link.
InstallSymlink("Versions/Current/Resources" "${CMAKE_INSTALL_PREFIX}/libexec/darling/System/Library/Frameworks/CoreGraphics.framework/Resources")
install(FILES SecureEventInput.lock
	DESTINATION libexec/darling/System/Library/Frameworks/CoreGraphics.framework/Versions/${FRAMEWORK_VERSION}/Resources)

# Since macOS 14 the CoreGraphics Swift overlay is part of CoreGraphics.framework, so applications bind symbols such
# as $sSo12CGContextRefa12CoreGraphicsE7addLine2toySo7CGPointV_tF to CoreGraphics. CoreGraphics therefore re-exports
# the overlay, /usr/lib/swift/libswiftCoreGraphics.dylib, which darling-swift builds from source (target
# swiftCoreGraphics) when a Swift toolchain is available (cmake/swift_toolchain.cmake).
#
# The overlay links against CoreGraphics, so CoreGraphics cannot link against the finished overlay. It re-exports an
# empty placeholder dylib with the overlay's install name instead, which is all the re-export load command needs; the
# overlay is installed at that install name and dyld loads it from there. ld64 follows the re-export by install name
# when a client links CoreGraphics, so the Swift dylib install-name map in cmake/swift_dylib_map.cmake (-dylib_file)
# is applied to the framework's link.
#
# Without a Swift toolchain this build installs no overlay, so CoreGraphics is built without the re-export unless the
# overlay is provided some other way (the overlay built from source in a separate build, as in a mixed slot): set
# DARLING_REEXPORT_SWIFT_OVERLAYS=ON (declared in the top-level cocotron CMakeLists.txt) then. The re-export is a
# non-weak load command, so only turn it on when the overlay is installed at its install name. Without the re-export
# dyld cannot override a shared-cache image's import of an overlay symbol (such as the CGColor.components getter) with
# Darling's, because it only searches CoreGraphics and what CoreGraphics re-exports; the cache's own copy then reads a
# Darling CGColor as an Apple one.
if ((SWIFT_TOOLCHAIN_FOUND OR DARLING_REEXPORT_SWIFT_OVERLAYS) AND BUILD_TARGET_64BIT)
	set(DYLIB_INSTALL_NAME "/usr/lib/swift/libswiftCoreGraphics.dylib")
	set(DARLING_LIB_64BIT_ONLY TRUE)
	add_darling_library(swiftCoreGraphics_placeholder SHARED swift_overlay_placeholder.c)
	set(DARLING_LIB_64BIT_ONLY FALSE)
	unset(DYLIB_INSTALL_NAME)
	target_link_libraries(swiftCoreGraphics_placeholder system)
	set_target_properties(swiftCoreGraphics_placeholder PROPERTIES
		LINKER_LANGUAGE C
		OUTPUT_NAME "swiftCoreGraphics_placeholder")
	# The overlay has every 64-bit slice
	foreach (arch IN LISTS DARLING_ARCHS_64BIT)
		reexport(CoreGraphics_${arch} swiftCoreGraphics_placeholder
			"${CMAKE_CURRENT_BINARY_DIR}/libswiftCoreGraphics_placeholder.dylib")
	endforeach ()
elseif (NOT SWIFT_TOOLCHAIN_FOUND AND NOT DARLING_REEXPORT_SWIFT_OVERLAYS)
	message(STATUS "CoreGraphics: no Swift toolchain and DARLING_REEXPORT_SWIFT_OVERLAYS is OFF, so no Swift overlay re-export")
elseif (DARLING_REEXPORT_SWIFT_OVERLAYS)
	message(WARNING "CoreGraphics: DARLING_REEXPORT_SWIFT_OVERLAYS is ON but there is no 64-bit slice, so no Swift overlay re-export")
endif ()

function(add_backend name)
	cmake_parse_arguments(BACKEND "" "INFO_PLIST" "SOURCES;DEPENDENCIES;RESOURCES" ${ARGN})
	set(path "/System/Library/Frameworks/CoreGraphics.framework/Versions/${FRAMEWORK_VERSION}/Resources/Backends/${name}.backend/Contents")
	set(DYLIB_INSTALL_NAME "${path}/MacOS/${name}")

	add_darling_library(${name}_cgbackend SHARED ${BACKEND_SOURCES})
	set_target_properties(${name}_cgbackend PROPERTIES OUTPUT_NAME "${name}" SUFFIX "" PREFIX "")
	make_fat(${name}_cgbackend)

	if (BACKEND_DEPENDENCIES)
		target_link_libraries(${name}_cgbackend PRIVATE ${BACKEND_DEPENDENCIES})
	endif (BACKEND_DEPENDENCIES)

	install(TARGETS ${name}_cgbackend DESTINATION "libexec/darling${path}/MacOS")
	install(FILES ${BACKEND_INFO_PLIST} DESTINATION "libexec/darling${path}" RENAME Info.plist)

	if (BACKEND_RESOURCES)
		while (BACKEND_RESOURCES)
			list(GET BACKEND_RESOURCES 0 res_install_path)
			list(GET BACKEND_RESOURCES 1 res_source_path)
			get_filename_component(res_install_dir ${res_install_path} DIRECTORY)
			get_filename_component(res_install_name ${res_install_path} NAME)
			install(FILES ${res_source_path}
				DESTINATION libexec/darling${path}/Resources/${res_install_dir}
				RENAME ${res_install_name})
			list(REMOVE_AT BACKEND_RESOURCES 0 1)
		endwhile (BACKEND_RESOURCES)
	endif (BACKEND_RESOURCES)
endfunction(add_backend)

# The Wayland window-server backend's sources, which the ppc slice builds from the copy as well
set(CG_WAYLAND_BACKEND_SOURCES
	CGSConnectionWayland.m
	CGSWaylandKeyboard.m
	CGSWaylandForeignToplevels.m
	CGSWaylandFreeArea.m
	CGSWaylandPointer.m
	CGSWaylandCursor.m
	CGSWaylandClipboard.m
	CGSWaylandDrag.m
	CGSWaylandInput.m
	CGSWaylandPortal.m
	CGSWaylandPortalShortcuts.m
	CGSWaylandTouch.m
	CGSWaylandInputMethod.m
	CGSWaylandTablet.m
	CGSWaylandKeymap.m
	CGSWaylandOutputManager.m
	CGSWindowWayland.m
	CGSWindowWaylandPresent.m
	CGSSurfaceWayland.m)
add_subdirectory(X11.backend)
add_subdirectory(Wayland.backend)

# The ppc slice (opt-in, see cmake/darling_ppc.cmake): the same sources, built with the GCC cross toolchain from a copy
# without the annotations clang accepts and GCC does not. Cairo is reached through its wrap_elf wrapper.
if (DARLING_PPC)
	set(cg_ppc_mirror "${CMAKE_CURRENT_BINARY_DIR}/ppc-mirror/coregraphics")
	set(cf_ppc_mirror_dir "${CMAKE_BINARY_DIR}/src/external/corefoundation/ppc-mirror")
	set(fnd_ppc_mirror "${CMAKE_BINARY_DIR}/src/external/foundation/ppc-mirror/foundation")
	set(o2_ppc_mirror "${CMAKE_BINARY_DIR}/src/external/cocotron/Onyx2D/ppc-mirror/onyx2d")
	# Onyx2D's FreeType font header includes fontconfig's, which is found after the SDK's headers, as for CoreText
	find_package(PkgConfig REQUIRED)
	pkg_check_modules(PC_FONTCONFIG fontconfig)
	set(fontconfig_ppc_include_options "")
	foreach (dir IN LISTS PC_FONTCONFIG_INCLUDE_DIRS)
		list(APPEND fontconfig_ppc_include_options -idirafter "${dir}")
	endforeach ()
	find_path(fontconfig_ppc_header_dir fontconfig/fontconfig.h)
	if (fontconfig_ppc_header_dir)
		list(APPEND fontconfig_ppc_include_options -idirafter "${fontconfig_ppc_header_dir}")
	endif ()
	set(coregraphics_ppc_sources "")
	foreach (source IN LISTS CoreGraphics_sources)
		# Display streams (Mac OS X 10.8) and IOSurface contexts (10.6) did not exist on PPC Macs. The OpenGL surface needs
		# OpenGL.framework's ppc slice.
		if (NOT source MATCHES "^(CGDisplayStream|CGIOSurfaceContext|CGLPixelSurface)")
			list(APPEND coregraphics_ppc_sources "${cg_ppc_mirror}/${source}")
		endif ()
	endforeach ()
	# The X11 window-server backend. Its key composition (libxkbcommon) and the Wayland backend are left out.
	set(x11_backend_ppc_sources "")
	foreach (source IN ITEMS CGSConnectionX11.m CGSX11Keyboard.m CGSX11Pointer.m CGSX11Selection.m CGSX11Drag.m
			CGSX11InputMethod.m CGSX11Touch.m CGSX11Tablet.m CGSWindowX11.m CGSSurfaceX11.m CGSX11ScreenImage.m CGSX11EventInjector.m)
		list(APPEND x11_backend_ppc_sources "${cg_ppc_mirror}/X11.backend/${source}")
	endforeach ()
	# The Wayland backend's: its own sources, the key composition and the client glue it shares with AppKit's backend
	set(wayland_backend_ppc_sources "")
	foreach (source IN LISTS CG_WAYLAND_BACKEND_SOURCES)
		list(APPEND wayland_backend_ppc_sources "${cg_ppc_mirror}/Wayland.backend/${source}")
	endforeach ()
	foreach (source IN ITEMS CGSKeyCompose.m WaylandSupport/WaylandLibrary.m WaylandSupport/WaylandColor.m
			WaylandSupport/WaylandRender.m)
		list(APPEND wayland_backend_ppc_sources "${cg_ppc_mirror}/${source}")
	endforeach ()
	darling_ppc_mirror(coregraphics_ppc_mirror_target "${CMAKE_CURRENT_SOURCE_DIR}" "${cg_ppc_mirror}"
		BYPRODUCTS ${coregraphics_ppc_sources} ${x11_backend_ppc_sources} ${wayland_backend_ppc_sources})
	darling_ppc_library(CoreGraphics
		SOURCES ${coregraphics_ppc_sources}
		COMPILE_DEPENDS "${cg_ppc_mirror}.stamp" "${cf_ppc_mirror_dir}/corefoundation.stamp" "${fnd_ppc_mirror}.stamp"
			"${o2_ppc_mirror}.stamp"
		DEFINITIONS -DDEPLOYMENT_TARGET_MACOSX=1 -D__CONSTANT_CFSTRINGS__=1 -D__CONSTANT_STRINGS__=1
			-DOBJC_OLD_DISPATCH_PROTOTYPES=1
		INCLUDE_DIRECTORIES
			"${cg_ppc_mirror}" "${cg_ppc_mirror}/include" "${cg_ppc_mirror}/include/CoreGraphics"
			"${o2_ppc_mirror}" "${o2_ppc_mirror}/include" "${o2_ppc_mirror}/include/Onyx2D"
			"${cf_ppc_mirror_dir}/corefoundation" "${cf_ppc_mirror_dir}/corefoundation/include"
			"${fnd_ppc_mirror}/include" "${fnd_ppc_mirror}/include/Foundation"
		# Screen capture through PipeWire (CGDisplayCreateImage, CGWindowListCreateImage) is not in the ppc slice: its
		# client library (darling_pipewire_client) has no ppc build.
		COMPILE_OPTIONS
			-x objective-c -fnext-runtime -fobjc-exceptions -fconstant-cfstrings -UHAVE_PIPEWIRE
			-include math.h -include stdlib.h -include CoreFoundation/CoreFoundation.h -include Foundation/Foundation.h
			${fontconfig_ppc_include_options}
		OUTPUT_NAME CoreGraphics
		INSTALL_NAME /System/Library/Frameworks/CoreGraphics.framework/Versions/A/CoreGraphics
		COMPATIBILITY_VERSION 64.0.0
		CURRENT_VERSION 1070.22.0
		LIBRARIES system launch system_notify system_asl system_dnssd system_kernel system_c system_malloc
			system_pthread platform system_dyld compiler_rt macho keymgr unwind system_m system_blocks system_info
			system_coreservices CoreFoundation objc Foundation Onyx2D ColorSync IOKit
		STATIC_LIBGCC)
	darling_ppc_merge(CoreGraphics CoreGraphics)
	add_dependencies(CoreGraphics_ppc coregraphics_ppc_mirror_target onyx2d_ppc_mirror_target cf_ppc_mirror foundation_ppc_mirror_target)

	darling_ppc_library(X11_cgbackend
		SOURCES ${x11_backend_ppc_sources}
		COMPILE_DEPENDS "${cg_ppc_mirror}.stamp" "${cf_ppc_mirror_dir}/corefoundation.stamp" "${fnd_ppc_mirror}.stamp"
			"${o2_ppc_mirror}.stamp"
		DEFINITIONS -DDEPLOYMENT_TARGET_MACOSX=1 -D__CONSTANT_CFSTRINGS__=1 -D__CONSTANT_STRINGS__=1
			-DOBJC_OLD_DISPATCH_PROTOTYPES=1
		INCLUDE_DIRECTORIES
			"${cg_ppc_mirror}/X11.backend" "${cg_ppc_mirror}" "${cg_ppc_mirror}/include"
			"${cg_ppc_mirror}/include/CoreGraphics" "${o2_ppc_mirror}/include" "${o2_ppc_mirror}/include/Onyx2D"
			"${cf_ppc_mirror_dir}/corefoundation" "${cf_ppc_mirror_dir}/corefoundation/include"
			"${fnd_ppc_mirror}/include" "${fnd_ppc_mirror}/include/Foundation"
		COMPILE_OPTIONS
			-x objective-c -fnext-runtime -fobjc-exceptions -fconstant-cfstrings
			-include math.h -include stdlib.h -include CoreFoundation/CoreFoundation.h -include Foundation/Foundation.h
			${fontconfig_ppc_include_options}
		OUTPUT_NAME X11
		INSTALL_NAME /System/Library/Frameworks/CoreGraphics.framework/Versions/A/Resources/Backends/X11.backend/Contents/MacOS/X11
		LIBRARIES system CoreFoundation objc Foundation CoreGraphics X11 Xext Xi XRandR Xcursor fontconfig xkbfile
		STATIC_LIBGCC)
	darling_ppc_merge(X11_cgbackend X11_cgbackend)
	add_dependencies(X11_cgbackend_ppc coregraphics_ppc_mirror_target onyx2d_ppc_mirror_target cf_ppc_mirror
		foundation_ppc_mirror_target)
endif ()
