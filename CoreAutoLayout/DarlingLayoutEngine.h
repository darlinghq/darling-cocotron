/*
 This file is part of Darling.

 Copyright (C) 2026 Lubos Dolezel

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

// The constraint solver shared by AppKit and UIKitCore. Views and layout guides are
// passed as objects that answer the selectors of DarlingLayoutItem.h. Not installed.
#import <Foundation/Foundation.h>
#ifdef __cplusplus
extern "C" {
#endif
// Solves the constraints of root's subtree and sets the frames of the views in it that are laid
// out with constraints. The solver is kept with the view: a pass over the same constraints does
// not solve again, and one that changed only optional constraints solves the priorities from the
// first changed one down.
void DarlingLayoutSubtree(id root);
// Solves the subtree without setting any frame, for a first pass that only finds the widths of wrapping text.
void DarlingLayoutSolveSubtree(id root);
// The size that the last solve of root's subtree gave the view. NO if there was none or it did not size the view.
BOOL DarlingLayoutSolvedSize(id view, id root, NSSize *size);
// The smallest frame size of root that satisfies the constraints of its subtree;
// no frame is changed.
NSSize DarlingLayoutFittingSize(id root);
// The frame size of root that satisfies the constraints of its subtree and is pulled towards
// target with the given priority in each dimension (below required); no frame is changed.
NSSize DarlingLayoutSizeFitting(id root, NSSize target, float horizontalPriority, float verticalPriority);
// The largest frame size of root (clamped to 10000x10000) that satisfies the constraints
// of its subtree at NSLayoutPriorityFittingSizeCompression; no frame is changed.
NSSize DarlingLayoutMaxFittingSize(id root);
// The size a window's content view takes when its subtree's constraints are solved with the
// root's size as a variable that resists change at NSLayoutPriorityWindowSizeStayPut. Returns
// currentSize when the subtree has no constraints or they cannot be satisfied.
NSSize DarlingLayoutPreferredSize(id root, NSSize currentSize);

@class NSLayoutAnchor;

// Auto Layout debugging queries inspect a separate solver so the layout pass
// can continue to use its existing solution and cached input.
BOOL DarlingLayoutHasAmbiguity(id item, NSLayoutAnchor *anchor);
void DarlingLayoutExerciseAmbiguity(id view);
NSArray *DarlingLayoutAffectingConstraints(id item, NSLayoutAnchor *anchor, NSInteger axis);

// Every change that can change a layout result (constraints, frames, intrinsic sizes, the view
// tree, layout flags) advances a generation count. A pass remembers the generation it was made
// at, so a display cycle can skip layout when nothing changed since.
void DarlingLayoutInputsChanged(void);
// The same for a change of a view that has told of it with a stamp of its own (DarlingLayoutItem.h): a pass reads that view
// again, where it reads every view after the function above.
void DarlingLayoutViewInputsChanged(void);
// A number that is greater than all given before, also those of other threads, and never 0.
uint64_t DarlingLayoutNextStamp(void);
// A view's intrinsic size was invalidated. The generation advances, but a pass over a subtree can skip it
// when the views invalidated since its last pass still have the intrinsic size that pass read (a label
// that gets another text of the same width, a slider that moves); returns the new generation, for the
// view to remember (see DarlingLayoutPassNeeded).
uint64_t DarlingLayoutIntrinsicSizeInvalidated(void);
// The frame of a view the solver sizes (translatesAutoresizingMaskIntoConstraints NO, no subview that is not) changed
// other than by a pass. The solver reads the origin of such a view only for an axis no constraint mentions (it keeps the
// view where it is, and no other view depends on that), and solves every other component, so a pass over a tree it is in
// is made again unless the frame only moved an origin the last pass kept. The window fit of that tree reads the frame
// of such a view only through the answers of the view's intrinsic size, so it is skipped when the view answers
// what the last fit read, as for an invalidated intrinsic size. Returns the new generation, for the view to remember.
uint64_t DarlingLayoutFrameChanged(void);
// A change in the view tree of the window (a constraint, a frame, a flag, the tree itself) that a layout pass reads and the
// window's fit reads. Unlike DarlingLayoutInputsChanged, it does not call for the fit of another window. contentView is the
// root view of the window; nil: the view is in no window, which calls for no fit. The view told of it with a stamp.
void DarlingLayoutInputsChangedInTree(id contentView);
uint64_t DarlingLayoutGeneration(void);
typedef enum { DarlingLayoutKindLayout = 0, DarlingLayoutKindWindowFit = 1 } DarlingLayoutKind;
uint64_t DarlingLayoutLastGeneration(id root, DarlingLayoutKind kind);
void DarlingLayoutSetLastGeneration(id root, DarlingLayoutKind kind, uint64_t generation);
// Whether a pass of the given kind over root's subtree can give another result than its last one: NO when
// nothing changed since, or when all that changed is the intrinsic size of views that was invalidated and is,
// when read again, what the last pass used. The pass is then up to date with the current generation. The
// caller has brought the constraints up to date first (-updateConstraintsForSubtreeIfNeeded), which may
// itself change the inputs.
BOOL DarlingLayoutPassNeeded(id root, DarlingLayoutKind kind);
// Whether all that a layout pass over root's subtree reads is as the last one read it, when nothing but intrinsic sizes changed
// after the generation `since`: that is for the caller to know.
BOOL DarlingLayoutSizesUnchanged(id root, uint64_t since);
// Whether the view answers now what the last layout pass over root's subtree read from it (its intrinsic size and the
// other things a pass reads). NO when one of them answers another thing, when a pass is running or did not run to its
// end, and when that pass read no intrinsic size from the view (the root itself, for one).
BOOL DarlingLayoutViewAnswersAsRead(id view, id root);
// Whether the view is in a subtree whose frame a layout pass is setting: the frame changes that
// result from it are not new input.
BOOL DarlingLayoutIsPlacing(id view);

// What the solver kept with root's view (the layout one, or the window fit one) has done: passes that reached
// the solver, rebuilds of the solver from scratch, solves of one
// priority of optional constraints, and passes that found nothing to solve. A hook for tests, not API.
typedef struct {
    uint64_t passes, rebuilds, tierSolves, unchanged;
} DarlingLayoutSolveCounts;
DarlingLayoutSolveCounts DarlingLayoutSolveStatistics(id root, DarlingLayoutKind kind);
#ifdef __cplusplus
}
#endif
