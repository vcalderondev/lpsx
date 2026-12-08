/* Lumen — data model and render services shared by the frontend modules.
 * main.c owns every definition; the other units only use what is declared here. */
#ifndef LUMEN_H
#define LUMEN_H
#include <SDL2/SDL.h>
#include <SDL2/SDL_ttf.h>
#include "render.h"

#define MAX_GAMES 2048
#define MAX_PLATFORMS 32   /* systems + Favourites + folders (collections.h) */

enum { KIND_DISC, KIND_CART, KIND_ARCADE };
typedef struct {
   char title[128], publisher[96], year[16], players[8];
   char content[512], cover[512], bg[512], music[512];
   int platform;
   int port;                   /* a native port of the game (the system's [library] ports folder): runs as a program, no core */
   /* a folder's tile at the start of a system's row (main.c, "folders"): folder = its index + 1
    * (0: a game), fcount its games of this system, members the row's copies of the first four
    * (their covers make the tile's 2 x 2 grid); title, art and music are its first game's */
   int folder, fcount, nmembers, members[4];
   /* runtime */
   GLuint tex;
   int tex_state;              /* 0 none, 2 decoding, 1 loaded, -1 placeholder */
   int has_cover;
   float col[3];               /* average cover colour */
   float acc[3];               /* accent: most saturated hue cluster of the cover */
   int tex_w, tex_h;           /* the cover's proportions (tile cover-fit): the image's size */
   int tex_px;                 /* texels of the texture's top level (cover cache, main.c) */
   double tex_used;            /* last time it was near the selection (cover cache) */
} game_t;

/* System declaration: <home>/systems/<id>.ini (see docs/systems.md). */
typedef struct {
   char id[32], name[48], logo[300], core[128];
   char runner[16], engine[32];   /* [launch] runner = native: lumen-play with lpsx-<engine>.so, no core */
   int has_engine;             /* [launch] engine declared: Lumen's emulator is an option (settings_runs_native) */
   int engine_alpha;           /* [launch] engine_status = alpha: Settings shows Lumen's emulator as an alpha */
   char layout[8], paths[512], exts[128], sound[300];
   char meta[300];             /* layout = stock: metadata file next to the declaration */
   char ports[512];            /* native ports listed with this system's games ([library] ports, default <root>/games/<id>-native) */
   int order, show_name, kind;
   float tile_ar;              /* width / height of this system's game boxes: the shape of its tiles ([media] cover) */
   char flat[32];              /* the launch's illustration: <home>/assets/launch/<flat>/ ([animation] flat, default the id) */
   /* [graphics]: per-core options and RetroArch overrides, "k=v, k=v" lists */
   char gfx_core[48], gfx_enh[640], gfx_orig[640], gfx_ra_enh[160], gfx_ra_orig[160];
   /* third level, "native": core options for a 720p / 1080p output (internal resolution
    * = the display's); has_native when the system declares either list */
   char gfx_nat720[640], gfx_nat1080[640], gfx_ra_nat[160];
   int has_gfx, has_native;
   /* [demo]: attract-mode demos allowed, per-system length (0 = settings demo_seconds) */
   int demo_allowed, demo_seconds;
   /* runtime */
   int first, count;
   int real_first, real_count; /* the system's own games (first / count then point at its row
                                * with folders, copies after the folder tiles, when it has any) */
   int nfolders;               /* folder tiles at the start of this row */
   int folder_of;              /* a folder's own row (opened from its tile): the row it came from + 1, 0 = not */
   int back_sel;               /* ... and the tile it came from there */
   GLuint label, logo_tex;
   int label_w, label_h, logo_w, logo_h;
} platform_t;

extern game_t     g_games[MAX_GAMES];
extern int        g_ngames;
extern platform_t g_plat[MAX_PLATFORMS];
extern int        g_nplat;
extern int        g_nreal_games, g_nreal_plat;   /* games/platforms of the library; the rest are collections */
extern char       g_root[256], g_core_dir[256];   /* g_home: render.h */
/* fonts, labels and the drawing primitives: render.h */

/* one frame of navigation for UI modules: press edges, with auto-repeat on the directions.
 * back = Circle or Square; erase = Square alone (the keyboard tells them apart) */
typedef struct { int up, down, left, right, confirm, back, erase, options, start, l1, r1; } ui_nav_t;

/* UI callbacks implemented in main.c */
void   ui_language_changed(void);   /* rebuild text baked into textures after i18n_set_language() */
void   ui_cards_changed(void);      /* the active profile changed: regenerate the back of the cases */
void   ui_avatar_changed(void);     /* the active profile's avatar.png changed: load it again */
int    ui_avatar(GLuint *tex, int *w, int *h);
void   ui_avatar_draw(float x, float y, float d, float a);   /* picture or initials, a circle of d px */   /* the active profile's picture; 0 = none (initials) */
void   ui_library_changed(void);    /* a setting changed which systems are listed: rescan next frame */

#endif
