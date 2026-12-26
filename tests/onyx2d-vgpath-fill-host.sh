#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/vgpath-host.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT

BASELINE_SRC="${BASELINE_SRC:-}"
OPT_SRC="$ROOT_DIR/Onyx2D/VGPath.m"

extract_impl() {
    local src="$1"
    local prefix="$2"
    local out="$3"
    python3 - "$src" "$prefix" "$out" <<'PY'
import re
import sys

src_path, prefix, out_path = sys.argv[1], sys.argv[2], sys.argv[3]
text = open(src_path, "r", encoding="latin-1").read()

funcs = [
    "Vector2Length",
    "Vector2IsEqual",
    "Vector2IsZero",
    "Vector2MultiplyByFloat",
    "Vector2Add",
    "Vector2Normalize",
    "Vector2Negate",
    "O2PathElementTypeToNumCoordinates",
    "VGPathTransformScale",
    "VGPathCurveSegmentsForScale",
    "VGPathCurveSegments",
    "VGPathQuadSegments",
    "VGPathCubicSegments",
    "VGPathEvalQuad",
    "VGPathEvalCubic",
    "VGPathTessellateIfNeededForTransform",
    "VGPathFill",
    "VGPathGetPointAlong",
    "VGPathGetLength",
    "VGPathAddVertex",
    "VGPathAddEdge",
    "VGPathAddEndPath",
    "VGPathAddLineTo",
    "VGPathAddQuadTo",
    "VGPathAddCubicTo",
    "VGPathTessellateIfNeeded",
]
optional = {
    "VGPathCurveSegmentsForScale",
    "VGPathCurveSegments",
    "VGPathQuadSegments",
    "VGPathCubicSegments",
    "VGPathEvalQuad",
    "VGPathEvalCubic",
}

chunks = []
for name in funcs:
    m = re.search(
        rf"^(?:static(?:\s+inline)?\s+)?[A-Za-z_][A-Za-z0-9_\s\*]*\b{name}\s*\([^;)]*\)\s*\{{",
        text,
        re.M,
    )
    if not m:
        if name in optional:
            continue
        sys.exit(f"missing required function {name} in {src_path}")
    start = m.start()
    i = m.end() - 1
    depth = 0
    while i < len(text):
        ch = text[i]
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                chunks.append(text[start : i + 1])
                break
        i += 1

code = (
    "void VGPathTessellateIfNeeded(VGPath *self);\n\n"
    + "\n\n".join(chunks)
    + "\n"
)
# Prefix all extracted functions so baseline and optimized link side by side.
for name in funcs:
    code = re.sub(rf"\b{name}\b", f"{prefix}{name}", code)
open(out_path, "w", encoding="utf-8").write(code)
PY
}

extract_impl "$OPT_SRC" "opt_" "$WORK_DIR/opt.inc"

DEFINES=(-DOPTIMIZED_INC="\"$WORK_DIR/opt.inc\"")
if [[ -n "$BASELINE_SRC" ]]; then
    extract_impl "$BASELINE_SRC" "base_" "$WORK_DIR/base.inc"
    DEFINES+=(-DHAVE_BASELINE=1 -DBASELINE_INC="\"$WORK_DIR/base.inc\"")
fi

clang -x c -std=c11 \
    -fsanitize=address,undefined -fno-omit-frame-pointer -O1 -g \
    -Wall -Wextra -Werror \
    "${DEFINES[@]}" \
    -I"$SCRIPT_DIR" \
    "$SCRIPT_DIR/onyx2d-vgpath-fill-host.m" \
    -lm -o "$WORK_DIR/vgpath-san"

"$WORK_DIR/vgpath-san"

if [[ -n "$BASELINE_SRC" ]]; then
    clang -x c -std=c11 -O2 -Wall -Wextra -Werror \
        "${DEFINES[@]}" \
        -I"$SCRIPT_DIR" \
        "$SCRIPT_DIR/onyx2d-vgpath-fill-host.m" \
        -lm -o "$WORK_DIR/vgpath-bench"

    RAW="$WORK_DIR/bench.raw"
    for _ in $(seq 1 15); do
        "$WORK_DIR/vgpath-bench" --bench >> "$RAW"
    done

    for case_name in \
        fill_rounded_rect_2x \
        fill_glyph_cubic_32curves_2x \
        fill_quad_curves_24_2x \
        fill_polyline_64_edges \
        tessellate_polyline_64_for_stroke; do
        base_med="$(PREFIX="BENCH base_${case_name} " awk '
            BEGIN { p = ENVIRON["PREFIX"] }
            substr($0, 1, length(p)) == p { a[++n] = $3 }
            END {
                for (i = 1; i <= n; i++)
                    for (j = i + 1; j <= n; j++)
                        if (a[j] < a[i]) { t = a[i]; a[i] = a[j]; a[j] = t }
                print a[int((n + 1) / 2)]
            }' "$RAW")"
        opt_med="$(PREFIX="BENCH opt_${case_name} " awk '
            BEGIN { p = ENVIRON["PREFIX"] }
            substr($0, 1, length(p)) == p { a[++n] = $3 }
            END {
                for (i = 1; i <= n; i++)
                    for (j = i + 1; j <= n; j++)
                        if (a[j] < a[i]) { t = a[i]; a[i] = a[j]; a[j] = t }
                print a[int((n + 1) / 2)]
            }' "$RAW")"
        awk -v name="$case_name" -v b="$base_med" -v o="$opt_med" \
            'BEGIN { printf "MEDIAN %-36s base=%.1f ns  opt=%.1f ns  speedup=%.2fx\n", name, b, o, b / o }'
    done
fi
