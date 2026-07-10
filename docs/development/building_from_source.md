# Building from source

:::{note}
Most users do not need to build from source. Pre-built binaries for all
supported platforms are included in the release zips available from the
[Godot Asset Library](https://godotengine.org/asset-library/asset/4301) and
[GitHub Releases](https://github.com/lihop/godot-xterm/releases). See
[Installation](../getting_started/installation.md). Building from source is
only necessary if you want to modify the C/C++ code, or build for a platform
for which binaries are not provided.
:::

## One native library per platform

GodotXterm is a GDExtension, so its core is a native library that must be
compiled separately for **each platform and architecture** you want to use it
on. The expected library files are listed in
`addons/godot_xterm/godot-xterm.gdextension` and live in
`addons/godot_xterm/lib/` — for example
`libgodot-xterm.linux.template_debug.x86_64.so`,
`libgodot-xterm.windows.template_debug.x86_64.dll`, and
`libgodot-xterm.macos.template_debug.framework`.

Building on one platform only produces the library for that platform. If you
build on Linux and then copy the project to a Windows machine, the Windows
`.dll` files will be missing and the extension will fail to load.

:::{warning}
The Godot editor itself needs the library for the platform it is running on
(the `debug` build). If it is missing, scripts that extend the native classes
will fail with errors such as `Could not find base class "Terminal"` and the
Terminal and PTY nodes will not appear in the node list. If you see this,
check that `addons/godot_xterm/lib/` contains the library for your current
platform and architecture. The [release zips](https://github.com/lihop/godot-xterm/releases)
contain binaries for all supported platforms, so extracting one over your
project is an easy way to fill in the gaps.
:::

## Getting the source

Clone the repository and initialize the native submodules (libtsm, libuv,
godot-cpp, and node-pty are vendored as git submodules under
`addons/godot_xterm/native/thirdparty/`):

```bash
git clone https://github.com/lihop/godot-xterm.git
cd godot-xterm
git submodule update --init \
    addons/godot_xterm/native/thirdparty/godot-cpp \
    addons/godot_xterm/native/thirdparty/libuv \
    addons/godot_xterm/native/thirdparty/libtsm \
    addons/godot_xterm/native/thirdparty/node-pty
```

Avoid `--recurse-submodules`: the repo also has submodules used only for
documentation and benchmarking, including the entire Godot engine source.
(`just build` initializes the required submodules automatically, except
node-pty, which is only needed for the macOS `spawn-helper` binary.)

## Prerequisites

All platforms need:

- [Git](https://git-scm.com/) (to clone the repo and its submodules)
- [SCons](https://scons.org/) (build system used by godot-cpp; requires Python)
- [CMake](https://cmake.org/) (to build libuv)
- A C/C++ compiler for your platform

### Linux

- gcc (or clang)
- [Just](https://just.systems/) (command runner)
- SCons and CMake from your distribution's package manager

### Windows

- [Visual Studio 2022 Build Tools](https://visualstudio.microsoft.com/downloads/)
  with the "Desktop development with C++" workload (MSVC). This is what CI
  uses to build the official Windows binaries.
- [Python](https://www.python.org/), then SCons via `python -m pip install scons`
- CMake (installed standalone or via the Visual Studio installer)
- [Git for Windows](https://git-scm.com/download/win). Git Bash is also needed
  if you want to use `just`, since the Justfile recipes are written in Bash.

### macOS

- Xcode command line tools (`xcode-select --install`)
- [Just](https://just.systems/), SCons, and CMake (e.g. `brew install just scons cmake`)

## Building

### Linux and macOS

GodotXterm uses a [Justfile](https://just.systems/) to automate the build
process. This handles compiling libuv, godot-cpp, and the GodotXterm native
library for the host platform and architecture:

```bash
# Build native extension (debug)
just build

# Release build
TARGET=release just build

# Clean build artifacts
just clean
```

The debug build is the one loaded by the Godot editor, so build it first.

### Windows

The `just build` recipe also works on Windows when run from a **Git Bash**
shell with `just`, `scons`, and `cmake` on your `PATH`.

Alternatively, run the underlying commands directly. These mirror what CI
does (see `.github/workflows/main.yml`), shown here for a 64-bit debug build
from Git Bash:

```bash
# 1. Build libuv as a static library.
cd addons/godot_xterm/native/thirdparty/libuv
cmake -G "Visual Studio 17 2022" -A x64 -S . -B build \
    -DCMAKE_BUILD_TYPE=debug -DBUILD_SHARED_LIBS=OFF \
    -DCMAKE_POSITION_INDEPENDENT_CODE=TRUE \
    -DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded \
    -DCMAKE_C_FLAGS_DEBUG=-MT -DCMAKE_C_FLAGS_RELEASE=-MT
cmake --build build --config debug

# 2. Build the GodotXterm library.
cd ../..
scons platform=windows target=template_debug arch=x86_64
```

For a release build, use `--config release`, `target=template_release`, and
`-DCMAKE_BUILD_TYPE=release`. For other architectures, change the CMake `-A`
flag (`Win32`, `ARM64`) and the scons `arch` option (`x86_32`, `arm64`) to
match.

:::{note}
libuv is built with the `/MT` (MultiThreaded) CRT flag even for debug builds,
because godot-cpp always builds with the non-debug version of the C runtime.
Mixing CRTs causes link errors, so don't drop these flags.
:::

### Web

Building for web requires Docker, and cross-compiles to WebAssembly inside a
container:

```bash
just build-javascript
```

### Everything

`just build-all` builds the host platform's library plus the web build. There
is no cross-compilation setup for other desktop platforms — to produce, say,
Windows binaries you need to build on Windows (or take them from a
[release zip](https://github.com/lihop/godot-xterm/releases) or the artifacts
of a [CI run](https://github.com/lihop/godot-xterm/actions/workflows/main.yml)).

## Testing your build

After building, test your changes:

```bash
# Run all tests
just test

# Run specific test types
just test unit
just test integration
just test visual
```

## Legacy build script

An older `build.sh` script exists in `addons/godot_xterm/native/` but is
deprecated. Use the Justfile commands above for the current build process.
