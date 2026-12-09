/* Game details: Down on a game of the shelf. The Home's shelf and hero block step aside
 * and the game is shown whole: its box, its logo (or its title), the play time of the
 * active profile (hours, sessions, last played), the description and the facts that are
 * known (genre, players, region, size, the emulator that runs it, its save).
 *
 * What the scan does not read (Developer= / Genre= of the game's ini, description.txt,
 * logo.png, the size of its files, its save) is read by a worker when the view opens, so
 * opening it never stalls a frame on the stick; each part fades in when it is there.
 * Up, Circle or Square close it; Cross plays; Start opens the game menu. */
#ifndef LPSX_DETAILS_H
#define LPSX_DETAILS_H
#include "lpsx.h"

enum { DT_NONE, DT_PLAY, DT_MENU };

/* its scrim, of the theme's: lighter than the menus' so the game's art glows through */
#define DETAILS_SCRIM 0.78f

void  details_set_font(TTF_Font *title);   /* the title when the game has no logo */
void  details_open(int game_index);
void  details_close(void);
int   details_active(void);                 /* open or still fading out */
int   details_open_now(void);               /* open (not fading out): owns the input */
float details_amount(void);                 /* 0 closed .. 1 open */
void  details_update(const ui_nav_t *nav, double t, float dt);
void  details_draw(double t);
int   details_take(void);                   /* DT_* chosen since the last call (once) */

#endif
