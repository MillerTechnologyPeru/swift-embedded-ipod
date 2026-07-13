/***************************************************************************
 *
 * rockbox_shim.c -- the entire runtime Embedded Swift needs that a Rockbox
 * plugin doesn't otherwise provide. Even a Swift function as trivial as
 * `n &+ 42` references this same fixed set of ten symbols (verified by
 * compiling one standalone and checking `nm -u`): an allocator, five
 * atomic-refcount primitives, one EABI memory helper, and a stack-protector
 * pair. None of the game/plugin logic drives this list -- it's Embedded
 * Swift's baseline runtime floor on armv4t-none-none-eabi.
 *
 * Also implements rb_splash (rockbox_shim.h) -- the one Rockbox call this
 * plugin exposes to Swift, so source/Hello.swift can call back into
 * Rockbox rather than only being called by it.
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License
 * as published by the Free Software Foundation; either version 2
 * of the License, or (at your option) any later version.
 *
 ****************************************************************************/

#include "plugin.h"
#include "rockbox_shim.h"
#include <stdint.h>

/* ------------------------------------------------------------------------ */
/* Allocator: a fixed static arena, since this hello-world never frees.     */
/* A real plugin should size this from rb->plugin_get_buffer() instead --   */
/* see the comment on hello_arena below.                                    */
/* ------------------------------------------------------------------------ */

#define ARENA_SIZE (16 * 1024)
static uint8_t hello_arena[ARENA_SIZE];
static size_t hello_arena_used;

int posix_memalign(void **memptr, size_t alignment, size_t size)
{
    uintptr_t base = (uintptr_t)(hello_arena + hello_arena_used);
    uintptr_t aligned = (base + alignment - 1) & ~(uintptr_t)(alignment - 1);
    size_t used = (size_t)(aligned - (uintptr_t)hello_arena) + size;

    if (used > ARENA_SIZE)
        return 12; /* ENOMEM */
    hello_arena_used = used;
    *memptr = (void *)aligned;
    return 0;
}

void free(void *ptr)
{
    /* Bump allocator: nothing to free. Fine for a hello-world that makes
     * one bounded call; a real plugin needs a real allocator (see the
     * TLSF-backed one in celeste-swift's ports/iPod/plugin/rockbox_shim.c). */
    (void)ptr;
}

/* ------------------------------------------------------------------------ */
/* Atomics: plain (non-atomic) implementations. Correct because everything  */
/* Swift touches runs on the plugin's single main thread.                   */
/* ------------------------------------------------------------------------ */

uint32_t __atomic_load_4(const volatile void *ptr, int memorder)
{
    (void)memorder;
    return *(const volatile uint32_t *)ptr;
}

void __atomic_store_4(volatile void *ptr, uint32_t val, int memorder)
{
    (void)memorder;
    *(volatile uint32_t *)ptr = val;
}

uint32_t __atomic_fetch_add_4(volatile void *ptr, uint32_t val, int memorder)
{
    volatile uint32_t *p = (volatile uint32_t *)ptr;
    uint32_t old = *p;
    (void)memorder;
    *p = old + val;
    return old;
}

uint32_t __atomic_fetch_sub_4(volatile void *ptr, uint32_t val, int memorder)
{
    volatile uint32_t *p = (volatile uint32_t *)ptr;
    uint32_t old = *p;
    (void)memorder;
    *p = old - val;
    return old;
}

int __atomic_compare_exchange_4(volatile void *ptr, void *expected,
                                 uint32_t desired, int weak,
                                 int success_memorder, int failure_memorder)
{
    volatile uint32_t *p = (volatile uint32_t *)ptr;
    uint32_t *exp = (uint32_t *)expected;

    (void)weak;
    (void)success_memorder;
    (void)failure_memorder;
    if (*p == *exp) {
        *p = desired;
        return 1;
    }
    *exp = *p;
    return 0;
}

/* ------------------------------------------------------------------------ */
/* EABI memory helper + stack protector.                                    */
/* ------------------------------------------------------------------------ */

void __aeabi_memclr(void *dest, size_t n)
{
    uint8_t *d = (uint8_t *)dest;
    while (n-- > 0)
        *d++ = 0;
}

/* The 4-byte-aligned variant of the above; the compiler picks whichever
 * matches a given clear's known alignment (examples/cube's corner arrays
 * pulled this one in, hello never needed it). Same implementation --
 * nothing here actually depends on the alignment guarantee. */
