/* LPSX render kit: the 2D programs, text, shapes, shadows, glass cards, tiles, fonts and
 * glyphs every LPSX screen is drawn with (lpsx-design, guidelines/04). Moved out of
 * main.c so other programs (lpsx-play's in-game screens) draw with the very same code.
 *
 * The host program provides logf_(), now_s() and g_home (render.h). */
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include <SDL2/SDL.h>
#include <SDL2/SDL_image.h>
#include <SDL2/SDL_ttf.h>
#include "render.h"
#include "settings.h"
#include "theme.h"
#include "version.h"

float g_ui_scale = 1.0f;
int   g_dw = W, g_dh = H;
int   g_vx, g_vy, g_vw = W, g_vh = H;
double g_pf_text_ms; int g_pf_text_n;

static int file_exists(const char *p) { struct stat st; return stat(p, &st) == 0; }
static float smooth01(float e0, float e1, float x) { float t = clampf((x - e0) / (e1 - e0), 0, 1); return t * t * (3 - 2 * t); }

mat4   g_ortho;
int    g_cost_on;
int    g_fx_shadows = 1;   /* bench switch: shadows */
GLint  u2_dim, ut_dim;

/* ------------------------------------------------------------------------ */
/* GL resources                                                              */
GLuint g_prog_2d, g_vbo_quad, g_vao_quad;
GLint  u2_mvp, u2_tex, u2_color, u2_mode, u2_rect, u2_aux0, u2_aux1, u2_aux2, u2_uvw;
GLuint g_white;
TTF_Font *g_font_title, *g_font_sub, *g_font_small, *g_font_cover;
TTF_Font *g_font_caps, *g_font_medium;

static const char *VS_2D =
   "#version 300 es\n"
   "layout(location=0) in vec3 pos; layout(location=1) in vec2 uv;\n"
   "uniform mat4 mvp; uniform vec4 uvw; out vec2 v_uv;\n"   /* uvw: the part of the shape this quad is (offset, size) */
   "void main(){ v_uv=uvw.xy+uv*uvw.zw; gl_Position=mvp*vec4(pos,1.0); }\n";

static const char *FS_2D =
   "#version 300 es\n"
   "precision mediump float;\n"
   "in highp vec2 v_uv; uniform sampler2D tex; uniform vec4 color; uniform int mode; uniform highp vec4 rect; out vec4 frag;\n"
   "uniform highp vec4 aux0, aux1, aux2; uniform vec4 dim;\n"
   /* signed distance to a rounded rectangle of rect.xy pixels, corner radius rect.z */
   "highp float rr_dist(){ highp vec2 hs = rect.xy * 0.5; highp float r = min(rect.z, min(hs.x, hs.y));\n"
   "  highp vec2 q = abs((v_uv - 0.5) * rect.xy) - (hs - vec2(r)); return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r; }\n"
   "void shade(){\n"
   /* 6: dashboard tile: texture (uv window aux0) in a rounded mask; aux1.x sheen position
    *    (< -1 none), aux1.y top-light amount */
   "  if (mode==6) { float m = clamp(0.5 - rr_dist(), 0.0, 1.0);\n"
   "                 vec3 c = texture(tex, aux0.xy + v_uv * aux0.zw).rgb * color.rgb;\n"
   "                 if (aux1.x > -1.0) { float s = v_uv.x + v_uv.y * 0.55 - aux1.x; c += vec3(0.22 * exp(-s * s * 55.0)); }\n"
   "                 c += vec3(aux1.y * 0.10 * (1.0 - v_uv.y));\n"
   "                 frag = vec4(c, color.a * m); return; }\n"
   /* 12: the inside of that tile, where the mask is 1: mode 6 without its distance field */
   "  if (mode==12) { vec3 c = texture(tex, aux0.xy + v_uv * aux0.zw).rgb * color.rgb;\n"
   "                  if (aux1.x > -1.0) { float s = v_uv.x + v_uv.y * 0.55 - aux1.x; c += vec3(0.22 * exp(-s * s * 55.0)); }\n"
   "                  c += vec3(aux1.y * 0.10 * (1.0 - v_uv.y));\n"
   "                  frag = vec4(c, color.a); return; }\n"
   /* 7: generated background: diagonal gradient base(aux0) -> colour A(aux1), two soft
    *    light blobs (accent aux2, A) centred at rect.xy / rect.zw (moved by the CPU),
    *    dithered against banding */
   "  if (mode==7) { highp vec2 p = v_uv;\n"
   "                 float g = clamp(p.x * 0.55 + (1.0 - p.y) * 0.45, 0.0, 1.0);\n"
   "                 vec3 c = mix(aux0.rgb, aux1.rgb * 0.70, g * g);\n"
   "                 highp vec2 d1 = (p - rect.xy) * vec2(1.7778, 1.0), d2 = (p - rect.zw) * vec2(1.7778, 1.0);\n"
   "                 c += aux2.rgb * 0.55 * exp(-dot(d1, d1) * 2.6) + aux1.rgb * 0.35 * exp(-dot(d2, d2) * 3.5);\n"
   /*    then the legibility scrim in the same pass (it was a second, blended pass over
    *    the picture): a uniform dark layer (aux0.w opacity), plus the left 74 % (the hero
    *    block), the top (status, tabs) and the bottom half (the shelf, the help bar)
    *    darkened further; bake_scrim() and the generated layer use the same curve. The dither goes on after it, at full strength */
   "                 float l = 1.0 - smoothstep(0.0, 0.74, p.x); l = 0.78 * l * (0.55 + 0.45 * l);\n"
   "                 float b = 0.74 * smoothstep(0.48, 1.0, p.y), t = 0.52 * (1.0 - smoothstep(0.0, 0.32, p.y));\n"
   "                 c *= (1.0 - l) * (1.0 - b) * (1.0 - t) * (1.0 - aux0.w);\n"
   "                 highp float n = fract(sin(dot(gl_FragCoord.xy, vec2(12.9898, 78.233))) * 43758.5453);\n"
   "                 frag = vec4(c + (n - 0.5) * (1.5 / 255.0), color.a); return; }\n"
   /* 9: flat rounded rectangle, filled (aux0.x <= 0) or stroked inside with width aux0.x */
   "  if (mode==9) { highp float d = rr_dist(); float m;\n"
   "                 if (aux0.x > 0.0) m = clamp(0.5 + aux0.x * 0.5 - abs(d + aux0.x * 0.5), 0.0, 1.0); else m = clamp(0.5 - d, 0.0, 1.0);\n"
   "                 frag = vec4(color.rgb, color.a * m); return; }\n"
   /* 10: soft drop shadow of a rounded rectangle; the quad is the shape grown by the blur
    *     radius aux0.x on every side (rect.xy = quad size, rect.z = corner radius), moved
    *     down by aux0.z px; aux0.y > 0 cuts the shadow out under the shape itself (for
    *     translucent shapes, like CSS box-shadow) */
   "  if (mode==10) { highp vec2 hs = rect.xy * 0.5 - vec2(aux0.x); highp float r = min(rect.z, min(hs.x, hs.y));\n"
   "                  highp vec2 pp = (v_uv - 0.5) * rect.xy;\n"
   "                  highp vec2 q = abs(pp) - (hs - vec2(r));\n"
   "                  highp float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;\n"
   "                  float k = 1.0 - smoothstep(-aux0.x * 0.35, aux0.x, d); k *= k;\n"
   "                  if (aux0.y > 0.0) { highp vec2 q2 = abs(pp + vec2(0.0, aux0.z)) - (hs - vec2(r));\n"
   "                    highp float d2 = length(max(q2, 0.0)) + min(max(q2.x, q2.y), 0.0) - r; k *= clamp(d2 + 0.5, 0.0, 1.0); }\n"
   "                  frag = vec4(0.0, 0.0, 0.0, color.a * k); return; }\n"
   /* 11: the inside of a glass card and its shadow under it as one layer (ui_glass_card):
    *     mode 5's fill, times aux0.x, at opacity aux0.y; aux0.z = 1 a flat fill (no glass light) */
   "  if (mode==11) { vec3 fill = clamp(color.rgb + vec3(mix(0.06, -0.04, v_uv.y)) * (1.0 - aux0.z), 0.0, 1.0);\n"
   "                  frag = vec4(fill * aux0.x, aux0.y); return; }\n"
   "  if (mode==5) { highp vec2 hs = rect.xy * 0.5; highp float r = min(rect.z, min(hs.x, hs.y));\n"
   "                 highp vec2 q = abs((v_uv - 0.5) * rect.xy) - (hs - vec2(r));\n"
   "                 highp float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;\n"
   "                 float edge = clamp(0.5 - d, 0.0, 1.0);\n"
   "                 float bw = clamp(d + aux0.x, 0.0, 1.0) * rect.w;\n"
   "                 vec3 fill = color.rgb + vec3(mix(0.06, -0.04, v_uv.y)) * (1.0 - aux0.z);\n"
   "                 float a = bw + color.a * (1.0 - bw);\n"
   "                 vec3 c = (vec3(bw) + fill * color.a * (1.0 - bw)) / max(a, 0.001);\n"
   "                 frag = vec4(c, a * edge); return; }\n"
   "  vec4 t = texture(tex, v_uv);\n"
   "  if (mode==1) { vec2 d = abs(v_uv - 0.5) * 2.0; float r = length(max(d - vec2(0.82, 0.0), 0.0)) ;\n"
   "                 float a = 1.0 - smoothstep(0.96, 1.0, max(d.y, r)); frag = vec4(color.rgb, color.a * a); return; }\n"
   "  if (mode==2) { float d = length((v_uv - 0.5) * vec2(1.6, 1.0)); frag = vec4(0.0,0.0,0.0, color.a * smoothstep(0.35, 0.95, d)); return; }\n"
   "  if (mode==3) { float d = length((v_uv - 0.5) * 2.0); frag = vec4(color.rgb, color.a * pow(clamp(1.0 - d, 0.0, 1.0), 2.2)); return; }\n"
   "  if (mode==4) { float dv = length((v_uv - 0.5) * vec2(1.6, 1.0)); float av = 0.55 * smoothstep(0.35, 0.95, dv);\n"
   "                 vec2 q = (v_uv - vec2(0.5, 0.4167)) / vec2(0.328, 0.4167); float as = color.a * pow(clamp(1.0 - length(q), 0.0, 1.0), 2.2);\n"
   "                 float a = as + av * (1.0 - as); frag = vec4(color.rgb * as / max(a, 0.001), a); return; }\n"
   "  frag = t * color;\n"
   "}\n"
   /* dim: a scrim folded into what is under it, see scrim_fold() (0, 0, 0, 1 = none) */
   /* (clamped first, as the frame buffer would have: a tile's sheen goes over 1) */
   "void main(){ shade(); frag.rgb = clamp(frag.rgb, 0.0, 1.0) * dim.a + dim.rgb; }\n";

