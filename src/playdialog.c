/* In-game pause screen for native games (lumen --dialog play): the game recedes into a
 * tile, its timeline runs along the bottom, the actions stand beside it.
 *
 * The game is run by lumen-play (repos/core/lumen-play), which knows nothing about menus:
 * when paused it leaves a description of itself in /tmp/lumen-play (LUMEN_PLAY_DIR) and
 * answers commands on UDP 127.0.0.1:55355 (LUMEN_PLAY_PORT). See lumen-play's
 * docs/dashboard-api.md. This screen reads:
 *   info        title, system, time played, whether a saved state exists, the timeline's
 *               ages (seconds before the paused moment, oldest first)
 *   frame.raw   the picture on screen (XRGB8888)
 *   thumbs.raw  one small picture per timeline entry (RGB565)
 * and asks HISTORY_PREVIEW n (the entry's picture into frame.raw) while the timeline is
 * scrubbed, and HISTORY_RESUME n when the game goes on from an earlier moment.
 *
 * Answer (exit code, read by lumen-buttons): 0 continue, 2 quit the game, 3 save and quit,
 * 4 save the state, 5 load the state, 6 restart the game.
 */
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>
#include "lumen.h"
#include "ui.h"
#include "theme.h"
#include "i18n.h"
#include "crt.h"
#include "playdialog.h"

enum { PD_CONTINUE = 0, PD_EXIT = 2, PD_SAVE_EXIT = 3, PD_SAVE = 4, PD_LOAD = 5, PD_RESTART = 6 };

#define MAX_ENTRIES 4096
#define TW_CACHE    16

static struct {
   char dir[256];
   char title[256], sys[32];
   double played;
   int has_state, n;
   float ages[MAX_ENTRIES];
   int tw, th;                  /* thumbnail size */
   uint8_t *thumbs;             /* n pictures, RGB565 */
   GLuint now_tex, prev_tex;    /* the paused moment; the previewed entry */
   int fw, fh;
   float aspect;
   int prev_entry;              /* entry in prev_tex, -2 none */
   struct { GLuint tex; int entry; unsigned used; } tc[TW_CACHE];
   unsigned tick;
   int sock;
   struct sockaddr_in to;
   int asked;                   /* a HISTORY_PREVIEW is on its way */
   double asked_t;
} P;

/* ---- the files lumen-play leaves */
static int read_file(const char *name, uint8_t **out, size_t *size)
{
   char p[400];
   FILE *f;
   long n;
   snprintf(p, sizeof(p), "%s/%s", P.dir, name);
   if (!(f = fopen(p, "rb"))) return -1;
   fseek(f, 0, SEEK_END); n = ftell(f); fseek(f, 0, SEEK_SET);
   *out = n > 0 ? malloc(n) : NULL;
   if (!*out || fread(*out, 1, n, f) != (size_t)n) { fclose(f); free(*out); *out = NULL; return -1; }
   fclose(f);
   *size = n;
   return 0;
}

static void read_info(void)
{
   char p[400], line[MAX_ENTRIES * 8];
   FILE *f;
   snprintf(p, sizeof(p), "%s/info", P.dir);
   if (!(f = fopen(p, "r"))) return;
   while (fgets(line, sizeof(line), f))
   {
      char *v = strchr(line, '=');
      if (!v) continue;
      *v++ = 0;
      v[strcspn(v, "\r\n")] = 0;
      if (!strcmp(line, "title")) snprintf(P.title, sizeof(P.title), "%s", v);
      else if (!strcmp(line, "system")) snprintf(P.sys, sizeof(P.sys), "%s", v);
      else if (!strcmp(line, "played")) P.played = atof(v);
      else if (!strcmp(line, "has_state")) P.has_state = atoi(v);
      else if (!strcmp(line, "ages"))
      {
         char *tok, *save;
         P.n = 0;
         for (tok = strtok_r(v, ",", &save); tok && P.n < MAX_ENTRIES; tok = strtok_r(NULL, ",", &save))
            P.ages[P.n++] = (float)atof(tok);
      }
   }
   fclose(f);
}

