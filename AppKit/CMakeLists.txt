project(AppKit)

include(darling_framework)

remove_sdk_framework(AppKit)

set(CMAKE_C_FLAGS "${CMAKE_C_FLAGS} \
	-include math.h \
	-include stdlib.h \
	-include CoreFoundation/CoreFoundation.h \
	-include Foundation/Foundation.h \
	-Wno-nonportable-include-path \
	-Wno-deprecated-objc-isa-usage \
	-mmacosx-version-min=10.10"
)

add_compile_definitions(
	# tells the objc API headers to use the generically-typed function declarations for `objc_msgSend` and friends
	# (Apple really wants people to cast the functions before using them)
	OBJC_OLD_DISPATCH_PROTOTYPES=1
)

set(OpenGL_GL_PREFERENCE "GLVND")

# The X11 headers declare Cursor as the ID of a pointer shape, and the QuickDraw headers (ApplicationServices) as the
# structure of a cursor: AppKit sources use the first.
add_definitions(-DQD_NO_CURSOR_TYPEDEF)

# The X11 libraries and the OpenGL headers (X11Window.h includes GL/glx.h) are asked for only when the X11 backend is built.
# A build for a host without X11, as macOS, sets DARLING_X11_BACKEND to OFF; CoreGraphics reads the same option.
option(DARLING_X11_BACKEND "Build the X11 backends of AppKit and CoreGraphics" ON)

if (DARLING_X11_BACKEND)
	find_package(X11 REQUIRED)
	if (NOT X11_Xrandr_FOUND)
		message(FATAL_ERROR "XRandR not found")
	endif (NOT X11_Xrandr_FOUND)
	if (NOT X11_Xkb_FOUND)
		message(FATAL_ERROR "Xkb not found")
	endif (NOT X11_Xkb_FOUND)
	if (NOT X11_Xcursor_FOUND)
		message(FATAL_ERROR "Xcursor not found")
	endif (NOT X11_Xcursor_FOUND)
	if (NOT X11_Xext_FOUND)
		message(FATAL_ERROR "Xext not found")
	endif (NOT X11_Xext_FOUND)
	if (NOT X11_Xkbfile_FOUND)
		message(FATAL_ERROR "Xkbfile not found")
	endif (NOT X11_Xkbfile_FOUND)
endif ()

find_package(Freetype REQUIRED)

# We do not link to host's libGL (directly),
# but we still need to include its headers
if (DARLING_X11_BACKEND)
	find_package(OpenGL REQUIRED)
endif ()

find_package(PkgConfig REQUIRED)
pkg_check_modules(PC_CAIRO cairo)
# The main menu (X11 and Wayland backends) and the status items (NSStatusItem) are exported on the
# host's D-Bus session bus, through the dbus wrapper library of the native libdbus-1.
pkg_check_modules(PC_DBUS REQUIRED dbus-1)
pkg_check_modules(PC_FONTCONFIG fontconfig)

include_directories(
	${CMAKE_SOURCE_DIR}/src/external/icu/icuSources/i18n
	${CMAKE_SOURCE_DIR}/src/external/icu/icuSources/common

	${CMAKE_CURRENT_SOURCE_DIR}
	${CMAKE_CURRENT_SOURCE_DIR}/..
	${CMAKE_CURRENT_SOURCE_DIR}/../CoreText
	${CMAKE_CURRENT_SOURCE_DIR}/../CoreGraphics/WaylandSupport

	${CMAKE_CURRENT_SOURCE_DIR}/nib.subproj
	${CMAKE_CURRENT_SOURCE_DIR}/NSColorPicker.subproj
	${CMAKE_CURRENT_SOURCE_DIR}/NSMenu.subproj
	${CMAKE_CURRENT_SOURCE_DIR}/NSTextView.subproj
	${CMAKE_CURRENT_SOURCE_DIR}/NSEvent.subproj
	${CMAKE_CURRENT_SOURCE_DIR}/NSColor.subproj
	${CMAKE_CURRENT_SOURCE_DIR}/RTF.subproj
	${CMAKE_CURRENT_SOURCE_DIR}/NSToolbar.subproj
	${CMAKE_CURRENT_SOURCE_DIR}/NSDrawer.subproj

	${CMAKE_CURRENT_SOURCE_DIR}/X11.backend

	${X11_INCLUDE_DIR}
	${X11_Xrandr_INCLUDE_PATH}
	${X11_Xkb_INCLUDE_PATH}
	${X11_Xkbfile_INCLUDE_PATH}
	${PC_DBUS_INCLUDE_DIRS}
	${FREETYPE_INCLUDE_DIRS}
	${OPENGL_INCLUDE_DIRS}
	${PC_CAIRO_INCLUDE_DIRS}
	${PC_FONTCONFIG_INCLUDE_DIRS}
)