/* plain textured quad (mode 0: backgrounds, text, glyphs): its own tiny program, so the
 * most-drawn pixels do not run through FS_2D's chain of mode branches */
static const char *FS_TEX =
   "#version 300 es\n"
   "precision mediump float;\n"
   "in highp vec2 v_uv; uniform sampler2D tex; uniform vec4 color, dim; out vec4 frag;\n"
   "void main(){ frag = texture(tex, v_uv) * color; frag.rgb = clamp(frag.rgb, 0.0, 1.0) * dim.a + dim.rgb; }\n";
GLuint g_prog_tex;
GLint  ut_mvp, ut_color, ut_uvw;

static GLuint compile(GLenum type, const char *src)
{
   GLint ok; char info[1024];
   GLuint s = glCreateShader(type);
   glShaderSource(s, 1, &src, NULL);
   glCompileShader(s);
   glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
   if (!ok) { glGetShaderInfoLog(s, sizeof(info), NULL, info); logf_("shader error: %s", info); }
   return s;
}

/* Program binaries: compiling and linking the shaders is paid at every start, and LPSX
 * starts again after every game. The driver's linked program is kept in
 * <home>/cache/shaders/<key>.bin (key: the driver's version and renderer strings and both
 * sources), loaded with glProgramBinary on the next start; a binary the driver refuses
 * (another driver, a cut-short file) is compiled from source and written again.
 * Setting shader_cache=0 turns it off. */
int g_progs_cached, g_progs_built;
static unsigned fnv1a(unsigned h, const char *s) { while (*s) h = (h ^ (unsigned char)*s++) * 16777619u; return h; }
static void prog_cache_path(char *out, size_t n, const char *vs, const char *fs)
{
   unsigned a = 2166136261u, b = 0x9747b28cu;
   const char *ver = (const char *)glGetString(GL_VERSION), *ren = (const char *)glGetString(GL_RENDERER);
   a = fnv1a(fnv1a(fnv1a(fnv1a(a, ver ? ver : ""), ren ? ren : ""), vs), fs);
   b = fnv1a(fnv1a(fnv1a(fnv1a(b, fs), vs), ren ? ren : ""), LPSX_VERSION);
   snprintf(out, n, "%s/cache/shaders/%08x%08x.bin", g_home, a, b);
}

static int prog_cache_load(GLuint p, const char *path)
{
   FILE *f = fopen(path, "rb");
   unsigned hdr[2]; unsigned char *buf; GLint ok = 0;
   if (!f) return 0;
   if (fread(hdr, sizeof(unsigned), 2, f) == 2 && hdr[1] > 0 && hdr[1] < (8u << 20) && (buf = malloc(hdr[1])))
   {
      if (fread(buf, 1, hdr[1], f) == hdr[1])
      {
         while (glGetError() != GL_NO_ERROR) { }
         glProgramBinary(p, (GLenum)hdr[0], buf, (GLsizei)hdr[1]);
         if (glGetError() == GL_NO_ERROR) glGetProgramiv(p, GL_LINK_STATUS, &ok);
      }
      free(buf);
   }
   fclose(f);
   return ok;
}

static void prog_cache_save(GLuint p, const char *path)
{
   char tmp[420], dir[420]; GLint len = 0; GLsizei got = 0; unsigned hdr[2]; GLenum fmt = 0; unsigned char *buf; FILE *f;
   glGetProgramiv(p, GL_PROGRAM_BINARY_LENGTH, &len);
   if (len <= 0 || !(buf = malloc((size_t)len))) return;
   while (glGetError() != GL_NO_ERROR) { }
   glGetProgramBinary(p, len, &got, &fmt, buf);
   if (glGetError() == GL_NO_ERROR && got > 0)
   {
      snprintf(dir, sizeof(dir), "%s/cache", g_home); mkdir(dir, 0755);
      snprintf(dir, sizeof(dir), "%s/cache/shaders", g_home); mkdir(dir, 0755);
      snprintf(tmp, sizeof(tmp), "%s.tmp", path);
      if ((f = fopen(tmp, "wb")))
      {
         hdr[0] = (unsigned)fmt; hdr[1] = (unsigned)got;
         int okw = fwrite(hdr, sizeof(unsigned), 2, f) == 2 && fwrite(buf, 1, (size_t)got, f) == (size_t)got;
         if (fclose(f) != 0) okw = 0;
         if (okw) rename(tmp, path); else unlink(tmp);
      }
   }
   free(buf);
}

