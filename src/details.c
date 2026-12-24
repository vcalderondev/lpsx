/* Game details, see details.h. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <math.h>
#include <dirent.h>
#include <sys/stat.h>
#include "lpsx.h"
#include "details.h"
#include "collections.h"
#include "i18n.h"
#include "image.h"
#include "music.h"
#include "profiles.h"
#include "settings.h"
#include "stats.h"
#include "theme.h"
#include "ui.h"

/* layout (1280 x 720): the box on the left, a column of text on the right, both between
 * the status row and the help bar */
#define TOP      120.0f
#define BOTTOM   634.0f
#define BOX_X    84.0f
#define BOX_W    392.0f
#define COL_X    532.0f
#define COL_W    (W - 84.0f - COL_X)
#define LOGO_W   470.0f
#define LOGO_H   116.0f
#define FACT_H   58.0f
#define FACT_COLS 3
#define MAX_FACTS 6
#define DESC_CHARS 1000  /* read; what is shown is what fits (desc_fit) */
#define LOGO_SIDE 720    /* device px: the logo is never drawn larger (1080p) */

typedef struct {
   /* in */
   int gen, app;
   char content[512], layout[8], saves[300], cover[512];
   int cover_side;
   /* out (the worker's) */
   char developer[96], genre[64], publisher[96], year[16], players[8];
   char region[64];          /* region ids, comma separated: "usa,europe" */
   char desc[DESC_CHARS + 8];
   long long size;           /* bytes of the game's files, -1 unknown */
   int save;                 /* a save of it is in the profile's saves folder */
   SDL_Surface *logo, *box;  /* the logo; the box at the size it is shown here */
} job_t;

static SDL_mutex *s_mx;
static int        s_gen;     /* the open view's job; an older one is dropped when it ends */
static job_t     *s_done;    /* the job of s_gen, finished, for details_update */

static int     s_open, s_gi = -1, s_result;
static spring  s_fade;
static double  s_t0, s_info_t;
static job_t  *s_info;       /* what the worker found for the open game */
static GLuint  s_logo, s_box;
static int     s_logo_w, s_logo_h, s_box_w, s_box_h;
static char    s_emu[96], s_content[512];
static TTF_Font *s_font_title;
static int     s_desc_gen;   /* the job s_desc was wrapped from ... */
static float   s_desc_room;  /* ... into this height */
static label_t s_kick, s_title, s_sub, s_desc, s_stat_k[3], s_stat_v[3], s_fact_k[MAX_FACTS], s_fact_v[MAX_FACTS], s_never;

/* ------------------------------------------------------------------------ */
/* the worker: files on the stick, never on the render thread */

static long read_file(const char *path, char *buf, long n)
{
   FILE *f = fopen(path, "rb");
   long r;
   if (!f) return -1;
   r = (long)fread(buf, 1, (size_t)(n - 1), f);
   fclose(f);
   if (r < 0) r = 0;
   buf[r] = 0;
   return r;
}

/* Key=Value of an ini (any section, the key's case ignored, spaces around '=') */
static void ini_val(const char *ini, const char *key, char *out, size_t n)
{
   const size_t kl = strlen(key);
   const char *p = ini;
   out[0] = 0;
   while (p && *p)
   {
      const char *e = strpbrk(p, "\r\n"), *q = p;
      while (*q == ' ' || *q == '\t') q++;
      if (!strncasecmp(q, key, kl))
      {
         q += kl;
         while (*q == ' ' || *q == '\t') q++;
         if (*q == '=')
         {
            size_t len;
            q++;
            while (*q == ' ' || *q == '\t') q++;
            len = e ? (size_t)(e - q) : strlen(q);
            while (len && (q[len - 1] == ' ' || q[len - 1] == '\t')) len--;
            if (len >= n) len = n - 1;
            memcpy(out, q, len); out[len] = 0;
            return;
         }
      }
      p = e ? e + 1 : NULL;
   }
}

static int has_ext(const char *name, const char *const *exts)
{
   const char *d = strrchr(name, '.');
   int i;
   if (!d) return 0;
   for (i = 0; exts[i]; i++) if (!strcasecmp(d + 1, exts[i])) return 1;
   return 0;
}

/* what is not the game itself in its folder: art, metadata, music */
static const char *const k_side_ext[] = { "png", "jpg", "jpeg", "webp", "ini", "txt", "md", "ogg", "wav", "lic", "srm", "state", NULL };
/* a list of tracks or discs: the size is that of the files it names */
static const char *const k_list_ext[] = { "cue", "m3u", "gdi", "ccd", "toc", NULL };

