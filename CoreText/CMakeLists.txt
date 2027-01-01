project(CoreText)

remove_sdk_framework(CoreText)

set(CMAKE_C_FLAGS "${CMAKE_C_FLAGS} \
	-Wno-deprecated-objc-isa-usage \
	-mmacosx-version-min=10.10"
)

find_package(Freetype REQUIRED)

include_directories(
	${CMAKE_SOURCE_DIR}/src/external/harfbuzz/src
	${CMAKE_CURRENT_SOURCE_DIR}
	${FREETYPE_INCLUDE_DIRS}
)

set(CoreText_sources
	CTAdaptiveImageGlyph.m
	CTEmojiImageStrike.m
	CTFont.m
	CTGlyphInfo.m
	CTParagraphStyle.m
	CTTextTab.m
	CTStringATtributes.m
	CTFontCollection.m
	CTFontDescriptor.m
	CTFontManager.m
	NSFontCollection.m
	CTSPIConstants.c
	CTFontSPIFailLoud.c
	KTFontSuitcase.m
	CTFrame.m
	CTFrameSetter.m
	CTLine.m
	CTRun.m
	CTRunDelegate.c
	CTTypesetter.m
	KTShaper.m
	KTFontFeatures.m
	KTFont.m
	KTFont_FT.m
	constants.c
	CTFontSampleString.m
	CTNotImplemented.c
	CTUnimplemented.c
)

set_source_files_properties(${CoreText_sources} LANGUAGE C)

set(DYLIB_COMPAT_VERSION "1.0.0")
set(DYLIB_CURRENT_VERSION "1.0.0")

set(FRAMEWORK_VERSION "A")

generate_sdk_framework(CoreText
    VERSION ${FRAMEWORK_VERSION}
    HEADER "include/CoreText"
)

add_separated_framework(CoreText
	FAT
	CURRENT_VERSION
	SOURCES
		${CoreText_sources}
		VERSION ${FRAMEWORK_VERSION}
	DEPENDENCIES
		objc
		system
		CoreFoundation
		icucore
		Foundation
		CoreGraphics
		Onyx2D
		# native
		FreeType
		# static, its symbols stay inside CoreText
		harfbuzz_darling
)

# On macOS the CoreText Swift code (AttributedString.AdaptiveImageGlyph and the CTAdaptiveImageGlyph conversions) is
# part of CoreText.framework, so applications bind its symbols to CoreText. CoreText therefore re-exports the overlay,
# /usr/lib/swift/libswiftCoreText.dylib, which darling-swift builds from source (target swiftCoreText) when a Swift
# toolchain is available (cmake/swift_toolchain.cmake). The same arrangement as CoreGraphics: the overlay links
# against CoreText, so CoreText re-exports an empty placeholder dylib that carries the overlay's install name, and
# the Swift dylib install-name map (cmake/swift_dylib_map.cmake) is applied to the framework's link. The overlay
# exists for the 64-bit slice only; without a Swift toolchain CoreText is built without the re-export.
if (SWIFT_TOOLCHAIN_FOUND AND BUILD_TARGET_64BIT)
	set(DYLIB_INSTALL_NAME "/usr/lib/swift/libswiftCoreText.dylib")
	set(DARLING_LIB_64BIT_ONLY TRUE)
	add_darling_library(swiftCoreText_placeholder SHARED swift_overlay_placeholder.c)
	set(DARLING_LIB_64BIT_ONLY FALSE)
	unset(DYLIB_INSTALL_NAME)
	target_link_libraries(swiftCoreText_placeholder system)
	set_target_properties(swiftCoreText_placeholder PROPERTIES
		LINKER_LANGUAGE C
		OUTPUT_NAME "swiftCoreText_placeholder")
	# The overlay has every 64-bit slice
	foreach (arch IN LISTS DARLING_ARCHS_64BIT)
		reexport(CoreText_${arch} swiftCoreText_placeholder
			"${CMAKE_CURRENT_BINARY_DIR}/libswiftCoreText_placeholder.dylib")
	endforeach ()
elseif (NOT SWIFT_TOOLCHAIN_FOUND)
	message(STATUS "CoreText: no Swift toolchain, so no Swift overlay to re-export")
endif ()

