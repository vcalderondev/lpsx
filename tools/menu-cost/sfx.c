/* CPU cost of synthesising the interface sounds (music.c, at the audio device opening);
 * "sfx 1 OUT" also writes the samples, to compare two versions of music.c. */
/* the interface sounds of src/music.c (or MUSIC_C, another copy of it, to compare) */
#ifndef MUSIC_C
#define MUSIC_C "../../src/music.c"
#endif
#include MUSIC_C
void logf_(const char *fmt, ...) { (void)fmt; }
int main(int argc, char **argv)
{
   int k, n = atoi(argv[1]);
   dev_rate = 44100;
   for (k = 0; n && k < NCLICK; k++) click_make(k);
   for (k = 0; n && k < SFX_COUNT; k++) sfx_make(k);
   if (argc > 2)
   {
      FILE *f = fopen(argv[2], "wb");
      for (k = 0; k < NFX; k++) if (clk[k]) { fwrite(&clk_len[k], 4, 1, f); fwrite(clk[k], 4, clk_len[k], f); }
      fclose(f);
   }
   printf("ok %d\n", n);
   return 0;
}
