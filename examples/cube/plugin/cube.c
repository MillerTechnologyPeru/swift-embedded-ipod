/***************************************************************************
 *
 * cube.c -- Rockbox plugin host for the Swift port of Rockbox's own
 * apps/plugins/cube.c demo (see source/Cube.swift for the 3D math this
 * calls into). Owns everything Rockbox-shaped: button mapping, the
 * per-axis speed/angle state machine, the draw loop, and (for WIREFRAME/
 * HIDDEN_LINES) turning cube_project's output into rb->lcd_drawline
 * calls -- ported from the original almost line-for-line, minus the
 * multi-target keypad #ifdef ladder (this repo only targets the iPod
 * Nano 2G's IPOD_4G_PAD). SOLID mode just calls cube_draw_solid, which
 * does its own rb->lcd_hline calls via the Rockbox.hline Swift wrapper --
 * see Cube.swift's header comment for why that's a from-scratch scanline
 * fill rather than the original's lib/mylcd+lib/grey triangle fill.
 *
 * Controls (IPOD_4G_PAD, matching the original's mapping for this
 * keypad):
 *   left/right        switch which axis (x/y/z) LEFT/RIGHT below applies to
 *   scroll wheel       adjust that axis's spin speed (or angle, if paused)
 *   MENU (hold)        cycle draw mode (solid / hidden-line / wireframe)
 *   PLAY                pause/resume rotation
 *   SELECT (release)   toggle high-speed spin
 *   MENU (release)     quit
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License
 * as published by the Free Software Foundation; either version 2
 * of the License, or (at your option) any later version.
 *
 ****************************************************************************/

#include "plugin.h"

/* source/Cube.swift. edges/faces mirror the arrays cube_project indexes
 * into internally -- kept in sync by hand, same as the original's own
 * lines[]/faces[] tables versus its rotate/draw code. */
extern unsigned char cube_project(float angle_x, float angle_y, float angle_z,
                                   float screen_x_off, float screen_y_off,
                                   int *out_x, int *out_y);
extern void cube_draw_solid(float angle_x, float angle_y, float angle_z,
                             float screen_x_off, float screen_y_off,
                             const unsigned *colors);

#define CUBE_QUIT_PRE      BUTTON_MENU
#define CUBE_QUIT          (BUTTON_MENU | BUTTON_REL)
#define CUBE_NEXT          BUTTON_RIGHT
#define CUBE_PREV          BUTTON_LEFT
#define CUBE_INC           BUTTON_SCROLL_FWD
#define CUBE_DEC           BUTTON_SCROLL_BACK
#define CUBE_MODE_PRE      BUTTON_MENU
#define CUBE_MODE          (BUTTON_MENU | BUTTON_REPEAT)
#define CUBE_PAUSE         BUTTON_PLAY
#define CUBE_HIGHSPEED_PRE BUTTON_SELECT
#define CUBE_HIGHSPEED     (BUTTON_SELECT | BUTTON_REL)

#define DISP_TIME 30 /* frames the axis/speed HUD stays up after a change */

/* The 12 edges + 6 faces, ported verbatim from cube.c's lines[]/faces[]
 * (see source/Cube.swift's matching `edges`/`faces` tables -- these must
 * stay index-compatible with each other). */
struct line {
    int start, end;
};

static const struct line lines[12] = {
    { 0, 1 }, { 1, 2 }, { 2, 3 }, { 3, 0 },
    { 4, 7 }, { 7, 6 }, { 6, 5 }, { 5, 4 },
    { 0, 4 }, { 1, 5 }, { 2, 6 }, { 3, 7 },
};

struct face {
    int line[4];
};

static const struct face faces[6] = {
    { { 0, 1, 2, 3 } },
    { { 4, 5, 6, 7 } },
    { { 8, 7, 9, 0 } },
    { { 10, 5, 11, 2 } },
    { { 3, 11, 4, 8 } },
    { { 9, 6, 10, 1 } },
};

enum { SOLID, HIDDEN_LINES, WIREFRAME, NUM_MODES };

/* Per-face colors, matching the original's face_colors[] (opposite faces
 * share a color: two red, two green, two blue). LCD_RGBPACK depends on
 * this target's pixel-format config macros, so it's computed here in C
 * rather than passed in as a constant Cube.swift would have to encode
 * some other way. */
static const unsigned face_colors[6] = {
    LCD_RGBPACK(255, 0, 0), LCD_RGBPACK(255, 0, 0),
    LCD_RGBPACK(0, 255, 0), LCD_RGBPACK(0, 255, 0),
    LCD_RGBPACK(0, 0, 255), LCD_RGBPACK(0, 0, 255),
};

struct axis {
    const char *label;
    int speed;
    int angle;
};