set(AppKit_sources
	NSComboBox.m
	NSComboBoxCell.m
	NSWindowScripting.m
	NSGraphicsContext.m
	NSPageController.m
	NSPageLayout.m
	NSTabViewItem.m
	NSText.m
	NSSpellCheckerTagData.m
	NSButtonCell.m
	NSLevelIndicatorCell.m
	NSPDFImageRep.m
	NSImageSystemTemplates.m
	NSPICTImageRep.m
	NSPrivateClassPlaceholders.m
	NSCGImageRep.m
	NSScroller.m
	NSScrollingMomentum.m
	NSCustomImageRep.m
	NSClipView.m
	NSApplication.m
	NSResponder.m
	NSColorList.m
	NSImageRep.m
	NSRulerView.m
	NSModalSessionX.m
	NSRuleEditorViewSliceRow.m
	NSMutableAttributedString.m
	NSRuleEditor.m
	NSWorkspace.m
	NSWorkspaceVolumeEvents.m
	NSNotifyRunLoop.m
	NSBezierPath.m
	NSWindowAnimationContext.m
	NSCellUndoManager.m
	NSFontPanelCell.m
	NSThemeFrame.m
	NSWindowFullSizeContent.m
	NSStringDrawer.m
	NSAffineTransform.m
	NSMeasurementUnit.m
	NSSpellChecker.m
	NSTokenAttachmentCell.m
	NSStatusBar.m
	NSSecureTextField.m
	NSScreen.m
	NSPrintOperation.m
	NSComboBoxWindow.m
	NSSlider.m
	NSTableHeaderView.m
	NSComboBoxView.m
	NSSplitView.m
	NSSecureTextFieldCell.m
	NSPathCell.m
	NSWindow.m
	NSStateRestoration.m
	NSAlert.m
	NSCursor.m
	NSFontMetric.m
	NSPoofAnimation.m
	NSErrors.m
	NSPopover.m
	NSKeyboardShortcut.m
	NSTextPlaceholder.m
	NSTextPreview.m
	NSRunningApplication.m
	NSAccessibilityCustomChooser.m

	nib.subproj/NSButtonImageSource.m
	nib.subproj/NSNibBindingConnector.m
	nib.subproj/NSCustomResource.m
	nib.subproj/NSCustomObject.m
	nib.subproj/NSCustomView.m
	nib.subproj/NSNibConnector.m
	nib.subproj/NSNibHelpConnector.m
	nib.subproj/NSNibControlConnector.m
	nib.subproj/NSNibOutletConnector.m
	nib.subproj/NSNib.m
	nib.subproj/NSWindowTemplate.m
	nib.subproj/NSViewTemplate.m
	nib.subproj/NSMenuTemplate.m
	nib.subproj/NSIBObjectData.m
	nib.subproj/NSNibLoading.m
	nib.subproj/NSClassSwapper.m
	nib.subproj/NSNibAXRelationshipConnector.m
	nib.subproj/NSIBUserDefinedRuntimeAttributesConnector.m
	nib.subproj/NSNibAuxiliaryActionConnector.m
	nib.subproj/NSNibExternalObjectPlaceholder.m
	nib.subproj/NSIBHelpConnector.m

	NSTextFieldCell.m
	NSFocusStack.m
	NSFormCell.m
	NSStepperCell.m
	NSDatePicker.m

	CoreData_/_NSManagedProxy.m
	CoreData_/NSPersistentDocument.m

	NSPopUpWindow.m
	NSScrollView.m
	NSTextAttachmentCell.m
	NSBannerView.m
	NSTabBar.m
	NSUserInterfaceTheme.m
	NSInterfaceStyle.m
	NSFontTypeface.m
	NSBox.m
	NSPopUpButton.m
	NSDatePickerCell.m
	NSForm.m
	NSSheetContext.m

	NSBrowser.m
	NSToolTipWindow.m
	NSToolTipPanel.m
	NSViewTextAttachmentCell.m
	NSTitlebarAccessoryViewController.m
	NSScrollEdgeEffectStyle.m
	NSImageHintSymbolScale.m
	NSPasteboard.m
	NSPublicProtocols.m
	DarlingPortalFileChooser.m
	NSSearchFieldCell.m
	NSOutlineView.m
	NSDocument.m

	NSSegmentedControl/NSSegmentedControl.m
	NSSegmentedControl/NSSegmentedCell.m
	NSSegmentedControl/NSSegmentItem.m

	_NSRuleEditorViewSliceHolder.m
	NSSearchField.m
	NSFontPanel.m
	NSFindIndicator.m
	NSTrackingArea.m

	NSController/NSArrayController.m
	NSController/NSTreeController.m
	NSController/NSDictionaryController.m
	NSController/NSBindingSelectionMarker.m
	NSController/NSUserDefaultsControllerProxy.m
	NSController/NSObservationProxy.m
	NSController/NSObjectController.m
	NSController/NSController.m
	NSController/NSUserDefaultsController.m
	NSController/NSControllerSelectionProxy.m
	NSController/_NSControllerArray.m

	NSCursorRect.m
	NSImageCell.m

	NSColorPicker.subproj/NSColorPickerWheelView.m
	NSColorPicker.subproj/NSBrowserCellColorList.m
	NSColorPicker.subproj/NSColorPickerWheel.m
	NSColorPicker.subproj/NSColorPickerSliders.m
	NSColorPicker.subproj/NSColorPickerColorList.m
	NSColorPicker.subproj/NSColorPicker.m

	NSEPSImageRep.m
	NSPrintDialogSupport.m
	NSPrintInfo.m

	NSMenu.subproj/NSMainMenuView.m
	NSMenu.subproj/NSMenuView.m
	NSMenu.subproj/NSOverflowMenuView.m
	NSMenu.subproj/NSSubmenuView.m
	NSMenu.subproj/NSMenuWindow.m
	NSMenu.subproj/NSMenu.m
	NSMenu.subproj/NSMenuItem.m
	NSMenuItemBadge.m
	NSItemBadge.m
	NSComboButton.m
	NSGlassEffectView.m
	NSMenu.subproj/NSCarbonMenuImpl.m

	NSPathControlItem.m
	NSPathControl.m
	NSSound.m
	NSMainThreadCall.m
	NSFontManager.m
	NSTokenFieldCell.m
	NSBrowserCell.m
	NSControl.m
	NSControlAuxiliary.m
	NSViewController.m
	NSViewControllerPresentation.m
	NSViewFullScreen.m

	NSKillRing.m
	NSTextView.subproj/NSTextView.m
	NSTextView.subproj/NSTextViewCommands.m
	NSTextView.subproj/NSLayoutManager+AppKit.m
	NSTextView.subproj/NSTextViewSharedData.m
	NSTextView.subproj/NSTextInspectorBarView.m
	NSTextView.subproj/NSTextKit2.m
	NSTextView.subproj/NSSubTextStorage.m
	NSTextView.subproj/NSArray+NSRangeSearch.m
	NSTextView.subproj/NSRulerMarker+NSTextExtensions.m
	NSTextView.subproj/NSSecureLayoutManager.m
	NSTextView.subproj/NSUndoTextOperation.m
	NSTextView.subproj/NSSecureTextView.m

	NSTableColumn.m
	NSTextField.m
	NSTextInsertionIndicator.m

	NSEvent.subproj/NSEvent_periodic.m
	NSEvent.subproj/NSEvent_mouse.m
	NSEvent.subproj/NSEvent_tablet.m
	NSEvent.subproj/NSEvent_CoreGraphics.m
	NSEvent.subproj/NSEvent_other.m
	NSEvent.subproj/NSEvent_keyboard.m
	NSEvent.subproj/NSEvent_gesture.m
	NSTouch.m
	NSEvent.subproj/NSEvent.m

	NSButton.m
	NSPrintPanel.m
	NSWindowController.m
	NSWindowTabGroup.m
	NSWritingToolsCoordinator.m
	NSWritingToolsCoordinatorContext.m
	NSColorSampler.m
	NSColorSpace.m
	NSViewLayoutHost.m
	NSViewLayoutRegion.m
	NSView.m
	NSView+SwiftUIHosting.m
	NSConstraintBasedLayoutHostingView.m

	NSAnimation/NSAnimation.m
	NSAnimation/NSViewAnimation.m
	NSAnimation/NSAnimationContext.m
	NSAnimation/NSAnimatorProxy.m

	NSDocumentController.m
	NSStatusItem.m
	NSStatusItemNotifier.m
	NSDBusMenu.m
	NSMenuBarController.m
	NSPathComponentCell.m
	NSCachedImageRep.m
	NSWindow-Drag.m
	NSCIImageRep.m
	NSPrintProgressPanelController.m
	NSHelpManager.m
	UIFont.m
	NSLocalizedUserInterface.m
	NSProgressIndicator.m
	NSPSMatrix.m
	NSQuickDrawView.m
	NSFontDescriptor.m
	UIFontNames.m
	NSDisplay.m
	NSEventQueue.m
	DarlingDisplay.m

	NSOpenGL/NSOpenGLView.m
	NSOpenGL/NSOpenGLPixelBuffer.m
	NSOpenGL/NSOpenGLPixelFormat.m
	# NSOpenGL/NSOpenGLDrawable.m
	NSOpenGL/NSOpenGLContext.m
	NSOpenGL/NSOpenGLOptions.m

	NSMenuItemCell.m
	NSPopUpButtonCell.m
	NSPredicateEditor.m
	NSFont.m
	NSTextCheckingController.m
	NSStringDrawing.m
	NSViewBackgroundColor.m
	NSTokenField.m

	NSColor.subproj/NSColor.m
	NSColor.subproj/NSColor_catalog.m
	NSColor.subproj/NSColor_CGColor.m
	NSColor.subproj/NSColor_dynamic.m
	NSColor.subproj/NSColor_assetCatalog.m
	NSAssetCatalog.m
	NSSVGDocumentImageRep.m
	NSSVGRenderer.m

	NSTableCornerView.m
	NSTabView.m
	NSFontFamily.m
	NSGradient.m

	NSInterfacePart/NSInterfaceGraphics.m
	NSInterfacePart/NSInterfacePartAttributedString.m
	NSInterfacePart/NSInterfacePartDisabledAttributedString.m
	NSInterfacePart/NSGraphicsStyle.m
	NSInterfacePart/NSRoundedGraphicsStyle.m
	NSInterfacePart/NSInterfacePart.m

	NSImageView.m
	NSActionCell.m
	NSAttributedString.m
	NSUIFoundationProvider.m
	RTF.subproj/NSRichTextReader.m
	RTF.subproj/NSRichTextWriter.m
	NSRulerMarker.m
	NSTreeNode.m
	NSLevelIndicator.m
	NSDraggingManager.m
	NSCGSDraggingManager.m
	NSCGSInputMethod.m
	NSCGSDropSession.m
	NSImage.m
	NSImageSymbolGlyphs.m
	NSImageDrawingCache.m
	NSNextStepFrame.m
	NSPreviewRepresentingActivityItem.m
	NSPrivateImageFunctions.m

	NSKeyValueBinding/NSObject+BindingSupport.m
	NSKeyValueBinding/NSBinder.m
	NSKeyValueBinding/NSTextFieldBinder.m
	NSKeyValueBinding/NSMultipleValueBinder.m
	NSKeyValueBinding/NSTextBinder.m
	NSKeyValueBinding/NSKVOBinder.m
	NSKeyValueBinding/NSTargetBinder.m
	NSKeyValueBinding/NSCachingBinder.m

	NSPredicateEditorRowTemplate.m
	NSFilePromiseProvider.m
	NSFileWrapperExtensions.m
	NSAppleScriptExtensions.m
	NSStubForwarding.m
	NSPrivateStubClasses.m

	NSToolbar.subproj/NSToolbarItemGroup.m
	NSToolbar.subproj/NSTrackingSeparatorToolbarItem.m
	NSToolbar.subproj/NSToolbarCustomizationView.m
	NSToolbar.subproj/NSToolbarView.m
	NSToolbar.subproj/NSToolbar.m
	NSToolbar.subproj/NSToolbarItem.m
	NSToolbar.subproj/NSMenuToolbarItem.m
	NSToolbar.subproj/NSSearchToolbarItem.m
	NSToolbar.subproj/NSSharingServicePickerToolbarItem.m
	NSToolbar.subproj/NSToolbarCustomizationPalette.m
	NSToolbar.subproj/NSSeparatorToolbarItem.m
	NSToolbar.subproj/NSToolbarItemView.m

	NSBitmapImageRep.m

	NSDrawer.subproj/NSDrawer.m
	NSDrawer.subproj/NSDrawerWindow.m

	NSPrinter.m
	NSTableHeaderCell.m
	NSColorPanel.m
	NSCell.m
	NSPopUpView.m
	NSViewBackingLayer.m
	NSMatrix.m
	NSSliderCell.m
	NSTableView.m
	NSTableViewStyleData.m
	NSSpellingViewController.m

	NSSystemInfoPanel/NSSystemInfoPanel.m

	NSSavePanel.subproj/_NSFileSystemDataSource.m
	NSSavePanel.subproj/NSOpenPanel.m
	NSSavePanel.subproj/NSSavePanel.m
	NSSavePanel.subproj/_NSSavePanelNavigation.m

	NSDockTile.m
	NSGraphics.m
	NSColorWell.m
	NSPopoverColorWell.m
	NSAlertPanel.m
	NSPanel.m
	NSRuleEditorButtonCell.m

	NSKeyboardBinding/NSKeyboardBindingManager.m
	NSKeyboardBinding/NSKeyboardBinding.m


	NSCollectionView/NSCollectionViewItem.m
	NSCollectionView/NSCollectionView.m

	NSStepper.m
	NSDiffableDataSourceSnapshot.m
	NSDiffableDataSource.m
	NSAccessibility.m
	NSAccessibilityProtocols.m
	NSAccessibilityServer.m
	NSAccessibilityHitTest.m
	NSAppearance.m
	NSAdaptiveImageGlyph.m
	NSAccessibilityCustomAction.m
	NSAccessibilityCustomRotor.m
	NSAccessibilityElement.m
	NSAccessibilityRemoteUIElement.m
	NSKeyValueBinding.m
	NSCandidateListTouchBarItem.m
	NSTouchBarItem.m
	NSPickerTouchBarItem.m
	NSTextContent.m
	NSTintConfiguration.m
	NSInspectorBarItemIdentifiers.m
	NSSpeechSynthesizer.m
	NSSpeechRecognizer.m
	NSButtonTouchBarItem.m
	NSCustomTouchBarItem.m
	NSGestureRecognizer.m
	NSClickGestureRecognizer.m
	NSDraggingItem.m
	NSDraggingSession.m
	NSFilePromiseReceiver.m
	NSGroupTouchBarItem.m
	NSPDFInfo.m
	NSPDFPanel.m
	NSKeyBindingManager.m
	NSMediaLibraryBrowserController.m
	NSPasteboardItem.m
	NSPasteboardSupport.m
	NSPopoverTouchBarItem.m
	NSSpaceTouchBarItem.m
	NSStackView.m
	NSTableCellView.m
	NSTableRowView.m
	NSTouchBar.m
	NSTreeNode.m
	NSTextIndicatorOverlay.m
	NSVisualEffectView.m
	NSPrivateUnimplemented.m
	NSOpenGLLayer.m
	NSCollectionViewGridLayout.m
	NSCollectionViewCompositionalLayout.m

	NSSharingCollaborationModeRestriction.m
	NSSharingService.m
	NSUserInterfaceCompressionOptions.m
	NSPrivateFunctions.m
	AppKitSwiftStubs.m
	MacWorkspace.m
	NSCoder+AppKit.m

	NSMovie.m
	NSMovieView.m

	NSTextInput.m
	NSInputManager.m
	NSDynamicNamedColor.m
	NSCatalogColor.m
	NSPanGestureRecognizer.m
	NSPressureConfiguration.m
	NSPulseGestureRecognizer.m
	NSStoryboard.m
	NSStoryboardSegue.m
	NSStoryboardSegueTemplate.m
	NSTokenAttachment.m
	NSTouchDevice.m
	NSTouchDevice.m
	NSSplitViewController.m
	NSSplitViewItem.m
	NSSplitViewItemAccessoryViewController.m
	NSTabViewController.m
	NSTableViewRowAction.m
	NSLayoutGuide.m
	NSViewLayoutConstants.m
	NSPressGestureRecognizer.m
	NSGridView.m
	NSHaptics.m
	NSSwitch.m
	NSBackgroundExtensionView.m
	NSStepperTouchBarItem.m
	NSTextFinder.m
	NSScrubber.m
	NSScrubberItemView.m
	NSScrubberLayoutAttributes.m
	NSUserInterfaceItemIdentification.m
)

set_source_files_properties(${AppKit_sources} LANGUAGE C)

set(DYLIB_COMPAT_VERSION "45.0.0")
set(DYLIB_CURRENT_VERSION "1499.11.0")

set(FRAMEWORK_VERSION "C")

