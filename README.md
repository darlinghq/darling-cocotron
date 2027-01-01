# The Cocotron

[Darling](https://github.com/darlinghq/darling)'s fork of the Cocotron. It has the sources of the frameworks that macOS applications use for their windows, drawing and object graphs.

| Directory | Framework |
|---|---|
| `AppKit` | AppKit, with X11 and Wayland backends in `X11.backend` and `Wayland.backend` |
| `CoreGraphics` | CoreGraphics, with its own X11 and Wayland backends |
| `CoreText` | CoreText |
| `QuartzCore` | QuartzCore (Core Animation and Core Image) |
| `CoreData` | CoreData |
| `Cocoa` | The Cocoa umbrella framework |
| `Onyx2D` | Onyx2D (private), the 2D rendering library |
| `CoreAutoLayout` | CoreAutoLayout (private), the Auto Layout classes |
| `CollectionViewCore` | CollectionViewCore (private) |

The [Wayland AppKit backend](AppKit/Wayland.backend/README.md) has its own notes, including how to choose between X11 and Wayland.

## Building

This repository is built as part of Darling, where it's the `src/external/cocotron` submodule. See the [build instructions](https://docs.darlinghq.org/build-instructions.html).

## Testing

There's no test target. `tests` has programs that run inside Darling, mostly in Objective-C, and scripts that drive them on X11 or Wayland. Build a program against the installed frameworks and run it with `darling shell`. The comment at the top of a script usually says how to run it and what it needs, and some programs also say how to build them.

`examples` has small applications.

## Code formatting

`clang-format` requires a patch to correctly format Objective-C code.

To build the patched `clang-format`, run `cd formatting; ./build.sh`. It clones and compiles LLVM 10.

To format the code, run `cd formatting; ./format.sh`.

## Contributing

See [Contributing](https://docs.darlinghq.org/contributing/index.html) for how to submit a pull request.

## License

See [LICENSE](LICENSE) and [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md). Some files have their own license headers.