GLuint link_prog(const char *vs, const char *fs)
{
   static int use = -1;
   GLint ok; char info[1024], path[400];
   GLuint p = glCreateProgram(), v, f;
   if (use < 0)
   {
      GLint nf = 0;
      glGetIntegerv(GL_NUM_PROGRAM_BINARY_FORMATS, &nf);
      use = nf > 0 && settings_get_int("shader_cache", 1, 0, 1);
   }
   if (use)
   {
      prog_cache_path(path, sizeof(path), vs, fs);
      if (prog_cache_load(p, path)) { g_progs_cached++; return p; }
      glDeleteProgram(p); p = glCreateProgram();   /* a refused binary leaves no state behind */
   }
   v = compile(GL_VERTEX_SHADER, vs); f = compile(GL_FRAGMENT_SHADER, fs);
   glAttachShader(p, v);
   glAttachShader(p, f);
   glLinkProgram(p);
   glGetProgramiv(p, GL_LINK_STATUS, &ok);
   if (!ok) { glGetProgramInfoLog(p, sizeof(info), NULL, info); logf_("link error: %s", info); }
   else if (use) prog_cache_save(p, path);
   g_progs_built++;
   return p;
}

/* the 2D and text programs, the unit quad and the 1x1 white texture */
void render_setup(void)
{
   /* unit quad in XY, centred, facing +Z: pos(3) uv(2) normal(3) */
   static const float q[] = {
      -0.5f, -0.5f, 0, 0, 1, 0, 0, 1,
       0.5f, -0.5f, 0, 1, 1, 0, 0, 1,
       0.5f,  0.5f, 0, 1, 0, 0, 0, 1,
      -0.5f, -0.5f, 0, 0, 1, 0, 0, 1,
       0.5f,  0.5f, 0, 1, 0, 0, 0, 1,
      -0.5f,  0.5f, 0, 0, 0, 0, 0, 1,
   };
   static const unsigned char white[4] = { 255, 255, 255, 255 };
   g_prog_2d = link_prog(VS_2D, FS_2D);
   u2_mvp = glGetUniformLocation(g_prog_2d, "mvp");
   u2_tex = glGetUniformLocation(g_prog_2d, "tex");
   u2_color = glGetUniformLocation(g_prog_2d, "color");
   u2_mode = glGetUniformLocation(g_prog_2d, "mode");
   u2_rect = glGetUniformLocation(g_prog_2d, "rect");
   u2_aux0 = glGetUniformLocation(g_prog_2d, "aux0");
   u2_aux1 = glGetUniformLocation(g_prog_2d, "aux1");
   u2_aux2 = glGetUniformLocation(g_prog_2d, "aux2");
   u2_uvw = glGetUniformLocation(g_prog_2d, "uvw");
   u2_dim = glGetUniformLocation(g_prog_2d, "dim");
   glUseProgram(g_prog_2d);
   glUniform4f(u2_uvw, 0.0f, 0.0f, 1.0f, 1.0f);
   glUniform4f(u2_dim, 0.0f, 0.0f, 0.0f, 1.0f);
   g_prog_tex = link_prog(VS_2D, FS_TEX);
   ut_mvp = glGetUniformLocation(g_prog_tex, "mvp");
   ut_color = glGetUniformLocation(g_prog_tex, "color");
   glUseProgram(g_prog_tex);
   glUniform1i(glGetUniformLocation(g_prog_tex, "tex"), 0);
   ut_uvw = glGetUniformLocation(g_prog_tex, "uvw");
   ut_dim = glGetUniformLocation(g_prog_tex, "dim");
   glUniform4f(ut_uvw, 0.0f, 0.0f, 1.0f, 1.0f);
   glUniform4f(ut_dim, 0.0f, 0.0f, 0.0f, 1.0f);

   glGenVertexArrays(1, &g_vao_quad);
   glBindVertexArray(g_vao_quad);
   glGenBuffers(1, &g_vbo_quad);
   glBindBuffer(GL_ARRAY_BUFFER, g_vbo_quad);
   glBufferData(GL_ARRAY_BUFFER, sizeof(q), q, GL_STATIC_DRAW);
   glVertexAttribPointer(0, 3, GL_FLOAT, GL_FALSE, 32, (void *)0);
   glVertexAttribPointer(1, 2, GL_FLOAT, GL_FALSE, 32, (void *)12);
   glVertexAttribPointer(2, 3, GL_FLOAT, GL_FALSE, 32, (void *)20);
   glEnableVertexAttribArray(0);
   glEnableVertexAttribArray(1);
   glEnableVertexAttribArray(2);

   glGenTextures(1, &g_white);
   glBindTexture(GL_TEXTURE_2D, g_white);
   glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, 1, 1, 0, GL_RGBA, GL_UNSIGNED_BYTE, white);
   glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
   glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
}

/* the dim uniform (a scrim folded into what is drawn, see main.c dim_apply) of the 2D programs */
void render_dim(const float d[4])
{
   glUseProgram(g_prog_tex); glUniform4fv(ut_dim, 1, d);
   glUseProgram(g_prog_2d);  glUniform4fv(u2_dim, 1, d);
}
/* Upload an SDL surface as RGBA (ABGR8888 == R,G,B,A bytes on little endian). */
GLuint surface_to_tex(SDL_Surface *s, int mip, float *avg)
{
   /* the workers hand over ABGR8888 already: no second copy of it on the render thread */
   const int ready = s->format->format == SDL_PIXELFORMAT_ABGR8888 && s->pitch == s->w * 4;
   GLuint t; SDL_Surface *c = ready ? s : SDL_ConvertSurfaceFormat(s, SDL_PIXELFORMAT_ABGR8888, 0);
   if (!c) return 0;
   if (avg)
   {
      double r = 0, g = 0, b = 0; long n = 0; int x, y;
      for (y = 0; y < c->h; y += 4)
         for (x = 0; x < c->w; x += 4)
         {
            const unsigned char *p = (const unsigned char *)c->pixels + y * c->pitch + x * 4;
            r += p[0]; g += p[1]; b += p[2]; n++;
         }
      if (n) { avg[0] = r / n / 255.0; avg[1] = g / n / 255.0; avg[2] = b / n / 255.0; }
   }
   glGenTextures(1, &t);
   glBindTexture(GL_TEXTURE_2D, t);
   glPixelStorei(GL_UNPACK_ALIGNMENT, 4);
   glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, c->w, c->h, 0, GL_RGBA, GL_UNSIGNED_BYTE, c->pixels);
   /* mip 2 (the dashboard's covers): bilinear in the nearest level, 4 texels a pixel.
    * Trilinear reads 8 (two levels) for every pixel of every cover, and a tile only has
    * two sizes on screen; what is scaled continuously (launch art, icons) stays trilinear */
   glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, mip == 2 ? GL_LINEAR_MIPMAP_NEAREST : mip ? GL_LINEAR_MIPMAP_LINEAR : GL_LINEAR);
   glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
   glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
   glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
   if (mip) glGenerateMipmap(GL_TEXTURE_2D);
   if (c != s) SDL_FreeSurface(c);
   return t;
}

/* smallest device size >= n whose logical size (n / scale) is a whole number, so a
 * text texture drawn at its logical size maps 1:1 onto device pixels */
static int dev_pad(int n)
{
   int k;
   if (g_ui_scale == 1.0f) return n;
   for (k = n; k < n + 8; k++)
   {
      float l = k / g_ui_scale;
      if (fabsf(l - floorf(l + 0.5f)) < 0.001f) return k;
   }
   return n;
}

/* upload rendered text: padded to dev_pad() sizes; w / h returned in logical px */
static GLuint text_upload(SDL_Surface *surf, int *w, int *h)
{
   int dw = dev_pad(surf->w), dh = dev_pad(surf->h);
   GLuint t;
   if (dw != surf->w || dh != surf->h)
   {
      SDL_Surface *pad = SDL_CreateRGBSurface(0, dw, dh, 32, 0x000000ff, 0x0000ff00, 0x00ff0000, 0xff000000);
      if (pad)
      {
         SDL_FillRect(pad, NULL, SDL_MapRGBA(pad->format, 255, 255, 255, 0));
         SDL_SetSurfaceBlendMode(surf, SDL_BLENDMODE_NONE);
         SDL_BlitSurface(surf, NULL, pad, NULL);
         t = surface_to_tex(pad, 0, NULL);
         SDL_FreeSurface(pad);
         *w = (int)floorf(dw / g_ui_scale + 0.5f); *h = (int)floorf(dh / g_ui_scale + 0.5f);
         return t;
      }
   }
   *w = (int)floorf(surf->w / g_ui_scale + 0.5f); *h = (int)floorf(surf->h / g_ui_scale + 0.5f);
   return surface_to_tex(surf, 0, NULL);
}

