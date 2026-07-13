import CRockbox

/// A Swift port of Rockbox's `apps/plugins/cube.c` demo -- a rotating
/// cube, in wireframe, hidden-line, or filled/shaded solid. The split
/// mirrors every other example here: this file is the entire 3D pipeline
/// (rotation, perspective projection, backface culling, and -- for SOLID
/// -- the scanline triangle rasterizer), and `plugin/cube.c` is the whole
/// of what's Rockbox-specific (buttons, the draw loop, deciding which of
/// this file's entry points to call for the current mode). Where the
/// original used Q14 fixed-point trig (`fp14_sin`/`fp14_cos` from
/// `fixedpoint.h`) to avoid the target's missing FPU, this uses plain
/// `Float` and the `sinf`/`cosf` soft-float routines in
/// `common/plugin/rockbox_shim.c` -- the ARM940T has no hardware float
/// either way, so fixed-point bought the original nothing dtype-safety
/// wouldn't also give here.
///
/// SOLID here doesn't use Rockbox's `lib/mylcd`+`lib/grey` plugin helper
/// libraries the original's triangle fill does -- `fillTriangle` below is
/// a small self-contained scanline rasterizer instead, calling back into
/// `Rockbox.hline` (`common/source/Rockbox.swift`) a row at a time. Pulling
/// those libraries into the build wasn't worth it for what this repo is
/// demonstrating; a from-scratch rasterizer is also a better showcase of
/// Swift calling back into Rockbox per-scanline than a library call would
/// be.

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

/// The x coordinate where the edge from `(ax,ay)` to `(bx,by)` crosses
/// scanline `y`, or `nil` if that edge is horizontal (`ay == by`) --
/// zero-height edges (a flat top/bottom on the triangle, or a fully
/// degenerate triangle) have no single crossing point and contribute
/// nothing to the fill. This guard is what keeps the division below safe:
/// `t` is a ratio of two `Int32`s that's only ever computed once `by !=
/// ay` is known, so it's always finite, and `Int32(Float)` (which traps
/// on a non-finite value -- see cube_project's doc comment) never sees
/// one.
private func edgeX(_ y: Int32, _ ax: Int32, _ ay: Int32, _ bx: Int32, _ by: Int32) -> Int32? {
    guard by != ay else { return nil }
    let t = Float(y - ay) / Float(by - ay)
    return ax + Int32(t * Float(bx - ax))
}

/// Fills triangle `(x0,y0)-(x1,y1)-(x2,y2)` (screen coordinates, any
/// winding) in the current foreground color, one `Rockbox.hline` call per
/// scanline row.
private func fillTriangle(_ x0: Int32, _ y0: Int32, _ x1: Int32, _ y1: Int32, _ x2: Int32, _ y2: Int32) {
    var ax = x0, ay = y0, bx = x1, by = y1, cx = x2, cy = y2
    // Sort the three vertices ascending by y, so the fill can walk top to
    // bottom in one pass, switching from the a->b to the b->c edge at the
    // midpoint vertex.
    if ay > by { swap(&ax, &bx); swap(&ay, &by) }
    if by > cy { swap(&bx, &cx); swap(&by, &cy) }
    if ay > by { swap(&ax, &bx); swap(&ay, &by) }

    var y = ay
    while y <= cy {
        if let xLong = edgeX(y, ax, ay, cx, cy) {
            let xShort = y < by ? edgeX(y, ax, ay, bx, by) : edgeX(y, bx, by, cx, cy)
            if let xShort {
                Rockbox.hline(min(xLong, xShort), max(xLong, xShort), y)
            }
        }
        y += 1
    }
}

/// Rotates and projects the cube like `cube_project`, then fills all
/// front-facing quads (as two triangles each, matching the original's
/// `faces[i].corner` winding) in the given per-face colors. `colors` must
/// have 6 entries (native packed pixel format, e.g. RGB565 on this
/// target -- `LCD_RGBPACK` computes that on the C side, since it depends
/// on config macros this freestanding target's Swift can't see).
@_cdecl("cube_draw_solid")
public func cube_draw_solid(
    _ angleXDeg: Float, _ angleYDeg: Float, _ angleZDeg: Float,
    _ screenXOff: Float, _ screenYOff: Float,
    _ colors: UnsafePointer<UInt32>
) {
    var outX = [Int32](repeating: 0, count: 8)
    var outY = [Int32](repeating: 0, count: 8)
    let visible = outX.withUnsafeMutableBufferPointer { xbuf in
        outY.withUnsafeMutableBufferPointer { ybuf in
            cube_project(angleXDeg, angleYDeg, angleZDeg, screenXOff, screenYOff,
                         xbuf.baseAddress!, ybuf.baseAddress!)
        }
    }

    for i in 0..<6 {
        guard visible & (1 << i) != 0 else { continue }
        let c = faces[i].corners
        Rockbox.setForeground(colors[i])
        fillTriangle(outX[c.0], outY[c.0], outX[c.1], outY[c.1], outX[c.2], outY[c.2])
        fillTriangle(outX[c.0], outY[c.0], outX[c.2], outY[c.2], outX[c.3], outY[c.3])
    }
}