void __aeabi_memclr4(void *dest, size_t n)
{
    uint8_t *d = (uint8_t *)dest;
    while (n-- > 0)
        *d++ = 0;
}

uintptr_t __stack_chk_guard = 0x5a5a5a5a;

void __stack_chk_fail(void)
{
    rb->splash(HZ * 3, "stack smashed");
    while (1)
        rb->yield();
}

/* ------------------------------------------------------------------------ */
/* Swift -> Rockbox: the CRockbox module Swift imports (see                 */
/* common/source/Rockbox.swift). `rb` is already valid here -- Rockbox's    */
/* plugin crt0 sets it before plugin_start runs, and this file is compiled  */
/* as an ordinary plugin translation unit, not through Swift's importer, so */
/* it links against Rockbox's own `rb->splash` directly.                   */
/* ------------------------------------------------------------------------ */

void rb_splash(const char *text, int seconds)
{
    rb->splash(HZ * seconds, text);
}

void rb_hline(int x1, int x2, int y)
{
    rb->lcd_hline(x1, x2, y);
}

void rb_set_foreground(unsigned color)
{
    rb->lcd_set_foreground(color);
}

/* ------------------------------------------------------------------------ */
/* Trig, for examples (like cube) doing their own 3D math in Swift. No FPU  */
/* on the ARM940T and no libm on this freestanding target, so this is a     */
/* small self-contained soft-float implementation, not a hardware/library   */
/* call.                                                                     */
/* ------------------------------------------------------------------------ */

static float shim_fmodf(float x, float y)
{
    float ax = (x < 0.0f) ? -x : x;
    float ay = (y < 0.0f) ? -y : y;

    /* y==0, NaN, or |x| infinite. `ax * 0.0f != 0.0f` is false at ax==0
     * (0*0==0) and true only for a true infinity (inf*0==NaN, NaN!=NaN) --
     * unlike the naive `ax == ax + ax` infinity test, which is *also* true
     * at ax==0 and would make shim_fmodf(0, y) wrongly return NaN. */
    if (y == 0.0f || x != x || y != y || (ax * 0.0f) != 0.0f)
        return 0.0f / 0.0f;
    if (ax < ay)
        return x;

    /* Repeatedly subtract the largest power-of-two multiple of |y| that
     * fits: t doubles exactly in binary FP and each subtraction is exact.
     * Both loops are iteration-capped -- a float's exponent range bounds
     * the true number of doublings/subtractions well under 64, so the
     * caps never fire for real inputs, but guarantee this can't hang the
     * plugin's single thread on a pathological input. */
    {
        int outer = 64;
        while (ax >= ay && outer-- > 0) {
            float t = ay;
            int inner = 64;
            while (ax - t >= t && inner-- > 0)
                t += t;
            ax -= t;
        }
    }
    return (x < 0.0f) ? -ax : ax;
}

#define SHIM_TWO_PI 6.28318530717958647692f
#define SHIM_HALF_PI 1.57079632679489661923f

float sinf(float x)
{
    /* Range-reduce to [-pi, pi] via shim_fmodf (note: BOTH wraparound
     * directions -- the polynomial below is only accurate near 0, and an
     * earlier version of this function only handled t > pi, leaving
     * negative inputs like sinf(-6.1) reducing to -6.1 itself, evaluated
     * nowhere near the origin. Verified by comparing against libm's sinf
     * over -720..720 degrees before and after: max error went from ~30
     * -- essentially garbage -- down to the ~0.007 a degree-9 odd
     * polynomial should give.) then a truncated odd Taylor series.
     * Precision only matters for how a rotation *looks*, not
     * gameplay-critical math, so this doesn't need to match libm
     * bit-for-bit. */
    float t = shim_fmodf(x, SHIM_TWO_PI);
    float t2, t3, t5, t7, t9;

    if (t != t) /* NaN in, NaN out */
        return t;
    if (t > 3.14159265358979323846f)
        t -= SHIM_TWO_PI;
    else if (t < -3.14159265358979323846f)
        t += SHIM_TWO_PI;

    t2 = t * t;
    t3 = t2 * t;
    t5 = t3 * t2;
    t7 = t5 * t2;
    t9 = t7 * t2;
    return t - t3 / 6.0f + t5 / 120.0f - t7 / 5040.0f + t9 / 362880.0f;
}

float cosf(float x)
{
    return sinf(x + SHIM_HALF_PI);
}