GLuint text_tex(TTF_Font *f, const char *s, int *w, int *h)
{
   SDL_Color white = { 255, 255, 255, 255 };
   SDL_Surface *surf; GLuint t;
   double q0;
   if (!f || !s || !*s) { *w = *h = 0; return 0; }
   q0 = now_s();
   surf = TTF_RenderUTF8_Blended(f, s, white);
   if (!surf) { *w = *h = 0; return 0; }
   t = text_upload(surf, w, h);
   SDL_FreeSurface(surf);
   g_pf_text_ms += (now_s() - q0) * 1000.0; g_pf_text_n++;
   return t;
}

/* wrap_px in logical px */
GLuint text_tex_wrapped(TTF_Font *f, const char *s, int wrap_px, int *w, int *h)
{
   SDL_Color white = { 255, 255, 255, 255 };
   SDL_Surface *surf; GLuint t;
   if (!f || !s || !*s) { *w = *h = 0; return 0; }
   surf = TTF_RenderUTF8_Blended_Wrapped(f, s, white, (Uint32)(wrap_px * g_ui_scale));
   if (!surf) { *w = *h = 0; return 0; }
   t = text_upload(surf, w, h);
   SDL_FreeSurface(surf);
   return t;
}

/* viewport and clear of the layout's 16:9 area inside the drawable (render.h) */
void render_viewport(void) { glViewport(g_vx, g_vy, g_vw, g_vh); }
void render_clear(GLbitfield mask, const float rgba[4])
{  /* the bars around a letterboxed layout stay black, whatever colour the frame takes */
   GLboolean sc = glIsEnabled(GL_SCISSOR_TEST);
   GLint box[4];
   glGetIntegerv(GL_SCISSOR_BOX, box);
   glDisable(GL_SCISSOR_TEST);
   if (g_vw == g_dw && g_vh == g_dh)
   {  /* 16:9 output: the layout is the whole window, one clear as before */
      glClearColor(rgba[0], rgba[1], rgba[2], rgba[3]);
      glClear(mask);
   }
   else
   {
      glClearColor(0.0f, 0.0f, 0.0f, 1.0f);
      glClear(GL_COLOR_BUFFER_BIT);
      glEnable(GL_SCISSOR_TEST);
      glScissor(g_vx, g_vy, g_vw, g_vh);
      glClearColor(rgba[0], rgba[1], rgba[2], rgba[3]);
      glClear(mask);
   }
   if (sc) { glEnable(GL_SCISSOR_TEST); glScissor(box[0], box[1], box[2], box[3]); }
   else glDisable(GL_SCISSOR_TEST);
}
/* scissor rectangle in logical coordinates (top-left origin) */
void gl_scissor(float x, float y, float w, float h)
{
   int x0 = (int)floorf(x * g_ui_scale), y0 = (int)floorf((H - y - h) * g_ui_scale);
   int sw = (int)ceilf(w * g_ui_scale), sh = (int)ceilf(h * g_ui_scale);
   if (x0 < 0) { sw += x0; x0 = 0; }
   if (y0 < 0) { sh += y0; y0 = 0; }
   if (x0 + sw > g_vw) sw = g_vw - x0;
   if (y0 + sh > g_vh) sh = g_vh - y0;
   glScissor(g_vx + x0, g_vy + y0, sw > 0 ? sw : 0, sh > 0 ? sh : 0);
}
/* cost meter (LPSX_COST=1): device pixels covered per frame, split by blending and by
 * shader weight, plus draw calls; logged once per second. A proxy for GPU load that a
 * software renderer can measure too (tools/host). */
double g_cost_px_opaque, g_cost_px_blend, g_cost_px_heavy, g_cost_draws;
/* a quad at x, y: only what of it is on screen is shaded (a shape that grows past the
 * frame was counted whole: 20 Mpx for the launch's circle) */
void cost_add_at(float x, float y, float w, float h, int mode)
{
   float x0 = w < 0 ? x + w : x, x1 = w < 0 ? x : x + w, y0 = h < 0 ? y + h : y, y1 = h < 0 ? y : y + h;
   if (x0 < 0) x0 = 0;
   if (y0 < 0) y0 = 0;
   if (x1 > W) x1 = W;
   if (y1 > H) y1 = H;
   if (x1 <= x0 || y1 <= y0) { g_cost_draws += 1; return; }
   cost_add(x1 - x0, y1 - y0, mode);
}
void cost_add(float w, float h, int mode)
{
   double px = fabs((double)w * h) * g_ui_scale * g_ui_scale;
   GLint vp[4];
   glGetIntegerv(GL_VIEWPORT, vp);
   if (vp[2] != g_dw) px *= (double)vp[2] * vp[3] / ((double)g_dw * g_dh);   /* offscreen FBO */
   if (glIsEnabled(GL_BLEND)) g_cost_px_blend += px; else g_cost_px_opaque += px;
   if (mode == 7 || mode == 10 || mode == 5) g_cost_px_heavy += px;
   g_cost_draws += 1;
}

void draw_2d(GLuint tex, float x, float y, float w, float h, const float rgba[4], int mode)
{
   if (g_cost_on) cost_add_at(x, y, w, h, mode);
   if (mode == 0 && tex && fabsf(w * g_ui_scale - floorf(w * g_ui_scale + 0.5f)) < 0.01f &&
       fabsf(h * g_ui_scale - floorf(h * g_ui_scale + 0.5f)) < 0.01f)
   {  /* textures drawn 1:1 (text, glyphs) start on a device pixel: no half-pixel
       * resampling; scaled or animated images (backgrounds) keep sub-pixel motion */
      x = floorf(x * g_ui_scale + 0.5f) / g_ui_scale;
      y = floorf(y * g_ui_scale + 0.5f) / g_ui_scale;
   }
   mat4 m = m4_mul(g_ortho, m4_mul(m4_translate(x + w * 0.5f, y + h * 0.5f, 0), m4_scale(w, -h, 1)));
   if (mode == 0)
   {  /* callers work with g_prog_2d bound: switch for this draw only */
      glUseProgram(g_prog_tex);
      glUniformMatrix4fv(ut_mvp, 1, GL_FALSE, m.m);
      glUniform4fv(ut_color, 1, rgba);
      glBindTexture(GL_TEXTURE_2D, tex ? tex : g_white);
      glDrawArrays(GL_TRIANGLES, 0, 6);
      glUseProgram(g_prog_2d);
      return;
   }
   glUniformMatrix4fv(u2_mvp, 1, GL_FALSE, m.m);
   glUniform4fv(u2_color, 1, rgba);
   glUniform1i(u2_mode, mode);
   glBindTexture(GL_TEXTURE_2D, tex ? tex : g_white);
   glDrawArrays(GL_TRIANGLES, 0, 6);
}

/* A shape antialiased by its shader (modes 5, 6, 9) fades over the pixel its edge
 * crosses, but a quad the size of the shape stops at the edge: on its straight sides
 * the outer half of that fade was never drawn (the window's multisampling used to cover
 * for it). The quad is one device pixel larger on every side, the shape's own
 * coordinates unchanged (uvw). */
/* the theme's corner rounding (theme.ini radius): scales the radius of every rectangle,
 * card, tile and shadow; circles (avatars, discs) stay round */