static long long file_size(const char *path)
{
   struct stat st;
   return stat(path, &st) == 0 && S_ISREG(st.st_mode) ? (long long)st.st_size : -1;
}

/* sum of the folder's files that are part of the game (prefix: only names starting with it) */
static long long folder_size(const char *dir, const char *prefix)
{
   char path[800];
   long long sum = 0;
   int n = 0;
   struct dirent *de;
   DIR *d = opendir(dir);
   if (!d) return -1;
   while ((de = readdir(d)))
   {
      long long s;
      if (de->d_name[0] == '.' || has_ext(de->d_name, k_side_ext) || has_ext(de->d_name, k_list_ext)) continue;
      if (prefix && strncmp(de->d_name, prefix, strlen(prefix))) continue;
      snprintf(path, sizeof path, "%s/%s", dir, de->d_name);
      if ((s = file_size(path)) > 0) { sum += s; n++; }
   }
   closedir(d);
   return n ? sum : -1;
}

/* the regions a name tells: No-Intro tags "(USA, Europe)", "(J)"..., or a PlayStation
 * serial (SLUS-00594, SCES_123.45...) */
static void region_of(const char *name, char *out, size_t n)
{
   static const struct { const char *tag, *id; } tags[] = {
      { "USA", "usa" }, { "U", "usa" }, { "Europe", "europe" }, { "E", "europe" }, { "Japan", "japan" },
      { "J", "japan" }, { "World", "world" }, { "W", "world" }, { "Spain", "spain" }, { "France", "france" },
      { "Germany", "germany" }, { "Italy", "italy" }, { "Korea", "korea" }, { "Brazil", "brazil" },
      { "Asia", "asia" }, { "Australia", "australia" }, { "UK", "uk" } };
   const char *p = name;
   out[0] = 0;
   if (strlen(name) >= 4 && (name[0] == 'S' || name[0] == 's') && strchr("LCIlci", name[1]))
   {  /* a serial: its third letter is the region */
      const char r = (char)(name[2] & ~0x20);
      if (r == 'U') snprintf(out, n, "usa");
      else if (r == 'E') snprintf(out, n, "europe");
      else if (r == 'P') snprintf(out, n, "japan");
      if (out[0] && strchr("SMD", name[3] & ~0x20)) return;
      out[0] = 0;
   }
   while ((p = strchr(p, '(')))
   {
      const char *e = strchr(p, ')');
      char grp[96], *tok, *save = NULL;
      int all = 1, k;
      char ids[64] = "";
      if (!e) break;
      snprintf(grp, sizeof grp, "%.*s", (int)(e - p - 1), p + 1);
      for (tok = strtok_r(grp, ",", &save); tok; tok = strtok_r(NULL, ",", &save))
      {
         int found = 0;
         while (*tok == ' ') tok++;
         for (k = 0; k < (int)(sizeof tags / sizeof tags[0]); k++)
            if (!strcmp(tok, tags[k].tag))
            {
               if (!strstr(ids, tags[k].id))
               { size_t l = strlen(ids); snprintf(ids + l, sizeof ids - l, "%s%s", l ? "," : "", tags[k].id); }
               found = 1; break;
            }
         if (!found) { all = 0; break; }
      }
      if (all && ids[0]) { snprintf(out, n, "%s", ids); return; }   /* the first group that is all regions */
      p = e + 1;
   }
}

/* one paragraph, at most DESC_CHARS bytes, cut after a word with an ellipsis */
static void desc_clean(const char *in, char *out, size_t n)
{
   size_t o = 0;
   int sp = 1;
   for (; *in && o + 1 < n; in++)
   {
      const unsigned char c = (unsigned char)*in;
      if (c == '\r' || c == '\n' || c == '\t' || c == ' ') { if (!sp) { out[o++] = ' '; sp = 1; } continue; }
      out[o++] = (char)c; sp = 0;
   }
   while (o && out[o - 1] == ' ') o--;
   out[o] = 0;
   if (o > DESC_CHARS)
   {
      size_t cut = DESC_CHARS;
      while (cut > DESC_CHARS / 2 && out[cut] != ' ') cut--;
      while (cut && (out[cut - 1] == ' ' || out[cut - 1] == ',' || out[cut - 1] == '.' || out[cut - 1] == ';')) cut--;
      snprintf(out + cut, n - cut, "\xE2\x80\xA6");
   }
}

