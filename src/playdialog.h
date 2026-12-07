/* In-game pause screen for native games run by lumen-play (lumen --dialog play). */
#ifndef LUMEN_PLAYDIALOG_H
#define LUMEN_PLAYDIALOG_H
#include <SDL2/SDL.h>
#include "lumen.h"

typedef struct {
   int (*poll)(ui_nav_t *nv, double t);   /* events and navigation for this frame; 1 = quit */
   int (*frame_end)(void);                /* before the swap (record mode); 0 = stop */
} play_dialog_hooks;

/* returns the answer for lumen-buttons: 0 continue, 2 quit, 3 save and quit, 4 save the
 * state, 5 load the state, 6 restart */
int play_dialog_run(SDL_Window *win, const play_dialog_hooks *hk);

#endif