set(AppKit_resources
	Info.plist Info.plist

	StandardKeyBindings.keyBindings NSKeyboardBinding/StandardKeyBindings.keybindings

	AquaGuideRules.plist AquaGuideRules.plist

	NSRulerMarkerTab.tiff NSRulerMarkerTab.tiff
	NSBrowserCellArrow.tiff NSBrowserCellArrow.tiff
	NSPopUpButtonCellPopUp.tiff NSPopUpButtonCellPopUp.tiff
	NSHighlightedBrowserCellArrow.tiff NSHighlightedBrowserCellArrow.tiff
	NSAlertPanelExclamation.tiff NSAlertPanelExclamation.tiff
	NSSwitch.tiff NSSwitch.tiff
	NSHighlightedRadioButton.tiff NSHighlightedRadioButton.tiff
	NSComboBoxCellDown.tiff NSComboBoxCellDown.tiff
	NSRadioButton.tiff NSRadioButton.tiff
	NSHighlightedSwitch.tiff NSHighlightedSwitch.tiff
	NSPopUpButtonCellPullDown.tiff NSPopUpButtonCellPullDown.tiff

	NSButtonCell_disclosure_highlighted.tif NSButtonCell_disclosure_highlighted.tif
	NSButtonCell_disclosure_normal.tif NSButtonCell_disclosure_normal.tif
	NSButtonCell_disclosure_selected.tif NSButtonCell_disclosure_selected.tif

	NSApplicationIcon.tiff NSSystemInfoPanel/NSApplicationIcon.tiff

	NSComputer.png SystemImages/NSComputer.png
	NSDiskImage.png SystemImages/NSDiskImage.png
	NSMultipleDocuments.png SystemImages/NSMultipleDocuments.png
	NSVolumeInternal.png SystemImages/NSVolumeInternal.png
	NSVolumeRemovable.png SystemImages/NSVolumeRemovable.png
	NSFolder.png SystemImages/NSFolder.png
	NSNetwork.png SystemImages/NSNetwork.png
	NSTrashEmpty.png SystemImages/NSTrashEmpty.png
	NSTrashFull.png SystemImages/NSTrashFull.png
	NSUser.png SystemImages/NSUser.png
	NSInfo.pdf NSInfo.pdf
	NSAdvanced.pdf NSAdvanced.pdf
	NSPreferencesGeneral.pdf NSPreferencesGeneral.pdf
	application-x-executable.png SystemImages/application-x-executable.png
	application-x-generic.png SystemImages/application-x-generic.png
	audio-x-generic.png SystemImages/audio-x-generic.png
	image-x-generic.png SystemImages/image-x-generic.png
	package-x-generic.png SystemImages/package-x-generic.png
	text-x-generic.png SystemImages/text-x-generic.png
	video-x-generic.png SystemImages/video-x-generic.png
	COPYING.Adwaita SystemImages/COPYING.Adwaita

	SystemSymbols/sidebar-show-symbolic.svg SystemSymbols/sidebar-show-symbolic.svg
	SystemSymbols/sidebar-show-right-symbolic.svg SystemSymbols/sidebar-show-right-symbolic.svg
	SystemSymbols/list-add-symbolic.svg SystemSymbols/list-add-symbolic.svg
	SystemSymbols/list-remove-symbolic.svg SystemSymbols/list-remove-symbolic.svg
	SystemSymbols/system-search-symbolic.svg SystemSymbols/system-search-symbolic.svg
	SystemSymbols/zoom-in-symbolic.svg SystemSymbols/zoom-in-symbolic.svg
	SystemSymbols/zoom-out-symbolic.svg SystemSymbols/zoom-out-symbolic.svg
	SystemSymbols/document-send-symbolic.svg SystemSymbols/document-send-symbolic.svg
	SystemSymbols/document-edit-symbolic.svg SystemSymbols/document-edit-symbolic.svg
	SystemSymbols/document-new-symbolic.svg SystemSymbols/document-new-symbolic.svg
	SystemSymbols/document-print-symbolic.svg SystemSymbols/document-print-symbolic.svg
	SystemSymbols/view-more-horizontal-symbolic.svg SystemSymbols/view-more-horizontal-symbolic.svg
	SystemSymbols/view-list-bullet-symbolic.svg SystemSymbols/view-list-bullet-symbolic.svg
	SystemSymbols/view-list-symbolic.svg SystemSymbols/view-list-symbolic.svg
	SystemSymbols/view-grid-symbolic.svg SystemSymbols/view-grid-symbolic.svg
	SystemSymbols/view-dual-symbolic.svg SystemSymbols/view-dual-symbolic.svg
	SystemSymbols/view-refresh-symbolic.svg SystemSymbols/view-refresh-symbolic.svg
	SystemSymbols/view-conceal-symbolic.svg SystemSymbols/view-conceal-symbolic.svg
	SystemSymbols/view-pin-symbolic.svg SystemSymbols/view-pin-symbolic.svg
	SystemSymbols/insert-link-symbolic.svg SystemSymbols/insert-link-symbolic.svg
	SystemSymbols/star-new-symbolic.svg SystemSymbols/star-new-symbolic.svg
	SystemSymbols/bookmark-new-symbolic.svg SystemSymbols/bookmark-new-symbolic.svg
	SystemSymbols/edit-undo-symbolic.svg SystemSymbols/edit-undo-symbolic.svg
	SystemSymbols/media-playback-start-symbolic.svg SystemSymbols/media-playback-start-symbolic.svg
	SystemSymbols/media-playback-pause-symbolic.svg SystemSymbols/media-playback-pause-symbolic.svg
	SystemSymbols/media-playback-stop-symbolic.svg SystemSymbols/media-playback-stop-symbolic.svg
	SystemSymbols/media-record-symbolic.svg SystemSymbols/media-record-symbolic.svg
	SystemSymbols/go-previous-symbolic.svg SystemSymbols/go-previous-symbolic.svg
	SystemSymbols/go-next-symbolic.svg SystemSymbols/go-next-symbolic.svg
	SystemSymbols/go-up-symbolic.svg SystemSymbols/go-up-symbolic.svg
	SystemSymbols/go-down-symbolic.svg SystemSymbols/go-down-symbolic.svg
	SystemSymbols/user-trash-symbolic.svg SystemSymbols/user-trash-symbolic.svg
	SystemSymbols/user-bookmarks-symbolic.svg SystemSymbols/user-bookmarks-symbolic.svg
	SystemSymbols/folder-download-symbolic.svg SystemSymbols/folder-download-symbolic.svg
	SystemSymbols/dialog-information-symbolic.svg SystemSymbols/dialog-information-symbolic.svg
	SystemSymbols/dialog-warning-symbolic.svg SystemSymbols/dialog-warning-symbolic.svg
	SystemSymbols/dialog-error-symbolic.svg SystemSymbols/dialog-error-symbolic.svg
	SystemSymbols/starred-symbolic.svg SystemSymbols/starred-symbolic.svg
	SystemSymbols/system-lock-screen-symbolic.svg SystemSymbols/system-lock-screen-symbolic.svg
	SystemSymbols/mail-unread-symbolic.svg SystemSymbols/mail-unread-symbolic.svg
	SystemSymbols/mail-read-symbolic.svg SystemSymbols/mail-read-symbolic.svg
	SystemSymbols/preferences-system-symbolic.svg SystemSymbols/preferences-system-symbolic.svg
	SystemSymbols/emoji-flags-symbolic.svg SystemSymbols/emoji-flags-symbolic.svg
	SystemSymbols/system-help-symbolic.svg SystemSymbols/system-help-symbolic.svg
	SystemSymbols/window-close-symbolic.svg SystemSymbols/window-close-symbolic.svg
	SystemSymbols/checkbox-checked-symbolic.svg SystemSymbols/checkbox-checked-symbolic.svg
	SystemSymbols/focus-windows-symbolic.svg SystemSymbols/focus-windows-symbolic.svg
	SystemSymbols/chat-message-new-symbolic.svg SystemSymbols/chat-message-new-symbolic.svg
	SystemSymbols/view-reveal-symbolic.svg SystemSymbols/view-reveal-symbolic.svg
	SystemSymbols/image-x-generic-symbolic.svg SystemSymbols/image-x-generic-symbolic.svg
	SystemSymbols/network-workgroup-symbolic.svg SystemSymbols/network-workgroup-symbolic.svg
	SystemSymbols/window-new-symbolic.svg SystemSymbols/window-new-symbolic.svg
	SystemSymbols/format-text-rich-symbolic.svg SystemSymbols/format-text-rich-symbolic.svg
	SystemSymbols/audio-headphones-symbolic.svg SystemSymbols/audio-headphones-symbolic.svg
	SystemSymbols/avatar-default-symbolic.svg SystemSymbols/avatar-default-symbolic.svg
	SystemSymbols/edit-clear-symbolic.svg SystemSymbols/edit-clear-symbolic.svg
	SystemSymbols/format-text-bold-symbolic.svg SystemSymbols/format-text-bold-symbolic.svg
	SystemSymbols/network-wireless-signal-excellent-symbolic.svg SystemSymbols/network-wireless-signal-excellent-symbolic.svg
	SystemSymbols/preferences-other-symbolic.svg SystemSymbols/preferences-other-symbolic.svg
	SystemSymbols/view-sort-descending-symbolic.svg SystemSymbols/view-sort-descending-symbolic.svg
	SystemSymbols/utilities-terminal-symbolic.svg SystemSymbols/utilities-terminal-symbolic.svg
	SystemSymbols/changes-allow-symbolic.svg SystemSymbols/changes-allow-symbolic.svg
	SystemSymbols/edit-copy-symbolic.svg SystemSymbols/edit-copy-symbolic.svg
	SystemSymbols/edit-paste-symbolic.svg SystemSymbols/edit-paste-symbolic.svg
	SystemSymbols/find-location-symbolic.svg SystemSymbols/find-location-symbolic.svg
	SystemSymbols/folder-new-symbolic.svg SystemSymbols/folder-new-symbolic.svg
	SystemSymbols/format-justify-left-symbolic.svg SystemSymbols/format-justify-left-symbolic.svg
	SystemSymbols/format-text-italic-symbolic.svg SystemSymbols/format-text-italic-symbolic.svg
	SystemSymbols/format-text-underline-symbolic.svg SystemSymbols/format-text-underline-symbolic.svg
	SystemSymbols/preferences-system-time-symbolic.svg SystemSymbols/preferences-system-time-symbolic.svg
	SystemSymbols/text-x-generic-symbolic.svg SystemSymbols/text-x-generic-symbolic.svg
	SystemSymbols/view-app-grid-symbolic.svg SystemSymbols/view-app-grid-symbolic.svg
	SystemSymbols/package-x-generic-symbolic.svg SystemSymbols/package-x-generic-symbolic.svg
	SystemSymbols/system-file-manager-symbolic.svg SystemSymbols/system-file-manager-symbolic.svg
	SystemSymbols/system-software-install-symbolic.svg SystemSymbols/system-software-install-symbolic.svg
	SystemSymbols/view-fullscreen-symbolic.svg SystemSymbols/view-fullscreen-symbolic.svg
	SystemSymbols/x-office-calendar-symbolic.svg SystemSymbols/x-office-calendar-symbolic.svg
	SystemSymbols/media-playlist-shuffle-symbolic.svg SystemSymbols/media-playlist-shuffle-symbolic.svg
	SystemSymbols/application-x-addon-symbolic.svg SystemSymbols/application-x-addon-symbolic.svg
	SystemSymbols/format-indent-less-symbolic.svg SystemSymbols/format-indent-less-symbolic.svg
	SystemSymbols/format-indent-more-symbolic.svg SystemSymbols/format-indent-more-symbolic.svg
	SystemSymbols/media-skip-backward-symbolic.svg SystemSymbols/media-skip-backward-symbolic.svg
	SystemSymbols/media-skip-forward-symbolic.svg SystemSymbols/media-skip-forward-symbolic.svg
	SystemSymbols/go-top-symbolic.svg SystemSymbols/go-top-symbolic.svg
	SystemSymbols/go-last-symbolic.svg SystemSymbols/go-last-symbolic.svg
	SystemSymbols/camera-photo-symbolic.svg SystemSymbols/camera-photo-symbolic.svg
	SystemSymbols/go-home-symbolic.svg SystemSymbols/go-home-symbolic.svg
	SystemSymbols/object-rotate-left-symbolic.svg SystemSymbols/object-rotate-left-symbolic.svg
	SystemSymbols/object-rotate-right-symbolic.svg SystemSymbols/object-rotate-right-symbolic.svg
	SystemSymbols/alarm-symbolic.svg SystemSymbols/alarm-symbolic.svg
	SystemSymbols/audio-input-microphone-symbolic.svg SystemSymbols/audio-input-microphone-symbolic.svg
	SystemSymbols/audio-volume-high-symbolic.svg SystemSymbols/audio-volume-high-symbolic.svg
	SystemSymbols/audio-volume-low-symbolic.svg SystemSymbols/audio-volume-low-symbolic.svg
	SystemSymbols/audio-volume-muted-symbolic.svg SystemSymbols/audio-volume-muted-symbolic.svg
	SystemSymbols/battery-level-100-symbolic.svg SystemSymbols/battery-level-100-symbolic.svg
	SystemSymbols/call-start-symbolic.svg SystemSymbols/call-start-symbolic.svg
	SystemSymbols/call-stop-symbolic.svg SystemSymbols/call-stop-symbolic.svg
	SystemSymbols/camera-video-symbolic.svg SystemSymbols/camera-video-symbolic.svg
	SystemSymbols/computer-apple-ipad-symbolic.svg SystemSymbols/computer-apple-ipad-symbolic.svg
	SystemSymbols/computer-symbolic.svg SystemSymbols/computer-symbolic.svg
	SystemSymbols/contact-new-symbolic.svg SystemSymbols/contact-new-symbolic.svg
	SystemSymbols/display-brightness-symbolic.svg SystemSymbols/display-brightness-symbolic.svg
	SystemSymbols/edit-cut-symbolic.svg SystemSymbols/edit-cut-symbolic.svg
	SystemSymbols/emote-love-symbolic.svg SystemSymbols/emote-love-symbolic.svg
	SystemSymbols/input-gaming-symbolic.svg SystemSymbols/input-gaming-symbolic.svg
	SystemSymbols/input-keyboard-symbolic.svg SystemSymbols/input-keyboard-symbolic.svg
	SystemSymbols/mark-location-symbolic.svg SystemSymbols/mark-location-symbolic.svg
	SystemSymbols/media-playlist-repeat-song-symbolic.svg SystemSymbols/media-playlist-repeat-song-symbolic.svg
	SystemSymbols/media-playlist-repeat-symbolic.svg SystemSymbols/media-playlist-repeat-symbolic.svg
	SystemSymbols/media-seek-backward-symbolic.svg SystemSymbols/media-seek-backward-symbolic.svg
	SystemSymbols/media-seek-forward-symbolic.svg SystemSymbols/media-seek-forward-symbolic.svg
	SystemSymbols/microphone-disabled-symbolic.svg SystemSymbols/microphone-disabled-symbolic.svg
	SystemSymbols/network-wireless-disabled-symbolic.svg SystemSymbols/network-wireless-disabled-symbolic.svg
	SystemSymbols/notifications-disabled-symbolic.svg SystemSymbols/notifications-disabled-symbolic.svg
	SystemSymbols/object-select-symbolic.svg SystemSymbols/object-select-symbolic.svg
	SystemSymbols/phone-apple-iphone-symbolic.svg SystemSymbols/phone-apple-iphone-symbolic.svg
	SystemSymbols/preferences-system-notifications-symbolic.svg SystemSymbols/preferences-system-notifications-symbolic.svg
	SystemSymbols/system-shutdown-symbolic.svg SystemSymbols/system-shutdown-symbolic.svg
	SystemSymbols/system-users-symbolic.svg SystemSymbols/system-users-symbolic.svg
	SystemSymbols/tv-symbolic.svg SystemSymbols/tv-symbolic.svg
	SystemSymbols/video-display-symbolic.svg SystemSymbols/video-display-symbolic.svg
	SystemSymbols/weather-clear-night-symbolic.svg SystemSymbols/weather-clear-night-symbolic.svg
	SystemSymbols/weather-clear-symbolic.svg SystemSymbols/weather-clear-symbolic.svg
	SystemSymbols/weather-overcast-symbolic.svg SystemSymbols/weather-overcast-symbolic.svg
	SystemSymbols/emblem-system-symbolic.svg SystemSymbols/emblem-system-symbolic.svg
	SystemSymbols/COPYING.Adwaita SystemSymbols/COPYING.Adwaita

	SystemSymbols/LICENSE.Tabler SystemSymbols/LICENSE.Tabler
	SystemSymbols/tabler-atom.svg SystemSymbols/tabler-atom.svg
	SystemSymbols/tabler-filter.svg SystemSymbols/tabler-filter.svg
	SystemSymbols/tabler-ruler-2.svg SystemSymbols/tabler-ruler-2.svg
	SystemSymbols/tabler-stack-2.svg SystemSymbols/tabler-stack-2.svg
	SystemSymbols/tabler-text-scan-2.svg SystemSymbols/tabler-text-scan-2.svg
	SystemSymbols/tabler-alert-circle.svg SystemSymbols/tabler-alert-circle.svg
	SystemSymbols/tabler-arrow-big-down-filled.svg SystemSymbols/tabler-arrow-big-down-filled.svg
	SystemSymbols/tabler-arrow-big-down.svg SystemSymbols/tabler-arrow-big-down.svg
	SystemSymbols/tabler-arrow-big-up-filled.svg SystemSymbols/tabler-arrow-big-up-filled.svg
	SystemSymbols/tabler-arrow-big-up.svg SystemSymbols/tabler-arrow-big-up.svg
	SystemSymbols/tabler-arrow-down.svg SystemSymbols/tabler-arrow-down.svg
	SystemSymbols/tabler-arrow-left.svg SystemSymbols/tabler-arrow-left.svg
	SystemSymbols/tabler-arrow-right.svg SystemSymbols/tabler-arrow-right.svg
	SystemSymbols/tabler-arrow-up.svg SystemSymbols/tabler-arrow-up.svg
	SystemSymbols/tabler-at.svg SystemSymbols/tabler-at.svg
	SystemSymbols/tabler-battery.svg SystemSymbols/tabler-battery.svg
	SystemSymbols/tabler-bell-filled.svg SystemSymbols/tabler-bell-filled.svg
	SystemSymbols/tabler-cloud-filled.svg SystemSymbols/tabler-cloud-filled.svg
	SystemSymbols/tabler-flame-filled.svg SystemSymbols/tabler-flame-filled.svg
	SystemSymbols/tabler-flame.svg SystemSymbols/tabler-flame.svg
	SystemSymbols/tabler-gift-filled.svg SystemSymbols/tabler-gift-filled.svg
	SystemSymbols/tabler-gift.svg SystemSymbols/tabler-gift.svg
	SystemSymbols/tabler-hand-stop.svg SystemSymbols/tabler-hand-stop.svg
	SystemSymbols/tabler-heart.svg SystemSymbols/tabler-heart.svg
	SystemSymbols/tabler-leaf.svg SystemSymbols/tabler-leaf.svg
	SystemSymbols/tabler-library-photo-filled.svg SystemSymbols/tabler-library-photo-filled.svg
	SystemSymbols/tabler-library-photo.svg SystemSymbols/tabler-library-photo.svg
	SystemSymbols/tabler-location-filled.svg SystemSymbols/tabler-location-filled.svg
	SystemSymbols/tabler-map-filled.svg SystemSymbols/tabler-map-filled.svg
	SystemSymbols/tabler-map.svg SystemSymbols/tabler-map.svg
	SystemSymbols/tabler-moon-filled.svg SystemSymbols/tabler-moon-filled.svg
	SystemSymbols/tabler-pinned-off.svg SystemSymbols/tabler-pinned-off.svg
	SystemSymbols/tabler-qrcode.svg SystemSymbols/tabler-qrcode.svg
	SystemSymbols/tabler-question-mark.svg SystemSymbols/tabler-question-mark.svg
	SystemSymbols/tabler-send-filled.svg SystemSymbols/tabler-send-filled.svg
	SystemSymbols/tabler-send.svg SystemSymbols/tabler-send.svg
	SystemSymbols/tabler-shopping-bag.svg SystemSymbols/tabler-shopping-bag.svg
	SystemSymbols/tabler-shopping-cart-filled.svg SystemSymbols/tabler-shopping-cart-filled.svg
	SystemSymbols/tabler-shopping-cart.svg SystemSymbols/tabler-shopping-cart.svg
	SystemSymbols/tabler-thumb-down-filled.svg SystemSymbols/tabler-thumb-down-filled.svg
	SystemSymbols/tabler-thumb-down.svg SystemSymbols/tabler-thumb-down.svg
	SystemSymbols/tabler-thumb-up-filled.svg SystemSymbols/tabler-thumb-up-filled.svg
	SystemSymbols/tabler-thumb-up.svg SystemSymbols/tabler-thumb-up.svg
	SystemSymbols/tabler-trash-off.svg SystemSymbols/tabler-trash-off.svg
	SystemSymbols/tabler-users-group.svg SystemSymbols/tabler-users-group.svg
	SystemSymbols/tabler-video-off.svg SystemSymbols/tabler-video-off.svg
	SystemSymbols/airplane-mode-symbolic.svg SystemSymbols/airplane-mode-symbolic.svg
	SystemSymbols/audio-volume-medium-symbolic.svg SystemSymbols/audio-volume-medium-symbolic.svg
	SystemSymbols/auth-face-symbolic.svg SystemSymbols/auth-face-symbolic.svg
	SystemSymbols/auth-fingerprint-symbolic.svg SystemSymbols/auth-fingerprint-symbolic.svg
	SystemSymbols/battery-level-30-symbolic.svg SystemSymbols/battery-level-30-symbolic.svg
	SystemSymbols/battery-level-50-symbolic.svg SystemSymbols/battery-level-50-symbolic.svg
	SystemSymbols/battery-level-80-symbolic.svg SystemSymbols/battery-level-80-symbolic.svg
	SystemSymbols/call-incoming-symbolic.svg SystemSymbols/call-incoming-symbolic.svg
	SystemSymbols/call-outgoing-symbolic.svg SystemSymbols/call-outgoing-symbolic.svg
	SystemSymbols/dialog-password-symbolic.svg SystemSymbols/dialog-password-symbolic.svg
	SystemSymbols/edit-redo-symbolic.svg SystemSymbols/edit-redo-symbolic.svg
	SystemSymbols/emoji-food-symbolic.svg SystemSymbols/emoji-food-symbolic.svg
	SystemSymbols/format-justify-center-symbolic.svg SystemSymbols/format-justify-center-symbolic.svg
	SystemSymbols/format-justify-right-symbolic.svg SystemSymbols/format-justify-right-symbolic.svg
	SystemSymbols/format-text-strikethrough-symbolic.svg SystemSymbols/format-text-strikethrough-symbolic.svg
	SystemSymbols/mail-forward-symbolic.svg SystemSymbols/mail-forward-symbolic.svg
	SystemSymbols/mail-reply-sender-symbolic.svg SystemSymbols/mail-reply-sender-symbolic.svg
	SystemSymbols/non-starred-symbolic.svg SystemSymbols/non-starred-symbolic.svg
	SystemSymbols/preferences-desktop-accessibility-symbolic.svg SystemSymbols/preferences-desktop-accessibility-symbolic.svg
	SystemSymbols/preferences-system-parental-controls-symbolic.svg SystemSymbols/preferences-system-parental-controls-symbolic.svg
	SystemSymbols/scanner-symbolic.svg SystemSymbols/scanner-symbolic.svg
	SystemSymbols/semi-starred-symbolic.svg SystemSymbols/semi-starred-symbolic.svg
	SystemSymbols/send-to-symbolic.svg SystemSymbols/send-to-symbolic.svg
	SystemSymbols/tabler-access-point.svg SystemSymbols/tabler-access-point.svg
	SystemSymbols/tabler-accessible.svg SystemSymbols/tabler-accessible.svg
	SystemSymbols/tabler-activity.svg SystemSymbols/tabler-activity.svg
	SystemSymbols/tabler-adjustments-horizontal.svg SystemSymbols/tabler-adjustments-horizontal.svg
	SystemSymbols/tabler-alert-circle-filled.svg SystemSymbols/tabler-alert-circle-filled.svg
	SystemSymbols/tabler-archive-filled.svg SystemSymbols/tabler-archive-filled.svg
	SystemSymbols/tabler-arrow-forward-up.svg SystemSymbols/tabler-arrow-forward-up.svg
	SystemSymbols/tabler-arrow-up-right.svg SystemSymbols/tabler-arrow-up-right.svg
	SystemSymbols/tabler-arrows-down-up.svg SystemSymbols/tabler-arrows-down-up.svg
	SystemSymbols/tabler-arrows-horizontal.svg SystemSymbols/tabler-arrows-horizontal.svg
	SystemSymbols/tabler-arrows-vertical.svg SystemSymbols/tabler-arrows-vertical.svg
	SystemSymbols/tabler-ball-american-football.svg SystemSymbols/tabler-ball-american-football.svg
	SystemSymbols/tabler-ban.svg SystemSymbols/tabler-ban.svg
	SystemSymbols/tabler-barbell.svg SystemSymbols/tabler-barbell.svg
	SystemSymbols/tabler-bike.svg SystemSymbols/tabler-bike.svg
	SystemSymbols/tabler-bolt.svg SystemSymbols/tabler-bolt.svg
	SystemSymbols/tabler-bolt-filled.svg SystemSymbols/tabler-bolt-filled.svg
	SystemSymbols/tabler-bolt-off.svg SystemSymbols/tabler-bolt-off.svg
	SystemSymbols/tabler-brain.svg SystemSymbols/tabler-brain.svg
	SystemSymbols/tabler-briefcase.svg SystemSymbols/tabler-briefcase.svg
	SystemSymbols/tabler-briefcase-filled.svg SystemSymbols/tabler-briefcase-filled.svg
	SystemSymbols/tabler-bug.svg SystemSymbols/tabler-bug.svg
	SystemSymbols/tabler-bug-filled.svg SystemSymbols/tabler-bug-filled.svg
	SystemSymbols/tabler-building.svg SystemSymbols/tabler-building.svg
	SystemSymbols/tabler-building-store.svg SystemSymbols/tabler-building-store.svg
	SystemSymbols/tabler-bus.svg SystemSymbols/tabler-bus.svg
	SystemSymbols/tabler-bus-filled.svg SystemSymbols/tabler-bus-filled.svg
	SystemSymbols/tabler-cards.svg SystemSymbols/tabler-cards.svg
	SystemSymbols/tabler-chart-line.svg SystemSymbols/tabler-chart-line.svg
	SystemSymbols/tabler-chevron-compact-down.svg SystemSymbols/tabler-chevron-compact-down.svg
	SystemSymbols/tabler-chevron-compact-left.svg SystemSymbols/tabler-chevron-compact-left.svg
	SystemSymbols/tabler-chevron-compact-up.svg SystemSymbols/tabler-chevron-compact-up.svg
	SystemSymbols/tabler-circle-dashed.svg SystemSymbols/tabler-circle-dashed.svg
	SystemSymbols/tabler-circle-letter-a.svg SystemSymbols/tabler-circle-letter-a.svg
	SystemSymbols/tabler-circle-letter-a-filled.svg SystemSymbols/tabler-circle-letter-a-filled.svg
	SystemSymbols/tabler-clipboard-list.svg SystemSymbols/tabler-clipboard-list.svg
	SystemSymbols/tabler-clipboard-list-filled.svg SystemSymbols/tabler-clipboard-list-filled.svg
	SystemSymbols/tabler-cloud-download.svg SystemSymbols/tabler-cloud-download.svg
	SystemSymbols/tabler-cloud-upload.svg SystemSymbols/tabler-cloud-upload.svg
	SystemSymbols/tabler-code.svg SystemSymbols/tabler-code.svg
	SystemSymbols/tabler-cpu.svg SystemSymbols/tabler-cpu.svg
	SystemSymbols/tabler-crop.svg SystemSymbols/tabler-crop.svg
	SystemSymbols/tabler-crop-16-9.svg SystemSymbols/tabler-crop-16-9.svg
	SystemSymbols/tabler-cross.svg SystemSymbols/tabler-cross.svg
	SystemSymbols/tabler-cross-filled.svg SystemSymbols/tabler-cross-filled.svg
	SystemSymbols/tabler-crown.svg SystemSymbols/tabler-crown.svg
	SystemSymbols/tabler-crown-filled.svg SystemSymbols/tabler-crown-filled.svg
	SystemSymbols/tabler-currency-dollar.svg SystemSymbols/tabler-currency-dollar.svg
	SystemSymbols/tabler-cursor-text.svg SystemSymbols/tabler-cursor-text.svg
	SystemSymbols/tabler-device-mobile-vibration.svg SystemSymbols/tabler-device-mobile-vibration.svg
	SystemSymbols/tabler-devices.svg SystemSymbols/tabler-devices.svg
	SystemSymbols/tabler-direction-sign.svg SystemSymbols/tabler-direction-sign.svg
	SystemSymbols/tabler-direction-sign-filled.svg SystemSymbols/tabler-direction-sign-filled.svg
	SystemSymbols/tabler-droplet.svg SystemSymbols/tabler-droplet.svg
	SystemSymbols/tabler-droplet-filled.svg SystemSymbols/tabler-droplet-filled.svg
	SystemSymbols/tabler-ear.svg SystemSymbols/tabler-ear.svg
	SystemSymbols/tabler-exclamation-mark.svg SystemSymbols/tabler-exclamation-mark.svg
	SystemSymbols/tabler-file-filled.svg SystemSymbols/tabler-file-filled.svg
	SystemSymbols/tabler-file-text-filled.svg SystemSymbols/tabler-file-text-filled.svg
	SystemSymbols/tabler-grid-dots.svg SystemSymbols/tabler-grid-dots.svg
	SystemSymbols/tabler-hand-finger.svg SystemSymbols/tabler-hand-finger.svg
	SystemSymbols/tabler-hand-move.svg SystemSymbols/tabler-hand-move.svg
	SystemSymbols/tabler-hand-off.svg SystemSymbols/tabler-hand-off.svg
	SystemSymbols/tabler-heart-off.svg SystemSymbols/tabler-heart-off.svg
	SystemSymbols/tabler-help-circle-filled.svg SystemSymbols/tabler-help-circle-filled.svg
	SystemSymbols/tabler-history.svg SystemSymbols/tabler-history.svg
	SystemSymbols/tabler-hourglass.svg SystemSymbols/tabler-hourglass.svg
	SystemSymbols/tabler-hourglass-low.svg SystemSymbols/tabler-hourglass-low.svg
	SystemSymbols/tabler-id.svg SystemSymbols/tabler-id.svg
	SystemSymbols/tabler-id-filled.svg SystemSymbols/tabler-id-filled.svg
	SystemSymbols/tabler-infinity.svg SystemSymbols/tabler-infinity.svg
	SystemSymbols/tabler-karate.svg SystemSymbols/tabler-karate.svg
	SystemSymbols/tabler-key.svg SystemSymbols/tabler-key.svg
	SystemSymbols/tabler-key-off.svg SystemSymbols/tabler-key-off.svg
	SystemSymbols/tabler-language.svg SystemSymbols/tabler-language.svg
	SystemSymbols/tabler-lasso.svg SystemSymbols/tabler-lasso.svg
	SystemSymbols/tabler-list-search.svg SystemSymbols/tabler-list-search.svg
	SystemSymbols/tabler-location.svg SystemSymbols/tabler-location.svg
	SystemSymbols/tabler-logout.svg SystemSymbols/tabler-logout.svg
	SystemSymbols/tabler-mail-opened-filled.svg SystemSymbols/tabler-mail-opened-filled.svg
	SystemSymbols/tabler-masks-theater.svg SystemSymbols/tabler-masks-theater.svg
	SystemSymbols/tabler-math-function.svg SystemSymbols/tabler-math-function.svg
	SystemSymbols/tabler-maximize.svg SystemSymbols/tabler-maximize.svg
	SystemSymbols/tabler-message.svg SystemSymbols/tabler-message.svg
	SystemSymbols/tabler-message-circle.svg SystemSymbols/tabler-message-circle.svg
	SystemSymbols/tabler-message-circle-filled.svg SystemSymbols/tabler-message-circle-filled.svg
	SystemSymbols/tabler-message-filled.svg SystemSymbols/tabler-message-filled.svg
	SystemSymbols/tabler-messages.svg SystemSymbols/tabler-messages.svg
	SystemSymbols/tabler-mood-smile-filled.svg SystemSymbols/tabler-mood-smile-filled.svg
	SystemSymbols/tabler-movie.svg SystemSymbols/tabler-movie.svg
	SystemSymbols/tabler-movie-filled.svg SystemSymbols/tabler-movie-filled.svg
	SystemSymbols/tabler-mug.svg SystemSymbols/tabler-mug.svg
	SystemSymbols/tabler-mug-filled.svg SystemSymbols/tabler-mug-filled.svg
	SystemSymbols/tabler-navigation.svg SystemSymbols/tabler-navigation.svg
	SystemSymbols/tabler-navigation-filled.svg SystemSymbols/tabler-navigation-filled.svg
	SystemSymbols/tabler-palette.svg SystemSymbols/tabler-palette.svg
	SystemSymbols/tabler-palette-filled.svg SystemSymbols/tabler-palette-filled.svg
	SystemSymbols/tabler-percentage.svg SystemSymbols/tabler-percentage.svg
	SystemSymbols/tabler-picture-in-picture.svg SystemSymbols/tabler-picture-in-picture.svg
	SystemSymbols/tabler-pills.svg SystemSymbols/tabler-pills.svg
	SystemSymbols/tabler-pills-filled.svg SystemSymbols/tabler-pills-filled.svg
	SystemSymbols/tabler-ping-pong.svg SystemSymbols/tabler-ping-pong.svg
	SystemSymbols/tabler-plane-arrival-filled.svg SystemSymbols/tabler-plane-arrival-filled.svg
	SystemSymbols/tabler-plane-departure-filled.svg SystemSymbols/tabler-plane-departure-filled.svg
	SystemSymbols/tabler-player-track-next.svg SystemSymbols/tabler-player-track-next.svg
	SystemSymbols/tabler-player-track-prev.svg SystemSymbols/tabler-player-track-prev.svg
	SystemSymbols/tabler-plus-minus.svg SystemSymbols/tabler-plus-minus.svg
	SystemSymbols/tabler-quote-filled.svg SystemSymbols/tabler-quote-filled.svg
	SystemSymbols/tabler-rectangle.svg SystemSymbols/tabler-rectangle.svg
	SystemSymbols/tabler-rectangle-filled.svg SystemSymbols/tabler-rectangle-filled.svg
	SystemSymbols/tabler-report-analytics.svg SystemSymbols/tabler-report-analytics.svg
	SystemSymbols/tabler-rosette.svg SystemSymbols/tabler-rosette.svg
	SystemSymbols/tabler-rosette-discount-check-filled.svg SystemSymbols/tabler-rosette-discount-check-filled.svg
	SystemSymbols/tabler-rosette-filled.svg SystemSymbols/tabler-rosette-filled.svg
	SystemSymbols/tabler-school.svg SystemSymbols/tabler-school.svg
	SystemSymbols/tabler-school-filled.svg SystemSymbols/tabler-school-filled.svg
	SystemSymbols/tabler-selector.svg SystemSymbols/tabler-selector.svg
	SystemSymbols/tabler-shield.svg SystemSymbols/tabler-shield.svg
	SystemSymbols/tabler-shield-check.svg SystemSymbols/tabler-shield-check.svg
	SystemSymbols/tabler-shield-check-filled.svg SystemSymbols/tabler-shield-check-filled.svg
	SystemSymbols/tabler-shield-checkered.svg SystemSymbols/tabler-shield-checkered.svg
	SystemSymbols/tabler-shield-exclamation.svg SystemSymbols/tabler-shield-exclamation.svg
	SystemSymbols/tabler-shield-filled.svg SystemSymbols/tabler-shield-filled.svg
	SystemSymbols/tabler-shield-half.svg SystemSymbols/tabler-shield-half.svg
	SystemSymbols/tabler-shield-off.svg SystemSymbols/tabler-shield-off.svg
	SystemSymbols/tabler-signature.svg SystemSymbols/tabler-signature.svg
	SystemSymbols/tabler-ski-jumping.svg SystemSymbols/tabler-ski-jumping.svg
	SystemSymbols/tabler-snowboarding.svg SystemSymbols/tabler-snowboarding.svg
	SystemSymbols/tabler-sparkle.svg SystemSymbols/tabler-sparkle.svg
	SystemSymbols/tabler-sparkle-filled.svg SystemSymbols/tabler-sparkle-filled.svg
	SystemSymbols/tabler-speakerphone.svg SystemSymbols/tabler-speakerphone.svg
	SystemSymbols/tabler-square.svg SystemSymbols/tabler-square.svg
	SystemSymbols/tabler-square-filled.svg SystemSymbols/tabler-square-filled.svg
	SystemSymbols/tabler-square-rounded.svg SystemSymbols/tabler-square-rounded.svg
	SystemSymbols/tabler-square-rounded-filled.svg SystemSymbols/tabler-square-rounded-filled.svg
	SystemSymbols/tabler-square-x.svg SystemSymbols/tabler-square-x.svg
	SystemSymbols/tabler-square-x-filled.svg SystemSymbols/tabler-square-x-filled.svg
	SystemSymbols/tabler-squares.svg SystemSymbols/tabler-squares.svg
	SystemSymbols/tabler-stack.svg SystemSymbols/tabler-stack.svg
	SystemSymbols/tabler-stack-filled.svg SystemSymbols/tabler-stack-filled.svg
	SystemSymbols/tabler-stack-pop.svg SystemSymbols/tabler-stack-pop.svg
	SystemSymbols/tabler-stack-push.svg SystemSymbols/tabler-stack-push.svg
	SystemSymbols/tabler-stopwatch.svg SystemSymbols/tabler-stopwatch.svg
	SystemSymbols/tabler-swimming.svg SystemSymbols/tabler-swimming.svg
	SystemSymbols/tabler-tag-filled.svg SystemSymbols/tabler-tag-filled.svg
	SystemSymbols/tabler-temperature.svg SystemSymbols/tabler-temperature.svg
	SystemSymbols/tabler-ticket.svg SystemSymbols/tabler-ticket.svg
	SystemSymbols/tabler-ticket-filled.svg SystemSymbols/tabler-ticket-filled.svg
	SystemSymbols/tabler-train.svg SystemSymbols/tabler-train.svg
	SystemSymbols/tabler-train-filled.svg SystemSymbols/tabler-train-filled.svg
	SystemSymbols/tabler-trending-down.svg SystemSymbols/tabler-trending-down.svg
	SystemSymbols/tabler-trending-up.svg SystemSymbols/tabler-trending-up.svg
	SystemSymbols/tabler-trophy.svg SystemSymbols/tabler-trophy.svg
	SystemSymbols/tabler-trophy-filled.svg SystemSymbols/tabler-trophy-filled.svg
	SystemSymbols/tabler-typography.svg SystemSymbols/tabler-typography.svg
	SystemSymbols/tabler-umbrella.svg SystemSymbols/tabler-umbrella.svg
	SystemSymbols/tabler-umbrella-filled.svg SystemSymbols/tabler-umbrella-filled.svg
	SystemSymbols/tabler-user-square.svg SystemSymbols/tabler-user-square.svg
	SystemSymbols/tabler-user-square-filled.svg SystemSymbols/tabler-user-square-filled.svg
	SystemSymbols/tabler-versions.svg SystemSymbols/tabler-versions.svg
	SystemSymbols/tabler-volume-4-filled.svg SystemSymbols/tabler-volume-4-filled.svg
	SystemSymbols/tabler-wand.svg SystemSymbols/tabler-wand.svg
	SystemSymbols/tabler-world.svg SystemSymbols/tabler-world.svg
	SystemSymbols/view-list-ordered-symbolic.svg SystemSymbols/view-list-ordered-symbolic.svg
	SystemSymbols/view-paged-symbolic.svg SystemSymbols/view-paged-symbolic.svg
	SystemSymbols/view-restore-symbolic.svg SystemSymbols/view-restore-symbolic.svg
	SystemSymbols/help-about-symbolic.svg SystemSymbols/help-about-symbolic.svg
	SystemSymbols/tabler-arrow-down-left.svg SystemSymbols/tabler-arrow-down-left.svg
	SystemSymbols/tabler-arrow-down-right.svg SystemSymbols/tabler-arrow-down-right.svg
	SystemSymbols/tabler-arrow-up-left.svg SystemSymbols/tabler-arrow-up-left.svg
	SystemSymbols/tabler-key-filled.svg SystemSymbols/tabler-key-filled.svg
	SystemSymbols/tabler-refresh.svg SystemSymbols/tabler-refresh.svg

	NSMenuArrow.tiff NSMenu.subproj/NSMenuArrow.tiff
	NSMenuViewDoubleRightArrowGray.tiff NSMenu.subproj/NSMenuViewDoubleRightArrowGray.tiff
	NSMenuViewDoubleRightArrow.tiff NSMenu.subproj/NSMenuViewDoubleRightArrow.tiff
	NSMenuCheckmark.png NSMenu.subproj/NSMenuCheckmark.png
	NSMenuMixedState.png NSMenu.subproj/NSMenuMixedState.png
	NSMenuOnState.png NSMenu.subproj/NSMenuOnState.png
	NSMenuOnStateTemplate.png NSMenu.subproj/NSMenuOnStateTemplate.png
	NSMenuMixedStateTemplate.png NSMenu.subproj/NSMenuMixedStateTemplate.png

	NSToolbarOverflowArrow.tiff NSToolbar.subproj/NSToolbarOverflowArrow.tiff
	NSToolbarPrintItem.tiff NSToolbar.subproj/NSToolbarPrintItem.tiff
	NSToolbarMoreToolbarItems.tiff NSToolbar.subproj/NSToolbarMoreToolbarItems.tiff
	NSToolbarShowColorsItem.tiff NSToolbar.subproj/NSToolbarShowColorsItem.tiff
	NSToolbarShowFontsItem.tiff NSToolbar.subproj/NSToolbarShowFontsItem.tiff
	NSToolbarCustomizeToolbarItem.tiff NSToolbar.subproj/NSToolbarCustomizeToolbarItem.tiff

	NSColorPickerSlidersHSB.tiff NSColorPicker.subproj/NSColorPickerSlidersHSB.tiff
	NSColorPickerColorList.tiff NSColorPicker.subproj/NSColorPickerColorList.tiff
	NSColorPickerSlidersCMYK.tiff NSColorPicker.subproj/NSColorPickerSlidersCMYK.tiff
	NSColorPickerSlidersGray.tiff NSColorPicker.subproj/NSColorPickerSlidersGray.tiff
	NSColorPickerSlidersRGB.tiff NSColorPicker.subproj/NSColorPickerSlidersRGB.tiff

	NSColorPickerSlidersIcon.png NSColorPicker.subproj/NSColorPickerSlidersIcon.png
	NSColorWheel.png NSColorPicker.subproj/NSColorWheel.png
	NSColorPickerListIcon.png NSColorPicker.subproj/NSColorPickerListIcon.png
	NSColorPickerWheelIcon.png NSColorPicker.subproj/NSColorPickerWheelIcon.png

	en.lproj/NSColorPickerWheel.nib NSColorPicker.subproj/en.lproj/NSColorPickerWheel.nib/keyedobjects.nib
	en.lproj/NSColorPickerColorList.nib NSColorPicker.subproj/en.lproj/NSColorPickerColorList.nib/keyedobjects.nib
	en.lproj/NSColorPickerSliders.nib NSColorPicker.subproj/en.lproj/NSColorPickerSliders.nib/keyedobjects.nib

	en.lproj/NSColorPanel.nib en.lproj/NSColorPanel.nib/keyedobjects.nib
	en.lproj/NSFontPanel.nib en.lproj/NSFontPanel.nib/keyedobjects.nib
	en.lproj/NSSystemInfoPanel.nib NSSystemInfoPanel/en.lproj/NSSystemInfoPanel.nib/keyedobjects.nib
	en.lproj/NSToolbarCustomizationPalette.nib en.lproj/NSToolbarCustomizationPalette.nib/keyedobjects.nib

	en.lproj/NSSavePanel.nib en.lproj/NSSavePanel.nib
	en.lproj/NSOpenPanel.nib en.lproj/NSOpenPanel.nib
)