static GLuint frame_tex(void)
{
   GLuint t;
   glGenTextures(1, &t);
   glBindTexture(GL_TEXTURE_2D, t);
   glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
   glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
   glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
   glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
   /* XRGB8888 is B, G, R, X in memory: swizzle instead of converting */
   glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_SWIZZLE_R, GL_BLUE);
   glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_SWIZZLE_B, GL_RED);
   glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_SWIZZLE_A, GL_ONE);
   return t;
}

/* frame.raw into tex; returns the entry it shows (-1 the paused moment), -2 on failure */
static int load_frame(GLuint tex)
{
   uint8_t *b;
   size_t n;
   int32_t hd[6];
   if (read_file("frame.raw", &b, &n)) return -2;
   memcpy(hd, b, sizeof(hd));
   if (hd[0] != 0x3146504C || hd[1] <= 0 || hd[2] <= 0 || n < sizeof(hd) + (size_t)hd[1] * hd[2] * 4) { free(b); return -2; }
   P.fw = hd[1]; P.fh = hd[2];
   P.aspect = hd[3] > 0 ? hd[3] / 10000.0f : (float)P.fw / P.fh;
   glBindTexture(GL_TEXTURE_2D, tex);
   glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, P.fw, P.fh, 0, GL_RGBA, GL_UNSIGNED_BYTE, b + sizeof(hd));
   free(b);
   return hd[4];
}

static void load_thumbs(void)
{
   uint8_t *b;
   size_t n;
   int32_t hd[4];
   if (read_file("thumbs.raw", &b, &n)) { P.n = 0; return; }
   memcpy(hd, b, sizeof(hd));
   if (hd[0] != 0x3154504C || hd[1] <= 0 || hd[2] <= 0 || n < sizeof(hd) + (size_t)hd[1] * hd[2] * 2 * hd[3]) { free(b); P.n = 0; return; }
   P.tw = hd[1]; P.th = hd[2];
   if (hd[3] < P.n) P.n = hd[3];
   P.thumbs = malloc((size_t)P.tw * P.th * 2 * P.n);
   if (P.thumbs) memcpy(P.thumbs, b + sizeof(hd), (size_t)P.tw * P.th * 2 * P.n);
   else P.n = 0;
   free(b);
}

/* the texture of entry i's thumbnail (a small cache: only the visible ones live in GL) */
static GLuint thumb_tex(int i)
{
   int k, lru = 0;
   for (k = 0; k < TW_CACHE; k++)
   {
      if (P.tc[k].tex && P.tc[k].entry == i) { P.tc[k].used = ++P.tick; return P.tc[k].tex; }
      if (P.tc[k].used < P.tc[lru].used) lru = k;
   }
   if (!P.tc[lru].tex)
   {
      glGenTextures(1, &P.tc[lru].tex);
      glBindTexture(GL_TEXTURE_2D, P.tc[lru].tex);
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
   }
   glBindTexture(GL_TEXTURE_2D, P.tc[lru].tex);
   glPixelStorei(GL_UNPACK_ALIGNMENT, 2);
   glTexImage2D(GL_TEXTURE_2D, 0, GL_RGB, P.tw, P.th, 0, GL_RGB, GL_UNSIGNED_SHORT_5_6_5,
                P.thumbs + (size_t)i * P.tw * P.th * 2);
   glPixelStorei(GL_UNPACK_ALIGNMENT, 4);
   P.tc[lru].entry = i;
   P.tc[lru].used = ++P.tick;
   return P.tc[lru].tex;
}

