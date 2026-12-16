/* LPSX render kit (render.c): the 2D drawing every LPSX screen is made of, shared by the
 * dashboard (main.c and its modules) and by lpsx-play's in-game screens.
 *
 * The layout is a 1280x720 logical space (W x H); g_ui_scale maps it to the drawable's
 * 16:9 area (g_vx, g_vy, g_vw, g_vh in device px inside g_dw x g_dh; on a 4:3 output the
 * layout is letterboxed, never stretched). The host program provides logf_(), now_s()
 * and g_home. */
#ifndef LPSX_RENDER_H
#define LPSX_RENDER_H
#include <SDL2/SDL.h>
#include <SDL2/SDL_ttf.h>
#include "gl.h"

#define W 1280
#define H 720

/* ---- provided by the host program */
extern char g_home[256];
void   logf_(const char *fmt, ...);
double now_s(void);

/* ---- output */
extern float g_ui_scale;      /* device px per logical px (1280x720 layout) */
extern int   g_dw, g_dh;      /* drawable size in device px */
extern int   g_vx, g_vy, g_vw, g_vh;   /* the layout's viewport in the drawable: 16:9, centred */
extern mat4  g_ortho;         /* logical px -> clip space: m4_ortho(0, W, H, 0) */
extern float g_rk;            /* the theme's corner rounding (theme_radius()) */
extern unsigned g_frame_id;   /* frames presented: the host increments it after each swap */
void   render_viewport(void);            /* glViewport on the layout's area */
void   render_clear(GLbitfield mask, const float rgba[4]);   /* black around it, rgba in it */

/* ---- programs (render_setup() makes them; the dashboard draws some effects itself) */
extern GLuint g_prog_2d, g_prog_tex, g_vbo_quad, g_vao_quad, g_white;
extern GLint  u2_mvp, u2_tex, u2_color, u2_mode, u2_rect, u2_aux0, u2_aux1, u2_aux2, u2_uvw, u2_dim;
extern GLint  ut_mvp, ut_color, ut_uvw, ut_dim;
extern int    g_progs_cached, g_progs_built;   /* programs loaded from <home>/cache/shaders, compiled */
void   render_setup(void);
void   render_dim(const float d[4]);           /* the scrim folded into the 2D programs (0,0,0,1 = none) */
GLuint link_prog(const char *vs, const char *fs);   /* with the program binary cache */

/* ---- fonts (Outfit; the theme may bring its own) */
extern TTF_Font *g_font_title, *g_font_sub, *g_font_small, *g_font_cover;
extern TTF_Font *g_font_caps, *g_font_medium;   /* kickers (Medium 15), buttons and names (Medium 21) */
TTF_Font *open_font(const char **paths, int size);   /* first path that opens; size in logical px */

/* ---- textures and text */
typedef struct { GLuint tex; float w, h, ink_y; char key[200]; } label_t;
GLuint surface_to_tex(SDL_Surface *s, int mip, float *avg);   /* mip: 0 none, 1 trilinear, 2 nearest level */
GLuint tex_from_surface(SDL_Surface *s);   /* mipmapped RGBA texture; the surface stays the caller's */
GLuint text_tex(TTF_Font *f, const char *s, float *w, float *h);
GLuint text_tex_wrapped(TTF_Font *f, const char *s, int wrap_px, float *w, float *h);   /* honours '\n' */
void   label_set(label_t *l, TTF_Font *f, const char *s);   /* re-renders only when s changes */
void   label_free(label_t *l);

/* ---- drawing */
void   gl_use_2d(void);        /* glUseProgram(g_prog_2d) + sampler 0 */
void   gl_scissor(float x, float y, float w, float h);   /* logical rect, top-left origin */
void   draw_2d(GLuint tex, float x, float y, float w, float h, const float rgba[4], int mode);
void   draw_sdf(GLuint tex, float x, float y, float w, float h, const float rgba[4], int mode);
/* glass rounded rectangle (FS_2D mode 5): fill rgba with a vertical sheen, 1 px inner border */
void   draw_round_rect(float x, float y, float w, float h, float radius, const float rgba[4], float border_alpha);
/* flat rounded rectangle: filled (stroke 0) or a ring of `stroke` px inside its edge */
void   draw_shape(float x, float y, float w, float h, float radius, float stroke, const float rgba[4]);
void   ui_shape(float x, float y, float w, float h, float radius, float stroke, const float rgba[4]);
void   draw_disc(float cx, float cy, float r, const float rgba[4]);
void   draw_shadow(float x, float y, float w, float h, float radius, float blur, float dy, float a);
void   ui_shadow(float x, float y, float w, float h, float radius, float blur, float dy, float a);
void   ui_glass_card(float x, float y, float w, float h, float radius, const float rgba[4], float border_alpha,
                     float blur, float dy, float sh_a);   /* a glass card (draw_round_rect) on its shadow */
/* textured rounded tile (tw x th texels cover-fitted into w x h); sheen < -1 = none */
void   draw_tile(GLuint tex, int tw, int th, float x, float y, float w, float h, float radius,
                 float sheen, float light, const float rgba[4]);
/* image cover-fitted into a rounded rectangle; ends in another program:
 * call gl_use_2d() before more draw_2d() */
void   draw_image(GLuint tex, int tw, int th, float x, float y, float w, float h, float radius, const float rgba[4]);

/* ---- glyphs and icons: <home>/assets/glyphs (or the theme's) by name */
typedef struct { char name[16]; GLuint tex; int w, h; } icon_t;
SDL_Surface  *icon_file(const char *home, const char *name);   /* no GL: any thread */
void          icons_preload(const char *home);                  /* decode the known icons (a worker thread) */
const icon_t *icon_get(const char *home, const char *name);
/* h logical px tall, tinted with c; glyph_w: its width at that height, 0 when missing */
void   glyph_draw(const char *name, float x, float y, float h, const float c[4]);
float  glyph_w(const char *name, float h);

/* ---- tuning and measurement switches (settings / bench) */
extern int    g_card_merge, g_tile_split, g_fx_shadows;
extern int    g_cost_on;   /* LPSX_COST=1: pixels and draws per frame */
extern double g_cost_px_opaque, g_cost_px_blend, g_cost_px_heavy, g_cost_draws;
extern double g_pf_text_ms; extern int g_pf_text_n;   /* text rendered during this frame */
void   cost_add(float w, float h, int mode);
void   cost_add_at(float x, float y, float w, float h, int mode);

#endif