float g_rk = 1.0f;
void draw_sdf(GLuint tex, float x, float y, float w, float h, const float rgba[4], int mode)
{
   const float p = 1.0f / g_ui_scale;
   glUniform4f(u2_uvw, -p / w, -p / h, (w + 2 * p) / w, (h + 2 * p) / h);
   draw_2d(tex, x - p, y - p, w + 2 * p, h + 2 * p, rgba, mode);
   glUniform4f(u2_uvw, 0.0f, 0.0f, 1.0f, 1.0f);
}

/* glass rounded rectangle (mode 5): the shader needs the size in pixels for its distance field */
void draw_round_rect(float x, float y, float w, float h, float radius, const float rgba[4], float border_alpha)
{
   const float k = g_ui_scale;   /* shape maths in device px: 1-px antialiased edges */
   glUniform4f(u2_rect, w * k, h * k, radius * g_rk * k, border_alpha);
   glUniform4f(u2_aux0, 2.0f * k, 0.0f, 0.0f, 0.0f);   /* border band: 2 logical px */
   draw_sdf(0, x, y, w, h, rgba, 5);
}

/* flat rounded rectangle (mode 9): filled, or stroked inside with width `stroke` */
/* A filled, opaque disc of radius r at cx, cy as large as the launch's field gets: the
 * square inside it is drawn without blending (the GPU then shades nothing of the
 * dashboard under it), the four segments around the square with the shape's shader as
 * before. Same pixels as draw_shape() of the whole disc. */
void draw_disc(float cx, float cy, float r, const float rgba[4])
{
   const float k = g_ui_scale, p = 1.0f / k, hf = floorf(r * 0.70710678f) - 3.0f, d = 2.0f * r, e = r - hf;
   int i;
   if (hf < 24.0f || rgba[3] < 0.999f)
   {
      glUniform4f(u2_rect, d * k, d * k, r * k, 0.0f);
      glUniform4f(u2_aux0, 0.0f, 0.0f, 0.0f, 0.0f);
      draw_sdf(0, cx - r, cy - r, d, d, rgba, 9);
      return;
   }
   glDisable(GL_BLEND);
   draw_2d(0, cx - hf, cy - hf, 2.0f * hf, 2.0f * hf, rgba, 0);
   glEnable(GL_BLEND);
   glUniform4f(u2_rect, d * k, d * k, r * k, 0.0f);
   glUniform4f(u2_aux0, 0.0f, 0.0f, 0.0f, 0.0f);
   for (i = 0; i < 4; i++)
   {  /* top, bottom (full width, with the edge's 1 px of fade), left, right (between them) */
      /* each reaches 1 px into the square (same colour over it), so no seam can open */
      const float px = i < 2 ? -p : (i == 2 ? -p : r + hf - 1.0f), py = i == 0 ? -p : (i == 1 ? r + hf - 1.0f : e + 1.0f);
      const float pw = i < 2 ? d + 2 * p : e + p + 1.0f, ph = i < 2 ? e + p + 1.0f : 2.0f * hf - 2.0f;   /* the four never overlap each other */
      glUniform4f(u2_uvw, px / d, py / d, pw / d, ph / d);
      draw_2d(0, cx - r + px, cy - r + py, pw, ph, rgba, 9);
   }
   glUniform4f(u2_uvw, 0.0f, 0.0f, 1.0f, 1.0f);
}

/* A stroked shape (a focus ring) is empty inside: past the stroke and the corners its
 * alpha is exactly 0, but drawn as one quad every pixel of the inside still ran the
 * distance field and was blended over what the ring surrounds (the focused tile's ring:
 * 55 000 pixels for a line 3 px wide). It is drawn as the four strips of its frame
 * instead; the same pixels come out. */
void draw_shape(float x, float y, float w, float h, float radius, float stroke, const float rgba[4])
{
   const float k = g_ui_scale, p = 1.0f / k;
   const float in = ceilf((fmaxf(radius, stroke) + 2.0f) * k) / k;   /* inside this inset: alpha 0 */
   glUniform4f(u2_rect, w * k, h * k, radius * g_rk * k, 0.0f);
   glUniform4f(u2_aux0, stroke * k, 0.0f, 0.0f, 0.0f);
   if (stroke > 0.0f && (w - 2 * in) * k >= 24.0f && (h - 2 * in) * k >= 24.0f)
   {
      int i;
      for (i = 0; i < 4; i++)
      {  /* top, bottom (full width, with the edge's 1 px of fade: draw_sdf()), left, right */
         const float px = i == 3 ? w - in : -p, py = i == 0 ? -p : (i == 1 ? h - in : in);
         const float pw = i < 2 ? w + 2 * p : in + p, ph = i < 2 ? in + p : h - 2 * in;
         glUniform4f(u2_uvw, px / w, py / h, pw / w, ph / h);
         draw_2d(0, x + px, y + py, pw, ph, rgba, 9);
      }
      glUniform4f(u2_uvw, 0.0f, 0.0f, 1.0f, 1.0f);
      return;
   }
   draw_sdf(0, x, y, w, h, rgba, 9);
}

/* soft shadow under a rounded rectangle x,y,w,h: blur radius, offset dy, opacity a;
 * cut = 1 leaves the area under the shape itself clear (translucent shapes) */
/* Baked shadows. FS_2D mode 10 evaluates one or two distance fields and a smoothstep
 * per pixel over the whole blurred quad (1.3 Mpx for the game menu's card at 1080p,
 * every frame). The falloff of a shape only depends on its size, so it is computed once
 * on the CPU with the shader's own formula, kept as a texture and drawn as a plain
 * textured quad. A soft shadow needs no resolution: its texels are up to 4 device px
 * (at least 15 across the blur radius). One with the shape cut out has the cut's 1 px
 * edge: it is baked on the device's own pixel grid for where the quad sits (fx, fy: the
 * fraction of a pixel its corner is at) and drawn texel for pixel. A size is baked the second frame in a row
 * it is asked for: one that is animating (the card growing) uses the shader meanwhile. */
typedef struct { float w, h, r, blur, dy, fx, fy; int cut; } shadow_key_t;
typedef struct { shadow_key_t k; GLuint tex; unsigned used; } shadow_tex_t;
static shadow_tex_t g_shadow_tex[32];
static struct { shadow_key_t k; unsigned frame; } g_shadow_miss[16];
unsigned g_frame_id = 1;        /* frames presented (main loop and dialog) */
static unsigned g_shadow_bake_frame;   /* texels baked during g_frame_id == this */
static int      g_shadow_baked_px;

static int shadow_key_eq(const shadow_key_t *a, const shadow_key_t *b)
{
   return fabsf(a->w - b->w) < 0.126f && fabsf(a->h - b->h) < 0.126f && a->r == b->r && a->blur == b->blur &&
          a->cut == b->cut && (!a->cut || (a->dy == b->dy && fabsf(a->fx - b->fx) < 0.01f && fabsf(a->fy - b->fy) < 0.01f));
}