static struct axis axes[3] = {
    { "x-axis", 1, 0 },
    { "y-axis", 3, 0 },
    { "z-axis", 2, 0 },
};

static void cube_draw(int mode)
{
    int px[8], py[8];
    unsigned char visible;
    bool line_drawn[12] = { false };
    int i, j;

    rb->lcd_clear_display();

    if (mode == SOLID) {
        cube_draw_solid((float)axes[0].angle, (float)axes[1].angle, (float)axes[2].angle,
                         (float)(LCD_WIDTH / 2), (float)(LCD_HEIGHT / 2), face_colors);
        return;
    }

    visible = cube_project((float)axes[0].angle, (float)axes[1].angle, (float)axes[2].angle,
                            (float)(LCD_WIDTH / 2), (float)(LCD_HEIGHT / 2), px, py);

    if (mode == WIREFRAME) {
        for (i = 0; i < 12; i++)
            rb->lcd_drawline(px[lines[i].start], py[lines[i].start],
                              px[lines[i].end], py[lines[i].end]);
    } else {
        for (i = 0; i < 6; i++) {
            if (!(visible & (1 << i)))
                continue;
            for (j = 0; j < 4; j++) {
                int line = faces[i].line[j];
                if (!line_drawn[line]) {
                    line_drawn[line] = true;
                    rb->lcd_drawline(px[lines[line].start], py[lines[line].start],
                                      px[lines[line].end], py[lines[line].end]);
                }
            }
        }
    }
}

enum plugin_status plugin_start(const void *parameter)
{
    int mode = WIREFRAME;
    int curr = 0;
    int t_disp = 0;
    int lastbutton = BUTTON_NONE;
    bool highspeed = false;
    bool paused = false;
    bool redraw = true;
    bool quit = false;
    int button;

    (void)parameter;

    rb->lcd_setfont(FONT_SYSFIXED);

    while (!quit) {
        if (redraw) {
            cube_draw(mode);
            redraw = false;
        }

        if (t_disp > 0) {
            char buf[32];
            t_disp--;
            rb->snprintf(buf, sizeof(buf), "%s: %d %s", axes[curr].label,
                         paused ? axes[curr].angle : axes[curr].speed,
                         highspeed ? "(hs)" : "");
            rb->lcd_putsxy(0, LCD_HEIGHT - SYSFONT_HEIGHT, buf);
            if (t_disp == 0)
                redraw = true;
        }
        rb->lcd_update();

        if (!paused) {
            int i;

            for (i = 0; i < 3; i++) {
                axes[i].angle += axes[i].speed;
                if (axes[i].angle > 359)
                    axes[i].angle -= 360;
                else if (axes[i].angle < 0)
                    axes[i].angle += 360;
            }
            redraw = true;

            if (highspeed)
                rb->yield();
            else
                rb->sleep(HZ / 25);
            button = rb->button_get(false);
        } else {
            button = rb->button_get_w_tmo(HZ / 25);
        }

        switch (button) {
        case CUBE_INC:
        case CUBE_INC | BUTTON_REPEAT:
            if (!paused) {
                if (axes[curr].speed < 10)
                    axes[curr].speed++;
            } else {
                if (++axes[curr].angle > 359)
                    axes[curr].angle -= 360;
            }
            t_disp = DISP_TIME;
            redraw = true;
            break;

        case CUBE_DEC:
        case CUBE_DEC | BUTTON_REPEAT:
            if (!paused) {
                if (axes[curr].speed > -10)
                    axes[curr].speed--;
            } else {
                if (--axes[curr].angle < 0)
                    axes[curr].angle += 360;
            }
            t_disp = DISP_TIME;
            redraw = true;
            break;

        case CUBE_NEXT:
            if (++curr > 2)
                curr = 0;
            t_disp = DISP_TIME;
            break;

        case CUBE_PREV:
            if (--curr < 0)
                curr = 2;
            t_disp = DISP_TIME;
            break;

        case CUBE_MODE:
            if (lastbutton != CUBE_MODE_PRE)
                break;
            if (++mode >= NUM_MODES)
                mode = 0;
            redraw = true;
            break;

        case CUBE_PAUSE:
            paused = !paused;
            break;

        case CUBE_HIGHSPEED:
            if (lastbutton != CUBE_HIGHSPEED_PRE)
                break;
            highspeed = !highspeed;
            t_disp = DISP_TIME;
            break;

        case CUBE_QUIT:
            if (lastbutton != CUBE_QUIT_PRE)
                break;
            quit = true;
            break;

        default:
            if (rb->default_event_handler(button) == SYS_USB_CONNECTED)
                return PLUGIN_USB_CONNECTED;
            break;
        }
        if (button != BUTTON_NONE)
            lastbutton = button;
    }

    return PLUGIN_OK;
}