static int save_in(const char *saves, const char *stem)
{
   char path[800];
   struct dirent *de;
   DIR *d;
   int found = 0;
   if (!saves[0]) return 0;
   snprintf(path, sizeof path, "%s/%s.srm", saves, stem);
   if (file_size(path) > 0) return 1;
   /* RetroArch sorts saves by core when sort_savefiles_enable is on: one folder down */
   if (!(d = opendir(saves))) return 0;
   while (!found && (de = readdir(d)))
   {
      if (de->d_name[0] == '.' || !strcmp(de->d_name, "retroarch-backup")) continue;
      snprintf(path, sizeof path, "%s/%s/%s.srm", saves, de->d_name, stem);
      found = file_size(path) > 0;
   }
   closedir(d);
   return found;
}

static void job_run(job_t *j)
{
   char dir[512], stem[256], base[256], path[800], buf[4096];
   const char *slash = strrchr(j->content, '/');
   char *dot;
   const int files = !strcmp(j->layout, "files");
   j->size = -1;
   if (!slash) return;
   snprintf(dir, sizeof dir, "%.*s", (int)(slash - j->content), j->content);
   snprintf(base, sizeof base, "%s", slash + 1);
   snprintf(stem, sizeof stem, "%s", base);
   if ((dot = strrchr(stem, '.'))) *dot = 0;
   if (j->app)
   {  /* a program (apps layout, native port): its folder is the one with app.ini, the
       * program may be in a subfolder of it */
      int up;
      for (up = 0; up < 3; up++)
      {
         char *s;
         snprintf(path, sizeof path, "%s/app.ini", dir);
         if (file_size(path) >= 0 || !(s = strrchr(dir, '/'))) break;
         *s = 0;
      }
   }

   /* the game's ini: what lpsx-web writes there that the scan does not read */
   if (files) snprintf(path, sizeof path, "%s/%s.ini", dir, stem);
   else snprintf(path, sizeof path, "%s/%s", dir, j->app ? "app.ini" : "Game.ini");
   if (read_file(path, buf, sizeof buf) > 0)
   {
      char reg[64];
      ini_val(buf, "Developer", j->developer, sizeof j->developer);
      ini_val(buf, "Genre", j->genre, sizeof j->genre);
      ini_val(buf, "Publisher", j->publisher, sizeof j->publisher);
      if (!j->publisher[0]) ini_val(buf, "Author", j->publisher, sizeof j->publisher);
      ini_val(buf, "Year", j->year, sizeof j->year);
      ini_val(buf, "Players", j->players, sizeof j->players);
      ini_val(buf, "Discs", reg, sizeof reg);   /* PlayStation: the first disc's serial */
      if (reg[0]) { char *c = strchr(reg, ','); if (c) *c = 0; region_of(reg, j->region, sizeof j->region); }
   }
   if (!j->region[0]) region_of(base, j->region, sizeof j->region);

   /* description.txt (<stem>-description.txt next to a ROM) */
   if (files) snprintf(path, sizeof path, "%s/%s-description.txt", dir, stem);
   else snprintf(path, sizeof path, "%s/description.txt", dir);
   if (read_file(path, buf, sizeof buf) > 0) desc_clean(buf, j->desc, sizeof j->desc);

   /* the size of the game's files: a folder of its own holds only it (psc, stock) */
   if (!j->app)
   {
      if (!files) j->size = folder_size(dir, NULL);
      else if (has_ext(base, k_list_ext)) j->size = folder_size(dir, stem);
      else j->size = file_size(j->content);
   }
   j->save = !j->app && save_in(j->saves, stem);

   /* the logo (logo.png, <stem>-logo.png), then the box at this view's size */
   if (files) snprintf(path, sizeof path, "%s/%s-logo.png", dir, stem);
   else snprintf(path, sizeof path, "%s/logo.png", dir);
   if (file_size(path) > 0) j->logo = image_load_scaled(path, LOGO_SIDE, 0, NULL, NULL);
   if (j->cover[0] && j->cover_side > 0) j->box = image_load_scaled(j->cover, j->cover_side, 0, NULL, NULL);
}

static void job_free(job_t *j)
{
   if (!j) return;
   if (j->logo) SDL_FreeSurface(j->logo);
   if (j->box) SDL_FreeSurface(j->box);
   free(j);
}

static int worker(void *arg)
{
   job_t *j = arg;
   job_run(j);
   SDL_LockMutex(s_mx);
   if (j->gen == s_gen && !s_done) { s_done = j; j = NULL; }
   SDL_UnlockMutex(s_mx);
   job_free(j);   /* the view moved on */
   return 0;
}

/* ------------------------------------------------------------------------ */