/* key in device px: quad size, corner radius, blur, offset of the cut */
static GLuint shadow_bake(const shadow_key_t *q)
{
   const float f = q->cut ? 1.0f : clampf(q->blur / 15.0f, 1.0f, 4.0f);
   const int tw = (int)ceilf(q->cut ? q->fx + q->w : q->w / f), th = (int)ceilf(q->cut ? q->fy + q->h : q->h / f);
   const float hx = q->w * 0.5f - q->blur, hy = q->h * 0.5f - q->blur;
   const float r = q->r < (hx < hy ? hx : hy) ? q->r : (hx < hy ? hx : hy);
   unsigned char *px;
   GLuint t;
   int x, y;
   if (tw < 2 || th < 2 || tw > 1024 || th > 1024 || !(px = malloc((size_t)tw * th * 4))) return 0;
   for (y = 0; y < th; y++)
      for (x = 0; x < tw; x++)
      {
         const float ppx = q->cut ? x + 0.5f - q->fx - q->w * 0.5f : ((x + 0.5f) / tw - 0.5f) * q->w;
         const float ppy = q->cut ? y + 0.5f - q->fy - q->h * 0.5f : ((y + 0.5f) / th - 0.5f) * q->h;
         float qx = fabsf(ppx) - (hx - r), qy = fabsf(ppy) - (hy - r);
         float ox = qx > 0 ? qx : 0, oy = qy > 0 ? qy : 0, in = qx > qy ? qx : qy;
         float d = sqrtf(ox * ox + oy * oy) + (in < 0 ? in : 0) - r;
         float k = 1.0f - smooth01(-q->blur * 0.35f, q->blur, d);
         unsigned char *o = px + ((size_t)y * tw + x) * 4;
         k *= k;
         if (q->cut)
         {
            float d2;
            qx = fabsf(ppx) - (hx - r); qy = fabsf(ppy + q->dy) - (hy - r);
            ox = qx > 0 ? qx : 0; oy = qy > 0 ? qy : 0; in = qx > qy ? qx : qy;
            d2 = sqrtf(ox * ox + oy * oy) + (in < 0 ? in : 0) - r;
            k *= clampf(d2 + 0.5f, 0.0f, 1.0f);
            if (fabsf(ppx) > q->w * 0.5f || fabsf(ppy) > q->h * 0.5f) k = 0.0f;   /* pixel outside the quad */
         }
         o[0] = o[1] = o[2] = 255; o[3] = (unsigned char)(255.0f * k + 0.5f);
      }
   glGenTextures(1, &t);
   glBindTexture(GL_TEXTURE_2D, t);
   glPixelStorei(GL_UNPACK_ALIGNMENT, 4);
   glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, tw, th, 0, GL_RGBA, GL_UNSIGNED_BYTE, px);
   glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
   glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
   glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
   glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
   free(px);
   g_shadow_baked_px += tw * th;
   return t;
}

/* the baked texture of a shadow, 0 while it has none (the shader draws it) */
static GLuint shadow_lookup(const shadow_key_t *q)
{
   const int NT = (int)(sizeof(g_shadow_tex) / sizeof(g_shadow_tex[0])), NM = (int)(sizeof(g_shadow_miss) / sizeof(g_shadow_miss[0]));
   int i, slot = 0, seen = 0, ms = 0;
   for (i = 0; i < NT; i++)
      if (g_shadow_tex[i].tex && shadow_key_eq(&g_shadow_tex[i].k, q)) { g_shadow_tex[i].used = g_frame_id; return g_shadow_tex[i].tex; }
   for (i = 0; i < NM; i++)
   {
      if (g_shadow_miss[i].frame && shadow_key_eq(&g_shadow_miss[i].k, q))
      {
         if (g_shadow_miss[i].frame + 1 == g_frame_id) seen = 1;
         if (g_shadow_miss[i].frame == g_frame_id) return 0;   /* asked twice this frame, noted already */
         ms = i; break;
      }
      if (g_shadow_miss[i].frame < g_shadow_miss[ms].frame) ms = i;   /* else the oldest note is replaced */
   }
   if (g_shadow_bake_frame != g_frame_id) { g_shadow_bake_frame = g_frame_id; g_shadow_baked_px = 0; }
   if (!seen || g_shadow_baked_px > 150000)
   {  /* first frame of this size, or enough baked for one frame: note it, try the next */
      g_shadow_miss[ms].k = *q; g_shadow_miss[ms].frame = g_frame_id;
      return 0;
   }
   g_shadow_miss[ms].frame = 0;
   for (i = 0; i < NT; i++)
   {
      if (!g_shadow_tex[i].tex) { slot = i; break; }
      if (g_shadow_tex[i].used < g_shadow_tex[slot].used) slot = i;
   }
   if (g_shadow_tex[slot].tex) glDeleteTextures(1, &g_shadow_tex[slot].tex);
   g_shadow_tex[slot].k = *q; g_shadow_tex[slot].used = g_frame_id;
   g_shadow_tex[slot].tex = shadow_bake(q);
   return g_shadow_tex[slot].tex;
}

static void draw_shadow_ex(float x, float y, float w, float h, float radius, float blur, float dy, float a, int cut)
{
   const float c[4] = { 0, 0, 0, a };
   const float k = g_ui_scale;
   shadow_key_t q;
   GLuint tex;
   if (!g_fx_shadows || a <= 0.003f) return;
   q.w = (w + 2 * blur) * k; q.h = (h + 2 * blur) * k; q.r = radius * g_rk * k; q.blur = blur * k; q.dy = dy * k; q.cut = cut;
   q.fx = q.fy = 0.0f;
   if (cut)
   {
      q.fx = (x - blur) * k; q.fx -= floorf(q.fx);
      q.fy = (y - blur + dy) * k; q.fy -= floorf(q.fy);
   }
   if ((tex = shadow_lookup(&q)))
   {  /* draw_2d() mode 0 without its snap to device pixels (a shadow follows its shape);
       * a cut one covers whole device pixels from the one its corner is in */
      const float qx = cut ? floorf((x - blur) * k) / k : x - blur, qy = cut ? floorf((y - blur + dy) * k) / k : y - blur + dy;
      const float qw = cut ? ceilf(q.fx + q.w) / k : w + 2 * blur, qh = cut ? ceilf(q.fy + q.h) / k : h + 2 * blur;
      mat4 m = m4_mul(g_ortho, m4_mul(m4_translate(qx + qw * 0.5f, qy + qh * 0.5f, 0), m4_scale(qw, -qh, 1)));
      if (g_cost_on) cost_add(qw, qh, 0);
      glUseProgram(g_prog_tex);
      glUniformMatrix4fv(ut_mvp, 1, GL_FALSE, m.m);
      glUniform4fv(ut_color, 1, c);
      glBindTexture(GL_TEXTURE_2D, tex);
      glDrawArrays(GL_TRIANGLES, 0, 6);
      glUseProgram(g_prog_2d);
      return;
   }
   glUniform4f(u2_rect, (w + 2 * blur) * k, (h + 2 * blur) * k, radius * g_rk * k, 0.0f);
   glUniform4f(u2_aux0, blur * k, cut ? 1.0f : 0.0f, dy * k, 0.0f);
   draw_2d(0, x - blur, y - blur + dy, w + 2 * blur, h + 2 * blur, c, 10);
}
void draw_shadow(float x, float y, float w, float h, float radius, float blur, float dy, float a)
{
   draw_shadow_ex(x, y, w, h, radius, blur, dy, a, 0);
}
void ui_shadow(float x, float y, float w, float h, float radius, float blur, float dy, float a)
{
   draw_shadow_ex(x, y, w, h, radius, blur, dy, a, 0);
}

/* A glass card on its shadow (ui_card). The shadow, at full strength under the card, and
 * the card's fill over it were two blended layers over the whole card: half a megapixel
 * each for the settings' card at 1080p, on top of the art and its scrim. Inside the card,
 * away from the rounded corners, the border and the shadow's falloff, the two are one
 * layer: a shadow of opacity s under a fill of opacity k is that fill at opacity
 * 1 - (1 - s)(1 - k), its colour scaled by k over that. So the inside (a rectangle on
 * whole device pixels) is drawn once, and the shadow and the card only as the four strips
 * around it. Needs the shadow's baked texture: until it exists (its first two frames, or
 * a size that is animating) both are drawn whole. Setting card_merge=0 always does. */
