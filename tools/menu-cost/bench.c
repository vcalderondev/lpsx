/* CPU cost of the dashboard's per-move work, for the A35 cost model (see run.sh).
 *   bench <mode> <count> <file> [font]
 * Modes: base (init only), cover (PNG decode + format + colour average, the cover worker),
 * bg (JPEG decode + format + scrim + the render thread's copy, the background worker),
 * hero / chip (TTF_RenderUTF8_Blended at the dashboard's sizes at 1080p: 68 and 17 logical
 * px x 1.5), title / value (a game's details: its title, 48 px, and a figure, 34 px),
 * para (the details' description: Blended_Wrapped, 17 px, 656 px wide).
 * Run it with count 1 and count N: the difference / (N - 1) is one operation. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <SDL2/SDL.h>
#include <SDL2/SDL_image.h>
#include <SDL2/SDL_ttf.h>

static unsigned sink;

static void avg(SDL_Surface *c)
{  /* the work of surface_avg: every 4th pixel of every 4th row */
   int x, y;
   for (y = 0; y < c->h; y += 4)
      for (x = 0; x < c->w; x += 4)
      {
         const unsigned char *p = (const unsigned char *)c->pixels + y * c->pitch + x * 4;
         sink += p[0] + p[1] + p[2];
      }
}

static void scrim(SDL_Surface *c)
{  /* the inner loop of bake_scrim */
   int x, y;
   for (y = 0; y < c->h; y++)
   {
      unsigned k = 200;
      unsigned char *p = (unsigned char *)c->pixels + y * c->pitch;
      for (x = 0; x < c->w; x++, p += 4)
      {
         unsigned m = ((unsigned)(x & 255) * k) >> 8;
         p[0] = (unsigned char)((p[0] * m) >> 8); p[1] = (unsigned char)((p[1] * m) >> 8); p[2] = (unsigned char)((p[2] * m) >> 8);
      }
   }
}

int main(int argc, char **argv)
{
   const char *mode, *file;
   int n, i;
   TTF_Font *f = NULL;
   if (argc < 4) { fprintf(stderr, "bench <mode> <count> <file> [font]\n"); return 2; }
   mode = argv[1]; n = atoi(argv[2]); file = argv[3];
   IMG_Init(IMG_INIT_PNG | IMG_INIT_JPG);
   TTF_Init();
   if (!strcmp(mode, "hero")) f = TTF_OpenFont(argv[4], 102);
   if (!strcmp(mode, "chip") || !strcmp(mode, "para")) f = TTF_OpenFont(argv[4], 26);
   if (!strcmp(mode, "title")) f = TTF_OpenFont(argv[4], 72);
   if (!strcmp(mode, "value")) f = TTF_OpenFont(argv[4], 51);
   for (i = 0; i < n; i++)
   {
      if (!strcmp(mode, "cover"))
      {
         SDL_Surface *s = IMG_Load(file), *c;
         if (!s) { fprintf(stderr, "load: %s\n", IMG_GetError()); return 1; }
         c = SDL_ConvertSurfaceFormat(s, SDL_PIXELFORMAT_ABGR8888, 0);
         SDL_FreeSurface(s); avg(c); SDL_FreeSurface(c);
      }
      else if (!strcmp(mode, "bg"))
      {
         SDL_Surface *s = IMG_Load(file), *c, *d;
         if (!s) { fprintf(stderr, "load: %s\n", IMG_GetError()); return 1; }
         c = SDL_ConvertSurfaceFormat(s, SDL_PIXELFORMAT_ABGR8888, 0);
         SDL_FreeSurface(s); scrim(c);
         d = SDL_ConvertSurface(c, c->format, 0);
         SDL_FreeSurface(c); SDL_FreeSurface(d);
      }
      else if (!strcmp(mode, "para"))
      {
         SDL_Color w = { 255, 255, 255, 255 };
         SDL_Surface *s = TTF_RenderUTF8_Blended_Wrapped(f, file, w, 984);
         if (s) { sink += s->w; SDL_FreeSurface(s); }
      }
      else if (!strcmp(mode, "hero") || !strcmp(mode, "chip") || !strcmp(mode, "title") || !strcmp(mode, "value"))
      {
         SDL_Color w = { 255, 255, 255, 255 };
         SDL_Surface *s = TTF_RenderUTF8_Blended(f, file, w);
         if (s) { sink += s->w; SDL_FreeSurface(s); }
      }
   }
   printf("done %u\n", sink);
   return 0;
}