/* ---- commands to lumen-play */
static void net_open_(void)
{
   const char *port = getenv("LUMEN_PLAY_PORT");
   P.sock = socket(AF_INET, SOCK_DGRAM, 0);
   if (P.sock >= 0) fcntl(P.sock, F_SETFL, O_NONBLOCK);
   memset(&P.to, 0, sizeof(P.to));
   P.to.sin_family = AF_INET;
   P.to.sin_port = htons(port ? atoi(port) : 55355);
   P.to.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
}

static void send_cmd(const char *s)
{
   if (P.sock >= 0) sendto(P.sock, s, strlen(s), 0, (struct sockaddr *)&P.to, sizeof(P.to));
}

/* the next answer, or NULL (non blocking) */
static const char *recv_reply(void)
{
   static char buf[256];
   ssize_t n;
   if (P.sock < 0 || (n = recv(P.sock, buf, sizeof(buf) - 1, 0)) <= 0) return NULL;
   buf[n] = 0;
   buf[strcspn(buf, "\r\n")] = 0;
   return buf;
}

/* ---- text */
static const char *fmt_clock(char *b, size_t n, double s, int minus)
{
   int t = (int)(s + 0.5), h = t / 3600, m = t / 60 % 60, sec = t % 60;
   const char *mi = minus ? "\xE2\x88\x92" : "";   /* U+2212 */
   if (h) snprintf(b, n, "%s%d:%02d:%02d", mi, h, m, sec);
   else snprintf(b, n, "%s%d:%02d", mi, m, sec);
   return b;
}