generate_sdk_framework(AppKit
    VERSION ${FRAMEWORK_VERSION}
    HEADER "include/AppKit"
)

add_separated_framework(AppKit
	FAT
	CURRENT_VERSION
	SOURCES
		${AppKit_sources}
	RESOURCES
		${AppKit_resources}
	VERSION ${FRAMEWORK_VERSION}
	DEPENDENCIES
		objc
		cxx
		system
		CoreFoundation
		Foundation
		CoreAutoLayout
		Onyx2D
		CoreText
		CoreData
		CollectionViewCore
		OpenGL
		QuartzCore
		CoreGraphics
		ImageIO
		AudioToolbox
		CoreAudio
		SpeechSynthesis
		ColorSync
		# native libraries
		FreeType
		fontconfig
		jpeg png tiff
		CoreServices
		UniformTypeIdentifiers
		HIToolbox
		compression
		# asset catalogs (Assets.car) are read by CoreUI's CUICatalog
		CoreUI
		# SVG images
		CoreSVG
		UIFoundation
		dbus
		DiskArbitration
)

# One AppKit_<arch> library per slice (add_separated_framework), so each slice carries its own re-exports.
foreach (arch IN LISTS DARLING_ARCHS)
	# Applications bind the NSCollectionLayout* names to AppKit, so AppKit re-exports the framework that defines them.
	reexport(AppKit_${arch} CollectionViewCore ${CMAKE_BINARY_DIR}/src/external/cocotron/CollectionViewCore/CollectionViewCore)
	reexport(AppKit_${arch} Foundation ${CMAKE_BINARY_DIR}/src/external/foundation/Foundation)
	reexport(AppKit_${arch} ApplicationServices ${CMAKE_BINARY_DIR}/src/frameworks/ApplicationServices/ApplicationServices)
	# AppKit re-exports the layout classes too, so that programs built for SDKs that declare them in AppKit bind them
	# with AppKit as the library
	reexport(AppKit_${arch} CoreAutoLayout ${CMAKE_BINARY_DIR}/src/external/cocotron/CoreAutoLayout/CoreAutoLayout)
	reexport(AppKit_${arch} UIFoundation ${CMAKE_BINARY_DIR}/src/private-frameworks/UIFoundation/UIFoundation)