# The ppc slice (opt-in, see cmake/darling_ppc.cmake). CoreText was public API from Mac OS X 10.5; the functions that
# take a Block are left out (__BLOCKS__), as no PPC Mac had Blocks.
if (DARLING_PPC)
	set(ct_ppc_mirror "${CMAKE_CURRENT_BINARY_DIR}/ppc-mirror/coretext")
	set(cf_ppc_mirror_dir "${CMAKE_BINARY_DIR}/src/external/corefoundation/ppc-mirror")
	set(fnd_ppc_mirror "${CMAKE_BINARY_DIR}/src/external/foundation/ppc-mirror/foundation")
	set(o2_ppc_mirror "${CMAKE_BINARY_DIR}/src/external/cocotron/Onyx2D/ppc-mirror/onyx2d")
	set(cg_ppc_mirror "${CMAKE_BINARY_DIR}/src/external/cocotron/CoreGraphics/ppc-mirror/coregraphics")
	# NSFontCollection is declared in AppKit's headers, which use QuartzCore's ivar layout header
	set(appkit_headers_ppc_mirror "${CMAKE_BINARY_DIR}/src/external/cocotron/ppc-mirror/appkit-include")
	set(qc_ppc_mirror "${CMAKE_BINARY_DIR}/src/external/cocotron/QuartzCore/ppc-mirror/quartzcore")
	find_package(PkgConfig REQUIRED)
	pkg_check_modules(PC_FONTCONFIG fontconfig)
	# Onyx2D's FreeType font header includes fontconfig's, which is found after the SDK's headers (fontconfig's
	# directory can be /usr/include, whose C library headers must not come first)
	set(fontconfig_ppc_include_options "")
	foreach (dir IN LISTS PC_FONTCONFIG_INCLUDE_DIRS)
		list(APPEND fontconfig_ppc_include_options -idirafter "${dir}")
	endforeach ()
	find_path(fontconfig_ppc_header_dir fontconfig/fontconfig.h)
	if (fontconfig_ppc_header_dir)
		list(APPEND fontconfig_ppc_include_options -idirafter "${fontconfig_ppc_header_dir}")
	endif ()
	set(coretext_ppc_sources "")
	foreach (source IN LISTS CoreText_sources)
		list(APPEND coretext_ppc_sources "${ct_ppc_mirror}/${source}")
	endforeach ()
	darling_ppc_mirror(coretext_ppc_mirror_target "${CMAKE_CURRENT_SOURCE_DIR}" "${ct_ppc_mirror}"
		BYPRODUCTS ${coretext_ppc_sources})
	darling_ppc_library(CoreText
		SOURCES ${coretext_ppc_sources}
		COMPILE_DEPENDS "${ct_ppc_mirror}.stamp" "${cf_ppc_mirror_dir}/corefoundation.stamp" "${fnd_ppc_mirror}.stamp"
			"${o2_ppc_mirror}.stamp" "${cg_ppc_mirror}.stamp" "${appkit_headers_ppc_mirror}.stamp"
			"${qc_ppc_mirror}.stamp"
		DEFINITIONS -DDEPLOYMENT_TARGET_MACOSX=1 -D__CONSTANT_CFSTRINGS__=1 -D__CONSTANT_STRINGS__=1
			-DOBJC_OLD_DISPATCH_PROTOTYPES=1
		INCLUDE_DIRECTORIES
			"${ct_ppc_mirror}" "${ct_ppc_mirror}/include"
			"${cg_ppc_mirror}/include" "${o2_ppc_mirror}/include"
			"${appkit_headers_ppc_mirror}" "${qc_ppc_mirror}/include"
			"${cf_ppc_mirror_dir}/corefoundation" "${cf_ppc_mirror_dir}/corefoundation/include"
			"${fnd_ppc_mirror}/include" "${fnd_ppc_mirror}/include/Foundation"
			${FREETYPE_INCLUDE_DIRS}
		COMPILE_OPTIONS
			${fontconfig_ppc_include_options}
			-x objective-c -fnext-runtime -fobjc-exceptions -fconstant-cfstrings
			-include math.h -include stdlib.h -include CoreFoundation/CoreFoundation.h -include Foundation/Foundation.h
		OUTPUT_NAME CoreText
		INSTALL_NAME /System/Library/Frameworks/CoreText.framework/Versions/A/CoreText
		COMPATIBILITY_VERSION ${DYLIB_COMPAT_VERSION}
		CURRENT_VERSION ${DYLIB_CURRENT_VERSION}
		LINK_OPTIONS "$<TARGET_PROPERTY:harfbuzz_darling_ppc,PPC_FILE>"
		LIBRARIES system CoreFoundation objc Foundation icucore CoreGraphics Onyx2D FreeType
		STATIC_LIBGCC)
	add_dependencies(CoreText_ppc coretext_ppc_mirror_target coregraphics_ppc_mirror_target onyx2d_ppc_mirror_target
		cf_ppc_mirror foundation_ppc_mirror_target appkit_headers_ppc_mirror_target quartzcore_ppc_mirror_target
		harfbuzz_darling_ppc)
	darling_ppc_merge(CoreText CoreText)
endif ()
