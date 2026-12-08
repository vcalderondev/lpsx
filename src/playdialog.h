/* In-game pause screen for native games run by lpsx-play (lpsx --dialog play). */
#ifndef LPSX_PLAYDIALOG_H
#define LPSX_PLAYDIALOG_H
#include <SDL2/SDL.h>
#include "lpsx.h"

typedef struct {
   int (*poll)(ui_nav_t *nv, double t);   /* events and navigation for this frame; 1 = quit */
   int (*frame_end)(void);                /* before the swap (record mode); 0 = stop */
} play_dialog_hooks;

/* returns the answer for lpsx-buttons: 0 continue, 2 quit, 3 save and quit, 4 save the
 * state, 5 load the state, 6 restart */
int play_dialog_run(SDL_Window *win, const play_dialog_hooks *hk);

#endif