endforeach ()

# Since macOS 14 the AppKit Swift overlay is part of AppKit.framework, so applications bind symbols such as
# $s6AppKit17NSApplicationMainys5Int32VAD_SpySpys4Int8VGSgGtF (AppKit.NSApplicationMain) and
# $sSo7NSSoundC6AppKitE4beepyyFZ to AppKit. AppKit therefore re-exports the overlay,
# /usr/lib/swift/libswiftAppKit.dylib, which darling-swift builds from source (target swiftAppKit) when a Swift
# toolchain is available (cmake/swift_toolchain.cmake). The same arrangement as CoreGraphics and CoreText: the
# overlay links against AppKit, so AppKit re-exports an empty placeholder dylib that carries the overlay's install
# name, and the Swift dylib install-name map (cmake/swift_dylib_map.cmake) points that install name at the
# placeholder inside the build. The overlay exists for the 64-bit slices only; without a Swift toolchain AppKit is
# built without the re-export. The placeholder is an Objective-C file because this directory prefixes every C file with
# Foundation/Foundation.h (CMAKE_C_FLAGS above), which a plain C file cannot parse.
if (SWIFT_TOOLCHAIN_FOUND AND BUILD_TARGET_64BIT)
	set(DYLIB_INSTALL_NAME "/usr/lib/swift/libswiftAppKit.dylib")
	set(DARLING_LIB_64BIT_ONLY TRUE)
	add_darling_library(swiftAppKit_placeholder SHARED swift_overlay_placeholder.m)
	set(DARLING_LIB_64BIT_ONLY FALSE)
	unset(DYLIB_INSTALL_NAME)
	target_link_libraries(swiftAppKit_placeholder system)
	set_target_properties(swiftAppKit_placeholder PROPERTIES
		LINKER_LANGUAGE C
		OUTPUT_NAME "swiftAppKit_placeholder")
	# The overlay has every 64-bit slice
	foreach (arch IN LISTS DARLING_ARCHS_64BIT)
		reexport(AppKit_${arch} swiftAppKit_placeholder
			"${CMAKE_CURRENT_BINARY_DIR}/libswiftAppKit_placeholder.dylib")
	endforeach ()
