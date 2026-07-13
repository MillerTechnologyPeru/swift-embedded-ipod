# swift-embedded-ipod

Embedded Swift for the iPod Nano 2G, running as a [Rockbox](https://www.rockbox.org)
plugin. This is a minimal "hello world": `source/Hello.swift` compiles to a
freestanding ARMv4T object (the Nano 2G's FPU-less ARM940T has no OS, no
libc, and no Swift runtime beyond what Embedded Swift itself needs), and
`plugin/hello.c` is the Rockbox plugin that calls into it.

## How it fits together

Rockbox plugins are C: the OS calls `plugin_start()`, and every system
service (display, buttons, files) goes through an `rb->` function-pointer
table passed in at load time. `plugin/hello.c` is that entry point; it calls
`swift_hello` (declared `@_cdecl` in `source/Hello.swift`) and displays what
came back, which is proof the Swift code actually executed on the device
rather than merely having linked.

The round trip goes both ways. `plugin/rockbox_shim.h` declares `rb_splash`
-- a fixed-arity wrapper Rockbox's own `rb->splash` needs, since Embedded
Swift can't call a variadic C function directly -- and `plugin/module.modulemap`
exposes that header to swiftc's Clang importer as the `CRockbox` module.
`source/Rockbox.swift` wraps it in a small Swift-facing namespace
(`Rockbox.splash(...)`), which `swift_hello` calls before returning: Swift
running on-device, calling back into Rockbox itself, not just being called
by it. This mirrors the `CRockbox` module / `Rockbox` wrapper split
[celeste-swift](https://github.com/colemancda/celeste-swift)'s `ports/iPod`
uses for its own (much larger) Rockbox port -- the natural place to add
more of the `rb->` surface (buttons, LCD, etc.) as this grows.

Even a function as trivial as `n &+ 42` references a small, fixed set of
runtime symbols Embedded Swift always needs on this target regardless of
what it calls: a memory allocator, a handful of atomic-refcount primitives
(harmless as plain, non-atomic operations here -- everything Swift touches
runs on the plugin's single main thread), one EABI memory-clear helper, and
a stack-protector pair. `plugin/rockbox_shim.c` provides all of that too --
nothing about *this* program's logic drives its size, it's Embedded Swift's
baseline floor on `armv4t-none-none-eabi`.

## Building

Requires a Swift toolchain with a prebuilt Embedded Swift stdlib for
`armv4t-none-none-eabi` (swift-6.3.2-RELEASE or newer), and Docker on macOS
(the `arm-elf-eabi-gcc` 9.5 cross toolchain can't be built with an arm64
Darwin host; on native Linux it builds directly).

```sh
make toolchain   # once, ~40 min: arm-elf-eabi-gcc into a Docker volume (or natively on Linux)
make rock        # libhello.a (host swiftc) + Rockbox in-tree build -> build/hello.rock
make install IPOD=/Volumes/<your-ipod>   # -> /.rockbox/rocks/apps/hello.rock
```

Then on the device: **Plugins → Applications → hello**. It should flash
"Hello from Swift!" for one second (Swift calling into Rockbox), then
"Swift says: 42" for three seconds (Rockbox displaying what Swift returned).

Useful individual targets: `make swift` (just the audited `libhello.a`),
`make rockbox-tree` (fetch the pinned Rockbox checkout).

No UI-simulator target -- this is intentionally device-only. A simulator
build needs a host-architecture stand-in for the Swift object (Embedded
Swift can't link `armv4t` code into a host x86_64/arm64 binary); see
celeste-swift's `ports/iPod`, which uses a small C stub for exactly that,
for the pattern if this repo grows past hello-world.
