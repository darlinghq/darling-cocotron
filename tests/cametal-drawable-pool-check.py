# Copyright (C) 2026 Lubos Dolezel
# SPDX-License-Identifier: GPL-3.0-or-later

"""Exercise CAMetalLayer's pool replacement with host-side image owners."""

import argparse
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("layer_source", type=Path)
parser.add_argument("output_directory", type=Path)
args = parser.parse_args()

source = args.layer_source.read_text()
method = source.split("- (void)recreateDrawables\n{", 1)[1]
# Use the production pool operations and substitute the Objective-C and GL entry points.
body = method[method.index("\tstd::vector<std::shared_ptr<CAMetalDrawableActual>> queued;"):
              method.index("\n\t@synchronized(self) {")]
for before, after in {
    "dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{":
        "dispatchDrop([queued] {",
    "@autoreleasepool": "",
    "[_drawableCondition unlock]": "locked = false",
    "[_drawableCondition broadcast]": "(void)0",
    "[_drawableCondition signal]": "(void)0",
    "[self createDrawablesInGLContext: glContext]": "allocate()",
}.items():
    body = body.replace(before, after)

harness = r"""
#include <array>
#include <cstdio>
#include <functional>
#include <memory>
#include <utility>
#include <vector>

using BOOL = bool;
using NSUInteger = unsigned;
bool locked = true;
unsigned idleImages = 0;
unsigned liveImages = 0;
unsigned drops = 0;
bool callbackUnderLock = false;
bool dispatchUnderLock = false;
bool checked = false;

struct CAMetalDrawableActual {
    bool queued;
    explicit CAMetalDrawableActual(bool queued): queued(queued) {
        ++liveImages;
        if (!queued) ++idleImages;
    }
    ~CAMetalDrawableActual() {
        --liveImages;
        if (!queued) --idleImages;
    }
    void didDrop() {
        ++drops;
        callbackUnderLock |= locked;
    }
};

void replacePool(std::vector<std::function<void()>>& callbacks) {
    std::array<std::shared_ptr<CAMetalDrawableActual>, 3> _drawables {
        std::make_shared<CAMetalDrawableActual>(false),
        std::make_shared<CAMetalDrawableActual>(true),
        std::make_shared<CAMetalDrawableActual>(false),
    };
    decltype(_drawables) dropped;
    const unsigned _maximumDrawableCount = _drawables.size();
    unsigned _queuedDrawableCount = 1;
    const std::array<unsigned, 1> _queuedDrawables { 1 };
    [[maybe_unused]] unsigned _usableDrawablesBitmap = 7;
    const BOOL hold = true;
    const BOOL swapchain = false;
    const int glContext = 1;
    int _semaphoreProbeContext = glContext;
    [[maybe_unused]] BOOL _glImportsSemaphores = false;
    auto drawableContext = [&] { return glContext; };
    auto CAMetalZeroCopyFlushDeferredGLObjects = [](int) {};
    auto CAMetalDrawableGLImportsSemaphores = [] { return false; };
    auto dispatchDrop = [&](auto callback) {
        dispatchUnderLock |= locked;
        callbacks.emplace_back(std::move(callback));
    };
    auto allocate = [&] {
        checked = idleImages == 0 && liveImages == 1 && drops == 0 && locked;
        std::printf("At allocation: %u idle old images, %u live old images, %u drops\n",
                    idleImages, liveImages, drops);
    };

    BODY
}

int main() {
    std::vector<std::function<void()>> callbacks;
    replacePool(callbacks);
    const bool retained = liveImages == 1 && drops == 0 && callbacks.size() == 1;
    for (auto& callback : callbacks) callback();
    callbacks.clear();
    const bool ok = checked && retained && drops == 1 && !dispatchUnderLock && !callbackUnderLock && liveImages == 0;
    std::puts(ok ? "PASS drawable pool replacement" : "FAIL drawable pool replacement");
    return !ok;
}
"""

args.output_directory.mkdir(parents=True, exist_ok=True)
cpp = args.output_directory / "cametal-drawable-pool.cpp"
executable = args.output_directory / "cametal-drawable-pool"
cpp.write_text("// Copyright (C) 2026 Lubos Dolezel\n" + harness.replace("BODY", body))
subprocess.run(["clang++-19", "-std=c++17", "-Wall", "-Wextra", "-Werror", "-O2", "-g0",
                str(cpp), "-o", str(executable)], check=True)
raise SystemExit(subprocess.run([str(executable.resolve())]).returncode)
