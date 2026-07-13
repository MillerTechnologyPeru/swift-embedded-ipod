import CRockbox

/// A Swift port of Rockbox's `apps/plugins/cube.c` demo -- a rotating
/// wireframe cube. The split mirrors every other example here: this file
/// is the entire 3D math (rotation, perspective projection, backface
/// culling), and `plugin/cube.c` is the whole of what's Rockbox-specific
/// (buttons, the draw loop, `rb->lcd_drawline`). Where the original used
/// Q14 fixed-point trig (`fp14_sin`/`fp14_cos` from `fixedpoint.h`) to
/// avoid the target's missing FPU, this uses plain `Float` and the
/// `sinf`/`cosf` soft-float routines in `common/plugin/rockbox_shim.c` --
/// the ARM940T has no hardware float either way, so fixed-point bought
/// the original nothing dtype-safety wouldn't also give here.
///
/// Also dropped: the original's `SOLID` (filled, shaded) draw mode, which
/// needs Rockbox's `lib/mylcd`+`lib/grey` plugin helper libraries for
/// triangle fills -- pulling those into the build isn't worth it for what
/// this repo is demonstrating. `WIREFRAME` and `HIDDEN_LINES` (this
/// file's `visibleFaces` backface-cull result) both only need
/// `rb->lcd_drawline`, already in the plugin API `cube.c` links against
/// directly.

/// Unrotated cube corners, unit cube (scaled by `dist` below). Order
/// matches the original's `sommet[8]` exactly, so `edges`/`faces` below
/// (ported verbatim from `lines[12]`/`faces[6]`) still index correctly.
private let corners: [(x: Float, y: Float, z: Float)] = [
    (-1, -1, -1), (1, -1, -1), (1, 1, -1), (-1, 1, -1),
    (-1, -1, 1), (1, -1, 1), (1, 1, 1), (-1, 1, 1),
]

/// The 12 edges, as corner-index pairs.
let edges: [(Int, Int)] = [
    (0, 1), (1, 2), (2, 3), (3, 0),
    (4, 7), (7, 6), (6, 5), (5, 4),
    (0, 4), (1, 5), (2, 6), (3, 7),
]

/// The 6 faces: 4 corner indices (clockwise viewed from outside, for the
/// backface-cull test below) and the 4 edge indices bounding that face
/// (for `HIDDEN_LINES` mode's shared-edge dedup in cube.c).
let faces: [(corners: (Int, Int, Int, Int), edges: (Int, Int, Int, Int))] = [
    ((0, 1, 2, 3), (0, 1, 2, 3)),
    ((4, 7, 6, 5), (4, 5, 6, 7)),
    ((0, 4, 5, 1), (8, 7, 9, 0)),
    ((2, 6, 7, 3), (10, 5, 11, 2)),
    ((0, 3, 7, 4), (3, 11, 4, 8)),
    ((1, 5, 6, 2), (9, 6, 10, 1)),
]

/// Half the cube's edge length, and the camera's distance along z, both in
/// the same screen-pixel-ish units as `screenXOff`/`screenYOff` below.
/// Tuned to look reasonable on a small LCD; not hardware-specific (unlike
/// the screen center), so this stays a Swift-side constant rather than a
/// `cube_project` parameter.
///
/// `cameraZ` must stay comfortably larger than `dist * sqrt(3)` (a unit
/// cube corner's max distance from the origin) so the perspective
/// division below can never approach a zero (or negative) denominator --
/// with these values the minimum possible depth is ~144, regardless of
/// rotation. `Int32(Float)` traps on a non-finite value (see
/// celeste-swift's `ports/iPod`, which hit exactly that from an unrelated
/// bug), so this margin is load-bearing, not just tuning.
private let dist: Float = 44
private let cameraZ: Float = 220
private let projScale: Float = 256

/// Rotates the cube by the given angles (each in degrees, about that
/// axis), projects all 8 corners to screen space, and reports which faces
/// are front-facing. `outX`/`outY` must each have room for 8 `Int32`s
/// (one per corner, in `corners`/`edges`/`faces` order); the return value
/// is a bitmask with bit `i` set when `faces[i]` is visible (used by
/// HIDDEN_LINES mode; WIREFRAME mode ignores it and draws all 12 edges
/// unconditionally).
@_cdecl("cube_project")
public func cube_project(
    _ angleXDeg: Float, _ angleYDeg: Float, _ angleZDeg: Float,
    _ screenXOff: Float, _ screenYOff: Float,
    _ outX: UnsafeMutablePointer<Int32>, _ outY: UnsafeMutablePointer<Int32>
) -> UInt8 {
    let toRad: Float = 3.14159265358979323846 / 180
    let sx = sinf(angleXDeg * toRad), cx = cosf(angleXDeg * toRad)
    let sy = sinf(angleYDeg * toRad), cy = cosf(angleYDeg * toRad)
    let sz = sinf(angleZDeg * toRad), cz = cosf(angleZDeg * toRad)

    // Combined X * Y * Z rotation matrix -- the same formula as the
    // original's fixed-point `matrice[3][3]`, just without the Q14 scale
    // shifts that fixed-point needed and floats don't.
    let m00 = cz * cy, m10 = sz * cy, m20 = -sy
    let m01 = cz * sy * sx - sz * cx, m11 = sz * sy * sx + cx * cz, m21 = sx * cy
    let m02 = cz * sy * cx + sz * sx, m12 = sz * sy * cx - cz * sx, m22 = cx * cy

    var rz = [Float](repeating: 0, count: 8)
    for i in 0..<8 {
        let p = corners[i]
        let x = p.x * dist, y = p.y * dist, z = p.z * dist
        let rx = m00 * x + m10 * y + m20 * z
        let ry = m01 * x + m11 * y + m21 * z
        rz[i] = m02 * x + m12 * y + m22 * z

        let depth = rz[i] + cameraZ
        outX[i] = Int32(rx * projScale / depth + screenXOff)
        outY[i] = Int32(ry * projScale / depth + screenYOff)
    }

    var visible: UInt8 = 0
    for i in 0..<6 {
        let c = faces[i].corners
        let p0x = outX[c.0], p0y = outY[c.0]
        let p1x = outX[c.1], p1y = outY[c.1]
        let p2x = outX[c.2], p2y = outY[c.2]
        // Backface cull: counter-clockwise 2D winding (in screen space,
        // where y grows downward) means we're looking at the back.
        let cross = (p1x - p0x) * (p2y - p1y) - (p1y - p0y) * (p2x - p1x)
        if cross > 0 {
            visible |= 1 << i
        }
    }
    return visible
}