int g_card_merge = 1;
void ui_glass_card(float x, float y, float w, float h, float radius, const float rgba[4], float border_alpha,
                   float blur, float dy, float sh_a)
{
   const float k = g_ui_scale, p = 1.0f / k;
   const float inset = fmaxf(radius + 4.0f, dy + 0.35f * blur + 5.0f);
   const float ix0 = ceilf((x + inset) * k) / k, iy0 = ceilf((y + inset) * k) / k;
   const float ix1 = floorf((x + w - inset) * k) / k, iy1 = floorf((y + h - inset) * k) / k;
   const float qx = x - blur, qy = y - blur + dy, qw = w + 2 * blur, qh = h + 2 * blur;
   const float sc[4] = { 0, 0, 0, sh_a };
   const float flat = 1.0f - theme_value(TV_CARD_LIGHT);   /* the glass light down the card: the theme's "card_light" */
   shadow_key_t q;
   GLuint tex = 0;
   int i;
   if (g_card_merge && g_fx_shadows && sh_a > 0.003f && rgba[3] > 0.003f && ix1 - ix0 > 32.0f && iy1 - iy0 > 32.0f)
   {
      q.w = qw * k; q.h = qh * k; q.r = radius * g_rk * k; q.blur = blur * k; q.dy = dy * k; q.cut = 0; q.fx = q.fy = 0.0f;
      tex = shadow_lookup(&q);
   }
   if (!tex)
   {
      draw_shadow_ex(x, y, w, h, radius, blur, dy, sh_a, 0);
      glUniform4f(u2_rect, w * k, h * k, radius * g_rk * k, border_alpha);
      glUniform4f(u2_aux0, 2.0f * k, 0.0f, flat, 0.0f);
      draw_sdf(0, x, y, w, h, rgba, 5);
      return;
   }
   /* the shadow's frame: its quad without the inside */
   glUseProgram(g_prog_tex);
   glUniform4fv(ut_color, 1, sc);
   glBindTexture(GL_TEXTURE_2D, tex);
   for (i = 0; i < 4; i++)
   {
      const float sx = i < 2 ? qx : (i == 2 ? qx : ix1), sy = i == 0 ? qy : (i == 1 ? iy1 : iy0);
      const float sw = i < 2 ? qw : (i == 2 ? ix0 - qx : qx + qw - ix1), sh = i == 0 ? iy0 - qy : (i == 1 ? qy + qh - iy1 : iy1 - iy0);
      mat4 m = m4_mul(g_ortho, m4_mul(m4_translate(sx + sw * 0.5f, sy + sh * 0.5f, 0), m4_scale(sw, -sh, 1)));
      if (g_cost_on) cost_add_at(sx, sy, sw, sh, 0);
      glUniform4f(ut_uvw, (sx - qx) / qw, (sy - qy) / qh, sw / qw, sh / qh);
      glUniformMatrix4fv(ut_mvp, 1, GL_FALSE, m.m);
      glDrawArrays(GL_TRIANGLES, 0, 6);
   }
   glUniform4f(ut_uvw, 0.0f, 0.0f, 1.0f, 1.0f);
   glUseProgram(g_prog_2d);
   /* the card's frame (rounded corners, border; 1 px more outside for the edge's fade) */
   glUniform4f(u2_rect, w * k, h * k, radius * g_rk * k, border_alpha);
   glUniform4f(u2_aux0, 2.0f * k, 0.0f, flat, 0.0f);
   for (i = 0; i < 4; i++)
   {
      const float sx = i < 2 ? x - p : (i == 2 ? x - p : ix1), sy = i == 0 ? y - p : (i == 1 ? iy1 : iy0);
      const float sw = i < 2 ? w + 2 * p : (i == 2 ? ix0 - (x - p) : x + w + p - ix1), sh = i == 0 ? iy0 - (y - p) : (i == 1 ? y + h + p - iy1 : iy1 - iy0);
      glUniform4f(u2_uvw, (sx - x) / w, (sy - y) / h, sw / w, sh / h);
      draw_2d(0, sx, sy, sw, sh, rgba, 5);
   }
   {  /* the inside: fill and shadow as one layer */
      const float s = sh_a, kf = rgba[3], a = 1.0f - (1.0f - s) * (1.0f - kf);
      glUniform4f(u2_uvw, (ix0 - x) / w, (iy0 - y) / h, (ix1 - ix0) / w, (iy1 - iy0) / h);
      glUniform4f(u2_aux0, kf / a, a, flat, 0.0f);
      draw_2d(0, ix0, iy0, ix1 - ix0, iy1 - iy0, rgba, 11);
   }
   glUniform4f(u2_uvw, 0.0f, 0.0f, 1.0f, 1.0f);
}

/* one rectangle (px, py, pw, ph inside the w x h tile) of a tile, same pixels as the
 * whole tile would give there */
static void tile_part(GLuint tex, float x, float y, float w, float h, float px, float py, float pw, float ph,
                      const float rgba[4], int opaque)
{
   glUniform4f(u2_uvw, px / w, py / h, pw / w, ph / h);
   if (opaque) glDisable(GL_BLEND);
   draw_2d(tex, x + px, y + py, pw, ph, rgba, opaque ? 12 : 6);   /* the opaque part is the inside: no mask to work out */
   if (opaque) glEnable(GL_BLEND);
}

/* textured rounded tile (mode 6), the texture (tw x th) cover-fitted into w x h;
 * sheen < -1 = none.
 * A fully opaque tile is drawn in parts: its inside (everything but the rounded sides
 * and a 1 px rim) without blending, then the four edge strips blended as before. The
 * GPU is a tile-based deferred renderer: pixels under an unblended quad are never shaded,
 * so the full-screen background (the most expensive pass of the frame) and the focused
 * tile's shadow are skipped under the covers; a blended tile made it shade both.
 * Setting tile_split=0 draws them whole again (to compare frame rates on the console). */
int g_tile_split = -1;
void draw_tile(GLuint tex, int tw, int th, float x, float y, float w, float h, float radius,
                      float sheen, float light, const float rgba[4])
{
   float u0 = 0, v0 = 0, us = 1, vs = 1;
   if (tw > 0 && th > 0)
   {
      float ar = (float)tw / th, want = w / h;
      if (ar > want) { us = want / ar; u0 = (1.0f - us) * 0.5f; }
      else { vs = ar / want; v0 = (1.0f - vs) * 0.5f; }
   }
   glUniform4f(u2_rect, w * g_ui_scale, h * g_ui_scale, radius * g_rk * g_ui_scale, 0.0f);
   glUniform4f(u2_aux0, u0, v0, us, vs);
   glUniform4f(u2_aux1, sheen, light, 0.0f, 0.0f);
   if (g_tile_split < 0) g_tile_split = settings_get_int("tile_split", 1, 0, 1);
   if (g_tile_split && rgba[3] >= 0.999f && w > 2.0f * radius + 12.0f && h > 12.0f)
   {
      const float ix = radius + 1.0f, iy = 1.0f, p = 1.0f / g_ui_scale;   /* p: the edge's fade, see draw_sdf() */
      if (sheen <= -1.0f && light == 0.0f)
      {  /* no sheen, no top light (every tile but the focused one): inside, mode 6 is the
          * texture times the colour, so the inside goes through the plain program (no
          * distance field, no branches) at the same texture coordinates. Not draw_2d():
          * it would snap the quad to whole pixels, away from its edge strips */
         const float pw = w - 2 * ix, ph = h - 2 * iy;
         mat4 m = m4_mul(g_ortho, m4_mul(m4_translate(x + ix + pw * 0.5f, y + iy + ph * 0.5f, 0), m4_scale(pw, -ph, 1)));
         glDisable(GL_BLEND);
         if (g_cost_on) cost_add_at(x + ix, y + iy, pw, ph, 0);
         glUseProgram(g_prog_tex);
         glUniform4f(ut_uvw, u0 + ix / w * us, v0 + iy / h * vs, pw / w * us, ph / h * vs);
         glUniformMatrix4fv(ut_mvp, 1, GL_FALSE, m.m);
         glUniform4fv(ut_color, 1, rgba);
         glBindTexture(GL_TEXTURE_2D, tex ? tex : g_white);
         glDrawArrays(GL_TRIANGLES, 0, 6);
         glUniform4f(ut_uvw, 0.0f, 0.0f, 1.0f, 1.0f);
         glUseProgram(g_prog_2d);
         glEnable(GL_BLEND);
      }
      else tile_part(tex, x, y, w, h, ix, iy, w - 2 * ix, h - 2 * iy, rgba, 1);
      tile_part(tex, x, y, w, h, -p, -p, ix + p, h + 2 * p, rgba, 0);
      tile_part(tex, x, y, w, h, w - ix, -p, ix + p, h + 2 * p, rgba, 0);
      tile_part(tex, x, y, w, h, ix, -p, w - 2 * ix, iy + p, rgba, 0);
      tile_part(tex, x, y, w, h, ix, h - iy, w - 2 * ix, iy + p, rgba, 0);
      glUniform4f(u2_uvw, 0.0f, 0.0f, 1.0f, 1.0f);
      return;
   }
   draw_sdf(tex, x, y, w, h, rgba, 6);
}