void details_set_font(TTF_Font *title) { s_font_title = title; }
int  details_active(void) { return s_open || s_fade.x > 0.01f; }
int  details_open_now(void) { return s_open; }
float details_amount(void) { return clampf(s_fade.x, 0, 1); }
int  details_take(void) { int r = s_result; s_result = DT_NONE; return r; }
void details_close(void) { if (s_open) { s_open = 0; music_sfx(SFX_BACK); } }

static void info_free(void)
{
   job_free(s_info); s_info = NULL;
   if (s_logo) glDeleteTextures(1, &s_logo);
   if (s_box) glDeleteTextures(1, &s_box);
   s_logo = s_box = 0;
   label_free(&s_desc); s_desc_gen = 0;
}

static void emulator_text(const game_t *g, const platform_t *p)
{
   char name[128];
   s_emu[0] = 0;
   if (!strcmp(p->layout, "apps")) snprintf(s_emu, sizeof s_emu, "%s", tr("det.emu_app"));
   else if (g->port) snprintf(s_emu, sizeof s_emu, "%s", tr("det.emu_port"));
   else if (settings_runs_native(p->id, p->runner[0] ? p->runner : "retroarch", p->core, p->has_engine))
   {
      snprintf(name, sizeof name, "lpsx-%s", p->engine[0] ? p->engine : p->id);
      trf(s_emu, sizeof s_emu, "det.emu_lpsx", "engine", name, NULL);
   }
   else if (p->core[0])
   {  /* RetroArch: the core's file name without "_libretro.so" */
      const char *b = strrchr(p->core, '/');
      char *e;
      snprintf(name, sizeof name, "%s", b ? b + 1 : p->core);
      if ((e = strstr(name, "_libretro"))) *e = 0;
      else if ((e = strrchr(name, '.'))) *e = 0;
      trf(s_emu, sizeof s_emu, "det.emu_ra", "core", name, NULL);
   }
}

void details_open(int gi)
{
   const game_t *g;
   const platform_t *p;
   const profile_t *pr = profiles_active();
   job_t *j;
   SDL_Thread *th;
   if (gi < 0 || gi >= g_ngames || g_games[gi].folder) return;
   if (!s_mx) s_mx = SDL_CreateMutex();
   g = &g_games[gi]; p = &g_plat[g->platform];
   s_gi = gi; s_open = 1; s_result = DT_NONE; s_t0 = now_s(); s_info_t = 0;
   if (s_fade.x < 0.02f) { s_fade.x = 0; s_fade.v = 0; }
   snprintf(s_content, sizeof s_content, "%s", g->content);
   info_free();
   emulator_text(g, p);
   if (!(j = calloc(1, sizeof *j))) return;
   SDL_LockMutex(s_mx);
   j->gen = ++s_gen;
   job_free(s_done); s_done = NULL;
   SDL_UnlockMutex(s_mx);
   j->app = !strcmp(p->layout, "apps") || g->port;
   snprintf(j->content, sizeof j->content, "%s", g->content);
   snprintf(j->layout, sizeof j->layout, "%s", p->layout);
   /* the profile's saves: main's are RetroArch's folder (psc/lpsx.conf LPSX_MAIN_SAVES),
    * the others' their own (scripts/run.sh lpsx_profile_dirs) */
   if (!pr || !strcmp(pr->id, "main")) snprintf(j->saves, sizeof j->saves, "%s/retroarch/saves", g_home);
   else snprintf(j->saves, sizeof j->saves, "%s/profiles/%s/saves", g_home, pr->id);
   if (g->has_cover)
   {
      snprintf(j->cover, sizeof j->cover, "%s", g->cover);
      j->cover_side = (int)ceilf((BOTTOM - TOP) * g_ui_scale);
   }
   th = SDL_CreateThread(worker, "details", j);
   if (th) SDL_DetachThread(th);
   else job_free(j);
   music_sfx(SFX_OPEN);
   logf_("details: %s", g->content);
}

