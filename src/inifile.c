/* Ini files under a second name, <name>.ini.lpsx (see inifile.h). */
#include "inifile.h"
#include <stdio.h>
#include <string.h>
#include <strings.h>
#include <unistd.h>

const char *ini_read_path(char *out, size_t n, const char *path)
{
   char alt[1024];
   if (snprintf(alt, sizeof alt, "%s" INI_ALT_SUFFIX, path) < (int)sizeof alt && access(alt, F_OK) == 0)
      snprintf(out, n, "%s", alt);
   else if (out != path)
      snprintf(out, n, "%s", path);
   return out;
}

FILE *ini_fopen(const char *path, const char *mode)
{
   char p[1024];
   return fopen(ini_read_path(p, sizeof p, path), mode);
}

void ini_drop_alt(const char *path)
{
   char alt[1024];
   if (snprintf(alt, sizeof alt, "%s" INI_ALT_SUFFIX, path) < (int)sizeof alt) unlink(alt);
}

int ini_dir_entry(const char *dir, const char *name, char *stem, size_t n)
{
   const size_t l = strlen(name), sl = sizeof(INI_ALT_SUFFIX) - 1;
   size_t k;   /* length of <stem> */
   if (name[0] == '.') return 0;
   if (l > 4 + sl && !strcasecmp(name + l - sl, INI_ALT_SUFFIX) && !strncasecmp(name + l - sl - 4, ".ini", 4))
      k = l - sl - 4;
   else if (l > 4 && !strcasecmp(name + l - 4, ".ini")) {
      char alt[1024];
      if (snprintf(alt, sizeof alt, "%s/%s" INI_ALT_SUFFIX, dir, name) < (int)sizeof alt && access(alt, F_OK) == 0)
         return 0;   /* <stem>.ini.lpsx is read in its place */
      k = l - 4;
   }
   else return 0;
   if (stem && n) snprintf(stem, n, "%.*s", (int)k, name);
   return 1;
}