/* ---- the screen */
int play_dialog_run(SDL_Window *win, const play_dialog_hooks *hk)
{
   enum { MAXROW = 8 };
   label_t kicker = { 0 }, title = { 0 }, sub = { 0 }, rows[MAXROW], tl_group = { 0 }, tl_when = { 0 };
   label_t h_ok = { 0 }, h_back = { 0 }, h_scrub = { 0 }, chip = { 0 }, lbl[12];
   const char *glyph[MAXROW];
   int ans[MAXROW], n = 0, sel = 0, answer = -1, closing = 0, i, cursor, shown_cursor = -100;
   spring p = { 0 }, pill = { 0 }, scroll = { 0 }, cur_x = { 0 };
   double t0 = now_s(), tp = t0, scrub_t = -1;
   char buf[160], tb[32], kick[96];
   const char *env = getenv("LUMEN_PLAY_DIR");

   memset(&P, 0, sizeof(P));
   memset(rows, 0, sizeof(rows));
   memset(lbl, 0, sizeof(lbl));
   snprintf(P.dir, sizeof(P.dir), "%s", env ? env : "/tmp/lumen-play");
   P.prev_entry = -2;
   P.sock = -1;
   read_info();
   load_thumbs();
   P.now_tex = frame_tex();
   P.prev_tex = frame_tex();
   if (load_frame(P.now_tex) < -1) { logf_("play dialog: no paused game in %s", P.dir); P.fw = 0; }
   net_open_();
   cursor = P.n;   /* the timeline's last item is the paused moment ("now") */
   logf_("play dialog: %s (%s), %d timeline entries, state %d", P.title, P.sys, P.n, P.has_state);

#define ROW(g, key, a) do { glyph[n] = g; label_set(&rows[n], g_font_medium, tr(key)); ans[n++] = a; } while (0)
   ROW("play", "dialog.continue", PD_CONTINUE);
   ROW("save", "play.save_state", PD_SAVE);
   if (P.has_state) ROW("folder", "play.load_state", PD_LOAD);
   ROW("cartridge", "play.restart", PD_RESTART);
   ROW("save", "dialog.save_exit", PD_SAVE_EXIT);
   ROW("exit", "dialog.exit", PD_EXIT);
#undef ROW
   {  /* "PAUSED · NES": the kicker names the system */
      char up[32];
      size_t k;
      for (k = 0; P.sys[k] && k + 1 < sizeof(up); k++) up[k] = (P.sys[k] >= 'a' && P.sys[k] <= 'z') ? P.sys[k] - 32 : P.sys[k];
      up[k] = 0;
      snprintf(kick, sizeof(kick), "%s%s%s", tr("dialog.title"), up[0] ? "  \xC2\xB7  " : "", up);
   }
   label_set(&title, g_font_title, ui_fit(g_font_title, P.title[0] ? P.title : tr("dialog.title"), 596, buf, sizeof(buf)));
   label_set(&sub, g_font_small, trf(buf, sizeof(buf), "play.played", "t", fmt_clock(tb, sizeof(tb), P.played, 0), NULL));
   label_set(&h_ok, g_font_small, tr("dialog.choose"));
   label_set(&h_back, g_font_small, tr("dialog.back"));
   label_set(&h_scrub, g_font_small, tr("play.scrub"));

   while (answer < 0 || closing)
   {
      ui_nav_t nv;
      double t = now_s();
      float dt = clampf((float)(t - tp), 0.0f, 0.05f);
      const char *rep;
      tp = t;
      if (hk->poll(&nv, t)) { answer = PD_CONTINUE; logf_("play dialog: closed by the system"); break; }

      /* answers from lumen-play: a preview is ready in frame.raw */
      while ((rep = recv_reply()))
      {
         int e;
         if (sscanf(rep, "HISTORY_PREVIEW %d", &e) == 1 && !strstr(rep, "OK"))
            logf_("play dialog: preview of entry %d failed (%s)", e, rep);
         else if (sscanf(rep, "HISTORY_PREVIEW %d", &e) == 1)
         {
            int got = load_frame(P.prev_tex);
            if (got > -2) P.prev_entry = got;
         }
         P.asked = 0;
      }
      if (P.asked && t - P.asked_t > 0.5) P.asked = 0;   /* no answer: ask again later */

      if (!closing && t - t0 > 0.25)   /* ignore the press still held from the game */
      {
         const int was = cursor;
         if (nv.left && cursor > 0) cursor--;
         if (nv.right && cursor < P.n) cursor++;
         if (nv.l1) cursor = cursor > 10 ? cursor - 10 : 0;
         if (nv.r1) cursor = cursor + 10 < P.n ? cursor + 10 : P.n;
         if (nv.left || nv.right || nv.l1 || nv.r1) scrub_t = t;
         /* scrubbing puts the focus on Continue ("Continue from -0:07"), the one thing to do
          * with a moment picked; and a stick or a D-pad held on a diagonal while scrubbing
          * must not walk the focus down the rows to Exit, so the rows ignore up / down for
          * a moment after each scrub step */
         if (cursor != was) sel = 0;
         if (t - scrub_t > 0.4)
         {
            if (nv.up && sel > 0) sel--;
            if (nv.down && sel < n - 1) sel++;
         }
         if (nv.confirm)
         {
            if (ans[sel] == PD_CONTINUE && cursor < P.n)
            {  /* go on from that moment: lumen-play drops the timeline after it */
               double tw = now_s();
               const char *r = NULL;
               snprintf(buf, sizeof(buf), "HISTORY_RESUME %d", cursor);
               send_cmd(buf);
               while (now_s() - tw < 0.6)
               {
                  if ((r = recv_reply()) && !strncmp(r, "HISTORY_RESUME", 14)) break;
                  usleep(5000);
               }
               logf_("play dialog: resume from entry %d (%s)", cursor, r ? r : "no answer");
            }
            answer = ans[sel];
            closing = answer == PD_CONTINUE;
            logf_("play dialog: row %d chosen (answer %d), timeline at %d of %d", sel, answer, cursor, P.n);
         }
         else if (nv.back || nv.options)
         {
            if (cursor < P.n) cursor = P.n;   /* first back to "now", then back to the game */
            else { answer = PD_CONTINUE; closing = 1; logf_("play dialog: back to the game"); }
         }
      }

      /* the tile shows the moment under the cursor: ask lumen-play for its picture once the
       * cursor rests (a thumbnail stands in meanwhile) */
      if (cursor != shown_cursor && !P.asked && cursor < P.n && P.prev_entry != cursor)
      {
         snprintf(buf, sizeof(buf), "HISTORY_PREVIEW %d", cursor);
         send_cmd(buf);
         P.asked = 1; P.asked_t = t;
         shown_cursor = cursor;
      }
      if (cursor == P.n) shown_cursor = cursor;

      spring_step(&p, closing ? 0.0f : 1.0f, 170, 24, dt);
      if (closing && p.x < 0.015f) { closing = 0; break; }

      {
         const float pe = clampf(p.x, 0, 1), a = clampf(p.x * 1.4f - 0.2f, 0, 1);
         /* the game: full screen (as lumen-play shows it) -> a tile at the top left */
         const float TX = 64, TY = 56, TWd = 520, THd = 390;
         float fw = H * (P.aspect > 0 ? P.aspect : 4.0f / 3.0f), fh = H, gx, gy, gw, gh, rad;
         float txt[4], dim[4], red[4], scrim[4], white[4] = { 1, 1, 1, 1 };
         GLuint gtex = P.now_tex;
         if (fw > W) { fw = W; fh = W / P.aspect; }
         {
            float tw = THd * (P.aspect > 0 ? P.aspect : 4.0f / 3.0f), th = THd;
            if (tw > TWd) { tw = TWd; th = TWd / P.aspect; }
            gx = lerpf((W - fw) * 0.5f, TX + (TWd - tw) * 0.5f, pe);
            gy = lerpf((H - fh) * 0.5f, TY + (THd - th) * 0.5f, pe);
            gw = lerpf(fw, tw, pe); gh = lerpf(fh, th, pe);
         }
         rad = 18.0f * g_rk * pe;
         theme_color(TC_TEXT, txt); txt[3] = a;
         theme_color(TC_DIM, dim); dim[3] = a;
         theme_color(TC_DANGER, red); red[3] = a;
         theme_color(TC_BACKDROP, scrim); scrim[3] = ui_scrim_alpha() * pe;

         if (cursor < P.n)
         {
            if (P.prev_entry == cursor) gtex = P.prev_tex;
            else gtex = thumb_tex(cursor);
         }
         {
            float target = (float)sel;
            if (t - t0 < 0.02) pill.x = target;
            spring_step(&pill, target, 260, 26, dt);
         }
         {
            const int vis = 9, total = P.n + 1;
            float target = clampf((float)(cursor - vis / 2), 0, (float)(total > vis ? total - vis : 0));
            if (t - t0 < 0.02) { scroll.x = target; cur_x.x = (float)cursor; }
            spring_step(&scroll, target, 220, 26, dt);
            spring_step(&cur_x, (float)cursor, 300, 28, dt);
         }

         crt_begin(g_dw, g_dh);
         glViewport(0, 0, g_dw, g_dh);
         glClearColor(0, 0, 0, 1);
         glClear(GL_COLOR_BUFFER_BIT);
         glDisable(GL_DEPTH_TEST);
         glEnable(GL_BLEND);
         glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
         gl_use_2d();

         /* backdrop: the moment, filling the screen, under the theme's scrim */
         if (P.fw && pe > 0.003f)
         {
            float s2 = fmaxf((float)W / fw, (float)H / fh), bw = fw * s2, bh = fh * s2;
            const float bc[4] = { 1, 1, 1, 0.65f * pe };
            draw_2d(gtex, (W - bw) * 0.5f, (H - bh) * 0.5f, bw, bh, bc, 0);
         }
         draw_2d(0, 0, 0, W, H, scrim, 0);

         /* the game tile */
         if (P.fw)
         {
            ui_shadow(gx, gy, gw, gh, rad, 28, 10, 0.55f * pe);
            if (rad > 0.5f)
            {
               draw_tile(gtex, (int)(1000 * gw / gh), 1000, gx, gy, gw, gh, rad, -2.0f, 0.0f, white);
               gl_use_2d();
            }
            else draw_2d(gtex, gx, gy, gw, gh, white, 0);
            if (cursor < P.n && a > 0.01f)
            {  /* the moment shown: a chip at the tile's corner */
               float cw2, ch = 34, cx2 = gx + 14, cy2 = gy + gh - 14 - 34;   /* bottom left: HUDs are on top */
               label_set(&chip, g_font_small, fmt_clock(tb, sizeof(tb), P.ages[cursor], 1));
               cw2 = 12 + 18 + 8 + chip.w + 14;
               {
                  float bg[3]; theme_color(TC_BACKDROP, bg);
                  ui_fill(cx2, cy2, cw2, ch, ch * 0.5f, bg, 0.72f * a);
               }
               glyph_draw("clock", cx2 + 12, cy2 + (ch - 18) * 0.5f, 18, txt);
               if (chip.tex) draw_2d(chip.tex, cx2 + 38, cy2 + (ch - chip.h) * 0.5f, chip.w, chip.h, txt, 0);
            }
         }

         /* the column: who is paused, then the actions */
         {
            const float CX = TX + TWd + 36 + (1.0f - a) * 40, CW = W - 64 - (TX + TWd + 36), RW = 52, BH = 44;
            float y = TY + 4, ry0;
            ui_kicker(&kicker, kick, CX, y, a);
            y += kicker.h + 6;
            if (title.tex) draw_2d(title.tex, CX, y, title.w, title.h, txt, 0);
            y += title.h + 2;
            glyph_draw("clock", CX, y + (sub.h - 18) * 0.5f, 18, dim);
            if (sub.tex) draw_2d(sub.tex, CX + 26, y, sub.w, sub.h, dim, 0);
            ry0 = y + sub.h + 22;

            if (cursor < P.n) label_set(&rows[0], g_font_medium, trf(buf, sizeof(buf), "play.resume_from", "t", fmt_clock(tb, sizeof(tb), P.ages[cursor], 1), NULL));
            else label_set(&rows[0], g_font_medium, tr("dialog.continue"));

            ui_focus(CX, ry0 + pill.x * RW, CW, BH, UI_CTL_R, a);
            for (i = 0; i < n; i++)
            {
               const int primary = i == 0;
               const float by = ry0 + i * RW, lx = CX + 18;
               float c[4], gc[4];
               if (primary)
               {
                  float pc[4];
                  theme_color(TC_PRIMARY, pc);
                  ui_fill(CX, by, CW, BH, UI_CTL_R, pc, a);
                  theme_color(TC_ON_PRIMARY, c); c[3] = a;
               }
               else
               {
                  ui_rest(CX, by, CW, BH, UI_CTL_R, a);
                  memcpy(c, ans[i] == PD_EXIT ? red : txt, sizeof(c));
               }
               memcpy(gc, c, sizeof(gc));
               if (!primary && ans[i] != PD_EXIT) gc[3] *= 0.70f;
               glyph_draw(glyph[i], lx, by + (BH - 22) * 0.5f, 22, gc);
               if (rows[i].tex) draw_2d(rows[i].tex, lx + 22 + 14, by + (BH - rows[i].h) * 0.5f, rows[i].w, rows[i].h, c, 0);
            }
         }

         /* the timeline: one picture a second, the paused moment last */
         {
            const float SX = TX, SY = 524, IW = 116, IH = 87, GAP = 13, PITCH = IW + GAP;   /* 9 fit in 1152 */
            const float ty = SY + (1.0f - a) * 30;
            int first = (int)floorf(scroll.x), k;
            ui_group(&tl_group, tr("play.timeline"), SX, ty - 34, a);
            {  /* where the cursor is, at the group's right end */
               const char *when = cursor < P.n ? fmt_clock(tb, sizeof(tb), P.ages[cursor], 1) : tr("play.now");
               label_set(&tl_when, g_font_small, when);
               if (tl_when.tex) draw_2d(tl_when.tex, W - 64 - tl_when.w, ty - 36, tl_when.w, tl_when.h, txt, 0);
            }
            if (P.n == 0)
            {
               label_t *e = &lbl[0];
               label_set(e, g_font_small, tr("play.empty"));
               if (e->tex) draw_2d(e->tex, SX + IW + 24, ty + (IH - e->h) * 0.5f, e->w, e->h, dim, 0);
            }
            gl_scissor(SX - 8, ty - 8, W - 2 * SX + 16, IH + 48);   /* the ring may stand out by its gap */
            glEnable(GL_SCISSOR_TEST);
            for (k = first - 1; k <= first + 9; k++)
            {
               const float x = SX + (k - scroll.x) * PITCH;
               const int is_now = k == P.n, on = k == cursor;
               float ia = a * (on ? 1.0f : 0.62f), ic[4] = { 1, 1, 1, ia };
               GLuint tx_;
               int ttw;
               if (k < 0 || k > P.n || x > W || x + IW < 0) continue;
               if (is_now) { tx_ = P.now_tex; ttw = P.fw; }
               else { tx_ = thumb_tex(k); ttw = P.tw; }
               if (!tx_ || !ttw) continue;
               draw_tile(tx_, (int)(1000 * IW / IH), 1000, x, ty, IW, IH, 10.0f * g_rk, -2.0f, 0.0f, ic);
               gl_use_2d();
               {  /* label: how long ago, "now" for the last */
                  label_t *l = &lbl[(k % 12 + 12) % 12];
                  const char *s = is_now ? tr("play.now") : fmt_clock(tb, sizeof(tb), P.ages[k], 1);
                  float lc[4];
                  memcpy(lc, on ? txt : dim, sizeof(lc));
                  label_set(l, g_font_small, s);
                  if (l->tex) draw_2d(l->tex, x + (IW - l->w) * 0.5f, ty + IH + 8, l->w, l->h, lc, 0);
               }
            }
            glDisable(GL_SCISSOR_TEST);
            {  /* the focus ring follows the cursor */
               const float rx = SX + (cur_x.x - scroll.x) * PITCH;
               ui_ring(rx, ty, IW, IH, 10.0f * g_rk, 3, a);
            }
         }

         /* help bar */
         {
            const float ih = 26, hy = H - 46;
            float x, wtot = 0;
            const struct { const char *g; label_t *l; } hs[3] = { { "cross", &h_ok }, { "dpad", &h_scrub }, { "circle", &h_back } };
            for (i = 0; i < 3; i++) wtot += (glyph_w(hs[i].g, ih) > 0 ? glyph_w(hs[i].g, ih) + 8 : 0) + hs[i].l->w + (i < 2 ? 36 : 0);
            x = (W - wtot) * 0.5f;
            for (i = 0; i < 3; i++)
            {
               float gwid = glyph_w(hs[i].g, ih);
               if (gwid > 0) { glyph_draw(hs[i].g, x, hy, ih, txt); x += gwid + 8; }
               if (hs[i].l->tex) { draw_2d(hs[i].l->tex, x, hy + (ih - hs[i].l->h) * 0.5f, hs[i].l->w, hs[i].l->h, dim, 0); x += hs[i].l->w + 36; }
            }
         }
         crt_end();
      }
      if (!hk->frame_end()) { if (answer < 0) answer = PD_CONTINUE; closing = 0; }
      SDL_GL_SwapWindow(win); g_frame_id++;
   }

   for (i = 0; i < TW_CACHE; i++) if (P.tc[i].tex) glDeleteTextures(1, &P.tc[i].tex);
   glDeleteTextures(1, &P.now_tex);
   glDeleteTextures(1, &P.prev_tex);
   free(P.thumbs);
   if (P.sock >= 0) close(P.sock);
   if (answer < 0) answer = PD_CONTINUE;
   logf_("play dialog answer %d", answer);
   return answer;
}
