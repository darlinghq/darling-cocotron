/*
 This file is part of Darling.

 Copyright (C) 2026 Darling Developers

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

// The compiler writes a protocol into the library only if some code there uses it. Programs also look
// protocols up by name (objc_getProtocol, NSProtocolFromString), so this names public ones that nothing
// else in AppKit uses.
//
// The runtime then uses this copy in place of the one in a program. So a protocol belongs here only once its
// declaration, and that of every protocol it adopts, has the documented methods, each required or optional as
// documented.

#import <AppKit/AppKit.h>

#define EMIT(name) (void) @protocol(name)

__attribute__((used)) static void emitProtocols(void) {
    EMIT(NSAccessibilityButton);
    EMIT(NSAccessibilityCheckBox);
    EMIT(NSAccessibilityCustomRotorItemSearchDelegate);
    EMIT(NSAccessibilityElementLoading);
    EMIT(NSAccessibilityGroup);
    EMIT(NSAccessibilityImage);
    EMIT(NSAccessibilityNavigableStaticText);
    EMIT(NSAccessibilityProgressIndicator);
    EMIT(NSAccessibilityRadioButton);
    EMIT(NSAccessibilitySlider);
    EMIT(NSAccessibilityStaticText);
    EMIT(NSAccessibilityStepper);
    EMIT(NSAccessibilitySwitch);
    EMIT(NSAlertDelegate);
    EMIT(NSAnimationDelegate);
    EMIT(NSCollectionLayoutContainer);
    EMIT(NSCollectionLayoutEnvironment);
    EMIT(NSCollectionLayoutVisibleItem);
    EMIT(NSCollectionViewDataSource);
    EMIT(NSComboBoxCellDataSource);
    EMIT(NSComboBoxDataSource);
    EMIT(NSDatePickerCellDelegate);
    EMIT(NSDrawerDelegate);
    EMIT(NSFilePromiseProviderDelegate);
    EMIT(NSGestureRecognizerDelegate);
    EMIT(NSGlyphStorage);
    EMIT(NSImageDelegate);
    EMIT(NSMatrixDelegate);
    EMIT(NSMenuDelegate);
    EMIT(NSPathControlDelegate);
    EMIT(NSSoundDelegate);
    EMIT(NSSplitViewDelegate);
    EMIT(NSStackViewDelegate);
    EMIT(NSTextAttachmentLayout);
    EMIT(NSTextDelegate);
    EMIT(NSTextFinderClient);
    EMIT(NSTextStorageDelegate);
    EMIT(NSToolbarItemValidation);
    EMIT(NSTouchBarDelegate);
    EMIT(NSViewControllerPresentationAnimator);
    EMIT(NSViewToolTipOwner);
    EMIT(NSWindowRestoration);
}