elseif (NOT SWIFT_TOOLCHAIN_FOUND)
	message(STATUS "AppKit: no Swift toolchain, so no Swift overlay to re-export")
endif ()

# The ppc slice (opt-in, see cmake/darling_ppc.cmake): the same sources, with the API that takes a Block and what has
# no ppc slice (UniformTypeIdentifiers, libcompression, DiskArbitration, CoreImage, AudioToolbox for now) left out where
# it is used. It re-exports the frameworks the other slices re-export. The host headers (FreeType, fontconfig, D-Bus)
# come after the SDK's.
if (DARLING_PPC)
	set(ak_ppc_mirror_root "${CMAKE_CURRENT_BINARY_DIR}/ppc-mirror/cocotron")
	set(ak_ppc_mirror "${ak_ppc_mirror_root}/AppKit")
	set(cf_ppc_mirror_dir "${CMAKE_BINARY_DIR}/src/external/corefoundation/ppc-mirror")
	set(fnd_ppc_mirror "${CMAKE_BINARY_DIR}/src/external/foundation/ppc-mirror/foundation")
	set(o2_ppc_mirror "${CMAKE_BINARY_DIR}/src/external/cocotron/Onyx2D/ppc-mirror/onyx2d")
	set(cg_ppc_mirror "${CMAKE_BINARY_DIR}/src/external/cocotron/CoreGraphics/ppc-mirror/coregraphics")
	set(ct_ppc_mirror "${CMAKE_BINARY_DIR}/src/external/cocotron/CoreText/ppc-mirror/coretext")
	set(qc_ppc_mirror "${CMAKE_BINARY_DIR}/src/external/cocotron/QuartzCore/ppc-mirror/quartzcore")
	set(cd_ppc_mirror "${CMAKE_BINARY_DIR}/src/external/cocotron/CoreData/ppc-mirror/coredata")
	set(uif_ppc_mirror "${CMAKE_BINARY_DIR}/src/private-frameworks/UIFoundation/ppc-mirror/uifoundation")
	set(appkit_host_ppc_include_options "")
	foreach (dir IN LISTS FREETYPE_INCLUDE_DIRS PC_FONTCONFIG_INCLUDE_DIRS PC_DBUS_INCLUDE_DIRS)
		list(APPEND appkit_host_ppc_include_options -idirafter "${dir}")
	endforeach ()
	set(appkit_ppc_sources "")
	# what the copy writes; a source used from where it is must not be among them, or `ninja -t clean` deletes it
	set(appkit_ppc_byproducts "")
	foreach (source IN LISTS AppKit_sources)
		if (source MATCHES "\\.cpp$")
			# plain C++, which the copy leaves out
			list(APPEND appkit_ppc_sources "${CMAKE_CURRENT_SOURCE_DIR}/${source}")
		else ()
			list(APPEND appkit_ppc_sources "${ak_ppc_mirror}/${source}")
			list(APPEND appkit_ppc_byproducts "${ak_ppc_mirror}/${source}")
		endif ()
	endforeach ()
	list(REMOVE_DUPLICATES appkit_ppc_sources)
	list(REMOVE_DUPLICATES appkit_ppc_byproducts)
	# The Objective-C sources get the headers the other slices force-include (CMAKE_C_FLAGS above); plain C++ does not
	set(appkit_ppc_objc_sources ${appkit_ppc_sources})
	list(FILTER appkit_ppc_objc_sources INCLUDE REGEX "\\.mm?$")
	set_property(SOURCE ${appkit_ppc_objc_sources} APPEND_STRING PROPERTY PPC_COMPILE_FLAGS
		" -include math.h -include stdlib.h -include CoreFoundation/CoreFoundation.h -include Foundation/Foundation.h")
	# The X11 backend's and Cocoa's ppc slices are compiled from this copy as well, so their sources are byproducts of it too
	set(x11_backend_ppc_sources X11Display.m X11AppMenu.m X11Window.m X11SubWindow.m X11Event.m)
	list(TRANSFORM x11_backend_ppc_sources PREPEND "${ak_ppc_mirror}/X11.backend/")
	# ... and the Wayland backend's (the glue it shares with CoreGraphics' backend comes from the copy of that directory)
	set(wayland_backend_ppc_sources WaylandAppMenu.m WaylandCursor.m WaylandDisplay.m WaylandWindow.m
		WaylandToplevelIcon.m WaylandSubWindow.m)
	list(TRANSFORM wayland_backend_ppc_sources PREPEND "${ak_ppc_mirror}/Wayland.backend/")
	list(APPEND wayland_backend_ppc_sources "${ak_ppc_mirror_root}/CoreGraphics/WaylandSupport/WaylandLibrary.m")
	# the whole of cocotron, for the sibling directories AppKit includes from (CoreAutoLayout, CoreText)
	darling_ppc_mirror(appkit_ppc_mirror_target "${CMAKE_CURRENT_SOURCE_DIR}/.." "${ak_ppc_mirror_root}"
		BYPRODUCTS ${appkit_ppc_byproducts} ${x11_backend_ppc_sources} ${wayland_backend_ppc_sources}
			"${ak_ppc_mirror_root}/Cocoa/Cocoa.m")
	set(appkit_ppc_include_directories "${ak_ppc_mirror}" "${ak_ppc_mirror_root}" "${ak_ppc_mirror_root}/CoreText"
		"${ak_ppc_mirror_root}/CoreAutoLayout" "${ak_ppc_mirror}/private-include" "${ak_ppc_mirror}/include")
	foreach (dir IN ITEMS nib.subproj NSColorPicker.subproj NSMenu.subproj NSTextView.subproj NSEvent.subproj
			NSColor.subproj RTF.subproj NSToolbar.subproj NSDrawer.subproj X11.backend)
		list(APPEND appkit_ppc_include_directories "${ak_ppc_mirror}/${dir}")
	endforeach ()
	# CoreImage and CoreVideo have no ppc slices; AppKit reads their headers (through QuartzCore's) from these copies
	set(appkit_ci_ppc_mirror "${CMAKE_CURRENT_BINARY_DIR}/ppc-mirror/coreimage-include")
	set(appkit_cv_ppc_mirror "${CMAKE_CURRENT_BINARY_DIR}/ppc-mirror/corevideo-include")
	darling_ppc_mirror(appkit_ci_ppc_mirror_target "${CMAKE_SOURCE_DIR}/src/frameworks/CoreImage/include"
		"${appkit_ci_ppc_mirror}")
	darling_ppc_mirror(appkit_cv_ppc_mirror_target "${CMAKE_SOURCE_DIR}/src/frameworks/CoreVideo/include"
		"${appkit_cv_ppc_mirror}")
	darling_ppc_library(AppKit
		SOURCES ${appkit_ppc_sources}
		COMPILE_DEPENDS "${ak_ppc_mirror_root}.stamp" "${cf_ppc_mirror_dir}/corefoundation.stamp"
			"${fnd_ppc_mirror}.stamp" "${o2_ppc_mirror}.stamp" "${cg_ppc_mirror}.stamp" "${ct_ppc_mirror}.stamp"
			"${qc_ppc_mirror}.stamp" "${cd_ppc_mirror}.stamp" "${uif_ppc_mirror}.stamp"
			"${appkit_ci_ppc_mirror}.stamp" "${appkit_cv_ppc_mirror}.stamp"
		DEFINITIONS -DDEPLOYMENT_TARGET_MACOSX=1 -D__CONSTANT_CFSTRINGS__=1 -D__CONSTANT_STRINGS__=1
			-DOBJC_OLD_DISPATCH_PROTOTYPES=1 -DQD_NO_CURSOR_TYPEDEF
		INCLUDE_DIRECTORIES
			${appkit_ppc_include_directories}
			"${uif_ppc_mirror}/include" "${qc_ppc_mirror}/include" "${qc_ppc_mirror}/private-include"
			"${appkit_ci_ppc_mirror}" "${appkit_cv_ppc_mirror}"
			"${cd_ppc_mirror}/include" "${ct_ppc_mirror}/include" "${cg_ppc_mirror}/include" "${o2_ppc_mirror}/include"
			"${cf_ppc_mirror_dir}/corefoundation" "${cf_ppc_mirror_dir}/corefoundation/include"
			"${fnd_ppc_mirror}/include" "${fnd_ppc_mirror}/include/Foundation"
			"${CMAKE_SOURCE_DIR}/src/private-frameworks/CoreSVG/include"
			"${CMAKE_SOURCE_DIR}/src/frameworks/ApplicationServices/SpeechSynthesis/include"
			"${CMAKE_SOURCE_DIR}/src/frameworks/ColorSync/include"
		COMPILE_OPTIONS
			${appkit_host_ppc_include_options}
			-fconstant-cfstrings
		OUTPUT_NAME AppKit
		INSTALL_NAME /System/Library/Frameworks/AppKit.framework/Versions/C/AppKit
		COMPATIBILITY_VERSION ${DYLIB_COMPAT_VERSION}
		CURRENT_VERSION ${DYLIB_CURRENT_VERSION}
		REEXPORT CollectionViewCore Foundation ApplicationServices CoreAutoLayout UIFoundation
		LIBRARIES system cxx CoreFoundation objc Onyx2D CoreText CoreData OpenGL QuartzCore CoreGraphics ImageIO
			FreeType fontconfig jpeg png tiff CoreServices CoreSVG HIToolbox SpeechSynthesis ColorSync dbus gcc_s_1
		STATIC_LIBGCC)
	add_dependencies(AppKit_ppc appkit_ppc_mirror_target appkit_ci_ppc_mirror_target appkit_cv_ppc_mirror_target
		uifoundation_ppc_mirror_target quartzcore_ppc_mirror_target
		coredata_ppc_mirror_target coretext_ppc_mirror_target coregraphics_ppc_mirror_target onyx2d_ppc_mirror_target
		cf_ppc_mirror foundation_ppc_mirror_target)
	darling_ppc_merge(AppKit AppKit)
