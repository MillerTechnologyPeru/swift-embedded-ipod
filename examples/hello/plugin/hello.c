/***************************************************************************
 *
 * hello.c -- Rockbox plugin entry point. Calls into the Embedded Swift
 * function in source/Hello.swift (built into libhello.a by the top-level
 * Makefile) and displays what it computed, proving Swift code actually
 * executed on device rather than just having linked successfully.
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License
 * as published by the Free Software Foundation; either version 2
 * of the License, or (at your option) any later version.
 *
 ****************************************************************************/

#include "plugin.h"

/* libhello.a; see source/Hello.swift. */
extern int swift_hello(int n);

enum plugin_status plugin_start(const void *parameter)
{
    char buf[32];
    int result;

    (void)parameter;

    result = swift_hello(0);
    rb->snprintf(buf, sizeof(buf), "Swift says: %d", result);
    rb->splash(HZ * 3, buf);

    return PLUGIN_OK;
}