void details_update(const ui_nav_t *nav, double t, float dt)
{
   job_t *done = NULL;
   spring_step(&s_fade, s_open ? 1.0f : 0.0f, 150, 20, dt);
   if (s_mx)
   {
      SDL_LockMutex(s_mx);
      done = s_done; s_done = NULL;
      SDL_UnlockMutex(s_mx);
   }
   if (done)
   {
      if (done->gen == s_gen && s_gi >= 0) { info_free(); s_info = done; s_info_t = t; }
      else job_free(done);
   }
   if (s_info && (s_info->box || s_info->logo))
   {  /* GL work: one upload a frame, the box first (each is a few MB with its mipmaps) */
      SDL_Surface **sp = s_info->box ? &s_info->box : &s_info->logo;
      GLuint tex = surface_to_tex(*sp, 1, NULL);
      if (sp == &s_info->box) { s_box = tex; s_box_w = (*sp)->w; s_box_h = (*sp)->h; }
      else { s_logo = tex; s_logo_w = (*sp)->w; s_logo_h = (*sp)->h; }
      SDL_FreeSurface(*sp); *sp = NULL;
   }
   if (!s_open && s_fade.x < 0.01f && (s_info || s_logo || s_box))
   {  /* closed: its memory goes (the HD box is 2 MB) */
      info_free();
      s_gi = -1;
   }
   if (!s_open || !nav || t - s_t0 < 0.12) return;   /* the Down that opened it */
   if (nav->up || nav->back) details_close();
   else if (nav->confirm) { s_open = 0; s_result = DT_PLAY; }
   else if (nav->start) { s_open = 0; s_result = DT_MENU; }
}

/* ------------------------------------------------------------------------ */

static int text_w(TTF_Font *f, const char *s)
{
   int w = 0, h = 0;
   return f && TTF_SizeUTF8(f, s, &w, &h) == 0 ? w : 0;
}

/* the words of src in whole lines of at most width logical px, as many lines as fit in
 * room; the last one ends with an ellipsis when words are left. Measured, not rendered */
static int desc_fit(TTF_Font *f, const char *src, float width, float room, char *out, size_t n)
{
   const int maxw = (int)(width * g_ui_scale), skip = f ? TTF_FontLineSkip(f) : 0;
   const int maxl = skip > 0 ? (int)(room * g_ui_scale / skip) : 0;
   char line[512] = "", test[600];
   const char *p = src;
   int lines = 0;
   size_t o = 0;
   out[0] = 0;
   if (maxl < 1) return 0;
   while (*p)
   {
      const char *e = strchr(p, ' ');
      const size_t wl = e ? (size_t)(e - p) : strlen(p);
      snprintf(test, sizeof test, "%s%s%.*s", line, line[0] ? " " : "", (int)wl, p);
      if (line[0] && text_w(f, test) > maxw)
      {  /* the line is full */
         if (lines + 1 == maxl)
         {  /* the last one: an ellipsis, words off until it fits */
            char *sp;
            snprintf(test, sizeof test, "%s\xE2\x80\xA6", line);
            while (text_w(f, test) > maxw && (sp = strrchr(line, ' '))) { *sp = 0; snprintf(test, sizeof test, "%s\xE2\x80\xA6", line); }
            snprintf(out + o, n - o, "%s", test);
            return lines + 1;
         }
         snprintf(out + o, n - o, "%s\n", line);
         o = strlen(out); lines++;
         snprintf(line, sizeof line, "%.*s", (int)wl, p);
      }
      else snprintf(line, sizeof line, "%s", test);
      p += wl;
      while (*p == ' ') p++;
   }
   if (line[0]) { snprintf(out + o, n - o, "%s", line); lines++; }
   return lines;
}

static void col4(float o[4], int tc, float a) { theme_color(tc, o); o[3] = a; }

/* the light: the theme's, else the accent of the game's cover (main.c lit_color) */
static void lit_of(const game_t *g, float o[4], float a)
{
   float m;
   int i;
   o[3] = a;
   if (theme_lit(o)) return;
   m = fmaxf(g->acc[0], fmaxf(g->acc[1], g->acc[2]));
   for (i = 0; i < 3; i++) o[i] = m > 0.02f ? 0.18f + 0.82f * g->acc[i] / m : 1.0f;
}

/* the part of a staggered entrance that is done: 0 .. 1 */
static float stagger(float a, float from)
{
   const float u = clampf((a - from) / (1.0f - from), 0.0f, 1.0f);
   return u * u * (3.0f - 2.0f * u);
}

static void size_text(char *buf, size_t n, long long b)
{
   char v[24];
   if (b >= 1024LL * 1024 * 1024) { snprintf(v, sizeof v, "%.1f", b / (1024.0 * 1024 * 1024)); trf(buf, n, "det.size_gb", "n", v, NULL); }
   else if (b >= 1024LL * 1024) { snprintf(v, sizeof v, b >= 100LL * 1024 * 1024 ? "%.0f" : "%.1f", b / (1024.0 * 1024)); trf(buf, n, "det.size_mb", "n", v, NULL); }
   else { snprintf(v, sizeof v, "%lld", (b + 1023) / 1024); trf(buf, n, "det.size_kb", "n", v, NULL); }
}