endif ()

target_include_directories(AppKit_obj PRIVATE
	private-include
	${CMAKE_SOURCE_DIR}/src/private-frameworks/CoreSVG/include
	# NSLayoutConstraintInternal.h, the view-facing SPI of CoreAutoLayout's constraint class
	${CMAKE_CURRENT_SOURCE_DIR}/../CoreAutoLayout
)

function(add_backend name)
	cmake_parse_arguments(BACKEND "" "INFO_PLIST" "SOURCES;DEPENDENCIES;RESOURCES" ${ARGN})
	set(path "/System/Library/Frameworks/AppKit.framework/Versions/C/Resources/Backends/${name}.backend/Contents")
	set(DYLIB_INSTALL_NAME "${path}/MacOS/${name}")

	add_darling_library(${name}_backend SHARED ${BACKEND_SOURCES})
	set_target_properties(${name}_backend PROPERTIES OUTPUT_NAME "${name}" SUFFIX "" PREFIX "")
	make_fat(${name}_backend)

	if (BACKEND_DEPENDENCIES)
		target_link_libraries(${name}_backend PRIVATE ${BACKEND_DEPENDENCIES})
	endif (BACKEND_DEPENDENCIES)

	install(TARGETS ${name}_backend DESTINATION "libexec/darling${path}/MacOS")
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

