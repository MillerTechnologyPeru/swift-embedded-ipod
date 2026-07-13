import CRockbox

/// Swift-facing wrapper over the C shim (the `CRockbox` clang module,
/// following the C-module naming convention). Swift code calls this
/// instead of the raw `rb_*` C functions, keeping the C surface in one
/// place -- splash and a little LCD drawing so far, but the natural spot
/// to add more as this grows (buttons, etc.), mirroring the pattern
/// celeste-swift's `ports/iPod` uses for its own Rockbox port.
///
/// Shared by every example (see mk/common.mk's SWIFT_SRC), so each one
/// builds with the same `Rockbox.*` surface available. Note this is a
/// namespace, not a separately compiled Swift module: each example still
/// builds as its own single `-wmo` module.
///
/// Plain math (sinf/cosf) is declared directly in rockbox_shim.h instead
/// of wrapped here -- there's no reason to route it through a wrapper
/// meant for actual Rockbox calls; see examples/cube.
enum Rockbox {
    /// Show `text` in Rockbox's splash overlay for `seconds`.
    static func splash(_ text: StaticString, seconds: Int32 = 2) {
        rb_splash(UnsafeRawPointer(text.utf8Start).assumingMemoryBound(to: CChar.self), seconds)
    }

    /// Draw a horizontal line on the LCD from `x1` to `x2` (inclusive,
    /// either order) at row `y`, in the current foreground color.
    static func hline(_ x1: Int32, _ x2: Int32, _ y: Int32) {
        rb_hline(x1, x2, y)
    }

    /// Set the LCD's foreground color (packed native pixel format, e.g.
    /// RGB565 on this target) for subsequent drawing calls.
    static func setForeground(_ color: UInt32) {
        rb_set_foreground(color)
    }
}