static void region_text(const char *ids, char *buf, size_t n)
{
   char tmp[64], key[32], *tok, *save = NULL;
   size_t l = 0;
   buf[0] = 0;
   snprintf(tmp, sizeof tmp, "%s", ids);
   for (tok = strtok_r(tmp, ",", &save); tok && l + 2 < n; tok = strtok_r(NULL, ",", &save))
   {
      snprintf(key, sizeof key, "region.%s", tok);
      snprintf(buf + l, n - l, "%s%s", l ? ", " : "", tr(key));
      l = strlen(buf);
   }
}

void details_draw(double t)
{
   const float a = details_amount();
   const game_t *g;
   const platform_t *p;
   const game_stats_t *gs;
   const job_t *in = s_info;
   const char *fk[MAX_FACTS], *fv[MAX_FACTS];
   int late[MAX_FACTS];   /* the worker found it: it fades in with the rest of its findings */
   static char fbuf[MAX_FACTS][96];
   char s[400], v[3][96];
   float txt[4], dim[4], hl[4], lit[4];
   float ia, y, x, boxh, boxw;
   int i, nf = 0;
   if (a <= 0.003f || s_gi < 0 || s_gi >= g_ngames) return;
   g = &g_games[s_gi];
   p = &g_plat[g->platform];
   gs = stats_get(g->content);
   ia = in ? clampf((float)(t - s_info_t) / 0.30f, 0.0f, 1.0f) : 0.0f;   /* what the worker found fades in */
   ia = ia * ia * (3.0f - 2.0f * ia);
   gl_use_2d();

   /* ---- the box: the game's cover, sharp (the worker's) over the shelf's while it comes */
   {
      const float ba = stagger(a, 0.25f), k = 0.94f + 0.06f * ba;
      const int tw = s_box ? s_box_w : g->tex_w, th = s_box ? s_box_h : g->tex_h;
      const float maxh = BOTTOM - TOP;
      float bx, by;
      boxw = BOX_W; boxh = maxh;
      if (tw > 0 && th > 0)
      {
         const float ar = tw / (float)th;
         boxh = boxw / ar;
         if (boxh > maxh) { boxh = maxh; boxw = boxh * ar; }
      }
      else boxh = boxw;
      boxw *= k; boxh *= k;
      bx = BOX_X + (BOX_W - boxw) * 0.5f - 28.0f * (1.0f - ba);
      by = TOP + (maxh - boxh) * 0.30f * (tw > 0 ? 0.0f : 1.0f);
      lit_of(g, lit, ba);
      ui_shadow(bx, by, boxw, boxh, 18, 30, 12, 0.60f * ba);
      if (g->tex && g->tex_state == 1 && (!s_box || ia < 1.0f))
      {
         const float c[4] = { 1, 1, 1, ba };
         draw_image(g->tex, g->tex_w, g->tex_h, bx, by, boxw, boxh, 18, c);
         gl_use_2d();
      }
      else if (!s_box)
      {  /* no cover: a glass box with the medium's glyph */
         const char *mg = g->port || !strcmp(p->layout, "apps") ? "system" : p->kind == KIND_CART ? "cartridge" : p->kind == KIND_ARCADE ? "coin" : "disc";
         float gc[4];
         ui_rest(bx, by, boxw, boxh, 18, ba);
         col4(gc, TC_TEXT, 0.35f * ba);
         glyph_draw(mg, bx + boxw * 0.5f - 48, by + boxh * 0.5f - 48, 96, gc);
      }
      if (s_box)
      {
         const float c[4] = { 1, 1, 1, ba * ia };
         draw_image(s_box, s_box_w, s_box_h, bx, by, boxw, boxh, 18, c);
         gl_use_2d();
      }
      /* the light along the box's foot, like the selected tile on the shelf */
      draw_shape(bx + boxw * 0.5f - 28, by + boxh + 18, 56, 3, 1.5f, 0, lit);
   }

   /* the facts that are known (guidelines/08: never "unknown"), at the column's foot */
   {
      const char *pl = g->players[0] ? g->players : in ? in->players : "";
#define FACT(k, val, l) (fk[nf] = (k), fv[nf] = (val), late[nf] = (l), nf++)
      if (in && in->genre[0]) FACT("det.genre", in->genre, 1);
      if (pl[0]) FACT("fact.players", pl, !g->players[0]);
      if (in && in->region[0]) { region_text(in->region, fbuf[nf], sizeof fbuf[0]); FACT("det.region", fbuf[nf], 1); }
      if (s_emu[0]) FACT("det.emulator", s_emu, 0);
      if (in && in->size > 0) { size_text(fbuf[nf], sizeof fbuf[0], in->size); FACT("det.size", fbuf[nf], 1); }
      if (resume_has(s_content)) { snprintf(fbuf[nf], sizeof fbuf[0], "%s", tr("det.save_resume")); FACT("det.save", fbuf[nf], 0); }
      else if (in && in->save) { snprintf(fbuf[nf], sizeof fbuf[0], "%s", tr("det.save_yes")); FACT("det.save", fbuf[nf], 1); }
#undef FACT
   }
   /* the facts flow in rows of FACT_COLS cells; a value too long for one takes two */
   float fw = COL_W / (float)FACT_COLS;
   int cell[MAX_FACTS], span[MAX_FACTS], c = 0, rows, cols = FACT_COLS;
   for (i = 0; i < nf; i++)
   {
      int vw = 0, vh = 0;
      span[i] = g_font_medium && TTF_SizeUTF8(g_font_medium, fv[i], &vw, &vh) == 0 && vw > (fw - 16) * g_ui_scale ? 2 : 1;
      if (c % FACT_COLS + span[i] > FACT_COLS) c += FACT_COLS - c % FACT_COLS;   /* to the next row */
      cell[i] = c; c += span[i];
   }
   rows = (c + FACT_COLS - 1) / FACT_COLS;

   /* Long localized values can otherwise push the facts into the synopsis.
    * Two equal columns fit all six facts in at most three rows. */
   if (rows > 3)
   {
      fw = COL_W / 2;
      rows = (nf + 1) / 2;
      for (i = 0; i < nf; i++) { cell[i] = i; span[i] = 1; }
      cols = 2;
   }

   /* ---- the column: kicker, logo or title, publisher; time played; description; facts */
   x = COL_X + 22.0f * (1.0f - stagger(a, 0.30f));
   col4(txt, TC_TEXT, 1); col4(dim, TC_DIM, 1); col4(hl, TC_TEXT, 0.10f);
   y = TOP;
   {  /* kicker: the light's bar, system · year · genre */
      const float ka = stagger(a, 0.32f);
      const char *year = g->year[0] ? g->year : in ? in->year : "";
      lit_of(g, lit, ka);
      draw_shape(x, y + 7, 28, 3, 1.5f, 0, lit);
      snprintf(s, sizeof s, "%s", p->name);
      if (year[0]) { size_t l = strlen(s); snprintf(s + l, sizeof s - l, " \xC2\xB7 %s", year); }
      if (in && in->genre[0]) { size_t l = strlen(s); snprintf(s + l, sizeof s - l, " \xC2\xB7 %s", in->genre); }
      ui_kicker(&s_kick, s, x + 40, y, ka);
      y += 30;
   }
   {  /* the logo when there is one (it fades in over the title), else the title */
      const float ta = stagger(a, 0.38f);
      float lw = 0, lh = 0;
      if (s_logo && s_logo_w > 0 && s_logo_h > 0)
      {
         const float ar = s_logo_w / (float)s_logo_h;
         /* Reserve space for the synopsis when a save adds a third row. */
         lh = rows == 3 && in && in->desc[0] ? 56.0f : LOGO_H;
         lw = lh * ar;
         if (lw > LOGO_W) { lw = LOGO_W; lh = lw / ar; }
      }
      if (!s_logo || ia < 1.0f)
      {
         TTF_Font *f = s_font_title ? s_font_title : g_font_title;
         float tc[4] = { txt[0], txt[1], txt[2], ta * (s_logo ? 1.0f - ia : 1.0f) };
         int tw = 0, th = 0;
         if (f && TTF_SizeUTF8(f, g->title, &tw, &th) == 0 && tw > COL_W * g_ui_scale) f = g_font_title;
         label_set(&s_title, f, ui_fit(f, g->title, COL_W, s, sizeof s));
         if (s_title.tex) draw_2d(s_title.tex, floorf(x - 2), floorf(y), s_title.w, s_title.h, tc, 0);
         if (!s_logo) lh = s_title.h;
      }
      if (s_logo)
      {
         const float c[4] = { 1, 1, 1, ta * ia };
         draw_2d(s_logo, floorf(x), floorf(y), lw, lh, c, 0);
         lh = fmaxf(lh, s_title.h * (1.0f - ia));
      }
      y += lh + 8;
   }
   {  /* publisher · developer (the developer once the worker read it) */
      const float sa = stagger(a, 0.42f);
      const char *pub = g->publisher[0] ? g->publisher : in ? in->publisher : "";
      float c[4] = { dim[0], dim[1], dim[2], sa };
      snprintf(s, sizeof s, "%s", pub);
      if (in && in->developer[0] && strcasecmp(in->developer, pub))
      { size_t l = strlen(s); snprintf(s + l, sizeof s - l, "%s%s", l ? " \xC2\xB7 " : "", in->developer); }
      if (s[0])
      {
         label_set(&s_sub, g_font_sub, ui_fit(g_font_sub, s, COL_W, v[0], sizeof v[0]));
         if (s_sub.tex) draw_2d(s_sub.tex, floorf(x), floorf(y), s_sub.w, s_sub.h, c, 0);
         y += s_sub.h;
      }
      y += 20;
   }
   {  /* time played (this profile): a band between two hairlines, three figures */
      const float pa = stagger(a, 0.46f);
      const float bw = COL_W / 3.0f;
      hl[3] = 0.10f * pa;
      draw_2d(0, x, y, COL_W, 1, hl, 0);
      if (gs && gs->seconds > 0)
      {
         const char *sk[3] = { "det.played", "det.sessions", "det.last" };
         int ns = 2;
         stats_format_duration(v[0], sizeof v[0], gs->seconds);
         snprintf(v[1], sizeof v[1], "%d", gs->sessions);
         if (gs->last_epoch > 0) { stats_format_date(v[2], sizeof v[2], gs->last_epoch); ns = 3; }
         for (i = 0; i < ns; i++)
         {
            float c[4] = { txt[0], txt[1], txt[2], pa };
            ui_kicker(&s_stat_k[i], tr(sk[i]), x + i * bw, y + 16, pa);
            label_set(&s_stat_v[i], g_font_title, v[i]);
            if (s_stat_v[i].tex) draw_2d(s_stat_v[i].tex, floorf(x + i * bw - 1), floorf(y + 36), s_stat_v[i].w, s_stat_v[i].h, c, 0);
         }
      }
      else
      {
         float gc[4] = { dim[0], dim[1], dim[2], pa };
         glyph_draw("clock", x, y + 30, 24, gc);
         label_set(&s_never, g_font_sub, tr("dash.never"));
         if (s_never.tex) draw_2d(s_never.tex, floorf(x + 36), floorf(y + 42 - s_never.h * 0.5f), s_never.w, s_never.h, gc, 0);
      }
      y += 88;
      draw_2d(0, x, y, COL_W, 1, hl, 0);
      y += 22;
   }

   {
      const float fy = BOTTOM - rows * FACT_H;
      const float da = stagger(a, 0.52f) * ia;

      /* the description: what room is left between the band and the facts */
      if (in && in->desc[0] && fy - 16 > y + 20)
      {
         const float c[4] = { txt[0], txt[1], txt[2], 0.86f * da };
         const float room = fy - 16 - y;
         if (s_desc_gen != in->gen || fabsf(s_desc_room - room) > 0.5f)
         {  /* laid out once, when it arrives: whole lines, as many as there is room for */
            static char fit[DESC_CHARS + 64];
            if (s_desc.tex) glDeleteTextures(1, &s_desc.tex);
            s_desc.tex = 0; s_desc_gen = in->gen; s_desc_room = room;
            if (desc_fit(g_font_small, in->desc, COL_W, room, fit, sizeof fit) > 0)
               s_desc.tex = text_tex_wrapped(g_font_small, fit, (int)COL_W + 40, &s_desc.w, &s_desc.h);
         }
         if (s_desc.tex)
         {
            glEnable(GL_SCISSOR_TEST);
            gl_scissor(x - 2, y - 2, COL_W + 4, room);
            draw_2d(s_desc.tex, floorf(x), floorf(y), s_desc.w, s_desc.h, c, 0);
            glDisable(GL_SCISSOR_TEST);
         }
      }
      for (i = 0; i < nf; i++)
      {
         const float fa = stagger(a, 0.56f) * (late[i] ? ia : 1.0f);
         const float cx = x + (cell[i] % cols) * fw, cy = fy + (cell[i] / cols) * FACT_H;
         float c[4] = { txt[0], txt[1], txt[2], fa };
         ui_kicker(&s_fact_k[i], tr(fk[i]), cx, cy, fa);
         label_set(&s_fact_v[i], g_font_medium, ui_fit(g_font_medium, fv[i], fw * span[i] - 16, s, sizeof s));
         if (s_fact_v[i].tex) draw_2d(s_fact_v[i].tex, floorf(cx), floorf(cy + 20), s_fact_v[i].w, s_fact_v[i].h, c, 0);
      }
   }
}