void label_set(label_t *l, TTF_Font *f, const char *s)
{
   if (!strcmp(l->key, s) && (l->tex || !*s)) return;
   if (l->tex) glDeleteTextures(1, &l->tex);
   snprintf(l->key, sizeof(l->key), "%s", s);
   l->tex = text_tex(f, s, &l->w, &l->h);
}

void label_free(label_t *l)
{
   if (l->tex) glDeleteTextures(1, &l->tex);
   memset(l, 0, sizeof(*l));
}

void gl_use_2d(void)
{
   glUseProgram(g_prog_2d);
   glUniform1i(u2_tex, 0);
}

/* A font file is read once, whole, and every size of it is opened from that copy.
 * Opened from the file, FreeType reads each glyph's outline from the stick the first time
 * the glyph is drawn: a round trip to the FUSE daemon in the middle of a frame whenever a
 * new title or a new letter appeared, and one more open and parse per size at start-up. */
static const void *font_bytes(const char *path, int *len)
{
   static struct { char path[300]; void *data; int len; } cache[8];
   static int n;
   FILE *f; long sz; void *d; int i;
   for (i = 0; i < n; i++) if (!strcmp(cache[i].path, path)) { *len = cache[i].len; return cache[i].data; }
   if (n >= 8 || !(f = fopen(path, "rb"))) return NULL;
   fseek(f, 0, SEEK_END); sz = ftell(f); fseek(f, 0, SEEK_SET);
   d = sz > 0 && sz < (16 << 20) ? malloc((size_t)sz) : NULL;
   if (d && fread(d, 1, (size_t)sz, f) != (size_t)sz) { free(d); d = NULL; }
   fclose(f);
   if (!d) return NULL;
   snprintf(cache[n].path, sizeof(cache[n].path), "%s", path);
   cache[n].data = d; cache[n].len = (int)sz;
   *len = (int)sz;
   return cache[n++].data;
}

TTF_Font *open_font(const char **paths, int size)
{
   int i;
   for (i = 0; paths[i]; i++)
   {
      int len = 0;
      const void *d = font_bytes(paths[i], &len);
      SDL_RWops *rw = d ? SDL_RWFromConstMem(d, len) : NULL;
      TTF_Font *f = rw ? TTF_OpenFontRW(rw, 1, (int)(size * g_ui_scale + 0.5f)) : NULL;
      if (f) return f;
   }
   logf_("no font found for size %d", size);
   return NULL;
}

icon_t g_icons[64];
int    g_nicons;
/* the icon's picture from the stick (theme's glyphs/ or icons/ first, then the flat
 * glyphs, the pixel-art icons, the old layout); no GL: any thread */
SDL_Surface *icon_file(const char *home, const char *name)
{
   char path[400], rel[64];
   snprintf(rel, sizeof(rel), "glyphs/%s.png", name);
   if (!theme_asset(path, sizeof(path), rel)) { snprintf(rel, sizeof(rel), "icons/%s.png", name); if (!theme_asset(path, sizeof(path), rel)) path[0] = 0; }
   if (!path[0]) snprintf(path, sizeof(path), "%s/assets/glyphs/%s.png", home, name);
   if (!file_exists(path)) snprintf(path, sizeof(path), "%s/assets/icons/%s.png", home, name);
   if (!file_exists(path)) snprintf(path, sizeof(path), "%s/icons/%s.png", home, name);   /* old layout */
   return IMG_Load(path);
}

/* Every icon the interface can show, read and decoded by the start-up's scan thread: an
 * icon first drawn in the middle of a session (a help bar set, a glyph) then costs an
 * upload, not a question and a read to the stick, which hang while the stick is busy
 * (157 ms and more per set on the console). */
static struct { const char *name; SDL_Surface *sf; int done; } g_icon_pre[] = {
   { "cross" }, { "circle" }, { "square" }, { "triangle" }, { "start" }, { "select" }, { "dpad" },
   { "ds4-share" }, { "ds4-options" }, { "ds5-create" }, { "ds5-options" },
   { "l1" }, { "r1" }, { "l2" }, { "r2" }, { "pad" }, { "network" }, { "disc" }, { "cartridge" }, { "coin" },
   { "clock" }, { "gallery" }, { "info" }, { "settings" },
   /* the status bar glyphs of the built-in modules (mod_net.c) */
   { "wifi-0" }, { "wifi-1" }, { "wifi-2" }, { "wifi-3" }, { "bluetooth" }, { "bluetooth-off" }, { "ethernet" },
   { "chevron-right" }, { "chevron-down" }, { "players" }, { "calendar" }, { "star" },
   { "play" }, { "folder" }, { "save" }, { "exit" },
   { "user" }, { "screen" }, { "sound" }, { "library" }, { "modules" }, { "system" },
};
void icons_preload(const char *home)
{
   int i;
   for (i = 0; i < (int)(sizeof(g_icon_pre) / sizeof(g_icon_pre[0])); i++)
   {
      g_icon_pre[i].sf = icon_file(home, g_icon_pre[i].name);
      g_icon_pre[i].done = 1;
   }
}

const icon_t *icon_get(const char *home, const char *name)
{
   int i; SDL_Surface *sf = NULL; icon_t *ic;
   for (i = 0; i < g_nicons; i++) if (!strcmp(g_icons[i].name, name)) return &g_icons[i];
   if (g_nicons >= (int)(sizeof(g_icons) / sizeof(g_icons[0]))) return NULL;
   ic = &g_icons[g_nicons++];
   snprintf(ic->name, sizeof(ic->name), "%s", name);
   for (i = 0; i < (int)(sizeof(g_icon_pre) / sizeof(g_icon_pre[0])); i++)
      if (!strcmp(g_icon_pre[i].name, name) && g_icon_pre[i].done) break;
   if (i < (int)(sizeof(g_icon_pre) / sizeof(g_icon_pre[0]))) { sf = g_icon_pre[i].sf; g_icon_pre[i].sf = NULL; }
   else sf = icon_file(home, name);   /* not in the list, or asked before the scan thread got to it */
   if (sf) { ic->w = sf->w; ic->h = sf->h; ic->tex = surface_to_tex(sf, 1, NULL); SDL_FreeSurface(sf); }
   return ic;
}

GLuint tex_from_surface(SDL_Surface *s) { return surface_to_tex(s, 1, NULL); }

void ui_shape(float x, float y, float w, float h, float radius, float stroke, const float rgba[4])
{
   draw_shape(x, y, w, h, radius, stroke, rgba);
}

void draw_image(GLuint tex, int tw, int th, float x, float y, float w, float h, float radius, const float rgba[4])
{
   draw_tile(tex, tw, th, x, y, w, h, radius, -2.0f, 0.0f, rgba);
}

void glyph_draw(const char *name, float x, float y, float h, const float c[4])
{
   const icon_t *ic = icon_get(g_home, name);
   if (ic && ic->tex && ic->h > 0) draw_2d(ic->tex, x, y, h * ic->w / (float)ic->h, h, c, 0);
}
float glyph_w(const char *name, float h)
{
   const icon_t *ic = icon_get(g_home, name);
   return ic && ic->tex && ic->h > 0 ? h * ic->w / (float)ic->h : 0.0f;
}
