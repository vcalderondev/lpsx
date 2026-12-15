/* Unit test of src/inifile.c: <name>.ini.lpsx read before <name>.ini, a save dropping the
 * .lpsx, and directory scans taking one of each pair. Host build: tests/run.sh */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include "../src/inifile.h"

static int fails;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); fails++; } } while (0)

static char s_dir[256];

static void put(const char *name, const char *text)
{
   char p[400]; FILE *f;
   snprintf(p, sizeof(p), "%s/%s", s_dir, name);
   if ((f = fopen(p, "w"))) { fputs(text, f); fclose(f); }
}

static int has(const char *name)
{
   char p[400];
   snprintf(p, sizeof(p), "%s/%s", s_dir, name);
   return access(p, F_OK) == 0;
}

static void first_line(const char *name, char *out, size_t n)
{
   char p[400]; FILE *f;
   snprintf(p, sizeof(p), "%s/%s", s_dir, name);
   out[0] = 0;
   if ((f = ini_fopen(p, "r"))) { if (!fgets(out, (int)n, f)) out[0] = 0; fclose(f); }
   out[strcspn(out, "\n")] = 0;
}

int main(void)
{
   char p[400], q[400], stem[64], line[64];
   snprintf(s_dir, sizeof(s_dir), "%s/lpsx-inifile.XXXXXX", getenv("TMPDIR") ? getenv("TMPDIR") : "/tmp");
   if (!mkdtemp(s_dir)) { perror("mkdtemp"); return 1; }

   /* only <name>.ini: read as is */
   put("a.ini", "plain\n");
   first_line("a.ini", line, sizeof(line));
   CHECK(!strcmp(line, "plain"));
   snprintf(p, sizeof(p), "%s/a.ini", s_dir);
   CHECK(!strcmp(ini_read_path(q, sizeof(q), p), p));

   /* <name>.ini.lpsx next to it: read in its place */
   put("a.ini.lpsx", "web\n");
   first_line("a.ini", line, sizeof(line));
   CHECK(!strcmp(line, "web"));
   CHECK(strstr(ini_read_path(q, sizeof(q), p), ".ini.lpsx") != NULL);
   ini_read_path(p, sizeof(p), p);   /* in place */
   CHECK(strstr(p, ".ini.lpsx") != NULL);

   /* only <name>.ini.lpsx */
   put("b.ini.lpsx", "only web\n");
   first_line("b.ini", line, sizeof(line));
   CHECK(!strcmp(line, "only web"));

   /* neither */
   snprintf(p, sizeof(p), "%s/none.ini", s_dir);
   CHECK(ini_fopen(p, "r") == NULL);

   /* a save drops the .lpsx */
   snprintf(p, sizeof(p), "%s/a.ini", s_dir);
   ini_drop_alt(p);
   CHECK(has("a.ini") && !has("a.ini.lpsx"));
   first_line("a.ini", line, sizeof(line));
   CHECK(!strcmp(line, "plain"));

   /* directory scans: one entry per ini file, the .lpsx when both are there */
   put("c.ini", "x\n"); put("c.ini.lpsx", "y\n");
   CHECK(!ini_dir_entry(s_dir, "c.ini", stem, sizeof(stem)));
   CHECK(ini_dir_entry(s_dir, "c.ini.lpsx", stem, sizeof(stem)) && !strcmp(stem, "c"));
   CHECK(ini_dir_entry(s_dir, "a.ini", stem, sizeof(stem)) && !strcmp(stem, "a"));
   CHECK(ini_dir_entry(s_dir, "B.INI.LPSX", stem, sizeof(stem)) && !strcmp(stem, "B"));
   CHECK(ini_dir_entry(s_dir, "a.ini", NULL, 0));
   CHECK(!ini_dir_entry(s_dir, ".ini", NULL, 0));
   CHECK(!ini_dir_entry(s_dir, "._a.ini", NULL, 0));
   CHECK(!ini_dir_entry(s_dir, "a.ini.tmp", NULL, 0));
   CHECK(!ini_dir_entry(s_dir, "a.lpsx", NULL, 0));
   CHECK(!ini_dir_entry(s_dir, "readme.txt", NULL, 0));

   snprintf(p, sizeof(p), "rm -rf '%s'", s_dir);
   if (system(p)) {}
   if (fails) { fprintf(stderr, "test_inifile: %d failed\n", fails); return 1; }
   printf("test_inifile: ok\n");
   return 0;
}
