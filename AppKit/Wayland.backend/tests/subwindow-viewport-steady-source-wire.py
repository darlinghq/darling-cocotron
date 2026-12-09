# Copyright (C) 2026 Darling Developers
#
# Licensed under the MIT license, the same as the rest of this project.
"""Verify WAYLAND_DEBUG=client trace from subwindow-viewport-steady-source.m."""
from pathlib import Path
import re
import sys


RE_GET_VP = re.compile(r'wp_viewporter#\d+\.get_viewport\(new id (wp_viewport#\d+), (wl_surface#\d+)\)')
RE_GET_SUB = re.compile(r'wl_subcompositor#\d+\.get_subsurface\(new id wl_subsurface#\d+, (wl_surface#\d+), (wl_surface#\d+)\)')
RE_SET_SRC = re.compile(r'-> (wp_viewport#\d+)\.set_source\(([^,]+), ([^,]+), ([^,]+), ([^)]+)\)')
RE_ATTACH = re.compile(r'-> (wl_surface#\d+)\.attach\(wl_buffer#(\d+)')
RE_DEST = re.compile(r'-> (wp_viewport#\d+)\.set_destination\(([^)]+)\)')
RE_COMMIT = re.compile(r'^(\[[^\]]+\]).*? -> (wl_surface#\d+)\.commit\(\)')


def verify(path):
    surf_to_vp = {}
    vp_to_surf = {}
    subsurface_parent = {}
    vp_pending_src = {}
    surf_cached_src = {}
    surf_attached = {}
    surf_pending_attach = set()
    surf_dest = {}
    attached_commits_at_dest = {}

    parent_commits = {}
    child_commits = {}
    bad_parent_commits = []
    steady_state_unsets = []
    total_unset_calls = 0

    for lineno, line in enumerate(Path(path).read_text(errors='replace').splitlines(), 1):
        m = RE_GET_VP.search(line)
        if m:
            surf_to_vp[m.group(2)] = m.group(1)
            vp_to_surf[m.group(1)] = m.group(2)
            continue
        m = RE_GET_SUB.search(line)
        if m:
            subsurface_parent[m.group(1)] = m.group(2)
            continue
        m = RE_DEST.search(line)
        if m:
            vp, dest = m.group(1), m.group(2)
            if surf_dest.get(vp) != dest:
                surf_dest[vp] = dest
                s = vp_to_surf.get(vp)
                if s:
                    attached_commits_at_dest[s] = 0
            continue
        m = RE_SET_SRC.search(line)
        if m:
            vp = m.group(1)
            src = (m.group(2).strip(), m.group(3).strip(), m.group(4).strip(), m.group(5).strip())
            vp_pending_src[vp] = src
            if src[0].startswith('-1.'):
                total_unset_calls += 1
                s = vp_to_surf.get(vp)
                # The tracker stops arming the trailing unset once four swaps of the target size have
                # gone through, but the parent commit that follows the last of them still re-arms it, and
                # how many commits this script has counted by then depends on timing. An unset is steady
                # state only well after that.
                if s and attached_commits_at_dest.get(s, 0) >= 8:
                    steady_state_unsets.append((lineno, s, vp))
            continue
        m = RE_ATTACH.search(line)
        if m:
            surf = m.group(1)
            if m.group(2) != '0':
                surf_pending_attach.add(surf)
            continue
        m = RE_COMMIT.search(line)
        if m:
            ts, surf = m.group(1), m.group(2)
            vp = surf_to_vp.get(surf)
            if vp and vp in vp_pending_src:
                surf_cached_src[surf] = vp_pending_src.pop(vp)
            if surf in surf_pending_attach:
                surf_attached[surf] = True
                surf_pending_attach.discard(surf)
                attached_commits_at_dest[surf] = attached_commits_at_dest.get(surf, 0) + 1
            if surf in subsurface_parent:
                child_commits[surf] = child_commits.get(surf, 0) + 1
            children = [c for c, p in subsurface_parent.items() if p == surf]
            if children:
                parent_commits[surf] = parent_commits.get(surf, 0) + 1
                bad = [c for c in children if surf_attached.get(c) and surf_cached_src.get(c, ('',))[0].startswith('-1.')]
                if bad:
                    bad_parent_commits.append((lineno, ts, surf, bad))

    print(f"subsurfaces={len(subsurface_parent)} parent_commits={parent_commits} "
          f"child_commits={child_commits} total_unset_calls={total_unset_calls} "
          f"bad_parent_commits={len(bad_parent_commits)} steady_state_unsets={len(steady_state_unsets)}")
    assert len(subsurface_parent) >= 2, f"expected >= 2 subsurfaces, got {len(subsurface_parent)}"
    assert sum(parent_commits.values()) >= 40, f"expected >= 40 parent commits, got {parent_commits}"
    assert not bad_parent_commits, f"parent committed cached set_source(-1): {bad_parent_commits[:5]}"
    assert not steady_state_unsets, f"steady-state trailing set_source(-1) calls: {steady_state_unsets[:5]}"


if __name__ == '__main__':
    verify(sys.argv[1])
