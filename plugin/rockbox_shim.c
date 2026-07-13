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

uintptr_t __stack_chk_guard = 0x5a5a5a5a;

void __stack_chk_fail(void)
{
    rb->splash(HZ * 3, "stack smashed");
    while (1)
        rb->yield();
}

/* ------------------------------------------------------------------------ */
/* Swift -> Rockbox: the CRockbox module Swift imports (see                 */
/* source/Rockbox.swift). `rb` is already valid here -- Rockbox's plugin    */
/* crt0 sets it before plugin_start runs, and this file is compiled as an   */
/* ordinary plugin translation unit, not through Swift's importer, so it    */
/* links against Rockbox's own `rb->splash` directly.                      */
/* ------------------------------------------------------------------------ */

void rb_splash(const char *text, int seconds)
{
    rb->splash(HZ * seconds, text);
}