# Not indented, to keep the change small: the block ends at the last endif() before the macOS backend.
if (DARLING_X11_BACKEND)
add_backend(X11
	SOURCES
		X11.backend/X11Display.m
		X11.backend/X11AppMenu.m
		X11.backend/X11Window.m
		X11.backend/X11SubWindow.m
		X11.backend/X11Event.m
	INFO_PLIST
		X11.backend/Info.plist
	DEPENDENCIES
		objc
		system
		CoreFoundation
		Foundation
		AppKit
		Onyx2D
		CoreGraphics
		OpenGL
		QuartzCore
		# native libraries
                X11
		Xext
		XRandR
		Xcursor
		fontconfig
		xkbfile
)

# The X11 backend's ppc slice: its sources come from AppKit's sanitized copy; the X11 headers are the host's
if (DARLING_PPC)
	# x11_backend_ppc_sources is set above, next to the copy that makes them
	set_property(SOURCE ${x11_backend_ppc_sources} APPEND_STRING PROPERTY PPC_COMPILE_FLAGS
		" -include math.h -include stdlib.h -include CoreFoundation/CoreFoundation.h -include Foundation/Foundation.h")
	set(x11_backend_host_ppc_include_options ${appkit_host_ppc_include_options})
	foreach (dir IN LISTS X11_INCLUDE_DIR)
		list(APPEND x11_backend_host_ppc_include_options -idirafter "${dir}")
	endforeach ()
	darling_ppc_library(X11_backend
		SOURCES ${x11_backend_ppc_sources}
		COMPILE_DEPENDS "${ak_ppc_mirror_root}.stamp" "${cf_ppc_mirror_dir}/corefoundation.stamp"
			"${fnd_ppc_mirror}.stamp" "${o2_ppc_mirror}.stamp" "${cg_ppc_mirror}.stamp" "${ct_ppc_mirror}.stamp"
			"${qc_ppc_mirror}.stamp" "${cd_ppc_mirror}.stamp" "${uif_ppc_mirror}.stamp"
			"${appkit_ci_ppc_mirror}.stamp" "${appkit_cv_ppc_mirror}.stamp"
		DEFINITIONS -DDEPLOYMENT_TARGET_MACOSX=1 -D__CONSTANT_CFSTRINGS__=1 -D__CONSTANT_STRINGS__=1
			-DOBJC_OLD_DISPATCH_PROTOTYPES=1 -DQD_NO_CURSOR_TYPEDEF
		INCLUDE_DIRECTORIES
			${appkit_ppc_include_directories}
			"${uif_ppc_mirror}/include" "${qc_ppc_mirror}/include" "${qc_ppc_mirror}/private-include"
			"${appkit_ci_ppc_mirror}" "${appkit_cv_ppc_mirror}"
			"${cd_ppc_mirror}/include" "${ct_ppc_mirror}/include" "${cg_ppc_mirror}/include" "${o2_ppc_mirror}/include"
			"${cf_ppc_mirror_dir}/corefoundation" "${cf_ppc_mirror_dir}/corefoundation/include"
			"${fnd_ppc_mirror}/include" "${fnd_ppc_mirror}/include/Foundation"
		COMPILE_OPTIONS
			${x11_backend_host_ppc_include_options}
			-fconstant-cfstrings
		OUTPUT_NAME X11
		INSTALL_NAME /System/Library/Frameworks/AppKit.framework/Versions/C/Resources/Backends/X11.backend/Contents/MacOS/X11
		LIBRARIES objc system CoreFoundation Foundation AppKit Onyx2D CoreGraphics OpenGL QuartzCore X11 Xext XRandR
			Xcursor fontconfig xkbfile
		STATIC_LIBGCC)
	add_dependencies(X11_backend_ppc appkit_ppc_mirror_target appkit_ci_ppc_mirror_target appkit_cv_ppc_mirror_target
		uifoundation_ppc_mirror_target quartzcore_ppc_mirror_target
		coredata_ppc_mirror_target coretext_ppc_mirror_target coregraphics_ppc_mirror_target onyx2d_ppc_mirror_target
		cf_ppc_mirror foundation_ppc_mirror_target)
	darling_ppc_merge(X11_backend X11_backend)
endif ()
endif ()


# macOS backend: the windows are windows of a macOS host, reached through CoreGraphics' macOS backend (which needs the
# same header, so the two are built together). The plain C files are tested as host programs in macOS.backend/tests.
if (EXISTS "${CMAKE_SOURCE_DIR}/src/desktop-integration/darlinghost/include/darlinghost.h")
	add_backend(macOS
		SOURCES
			macOS.backend/MacOSDisplay.m
			macOS.backend/MacOSMenuBar.m
			macOS.backend/MacOSMenuTable.c
			macOS.backend/MacOSMenuWindow.m
			macOS.backend/MacOSSubWindow.m
			macOS.backend/MacOSWindow.m
			macOS.backend/MacOSWindowDrawing.m
			macOS.backend/MacOSWindowEvents.m
			macOS.backend/MacOSGeometry.c
			macOS.backend/MacOSProps.c
		INFO_PLIST
			macOS.backend/Info.plist
		DEPENDENCIES
			objc
			system
			CoreFoundation
			Foundation
			AppKit
			Onyx2D
			CoreGraphics
	)
	target_include_directories(macOS_backend PRIVATE macOS.backend)
else ()
	message(STATUS "AppKit: not building the macOS backend (needs darlinghost.h)")
endif ()

# Wayland backend. It is used when a compositor is advertised unless the backend is chosen
# explicitly (see WaylandBackendSelected()); otherwise AppKit falls through to X11, when that backend is built
# (DARLING_X11_BACKEND is ON, the default).
# libwayland-client and libxkbcommon are loaded with dlopen() only when it is
# selected, so building it needs just their headers, wayland-scanner and the
# protocol files (see WaylandProtocols.cmake). It is skipped when any of them is missing.
include(${CMAKE_CURRENT_SOURCE_DIR}/../CoreGraphics/WaylandSupport/WaylandProtocols.cmake)

if (WAYLAND_PROTOCOLS_USABLE)
	wayland_protocol_sources(WAYLAND_PROTOCOL_SOURCES "${CMAKE_CURRENT_BINARY_DIR}/Wayland.backend")

	add_backend(Wayland
		SOURCES
			Wayland.backend/WaylandAppMenu.m
			Wayland.backend/WaylandCursor.m
			Wayland.backend/WaylandDisplay.m
			# Client glue shared with the CoreGraphics Wayland backend, which sits below AppKit (and
			# has the one WaylandColorManager).
			../CoreGraphics/WaylandSupport/WaylandLibrary.m
			Wayland.backend/WaylandWindow.m
			Wayland.backend/WaylandToplevelIcon.m
			Wayland.backend/WaylandSubWindow.m
			${WAYLAND_PROTOCOL_SOURCES}
		INFO_PLIST
			Wayland.backend/Info.plist
		DEPENDENCIES
			objc
			system
			CoreFoundation
			Foundation
			AppKit
			Onyx2D
			CoreGraphics
			IOSurface
			OpenGL
	)
	target_include_directories(Wayland_backend PRIVATE
		Wayland.backend
		../CoreGraphics/WaylandSupport
		${CMAKE_SOURCE_DIR}/src/startup/mldr/elfcalls
		${WAYLAND_CLIENT_INCLUDE_DIRS}
		${WAYLAND_CURSOR_INCLUDE_DIRS}
		${XKBCOMMON_INCLUDE_DIRS}
	)

	# The Wayland backend's ppc slice. libwayland-client, libwayland-cursor and libxkbcommon are loaded with dlopen() through
	# elf_calls, as for the other slices, so nothing is linked; their headers are the host's, after the SDK's.
	if (DARLING_PPC)
		set_property(SOURCE ${wayland_backend_ppc_sources} APPEND_STRING PROPERTY PPC_COMPILE_FLAGS
			" -include math.h -include stdlib.h -include CoreFoundation/CoreFoundation.h -include Foundation/Foundation.h")
		set(wayland_backend_host_ppc_include_options -idirafter /usr/include)
		foreach (dir IN LISTS WAYLAND_CLIENT_INCLUDE_DIRS WAYLAND_CURSOR_INCLUDE_DIRS XKBCOMMON_INCLUDE_DIRS)
			list(APPEND wayland_backend_host_ppc_include_options -idirafter "${dir}")
		endforeach ()
		set(wayland_backend_ppc_protocol_sources ${WAYLAND_PROTOCOL_SOURCES})
		darling_ppc_library(Wayland_backend
			SOURCES ${wayland_backend_ppc_sources} ${wayland_backend_ppc_protocol_sources}
			COMPILE_DEPENDS "${ak_ppc_mirror_root}.stamp" "${cf_ppc_mirror_dir}/corefoundation.stamp"
				"${fnd_ppc_mirror}.stamp" "${o2_ppc_mirror}.stamp" "${cg_ppc_mirror}.stamp" "${ct_ppc_mirror}.stamp"
				"${qc_ppc_mirror}.stamp" "${cd_ppc_mirror}.stamp" "${uif_ppc_mirror}.stamp"
				"${appkit_ci_ppc_mirror}.stamp" "${appkit_cv_ppc_mirror}.stamp"
			DEFINITIONS -DDEPLOYMENT_TARGET_MACOSX=1 -D__CONSTANT_CFSTRINGS__=1 -D__CONSTANT_STRINGS__=1
				-DOBJC_OLD_DISPATCH_PROTOTYPES=1 -DQD_NO_CURSOR_TYPEDEF
			INCLUDE_DIRECTORIES
				${appkit_ppc_include_directories}
				"${ak_ppc_mirror}/Wayland.backend" "${ak_ppc_mirror_root}/CoreGraphics/WaylandSupport"
				"${CMAKE_SOURCE_DIR}/src/startup/mldr/elfcalls"
				"${uif_ppc_mirror}/include" "${qc_ppc_mirror}/include" "${qc_ppc_mirror}/private-include"
				"${appkit_ci_ppc_mirror}" "${appkit_cv_ppc_mirror}"
				"${cd_ppc_mirror}/include" "${ct_ppc_mirror}/include" "${cg_ppc_mirror}/include" "${o2_ppc_mirror}/include"
				"${cf_ppc_mirror_dir}/corefoundation" "${cf_ppc_mirror_dir}/corefoundation/include"
				"${fnd_ppc_mirror}/include" "${fnd_ppc_mirror}/include/Foundation"
			COMPILE_OPTIONS
				${appkit_host_ppc_include_options}
				${wayland_backend_host_ppc_include_options}
				-fconstant-cfstrings
			OUTPUT_NAME Wayland
			INSTALL_NAME /System/Library/Frameworks/AppKit.framework/Versions/C/Resources/Backends/Wayland.backend/Contents/MacOS/Wayland
			LIBRARIES objc system CoreFoundation Foundation AppKit Onyx2D CoreGraphics OpenGL QuartzCore
			STATIC_LIBGCC)
		add_dependencies(Wayland_backend_ppc appkit_ppc_mirror_target appkit_ci_ppc_mirror_target appkit_cv_ppc_mirror_target
			uifoundation_ppc_mirror_target quartzcore_ppc_mirror_target
			coredata_ppc_mirror_target coretext_ppc_mirror_target coregraphics_ppc_mirror_target onyx2d_ppc_mirror_target
			cf_ppc_mirror foundation_ppc_mirror_target)
		darling_ppc_merge(Wayland_backend Wayland_backend)
	endif ()
else ()
	message(STATUS "AppKit: not building the Wayland backend (needs wayland-client >= 1.20, "
		"wayland-cursor, xkbcommon and wayland-protocols headers and wayland-scanner)")
endif ()
